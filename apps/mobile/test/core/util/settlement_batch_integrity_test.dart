import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';

import 'settlement_projection_test.dart' show catalog, row;
import 'settlement_snapshot_test.dart' show snapshot;
import 'settlement_wire_test.dart' show Json, id, stamp;

final a = id(1), b = id(2), c = id(3);

// A→B 80 received, A→C 41 unpaid. C→B 20 was a direct receipt before
// opening. The opposite C→A 13 is new. A→B 7 belongs to older history.
List<Json> expenses() => [
  row({a: 80, c: 20}, id: id(10), payer: b, received: {c}, kind: 'batch')
    ..addAll({'batch_id': id(50), 'settlement_status': 'unsplit'}),
  row({a: 41}, id: id(11), payer: c, kind: 'batch')
    ..addAll({'batch_id': id(50), 'settlement_status': 'unsettled'}),
  row({c: 13}, id: id(12), payer: a)..['waiting'] = true,
  row({a: 7}, id: id(13), payer: b, kind: 'batch')..['batch_id'] = id(51),
];

Json book() {
  Json route(int n, String to, int amount) => {
    'transfer_id': id(n),
    'from_user_id': a,
    'to_user_id': to,
    'amount_minor': '$amount',
    'received_at': n == 61 ? null : stamp,
  };
  final common = {
    'trip_id': id(4),
    'base_currency': 'KRW',
    'exponent': 0,
    'batch_version': '2',
  };
  return {
    ...snapshot(),
    ...common,
    'public_count': 4,
    'visible_count': 4,
    'ledger_count': 4,
    'confirmed_total_minor': '161',
    'shared_total_minor': '161',
    'balances': [
      for (final (user, paid, owed, net) in [
        (a, 13, 80 + 41 + 7, -41),
        (b, 80 + 20 + 7, 0, 0),
        (c, 41, 20 + 13, 41),
      ])
        <String, dynamic>{
          'user_id': user,
          'paid_minor': '$paid',
          'owed_minor': '$owed',
          'net_minor': '$net',
        },
    ],
    'pending': {
      'expense_ids': [id(12)],
      'expense_count': 1,
      'outstanding_minor': '13',
    },
    'active_batch': {
      ...common,
      'batch_id': id(50),
      'status': 'partial',
      'expense_ids': [id(10), id(11)],
      'expense_count': 2,
      'transfers': [route(60, b, 80), route(61, c, 41)],
      'remaining_transfers': [route(61, c, 41)],
    },
    'batch_history': [
      {
        ...common,
        'batch_id': id(51),
        'status': 'closed',
        'closed_at': stamp,
        'expense_ids': [id(13)],
        'expense_count': 1,
        'transfers': [route(62, b, 7)],
        'remaining_transfers': [],
      },
    ],
  };
}

SettlementProjection project(Json input, Iterable<Json> rows) =>
    SettlementProjection.fromSnapshot(
      SettlementSnapshot.fromJson(input),
      catalog: catalog,
      loadedRows: rows.map(
        (r) => SettlementExpenseRow.fromJson({
          ...r,
          'trip_id': id(4),
          'created_by': a,
        }),
      ),
    );

void blocked(SettlementProjection p) {
  expect(p.status, SettlementProjectionStatus.review);
  expect(p.reasons, contains('batch_source_mismatch'));
  expect(p.transfers, isNull);
  expect(p.balances, isEmpty);
}

void main() {
  test('new debt, older closure and direct receipt do not move routes', () {
    final rows = expenses();
    for (var loaded = 0; loaded <= 4; loaded++) {
      final p = project(book(), rows.take(loaded));
      expect(p.reasons, isEmpty);
      expect(p.status, SettlementProjectionStatus.activeBatch);
      expect(p.sharedTotalMinor, BigInt.from(161));
      expect(p.transfers, isNull);
      expect(p.balances[a]!.netMinor, BigInt.from(-41));
      expect(p.balances[b]!.netMinor, BigInt.zero);
      expect(p.balances[c]!.netMinor, BigInt.from(41));
    }
  });

  test('one loaded source must agree even before the last page', () {
    for (final change in <Json>[
      {'batch_id': null},
      {'batch_id': id(51)},
      {'settlement_status': 'settled'},
      {'settlement_kind': 'open', 'batch_id': null},
      {'usage_type': 'individual'},
      {'legacy_closed': true, 'batch_id': null},
    ]) {
      final first = expenses().first..addAll(change);
      blocked(project(book(), [first]));
    }
    final rows = expenses();
    rows.last['batch_id'] = id(50);
    blocked(project(book(), [rows.last]));
  });

  test('per-party proof rejects equal total credited to a different user', () {
    final input = book();
    input['balances'][1]['net_minor'] = '41';
    input['balances'][2]['net_minor'] = '0';
    blocked(project(input, const []));
    blocked(project(input, expenses()));
  });

  test('pending must not offset fixed net even if the result balances', () {
    final input = book();
    input['balances'][0]['net_minor'] = '-28';
    input['balances'][2]['net_minor'] = '28';
    blocked(project(input, expenses()));
  });

  test('even received routes must reconcile to loaded frozen shares', () {
    final input = book();
    input['active_batch']['transfers'][0]['amount_minor'] = '79';
    blocked(project(input, expenses().take(2)));
  });

  test('cancel from partial retains unpaid net without instructions', () {
    final input = book();
    input['active_batch']['status'] = 'cancelling';
    input['active_batch']['remaining_transfers'] = [];
    final p = project(input, expenses());
    expect(p.reasons, isEmpty);
    expect(p.balances[c]!.netMinor, BigInt.from(41));
    expect(p.transfers, isNull);
    expect(
      SettlementSnapshot.fromJson(input).batch!.remainingTransfers,
      isEmpty,
    );
  });

  test('review retains the server reason without inferring new debts', () {
    final input = book()..['complete'] = false;
    input['reasons'] = ['departed'];
    input['active_batch']['status'] = 'review';
    input['active_batch']['review_reason'] = 'departed';
    input['active_batch']['remaining_transfers'] = [];
    final p = project(input, expenses());
    expect(p.reasons, ['departed']);
    expect(p.status, SettlementProjectionStatus.review);
    expect(p.transfers, isNull);
  });
}
