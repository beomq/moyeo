import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';

const _participantCounts = [5, 10, 20, 40];
const _expenseCount = 1000;
const _warmups = 4;
const _samples = 11;

void main() {
  group('settlement numerical baseline', () {
    for (final n in _participantCounts) {
      test('$n participants x $_expenseCount expenses', () {
        final members = [for (var i = 0; i < n; i++) _member('m$i')];
        final expenses = [
          for (var i = 0; i < _expenseCount; i++)
            // Amount is a multiple of n so every equal share is an exact
            // integer: the clean-input result must be exact.
            _expense(
              id: 'e$i',
              paidBy: 'm${(i * 7) % n}',
              amount: (n * (100 + i % 13)).toDouble(),
              memberIds: [for (final m in members) m.id],
            ),
        ];

        List<SettlementTransfer> run() =>
            buildSettlementTransfers(summarizeBalances(expenses, members));

        for (var i = 0; i < _warmups; i++) {
          run();
        }
        final micros = <int>[];
        var transfers = <SettlementTransfer>[];
        for (var i = 0; i < _samples; i++) {
          final sw = Stopwatch()..start();
          transfers = run();
          sw.stop();
          micros.add(sw.elapsedMicroseconds);
        }
        expect(micros, hasLength(_samples));

        // Valid-amount checks on clean input.
        final balances = summarizeBalances(expenses, members);
        expect(
          balances.fold<double>(0, (s, b) => s + b.net).abs(),
          lessThan(1e-6),
        );
        final totalPaid = balances.fold<double>(0, (s, b) => s + b.paid);
        expect(totalPaid, calculateSettlementTotal(expenses));
        expect(transfers.every((t) => t.amount > 0), isTrue);
        expect(transfers.every((t) => t.fromUserId != t.toUserId), isTrue);
        final remaining = {for (final b in balances) b.userId: b.net};
        for (final t in transfers) {
          remaining[t.fromUserId] = remaining[t.fromUserId]! + t.amount;
          remaining[t.toUserId] = remaining[t.toUserId]! - t.amount;
        }
        expect(
          remaining.values.every((v) => v.abs() < 0.01),
          isTrue,
          reason: 'transfers must clear every balance on clean input',
        );
        expect(transfers.length, lessThan(n));

        final sorted = [...micros]..sort();
        // ignore: avoid_print
        print(
          'BASELINE n=$n expenses=$_expenseCount warmups=$_warmups '
          'samples=${micros.length} '
          'min_us=${sorted.first} median_us=${sorted[_samples ~/ 2]} '
          'max_us=${sorted.last} transfers=${transfers.length}',
        );
      });
    }
  });

  group('pre-fix behaviour log (observation only, no assertions on bugs)', () {
    final members = [_member('A'), _member('B'), _member('C')];
    const ids = ['A', 'B', 'C'];

    String describe(List<Expense> expenses, List<TripMember> members) {
      final balances = summarizeBalances(expenses, members);
      final transfers = buildSettlementTransfers(balances);
      final e = expenses.single;
      return 'nets=${{for (final b in balances) b.userId: b.net}} '
          'transfers=${[for (final t in transfers) '${t.fromUserId}->${t.toUserId}:${t.amount}']} '
          'shares=${calculateExpenseSplits(expense: e, members: members).splits} '
          'personal=${{for (final m in members) m.id: calculatePersonalBurden(expense: e, userId: m.id)}} '
          'fullySettled=${isExpenseFullySettled(e, members)}';
    }

    test('KRW 30000 by A for A/B/C across receipt states', () {
      final cases = <String, Expense>{
        '1 no receipts': _expense(
          id: 'e',
          paidBy: 'A',
          amount: 30000,
          memberIds: ids,
        ),
        '2 B only true': _expense(
          id: 'e',
          paidBy: 'A',
          amount: 30000,
          memberIds: ids,
          settledSplits: {'B': true},
        ),
        '3 B+C true, settled': _expense(
          id: 'e',
          paidBy: 'A',
          amount: 30000,
          memberIds: ids,
          settledSplits: {'B': true, 'C': true},
          settlementStatus: 'settled',
        ),
      };
      for (final entry in cases.entries) {
        final shares =
            calculateExpenseSplits(
              expense: entry.value,
              members: members,
            ).splits;
        expect(shares.values.fold<double>(0, (s, v) => s + v), 30000);
        // ignore: avoid_print
        print('OBS KRW ${entry.key}: ${describe([entry.value], members)}');
      }
    });

    test('single tiny expense by A across A,B (no compensating expenses)', () {
      final ab = [_member('A'), _member('B')];
      for (final c in const [('USD', 0.02), ('KWD', 0.002)]) {
        final e = _expense(
          id: 'e',
          paidBy: 'A',
          amount: c.$2,
          currency: c.$1,
          memberIds: const ['A', 'B'],
        );
        // ignore: avoid_print
        print('OBS ${c.$1} ${c.$2}: ${describe([e], ab)}');
      }
    });
  });
}

TripMember _member(String id) =>
    TripMember(id: id, name: id, role: 'member', status: 'accepted');

Expense _expense({
  required String id,
  required String paidBy,
  required double amount,
  required List<String> memberIds,
  String currency = 'KRW',
  Map<String, bool> settledSplits = const {},
  String? settlementStatus,
}) {
  return Expense(
    id: id,
    tripId: 'trip-1',
    title: 'Baseline',
    totalAmount: amount,
    currency: currency,
    fxRate: 1,
    amountBase: amount,
    paidBy: paidBy,
    createdBy: paidBy,
    visibility: ExpenseVisibility.trip,
    splitType: 'equal',
    expenseDate: '2026-07-14',
    note: '',
    payerType: 'personal',
    payMethod: 'card',
    isDeposit: false,
    splitMembers: memberIds,
    paymentType: 'personal',
    excludedMembers: const [],
    splits: const {},
    settledSplits: settledSplits,
    settlementStatus: settlementStatus,
  );
}
