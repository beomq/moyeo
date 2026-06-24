import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/common_widgets/app_logo.dart';
import 'package:moyeo/presentation/common_widgets/loading_indicator.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _checkAuth();
  }

  Future<void> _checkAuth() async {
    // 로고/브랜딩 최소 노출 시간을 보장하면서 auth 체크와 병렬 실행
    final authRepo = ref.read(authRepositoryProvider);
    final session = authRepo.currentSession;
    await Future.delayed(const Duration(milliseconds: 150));
    if (!mounted) return;

    if (session != null) {
      context.go('/trips');
    } else {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Scaffold(
      backgroundColor: colors.background,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppLogo(size: 92),
            Gaps.h14,
            Text(
              '메이트와 함께하는 스마트한 여행',
              style: TextStyle(fontSize: 14, color: colors.textSecondary),
            ),
            const SizedBox(height: 36),
            const LoadingIndicator(),
          ],
        ),
      ),
    );
  }
}
