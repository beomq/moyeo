import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';

import 'settlement_projection_test.dart' show canConfirm, project, row;
import 'settlement_snapshot_test.dart' as wire;

typedef Json = Map<String, dynamic>;

Json open() =>
    row({'B': 1})
      ..['settlement_status'] = 'unsettled'
      ..['can_confirm_direct_receipt'] = true;

Json direct() =>
    row({'B': 1}, kind: 'direct', received: {'B'})
      ..['settlement_status'] = 'settled'
      ..['can_confirm_direct_receipt'] = true;

Json foreign(Object rate) {
  final input =
      open()
        ..['currency'] = 'USD'
        ..['total_amount'] = 10000000
        ..['fx_rate'] = num.tryParse(rate.toString()) ?? 0.0000001;
  input['ledger'].addAll(<String, dynamic>{
    'original_currency': 'USD',
    'original_amount_minor': '1000000000',
    'fx_kind': 'manual_actual',
    'confirmed_by': 'writer',
    'fx_to_base': rate,
  });
  return input;
}

Json emptyTrip() =>
    wire.snapshot()
      ..['public_count'] = 0
      ..['visible_count'] = 0
      ..['ledger_count'] = 0
      ..['confirmed_total_minor'] = '0'
      ..['shared_total_minor'] = '0'
      ..['balances'] = [];

void main() {
  group('decimal FX', () {
    for (final (input, decimal) in [
      (jsonDecode('0.000000100000'), '0.0000001'),
      (jsonDecode('0.000000123456'), '0.000000123456'),
      (jsonDecode('0.000000000001'), '0.000000000001'),
      ('0.000000100000', '0.000000100000'),
      ('9007199254740993.123456789123', '9007199254740993.123456789123'),
    ]) {
      test('preserves $decimal without recomputing ledger', () {
        final data = foreign(input);
        final entry = SettlementExpenseRow.fromJson(data);
        expect(entry.ledger!.fx.rate, decimal);
        expect(project([data]).transfers!.single.amountMinor, BigInt.one);
      });
    }
    test('scientific text, non-finite and non-positive are not decimal FX', () {
      for (final bad in [
        '1e-7',
        '0E3',
        double.nan,
        double.infinity,
        -1e-7,
        0,
      ]) {
        expect(
          () => SettlementExpenseRow.fromJson(foreign(bad)),
          throwsFormatException,
        );
      }
    });
  });

  group('zero public rows', () {
    final impossible =
        wire.snapshot()
          ..['public_count'] = 0
          ..['visible_count'] = 0
          ..['ledger_count'] = 0;
    for (final (name, data) in [
      ('balanced positive net', impossible),
      ('confirmed only', emptyTrip()..['confirmed_total_minor'] = '1'),
      (
        'orphan zero balances',
        emptyTrip()
          ..['balances'] = [
            {
              'user_id': wire.payer,
              'paid_minor': '0',
              'owed_minor': '0',
              'net_minor': '0',
            },
          ],
      ),
    ]) {
      test('rejects $name', () {
        final result = wire.project(data);
        expect(result.status, SettlementProjectionStatus.review);
        expect(result.transfers, isNull);
      });
    }
    test('empty, private-only and public nonshared are not false errors', () {
      for (final input in [
        emptyTrip(),
        emptyTrip()..['visible_count'] = 1,
        emptyTrip()
          ..['visible_count'] = 1
          ..['public_count'] = 1
          ..['ledger_count'] = 1
          ..['confirmed_total_minor'] = '9223372036854775807',
      ]) {
        expect(wire.project(input).transfers, isEmpty);
      }
    });
  });

  group('reject-inconsistent row and receipt', () {
    final mismatch = open()..['currency'] = 'USD';
    mismatch['ledger']['original_currency'] = 'USD';
    final reverse = open();
    reverse['ledger']['fx_kind'] = 'manual_actual';
    final duplicate = row({'B': 1, 'C': 2})
      ..['can_confirm_direct_receipt'] = true;
    duplicate['shares'][1]['user_id'] = 'B';
    final missing = open();
    missing['shares'][0]['amount_minor'] = null;
    final stale = open();
    stale['shares'][0]['settled_at'] = '2026-12-20T09:00:00Z';
    final under = open();
    under['shares'][0]['amount_minor'] = '0';
    final huge = open();
    huge['ledger']['base_amount_minor'] = '9223372036854775807';
    huge['ledger']['original_amount_minor'] = '9223372036854775807';
    huge['shares'][0]['amount_minor'] = '9223372036854775806';
    final changed = open();
    changed['ledger']['original_amount_minor'] = '2';
    final conflict = direct();
    conflict['expense_participants'][0]['is_settled'] = false;
    for (final (name, input) in [
      ('empty payer', open()..['paid_by'] = ''),
      ('blank payer', open()..['paid_by'] = '  '),
      (
        'empty expense ID',
        row({'B': 1}, id: '')..['can_confirm_direct_receipt'] = true,
      ),
      ('unknown usage', open()..['usage_type'] = 'oops'),
      ('same FX across currencies', mismatch),
      ('foreign FX inside currency', reverse),
      ('same FX inconsistent principal', changed),
      ('settled parent with debt', open()..['settlement_status'] = 'settled'),
      ('invalid parent', open()..['settlement_status'] = 'pending'),
      ('direct parent still open', direct()..['settlement_status'] = 'unsplit'),
      (
        'direct missing receipt',
        open()
          ..['settlement_kind'] = 'direct'
          ..['settlement_status'] = 'settled',
      ),
      (
        'open without debt',
        direct()
          ..['settlement_kind'] = 'open'
          ..['settlement_status'] = 'unsplit',
      ),
      ('self only open', row({'A': 1})..['can_confirm_direct_receipt'] = true),
      ('unnecessary with debt', open()..['settlement_kind'] = 'not_required'),
      ('missing shares', open()..['shares'] = []),
      ('missing participants', open()..['expense_participants'] = []),
      ('duplicate shares', duplicate),
      ('missing minor', missing),
      ('spurious timestamp', stale),
      ('participant flag disagrees', conflict),
      ('zero instead of one', under),
      ('single missing minor near bigint max', huge),
    ]) {
      test(name, () {
        final result = project([input]);
        expect(
          (
            result.status,
            result.transfers,
            canConfirm(SettlementExpenseRow.fromJson(input)),
          ),
          (SettlementProjectionStatus.review, null, false),
        );
      });
    }
  });

  test('server grant only applies to valid open and direct rows', () {
    for (final input in [open(), direct()]) {
      expect(canConfirm(SettlementExpenseRow.fromJson(input)), isTrue);
      input['can_confirm_direct_receipt'] = false;
      expect(canConfirm(SettlementExpenseRow.fromJson(input)), isFalse);
    }
  });

  test(
    'private, common, self only and batch remain readable without receipt',
    () {
      for (final input in [
        open()
          ..['visibility'] = 'private'
          ..['usage_type'] = 'private'
          ..['ledger'] = null
          ..['shares'] = []
          ..['settlement_kind'] = 'not_required',
        open()
          ..['memo'] = '{"paymentType":"common"}'
          ..['settlement_kind'] = 'not_required',
        row({'A': 1, 'B': 0}, kind: 'not_required')
          ..['settlement_status'] = 'unsplit',
        open()
          ..['settlement_kind'] = 'batch'
          ..['settlement_status'] = 'settled',
      ]) {
        expect(canConfirm(SettlementExpenseRow.fromJson(input)), isFalse);
        expect(project([input]).transfers, isEmpty);
      }
    },
  );

  test('legacy missing ledger keeps display data, not actionable', () {
    final input =
        open()
          ..['ledger'] = null
          ..['settlement_kind'] = 'review'
          ..['shares'] = [];
    final entry = SettlementExpenseRow.fromJson(input);
    expect(entry.expense.title, 'Dinner');
    expect(canConfirm(entry), isFalse);
    expect(project([input]).transfers, isNull);
  });
}
