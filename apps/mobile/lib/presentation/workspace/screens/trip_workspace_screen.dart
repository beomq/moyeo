import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_add_row.dart';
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
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:moyeo/core/util/place_clock.dart';
import 'package:moyeo/core/util/trip_timing.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/workspace/widgets/trip_clock.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_sliver_header.dart';
import 'package:moyeo/presentation/workspace/screens/workspace_tab_stack.dart';

class TripWorkspaceScreen extends ConsumerWidget {
  final String tripId;

  /// Whether the address asks for the expenses tab, and which notice asked: the
  /// same address may come again after the person has turned to another tab.
  final bool openExpenses;
  final Object? request;

  const TripWorkspaceScreen({
    super.key,
    required this.tripId,
    this.openExpenses = false,
    this.request,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    // Keep one subscription across the short loading frame when replacing
    // a viewer's shell. The notifier itself resets on identity changes.
    if (viewer != null) {
      ref.watch(tripDashboardViewModelProvider(tripId).notifier);
    }
    return _WorkspaceShell(
      key: ValueKey((viewer, tripId)),
      tripId: tripId,
      openExpenses: openExpenses,
      request: request,
    );
  }
}

class _WorkspaceShell extends ConsumerStatefulWidget {
  const _WorkspaceShell({
    super.key,
    required this.tripId,
    required this.openExpenses,
    required this.request,
  });
  final String tripId;
  final bool openExpenses;
  final Object? request;

  @override
  ConsumerState<_WorkspaceShell> createState() => _TripWorkspaceScreenState();
}

class _TripWorkspaceScreenState extends ConsumerState<_WorkspaceShell> {
  static const _expensesTab = 2;
  late int _selectedIndex = widget.openExpenses ? _expensesTab : 0;
  late final _visited = {0, _selectedIndex};
  final _schedule = GlobalKey<TripScheduleTabState>();
  final _photos = GlobalKey<TripPhotosTabState>();
  final _shopping = GlobalKey<TripShoppingTabState>();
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
  void didUpdateWidget(_WorkspaceShell old) {
    super.didUpdateWidget(old);
    if (widget.openExpenses &&
        (!old.openExpenses || widget.request != old.request)) {
      _select(_expensesTab);
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// 튕긴 목록이 움직이는 동안 바깥 스크롤은 헤더까지 누르지 못하게 막는다.
  /// 손을 뗀 뒤에는 막지 않는다. 움직이는 목록은 안쪽 스크롤이 따로 막는다.
  bool _keepHeaderPressable(ScrollUpdateNotification update) {
    if (update.dragDetails == null) {
      _scrollController.position.context.setIgnorePointer(false);
    }
    return false;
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

  Widget _buildTabContent(
    TripWorkspace workspace,
    WorkspaceReadStatus status,
    TripTiming timing,
    PlaceClock clock,
    Map<int, Widget?> rows,
  ) {
    return WorkspaceTabStack(
      index: _selectedIndex,
      // Read above Scaffold, before it consumes the keyboard inset.
      hiddenBottomPadding: MediaQuery.viewPaddingOf(context).bottom,
      children:
          [
            TripDashboardTab(
              workspace: workspace,
              timing: timing,
              clock: clock,
              onViewAllSchedules: () => _select(1),
              onViewExpenses: () => _select(2),
              onViewPhotos: () => _select(3),
            ),
            if (_visited.contains(1))
              TripScheduleTab(key: _schedule, workspace: workspace)
            else
              const SizedBox.shrink(),
            if (_visited.contains(2))
              WorkspaceExpenses(workspace: workspace)
            else
              const SizedBox.shrink(),
            if (_visited.contains(3))
              TripPhotosTab(
                key: _photos,
                workspace: workspace,
                onUploadChanged: () => setState(() {}),
              )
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
                  child: const Text('위시리스트를 불러오지 못했어요. 다시 시도'),
                ),
              )
            else if (!status.loaded.contains(WorkspaceSection.shopping))
              const Center(child: LoadingIndicator(message: '위시리스트를 불러오는 중...'))
            else
              TripShoppingTab(key: _shopping, workspace: workspace),
          ].indexed.map<Widget>((entry) {
            final (index, tab) = entry;
            if (tab is SizedBox) return tab;
            // 일정은 배경이 다른 헤더와 목록에 따로 여백을 둔다.
            final body =
                tab is TripScheduleTab ? tab : WorkspaceContent(child: tab);
            if (index == 0) return body;
            // 하단 행이 없는 탭으로 가도 숨은 목록의 끝 위치가 바뀌지 않게 한다.
            final reserve = rows[index] != null && rows[_selectedIndex] == null;
            return Padding(
              padding: EdgeInsets.only(
                bottom:
                    reserve
                        ? WorkspaceAddRow.extent +
                            MediaQuery.viewPaddingOf(context).bottom
                        : 0,
              ),
              child: Builder(
                builder:
                    (context) => MediaQuery.removePadding(
                      context: context,
                      removeBottom: rows[index] != null && index != 1,
                      child: body,
                    ),
              ),
            );
          }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(currentUserProvider.select((user) => user?.id));
    final status = ref.watch(workspaceReadStatusProvider(widget.tripId));
    final workspaceState = ref.watch(
      currentUserTripWorkspaceProvider(widget.tripId),
    );
    // 다른 화면에서 나가기·삭제가 끝난 뒤 돌아와도 다시 로딩하지 않는다.
    if (status.removal case final removal?) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(removal.message),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/trips'),
                child: const Text('여행 목록으로'),
              ),
            ],
          ),
        ),
      );
    }
    final memo = ref.watch(currentUserWorkspaceMemoProvider(widget.tripId));
    final retainedWorkspace = status.unavailable ? null : memo?.workspace;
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
        final rows = <int, Widget?>{
          if (_visited.contains(1))
            1: ScheduleAddRow.forWorkspace(workspace, userId, _schedule),
          if (_visited.contains(2)) 2: WorkspaceExpenses.addRow(ref, workspace),
          if (_visited.contains(3) &&
              TripPhotosTab.canAdd(workspace, userId, status))
            3:
                _photos.currentState?.isUploading == true
                    ? const SafeArea(
                      top: false,
                      child: SizedBox(height: WorkspaceAddRow.extent),
                    )
                    : WorkspaceAddRow(
                      label: '사진 추가',
                      onAdd: () => _photos.currentState?.openPicker(),
                    ),
          if (_visited.contains(4) &&
              status.loaded.contains(WorkspaceSection.shopping) &&
              !status.failed.contains(WorkspaceSection.shopping) &&
              workspace.members.any(
                (m) => m.id == userId && m.status == 'accepted',
              ))
            4: WorkspaceAddRow(
              label: '물건 추가',
              onAdd: () => _shopping.currentState?.openAddItem(),
            ),
        };
        return TripClock(
          workspace: workspace,
          builder:
              (context, timing, clock) => Scaffold(
                backgroundColor: AppColors.of(context).background,
                // 등록 창은 자체적으로 키보드를 피한다. 뒤의 목록은 줄이지 않는다.
                resizeToAvoidBottomInset: _selectedIndex == 0,
                // 여행 전체의 알림도 추가 행 위에 뜨도록 Scaffold가 자리를 맡는다.
                bottomNavigationBar: rows[_selectedIndex],
                body: NotificationListener<ScrollUpdateNotification>(
                  onNotification: _keepHeaderPressable,
                  child: NestedScrollView(
                    key: PageStorageKey(widget.key),
                    controller: _scrollController,
                    physics: _HeaderScrollPhysics(
                      list: ScrollConfiguration.of(
                        context,
                      ).getScrollPhysics(context),
                    ),
                    headerSliverBuilder:
                        (context, innerBoxIsScrolled) => [
                          _ReservePinnedHeader(
                            child: WorkspaceSliverHeader(
                              workspace: workspace,
                              dDayText: tripStatusLabel(timing) ?? '',
                              selectedIndex: _selectedIndex,
                              onTabSelected: _select,
                            ),
                          ),
                        ],
                    // 헤더가 상단을 맡고, 탭 본문은 양옆을 한 번만 피한다.
                    body: MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: _buildTabContent(
                        workspace,
                        status,
                        timing,
                        clock,
                        rows,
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
                        backgroundColor: AppColors.of(context).buttonBackground,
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
  double? _range;

  @override
  void performLayout() {
    super.performLayout();
    final header = geometry!;
    final range = header.scrollExtent - header.maxScrollObstructionExtent;
    final before = _range;
    _range = range;
    // Unfolding makes the expanded header taller. A header that was fully
    // collapsed stays so, instead of reopening by the difference.
    if (before != null &&
        before != range &&
        constraints.scrollOffset != range &&
        constraints.scrollOffset >= before - precisionErrorTolerance) {
      geometry = SliverGeometry(
        scrollOffsetCorrection: range - constraints.scrollOffset,
      );
      return;
    }
    // The pinned part never scrolls away, and the body starts below it rather
    // than under it. Counting it as scroll distance would leave the body still
    // for that long, and counting it as an obstruction would make reveals
    // reopen the header.
    geometry = header.copyWith(
      layoutExtent: header.paintExtent,
      scrollExtent: range,
      maxScrollObstructionExtent: 0,
    );
  }

  // The controls stay on screen, so focusing one never needs to scroll.
  @override
  double childScrollOffset(RenderObject child) => constraints.scrollOffset;
}

/// NestedScrollView slows the header down with Android's friction even where
/// the lists use iOS's, so a fling changed speed on its way from one to the
/// other. Only the friction is taken from [list]; the header still stops at
/// its ends.
class _HeaderScrollPhysics extends ScrollPhysics {
  const _HeaderScrollPhysics({required this.list, super.parent});

  final ScrollPhysics list;

  @override
  _HeaderScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _HeaderScrollPhysics(list: list, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => list.createBallisticSimulation(position, velocity);
}

/// 헤더 배지에 쓰는 여행 상태. 시기를 모르면 상태를 지어내지 않고 `null`을
/// 돌려준다.
@visibleForTesting
String? tripStatusLabel(TripTiming timing) => switch (timing.phase) {
  TripPhase.before => 'D-${timing.daysUntilStart}',
  TripPhase.during => '여행 중',
  TripPhase.after => '여행 종료',
  TripPhase.unknown => null,
};
