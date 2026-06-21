import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import 'package:moyeo/presentation/schedule/viewmodels/trip_schedule_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_ui_helpers.dart';
import 'package:moyeo/presentation/schedule/screens/add_schedule_screen.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_date_selector.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_header.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_list_view.dart';
import 'package:moyeo/presentation/schedule/widgets/delete_schedule_dialog.dart';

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
    final member = widget.workspace.members.firstWhere(
      (item) => item.id == _currentUserId,
      orElse:
          () => TripMember(
            id: _currentUserId ?? '',
            name: '사용자',
            role: 'viewer',
            status: 'accepted',
          ),
    );
    return member.role == 'viewer';
  }

  List<ScheduleItem> _daySchedules(List<ScheduleItem> schedules, String day) {
    return schedules
        .where((item) => item.status == 'confirmed')
        .where(
          (item) =>
              scheduleDateKey(item, widget.workspace.trip.startDate) == day,
        )
        .toList()
      ..sort((left, right) => left.sortOrder.compareTo(right.sortOrder));
  }

  List<ScheduleItem> _wishlistSchedules(List<ScheduleItem> schedules) {
    final candidates = schedules.where((s) => s.status == 'wishlist').toList();
    candidates.sort((l, r) {
      final lVotes =
          widget.workspace.scheduleVotes
              .where((v) => v.scheduleId == l.id && v.vote)
              .length;
      final rVotes =
          widget.workspace.scheduleVotes
              .where((v) => v.scheduleId == r.id && v.vote)
              .length;
      return rVotes.compareTo(lVotes);
    });
    return candidates;
  }

  Future<void> _voteOnWishlistPlace(String scheduleId, bool vote) async {
    final client = Supabase.instance.client;
    if (_currentUserId == null) return;

    try {
      final existingVotes =
          await client
              .from('schedule_votes')
              .select('id, vote')
              .eq('schedule_id', scheduleId)
              .eq('user_id', _currentUserId!)
              .maybeSingle();

      if (existingVotes != null) {
        if (existingVotes['vote'] == vote) {
          await client
              .from('schedule_votes')
              .delete()
              .eq('id', existingVotes['id']);
        } else {
          await client
              .from('schedule_votes')
              .update({'vote': vote})
              .eq('id', existingVotes['id']);
        }
      } else {
        await client.from('schedule_votes').insert({
          'trip_id': widget.workspace.trip.id,
          'schedule_id': scheduleId,
          'user_id': _currentUserId!,
          'vote': vote,
        });
      }

      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('투표 처리 실패: $e')));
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
      await Supabase.instance.client
          .from('schedules')
          .delete()
          .eq('id', item.id);
      await ref
          .read(
            tripWorkspaceViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .loadWorkspace(widget.workspace.trip.id, includePhotos: true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('일정 삭제 실패: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final days = getTripDays(
      widget.workspace.trip.startDate,
      widget.workspace.trip.endDate,
    );
    final schedules = ref.watch(
      tripScheduleViewModelProvider(widget.workspace.trip.id),
    );
    final isWishlistSelected = _selectedDate == 'wishlist';
    final selectedSchedules =
        isWishlistSelected
            ? _wishlistSchedules(schedules)
            : _daySchedules(schedules, _selectedDate);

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
                  workspace: widget.workspace,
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
              right: 16,
              bottom: 16,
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
