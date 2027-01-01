import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../../core/util/settlement_wire_test.dart' show Json, id, stamp;
import 'expense_mutation_fixture.dart';

final _file =
    jsonDecode(File('test/fixtures/settlement_leavers.json').readAsStringSync())
        as Json;

/// 떠난 사람을 빼고 정산할 줄 아는 서버가 실제로 준 답의 이름.
final leaverStates = [
  for (final s in _file['states'] as List) s['name'] as String,
];

/// 그 답을 그대로 주는 서버. 파일의 `#3`은 사람이나 경비의 id를 줄여 적은 것이다.
class LeaverFixture extends ExpenseFixture {
  factory LeaverFixture(String name, {int? as, bool knows = true}) {
    final raw = (_file['states'] as List).firstWhere((s) => s['name'] == name);
    final text = jsonEncode(raw).replaceAllMapped(
      RegExp('"#(\\d+)"'),
      (m) =>
          '"${'#${m[1]}' == raw['trip'] ? journey : id(1000 + int.parse(m[1]!))}"',
    );
    final state = jsonDecode(text) as Json;
    return LeaverFixture._(
      state,
      as == null ? state['viewer'] as String : state['members'][as]['id'],
      knows,
    );
  }
  LeaverFixture._(this.state, this.me, this.knows) : super(user: me) {
    revision = int.parse(book['revision'] as String);
    viewerRevision = int.parse(book['viewer_revision'] as String);
  }

  final Json state;
  final String me;

  /// 거짓이면 이 변경을 모르는 지금의 서버처럼 새 항목 없이 답한다.
  final bool knows;

  /// 시작하기 전의 미리보기. 남은 사람끼리 나눌 것이 없으면 `null`.
  Json? preview;
  String? refuse;
  final applied = <String, Json>{};

  Json get book => state['snapshot'] as Json;
  List<Json> get people => (state['members'] as List).cast();
  List<Json> get bills => (state['page']['rows'] as List).cast();
  Json? get active => book['active_batch'] as Json?;
  List<Json> get history => (book['batch_history'] as List).cast();
  bool get owner =>
      people.any((p) => p['id'] == viewer && p['role'] == 'owner');
  String nameOf(String id) =>
      people.firstWhere((p) => p['id'] == id)['name'] as String;

  /// 서버가 보는 사람마다 다르게 주는 것.
  Json _seen(Json batch) {
    final b = jsonDecode(jsonEncode(batch)) as Json;
    final now = b['now'] as Json;
    for (final list in [
      now['transfers'],
      b['transfers'],
      b['remaining_transfers'],
    ]) {
      for (final t in list as List) {
        final mine = t['to_user_id'] == viewer;
        final status = now['status'];
        t['can_confirm'] =
            mine &&
            t['received_at'] == null &&
            const {'open', 'partial'}.contains(status);
        for (final key in ['can_return', 'can_reverse']) {
          if (t.containsKey(key)) {
            t[key] =
                mine &&
                status == 'cancelling' &&
                t['received_at'] != null &&
                (t['returned_at'] ?? t['reversed_at']) == null;
          }
        }
      }
    }
    for (final (Json data, String key) in [
      (b, 'can_cancel'),
      (now, 'can_cancel'),
      (now, 'can_finish'),
    ]) {
      data[key] = data[key] == true && owner;
    }
    if (!knows) b.remove('now');
    return b;
  }

  void _finish(Json b) {
    final now = b['now'] as Json;
    final left = <Json>[];
    for (final t in now['transfers'] as List) {
      if (t['received_at'] == null || t['returned_at'] != null) {
        t['state'] = 'left_open';
        left.add({
          for (final key in ['from_user_id', 'to_user_id', 'amount_minor'])
            key: t[key],
        });
      }
      t.addAll({'can_confirm': false, 'can_return': false});
    }
    now.addAll({
      'status': 'closed',
      'left_open': left,
      'can_finish': false,
      'can_cancel': false,
      'finished_at': stamp,
    });
    b.addAll({
      'status': 'closed',
      'closed_at': stamp,
      'can_cancel': false,
      'remaining_transfers': <Json>[],
      'transfers': [
        for (final t in b['transfers'] as List)
          if (t['received_at'] != null && t['reversed_at'] == null)
            {...t as Json, 'can_confirm': false, 'can_reverse': false},
      ],
    });
    book.addAll({
      'active_batch': null,
      'batch_history': [b, ...history],
      'start': {
        'ready': true,
        'blockers': <String>[],
        'waiting_for': <Json>[],
        'not_counted': <String>[],
        'left_open': <Json>[],
      },
    });
  }

  void _open() {
    final plan = preview!;
    final transfers = [
      for (final (n, t) in (plan['transfers'] as List).indexed)
        {
          ...t as Json,
          'transfer_id': id(900 + n),
          'received_at': null,
          'received_by': null,
          'reversed_at': null,
          'reversed_by': null,
          'can_confirm': true,
          'can_reverse': false,
        },
    ];
    book.addAll({
      'start': null,
      'active_batch': {
        'trip_id': journey,
        'batch_id': id(899),
        'batch_version': '1',
        'status': 'open',
        'base_currency': plan['base_currency'],
        'exponent': plan['exponent'],
        'expense_ids': plan['expense_ids'],
        'expense_count': plan['expense_count'],
        'closed_at': null,
        'review_reason': null,
        'can_cancel': true,
        'transfers': transfers,
        'remaining_transfers': transfers,
        'now': {
          'status': 'open',
          'problem': null,
          'can_cancel': true,
          'can_finish': false,
          'finished_at': null,
          'left_open': plan['left_open'],
          'transfers': [
            for (final t in transfers)
              {
                ...t,
                'state': 'waiting',
                'returned_at': null,
                'can_return': false,
                'from_here': true,
                'to_here': true,
              },
          ],
        },
      },
    });
  }

  @override
  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    http.Response json(Object? data, [int status = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      status,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    http.Response no(String message) =>
        json({'code': 'P0001', 'message': message}, 400);
    if (offline && op != 'trips') throw http.ClientException('offline');
    switch (op) {
      case 'trip_members':
        return json([
          for (final p in people)
            {'user_id': p['id'], 'role': p['role'], 'status': 'accepted'},
        ]);
      case 'list_trip_member_displays':
        return json([
          for (final p in people) {'id': p['id'], 'name': p['name']},
        ]);
      case 'currency_catalog':
        return json(_file['catalog']);
      case 'trip_expense_page':
        await page?.future;
        return json({...state['page'] as Json, ...pair});
      case 'trip_settlement_snapshot':
        snapshots++;
        final seen = {
          ...book,
          ...pair,
          'active_batch': active == null ? null : _seen(active!),
          'batch_history': [for (final b in history) _seen(b)],
        };
        if (!knows) seen.remove('start');
        return json(seen);
      case 'preview_trip_settlement':
        if (preview == null) return no('nothing_pending');
        return json({...preview!, 'revision': '$revision', 'can_open': owner});
      case 'open_settlement_batch' ||
          'confirm_settlement_transfer' ||
          'request_batch_cancel' ||
          'ack_batch_reversal' ||
          'finish_settlement_batch':
        final args = jsonDecode(req.body) as Json;
        writes.add((op, args));
        await hold?.future;
        if (refuse case final message?) return no(message);
        final key = args['p_request_id'] as String;
        final result = applied.putIfAbsent(key, () {
          final b = op == 'open_settlement_batch' ? null : active!;
          final version = b == null ? 1 : int.parse(b['batch_version']) + 1;
          b?['batch_version'] = '$version';
          switch (op) {
            case 'open_settlement_batch':
              _open();
            case 'finish_settlement_batch':
              _finish(b!);
            case 'confirm_settlement_transfer':
              for (final t in [
                ...b!['transfers'] as List,
                ...b['remaining_transfers'] as List,
                ...b['now']['transfers'] as List,
              ]) {
                if (t['transfer_id'] != args['p_transfer_id']) continue;
                t.addAll({
                  'received_at': stamp,
                  'can_confirm': false,
                  if (t.containsKey('state')) 'state': 'received',
                  if (t.containsKey('received_by')) 'received_by': viewer,
                });
              }
              (b['remaining_transfers'] as List).removeWhere(
                (t) => t['received_at'] != null,
              );
              b['status'] = b['now']['status'] = 'partial';
              b['now']['can_finish'] = true;
            default:
              fail('unexpected $op');
          }
          revision++;
          final made = b ?? active!;
          return {
            ...pair,
            'trip_id': journey,
            'batch_id': made['batch_id'],
            'batch_version': '$version',
            'transfer_id': args['p_transfer_id'],
            'status': made['status'],
            'changed': true,
            'request_id': key,
            'affected_ids': made['expense_ids'],
          };
        });
        if (lose) {
          lose = false;
          throw http.ClientException('lost');
        }
        return json(result);
      default:
        return super.reply(req);
    }
  }
}
