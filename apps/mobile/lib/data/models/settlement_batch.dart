part of 'settlement_snapshot.dart';

Object? _freeze(Object? value) => switch (value) {
  Map<String, dynamic> row => Map<String, dynamic>.unmodifiable({
    for (final entry in row.entries) entry.key: _freeze(entry.value),
  }),
  List<dynamic> items => List<Object?>.unmodifiable(items.map(_freeze)),
  _ => value,
};

bool _optionalFlag(Map<String, dynamic> row, String key) =>
    row.containsKey(key) && _flag(row[key]);

BigInt _minor(Object? value) {
  final amount = _unsigned(value);
  if ('$amount' != value || amount.bitLength > 63) {
    throw const FormatException('Invalid batch minor');
  }
  return amount;
}

int _batchVersion(Object? value) {
  final version = int.tryParse(_text(value), radix: 10);
  if (version == null || version < 1 || '$version' != value) {
    throw const FormatException('Invalid batch version');
  }
  return version;
}

DateTime? _stamp(Object? value) => value == null ? null : _instant(value);
String? _optionalId(Object? value) => value == null ? null : _identifier(value);

List<String> _expenseIds(Map<String, dynamic> row) {
  if (!row.containsKey('expense_ids')) return const [];
  final ids = _list(row['expense_ids']).map(_identifier).toList();
  if (ids.length != row['expense_count'] || ids.toSet().length != ids.length) {
    throw const FormatException('Inconsistent batch expenses');
  }
  return List.unmodifiable(ids);
}

/// Unallocated shares, not an adjustment to any frozen transfer.
final class SettlementPending {
  SettlementPending._(Map<String, dynamic> row)
    : expenseCount = _count(row['expense_count']),
      expenseIds = _expenseIds(row),
      totalMinor = _minor(row['outstanding_minor']) {
    if ((expenseCount == 0) != (totalMinor == BigInt.zero)) {
      throw const FormatException('Inconsistent pending amount');
    }
  }

  final int expenseCount;
  final List<String> expenseIds;
  final BigInt totalMinor;
}

/// 서버의 `start`: 지금 정산을 시작할 수 있는지. 이것을 모르는 서버에서는 없다.
final class SettlementStart {
  SettlementStart._(Map<String, dynamic> row)
    : ready = _flag(row['ready']),
      blockers = Set.unmodifiable(_list(row['blockers']).map(_text)),
      waitingFor = Map.unmodifiable({
        for (final item in _list(row['waiting_for']).map(_object))
          _identifier(item['user_id']): (
            expenses: _count(item['expenses']),
            drafts: _count(item['drafts']),
          ),
      }),
      notCounted = Set.unmodifiable(_list(row['not_counted']).map(_identifier)),
      draftsNotCounted = switch (row['drafts_not_counted']) {
        null => 0,
        final value => _count(_object(value)['count']),
      },
      myDraftsNotCounted = switch (row['drafts_not_counted']) {
        null => const {},
        final value => Set.unmodifiable(
          _list(_object(value)['mine']).map(_identifier),
        ),
      },
      leftOpen = _leftOpen(row['left_open']) {
    if (ready != blockers.isEmpty) {
      throw const FormatException('Inconsistent settlement start');
    }
  }

  final bool ready;
  final Set<String> blockers;

  /// 남아 있는 사람 가운데 누가 몇 건을 끝내야 하는지.
  final Map<String, ({int expenses, int drafts})> waitingFor;

  /// 아무도 확인할 수 없어 합계에서 빠지는 경비. 남은 사람끼리의 몫도 들어가지 않는다.
  final Set<String> notCounted;

  /// 환율을 정하지 못한 채 누가 떠나 빠지는 경비의 수와, 그 가운데 내가 적은 것.
  final int draftsNotCounted;
  final Set<String> myDraftsNotCounted;

  /// 지금 시작하면 따로 해결할 돈으로 적힐 것.
  final List<LeftOpen> leftOpen;
}

/// 따로 해결할 돈. 앱은 다시 묻지 않는다. 계정을 지운 사람은 `null`이다.
typedef LeftOpen = ({String? fromUserId, String? toUserId, BigInt amountMinor});

List<LeftOpen> _leftOpen(Object? value) => List.unmodifiable([
  for (final row in _list(value).map(_object))
    (
      fromUserId: _optionalId(row['from_user_id']),
      toUserId: _optionalId(row['to_user_id']),
      amountMinor: _minor(row['amount_minor']),
    ),
]);

/// 누가 떠난 정산을 읽는 서버는 `now`에 지금 상태를 준다. 그때는 예전 이름의 값을
/// 모두 거기서 가져온다. 예전 값은 옛 앱을 위한 것이라 멈춘 것처럼 적힌다.
Map<String, dynamic> _live(Map<String, dynamic> row) {
  final now = _object(row['now']);
  final transfers = [
    for (final t in _list(now['transfers']).map(_object))
      {...t, 'reversed_at': t['returned_at'], 'can_reverse': t['can_return']},
  ];
  final payable =
      now['problem'] == null &&
      const {'open', 'partial'}.contains(now['status']);
  return {
    ...row,
    'status': now['status'],
    'review_reason': now['problem'],
    'can_cancel': now['can_cancel'],
    'transfers': transfers,
    'remaining_transfers': [
      if (payable)
        for (final t in transfers)
          if (t['received_at'] == null) t,
    ],
  };
}

/// Timestamps survive account erasure; actor IDs do not.
final class BatchTransfer {
  BatchTransfer._(Map<String, dynamic> row)
    : id = _identifier(row['transfer_id']),
      fromUserId = _optionalId(row['from_user_id']),
      toUserId = _optionalId(row['to_user_id']),
      amountMinor = _minor(row['amount_minor']),
      receivedAt = _stamp(row['received_at']),
      reversedAt = _stamp(row['reversed_at']),
      canConfirm = _optionalFlag(row, 'can_confirm'),
      canReverse = _optionalFlag(row, 'can_reverse'),
      fromHere = !row.containsKey('from_here') || _flag(row['from_here']),
      toHere = !row.containsKey('to_here') || _flag(row['to_here']) {
    final reason = row['reversal_reason'];
    if (!row.containsKey('from_user_id') ||
        !row.containsKey('to_user_id') ||
        (fromUserId != null && fromUserId == toUserId) ||
        amountMinor == BigInt.zero ||
        (reversed && !received) ||
        (row.containsKey('received_by') &&
            row['received_by'] != (received ? toUserId : null)) ||
        (row.containsKey('reversed_by') &&
            row['reversed_by'] != (reversed ? toUserId : null)) ||
        (row.containsKey('reversal_reason') &&
            (reversed
                ? reason != 'returned' && reason != 'mistaken'
                : reason != null))) {
      throw const FormatException('Inconsistent batch transfer');
    }
  }

  final String id;
  final String? fromUserId, toUserId;
  final BigInt amountMinor;
  final DateTime? receivedAt, reversedAt;
  final bool canConfirm, canReverse;

  /// 아직 여행에 있는지. 이것을 모르는 서버의 정산은 누가 떠나면 멈추므로 참이다.
  final bool fromHere, toHere;
  bool get received => receivedAt != null;
  bool get reversed => reversedAt != null;
}

final class SettlementBatch {
  factory SettlementBatch._(Map<String, dynamic> row) =>
      row['now'] == null
          ? SettlementBatch._read(row, null)
          : SettlementBatch._read(_live(row), _object(row['now']));

  SettlementBatch._read(Map<String, dynamic> row, Map<String, dynamic>? now)
    : live = now != null,
      canFinish = now != null && _flag(now['can_finish']),
      finishedAt = _stamp(now?['finished_at']),
      leftOpen = now == null ? const [] : _leftOpen(now['left_open']),
      id = _identifier(row['batch_id']),
      tripId = _optionalId(row['trip_id']),
      state = _text(row['status']),
      version = _batchVersion(row['batch_version']),
      currency = _text(row['base_currency']),
      exponent = _count(row['exponent']),
      expenseCount = _count(row['expense_count']),
      expenseIds = _expenseIds(row),
      closedAt = _stamp(row['closed_at']),
      reviewReason =
          row['review_reason'] == null ? null : _text(row['review_reason']),
      canCancel = _optionalFlag(row, 'can_cancel'),
      transfers = List.unmodifiable(
        _list(row['transfers']).map((item) => BatchTransfer._(_object(item))),
      ) {
    final payable = state == 'open' || state == 'partial';
    final ids = <String>{};
    final pairs = <(String, String)>{};
    final remaining = <BatchTransfer>[];
    var receipts = 0;
    var reversals = 0;
    for (final t in transfers) {
      final from = t.fromUserId;
      final to = t.toUserId;
      final anonymous = from == null || to == null;
      if (!ids.add(t.id) ||
          (!anonymous && !pairs.add((from, to))) ||
          (anonymous &&
              !live &&
              state != 'cancelled' &&
              reviewReason != 'account_erased') ||
          (t.canConfirm && (!payable || t.received)) ||
          (t.canReverse &&
              (!cancellationRequired || !t.received || t.reversed)) ||
          ((t.canConfirm || t.canReverse) &&
              (to == null || (anonymous && !live) || tripId == null))) {
        throw const FormatException('Invalid batch route or grant');
      }
      if (t.received) receipts++;
      if (t.reversed) reversals++;
      if (payable && !t.received) remaining.add(t);
    }
    final consistent = switch (state) {
      'open' => transfers.isNotEmpty && receipts == 0,
      'partial' =>
        receipts > 0 && receipts < transfers.length && reversals == 0,
      'closed' =>
        finishedAt != null || receipts == transfers.length && reversals == 0,
      'cancelling' => receipts > reversals,
      'cancelled' => receipts == reversals,
      'review' => reviewReason != null,
      _ => false,
    };
    if (!consistent ||
        !_currency.hasMatch(currency) ||
        exponent > 4 ||
        expenseCount == 0 ||
        (payable && closedAt != null) ||
        (reviewReason != null &&
            !live &&
            state != 'review' &&
            state != 'closed') ||
        (canFinish && state != 'partial' && state != 'cancelling') ||
        (canCancel &&
            (tripId == null ||
                reviewReason != null ||
                !(payable || state == 'closed')))) {
      throw const FormatException('Invalid batch state');
    }
    // M06 emits the same route objects in position order, filtered by payable.
    // Do not manufacture instructions if the server omitted or changed one.
    final routes = _list(row['remaining_transfers']);
    if (routes.length != remaining.length) {
      throw const FormatException('Invalid remaining count');
    }
    for (var index = 0; index < routes.length; index++) {
      final actual = BatchTransfer._(_object(routes[index]));
      final expected = remaining[index];
      if (actual.id != expected.id ||
          actual.fromUserId != expected.fromUserId ||
          actual.toUserId != expected.toUserId ||
          actual.amountMinor != expected.amountMinor ||
          actual.received ||
          actual.canConfirm != expected.canConfirm ||
          actual.canReverse) {
        throw const FormatException('Inconsistent remaining transfer');
      }
    }
    remainingTransfers = List.unmodifiable(remaining);
  }

  /// 서버가 누가 떠난 정산도 이어 갈 줄 안다. 할 수 있는 일은 서버의 말만 따른다.
  final bool live;
  final bool canFinish;

  /// '여기서 마무리'로 끝났으면 그때.
  final DateTime? finishedAt;
  final List<LeftOpen> leftOpen;
  final String id, state, currency;
  final String? tripId, reviewReason;
  final int version, exponent, expenseCount;
  final List<String> expenseIds;
  final List<BatchTransfer> transfers;
  late final List<BatchTransfer> remainingTransfers;
  final DateTime? closedAt;
  final bool canCancel;
  bool get cancellationRequired => state == 'cancelling';
  bool get membershipReview =>
      reviewReason == 'departed' || reviewReason == 'account_erased';
  bool get _historical => state == 'closed' || state == 'cancelled';
}

SettlementBatch? _currentBatch(SettlementSnapshot snapshot) {
  final raw = snapshot.activeBatch;
  if (raw == null) return null;
  final current = SettlementBatch._(raw);
  if (current._historical ||
      (current.state != 'review' &&
          (current.currency != snapshot.baseCurrency ||
              current.exponent != snapshot.exponent))) {
    throw const FormatException('Inconsistent active batch');
  }
  return current;
}

List<SettlementBatch> _batchHistory(Object? raw, SettlementBatch? current) {
  final ids = {if (current != null) current.id};
  final routes = {
    if (current != null)
      for (final t in current.transfers) t.id,
  };
  final history = <SettlementBatch>[];
  for (final item in _list(raw)) {
    final batch = SettlementBatch._(_object(item));
    if (!batch._historical ||
        !ids.add(batch.id) ||
        (current != null && batch.canCancel) ||
        batch.transfers.any((t) => !routes.add(t.id))) {
      throw const FormatException('Invalid batch history');
    }
    history.add(batch);
  }
  return List.unmodifiable(history);
}
