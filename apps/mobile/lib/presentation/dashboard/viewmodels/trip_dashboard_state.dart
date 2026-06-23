import 'package:freezed_annotation/freezed_annotation.dart';
import 'daily_weather.dart';

part 'trip_dashboard_state.freezed.dart';

@freezed
abstract class TripDashboardState with _$TripDashboardState {
  const factory TripDashboardState({
    @Default("가고시마") String cityName,
    @Default("일본") String countryName,
    @Default("JPY") String targetCurrency,
    @Default(true) bool weatherLoading,
    @Default(true) bool ratesLoading,
    @Default([]) List<DailyWeather> dailyWeather,
    double? currentTemp,
    int? currentWeatherCode,
    int? tomorrowWeatherCode,
    double? exchangeRate, // baseCurrency -> targetCurrency 환율
    @Default('KRW') String userBaseCurrency, // 사용자 기준 통화
    Map<String, double>?
    rates, // userBaseCurrency 1단위당 각 통화 (open.er-api latest/{base})
    String? errorMessage,
  }) = _TripDashboardState;
}
