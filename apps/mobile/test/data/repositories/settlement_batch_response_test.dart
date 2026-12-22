import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/repositories/settlement_batch_repository.dart';

import '../../core/util/settlement_wire_test.dart' show id;
import '../../presentation/expenses/expense_mutation_fixture.dart';
import '../../presentation/expenses/settlement_batch_fixture.dart';

void main() {
  test(
    'preview must match the current trip, expenses, balances, routes and exponent',
    () async {
      final h = BatchFixture();
      await h.open();
      final good = {
        ...h.pending,
        'trip_id': journey,
        'base_currency': 'KRW',
        'revision': '1',
        'exponent': 0,
        'zero_net': false,
        'can_open': true,
        'transfers': [
          {'from_user_id': debtor, 'to_user_id': payer, 'amount_minor': '1025'},
        ],
      };
      BatchPreview parse(Map<String, dynamic> value) =>
          BatchPreview.checked(value, journey, h.access.read);
      expect(parse(good).ids, [mealId]);
      for (final change in <Map<String, dynamic>>[
        {
          'expense_ids': [id(90)],
        },
        {'base_currency': 'JPY'},
        {'trip_id': id(97)},
        {'share_count': 0},
        {'balances': []},
        {'transfers': []},
        {'revision': '0'},
        {'zero_net': true},
        {'exponent': 2},
        {'outstanding_minor': '1024'},
        {
          'transfers': [
            {
              'from_user_id': payer,
              'to_user_id': debtor,
              'amount_minor': '1025',
            },
          ],
        },
      ]) {
        expect(() => parse({...good, ...change}), throwsFormatException);
      }
    },
  );
  test(
    'only the exact version, scope, recipient route and request acknowledge a write',
    () {
      final command = BatchCommand(
        operation: BatchOperation.confirm,
        tripId: id(1),
        batchId: id(2),
        transferId: id(3),
        version: 5,
        revision: BigInt.from(17),
        viewerRevision: BigInt.from(41),
        status: 'partial',
        ids: [id(4), id(5)],
      );
      final receipt = <String, Object?>{
        'trip_id': id(1),
        'batch_id': id(2),
        'transfer_id': id(3),
        'request_id': command.requestId,
        'batch_version': '6',
        'changed': true,
        'revision': '18',
        'viewer_revision': '41',
        'status': 'partial',
        'affected_ids': [id(4), id(5)],
      };
      command.verify(receipt);
      for (final change in <Map<String, Object?>>[
        {'trip_id': id(9)},
        {'batch_id': id(9)},
        {'transfer_id': null},
        {'request_id': id(9)},
        {'batch_version': '5'},
        {'batch_version': 6},
        {'changed': false},
        {'status': 'closed'},
        {'revision': '17'},
        {'viewer_revision': '40'},
        {'viewer_revision': '9223372036854775808'},
        {
          'affected_ids': [id(4), id(4)],
        },
        {
          'affected_ids': [id(4)],
        },
        {
          'affected_ids': [id(5), id(4)],
        },
      ]) {
        expect(
          () => command.verify({...receipt, ...change}),
          throwsA(ExpenseWriteError.unknown),
        );
      }
    },
  );
}
