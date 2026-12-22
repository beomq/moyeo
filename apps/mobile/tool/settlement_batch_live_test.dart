import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/repositories/settlement_batch_repository.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

void main() {
  test('lane 41 / three actors / real Dart batch client', () async {
    final root = Directory.current.parent.parent.resolveSymbolicLinksSync();
    final dir = Platform.environment['MOYEO_LOCAL_SUPABASE_WORKDIR']!;
    final verified = await Process.run('bun', [
      'run',
      './supabase/scripts/moyeo_qa.ts',
      'verify-owner',
    ], workingDirectory: root);
    expect(verified.exitCode, 0);
    final marker = jsonDecode(await File('$dir/.moyeo-qa.json').readAsString());
    expect(marker['repo'], root);
    expect(marker['lane'], '41');
    expect(marker['nativeRuntime'], true);
    final status = await Process.run('supabase', [
      'status',
      '--workdir',
      dir,
      '--output-format',
      'json',
    ]);
    expect(status.exitCode, 0);
    final config = jsonDecode(status.stdout as String)['env'];
    final url = Uri.parse((config['API_URL'] ?? config['api_url']) as String);
    expect(url.scheme, 'http');
    expect(url.host, '127.0.0.1');
    expect(url.port, marker['apiPort']);
    final fixture = jsonDecode(
      await File('$dir/qa-fixture.json').readAsString(),
    );
    final actors = <String, SupabaseClient>{};
    for (final role in ['owner', 'editor', 'viewer']) {
      final user = fixture['users'][role];
      final client = SupabaseClient(
        url.origin,
        config['ANON_KEY'] ?? config['anon_key'],
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(client.dispose);
      final email = user['credentials']['email'] as String;
      expect(
        email.startsWith('qa-$role-') && email.endsWith('@example.invalid'),
        true,
      );
      final auth = await client.auth.signInWithPassword(
        email: email,
        password: user['credentials']['password'],
      );
      expect(auth.user?.id, user['id']);
      actors[role] = client;
    }
    final trip = fixture['kabul']['trip'] as String;
    final owner = actors['owner']!,
        editor = actors['editor']!,
        viewer = actors['viewer']!;
    String id(SupabaseClient c) => c.auth.currentUser!.id;
    Future<SettlementRead> read(SupabaseClient c) => SettlementRepository(
      client: c,
      tripId: trip,
      viewerId: id(c),
      isCurrent: () => c.auth.currentUser != null,
    ).read(all: true);
    Future<void> add(
      SupabaseClient author,
      SupabaseClient paidBy,
      SupabaseClient owes,
      int amount,
    ) async {
      await author.rpc(
        'create_expense_v2',
        params: {
          'p_trip_id': trip,
          'p_schedule_id': null,
          'p_place_id': null,
          'p_title': '묶음 수납 검증',
          'p_original_amount_minor': '$amount',
          'p_original_currency': 'KRW',
          'p_base_amount_minor': '$amount',
          'p_fx_to_base': '1',
          'p_fx_kind': 'same_currency',
          'p_provider': null,
          'p_quoted_at': null,
          'p_rate_date': null,
          'p_fetched_at': null,
          'p_paid_by': id(paidBy),
          'p_expense_date': '2026-12-22',
          'p_memo': '{}',
          'p_usage_type': 'shared',
          'p_participant_ids': [id(owes)],
          'p_participant_amounts_minor': ['$amount'],
          'p_idempotency_key': const Uuid().v4(),
        },
      );
    }

    await add(editor, viewer, owner, 30000);
    final before = await read(owner);
    final preview = await SettlementBatchRepository(
      owner,
    ).preview(trip, before);
    expect(preview.canOpen, true);
    expect(preview.routes.map((t) => t.toUserId), [id(viewer), id(viewer)]);
    expect(preview.ids, hasLength(2));
    final open = BatchCommand(
      operation: BatchOperation.open,
      tripId: trip,
      revision: before.snapshot.revision,
      viewerRevision: before.snapshot.viewerRevision,
      status: 'open',
      ids: preview.ids,
    );
    await SettlementBatchRepository(owner).execute(open);
    await SettlementBatchRepository(owner).execute(open);
    Future<void> transition(
      SupabaseClient c,
      BatchOperation op,
      String status,
    ) async {
      final record = await read(c);
      final b = record.snapshot.batch ?? record.snapshot.batchHistory.first;
      final target = switch (op) {
        BatchOperation.confirm => b.remainingTransfers.firstWhere(
          (t) => t.canConfirm,
        ),
        BatchOperation.reverse => b.transfers.firstWhere((t) => t.canReverse),
        _ => null,
      };
      final command = BatchCommand(
        operation: op,
        tripId: trip,
        revision: record.snapshot.revision,
        viewerRevision: record.snapshot.viewerRevision,
        batchId: b.id,
        version: b.version,
        transferId: target?.id,
        reason: op == BatchOperation.reverse ? 'returned' : null,
        status: status,
        ids: b.expenseIds,
      );
      await SettlementBatchRepository(c).execute(command);
    }

    expect(
      (await read(
        editor,
      )).snapshot.batch!.transfers.every((t) => !t.canConfirm),
      true,
    );
    await transition(viewer, BatchOperation.confirm, 'partial');
    await add(editor, owner, editor, 7);
    final partial = (await read(viewer)).snapshot;
    expect(partial.pending!.totalMinor, BigInt.from(7));
    expect(
      partial.batch!.remainingTransfers.single.amountMinor,
      BigInt.from(10000),
    );
    await transition(viewer, BatchOperation.confirm, 'closed');
    expect(
      (await read(viewer)).snapshot.batchHistory.single.remainingTransfers,
      isEmpty,
    );
    await transition(owner, BatchOperation.cancel, 'cancelling');
    await transition(viewer, BatchOperation.reverse, 'cancelling');
    await transition(viewer, BatchOperation.reverse, 'cancelled');
    final end = (await read(viewer)).snapshot;
    expect(end.batch, isNull);
    expect(end.batchHistory.single.state, 'cancelled');
    expect(end.pending!.expenseCount, 3);
    expect(
      end.confirmedTotalMinor,
      before.snapshot.confirmedTotalMinor + BigInt.from(7),
    );
  });
}
