import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/layout/adaptive_layout.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../data/repositories/trip_repository.dart';
import '../../profile/viewmodels/profile_viewmodel.dart';
import '../../schedule/schedule_setup_controller.dart';
import '../../schedule/widgets/schedule_trip_actions.dart';
import '../../workspace/widgets/workspace_settings_sheet.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_budget_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_dday_header.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_fx_calculator_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_today_schedules_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_weather_card.dart';

class TripDashboardTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;
  final VoidCallback? onViewAllSchedules;

  const TripDashboardTab({
    super.key,
    required this.workspace,
    this.onViewAllSchedules,
  });

  @override
  ConsumerState<TripDashboardTab> createState() => _TripDashboardTabState();
}

class _TripDashboardTabState extends ConsumerState<TripDashboardTab> {
  Future<void>? _refreshing;
  @override
  void initState() {
    super.initState();
    _triggerInit();
  }

  @override
  void didUpdateWidget(covariant TripDashboardTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.workspace.trip;
    final trip = widget.workspace.trip;
    if (_refreshing == null &&
        (old.id != trip.id ||
            old.startDate != trip.startDate ||
            old.endDate != trip.endDate)) {
      _triggerInit();
    }
  }

  void _triggerInit() {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    Future.microtask(() {
      if (!mounted || viewer != ref.read(currentWorkspaceViewerProvider)) {
        return;
      }
      ref
          .read(
            tripDashboardViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .initialize(widget.workspace);
    });
  }

  Future<void> _reload() async {
    final viewer = ref.read(currentWorkspaceViewerProvider);
    final id = widget.workspace.trip.id;
    final vm = ref.read(currentUserTripWorkspaceProvider(id).notifier);
    final result = await vm.refreshSections({
      WorkspaceSection.metadata,
      WorkspaceSection.members,
      WorkspaceSection.places,
      WorkspaceSection.schedules,
      WorkspaceSection.votes,
    });
    if (!mounted || viewer != ref.read(currentWorkspaceViewerProvider)) return;
    final workspace = result.when(
      success: (w) => w,
      failure: (_) => widget.workspace,
    );
    await ref
        .read(tripDashboardViewModelProvider(id).notifier)
        .refresh(workspace);
    if (!mounted || viewer != ref.read(currentWorkspaceViewerProvider)) return;
    await ref.read(scheduleSetupControllerProvider(id).notifier).load();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.workspace.trip.id;
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    ref.listen(
      profileViewModelProvider.select(
        (state) => state.whenOrNull(
          success: (p) => p.id == viewer?.userId ? p.baseCurrency : null,
        ),
      ),
      (_, base) {
        if (base != null) {
          ref
              .read(tripDashboardViewModelProvider(id).notifier)
              .profileCurrencyChanged(base);
        }
      },
    );
    final canManage =
        viewer != null &&
        widget.workspace.members.any(
          (member) =>
              member.id == viewer.userId &&
              (member.role == 'owner' || member.role == 'editor'),
        );
    final dashboardState = ref.watch(
      tripDashboardViewModelProvider(widget.workspace.trip.id),
    );
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: RefreshIndicator(
        onRefresh:
            () =>
                _refreshing ??= _reload().whenComplete(
                  () => _refreshing = null,
                ),
        child: AdaptiveLayoutBuilder(
          builder: (context, metrics) {
            final stackSummaryCards = metrics.paddedContentWidth < 340;
            // Use tighter gutters on 16:9 and shorter phones: the pinned
            // header now occupies part of the viewport even when collapsed.
            final dense =
                metrics.isCompact &&
                MediaQuery.sizeOf(context).aspectRatio >= 9 / 16;
            final gap = dense ? Gaps.h8 : Gaps.h16;

            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: metrics.contentMaxWidth,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: metrics.horizontalPadding,
                      vertical:
                          dense ? AppSpacing.s8 : metrics.horizontalPadding,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DashboardSummaryCards(
                          state: dashboardState,
                          trip: widget.workspace.trip,
                          stacked: stackSummaryCards,
                        ),
                        ScheduleTripActions(
                          tripId: id,
                          endDate: widget.workspace.trip.endDate,
                          onManageTrip:
                              canManage
                                  ? () => showWorkspaceSettingsDialog(
                                    context,
                                    ref,
                                    widget.workspace,
                                    true,
                                  )
                                  : null,
                        ),
                        gap,
                        DashboardDdayHeader(workspace: widget.workspace),
                        gap,
                        DashboardBudgetCard(workspace: widget.workspace),
                        gap,
                        DashboardTodaySchedulesCard(
                          workspace: widget.workspace,
                          onViewAllSchedules: widget.onViewAllSchedules,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class DashboardSummaryCards extends StatelessWidget {
  const DashboardSummaryCards({
    super.key,
    required this.state,
    required this.trip,
    required this.stacked,
  });

  final TripDashboardState state;
  final Trip trip;
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final weather = DashboardWeatherCard(state: state, trip: trip);
    final fx = DashboardFxCalculatorCard(state: state);
    final reason = state.weatherLoading ? null : state.weatherUnavailableReason;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: colors.surface,
            border: Border.all(color: colors.border),
            borderRadius: AppDecorations.borderLarge,
          ),
          child:
              stacked
                  ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      weather,
                      Divider(height: 1, thickness: 1, color: colors.border),
                      fx,
                    ],
                  )
                  : IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: weather),
                        VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: colors.border,
                        ),
                        Expanded(child: fx),
                      ],
                    ),
                  ),
        ),
        if (reason != null) ...[
          Gaps.h6,
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s12,
              vertical: AppSpacing.s8,
            ),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.06),
              borderRadius: AppDecorations.borderMedium,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reason,
                  style: AppTextStyles.bodySmall.copyWith(
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                Gaps.h2,
                Text(
                  '도시와 체류 기간을 확인해 주세요.',
                  style: AppTextStyles.bodySmall.copyWith(
                    fontSize: 13,
                    color: colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
