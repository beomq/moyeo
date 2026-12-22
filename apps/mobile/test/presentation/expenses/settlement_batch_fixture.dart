import 'dart:convert';

import 'package:http/http.dart' as http;
import '../../core/util/settlement_wire_test.dart' show id, stamp, Json;
import 'expense_mutation_fixture.dart';

class BatchFixture extends ExpenseFixture {
  BatchFixture({super.user, this.stage = 'pending', this.offset = false});
  final bool offset;
  List<String> get scope => [mealId, if (offset) id(70)];
  String stage;
  int version = 1;
  int previews = 0;
  final applied = <String, Json>{};
  bool get allocated => stage != 'pending' && stage != 'cancelled';
  bool get wasReceived =>
      const {'closed', 'cancelling', 'cancelled'}.contains(stage);

  Json get transfer => {
    'transfer_id': id(74),
    'from_user_id': debtor,
    'to_user_id': payer,
    'amount_minor': '1025',
    'received_at': wasReceived ? stamp : null,
    'received_by': wasReceived ? payer : null,
    'reversed_at': stage == 'cancelled' ? stamp : null,
    'reversed_by': stage == 'cancelled' ? payer : null,
    'reversal_reason': stage == 'cancelled' ? 'returned' : null,
    'can_confirm': viewer == payer && stage == 'open',
    'can_reverse': viewer == payer && stage == 'cancelling',
  };
  Json get batch => {
    'trip_id': journey,
    'batch_id': id(73),
    'batch_version': '$version',
    'status': stage,
    'base_currency': 'KRW',
    'exponent': 0,
    'expense_ids': scope,
    'expense_count': scope.length,
    'closed_at': wasReceived ? stamp : null,
    'review_reason': null,
    'can_cancel':
        viewer == writer &&
        writerRole == 'owner' &&
        const {'open', 'closed'}.contains(stage),
    'transfers': [if (!offset) transfer],
    'remaining_transfers': [if (stage == 'open' && !offset) transfer],
  };
  Json get pending => {
    'expense_count': allocated ? 0 : scope.length,
    'expense_ids': [if (!allocated) ...scope],
    'share_count': allocated ? 0 : scope.length,
    'outstanding_minor': allocated ? '0' : '${1025 * scope.length}',
    'balances': [
      if (!allocated) ...[
        {
          'user_id': payer,
          'paid_minor': '1025',
          'owed_minor': offset ? '1025' : '0',
          'net_minor': offset ? '0' : '1025',
        },
        {
          'user_id': debtor,
          'paid_minor': offset ? '1025' : '0',
          'owed_minor': '1025',
          'net_minor': offset ? '0' : '-1025',
        },
      ],
    ],
  };
  @override
  Json get row =>
      super.row..addAll({
        'settlement_kind': allocated ? 'batch' : 'open',
        'settlement_status': allocated && wasReceived ? 'settled' : 'unsplit',
        'can_confirm_direct_receipt': !allocated && viewer == payer,
        'batch_id': allocated ? id(73) : null,
      });
  @override
  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    http.Response json(Object data, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      status,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    if (op == 'trip_settlement_snapshot' && !offline) {
      final book = jsonDecode((await super.reply(req)).body) as Json;
      if (offset) {
        book.addAll({
          'public_count': 2,
          'visible_count': 2,
          'ledger_count': 2,
          'confirmed_total_minor': '2050',
          'shared_total_minor': '2050',
        });
        for (final b in book['balances']) {
          b.addAll({
            'paid_minor': '1025',
            'owed_minor': '1025',
            'net_minor': '0',
          });
        }
      }
      if (allocated && wasReceived) {
        for (final b in book['balances']) {
          b['net_minor'] = '0';
        }
      }
      return json(
        book..addAll({
          'pending': pending,
          'active_batch':
              const {'open', 'cancelling'}.contains(stage) ? batch : null,
          'batch_history': [
            if (stage == 'closed' || stage == 'cancelled') batch,
          ],
        }),
      );
    }
    if (offset && op == 'trip_expense_page') {
      final other =
          row..addAll({
            'id': id(70),
            'paid_by': debtor,
            'title': '저녁 식사',
            'can_confirm_direct_receipt': false,
          });
      other['shares'][0]['user_id'] = payer;
      other['expense_participants'][0].addAll({
        'user_id': payer,
        'id': id(71),
        'expense_id': id(70),
      });
      other['ledger']['expense_id'] = id(70);
      return json({
        ...pair,
        'rows': [row, other],
        'next': null,
      });
    }
    if (op == 'preview_trip_settlement') {
      previews++;
      return json({
        ...pending,
        'trip_id': journey,
        'revision': '$revision',
        'base_currency': 'KRW',
        'exponent': 0,
        'zero_net': offset,
        'can_open': viewer == writer && writerRole == 'owner',
        'transfers': [
          if (!offset)
            {
              'from_user_id': debtor,
              'to_user_id': payer,
              'amount_minor': '1025',
            },
        ],
      });
    }
    final next = switch (op) {
      'open_settlement_batch' => offset ? 'closed' : 'open',
      'confirm_settlement_transfer' => 'closed',
      'request_batch_cancel' => 'cancelling',
      'ack_batch_reversal' => 'cancelled',
      _ => null,
    };
    if (next == null) return super.reply(req);
    final args = jsonDecode(req.body) as Json;
    writes.add((op, args));
    if (!started.isCompleted) started.complete();
    await hold?.future;
    if (stale) return json({'code': 'P0001', 'message': 'stale'}, 400);
    final key = args['p_request_id'] as String;
    final result = applied.putIfAbsent(key, () {
      stage = next;
      revision++;
      version = op == 'open_settlement_batch' ? 1 : version + 1;
      return {
        ...pair,
        'trip_id': journey,
        'batch_id': id(73),
        'batch_version': '$version',
        'transfer_id': args['p_transfer_id'],
        'status': stage,
        'changed': true,
        'request_id': key,
        'affected_ids': scope,
      };
    });
    if (lose) {
      lose = false;
      throw http.ClientException('lost');
    }
    return json(malformed ?? result);
  }
}
