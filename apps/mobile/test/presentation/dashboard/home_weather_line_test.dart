import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/dashboard/screens/trip_dashboard_tab.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_fx_calculator_card.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_weather_card.dart';

import '../../support/golden_fonts.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';

import 'home_weather_fixture.dart';

void main() {
  setUpAll(loadGoldenFonts);
  final weather = find.byType(DashboardWeatherCard);
  final fx = find.byType(DashboardFxCalculatorCard);
  final pair = find.byType(DashboardSummaryCards);
  final sheet = find.byKey(const Key('all-stop-weather-sheet'));

  testWidgets('높이가 정해진 화면에서 각 카드가 남는 공간을 차지하지 않는다', (tester) async {
    await pumpHome(tester, homeState());
    final cards = [tester.widget(weather), tester.widget(fx)];
    final heights = <double>[];
    for (final card in cards) {
      await tester.pumpWidget(
        MaterialApp(
          theme: lightTheme,
          home: Scaffold(
            body: Center(child: SizedBox(width: 360, child: card)),
          ),
        ),
      );
      heights.add(tester.getSize(find.byWidget(card)).height);
    }
    expect(heights, everyElement(inInclusiveRange(44, 48)));
  });

  for (final size in homeSizes) {
    for (final scale in [1.0, 1.1, 1.2]) {
      for (final theme in Brightness.values) {
        testWidgets('로딩과 정상 두 버튼의 위치 유지: $size $scale $theme', (tester) async {
          Future<void> show(TripDashboardState state) => pumpHome(
            tester,
            state,
            size: size,
            scale: scale,
            brightness: theme,
          );
          await show(const TripDashboardState());
          final loading = tester.getRect(pair);
          await show(homeState());
          final left = tester.getRect(weather);
          final right = tester.getRect(fx);
          expect(tester.getRect(pair), loading);
          expect(left.height, greaterThanOrEqualTo(44));
          expect(right.height, greaterThanOrEqualTo(44));
          expect(left.overlaps(right), isFalse);
          if (size.width == 320) {
            expect(left.bottom, lessThanOrEqualTo(right.top));
            expect(left.width, right.width);
          } else {
            expect(left.center.dy, right.center.dy);
            expect(loading.height, 48);
          }
          expect(find.text('100엔 = 942원'), findsOneWidget);
          expect(find.textContaining('내일'), findsNothing);
          expect(find.textContaining('차단제'), findsNothing);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('날씨 창의 바탕은 화면 끝까지 채우고 예보는 안전 영역 안에 둔다', (tester) async {
    await pumpHome(tester, homeState(), size: const Size(390, 844));
    await tester.tap(weather);
    await tester.pumpAndSettle();

    expect(tester.getBottomLeft(sheet).dy, 844);
    final list = find.descendant(of: sheet, matching: find.byType(ListView));
    expect(tester.getBottomLeft(list).dy, lessThanOrEqualTo(844 - 34));
  });

  testWidgets('각 칸의 읽기 이름과 누르기가 서로 다른 창에 연결된다', (tester) async {
    await pumpHome(tester, homeState());
    for (final (card, label, title) in [
      (weather, '날씨 자세히, 도쿄 8° 맑음', '여행지 전체 날씨'),
      (fx, '환율 계산기, 100엔 = 942원', '환율 계산기'),
    ]) {
      final node = tester.getSemantics(card);
      expect(node.label, label);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(node.rect.height, greaterThanOrEqualTo(44));
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      await tester.tap(find.byTooltip('닫기'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsNothing);
    }
  });

  testWidgets('같은 도시 두 번째 방문에만 안내와 내일 예보를 붙인다', (tester) async {
    await pumpHome(tester, homeState(multiple: true, code: 51));
    expect(find.text('도쿄 외 2곳 8° 이슬비'), findsOneWidget);
    expect(tester.getSize(pair).height, 48);
    expect(find.textContaining('우산'), findsNothing);
    await tester.tap(weather);
    await tester.pumpAndSettle();
    final selected = find.byKey(const ValueKey('weather-period-visit-27'));
    for (final text in ['가벼운 우산을 챙기세요', '8° 이슬비 · 내일 구름 조금']) {
      expect(find.text(text), findsOneWidget);
      expect(
        find.descendant(of: selected, matching: find.text(text)),
        findsOneWidget,
      );
    }
    expect(find.text('12/26'), findsOneWidget);
    expect(find.text('10° / 3°'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('가마쿠라'),
      100,
      scrollable: find.descendant(of: sheet, matching: find.byType(Scrollable)),
    );
    expect(find.text('12/28'), findsNWidgets(2));
  });

  testWidgets('내일이 없으면 첫날 날씨와 기간 안내를 사용한다', (tester) async {
    final state = homeState(code: 71, tomorrow: null);
    await pumpHome(
      tester,
      state.copyWith(currentTemp: null, currentWeatherCode: null),
    );
    expect(find.text('10° 눈'), findsOneWidget);
    await tester.tap(weather);
    await tester.pumpAndSettle();
    expect(find.textContaining('선택한 체류 기간의 예보'), findsOneWidget);
    expect(find.text('길이 미끄러우니 조심하세요'), findsOneWidget);
    expect(find.textContaining('내일'), findsNothing);
  });

  testWidgets('긴 도시 이름과 방문 수는 홈과 날씨 창에서 잘리지 않는다', (tester) async {
    await pumpHome(tester, homeState(city: longCity, multiple: true));
    void visible(Finder scope, String name) {
      final label = find.descendant(of: scope, matching: find.text(name));
      final paragraph = tester.renderObject<RenderParagraph>(label);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(tester.getRect(label).right, lessThanOrEqualTo(382));
    }

    visible(weather, '$longCity 외 2곳 8° 맑음');
    await tester.tap(weather);
    await tester.pumpAndSettle();
    visible(find.byKey(const ValueKey('weather-period-visit-27')), longCity);
  });

  testWidgets('아직 먼 여행은 예보가 언제부터인지만 말하고 확인하라고 하지 않는다', (tester) async {
    const reason = '12월 12일부터 예보를 볼 수 있어요.';
    for (final size in homeSizes) {
      await pumpHome(
        tester,
        homeState(reason: reason).copyWith(
          weatherForecasts: const {
            'visit-27': StopWeatherForecast(
              unavailableReason: reason,
              opensOn: '12월 12일',
            ),
          },
        ),
        size: size,
      );
      expect(find.text('12월 12일부터 예보'), findsOneWidget);
      expect(find.text('예보 제공 불가'), findsNothing);
      expect(find.text('도시와 체류 기간을 확인해 주세요.'), findsNothing);
      expect(find.text(reason), findsNothing);
      expect(tester.takeException(), isNull);
    }
    await tester.tap(weather);
    await tester.pumpAndSettle();
    expect(find.text(reason), findsOneWidget);
  });

  for (final reason in [failed, noCity, '등록된 도시를 불러오지 못했어요.']) {
    testWidgets('예보 사유가 행 아래에 남고 도시가 있을 때만 창이 열린다: $reason', (tester) async {
      final hasCity = reason == failed;
      await pumpHome(
        tester,
        homeState(city: hasCity ? '도쿄' : '', reason: reason),
      );
      expect(find.text('예보 제공 불가'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(reason)).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(fx).dy),
      );
      expect(find.text('도시와 체류 기간을 확인해 주세요.'), findsOneWidget);
      expect(find.text('100엔 = 942원'), findsOneWidget);
      final data = tester.getSemantics(weather).getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), hasCity);
      await tester.tap(weather);
      await tester.pumpAndSettle();
      expect(sheet, hasCity ? findsOneWidget : findsNothing);
    });
  }

  for (final empty in [true, false]) {
    testWidgets('목적지가 없어도 날씨는 독립적으로 남는다: 도시 없음 $empty', (tester) async {
      final state = empty ? homeState(city: '', reason: noCity) : homeState();
      await pumpHome(tester, state.copyWith(destinationCurrencies: []));
      expect(find.text(empty ? noCity : '8° 맑음'), findsOneWidget);
      expect(find.text('목적지를 추가해 주세요'), findsOneWidget);
      expect(find.text('선택한 여행 도시가 없어요'), findsOneWidget);
      await tester.tap(fx);
      await tester.pumpAndSettle();
      expect(find.text('환율 계산을 사용하려면 여행 목적지를 추가해 주세요.'), findsOneWidget);
    });
  }

  testWidgets('환율 누락과 목적지 통화 조회 실패를 구별한다', (tester) async {
    await pumpHome(tester, homeState().copyWith(rates: null));
    expect(find.text('일본 엔을 원으로'), findsOneWidget);
    expect(find.text('환율 정보 없음'), findsOneWidget);
    await pumpHome(
      tester,
      homeState().copyWith(
        destinationCurrencies: [],
        destinationCurrenciesError: '목적지 통화를 불러올 수 없어요.',
      ),
    );
    expect(find.text('목적지 통화를 불러올 수 없어요'), findsOneWidget);
    expect(find.text('잠시 후 다시 시도해 주세요'), findsOneWidget);
    expect(find.text('환율 정보 없음'), findsNothing);
  });

  for (final (code, name) in [
    ('TWD', '대만 달러'),
    ('GBP', '파운드'),
    ('MAD', 'MAD'),
  ]) {
    testWidgets('표시와 읽기 이름에서 같은 통화를 쓴다: $code', (tester) async {
      final state = homeState().copyWith(
        destinationCurrencies: [code],
        sourceCurrency: code,
        rates: {code: 1, 'KRW': 1500},
      );
      await pumpHome(tester, state);
      final quote = '1${code == name ? ' ' : ''}$name = 1,500원';
      expect(find.text(quote), findsOneWidget);
      expect(tester.getSemantics(fx).label, contains(quote));
      await pumpHome(tester, state.copyWith(rates: null));
      expect(find.text('$name → 원'), findsOneWidget);
    });
  }
}
