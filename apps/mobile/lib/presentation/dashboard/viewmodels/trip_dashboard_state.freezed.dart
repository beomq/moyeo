// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'trip_dashboard_state.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

T _$identity<T>(T value) => value;

final _privateConstructorUsedError = UnsupportedError(
  'It seems like you constructed your class using `MyClass._()`. This constructor is only meant to be used by freezed and you are not supposed to need it nor use it.\nPlease check the documentation here for more information: https://github.com/rrousselGit/freezed#adding-getters-and-methods-to-our-models',
);

/// @nodoc
mixin _$TripDashboardState {
  String get cityName => throw _privateConstructorUsedError;
  String get countryName => throw _privateConstructorUsedError;
  List<WeatherStopOption> get weatherStops =>
      throw _privateConstructorUsedError;
  Map<String, StopWeatherForecast> get weatherForecasts =>
      throw _privateConstructorUsedError;
  String? get selectedWeatherStopId => throw _privateConstructorUsedError;
  String? get weatherUnavailableReason => throw _privateConstructorUsedError;
  String get sourceCurrency => throw _privateConstructorUsedError;
  String get targetCurrency => throw _privateConstructorUsedError;
  List<String> get destinationCurrencies => throw _privateConstructorUsedError;
  bool get destinationCurrenciesLoading => throw _privateConstructorUsedError;
  String? get destinationCurrenciesError => throw _privateConstructorUsedError;
  bool get weatherLoading => throw _privateConstructorUsedError;
  bool get ratesLoading => throw _privateConstructorUsedError;
  List<DailyWeather> get dailyWeather => throw _privateConstructorUsedError;
  double? get currentTemp => throw _privateConstructorUsedError;
  int? get currentWeatherCode => throw _privateConstructorUsedError;
  int? get tomorrowWeatherCode => throw _privateConstructorUsedError;
  double? get exchangeRate =>
      throw _privateConstructorUsedError; // baseCurrency -> targetCurrency 환율
  String get userBaseCurrency =>
      throw _privateConstructorUsedError; // 사용자 기준 통화
  Map<String, double>? get rates =>
      throw _privateConstructorUsedError; // userBaseCurrency 1단위당 각 통화 (open.er-api latest/{base})
  DateTime? get ratesQuotedAt =>
      throw _privateConstructorUsedError; // 제공처가 환율을 매긴 때
  DateTime? get ratesFetchedAt =>
      throw _privateConstructorUsedError; // 앱이 환율을 받은 때
  String? get errorMessage => throw _privateConstructorUsedError;

  /// Create a copy of TripDashboardState
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $TripDashboardStateCopyWith<TripDashboardState> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $TripDashboardStateCopyWith<$Res> {
  factory $TripDashboardStateCopyWith(
    TripDashboardState value,
    $Res Function(TripDashboardState) then,
  ) = _$TripDashboardStateCopyWithImpl<$Res, TripDashboardState>;
  @useResult
  $Res call({
    String cityName,
    String countryName,
    List<WeatherStopOption> weatherStops,
    Map<String, StopWeatherForecast> weatherForecasts,
    String? selectedWeatherStopId,
    String? weatherUnavailableReason,
    String sourceCurrency,
    String targetCurrency,
    List<String> destinationCurrencies,
    bool destinationCurrenciesLoading,
    String? destinationCurrenciesError,
    bool weatherLoading,
    bool ratesLoading,
    List<DailyWeather> dailyWeather,
    double? currentTemp,
    int? currentWeatherCode,
    int? tomorrowWeatherCode,
    double? exchangeRate,
    String userBaseCurrency,
    Map<String, double>? rates,
    DateTime? ratesQuotedAt,
    DateTime? ratesFetchedAt,
    String? errorMessage,
  });
}

/// @nodoc
class _$TripDashboardStateCopyWithImpl<$Res, $Val extends TripDashboardState>
    implements $TripDashboardStateCopyWith<$Res> {
  _$TripDashboardStateCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of TripDashboardState
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? cityName = null,
    Object? countryName = null,
    Object? weatherStops = null,
    Object? weatherForecasts = null,
    Object? selectedWeatherStopId = freezed,
    Object? weatherUnavailableReason = freezed,
    Object? sourceCurrency = null,
    Object? targetCurrency = null,
    Object? destinationCurrencies = null,
    Object? destinationCurrenciesLoading = null,
    Object? destinationCurrenciesError = freezed,
    Object? weatherLoading = null,
    Object? ratesLoading = null,
    Object? dailyWeather = null,
    Object? currentTemp = freezed,
    Object? currentWeatherCode = freezed,
    Object? tomorrowWeatherCode = freezed,
    Object? exchangeRate = freezed,
    Object? userBaseCurrency = null,
    Object? rates = freezed,
    Object? ratesQuotedAt = freezed,
    Object? ratesFetchedAt = freezed,
    Object? errorMessage = freezed,
  }) {
    return _then(
      _value.copyWith(
            cityName:
                null == cityName
                    ? _value.cityName
                    : cityName // ignore: cast_nullable_to_non_nullable
                        as String,
            countryName:
                null == countryName
                    ? _value.countryName
                    : countryName // ignore: cast_nullable_to_non_nullable
                        as String,
            weatherStops:
                null == weatherStops
                    ? _value.weatherStops
                    : weatherStops // ignore: cast_nullable_to_non_nullable
                        as List<WeatherStopOption>,
            weatherForecasts:
                null == weatherForecasts
                    ? _value.weatherForecasts
                    : weatherForecasts // ignore: cast_nullable_to_non_nullable
                        as Map<String, StopWeatherForecast>,
            selectedWeatherStopId:
                freezed == selectedWeatherStopId
                    ? _value.selectedWeatherStopId
                    : selectedWeatherStopId // ignore: cast_nullable_to_non_nullable
                        as String?,
            weatherUnavailableReason:
                freezed == weatherUnavailableReason
                    ? _value.weatherUnavailableReason
                    : weatherUnavailableReason // ignore: cast_nullable_to_non_nullable
                        as String?,
            sourceCurrency:
                null == sourceCurrency
                    ? _value.sourceCurrency
                    : sourceCurrency // ignore: cast_nullable_to_non_nullable
                        as String,
            targetCurrency:
                null == targetCurrency
                    ? _value.targetCurrency
                    : targetCurrency // ignore: cast_nullable_to_non_nullable
                        as String,
            destinationCurrencies:
                null == destinationCurrencies
                    ? _value.destinationCurrencies
                    : destinationCurrencies // ignore: cast_nullable_to_non_nullable
                        as List<String>,
            destinationCurrenciesLoading:
                null == destinationCurrenciesLoading
                    ? _value.destinationCurrenciesLoading
                    : destinationCurrenciesLoading // ignore: cast_nullable_to_non_nullable
                        as bool,
            destinationCurrenciesError:
                freezed == destinationCurrenciesError
                    ? _value.destinationCurrenciesError
                    : destinationCurrenciesError // ignore: cast_nullable_to_non_nullable
                        as String?,
            weatherLoading:
                null == weatherLoading
                    ? _value.weatherLoading
                    : weatherLoading // ignore: cast_nullable_to_non_nullable
                        as bool,
            ratesLoading:
                null == ratesLoading
                    ? _value.ratesLoading
                    : ratesLoading // ignore: cast_nullable_to_non_nullable
                        as bool,
            dailyWeather:
                null == dailyWeather
                    ? _value.dailyWeather
                    : dailyWeather // ignore: cast_nullable_to_non_nullable
                        as List<DailyWeather>,
            currentTemp:
                freezed == currentTemp
                    ? _value.currentTemp
                    : currentTemp // ignore: cast_nullable_to_non_nullable
                        as double?,
            currentWeatherCode:
                freezed == currentWeatherCode
                    ? _value.currentWeatherCode
                    : currentWeatherCode // ignore: cast_nullable_to_non_nullable
                        as int?,
            tomorrowWeatherCode:
                freezed == tomorrowWeatherCode
                    ? _value.tomorrowWeatherCode
                    : tomorrowWeatherCode // ignore: cast_nullable_to_non_nullable
                        as int?,
            exchangeRate:
                freezed == exchangeRate
                    ? _value.exchangeRate
                    : exchangeRate // ignore: cast_nullable_to_non_nullable
                        as double?,
            userBaseCurrency:
                null == userBaseCurrency
                    ? _value.userBaseCurrency
                    : userBaseCurrency // ignore: cast_nullable_to_non_nullable
                        as String,
            rates:
                freezed == rates
                    ? _value.rates
                    : rates // ignore: cast_nullable_to_non_nullable
                        as Map<String, double>?,
            ratesQuotedAt:
                freezed == ratesQuotedAt
                    ? _value.ratesQuotedAt
                    : ratesQuotedAt // ignore: cast_nullable_to_non_nullable
                        as DateTime?,
            ratesFetchedAt:
                freezed == ratesFetchedAt
                    ? _value.ratesFetchedAt
                    : ratesFetchedAt // ignore: cast_nullable_to_non_nullable
                        as DateTime?,
            errorMessage:
                freezed == errorMessage
                    ? _value.errorMessage
                    : errorMessage // ignore: cast_nullable_to_non_nullable
                        as String?,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$TripDashboardStateImplCopyWith<$Res>
    implements $TripDashboardStateCopyWith<$Res> {
  factory _$$TripDashboardStateImplCopyWith(
    _$TripDashboardStateImpl value,
    $Res Function(_$TripDashboardStateImpl) then,
  ) = __$$TripDashboardStateImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({
    String cityName,
    String countryName,
    List<WeatherStopOption> weatherStops,
    Map<String, StopWeatherForecast> weatherForecasts,
    String? selectedWeatherStopId,
    String? weatherUnavailableReason,
    String sourceCurrency,
    String targetCurrency,
    List<String> destinationCurrencies,
    bool destinationCurrenciesLoading,
    String? destinationCurrenciesError,
    bool weatherLoading,
    bool ratesLoading,
    List<DailyWeather> dailyWeather,
    double? currentTemp,
    int? currentWeatherCode,
    int? tomorrowWeatherCode,
    double? exchangeRate,
    String userBaseCurrency,
    Map<String, double>? rates,
    DateTime? ratesQuotedAt,
    DateTime? ratesFetchedAt,
    String? errorMessage,
  });
}

/// @nodoc
class __$$TripDashboardStateImplCopyWithImpl<$Res>
    extends _$TripDashboardStateCopyWithImpl<$Res, _$TripDashboardStateImpl>
    implements _$$TripDashboardStateImplCopyWith<$Res> {
  __$$TripDashboardStateImplCopyWithImpl(
    _$TripDashboardStateImpl _value,
    $Res Function(_$TripDashboardStateImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of TripDashboardState
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? cityName = null,
    Object? countryName = null,
    Object? weatherStops = null,
    Object? weatherForecasts = null,
    Object? selectedWeatherStopId = freezed,
    Object? weatherUnavailableReason = freezed,
    Object? sourceCurrency = null,
    Object? targetCurrency = null,
    Object? destinationCurrencies = null,
    Object? destinationCurrenciesLoading = null,
    Object? destinationCurrenciesError = freezed,
    Object? weatherLoading = null,
    Object? ratesLoading = null,
    Object? dailyWeather = null,
    Object? currentTemp = freezed,
    Object? currentWeatherCode = freezed,
    Object? tomorrowWeatherCode = freezed,
    Object? exchangeRate = freezed,
    Object? userBaseCurrency = null,
    Object? rates = freezed,
    Object? ratesQuotedAt = freezed,
    Object? ratesFetchedAt = freezed,
    Object? errorMessage = freezed,
  }) {
    return _then(
      _$TripDashboardStateImpl(
        cityName:
            null == cityName
                ? _value.cityName
                : cityName // ignore: cast_nullable_to_non_nullable
                    as String,
        countryName:
            null == countryName
                ? _value.countryName
                : countryName // ignore: cast_nullable_to_non_nullable
                    as String,
        weatherStops:
            null == weatherStops
                ? _value._weatherStops
                : weatherStops // ignore: cast_nullable_to_non_nullable
                    as List<WeatherStopOption>,
        weatherForecasts:
            null == weatherForecasts
                ? _value._weatherForecasts
                : weatherForecasts // ignore: cast_nullable_to_non_nullable
                    as Map<String, StopWeatherForecast>,
        selectedWeatherStopId:
            freezed == selectedWeatherStopId
                ? _value.selectedWeatherStopId
                : selectedWeatherStopId // ignore: cast_nullable_to_non_nullable
                    as String?,
        weatherUnavailableReason:
            freezed == weatherUnavailableReason
                ? _value.weatherUnavailableReason
                : weatherUnavailableReason // ignore: cast_nullable_to_non_nullable
                    as String?,
        sourceCurrency:
            null == sourceCurrency
                ? _value.sourceCurrency
                : sourceCurrency // ignore: cast_nullable_to_non_nullable
                    as String,
        targetCurrency:
            null == targetCurrency
                ? _value.targetCurrency
                : targetCurrency // ignore: cast_nullable_to_non_nullable
                    as String,
        destinationCurrencies:
            null == destinationCurrencies
                ? _value._destinationCurrencies
                : destinationCurrencies // ignore: cast_nullable_to_non_nullable
                    as List<String>,
        destinationCurrenciesLoading:
            null == destinationCurrenciesLoading
                ? _value.destinationCurrenciesLoading
                : destinationCurrenciesLoading // ignore: cast_nullable_to_non_nullable
                    as bool,
        destinationCurrenciesError:
            freezed == destinationCurrenciesError
                ? _value.destinationCurrenciesError
                : destinationCurrenciesError // ignore: cast_nullable_to_non_nullable
                    as String?,
        weatherLoading:
            null == weatherLoading
                ? _value.weatherLoading
                : weatherLoading // ignore: cast_nullable_to_non_nullable
                    as bool,
        ratesLoading:
            null == ratesLoading
                ? _value.ratesLoading
                : ratesLoading // ignore: cast_nullable_to_non_nullable
                    as bool,
        dailyWeather:
            null == dailyWeather
                ? _value._dailyWeather
                : dailyWeather // ignore: cast_nullable_to_non_nullable
                    as List<DailyWeather>,
        currentTemp:
            freezed == currentTemp
                ? _value.currentTemp
                : currentTemp // ignore: cast_nullable_to_non_nullable
                    as double?,
        currentWeatherCode:
            freezed == currentWeatherCode
                ? _value.currentWeatherCode
                : currentWeatherCode // ignore: cast_nullable_to_non_nullable
                    as int?,
        tomorrowWeatherCode:
            freezed == tomorrowWeatherCode
                ? _value.tomorrowWeatherCode
                : tomorrowWeatherCode // ignore: cast_nullable_to_non_nullable
                    as int?,
        exchangeRate:
            freezed == exchangeRate
                ? _value.exchangeRate
                : exchangeRate // ignore: cast_nullable_to_non_nullable
                    as double?,
        userBaseCurrency:
            null == userBaseCurrency
                ? _value.userBaseCurrency
                : userBaseCurrency // ignore: cast_nullable_to_non_nullable
                    as String,
        rates:
            freezed == rates
                ? _value._rates
                : rates // ignore: cast_nullable_to_non_nullable
                    as Map<String, double>?,
        ratesQuotedAt:
            freezed == ratesQuotedAt
                ? _value.ratesQuotedAt
                : ratesQuotedAt // ignore: cast_nullable_to_non_nullable
                    as DateTime?,
        ratesFetchedAt:
            freezed == ratesFetchedAt
                ? _value.ratesFetchedAt
                : ratesFetchedAt // ignore: cast_nullable_to_non_nullable
                    as DateTime?,
        errorMessage:
            freezed == errorMessage
                ? _value.errorMessage
                : errorMessage // ignore: cast_nullable_to_non_nullable
                    as String?,
      ),
    );
  }
}

/// @nodoc

class _$TripDashboardStateImpl implements _TripDashboardState {
  const _$TripDashboardStateImpl({
    this.cityName = '',
    this.countryName = '',
    final List<WeatherStopOption> weatherStops = const [],
    final Map<String, StopWeatherForecast> weatherForecasts = const {},
    this.selectedWeatherStopId,
    this.weatherUnavailableReason,
    this.sourceCurrency = '',
    this.targetCurrency = '',
    final List<String> destinationCurrencies = const [],
    this.destinationCurrenciesLoading = true,
    this.destinationCurrenciesError,
    this.weatherLoading = true,
    this.ratesLoading = true,
    final List<DailyWeather> dailyWeather = const [],
    this.currentTemp,
    this.currentWeatherCode,
    this.tomorrowWeatherCode,
    this.exchangeRate,
    this.userBaseCurrency = 'KRW',
    final Map<String, double>? rates,
    this.ratesQuotedAt,
    this.ratesFetchedAt,
    this.errorMessage,
  }) : _weatherStops = weatherStops,
       _weatherForecasts = weatherForecasts,
       _destinationCurrencies = destinationCurrencies,
       _dailyWeather = dailyWeather,
       _rates = rates;

  @override
  @JsonKey()
  final String cityName;
  @override
  @JsonKey()
  final String countryName;
  final List<WeatherStopOption> _weatherStops;
  @override
  @JsonKey()
  List<WeatherStopOption> get weatherStops {
    if (_weatherStops is EqualUnmodifiableListView) return _weatherStops;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_weatherStops);
  }

  final Map<String, StopWeatherForecast> _weatherForecasts;
  @override
  @JsonKey()
  Map<String, StopWeatherForecast> get weatherForecasts {
    if (_weatherForecasts is EqualUnmodifiableMapView) return _weatherForecasts;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableMapView(_weatherForecasts);
  }

  @override
  final String? selectedWeatherStopId;
  @override
  final String? weatherUnavailableReason;
  @override
  @JsonKey()
  final String sourceCurrency;
  @override
  @JsonKey()
  final String targetCurrency;
  final List<String> _destinationCurrencies;
  @override
  @JsonKey()
  List<String> get destinationCurrencies {
    if (_destinationCurrencies is EqualUnmodifiableListView)
      return _destinationCurrencies;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_destinationCurrencies);
  }

  @override
  @JsonKey()
  final bool destinationCurrenciesLoading;
  @override
  final String? destinationCurrenciesError;
  @override
  @JsonKey()
  final bool weatherLoading;
  @override
  @JsonKey()
  final bool ratesLoading;
  final List<DailyWeather> _dailyWeather;
  @override
  @JsonKey()
  List<DailyWeather> get dailyWeather {
    if (_dailyWeather is EqualUnmodifiableListView) return _dailyWeather;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableListView(_dailyWeather);
  }

  @override
  final double? currentTemp;
  @override
  final int? currentWeatherCode;
  @override
  final int? tomorrowWeatherCode;
  @override
  final double? exchangeRate;
  // baseCurrency -> targetCurrency 환율
  @override
  @JsonKey()
  final String userBaseCurrency;
  // 사용자 기준 통화
  final Map<String, double>? _rates;
  // 사용자 기준 통화
  @override
  Map<String, double>? get rates {
    final value = _rates;
    if (value == null) return null;
    if (_rates is EqualUnmodifiableMapView) return _rates;
    // ignore: implicit_dynamic_type
    return EqualUnmodifiableMapView(value);
  }

  // userBaseCurrency 1단위당 각 통화 (open.er-api latest/{base})
  @override
  final DateTime? ratesQuotedAt;
  // 제공처가 환율을 매긴 때
  @override
  final DateTime? ratesFetchedAt;
  // 앱이 환율을 받은 때
  @override
  final String? errorMessage;

  @override
  String toString() {
    return 'TripDashboardState(cityName: $cityName, countryName: $countryName, weatherStops: $weatherStops, weatherForecasts: $weatherForecasts, selectedWeatherStopId: $selectedWeatherStopId, weatherUnavailableReason: $weatherUnavailableReason, sourceCurrency: $sourceCurrency, targetCurrency: $targetCurrency, destinationCurrencies: $destinationCurrencies, destinationCurrenciesLoading: $destinationCurrenciesLoading, destinationCurrenciesError: $destinationCurrenciesError, weatherLoading: $weatherLoading, ratesLoading: $ratesLoading, dailyWeather: $dailyWeather, currentTemp: $currentTemp, currentWeatherCode: $currentWeatherCode, tomorrowWeatherCode: $tomorrowWeatherCode, exchangeRate: $exchangeRate, userBaseCurrency: $userBaseCurrency, rates: $rates, ratesQuotedAt: $ratesQuotedAt, ratesFetchedAt: $ratesFetchedAt, errorMessage: $errorMessage)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$TripDashboardStateImpl &&
            (identical(other.cityName, cityName) ||
                other.cityName == cityName) &&
            (identical(other.countryName, countryName) ||
                other.countryName == countryName) &&
            const DeepCollectionEquality().equals(
              other._weatherStops,
              _weatherStops,
            ) &&
            const DeepCollectionEquality().equals(
              other._weatherForecasts,
              _weatherForecasts,
            ) &&
            (identical(other.selectedWeatherStopId, selectedWeatherStopId) ||
                other.selectedWeatherStopId == selectedWeatherStopId) &&
            (identical(
                  other.weatherUnavailableReason,
                  weatherUnavailableReason,
                ) ||
                other.weatherUnavailableReason == weatherUnavailableReason) &&
            (identical(other.sourceCurrency, sourceCurrency) ||
                other.sourceCurrency == sourceCurrency) &&
            (identical(other.targetCurrency, targetCurrency) ||
                other.targetCurrency == targetCurrency) &&
            const DeepCollectionEquality().equals(
              other._destinationCurrencies,
              _destinationCurrencies,
            ) &&
            (identical(
                  other.destinationCurrenciesLoading,
                  destinationCurrenciesLoading,
                ) ||
                other.destinationCurrenciesLoading ==
                    destinationCurrenciesLoading) &&
            (identical(
                  other.destinationCurrenciesError,
                  destinationCurrenciesError,
                ) ||
                other.destinationCurrenciesError ==
                    destinationCurrenciesError) &&
            (identical(other.weatherLoading, weatherLoading) ||
                other.weatherLoading == weatherLoading) &&
            (identical(other.ratesLoading, ratesLoading) ||
                other.ratesLoading == ratesLoading) &&
            const DeepCollectionEquality().equals(
              other._dailyWeather,
              _dailyWeather,
            ) &&
            (identical(other.currentTemp, currentTemp) ||
                other.currentTemp == currentTemp) &&
            (identical(other.currentWeatherCode, currentWeatherCode) ||
                other.currentWeatherCode == currentWeatherCode) &&
            (identical(other.tomorrowWeatherCode, tomorrowWeatherCode) ||
                other.tomorrowWeatherCode == tomorrowWeatherCode) &&
            (identical(other.exchangeRate, exchangeRate) ||
                other.exchangeRate == exchangeRate) &&
            (identical(other.userBaseCurrency, userBaseCurrency) ||
                other.userBaseCurrency == userBaseCurrency) &&
            const DeepCollectionEquality().equals(other._rates, _rates) &&
            (identical(other.ratesQuotedAt, ratesQuotedAt) ||
                other.ratesQuotedAt == ratesQuotedAt) &&
            (identical(other.ratesFetchedAt, ratesFetchedAt) ||
                other.ratesFetchedAt == ratesFetchedAt) &&
            (identical(other.errorMessage, errorMessage) ||
                other.errorMessage == errorMessage));
  }

  @override
  int get hashCode => Object.hashAll([
    runtimeType,
    cityName,
    countryName,
    const DeepCollectionEquality().hash(_weatherStops),
    const DeepCollectionEquality().hash(_weatherForecasts),
    selectedWeatherStopId,
    weatherUnavailableReason,
    sourceCurrency,
    targetCurrency,
    const DeepCollectionEquality().hash(_destinationCurrencies),
    destinationCurrenciesLoading,
    destinationCurrenciesError,
    weatherLoading,
    ratesLoading,
    const DeepCollectionEquality().hash(_dailyWeather),
    currentTemp,
    currentWeatherCode,
    tomorrowWeatherCode,
    exchangeRate,
    userBaseCurrency,
    const DeepCollectionEquality().hash(_rates),
    ratesQuotedAt,
    ratesFetchedAt,
    errorMessage,
  ]);

  /// Create a copy of TripDashboardState
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$TripDashboardStateImplCopyWith<_$TripDashboardStateImpl> get copyWith =>
      __$$TripDashboardStateImplCopyWithImpl<_$TripDashboardStateImpl>(
        this,
        _$identity,
      );
}

abstract class _TripDashboardState implements TripDashboardState {
  const factory _TripDashboardState({
    final String cityName,
    final String countryName,
    final List<WeatherStopOption> weatherStops,
    final Map<String, StopWeatherForecast> weatherForecasts,
    final String? selectedWeatherStopId,
    final String? weatherUnavailableReason,
    final String sourceCurrency,
    final String targetCurrency,
    final List<String> destinationCurrencies,
    final bool destinationCurrenciesLoading,
    final String? destinationCurrenciesError,
    final bool weatherLoading,
    final bool ratesLoading,
    final List<DailyWeather> dailyWeather,
    final double? currentTemp,
    final int? currentWeatherCode,
    final int? tomorrowWeatherCode,
    final double? exchangeRate,
    final String userBaseCurrency,
    final Map<String, double>? rates,
    final DateTime? ratesQuotedAt,
    final DateTime? ratesFetchedAt,
    final String? errorMessage,
  }) = _$TripDashboardStateImpl;

  @override
  String get cityName;
  @override
  String get countryName;
  @override
  List<WeatherStopOption> get weatherStops;
  @override
  Map<String, StopWeatherForecast> get weatherForecasts;
  @override
  String? get selectedWeatherStopId;
  @override
  String? get weatherUnavailableReason;
  @override
  String get sourceCurrency;
  @override
  String get targetCurrency;
  @override
  List<String> get destinationCurrencies;
  @override
  bool get destinationCurrenciesLoading;
  @override
  String? get destinationCurrenciesError;
  @override
  bool get weatherLoading;
  @override
  bool get ratesLoading;
  @override
  List<DailyWeather> get dailyWeather;
  @override
  double? get currentTemp;
  @override
  int? get currentWeatherCode;
  @override
  int? get tomorrowWeatherCode;
  @override
  double? get exchangeRate; // baseCurrency -> targetCurrency 환율
  @override
  String get userBaseCurrency; // 사용자 기준 통화
  @override
  Map<String, double>? get rates; // userBaseCurrency 1단위당 각 통화 (open.er-api latest/{base})
  @override
  DateTime? get ratesQuotedAt; // 제공처가 환율을 매긴 때
  @override
  DateTime? get ratesFetchedAt; // 앱이 환율을 받은 때
  @override
  String? get errorMessage;

  /// Create a copy of TripDashboardState
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$TripDashboardStateImplCopyWith<_$TripDashboardStateImpl> get copyWith =>
      throw _privateConstructorUsedError;
}
