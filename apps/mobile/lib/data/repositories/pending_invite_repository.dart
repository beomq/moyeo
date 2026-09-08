import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:moyeo/core/util/native_invite_link.dart';
import 'package:moyeo/core/util/result.dart';

abstract interface class PendingInviteStore {
  String? get token;

  Future<Result<bool, Exception>> remember(String token);

  Future<Result<bool, Exception>> clear();

  Future<Result<bool, Exception>> clearIfMatches(String token);
}

/// Stores only the opaque invite token, never credentials or navigation state.
final class SharedPreferencesPendingInviteStore implements PendingInviteStore {
  SharedPreferencesPendingInviteStore(this._preferences)
    : _token = _readValidToken(_preferences);

  static const preferenceKey = 'pending_invite_token';

  final SharedPreferences _preferences;
  String? _token;
  Future<void> _writes = Future<void>.value();

  @override
  String? get token => _token;

  @override
  Future<Result<bool, Exception>> remember(String token) {
    final parsed = parseInviteInput(token);
    if (parsed == null || parsed.token != token) {
      return Future.value(Result.failure(Exception('초대 코드 형식이 올바르지 않습니다.')));
    }

    _token = token;
    return _enqueueWrite(
      () => _preferences.setString(preferenceKey, token),
      failureMessage: '초대 정보를 저장하지 못했습니다.',
    );
  }

  @override
  Future<Result<bool, Exception>> clear() {
    _token = null;
    return _enqueueWrite(
      () => _preferences.remove(preferenceKey),
      failureMessage: '초대 정보를 삭제하지 못했습니다.',
    );
  }

  @override
  Future<Result<bool, Exception>> clearIfMatches(String token) {
    if (_token != token) return Future.value(const Result.success(false));
    _token = null;
    return _enqueueWrite(
      () => _preferences.remove(preferenceKey),
      failureMessage: '초대 정보를 삭제하지 못했습니다.',
    );
  }

  Future<Result<bool, Exception>> _enqueueWrite(
    Future<bool> Function() write, {
    required String failureMessage,
  }) {
    final completed = Completer<Result<bool, Exception>>();
    _writes = _writes
        .then((_) async {
          try {
            final written = await write();
            completed.complete(
              written
                  ? const Result.success(true)
                  : Result.failure(Exception(failureMessage)),
            );
          } catch (_) {
            completed.complete(Result.failure(Exception(failureMessage)));
          }
        })
        .catchError((Object _) {
          if (!completed.isCompleted) {
            completed.complete(Result.failure(Exception(failureMessage)));
          }
        });
    return completed.future;
  }

  static String? _readValidToken(SharedPreferences preferences) {
    final stored = preferences.getString(preferenceKey);
    if (stored == null) return null;
    final parsed = parseInviteInput(stored);
    return parsed?.token == stored ? stored : null;
  }
}
