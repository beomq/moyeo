import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/data/providers/auth_provider.dart';
import 'daily_weather.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../core/util/result.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';

class TripDashboardViewModel
    extends FamilyNotifier<TripDashboardState, String> {
  @override
  TripDashboardState build(String arg) {
    return const TripDashboardState();
  }

  String get tripId => arg;
  TripWorkspace? _workspace;

  // 대시보드 초기 데이터 구성 및 비동기 API 호출 시작
  void initialize(TripWorkspace workspace) {
    _workspace = workspace;
    // 1) 도시/국가 파싱 또는 추정
    String countryName = "일본";
    String cityName = "가고시마";

    try {
      if (workspace.trip.description.startsWith("{")) {
        final parsed = jsonDecode(workspace.trip.description);
        if (parsed['country'] != null) countryName = parsed['country'];
        if (parsed['city'] != null) cityName = parsed['city'];
      } else {
        final inferred = _inferLocation(
          workspace.trip.title,
          workspace.trip.description,
        );
        countryName = inferred['country']!;
        cityName = inferred['city']!;
      }
    } catch (_) {
      // fallback
    }

    final targetCurrency = _getTargetCurrency(countryName);

    state = state.copyWith(
      cityName: cityName,
      countryName: countryName,
      targetCurrency: targetCurrency,
      weatherLoading: true,
      ratesLoading: true,
      errorMessage: null,
    );

    // 2) 비동기 API 동시 호출
    _fetchWeather(cityName);
    _fetchExchangeRates(targetCurrency);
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

  // 날씨 API 호출
  Future<void> _fetchWeather(String city) async {
    final coords = _getCityCoords(city);
    try {
      final now = DateTime.now();
      final tomorrow = now.add(const Duration(days: 1));
      final tomorrowStr = _formatDate(tomorrow);

      // open-meteo forecast API 는 허용 날짜 범위가 있다 (오늘 기준 과거 약 92일,
      // 미래 약 16일). 여행 날짜가 범위를 벗어나면 400 응답으로 전체 요청이 실패해
      // 현재 날씨조차 표시되지 않으므로, 허용 범위로 클램프하거나 여행 전체가 범위
      // 밖이면 날짜 파라미터를 생략해 현재 날씨라도 확보한다.
      const minOffset = Duration(days: 90);
      const maxOffset = Duration(days: 15);
      final minStart = now.subtract(minOffset);
      final maxEnd = now.add(maxOffset);

      final tripStart = DateTime.tryParse(_workspace!.trip.startDate);
      final tripEnd = DateTime.tryParse(_workspace!.trip.endDate);

      DateTime? reqStart;
      DateTime? reqEnd;
      if (tripStart != null && tripEnd != null) {
        reqStart = tripStart.isBefore(minStart) ? minStart : tripStart;
        reqEnd = tripEnd.isAfter(maxEnd) ? maxEnd : tripEnd;
        if (reqStart.isAfter(reqEnd)) {
          // 클램프 후에도 역전이면 여행 전체가 허용 범위 밖 → 날짜 생략
          reqStart = null;
          reqEnd = null;
        }
      }

      final params = <String>[
        'latitude=${coords['lat']}',
        'longitude=${coords['lng']}',
        'current_weather=true',
        'daily=temperature_2m_max,temperature_2m_min,weathercode',
        'timezone=auto',
      ];
      if (reqStart != null && reqEnd != null) {
        params.add('start_date=${_formatDate(reqStart)}');
        params.add('end_date=${_formatDate(reqEnd)}');
      }
      final url = 'https://api.open-meteo.com/v1/forecast?${params.join('&')}';

      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        double? currentTemp;
        int? currentWeatherCode;
        int? tomorrowWeatherCode;
        List<DailyWeather> dailyWeather = [];

        if (data['current_weather'] != null) {
          currentTemp =
              (data['current_weather']['temperature'] as num).toDouble();
          currentWeatherCode = data['current_weather']['weathercode'] as int;
        }

        final daily = data['daily'];
        if (daily != null) {
          final times = daily['time'] as List?;
          final codes = daily['weathercode'] as List?;
          final maxTemps = daily['temperature_2m_max'] as List?;
          final minTemps = daily['temperature_2m_min'] as List?;

          if (times != null && codes != null) {
            for (int i = 0; i < times.length; i++) {
              final date = DateTime.tryParse(times[i] as String);
              if (date == null) continue;
              dailyWeather.add(
                DailyWeather(
                  date: date,
                  weatherCode: (codes[i] as num).toInt(),
                  maxTemp:
                      maxTemps != null && i < maxTemps.length
                          ? (maxTemps[i] as num?)?.toDouble()
                          : null,
                  minTemp:
                      minTemps != null && i < minTemps.length
                          ? (minTemps[i] as num?)?.toDouble()
                          : null,
                ),
              );

              if (_formatDate(date) == tomorrowStr) {
                tomorrowWeatherCode = (codes[i] as num).toInt();
              }
            }
          }
        }

        state = state.copyWith(
          currentTemp: currentTemp,
          currentWeatherCode: currentWeatherCode,
          tomorrowWeatherCode: tomorrowWeatherCode,
          dailyWeather: dailyWeather,
          weatherLoading: false,
        );
      } else {
        debugPrint('[Weather] HTTP ${response.statusCode}: ${response.body}');
        state = state.copyWith(weatherLoading: false);
      }
    } catch (e, st) {
      debugPrint('[Weather] fetch failed: $e\n$st');
      state = state.copyWith(weatherLoading: false);
    }
  }

  String _formatDate(DateTime date) {
    return "${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}";
  }

  // 환율 API 호출. 사용자 기준 통화(userBase) 기준으로 rates 맵을 가져온다.
  // rates[target] = 1 userBase 당 target. exchangeRate 는 기존 호환을 위해
  // "1 userBase 당 target" 값을 유지한다.
  Future<void> _fetchExchangeRates(String target) async {
    final userBase = await _fetchUserBaseCurrency();
    if (target == userBase) {
      state = state.copyWith(
        userBaseCurrency: userBase,
        exchangeRate: 1.0,
        rates: {userBase: 1.0},
        ratesLoading: false,
      );
      return;
    }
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
            exchangeRate: rates[target],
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

  // 도시별 위경도 헬퍼
  Map<String, double> _getCityCoords(String city) {
    final c = city.trim();
    if (c.contains("가고시마")) {
      return {"lat": 31.5968, "lng": 130.5571};
    }
    if (c.contains("도쿄")) {
      return {"lat": 35.6762, "lng": 139.6503};
    }
    if (c.contains("오사카")) {
      return {"lat": 34.6937, "lng": 135.5022};
    }
    if (c.contains("후쿠오카")) {
      return {"lat": 33.5902, "lng": 130.4017};
    }
    if (c.contains("삿포로")) {
      return {"lat": 43.0618, "lng": 141.3545};
    }
    if (c.contains("오키나와")) {
      return {"lat": 26.2124, "lng": 127.6809};
    }
    if (c.contains("서울")) {
      return {"lat": 37.5665, "lng": 126.9780};
    }
    if (c.contains("제주")) {
      return {"lat": 33.4996, "lng": 126.5312};
    }
    if (c.contains("부산")) {
      return {"lat": 35.1796, "lng": 129.0756};
    }
    if (c.contains("베이징")) {
      return {"lat": 39.9042, "lng": 116.4074};
    }
    if (c.contains("상하이")) {
      return {"lat": 31.2304, "lng": 121.4737};
    }
    if (c.contains("청두")) {
      return {"lat": 30.5728, "lng": 104.0668};
    }
    if (c.contains("광저우")) {
      return {"lat": 23.1291, "lng": 113.2644};
    }
    if (c.contains("칭다오")) {
      return {"lat": 36.0671, "lng": 120.3826};
    }
    if (c.contains("타이베이")) {
      return {"lat": 25.0330, "lng": 121.5654};
    }
    if (c.contains("가오슝")) {
      return {"lat": 22.6273, "lng": 120.3014};
    }
    if (c.contains("타이중")) {
      return {"lat": 24.1477, "lng": 120.6736};
    }
    if (c.contains("방콕")) {
      return {"lat": 13.7563, "lng": 100.5018};
    }
    if (c.contains("치앙마이")) {
      return {"lat": 18.7883, "lng": 98.9853};
    }
    if (c.contains("푸켓")) {
      return {"lat": 7.8804, "lng": 98.3923};
    }
    if (c.contains("뉴욕")) {
      return {"lat": 40.7128, "lng": -74.0060};
    }
    if (c.contains("로스앤젤레스") || c.contains("LA")) {
      return {"lat": 34.0522, "lng": -118.2437};
    }
    if (c.contains("샌프란시스코")) {
      return {"lat": 37.7749, "lng": -122.4194};
    }
    if (c.contains("하와이") || c.contains("호놀룰루")) {
      return {"lat": 21.3069, "lng": -157.8583};
    }
    if (c.contains("파리")) {
      return {"lat": 48.8566, "lng": 2.3522};
    }
    return {"lat": 35.6762, "lng": 139.6503}; // Default to Tokyo
  }

  // 국가별 통화 매핑 헬퍼
  String _getTargetCurrency(String country) {
    if (country.contains("대한민국") || country.contains("한국")) return "KRW";
    if (country.contains("일본")) return "JPY";
    if (country.contains("중국")) return "CNY";
    if (country.contains("대만")) return "TWD";
    if (country.contains("태국")) return "THB";
    if (country.contains("미국")) return "USD";
    if (country.contains("프랑스") || country.contains("유럽")) return "EUR";
    return "JPY";
  }

  // 텍스트 기반 도시 및 국가 추정
  Map<String, String> _inferLocation(String title, String description) {
    final text = "$title $description".toLowerCase();
    if (text.contains("도쿄") || text.contains("tokyo")) {
      return {"country": "일본", "city": "도쿄"};
    }
    if (text.contains("오사카") || text.contains("osaka")) {
      return {"country": "일본", "city": "오사카"};
    }
    if (text.contains("후쿠오카") || text.contains("fukuoka")) {
      return {"country": "일본", "city": "후쿠오카"};
    }
    if (text.contains("삿포로") || text.contains("sapporo")) {
      return {"country": "일본", "city": "삿포로"};
    }
    if (text.contains("오키나와") || text.contains("okinawa")) {
      return {"country": "일본", "city": "오키나와"};
    }
    if (text.contains("서울") || text.contains("seoul")) {
      return {"country": "대한민국", "city": "서울"};
    }
    if (text.contains("제주") || text.contains("jeju")) {
      return {"country": "대한민국", "city": "제주"};
    }
    if (text.contains("부산") || text.contains("busan")) {
      return {"country": "대한민국", "city": "부산"};
    }
    if (text.contains("베이징") || text.contains("beijing")) {
      return {"country": "중국", "city": "베이징"};
    }
    if (text.contains("상하이") || text.contains("shanghai")) {
      return {"country": "중국", "city": "상하이"};
    }
    if (text.contains("타이베이") || text.contains("taipei")) {
      return {"country": "대만", "city": "타이베이"};
    }
    if (text.contains("방콕") || text.contains("bangkok")) {
      return {"country": "태국", "city": "방콕"};
    }
    if (text.contains("치앙마이") || text.contains("chiang mai")) {
      return {"country": "태국", "city": "치앙마이"};
    }
    if (text.contains("하와이") || text.contains("hawaii")) {
      return {"country": "미국", "city": "하와이"};
    }
    if (text.contains("뉴욕") || text.contains("new york")) {
      return {"country": "미국", "city": "뉴욕"};
    }
    if (text.contains("파리") || text.contains("paris")) {
      return {"country": "프랑스", "city": "파리"};
    }
    return {"country": "일본", "city": "가고시마"};
  }
}

// Riverpod NotifierProvider.family 정의
final tripDashboardViewModelProvider =
    NotifierProvider.family<TripDashboardViewModel, TripDashboardState, String>(
      TripDashboardViewModel.new,
    );
