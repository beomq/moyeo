import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/daily_weather.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';

class DashboardWeatherDetailSheet extends StatelessWidget {
  const DashboardWeatherDetailSheet({
    super.key,
    required this.stops,
    required this.forecasts,
    this.summary,
  });

  final List<WeatherStopOption> stops;
  final Map<String, StopWeatherForecast> forecasts;
  final ({String? stopId, String headline, String advice})? summary;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SafeArea(
      top: false,
      child: Container(
        key: const Key('all-stop-weather-sheet'),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.s20,
          AppSpacing.s16,
          AppSpacing.s20,
          AppSpacing.s16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('여행지 전체 날씨', style: AppTextStyles.titleMedium),
                ),
                IconButton(
                  tooltip: '닫기',
                  icon: Icon(Icons.close, color: colors.textSecondary),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            Text(
              '도시별 체류 기간의 예보를 한눈에 확인하세요.',
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
            Gaps.h12,
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: stops.length,
                separatorBuilder: (_, __) => Gaps.h12,
                itemBuilder: (context, index) {
                  final stop = stops[index];
                  return _StopForecastPeriod(
                    stop: stop,
                    forecast: forecasts[stop.id],
                    summary: summary?.stopId == stop.id ? summary : null,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StopForecastPeriod extends StatelessWidget {
  const _StopForecastPeriod({
    required this.stop,
    required this.forecast,
    required this.summary,
  });

  final WeatherStopOption stop;
  final StopWeatherForecast? forecast;
  final ({String? stopId, String headline, String advice})? summary;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final String? unavailableReason =
        forecast == null
            ? '날씨 정보를 불러오지 못했어요.'
            : forecast!.unavailableReason;
    final weather = forecast?.dailyWeather ?? const <DailyWeather>[];

    return Container(
      key: ValueKey('weather-period-${stop.id}'),
      padding: AppSpacing.all16,
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: AppDecorations.borderMedium,
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.location_on_outlined, size: 18, color: colors.primary),
              Gaps.w6,
              Expanded(
                child: Text(
                  stop.cityName,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          Gaps.h4,
          Text(
            _dateRange(stop),
            style: AppTextStyles.caption.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
          Gaps.h10,
          if (summary case final info?) ...[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s12,
                vertical: AppSpacing.s8,
              ),
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: 0.10),
                borderRadius: AppDecorations.borderSmall,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    info.headline,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  Gaps.h4,
                  Text(
                    info.advice,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Gaps.h8,
          ],
          if (unavailableReason != null)
            Text(
              unavailableReason,
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            )
          else if (weather.isEmpty)
            Text(
              '이 기간의 예보가 없어요.',
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            )
          else ...[
            Text(
              '최고 / 최저',
              textAlign: TextAlign.end,
              style: AppTextStyles.bodySmall.copyWith(
                fontSize: 13,
                color: colors.textSecondary,
              ),
            ),
            for (final day in weather) _ForecastDay(day: day),
          ],
        ],
      ),
    );
  }

  String _dateRange(WeatherStopOption stop) {
    final start = stop.localStartDate;
    final end = stop.localEndDate;
    if (start == null || end == null) return '날짜 미정';
    return '$start - $end';
  }
}

class _ForecastDay extends StatelessWidget {
  const _ForecastDay({required this.day});

  final DailyWeather day;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
      child: Row(
        children: [
          SizedBox(
            width: 54,
            child: Text(
              '${day.date.month}/${day.date.day}',
              style: AppTextStyles.bodySmall,
            ),
          ),
          Icon(_weatherIcon(day.weatherCode), size: 20, color: colors.primary),
          Gaps.w8,
          Expanded(
            child: Text(
              _weatherLabel(day.weatherCode),
              style: AppTextStyles.bodySmall.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
          Text(
            '${_temperature(day.maxTemp)} / ${_temperature(day.minTemp)}',
            style: AppTextStyles.bodySmall.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

String _temperature(double? value) => value == null ? '-' : '${value.round()}°';

String _weatherLabel(int code) {
  if (code == 0) return '맑음';
  if (code >= 1 && code <= 3) return '구름 조금';
  if (code == 45 || code == 48) return '안개';
  if (code >= 51 && code <= 55) return '이슬비';
  if (code >= 61 && code <= 65) return '비';
  if (code >= 71 && code <= 75) return '눈';
  if (code >= 80 && code <= 82) return '소나기';
  if (code >= 95) return '천둥번개';
  return '흐림';
}

IconData _weatherIcon(int code) {
  if (code == 0) return Icons.wb_sunny_outlined;
  if (code >= 71 && code <= 77) return Icons.ac_unit;
  if (code >= 51 && code <= 82) return Icons.umbrella_outlined;
  if (code >= 95) return Icons.thunderstorm_outlined;
  return Icons.cloud_outlined;
}
