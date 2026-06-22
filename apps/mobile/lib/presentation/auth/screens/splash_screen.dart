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
    await Future.delayed(const Duration(milliseconds: 400)); // 로고 노출용 최소 딜레이
    if (!mounted) return;

    final session = ref.read(authRepositoryProvider).currentSession;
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
            const AppLogo(size: 92),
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
