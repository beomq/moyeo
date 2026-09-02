import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/data/providers/auth_provider.dart';
import '../../../../core/di/injection_container.dart';
import '../../../../data/repositories/trip_repository.dart';
import '../../../../data/models/trip_models.dart';
import '../../../../core/util/result.dart';
import 'my_page_fx_rates.dart';
import 'my_page_stats_calculator.dart';
import 'my_page_trip_map_locations.dart';

class MyPageStats {
  final int totalTrips;
  final double totalSpending;
  final Map<String, double> categorySpending;
  final List<CompanionInfo> companions;
  final bool isLoading;
  final String? errorMessage;
  final Set<String> fallbackCurrencies;
  final List<TripMapRegion> tripMapRegions;

  /// 통계 합산·표시에 사용하는 사용자 기준 통화.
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
  }) {
    return MyPageStats(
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

abstract interface class MyPageStatsRepository {
  Future<Result<List<Trip>, Exception>> listTrips();

  Future<Result<UserProfile, Exception>> getProfile(String userId);

  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  });
}

class _TripRepositoryStatsAdapter implements MyPageStatsRepository {
  final TripRepository _repository;

  const _TripRepositoryStatsAdapter(this._repository);

  @override
  Future<Result<List<Trip>, Exception>> listTrips() => _repository.listTrips();

  @override
  Future<Result<UserProfile, Exception>> getProfile(String userId) =>
      _repository.getProfile(userId);

  @override
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  }) => _repository.getTripWorkspace(tripId, includePhotos: includePhotos);
}

class MyPageStatsNotifier extends Notifier<MyPageStats> {
  final MyPageStatsRepository? _providedRepository;
  final http.Client? _providedHttpClient;
  final String? Function()? _providedCurrentUserId;
  final ProviderListenable<String?>? _providedUserIdListenable;
  final ProviderListenable<Object?>? _providedAuthLifecycleListenable;
  final Duration _fxTimeout;

  late final MyPageStatsRepository _repository;
  late final http.Client _httpClient;
  late final String? Function() _currentUserId;
  var _initialized = false;
  var _hasBuiltIdentity = false;
  String? _builtUserId;
  String? _activeUserId;
  MyPageStats _latestState = const MyPageStats(isLoading: true);
  var _loadGeneration = 0;

  MyPageStatsNotifier({
    MyPageStatsRepository? repository,
    http.Client? httpClient,
    String? Function()? currentUserId,
    ProviderListenable<String?>? userIdListenable,
    ProviderListenable<Object?>? authLifecycleListenable,
    Duration? fxTimeout,
  }) : _providedRepository = repository,
       _providedHttpClient = httpClient,
       _providedCurrentUserId = currentUserId,
       _providedUserIdListenable = userIdListenable,
       _providedAuthLifecycleListenable = authLifecycleListenable,
       _fxTimeout = fxTimeout ?? const Duration(seconds: 8);

  @override
  MyPageStats build() {
    if (!_initialized) {
      _repository =
          _providedRepository ??
          _TripRepositoryStatsAdapter(sl<TripRepository>());
      _httpClient = _providedHttpClient ?? http.Client();
      final userIdListenable = _providedUserIdListenable;
      _currentUserId =
          _providedCurrentUserId ??
          (userIdListenable != null
              ? () => ref.read(userIdListenable)
              : () => _activeUserId);
      ref.onDispose(_httpClient.close);
      _initialized = true;
    }

    final authLifecycleListenable = _providedAuthLifecycleListenable;
    if (authLifecycleListenable != null) {
      ref.watch(authLifecycleListenable);
    }

    final userIdListenable = _providedUserIdListenable;
    final currentUserId = _providedCurrentUserId;
    if (userIdListenable != null) {
      _activeUserId = ref.watch(userIdListenable);
    } else if (currentUserId != null) {
      _activeUserId = currentUserId();
    } else {
      final authState = ref.watch(authStateProvider);
      _activeUserId = authState.when(
        data: (event) => event.session?.user.id,
        error: (_, __) => ref.read(currentUserProvider)?.id,
        loading: () => ref.read(currentUserProvider)?.id,
      );
    }

    if (_hasBuiltIdentity && _activeUserId == _builtUserId) {
      return _latestState;
    }
    _hasBuiltIdentity = true;
    _builtUserId = _activeUserId;
    _latestState = const MyPageStats(isLoading: true);
    final buildGeneration = ++_loadGeneration;
    Future.microtask(() {
      if (buildGeneration == _loadGeneration) loadStats();
    });
    return _latestState;
  }

  Future<Map<String, double>> _fetchRates(String userBase) async {
    try {
      final response = await _httpClient
          .get(Uri.parse('https://open.er-api.com/v6/latest/$userBase'))
          .timeout(_fxTimeout);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic>) {
          final ratesMap = data['rates'];
          if (ratesMap is Map<String, dynamic>) {
            final parsedRates = <String, double>{};
            for (final entry in ratesMap.entries) {
              final value = entry.value;
              if (value is num) parsedRates[entry.key] = value.toDouble();
            }
            return parsedRates;
          }
        }
      }
    } catch (_) {}
    return const {};
  }

  Future<void> loadStats() async {
    final generation = ++_loadGeneration;
    final userId = _currentUserId();
    var resolvedTripMapRegions = _latestState.tripMapRegions;
    _publish(
      MyPageStats(
        isLoading: true,
        tripMapRegions: _latestState.tripMapRegions,
        baseCurrency: _latestState.baseCurrency,
      ),
    );

    if (userId == null) {
      _commitError(
        generation: generation,
        userId: userId,
        message: '로그인 세션이 만료되었습니다.',
      );
      return;
    }

    try {
      final tripsResult = await _repository.listTrips();
      if (!_isCurrent(generation, userId)) return;
      final (trips, tripsError) = tripsResult.when(
        success: (value) => (value, null),
        failure: (exception) => (<Trip>[], exception),
      );
      if (tripsError != null) {
        _commitError(
          generation: generation,
          userId: userId,
          message: _messageFor(tripsError),
        );
        return;
      }

      final profileResult = await _repository.getProfile(userId);
      if (!_isCurrent(generation, userId)) return;
      final (userBase, profileError) = profileResult.when(
        success: (value) => (value.baseCurrency.trim().toUpperCase(), null),
        failure: (exception) => ('', exception),
      );
      if (profileError != null) {
        _commitError(
          generation: generation,
          userId: userId,
          message: _messageFor(profileError),
        );
        return;
      }
      if (userBase.isEmpty) {
        _commitError(
          generation: generation,
          userId: userId,
          message: '프로필의 기준 통화를 확인해 주세요.',
        );
        return;
      }

      final workspaceResults = await Future.wait(
        trips.map(
          (trip) => _repository.getTripWorkspace(trip.id, includePhotos: false),
        ),
      );
      if (!_isCurrent(generation, userId)) return;

      final workspaces = <TripWorkspace>[];
      for (final result in workspaceResults) {
        final (workspace, workspaceError) = result.when(
          success: (value) => (value, null),
          failure: (exception) => (null, exception),
        );
        if (workspaceError != null) {
          _commitError(
            generation: generation,
            userId: userId,
            message: _messageFor(workspaceError),
            baseCurrency: userBase,
          );
          return;
        }
        if (workspace != null) workspaces.add(workspace);
      }

      final requiredCurrencies = requiredPersonalBurdenCurrencies(
        workspaces: workspaces,
        userId: userId,
        userBaseCurrency: userBase,
      );
      resolvedTripMapRegions = resolveMyPageTripMapRegions(workspaces);
      final liveRates =
          requiredCurrencies.isEmpty
              ? const <String, double>{}
              : await _fetchRates(userBase);
      if (!_isCurrent(generation, userId)) return;
      final rateResolution = resolveMyPageFxRates(
        userBaseCurrency: userBase,
        requiredCurrencies: requiredCurrencies,
        liveRates: liveRates,
      );

      final spending = calculateMyPageStats(
        workspaces: workspaces,
        userId: userId,
        userBaseCurrency: userBase,
        rates: rateResolution.rates,
      );
      final companions = _buildCompanions(workspaces, userId);

      if (_isCurrent(generation, userId)) {
        _publish(
          MyPageStats(
            totalTrips: trips.length,
            totalSpending: spending.totalSpending,
            categorySpending: spending.categorySpending,
            companions: companions,
            isLoading: false,
            fallbackCurrencies: rateResolution.fallbackCurrencies,
            tripMapRegions: resolvedTripMapRegions,
            baseCurrency: userBase,
          ),
        );
      }
    } catch (e) {
      _commitError(
        generation: generation,
        userId: userId,
        message:
            e is MyPageStatsCalculationException
                ? e.message
                : '통계 정보를 계산하는 중 오류가 발생했습니다.',
        tripMapRegions: resolvedTripMapRegions,
      );
    }
  }

  bool _isCurrent(int generation, String? userId) =>
      generation == _loadGeneration && _currentUserId() == userId;

  void _commitError({
    required int generation,
    required String? userId,
    required String message,
    String baseCurrency = 'KRW',
    List<TripMapRegion>? tripMapRegions,
  }) {
    if (!_isCurrent(generation, userId)) return;
    _publish(
      MyPageStats(
        isLoading: false,
        errorMessage: message,
        tripMapRegions: tripMapRegions ?? _latestState.tripMapRegions,
        baseCurrency: baseCurrency,
      ),
    );
  }

  void _publish(MyPageStats nextState) {
    _latestState = nextState;
    state = nextState;
  }
}

String _messageFor(Exception exception) =>
    exception.toString().replaceFirst('Exception: ', '');

List<CompanionInfo> _buildCompanions(
  List<TripWorkspace> workspaces,
  String userId,
) {
  final companionCounts = <String, _CompanionData>{};
  for (final workspace in workspaces) {
    for (final member in workspace.members) {
      if (member.id == userId) continue;
      final companion = companionCounts.putIfAbsent(
        member.name,
        () => _CompanionData(count: 0, trips: [], avatarUrl: member.avatarUrl),
      );
      companion.count++;
      if (!companion.trips.contains(workspace.trip.title)) {
        companion.trips.add(workspace.trip.title);
      }
      if (member.avatarUrl != null && companion.avatarUrl == null) {
        companion.avatarUrl = member.avatarUrl;
      }
    }
  }

  final companions =
      companionCounts.entries
          .map(
            (entry) => CompanionInfo(
              name: entry.key,
              count: entry.value.count,
              trips: entry.value.trips,
              avatarUrl: entry.value.avatarUrl,
            ),
          )
          .toList();
  companions.sort((a, b) => b.count.compareTo(a.count));
  return companions;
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
