import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'trip_weather_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';

class TripDashboardViewModel
    extends AutoDisposeFamilyNotifier<TripDashboardState, String> {
  @override
  TripDashboardState build(String arg) {
    _viewer = ref.watch(currentWorkspaceViewerProvider);
    _period = null;
    ref.onDispose(() {
      _weatherGeneration++;
      _ratesGeneration++;
      _revision++;
    });
    ref.listen(tripDestinationRevisionProvider(arg), (_, next) {
      if (_period == null) return;
      // Listeners run before watched providers are marked dirty. Revoke the
      // old work now, then read the new shared stop future after propagation.
      _weatherGeneration++;
      _ratesGeneration++;
      final revision = ++_revision;
      _refresh = Future.microtask(() async {
        if (revision == _revision && ref.read(currentWorkspaceViewerProvider) == _viewer) {
          await _start();
        }
      });
    });
    ref.listen<AsyncValue<Result<List<String>, Exception>>>(
      tripDestinationCurrenciesProvider(arg),
      _onDestinationCurrenciesChanged,
    );
    final current = ref.read(tripDestinationCurrenciesProvider(arg));
    if (current case AsyncData(isLoading: false, value: Success(:final value))) {
      return _withCurrencies(const TripDashboardState(), value);
    }
    if (!current.isLoading) {
      return const TripDashboardState(
        destinationCurrenciesLoading: false,
        destinationCurrenciesError: '목적지 통화를 불러올 수 없어요.',
      );
    }
    return const TripDashboardState();
  }

  String get tripId => arg;
  WorkspaceViewerIdentity? _viewer;
  (String, String)? _period;
  int _weatherGeneration = 0;
  int _ratesGeneration = 0;
  int _revision = 0;
  Future<void>? _refresh;
  static const _timeout = Duration(seconds: 15);

  void initialize(TripWorkspace workspace) {
    if (_viewer == null || workspace.trip.id != arg) return;
    final period = (workspace.trip.startDate, workspace.trip.endDate);
    if (_period == period) return;
    final first = _period == null;
    _period = period;
    if (first) {
      _start();
    } else {
      invalidateTripDestinationCurrencies(ref, arg);
    }
  }

  Future<void> refresh(TripWorkspace workspace) async {
    _period = (workspace.trip.startDate, workspace.trip.endDate);
    invalidateTripDestinationCurrencies(ref, arg);
    await _refresh;
  }

  Future<void> _start() async {
    await Future.wait([
      _refreshWeatherStops(),
      _fetchExchangeRates(),
    ]);
  }

  void profileCurrencyChanged(String base) {
    if (_period != null && (state.ratesLoading || base != state.userBaseCurrency)) {
      _fetchExchangeRates(base);
    }
  }

  /// 홈을 거치지 않고 열었거나 앞서 받지 못했으면 환율만 다시 받는다.
  void ensureRates() {
    if (state.rates == null && (_period == null || !state.ratesLoading)) {
      _fetchExchangeRates();
    }
  }

  Future<void> refreshWeather() async {
    final lease = ref.keepAlive();
    try {
      await _refreshWeatherStops();
    } finally {
      lease.close();
    }
  }

  Future<void> _refreshWeatherStops() async {
    final generation = ++_weatherGeneration;
    state = state.copyWith(
      weatherLoading: true, weatherStops: const [], weatherForecasts: const {},
      selectedWeatherStopId: null, cityName: '', dailyWeather: const [],
      currentTemp: null, currentWeatherCode: null, tomorrowWeatherCode: null,
      weatherUnavailableReason: null,
    );
    bool current() => generation == _weatherGeneration &&
        ref.read(currentWorkspaceViewerProvider) == _viewer;
    final result = await Future.sync(() => ref.read(tripWeatherStopsLoaderProvider)(arg))
        .timeout(_timeout).catchError((Object _) =>
            Result<List<TripStop>, Exception>.failure(Exception('도시 조회 실패')));
    if (!current()) return;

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

        final requests = <(double?, double?, String?, String?, String?),
            Future<StopWeatherForecast>>{};
        final entries = await Future.wait(stops.map((stop) async {
          final key = (stop.latitude, stop.longitude, stop.timezone,
              stop.localStartDate, stop.localEndDate);
          final forecast = requests.putIfAbsent(key, () => _loadForecast(stop));
          return MapEntry(stop.id, await forecast);
        }));
        if (!current()) return;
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
      return await ref.read(stopWeatherForecastLoaderProvider)(
        stop, ref.read(weatherNowProvider),
      ).timeout(_timeout);
    } catch (_) {
      return StopWeatherForecast.unavailable('날씨 정보를 불러오지 못했어요.');
    }
  }

  void _onDestinationCurrenciesChanged(
    AsyncValue<Result<List<String>, Exception>>? previous,
    AsyncValue<Result<List<String>, Exception>> next,
  ) {
    next.when(
      skipLoadingOnRefresh: false,
      loading: () => state = state.copyWith(
        destinationCurrenciesLoading: true, destinationCurrencies: const [],
        destinationCurrenciesError: null,
      ),
      error: (error, _) => _setDestinationCurrenciesFailure(error),
      data:
          (result) => result.when(
            success: (currencies) {
              state = _withCurrencies(state, currencies);
            },
            failure: _setDestinationCurrenciesFailure,
          ),
    );
  }

  TripDashboardState _withCurrencies(TripDashboardState previous, List<String> currencies) {
    final selection = normalizeDashboardCurrencySelection(
      currencies: currencies,
      sourceCurrency: previous.sourceCurrency,
      targetCurrency: previous.targetCurrency,
    );
    return previous.copyWith(
      destinationCurrencies: currencies, sourceCurrency: selection.source,
      targetCurrency: selection.target, destinationCurrenciesLoading: false,
      destinationCurrenciesError: null,
    );
  }

  void _setDestinationCurrenciesFailure(Object error) {
    state = state.copyWith(
      destinationCurrencies: const [],
      sourceCurrency: '',
      targetCurrency: '',
      destinationCurrenciesLoading: false,
      destinationCurrenciesError: '목적지 통화를 불러올 수 없어요.',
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
  Future<void> _fetchExchangeRates([String? base]) async {
    final viewer = _viewer;
    if (viewer == null) return;
    final generation = ++_ratesGeneration;
    bool current() => generation == _ratesGeneration &&
        ref.read(currentWorkspaceViewerProvider) == viewer;
    state = state.copyWith(
      rates: null, ratesQuotedAt: null, ratesFetchedAt: null,
      exchangeRate: null, ratesLoading: true,
    );
    try {
      if (base == null) {
        final profile = await ref.read(tripRepositoryProvider)
            .getProfile(viewer.userId).timeout(_timeout);
        if (!current()) return;
        if (profile is! Success<UserProfile, Exception> ||
            profile.value.id != viewer.userId) {
          throw const FormatException();
        }
        base = profile.value.baseCurrency;
      }
      if (!RegExp(r'^[A-Z]{3}$').hasMatch(base)) throw const FormatException();
      final url = Uri.https('open.er-api.com', '/v6/latest/$base');
      final response = await http.get(url).timeout(_timeout);
      if (!current()) return;
      if (response.statusCode != 200) throw const FormatException();
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final raw = data['rates'] as Map<String, dynamic>;
      if ((data['base_code'] != null && data['base_code'] != base) ||
          (data['result'] != null && data['result'] != 'success') ||
          raw[base] != 1) {
        throw const FormatException();
      }
      final rates = <String, double>{
        for (final entry in raw.entries)
          if (entry.value case final num rate when rate.isFinite && rate > 0)
            entry.key: rate.toDouble(),
      };
      state = state.copyWith(
        userBaseCurrency: base, rates: rates,
        ratesQuotedAt: switch (data['time_last_update_unix']) {
          final int seconds when seconds > 0 =>
            DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
          _ => null,
        },
        ratesFetchedAt: DateTime.now().toUtc(),
        exchangeRate: rates[state.targetCurrency], ratesLoading: false,
      );
    } catch (_) {
      if (current()) {
        state = state.copyWith(userBaseCurrency: base ?? '', ratesLoading: false);
      }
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
    NotifierProvider.autoDispose.family<TripDashboardViewModel, TripDashboardState, String>(
      TripDashboardViewModel.new,
    );
