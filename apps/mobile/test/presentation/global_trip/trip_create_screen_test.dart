import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/destination_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/global_trip_selection.dart';
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_controller.dart';
import 'package:moyeo/presentation/global_trip/trip_create/global_trip_create_screen.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../support/golden_fonts.dart';
import 'fake_global_trip_gateway.dart';

final _submit = find.byKey(const Key('create-trip-submit'));
final _notice = find.byKey(const Key('trip-create-error'));
final _cities = [
  for (final name in ['도쿄', '요코하마', '하코네'])
    GlobalDestinationSelection.catalog(
      city(id: name, country: 'JP', name: name),
    ),
];
final _trip = DateTimeRangeValue(
  DateTime(2026, 12, 27),
  DateTime(2026, 12, 31),
);

Future<GlobalTripCreateController> _open(
  WidgetTester t,
  GlobalTripGateway gateway, {
  Size size = const Size(466, 678),
  double scale = 1,
  bool dark = false,
  List<String>? created,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  if (size.width == 466 || size.width == 951) {
    t.view.padding =
        t.view.viewPadding = const FakeViewPadding(right: 84, bottom: 34);
  }
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(null),
        globalTripGatewayProvider.overrideWithValue(gateway),
      ],
      child: MaterialApp(
        theme: dark ? darkTheme : lightTheme,
        home: GlobalTripCreateScreen(onCreated: (id) => created?.add(id)),
      ),
    ),
  );
  await t.enterText(find.byKey(const Key('trip-title')), '도쿄와 요코하마 겨울 여행');
  return ProviderScope.containerOf(
    t.element(find.byType(GlobalTripCreateScreen)),
  ).read(globalTripCreateControllerProvider.notifier);
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  final size = t.getSize(target);
  expect(size.shortestSide, greaterThanOrEqualTo(44));
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  setUpAll(loadGoldenFonts);
  testWidgets(
    'optional city dates open only after trip dates, then clear to null',
    (t) async {
      final gateway = FakeGlobalTripGateway();
      final form = await _open(t, gateway);
      expect(find.text('도시 고르기'), findsOneWidget);
      expect(t.widget<CustomButton>(_submit).enabled, isFalse);
      form.setDestinations([_cities.first]);
      await t.pump();
      expect(find.text('1 도쿄'), findsOneWidget);
      expect(find.text('여행 날짜를 먼저 정하면 도시별 날짜를 고를 수 있어요.'), findsOneWidget);
      form.setDates(_trip);
      await t.pump();
      expect(find.text('여행 날짜 · 5일'), findsOneWidget);
      expect(find.text('2026년 12월 27~31일'), findsOneWidget);
      expect(find.text('날짜 미정'), findsNothing);
      expect(t.widget<CustomButton>(_submit).enabled, isTrue);
      await _tap(t, find.byKey(const Key('show-city-dates')));
      expect(find.text('날짜 미정'), findsOneWidget);
      await _tap(t, find.byKey(const Key('destination-date-도쿄')));
      final calendar = find.byType(DateRangePickerDialog);
      final picker = t.widget<DateRangePickerDialog>(calendar);
      expect((picker.firstDate, picker.lastDate), (_trip.start, _trip.end));
      Navigator.of(
        t.element(calendar),
      ).pop(DateTimeRange(start: _trip.start, end: DateTime(2026, 12, 29)));
      await t.pumpAndSettle();
      expect(find.text('12월 27~29일'), findsOneWidget);
      form.setDates(DateTimeRangeValue(DateTime(2026, 12, 28), _trip.end));
      await t.pump();
      expect(find.text('여행 날짜를 벗어났어요. 다시 골라 주세요.'), findsOneWidget);
      expect(t.widget<CustomButton>(_submit).enabled, isFalse);
      await _tap(t, find.byKey(const Key('destination-date-clear-도쿄')));
      expect(find.text('날짜 미정'), findsOneWidget);
      await t.tap(_submit);
      await t.pumpAndSettle();
      expect(gateway.stops.single.localStartDate, isNull);
      expect(gateway.stops.single.localEndDate, isNull);
    },
  );

  testWidgets('month and year boundaries and single days stay unambiguous', (
    t,
  ) async {
    final form = await _open(t, FakeGlobalTripGateway());
    final end = DateTime(2027, 1, 2);
    form.setDestinations(_cities);
    form.setDates(DateTimeRangeValue(DateTime(2026, 11, 30), _trip.end));
    await t.pump();
    expect(find.text('2026년 11월 30일~12월 31일'), findsOneWidget);
    expect(find.text('1 도쿄  ·  2 요코하마  ·  3 하코네'), findsOneWidget);
    form.setDates(DateTimeRangeValue(_trip.start, end));
    form.setDestinationDates('도쿄', DateTimeRangeValue(_trip.end, end));
    form.setDestinationDates('하코네', DateTimeRangeValue(end, end));
    await t.pump();
    expect(find.text('2026년 12월 27일~2027년 1월 2일'), findsOneWidget);
    expect(find.text('12월 31일~1월 2일'), findsOneWidget);
    expect(find.text('1월 2일'), findsOneWidget);
    expect(find.text('날짜 미정'), findsOneWidget);
  });

  testWidgets(
    'two taps during creation show one pending request then a visible failure',
    (t) async {
      final gateway = _HeldCreation();
      final form = await _open(t, gateway);
      form.setDestinations(_cities);
      form.setDates(_trip);
      await t.pumpAndSettle();
      await t.tap(_submit);
      await t.tap(_submit);
      await t.pump();
      expect(gateway.createCalls, 1);
      expect(t.widget<CustomButton>(_submit).isLoading, isTrue);
      expect(gateway.stops, isEmpty);
      gateway.answer.complete(Result.failure(Exception('SocketException')));
      await t.pumpAndSettle();
      _expectNotice(t);
      expect(find.text('여행을 만들지 못했어요. 잠시 뒤 다시 눌러 주세요.'), findsOneWidget);
      expect(find.textContaining('SocketException'), findsNothing);
      expect(t.widget<CustomButton>(_submit).enabled, isTrue);
    },
  );

  testWidgets('one of three cities saved: resume only the remaining two', (
    t,
  ) async {
    final gateway = FakeGlobalTripGateway()..failUpsertCallOnce = 2;
    final made = <String>[];
    final form = await _open(t, gateway, created: made, scale: 1.2);
    form.setDates(_trip);
    form.setDestinations(_cities);
    await t.pumpAndSettle();
    await t.tap(_submit);
    await t.pumpAndSettle();
    _expectNotice(t);
    expect(find.textContaining('도시 3곳 가운데 1곳을 저장했어요.'), findsOneWidget);
    expect(find.textContaining('남은 2곳을 이어서 저장해요.'), findsOneWidget);
    expect(find.text('저장했어요'), findsOneWidget);
    expect(
      find.text('저장했어요').hitTestable(at: const Alignment(0, 0.99)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('destination-date-card-도쿄')),
        matching: find.text('저장했어요'),
      ),
      findsOneWidget,
    );
    expect(gateway.stops.single.destinationId, '도쿄');
    expect(made, isEmpty);
    await t.tap(find.text('남은 도시 저장하기'));
    await t.pumpAndSettle();
    expect(gateway.createCalls, 1);
    expect(gateway.upsertCalls, 4);
    expect(gateway.stops.map((s) => s.destinationId), ['도쿄', '요코하마', '하코네']);
    expect(made, ['trip-1']);
    expect(_notice, findsNothing);
  });

  for (final (stage, code) in [
    ('signed out', null),
    ('create_trip_with_owner', '401'),
    ('create_trip_with_owner', 'PGRST303'),
    ('confirm_destination_identity', 'PGRST301'),
    ('upsert_trip_stop', '401'),
    ('upsert_trip_stop', 'PGRST303'),
  ]) {
    testWidgets('login required at $stage ($code) preserves progress', (
      t,
    ) async {
      final calls = <String>[];
      final client = await t.runAsync(
        () async => SupabaseClient(
          'http://test.invalid',
          'test-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((request) async {
            final action = request.url.pathSegments.last;
            calls.add(action);
            final failed =
                action == stage &&
                (action != 'upsert_trip_stop' ||
                    calls.where((c) => c == action).length == 2);
            final Object body =
                failed
                    ? {
                      'message': 'private detail',
                      if (code != '401') 'code': code,
                    }
                    : switch (action) {
                      'create_trip_with_owner' => 'trip',
                      'confirm_destination_identity' =>
                        '11111111-1111-4111-8111-111111111111',
                      'upsert_trip_stop' => {
                        'id': 'stop',
                        'trip_id': 'trip',
                        'destination_id': 'city',
                        'position': 0,
                        'visit_kind': 'visit',
                        'created_at': '2026-01-01',
                        'updated_at': '2026-01-01',
                      },
                      _ => throw StateError(action),
                    };
            return http.Response(
              jsonEncode(body),
              failed ? 401 : 200,
              request: request,
              headers: {'content-type': 'application/json'},
            );
          }),
        ),
      );
      final backend = client!;
      addTearDown(backend.dispose);
      if (stage != 'signed out') {
        await backend.auth.recoverSession(
          jsonEncode({
            'access_token': 'fixture-access-token',
            'token_type': 'bearer',
            'user': {
              'id': 'user-1',
              'app_metadata': {},
              'user_metadata': {},
              'aud': 'authenticated',
              'created_at': '2026-01-01T00:00:00Z',
            },
          }),
        );
      }
      final form = await _open(
        t,
        RepositoryGlobalTripGateway(
          destinations: DestinationRepository(client: backend),
          trips: TripRepository(client: backend),
        ),
        scale: 1.2,
      );
      form.setDates(_trip);
      form.setDestinations(_cities);
      await t.pumpAndSettle();
      await t.tap(_submit);
      await t.pumpAndSettle();
      expect(calls.isEmpty, stage == 'signed out');
      if (calls.isNotEmpty) expect(calls.last, stage);
      _expectNotice(t);
      expect(find.textContaining('다시 로그인'), findsOneWidget);
      expect(find.textContaining('private detail'), findsNothing);
      expect(find.textContaining('잠시 뒤'), findsNothing);
      expect(find.text('남은 도시 저장하기'), findsNothing);
      expect(t.widget<CustomButton>(_submit).text, '닫기');
      if (stage == 'upsert_trip_stop') {
        expect(find.textContaining('3곳 가운데 1곳'), findsOneWidget);
        expect(find.textContaining('남은 2곳'), findsOneWidget);
        expect(find.text('저장했어요'), findsOneWidget);
      } else if (stage == 'confirm_destination_identity') {
        expect(find.textContaining('아직 저장하지 못했어요'), findsOneWidget);
      } else {
        expect(find.textContaining('만들어졌고'), findsNothing);
      }
    });
  }

  for (final error in [
    const AuthException('opaque', statusCode: '401'),
    const AuthException('opaque', code: 'session_expired'),
    AuthInvalidJwtException('opaque'),
    AuthRetryableFetchException(statusCode: '503'),
    Exception('로그인 세션이 만료되었습니다.'),
  ]) {
    testWidgets('classifies creation failure by type and code: $error', (
      t,
    ) async {
      final gateway = _HeldCreation();
      final form = await _open(t, gateway);
      form.setDates(_trip);
      form.setDestinations(_cities);
      await t.pumpAndSettle();
      await t.tap(_submit);
      await t.pump();
      gateway.answer.complete(Result.failure(error));
      await t.pumpAndSettle();
      final login =
          error is AuthException && error is! AuthRetryableFetchException;
      expect(find.textContaining(login ? '다시 로그인' : '잠시 뒤'), findsOneWidget);
      expect(find.textContaining('opaque'), findsNothing);
    });
  }

  for (final size in const [
    Size(320, 568),
    Size(390, 844),
    Size(466, 678),
    Size(951, 669),
  ]) {
    for (final scale in [1.0, 1.2]) {
      for (final dark in [false, true]) {
        testWidgets(
          'long names with keyboard and partial save $size $scale dark=$dark',
          (t) async {
            final gateway = FakeGlobalTripGateway()..failUpsertCallOnce = 2;
            final form = await _open(
              t,
              gateway,
              size: size,
              scale: scale,
              dark: dark,
            );
            await t.enterText(
              find.byKey(const Key('trip-title')),
              '할머니 칠순을 기념해서 온 가족이 함께 떠나는 겨울 여행',
            );
            t.view.viewInsets = const FakeViewPadding(bottom: 260);
            form.setDates(_trip);
            form.setDestinations([
              GlobalDestinationSelection.catalog(
                city(id: 'long', country: 'ES', name: '라스팔마스데그란카나리아와 근처 마을'),
              ),
              ..._cities.skip(1),
            ]);
            await t.pumpAndSettle();
            expect(
              t.getRect(_submit).bottom,
              lessThanOrEqualTo(size.height - 260),
            );
            expect(
              t.getRect(_submit).right,
              lessThanOrEqualTo(size.width - t.view.padding.right),
            );
            form.setDestinationDates('long', _trip);
            await t.pumpAndSettle();
            expect(find.text('날짜 지우기'), findsOneWidget);
            await t.tap(_submit);
            await t.pumpAndSettle();
            _expectNotice(t);
            expect(t.takeException(), isNull);
          },
        );
      }
    }
  }
}

void _expectNotice(WidgetTester t) {
  final box = t.getRect(_notice);
  expect(box.top, greaterThanOrEqualTo(kToolbarHeight));
  expect(box.bottom, lessThanOrEqualTo(t.getRect(_submit).top));
  expect(
    box.right,
    lessThanOrEqualTo(t.view.physicalSize.width - t.view.padding.right),
  );
  expect(_notice.hitTestable(), findsOneWidget);
}

class _HeldCreation extends FakeGlobalTripGateway {
  final answer = Completer<Result<String, Exception>>();

  @override
  Future<Result<String, Exception>> createTrip({
    required String title,
    required String startDate,
    required String endDate,
    required String country,
    required String city,
    required String currency,
  }) {
    createCalls++;
    return answer.future;
  }
}
