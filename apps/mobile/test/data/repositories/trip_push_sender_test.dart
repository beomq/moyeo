import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/data/repositories/settlement_batch_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _trip = '60000000-0000-4000-8000-000000000101';
const _quiet = '60000000-0000-4000-8000-000000000102';
const _batch = '60000000-0000-4000-8000-000000000301';
const _expense = '60000000-0000-4000-8000-000000000201';

void main() {
  late Completer<Object?> pushed;
  late Map<String, Object?> Function(Map<String, dynamic> params) answer;
  late int pushStatus;
  late SupabaseClient client;

  http.Response json(Object? body, http.Request request, [int status = 200]) =>
      http.Response(
        jsonEncode(body),
        status,
        request: request,
        headers: {'content-type': 'application/json'},
      );

  setUp(() {
    pushed = Completer();
    pushStatus = 202;
    client = SupabaseClient(
      'https://push.invalid',
      'fixture',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final name = request.url.pathSegments.last;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        switch (name) {
          case 'send-push':
            if (!pushed.isCompleted) pushed.complete(body);
            return json({}, request, pushStatus);
          case 'accept_trip_invite':
            return body['p_token'] == 'spent'
                ? json({'message': 'invite_unavailable'}, request, 400)
                : json(_trip, request);
          default:
            return json(answer(body), request);
        }
      }),
    );
    addTearDown(client.dispose);
  });

  BatchCommand command(
    BatchOperation operation, {
    String trip = _trip,
    String? transfer,
  }) =>
      BatchCommand(
        operation: operation,
        tripId: trip,
        revision: BigInt.one,
        viewerRevision: BigInt.one,
        status: 'open',
        ids: [_expense],
        batchId: operation == BatchOperation.open ? null : _batch,
        transferId: transfer,
      );

  Map<String, Object?> done(BatchCommand command) => {
    'trip_id': command.tripId,
    'batch_id': _batch,
    'batch_version': '1',
    'transfer_id': command.transferId,
    'status': command.status,
    'revision': '2',
    'viewer_revision': '2',
    'changed': true,
    'request_id': command.requestId,
    'affected_ids': [_expense],
  };

  for (final status in [202, 503]) {
    test('joining asks for the sending, which may fail ($status)', () async {
      pushStatus = status;
      final result = await TripRepository(
        client: client,
      ).acceptTripInvite('fresh');
      expect(result.when(success: (id) => id, failure: (_) => null), _trip);
      expect(await pushed.future.timeout(const Duration(seconds: 5)), {
        'tripId': _trip,
      });
    });
  }

  test('starting a settlement asks for the sending', () async {
    final open = command(BatchOperation.open);
    answer = (_) => done(open);
    await SettlementBatchRepository(client).execute(open);
    expect(await pushed.future.timeout(const Duration(seconds: 5)), {
      'tripId': _trip,
    });
  });

  test('what tells nobody anything sends nothing', () async {
    final refused = await TripRepository(
      client: client,
    ).acceptTripInvite('spent');
    expect(refused.when(success: (_) => true, failure: (_) => false), isFalse);
    final confirm = command(
      BatchOperation.confirm,
      trip: _quiet,
      transfer: _expense,
    );
    answer = (_) => done(confirm);
    await SettlementBatchRepository(client).execute(confirm);
    // A later call, for another trip, is the first one to arrive.
    final open = command(BatchOperation.open);
    answer = (_) => done(open);
    await SettlementBatchRepository(client).execute(open);
    expect(await pushed.future.timeout(const Duration(seconds: 5)), {
      'tripId': _trip,
    });
  });
}
