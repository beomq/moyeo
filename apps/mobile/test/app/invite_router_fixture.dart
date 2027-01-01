import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/app/app_router.dart';
import 'package:moyeo/app/text_scale_policy.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/auth/viewmodels/apple_login_viewmodel.dart';
import 'package:moyeo/presentation/auth/viewmodels/post_login_registrar.dart';
import 'package:moyeo/presentation/invites/screens/invite_acceptance_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const token = 'abcdefghijklmnopqrstuv';
const preview = 'preview_trip_invite';
const accept = 'accept_trip_invite';
const trip = '60000000-0000-4000-8000-000000000101';
const card = {
  'title': '도쿄와 요코하마 겨울 여행',
  'start_date': '2026-12-27',
  'end_date': '2026-12-31',
  'is_member': false,
};
const longCard = {
  'is_member': false,
  'title': '할머니 칠순을 기념해서 온 가족이 함께 떠나는 도쿄와 요코하마, 하코네 겨울 여행',
  'start_date': '2026-12-28',
  'end_date': '2027-01-09',
};

http.Response reply(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class InviteFixture {
  InviteFixture({bool stored = true, bool signedIn = true}) {
    if (stored) store.token = token;
    if (signedIn) auth.signIn();
  }

  final auth = _Auth();
  final store = _Store();
  final calls = <String>[];
  String? authorization;
  late final GoRouter router;
  String get path => router.routeInformationProvider.value.uri.path;
  Future<http.Response> Function(String rpc) respond =
      (rpc) async => reply(rpc == preview ? card : trip);

  Future<void> pump(WidgetTester tester, {bool dark = false}) async {
    final client = SupabaseClient(
      'https://invite-router.invalid',
      'fixture-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final rpc = request.url.pathSegments.last;
        if (request.url.path == '/functions/v1/send-push') {
          return http.Response('{}', 202, request: request);
        }
        calls.add(rpc);
        expect(jsonDecode(request.body), {'p_token': token});
        if (rpc == accept) {
          authorization = request.headers['Authorization'];
        }
        final response = await respond(rpc);
        return http.Response.bytes(
          response.bodyBytes,
          response.statusCode,
          headers: response.headers,
          request: request,
        );
      }),
    );
    router = buildAppRouter(
      auth,
      pendingInviteStore: store,
      tripsBuilder: (_) => const Scaffold(body: Text('trips-route')),
    );
    addTearDown(() async {
      router.dispose();
      await auth.close();
      unawaited(client.dispose());
    });
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          appleLoginAvailabilityProvider.overrideWithValue(_Apple()),
          postLoginRegistrarProvider.overrideWithValue(_Registrar()),
          pendingInviteStoreProvider.overrideWithValue(store),
          tripRepositoryProvider.overrideWithValue(
            TripRepository(
              client: client,
              currentUserIdReader: () => auth.currentUser?.id,
            ),
          ),
        ],
        child: RepaintBoundary(
          key: const Key('invite-surface'),
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: (dark ? darkTheme : lightTheme).copyWith(
              platform: TargetPlatform.iOS,
            ),
            builder: (context, child) => applyAppTextScale(context, child!),
            routerConfig: router,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

void setView(WidgetTester tester, Size size, double scale) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  final inset = switch (size.width) {
    466 || 951 => const FakeViewPadding(right: 84, bottom: 34),
    320 => FakeViewPadding.zero,
    _ => const FakeViewPadding(top: 47, bottom: 34),
  };
  tester.view.padding = inset;
  tester.view.viewPadding = inset;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

class _Apple implements AppleLoginAvailability {
  @override
  bool get isAvailable => true;
}

class _Registrar implements PostLoginRegistrar {
  @override
  Future<void> register() async {}
}

class _Store implements PendingInviteStore {
  Future<void>? beforeClear;
  @override
  String? token;

  @override
  Future<Result<bool, Exception>> clear() async {
    await beforeClear;
    token = null;
    return const Result.success(true);
  }

  @override
  Future<Result<bool, Exception>> clearIfMatches(String expectedToken) async {
    if (token != expectedToken) return const Result.success(false);
    return clear();
  }

  @override
  Future<Result<bool, Exception>> remember(String token) async {
    this.token = token;
    return const Result.success(true);
  }
}

class _Auth extends AuthRepository {
  _Auth()
    : super(
        client: SupabaseClient(
          'https://invite-router.invalid',
          'fixture-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );

  final _events = StreamController<AuthState>.broadcast(sync: true);
  Session? _session;

  @override
  Stream<AuthState> get authStateChanges => _events.stream;

  @override
  Session? get currentSession => _session;

  @override
  User? get currentUser => _session?.user;

  late Future<Session> Function() refresh;

  @override
  Future<Session> refreshSession() async {
    final next = await refresh();
    if (next.user.id == _session?.user.id) _session = next;
    return next;
  }

  void signIn([String id = 'invite-user']) {
    _session = Session(
      accessToken: 'fixture',
      tokenType: 'bearer',
      user: User(
        id: id,
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      ),
    );
    _events.add(AuthState(AuthChangeEvent.signedIn, _session));
  }

  Future<void> close() => _events.close();
}
