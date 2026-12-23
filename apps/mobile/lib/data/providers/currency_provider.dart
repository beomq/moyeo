import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';

/// UI handoff: the repository is resolved from the app's existing service
/// locator and can be overridden directly in provider tests.
final currencyRepositoryProvider = Provider<CurrencyRepository>((ref) {
  return sl<CurrencyRepository>();
});

final currencyCatalogProvider =
    FutureProvider<Result<List<CurrencyCatalogEntry>, Exception>>((ref) {
      return ref.watch(currencyRepositoryProvider).listCurrencies();
    });

class _ViewerTripCurrencyKey {
  const _ViewerTripCurrencyKey({
    required this.userId,
    required this.generation,
    required this.tripId,
    required this.revision,
  });

  final String userId;
  final int generation;
  final String tripId;
  final Object revision;

  @override
  bool operator ==(Object other) =>
      other is _ViewerTripCurrencyKey &&
      other.userId == userId &&
      other.generation == generation &&
      other.tripId == tripId &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(userId, generation, tripId, revision);
}

final tripCurrencyRevisionProvider = Provider.family<Object, String>(
  (ref, tripId) => Object(),
);

_ViewerTripCurrencyKey? _currentKey(Ref ref, String tripId) {
  final viewer = ref.watch(currentWorkspaceViewerProvider);
  if (viewer == null) return null;
  return _ViewerTripCurrencyKey(
    userId: viewer.userId,
    generation: viewer.generation,
    tripId: tripId,
    // Each explicit refresh of the public provider is a new read, including
    // when the old auto-dispose family still has a listener this frame.
    revision: (ref.watch(tripCurrencyRevisionProvider(tripId)), Object()),
  );
}

Result<T, Exception> _signedOut<T>() =>
    Result.failure(Exception('로그인 세션이 만료되었습니다.'));

final _viewerTripCurrencyLedgersProvider = FutureProvider.autoDispose.family<
  Result<List<ExpenseCurrencyLedger>, Exception>,
  _ViewerTripCurrencyKey
>((ref, key) async {
  final result = await ref
      .watch(currencyRepositoryProvider)
      .listLedgers(key.tripId);
  final viewer = ref.read(currentWorkspaceViewerProvider);
  if (viewer?.userId != key.userId || viewer?.generation != key.generation) {
    return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
  }
  return result;
});

final _viewerTripCurrencyDraftsProvider = FutureProvider.autoDispose.family<
  Result<List<ExpenseCurrencyDraft>, Exception>,
  _ViewerTripCurrencyKey
>((ref, key) async {
  final result = await ref
      .watch(currencyRepositoryProvider)
      .listDrafts(key.tripId);
  final viewer = ref.read(currentWorkspaceViewerProvider);
  if (viewer?.userId != key.userId || viewer?.generation != key.generation) {
    return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
  }
  return result;
});

final _viewerTripCurrencySummaryProvider = FutureProvider.autoDispose.family<
  Result<TripCurrencySummary, Exception>,
  _ViewerTripCurrencyKey
>((ref, key) async {
  final result = await ref
      .watch(currencyRepositoryProvider)
      .getSummary(key.tripId);
  final viewer = ref.read(currentWorkspaceViewerProvider);
  if (viewer?.userId != key.userId || viewer?.generation != key.generation) {
    return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
  }
  return result;
});

final tripCurrencyLedgersProvider = FutureProvider.autoDispose
    .family<Result<List<ExpenseCurrencyLedger>, Exception>, String>((
      ref,
      tripId,
    ) {
      final key = _currentKey(ref, tripId);
      return key == null
          ? Future.value(_signedOut<List<ExpenseCurrencyLedger>>())
          : ref.watch(_viewerTripCurrencyLedgersProvider(key).future);
    });

final tripCurrencyDraftsProvider = FutureProvider.autoDispose
    .family<Result<List<ExpenseCurrencyDraft>, Exception>, String>((
      ref,
      tripId,
    ) {
      final key = _currentKey(ref, tripId);
      return key == null
          ? Future.value(_signedOut<List<ExpenseCurrencyDraft>>())
          : ref.watch(_viewerTripCurrencyDraftsProvider(key).future);
    });

final tripCurrencySummaryProvider = FutureProvider.autoDispose
    .family<Result<TripCurrencySummary, Exception>, String>((ref, tripId) {
      final key = _currentKey(ref, tripId);
      return key == null
          ? Future.value(_signedOut<TripCurrencySummary>())
          : ref.watch(_viewerTripCurrencySummaryProvider(key).future);
    });

/// Safely unwraps both Riverpod's async layer and the repository Result layer.
/// Loading and either failure layer intentionally expose no prior data.
T? currencyDataOrNull<T>(AsyncValue<Result<T, Exception>> async) =>
    switch (async) {
      AsyncData(:final value, isLoading: false) => value.when(
        success: (data) => data,
        failure: (_) => null,
      ),
      _ => null,
    };

bool currencyLoadFailed<T>(AsyncValue<Result<T, Exception>> async) =>
    switch (async) {
      AsyncError() => true,
      AsyncData(:final value) => value.when(
        success: (_) => false,
        failure: (_) => true,
      ),
      _ => false,
    };
