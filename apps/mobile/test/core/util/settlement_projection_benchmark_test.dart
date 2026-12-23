import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/models/trip_models.dart';

import 'settlement_projection_test.dart' show catalog, row;

int _medianMicros(void Function() run) {
  for (var i = 0; i < 4; i++) {
    run();
  }
  final samples = <int>[];
  for (var i = 0; i < 11; i++) {
    final watch = Stopwatch()..start();
    run();
    watch.stop();
    samples.add(watch.elapsedMicroseconds);
  }
  samples.sort();
  return samples[5];
}

void main() {
  for (final n in [5, 10, 20, 40]) {
    test('same 1000 clean expenses, $n members: preserves every net', () {
      final members = [
        for (var i = 0; i < n; i++)
          TripMember(
            id: 'm$i',
            name: 'same',
            role: 'member',
            status: 'accepted',
          ),
      ];
      final shares = {for (final member in members) member.id: 1000};
      final rows = [
        for (var i = 0; i < 1000; i++)
          SettlementExpenseRow.fromJson(
            row(shares, id: 'e$i', payer: 'm${i % 3}'),
          ),
      ];
      final expenses = rows.map((e) => e.expense).toList();
      SettlementProjection project() => SettlementProjection.fromExpenses(
        rows,
        baseCurrency: 'KRW',
        catalog: catalog,
      );

      final old = _medianMicros(
        () => buildSettlementTransfers(summarizeBalances(expenses, members)),
      );
      final current = _medianMicros(project);
      debugPrint('BENCH n=$n legacy_us=$old projection_us=$current');

      final result = project();
      expect(result.sharedTotalMinor, BigInt.from(n * 1000000));
      final remaining = {
        for (final b in summarizeBalances(expenses, members))
          b.userId: BigInt.from(b.net),
      };
      expect(
        result.balances.map((id, b) => MapEntry(id, b.netMinor)),
        remaining,
      );
      for (final t in result.transfers!) {
        remaining[t.fromUserId] = remaining[t.fromUserId]! + t.amountMinor;
        remaining[t.toUserId] = remaining[t.toUserId]! - t.amountMinor;
      }
      expect(remaining.values, everyElement(BigInt.zero));
    });
  }
}
