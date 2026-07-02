import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_borders.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';

class NotificationScreen extends ConsumerWidget {
  const NotificationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifications = ref.watch(notificationViewModelProvider);
    final viewModel = ref.read(notificationViewModelProvider.notifier);
    final colors = AppColors.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('알림 센터')),
      backgroundColor: colors.background,
      body: RefreshIndicator(
        onRefresh: () => viewModel.loadNotifications(),
        child:
            notifications.isEmpty
                ? Center(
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
                        '새로운 알림이 없습니다.',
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
                    return Dismissible(
                      key: Key(item.id),
                      direction: DismissDirection.endToStart,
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
                      onDismissed: (_) {
                        viewModel.deleteNotification(item.id);
                      },
                      child: GestureDetector(
                        onTap: () {
                          // 1) 읽음 처리
                          if (!item.isRead) {
                            viewModel.markAsRead(item.id);
                          }

                          // 2) 딥링크 URL이 있을 경우 이동
                          if (item.url != null && item.url!.isNotEmpty) {
                            try {
                              context.push(item.url!);
                            } catch (_) {
                              // 딥링크 이동 실패 시 무시
                            }
                          }
                        },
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
                                          Text(
                                            item.title,
                                            style: AppTextStyles.bodySmall
                                                .copyWith(
                                                  fontWeight: FontWeight.bold,
                                                  color:
                                                      item.isRead
                                                          ? colors.textSecondary
                                                          : colors.textPrimary,
                                                ),
                                          ),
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
                    );
                  },
                ),
      ),
    );
  }

  IconData _getNotificationIcon(String type) {
    switch (type) {
      case 'schedule':
        return Icons.calendar_month_outlined;
      case 'expense':
        return Icons.account_balance_wallet_outlined;
      case 'chat':
        return Icons.chat_bubble_outline;
      case 'invite':
        return Icons.person_add_alt_outlined;
      case 'general':
      default:
        return Icons.notifications_none_outlined;
    }
  }

  String _formatDate(String isoString) {
    try {
      final date = DateTime.parse(isoString);
      final now = DateTime.now();
      final difference = now.difference(date);

      if (difference.inMinutes < 60) {
        return '${difference.inMinutes}분 전';
      } else if (difference.inHours < 24) {
        return '${difference.inHours}시간 전';
      } else {
        return '${date.month}월 ${date.day}일';
      }
    } catch (_) {
      return '';
    }
  }
}
