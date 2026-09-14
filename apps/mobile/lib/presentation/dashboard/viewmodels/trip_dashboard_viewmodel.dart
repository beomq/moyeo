import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'trip_weather_provider.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';

class TripDashboardViewModel
    extends FamilyNotifier<TripDashboardState, String> {
  @override
  TripDashboardState build(String arg) {
    ref.listen<AsyncValue<Result<List<String>, Exception>>>(
      tripDestinationCurrenciesProvider(arg),
      _onDestinationCurrenciesChanged,
    );
    return const TripDashboardState();
  }

  String get tripId => arg;
  TripWorkspace? _workspace;
  int _weatherGeneration = 0;

  // 대시보드 초기 데이터 구성 및 비동기 API 호출 시작
  void initialize(TripWorkspace workspace) {
    _workspace = workspace;
    state = state.copyWith(
      destinationCurrenciesLoading: true,
      destinationCurrenciesError: null,
      weatherLoading: true,
      ratesLoading: true,
      errorMessage: null,
    );

    ref.invalidate(tripDestinationCurrenciesProvider(arg));
    _refreshWeatherStops();
    _fetchExchangeRates();
  }

  /// 현재 로그인 사용자의 기준 통화. 조회 실패 시 KRW.
  Future<String> _fetchUserBaseCurrency() async {
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null) return 'KRW';
    final result = await sl<TripRepository>().getProfile(userId);
    if (result is Success<UserProfile, Exception>) {
      return result.value.baseCurrency;
    }
    return 'KRW';
  }

  Future<void> refreshWeather() => _refreshWeatherStops();

  Future<void> _refreshWeatherStops() async {
    final generation = ++_weatherGeneration;
    final result = await ref.read(tripWeatherStopsLoaderProvider)(arg);
    if (generation != _weatherGeneration) return;

    await result.when(
      success: (rawStops) async {
        final stops = deriveWeatherStopOptions(rawStops);
        final selected = defaultWeatherStop(stops, ref.read(weatherNowProvider));
        state = state.copyWith(
          weatherStops: stops,
          weatherForecasts: const {},
          selectedWeatherStopId: selected?.id,
          cityName: selected?.cityName ?? '',
          countryName: '',
          weatherUnavailableReason:
              selected == null ? '등록된 도시가 없어 날씨를 제공할 수 없어요.' : null,
          dailyWeather: const [],
          currentTemp: null,
          currentWeatherCode: null,
          tomorrowWeatherCode: null,
          weatherLoading: selected != null,
        );
        if (selected == null) return;

        final entries = await Future.wait(
          stops.map((stop) async => MapEntry(stop.id, await _loadForecast(stop))),
        );
        if (generation != _weatherGeneration) return;
        final forecasts = Map<String, StopWeatherForecast>.fromEntries(entries);
        final summary = forecasts[selected.id]!;
        state = state.copyWith(
          weatherForecasts: forecasts,
          dailyWeather: summary.dailyWeather,
          currentTemp: summary.currentTemp,
          currentWeatherCode: summary.currentWeatherCode,
          tomorrowWeatherCode: summary.tomorrowWeatherCode,
          weatherUnavailableReason: summary.unavailableReason,
          weatherLoading: false,
        );
      },
      failure: (error) async {
        state = state.copyWith(
          weatherStops: const [],
          weatherForecasts: const {},
          selectedWeatherStopId: null,
          cityName: '',
          weatherLoading: false,
          weatherUnavailableReason: '등록된 도시를 불러오지 못했어요.',
          dailyWeather: const [],
          currentTemp: null,
          currentWeatherCode: null,
          tomorrowWeatherCode: null,
        );
      },
    );
  }

  Future<StopWeatherForecast> _loadForecast(WeatherStopOption stop) async {
    try {
      return await ref.read(stopWeatherForecastProvider(stop).future);
    } catch (error, stackTrace) {
      debugPrint('[Weather] ${stop.id} fetch failed: $error\n$stackTrace');
      return StopWeatherForecast.unavailable('날씨 정보를 불러오지 못했어요.');
    }
  }

  void _onDestinationCurrenciesChanged(
    AsyncValue<Result<List<String>, Exception>>? previous,
    AsyncValue<Result<List<String>, Exception>> next,
  ) {
    next.when(
      loading: () => state = state.copyWith(destinationCurrenciesLoading: true),
      error: (error, _) => _setDestinationCurrenciesFailure(error),
      data:
          (result) => result.when(
            success: (currencies) {
              if (_workspace != null) _refreshWeatherStops();
              final normalized = normalizeDashboardCurrencySelection(
                currencies: currencies,
                sourceCurrency: state.sourceCurrency,
                targetCurrency: state.targetCurrency,
              );
              state = state.copyWith(
                destinationCurrencies: currencies,
                sourceCurrency: normalized.source,
                targetCurrency: normalized.target,
                destinationCurrenciesLoading: false,
                destinationCurrenciesError: null,
              );
            },
            failure: _setDestinationCurrenciesFailure,
          ),
    );
  }

  void _setDestinationCurrenciesFailure(Object error) {
    state = state.copyWith(
      destinationCurrencies: const [],
      sourceCurrency: '',
      targetCurrency: '',
      destinationCurrenciesLoading: false,
      destinationCurrenciesError: error.toString(),
    );
  }

  void selectSourceCurrency(String currency) {
    if (!state.destinationCurrencies.contains(currency)) return;
    state = state.copyWith(sourceCurrency: currency);
  }

  void selectTargetCurrency(String currency) {
    if (!state.destinationCurrencies.contains(currency)) return;
    state = state.copyWith(targetCurrency: currency);
  }

  // 환율 API 호출. 사용자 기준 통화(userBase) 기준으로 rates 맵을 가져온다.
  // rates[currency] = 1 userBase 당 currency.
  Future<void> _fetchExchangeRates() async {
    final userBase = await _fetchUserBaseCurrency();
    try {
      final url = 'https://open.er-api.com/v6/latest/$userBase';
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data != null && data['rates'] != null) {
          final ratesRaw = data['rates'] as Map<String, dynamic>;
          final rates = ratesRaw.map(
            (key, value) => MapEntry(key, (value as num).toDouble()),
          );
          state = state.copyWith(
            userBaseCurrency: userBase,
            exchangeRate:
                state.targetCurrency.isEmpty
                    ? null
                    : rates[state.targetCurrency],
            rates: rates,
            ratesLoading: false,
          );
          return;
        }
      }
      state = state.copyWith(userBaseCurrency: userBase, ratesLoading: false);
    } catch (_) {
      state = state.copyWith(userBaseCurrency: userBase, ratesLoading: false);
    }
  }
}

({String source, String target}) normalizeDashboardCurrencySelection({
  required List<String> currencies,
  required String sourceCurrency,
  required String targetCurrency,
}) {
  if (currencies.isEmpty) return (source: '', target: '');

  final source =
      currencies.contains(sourceCurrency) ? sourceCurrency : currencies.first;
  final target =
      currencies.contains(targetCurrency)
          ? targetCurrency
          : currencies.firstWhere(
            (currency) => currency != source,
            orElse: () => source,
          );
  return (source: source, target: target);
}

// Riverpod NotifierProvider.family 정의
final tripDashboardViewModelProvider =
    NotifierProvider.family<TripDashboardViewModel, TripDashboardState, String>(
      TripDashboardViewModel.new,
    );
