import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_destination.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/daily_weather.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_weather_card.dart';

import '../../support/golden_fonts.dart';

void main() {
  setUpAll(loadGoldenFonts);

  final now = DateTime.utc(2026, 9, 13, 15);

  test('today dated stop is default, otherwise the first ordered city is', () {
    final stops = deriveWeatherStopOptions([
      _stop('first', 0, '취리히', 'Europe/Zurich', '2026-09-10', '2026-09-12'),
      _stop('today', 1, '서울', 'Asia/Seoul', '2026-09-14', '2026-09-16'),
    ]);

    expect(defaultWeatherStop(stops, now)?.id, 'today');
    expect(defaultWeatherStop([stops.first], now)?.id, 'first');
  });

  test(
    'invalid coordinates and unsupported date ranges are explicit',
    () async {
      final base = _option('city', latitude: 91);
      expect(
        (await fetchOpenMeteoStopForecast(base, now)).unavailableReason,
        contains('좌표'),
      );
      expect(
        (await fetchOpenMeteoStopForecast(
          _option('past', start: '2026-08-01', end: '2026-08-02'),
          now,
        )).unavailableReason,
        contains('지난'),
      );
      final future = await fetchOpenMeteoStopForecast(
        _option('future', start: '2026-10-10', end: '2026-10-12'),
        now,
      );
      expect(future.opensOn, '9월 25일');
      expect(future.unavailableReason, '9월 25일부터 예보를 볼 수 있어요.');
      expect(
        (await fetchOpenMeteoStopForecast(
          _option('reversed', start: '2026-09-15', end: '2026-09-14'),
          now,
        )).unavailableReason,
        contains('올바르지'),
      );
    },
  );

  test('예보가 열리는 날에는 더 기다리라고 하지 않는다', () async {
    final client = MockClient(
      (_) async => http.Response(
        '{"daily":{"time":["2026-10-10"],"weathercode":[1],'
        '"temperature_2m_max":[20],"temperature_2m_min":[10]}}',
        200,
      ),
    );
    final option = _option('trip', start: '2026-10-10', end: '2026-10-12');
    Future<String?> opensOn(DateTime now) async =>
        (await fetchOpenMeteoStopForecast(option, now, client: client)).opensOn;
    expect(await opensOn(DateTime.utc(2026, 9, 24, 12)), '9월 25일');
    expect(await opensOn(DateTime.utc(2026, 9, 25, 12)), isNull);

    final next = await fetchOpenMeteoStopForecast(
      _option('next', start: '2027-03-20', end: '2027-03-21'),
      DateTime.utc(2026, 9, 24, 12),
    );
    expect(next.opensOn, '2027년 3월 5일');
  });

  test(
    'Open-Meteo receives catalog coordinates, stop dates, and city timezone',
    () async {
      late Uri requestUri;
      final client = MockClient((request) async {
        requestUri = request.url;
        return http.Response(
          jsonEncode({
            'current_weather': {'temperature': 18.5, 'weathercode': 1},
            'daily': {
              'time': ['2026-09-13', '2026-09-14'],
              'weathercode': [1, 61],
              'temperature_2m_max': [21, 19],
              'temperature_2m_min': [12, 11],
            },
          }),
          200,
        );
      });

      final forecast = await fetchOpenMeteoStopForecast(
        _option('zurich', start: '2026-09-13', end: '2026-09-14'),
        now,
        client: client,
      );

      expect(requestUri.queryParameters['latitude'], '47.3769');
      expect(requestUri.queryParameters['longitude'], '8.5417');
      expect(requestUri.queryParameters['timezone'], 'Europe/Zurich');
      expect(requestUri.queryParameters['start_date'], '2026-09-13');
      expect(requestUri.queryParameters['end_date'], '2026-09-14');
      expect(forecast.dailyWeather, hasLength(2));
      expect(forecast.tomorrowWeatherCode, 61);
    },
  );

  test('home loads every ordered stop forecast and isolates an error', () async {
    final requested = <WeatherStopOption>[];
    final container = ProviderContainer(
      overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(null),
        weatherNowProvider.overrideWithValue(now),
        tripWeatherStopsLoaderProvider.overrideWithValue(
          (_) async => Result.success([
            _stop('second', 1, '밀라노', 'Europe/Rome', null, null),
            _stop('first', 0, '취리히', 'Europe/Zurich', '2026-09-13', '2026-09-16'),
            _stop('third', 2, '서울', 'Asia/Seoul', '2026-09-14', '2026-09-16'),
          ]),
        ),
        stopWeatherForecastLoaderProvider.overrideWithValue((stop, _) async {
          requested.add(stop);
          if (stop.id == 'third') throw Exception('offline');
          return _forecast(stop.id == 'first' ? 11 : 22);
        }),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(tripDashboardViewModelProvider('trip-1').notifier)
        .refreshWeather();

    final state = container.read(tripDashboardViewModelProvider('trip-1'));
    expect(requested.map((stop) => stop.id), ['first', 'second', 'third']);
    expect(state.weatherStops.map((stop) => stop.id), [
      'first',
      'second',
      'third',
    ]);
    expect(state.weatherForecasts['first']?.currentTemp, 11);
    expect(state.weatherForecasts['second']?.currentTemp, 22);
    expect(state.weatherForecasts['third']?.unavailableReason, contains('불러오지'));
    expect(state.cityName, '취리히');
    expect(state.currentTemp, 11);
  });

  for (final fixture in const [
    (name: 'mini', size: Size(320, 568), width: 288.0),
    (name: 'phone', size: Size(390, 844), width: 358.0),
    (name: 'tablet', size: Size(768, 1024), width: 360.0),
  ]) {
    testWidgets('home weather opens every stop period on ${fixture.name}', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = fixture.size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final options = [
        _option('zurich', start: '2026-09-13', end: '2026-09-16'),
        _option('milan'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: lightTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: fixture.width,
                child: DashboardWeatherCard(
                  trip: _trip,
                  state: TripDashboardState(
                    weatherLoading: false,
                    weatherStops: options,
                    selectedWeatherStopId: 'zurich',
                    cityName: '취리히',
                    currentTemp: 19,
                    currentWeatherCode: 1,
                    tomorrowWeatherCode: 61,
                    dailyWeather: [
                      DailyWeather(
                        date: DateTime.utc(2026, 9, 14),
                        weatherCode: 1,
                        maxTemp: 21,
                        minTemp: 12,
                      ),
                    ],
                    weatherForecasts: {
                      'zurich': StopWeatherForecast(
                        dailyWeather: [
                          DailyWeather(
                            date: DateTime.utc(2026, 9, 14),
                            weatherCode: 1,
                            maxTemp: 21,
                            minTemp: 12,
                          ),
                        ],
                      ),
                      'milan': StopWeatherForecast.unavailable(
                        '날씨 정보를 불러오지 못했어요.',
                      ),
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('취리히 외 1곳 19° 구름 조금'), findsOneWidget);
      expect(find.byKey(const ValueKey('weather-stop-selector')), findsNothing);
      await tester.tap(find.byType(DashboardWeatherCard));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('all-stop-weather-sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('weather-period-zurich')), findsOneWidget);
      expect(find.byKey(const ValueKey('weather-period-milan')), findsOneWidget);
      expect(find.text('2026-09-13 - 2026-09-16'), findsOneWidget);
      expect(find.text('날짜 미정'), findsOneWidget);
      expect(find.text('구름 조금'), findsOneWidget);
      expect(find.text('21° / 12°'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('weather-period-zurich')),
          matching: find.byIcon(Icons.cloud_outlined),
        ),
        findsOneWidget,
      );
      expect(find.text('날씨 정보를 불러오지 못했어요.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(const Key('all-stop-weather-sheet')),
        matchesGoldenFile('goldens/dashboard_weather_sheet_${fixture.name}.png'),
      );
    });
  }
}

StopWeatherForecast _forecast(double temperature) => StopWeatherForecast(
  currentTemp: temperature,
  currentWeatherCode: 0,
  dailyWeather: [
    DailyWeather(
      date: DateTime.utc(2026, 9, 14),
      weatherCode: 0,
      maxTemp: temperature,
      minTemp: temperature - 5,
    ),
  ],
);

WeatherStopOption _option(
  String id, {
  double? latitude = 47.3769,
  String? start,
  String? end,
}) => WeatherStopOption(
  id: id,
  position: id == 'milan' ? 1 : 0,
  cityName: id == 'milan' ? '밀라노' : '취리히',
  latitude: latitude,
  longitude: 8.5417,
  timezone: 'Europe/Zurich',
  localStartDate: start,
  localEndDate: end,
);

TripStop _stop(
  String id,
  int position,
  String cityName,
  String timezone,
  String? start,
  String? end,
) => TripStop(
  id: id,
  tripId: 'trip-1',
  destinationId: 'destination-$id',
  position: position,
  localStartDate: start,
  localEndDate: end,
  timezone: timezone,
  visitKind: 'planned',
  createdBy: 'user-1',
  createdAt: '2026-01-01T00:00:00Z',
  updatedAt: '2026-01-01T00:00:00Z',
  destination: DestinationIdentity(
    id: 'destination-$id',
    scope: 'city',
    cityId: 'city-$id',
    countryIso2: id == 'second' ? 'IT' : 'CH',
    admin1Code: null,
    admin1Name: null,
    cityName: cityName,
    latitude: id == 'second' ? 45.4642 : 47.3769,
    longitude: id == 'second' ? 9.19 : 8.5417,
    timezone: timezone,
    resolutionSource: 'catalog',
    providerPlaceId: null,
    rawLabel: null,
    confirmedBy: 'user-1',
    confirmedAt: '2026-01-01T00:00:00Z',
  ),
);

const _trip = Trip(
  id: 'trip-1',
  title: '유럽 여행',
  description: '',
  startDate: '2026-09-13',
  endDate: '2026-09-20',
  baseCurrency: 'CHF',
);
