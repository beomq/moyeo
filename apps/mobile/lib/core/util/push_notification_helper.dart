import 'dart:async';

import 'package:flutter/foundation.dart';

import 'push_installation.dart';

enum PushStatus {
  idle,
  notAsked,
  refused,
  active,
  unavailable,
  releaseUnconfirmed,
}

class PushNotificationHelper {
  PushNotificationHelper(this._store, this._device);

  final PushSubscriptions _store;
  final PushDevice? _device;
  final status = ValueNotifier(PushStatus.idle);
  static const _limit = Duration(seconds: 5);
  final _installed = <String, Set<String>>{};
  final _retired = <String>{};
  final _inFlight = <String>{};
  StreamSubscription<String>? _refresh;
  Future<void> _tail = Future.value();
  String? _viewer;
  String? _leaving;
  int _epoch = 0;
  bool _disposed = false;
  bool _mustDiscard = false;

  Future<void> _enqueue(Future<void> Function() action) {
    return _tail = _tail.then((_) async {
      if (_disposed) return;
      try {
        await action();
      } catch (_) {
        _warn();
      }
    });
  }

  void _warn() => _tell(PushStatus.unavailable);

  void _tell(PushStatus next) {
    if (!_disposed && status.value != PushStatus.releaseUnconfirmed) {
      status.value = next;
    }
  }

  /// Asks the person, then registers. Outside the queue: the question stays
  /// open as long as he likes, and signing out must not wait for it.
  Future<void> ask() async {
    try {
      await _device?.ask();
    } catch (_) {
      _warn();
      return;
    }
    await registerOnLogin();
  }

  Future<void> openSettings() async {
    try {
      await _device?.openSettings();
    } catch (_) {
      _warn();
    }
  }

  Future<void> viewerChanged(String? user) {
    if (_disposed || (_leaving != null && _leaving == user)) return _tail;
    if (_viewer != user) {
      final old = _viewer;
      _viewer = user;
      _epoch++;
      if (old != null && _leaving != old) {
        // Auth already changed: the previous owner's RLS is no longer ours.
        _retired.addAll(_installed[old] ?? const <String>{});
        _mustDiscard = true;
        status.value = PushStatus.releaseUnconfirmed;
      }
    }
    if (user == null) {
      if (_mustDiscard) return _enqueue(_discard);
      return _tail;
    }
    return registerOnLogin();
  }

  Future<void> registerOnLogin() async {
    final user = _viewer;
    final epoch = _epoch;
    final sdk = _device;
    if (_disposed || user == null || _leaving == user) return _tail;
    bool valid() => !_disposed && epoch == _epoch && _store.current == user;
    var prepared = false;
    await _enqueue(() async {
      if (!valid()) return;
      if (sdk == null) {
        _warn();
        return;
      }
      // A refresh event is only a hint. Re-read the current installation
      // instead of trusting a queued token from another login.
      _refresh ??= sdk.changes.listen(
        (_) => unawaited(registerOnLogin()),
        onError: (Object _) => _warn(),
        onDone: () => _refresh = null,
      );
      if (_mustDiscard) await _discard();
      prepared = true;
    });
    if (!prepared || sdk == null || !valid()) return;
    // The system can take its time, above all right after the phone started.
    // Outside the queue: signing out must not wait for this answer.
    final PushPermission permission;
    try {
      permission = await sdk.permission();
    } catch (_) {
      if (valid()) _warn();
      return;
    }
    if (!valid()) return;
    switch (permission) {
      case PushPermission.canAsk:
        _tell(PushStatus.notAsked);
        return;
      case PushPermission.refused:
        _tell(PushStatus.refused);
        return;
      case PushPermission.granted:
    }
    await _enqueue(() async {
      if (!valid()) return;
      if (!await sdk.ready().timeout(_limit)) {
        _warn();
        return;
      }
      for (var attempt = 0; attempt < 2 && valid(); attempt++) {
        final token = await sdk.token().timeout(_limit);
        if (!valid()) return;
        if (token == null || token.trim().isEmpty) {
          _warn();
          return;
        }
        final known = _installed.putIfAbsent(user, () => {});
        if (!_retired.contains(token)) {
          // Track before dispatch: the response can be lost after commit.
          known.add(token);
          if (await _claim(user, token)) {
            if (!valid()) return;
            for (final prior in known.difference({token})) {
              await _release(user, prior);
              if (!valid()) return;
            }
            if (known.length == 1 && _installed.values.every(
              (tokens) => identical(tokens, known) || tokens.isEmpty,
            )) {
              status.value = PushStatus.active;
            }
            return;
          }
          known.remove(token);
          _retired.add(token);
        }
        if (!valid()) return;
        if (attempt == 0) await _discard();
      }
      if (valid()) _warn();
    });
  }

  Future<bool> _claim(String user, String token) async {
    _inFlight.add(token);
    try {
      // Only completion of the original request ends the race with DELETE.
      final claim = Future.sync(() => _store.claim(user, token))
          .whenComplete(() => _inFlight.remove(token));
      return await claim.timeout(_limit);
    } catch (_) {
      // A lost response is not proof that the endpoint was never installed.
      _retired.add(token);
      _mustDiscard = true;
      if (!_disposed) status.value = PushStatus.releaseUnconfirmed;
      rethrow;
    }
  }

  Future<void> _release(String user, String token) async {
    final racedClaim = _inFlight.contains(token);
    try {
      await _store.release(user, token).timeout(_limit);
      // Keep the owner's target for a later, authenticated retry even if
      // the claim settled during this delete. Commit order is unknown.
      if (!racedClaim) _installed[user]?.remove(token);
    } catch (_) {
      if (!_disposed) status.value = PushStatus.releaseUnconfirmed;
    }
  }

  Future<void> _discard() async {
    final sdk = _device;
    _mustDiscard = true;
    if (sdk == null) throw StateError('기기 알림을 사용할 수 없어요.');
    await sdk.discard().timeout(_limit);
    _mustDiscard = false;
  }

  Future<void> beforeSignOut(String user) {
    _epoch++;
    _leaving = user;
    _viewer = null;
    return _enqueue(() async {
      final targets = _installed.putIfAbsent(user, () => {});
      if (status.value != PushStatus.releaseUnconfirmed) {
        status.value = PushStatus.idle;
      }
      try {
        final live = await _device?.token().timeout(_limit);
        if (live != null && live.isNotEmpty) targets.add(live);
        if (targets.isEmpty) status.value = PushStatus.releaseUnconfirmed;
      } catch (_) {
        status.value = PushStatus.releaseUnconfirmed;
      }
      _retired.addAll(targets);
      await Future.wait(targets.toList().map((token) => _release(user, token)));
      try {
        await _discard();
      } catch (_) {
        status.value = PushStatus.releaseUnconfirmed;
      }
    });
  }

  void signOutFinished() {
    _leaving = null;
    unawaited(viewerChanged(_store.current));
  }

  Future<void> dispose() async {
    _disposed = true;
    _epoch++;
    await _refresh?.cancel();
    await _tail;
    status.dispose();
  }
}
