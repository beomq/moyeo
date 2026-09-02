import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/app/app_router.dart';
import 'package:moyeo/app/text_scale_policy.dart';

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Moyeo',
      debugShowCheckedModeBanner: false,
      theme: lightTheme,
      darkTheme: darkTheme,
      themeMode: ThemeMode.system,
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
