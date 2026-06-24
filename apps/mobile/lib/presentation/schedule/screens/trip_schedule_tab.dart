import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/schedule/widgets/add_schedule_dialog.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_header.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_list_view.dart';
import 'package:moyeo/presentation/schedule/widgets/delete_schedule_dialog.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';

class TripScheduleTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;

  const TripScheduleTab({super.key, required this.workspace});

  @override
  ConsumerState<TripScheduleTab> createState() => _TripScheduleTabState();
}

class _TripScheduleTabState extends ConsumerState<TripScheduleTab> {
  String? _currentUserId;
  late String _selectedDate;
  bool _requestedPhotoRefresh = false;
  bool _isOpeningReorder = false;

  @override
  void initState() {
    super.initState();
    final days = getTripDays(
      widget.workspace.trip.startDate,
      widget.workspace.trip.endDate,
    );
    _selectedDate = dateKey(days.first);
    _currentUserId = ref.read(currentUserProvider)?.id;
    _initSchedules();
    _ensurePhotosLoaded();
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
      if (!validDates.contains(_selectedDate)) {
        _selectedDate = dateKey(days.first);
      }
      _currentUserId = ref.read(currentUserProvider)?.id;
      _initSchedules();
      _ensurePhotosLoaded();
    }
  }

  void _openReorderScreen() {
    if (_isOpeningReorder) return;
    _isOpeningReorder = true;

    context
        .push(
          '/trips/${widget.workspace.trip.id}/schedule/reorder?startDate=${widget.workspace.trip.startDate}&endDate=${widget.workspace.trip.endDate}',
        )
        .then((_) {
          if (mounted) {
            _isOpeningReorder = false;
            ref
                .read(
                  tripWorkspaceViewModelProvider(
                    widget.workspace.trip.id,
                  ).notifier,
                )
                .loadWorkspace(widget.workspace.trip.id, includePhotos: true);
          }
        });
  }

  void _initSchedules() {
    Future.microtask(() {
      ref
          .read(
            tripScheduleViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .initialize(
            widget.workspace.schedules
                .where(
                  (item) =>
                      item.status == 'confirmed' || item.status == 'wishlist',
                )
                .toList(),
          );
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
                _selectedDate == 'wishlist' ? 'wishlist' : _selectedDate,
          ),
    );
  }

  void _ensurePhotosLoaded() {
    if (_requestedPhotoRefresh || widget.workspace.photos.isNotEmpty) return;
    _requestedPhotoRefresh = true;
    Future.microtask(() {
      ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id, includePhotos: true);
    });
  }

  bool get _isViewer {
    return _memo.memberOrViewer(_currentUserId).role == 'viewer';
  }

  WorkspaceMemo get _memo => WorkspaceMemo(widget.workspace);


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
    final confirmed = await _confirmDelete(item.title);
    if (!confirmed) return;

    try {
      final result = await ref
          .read(
            tripScheduleViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .deleteSchedule(item.id, includePhotos: true);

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

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final days = getTripDays(
      widget.workspace.trip.startDate,
      widget.workspace.trip.endDate,
    );
    final isWishlistSelected = _selectedDate == 'wishlist';
    final selectedSchedules =
        isWishlistSelected
            ? ref.watch(wishlistSchedulesProvider(widget.workspace.trip.id))
            : ref.watch(
              daySchedulesProvider(
                "${widget.workspace.trip.id}_$_selectedDate",
              ),
            );
    final memo =
        ref.watch(workspaceMemoProvider(widget.workspace.trip.id)) ??
        WorkspaceMemo(widget.workspace);

    return Material(
      color: colors.background,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScheduleHeader(
                isViewer: _isViewer,
                onOpenReorder: _openReorderScreen,
              ),
              ScheduleDateSelector(
                days: days,
                selectedDate: _selectedDate,
                onSelect: (day) => setState(() => _selectedDate = day),
              ),
              Expanded(
                child: ScheduleListView(
                  memo: memo,
                  selectedSchedules: selectedSchedules,
                  isWishlistSelected: isWishlistSelected,
                  selectedDate: _selectedDate,
                  isViewer: _isViewer,
                  currentUserId: _currentUserId,
                  onAddSchedule: _showAddScheduleDialog,
                  onDeleteSchedule: _deleteSchedule,
                  onVoteOnWishlistPlace: _voteOnWishlistPlace,
                ),
              ),
            ],
          ),
          if (!_isViewer)
            Positioned(
              right: AppSpacing.s16,
              bottom: AppSpacing.s16,
              child: FloatingActionButton(
                onPressed: _showAddScheduleDialog,
                backgroundColor: colors.primary,
                child: const Icon(Icons.add, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }
}


