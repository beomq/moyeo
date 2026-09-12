import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';

import '../../support/flutter_sdk.dart';
import 'fake_global_trip_gateway.dart';

void main() {
  setUpAll(() async {
    final suit =
        FontLoader('SUIT')
          ..addFont(rootBundle.load('assets/fonts/SUIT-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/SUIT-Medium.ttf'))
          ..addFont(rootBundle.load('assets/fonts/SUIT-SemiBold.ttf'))
          ..addFont(rootBundle.load('assets/fonts/SUIT-Bold.ttf'));
    await suit.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(_font(materialIconsFontPath));
    await icons.load();
  });

  for (final brightness in Brightness.values) {
    testWidgets('global city picker ${brightness.name} surface', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(() {
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
      });
      final gateway = FakeGlobalTripGateway();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(gateway),
            currentWorkspaceViewerProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            theme: lightTheme,
            darkTheme: darkTheme,
            themeMode:
                brightness == Brightness.dark
                    ? ThemeMode.dark
                    : ThemeMode.light,
            home: const RepaintBoundary(
              key: Key('global-city-picker-golden'),
              child: GlobalCityPickerScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byKey(const Key('global-city-picker-golden')),
        matchesGoldenFile(
          'goldens/global_trip/city_picker_${brightness.name}.png',
        ),
      );
    });
  }
}

Future<ByteData> _font(String path) async =>
    ByteData.sublistView(await File(path).readAsBytes());
