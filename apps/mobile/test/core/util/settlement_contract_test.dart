import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';

import 'settlement_projection_test.dart' show catalog;
import 'settlement_snapshot_test.dart' as snap;
import 'settlement_wire_test.dart' show Json, id, reference, stamp, wire;

Json expense(int number, int participant) {
  final data = reference();
  data.addAll({
    'id': id(number),
    'place_id': null,
    'schedule_id': null,
    'memo': null,
    'receipt_id': null,
    'created_at': stamp,
    'updated_at': stamp,
    'settlement_status': 'unsettled',
  });
  data['ledger']['confirmed_by'] = id(1);
  data['ledger']['expense_id'] = id(number);
  data['expense_participants'][0].addAll({
    'expense_id': id(number),
    'id': id(participant),
  });
  return data;
}

Json payers(int count) => {
  ...snap.snapshot(),
  'public_count': count,
  'visible_count': count,
  'ledger_count': count,
  'shared_total_minor': '2',
  'confirmed_total_minor': '2',
  'balances': [
    for (var n = 1; n <= 3; n++)
      {
        'user_id': id(n),
        'paid_minor': n == 3 ? '0' : '1',
        'owed_minor': n == 3 ? '2' : '0',
        'net_minor': n == 3 ? '-2' : '1',
      },
  ],
};

void main() {
  Json twoShared() {
    return {
      ...payers(2),
      'base_currency': 'KRW',
      'exponent': 0,
      'balances': [
        {
          'user_id': id(1),
          'paid_minor': '2',
          'owed_minor': '0',
          'net_minor': '2',
        },
        {
          'user_id': id(2),
          'paid_minor': '0',
          'owed_minor': '2',
          'net_minor': '-2',
        },
      ],
    };
  }

  test('loaded detail gates actions but never replaces whole balances', () {
    final first = SettlementExpenseRow.fromJson(expense(3, 5));
    final last = SettlementExpenseRow.fromJson(expense(9, 6));
    final input = twoShared();
    final snapshot = SettlementSnapshot.fromJson(input);
    SettlementProjection read(List<SettlementExpenseRow> rows) =>
        SettlementProjection.fromSnapshot(
          snapshot,
          catalog: catalog,
          loadedRows: rows,
        );
    final partial = read([first]);
    expect(partial.transfers!.single.amountMinor, BigInt.two);
    expect(partial.canConfirmDirectReceipt(first), isTrue);
    expect(partial.canConfirmDirectReceipt(last), isFalse);
    final collision = SettlementExpenseRow.fromJson(expense(9, 5));
    final invalid = read([first, collision]);
    expect(invalid.transfers, isNull);
    expect(invalid.canConfirmDirectReceipt(first), isFalse);
    expect(invalid.canConfirmDirectReceipt(collision), isFalse);
    expect(read([first, last]).canConfirmDirectReceipt(last), isTrue);
  });

  test('confirmed spending must fit the remaining public rows', () {
    final first = SettlementExpenseRow.fromJson(expense(3, 5));
    final last = SettlementExpenseRow.fromJson(expense(9, 6));
    SettlementProjection reconcile(
      int count,
      int confirmed,
      List<SettlementExpenseRow> rows, {
      int privateCount = 0,
    }) => SettlementProjection.fromSnapshot(
      SettlementSnapshot.fromJson({
        ...twoShared(),
        'visible_count': count + privateCount,
        'public_count': count,
        'ledger_count': count,
        'confirmed_total_minor': '$confirmed',
      }),
      catalog: catalog,
      loadedRows: rows,
    );

    final personal =
        expense(11, 12)
          ..['usage_type'] = 'individual'
          ..['settlement_kind'] = 'not_required'
          ..['can_confirm_direct_receipt'] = false;
    final individual = SettlementExpenseRow.fromJson(personal);
    final hidden = SettlementExpenseRow.fromJson({
      ...personal,
      'visibility': 'private',
      'usage_type': 'private',
    });
    for (final valid in [
      reconcile(3, 3, [first, last]),
      reconcile(3, 3, [first, individual]),
      reconcile(3, 3, [first, last, individual]),
      reconcile(2, 2, [first, last, hidden], privateCount: 1),
    ]) {
      expect(valid.status, SettlementProjectionStatus.ready);
      expect(valid.sharedTotalMinor, BigInt.two);
      expect(valid.transfers!.single.amountMinor, BigInt.two);
      expect(valid.canConfirmDirectReceipt(first), isTrue);
    }
    for (final mismatch in [
      reconcile(2, 3, [first, last]),
      reconcile(2, 3, [first, last], privateCount: 1),
      reconcile(2, 3, [first]),
      reconcile(3, 2, [first, individual]),
      reconcile(3, 4, [first, last, individual]),
      reconcile(3, 4, [first, individual]),
    ]) {
      expect(mismatch.status, SettlementProjectionStatus.review);
      expect(mismatch.reasons, contains('inconsistent_totals'));
      expect(mismatch.transfers, isNull);
      expect(mismatch.canConfirmDirectReceipt(first), isFalse);
    }
    final legacy = SettlementExpenseRow.fromJson({...personal, 'ledger': null});
    expect(reconcile(3, 2, [first, last, legacy]).transfers, isNull);
    final zero = SettlementExpenseRow.fromJson(
      personal
        ..['total_amount'] = 0
        ..['amount_base'] = 0
        ..['ledger']['original_amount_minor'] = '0'
        ..['ledger']['base_amount_minor'] = '0'
        ..['shares'] = []
        ..['expense_participants'] = [],
    );
    expect(reconcile(3, 2, [first, last, zero]).transfers, hasLength(1));
    expect(reconcile(3, 3, [first, zero]).transfers, isNull);
  });

  for (final count in [3, 1001]) {
    test('last individual row cannot change net across $count expenses', () {
      final personal = [
        for (var i = 0; i < count - 2; i++)
          SettlementExpenseRow.fromJson(
            expense(i + 50, i + 10050)
              ..['usage_type'] = 'individual'
              ..['settlement_kind'] = 'not_required'
              ..['can_confirm_direct_receipt'] = false,
          ),
      ];
      final open = SettlementExpenseRow.fromJson(expense(9, 6));
      for (final received in [true, false]) {
        final first = SettlementExpenseRow.fromJson(wire(received: received));
        final expected = received ? 1 : 2;
        final rows = [first, open, ...personal];
        for (final loaded in [count - 1, count]) {
          SettlementProjection projectNet(int net) {
            final data =
                twoShared()
                  ..['public_count'] = count
                  ..['visible_count'] = count
                  ..['ledger_count'] = count
                  ..['confirmed_total_minor'] = '$count'
                  ..['balances'][0]['net_minor'] = '$net'
                  ..['balances'][1]['net_minor'] = '-$net';
            return SettlementProjection.fromSnapshot(
              SettlementSnapshot.fromJson(data),
              catalog: catalog,
              loadedRows: rows.take(loaded),
            );
          }

          final valid = projectNet(expected);
          expect(valid.transfers!.single.amountMinor, BigInt.from(expected));
          expect(rows.where(valid.canConfirmDirectReceipt), [first, open]);
          final wrong = projectNet(received ? 2 : 1);
          expect(wrong.status, SettlementProjectionStatus.review);
          expect(wrong.transfers, isNull);
          expect(rows.any(wrong.canConfirmDirectReceipt), isFalse);
        }
      }
    });
  }

  test('single unseen share adds all or none to the loaded net', () {
    final rows = [
      SettlementExpenseRow.fromJson(wire(received: true)),
      SettlementExpenseRow.fromJson(expense(9, 6)),
    ];
    SettlementProjection project(int net, int count, int confirmed) {
      final data =
          twoShared()
            ..['public_count'] = count
            ..['visible_count'] = count
            ..['ledger_count'] = count
            ..['shared_total_minor'] = '4'
            ..['confirmed_total_minor'] = '$confirmed'
            ..['balances'][0]['paid_minor'] = '4'
            ..['balances'][1]['owed_minor'] = '4'
            ..['balances'][0]['net_minor'] = '$net'
            ..['balances'][1]['net_minor'] = '${-net}';
      return SettlementProjection.fromSnapshot(
        SettlementSnapshot.fromJson(data),
        catalog: catalog,
        loadedRows: rows,
      );
    }

    // Two unseen shared receipts can split 2 into one open and one received.
    for (final (net, count) in [(1, 3), (3, 3), (2, 4)]) {
      final valid = project(net, count, 4);
      expect(valid.transfers!.single, (
        fromUserId: id(2),
        toUserId: id(1),
        amountMinor: BigInt.from(net),
      ));
      expect(rows.every(valid.canConfirmDirectReceipt), isTrue);
    }
    // Extra nonshared spending consumes the fourth slot.
    for (final wrong in [project(2, 3, 4), project(2, 4, 5)]) {
      expect(wrong.status, SettlementProjectionStatus.review);
      expect(wrong.reasons, contains('inconsistent_totals'));
      expect(wrong.transfers, isNull);
      expect(rows.any(wrong.canConfirmDirectReceipt), isFalse);
    }
  });

  test('single unseen receipt checks each new debtor independently', () {
    final open = SettlementExpenseRow.fromJson(wire());
    // Payer 2 owes itself 1; user 1 owes 2, user 7 owes 3, user 8 owes 0.
    // Only user 1 is pending, reversing the loaded one-unit transfer.
    final data = {
      ...twoShared(),
      'shared_total_minor': '7',
      'confirmed_total_minor': '7',
      'balances': [
        for (final (user, paid, owed, net) in [
          (1, 1, 2, -1),
          (2, 6, 2, 1),
          (7, 0, 3, 0),
          (8, 0, 0, 0),
        ])
          {
            'user_id': id(user),
            'paid_minor': '$paid',
            'owed_minor': '$owed',
            'net_minor': '$net',
          },
      ],
    };
    SettlementProjection project() => SettlementProjection.fromSnapshot(
      SettlementSnapshot.fromJson(data),
      catalog: catalog,
      loadedRows: [open],
    );
    expect(project().transfers!.single, (
      fromUserId: id(1),
      toUserId: id(2),
      amountMinor: BigInt.one,
    ));
    data['balances'][1]['net_minor'] = '2';
    data['balances'][2]['net_minor'] = '-1';
    final wrong = project();
    expect(wrong.status, SettlementProjectionStatus.review);
    expect(wrong.transfers, isNull);
    expect(wrong.canConfirmDirectReceipt(open), isFalse);
  });

  for (final newPayer in [true, false]) {
    final role = newPayer ? 'payer' : 'debtor';
    test('unseen shared amount must belong to the remaining $role', () {
      final direct = SettlementExpenseRow.fromJson(wire(received: true));
      final input = twoShared();
      final balances = input['balances'] as List<Json>;
      balances[newPayer ? 0 : 1][newPayer ? 'paid_minor' : 'owed_minor'] = '1';
      balances.add(<String, String>{
        'user_id': id(7),
        'paid_minor': newPayer ? '1' : '0',
        'owed_minor': newPayer ? '0' : '1',
        'net_minor': '0',
      });
      balances[0]['net_minor'] = '1';
      balances[1]['net_minor'] = '-1';
      SettlementProjection partial() => SettlementProjection.fromSnapshot(
        SettlementSnapshot.fromJson(input),
        catalog: catalog,
        loadedRows: [direct],
      );

      // Without the direct receipt, either expense could still be open.
      expect(snap.project(input).transfers!.single.amountMinor, BigInt.one);
      final wrong = partial();
      expect(wrong.status, SettlementProjectionStatus.review);
      expect(wrong.transfers, isNull);
      expect(wrong.canConfirmDirectReceipt(direct), isFalse);
      balances[newPayer ? 0 : 1]['net_minor'] = '0';
      balances[2]['net_minor'] = newPayer ? '1' : '-1';
      final valid = partial();
      expect(valid.transfers!.single, (
        fromUserId: id(newPayer ? 2 : 7),
        toUserId: id(newPayer ? 7 : 1),
        amountMinor: BigInt.one,
      ));
      expect(valid.canConfirmDirectReceipt(direct), isTrue);
      input['active_batch'] = {'id': id(10)};
      final waiting = partial();
      expect(waiting.status, SettlementProjectionStatus.activeBatch);
      expect(waiting.transfers, isNull);
      expect(waiting.canConfirmDirectReceipt(direct), isFalse);
    });
  }

  test('unseen reverse shares can offset or reverse the loaded net', () {
    final open = SettlementExpenseRow.fromJson(wire());
    final data =
        twoShared()
          ..['public_count'] = 3
          ..['visible_count'] = 3
          ..['ledger_count'] = 3
          ..['shared_total_minor'] = '3'
          ..['confirmed_total_minor'] = '3'
          ..['balances'][0]['paid_minor'] = '1'
          ..['balances'][0]['owed_minor'] = '2'
          ..['balances'][1]['owed_minor'] = '1'
          ..['balances'][1]['paid_minor'] = '2';
    for (final net in [-1, 0, 1, -2]) {
      data['balances'][0]['net_minor'] = '$net';
      data['balances'][1]['net_minor'] = '${-net}';
      final result = SettlementProjection.fromSnapshot(
        SettlementSnapshot.fromJson(data),
        catalog: catalog,
        loadedRows: [open],
      );
      if (net == -2) {
        expect(result.status, SettlementProjectionStatus.review);
        expect(result.transfers, isNull);
      } else {
        expect(result.balances[id(1)]!.netMinor, BigInt.from(net));
        expect(result.transfers, hasLength(net.abs()));
      }
    }
  });

  test('catalog and snapshot mismatches block loaded receipts', () {
    final first = SettlementExpenseRow.fromJson(expense(3, 5));
    final last = SettlementExpenseRow.fromJson(expense(9, 6));
    final input = twoShared();
    final snapshot = SettlementSnapshot.fromJson(input);
    CurrencyCatalogEntry entry(String code, int scale, {bool active = true}) =>
        CurrencyCatalogEntry(code: code, exponent: scale, active: active);
    for (final rates in [
      <String, CurrencyCatalogEntry>{},
      {...catalog}..remove('USD'),
      {...catalog, 'USD': entry('USD', 0)},
      {...catalog, 'KRW': entry('KRW', 2)},
      {...catalog, 'USD': entry('USD', 2, active: false)},
    ]) {
      final result = SettlementProjection.fromSnapshot(
        snapshot,
        catalog: rates,
        loadedRows: [first],
      );
      expect(result.transfers, isNull);
      expect(result.canConfirmDirectReceipt(first), isFalse);
    }
    for (final change in [
      {
        'complete': false,
        'reasons': ['stale'],
      },
      {
        'active_batch': {'id': id(10)},
      },
      {'ledger_count': 1},
      {'balances': payers(2)['balances']},
    ]) {
      final result = SettlementProjection.fromSnapshot(
        SettlementSnapshot.fromJson({...input, ...change}),
        catalog: catalog,
        loadedRows: [first, last],
      );
      expect(result.transfers, isNull);
      expect(result.canConfirmDirectReceipt(first), isFalse);
    }
  });

  test('positive nonshared spending needs its own public row', () {
    SettlementProjection result(int count) =>
        snap.project(payers(count)..['confirmed_total_minor'] = '3');
    expect(result(3).transfers, hasLength(2));
    expect(result(2).status, SettlementProjectionStatus.review);
    expect(result(2).transfers, isNull);
  });

  test('zero principal and zero shares are recorded, not receipts', () {
    final data =
        wire()
          ..['total_amount'] = 0
          ..['amount_base'] = 0
          ..['ledger']['original_amount_minor'] = '0'
          ..['ledger']['base_amount_minor'] = '0'
          ..['shares'][0]['amount_minor'] = '0'
          ..['expense_participants'][0]['amount'] = 0
          ..['settlement_kind'] = 'not_required';
    final row = SettlementExpenseRow.fromJson(data);
    final result = SettlementProjection.fromExpenses(
      [row],
      baseCurrency: 'KRW',
      catalog: catalog,
    );
    expect(result.transfers, isEmpty);
    expect(result.balances[id(2)]!.owedMinor, BigInt.zero);
    expect(result.canConfirmDirectReceipt(row), isFalse);
  });

  for (final (name, data) in [
    ('reused participant', [expense(3, 5), expense(9, 5)]),
    ('original scale', [expense(3, 5)..['total_amount'] = 1.0]),
    ('base scale', [expense(3, 5)..['amount_base'] = 0.01]),
    (
      'participant scale',
      [wire()..['expense_participants'][0]['amount'] = 0.01],
    ),
    (
      'all KRW scales',
      [
        wire()
          ..['total_amount'] = 0.01
          ..['amount_base'] = 0.01
          ..['expense_participants'][0]['amount'] = 0.01,
      ],
    ),
    ('missing reasons', [wire()..remove('reasons')]),
  ]) {
    test('reject-inconsistent $name', () {
      final rows = [
        for (final r in data)
          SettlementExpenseRow.fromJson(jsonDecode(jsonEncode(r)) as Json),
      ];
      final result = SettlementProjection.fromExpenses(
        rows,
        baseCurrency: 'KRW',
        catalog: catalog,
      );
      expect(
        (
          result.status,
          result.transfers,
          rows.any(result.canConfirmDirectReceipt),
        ),
        (SettlementProjectionStatus.review, null, false),
      );
    });
  }
  test('same user on two independent expenses is valid', () {
    final rows =
        [
          expense(3, 5),
          expense(9, 6),
        ].map(SettlementExpenseRow.fromJson).toList();
    final result = SettlementProjection.fromExpenses(
      rows,
      baseCurrency: 'KRW',
      catalog: catalog,
    );
    expect(result.transfers!.single.amountMinor, BigInt.two);
    expect(rows.every(result.canConfirmDirectReceipt), isTrue);
    expect(rows.first.participants[id(2)]!.id, id(5));
    expect(
      result.canConfirmDirectReceipt(
        SettlementExpenseRow.fromJson(expense(3, 5)),
      ),
      isFalse,
    );
    expect(snap.project(payers(2)).transfers, hasLength(2));
  });
  const user = 'a0000000-0000-4000-8000-000000000001';
  for (final (name, data) in [
    ('positive payer count', payers(1)),
    ('ledger count', payers(2)..['ledger_count'] = 1),
    ('currency shape', payers(2)..['base_currency'] = '???'),
    (
      'alias',
      snap.snapshot()
        ..['balances'][0]['user_id'] = user
        ..['balances'][1]['user_id'] = user.toUpperCase(),
    ),
  ]) {
    test('reject-inconsistent $name', () {
      final result = snap.project(data);
      expect(
        (result.status, result.transfers),
        (SettlementProjectionStatus.review, null),
      );
    });
  }
}
