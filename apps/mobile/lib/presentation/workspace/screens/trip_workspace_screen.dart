import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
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
import 'package:moyeo/presentation/workspace/screens/workspace_tab_stack.dart';

class TripWorkspaceScreen extends ConsumerWidget {
  final String tripId;

  const TripWorkspaceScreen({super.key, required this.tripId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    // Keep one subscription across the short loading frame when replacing
    // a viewer's shell. The notifier itself resets on identity changes.
    if (viewer != null) {
      ref.watch(tripDashboardViewModelProvider(tripId).notifier);
    }
    return _WorkspaceShell(key: ValueKey((viewer, tripId)), tripId: tripId);
  }
}

class _WorkspaceShell extends ConsumerStatefulWidget {
  const _WorkspaceShell({super.key, required this.tripId});
  final String tripId;

  @override
  ConsumerState<_WorkspaceShell> createState() => _TripWorkspaceScreenState();
}

class _TripWorkspaceScreenState extends ConsumerState<_WorkspaceShell> {
  int _selectedIndex = 0;
  final _visited = {0};
  late ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    ref
        .read(currentUserTripWorkspaceProvider(widget.tripId).notifier)
        .ensureHome();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _select(int index) {
    if (_selectedIndex == index) return;
    if (index == 4 && !_visited.contains(index)) {
      ref
          .read(currentUserTripWorkspaceProvider(widget.tripId).notifier)
          .ensureSections({WorkspaceSection.shopping});
    }
    setState(() {
      _selectedIndex = index;
      _visited.add(index);
    });
  }

  Widget _buildTabContent(TripWorkspace workspace, WorkspaceReadStatus status) {
    return WorkspaceTabStack(
      index: _selectedIndex,
      // Read above Scaffold, before it consumes the keyboard inset.
      hiddenBottomPadding: MediaQuery.viewPaddingOf(context).bottom,
      children: [
        TripDashboardTab(
          workspace: workspace,
          onViewAllSchedules: () => _select(1),
        ),
        if (_visited.contains(1))
          TripScheduleTab(workspace: workspace)
        else
          const SizedBox.shrink(),
        if (_visited.contains(2))
          WorkspaceExpenses(workspace: workspace)
        else
          const SizedBox.shrink(),
        if (_visited.contains(3))
          TripPhotosTab(workspace: workspace)
        else
          const SizedBox.shrink(),
        if (!_visited.contains(4))
          const SizedBox.shrink()
        else if (status.failed.contains(WorkspaceSection.shopping))
          Center(
            child: TextButton(
              onPressed:
                  () =>
                      ref
                          .read(
                            currentUserTripWorkspaceProvider(
                              widget.tripId,
                            ).notifier,
                          )
                          .retryFailedReads(),
              child: const Text('위시리스트 다시 조회'),
            ),
          )
        else if (!status.loaded.contains(WorkspaceSection.shopping))
          const Center(child: LoadingIndicator(message: '위시리스트를 불러오는 중...'))
        else
          TripShoppingTab(workspace: workspace),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(workspaceReadStatusProvider(widget.tripId));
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
        final colors = AppColors.of(context);
        final dDayText =
            tripStatusLabel(
              startDate: workspace.trip.startDate,
              endDate: workspace.trip.endDate,
              today: DateTime.now(),
            ) ??
            '';

        return Scaffold(
          backgroundColor: colors.background,
          body: NestedScrollView(
            key: PageStorageKey(widget.key),
            controller: _scrollController,
            headerSliverBuilder:
                (context, innerBoxIsScrolled) => [
                  _ReservePinnedHeader(
                    child: WorkspaceSliverHeader(
                      workspace: workspace,
                      dDayText: dDayText,
                      scrollController: _scrollController,
                      selectedIndex: _selectedIndex,
                      onTabSelected: _select,
                    ),
                  ),
                ],
            // 헤더가 상단을 맡고, 탭 본문은 양옆을 한 번만 피한다.
            body: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: SafeArea(
                top: false,
                bottom: false,
                child: AdaptiveLayoutBuilder(
                  builder:
                      (context, metrics) => Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: metrics.contentMaxWidth,
                          ),
                          child: _buildTabContent(workspace, status),
                        ),
                      ),
                ),
              ),
            ),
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
                          () =>
                              ref
                                  .read(
                                    currentUserTripWorkspaceProvider(
                                      widget.tripId,
                                    ).notifier,
                                  )
                                  .ensureHome(),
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

// The body contains fixed controls as well as scrollables. Reserve the
// pinned pixels before the whole stack, not inside individual lists.
class _ReservePinnedHeader extends SingleChildRenderObjectWidget {
  const _ReservePinnedHeader({required Widget child}) : super(child: child);

  @override
  RenderProxySliver createRenderObject(BuildContext context) =>
      _RenderReservedHeader();
}

class _RenderReservedHeader extends RenderProxySliver {
  @override
  void performLayout() {
    super.performLayout();
    final header = geometry!;
    // A pinned app bar keeps painting after its layout extent reaches zero.
    // Keep the original scroll budget and the inner positions intact.
    geometry = header.copyWith(layoutExtent: header.paintExtent);
  }
}

/// 헤더 배지에 쓰는 여행 상태. 출발 전은 달력 일수로 센 `D-N`, 첫날부터
/// 마지막 날까지는 `여행 중`, 그 뒤는 `여행 종료`다. 날짜를 읽을 수 없으면
/// 상태를 지어내지 않고 `null`을 돌려준다.
@visibleForTesting
String? tripStatusLabel({
  required String startDate,
  required String endDate,
  required DateTime today,
}) {
  final start = _calendarDay(startDate);
  final end = _calendarDay(endDate);
  if (start == null || end == null) return null;

  // 시각과 서머타임이 일수에 섞이지 않도록 달력 날짜만 UTC 자정으로 센다.
  final day = DateTime.utc(today.year, today.month, today.day);
  if (day.isBefore(start)) return 'D-${start.difference(day).inDays}';
  if (day.isAfter(end)) return '여행 종료';
  return '여행 중';
}

/// `YYYY-MM-DD`로 시작하는 실제 달력 날짜만 읽는다. `DateTime.tryParse`는
/// 2026-02-30을 3월 2일로 넘겨 읽으므로 원문과 다시 맞춰 본다.
DateTime? _calendarDay(String value) {
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return null;
  final day = DateTime.utc(parsed.year, parsed.month, parsed.day);
  return value.startsWith(day.toIso8601String().substring(0, 10)) ? day : null;
}
