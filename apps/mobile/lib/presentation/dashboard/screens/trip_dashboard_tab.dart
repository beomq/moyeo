import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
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
                tripWorkspaceViewModelProvider(
                  widget.workspace.trip.id,
                ).notifier,
              )
              .loadWorkspace(widget.workspace.trip.id);
          _triggerInit();
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          child: Padding(
            padding: AppSpacing.all16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Weather and real-time Fx currency converter cards
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: DashboardWeatherCard(
                        state: dashboardState,
                        trip: widget.workspace.trip,
                      ),
                    ),
                    Gaps.w12,
                    Expanded(
                      child: DashboardFxCalculatorCard(state: dashboardState),
                    ),
                  ],
                ),
                Gaps.h16,

                // Members list panel (previously DashboardDdayHeader)
                DashboardDdayHeader(workspace: widget.workspace),
                Gaps.h16,

                // Public budget settlement card
                DashboardBudgetCard(workspace: widget.workspace),
                Gaps.h16,

                // Today scheduled paths preview list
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
  }
}
