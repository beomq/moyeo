import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expenses_list_viewmodel.dart';

import '../../core/util/settlement_projection_test.dart' as source;
import '../../core/util/settlement_wire_test.dart' show Json, id, stamp;
import 'expense_mutation_fixture.dart';

// Reproduce the mobile QA ledger, without retaining the three account IDs.
class _Book extends ExpenseFixture {
  _Book(this.version, {this.wasClosed = true, this.contradiction = false});

  final int version;
  final bool wasClosed, contradiction;
  final scope = [id(200), id(201)];
  bool get unlocked => version == 6;
  String get state => {3: 'closed', 4: 'cancelling', 5: 'cancelling', 6: 'cancelled'}[version]!;
  String get rev => {3: '30', 4: '31', 5: '32', 6: '35'}[version]!;

  Json get bundle => {
    'trip_id': journey, 'batch_id': id(300), 'batch_version': '$version',
    'status': state, 'exponent': 0, 'base_currency': 'KRW',
    'closed_at': wasClosed ? stamp : null, 'expense_count': 2, 'expense_ids': scope,
    'remaining_transfers': [],
    'transfers': [
      for (final (i, to) in [writer, payer].indexed)
        {'transfer_id': id(310+i), 'from_user_id': debtor, 'to_user_id': to,
          'amount_minor': i == 0 ? '20000' : '25000',
          'received_at': wasClosed || i == 0 ? stamp : null,
          'reversed_at': unlocked || (version == 5 && i == 0) ? stamp : null,
        },
    ],
  };

  @override
  Future<http.Response> reply(http.Request req) async {
    http.Response json(Json data) => http.Response.bytes(utf8.encode(jsonEncode(data)),
      200, request: req, headers: {'content-type':'application/json; charset=utf-8'});
    final active = state == 'cancelling';
    switch (req.url.pathSegments.last) {
      case 'trip_settlement_snapshot':
        return json({
          ...pair, 'revision': rev, 'exponent':0, 'base_currency':'KRW',
          'complete':true, 'reasons':[], 'public_count':2, 'ledger_count':2, 'visible_count':101,
          'shared_total_minor':'75000', 'confirmed_total_minor':'75000',
          'active_batch': active ? bundle : null, 'batch_history': [if (!active) bundle],
          'pending': {'expense_count':unlocked ? 2 : 0, 'expense_ids':unlocked ? scope : [],
            'outstanding_minor':unlocked ? '55000' : '0'},
          'balances': [
            for (final (user, paid, owed, unpaid) in [
              (writer, 30000, 10000, 0), (debtor, 0, 45000, -25000), (payer, 45000, 20000, 25000),
            ]) {'user_id':user,'paid_minor':'$paid','owed_minor':'$owed',
                'net_minor':'${unlocked ? paid-owed : wasClosed ? 0 : unpaid}'},
          ],
        });
      case 'trip_expense_page':
        final rows = [
          for (var i = 0; i < 99; i++)
            {...super.row, 'id':id(50+i), 'visibility':'private', 'usage_type':'individual',
              'settlement_kind':'not_required','ledger':null,'shares':[],'expense_participants':[]},
          for (final (i, amounts) in [
            {writer:10000, debtor:10000, payer:10000}, {debtor:35000, payer:10000},
          ].indexed)
            source.row(amounts, id:scope[i], payer:i == 0 ? writer : payer,
              kind:unlocked ? 'open' : 'batch')..addAll({
                'trip_id':journey,'created_by':writer,'batch_id':unlocked ? null : id(300),
                'settlement_status': !unlocked && wasClosed && !(contradiction && i == 0)
                    ? 'settled' : 'unsplit',
              }),
        ];
        final next = jsonDecode(req.body)['p_after_id'] != null;
        return json({...pair,'revision':rev,'rows': next ? [rows.last] : rows.take(100).toList(),
          'next':next ? null : {'id':scope.first,'expense_date':rows.last['expense_date']}});
      default:
        return super.reply(req);
    }
  }
}

void main() {
  for (final (version, wasClosed, contradiction) in [
    (3,true,false), (4,true,false), (5,true,false), (6,true,false),
    (4,false,false), (4,true,true),
  ]) {
    test('v$version closed=$wasClosed conflicting parent=$contradiction on first and final page', () async {
      final h = _Book(version, wasClosed:wasClosed, contradiction:contradiction);
      final repo = SettlementRepository(client:h.client, viewerId:writer, tripId:journey, isCurrent:()=>true);
      for (final full in [false, true]) {
        final read = await repo.read(all:full);
        expect(read.complete, full);
        expect('${read.snapshot.revision}', h.rev);
        expect((read.snapshot.batch ?? read.snapshot.batchHistory.single).version, version);
        if (contradiction) {
          expect(read.projection!.reasons, contains('batch_source_mismatch'));
        } else {
          expect(read.projection!.reasons, isEmpty);
        }
        final groups = groupsFor(read);
        final ids = h.scope.take(full ? 2 : 1).toList();
        expect(groups.visible(ExpensesListFilter.all).length, full ? 101 : 100);
        final held = wasClosed && version != 6;
        expect(groups.visible(ExpensesListFilter.settled).map((e) => e.id),
          held && !contradiction ? ids : isEmpty);
        expect(groups.visible(ExpensesListFilter.outstanding).map((e) => e.id),
          !held && !contradiction ? ids : isEmpty);
      }
    });
  }
}
