import 'package:freezed_annotation/freezed_annotation.dart';
import 'daily_weather.dart';
import 'trip_weather_provider.dart';

part 'trip_dashboard_state.freezed.dart';

@freezed
abstract class TripDashboardState with _$TripDashboardState {
  const factory TripDashboardState({
    @Default('') String cityName,
    @Default('') String countryName,
    @Default([]) List<WeatherStopOption> weatherStops,
    @Default({}) Map<String, StopWeatherForecast> weatherForecasts,
    String? selectedWeatherStopId,
    String? weatherUnavailableReason,
    @Default('') String sourceCurrency,
    @Default('') String targetCurrency,
    @Default([]) List<String> destinationCurrencies,
    @Default(true) bool destinationCurrenciesLoading,
    String? destinationCurrenciesError,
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
    DateTime? ratesQuotedAt, // 제공처가 환율을 매긴 때
    DateTime? ratesFetchedAt, // 앱이 환율을 받은 때
    String? errorMessage,
  }) = _TripDashboardState;
}
