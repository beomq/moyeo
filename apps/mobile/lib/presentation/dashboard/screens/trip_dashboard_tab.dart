import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/layout/adaptive_layout.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/models/trip_models.dart';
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
  @override
  void initState() {
    super.initState();
    _triggerInit();
  }

  @override
  void didUpdateWidget(covariant TripDashboardTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.workspace != widget.workspace) {
      _triggerInit();
    }
  }

  void _triggerInit() {
    Future.microtask(() {
      ref
          .read(
            tripDashboardViewModelProvider(widget.workspace.trip.id).notifier,
          )
          .initialize(widget.workspace);
    });
  }

  @override
  Widget build(BuildContext context) {
    final dashboardState = ref.watch(
      tripDashboardViewModelProvider(widget.workspace.trip.id),
    );
    final colors = AppColors.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      body: RefreshIndicator(
        onRefresh: () async {
          await ref
              .read(
                currentUserTripWorkspaceProvider(
                  widget.workspace.trip.id,
                ).notifier,
              )
              .loadWorkspace(widget.workspace.trip.id);
          _triggerInit();
        },
        child: AdaptiveLayoutBuilder(
          builder: (context, metrics) {
            final stackSummaryCards = metrics.paddedContentWidth < 340;

            return SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: metrics.contentMaxWidth,
                  ),
                  child: Padding(
                    padding: EdgeInsets.all(metrics.horizontalPadding),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DashboardSummaryCards(
                          state: dashboardState,
                          trip: widget.workspace.trip,
                          stacked: stackSummaryCards,
                        ),
                        Gaps.h16,
                        DashboardDdayHeader(workspace: widget.workspace),
                        Gaps.h16,
                        DashboardBudgetCard(workspace: widget.workspace),
                        Gaps.h16,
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
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DashboardWeatherCard(state: state, trip: trip),
          Gaps.h12,
          DashboardFxCalculatorCard(state: state),
        ],
      );
    }

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: DashboardWeatherCard(state: state, trip: trip),
          ),
          Gaps.w12,
          Expanded(child: DashboardFxCalculatorCard(state: state)),
        ],
      ),
    );
  }
}
