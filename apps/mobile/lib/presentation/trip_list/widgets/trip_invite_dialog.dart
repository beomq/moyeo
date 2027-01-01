import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_borders.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/common_widgets/viewer_feedback.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/common_widgets/touch_area.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_text_extent.dart';

class TripInviteDialog extends ConsumerStatefulWidget {
  const TripInviteDialog({super.key});

  @override
  ConsumerState<TripInviteDialog> createState() => _TripInviteDialogState();
}

class _TripInviteDialogState extends ConsumerState<TripInviteDialog> {
  final _inviteController = TextEditingController();
  bool _isLoading = false;
  String? _notice;

  String _refusalMessage(Exception error) => switch (error) {
    InviteRefusal.unavailable => '더는 쓸 수 없는 초대예요. 여행장에게 다시 초대해 달라고 해 주세요.',
    InviteRefusal.emailMismatch => '초대받은 계정으로 로그인한 뒤 다시 참여해 주세요.',
    // 예전 문자열 오류는 알려진 안내만 표시하고 서버 응답은 내보내지 않는다.
    _ => switch (error.toString()) {
      'Exception: 초대 코드 형식이 올바르지 않아요.' =>
        '초대 코드 형식을 확인해 주세요. 받은 링크를 그대로 넣어도 돼요.',
      'Exception: 만료된 초대' => '참여하지 못했어요. 만료된 초대',
      _ => '여행에 참여하지 못했어요. 잠시 후 다시 시도해 주세요.',
    },
  };

  @override
  void dispose() {
    _inviteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = AppColors.of(context);
    const title = '초대 코드로 참여';
    const closeIcon = 16.0;
    const closeSize = closeIcon + AppSpacing.s6 * 2;
    final titleLine =
        textExtent(context, title, AppTextStyles.titleMedium).height;

    return Dialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(borderRadius: AppDecorations.borderXLarge),
      child: SingleChildScrollView(
        child: TouchArea(
          padding: AppSpacing.all24,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 좁은 화면에서는 제목이 두 줄이 되고, 닫기는 첫 줄 높이에 선다.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: max(0, (closeSize - titleLine) / 2),
                      ),
                      child: const Text(
                        title,
                        style: AppTextStyles.titleMedium,
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                      top: max(0, (titleLine - closeSize) / 2),
                    ),
                    child: TouchTarget(
                      child: PressInk(
                        onTap: () => Navigator.pop(context),
                        decoration: BoxDecoration(
                          color:
                              isDark
                                  ? const Color(0xFF1E1E24)
                                  : const Color(0xFFF1F5F9),
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.s6),
                          child: Icon(
                            Icons.close,
                            size: closeIcon,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Gaps.h16,
              Text(
                '받은 초대 링크나 초대 코드를 넣어 주세요.',
                style: AppTextStyles.caption.copyWith(
                  color: colors.textSecondary,
                  height: 1.5,
                ),
              ),
              Gaps.h16,
              TextField(
                controller: _inviteController,
                readOnly: _isLoading,
                onChanged: (_) {
                  if (_notice != null) setState(() => _notice = null);
                },
                maxLines: 1,
                style: TextStyle(
                  color: isDark ? Colors.white : colors.textPrimary,
                  fontSize: 14,
                ),
                decoration: InputDecoration(
                  filled: true,
                  fillColor:
                      isDark
                          ? const Color(0xFF1E1E24)
                          : const Color(0xFFF9FAFB),
                  hintText: '초대 링크나 코드 붙여 넣기',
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
              if (_notice case final message?) ...[
                Gaps.h8,
                Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: AppTextStyles.caption.copyWith(
                      color: Theme.of(context).colorScheme.error,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
              Gaps.h24,
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed:
                          _isLoading ? null : () => Navigator.pop(context),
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
                                  _notice = null;
                                });

                                final feedback = ViewerFeedback(context);
                                final route = ModalRoute.of(context);
                                final trips = ref.read(tripListViewModelProvider.notifier);
                                final result = await trips.acceptTripInvite(input);
                                if (!feedback.current) {
                                  if (mounted) setState(() => _isLoading = false);
                                  return;
                                }

                                await result.when<Future<void>>(
                                  success: (newTripId) async {
                                    feedback.show('여행에 참여했어요.');
                                    await trips.loadTrips();

                                    if (!feedback.current ||
                                        !mounted ||
                                        !context.mounted ||
                                        route?.isCurrent != true) {
                                      return;
                                    }

                                    if (Navigator.canPop(context)) {
                                      Navigator.pop(context);
                                    }

                                    context.push('/trips/$newTripId');
                                  },
                                  failure: (error) async {
                                    if (!mounted || route?.isActive != true) {
                                      feedback.show(_refusalMessage(error));
                                      return;
                                    }
                                    setState(() {
                                      _notice = _refusalMessage(error);
                                    });
                                  },
                                );

                                if (mounted && route?.isActive == true) {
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
                                '참여하기',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
