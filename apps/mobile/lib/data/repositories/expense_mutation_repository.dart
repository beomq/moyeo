import 'dart:convert';

import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

enum ExpenseOperation {
  create('create_expense_v2'),
  draft('save_expense_currency_draft'),
  personal('save_private_expense'),
  change('save_expense_change'),
  review('review_expense'),
  receipt('set_direct_receipt');

  const ExpenseOperation(this.rpc);
  final String rpc;
}

bool validExpenseId(Object? id) =>
    id is String &&
    RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    ).hasMatch(id) &&
    id != '00000000-0000-0000-0000-000000000000';

/// Freeze nested lists/maps as well as the two version strings for replay.
final class ExpenseCommand {
  ExpenseCommand(this.operation, this.tripId, Map<String, Object?> params)
    : payload = jsonEncode(params),
      requestId = const Uuid().v4();

  final ExpenseOperation operation;
  final String tripId;
  final String payload;
  final String requestId;
  bool get scalar =>
      operation == ExpenseOperation.create ||
      operation == ExpenseOperation.draft;
  Map<String, dynamic> get params => {
    ...jsonDecode(payload) as Map<String, dynamic>,
    if (scalar) 'p_idempotency_key': requestId else 'p_request_id': requestId,
  };
  bool sameIntent(ExpenseCommand other) =>
      operation == other.operation &&
      tripId == other.tripId &&
      payload == other.payload;

  bool get isPrivateCreate =>
      operation == ExpenseOperation.personal && params['p_expense_id'] == null;

  // Only for matching an unresolved create. Never rebase its wire payload.
  bool samePrivateCreateInput(ExpenseCommand other) {
    if (!isPrivateCreate || !other.isPrivateCreate || tripId != other.tripId) {
      return false;
    }
    String input(ExpenseCommand command) => jsonEncode(
      (jsonDecode(command.payload) as Map<String, dynamic>)
        ..remove('p_expected_revision')
        ..remove('p_expected_viewer_revision'),
    );
    return input(this) == input(other);
  }

  bool get affectsSpending => switch (operation) {
    ExpenseOperation.receipt || ExpenseOperation.draft => false,
    ExpenseOperation.review => params['p_decision'] == 'ledger',
    _ => true,
  };
}

enum ExpenseWriteError implements Exception {
  stale('내역이 변경되었습니다. 새로고침한 뒤 다시 확인해 주세요.'),
  denied('저장할 수 없습니다. 권한과 정산 상태를 확인해 주세요.'),
  unknown('저장 결과를 확인하지 못했습니다. 값을 바꾸지 않고 다시 시도해 주세요.');

  const ExpenseWriteError(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef ExpenseDecimals =
    ({String amount, String rate, BigInt base, Map<String, BigInt> shares});

class ExpenseMutationRepository {
  const ExpenseMutationRepository(this.client);
  final SupabaseClient client;

  // Compatibility JSON numbers are display-only. For records without a
  // ledger, ask PostgREST for decimal text, including the old allocations.
  Future<ExpenseDecimals> decimals(
    SettlementExpenseRow row,
    int original,
    int base,
  ) async {
    final e = row.expense;
    final data =
        await client
            .from('expenses')
            .select(
              'id,trip_id,currency,total_amount::text,amount_base::text,fx_rate::text,expense_participants(user_id,amount::text)',
            )
            .eq('trip_id', e.tripId)
            .eq('id', e.id)
            .single();
    if (data['id'] != e.id ||
        data['trip_id'] != e.tripId ||
        data['currency'] != e.currency) {
      throw ExpenseWriteError.stale;
    }
    String decimal(Object? text) {
      if (text is! String || !RegExp(r'^\d+(\.\d+)?$').hasMatch(text)) {
        throw ExpenseWriteError.unknown;
      }
      return text.contains('.')
          ? text.replaceFirst(RegExp(r'\.?0+$'), '')
          : text;
    }

    final participants = data['expense_participants'] as List;
    final shares = {
      for (final p in participants)
        p['user_id'] as String: MoneyMinor.parse(
          decimal(p['amount']),
          exponent: base,
        ),
    };
    if (shares.length != participants.length ||
        shares.length != row.participants.length ||
        !shares.keys.every(row.participants.containsKey)) {
      throw ExpenseWriteError.stale;
    }
    final amount = MoneyMinor.parse(
      decimal(data['total_amount']),
      exponent: original,
    );
    return (
      amount: MoneyMinor.format(amount, exponent: original),
      rate: decimal(data['fx_rate']),
      base: MoneyMinor.parse(decimal(data['amount_base']), exponent: base),
      shares: Map<String, BigInt>.unmodifiable(shares),
    );
  }

  static bool _version(Object? value) =>
      value is String &&
      RegExp(r'^(0|[1-9]\d{0,18})$').hasMatch(value) &&
      BigInt.parse(value) <= BigInt.parse('9223372036854775807');

  // The shared T8 row collapses historical closures and real batches. Do
  // not infer a reopen permission from settlement_kind alone.
  Future<bool> wasKeptClosed(SettlementExpenseRow row) async {
    final expense = row.expense;
    final raw = await client.rpc(
      'trip_expense_detail',
      params: {'p_trip_id': expense.tripId, 'p_expense_id': expense.id},
    );
    return raw is Map &&
        raw['trip_id'] == expense.tripId &&
        raw['id'] == expense.id &&
        raw['paid_by'] == expense.paidBy &&
        raw['settlement_kind'] == 'batch' &&
        raw.containsKey('batch_id') &&
        raw['batch_id'] == null &&
        raw['legacy_closed'] == true;
  }

  Future<String> execute(ExpenseCommand command) async {
    final args = command.params;
    final expected = args['p_expense_id'];
    if (!validExpenseId(command.tripId) ||
        (command.operation != ExpenseOperation.receipt &&
            args['p_trip_id'] != command.tripId) ||
        (!command.scalar &&
            (expected != null ||
                command.operation != ExpenseOperation.personal) &&
            !validExpenseId(expected))) {
      throw ExpenseWriteError.denied;
    }
    Object? raw;
    try {
      raw = await client
          .rpc(command.operation.rpc, params: args)
          .timeout(const Duration(seconds: 20));
    } on PostgrestException catch (error) {
      if (error.message == 'stale') throw ExpenseWriteError.stale;
      if (error.code == 'P0001' || error.code == '42501') {
        throw ExpenseWriteError.denied;
      }
      throw ExpenseWriteError.unknown;
    } on Exception {
      throw ExpenseWriteError.unknown;
    }
    if (command.scalar) {
      if (!validExpenseId(raw)) throw ExpenseWriteError.unknown;
      return raw as String;
    }
    if (raw is! Map<String, dynamic> ||
        raw['trip_id'] != command.tripId ||
        !validExpenseId(raw['expense_id']) ||
        (expected != null && raw['expense_id'] != expected) ||
        raw['affected_ids'] is! List ||
        (raw['affected_ids'] as List).length != 1 ||
        raw['affected_ids'][0] != raw['expense_id'] ||
        !_version(raw['revision']) ||
        !_version(raw['viewer_revision']) ||
        raw['changed'] != true) {
      throw ExpenseWriteError.unknown;
    }
    final expectedRevision = BigInt.parse(
      args['p_expected_revision'] as String,
    );
    final revision = BigInt.parse(raw['revision'] as String);
    final viewerRevision = BigInt.parse(raw['viewer_revision'] as String);
    final expectedViewer = args['p_expected_viewer_revision'] as String?;
    if (revision < expectedRevision ||
        (expectedViewer != null &&
            viewerRevision < BigInt.parse(expectedViewer)) ||
        (revision == expectedRevision &&
            (expectedViewer == null ||
                viewerRevision == BigInt.parse(expectedViewer)))) {
      throw ExpenseWriteError.unknown;
    }
    return raw['expense_id'] as String;
  }
}
