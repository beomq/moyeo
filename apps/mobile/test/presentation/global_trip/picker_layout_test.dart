import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/global_trip/city_picker/global_city_picker_screen.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';

import '../../support/flutter_sdk.dart';
import 'picker_catalog.dart';

const _capture = String.fromEnvironment('PICKER_CAPTURE');
const _root = Key('picker-layout');

Future<void> _snap(WidgetTester tester, String name) async {
  if (_capture.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_root),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$_capture-$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  final catalog = PickerCatalog();
  setUpAll(() async {
    final suit = FontLoader('SUIT');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      suit.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
    }
    await suit.load();
    await (FontLoader('MaterialIcons')..addFont(
      Future.value(
        ByteData.sublistView(File(materialIconsFontPath).readAsBytesSync()),
      ),
    )).load();
  });
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(768, 1024),
  ]) {
    for (final scale in [1.0, 1.35]) {
      for (final brightness in Brightness.values) {
        final name = '${size.width.toInt()}-$scale-${brightness.name}';
        testWidgets('picker layout $name', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewInsets);
          expect(catalog.countries, hasLength(87));
          expect(
            catalog.citiesByCountry.values.expand((v) => v),
            hasLength(1023),
          );
          for (final selected in [false, true]) {
            final scenario = '$name-${selected ? 'multi' : 'empty'}';
            await tester.pumpWidget(
              ProviderScope(
                key: UniqueKey(),
                overrides: [
                  currentWorkspaceViewerProvider.overrideWithValue(null),
                  globalTripGatewayProvider.overrideWithValue(catalog),
                ],
                child: MaterialApp(
                  theme:
                      brightness == Brightness.light ? lightTheme : darkTheme,
                  builder:
                      (context, child) => MediaQuery(
                        data: MediaQuery.of(
                          context,
                        ).copyWith(textScaler: TextScaler.linear(scale)),
                        child: child!,
                      ),
                  home: RepaintBoundary(
                    key: _root,
                    child: GlobalCityPickerScreen(
                      initialSelections: [
                        if (selected) ...[
                          GlobalDestinationSelection.catalog(
                            catalog.byName('JP', '유후인'),
                          ),
                          GlobalDestinationSelection.catalog(
                            catalog.byName('JP', '오사카'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await _snap(tester, scenario);
            if (_capture.isEmpty && size.width == 390 && scale == 1) {
              await expectLater(
                find.byKey(_root),
                matchesGoldenFile('goldens/global_trip/catalog_$scenario.png'),
              );
            }
          }
          await tester.enterText(find.byType(TextField), '도쿄');
          tester.view.viewInsets = FakeViewPadding(
            bottom: size.width == 320 ? 240 : 300,
          );
          await tester.pump(const Duration(milliseconds: 250));
          await tester.pumpAndSettle();
          await _snap(tester, '$name-keyboard');
          final submit = find.byKey(const Key('city-picker-submit'));
          expect(tester.getSize(submit).height, 52);
          expect(
            tester.getBottomLeft(submit).dy,
            lessThanOrEqualTo(size.height - tester.view.viewInsets.bottom),
          );
          final tokyo = find.descendant(
            of: find.byType(ListView),
            matching: find.text('도쿄'),
          );
          expect(tokyo.hitTestable(), findsOneWidget);
          await tester.tap(tokyo);
          await tester.pump();
          expect(find.text('선택한 도시 3곳 추가'), findsOneWidget);
          expect(submit.hitTestable(), findsOneWidget);
        });
      }
    }
  }
}
