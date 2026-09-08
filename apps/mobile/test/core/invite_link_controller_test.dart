import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/navigation/invite_link_controller.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';

void main() {
  const tokenA = 'abcdefghijklmnopqrstuv';
  const tokenB = 'ABCDEFGHIJKLMNOPQRSTUV';

  test(
    'recovers a cold invite already consumed by an earlier subscriber',
    () async {
      final source = _FakeInviteUriSource();
      final store = _RecordingPendingInviteStore();
      final controller = InviteLinkController(
        source: source,
        pendingInviteStore: store,
      );
      addTearDown(() async {
        await controller.dispose();
        await source.close();
      });
      source.emit(_httpsInvite(tokenA));
      source.completeInitial(_httpsInvite(tokenA));
      final routed = Completer<String>();

      await controller.start(routed.complete);

      expect(
        await routed.future.timeout(const Duration(seconds: 1)),
        '/invite/$tokenA',
      );
      expect(store.events, ['remember:$tokenA']);
    },
  );

  test('handles a warm invite from the stream', () async {
    final source = _FakeInviteUriSource()..completeInitial(null);
    final store = _RecordingPendingInviteStore();
    final controller = InviteLinkController(
      source: source,
      pendingInviteStore: store,
    );
    addTearDown(() async {
      await controller.dispose();
      await source.close();
    });
    final routed = Completer<String>();
    await controller.start(routed.complete);

    source.emit(_httpsInvite(tokenA));

    expect(
      await routed.future.timeout(const Duration(seconds: 1)),
      '/invite/$tokenA',
    );
    expect(store.events, ['remember:$tokenA']);
  });

  test('deduplicates the same invite from stream and initial lookup', () async {
    final source = _FakeInviteUriSource();
    final store = _RecordingPendingInviteStore();
    final controller = InviteLinkController(
      source: source,
      pendingInviteStore: store,
    );
    addTearDown(() async {
      await controller.dispose();
      await source.close();
    });
    final routes = <String>[];
    final routed = Completer<void>();
    final started = controller.start((location) {
      routes.add(location);
      if (!routed.isCompleted) routed.complete();
    });

    source.emit(_httpsInvite(tokenA));
    await routed.future.timeout(const Duration(seconds: 1));
    source.completeInitial(_httpsInvite(tokenA));
    await started;

    expect(routes, ['/invite/$tokenA']);
    expect(store.events, ['remember:$tokenA']);
  });

  test('warm B supersedes delayed initial A', () async {
    final source = _FakeInviteUriSource();
    final store = _RecordingPendingInviteStore();
    final controller = InviteLinkController(
      source: source,
      pendingInviteStore: store,
    );
    addTearDown(() async {
      await controller.dispose();
      await source.close();
    });
    final routes = <String>[];
    final routed = Completer<void>();
    final started = controller.start((location) {
      routes.add(location);
      routed.complete();
    });

    source.emit(_httpsInvite(tokenB));
    await routed.future.timeout(const Duration(seconds: 1));
    source.completeInitial(_httpsInvite(tokenA));
    await started;

    expect(routes, ['/invite/$tokenB']);
    expect(store.token, tokenB);
    expect(store.events, ['remember:$tokenB']);
  });

  test(
    'overlapping warm intents serialize persistence and route only latest B',
    () async {
      final source = _FakeInviteUriSource()..completeInitial(null);
      final store = _RecordingPendingInviteStore(blockedToken: tokenA);
      final controller = InviteLinkController(
        source: source,
        pendingInviteStore: store,
      );
      addTearDown(() async {
        await controller.dispose();
        await source.close();
      });
      final routes = <String>[];
      final routedB = Completer<void>();
      await controller.start((location) {
        routes.add(location);
        if (location == '/invite/$tokenB') routedB.complete();
      });

      source.emit(_httpsInvite(tokenA));
      await store.blockedRememberStarted.timeout(const Duration(seconds: 1));
      source.emit(_httpsInvite(tokenB));
      store.releaseBlockedRemember();
      await routedB.future.timeout(const Duration(seconds: 1));

      expect(store.events, ['remember:$tokenA', 'remember:$tokenB']);
      expect(store.token, tokenB);
      expect(routes, ['/invite/$tokenB']);
    },
  );

  test('ignores untrusted hosts and the OAuth callback', () async {
    final source = _FakeInviteUriSource()..completeInitial(null);
    final store = _RecordingPendingInviteStore();
    final controller = InviteLinkController(
      source: source,
      pendingInviteStore: store,
    );
    addTearDown(() async {
      await controller.dispose();
      await source.close();
    });
    final routes = <String>[];
    await controller.start(routes.add);

    expect(
      await controller.handle(
        Uri.parse('https://evil.example/invite/?token=$tokenA'),
        routes.add,
      ),
      isFalse,
    );
    expect(
      await controller.handle(
        Uri.parse('com.beomseok.moyeo://login-callback#access_token=fixture'),
        routes.add,
      ),
      isFalse,
    );
    expect(store.events, isEmpty);
    expect(routes, isEmpty);
  });
}

Uri _httpsInvite(String token) =>
    Uri.parse('https://moyeo-invite.pages.dev/invite/?token=$token');

class _FakeInviteUriSource implements InviteUriSource {
  final _initial = Completer<Uri?>();
  final _links = StreamController<Uri>.broadcast(sync: true);

  void completeInitial(Uri? uri) => _initial.complete(uri);

  void emit(Uri uri) => _links.add(uri);

  Future<void> close() => _links.close();

  @override
  Future<Uri?> getInitialLink() => _initial.future;

  @override
  Stream<Uri> get links => _links.stream;
}

class _RecordingPendingInviteStore implements PendingInviteStore {
  _RecordingPendingInviteStore({this.blockedToken});

  final String? blockedToken;
  final events = <String>[];
  final _blockedStarted = Completer<void>();
  final _blockedRelease = Completer<void>();
  String? _token;

  Future<void> get blockedRememberStarted => _blockedStarted.future;

  void releaseBlockedRemember() => _blockedRelease.complete();

  @override
  String? get token => _token;

  @override
  Future<Result<bool, Exception>> clear() async {
    events.add('clear');
    _token = null;
    return const Result.success(true);
  }

  @override
  Future<Result<bool, Exception>> clearIfMatches(String token) async {
    if (_token != token) return const Result.success(false);
    events.add('clear:$token');
    _token = null;
    return const Result.success(true);
  }

  @override
  Future<Result<bool, Exception>> remember(String token) async {
    events.add('remember:$token');
    if (token == blockedToken) {
      _blockedStarted.complete();
      await _blockedRelease.future;
    }
    _token = token;
    return const Result.success(true);
  }
}
