import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/data/repositories/notification_settings_repository.dart';
import 'package:moyeo/presentation/common_widgets/app_error_state.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_settings_viewmodel.dart';
import 'package:moyeo/presentation/notification/widgets/push_status_notice.dart';

Future<void> showNotificationSettings(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const _NotificationSettingsSheet(),
    );

class _NotificationSettingsSheet extends ConsumerStatefulWidget {
  const _NotificationSettingsSheet();

  @override
  ConsumerState<_NotificationSettingsSheet> createState() =>
      _NotificationSettingsSheetState();
}

class _NotificationSettingsSheetState
    extends ConsumerState<_NotificationSettingsSheet> {
  bool _failed = false;

  Future<void> _change(NotificationSettings next) async {
    setState(() => _failed = false);
    final saved = await ref
        .read(notificationSettingsProvider.notifier)
        .change(next);
    if (mounted && !saved) setState(() => _failed = true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final note = AppTextStyles.caption.copyWith(color: colors.textSecondary);

    Widget choice(
      String title,
      String detail,
      bool value,
      ValueChanged<bool>? onChanged,
    ) => SwitchListTile.adaptive(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.s20),
      title: Text(title, style: AppTextStyles.bodyMedium),
      subtitle: Text(detail, style: note),
      value: value,
      onChanged: onChanged,
    );

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s20,
                0,
                AppSpacing.s20,
                AppSpacing.s8,
              ),
              child: Text('알림 설정', style: AppTextStyles.titleMedium),
            ),
            PushStatusNotice(push: sl<PushNotificationHelper>()),
            ...ref
                .watch(notificationSettingsProvider)
                .when(
                  skipLoadingOnReload: true,
                  loading:
                      () => const [
                        Padding(
                          padding: AppSpacing.all24,
                          child: LoadingIndicator(),
                        ),
                      ],
                  error:
                      (_, _) => [
                        AppErrorState(
                          message: '알림 설정을 불러오지 못했어요.',
                          onRetry:
                              () =>
                                  ref.invalidate(notificationSettingsProvider),
                        ),
                      ],
                  data:
                      (settings) => [
                        choice(
                          '알림 받기',
                          '끄면 이 계정의 모든 휴대폰에 알림이 오지 않아요',
                          settings.enabled,
                          (on) => _change(settings.copyWith(enabled: on)),
                        ),
                        Divider(height: 1, color: colors.border),
                        choice(
                          '새 멤버',
                          '누가 내 여행에 참여했을 때',
                          settings.enabled && settings.memberJoin,
                          settings.enabled
                              ? (on) =>
                                  _change(settings.copyWith(memberJoin: on))
                              : null,
                        ),
                        choice(
                          '정산과 회비',
                          '내가 보낼 돈이 생겼을 때',
                          settings.enabled && settings.moneyRequest,
                          settings.enabled
                              ? (on) =>
                                  _change(settings.copyWith(moneyRequest: on))
                              : null,
                        ),
                      ],
                ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.s20,
                AppSpacing.s8,
                AppSpacing.s20,
                AppSpacing.s16,
              ),
              child:
                  _failed
                      ? Semantics(
                        liveRegion: true,
                        child: Text(
                          '바꾼 설정을 저장하지 못했어요. 인터넷 연결을 확인하고 다시 눌러 주세요.',
                          style: note.copyWith(color: colors.danger),
                        ),
                      )
                      : Text('꺼 두어도 알림 센터에서는 모두 볼 수 있어요.', style: note),
            ),
          ],
        ),
      ),
    );
  }
}
