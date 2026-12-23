import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';

import 'settlement_snapshot_test.dart' show large, snapshot;
import 'settlement_wire_test.dart' show Json, id, stamp, wire;

Json route(int n) => {
  'transfer_id': id(n),
  'from_user_id': id(1),
  'to_user_id': id(n + 1),
  'amount_minor': large,
  'received_at': null,
  'reversed_at': null,
};

Json active() => {
  'batch_id': id(20),
  'trip_id': id(30),
  'batch_version': '1',
  'status': 'open',
  'base_currency': 'KWD',
  'exponent': 3,
  'expense_count': 1,
  'transfers': [route(2)],
  'remaining_transfers': [route(2)],
};

SettlementSnapshot book(Json batch) =>
    SettlementSnapshot.fromJson(snapshot()..['active_batch'] = batch);

void main() {
  test('waiting or locked detail cannot authorize a direct receipt', () {
    for (final fields in <Json>[
      {'waiting': true},
      {'legacy_closed': true},
      {'batch_id': id(9)},
    ]) {
      final row = SettlementExpenseRow.fromJson({...wire(), ...fields});
      expect(row.reasons, contains('ambiguous_status'));
      expect(row.reasons, contains('batch_source_mismatch'));
    }
  });

  test('detail distinguishes legacy lock, batch and newly waiting rows', () {
    for (final (fields, expected) in <(Json, (bool, String?, bool))>[
      ({}, (false, null, false)),
      ({'legacy_closed': true}, (true, null, false)),
      ({'batch_id': id(9)}, (false, id(9), false)),
      ({'waiting': true}, (false, null, true)),
    ]) {
      final row = SettlementExpenseRow.fromJson({
        ...wire(),
        'can_confirm_direct_receipt': false,
        if (expected.$1 || expected.$2 != null) 'settlement_kind': 'batch',
        if (expected.$1) 'settlement_status': 'settled',
        ...fields,
      });
      expect((row.legacyClosed, row.batchId, row.waiting), expected);
      expect(row.reasons, isEmpty);
    }
  });

  test('a published snapshot cannot change recipient or amount in place', () {
    final source = active();
    final read = book(source);
    source['remaining_transfers'][0]['amount_minor'] = '1';
    final fixed = read.activeBatch!['remaining_transfers'][0];
    expect(fixed['amount_minor'], large);
    expect(() => fixed['to_user_id'] = id(9), throwsUnsupportedError);
  });

  test('partial fixes the remaining route independently of pending shares', () {
    final unpaid = route(4)..['can_confirm'] = true;
    final read = SettlementSnapshot.fromJson({
      ...snapshot(),
      'active_batch': {
        ...active(),
        'expense_ids': [id(8)],
        'status': 'partial',
        'batch_version': '2',
        'transfers': [
          {...route(2), 'received_at': stamp, 'received_by': id(3)},
          unpaid,
        ],
        'remaining_transfers': [unpaid],
      },
      'pending': {
        'expense_ids': [id(9)],
        'expense_count': 1,
        'outstanding_minor': '29',
      },
    });
    final batch = read.batch!;
    expect(read.batch, same(batch));
    expect(batch.expenseIds, [id(8)]);
    expect(batch.transfers.first.received, isTrue);
    expect(batch.remainingTransfers.single.toUserId, id(5));
    expect(batch.remainingTransfers.single.canConfirm, isTrue);
    expect(batch.remainingTransfers.single.amountMinor, BigInt.parse(large));
    expect(read.pending!.expenseIds, [id(9)]);
    expect(read.pending!.totalMinor, BigInt.from(29));
    expect(batch.remainingTransfers.clear, throwsUnsupportedError);
  });

  test('old snapshots still parse without silently authorizing writes', () {
    final old = book({'id': 'batch'});
    expect(old.activeBatch!['id'], 'batch');
    expect(old.pending, isNull);
    expect(() => old.batch, throwsFormatException);
    final read = book(active());
    expect(read.batchHistory, isEmpty);
    expect(read.batch!.expenseIds, isEmpty);
    expect(read.batch!.canCancel, isFalse);
    expect(read.batch!.transfers.single.canConfirm, isFalse);
    expect(read.batch!.transfers.single.canReverse, isFalse);
  });

  test('erasure retains the closed receipt, not recipient or grant', () {
    final read = SettlementSnapshot.fromJson({
      ...snapshot(),
      'batch_history': [
        {
          ...active(),
          'status': 'closed',
          'closed_at': stamp,
          'review_reason': 'account_erased',
          'transfers': [
            {
              ...route(2),
              'to_user_id': null,
              'received_at': stamp,
              'received_by': null,
            },
          ],
          'remaining_transfers': [],
        },
      ],
    });
    final closed = read.batchHistory.single;
    expect(read.batch, isNull);
    expect(closed.closedAt, DateTime.parse(stamp));
    expect(closed.membershipReview, isTrue);
    expect(closed.canCancel, isFalse);
    expect(closed.transfers.single.received, isTrue);
    expect(closed.transfers.single.toUserId, isNull);
    expect(closed.remainingTransfers, isEmpty);
  });

  test('cancellation retains receipts but never lists them for payment', () {
    final batch =
        book({
          ...active(),
          'status': 'cancelling',
          'transfers': [
            {...route(2), 'received_at': stamp, 'reversed_at': stamp},
            {...route(4), 'received_at': stamp, 'can_reverse': true},
          ],
          'remaining_transfers': [],
        }).batch!;
    expect(batch.cancellationRequired, isTrue);
    expect(batch.remainingTransfers, isEmpty);
    expect(batch.transfers.first.reversed, isTrue);
    expect(batch.transfers.last.canReverse, isTrue);
  });

  test('review halts instructions even if an unpaid route remains', () {
    final batch =
        book({
          ...active(),
          'status': 'review',
          'review_reason': 'departed',
          'remaining_transfers': [],
        }).batch!;
    expect(batch.membershipReview, isTrue);
    expect(batch.transfers.single.received, isFalse);
    expect(batch.remainingTransfers, isEmpty);
  });

  test('rejects unknown states, invalid versions and incoherent grants', () {
    for (final patch in <Json>[
      for (final state in ['unknown', 'closed', 'partial', 'cancelling'])
        {'status': state},
      for (final v in [1, null, '0', '01', '-1', '1e2', '9223372036854775808'])
        {'batch_version': v},
      {'base_currency': 'KRW'},
      {'exponent': 4},
      {
        'expense_ids': [id(4), id(4)],
        'expense_count': 2,
      },
      {'can_cancel': 'true'},
      {'remaining_transfers': []},
      {
        'remaining_transfers': [route(4)],
      },
      {
        'remaining_transfers': [route(2)..['amount_minor'] = '1'],
      },
      {
        'remaining_transfers': [route(2)..['can_confirm'] = true],
      },
    ]) {
      expect(() => book({...active(), ...patch}).batch, throwsFormatException);
    }
  });

  test('invalid and duplicate instructions cannot become actionable', () {
    for (final rows in [
      [route(2), route(2)..['to_user_id'] = id(9)],
      [route(2), route(4)..['to_user_id'] = id(3)],
      [route(2)..['from_user_id'] = null],
      [route(2)..['to_user_id'] = id(1)],
      [route(2)..['can_reverse'] = true],
      [route(2)..['reversed_at'] = stamp],
      [route(2)..['received_at'] = '2026-02-30T00:00:00Z'],
      for (final amount in [1.5, 1, '0', '-1', '3e1', '9223372036854775808'])
        [route(2)..['amount_minor'] = amount],
    ]) {
      final read = book({
        ...active(),
        'transfers': rows,
        'remaining_transfers': rows,
      });
      expect(() => read.batch, throwsFormatException);
    }
  });

  test('missing pending differs from zero and malformed pending', () {
    SettlementPending? pending(Object amount) =>
        SettlementSnapshot.fromJson({
          ...snapshot(),
          'pending': {'expense_count': 0, 'outstanding_minor': amount},
        }).pending;
    expect(pending('0')!.totalMinor, BigInt.zero);
    expect(() => pending(0), throwsFormatException);
    expect(() => pending('1'), throwsFormatException);
  });
}
