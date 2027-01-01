import 'package:moyeo/core/theme/press_mark.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/data/models/global_schedule.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/common_widgets/app_chip.dart';
import 'package:moyeo/presentation/common_widgets/app_empty_state.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/global_itinerary/widgets/contextual_place_search_sheet.dart';
import 'package:moyeo/presentation/global_itinerary/widgets/itinerary_selection_sheet.dart';
import 'package:moyeo/presentation/global_itinerary/widgets/schedule_context_editor.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart'
    show placeCategoryLabel;
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:uuid/uuid.dart';

/// Canonical multi-stop itinerary. It can be used as a route or embedded in
/// the existing schedule tab without changing that tab's public signature.
class GlobalItineraryScreen extends ConsumerStatefulWidget {
  const GlobalItineraryScreen({
    super.key,
    required this.tripId,
    this.embedded = false,
    this.onBackRequested,
    this.isBackPending = false,
    this.backError,
  });

  final String tripId;
  final bool embedded;
  final VoidCallback? onBackRequested;
  final bool isBackPending;
  final String? backError;

  @override
  ConsumerState<GlobalItineraryScreen> createState() =>
      _GlobalItineraryScreenState();
}

class _EditAccessChanged implements Exception {
  const _EditAccessChanged();

  @override
  String toString() => '편집 권한이 바뀌었어요. 창을 닫고 일정을 다시 확인해 주세요.';
}

class _GlobalItineraryScreenState extends ConsumerState<GlobalItineraryScreen> {
  // 창을 열고 저장하기 사이에 여행, 계정 또는 역할이 바뀔 수 있다.
  (String, String)? get _editor {
    if (!mounted) return null;
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null) return null;
    final workspace = ref
        .read(currentUserTripWorkspaceProvider(widget.tripId))
        .whenOrNull(success: (value) => value);
    if (workspace == null || workspace.trip.id != widget.tripId) return null;
    for (final member in workspace.members.reversed) {
      if (member.id == userId) {
        final joined = member.status == 'accepted' || member.status == 'active';
        final edits = member.role == 'owner' || member.role == 'editor';
        return joined && edits ? (widget.tripId, userId) : null;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(currentUserProvider);
    ref.watch(currentUserTripWorkspaceProvider(widget.tripId));
    final state = ref.watch(globalItineraryControllerProvider(widget.tripId));
    final body = _body(state);
    if (widget.embedded) {
      return Material(
        color: context.colors.background,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _embeddedHeader(state),
            if (widget.backError != null)
              MaterialBanner(
                content: Text(widget.backError!),
                actions: [
                  TextButton(
                    onPressed:
                        widget.isBackPending ? null : widget.onBackRequested,
                    child: const Text('다시 시도'),
                  ),
                ],
              ),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('전체 일정'),
        actions: [
          IconButton(
            style: const ButtonStyle().withPressMark(context),
            tooltip: '장소 검색',
            onPressed:
                state.stops.isEmpty
                    ? null
                    : () => _openPlaceSearch(state.stops),
            icon: const Icon(Icons.search),
          ),
        ],
      ),
      body: WorkspaceContent(child: body),
    );
  }

  Widget _body(GlobalItineraryState state) {
    final canEdit = _editor != null;
    if (state.isLoading && state.schedules.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.error != null && state.schedules.isEmpty) {
      return AppErrorState(
        message: '일정을 불러오지 못했어요.\n${state.error}',
        onRetry:
            () =>
                ref
                    .read(
                      globalItineraryControllerProvider(widget.tripId).notifier,
                    )
                    .load(),
      );
    }

    final schedules =
        state.schedules
            .where((schedule) => _matchesFilters(state, schedule))
            .toList()
          ..sort(_compareSchedule);
    final categories = <String>{
      for (final schedule in state.schedules) _categoryOf(schedule),
    }..remove('');

    return Material(
      color: context.colors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.error != null)
            MaterialBanner(
              content: Text('일부 작업을 완료하지 못했어요: ${state.error}'),
              actions: [
                TextButton(
                  onPressed:
                      () =>
                          ref
                              .read(
                                globalItineraryControllerProvider(
                                  widget.tripId,
                                ).notifier,
                              )
                              .load(),
                  child: const Text('일정 다시 불러오기'),
                ),
              ],
            ),
          _filters(state, categories.toList()..sort()),
          Expanded(
            child:
                schedules.isEmpty
                    ? AppEmptyState(
                      icon: Icons.event_note_outlined,
                      title:
                          state.schedules.isEmpty
                              ? '등록된 일정이 없어요'
                              : '이 조건에 맞는 일정이 없어요',
                      subtitle:
                          state.schedules.isEmpty
                              ? null
                              : '범위와 장소 종류 필터를 따로 바꿔보세요.',
                    )
                    : RefreshIndicator(
                      onRefresh:
                          () =>
                              ref
                                  .read(
                                    globalItineraryControllerProvider(
                                      widget.tripId,
                                    ).notifier,
                                  )
                                  .load(),
                      child: ListView.builder(
                        padding: EdgeInsets.fromLTRB(
                          AppSpacing.s24,
                          AppSpacing.s8,
                          AppSpacing.s24,
                          widget.embedded || !canEdit
                              ? AppSpacing.s24
                              : AppSpacing.s24 * 4,
                        ),
                        itemCount: schedules.length,
                        itemBuilder: (context, index) {
                          final schedule = schedules[index];
                          final previous =
                              index == 0 ? null : schedules[index - 1];
                          final showDate =
                              previous == null ||
                              previous.localStartDate !=
                                  schedule.localStartDate;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (showDate) ...[
                                if (index > 0) Gaps.h16,
                                Text(
                                  schedule.localStartDate ?? '날짜 미정',
                                  key: ValueKey(
                                    schedule.localStartDate ??
                                        'undated-heading',
                                  ),
                                  style: AppTextStyles.titleMedium.copyWith(
                                    color: context.colors.textPrimary,
                                  ),
                                ),
                                Gaps.h8,
                              ],
                              _ScheduleCard(
                                schedule: schedule,
                                stops: state.stops,
                                canEdit: canEdit,
                                onOpen:
                                    () => context.push(
                                      '/trips/${widget.tripId}/schedule/${schedule.id}',
                                    ),
                                onEdit:
                                    () => _openEditor(schedule, state.stops),
                              ),
                              Gaps.h12,
                            ],
                          );
                        },
                      ),
                    ),
          ),
        ],
      ),
    );
  }

  Widget _embeddedHeader(GlobalItineraryState state) => Material(
    color: context.colors.surface,
    child: SizedBox(
      height: AppSpacing.s24 * 2 + AppSpacing.s4,
      child: Row(
        children: [
          if (widget.onBackRequested != null)
            IconButton(
              key: const Key('return-to-day-schedule'),
              tooltip: '일별 일정으로 돌아가기',
              onPressed: widget.isBackPending ? null : widget.onBackRequested,
              icon:
                  widget.isBackPending
                      ? const SizedBox.square(
                        key: Key('return-to-day-schedule-progress'),
                        dimension: AppSpacing.s20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                      : const Icon(Icons.arrow_back),
            )
          else
            Gaps.w16,
          Expanded(
            child: Text(
              '여행 전체 흐름',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.titleMedium.copyWith(
                color: context.colors.textPrimary,
              ),
            ),
          ),
          IconButton(
            tooltip: '장소 검색',
            onPressed:
                state.stops.isEmpty
                    ? null
                    : () => _openPlaceSearch(state.stops),
            icon: const Icon(Icons.search),
          ),
          Gaps.w4,
        ],
      ),
    ),
  );

  Widget _filters(GlobalItineraryState state, List<String> categories) =>
      DecoratedBox(
        key: const Key('global-itinerary-filters'),
        decoration: BoxDecoration(
          color: context.colors.surface,
          border: Border(bottom: BorderSide(color: context.colors.border)),
        ),
        child: Row(
          children: [
            Expanded(child: _scopeFilters(state, state.stops)),
            Gaps.w4,
            _categoryFilter(state, categories),
            Gaps.w8,
          ],
        ),
      );

  Widget _scopeFilters(
    GlobalItineraryState state,
    List<TripStop> stops,
  ) => SizedBox(
    height: AppChip.minInteractiveSize,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: AppSpacing.h16,
      children: [
        AppChip(
          label: '전체 일정',
          compact: true,
          selected: state.scope == 'all',
          onTap:
              () => ref
                  .read(
                    globalItineraryControllerProvider(widget.tripId).notifier,
                  )
                  .selectScope('all'),
        ),
        Gaps.w4,
        for (final stop in stops) ...[
          AppChip(
            label: _stopLabel(stop),
            compact: true,
            selected: state.scope == stop.id,
            onTap:
                () => ref
                    .read(
                      globalItineraryControllerProvider(widget.tripId).notifier,
                    )
                    .selectScope(stop.id),
          ),
          Gaps.w4,
        ],
        AppChip(
          label: '이동·공통',
          compact: true,
          selected: state.scope == 'movement',
          onTap:
              () => ref
                  .read(
                    globalItineraryControllerProvider(widget.tripId).notifier,
                  )
                  .selectScope('movement'),
        ),
        Gaps.w4,
        AppChip(
          label: '미배정',
          compact: true,
          selected: state.scope == 'unassigned',
          onTap:
              () => ref
                  .read(
                    globalItineraryControllerProvider(widget.tripId).notifier,
                  )
                  .selectScope('unassigned'),
        ),
      ],
    ),
  );

  Widget _categoryFilter(GlobalItineraryState state, List<String> categories) {
    final label =
        state.category == 'all' ? '모든 종류' : _categoryLabel(state.category);
    return Semantics(
      button: true,
      label: '장소 종류 필터, 현재 $label',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: AppChip.minInteractiveSize,
          maxWidth: AppSpacing.s24 * 5,
        ),
        child: PressInk(
          key: const Key('global-itinerary-category-filter'),
          onTap: () => _selectCategory(state.category, categories),
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: AppDecorations.borderMedium,
            border: Border.all(color: context.colors.border),
          ),
          canRequestFocus: true,
          enableFeedback: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.tune,
                  size: AppSpacing.s16,
                  color: context.colors.textSecondary,
                ),
                Gaps.w6,
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.caption.copyWith(
                      color: context.colors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _selectCategory(
    String selectedCategory,
    List<String> categories,
  ) async {
    final selected = await showItinerarySelectionSheet<String>(
      context: context,
      title: '장소 종류 선택',
      selectedValue: selectedCategory,
      options: [
        const ItinerarySelectionOption(value: 'all', label: '모든 종류'),
        for (final category in categories)
          ItinerarySelectionOption(
            value: category,
            label: _categoryLabel(category),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    ref
        .read(globalItineraryControllerProvider(widget.tripId).notifier)
        .selectCategory(selected);
  }

  Future<void> _openPlaceSearch(List<TripStop> stops) async {
    final editor = _editor;
    final viewer = ref.read(currentWorkspaceViewerProvider);
    final drafts = <(String?, String?, String), WishlistDraft>{};
    Future<Result<void, Exception>> save(
      String title,
      GooglePlaceSearchResult? place,
      String? stopId,
    ) async {
      if (editor == null || editor != _editor ||
          viewer != ref.read(currentWorkspaceViewerProvider)) {
        return const Result.failure(_EditAccessChanged());
      }
      final key = (stopId, place?.provider, place?.providerPlaceId ?? title);
      final draft = drafts[key] ??= WishlistDraft(
        scheduleId: const Uuid().v4(),
        place: place,
        title: title,
        stopId: stopId,
      );
      return ref
          .read(globalItineraryControllerProvider(widget.tripId).notifier)
          .addWishlistPlace(draft);
    }

    await ContextualPlaceSearchSheet.show(
      context: context,
      tripId: widget.tripId,
      stops: stops,
      onPlaceSelected:
          editor == null
              ? null
              : (place, stopId) => save(place.name, place, stopId),
      onManualSave: editor == null ? null : (name, _) => save(name, null, null),
    );
  }

  Future<void> _openEditor(
    GlobalSchedule schedule,
    List<TripStop> stops,
  ) async {
    final editor = _editor;
    if (editor == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder:
          (sheetContext) => SafeArea(
            child: ScheduleContextEditor(
              schedule: schedule,
              stops: stops,
              isSaving:
                  ref
                      .read(globalItineraryControllerProvider(widget.tripId))
                      .isSaving,
              confirmingWishlist: schedule.status == 'wishlist',
              onSave: (value) async {
                if (editor != _editor) {
                  Navigator.pop(sheetContext);
                  ScaffoldMessenger.of(sheetContext).showSnackBar(
                    const SnackBar(content: Text('편집 권한이 바뀌어 일정을 저장하지 않았어요.')),
                  );
                  return;
                }
                final result = await ref
                    .read(
                      globalItineraryControllerProvider(widget.tripId).notifier,
                    )
                    .saveContext(value);
                result.when(
                  success: (_) {
                    if (sheetContext.mounted) Navigator.pop(sheetContext);
                  },
                  failure: (error) {
                    if (sheetContext.mounted) {
                      ScaffoldMessenger.of(sheetContext).showSnackBar(
                        SnackBar(content: Text('일정 저장 실패: $error')),
                      );
                    }
                  },
                );
              },
            ),
          ),
    );
  }

  bool _matchesFilters(GlobalItineraryState state, GlobalSchedule schedule) {
    final scopeMatches = switch (state.scope) {
      'all' => true,
      'movement' => schedule.isMovement,
      'unassigned' =>
        schedule.stopId == null &&
            schedule.departureStopId == null &&
            schedule.arrivalStopId == null,
      _ => schedule.stopId == state.scope,
    };
    return scopeMatches &&
        (state.category == 'all' || _categoryOf(schedule) == state.category);
  }

  static int _compareSchedule(GlobalSchedule left, GlobalSchedule right) {
    if (left.localStartDate == null && right.localStartDate != null) return 1;
    if (left.localStartDate != null && right.localStartDate == null) return -1;
    final date = (left.localStartDate ?? '').compareTo(
      right.localStartDate ?? '',
    );
    if (date != 0) return date;
    final time = (left.localStartTime ?? '').compareTo(
      right.localStartTime ?? '',
    );
    if (time != 0) return time;
    final order = left.sortOrder.compareTo(right.sortOrder);
    return order != 0 ? order : left.id.compareTo(right.id);
  }

  // 예전 일정에는 분류 코드 대신 '관광' 같은 이름이 들어 있다.
  static String _categoryLabel(String value) =>
      RegExp(r'[가-힣]').hasMatch(value) ? value : placeCategoryLabel(value);

  static String _categoryOf(GlobalSchedule schedule) {
    try {
      final value = jsonDecode(schedule.description ?? '');
      if (value is Map && value['category'] is String) {
        return value['category'] as String;
      }
    } catch (_) {}
    return '';
  }

  String _stopLabel(TripStop stop) =>
      stop.destination?.cityName ??
      stop.destination?.rawLabel ??
      stop.destination?.countryIso2 ??
      '구간 ${stop.position + 1}';
}

class _ScheduleCard extends StatelessWidget {
  const _ScheduleCard({
    required this.schedule,
    required this.stops,
    required this.canEdit,
    required this.onOpen,
    required this.onEdit,
  });

  final GlobalSchedule schedule;
  final List<TripStop> stops;
  final bool canEdit;
  final VoidCallback onOpen;
  final VoidCallback onEdit;

  String _label(String? id) {
    for (final stop in stops) {
      if (stop.id == id) {
        return stop.destination?.cityName ??
            stop.destination?.rawLabel ??
            stop.destination?.countryIso2 ??
            '구간 ${stop.position + 1}';
      }
    }
    return '미배정';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scope =
        schedule.isMovement
            ? '${_label(schedule.departureStopId)} → ${_label(schedule.arrivalStopId)}'
            : _label(schedule.stopId);
    final time =
        schedule.isUndated
            ? '날짜 미정'
            : schedule.isAllDay
            ? '종일'
            : ZonedScheduleTime.minutes(schedule.localStartTime) ?? '시간 미정';
    return AppCard(
      padding: AppSpacing.all16,
      onTap: onOpen,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: context.primaryTint.fill,
              borderRadius: AppDecorations.borderMedium,
            ),
            child: Icon(
              schedule.isMovement
                  ? Icons.directions_transit_outlined
                  : Icons.place_outlined,
              color: context.primaryTint.text,
            ),
          ),
          Gaps.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  schedule.title,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Gaps.h4,
                Text(
                  '$scope · $time',
                  style: AppTextStyles.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                if (schedule.status == 'wishlist') ...[
                  Gaps.h8,
                  AppChip(
                    label:
                        '후보 · 투표 ${schedule.votes.where((v) => v.vote).length}',
                    compact: true,
                  ),
                ],
              ],
            ),
          ),
          if (canEdit)
            IconButton(
              tooltip: schedule.status == 'wishlist' ? '일정으로 확정' : '일정 편집',
              onPressed: onEdit,
              icon: Icon(
                schedule.status == 'wishlist'
                    ? Icons.event_available_outlined
                    : Icons.edit_outlined,
              ),
            ),
        ],
      ),
    );
  }
}
