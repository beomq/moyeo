import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/app/app_router.dart';
import 'package:moyeo/app/text_scale_policy.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/navigation/invite_link_controller.dart';
import 'package:moyeo/core/theme/app_theme.dart';

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  late final InviteLinkController _inviteLinks;

  @override
  void initState() {
    super.initState();
    _inviteLinks = sl<InviteLinkController>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_inviteLinks.start(appRouter.go));
    });
  }

  @override
  void dispose() {
    unawaited(_inviteLinks.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp.router(
      title: 'Moyeo',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      locale: const Locale('ko', 'KR'),
      supportedLocales: const [Locale('ko', 'KR'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder:
          (context, child) =>
              applyAppTextScale(context, child ?? const SizedBox.shrink()),
      routerConfig: appRouter,
    );
  }
}
