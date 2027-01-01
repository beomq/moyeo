import 'package:flutter/material.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_borders.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/core/theme/press_mark.dart';

class NotificationScreen extends ConsumerWidget {
  const NotificationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifications = ref.watch(notificationViewModelProvider);
    final viewModel = ref.read(notificationViewModelProvider.notifier);
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    final count = ref.watch(notificationUnreadCountProvider);
    final colors = AppColors.of(context);

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: const Text('알림 센터'),
        actions: [
          if (count > 0) Center(child: Text('미확인 $count')),
          IconButton(
            tooltip: '새로고침',
            style: const ButtonStyle().withPressMark(context),
            onPressed: viewModel.loadNotifications,
            icon: const Icon(Icons.refresh),
          ),
        ],
        bottom: viewModel.failed
            ? PreferredSize(
                preferredSize: const Size.fromHeight(48),
                child: TextButton(
                  onPressed: viewModel.loadNotifications,
                  child: const Text('새 알림을 불러오지 못했어요. 다시 시도'),
                ),
              )
            : null,
      ),
      backgroundColor: colors.background,
      bottomNavigationBar: ValueListenableBuilder(
        valueListenable: sl<PushNotificationHelper>().status,
        builder: (context, status, _) => switch (status) {
          PushStatus.active || PushStatus.idle => const SizedBox.shrink(),
          PushStatus.unavailable || PushStatus.releaseUnconfirmed => SafeArea(
            child: TextButton(
              onPressed: sl<PushNotificationHelper>().registerOnLogin,
              child: Text(status == PushStatus.releaseUnconfirmed
                  ? '이전 알림이 꺼졌는지 확인하지 못했어요. 다시 확인'
                  : '이 휴대폰으로 알림을 받을 수 없어요. 다시 확인'),
            ),
          ),
        },
      ),
      body: WorkspaceContent(
        child: RefreshIndicator(
        onRefresh: () => viewModel.loadNotifications(),
        child:
            notifications.isEmpty
                ? viewModel.loading
                    ? const Center(child: CircularProgressIndicator())
                    : Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.notifications_off_outlined,
                        size: 64,
                        color: colors.border,
                      ),
                      Gaps.h12,
                      Text(
                        viewModel.failed ? '알림을 확인할 수 없습니다.' : '새로운 알림이 없습니다.',
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                )
                : ListView.builder(
                  padding: AppSpacing.all16,
                  itemCount: notifications.length,
                  itemBuilder: (context, index) {
                    final item = notifications[index];
                    void open() {
                      if (viewer != ref.read(currentWorkspaceViewerProvider)) return;
                      // 1) 읽음 처리
                      if (!item.isRead) {
                        viewModel.markAsRead(item.id);
                      }

                      // 2) 딥링크 URL이 있을 경우 이동
                      final path = item.url;
                      if (path != null && path.startsWith('/') && !path.startsWith('//')) {
                        context.push(path);
                      }
                    }

                    return Dismissible(
                      key: ValueKey((viewer, item.id)),
                      direction: viewModel.busy(item.id)
                          ? DismissDirection.none
                          : DismissDirection.endToStart,
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: EdgeInsets.symmetric(
                          horizontal: AppSpacing.s20,
                        ),
                        decoration: BoxDecoration(
                          color: colors.danger,
                          borderRadius: AppDecorations.borderMedium,
                        ),
                        child: const Icon(
                          Icons.delete_outline,
                          color: Colors.white,
                        ),
                      ),
                      confirmDismiss: (_) async {
                        if (viewer == ref.read(currentWorkspaceViewerProvider)) {
                          await viewModel.deleteNotification(item.id);
                        }
                        // The model owns removal and can restore the row immediately.
                        return false;
                      },
                      child: Semantics(
                        onTap: open,
                        child: Card(
                          elevation: 0,
                          color:
                              item.isRead
                                  ? colors.surface.withValues(alpha: 0.7)
                                  : colors.surface,
                          margin: EdgeInsets.only(bottom: AppSpacing.s8),
                          shape: RoundedRectangleBorder(
                            borderRadius: AppDecorations.borderMedium,
                            side: BorderSide(
                              color:
                                  item.isRead
                                      ? colors.border
                                      : colors.primary.withValues(alpha: 0.15),
                              width:
                                  item.isRead ? 1.0 : AppBorders.widthRegular,
                            ),
                          ),
                          child: PressInk(
                            onTap: open,
                            decoration: BoxDecoration(
                              borderRadius: AppDecorations.borderMedium,
                            ),
                            excludeFromSemantics: true,
                            child: Padding(
                              padding: AppSpacing.all14,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // 알림 타입별 아이콘
                                  CircleAvatar(
                                    backgroundColor:
                                        item.isRead
                                            ? colors.border
                                            : colors.primary.withValues(
                                              alpha: 0.1,
                                            ),
                                    radius: 18,
                                    child: Icon(
                                      _getNotificationIcon(item.type),
                                      size: 18,
                                      color:
                                          item.isRead
                                              ? colors.textLight
                                              : colors.primary,
                                    ),
                                  ),
                                  Gaps.w12,
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.spaceBetween,
                                          children: [
                                            Expanded(child: Text(
                                              item.title,
                                              style: AppTextStyles.bodySmall
                                                  .copyWith(
                                                    fontWeight: FontWeight.bold,
                                                    color:
                                                        item.isRead
                                                            ? colors.textSecondary
                                                            : colors.textPrimary,
                                                  ),
                                            )),
                                            if (!item.isRead)
                                              Container(
                                                width: 6,
                                                height: 6,
                                                decoration: BoxDecoration(
                                                  color: colors.primary,
                                                  shape: BoxShape.circle,
                                                ),
                                              ),
                                          ],
                                        ),
                                        Gaps.h4,
                                        Text(
                                          item.body,
                                          style: AppTextStyles.caption.copyWith(
                                            color:
                                                item.isRead
                                                    ? colors.textLight
                                                    : colors.textSecondary,
                                          ),
                                        ),
                                        Gaps.h8,
                                        Text(
                                          _formatDate(item.createdAt),
                                          style: AppTextStyles.caption.copyWith(
                                            fontSize: 11,
                                            color: colors.textLight,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }

  IconData _getNotificationIcon(String type) => switch (type) {
    'schedule' => Icons.calendar_month_outlined,
    'expense' => Icons.account_balance_wallet_outlined,
    'chat' => Icons.chat_bubble_outline,
    'invite' => Icons.person_add_alt_outlined,
    _ => Icons.notifications_none_outlined,
  };

  String _formatDate(String isoString) {
    final date = DateTime.tryParse(isoString);
    if (date == null) return '';
    final difference = DateTime.now().difference(date);
    if (difference.inMinutes < 60) return '${difference.inMinutes}분 전';
    if (difference.inHours < 24) return '${difference.inHours}시간 전';
    return '${date.month}월 ${date.day}일';
  }
}
