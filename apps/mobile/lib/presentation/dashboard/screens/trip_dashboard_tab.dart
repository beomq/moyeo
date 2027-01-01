import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/layout/adaptive_layout.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/util/place_clock.dart';
import '../../../../core/util/trip_timing.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/providers/auth_provider.dart';
import '../../../../data/repositories/trip_repository.dart';
import '../../profile/viewmodels/profile_viewmodel.dart';
import '../../schedule/schedule_setup_controller.dart';
import '../../schedule/widgets/schedule_trip_actions.dart';
import '../../workspace/widgets/workspace_settings_sheet.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/today_schedule_projection.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_budget_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_dday_header.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_departure_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_finished_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_fx_calculator_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_look_back.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_next_schedule_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_today_schedules_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_weather_card.dart';

class TripDashboardTab extends ConsumerStatefulWidget {
  final TripWorkspace workspace;
  final TripTiming timing;
  final PlaceClock clock;
  final VoidCallback? onViewAllSchedules;
  final VoidCallback? onViewExpenses;
  final VoidCallback? onViewPhotos;

  const TripDashboardTab({
    super.key,
    required this.workspace,
    required this.timing,
    required this.clock,
    this.onViewAllSchedules,
    this.onViewExpenses,
    this.onViewPhotos,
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
    // 사진은 많으면 늦게 오고, 못 읽어도 홈의 나머지와 상관없어 기다리지 않는다.
    if (widget.timing.phase == TripPhase.after) {
      unawaited(vm.refreshSections({WorkspaceSection.photos}));
    }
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

  /// 시기마다 맨 위에 오는 카드. 여행 중이라도 오늘 일정이 없거나 시기를 모르면
  /// 없고, 그때는 오늘 일정 카드가 맨 아래에 남는다.
  Widget? _phaseCard() {
    final timing = widget.timing;
    switch (timing.phase) {
      case TripPhase.before:
        return DashboardDepartureCard(
          workspace: widget.workspace,
          daysUntilStart: timing.daysUntilStart,
          onViewAllSchedules: widget.onViewAllSchedules,
        );
      case TripPhase.during:
        final today = projectTodaySchedules(
          widget.workspace,
          now: timing.now,
          clock: widget.clock,
        );
        if (today.isEmpty) return null;
        return DashboardNextScheduleCard(
          workspace: widget.workspace,
          today: today,
          now: timing.now,
          onViewAllSchedules: widget.onViewAllSchedules,
        );
      case TripPhase.after:
        return DashboardFinishedCard(onViewExpenses: widget.onViewExpenses);
      case TripPhase.unknown:
        return null;
    }
  }

  /// 예보를 받을 수 있는 시기인지. 날짜로만 정해서 날씨 답이 와도 자리가 바뀌지
  /// 않는다.
  bool get _canHaveForecast => switch (widget.timing.phase) {
    TripPhase.before => widget.timing.daysUntilStart <= weatherForecastDays,
    TripPhase.during || TripPhase.unknown => true,
    TripPhase.after => false,
  };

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
    final phaseCard = _phaseCard();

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
            final summary = DashboardSummaryCards(
              state: dashboardState,
              trip: widget.workspace.trip,
              stacked: stackSummaryCards,
            );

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
                        if (_canHaveForecast) summary,
                        if (phaseCard != null) ...[
                          if (_canHaveForecast) gap,
                          phaseCard,
                        ],
                        ScheduleTripActions(
                          tripId: id,
                          hasEnded: widget.timing.phase == TripPhase.after,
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
                        if (widget.timing.phase == TripPhase.after) ...[
                          Gaps.h24,
                          DashboardLookBack(
                            workspace: widget.workspace,
                            onViewPhotos: widget.onViewPhotos,
                          ),
                        ],
                        gap,
                        DashboardDdayHeader(workspace: widget.workspace),
                        gap,
                        DashboardBudgetCard(workspace: widget.workspace),
                        if (phaseCard == null) ...[
                          gap,
                          DashboardTodaySchedulesCard(
                            workspace: widget.workspace,
                            now: widget.timing.now,
                            clock: widget.clock,
                            onViewAllSchedules: widget.onViewAllSchedules,
                            canAdd: canManage,
                          ),
                        ],
                        if (!_canHaveForecast) ...[gap, summary],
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
    const corner = Radius.circular(AppDecorations.radiusLarge);
    final weather = DashboardWeatherCard(
      state: state,
      trip: trip,
      corners:
          stacked
              ? const BorderRadius.vertical(top: corner)
              : const BorderRadius.horizontal(left: corner),
    );
    final fx = DashboardFxCalculatorCard(
      state: state,
      corners:
          stacked
              ? const BorderRadius.vertical(bottom: corner)
              : const BorderRadius.horizontal(right: corner),
    );
    // 아직 먼 여행은 잘못된 것이 없다. 언제부터 보이는지는 날씨 칸이 말한다.
    final early =
        state.weatherForecasts[state.selectedWeatherStopId]?.opensOn != null;
    final reason =
        state.weatherLoading || early ? null : state.weatherUnavailableReason;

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
