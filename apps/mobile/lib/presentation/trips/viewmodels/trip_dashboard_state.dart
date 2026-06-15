import 'package:freezed_annotation/freezed_annotation.dart';

part 'trip_dashboard_state.freezed.dart';

@freezed
abstract class TripDashboardState with _$TripDashboardState {
  const factory TripDashboardState({
    @Default("가고시마") String cityName,
    @Default("일본") String countryName,
    @Default("JPY") String targetCurrency,
    @Default(true) bool weatherLoading,
    @Default(true) bool ratesLoading,
    double? currentTemp,
    int? currentWeatherCode,
    int? tomorrowWeatherCode,
    double? exchangeRate, // baseCurrency -> targetCurrency 환율
    String? errorMessage,
  }) = _TripDashboardState;
}
