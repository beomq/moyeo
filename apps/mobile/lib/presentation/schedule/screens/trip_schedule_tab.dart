import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/layout/adaptive_layout.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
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
import 'package:moyeo/presentation/workspace/widgets/workspace_settings_sheet.dart';
import 'package:moyeo/presentation/global_itinerary/screens/global_itinerary_screen.dart';

class TripScheduleTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  // 단독 화면은 부모가 준 폭을 사용하고, 여행 탭 안에서만 다른 탭과 본문 폭을 맞춘다.
  final bool embedded;

  const TripScheduleTab({
    super.key,
    required this.workspace,
    this.embedded = false,
  });

  @override
  ConsumerState<TripScheduleTab> createState() => _TripScheduleTabState();
}

class _TripScheduleTabState extends ConsumerState<TripScheduleTab> {
  String? _currentUserId;
  late String _selectedDate;
  bool _visitedCityView = false;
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
    _currentUserId = ref.read(currentUserProvider)?.id;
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
      _currentUserId = ref.read(currentUserProvider)?.id;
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
      return initialTripDateKey(days, ref.read(scheduleClockProvider)());
    }
    if (schedules.any(
      (schedule) =>
          schedule.status == 'confirmed' && scheduleIsUndated(schedule),
    )) {
      return undatedScheduleDateKey;
    }
    return 'wishlist';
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

  void _showAddScheduleDialog() {
    showDialog(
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

  TripMember? get _currentMember {
    // 목록용 메모는 갱신 전 자료일 수 있다. 같은 ID는 기존 색인처럼 마지막 값이 우선한다.
    for (final member in widget.workspace.members.reversed) {
      if (member.id == _currentUserId) return member;
    }
    return null;
  }

  bool _canManageSharedSchedule(TripMember? member) =>
      member?.role == 'owner' || member?.role == 'editor';

  void _openTripManagement() {
    showWorkspaceSettingsDialog(
      context,
      ref,
      widget.workspace,
      _canManageSharedSchedule(_currentMember),
    );
  }

  Future<void> _openPersonalDates() async {
    await context.push(
      '/trips/${Uri.encodeComponent(widget.workspace.trip.id)}/attendance',
    );
  }

  Future<void> _voteOnWishlistPlace(String scheduleId, bool vote) async {
    if (_currentUserId == null) return;

    try {
      final result = await ref
          .read(
            tripScheduleViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .setWishlistVote(
            scheduleId: scheduleId,
            userId: _currentUserId!,
            vote: vote,
            toggleSameVote: true,
          );

      if (result is Failure && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('투표 처리 실패')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('투표 처리 오류: $e')));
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('일정 삭제 실패')));
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('일정 삭제 오류: $error')));
    }
  }

  Widget _content({required Widget child}) =>
      widget.embedded ? WorkspaceContent(child: child) : child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final days = getTripDays(
      widget.workspace.trip.startDate,
      widget.workspace.trip.endDate,
    );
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
    final member = _currentMember;
    final canManage = _canManageSharedSchedule(member);
    final canManageParticipation =
        member?.status == 'accepted' || member?.status == 'active';
    return Material(
      color: colors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: colors.surface,
            child: _content(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ScheduleHeader(
                    compact: AdaptiveLayout.of(context).isCompact,
                    onAdd: canManage ? _showAddScheduleDialog : null,
                    isViewer: !canManage,
                    onOpenReorder: _openReorderScreen,
                    onManageTrip: canManage ? _openTripManagement : null,
                    onManageParticipation:
                        !canManage && canManageParticipation
                            ? _openPersonalDates
                            : null,
                  ),
                  ScheduleViewToggle(
                    showCityView: _showCityView,
                    onChanged: _selectView,
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _content(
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
                        onSelect: (day) => setState(() => _selectedDate = day),
                      ),
                      Expanded(
                        child: ScheduleListView(
                          memo: memo,
                          selectedSchedules: selectedSchedules,
                          isWishlistSelected: isWishlistSelected,
                          selectedDate: _selectedDate,
                          isViewer: !canManage,
                          currentUserId: _currentUserId,
                          onAddSchedule: _showAddScheduleDialog,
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
                      onAddRequested: canManage ? _showAddScheduleDialog : null,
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
