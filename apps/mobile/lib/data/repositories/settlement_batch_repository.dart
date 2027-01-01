import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show ClientException;
import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart' show LeftOpen;
import 'package:moyeo/data/repositories/expense_mutation_repository.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:moyeo/data/repositories/trip_push_sender.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

BigInt? _unsigned(Object? value) =>
    value is String &&
            RegExp(r'^(0|[1-9]\d{0,18})$').hasMatch(value) &&
            BigInt.parse(value) <= BigInt.parse('9223372036854775807')
        ? BigInt.parse(value)
        : null;

enum BatchOperation {
  open('open_settlement_batch'),
  confirm('confirm_settlement_transfer'),
  cancel('request_batch_cancel'),
  reverse('ack_batch_reversal'),

  /// 여기서 마무리. 받지 못한 돈은 따로 해결할 돈으로 남는다.
  finish('finish_settlement_batch');

  const BatchOperation(this.rpc);
  final String rpc;
}

final class BatchPreview {
  const BatchPreview._(
    this.read,
    this.ids,
    this.routes,
    this.canOpen, [
    this.leftOpen = const [],
  ]);
  final SettlementRead read;

  /// 시작하면 따로 해결할 돈으로 적힐 것.
  final List<LeftOpen> leftOpen;
  final List<String> ids;
  final List<SettlementMinorTransfer> routes;
  final bool canOpen;

  factory BatchPreview.checked(
    Object? value,
    String trip,
    SettlementRead read,
  ) {
    final s = read.snapshot;
    if (s.knowsLeavers && !s.complete) {
      return BatchPreview._withoutLeavers(value, trip, read);
    }
    final routes = read.projection?.transfers;
    final pending = s.pending;
    if (!read.current ||
        !read.complete ||
        routes == null ||
        pending == null ||
        value is! Map ||
        value['trip_id'] != trip ||
        _unsigned(value['revision']) != s.revision ||
        value['base_currency'] != s.baseCurrency ||
        value['exponent'] != s.exponent ||
        value['can_open'] is! bool ||
        value['zero_net'] != routes.isEmpty ||
        value['transfers'] is! List ||
        value['expense_ids'] is! List ||
        value['expense_count'] != pending.expenseCount ||
        _unsigned(value['outstanding_minor']) != pending.totalMinor) {
      throw const FormatException('미리보기와 지금 경비 기록이 일치하지 않아요.');
    }
    final ids = value['expense_ids'] as List;
    final transfers = value['transfers'] as List;
    if (ids.isEmpty ||
        !listEquals(ids, pending.expenseIds) ||
        ids.length != pending.expenseCount ||
        ids.toSet().length != ids.length ||
        !ids.every(
          (id) => validExpenseId(id) && read.byExpenseId[id]?.isShared == true,
        ) ||
        transfers.length != routes.length) {
      throw const FormatException('정산 대상 경비가 일치하지 않아요.');
    }
    final balances = value['balances'], shares = value['share_count'];
    if (balances is! List || shares is! int || shares < ids.length) {
      throw const FormatException('정산하지 않은 몫을 확인할 수 없어요.');
    }
    var paidTotal = BigInt.zero, owedTotal = BigInt.zero;
    final seen = <String>{};
    final book = read.projection!.balances;
    for (final entry in balances) {
      if (entry is! Map) throw const FormatException('잘못된 몫이에요.');
      final user = entry['user_id'];
      final paid = _unsigned(entry['paid_minor']),
          owed = _unsigned(entry['owed_minor']);
      if (user is! String ||
          !seen.add(user) ||
          paid == null ||
          owed == null ||
          entry['net_minor'] != '${paid - owed}' ||
          book[user]?.netMinor != paid - owed) {
        throw const FormatException('멤버별로 정산하지 않은 몫이 일치하지 않아요.');
      }
      paidTotal += paid;
      owedTotal += owed;
    }
    if (paidTotal != pending.totalMinor ||
        owedTotal != paidTotal ||
        book.values.any(
          (b) => b.netMinor != BigInt.zero && !seen.contains(b.userId),
        )) {
      throw const FormatException('정산하지 않은 몫의 합계가 일치하지 않아요.');
    }
    for (var i = 0; i < routes.length; i++) {
      final row = transfers[i];
      final route = routes[i];
      if (row is! Map ||
          row['from_user_id'] != route.fromUserId ||
          row['to_user_id'] != route.toUserId ||
          _unsigned(row['amount_minor']) != route.amountMinor) {
        throw const FormatException('정산 대상 이체가 일치하지 않아요.');
      }
    }
    return BatchPreview._(
      read,
      List.unmodifiable(ids.cast<String>()),
      routes,
      value['can_open'] as bool,
    );
  }

  /// 누가 떠난 여행의 미리보기. 떠난 사람의 몫은 앱이 가진 경비로 맞춰 볼 수 없어,
  /// 대신 이체가 미리보기의 사람별 금액과 1도 다르지 않은지와, 따로 해결할 돈이
  /// 화면에 보인 것과 같은지를 본다.
  factory BatchPreview._withoutLeavers(
    Object? value,
    String trip,
    SettlementRead read,
  ) {
    final s = read.snapshot;
    final start = s.start;
    if (!read.current ||
        !read.complete ||
        start == null ||
        !start.ready ||
        value is! Map ||
        value['trip_id'] != trip ||
        _unsigned(value['revision']) != s.revision ||
        value['base_currency'] != s.baseCurrency ||
        value['exponent'] != s.exponent ||
        value['can_open'] is! bool) {
      throw const FormatException('미리보기와 지금 경비 기록이 일치하지 않아요.');
    }
    final ids = value['expense_ids'],
        balances = value['balances'],
        transfers = value['transfers'],
        left = value['left_open'];
    if (ids is! List ||
        balances is! List ||
        transfers is! List ||
        left is! List ||
        ids.isEmpty ||
        ids.length != value['expense_count'] ||
        ids.toSet().length != ids.length ||
        !ids.every(
          (id) => validExpenseId(id) && read.byExpenseId.containsKey(id),
        )) {
      throw const FormatException('정산 대상 경비가 일치하지 않아요.');
    }
    var paidTotal = BigInt.zero, owedTotal = BigInt.zero;
    final net = <String, BigInt>{};
    for (final entry in balances) {
      final user = entry is Map ? entry['user_id'] : null;
      final paid = entry is Map ? _unsigned(entry['paid_minor']) : null,
          owed = entry is Map ? _unsigned(entry['owed_minor']) : null;
      if (user is! String ||
          net.containsKey(user) ||
          paid == null ||
          owed == null ||
          entry['net_minor'] != '${paid - owed}') {
        throw const FormatException('멤버별로 정산하지 않은 몫이 일치하지 않아요.');
      }
      net[user] = paid - owed;
      paidTotal += paid;
      owedTotal += owed;
    }
    if (paidTotal != owedTotal ||
        _unsigned(value['outstanding_minor']) != paidTotal) {
      throw const FormatException('정산하지 않은 몫의 합계가 일치하지 않아요.');
    }
    final routes = <SettlementMinorTransfer>[];
    for (final row in transfers) {
      final from = row is Map ? row['from_user_id'] : null,
          to = row is Map ? row['to_user_id'] : null;
      final amount = row is Map ? _unsigned(row['amount_minor']) : null;
      if (from is! String ||
          to is! String ||
          from == to ||
          !net.containsKey(from) ||
          !net.containsKey(to) ||
          amount == null ||
          amount == BigInt.zero) {
        throw const FormatException('정산 대상 이체가 일치하지 않아요.');
      }
      net[from] = net[from]! + amount;
      net[to] = net[to]! - amount;
      routes.add((fromUserId: from, toUserId: to, amountMinor: amount));
    }
    if (value['zero_net'] != routes.isEmpty ||
        net.values.any((rest) => rest != BigInt.zero)) {
      throw const FormatException('정산 대상 이체가 일치하지 않아요.');
    }
    final shown = [
      for (final row in left)
        if (row is Map)
          (
            fromUserId: row['from_user_id'],
            toUserId: row['to_user_id'],
            amountMinor: _unsigned(row['amount_minor']),
          ),
    ];
    if (!listEquals<Object>(shown, [
      for (final item in start.leftOpen)
        (
          fromUserId: item.fromUserId as Object?,
          toUserId: item.toUserId as Object?,
          amountMinor: item.amountMinor as BigInt?,
        ),
    ])) {
      throw const FormatException('따로 해결할 돈이 지금 경비 기록과 일치하지 않아요.');
    }
    return BatchPreview._(
      read,
      List.unmodifiable(ids.cast<String>()),
      List.unmodifiable(routes),
      value['can_open'] as bool,
      start.leftOpen,
    );
  }
}

/// All wire arguments and receipt expectations belong to the shown version.
final class BatchCommand {
  BatchCommand({
    required this.operation,
    required this.tripId,
    required this.revision,
    required this.viewerRevision,
    required this.status,
    required List<String> ids,
    this.batchId,
    this.transferId,
    this.version = 0,
    this.reason,
  }) : ids = List.unmodifiable(ids),
       requestId = const Uuid().v4();

  final BatchOperation operation;
  final String tripId, requestId, status;
  final String? batchId, transferId, reason;
  final BigInt revision, viewerRevision;
  final int version;
  final List<String> ids;

  Map<String, dynamic> get params => {
    'p_request_id': requestId,
    if (operation == BatchOperation.open) ...{
      'p_trip_id': tripId,
      'p_expected_revision': '$revision',
      'p_confirm_zero_net': status == 'closed',
    } else ...{
      'p_expected_batch_version': '$version',
      if (transferId != null)
        'p_transfer_id': transferId
      else
        'p_batch_id': batchId,
      if (reason != null) 'p_reason': reason,
    },
  };

  void verify(Object? value) {
    if (value is! Map ||
        value['trip_id'] != tripId ||
        value['request_id'] != requestId ||
        value['status'] != status ||
        !validExpenseId(value['batch_id']) ||
        (batchId != null && value['batch_id'] != batchId) ||
        !value.containsKey('transfer_id') ||
        value['transfer_id'] != transferId ||
        value['batch_version'] != '${version + 1}' ||
        value['changed'] != true ||
        (_unsigned(value['revision']) ?? BigInt.zero) <= revision ||
        _unsigned(value['viewer_revision']) == null ||
        _unsigned(value['viewer_revision'])! < viewerRevision ||
        value['affected_ids'] is! List ||
        ids.isEmpty ||
        !listEquals(value['affected_ids'] as List, ids)) {
      throw ExpenseWriteError.unknown;
    }
  }
}

class SettlementBatchRepository {
  const SettlementBatchRepository(this.client);
  final SupabaseClient client;

  /// 남은 사람끼리 나눌 돈이 없으면 `null`이다.
  Future<BatchPreview?> preview(String trip, SettlementRead read) async {
    final Object? value;
    try {
      value = await client
          .rpc('preview_trip_settlement', params: {'p_trip_id': trip})
          .timeout(const Duration(seconds: 20));
    } on PostgrestException catch (e) {
      if (e.message == 'nothing_pending' && read.snapshot.knowsLeavers) {
        return null;
      }
      rethrow;
    }
    return BatchPreview.checked(value, trip, read);
  }

  /// 그사이 다른 사람이 정산을 바꿔 서버가 거절한 것.
  static const _changed = {
    'stale',
    'batch_state',
    'batch_review',
    'batch_active',
    'nothing_received',
    'nobody_left',
  };

  Future<void> execute(BatchCommand command) async {
    try {
      command.verify(
        await client
            .rpc(command.operation.rpc, params: command.params)
            .timeout(const Duration(seconds: 20)),
      );
      if (command.operation == BatchOperation.open) {
        sendTripPushes(client, command.tripId);
      }
    } on PostgrestException catch (e) {
      if (_changed.contains(e.message)) throw ExpenseWriteError.stale;
      if (e.code == 'P0001' || e.code == '42501') {
        throw ExpenseWriteError.denied;
      }
      throw ExpenseWriteError.unknown;
    } on ClientException {
      throw ExpenseWriteError.unknown;
    } on TimeoutException {
      throw ExpenseWriteError.unknown;
    } on FormatException {
      throw ExpenseWriteError.unknown;
    }
  }
}
