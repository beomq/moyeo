import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';

class DashboardWeatherCard extends StatelessWidget {
  final TripDashboardState state;

  const DashboardWeatherCard({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (state.weatherLoading) {
      return Container(
        height: 146,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF161619) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
          ),
          boxShadow:
              isDark
                  ? []
                  : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
        ),
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: AppColors.of(context).primary,
            ),
          ),
        ),
      );
    }

    final currentInfo = _getWeatherDesc(state.currentWeatherCode);
    final tomorrowInfo = _getWeatherDesc(state.tomorrowWeatherCode);

    final String currentTempStr =
        state.currentTemp != null
            ? '${state.currentTemp!.toStringAsFixed(0)}°'
            : '-°';
    final String tomorrowTempStr =
        state.currentTemp != null
            ? '${(state.currentTemp! - 2).toStringAsFixed(0)}°'
            : '21°';
    final String cityName = state.cityName.isNotEmpty ? state.cityName : '여행지';

    return Container(
      height: 146,
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF161619) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF1E1E24) : Colors.grey.shade100,
        ),
        boxShadow:
            isDark
                ? []
                : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color:
                      isDark
                          ? const Color(0xFF1E293B)
                          : const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  cityName,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color:
                        isDark
                            ? const Color(0xFF60A5FA)
                            : const Color(0xFF2563EB),
                  ),
                ),
              ),
              Icon(
                currentInfo.icon,
                size: 20,
                color:
                    isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '$currentTempStr ${currentInfo.text}',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: AppColors.of(context).textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            currentInfo.recommendation,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9,
              color: isDark ? Colors.grey.shade500 : Colors.grey.shade600,
              fontWeight: FontWeight.w500,
            ),
          ),
          const Spacer(),
          Text(
            '내일 $tomorrowTempStr • ${tomorrowInfo.text}',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: AppColors.of(context).textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  _WeatherDesc _getWeatherDesc(int? code) {
    if (code == null) {
      return _WeatherDesc(
        text: "알 수 없음",
        icon: Icons.help_outline,
        color: Colors.grey,
        recommendation: "기상 정보를 불러올 수 없습니다.",
      );
    }
    if (code == 0) {
      return _WeatherDesc(
        text: "맑음",
        icon: Icons.wb_sunny,
        color: Colors.orangeAccent,
        recommendation: "자외선 차단제를 바르세요! ☀️",
      );
    }
    if (code >= 1 && code <= 3) {
      return _WeatherDesc(
        text: "구름 조금",
        icon: Icons.wb_cloudy_outlined,
        color: Colors.amber,
        recommendation: "산책하기 좋은 날씨예요 🌤️",
      );
    }
    if (code == 45 || code == 48) {
      return _WeatherDesc(
        text: "안개",
        icon: Icons.filter_drama_outlined,
        color: Colors.blueGrey,
        recommendation: "이동 시 시야 확보에 주의하세요 🌫️",
      );
    }
    if (code >= 51 && code <= 55) {
      return _WeatherDesc(
        text: "이슬비",
        icon: Icons.opacity,
        color: Colors.blueAccent,
        recommendation: "가벼운 우산을 챙기세요 💧",
      );
    }
    if (code >= 61 && code <= 65) {
      return _WeatherDesc(
        text: "비",
        icon: Icons.umbrella,
        color: Colors.blue,
        recommendation: "외출 시 우산을 꼭 챙기세요! ☔",
      );
    }
    if (code >= 71 && code <= 75) {
      return _WeatherDesc(
        text: "눈",
        icon: Icons.ac_unit,
        color: Colors.lightBlueAccent,
        recommendation: "길이 미끄러우니 조심하세요 ❄️",
      );
    }
    if (code >= 80 && code <= 82) {
      return _WeatherDesc(
        text: "소나기",
        icon: Icons.grain,
        color: Colors.blueAccent,
        recommendation: "갑작스러운 비에 주의하세요 🌦️",
      );
    }
    if (code == 95) {
      return _WeatherDesc(
        text: "천둥번개",
        icon: Icons.thunderstorm,
        color: Colors.redAccent,
        recommendation: "안전한 실내에 머무르세요 ⚡",
      );
    }
    return _WeatherDesc(
      text: "흐림",
      icon: Icons.cloud,
      color: Colors.grey,
      recommendation: "구름이 많아 흐린 날씨예요 ☁️",
    );
  }
}

class _WeatherDesc {
  final String text;
  final IconData icon;
  final Color color;
  final String recommendation;

  _WeatherDesc({
    required this.text,
    required this.icon,
    required this.color,
    required this.recommendation,
  });
}
