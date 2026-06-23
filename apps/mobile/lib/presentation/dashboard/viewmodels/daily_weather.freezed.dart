// coverage:ignore-file
// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'daily_weather.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

T _$identity<T>(T value) => value;

final _privateConstructorUsedError = UnsupportedError(
  'It seems like you constructed your class using `MyClass._()`. This constructor is only meant to be used by freezed and you are not supposed to need it nor use it.\nPlease check the documentation here for more information: https://github.com/rrousselGit/freezed#adding-getters-and-methods-to-our-models',
);

/// @nodoc
mixin _$DailyWeather {
  DateTime get date => throw _privateConstructorUsedError;
  int get weatherCode => throw _privateConstructorUsedError;
  double? get maxTemp => throw _privateConstructorUsedError;
  double? get minTemp => throw _privateConstructorUsedError;

  /// Create a copy of DailyWeather
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  $DailyWeatherCopyWith<DailyWeather> get copyWith =>
      throw _privateConstructorUsedError;
}

/// @nodoc
abstract class $DailyWeatherCopyWith<$Res> {
  factory $DailyWeatherCopyWith(
    DailyWeather value,
    $Res Function(DailyWeather) then,
  ) = _$DailyWeatherCopyWithImpl<$Res, DailyWeather>;
  @useResult
  $Res call({DateTime date, int weatherCode, double? maxTemp, double? minTemp});
}

/// @nodoc
class _$DailyWeatherCopyWithImpl<$Res, $Val extends DailyWeather>
    implements $DailyWeatherCopyWith<$Res> {
  _$DailyWeatherCopyWithImpl(this._value, this._then);

  // ignore: unused_field
  final $Val _value;
  // ignore: unused_field
  final $Res Function($Val) _then;

  /// Create a copy of DailyWeather
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? date = null,
    Object? weatherCode = null,
    Object? maxTemp = freezed,
    Object? minTemp = freezed,
  }) {
    return _then(
      _value.copyWith(
            date:
                null == date
                    ? _value.date
                    : date // ignore: cast_nullable_to_non_nullable
                        as DateTime,
            weatherCode:
                null == weatherCode
                    ? _value.weatherCode
                    : weatherCode // ignore: cast_nullable_to_non_nullable
                        as int,
            maxTemp:
                freezed == maxTemp
                    ? _value.maxTemp
                    : maxTemp // ignore: cast_nullable_to_non_nullable
                        as double?,
            minTemp:
                freezed == minTemp
                    ? _value.minTemp
                    : minTemp // ignore: cast_nullable_to_non_nullable
                        as double?,
          )
          as $Val,
    );
  }
}

/// @nodoc
abstract class _$$DailyWeatherImplCopyWith<$Res>
    implements $DailyWeatherCopyWith<$Res> {
  factory _$$DailyWeatherImplCopyWith(
    _$DailyWeatherImpl value,
    $Res Function(_$DailyWeatherImpl) then,
  ) = __$$DailyWeatherImplCopyWithImpl<$Res>;
  @override
  @useResult
  $Res call({DateTime date, int weatherCode, double? maxTemp, double? minTemp});
}

/// @nodoc
class __$$DailyWeatherImplCopyWithImpl<$Res>
    extends _$DailyWeatherCopyWithImpl<$Res, _$DailyWeatherImpl>
    implements _$$DailyWeatherImplCopyWith<$Res> {
  __$$DailyWeatherImplCopyWithImpl(
    _$DailyWeatherImpl _value,
    $Res Function(_$DailyWeatherImpl) _then,
  ) : super(_value, _then);

  /// Create a copy of DailyWeather
  /// with the given fields replaced by the non-null parameter values.
  @pragma('vm:prefer-inline')
  @override
  $Res call({
    Object? date = null,
    Object? weatherCode = null,
    Object? maxTemp = freezed,
    Object? minTemp = freezed,
  }) {
    return _then(
      _$DailyWeatherImpl(
        date:
            null == date
                ? _value.date
                : date // ignore: cast_nullable_to_non_nullable
                    as DateTime,
        weatherCode:
            null == weatherCode
                ? _value.weatherCode
                : weatherCode // ignore: cast_nullable_to_non_nullable
                    as int,
        maxTemp:
            freezed == maxTemp
                ? _value.maxTemp
                : maxTemp // ignore: cast_nullable_to_non_nullable
                    as double?,
        minTemp:
            freezed == minTemp
                ? _value.minTemp
                : minTemp // ignore: cast_nullable_to_non_nullable
                    as double?,
      ),
    );
  }
}

/// @nodoc

class _$DailyWeatherImpl implements _DailyWeather {
  const _$DailyWeatherImpl({
    required this.date,
    required this.weatherCode,
    this.maxTemp,
    this.minTemp,
  });

  @override
  final DateTime date;
  @override
  final int weatherCode;
  @override
  final double? maxTemp;
  @override
  final double? minTemp;

  @override
  String toString() {
    return 'DailyWeather(date: $date, weatherCode: $weatherCode, maxTemp: $maxTemp, minTemp: $minTemp)';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other.runtimeType == runtimeType &&
            other is _$DailyWeatherImpl &&
            (identical(other.date, date) || other.date == date) &&
            (identical(other.weatherCode, weatherCode) ||
                other.weatherCode == weatherCode) &&
            (identical(other.maxTemp, maxTemp) || other.maxTemp == maxTemp) &&
            (identical(other.minTemp, minTemp) || other.minTemp == minTemp));
  }

  @override
  int get hashCode =>
      Object.hash(runtimeType, date, weatherCode, maxTemp, minTemp);

  /// Create a copy of DailyWeather
  /// with the given fields replaced by the non-null parameter values.
  @JsonKey(includeFromJson: false, includeToJson: false)
  @override
  @pragma('vm:prefer-inline')
  _$$DailyWeatherImplCopyWith<_$DailyWeatherImpl> get copyWith =>
      __$$DailyWeatherImplCopyWithImpl<_$DailyWeatherImpl>(this, _$identity);
}

abstract class _DailyWeather implements DailyWeather {
  const factory _DailyWeather({
    required final DateTime date,
    required final int weatherCode,
    final double? maxTemp,
    final double? minTemp,
  }) = _$DailyWeatherImpl;

  @override
  DateTime get date;
  @override
  int get weatherCode;
  @override
  double? get maxTemp;
  @override
  double? get minTemp;

  /// Create a copy of DailyWeather
  /// with the given fields replaced by the non-null parameter values.
  @override
  @JsonKey(includeFromJson: false, includeToJson: false)
  _$$DailyWeatherImplCopyWith<_$DailyWeatherImpl> get copyWith =>
      throw _privateConstructorUsedError;
}
