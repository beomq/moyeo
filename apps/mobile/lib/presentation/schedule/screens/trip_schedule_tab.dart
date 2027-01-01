import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_add_row.dart';
import '../../../../core/util/place_clock.dart';
import '../../../../core/util/result.dart';
import '../../../../core/util/trip_timing.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart'
    show placeClockProvider;
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart'
    show scheduleClockProvider;
import 'package:moyeo/presentation/schedule/widgets/add_schedule_dialog.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_header.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_list_view.dart';
import 'package:moyeo/presentation/schedule/widgets/delete_schedule_dialog.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:moyeo/presentation/workspace/screens/workspace_tab_stack.dart';
import 'package:moyeo/presentation/global_itinerary/screens/global_itinerary_screen.dart';

TripMember? scheduleMember(TripWorkspace workspace, String? userId) {
  // 목록용 메모는 갱신 전 자료일 수 있다. 같은 ID는 마지막 값이 우선한다.
  for (final member in workspace.members.reversed) {
    if (member.id == userId) return member;
  }
  return null;
}

bool canManageSchedule(TripMember? member) =>
    member?.role == 'owner' || member?.role == 'editor';

abstract final class ScheduleAddRow {
  static Widget? forWorkspace(
    TripWorkspace workspace,
    String? userId,
    GlobalKey<TripScheduleTabState> tab,
  ) {
    if (!canManageSchedule(scheduleMember(workspace, userId))) return null;
    return WorkspaceAddRow(
      label: '일정 추가',
      onAdd: () => tab.currentState?.openAddSchedule(),
    );
  }
}

class TripScheduleTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripScheduleTab({super.key, required this.workspace});

  @override
  ConsumerState<TripScheduleTab> createState() => TripScheduleTabState();
}

class TripScheduleTabState extends ConsumerState<TripScheduleTab> {
  String? get _currentUserId => ref.read(currentUserProvider)?.id;
  late String _selectedDate;
  bool _visitedCityView = false;

  /// 날짜를 직접 골랐다. 그 뒤로는 늦게 읽은 도시 때문에 옮기지 않는다.
  bool _picked = false;
  bool _isOpeningReorder = false;
  bool _showCityView = false;

  @override
  void initState() {
    super.initState();
    final days = getTripDays(
      widget.workspace.trip.startDate,
      widget.workspace.trip.endDate,
    );
    _selectedDate = _initialDateSelection(days, widget.workspace.schedules);
    _initSchedules();
  }

  @override
  void didUpdateWidget(covariant TripScheduleTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace != widget.workspace) {
      final days = getTripDays(
        widget.workspace.trip.startDate,
        widget.workspace.trip.endDate,
      );
      final validDates = days.map(dateKey).toSet();
      if (widget.workspace.schedules.any(
        (item) => scheduleOutsideTrip(item, widget.workspace.trip),
      )) {
        validDates.add(outsideScheduleDateKey);
      }
      if (_selectedDate != 'wishlist' &&
          _selectedDate != undatedScheduleDateKey &&
          !validDates.contains(_selectedDate)) {
        _selectedDate = _initialDateSelection(days, widget.workspace.schedules);
      }
      if (oldWidget.workspace.schedules != widget.workspace.schedules) {
        _initSchedules();
      }
    }
  }

  String _initialDateSelection(
    List<DateTime> days,
    List<ScheduleItem> schedules,
  ) {
    if (days.isNotEmpty) {
      final now = ref.read(scheduleClockProvider)();
      final clock =
          ref.read(placeClockProvider(widget.workspace.trip.id)).valueOrNull;
      // 떠나는 날에는 홈처럼 휴대폰의 날짜를 따른다.
      final leaving =
          dayIn(null, now) == calendarDay(widget.workspace.trip.startDate);
      return initialTripDateKey(
        days,
        leaving ? now : clock?.today(now) ?? now,
      );
    }
    if (schedules.any(
      (schedule) =>
          schedule.status == 'confirmed' && scheduleIsUndated(schedule),
    )) {
      return undatedScheduleDateKey;
    }
    return 'wishlist';
  }

  /// 적힌 시각이 이 휴대폰의 시계와 다르게 읽히는 일정이 있는지.
  bool _elsewhere(List<ScheduleItem> schedules) {
    final clock =
        ref.watch(placeClockProvider(widget.workspace.trip.id)).valueOrNull;
    if (clock == null) return false;
    final now = ref.watch(scheduleClockProvider)();
    return schedules.any((item) {
      final day = calendarDay(scheduleDateKey(item));
      return day != null &&
          scheduleHasTime(item) &&
          clock.elsewhere(
            item,
            day,
            now,
            tripStart: calendarDay(widget.workspace.trip.startDate),
          );
    });
  }

  void _openReorderScreen() {
    if (_isOpeningReorder) return;
    _isOpeningReorder = true;

    context
        .push(
          '/trips/${widget.workspace.trip.id}/schedule/reorder?startDate=${widget.workspace.trip.startDate}&endDate=${widget.workspace.trip.endDate}',
        )
        .whenComplete(() => _isOpeningReorder = false);
  }

  void _initSchedules() {
    Future.microtask(() {
      if (!mounted) return;
      ref
          .read(
            tripScheduleViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .initialize(widget.workspace.schedules);
    });
  }

  bool _openingAdd = false;

  Future<void> openAddSchedule() async {
    if (_openingAdd || !canManageSchedule(_currentMember)) return;
    _openingAdd = true;
    try {
      await showDialog<void>(
        context: context,
        useRootNavigator: true,
        builder:
            (context) => AddScheduleDialog(
              tripId: widget.workspace.trip.id,
              initialDay:
                  _selectedDate == outsideScheduleDateKey
                      ? widget.workspace.trip.startDate
                      : _selectedDate,
            ),
      );
    } finally {
      _openingAdd = false;
    }
  }

  void _selectView(bool showCityView) {
    if (_showCityView == showCityView) return;
    setState(() {
      _showCityView = showCityView;
      if (showCityView) _visitedCityView = true;
    });
    if (!showCityView) {
      ref
          .read(
            currentUserTripWorkspaceProvider(widget.workspace.trip.id).notifier,
          )
          .refreshSections({
            WorkspaceSection.schedules,
            WorkspaceSection.votes,
          });
    }
  }

  TripMember? get _currentMember =>
      scheduleMember(widget.workspace, _currentUserId);

  Future<void> _openPersonalDates() async {
    await context.push(
      '/trips/${Uri.encodeComponent(widget.workspace.trip.id)}/attendance',
    );
  }

  Future<void> _voteOnWishlistPlace(String scheduleId, bool vote) async {
    final userId = _currentUserId;
    if (userId == null) return;

    try {
      final result = await ref
          .read(
            tripScheduleViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .setWishlistVote(
            scheduleId: scheduleId,
            userId: userId,
            vote: vote,
            // 보이는 내 표를 다시 누를 때만 거둔다. 저장본에 없던 표가 서버에
            // 있어도 반대로 지워지지 않는다.
            toggleSameVote: widget.workspace.scheduleVotes.any(
              (mine) =>
                  mine.scheduleId == scheduleId &&
                  mine.userId == userId &&
                  mine.vote == vote,
            ),
          );

      if (result is Failure && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('투표를 저장하지 못했어요. 잠시 후 다시 시도해 주세요.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('투표를 저장하지 못했어요. 잠시 후 다시 시도해 주세요.')),
        );
      }
    }
  }

  Future<bool> _confirmDelete(String title) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => DeleteScheduleDialog(title: title),
    );
    return result == true;
  }

  Future<void> _deleteSchedule(ScheduleItem item) async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    final confirmed = await _confirmDelete(item.title);
    if (!mounted ||
        !confirmed ||
        ref.read(currentWorkspaceViewerProvider) != viewer) {
      return;
    }

    try {
      final result = await ref
          .read(
            tripScheduleViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .deleteSchedule(
            item.id,
            includePhotos:
                ref
                    .read(workspaceReadStatusProvider(widget.workspace.trip.id))
                    .photosLoaded,
          );

      if (result is Failure && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('일정을 삭제하지 못했어요. 잠시 후 다시 시도해 주세요.')),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('일정을 삭제하지 못했어요. 잠시 후 다시 시도해 주세요.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final days = getTripDays(
      widget.workspace.trip.startDate,
      widget.workspace.trip.endDate,
    );
    ref.listen(placeClockProvider(widget.workspace.trip.id), (before, after) {
      if (_picked || before?.hasValue == true || !after.hasValue) return;
      setState(
        () =>
            _selectedDate = _initialDateSelection(
              days,
              widget.workspace.schedules,
            ),
      );
    });
    final outside =
        widget.workspace.schedules
            .where((item) => scheduleOutsideTrip(item, widget.workspace.trip))
            .toList();
    final isWishlistSelected = _selectedDate == 'wishlist';
    final selectedSchedules =
        isWishlistSelected
            ? ref.watch(wishlistSchedulesProvider(widget.workspace.trip.id))
            : _selectedDate == outsideScheduleDateKey
            ? (outside..sort(compareSchedules))
            : ref.watch(
              daySchedulesProvider((
                tripId: widget.workspace.trip.id,
                dayKey: _selectedDate,
              )),
            );
    final memo =
        ref.watch(currentUserWorkspaceMemoProvider(widget.workspace.trip.id)) ??
        WorkspaceMemo(widget.workspace);
    final userId = ref.watch(currentUserProvider.select((user) => user?.id));
    final member = scheduleMember(widget.workspace, userId);
    final canManage = canManageSchedule(member);
    final canManageParticipation =
        member?.status == 'accepted' || member?.status == 'active';
    return Material(
      color: colors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: colors.surface,
            child: WorkspaceContent(
              child: ScheduleViewToggle(
                showCityView: _showCityView,
                onChanged: _selectView,
                onOpenReorder: canManage ? _openReorderScreen : null,
                onManageParticipation:
                    !canManage && canManageParticipation
                        ? _openPersonalDates
                        : null,
              ),
            ),
          ),
          Expanded(
            child: WorkspaceContent(
              child: WorkspaceTabStack(
                index: _showCityView ? 1 : 0,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ScheduleDateSelector(
                        days: days,
                        selectedDate: _selectedDate,
                        showOutside: outside.isNotEmpty,
                        showUndated: widget.workspace.schedules.any(
                          (schedule) =>
                              schedule.status == 'confirmed' &&
                              scheduleIsUndated(schedule),
                        ),
                        onSelect:
                            (day) => setState(() {
                              _picked = true;
                              _selectedDate = day;
                            }),
                      ),
                      if (!isWishlistSelected &&
                          _elsewhere(selectedSchedules))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.s20,
                            AppSpacing.s4,
                            AppSpacing.s20,
                            AppSpacing.s8,
                          ),
                          child: Text(
                            '시각은 현지 시각이에요.',
                            style: AppTextStyles.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      Expanded(
                        child: ScheduleListView(
                          memo: memo,
                          selectedSchedules: selectedSchedules,
                          isWishlistSelected: isWishlistSelected,
                          selectedDate: _selectedDate,
                          isViewer: !canManage,
                          currentUserId: userId,
                          onDeleteSchedule: _deleteSchedule,
                          onVoteOnWishlistPlace: _voteOnWishlistPlace,
                        ),
                      ),
                    ],
                  ),
                  if (_visitedCityView)
                    GlobalItineraryScreen(
                      tripId: widget.workspace.trip.id,
                      embedded: true,
                    )
                  else
                    const SizedBox.shrink(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
