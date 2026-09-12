import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/screens/trip_dashboard_tab.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_tab.dart';
import 'package:moyeo/presentation/expenses/screens/trip_expenses_tab.dart';
import 'package:moyeo/presentation/shopping/screens/trip_shopping_tab.dart';
import 'package:moyeo/presentation/photos/screens/trip_photos_tab.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_sliver_header.dart';
import 'package:moyeo/presentation/workspace/widgets/global_trip_actions.dart';

class TripWorkspaceScreen extends ConsumerStatefulWidget {
  final String tripId;

  const TripWorkspaceScreen({super.key, required this.tripId});

  @override
  ConsumerState<TripWorkspaceScreen> createState() =>
      _TripWorkspaceScreenState();
}

class _TripWorkspaceScreenState extends ConsumerState<TripWorkspaceScreen> {
  int _selectedIndex = 0; // 기본선택: '홈' 탭
  late ScrollController _scrollController;
  bool _didPreWarmDashboard = false;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Widget _buildTabContent(TripWorkspace workspace) {
    if (_selectedIndex == 3) {
      return TripPhotosTab(workspace: workspace);
    }
    if (_selectedIndex == 4) {
      return TripShoppingTab(workspace: workspace);
    }
    return IndexedStack(
      index: _selectedIndex,
      children: [
        TripDashboardTab(
          workspace: workspace,
          onViewAllSchedules: () {
            setState(() {
              _selectedIndex = 1;
            });
          },
        ),
        TripScheduleTab(workspace: workspace),
        TripExpensesTab(workspace: workspace),
        const SizedBox.shrink(),
        const SizedBox.shrink(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final workspaceState = ref.watch(
      currentUserTripWorkspaceProvider(widget.tripId),
    );
    final retainedWorkspace =
        ref.watch(currentUserWorkspaceMemoProvider(widget.tripId))?.workspace;
    final displayState = workspaceState.when(
      initial: () => const TripWorkspaceState.initial(),
      loading:
          () =>
              retainedWorkspace == null
                  ? const TripWorkspaceState.loading()
                  : TripWorkspaceState.success(retainedWorkspace),
      success: TripWorkspaceState.success,
      error:
          (message) =>
              retainedWorkspace == null
                  ? TripWorkspaceState.error(message)
                  : TripWorkspaceState.success(retainedWorkspace),
    );

    return displayState.when(
      initial: () => const Scaffold(body: Center(child: LoadingIndicator())),
      loading:
          () => const Scaffold(
            body: Center(child: LoadingIndicator(message: '여행 정보를 불러오는 중...')),
          ),
      success: (workspace) {
        if (!_didPreWarmDashboard) {
          _didPreWarmDashboard = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              ref
                  .read(tripDashboardViewModelProvider(widget.tripId).notifier)
                  .initialize(workspace);
            }
          });
        }

        final colors = AppColors.of(context);
        // 오늘 날짜 기준 D-Day 계산
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final start = DateTime.tryParse(workspace.trip.startDate) ?? today;
        final end = DateTime.tryParse(workspace.trip.endDate) ?? today;

        String dDayText = '';
        if ((today.isAfter(start) || today.isAtSameMomentAs(start)) &&
            (today.isBefore(end) || today.isAtSameMomentAs(end))) {
          dDayText = '여행 중';
        } else {
          final diff = start.difference(today).inDays;
          dDayText = 'D-$diff';
        }

        return Scaffold(
          backgroundColor: colors.background,
          body: AdaptiveLayoutBuilder(
            builder: (context, metrics) {
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: metrics.contentMaxWidth,
                  ),
                  child: NestedScrollView(
                    key: PageStorageKey(
                      'trip_workspace_scroll_${widget.tripId}',
                    ),
                    controller: _scrollController,
                    headerSliverBuilder: (
                      BuildContext context,
                      bool innerBoxIsScrolled,
                    ) {
                      return <Widget>[
                        WorkspaceSliverHeader(
                          workspace: workspace,
                          dDayText: dDayText,
                          scrollController: _scrollController,
                          selectedIndex: _selectedIndex,
                          onTabSelected: (index) {
                            setState(() {
                              _selectedIndex = index;
                            });
                          },
                        ),
                        SliverToBoxAdapter(
                          child: GlobalTripActions(tripId: widget.tripId),
                        ),
                      ];
                    },
                    body: _buildTabContent(workspace),
                  ),
                ),
              );
            },
          ),
        );
      },
      error:
          (message) => Scaffold(
            appBar: AppBar(title: const Text('오류')),
            body: Center(
              child: Padding(
                padding: AppSpacing.all24,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 64,
                      color: AppColors.danger,
                    ),
                    Gaps.h16,
                    Text(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: AppColors.danger),
                    ),
                    Gaps.h24,
                    ElevatedButton.icon(
                      onPressed:
                          () => ref
                              .read(
                                currentUserTripWorkspaceProvider(
                                  widget.tripId,
                                ).notifier,
                              )
                              .loadWorkspace(widget.tripId),
                      icon: const Icon(Icons.refresh),
                      label: const Text('다시 시도'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s24,
                          vertical: AppSpacing.s12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: AppDecorations.borderSmall,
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
}
