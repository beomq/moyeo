import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/settlement_helper.dart';
import 'package:moyeo/data/mappers/expense_mapper.dart';
import 'package:moyeo/data/models/trip_models.dart';

void main() {
  group('mapExpenseRow', () {
    test('maps canonical creator and trip visibility from the row', () {
      // Given
      final row = _expenseRow(createdBy: 'creator-a', visibility: 'trip');

      // When
      final serialized = mapExpenseRow(row).toJson();

      // Then
      expect(serialized['createdBy'], 'creator-a');
      expect(serialized['visibility'], 'trip');
    });

    test('does not infer visibility from private-looking memo metadata', () {
      // Given
      final row = _expenseRow(
        createdBy: 'creator-a',
        paidBy: 'payer-b',
        visibility: 'trip',
        usageType: 'private',
        memo: jsonEncode({'paymentType': 'private', 'usageType': 'private'}),
      );

      // When
      final serialized = mapExpenseRow(row).toJson();

      // Then
      expect(serialized['visibility'], 'trip');
    });

    test('keeps web individual usage trip-visible', () {
      // Given
      final row = _expenseRow(
        createdBy: 'creator-a',
        visibility: 'trip',
        usageType: 'individual',
      );

      // When
      final serialized = mapExpenseRow(row).toJson();

      // Then
      expect(serialized['visibility'], 'trip');
    });

    test('fails closed for malformed canonical visibility or creator', () {
      // Given
      final malformedVisibility = _expenseRow(visibility: 'team-only');
      final missingCreator = _expenseRow(createdBy: '');

      // When / Then
      expect(() => mapExpenseRow(malformedVisibility), throwsFormatException);
      expect(() => mapExpenseRow(missingCreator), throwsFormatException);
    });

    test(
      'workspace sanitizer excludes an injected other-user private expense',
      () {
        // Given
        final workspace = TripWorkspace(
          trip: const Trip(
            id: 'trip-1',
            title: 'trip',
            startDate: '2026-07-16',
            endDate: '2026-07-17',
            description: '',
            baseCurrency: 'KRW',
          ),
          members: const [],
          places: const [],
          schedules: const [],
          expenses: [
            mapExpenseRow(_expenseRow(visibility: 'trip')),
            mapExpenseRow(
              _expenseRow(createdBy: 'viewer-a', visibility: 'private'),
            ),
            mapExpenseRow(
              _expenseRow(createdBy: 'viewer-b', visibility: 'private'),
            ),
          ],
          photos: const [],
          scheduleVotes: const [],
          shoppingItems: const [],
        );

        // When
        final sanitized = sanitizeTripWorkspaceForViewer(
          workspace: workspace,
          viewerId: 'viewer-a',
        );

        // Then
        expect(sanitized.expenses.map((expense) => expense.createdBy), [
          'creator-a',
          'viewer-a',
        ]);
      },
    );

    test('participant rows override conflicting memo allocations', () {
      // Given
      final row = _expenseRow(
        memo: jsonEncode({
          'splits': {'memo-user': 9999},
          'settledSplits': {'memo-user': true},
        }),
        participants: [
          {'user_id': 'user-a', 'amount': 4000, 'is_settled': true},
          {'user_id': 'user-b', 'amount': 6000, 'is_settled': false},
        ],
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.splitMembers, ['user-a', 'user-b']);
      expect(expense.splits, {'user-a': 4000.0, 'user-b': 6000.0});
      expect(expense.settledSplits, {'user-a': true, 'user-b': false});
    });

    test('memo-only allocation remains display-only and unallocated', () {
      // Given
      final row = _expenseRow(
        memo: jsonEncode({
          'splits': {'legacy-user': 7500},
          'settledSplits': {'legacy-user': true},
        }),
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.splits, {'legacy-user': 7500.0});
      expect(expense.splitMembers, isEmpty);
      expect(expense.settledSplits, {'legacy-user': true});
    });

    test('valid memo paymentType has highest kind precedence', () {
      // Given
      final row = _expenseRow(
        memo: jsonEncode({'paymentType': 'common', 'usageType': 'private'}),
        usageType: 'personal',
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.paymentType, 'common');
    });

    test('explicit mobile kind overrides conflicting web payer metadata', () {
      // Given
      final row = _expenseRow(
        memo: jsonEncode({
          'paymentType': 'private',
          'payerType': 'shared',
          'usageType': 'shared',
        }),
        usageType: 'shared',
        participants: [
          {'user_id': 'user-a', 'amount': 10000, 'is_settled': false},
        ],
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.paymentType, 'private');
    });

    test('valid legacy memo usageType is used after invalid paymentType', () {
      // Given
      final row = _expenseRow(
        memo: jsonEncode({'paymentType': 'unknown', 'usageType': 'private'}),
        usageType: 'common',
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.paymentType, 'private');
    });

    test('row usage_type is used after invalid memo kinds', () {
      // Given
      final row = _expenseRow(
        memo: jsonEncode({
          'paymentType': 'unknown',
          'usageType': 'also-unknown',
        }),
        usageType: 'common',
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.paymentType, 'common');
    });

    test('legacy shared kind normalizes to personal', () {
      // Given
      final row = _expenseRow(usageType: 'shared');

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.paymentType, 'personal');
    });

    test(
      'web common-fund row maps to common and contributes zero personal burden',
      () {
        // Given: the exact shape written by the web common-fund flow.
        final row = _expenseRow(
          memo: jsonEncode({
            'note': '공금 저녁 식사',
            'payerType': 'shared',
            'usageType': 'shared',
            'payMethod': 'card',
            'isDeposit': false,
          }),
          usageType: 'shared',
          participants: [
            {'user_id': 'user-a', 'amount': 4000, 'is_settled': false},
            {'user_id': 'user-b', 'amount': 6000, 'is_settled': false},
          ],
        );

        // When
        final expense = mapExpenseRow(row);
        final burden = calculatePersonalBurden(
          expense: expense,
          userId: 'user-a',
        );

        // Then
        expect(expense.payerType, 'shared');
        expect(expense.splits['user-a'], 4000);
        expect(burden, 0);
        expect(expense.paymentType, 'common');
      },
    );

    test(
      'web individual usage with payer participant maps private and uses full amount',
      () {
        // Given: web writes individual as a usage axis independently of payer.
        final row = _expenseRow(
          amountBase: 73500,
          memo: jsonEncode({
            'payerType': 'individual',
            'usageType': 'individual',
          }),
          usageType: 'individual',
          participants: [
            {'user_id': 'payer-1', 'amount': 12000, 'is_settled': false},
          ],
        );

        // When
        final expense = mapExpenseRow(row);
        final payerBurden = calculatePersonalBurden(
          expense: expense,
          userId: 'payer-1',
        );

        // Then
        expect(expense.paymentType, 'private');
        expect(expense.splits['payer-1'], 12000);
        expect(payerBurden, 73500);
      },
    );

    test(
      'DB-only individual usage without participants gives only payer full burden',
      () {
        // Given: the participant insert can be absent after the web expense insert.
        final row = _expenseRow(amountBase: 73500, usageType: 'individual');

        // When: run the actual row mapper and burden calculator data surface.
        final expense = mapExpenseRow(row);
        final payerBurden = calculatePersonalBurden(
          expense: expense,
          userId: 'payer-1',
        );
        final otherBurden = calculatePersonalBurden(
          expense: expense,
          userId: 'other-user',
        );

        // Then
        expect(expense.paymentType, 'private');
        expect(expense.splitMembers, isEmpty);
        expect(payerBurden, 73500);
        expect(otherBurden, 0);
      },
    );

    test(
      'individual payer with shared usage stays personal and uses participant shares',
      () {
        // Given: payer type and usage type are independent web axes.
        final row = _expenseRow(
          amountBase: 10000,
          memo: jsonEncode({'payerType': 'individual', 'usageType': 'shared'}),
          usageType: 'shared',
          participants: [
            {'user_id': 'payer-1', 'amount': 4000, 'is_settled': false},
            {'user_id': 'other-user', 'amount': 6000, 'is_settled': false},
          ],
        );

        // When
        final expense = mapExpenseRow(row);

        // Then
        expect(expense.paymentType, 'personal');
        expect(
          calculatePersonalBurden(expense: expense, userId: 'payer-1'),
          4000,
        );
        expect(
          calculatePersonalBurden(expense: expense, userId: 'other-user'),
          6000,
        );
      },
    );

    test(
      'explicit mobile payment kinds override individual legacy usage metadata',
      () {
        for (final paymentType in ['personal', 'common', 'private']) {
          final row = _expenseRow(
            memo: jsonEncode({
              'paymentType': paymentType,
              'payerType': 'individual',
              'usageType': 'individual',
            }),
            usageType: 'individual',
          );

          expect(
            mapExpenseRow(row).paymentType,
            paymentType,
            reason: 'explicit paymentType=$paymentType must win',
          );
        }
      },
    );

    test('legacy unknown kind defaults to personal without parse errors', () {
      // Given
      final row = _expenseRow(
        memo: '{"paymentType": 7}',
        usageType: 'not-a-kind',
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.paymentType, 'personal');
    });

    test('malformed memo defaults kind to row usage_type', () {
      // Given
      final row = _expenseRow(memo: '{invalid}', usageType: 'private');

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.paymentType, 'private');
    });

    test('invalid memo field types retain typed defaults', () {
      // Given
      final row = _expenseRow(
        memo: jsonEncode({
          'payerType': 7,
          'payMethod': false,
          'isDeposit': 'true',
          'splitType': [],
          'excludedMembers': 'user-a',
        }),
        usageType: 'common',
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.payerType, 'individual');
      expect(expense.payMethod, 'card');
      expect(expense.isDeposit, isFalse);
      expect(expense.splitType, 'custom');
      expect(expense.excludedMembers, isEmpty);
      expect(expense.paymentType, 'common');
    });

    test('participant settled flags replace memo flags', () {
      // Given
      final row = _expenseRow(
        memo: jsonEncode({
          'settledSplits': {'user-a': false, 'stale-user': true},
        }),
        participants: [
          {'user_id': 'user-a', 'amount': 10000, 'is_settled': true},
          {'user_id': 'user-b', 'amount': 20000},
        ],
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.settledSplits, {'user-a': true, 'user-b': false});
    });

    test('under-allocated participant amounts remain exact', () {
      // Given
      final row = _expenseRow(
        amountBase: 10000,
        participants: [
          {'user_id': 'user-a', 'amount': 2500, 'is_settled': false},
          {'user_id': 'user-b', 'amount': 3500, 'is_settled': false},
        ],
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.splits, {'user-a': 2500.0, 'user-b': 3500.0});
    });

    test('over-allocated participant amounts remain exact', () {
      // Given
      final row = _expenseRow(
        amountBase: 10000,
        participants: [
          {'user_id': 'user-a', 'amount': 7000, 'is_settled': false},
          {'user_id': 'user-b', 'amount': 8000, 'is_settled': false},
        ],
      );

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.splits, {'user-a': 7000.0, 'user-b': 8000.0});
    });

    test('well-formed memo fields retain their existing mapping', () {
      // Given
      final memo = jsonEncode({
        'payerType': 'shared',
        'payMethod': 'cash',
        'isDeposit': true,
        'splitType': 'equal',
        'excludedMembers': ['user-c'],
      });
      final row = _expenseRow(memo: memo);

      // When
      final expense = mapExpenseRow(row);

      // Then
      expect(expense.payerType, 'shared');
      expect(expense.payMethod, 'cash');
      expect(expense.isDeposit, isTrue);
      expect(expense.splitType, 'equal');
      expect(expense.excludedMembers, ['user-c']);
      expect(expense.note, memo);
    });
  });
}

Map<String, dynamic> _expenseRow({
  String memo = '',
  String? usageType,
  String createdBy = 'creator-a',
  String paidBy = 'payer-1',
  String visibility = 'trip',
  num amountBase = 10000,
  List<Map<String, dynamic>> participants = const [],
}) {
  return {
    'id': 'expense-1',
    'trip_id': 'trip-1',
    'schedule_id': null,
    'title': '저녁 식사',
    'total_amount': 10000,
    'currency': 'KRW',
    'fx_rate': 1,
    'amount_base': amountBase,
    'paid_by': paidBy,
    'created_by': createdBy,
    'visibility': visibility,
    'split_type': 'custom',
    'expense_date': '2026-07-14',
    'memo': memo,
    'settlement_status': 'unsettled',
    'usage_type': usageType,
    'expense_participants': participants,
  };
}
