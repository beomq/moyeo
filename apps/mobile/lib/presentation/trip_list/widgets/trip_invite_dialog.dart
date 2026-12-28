import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';

class TripInviteDialog extends ConsumerStatefulWidget {
  const TripInviteDialog({super.key});

  @override
  ConsumerState<TripInviteDialog> createState() => _TripInviteDialogState();
}

class _TripInviteDialogState extends ConsumerState<TripInviteDialog> {
  final _inviteController = TextEditingController();
  bool _isLoading = false;

  @override
  void dispose() {
    _inviteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);

    return Dialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: AppDecorations.borderXLarge),
      child: SingleChildScrollView(
        padding: AppSpacing.all24,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('초대 코드로 여행 참가 🔗', style: AppTextStyles.titleMedium),
                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    padding: const EdgeInsets.all(AppSpacing.s6),
                    decoration: BoxDecoration(
                      color:
                          isDark
                              ? const Color(0xFF1E1E24)
                              : const Color(0xFFF1F5F9),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.close,
                      size: 16,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            Gaps.h16,
            Text(
              '공유받은 웹 초대 링크 또는 초대 코드를 입력해 주세요.',
              style: AppTextStyles.caption.copyWith(
                color: colors.textSecondary,
                height: 1.5,
              ),
            ),
            Gaps.h16,
            TextField(
              controller: _inviteController,
              maxLines: 1,
              style: TextStyle(
                color: isDark ? Colors.white : colors.textPrimary,
                fontSize: 14,
              ),
              decoration: InputDecoration(
                filled: true,
                fillColor:
                    isDark ? const Color(0xFF1E1E24) : const Color(0xFFF9FAFB),
                hintText: 'https://.../invite/토큰 또는 토큰값 입력',
                hintStyle: TextStyle(
                  color: isDark ? Colors.white38 : colors.textSecondary,
                  fontSize: 13,
                ),
                border: OutlineInputBorder(
                  borderRadius: AppDecorations.borderLarge,
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: AppDecorations.borderLarge,
                  borderSide: const BorderSide(
                    color: AppColors.primary,
                    width: AppBorders.widthRegular,
                  ),
                ),
                contentPadding: AppSpacing.all16,
              ),
            ),
            Gaps.h24,
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _isLoading ? null : () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      padding: AppSpacing.v14,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      side: BorderSide(
                        color:
                            isDark
                                ? const Color(0xFF2A2A38)
                                : Colors.grey.shade300,
                      ),
                    ),
                    child: Text(
                      '취소',
                      style: TextStyle(
                        color: isDark ? Colors.white70 : colors.textSecondary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                Gaps.w12,
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.buttonBackground,
                      foregroundColor: Colors.white,
                      padding: AppSpacing.v14,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                    onPressed:
                        _isLoading
                            ? null
                            : () async {
                              final input = _inviteController.text.trim();
                              if (_isLoading || input.isEmpty) return;

                              setState(() {
                                _isLoading = true;
                              });

                              final result = await ref
                                  .read(tripListViewModelProvider.notifier)
                                  .acceptTripInvite(input);

                              if (!mounted || !context.mounted) return;
                              final route = ModalRoute.of(context);
                              if (route == null || !route.isCurrent) return;

                              await result.when<Future<void>>(
                                success: (newTripId) async {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('여행 초대를 수락하고 참여하였습니다!'),
                                    ),
                                  );
                                  await ref
                                      .read(tripListViewModelProvider.notifier)
                                      .loadTrips();

                                  if (!mounted ||
                                      !context.mounted ||
                                      !route.isCurrent) {
                                    return;
                                  }

                                  if (Navigator.canPop(context)) {
                                    Navigator.pop(context);
                                  }

                                  context.push('/trips/$newTripId');
                                },
                                failure: (error) async {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '참가 실패: ${error.toString().replaceAll('Exception: ', '')}',
                                      ),
                                    ),
                                  );
                                },
                              );

                              if (mounted && route.isCurrent) {
                                setState(() {
                                  _isLoading = false;
                                });
                              }
                            },
                    child:
                        _isLoading
                            ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                            : const Text(
                              '참가하기',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
