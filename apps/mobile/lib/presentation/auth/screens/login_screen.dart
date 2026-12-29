import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/presentation/auth/viewmodels/apple_login_viewmodel.dart';
import 'package:moyeo/presentation/common_widgets/app_logo.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_content.dart';

class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key, this.invited = false});

  final bool invited;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final state = ref.watch(appleLoginViewModelProvider);
    final viewModel = ref.read(appleLoginViewModelProvider.notifier);
    final showsAppleLogin = ref.watch(
      appleLoginAvailabilityProvider.select(
        (availability) => availability.isAvailable,
      ),
    );

    ref.listen(appleLoginViewModelProvider, (previous, next) {
      final feedback = next.feedback;
      if (feedback == null || feedback.id == previous?.feedback?.id) return;
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(feedback.message)));
    });

    return Scaffold(
      backgroundColor: colors.background,
      body: WorkspaceContent(
        child: SafeArea(
          child: LayoutBuilder(
            builder:
                (context, constraints) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: IntrinsicHeight(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.s24,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Spacer(),
                            Center(child: AppLogo(size: 96)),
                            Gaps.h14,
                            Center(
                              child: Text(
                                '일정, 경비, 사진을 멤버들과 실시간 공유하세요',
                                textAlign: TextAlign.center,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                            const Spacer(),
                            if (invited) ...[
                              Container(
                                padding: AppSpacing.all16,
                                decoration: BoxDecoration(
                                  color: colors.surface,
                                  borderRadius: AppDecorations.borderLarge,
                                  border: Border.all(color: colors.border),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '초대 링크로 들어왔어요',
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                    Gaps.h4,
                                    Text(
                                      '로그인한 뒤 여행 이름을 보고 참여할지 정해요.',
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Gaps.h16,
                            ],
                            Semantics(
                              key: const Key('kakao'),
                              label:
                                  state.isLoadingMethod(LoginMethod.kakao)
                                      ? '카카오 로그인 중'
                                      : '카카오로 계속하기',
                              button: true,
                              enabled: !state.isLoading,
                              onTap:
                                  state.isLoading
                                      ? null
                                      : viewModel.signInWithKakao,
                              child: ExcludeSemantics(
                                child: CustomButton.kakao(
                                  text: '카카오로 계속하기',
                                  isLoading: state.isLoadingMethod(
                                    LoginMethod.kakao,
                                  ),
                                  enabled: !state.isLoading,
                                  onPressed: viewModel.signInWithKakao,
                                ),
                              ),
                            ),
                            Gaps.h12,
                            Semantics(
                              key: const Key('google'),
                              label:
                                  state.isLoadingMethod(LoginMethod.google)
                                      ? 'Google 로그인 중'
                                      : 'Google로 계속하기',
                              button: true,
                              enabled: !state.isLoading,
                              onTap:
                                  state.isLoading
                                      ? null
                                      : viewModel.signInWithGoogle,
                              child: ExcludeSemantics(
                                child: CustomButton.google(
                                  text: 'Google로 계속하기',
                                  isLoading: state.isLoadingMethod(
                                    LoginMethod.google,
                                  ),
                                  enabled: !state.isLoading,
                                  onPressed: viewModel.signInWithGoogle,
                                ),
                              ),
                            ),
                            if (showsAppleLogin) ...[
                              Gaps.h12,
                              Semantics(
                                key: const Key('apple'),
                                label:
                                    state.isLoadingMethod(LoginMethod.apple)
                                        ? 'Apple 로그인 중'
                                        : 'Apple로 계속하기',
                                button: true,
                                enabled: !state.isLoading,
                                onTap:
                                    state.isLoading
                                        ? null
                                        : viewModel.signInWithApple,
                                child: ExcludeSemantics(
                                  child: CustomButton.apple(
                                    text:
                                        state.isLoadingMethod(LoginMethod.apple)
                                            ? 'Apple 로그인 중'
                                            : 'Apple로 계속하기',
                                    isLoading: state.isLoadingMethod(
                                      LoginMethod.apple,
                                    ),
                                    enabled: !state.isLoading,
                                    onPressed: viewModel.signInWithApple,
                                  ),
                                ),
                              ),
                            ],
                            const Spacer(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
          ),
        ),
      ),
    );
  }
}
