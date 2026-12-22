import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_viewmodel.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'profile_projection_fixture.dart';

const trip = '00000000-0000-4000-8000-000000000001';
const expense = '00000000-0000-4000-8000-000000000002';
const date = '2026-12-21';
final identity = StateProvider((ref) =>
    const WorkspaceViewerIdentity(userId: me, generation: 1));

class RefreshBoundary extends CurrentUserTripWorkspaceViewModel {
  final started = Completer<void>();
  Completer<Result<TripWorkspace, Exception>>? pending;

  static const workspace = TripWorkspace(
    trip: Trip(id: trip, title: '여행', startDate: date, endDate: date,
        description: '', baseCurrency: 'KRW'),
    members: [], places: [], schedules: [], expenses: [], photos: [],
    scheduleVotes: [], shoppingItems: [],
  );

  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(workspace);

  @override
  Future<Result<TripWorkspace, Exception>> loadWorkspace(
    String targetTripId, {
    bool includePhotos = true,
  }) async {
    if (!started.isCompleted) started.complete();
    return await pending?.future ?? const Result.success(workspace);
  }
}

class MutationFixture {
  final refresh = RefreshBoundary();
  final deleteStarted = Completer<void>();
  final allowDelete = Completer<bool>();
  List<Map<String, String>>? deleteRows = const [{'id': expense}];
  bool requestedDeletedId = false;
  late final ProviderContainer container;
  int amount = 125;
  int profiles = 0;
  int pages = 0;
  final totals = <double>[];

  MutationFixture() {
    final client = SupabaseClient(
      'http://test.invalid', 'test-key',
      accessToken: () async => 'test-token',
      httpClient: MockClient(_respond),
    );
    addTearDown(client.dispose);
    final repository = TripRepository(
      client: client,
      currentUserIdReader: () => container.read(identity).userId,
    );
    sl.registerSingleton<TripRepository>(repository);
    addTearDown(() => sl.unregister<TripRepository>());
    container = ProviderContainer(overrides: [
      currentWorkspaceViewerProvider.overrideWith((ref) => ref.watch(identity)),
      currentUserProvider.overrideWith((ref) => User(
        id: ref.watch(identity).userId, appMetadata: const {},
        userMetadata: const {}, aud: 'authenticated', createdAt: date,
      )),
      tripRepositoryProvider.overrideWithValue(repository),
      currencyRepositoryProvider.overrideWithValue(CurrencyRepository(client: client)),
      currentUserTripWorkspaceProvider.overrideWith(() => refresh),
      profileStatsClientProvider.overrideWithValue(client),
    ]);
    addTearDown(container.dispose);
  }

  ExpensesViewModel get actions =>
      container.read(expensesViewModelProvider(trip).notifier);

  ProviderSubscription<MyPageStats> subscribe() =>
      container.listen(myPageStatsProvider, (_, next) {
        if (next.errorMessage != null) fail(next.errorMessage!);
        if (!next.isLoading) totals.add(next.totalSpending);
      }, fireImmediately: true);

  Future<void> flush() async {
    await container.pump();
    await pumpEventQueue();
  }

  Future<http.Response> _respond(http.Request request) async {
    final user = container.read(identity).userId;
    http.Response json(Object data, [int code = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(data)), code, request: request,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    final body = request.body.isEmpty
        ? <String, dynamic>{} : jsonDecode(request.body) as Map<String, dynamic>;
    switch ((request.method, request.url.pathSegments.last)) {
      case ('GET', 'profiles'):
        profiles++;
        return json({'id': user, 'email': 'demo@example.invalid',
          'created_at': date, 'base_currency': 'KRW'});
      case ('POST', 'my_travel_stats_page'):
        pages++;
        return json({'viewer_id': user, 'next': null, 'rows': [
          {...row(1), 'spending': [
            if (amount != 0)
              {'title': '식사', 'amount_minor': '$amount', 'legacy_amount': null},
          ]},
        ]});
      case ('DELETE', 'expenses'):
        if (request.url.queryParameters['id'] != 'eq.$expense') {
          fail('wrong deletion target');
        }
        requestedDeletedId = request.url.queryParameters['select'] == 'id' &&
            (request.headers['prefer'] ?? '').contains('return=representation');
        deleteStarted.complete();
        if (!await allowDelete.future) {
          return json({'code': '42501', 'message': 'denied'}, 403);
        }
        final rows = deleteRows;
        if (rows == null || !requestedDeletedId) {
          return http.Response('', 204, request: request);
        }
        if (rows.length == 1 && rows.single['id'] == expense) amount = 0;
        return json(rows);
      case ('GET', 'expenses'):
        return json([{'id': expense, 'visibility': 'trip',
          'created_by': user, 'paid_by': user}]);
      case ('GET', 'expense_participants'):
        return json([{'id': uuid(3), 'user_id': user}]);
      case ('POST', 'expense_participants'):
        if (body['user_id'] == user) amount = (body['amount'] as num).toInt();
      case ('PATCH', 'expense_participants'):
        if (body['amount'] case num value) amount = value.toInt();
      case ('POST', 'expenses'):
        amount += (body['total_amount'] as num).toInt();
      case ('PATCH', 'expenses'):
        if (body['total_amount'] case num value) amount = value.toInt();
      case ('POST', 'save_expense_currency_draft'):
        return json(uuid(4));
      case ('POST', 'create_expense_v2' || 'update_expense_v2_amounts' ||
          'finalize_expense_currency_draft'):
        amount = int.parse(body['p_base_amount_minor'] as String);
        return json(expense);
      default:
        fail('Unexpected request ${request.method} ${request.url.path}');
    }
    return http.Response('', 204, request: request);
  }
}
