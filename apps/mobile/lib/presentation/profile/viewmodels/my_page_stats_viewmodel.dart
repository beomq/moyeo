import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/data/providers/auth_provider.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../data/repositories/trip_repository.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/util/result.dart';
import '../../../../core/util/currency_util.dart';

class MyPageStats {
  final int totalTrips;
  final double totalSpending;
  final Map<String, double> categorySpending;
  final List<CompanionInfo> companions;
  final bool isLoading;
  final String? errorMessage;

  /// 통계 합산·표시에 사용하는 사용자 기준 통화.
  final String baseCurrency;

  const MyPageStats({
    this.totalTrips = 0,
    this.totalSpending = 0,
    this.categorySpending = const {},
    this.companions = const [],
    this.isLoading = false,
    this.errorMessage,
    this.baseCurrency = 'KRW',
  });

  MyPageStats copyWith({
    int? totalTrips,
    double? totalSpending,
    Map<String, double>? categorySpending,
    List<CompanionInfo>? companions,
    bool? isLoading,
    String? errorMessage,
    String? baseCurrency,
  }) {
    return MyPageStats(
      totalTrips: totalTrips ?? this.totalTrips,
      totalSpending: totalSpending ?? this.totalSpending,
      categorySpending: categorySpending ?? this.categorySpending,
      companions: companions ?? this.companions,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage ?? this.errorMessage,
      baseCurrency: baseCurrency ?? this.baseCurrency,
    );
  }
}

class CompanionInfo {
  final String name;
  final int count;
  final List<String> trips;
  final String? avatarUrl;

  const CompanionInfo({
    required this.name,
    required this.count,
    required this.trips,
    this.avatarUrl,
  });
}

class MyPageStatsNotifier extends Notifier<MyPageStats> {
  late final TripRepository _tripRepository;

  @override
  MyPageStats build() {
    _tripRepository = sl<TripRepository>();
    Future.microtask(() => loadStats());
    return const MyPageStats(isLoading: true);
  }

  /// 사용자 기준 통화(userBase) 기준 환율 맵을 가져온다. rates[target] = 1 userBase 당 target.
  Future<Map<String, double>?> _fetchRates(String userBase) async {
    try {
      final response = await http.get(
        Uri.parse('https://open.er-api.com/v6/latest/$userBase'),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final ratesMap = data['rates'] as Map<String, dynamic>?;
        if (ratesMap != null) {
          return ratesMap.map(
            (key, value) => MapEntry(key, (value as num).toDouble()),
          );
        }
      }
    } catch (_) {}
    return null;
  }

  /// 여행 기준 통화(tripBase) 금액을 사용자 기준 통화(userBase)로 환산. 환율 없으면 원금액.
  double _convertToUserBase(
    double amountTripBase,
    String tripBaseCurrency,
    String userBase,
    Map<String, double>? rates,
  ) {
    return CurrencyUtil.convertToBase(
      amount: amountTripBase,
      fromCurrency: tripBaseCurrency,
      base: userBase,
      rates: rates,
    );
  }

  /// 현재 로그인 사용자의 기준 통화. 조회 실패 시 KRW.
  Future<String> _fetchUserBaseCurrency() async {
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null) return 'KRW';
    final result = await _tripRepository.getProfile(userId);
    if (result is Success<UserProfile, Exception>) {
      return result.value.baseCurrency;
    }
    return 'KRW';
  }

  Future<void> loadStats() async {
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      final tripsResult = await _tripRepository.listTrips();

      if (tripsResult is Success<List<Trip>, Exception>) {
        final trips = tripsResult.value;
        final userBase = await _fetchUserBaseCurrency();
        if (trips.isEmpty) {
          state = MyPageStats(isLoading: false, baseCurrency: userBase);
          return;
        }

        final rates = await _fetchRates(userBase);

        double totalSpending = 0;
        final Map<String, double> categorySpending = {
          '식비': 0,
          '쇼핑': 0,
          '교통': 0,
          '숙박': 0,
          '기타': 0,
        };
        final Map<String, _CompanionData> companionCounts = {};

        final workspaceFutures = trips.map(
          (t) => _tripRepository.getTripWorkspace(t.id, includePhotos: false),
        );
        final workspacesResults = await Future.wait(workspaceFutures);

        for (final wsResult in workspacesResults) {
          if (wsResult is Success<TripWorkspace, Exception>) {
            final ws = wsResult.value;
            final baseCurrency = ws.trip.baseCurrency;

            for (final exp in ws.expenses) {
              final amountKrw = _convertToUserBase(
                exp.amountBase,
                baseCurrency,
                userBase,
                rates,
              );
              totalSpending += amountKrw;

              final title = exp.title.toLowerCase();
              if (title.contains('먹') ||
                  title.contains('식') ||
                  title.contains('야끼니꾸') ||
                  title.contains('라멘') ||
                  title.contains('카페') ||
                  title.contains('밥') ||
                  title.contains('디저트')) {
                categorySpending['식비'] =
                    (categorySpending['식비'] ?? 0) + amountKrw;
              } else if (title.contains('쇼핑') ||
                  title.contains('돈키호테') ||
                  title.contains('마트') ||
                  title.contains('선물') ||
                  title.contains('편의점')) {
                categorySpending['쇼핑'] =
                    (categorySpending['쇼핑'] ?? 0) + amountKrw;
              } else if (title.contains('주유') ||
                  title.contains('차') ||
                  title.contains('렌트') ||
                  title.contains('택시') ||
                  title.contains('기차') ||
                  title.contains('항공') ||
                  title.contains('비행기') ||
                  title.contains('버스')) {
                categorySpending['교통'] =
                    (categorySpending['교통'] ?? 0) + amountKrw;
              } else if (title.contains('호텔') ||
                  title.contains('에어비앤비') ||
                  title.contains('숙소') ||
                  title.contains('민박')) {
                categorySpending['숙박'] =
                    (categorySpending['숙박'] ?? 0) + amountKrw;
              } else {
                categorySpending['기타'] =
                    (categorySpending['기타'] ?? 0) + amountKrw;
              }
            }

            final myId = ref.read(currentUserProvider)?.id;

            for (final member in ws.members) {
              if (myId != null && member.id == myId) {
                continue;
              }
              final name = member.name;
              if (!companionCounts.containsKey(name)) {
                companionCounts[name] = _CompanionData(
                  count: 0,
                  trips: [],
                  avatarUrl: member.avatarUrl,
                );
              }
              companionCounts[name]!.count += 1;
              if (!companionCounts[name]!.trips.contains(ws.trip.title)) {
                companionCounts[name]!.trips.add(ws.trip.title);
              }
              if (member.avatarUrl != null &&
                  companionCounts[name]!.avatarUrl == null) {
                companionCounts[name]!.avatarUrl = member.avatarUrl;
              }
            }
          }
        }

        final companionsList =
            companionCounts.entries.map((e) {
              return CompanionInfo(
                name: e.key,
                count: e.value.count,
                trips: e.value.trips,
                avatarUrl: e.value.avatarUrl,
              );
            }).toList();
        companionsList.sort((a, b) => b.count.compareTo(a.count));

        state = MyPageStats(
          totalTrips: trips.length,
          totalSpending: totalSpending,
          categorySpending: categorySpending,
          companions: companionsList,
          isLoading: false,
          baseCurrency: userBase,
        );
      } else if (tripsResult is Failure<List<Trip>, Exception>) {
        final error = tripsResult.exception;
        state = MyPageStats(
          isLoading: false,
          errorMessage: error.toString().replaceAll('Exception: ', ''),
        );
      }
    } catch (e) {
      state = MyPageStats(
        isLoading: false,
        errorMessage: '통계 정보를 계산하는 중 오류 발생: $e',
      );
    }
  }
}

class _CompanionData {
  int count;
  List<String> trips;
  String? avatarUrl;

  _CompanionData({required this.count, required this.trips, this.avatarUrl});
}

final myPageStatsProvider = NotifierProvider<MyPageStatsNotifier, MyPageStats>(
  MyPageStatsNotifier.new,
);
