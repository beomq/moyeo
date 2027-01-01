import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/core/util/zoned_schedule_time.dart';
import 'package:moyeo/data/models/trip_stop.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/daily_weather.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';

final class WeatherStopOption {
  const WeatherStopOption({
    required this.id,
    required this.position,
    required this.cityName,
    required this.latitude,
    required this.longitude,
    required this.timezone,
    required this.localStartDate,
    required this.localEndDate,
  });

  final String id;
  final int position;
  final String cityName;
  final double? latitude;
  final double? longitude;
  final String? timezone;
  final String? localStartDate;
  final String? localEndDate;

  @override
  bool operator ==(Object other) =>
      other is WeatherStopOption &&
      other.id == id &&
      other.position == position &&
      other.cityName == cityName &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.timezone == timezone &&
      other.localStartDate == localStartDate &&
      other.localEndDate == localEndDate;

  @override
  int get hashCode => Object.hash(
    id,
    position,
    cityName,
    latitude,
    longitude,
    timezone,
    localStartDate,
    localEndDate,
  );
}

final class StopWeatherForecast {
  const StopWeatherForecast({
    this.dailyWeather = const [],
    this.currentTemp,
    this.currentWeatherCode,
    this.tomorrowWeatherCode,
    this.unavailableReason,
    this.opensOn,
  });

  final List<DailyWeather> dailyWeather;
  final double? currentTemp;
  final int? currentWeatherCode;
  final int? tomorrowWeatherCode;
  final String? unavailableReason;

  /// 아직 멀어서 예보가 없을 때, 첫 예보가 나오는 날(`12월 12일`). 고칠 것은 없고
  /// 기다리면 된다.
  final String? opensOn;

  bool get isUnavailable => unavailableReason != null;

  factory StopWeatherForecast.unavailable(String reason) =>
      StopWeatherForecast(unavailableReason: reason);
}

typedef TripWeatherStopsLoader =
    Future<Result<List<TripStop>, Exception>> Function(String tripId);
typedef StopWeatherForecastLoader =
    Future<StopWeatherForecast> Function(WeatherStopOption stop, DateTime now);

final tripWeatherStopsLoaderProvider = Provider<TripWeatherStopsLoader>((ref) {
  return (id) => ref.read(tripStopsProvider(id));
});

/// 오늘부터 며칠 뒤까지 예보를 받을 수 있는지.
const weatherForecastDays = 15;

final weatherNowProvider = Provider<DateTime>((_) => DateTime.now().toUtc());

/// Weather boundary for the dashboard summary and all-stop detail sheet.
final weatherHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

final stopWeatherForecastLoaderProvider = Provider<StopWeatherForecastLoader>((
  ref,
) {
  final client = ref.watch(weatherHttpClientProvider);
  return (stop, now) => fetchOpenMeteoStopForecast(stop, now, client: client);
});

List<WeatherStopOption> deriveWeatherStopOptions(List<TripStop> stops) {
  final ordered = [...stops]..sort((a, b) {
    final byPosition = a.position.compareTo(b.position);
    return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
  });
  return List.unmodifiable(
    ordered
        .where((stop) => stop.destination?.cityName != null)
        .map((stop) {
          final destination = stop.destination!;
          return WeatherStopOption(
            id: stop.id,
            position: stop.position,
            cityName: destination.cityName!.trim(),
            latitude: destination.latitude,
            longitude: destination.longitude,
            timezone: stop.timezone ?? destination.timezone,
            localStartDate: stop.localStartDate,
            localEndDate: stop.localEndDate,
          );
        })
        .where((stop) => stop.cityName.isNotEmpty),
  );
}

WeatherStopOption? defaultWeatherStop(
  List<WeatherStopOption> stops,
  DateTime now,
) {
  for (final stop in stops) {
    final timezone = stop.timezone;
    if (timezone == null) continue;
    try {
      final today = _dateOnly(ZonedScheduleTime.atLocation(now, timezone));
      final start = _parseDate(stop.localStartDate);
      final end = _parseDate(stop.localEndDate);
      if (start != null &&
          end != null &&
          !today.isBefore(start) &&
          !today.isAfter(end)) {
        return stop;
      }
    } on FormatException {
      // Invalid timezone/date metadata is shown as unavailable if selected.
    }
  }
  return stops.firstOrNull;
}

Future<StopWeatherForecast> fetchOpenMeteoStopForecast(
  WeatherStopOption stop,
  DateTime now, {
  http.Client? client,
}) async {
  final latitude = stop.latitude;
  final longitude = stop.longitude;
  if (latitude == null ||
      longitude == null ||
      !latitude.isFinite ||
      !longitude.isFinite ||
      latitude < -90 ||
      latitude > 90 ||
      longitude < -180 ||
      longitude > 180) {
    return StopWeatherForecast.unavailable('등록된 도시 좌표가 올바르지 않아 날씨를 제공할 수 없어요.');
  }

  final timezone = stop.timezone;
  if (timezone == null || timezone.trim().isEmpty) {
    return StopWeatherForecast.unavailable('등록된 도시 시간대가 없어 날씨를 제공할 수 없어요.');
  }

  late final DateTime today;
  try {
    today = _dateOnly(ZonedScheduleTime.atLocation(now, timezone));
  } on FormatException {
    return StopWeatherForecast.unavailable(
      '등록된 도시 시간대가 올바르지 않아 날씨를 제공할 수 없어요.',
    );
  }

  final rawStart = stop.localStartDate;
  final rawEnd = stop.localEndDate;
  DateTime? requestedStart;
  DateTime? requestedEnd;
  try {
    requestedStart = _parseDate(rawStart);
    requestedEnd = _parseDate(rawEnd);
  } on FormatException {
    return StopWeatherForecast.unavailable('도시 체류 기간이 올바르지 않아 날씨를 제공할 수 없어요.');
  }
  if ((rawStart == null) != (rawEnd == null)) {
    return StopWeatherForecast.unavailable('도시 체류 시작일과 종료일을 모두 등록해 주세요.');
  }
  if (requestedStart != null && requestedStart.isAfter(requestedEnd!)) {
    return StopWeatherForecast.unavailable('도시 체류 기간이 올바르지 않아 날씨를 제공할 수 없어요.');
  }

  requestedStart ??= today;
  requestedEnd ??= today.add(const Duration(days: 1));
  final forecastEnd = today.add(const Duration(days: weatherForecastDays));
  if (requestedEnd.isBefore(today)) {
    return StopWeatherForecast.unavailable('지난 체류 기간의 예보는 제공하지 않아요.');
  }
  if (requestedStart.isAfter(forecastEnd)) {
    final day = requestedStart.subtract(
      const Duration(days: weatherForecastDays),
    );
    final opensOn =
        '${day.year == today.year ? '' : '${day.year}년 '}${day.month}월 ${day.day}일';
    return StopWeatherForecast(
      unavailableReason: '$opensOn부터 예보를 볼 수 있어요.',
      opensOn: opensOn,
    );
  }
  final start = requestedStart.isBefore(today) ? today : requestedStart;
  final end = requestedEnd.isAfter(forecastEnd) ? forecastEnd : requestedEnd;

  final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
    'latitude': latitude.toString(),
    'longitude': longitude.toString(),
    'current_weather': 'true',
    'daily': 'temperature_2m_max,temperature_2m_min,weathercode',
    'timezone': timezone,
    'start_date': _formatDate(start),
    'end_date': _formatDate(end),
  });
  final response = await (client?.get(uri) ?? http.get(uri));
  if (response.statusCode != 200) {
    throw Exception('Open-Meteo HTTP ${response.statusCode}');
  }
  final data = jsonDecode(response.body) as Map<String, dynamic>;
  final current = data['current_weather'] as Map<String, dynamic>?;
  final daily = data['daily'] as Map<String, dynamic>?;
  final times = daily?['time'] as List<dynamic>? ?? const [];
  final codes = daily?['weathercode'] as List<dynamic>? ?? const [];
  final maxTemps = daily?['temperature_2m_max'] as List<dynamic>? ?? const [];
  final minTemps = daily?['temperature_2m_min'] as List<dynamic>? ?? const [];
  final count = times.length < codes.length ? times.length : codes.length;
  final weather = <DailyWeather>[];
  int? tomorrowCode;
  final tomorrow = today.add(const Duration(days: 1));
  for (var index = 0; index < count; index++) {
    final date = _parseDate(times[index] as String?);
    final code = (codes[index] as num?)?.toInt();
    if (date == null || code == null) continue;
    weather.add(
      DailyWeather(
        date: date,
        weatherCode: code,
        maxTemp:
            index < maxTemps.length
                ? (maxTemps[index] as num?)?.toDouble()
                : null,
        minTemp:
            index < minTemps.length
                ? (minTemps[index] as num?)?.toDouble()
                : null,
      ),
    );
    if (_sameDate(date, tomorrow)) tomorrowCode = code;
  }

  final includesToday = !today.isBefore(start) && !today.isAfter(end);
  return StopWeatherForecast(
    dailyWeather: List.unmodifiable(weather),
    currentTemp:
        includesToday ? (current?['temperature'] as num?)?.toDouble() : null,
    currentWeatherCode:
        includesToday ? (current?['weathercode'] as num?)?.toInt() : null,
    tomorrowWeatherCode: tomorrowCode,
  );
}

DateTime? _parseDate(String? value) {
  if (value == null) return null;
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
  if (match == null) throw FormatException('invalid date: $value');
  final date = DateTime.utc(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
  );
  if (_formatDate(date) != value) throw FormatException('invalid date: $value');
  return date;
}

DateTime _dateOnly(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

bool _sameDate(DateTime left, DateTime right) =>
    left.year == right.year &&
    left.month == right.month &&
    left.day == right.day;

String _formatDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
