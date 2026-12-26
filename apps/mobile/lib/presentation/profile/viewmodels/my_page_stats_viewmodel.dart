import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/profile_stats_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'my_page_fx_rates.dart';
import 'my_page_stats_calculator.dart';
import 'my_page_trip_map_locations.dart';
import 'profile_viewmodel.dart';

class MyPageStats {
  final int totalTrips;
  final double totalSpending;
  final Map<String, double> categorySpending;
  final List<CompanionInfo> companions;
  final bool isLoading;
  final String? errorMessage;
  final Set<String> fallbackCurrencies;
  final List<TripMapRegion> tripMapRegions;
  final String baseCurrency;

  const MyPageStats({
    this.totalTrips = 0,
    this.totalSpending = 0,
    this.categorySpending = const {},
    this.companions = const [],
    this.isLoading = false,
    this.errorMessage,
    this.fallbackCurrencies = const {},
    this.tripMapRegions = const [],
    this.baseCurrency = 'KRW',
  });

  MyPageStats copyWith({
    int? totalTrips,
    double? totalSpending,
    Map<String, double>? categorySpending,
    List<CompanionInfo>? companions,
    bool? isLoading,
    String? errorMessage,
    Set<String>? fallbackCurrencies,
    List<TripMapRegion>? tripMapRegions,
    String? baseCurrency,
  }) => MyPageStats(
    totalTrips: totalTrips ?? this.totalTrips,
    totalSpending: totalSpending ?? this.totalSpending,
    categorySpending: categorySpending ?? this.categorySpending,
    companions: companions ?? this.companions,
    isLoading: isLoading ?? this.isLoading,
    errorMessage: errorMessage ?? this.errorMessage,
    fallbackCurrencies: fallbackCurrencies ?? this.fallbackCurrencies,
    tripMapRegions: tripMapRegions ?? this.tripMapRegions,
    baseCurrency: baseCurrency ?? this.baseCurrency,
  );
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

final profileStatsClientProvider = Provider<SupabaseClient>((ref) => sl<SupabaseClient>());

class MyPageStatsNotifier extends Notifier<MyPageStats> {
  MyPageStatsNotifier({
    MyPageStatsRepository? repository,
    http.Client? httpClient,
    String? Function()? currentUserId,
    ProviderListenable<String?>? userIdListenable,
    ProviderListenable<Object?>? authLifecycleListenable,
    Duration? fxTimeout,
  }) : _repository = repository,
       _httpClient = httpClient,
       _currentUserId = currentUserId,
       _userIdListenable = userIdListenable,
       _authLifecycle = authLifecycleListenable,
       _fxTimeout = fxTimeout ?? const Duration(seconds: 8);

  final MyPageStatsRepository? _repository;
  final http.Client? _httpClient;
  final String? Function()? _currentUserId;
  final ProviderListenable<String?>? _userIdListenable;
  final ProviderListenable<Object?>? _authLifecycle;
  final Duration _fxTimeout;
  var _sequence = 0;
  late WorkspaceViewerIdentity? Function() _viewer;
  http.Client? _activeClient;

  @override
  MyPageStats build() {
    final listenable = _userIdListenable;
    final current = _currentUserId;
    if (listenable == null && current == null) {
      ref.watch(currentWorkspaceViewerProvider);
      _viewer = () => ref.read(currentWorkspaceViewerProvider);
    } else {
      if (listenable != null) ref.watch(listenable);
      _viewer = () {
        final id = listenable != null ? ref.read(listenable) : current?.call();
        return id == null ? null : WorkspaceViewerIdentity(userId: id, generation: 0);
      };
      if (_authLifecycle case final lifecycle?) {
        final viewer = _viewer();
        ref.listen(lifecycle, (_, __) {
          if (viewer != _viewer()) ref.invalidateSelf();
        });
      }
    }
    final sequence = ++_sequence;
    // A paused tab must neither continue pagination nor reuse a previous
    // projection on the next visit (including the standalone profile route).
    ref.onCancel(ref.invalidateSelf);
    ref.onDispose(() {
      _sequence++;
      _activeClient?.close();
      _activeClient = null;
    });
    Future.microtask(() {
      if (_sequence == sequence) return loadStats();
    });
    return const MyPageStats(isLoading: true);
  }

  Future<void> loadStats() async {
    final viewer = _viewer();
    final sequence = ++_sequence;
    _activeClient?.close();
    _activeClient = null;
    if (viewer == null) {
      state = const MyPageStats(errorMessage: '로그인 세션이 만료되었습니다.');
      return;
    }
    bool current() => sequence == _sequence && _viewer() == viewer;
    var regions = const <TripMapRegion>[];
    state = const MyPageStats(isLoading: true);
    try {
      final repository = _repository ?? ProfileStatsRepository(
        ref.read(profileStatsClientProvider),
        (id) async {
          await ref.read(profileViewModelProvider.notifier).loadProfile(id);
          if (!current()) return '';
          return ref.read(profileViewModelProvider).whenOrNull(
            success: (profile) => profile.id == id ? profile.baseCurrency : null,
          ) ?? '';
        },
      );
      final data = await repository.load(viewer.userId, current);
      if (!current() || data == null) return;
      final base = data.baseCurrency;
      final burdens = [
        for (final trip in data.trips)
          for (final cost in trip.spending)
            if (cost.amount != 0)
              (title: cost.title, currency: trip.currency, amount: cost.amount),
      ];
      regions = resolveProfileRegions(data.trips.map(
        (trip) => (id: trip.id, title: trip.title, city: trip.city),
      ));
      final currencies = burdens.map((item) => item.currency).toSet()..remove(base);
      final rates = resolveMyPageFxRates(
        userBaseCurrency: base,
        requiredCurrencies: currencies,
        liveRates: currencies.isEmpty ? const {} : await _fetchRates(base),
      );
      if (!current()) return;
      final spending = calculateProfileSpending(
        burdens: burdens,
        userBaseCurrency: base,
        rates: rates.rates,
        referenceWon: rates.referenceWon,
      );
      state = MyPageStats(
        totalTrips: data.trips.length,
        totalSpending: spending.totalSpending,
        categorySpending: spending.categorySpending,
        companions: _companions(data.trips),
        fallbackCurrencies: rates.fallbackCurrencies,
        tripMapRegions: regions,
        baseCurrency: base,
      );
    } catch (error) {
      if (!current()) return;
      state = MyPageStats(
        errorMessage: error is MyPageStatsCalculationException
            ? error.message : '통계 정보를 계산하는 중 오류가 발생했습니다.',
        tripMapRegions: regions,
      );
    }
  }

  Future<Map<String, double>> _fetchRates(String base) async {
    final client = _httpClient ?? (_activeClient = http.Client());
    try {
      final response = await client
          .get(Uri.parse('https://open.er-api.com/v6/latest/$base'))
          .timeout(_fxTimeout);
      if (response.statusCode == 200) {
        if (jsonDecode(response.body) case {'rates': Map<String, dynamic> rates}) {
          return {
            for (final entry in rates.entries)
              if (entry.value case num value) entry.key: value.toDouble(),
          };
        }
      }
      return const {};
    } on Exception {
      // Missing rates are disclosed as reference values or a strict error.
      return const {};
    } finally {
      if (identical(_activeClient, client)) {
        client.close();
        _activeClient = null;
      }
    }
  }
}

List<CompanionInfo> _companions(List<ProfileTrip> trips) {
  final people = <String, ProfileCompanion>{};
  final titles = <String, Map<String, String>>{};
  for (final trip in trips) {
    for (final person in trip.companions) {
      final prior = people[person.id];
      if (prior == null || prior.avatarUrl == null) people[person.id] = person;
      (titles[person.id] ??= {})[trip.id] = trip.title;
    }
  }
  final ids = people.keys.toList()..sort((a, b) {
    final count = titles[b]!.length.compareTo(titles[a]!.length);
    return count == 0 ? a.compareTo(b) : count;
  });
  return [
    for (final id in ids)
      CompanionInfo(
        name: people[id]!.name, avatarUrl: people[id]!.avatarUrl,
        count: titles[id]!.length, trips: titles[id]!.values.toList(),
      ),
  ];
}

final myPageStatsProvider = NotifierProvider<MyPageStatsNotifier, MyPageStats>(
  MyPageStatsNotifier.new,
);
