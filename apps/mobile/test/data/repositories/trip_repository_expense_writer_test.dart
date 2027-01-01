import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('TripRepository expense writers', () {
    test(
      'public individual writer persists trip visibility and derives identity',
      () async {
        // Given
        final fixture = _fixture(responder: _emptyResponse);
        addTearDown(fixture.client.dispose);

        // When
        final result = await fixture.repository.createTripExpense(
          tripId: 'trip-1',
          scheduleId: null,
          title: 'public',
          totalAmount: 10,
          currency: 'KRW',
          fxRate: 1,
          paidBy: 'user-a',
          expenseDate: '2026-07-16',
          memo: '{}',
          usageType: 'individual',
        );

        // Then
        _expectSuccess(result);
        final body = _bodyFor(fixture.transport, 'expenses');
        expect(body['paid_by'], 'user-a');
        expect(body.containsKey('created_by'), isFalse);
        expect(body['visibility'], 'trip');
      },
    );

    test(
      'private individual writer persists private visibility instead of defaulting to trip',
      () async {
        // Given
        final fixture = _fixture(responder: _emptyResponse);
        addTearDown(fixture.client.dispose);

        // When
        final result = await fixture.repository.createTripExpense(
          tripId: 'trip-1',
          scheduleId: null,
          title: 'private individual',
          totalAmount: 10,
          currency: 'KRW',
          fxRate: 1,
          paidBy: 'user-a',
          expenseDate: '2026-07-16',
          memo: _privateMemo(),
          usageType: 'individual',
          visibility: ExpenseVisibility.private,
        );

        // Then
        _expectSuccess(result);
        final body = _bodyFor(fixture.transport, 'expenses');
        expect(body['usage_type'], 'individual');
        expect(body['visibility'], 'private');
        expect(body.containsKey('created_by'), isFalse);
      },
    );

    test('schedule writer rejects no session before any mutation', () async {
      // Given
      final fixture = _fixture(currentUserId: null, responder: _emptyResponse);
      addTearDown(fixture.client.dispose);

      // When
      final result = await fixture.repository.createExpense(
        tripId: 'trip-1',
        scheduleId: 'schedule-1',
        title: 'schedule',
        totalAmount: 10,
        currency: 'KRW',
        fxRate: 1,
        amountBase: 10,
        paidBy: 'user-a',
        payerType: 'individual',
        splitMembers: const [],
        note: '',
      );

      // Then
      _expectFailure(result);
      expect(fixture.transport.requests, isEmpty);
    });

    test(
      'schedule writer sends the canonical public parent and child batch to one RPC',
      () async {
        // Given
        final fixture = _fixture(
          responder: (request) async {
            return _json(
              request.table == 'create_expense_with_participants'
                  ? 'expense-1'
                  : [],
            );
          },
        );
        addTearDown(fixture.client.dispose);

        // When
        final result = await fixture.repository.createExpense(
          tripId: 'trip-1',
          scheduleId: 'schedule-1',
          title: 'schedule',
          totalAmount: 10,
          currency: 'KRW',
          fxRate: 1,
          amountBase: 10,
          paidBy: 'user-a',
          payerType: 'individual',
          splitMembers: const ['user-a', 'user-b'],
          note: 'note',
        );

        // Then
        _expectSuccess(result);
        expect(fixture.transport.requests.map((request) => request.table), [
          'create_expense_with_participants',
        ]);
        final rpc = _bodyFor(
          fixture.transport,
          'create_expense_with_participants',
        );
        expect(rpc['p_trip_id'], 'trip-1');
        expect(rpc['p_schedule_id'], 'schedule-1');
        expect(rpc['p_paid_by'], 'user-a');
        expect(rpc['p_usage_type'], 'individual');
        expect(rpc['p_expense_date'], isA<String>());
        expect(rpc.containsKey('created_by'), isFalse);
        expect(rpc.containsKey('visibility'), isFalse);
        expect(rpc.containsKey('amount_base'), isFalse);
        expect(rpc['p_participants'], [
          {'user_id': 'user-a', 'amount': 5.0, 'is_settled': false},
          {'user_id': 'user-b', 'amount': 5.0, 'is_settled': false},
        ]);
        expect(fixture.transport.atomicExpenseIds, ['expense-1']);
        expect(fixture.transport.atomicParticipantRows, hasLength(2));
      },
    );

    test(
      'schedule RPC failure leaves the fake atomic store empty without a fallback',
      () async {
        // Given
        final fixture = _fixture(
          responder: (request) async {
            if (request.table == 'expenses') {
              return _json({'id': 'legacy-parent-1'});
            }
            return _json({
              'message': 'simulated participant constraint failure',
              'code': '23514',
            }, statusCode: 400);
          },
        );
        addTearDown(fixture.client.dispose);

        // When
        final result = await fixture.repository.createExpense(
          tripId: 'trip-1',
          scheduleId: 'schedule-1',
          title: 'schedule',
          totalAmount: 10,
          currency: 'KRW',
          fxRate: 1,
          amountBase: 10,
          paidBy: 'user-a',
          payerType: 'individual',
          splitMembers: const ['user-a'],
          note: 'note',
        );

        // Then
        _expectFailure(result);
        expect(fixture.transport.requests.map((request) => request.table), [
          'create_expense_with_participants',
        ]);
        expect(fixture.transport.legacyExpenseIds, isEmpty);
        expect(fixture.transport.atomicExpenseIds, isEmpty);
        expect(fixture.transport.atomicParticipantRows, isEmpty);
      },
    );

    test('shopping conversion persists canonical private visibility', () async {
      // Given
      final fixture = _fixture(
        responder: (request) async => _json(_expenseRow()),
      );
      addTearDown(fixture.client.dispose);
      final item = ShoppingItem(
        id: 'item-1',
        tripId: 'trip-1',
        name: 'shopping',
        actualPrice: 25,
        createdBy: 'user-a',
        createdAt: '2026-07-16',
        updatedAt: '2026-07-16',
      );

      // When
      final result = await fixture.repository.convertShoppingItemToExpense(
        item: item,
      );

      // Then
      _expectSuccess(result);
      final body = _bodyFor(fixture.transport, 'expenses');
      expect(body['paid_by'], 'user-a');
      expect(body['usage_type'], 'private');
      expect(body.containsKey('created_by'), isFalse);
      expect(body['visibility'], 'private');
    });

    test('private payer mismatch rejects before an expense write', () async {
      // Given
      final fixture = _fixture(responder: _emptyResponse);
      addTearDown(fixture.client.dispose);

      // When
      final result = await fixture.repository.createTripExpense(
        tripId: 'trip-1',
        scheduleId: null,
        title: 'private',
        totalAmount: 10,
        currency: 'KRW',
        fxRate: 1,
        paidBy: 'user-b',
        expenseDate: '2026-07-16',
        memo: _privateMemo(),
        usageType: 'private',
        visibility: ExpenseVisibility.private,
      );

      // Then
      _expectFailure(result);
      expect(fixture.transport.requests, isEmpty);
    });

    test(
      'private deposit, request, and common markers reject before an expense write',
      () async {
        // Given
        final fixture = _fixture(responder: _emptyResponse);
        addTearDown(fixture.client.dispose);
        final invalidMemos = [
          jsonEncode({
            'payerType': 'individual',
            'usageType': 'private',
            'paymentType': 'private',
            'isDeposit': true,
          }),
          jsonEncode({
            'payerType': 'individual',
            'usageType': 'private',
            'paymentType': 'private',
            'isRequest': true,
          }),
          jsonEncode({
            'payerType': 'shared',
            'usageType': 'private',
            'paymentType': 'private',
          }),
        ];

        // When
        final results = await Future.wait(
          invalidMemos.map(
            (memo) => fixture.repository.createTripExpense(
              tripId: 'trip-1',
              scheduleId: null,
              title: 'private',
              totalAmount: 10,
              currency: 'KRW',
              fxRate: 1,
              paidBy: 'user-a',
              expenseDate: '2026-07-16',
              memo: memo,
              usageType: 'private',
              visibility: ExpenseVisibility.private,
            ),
          ),
        );

        // Then
        for (final result in results) {
          _expectFailure(result);
        }
        expect(fixture.transport.requests, isEmpty);
      },
    );

    test('private split attempt stops before child mutation', () async {
      // Given
      final fixture = _fixture(
        responder:
            (request) async => _json({
              'id': 'expense-1',
              'visibility': 'private',
              'created_by': 'user-a',
              'paid_by': 'user-a',
            }),
      );
      addTearDown(fixture.client.dispose);

      // When
      final result = await fixture.repository.updateExpenseSplits(
        expenseId: 'expense-1',
        splitMode: 'equal',
        memo: _privateMemo(),
        finalSplits: const {'user-a': 10},
        excludedMembers: const [],
        settledSplits: const {},
      );

      // Then
      _expectFailure(result);
      expect(fixture.transport.requests.map((request) => request.table), [
        'expenses',
      ]);
    });

    test(
      'updates omit protected columns and visibility transitions use the RPC',
      () async {
        // Given
        final fixture = _fixture(
          responder: (request) async {
            if (request.table == 'expenses' && request.method == 'GET') {
              return _json({
                'id': 'expense-1',
                'visibility': 'trip',
                'created_by': 'user-a',
                'paid_by': 'user-a',
              });
            }
            return _json('expense-1');
          },
        );
        addTearDown(fixture.client.dispose);

        // When
        final update = await fixture.repository.updateTripExpense(
          expenseId: 'expense-1',
          title: 'edited',
          totalAmount: 20,
          currency: 'KRW',
          fxRate: 1,
          expenseDate: '2026-07-16',
          memo: '{}',
          usageType: 'individual',
        );
        final transition = await fixture.repository.setExpenseVisibility(
          expenseId: 'expense-1',
          visibility: ExpenseVisibility.private,
        );

        // Then
        _expectSuccess(update);
        _expectSuccess(transition);
        final updateBody = _bodyFor(
          fixture.transport,
          'expenses',
          method: 'PATCH',
        );
        expect(updateBody.containsKey('created_by'), isFalse);
        expect(updateBody.containsKey('visibility'), isFalse);
        final rpc = fixture.transport.requests.singleWhere(
          (request) => request.table == 'set_expense_visibility',
        );
        expect(jsonDecode(rpc.body), {
          'p_expense_id': 'expense-1',
          'p_visibility': 'private',
        });
      },
    );

    test('stale identity completion does not return a workspace', () async {
      // Given
      final delayedExpenses = Completer<http.Response>();
      final fixture = _fixture(
        responder: (request) async {
          if (request.table == 'expenses') return delayedExpenses.future;
          return _workspaceResponse(request.table);
        },
      );
      addTearDown(fixture.client.dispose);

      // When
      final future = fixture.repository.getTripWorkspace(
        'trip-1',
        includePhotos: false,
      );
      await fixture.transport.expenseRequestStarted.future;
      fixture.identity.value = 'user-b';
      delayedExpenses.complete(_json([_expenseRow()]));
      final result = await future;

      // Then
      _expectFailure(result);
    });

    test(
      'trip deletion delegates hidden cleanup to the private lifecycle edge',
      () async {
        const tripId = '00000000-0000-4000-8000-0000000000d9';
        final fixture = _fixture(
          responder:
              (request) async => _json(
                request.table == 'delete-trip-private'
                    ? {'status': 'completed'}
                    : [],
              ),
        );
        addTearDown(fixture.client.dispose);

        final result = await fixture.repository.deleteTrip(tripId);

        _expectSuccess(result);
        expect(fixture.transport.requests.map((request) => request.table), [
          'delete-trip-private',
        ]);
        final request = fixture.transport.requests.single;
        expect(jsonDecode(request.body), {
          'action': 'delete_trip',
          'tripId': tripId,
          'idempotencyKey': tripId,
        });
      },
    );

    test('leave requires exactly the current membership, never a debt delete', () async {
      for (final ids in [<String>[], ['user-b'], ['user-a', 'user-a'], ['user-a']]) {
        final fixture = _fixture(
          responder: (request) async => _json([
            for (final id in request.method == 'GET' ? ['user-a'] : ids)
              {'user_id': id},
          ]),
        );
        addTearDown(fixture.client.dispose);
        final result = await fixture.repository.leaveTrip(
          tripId: 'trip-1', userId: 'user-a',
        );
        if (ids.length == 1 && ids.single == 'user-a') {
          _expectSuccess(result);
        } else {
          _expectFailure(result);
        }
        expect(fixture.transport.requests.map((r) => r.method), [
          'DELETE', if (ids.isEmpty) 'GET',
        ]);
        for (final request in fixture.transport.requests) {
          expect(request.table, 'trip_members');
          expect(request.url.queryParameters, {
            'select': 'user_id', 'user_id': 'eq.user-a', 'trip_id': 'eq.trip-1',
          });
        }
      }
    });

    test('탈퇴가 반영되고 응답만 끊겼다면 다시 나갈 때 본인 부재를 확인한다', () async {
      var member = true;
      final fixture = _fixture(responder: (request) async {
        if (request.method == 'DELETE' && member) {
          member = false;
          throw http.ClientException('lost reply');
        }
        return _json([if (member) {'user_id': 'user-a'}]);
      });
      addTearDown(fixture.client.dispose);
      Future<Result<void, Exception>> leave() =>
          fixture.repository.leaveTrip(tripId: 'trip-1', userId: 'user-a');

      _expectFailure(await leave());
      _expectSuccess(await leave());
      expect(fixture.transport.requests.map((r) => r.method), [
        'DELETE', 'DELETE', 'GET',
      ]);
    });

    for (final scenario in ['조회 거절', '삭제 중 계정 변경', '조회 중 계정 변경', '잘못된 응답']) {
      test('$scenario 때는 빈 삭제 결과를 탈퇴로 보지 않는다', () async {
        late final _Fixture fixture;
        fixture = _fixture(responder: (request) async {
          final reading = request.method == 'GET';
          if (reading && scenario == '조회 거절') {
            return _json({'message': 'forbidden', 'code': '42501'}, statusCode: 403);
          }
          if (reading && scenario == '잘못된 응답') return _json({});
          if (scenario == (reading ? '조회 중 계정 변경' : '삭제 중 계정 변경')) {
            fixture.identity.value = 'user-b';
          }
          return _json([]);
        });
        addTearDown(fixture.client.dispose);
        _expectFailure(await fixture.repository.leaveTrip(
          tripId: 'trip-1', userId: 'user-a',
        ));
        expect(fixture.transport.requests.map((r) => r.method), [
          'DELETE', if (scenario != '삭제 중 계정 변경') 'GET',
        ]);
      });
    }

    for (final (deleting, code, message, status, reason) in [
      (false, 'P0001', 'trip_must_have_exactly_one_owner', 400, '여행장'),
      (false, '42501', 'permission denied', 403, '권한'),
      (true, '', 'not_found', 404, '권한'),
      (true, '', 'operation_failed', 500, '확인하지 못했어요'),
    ]) {
      test('여행 종료 안내: $message', () async {
        final fixture = _fixture(
          responder: (_) async => _json(
            deleting ? {'error': message} : {'message': message, 'code': code},
            statusCode: status,
          ),
        );
        addTearDown(fixture.client.dispose);
        final result = deleting
            ? await fixture.repository.deleteTrip('trip-1')
            : await fixture.repository.leaveTrip(tripId: 'trip-1', userId: 'user-a');
        result.when(
          success: (_) => fail('거절된 요청'),
          failure: (error) {
            expect(error.toString(), contains(reason));
            expect(error.toString(), isNot(contains(message)));
          },
        );
      });
    }

    test('trip deletion rejects a nonterminal lifecycle response', () async {
      final fixture = _fixture(
        responder:
            (request) async => _json(
              request.table == 'delete-trip-private'
                  ? {'status': 'failed'}
                  : [],
            ),
      );
      addTearDown(fixture.client.dispose);

      final result = await fixture.repository.deleteTrip(
        '00000000-0000-4000-8000-0000000000d9',
      );

      _expectFailure(result);
      expect(fixture.transport.requests.map((request) => request.table), [
        'delete-trip-private',
      ]);
    });

    test(
      'trip deletion rejects a missing session before invoking the edge',
      () async {
        final fixture = _fixture(
          currentUserId: null,
          responder: _emptyResponse,
        );
        addTearDown(fixture.client.dispose);

        final result = await fixture.repository.deleteTrip(
          '00000000-0000-4000-8000-0000000000d9',
        );

        _expectFailure(result);
        expect(fixture.transport.requests, isEmpty);
      },
    );
  });
}

void _expectSuccess<T>(Result<T, Exception> result) {
  result.when(
    success: (_) {},
    failure: (error) => fail('expected success: $error'),
  );
}

void _expectFailure<T>(Result<T, Exception> result) {
  result.when(success: (_) => fail('expected failure'), failure: (_) {});
}

Map<String, dynamic> _bodyFor(
  _RecordingHttpClient client,
  String table, {
  String method = 'POST',
}) =>
    jsonDecode(
          client.requests
              .firstWhere(
                (request) => request.table == table && request.method == method,
              )
              .body,
        )
        as Map<String, dynamic>;

String _privateMemo() => jsonEncode({
  'payerType': 'individual',
  'paymentType': 'private',
  'usageType': 'private',
  'isDeposit': false,
  'isRequest': false,
});

Future<http.Response> _emptyResponse(_RecordedRequest request) async =>
    _json([]);

http.Response _workspaceResponse(String table) => _json(switch (table) {
  'trips' => {
    'id': 'trip-1',
    'title': 'trip',
    'start_date': '2026-07-16',
    'end_date': '2026-07-17',
    'description': '',
    'base_currency': 'KRW',
  },
  _ => [],
});

http.Response _json(Object body, {int statusCode = 200}) => http.Response(
  jsonEncode(body),
  statusCode,
  headers: const {'content-type': 'application/json'},
);

Map<String, dynamic> _expenseRow() => {
  'id': 'expense-1',
  'trip_id': 'trip-1',
  'title': 'shopping',
  'total_amount': 25,
  'currency': 'KRW',
  'fx_rate': 1,
  'amount_base': 25,
  'paid_by': 'user-a',
  'created_by': 'user-a',
  'visibility': 'private',
  'split_type': 'equal',
  'expense_date': '2026-07-16',
  'memo': _privateMemo(),
  'usage_type': 'private',
  'settlement_status': 'unsplit',
  'expense_participants': [],
};

class _Fixture {
  _Fixture(this.identity, this.transport, this.client, this.repository);
  final _Identity identity;
  final _RecordingHttpClient transport;
  final SupabaseClient client;
  final TripRepository repository;
}

_Fixture _fixture({
  required Future<http.Response> Function(_RecordedRequest) responder,
  String? currentUserId = 'user-a',
}) {
  final identity = _Identity(currentUserId);
  final transport = _RecordingHttpClient(responder);
  final client = SupabaseClient(
    'http://test.invalid',
    'test-key',
    accessToken: () async => 'test-token',
    httpClient: transport,
  );
  return _Fixture(
    identity,
    transport,
    client,
    TripRepository(client: client, currentUserIdReader: () => identity.value),
  );
}

class _Identity {
  _Identity(this.value);
  String? value;
}

class _RecordedRequest {
  _RecordedRequest(this.method, this.url, this.body);
  final String method;
  final Uri url;
  final String body;
  String get table => url.pathSegments.last;
}

class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient(this.responder);
  final Future<http.Response> Function(_RecordedRequest) responder;
  final requests = <_RecordedRequest>[];
  final legacyExpenseIds = <String>[];
  final atomicExpenseIds = <String>[];
  final atomicParticipantRows = <Map<String, dynamic>>[];
  final expenseRequestStarted = Completer<void>();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await utf8.decoder.bind(request.finalize()).join();
    final recorded = _RecordedRequest(request.method, request.url, body);
    requests.add(recorded);
    if (recorded.table == 'expenses' &&
        request.method == 'GET' &&
        !expenseRequestStarted.isCompleted) {
      expenseRequestStarted.complete();
    }
    final response = await responder(recorded);
    _recordLegacyExpenseSuccess(recorded, response);
    _recordAtomicRpcSuccess(recorded, response);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }

  void _recordLegacyExpenseSuccess(
    _RecordedRequest request,
    http.Response response,
  ) {
    if (request.table != 'expenses' ||
        request.method != 'POST' ||
        response.statusCode < 200 ||
        response.statusCode >= 300) {
      return;
    }
    final payload = jsonDecode(response.body);
    if (payload is Map<String, dynamic>) {
      final id = payload['id'];
      if (id is String) legacyExpenseIds.add(id);
    }
  }

  void _recordAtomicRpcSuccess(
    _RecordedRequest request,
    http.Response response,
  ) {
    if (request.table != 'create_expense_with_participants' ||
        response.statusCode < 200 ||
        response.statusCode >= 300) {
      return;
    }
    final expenseId = jsonDecode(response.body);
    final payload = jsonDecode(request.body);
    if (expenseId is! String || payload is! Map<String, dynamic>) return;
    final participants = payload['p_participants'];
    if (participants is! List<dynamic>) return;
    atomicExpenseIds.add(expenseId);
    for (final participant in participants) {
      if (participant is Map<String, dynamic>) {
        atomicParticipantRows.add(participant);
      }
    }
  }
}
