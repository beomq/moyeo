import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final settlementClientProvider = Provider<SupabaseClient>(
  (ref) => sl<SupabaseClient>(),
);

/// No AsyncValue previous-data retention across generations or failed reads.
/// The catalog and unfiltered records are scoped to this instance, not disk.
final settlementProvider = NotifierProvider.autoDispose
    .family<SettlementController, AsyncValue<SettlementRead>, String>(
      SettlementController.new,
    );

class SettlementController
    extends AutoDisposeFamilyNotifier<AsyncValue<SettlementRead>, String> {
  SettlementRepository? _reader;
  int _sequence = 0;

  @override
  AsyncValue<SettlementRead> build(String tripId) {
    final viewer = ref.watch(currentWorkspaceViewerProvider);
    ref.watch(tripCurrencyRevisionProvider(tripId));
    _reader = null;
    if (viewer == null) return const AsyncLoading();
    var active = true;
    final reader = SettlementRepository(
      client: ref.watch(settlementClientProvider),
      viewerId: viewer.userId,
      tripId: tripId,
      isCurrent: () => active && ref.read(currentWorkspaceViewerProvider) == viewer,
    );
    _reader = reader;
    final sequence = ++_sequence;
    ref.onDispose(() {
      active = false;
      reader.invalidate();
      _sequence++;
    });
    Future.microtask(() {
      if (active && sequence == _sequence) unawaited(_load());
    });
    return const AsyncLoading();
  }

  Future<AsyncValue<SettlementRead>> nextPage() => _load(next: true);
  Future<AsyncValue<SettlementRead>> loadAll() => _load(all: true);
  Future<AsyncValue<SettlementRead>> detail(String id) => _load(detailId: id);
  Future<AsyncValue<SettlementRead>> retry() {
    _reader?.invalidate();
    return _load();
  }

  Future<AsyncValue<SettlementRead>> _load({
    bool all = false,
    bool next = false,
    String? detailId,
  }) async {
    final reader = _reader;
    if (reader == null || !reader.isCurrent()) return const AsyncLoading();
    final lease = ref.keepAlive();
    final sequence = ++_sequence;
    state = const AsyncLoading();
    final result = await AsyncValue.guard(
      () => reader.read(all: all, next: next, detailId: detailId),
    );
    lease.close();
    if (sequence != _sequence || !reader.isCurrent()) return const AsyncLoading();
    state = result;
    return result;
  }
}
