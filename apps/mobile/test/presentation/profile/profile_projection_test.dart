import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/util/currency_util.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/profile_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'profile_projection_fixture.dart';

typedef Json = Map<String, Object?>;
Json _page(List<Json> rows, {String? next}) =>
    {'viewer_id': me, 'rows': rows, 'next': next};
Json _profile(String name, {String currency = 'KRW'}) => {
  'id': me, 'email': 'demo@example.invalid', 'name': name,
  'base_currency': currency, 'created_at': '2026-01-01',
};

final _generation = StateProvider((ref) => 1);

class _Harness {
  final cursors = <String?>[];
  int profiles = 0;
  int fx = 0;
  Json profile = _profile('현재');
  Future<Json> Function(String? cursor) page = (_) async => _page([row(1)]);
  Future<Json> Function(http.Request)? profileRequest;
  late final ProviderContainer container;

  _Harness({double usdRate = 0.001}) {
    final client = SupabaseClient('http://test.invalid', 'test-key',
      accessToken: () async => 'test-token',
      httpClient: MockClient((request) async {
        final Json body;
        switch (request.url.path) {
          case '/rest/v1/profiles':
            profiles++;
            body = await profileRequest?.call(request) ?? profile;
          case '/rest/v1/rpc/my_travel_stats_page':
            final args = jsonDecode(request.body) as Json;
            expect(args['p_limit'], 50);
            final cursor = args['p_after_trip_id'] as String?;
            cursors.add(cursor);
            body = await page(cursor);
          default:
            fail('Unexpected request: ${request.url.path}');
        }
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
          request: request, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    addTearDown(client.dispose);
    container = ProviderContainer(overrides: [
      currentWorkspaceViewerProvider.overrideWith((ref) =>
        WorkspaceViewerIdentity(userId: me, generation: ref.watch(_generation))),
      tripRepositoryProvider.overrideWithValue(TripRepository(client: client)),
      profileStatsClientProvider.overrideWithValue(client),
      myPageStatsProvider.overrideWith(() => MyPageStatsNotifier(
        httpClient: MockClient((request) async {
          fx++;
          return http.Response('{"rates":{"USD":$usdRate}}', 200);
        }),
      )),
    ]);
    addTearDown(container.dispose);
  }

  Future<MyPageStats> load() async {
    await container.read(myPageStatsProvider.notifier).loadStats();
    return container.read(myPageStatsProvider);
  }

  String? get name => container.read(profileViewModelProvider)
      .whenOrNull(success: (profile) => profile.name);
}

void main() {
  test('한 여행의 같은 식비에 34센트와 예전 배분액 0.005달러가 섞여도 500원이다', () async {
    final h = _Harness(usdRate: 0.00069);
    h.page = (_) async => _page([
      {
        ...row(1),
        'base_currency': 'USD',
        'exponent': 2,
        'spending': [
          {'title': '식사', 'amount_minor': '34', 'legacy_amount': '0.005'},
        ],
      },
    ]);

    final stats = await h.load();

    expect(stats.errorMessage, isNull);
    expect(CurrencyUtil.formatAmount(stats.totalSpending, 'KRW'), '₩500');
    expect(stats.totalSpending, 500);
    expect(stats.categorySpending['식비'], 500);
  });

  test('same-names: two pages, 51 distinct trips, one FX call, exact categories', () async {
    final h = _Harness();
    h.page = (cursor) async => cursor == null
        ? _page(List.generate(50, (i) => row(i+1)), next: uuid(50))
        : _page([{
          ...row(51), 'base_currency': 'USD', 'exponent': 2, 'city': '뉴욕',
          'spending': [{'title': '호텔', 'amount_minor': '125', 'legacy_amount': null}],
        }]);
    final stats = await h.load();
    expect(h.cursors, [null, uuid(50)]);
    expect((h.profiles, h.fx), (1, 1));
    expect(stats.totalTrips, 51);
    expect(stats.categorySpending['식비'], 6250);
    expect(stats.categorySpending['숙박'], 1250);
    expect(stats.totalSpending, 7500);
    expect(stats.companions.map((p) => p.trips.length), [51, 51]);
    expect(stats.tripMapRegions.map((r) => r.visitCount), [50, 1]);
  });

  for (final bad in ['viewer', 'order', 'duplicate', 'amount', 'cursor', 'error', 'empty']) {
    test('wrong-viewer: $bad rejects partial spending and retry starts at zero', () async {
      final h = _Harness();
      h.page = (cursor) async {
        if (cursor == null) {
          return _page(List.generate(50, (i) => row(i+1)), next: uuid(50));
        }
        return switch (bad) {
          'viewer' => {..._page([row(51)]), 'viewer_id': uuid(2)},
          'order' => _page([row(52), row(51)]),
          'duplicate' => _page([row(50)]),
          'amount' => _page([{...row(51), 'spending': [
            {'title': '식사', 'amount_minor': '9223372036854775808', 'legacy_amount': null},
          ]}]),
          'cursor' => _page([row(51)], next: uuid(50)),
          'empty' => _page([]),
          _ => throw http.ClientException('second page failed'),
        };
      };
      final rejected = await h.load();
      expect(h.cursors, [null, uuid(50)]);
      expect(rejected.errorMessage, isNotNull);
      expect(rejected.totalSpending, 0);
      expect(rejected.tripMapRegions, isEmpty);
      expect(rejected.companions, isEmpty);
      h.page = (_) async => _page([row(1)]);
      expect((await h.load()).totalSpending, 125);
      expect(h.cursors, [null, uuid(50), null]);
    });
  }

  test('wrong-viewer: missing CHF rejects spending but preserves resolved regions', () async {
    final h = _Harness()..page = (_) async => _page([row(1), {
      ...row(2), 'base_currency': 'CHF', 'exponent': 2,
    }]);
    final stats = await h.load();
    expect(stats.errorMessage, contains('CHF 환율'));
    expect(stats.totalSpending, 0);
    expect(stats.tripMapRegions.single.visitCount, 2);
    expect(h.fx, 1);
  });

  test('wrong-viewer: same account new generation discards old profile and stops pagination', () async {
    final h = _Harness();
    final started = Completer<void>();
    final held = Completer<Json>();
    h.page = (_) {
      started.complete();
      return held.future;
    };
    final old = h.load();
    await started.future;
    expect(h.name, '현재');
    h.container.read(_generation.notifier).state++;
    expect(h.name, isNull);
    h.profile = _profile('재로그인');
    h.page = (_) async => _page([row(51)]);
    expect((await h.load()).totalTrips, 1);
    held.complete(_page(List.generate(50, (i) => row(i+1)), next: uuid(50)));
    await old;
    expect(h.cursors, [null, null]);
    expect(h.name, '재로그인');
    expect(h.container.read(myPageStatsProvider).totalSpending, 125);
  });

  for (final update in [false, true]) {
    test('wrong-viewer: obsolete ${update ? "update" : "load"} cannot restore an old name', () async {
      final h = _Harness();
      final vm = h.container.read(profileViewModelProvider.notifier);
      final started = Completer<void>();
      final held = Completer<Json>();
      h.profileRequest = (_) {
        started.complete();
        return held.future;
      };
      final old = update ? vm.updateProfile(userId: me, name: '이전') : vm.loadProfile(me);
      await started.future;
      if (update) h.container.read(_generation.notifier).state++;
      h.profileRequest = null;
      await h.container.read(profileViewModelProvider.notifier).loadProfile(me);
      held.complete(_profile('이전'));
      await old;
      expect(h.name, '현재');
    });
  }

  test('currency save refreshes visible stats once, no conversion on hidden invalidation', () async {
    final h = _Harness();
    final changed = Completer<MyPageStats>();
    final sub = h.container.listen(myPageStatsProvider, (_, next) {
      if (!next.isLoading && next.baseCurrency == 'USD') changed.complete(next);
    });
    expect((await h.load()).totalSpending, 125);
    h.profileRequest = (request) async {
      if (request.method == 'PATCH') h.profile = _profile('현재', currency: 'USD');
      return h.profile;
    };
    final result = await h.container.read(profileViewModelProvider.notifier)
        .updateProfile(userId: me, baseCurrency: 'USD');
    expect(result, isA<Success>());
    final stats = await changed.future.timeout(const Duration(seconds: 3));
    expect(stats.totalSpending, closeTo(125/1350, 0.000001));
    expect(stats.fallbackCurrencies, {'KRW'});
    sub.close();
    h.container.invalidate(myPageStatsProvider);
    await h.container.pump();
    expect(h.cursors, [null, null]);
    expect(h.fx, 1);
  });
}
