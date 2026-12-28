import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';

import 'settlement_projection_test.dart' show canConfirm, project, row;

typedef Json = Map<String, dynamic>;
final parse = SettlementExpenseRow.fromJson;
String id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
const stamp = '2026-12-19T00:00:00.123456Z';

Json wire({bool received = false, bool pair = false}) {
  final input = row(
    {id(2): 1, if (pair) id(7): 2},
    payer: id(1),
    id: id(3),
    kind: received ? 'direct' : 'open',
    received: {if (received) id(2)},
  );
  final data = jsonDecode(jsonEncode(input)) as Json;
  data['trip_id'] = id(4);
  data['created_by'] = id(1);
  data['can_confirm_direct_receipt'] = true;
  data['reasons'] = [];
  data['ledger']['fx_to_base'] = '1.000000000000';
  for (var i = 0; i < data['shares'].length; i++) {
    data['expense_participants'][i].addAll({
      'id': id(5 + i),
      'expense_id': id(3),
      'settled_at': received ? stamp : null,
    });
    data['shares'][i]['settled_at'] = received ? stamp : null;
  }
  return data;
}

Json reference() {
  final data =
      wire()
        ..['currency'] = 'USD'
        ..['total_amount'] = 0.01
        ..['fx_rate'] = 100;
  data['ledger'].addAll({
    'original_currency': 'USD',
    'fx_kind': 'reference',
    'fx_to_base': '100.000000000000',
    'provider': 'bank',
    'rate_date': '2026-12-19',
    'quoted_at': stamp,
    'fetched_at': stamp,
  });
  return data;
}

void blocked(Json input) {
  final data = jsonDecode(jsonEncode(input)) as Json;
  late SettlementExpenseRow entry;
  try {
    entry = parse(data);
  } on FormatException {
    return; // malformed wire; no row exists on which to offer an action
  }
  final result = project([data]);
  expect(
    (result.status, result.transfers, canConfirm(entry)),
    (SettlementProjectionStatus.review, null, false),
  );
}

void main() {
  group('participant wire', () {
    test('rounded JSON mirror never replaces a large ledger integer', () {
      final data = wire();
      const minor = '9007199254740993';
      final mirror = jsonDecode('$minor.0000');
      data['amount_base'] = data['total_amount'] = mirror;
      data['ledger']['base_amount_minor'] = minor;
      data['ledger']['original_amount_minor'] = minor;
      data['expense_participants'][0]['amount'] = mirror;
      data['shares'][0]['amount_minor'] = minor;
      final transfer = project([data]).transfers!.single;
      expect(transfer.amountMinor, BigInt.parse(minor));
    });
    test('private and legacy without ledger remain readable', () {
      final data =
          wire()
            ..['ledger'] = null
            ..['shares'] = []
            ..['settlement_kind'] = 'review';
      expect(parse(data).expense.id, id(3));
      expect(project([data]).status, SettlementProjectionStatus.review);
      data['visibility'] = 'private';
      data['usage_type'] = 'individual';
      data['expense_participants'] = [];
      data['settlement_kind'] = 'not_required';
      expect(project([data]).transfers, isEmpty);
    });
    test('batch with no synthetic receipt is not re-matched', () {
      final data =
          wire()
            ..['settlement_kind'] = 'batch'
            ..['settlement_status'] = 'settled';
      expect(canConfirm(parse(data)), isFalse);
      expect(project([data]).transfers, isEmpty);
    });
    test('conflicting original mirror cannot authorize a receipt', () {
      blocked(wire()..['total_amount'] = 2);
    });
    test('reference with conflicting rate mirror is not actionable', () {
      blocked(reference()..['fx_rate'] = 7);
    });
    for (final (key, value) in <(String, Object?)>[
      ('expense_id', id(9)),
      ('id', 'bad-id'),
      ('id', null),
      ('user_id', id(9)),
      ('user_id', 42),
      ('is_settled', 'false'),
      ('is_settled', null),
      ('settled_at', stamp),
      ('amount', -1),
      ('amount', 2),
      ('amount', '1'),
      ('amount', null),
      ('amount_minor', '2'),
    ]) {
      test('rejects $key=$value', () {
        final data = wire();
        data['expense_participants'][0][key] = value;
        blocked(data);
      });
    }
    for (final field in [
      'id',
      'expense_id',
      'is_settled',
      'settled_at',
      'amount',
      'user_id',
    ]) {
      test('requires participant $field', () {
        final data = wire();
        data['expense_participants'][0].remove(field);
        blocked(data);
      });
    }
    test('rejects duplicate participant IDs for distinct users', () {
      final data = wire(pair: true);
      data['expense_participants'][1]['id'] = id(5);
      blocked(data);
    });
    test('rejects swapped amounts even when gross still matches', () {
      final data = wire(pair: true);
      data['expense_participants'][0]['amount'] = 2;
      data['expense_participants'][1]['amount'] = 1;
      blocked(data);
    });
    test('matches by party rather than array position', () {
      final data = wire(pair: true);
      data['shares'] = data['shares'].reversed.toList();
      final result = project([data]);
      expect(result.balances[id(7)]!.netMinor, -BigInt.two);
      expect(canConfirm(parse(data)), isTrue);
    });
    test('nonzero exponent and zero remain valid', () {
      final data = wire(pair: true);
      data['currency'] = 'KWD';
      data['ledger']['base_currency'] = 'KWD';
      data['ledger']['original_currency'] = 'KWD';
      data['ledger']['base_amount_minor'] = '1';
      data['ledger']['original_amount_minor'] = '1';
      data['total_amount'] = data['amount_base'] = 0.001;
      data['expense_participants'][0]['amount'] = 0.001;
      data['expense_participants'][1]['amount'] = 0;
      data['shares'][1]['amount_minor'] = '0';
      expect(project([data], 'KWD').transfers!.single.amountMinor, BigInt.one);
    });
  });

  group('receipt instant', () {
    test('same instant across offsets is valid', () {
      final data = wire(received: true);
      data['expense_participants'][0]['settled_at'] =
          '2026-12-19T09:00:00.123456+09:00';
      expect(canConfirm(parse(data)), isTrue);
      expect(project([data]).transfers, isEmpty);
    });
    test('different microsecond is not the same receipt', () {
      final data = wire(received: true);
      data['expense_participants'][0]['settled_at'] =
          '2026-12-19T00:00:00.123457Z';
      blocked(data);
    });
    for (final value in [
      null,
      '2026-02-30T01:00:00Z',
      '2025-02-29T00:00:00Z',
      '2026-12-20T24:00:00Z',
      '2026-12-20T01:60:00Z',
      '2026-12-20T01:00:60Z',
      '2026-12-20T01:00:00+01:60',
      '2026-12-20T01:00:00+25:00',
      '2026-12-20T00:00:00',
      '2026-12-20',
      '2026-12-20T00:00:00.1234567Z',
    ]) {
      test('rejects invalid instant $value even if both match', () {
        final data = wire(received: true);
        data['shares'][0]['settled_at'] = value;
        data['expense_participants'][0]['settled_at'] = value;
        blocked(data);
      });
    }
    test('share timestamp key is required even for open rows', () {
      final data = wire();
      data['shares'][0].remove('settled_at');
      blocked(data);
    });
  });

  group('wire provenance', () {
    test('keeps the exact confirmation instant after profile deletion', () {
      final data = reference();
      data['ledger']['confirmed_by'] = null;
      data['ledger']['confirmed_at'] = '2026-12-20T01:02:03.456789+09:00';

      final ledger = parse(data).ledger!;
      expect(ledger.confirmedBy, isNull);
      expect(
        ledger.confirmedAt,
        DateTime.utc(2026, 12, 19, 16, 2, 3, 456, 789),
      );
    });

    for (final (rate, trip, message) in [
      (0, ' ', 'Invalid numeric FX rate'),
      ('bad', ' ', 'Expected nonempty string'),
      ('bad', id(4), 'Missing expense_id'),
    ]) {
      test('when both expense IDs are null reports $message first', () {
        final data =
            wire()
              ..['id'] = null
              ..['trip_id'] = trip;
        data['ledger']['expense_id'] = null;
        data['ledger']['fx_to_base'] = rate;

        expect(
          () => parse(data),
          throwsA(
            isA<FormatException>().having((e) => e.message, 'message', message),
          ),
        );
      });
    }

    test('valid reference and leap day preserve provider and exact rate', () {
      final data = reference();
      data['ledger']['rate_date'] = '2024-02-29';
      final entry = parse(data);
      expect(entry.ledger!.fx.provider, 'bank');
      expect(entry.ledger!.fx.rate, '100.000000000000');
      expect(project([data]).transfers!.single.amountMinor, BigInt.one);
    });
    for (final (key, value) in <(String, Object?)>[
      ('provider', ''),
      ('provider', '  '),
      ('provider', false),
      ('provider', {}),
      ('rate_date', '2026-02-30'),
      ('quoted_at', '2026-02-30T01:00:00Z'),
      ('fetched_at', '2026-12-20'),
      ('confirmed_at', '2026-12-32T00:00:00Z'),
      ('confirmed_at', null),
      ('confirmed_by', {}),
      ('confirmed_by', ''),
      ('original_currency', 123),
      ('fx_kind', 'synthetic'),
      ('fx_kind', {}),
      ('fx_to_base', {'value': '1'}),
      ('base_currency', ''),
      ('trip_id', id(9)),
    ]) {
      test('rejects $key=$value', () {
        final data = reference();
        data['ledger'][key] = value;
        blocked(data);
      });
    }
  });
}
