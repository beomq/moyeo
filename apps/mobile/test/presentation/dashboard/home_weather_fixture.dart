import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/app/text_scale_policy.dart';
import 'package:moyeo/core/layout/adaptive_layout.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/dashboard/screens/trip_dashboard_tab.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/daily_weather.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';

const _trip = Trip(
  id: 'trip',
  title: '겨울 여행',
  startDate: '2026-12-26',
  endDate: '2026-12-28',
  description: '',
  baseCurrency: 'KRW',
);

const duo = Size(466, 678);
const homeSizes = [duo, Size(951, 669), Size(390, 844), Size(320, 568)];
const farFuture = '아직 예보를 제공할 수 없는 체류 기간이에요.';
const failed = '날씨 정보를 불러오지 못했어요.';
const noCity = '등록된 도시가 없어 날씨를 제공할 수 없어요.';
const longCity = '산타크루스데테네리페';

TripDashboardState homeState({
  String city = '도쿄',
  String? reason,
  int code = 0,
  int? tomorrow = 2,
  bool multiple = false,
}) {
  WeatherStopOption stop(int day, String name) => WeatherStopOption(
    id: 'visit-$day',
    position: day - 26,
    cityName: name,
    latitude: null,
    longitude: null,
    timezone: null,
    localStartDate: '2026-12-$day',
    localEndDate: day == 27 ? '2026-12-28' : '2026-12-$day',
  );
  final stops = [
    if (multiple) stop(26, city),
    if (city.isNotEmpty) stop(27, city),
    if (multiple) stop(28, '가마쿠라'),
  ];
  DailyWeather day(int date, int weather) => DailyWeather(
    date: DateTime.utc(2026, 12, date),
    weatherCode: weather,
    maxTemp: date == 27 ? 10 : 9,
    minTemp: date == 27 ? 3 : 2,
  );
  final selected =
      reason == null
          ? StopWeatherForecast(
            currentTemp: 8,
            currentWeatherCode: code,
            tomorrowWeatherCode: tomorrow,
            dailyWeather: [
              day(27, code),
              if (tomorrow != null) day(28, tomorrow),
            ],
          )
          : StopWeatherForecast.unavailable(reason);
  return TripDashboardState(
    weatherLoading: false,
    weatherStops: stops,
    selectedWeatherStopId: stops.isEmpty ? null : 'visit-27',
    cityName: city,
    weatherUnavailableReason: reason,
    currentTemp: selected.currentTemp,
    currentWeatherCode: selected.currentWeatherCode,
    tomorrowWeatherCode: selected.tomorrowWeatherCode,
    dailyWeather: selected.dailyWeather,
    weatherForecasts: {
      if (multiple)
        'visit-26': StopWeatherForecast(dailyWeather: [day(26, 61)]),
      if (stops.isNotEmpty) 'visit-27': selected,
      if (multiple) 'visit-28': StopWeatherForecast(dailyWeather: [day(28, 2)]),
    },
    ratesLoading: false,
    destinationCurrenciesLoading: false,
    destinationCurrencies: const ['JPY'],
    sourceCurrency: 'JPY',
    rates: const {'JPY': 100, 'KRW': 941.1},
  );
}

Future<void> pumpHome(
  WidgetTester tester,
  TripDashboardState state, {
  Size size = duo,
  double scale = 1.2,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final inset = EdgeInsets.only(right: size == duo ? 84 : 0, bottom: 34);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const Key('home-frame'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: brightness == Brightness.dark ? darkTheme : lightTheme,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: inset,
                viewPadding: inset,
                textScaler: TextScaler.linear(scale),
              ),
              child: Builder(
                builder: (context) => applyAppTextScale(context, child!),
              ),
            ),
        home: Scaffold(
          body: SafeArea(
            child: AdaptiveLayoutBuilder(
              builder:
                  (context, metrics) => SingleChildScrollView(
                    child: Center(
                      child: SizedBox(
                        width: metrics.contentMaxWidth,
                        child: Padding(
                          padding: EdgeInsets.all(metrics.horizontalPadding),
                          child: DashboardSummaryCards(
                            state: state,
                            trip: _trip,
                            stacked: metrics.paddedContentWidth < 340,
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
  await tester.pump();
}
