import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_logo.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';

class LoginScreen extends ConsumerWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authRepository = ref.watch(authRepositoryProvider);

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              const Center(child: AppLogo(size: 96)),
              Gaps.h14,
              Center(
                child: Text(
                  '일정, 경비, 사진을 멤버들과 실시간 공유하세요',
                  style: TextStyle(
                    fontSize: 14,
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
              const Spacer(),
              // 카카오 로그인 공통 버튼
              CustomButton.kakao(
                text: '카카오톡으로 시작하기',
                onPressed: () async {
                  final result = await authRepository.signInWithKakao();

                  // Result 패턴을 통해 컴파일 타임 안전성 확보
                  result.when(
                    success: (_) async {
                      await PushNotificationHelper.registerOnLogin();
                      if (context.mounted) {
                        context.go('/trips');
                      }
                    },
                    failure: (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              error.toString().replaceAll('Exception: ', ''),
                            ),
                          ),
                        );
                      }
                    },
                  );
                },
              ),
              Gaps.h12,
              // 구글 로그인 공통 버튼
              CustomButton.google(
                text: 'Google 계정으로 시작하기',
                onPressed: () async {
                  final result = await authRepository.signInWithGoogle();

                  result.when(
                    success: (_) async {
                      await PushNotificationHelper.registerOnLogin();
                      if (context.mounted) {
                        context.go('/trips');
                      }
                    },
                    failure: (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              error.toString().replaceAll('Exception: ', ''),
                            ),
                          ),
                        );
                      }
                    },
                  );
                },
              ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}
