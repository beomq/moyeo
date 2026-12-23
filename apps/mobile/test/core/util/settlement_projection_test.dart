import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';

const codes = ['KRW', 'AAA', 'USD', 'KWD', 'BBB'];
final catalog = {
  for (final (i, code) in codes.indexed)
    code: CurrencyCatalogEntry(code: code, exponent: i, active: true),
};

bool canConfirm(SettlementExpenseRow entry) =>
    SettlementProjection.fromExpenses(
      [entry],
      baseCurrency: 'KRW',
      catalog: catalog,
    ).canConfirmDirectReceipt(entry);

SettlementProjection project(
  List<Map<String, dynamic>> rows, [
  String code = 'KRW',
]) => SettlementProjection.fromExpenses(
  rows.map(SettlementExpenseRow.fromJson),
  baseCurrency: code,
  catalog: catalog,
);

List<(String, String, String)> routes(SettlementProjection p) => [
  for (final t in p.transfers!) (t.fromUserId, t.toUserId, '${t.amountMinor}'),
];

int _participantNumber = 0;

Map<String, dynamic> row(
  Map<String, int> amounts, {
  String id = 'e',
  String payer = 'A',
  Set<String> received = const {},
  String currency = 'KRW',
  String kind = 'open',
}) {
  final total = amounts.values.fold(0, (a, b) => a + b);
  num display(int minor) => num.parse(
    MoneyMinor.format(
      BigInt.from(minor),
      exponent: catalog[currency]?.exponent ?? 0,
    ),
  );
  return {
    'id': id,
    'trip_id': 'trip',
    'title': 'Dinner',
    'created_by': 'writer',
    'paid_by': payer,
    'visibility': 'trip',
    'usage_type': 'shared',
    'expense_date': '2026-12-20',
    'currency': currency,
    'total_amount': display(total),
    'amount_base': display(total),
    'fx_rate': 1,
    'split_type': 'equal',
    'settlement_status':
        kind == 'direct' || kind == 'batch' ? 'settled' : 'unsplit',
    'settlement_kind': kind,
    'can_confirm_direct_receipt': false,
    'reasons': <String>[],
    'ledger': <String, dynamic>{
      'expense_id': id,
      'original_currency': currency,
      'original_amount_minor': '$total',
      'base_currency': currency,
      'base_amount_minor': '$total',
      'fx_kind': 'same_currency',
      'fx_to_base': '1',
      'confirmed_at': '2026-12-20T12:00:00Z',
    },
    'expense_participants': [
      for (final e in amounts.entries)
        <String, dynamic>{
          'id':
              '10000000-0000-4000-8000-${(++_participantNumber).toString().padLeft(12, '0')}',
          'expense_id': id,
          'user_id': e.key,
          'amount': display(e.value),
          'is_settled': received.contains(e.key),
          'settled_at':
              received.contains(e.key) ? '2026-12-21T01:00:00Z' : null,
        },
    ],
    'shares': [
      for (final e in amounts.entries)
        <String, dynamic>{
          'user_id': e.key,
          'amount_minor': '${e.value}',
          'is_settled': received.contains(e.key),
          'settled_at':
              received.contains(e.key) ? '2026-12-21T01:00:00Z' : null,
        },
    ],
  };
}

void main() {
  test('money-conservation: only C owes A after B pays', () {
    final input = row({'A': 10000, 'B': 10000, 'C': 10000}, received: {'B'});
    final result = project([input]);
    expect(routes(result), [('C', 'A', '10000')]);
    expect(result.balances['B']!.netMinor, BigInt.zero);
    expect(result.balances['A']!.netMinor, BigInt.from(10000));
    expect(result.sharedTotalMinor, BigInt.from(30000));
    expect(result.balances['B']!.owedMinor, BigInt.from(10000));
  });

  group('money-conservation', () {
    test('stored uneven shares above 2^53 override compatibility values', () {
      final r = row({'B': 1, 'A': 1});
      r['ledger']['original_amount_minor'] = '9007199254740996';
      r['ledger']['base_amount_minor'] = '9007199254740996';
      r['shares'][0]['amount_minor'] = '9007199254740993';
      r['shares'][1]['amount_minor'] = '3';
      r['total_amount'] = r['amount_base'] = 9007199254740996;
      r['expense_participants'][0]['amount'] = double.parse('9007199254740993');
      r['expense_participants'][1]['amount'] = 3;
      expect(r['expense_participants'][0]['amount'].toInt(), 9007199254740992);
      expect(routes(project([r])), [('B', 'A', '9007199254740993')]);
      r['expense_participants'][0]['amount'] = 1;
      expect(project([r]).transfers, isNull);
    });

    for (final kind in ['direct', 'batch']) {
      test('$kind closes without changing recorded spending or burden', () {
        final result = project([
          row(
            {'A': 10000, 'B': 10000, 'C': 10000},
            received: kind == 'direct' ? {'B', 'C'} : {},
            kind: kind,
          ),
        ]);
        expect(result.transfers, isEmpty);
        expect(result.sharedTotalMinor, BigInt.from(30000));
        expect(result.balances['A']!.paidMinor, BigInt.from(30000));
        expect(
          result.balances.values.map((b) => b.owedMinor),
          List.filled(3, BigInt.from(10000)),
        );
      });
    }

    test('canonical remainder belongs to first payer only at creation', () {
      const ids = ['C', 'B', 'A'];
      final amounts = MoneyMinor.equalSplit(BigInt.from(10000), ids);
      final p = project([row(amounts.map((k, v) => MapEntry(k, v.toInt())))]);
      expect(p.balances['A']!.owedMinor, BigInt.from(3334));
      expect(p.balances['A']!.netMinor, BigInt.from(6666));
      expect(routes(p), [('B', 'A', '3333'), ('C', 'A', '3333')]);
    });

    test('preserves USD 10.25, stored KRW 13330 and independent payer', () {
      final r = row({'C': 6665, 'B': 6665})..['currency'] = 'USD';
      r['total_amount'] = 10.25;
      r['fx_rate'] = 1300.5;
      r['ledger'].addAll(<String, dynamic>{
        'original_currency': 'USD',
        'original_amount_minor': '1025',
        'fx_kind': 'manual_actual',
        'fx_to_base': '1300.5',
      });
      final entry = SettlementExpenseRow.fromJson(r);
      expect(entry.ledger!.originalAmountMinor, BigInt.from(1025));
      expect(entry.ledger!.fx.rate, '1300.5');
      expect(entry.ledger!.confirmedAt, DateTime.utc(2026, 12, 20, 12));
      final p = project([r]);
      expect(p.sharedTotalMinor, BigInt.from(13330));
      expect(routes(p), [('B', 'A', '6665'), ('C', 'A', '6665')]);
    });

    for (final code in codes) {
      test('one $code minor survives even beside zero and self shares', () {
        final p = project([
          row({'A': 1, 'C': 0, 'B': 1}, currency: code),
        ], code);
        expect(p.exponent, codes.indexOf(code));
        expect(routes(p), [('B', 'A', '1')]);
      });
    }

    test('sorts both sides once by magnitude then ID despite input order', () {
      final inputs = [
        row({'D': 3, 'F': 7}, payer: 'Z'),
        row({'E': 6}, payer: 'B', id: '2'),
        row({'C': 6}, payer: 'A', id: '3'),
      ];
      for (final rows in [inputs, inputs.reversed.toList()]) {
        expect(routes(project(rows)), [
          ('F', 'Z', '7'),
          ('C', 'Z', '3'),
          ('C', 'A', '3'),
          ('E', 'A', '3'),
          ('E', 'B', '3'),
          ('D', 'B', '3'),
        ]);
      }
    });

    test('opposite open shares cancel without claiming direct payment', () {
      final p = project([
        row({'B': 8}),
        row({'A': 8}, payer: 'B', id: '2'),
      ]);
      expect(p.transfers, isEmpty);
      expect(p.sharedTotalMinor, BigInt.from(16));
    });

    test('only trip-visible shared personal payments enter balances', () {
      final p = project([
        row({'B': 5}),
        row({'B': 1}, id: '2')..['usage_type'] = 'individual',
        row({'B': 1}, id: '3')..['visibility'] = 'private',
        row({'B': 1}, id: '4')..['memo'] = '{"payerType":"shared"}',
        row({'B': 1}, id: '5')..['memo'] = '{"isDeposit":true}',
        row({'B': 1}, id: '6')..['memo'] = '{"paymentType":"private"}',
      ]);
      expect(routes(p), [('B', 'A', '5')]);
      expect(p.sharedTotalMinor, BigInt.from(5));
    });
  });

  group('reject-inconsistent', () {
    test('conflicting receipt time or server reason blocks proposal', () {
      final r = row({'B': 1, 'C': 2}, received: {'B'});
      r['shares'][0]['settled_at'] = null;
      expect(project([r]).status, SettlementProjectionStatus.review);
      expect(
        project([
          row({'B': 1})..['reasons'] = ['departed'],
        ]).reasons,
        contains('departed'),
      );
    });

    for (final amount in ['9', '11', null]) {
      test('wrong or missing minor $amount cannot become zero', () {
        final r = row({'B': 10});
        r['shares'][0]['amount_minor'] = amount;
        final result = project([r]);
        expect(result.status, SettlementProjectionStatus.review);
        expect(result.transfers, isNull);
      });
    }

    test('duplicate IDs, missing ledger, currency mix or ambiguous status', () {
      final duplicate = row({'B': 5, 'C': 5});
      duplicate['shares'][1]['user_id'] = 'B';
      for (final rows in [
        [duplicate],
        [
          row({'B': 5}),
          row({'C': 5}),
        ],
        [
          row({'B': 5})..['ledger'] = null,
        ],
        [
          row({'B': 5}, currency: 'USD'),
        ],
        [
          row({'B': 5}, currency: 'XYZ'),
        ],
        [
          row({'B': 5}, kind: 'review'),
        ],
        [
          row({'B': 5})
            ..['shares'] = []
            ..['memo'] = '{"splits":{"B":5}}',
        ],
      ]) {
        expect(project(rows).status, SettlementProjectionStatus.review);
      }
    });

    test('missing catalog never implies a default exponent', () {
      final result = SettlementProjection.fromExpenses(
        [
          SettlementExpenseRow.fromJson(row({'B': 7})),
        ],
        baseCurrency: 'KRW',
        catalog: const {},
      );
      expect(result.status, SettlementProjectionStatus.review);
      expect(result.exponent, isNull);
    });
  });
}
