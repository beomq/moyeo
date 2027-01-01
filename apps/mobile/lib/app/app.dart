import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/app/app_router.dart';
import 'package:moyeo/app/push_gate.dart';
import 'package:moyeo/app/text_scale_policy.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/navigation/invite_link_controller.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/push_inbox.dart';
import 'package:moyeo/core/util/push_notification_helper.dart';
import 'package:moyeo/data/providers/auth_provider.dart';

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  late final InviteLinkController _inviteLinks;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _inviteLinks = sl<InviteLinkController>();
    final push = sl<PushNotificationHelper>();
    ref.listenManual(currentWorkspaceViewerProvider, (_, viewer) {
      unawaited(push.viewerChanged(viewer?.userId));
    }, fireImmediately: true);
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(push.registerOnLogin()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_inviteLinks.start(appRouter.go));
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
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
          (context, child) => applyAppTextScale(
            context,
            PushGate(
              router: appRouter,
              push: sl<PushNotificationHelper>(),
              inbox: sl.isRegistered<PushInbox>() ? sl<PushInbox>() : null,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
      routerConfig: appRouter,
    );
  }
}
