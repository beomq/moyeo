import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';

const large = '9007199254740993';
const payer = 'a0000000-0000-4000-8000-000000000001';
const debtor = 'b0000000-0000-4000-8000-000000000002';
Map<String, dynamic> snapshot() => {
  'revision': large,
  'viewer_revision': '42',
  'base_currency': 'KWD',
  'exponent': 3,
  'public_count': 1001,
  'visible_count': 1002,
  'ledger_count': 1001,
  'confirmed_total_minor': '9007199254740994',
  'shared_total_minor': large,
  'complete': true,
  'reasons': <String>[],
  'active_batch': null,
  'balances': [
    {
      'user_id': payer,
      'net_minor': large,
      'paid_minor': large,
      'owed_minor': '0',
    },
    {
      'user_id': debtor,
      'net_minor': '-$large',
      'paid_minor': '0',
      'owed_minor': large,
    },
  ],
};

SettlementProjection project(Map<String, dynamic> json) =>
    SettlementProjection.fromSnapshot(SettlementSnapshot.fromJson(json));

void main() {
  test('money-conservation: whole snapshot >2^53 without any visible page', () {
    final data = SettlementSnapshot.fromJson(snapshot());
    expect(data.revision, BigInt.parse(large));
    expect(data.viewerRevision, BigInt.from(42));
    expect(data.visibleCount, 1002);
    expect(data.confirmedTotalMinor, BigInt.parse('9007199254740994'));
    final result = SettlementProjection.fromSnapshot(data);
    expect(result.transfers!.single.amountMinor, BigInt.parse(large));
    expect(result.exponent, 3);
    expect(result.baseCurrency, 'KWD');
  });

  test('money-conservation: paid/owed stay gross when residual is smaller', () {
    final data = snapshot();
    data['balances'][0]['net_minor'] = '1';
    data['balances'][1]['net_minor'] = '-1';
    final result = project(data);
    expect(result.transfers!.single.amountMinor, BigInt.one);
    expect(result.balances[debtor]!.owedMinor, BigInt.parse(large));
  });

  test('active batch prevents rematching even with nonzero balances', () {
    final result = project(snapshot()..['active_batch'] = {'id': 'batch'});
    expect(result.status, SettlementProjectionStatus.activeBatch);
    expect(result.transfers, isNull);
  });

  group('reject-inconsistent', () {
    test('incomplete, unbalanced and duplicate rows are not empty success', () {
      final duplicate = snapshot();
      duplicate['balances'][1]['user_id'] = payer;
      final unbalanced = snapshot();
      unbalanced['balances'][0]['net_minor'] = '2';
      for (final data in [
        duplicate,
        unbalanced,
        snapshot()..['complete'] = false,
        snapshot()..['reasons'] = ['departed'],
        snapshot()..['ledger_count'] = 1000,
        snapshot()..['shared_total_minor'] = '3',
      ]) {
        final result = project(data);
        expect(result.status, SettlementProjectionStatus.review);
        expect(result.transfers, isNull);
      }
    });
    test('lossy numbers and malformed wire amounts fail parsing', () {
      for (final value in [null, 1.5, 1, '1e5', '0xA', '-1', '']) {
        expect(
          () => project(snapshot()..['shared_total_minor'] = value),
          throwsFormatException,
        );
      }
    });
  });
}
