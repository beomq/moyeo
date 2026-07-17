import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';

void main() {
  group('existing settlement behavior', () {
    final members = [
      _member(id: 'payer', name: 'Payer'),
      _member(id: 'member-a', name: 'Member A'),
      _member(id: 'member-b', name: 'Member B'),
    ];

    test('equal split divides amount across all eligible members', () {
      final expense = _expense(
        paidBy: 'payer',
        splitType: 'equal',
        splitMembers: ['payer', 'member-a', 'member-b'],
        amountBase: 120000,
      );

      final result = calculateExpenseSplits(expense: expense, members: members);

      expect(result.splits, {
        'payer': 40000,
        'member-a': 40000,
        'member-b': 40000,
      });
      expect(result.remainder, 0);
    });

    test('custom split keeps persisted shares and remainder', () {
      final expense = _expense(
        paidBy: 'payer',
        splitType: 'custom',
        splitMembers: ['payer', 'member-a', 'member-b'],
        splits: {'payer': 10000, 'member-a': 25000, 'member-b': 30000},
        amountBase: 100000,
      );

      final result = calculateExpenseSplits(expense: expense, members: members);

      expect(result.splits, {
        'payer': 10000,
        'member-a': 25000,
        'member-b': 30000,
      });
      expect(result.remainder, 35000);
    });

    test('excluded member is removed from equal split', () {
      final expense = _expense(
        paidBy: 'payer',
        splitType: 'equal',
        splitMembers: ['payer', 'member-a', 'member-b'],
        excludedMembers: ['member-b'],
        amountBase: 120000,
      );

      final result = calculateExpenseSplits(expense: expense, members: members);

      expect(result.splits, {'payer': 60000, 'member-a': 60000});
      expect(result.remainder, 0);
    });

    test('member net remains paid amount minus calculated share', () {
      final expense = _expense(
        paidBy: 'payer',
        splitType: 'equal',
        splitMembers: ['payer', 'member-a'],
        amountBase: 80000,
      );

      expect(
        calculateMemberSplitNet(
          expense: expense,
          memberId: 'payer',
          members: members,
        ),
        40000,
      );
      expect(
        calculateMemberSplitNet(
          expense: expense,
          memberId: 'member-a',
          members: members,
        ),
        -40000,
      );
    });

    test('settled behavior still follows non-payer settled splits', () {
      final unsettled = _expense(
        paidBy: 'payer',
        splitType: 'equal',
        splitMembers: ['payer', 'member-a'],
        settledSplits: {'member-a': false},
      );
      final settled = unsettled.copyWith(
        settlementStatus: 'pending',
        settledSplits: {'member-a': true},
      );

      expect(isExpenseFullySettled(unsettled, members), isFalse);
      expect(isExpenseFullySettled(settled, members), isTrue);
    });
  });

  group('personal burden', () {
    test(
      'personal burden uses exact persisted participant share regardless of payer',
      () {
        final paidByOther = _expense(
          paidBy: 'payer',
          splitMembers: ['payer', 'member-a'],
          splits: {'payer': 55000, 'member-a': 25000},
        );
        final paidBySelf = paidByOther.copyWith(paidBy: 'member-a');

        expect(
          calculatePersonalBurden(expense: paidByOther, userId: 'member-a'),
          25000,
        );
        expect(
          calculatePersonalBurden(expense: paidBySelf, userId: 'member-a'),
          25000,
        );
      },
    );

    test('personal payer and nonpayer each use their own persisted share', () {
      final expense = _expense(
        paidBy: 'payer',
        splitMembers: ['payer', 'member-a'],
        splits: {'payer': 53000, 'member-a': 27000},
      );

      expect(calculatePersonalBurden(expense: expense, userId: 'payer'), 53000);
      expect(
        calculatePersonalBurden(expense: expense, userId: 'member-a'),
        27000,
      );
    });

    test('absent or excluded participant contributes zero', () {
      final expense = _expense(
        splitMembers: ['payer'],
        excludedMembers: ['member-a'],
        splits: {'payer': 80000, 'member-a': 20000},
      );

      expect(calculatePersonalBurden(expense: expense, userId: 'member-a'), 0);
      expect(calculatePersonalBurden(expense: expense, userId: 'absent'), 0);
    });

    test('memo-only split without participant contributes zero', () {
      final expense = _expense(
        splitMembers: const [],
        splits: {'member-a': 25000},
      );

      expect(calculatePersonalBurden(expense: expense, userId: 'member-a'), 0);
    });

    test('deposit and common expenses contribute zero', () {
      final deposit = _expense(isDeposit: true, splits: {'member-a': 25000});
      final common = _expense(
        paymentType: 'common',
        splits: {'member-a': 25000},
      );

      expect(calculatePersonalBurden(expense: deposit, userId: 'member-a'), 0);
      expect(calculatePersonalBurden(expense: common, userId: 'member-a'), 0);
    });

    test('private expense uses full amount only for its payer', () {
      final expense = _expense(
        paymentType: 'private',
        paidBy: 'member-a',
        amountBase: 73500,
        splitMembers: const [],
        splits: const {},
      );

      expect(
        calculatePersonalBurden(expense: expense, userId: 'member-a'),
        73500,
      );
      expect(calculatePersonalBurden(expense: expense, userId: 'payer'), 0);
    });

    test('under and over allocated personal shares remain exact', () {
      final underAllocated = _expense(
        amountBase: 100000,
        splitMembers: ['payer', 'member-a'],
        splits: {'payer': 30000, 'member-a': 20000},
      );
      final overAllocated = underAllocated.copyWith(
        splits: {'payer': 30000, 'member-a': 130000},
      );

      expect(
        calculatePersonalBurden(expense: underAllocated, userId: 'member-a'),
        20000,
      );
      expect(
        calculatePersonalBurden(expense: overAllocated, userId: 'member-a'),
        130000,
      );
    });

    test('settlement flags do not change personal burden', () {
      const statuses = <String?>[null, 'pending', 'settled'];
      const settledValues = <bool?>[null, false, true];

      for (final status in statuses) {
        for (final settledValue in settledValues) {
          final expense = _expense(
            settlementStatus: status,
            settledSplits: {if (settledValue != null) 'member-a': settledValue},
            splits: {'payer': 55000, 'member-a': 25000},
          );

          expect(
            calculatePersonalBurden(expense: expense, userId: 'member-a'),
            25000,
            reason: 'status=$status, settledSplit=$settledValue',
          );
        }
      }
    });

    test('unsupported payment type contributes zero', () {
      final expense = _expense(
        paymentType: 'legacy-unknown',
        splits: {'member-a': 25000},
      );

      expect(calculatePersonalBurden(expense: expense, userId: 'member-a'), 0);
    });
  });
}

TripMember _member({required String id, required String name}) {
  return TripMember(id: id, name: name, role: 'member', status: 'accepted');
}

Expense _expense({
  String paidBy = 'payer',
  String splitType = 'custom',
  List<String> splitMembers = const ['payer', 'member-a'],
  List<String> excludedMembers = const [],
  Map<String, double> splits = const {'payer': 40000, 'member-a': 40000},
  Map<String, bool> settledSplits = const {},
  double amountBase = 80000,
  String paymentType = 'personal',
  bool isDeposit = false,
  String? settlementStatus,
}) {
  return Expense(
    id: 'expense-1',
    tripId: 'trip-1',
    title: 'Test expense',
    totalAmount: amountBase,
    currency: 'KRW',
    fxRate: 1,
    amountBase: amountBase,
    paidBy: paidBy,
    createdBy: paidBy,
    visibility: ExpenseVisibility.trip,
    splitType: splitType,
    expenseDate: '2026-07-14',
    note: '',
    payerType: 'personal',
    payMethod: 'card',
    isDeposit: isDeposit,
    splitMembers: splitMembers,
    settlementStatus: settlementStatus,
    paymentType: paymentType,
    excludedMembers: excludedMembers,
    splits: splits,
    settledSplits: settledSplits,
  );
}
