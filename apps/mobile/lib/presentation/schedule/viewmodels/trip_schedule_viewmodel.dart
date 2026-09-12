import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/data/providers/itinerary_provider.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';

class TripScheduleViewModel extends FamilyNotifier<List<ScheduleItem>, String> {
  late final TripRepository _tripRepository;

  @override
  List<ScheduleItem> build(String arg) {
    _tripRepository = sl<TripRepository>();
    return [];
  }

  String get tripId => arg;

  // 일정 데이터 초기 주입
  void initialize(List<ScheduleItem> schedules) {
    final sorted = List<ScheduleItem>.from(schedules)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    state = sorted;
  }

  // 편집 모드의 단일 평면 리스트(ReorderableListView)에서 항목을 이동한다.
  // 날짜 간 이동을 포함한다 — 삽입 위치의 이웃 날짜를 따라 start_at의 날짜
  // 부분만 교체하고 시간/오프셋은 유지한다. (낙관적 업데이트 + DB 동기화)
  Future<void> reorderFlat(
    int oldIndex,
    int newIndex,
    String tripStartDate,
  ) async {
    final allList = List<ScheduleItem>.from(state);

    // 1) UI와 동일 기준으로 평면 리스트 재계산:
    //    confirmed 항목을 (scheduleDateKey, sortOrder)순으로 정렬.
    final flatList =
        allList.where((s) => s.status == 'confirmed').toList()..sort((a, b) {
          final keyCompare = scheduleDateKey(
            a,
            tripStartDate,
          ).compareTo(scheduleDateKey(b, tripStartDate));
          if (keyCompare != 0) return keyCompare;
          return a.sortOrder.compareTo(b.sortOrder);
        });

    // 2) ReorderableListView 인덱스 보정
    var adjustedNewIndex = newIndex;
    if (oldIndex < adjustedNewIndex) adjustedNewIndex -= 1;

    if (oldIndex < 0 ||
        oldIndex >= flatList.length ||
        adjustedNewIndex < 0 ||
        adjustedNewIndex >= flatList.length) {
      return;
    }

    // 3) oldIndex 제거 → adjustedNewIndex 삽입
    final moved = flatList.removeAt(oldIndex);
    flatList.insert(adjustedNewIndex, moved);

    // 4) 이동 항목의 새 날짜 결정:
    //    삽입 위치 바로 앞 항목의 날짜(없으면 바로 뒤, 둘 다 없으면 여행 첫날).
    final fallbackDateKey = _firstTripDateKey(tripStartDate);
    String newDateKey;
    if (adjustedNewIndex - 1 >= 0) {
      newDateKey = scheduleDateKey(
        flatList[adjustedNewIndex - 1],
        tripStartDate,
      );
    } else if (adjustedNewIndex + 1 < flatList.length) {
      newDateKey = scheduleDateKey(
        flatList[adjustedNewIndex + 1],
        tripStartDate,
      );
    } else {
      newDateKey = fallbackDateKey;
    }

    // Undated/date transitions require an explicit stop and timezone choice.
    if (scheduleIsUndated(moved) != (newDateKey == undatedScheduleDateKey)) {
      return;
    }
    final newStartAt = _replaceDate(moved.startAt, newDateKey);
    final movedUpdated = moved.copyWith(
      startAt: newStartAt,
      localStartDate: moved.localStartDate == null ? null : newDateKey,
    );
    flatList[adjustedNewIndex] = movedUpdated;

    // 6) 평면 리스트를 (날짜, 위치)순으로 다시 정렬한 뒤,
    //    날짜별로 sort_order를 1부터 재할당.
    final Map<String, int> dayCounters = {};
    final Map<String, int> newOrders = {};
    for (final item in flatList) {
      final key = scheduleDateKey(item, tripStartDate);
      final next = (dayCounters[key] ?? 0) + 1;
      dayCounters[key] = next;
      newOrders[item.id] = next;
    }

    // 7) 로컬 전체 리스트에 sort_order와 civil date를 반영
    final updatedAllList =
        allList.map((item) {
          if (item.id == movedUpdated.id) {
            return item.copyWith(
              sortOrder: newOrders[item.id]!,
              startAt: newStartAt,
              localStartDate: moved.localStartDate == null ? null : newDateKey,
            );
          }
          if (newOrders.containsKey(item.id)) {
            return item.copyWith(sortOrder: newOrders[item.id]!);
          }
          return item;
        }).toList();

    // 8) 즉시 로컬 상태 갱신 (낙관적 업데이트)
    state = updatedAllList;

    // 9) 백그라운드 DB 갱신.
    //    성공 시에는 reload하지 않는다 — 전체 reload가 리스트를 리빌드시켜
    //    스크롤이 튕긴다. 실패 시에만 서버 상태로 원복한다.
    final dbUpdates =
        newOrders.entries
            .map((e) => {'id': e.key, 'sort_order': e.value})
            .toList();
    final orderResult = await _tripRepository.updateSchedulesOrder(dbUpdates);
    final startFailed = await _persistMovedDate(movedUpdated, newStartAt);

    final failed = orderResult is Failure || startFailed;
    if (failed) {
      ref
          .read(currentUserTripWorkspaceProvider(tripId).notifier)
          .loadWorkspace(tripId, includePhotos: false);
    }
  }

  // 특정 일정을 지정한 날짜의 지정한 위치로 이동한다.
  // 날짜 헤더가 항상 표시되어야 하는 경우(빈 날짜 포함)를 위해 사용한다.
  Future<void> reorderToDay({
    required String scheduleId,
    required String targetDayKey,
    required int targetPosition,
    required String tripStartDate,
  }) async {
    final allList = List<ScheduleItem>.from(state);

    final movedIndex = allList.indexWhere((s) => s.id == scheduleId);
    if (movedIndex < 0) return;
    final moved = allList[movedIndex];

    // Undated/date transitions require an explicit stop and timezone choice.
    if (scheduleIsUndated(moved) != (targetDayKey == undatedScheduleDateKey)) {
      return;
    }
    final newStartAt = _replaceDate(moved.startAt, targetDayKey);
    final movedUpdated = moved.copyWith(
      startAt: newStartAt,
      localStartDate: moved.localStartDate == null ? null : targetDayKey,
    );

    // 날짜별 스케줄 분리 (이동 항목 제외)
    final sourceDayKey = scheduleDateKey(moved, tripStartDate);
    final sourceDaySchedules =
        allList
            .where(
              (s) =>
                  s.status == 'confirmed' &&
                  s.id != scheduleId &&
                  scheduleDateKey(s, tripStartDate) == sourceDayKey,
            )
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final targetDaySchedules =
        allList
            .where(
              (s) =>
                  s.status == 'confirmed' &&
                  s.id != scheduleId &&
                  scheduleDateKey(s, tripStartDate) == targetDayKey,
            )
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final insertPos = targetPosition.clamp(0, targetDaySchedules.length);
    targetDaySchedules.insert(insertPos, movedUpdated);

    // sort_order 재할당
    final newOrders = <String, int>{};
    for (var i = 0; i < sourceDaySchedules.length; i++) {
      newOrders[sourceDaySchedules[i].id] = i + 1;
    }
    for (var i = 0; i < targetDaySchedules.length; i++) {
      newOrders[targetDaySchedules[i].id] = i + 1;
    }

    final updatedAllList =
        allList.map((item) {
          if (item.id == movedUpdated.id) {
            return item.copyWith(
              sortOrder: newOrders[item.id]!,
              startAt: newStartAt,
              localStartDate:
                  moved.localStartDate == null ? null : targetDayKey,
            );
          }
          if (newOrders.containsKey(item.id)) {
            return item.copyWith(sortOrder: newOrders[item.id]!);
          }
          return item;
        }).toList();

    state = updatedAllList;

    final dbUpdates =
        newOrders.entries
            .map((e) => {'id': e.key, 'sort_order': e.value})
            .toList();
    final orderResult = await _tripRepository.updateSchedulesOrder(dbUpdates);
    final startFailed = await _persistMovedDate(movedUpdated, newStartAt);

    final failed = orderResult is Failure || startFailed;
    if (failed) {
      ref
          .read(currentUserTripWorkspaceProvider(tripId).notifier)
          .loadWorkspace(tripId, includePhotos: false);
    }
  }

  // 특정 날짜 내에서만 순서를 변경한다.
  Future<void> reorderSchedulesInDay(
    String dayKey,
    int oldIndex,
    int newIndex,
    String tripStartDate,
  ) async {
    final allList = List<ScheduleItem>.from(state);
    final daySchedules =
        allList
            .where(
              (s) =>
                  s.status == 'confirmed' &&
                  scheduleDateKey(s, tripStartDate) == dayKey,
            )
            .toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    var adjustedNewIndex = newIndex;
    if (oldIndex < adjustedNewIndex) adjustedNewIndex -= 1;

    if (oldIndex < 0 ||
        oldIndex >= daySchedules.length ||
        adjustedNewIndex < 0 ||
        adjustedNewIndex >= daySchedules.length) {
      return;
    }

    final moved = daySchedules.removeAt(oldIndex);
    daySchedules.insert(adjustedNewIndex, moved);

    final newOrders = <String, int>{};
    for (var i = 0; i < daySchedules.length; i++) {
      newOrders[daySchedules[i].id] = i + 1;
    }

    state =
        allList.map((item) {
          if (newOrders.containsKey(item.id)) {
            return item.copyWith(sortOrder: newOrders[item.id]!);
          }
          return item;
        }).toList();

    final dbUpdates =
        newOrders.entries
            .map((e) => {'id': e.key, 'sort_order': e.value})
            .toList();
    final orderResult = await _tripRepository.updateSchedulesOrder(dbUpdates);

    if (orderResult is Failure) {
      await ref
          .read(currentUserTripWorkspaceProvider(tripId).notifier)
          .loadWorkspace(tripId, includePhotos: false);
    }
  }

  Future<Result<void, Exception>> setWishlistVote({
    required String scheduleId,
    required String userId,
    required bool vote,
    bool toggleSameVote = false,
  }) async {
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

    if (result is Success<void, Exception>) {
      await ref
          .read(currentUserTripWorkspaceProvider(tripId).notifier)
          .loadWorkspace(tripId);
    }

    return result;
  }

  Future<Result<void, Exception>> deleteSchedule(
    String scheduleId, {
    bool includePhotos = false,
  }) async {
    final result = await _tripRepository.deleteSchedule(scheduleId);
    if (result is Success<void, Exception>) {
      await ref
          .read(currentUserTripWorkspaceProvider(tripId).notifier)
          .loadWorkspace(tripId, includePhotos: includePhotos);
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
    try {
      String? placeId;
      if (placeName != null &&
          placeAddress != null &&
          placeLat != null &&
          placeLng != null &&
          placeCategory != null) {
        final placeResult = await _tripRepository.createPlace(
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

      final result = await _tripRepository.createSchedule(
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

      if (result is Success<void, Exception>) {
        await ref
            .read(currentUserTripWorkspaceProvider(tripId).notifier)
            .loadWorkspace(tripId);
      }
      return result;
    } catch (e) {
      return Result.failure(Exception('일정 추가 중 오류 발생: $e'));
    }
  }

  // 여행 첫날의 날짜 키(YYYY-MM-DD) — 이웃이 없을 때의 fallback.
  String _firstTripDateKey(String tripStartDate) {
    try {
      final start = DateTime.parse(tripStartDate);
      final month = start.month.toString().padLeft(2, '0');
      final day = start.day.toString().padLeft(2, '0');
      return '${start.year}-$month-$day';
    } catch (_) {
      if (tripStartDate.length >= 10) return tripStartDate.substring(0, 10);
      return tripStartDate;
    }
  }

  // start_at의 날짜 부분만 newDateKey로 교체하고 시간(HH:MM:SS)·오프셋은 유지한다.
  // 형식: "YYYY-MM-DDTHH:MM:SS+09:00"
  String? _replaceDate(String? startAt, String newDateKey) {
    if (startAt == null || newDateKey == undatedScheduleDateKey) return startAt;
    if (startAt.length >= 10) {
      return '$newDateKey${startAt.substring(10)}';
    }
    return startAt;
  }

  Future<bool> _persistMovedDate(
    ScheduleItem moved,
    String? legacyStartAt,
  ) async {
    if (moved.localStartDate != null) {
      final result = await ref
          .read(itineraryProvider)
          .saveScheduleContext(
            scheduleId: moved.id,
            tripId: moved.tripId,
            stopId: moved.stopId,
            departureStopId: moved.departureStopId,
            arrivalStopId: moved.arrivalStopId,
            localStartDate: moved.localStartDate,
            localStartTime: moved.localStartTime,
            timezone: moved.timezone,
            localEndDate: moved.localEndDate,
            localEndTime: moved.localEndTime,
            endTimezone: moved.endTimezone,
            status: moved.status,
          );
      return result is Failure;
    }
    if (legacyStartAt == null) return false;
    final result = await _tripRepository.updateScheduleStartAt(
      moved.id,
      legacyStartAt,
    );
    return result is Failure;
  }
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
    ..sort((left, right) => left.sortOrder.compareTo(right.sortOrder));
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
