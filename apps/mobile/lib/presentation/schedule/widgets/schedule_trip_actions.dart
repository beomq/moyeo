import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/app_card.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';

final scheduleClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

bool tripHasEnded({required String endDate, required DateTime now}) {
  final parsed = DateTime.tryParse(endDate);
  if (parsed == null) return false;
  final today = DateTime(now.year, now.month, now.day);
  final finalDay = DateTime(parsed.year, parsed.month, parsed.day);
  return finalDay.isBefore(today);
}

class ScheduleTripActions extends ConsumerWidget {
  const ScheduleTripActions({
    super.key,
    required this.tripId,
    required this.endDate,
    this.onManageTrip,
  });

  final String tripId;
  final String endDate;
  final VoidCallback? onManageTrip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(scheduleSetupControllerProvider(tripId));
    final hasEnded = tripHasEnded(
      endDate: endDate,
      now: ref.watch(scheduleClockProvider)(),
    );
    final showCard =
        state.loading ||
        state.error != null ||
        state.showCityPeriodPrompt ||
        state.showPersonalPrompt ||
        hasEnded;
    if (!showCard) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s20,
        AppSpacing.s8,
        AppSpacing.s20,
        AppSpacing.s8,
      ),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.loading)
              const LinearProgressIndicator(key: Key('schedule-setup-loading'))
            else if (state.error != null)
              ListTile(
                key: const Key('schedule-setup-error'),
                leading: Icon(Icons.sync_problem, color: context.colors.danger),
                title: const Text('일정 설정 상태를 불러오지 못했어요'),
                trailing: TextButton(
                  onPressed:
                      () =>
                          ref
                              .read(
                                scheduleSetupControllerProvider(
                                  tripId,
                                ).notifier,
                              )
                              .load(),
                  child: const Text('다시 시도'),
                ),
              )
            else ...[
              if ((state.showCityPeriodPrompt || state.showPersonalPrompt) &&
                  onManageTrip != null)
                _ScheduleActionTile(
                  key: const Key('schedule-trip-management-prompt'),
                  icon: Icons.tune,
                  title: '여행 관리를 완료해 주세요',
                  subtitle: '방문 도시별 날짜와 내 참여 날짜를 한곳에서 설정할 수 있어요.',
                  onTap: onManageTrip!,
                ),
              if ((state.showCityPeriodPrompt || state.showPersonalPrompt) &&
                  onManageTrip != null &&
                  hasEnded)
                const Divider(height: 1),
              if (hasEnded)
                _ScheduleActionTile(
                  key: const Key('schedule-visit-map-import'),
                  icon: Icons.add_location_alt_outlined,
                  title: '내 여행 지도에 기록',
                  subtitle: '실제로 방문한 도시를 직접 확인한 뒤 기록해요.',
                  onTap:
                      () => context.push(
                        '/trips/${Uri.encodeComponent(tripId)}/visits/import',
                      ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ScheduleActionTile extends StatelessWidget {
  const _ScheduleActionTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    minTileHeight: 64,
    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.s16),
    leading: Icon(icon, color: context.colors.primary),
    title: Text(title, style: AppTextStyles.bodyMedium),
    subtitle: Text(
      subtitle,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: AppTextStyles.bodySmall.copyWith(
        color: context.colors.textSecondary,
      ),
    ),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );
}
