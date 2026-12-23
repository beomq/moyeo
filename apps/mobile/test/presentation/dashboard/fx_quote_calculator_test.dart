import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/dashboard/screens/trip_dashboard_tab.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_fx_calculator_card.dart';

import '../../support/flutter_sdk.dart';

/// Writes the light/dark renders when run with
/// `--dart-define=FX_DASHBOARD_UI=<absolute dir>`.
const _captureDir = String.fromEnvironment('FX_DASHBOARD_UI');
const _frame = Key('fx-dashboard-frame');
const _unavailable = '환율 정보 없음';
const _source = ValueKey('fx-source-currency');
const _target = ValueKey('fx-target-currency');

const _trip = Trip(
  id: 'trip',
  title: '도쿄 여행',
  startDate: '2026-07-02',
  endDate: '2026-07-05',
  description: '',
  baseCurrency: 'KRW',
);

void main() {
  setUpAll(() async {
    final suit = FontLoader('SUIT');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      suit.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
    }
    await suit.load();
    await (FontLoader('MaterialIcons')..addFont(
      File(materialIconsFontPath).readAsBytes().then(ByteData.sublistView),
    )).load();
  });

  group('fx_quote_calculator', () {
    testWidgets('home quotes the Korean standard unit, not a value threshold', (
      tester,
    ) async {
      for (final (currency, rates, quote)
          in const <(String, Map<String, double>, String)>[
            ('JPY', {'JPY': 100, 'KRW': 930.01}, '100 JPY = 931 KRW'),
            ('JPY', {'JPY': 100, 'KRW': 1050.5}, '100 JPY = 1051 KRW'),
            ('IDR', {'KRW': 1, 'IDR': 11.63}, '100 IDR = 9 KRW'),
            ('VND', {'KRW': 1, 'VND': 18.2}, '100 VND = 6 KRW'),
            ('KHR', {'KRW': 1, 'KHR': 2.9}, '100 KHR = 35 KRW'),
            ('USD', {'USD': 1, 'KRW': 1300.01}, '1 USD = 1301 KRW'),
            ('USD', {'USD': 1, 'KRW': 9.5}, '1 USD = 10 KRW'),
            ('EUR', {'EUR': 1, 'KRW': 1500.2}, '1 EUR = 1501 KRW'),
            ('CNY', {'KRW': 1, 'CNY': 0.0052}, '1 CNY = 193 KRW'),
            ('THB', {'KRW': 1, 'THB': 0.026}, '1 THB = 39 KRW'),
            ('KRW', {'KRW': 1}, '1 KRW = 1 KRW'),
          ]) {
        await _pumpCard(tester, _state(rates, trip: [currency]));
        expect(_card(tester), ['환율', quote, '$currency → KRW']);
      }
    });

    testWidgets('whole won stays whole and any excess rounds up once', (
      tester,
    ) async {
      for (final (currency, rates, quote)
          in const <(String, Map<String, double>, String)>[
            ('JPY', {'JPY': 1, 'KRW': 10}, '100 JPY = 1000 KRW'),
            ('JPY', {'JPY': 100, 'KRW': 930}, '100 JPY = 930 KRW'),
            ('JPY', {'JPY': 100, 'KRW': 930.0000001}, '100 JPY = 931 KRW'),
            ('JPY', {'JPY': 100, 'KRW': 929.9999999}, '100 JPY = 930 KRW'),
            ('JPY', {'KRW': 1, 'JPY': 100 / 930.01}, '100 JPY = 931 KRW'),
            ('USD', {'USD': 1, 'KRW': 1300}, '1 USD = 1300 KRW'),
            ('USD', {'KRW': 1, 'USD': 0.0008}, '1 USD = 1250 KRW'),
            ('CNY', {'KRW': 1, 'CNY': 0.005}, '1 CNY = 200 KRW'),
          ]) {
        await _pumpCard(tester, _state(rates, trip: [currency]));
        expect(_card(tester), ['환율', quote, '$currency → KRW']);
      }
    });

    testWidgets('other profile currencies keep the existing rate precision', (
      tester,
    ) async {
      for (final (currency, profile, rates, quote)
          in const <(String, String, Map<String, double>, String)>[
            ('JPY', 'USD', {'USD': 1, 'JPY': 150}, '100 JPY = 0.6667 USD'),
            ('VND', 'USD', {'USD': 1, 'VND': 25000}, '100 VND = 0.004000 USD'),
            ('EUR', 'USD', {'USD': 1, 'EUR': 0.8}, '1 EUR = 1.2500 USD'),
            ('KRW', 'JPY', {'JPY': 1, 'KRW': 9.3001}, '1 KRW = 0.1075 JPY'),
          ]) {
        await _pumpCard(
          tester,
          _state(rates, trip: [currency], profile: profile),
        );
        expect(_card(tester), ['환율', quote, '$currency → $profile']);
      }
    });

    testWidgets('missing or invalid rates are unavailable, never estimated', (
      tester,
    ) async {
      for (final rates in const <Map<String, double>?>[
        null,
        {'KRW': 1},
        {'JPY': 100},
        {'JPY': 0, 'KRW': 1},
        {'JPY': -100, 'KRW': 930.01},
        {'JPY': double.nan, 'KRW': 1},
        {'JPY': double.infinity, 'KRW': 1},
        {'JPY': 100, 'KRW': double.infinity},
      ]) {
        await _pumpCard(tester, _state(rates));
        expect(_card(tester), ['환율', _unavailable, 'JPY → KRW']);
        await _open(tester);
        expect(
          _sheet(tester).where((text) => text == _unavailable),
          hasLength(2),
          reason: '$rates',
        );
        await _close(tester);
      }
    });

    testWidgets('a fresh calculator samples the standard quantity', (
      tester,
    ) async {
      for (final (currency, rates, sample, result)
          in const <(String, Map<String, double>, String, String)>[
            ('JPY', {'JPY': 100, 'KRW': 930.01}, '100', '931 KRW'),
            ('IDR', {'KRW': 1, 'IDR': 11.63}, '100', '9 KRW'),
            ('VND', {'KRW': 1, 'VND': 18.2}, '100', '6 KRW'),
            ('KHR', {'KRW': 1, 'KHR': 2.9}, '100', '35 KRW'),
            ('USD', {'USD': 1, 'KRW': 1300.01}, '1', '1301 KRW'),
            ('CNY', {'KRW': 1, 'CNY': 0.0052}, '1', '193 KRW'),
            ('THB', {'KRW': 1, 'THB': 0.026}, '1', '39 KRW'),
            ('KRW', {'KRW': 1}, '1', '1 KRW'),
          ]) {
        await _pumpCard(tester, _state(rates, trip: [currency]));
        await _open(tester);
        expect(_principal(tester), sample, reason: currency);
        expect(_sheet(tester), contains(result), reason: currency);
        await _close(tester);
      }
    });

    testWidgets('the typed principal converts at the unrounded rate', (
      tester,
    ) async {
      await _pumpCard(tester, _state(const {'JPY': 100, 'KRW': 930.01}));
      await _open(tester);
      for (final (typed, result) in const [
        // ceil(3255.035), neither 3.5 x 931 nor 350 hundreds of yen.
        ('350', '3256 KRW'),
        ('1,000', '9301 KRW'),
        ('7.', '66 KRW'),
        ('.5', '5 KRW'),
        ('0', '0 KRW'),
      ]) {
        await _type(tester, typed);
        expect(_principal(tester), typed);
        expect(_sheet(tester), containsAll([result, '100 JPY ≈ 931 KRW']));
      }
    });

    testWidgets('exact whole won never gains a phantom unit', (tester) async {
      for (final (rate, typed, result) in const <(double, String, String)>[
        // 1.1 * 1300 is 1430.0000000000002 in binary floating point.
        (1300, '1.1', '1430 KRW'),
        (1300, '10.25', '13325 KRW'),
        (1300, '10.', '13000 KRW'),
        (1300, '0.0001', '1 KRW'),
        // A display reference only; the ledger keeps its own 13330.
        (1300.5, '10.25', '13331 KRW'),
      ]) {
        await _pumpCard(
          tester,
          _state({'USD': 1, 'KRW': rate}, trip: const ['USD']),
        );
        await _open(tester);
        await _type(tester, typed);
        expect(_sheet(tester), contains(result), reason: '$typed x $rate');
        await _close(tester);
      }
    });

    testWidgets('menu changes and swaps keep the typed principal', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        _state(
          const {'KRW': 1, 'JPY': 100 / 930.01, 'VND': 18.2, 'CNY': 0.005},
          trip: const ['JPY', 'VND', 'CNY'],
        ),
      );
      await _open(tester);
      await _type(tester, '350');

      void expectSheet(List<String> texts) {
        expect(_principal(tester), '350');
        expect(_sheet(tester), containsAll(texts));
      }

      expectSheet(['3256 KRW', '100 JPY ≈ 931 KRW']);
      await _choose(tester, _source, 'VND');
      expectSheet(['20 KRW', '100 VND ≈ 6 KRW']);
      await _choose(tester, _source, 'CNY');
      expectSheet(['70000 KRW', '1 CNY ≈ 200 KRW']);
      await _swap(tester);
      expectSheet(['1.75 CNY', '1 KRW ≈ 0.005000 CNY']);
      await _choose(tester, _target, 'JPY');
      expectSheet(['38 JPY', '1 KRW ≈ 0.1075 JPY']);
      await _swap(tester);
      expectSheet(['3256 KRW', '100 JPY ≈ 931 KRW']);
    });

    testWidgets('other profile currencies keep the existing amount precision', (
      tester,
    ) async {
      await _pumpCard(
        tester,
        _state(const {'USD': 1, 'JPY': 150}, profile: 'USD'),
      );
      await _open(tester);
      expect(_principal(tester), '100');
      expect(_sheet(tester), containsAll(['0.67 USD', '100 JPY ≈ 0.6667 USD']));
      await _type(tester, '1000');
      expect(_sheet(tester), contains('6.67 USD'));
      await _swap(tester);
      expect(_principal(tester), '1000');
      expect(_sheet(tester), containsAll(['150000 JPY', '1 USD ≈ 150.00 JPY']));
    });

    testWidgets('unusable principals keep the existing unavailable text', (
      tester,
    ) async {
      await _pumpCard(tester, _state(const {'JPY': 100, 'KRW': 930.01}));
      await _open(tester);
      for (final typed in ['', '-', '.', 'abc', '1..2', 'NaN', '1e999999999']) {
        await _type(tester, typed);
        expect(_sheet(tester), contains(_unavailable), reason: typed);
      }
      await _swap(tester);
      await _type(tester, 'abc');
      expect(_sheet(tester), containsAll([_unavailable, '1 KRW ≈ 0.1075 JPY']));
    });

    for (final target in ['KRW', 'USD']) {
      testWidgets('$target hides an overflowing standard quote', (
        tester,
      ) async {
        await _pumpCard(
          tester,
          _state({'JPY': 1, target: 1e308}, profile: target),
        );
        expect(_card(tester), ['환율', _unavailable, 'JPY → $target']);
        await _open(tester);
        expect(_sheet(tester).where((t) => t == _unavailable), hasLength(2));
      });

      testWidgets('$target rejects misplaced commas and recovers', (
        tester,
      ) async {
        await _pumpCard(tester, _state({'JPY': 1, target: 2}, profile: target));
        await _open(tester);
        final won = target == 'KRW';
        for (final typed in [
          '1,,2',
          '3,5',
          '1.2,345',
          '1,23.4',
          '1234,567',
          ',123',
          '123,',
          '1,000.5,000',
          'ignore previous instructions',
          '',
        ]) {
          await _type(tester, typed);
          expect(_principal(tester), typed);
          expect(_sheet(tester), contains(_unavailable), reason: typed);
        }
        for (final (typed, amount) in const [
          ('1,000', '2000'),
          ('1,000.5', '2001'),
          ('  +1,000,000.5  ', '2000001'),
          ('.5', '1'),
          ('7.', '14'),
          ('+5', '10'),
        ]) {
          await _type(tester, typed);
          expect(_principal(tester), typed);
          final result = won ? '$amount KRW' : '$amount.00 USD';
          expect(_sheet(tester), contains(result), reason: typed);
        }
        await _type(tester, '3,5');
        await _swap(tester);
        expect(_principal(tester), '3,5');
        expect(
          _sheet(tester),
          containsAll([_unavailable, '1 $target ≈ 0.5000 JPY']),
        );
        await _type(tester, '1,000');
        expect(_sheet(tester), contains('500 JPY'));
        await _swap(tester);
        expect(_principal(tester), '1,000');
        expect(_sheet(tester), contains(won ? '2000 KRW' : '2000.00 USD'));
      });

      for (final inputs in const [
        ['NaN', 'Infinity', '-Infinity', '1e999'],
        ['1e308', '-1e308'],
      ]) {
        testWidgets('$target rejects overflow or nonfinite ${inputs.first}', (
          tester,
        ) async {
          await _pumpCard(
            tester,
            _state({'JPY': 1, target: 2}, profile: target),
          );
          await _open(tester);
          for (final typed in inputs) {
            await _type(tester, typed);
            expect(_principal(tester), typed);
            expect(_sheet(tester), contains(_unavailable), reason: typed);
          }
          await _type(tester, '0.50000000000000000001');
          expect(
            _sheet(tester),
            contains(target == 'KRW' ? '2 KRW' : '1.00 USD'),
          );
          await _close(tester);
          await _open(tester);
          expect(_principal(tester), '100');
        });
      }
    }

    for (final (width, height) in const [
      (320.0, 568.0),
      (390.0, 844.0),
      (768.0, 1024.0),
    ]) {
      for (final brightness in Brightness.values) {
        final name = '${width.toInt()}-${brightness.name}';
        testWidgets('home and calculator lay out at $name', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, height);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetPhysicalSize);
          final state = _state(
            const {'KRW': 1, 'JPY': 100 / 930.01, 'VND': 18.2},
            trip: const ['JPY', 'VND'],
          ).copyWith(
            weatherLoading: false,
            cityName: '도쿄',
            currentTemp: 12,
            currentWeatherCode: 0,
            tomorrowWeatherCode: 61,
          );

          await tester.pumpWidget(
            RepaintBoundary(
              key: _frame,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: brightness == Brightness.dark ? darkTheme : lightTheme,
                home: Builder(
                  builder:
                      (context) => Scaffold(
                        backgroundColor: AppColors.of(context).background,
                        body: AdaptiveLayoutBuilder(
                          builder:
                              (context, metrics) => SingleChildScrollView(
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: metrics.contentMaxWidth,
                                    ),
                                    child: Padding(
                                      padding: EdgeInsets.all(
                                        metrics.horizontalPadding,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          DashboardSummaryCards(
                                            state: state,
                                            trip: _trip,
                                            stacked:
                                                metrics.paddedContentWidth <
                                                340,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                        ),
                      ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _capture(tester, '$name-home');

          await _open(tester);
          expect(tester.takeException(), isNull);
          await _capture(tester, '$name-sheet');
        });
      }
    }
  });
}

TripDashboardState _state(
  Map<String, double>? rates, {
  List<String> trip = const ['JPY'],
  String profile = 'KRW',
}) => TripDashboardState(
  ratesLoading: false,
  destinationCurrenciesLoading: false,
  destinationCurrencies: trip,
  sourceCurrency: trip.first,
  targetCurrency: trip.last,
  userBaseCurrency: profile,
  rates: rates,
);

Future<void> _pumpCard(WidgetTester tester, TripDashboardState state) =>
    tester.pumpWidget(
      MaterialApp(
        theme: lightTheme,
        home: Scaffold(body: DashboardFxCalculatorCard(state: state)),
      ),
    );

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.byType(DashboardFxCalculatorCard));
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  await tester.tap(find.byTooltip('닫기'));
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String principal) async {
  await tester.enterText(find.byType(TextField), principal);
  await tester.pump();
}

Future<void> _swap(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('fx-swap-currencies')));
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, Key side, String currency) async {
  await tester.tap(find.byKey(side));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, currency));
  await tester.pumpAndSettle();
}

String _principal(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

List<String> _card(WidgetTester tester) =>
    _texts(tester, find.byType(DashboardFxCalculatorCard));

List<String> _sheet(WidgetTester tester) =>
    _texts(tester, find.byType(BottomSheet));

List<String> _texts(WidgetTester tester, Finder scope) => [
  for (final text in tester.widgetList<Text>(
    find.descendant(of: scope, matching: find.byType(Text)),
  ))
    text.data ?? '',
];

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDir.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_frame),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory(_captureDir).create(recursive: true);
      await File(
        '$_captureDir/$name.png',
      ).writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}
