import 'package:flutter/material.dart';
import 'package:moyeo/core/theme/app_spacing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/common_widgets/app_skeleton.dart';
import 'package:moyeo/presentation/common_widgets/press_ink.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_weather_detail_sheet.dart';

class DashboardWeatherCard extends StatelessWidget {
  final TripDashboardState state;
  final Trip trip;

  /// 이 칸이 맡은 카드의 모서리.
  final BorderRadius corners;

  const DashboardWeatherCard({
    super.key,
    required this.state,
    required this.trip,
    this.corners = BorderRadius.zero,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (state.weatherLoading) {
      return const SizedBox(
        height: 46,
        child: Center(child: AppSkeleton(width: 100, height: 16)),
      );
    }

    final firstDay = state.dailyWeather.firstOrNull;
    final current = _describe(
      state.currentWeatherCode ?? firstDay?.weatherCode,
    );
    final temp = state.currentTemp ?? firstDay?.maxTemp;
    final unavailable = state.weatherUnavailableReason != null;
    final opensOn =
        state.weatherForecasts[state.selectedWeatherStopId]?.opensOn;
    final reading =
        opensOn != null
            ? '$opensOn부터 예보'
            : unavailable
            ? '예보 제공 불가'
            : '${temp?.toStringAsFixed(0) ?? '-'}° ${current.text}';
    final count = state.weatherStops.length;
    final city = state.cityName.isEmpty ? '여행지' : state.cityName;
    final citySummary = count > 1 ? '$city 외 ${count - 1}곳' : city;
    final showCity = !unavailable || count > 0;
    final title = showCity ? '$citySummary $reading' : reading;
    final style = AppTextStyles.bodySmall.copyWith(
      color: colors.textPrimary,
      fontWeight: FontWeight.w600,
    );

    return Semantics(
      container: true,
      button: count > 0,
      label: count > 0 ? '날씨 자세히, $title' : '날씨, $title',
      child: PressInk(
        onTap:
            count == 0
                ? null
                : () => _showWeatherDetail(context, reading, current.advice),
        decoration: BoxDecoration(borderRadius: corners),
        child: ExcludeSemantics(
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.s4,
              vertical: AppSpacing.s6,
            ),
            child: Center(
              heightFactor: 1,
              child:
                  unavailable
                      ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showCity)
                            Text(
                              citySummary,
                              textAlign: TextAlign.center,
                              style: style.copyWith(
                                fontSize: 13,
                                color: colors.textSecondary,
                              ),
                            ),
                          Text(
                            reading,
                            style: style,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      )
                      : Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpacing.s4,
                        children: [
                          if (count <= 1) ...[
                            Icon(current.icon, size: 18, color: colors.primary),
                            Text(
                              city,
                              style: style,
                              textAlign: TextAlign.center,
                            ),
                            Text(reading, style: style),
                          ] else
                            Text(
                              title,
                              style: style,
                              textAlign: TextAlign.center,
                            ),
                        ],
                      ),
            ),
          ),
        ),
      ),
    );
  }

  void _showWeatherDetail(BuildContext context, String reading, String advice) {
    final tomorrow =
        state.tomorrowWeatherCode == null
            ? '선택한 체류 기간의 예보'
            : '내일 ${_describe(state.tomorrowWeatherCode).text}';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (_) => DashboardWeatherDetailSheet(
            stops: state.weatherStops,
            forecasts: state.weatherForecasts,
            summary:
                state.weatherUnavailableReason == null
                    ? (
                      stopId: state.selectedWeatherStopId,
                      headline: '$reading · $tomorrow',
                      advice: advice,
                    )
                    : null,
          ),
    );
  }
}

({String text, IconData icon, String advice}) _describe(int? code) {
  final (text, icon, advice) = switch (code) {
    null => ('알 수 없음', Icons.help_outline, '기상 정보를 불러올 수 없어요.'),
    0 => ('맑음', Icons.wb_sunny, '자외선 차단제를 바르세요!'),
    >= 1 && <= 3 => ('구름 조금', Icons.wb_cloudy_outlined, '산책하기 좋은 날씨예요'),
    45 || 48 => ('안개', Icons.filter_drama_outlined, '이동 시 시야 확보에 주의하세요'),
    >= 51 && <= 55 => ('이슬비', Icons.opacity, '가벼운 우산을 챙기세요'),
    >= 61 && <= 65 => ('비', Icons.umbrella, '외출 시 우산을 꼭 챙기세요!'),
    >= 71 && <= 75 => ('눈', Icons.ac_unit, '길이 미끄러우니 조심하세요'),
    >= 80 && <= 82 => ('소나기', Icons.grain, '갑작스러운 비에 주의하세요'),
    95 => ('천둥번개', Icons.thunderstorm, '안전한 실내에 머무르세요'),
    _ => ('흐림', Icons.cloud, '구름이 많아 흐린 날씨예요'),
  };
  return (text: text, icon: icon, advice: advice);
}
