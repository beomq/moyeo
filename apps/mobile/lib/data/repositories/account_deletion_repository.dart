import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum AccountErasureOutcome { completed, pending, failed }

abstract interface class AccountDeletionRepositoryContract {
  String? get currentUserId;
  bool get isRecentlyAuthenticated;
  bool get canReauthenticate;

  Future<Result<bool, Exception>> ownsTrips();
  Future<Result<void, Exception>> reauthenticate();
  Future<Result<AccountErasureOutcome, Exception>> eraseAccount();
  Future<void> unregisterPushToken();
  Future<void> clearViewerCaches(String userId);
  Future<void> signOutLocally();
}

abstract interface class AccountDeletionClient {
  String? get currentUserId;
  bool get isRecentlyAuthenticated;
  bool get canReauthenticate;

  Future<List<String>> findOwnedTripIds(String subjectId);
  Future<void> reauthenticate();
  Future<Object?> invokeLifecycle(
    String name,
    Map<String, Object?> requestBody,
  );
  Future<void> unregisterPushToken();
  Future<void> clearViewerCaches(String userId);
  Future<void> signOutLocally();
}

class AccountDeletionRepository implements AccountDeletionRepositoryContract {
  AccountDeletionRepository({AccountDeletionClient? client}) : _client = client;

  AccountDeletionClient? _client;

  AccountDeletionClient get _resolvedClient =>
      _client ??= SupabaseAccountDeletionClient();

  @override
  String? get currentUserId => _resolvedClient.currentUserId;

  @override
  bool get isRecentlyAuthenticated => _resolvedClient.isRecentlyAuthenticated;

  @override
  bool get canReauthenticate => _resolvedClient.canReauthenticate;

  @override
  Future<Result<bool, Exception>> ownsTrips() async {
    final userId = currentUserId;
    if (userId == null) {
      return Result.failure(Exception('로그인 세션이 만료되었습니다.'));
    }
    try {
      final tripIds = await _resolvedClient.findOwnedTripIds(userId);
      if (currentUserId != userId) {
        return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
      }
      return Result.success(tripIds.isNotEmpty);
    } catch (_) {
      return Result.failure(Exception('여행장 여부를 확인하지 못했습니다.'));
    }
  }

  @override
  Future<Result<void, Exception>> reauthenticate() async {
    final userId = currentUserId;
    if (userId == null) {
      return Result.failure(Exception('로그인 세션이 만료되었습니다.'));
    }
    try {
      await _resolvedClient.reauthenticate();
      if (currentUserId != userId) {
        return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
      }
      return const Result.success(null);
    } catch (_) {
      return Result.failure(Exception('본인 확인을 완료하지 못했습니다.'));
    }
  }

  @override
  Future<Result<AccountErasureOutcome, Exception>> eraseAccount() async {
    final userId = currentUserId;
    if (userId == null) {
      return Result.failure(Exception('로그인 세션이 만료되었습니다.'));
    }
    try {
      final response = await _resolvedClient.invokeLifecycle(
        'delete-trip-private',
        const {'action': 'erase_account'},
      );
      if (currentUserId != userId) {
        return Result.failure(Exception('로그인 사용자가 변경되었습니다.'));
      }
      if (response is Map<Object?, Object?> && response.length == 1) {
        return switch (response['status']) {
          'completed' => const Result.success(AccountErasureOutcome.completed),
          'pending' => const Result.success(AccountErasureOutcome.pending),
          _ => const Result.success(AccountErasureOutcome.failed),
        };
      }
      return const Result.success(AccountErasureOutcome.failed);
    } catch (_) {
      return Result.failure(Exception('계정 삭제를 완료하지 못했습니다.'));
    }
  }

  @override
  Future<void> unregisterPushToken() => _resolvedClient.unregisterPushToken();

  @override
  Future<void> clearViewerCaches(String userId) =>
      _resolvedClient.clearViewerCaches(userId);

  @override
  Future<void> signOutLocally() => _resolvedClient.signOutLocally();
}

class SupabaseAccountDeletionClient implements AccountDeletionClient {
  SupabaseAccountDeletionClient({
    SupabaseClient? client,
    FirebaseMessaging? messaging,
    WorkspaceCacheCleaner? cacheCleaner,
    DateTime Function()? now,
  }) : _client = client ?? Supabase.instance.client,
       _messaging = messaging,
       _cacheCleaner = cacheCleaner ?? const LocalWorkspaceCacheCleaner(),
       _now = now ?? DateTime.now;

  static const recentAuthenticationWindow = Duration(minutes: 10);

  final SupabaseClient _client;
  final FirebaseMessaging? _messaging;
  final WorkspaceCacheCleaner _cacheCleaner;
  final DateTime Function() _now;

  @override
  String? get currentUserId => _client.auth.currentUser?.id;

  @override
  bool get isRecentlyAuthenticated {
    final value = _client.auth.currentUser?.lastSignInAt;
    final signedInAt = value == null ? null : DateTime.tryParse(value)?.toUtc();
    return signedInAt != null &&
        _now().toUtc().difference(signedInAt) <= recentAuthenticationWindow;
  }

  // Supabase's reauthenticate() only sends a nonce; this app has no email/phone
  // nonce-verification login surface. Do not claim that social OAuth was
  // reauthenticated until a provider supplies a complete in-app round trip.
  @override
  bool get canReauthenticate => false;

  @override
  Future<List<String>> findOwnedTripIds(String subjectId) async {
    final rows = await _client
        .from('trip_members')
        .select('trip_id')
        .eq('user_id', subjectId)
        .eq('status', 'accepted')
        .eq('role', 'owner')
        .limit(1);
    return (rows as List<dynamic>)
        .map((row) => (row as Map<String, dynamic>)['trip_id'] as String)
        .toList(growable: false);
  }

  @override
  Future<void> reauthenticate() => _client.auth.reauthenticate();

  @override
  Future<Object?> invokeLifecycle(
    String name,
    Map<String, Object?> requestBody,
  ) async => (await _client.functions.invoke(name, body: requestBody)).data;

  @override
  Future<void> unregisterPushToken() =>
      (_messaging ?? FirebaseMessaging.instance).deleteToken();

  @override
  Future<void> clearViewerCaches(String userId) async {
    await Future.wait([
      _cacheCleaner.clearViewerCaches(userId),
      _cacheCleaner.clearLegacyCaches(),
    ]);
  }

  @override
  Future<void> signOutLocally() =>
      _client.auth.signOut(scope: SignOutScope.local);
}
