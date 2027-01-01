import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../data/repositories/itinerary_repository.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/data/providers/itinerary_provider.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:uuid/uuid.dart';

class TripScheduleViewModel extends FamilyNotifier<List<ScheduleItem>, String> {
  late TripRepository _tripRepository;
  int _generation = 0;

  /// 저장됐는지 모르는 일정의 번호. 같은 내용을 다시 등록하면 같은 번호를 쓴다.
  final _unanswered = <String, ({String scheduleId, String placeId})>{};

  @override
  List<ScheduleItem> build(String arg) {
    _tripRepository = sl<TripRepository>();
    ref.onDispose(() {
      _generation++;
      _rollback = null;
    });
    return [];
  }

  String get tripId => arg;

  // 일정 데이터 초기 주입
  void initialize(List<ScheduleItem> schedules) {
    final sorted = List<ScheduleItem>.from(schedules)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    if (saving) {
      // Keep the preview visible, but don't discard a concurrent refresh.
      _rollback = sorted;
    } else {
      state = sorted;
    }
  }

  List<ScheduleItem>? _rollback;
  bool get saving => _rollback != null;

  Future<void> reorderFlat(
    int oldIndex,
    int newIndex,
    String tripStartDate,
  ) async {
    final flat =
        state.where((s) => s.status == 'confirmed').toList()
          ..sort(compareSchedules);
    final index = oldIndex < newIndex ? newIndex - 1 : newIndex;
    if (index == oldIndex ||
        oldIndex < 0 ||
        oldIndex >= flat.length ||
        index < 0 ||
        index >= flat.length) {
      return;
    }
    final moved = flat.removeAt(oldIndex);
    final day = scheduleDateKey(flat[index == 0 ? 0 : index - 1]);
    await reorderToDay(
      scheduleId: moved.id,
      targetDayKey: day,
      targetPosition:
          flat.take(index).where((s) => scheduleDateKey(s) == day).length,
      tripStartDate: tripStartDate,
    );
  }

  Future<void> reorderSchedulesInDay(
    String dayKey,
    int oldIndex,
    int newIndex,
    String tripStartDate,
  ) async {
    final day = _day(dayKey);
    final index = oldIndex < newIndex ? newIndex - 1 : newIndex;
    if (oldIndex < 0 ||
        oldIndex >= day.length ||
        index < 0 ||
        index >= day.length) {
      return;
    }
    await reorderToDay(
      scheduleId: day[oldIndex].id,
      targetDayKey: dayKey,
      targetPosition: index,
      tripStartDate: tripStartDate,
    );
  }

  List<ScheduleItem> _day(String key) =>
      state
          .where(
            (item) =>
                item.status == 'confirmed' && scheduleDateKey(item) == key,
          )
          .toList()
        ..sort(compareSchedules);

  Future<String?> reorderToDay({
    required String scheduleId,
    required String targetDayKey,
    required int targetPosition,
    required String tripStartDate,
  }) async {
    if (saving) return null;
    final before = state;
    final item =
        before
            .where(
              (s) =>
                  s.id == scheduleId &&
                  s.tripId == tripId &&
                  s.status == 'confirmed',
            )
            .firstOrNull;
    if (item == null) return '일정이 변경됐어요. 새로고침해 주세요.';
    if (scheduleIsUndated(item) != (targetDayKey == undatedScheduleDateKey)) {
      return '날짜 미정 전환은 일정 편집에서 날짜와 시간대를 선택해 주세요.';
    }
    final source = scheduleDateKey(item);
    final days = {
      for (final key in {source, targetDayKey}) key: _day(key),
    };
    if (source == targetDayKey &&
        days[source]?.indexOf(item) == targetPosition) {
      return null;
    }
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer == null) return '로그인 후 다시 시도해 주세요.';
    final ScheduleMove move;
    try {
      move = ScheduleMove(item, days, (
        day: targetDayKey,
        position: targetPosition,
      ));
    } on FormatException {
      return '이 날짜에는 해당 시각으로 이동할 수 없어요. 일정 편집에서 시간을 확인해 주세요.';
    }
    final generation = _generation;
    _rollback = before;
    state = [for (final s in before) move.preview[s.id] ?? s];
    final result = await ref.read(itineraryProvider).moveSchedule(move);
    if (generation != _generation) return null;
    final latest = _rollback ?? before;
    _rollback = null;
    if (viewer != ref.read(currentWorkspaceViewerProvider)) {
      state = [];
      return '로그인 사용자가 변경됐어요.';
    }
    return result.when<String?>(
      failure: (error) {
        state = latest;
        return '일정 이동을 저장하지 못했어요. 새로고침 후 다시 시도해 주세요.';
      },
      success: (saved) {
        final provider = currentUserTripWorkspaceProvider(tripId);
        final workspace =
            ref.exists(provider)
                ? ref.read(provider).whenOrNull(success: (w) => w)
                : null;
        final updated = [
          for (final s in workspace?.schedules ?? latest)
            saved[s.id]?.applyTo(s) ?? s,
        ];
        state = updated;
        if (workspace != null) {
          ref
              .read(provider.notifier)
              .replaceWorkspace(workspace.copyWith(schedules: updated));
          // 저장본을 보던 중이면 위에서 취소된 홈 읽기를 다시 시작한다.
          unawaited(ref.read(provider.notifier).ensureHome());
        }
        final city = globalItineraryControllerProvider(tripId);
        if (ref.exists(city)) ref.read(city.notifier).applyScheduleMove(saved);
        return null;
      },
    );
  }

  Future<Result<void, Exception>> setWishlistVote({
    required String scheduleId,
    required String userId,
    required bool vote,
    bool toggleSameVote = false,
  }) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    if (viewer?.userId != userId) {
      return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
    }
    final result =
        toggleSameVote
            ? await _tripRepository.toggleScheduleVote(
              tripId: tripId,
              scheduleId: scheduleId,
              userId: userId,
              vote: vote,
            )
            : await _tripRepository.setScheduleVote(
              tripId: tripId,
              scheduleId: scheduleId,
              userId: userId,
              vote: vote,
            );

    if (result is Success<void, Exception> &&
        viewer == ref.read(currentWorkspaceViewerProvider)) {
      await ref
          .read(currentUserTripWorkspaceProvider(tripId).notifier)
          .refreshSections({WorkspaceSection.votes}, afterWrite: true);
    }

    return result;
  }

  Future<Result<void, Exception>> deleteSchedule(
    String scheduleId, {
    bool includePhotos = false,
  }) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    final result = await _tripRepository.deleteSchedule(scheduleId);
    if (result is Success<void, Exception> && viewer != null &&
        viewer == ref.read(currentWorkspaceViewerProvider)) {
      final status = ref.read(workspaceReadStatusProvider(tripId));
      await ref
          .read(currentUserTripWorkspaceProvider(tripId).notifier)
          .refreshSections({
            WorkspaceSection.schedules,
            WorkspaceSection.votes,
            if (includePhotos) WorkspaceSection.photos,
            if (status.loaded.contains(WorkspaceSection.expenses))
              WorkspaceSection.expenses,
          }, afterWrite: true);
    }
    return result;
  }

  Future<Result<void, Exception>> addSchedule({
    required String title,
    required String memo,
    required String startAt,
    required int sortOrder,
    required String status,
    String? placeName,
    String? placeAddress,
    double? placeLat,
    double? placeLng,
    String? placeCategory,
    String? placeMemo,
    String category = '',
  }) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    // 순서는 목록이 바뀌면 달라지므로 넣지 않는다.
    final attempt = jsonEncode([
      viewer?.userId, title, memo, startAt, status, category,
      placeName, placeAddress, placeLat, placeLng, placeCategory, placeMemo,
    ]);
    final ids = _unanswered[attempt] ??= (
      scheduleId: const Uuid().v4(),
      placeId: const Uuid().v4(),
    );
    try {
      String? placeId;
      if (placeName != null &&
          placeAddress != null &&
          placeLat != null &&
          placeLng != null &&
          placeCategory != null) {
        final placeResult = await _tripRepository.createPlace(
          placeId: ids.placeId,
          tripId: tripId,
          name: placeName,
          address: placeAddress,
          lat: placeLat,
          lng: placeLng,
          category: placeCategory,
          memo: placeMemo ?? '',
        );

        if (placeResult is Failure<String, Exception>) {
          return Result.failure(placeResult.exception);
        }
        placeId = (placeResult as Success<String, Exception>).value;
      }

      if (viewer == null || viewer != ref.read(currentWorkspaceViewerProvider)) {
        return Result.failure(Exception('로그인 사용자가 변경됐어요.'));
      }
      final result = await _tripRepository.createSchedule(
        scheduleId: ids.scheduleId,
        tripId: tripId,
        title: title,
        description: jsonEncode({
          'memo': memo,
          'links': [],
          'category': category,
        }),
        startAt: startAt,
        sortOrder: sortOrder,
        status: status,
        placeId: placeId,
      );
      if (result is Success<void, Exception>) _unanswered.remove(attempt);

      if (result is Success<void, Exception> &&
          viewer == ref.read(currentWorkspaceViewerProvider)) {
        await ref
            .read(currentUserTripWorkspaceProvider(tripId).notifier)
            .refreshSections({
              WorkspaceSection.schedules,
              if (placeId != null) WorkspaceSection.places,
            }, afterWrite: true);
      }
      return result;
    } catch (e) {
      return Result.failure(Exception('일정 추가 중 오류 발생: $e'));
    }
  }
}

int compareSchedules(ScheduleItem left, ScheduleItem right) {
  final day = scheduleDateKey(left).compareTo(scheduleDateKey(right));
  if (day != 0) return day;
  final order = left.sortOrder.compareTo(right.sortOrder);
  return order != 0 ? order : left.id.compareTo(right.id);
}

// Riverpod NotifierProvider.family 정의
final tripScheduleViewModelProvider =
    NotifierProvider.family<TripScheduleViewModel, List<ScheduleItem>, String>(
      TripScheduleViewModel.new,
    );

// Workspace identity slice used by schedule filtering providers.
// Rebuilds only when workspace.schedules, workspace.scheduleVotes, or
// trip.startDate reference changes.
final _workspaceScheduleIdentityProvider = Provider.family<
  ({List<ScheduleItem> schedules, List<ScheduleVote> votes, String startDate}),
  String
>((ref, tripId) {
  return ref.watch(
        currentUserTripWorkspaceProvider(tripId).select((state) {
          return state.whenOrNull(
            success:
                (workspace) => (
                  schedules: workspace.schedules,
                  votes: workspace.scheduleVotes,
                  startDate: workspace.trip.startDate,
                ),
          );
        }),
      ) ??
      (
        schedules: const <ScheduleItem>[],
        votes: const <ScheduleVote>[],
        startDate: '',
      );
});

// 특정 일차의 스케줄을 가져오는 정렬 프로바이더
final daySchedulesProvider = Provider.family<
  List<ScheduleItem>,
  ({String tripId, String dayKey})
>((ref, arg) {
  final identity = ref.watch(_workspaceScheduleIdentityProvider(arg.tripId));
  return identity.schedules
      .where((item) => item.status == 'confirmed')
      .where((item) => scheduleDateKey(item, identity.startDate) == arg.dayKey)
      .toList()
    ..sort(compareSchedules);
});

// 위시리스트 스케줄을 가져와 득표순으로 정렬하는 프로바이더
final wishlistSchedulesProvider = Provider.family<List<ScheduleItem>, String>((
  ref,
  tripId,
) {
  final identity = ref.watch(_workspaceScheduleIdentityProvider(tripId));
  final candidates =
      identity.schedules.where((s) => s.status == 'wishlist').toList();

  final yesVotes = <String, int>{};
  for (final vote in identity.votes) {
    if (vote.vote) {
      yesVotes[vote.scheduleId] = (yesVotes[vote.scheduleId] ?? 0) + 1;
    }
  }

  candidates.sort(
    (l, r) => (yesVotes[r.id] ?? 0).compareTo(yesVotes[l.id] ?? 0),
  );
  return candidates;
});
