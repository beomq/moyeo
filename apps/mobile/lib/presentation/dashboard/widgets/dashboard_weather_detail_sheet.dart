import 'package:flutter/material.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_theme.dart';
import '../viewmodels/daily_weather.dart';

class DashboardWeatherDetailSheet extends StatelessWidget {
  final List<DailyWeather> dailyWeather;
  final String cityName;

  const DashboardWeatherDetailSheet({
    super.key,
    required this.dailyWeather,
    required this.cityName,
  });

  static const List<String> _weekdays = ['월', '화', '수', '목', '금', '토', '일'];

  String _formatDate(DateTime date) {
    return '${date.month}/${date.day} ${_weekdays[date.weekday - 1]}';
  }

  String _tempString(double? value) {
    if (value == null) return '-';
    return '${value.toStringAsFixed(0)}°';
  }

  _WeatherDesc _getWeatherDesc(int code) {
    if (code == 0) {
      return _WeatherDesc(
        text: '맑음',
        icon: Icons.wb_sunny,
        color: Colors.orangeAccent,
      );
    }
    if (code >= 1 && code <= 3) {
      return _WeatherDesc(
        text: '구름 조금',
        icon: Icons.wb_cloudy_outlined,
        color: Colors.amber,
      );
    }
    if (code == 45 || code == 48) {
      return _WeatherDesc(
        text: '안개',
        icon: Icons.filter_drama_outlined,
        color: Colors.blueGrey,
      );
    }
    if (code >= 51 && code <= 55) {
      return _WeatherDesc(
        text: '이슬비',
        icon: Icons.opacity,
        color: Colors.blueAccent,
      );
    }
    if (code >= 61 && code <= 65) {
      return _WeatherDesc(text: '비', icon: Icons.umbrella, color: Colors.blue);
    }
    if (code >= 71 && code <= 75) {
      return _WeatherDesc(
        text: '눈',
        icon: Icons.ac_unit,
        color: Colors.lightBlueAccent,
      );
    }
    if (code >= 80 && code <= 82) {
      return _WeatherDesc(
        text: '소나기',
        icon: Icons.grain,
        color: Colors.blueAccent,
      );
    }
    if (code == 95) {
      return _WeatherDesc(
        text: '천둥번개',
        icon: Icons.thunderstorm,
        color: Colors.redAccent,
      );
    }
    return _WeatherDesc(text: '흐림', icon: Icons.cloud, color: Colors.grey);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      margin: EdgeInsets.only(
        top:
            80 + bottomInset > MediaQuery.of(context).size.height - 400
                ? 80
                : 0,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.only(
        left: AppSpacing.s24,
        right: AppSpacing.s24,
        top: AppSpacing.s24,
        bottom: 24 + bottomInset,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('여행 날씨 예보 🌤️', style: AppTextStyles.titleMedium),
              IconButton(
                icon: Icon(Icons.close, color: colors.textSecondary),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          Gaps.h4,
          Text(
            cityName,
            style: AppTextStyles.bodyMedium.copyWith(
              color: colors.textSecondary,
              fontWeight: FontWeight.bold,
            ),
          ),
          Gaps.h16,
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: dailyWeather.length,
              itemBuilder: (context, index) {
                final day = dailyWeather[index];
                final info = _getWeatherDesc(day.weatherCode);

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 60,
                        child: Text(
                          _formatDate(day.date),
                          style: AppTextStyles.bodySmall.copyWith(
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      Icon(info.icon, size: 22, color: info.color),
                      Gaps.w12,
                      Expanded(
                        child: Text(
                          info.text,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                      Text(
                        '${_tempString(day.maxTemp)} / ${_tempString(day.minTemp)}',
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.bold,
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          Gaps.h12,
        ],
      ),
    );
  }
}

class _WeatherDesc {
  final String text;
  final IconData icon;
  final Color color;

  const _WeatherDesc({
    required this.text,
    required this.icon,
    required this.color,
  });
}
