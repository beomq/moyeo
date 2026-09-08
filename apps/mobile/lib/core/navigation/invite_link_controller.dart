import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';

import 'package:moyeo/core/util/native_invite_link.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';

abstract interface class InviteUriSource {
  Future<Uri?> getInitialLink();

  Stream<Uri> get links;
}

final class AppLinksInviteUriSource implements InviteUriSource {
  AppLinksInviteUriSource(this._appLinks);

  final AppLinks _appLinks;

  @override
  Future<Uri?> getInitialLink() => _appLinks.getInitialLink();

  @override
  Stream<Uri> get links => _appLinks.uriLinkStream;
}

/// Validates native link events before translating them into app-local routes.
final class InviteLinkController {
  InviteLinkController({
    required InviteUriSource source,
    required PendingInviteStore pendingInviteStore,
    InviteLinkParser parser = inviteLinkParser,
  }) : _source = source,
       _pendingInviteStore = pendingInviteStore,
       _parser = parser;

  final InviteUriSource _source;
  final PendingInviteStore _pendingInviteStore;
  final InviteLinkParser _parser;
  StreamSubscription<Uri>? _subscription;
  Future<void> _operations = Future<void>.value();
  var _latestIntent = 0;

  Future<void> start(ValueChanged<String> openLocation) async {
    if (_subscription != null) return;

    final generationBeforeInitialRead = _latestIntent;
    // Subscribe before reading the replayable initial-link API. A valid stream
    // event wins over a delayed initial read, including an identical event.
    _subscription = _source.links.listen((uri) {
      final invite = _parser.parse(uri);
      if (invite != null) {
        unawaited(_enqueue(invite, openLocation));
      }
    }, onError: (_) => debugPrint('Invite link stream failed'));

    try {
      final initial = await _source.getInitialLink();
      if (_latestIntent != generationBeforeInitialRead || initial == null) {
        return;
      }
      final invite = _parser.parse(initial);
      if (invite != null) await _enqueue(invite, openLocation);
    } catch (_) {
      debugPrint('Initial invite link read failed');
    }
  }

  @visibleForTesting
  Future<bool> handle(Uri uri, ValueChanged<String> openLocation) {
    final invite = _parser.parse(uri);
    return invite == null
        ? Future<bool>.value(false)
        : _enqueue(invite, openLocation);
  }

  Future<bool> _enqueue(
    NativeInviteLink invite,
    ValueChanged<String> openLocation,
  ) {
    final intent = ++_latestIntent;
    final completed = Completer<bool>();
    _operations = _operations
        .then((_) async {
          final result = await _pendingInviteStore.remember(invite.token);
          result.when(
            success: (_) {},
            failure: (_) => debugPrint('Pending invite persistence failed'),
          );
          if (intent == _latestIntent) {
            openLocation('/invite/${invite.token}');
          }
          completed.complete(true);
        })
        .catchError((Object _) {
          debugPrint('Invite link handling failed');
          if (!completed.isCompleted) completed.complete(false);
        });
    return completed.future;
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}
