import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/models/trip_models.dart' show ExpenseVisibility;

enum SettlementProjectionStatus { ready, review, activeBatch }

typedef SettlementMinorTransfer =
    ({String fromUserId, String toUserId, BigInt amountMinor});

/// A proposal, not a receipt. Null transfers mean no proposal is allowed;
/// an empty list means a verified zero net (possibly offsetting open shares).
final class SettlementProjection {
  SettlementProjection._({
    required this.baseCurrency,
    required this.exponent,
    required this.sharedTotalMinor,
    required this.status,
    required this.reasons,
    required this.balances,
    required this.transfers,
    required Set<SettlementExpenseRow> receipts,
  }) : _receipts = receipts;

  final String baseCurrency;
  final int? exponent;
  final BigInt? sharedTotalMinor;
  final SettlementProjectionStatus status;
  final List<String> reasons;
  final Map<String, SettlementBalance> balances;
  final List<SettlementMinorTransfer>? transfers;
  final Set<SettlementExpenseRow> _receipts;

  /// A grant belongs to this checked row instance, not its ID or a later read.
  bool canConfirmDirectReceipt(SettlementExpenseRow row) =>
      status == SettlementProjectionStatus.ready && _receipts.contains(row);

  /// Totals and routes always come from M/01. Pass all loaded rows (one per
  /// expense, same revision) for receipt controls, never just the UI filter.
  factory SettlementProjection.fromSnapshot(
    SettlementSnapshot snapshot, {
    Map<String, CurrencyCatalogEntry>? catalog,
    Iterable<SettlementExpenseRow> loadedRows = const [],
  }) {
    final book = _Book(snapshot.baseCurrency, snapshot.exponent);
    book.reasons.addAll(snapshot.reasons);
    // M/01 already joins the active catalog. If the caller also has the
    // current catalog, a stale/missing entry must not override that join.
    if (!snapshot.hasValidCurrency ||
        (catalog != null &&
            _exponent(catalog, snapshot.baseCurrency) != snapshot.exponent)) {
      book.reasons.add('currency_mismatch');
    }
    if (!snapshot.hasValidParties) book.reasons.add('invalid_id');
    if (!snapshot.complete && book.reasons.isEmpty) {
      book.reasons.add('incomplete');
    }
    if (snapshot.visibleCount < snapshot.publicCount ||
        snapshot.publicCount != snapshot.ledgerCount ||
        (snapshot.publicCount == 0 &&
            (snapshot.confirmedTotalMinor != BigInt.zero ||
                snapshot.balances.isNotEmpty)) ||
        snapshot.sharedTotalMinor > snapshot.confirmedTotalMinor) {
      book.reasons.add('inconsistent_totals');
    }
    book.total = snapshot.sharedTotalMinor;
    final proof = _BatchProof.read(snapshot, book.reasons);
    final records = _Book.fromRecords(
      loadedRows,
      snapshot.baseCurrency,
      catalog ?? const {},
      proof: proof,
    );
    book.reasons.addAll(records.reasons);
    book.receipts.addAll(records.receipts);
    // An unseen public row can cover one shared payer or nonshared spending,
    // never both. Already loaded rows (even zero amounts) occupy their slots.
    final nonshared = snapshot.confirmedTotalMinor - snapshot.sharedTotalMinor;
    final remaining = snapshot.publicCount - records.publicCount;
    if (proof != null && !proof.matches(remaining)) {
      book.reasons.add('batch_source_mismatch');
    }
    var requiredRows = nonshared > records.nonsharedTotal ? 1 : 0;
    final singleShared =
        snapshot.activeBatch == null &&
        remaining - requiredRows == 1 &&
        snapshot.sharedTotalMinor > records.total;
    for (final b in snapshot.balances) {
      final loaded = records._member(b.userId);
      if (b.paidMinor > loaded.paidMinor) {
        requiredRows++;
      } else if (singleShared) {
        // One receipt has at most one share per nonpayer: fully open or
        // closed. Zero sum fixes the payer's credit, excluding its own share.
        final delta = b.netMinor - loaded.netMinor;
        if (delta != BigInt.zero && delta != loaded.owedMinor - b.owedMinor) {
          book.reasons.add('inconsistent_totals');
        }
      }
      if (book.members.containsKey(b.userId)) book.reasons.add('duplicate_id');
      book.members[b.userId] = b;
    }
    final full = remaining == 0;
    if (records.nonsharedTotal > nonshared ||
        requiredRows > remaining ||
        records.visibleCount - records.publicCount >
            snapshot.visibleCount - snapshot.publicCount ||
        (full && records.members.length != book.members.length)) {
      book.reasons.add('inconsistent_totals');
    }
    // Only unseen open shares can change net. Each credit needs another
    // person's debt and vice versa; finish checks zero sum across all users,
    // including those with no loaded rows (whose loaded amounts are zero).
    for (final loaded in records.members.values) {
      final whole = book.members[loaded.userId];
      if (whole == null) {
        book.reasons.add('inconsistent_totals');
        continue;
      }
      final paid = whole.paidMinor - loaded.paidMinor;
      final owed = whole.owedMinor - loaded.owedMinor;
      final delta = whole.netMinor - loaded.netMinor;
      if (paid.isNegative ||
          owed.isNegative ||
          (snapshot.activeBatch == null && (delta < -owed || delta > paid))) {
        book.reasons.add('inconsistent_totals');
      }
    }
    return book.finish(activeBatch: snapshot.activeBatch != null);
  }

  /// Reconcile a complete set of records, never a filtered list or one page.
  /// Only the versioned snapshot also knows about drafts and active batches.
  factory SettlementProjection.fromExpenses(
    Iterable<SettlementExpenseRow> rows, {
    required String baseCurrency,
    required Map<String, CurrencyCatalogEntry> catalog,
  }) => _Book.fromRecords(rows, baseCurrency, catalog).finish();
}

/// M06 replaces (does not augment) the snapshot net with frozen, unreceived
/// routes. New shares stay in pending. Neither scope is a new matching input.
final class _BatchProof {
  _BatchProof(this.batch, SettlementPending pending)
    : sources = batch.expenseIds.toSet(),
      waiting = pending.expenseIds.toSet(),
      pendingMinor = pending.totalMinor;

  final SettlementBatch batch;
  final Set<String> sources, waiting;
  BigInt pendingMinor;
  final _original = <String, BigInt>{};
  bool _valid = true;

  static _BatchProof? read(SettlementSnapshot snapshot, Set<String> reasons) {
    final raw = snapshot.activeBatch;
    // A pre-M06 presence marker blocks matching but has no routes or grants.
    if (raw == null || (raw.length == 1 && raw.containsKey('id'))) return null;
    try {
      final batch = snapshot.batch!;
      // 떠난 사람을 빼고 시작한 정산은 이체만으로 몫을 맞춰 볼 수 없다. 할 수 있는
      // 일은 서버가 따로 말해 준다.
      if (batch.live && !snapshot.complete) return null;
      if (batch.state == 'review') {
        reasons.add(batch.reviewReason!);
        return null;
      }
      final pending = snapshot.pending;
      if (pending != null &&
          batch.tripId != null &&
          batch.expenseIds.length == batch.expenseCount &&
          pending.expenseIds.length == pending.expenseCount) {
        final proof = _BatchProof(batch, pending);
        if (!proof.sources.any(proof.waiting.contains) &&
            proof._checkRoutes(snapshot.balances)) {
          return proof;
        }
      }
    } on FormatException {
      // Keep the readable rows. Invalid evidence is not a zero balance.
      reasons.add('batch_source_mismatch');
      return null;
    }
    reasons.add('batch_source_mismatch');
    return null;
  }

  bool _checkRoutes(List<SettlementBalance> balances) {
    final residual = {for (final b in balances) b.userId: b.netMinor};
    if (residual.length != balances.length) return false;
    for (final t in batch.transfers) {
      final from = t.fromUserId, to = t.toUserId;
      if (from == null || to == null) return false;
      final debit = residual[from], credit = residual[to];
      if (debit == null || credit == null) return false;
      // A frozen net participant cannot be both debtor and creditor.
      final sent = _original[from] ?? BigInt.zero;
      final received = _original[to] ?? BigInt.zero;
      if (sent.isNegative || received > BigInt.zero) return false;
      // During cancellation the SQL still counts unpaid routes, but there
      // are no payment instructions. Returned receipts remain received.
      if (!t.received) {
        residual[from] = debit + t.amountMinor;
        residual[to] = credit - t.amountMinor;
      }
      _original[from] = sent + t.amountMinor;
      _original[to] = received - t.amountMinor;
    }
    return residual.values.every((n) => n == BigInt.zero);
  }

  void include(SettlementExpenseRow row) {
    final e = row.expense;
    final source = sources.remove(e.id);
    final queued = waiting.remove(e.id);
    final settled = e.settlementStatus == 'settled';
    if (e.tripId != batch.tripId ||
        source != (row.batchId == batch.id) ||
        queued != (row.isShared && row.settlementKind == SettlementKind.open) ||
        (row.waiting && !queued) ||
        (row.settlementKind == SettlementKind.batch && !source && !settled) ||
        (source &&
            (row.settlementKind != SettlementKind.batch ||
                row.legacyClosed ||
                settled != (batch.closedAt != null)))) {
      _valid = false;
    }
    if (!source && !queued) return;
    if (!row.isShared || row.reasons.isNotEmpty || row.serverReceiptGrant) {
      _valid = false;
      return;
    }
    var amount = BigInt.zero;
    for (final share in row.shares) {
      if (share.isSettled || share.userId == e.paidBy) continue;
      final minor = share.amountMinor!;
      amount += minor;
      if (source) {
        final id = share.userId;
        _original[id] = (_original[id] ?? BigInt.zero) - minor;
      }
    }
    if (amount == BigInt.zero) _valid = false;
    if (source) {
      _original[e.paidBy] = (_original[e.paidBy] ?? BigInt.zero) + amount;
    } else {
      pendingMinor -= amount;
    }
  }

  // Never infer the individual shares of an unseen row. Once all frozen
  // sources are present, check even received routes against original shares.
  bool matches(int unseen) =>
      _valid &&
      sources.length + waiting.length <= unseen &&
      (waiting.isEmpty
          ? pendingMinor == BigInt.zero
          : pendingMinor >= BigInt.from(waiting.length)) &&
      (sources.isNotEmpty || _original.values.every((n) => n == BigInt.zero));
}

int? _exponent(Map<String, CurrencyCatalogEntry> catalog, String code) {
  final entry = catalog[code];
  if (entry == null ||
      !entry.active ||
      entry.code != code ||
      entry.exponent < 0 ||
      entry.exponent > 4) {
    return null;
  }
  return entry.exponent;
}

final class _Book {
  _Book(this.currency, this.exponent);

  int publicCount = 0;
  int visibleCount = 0;
  var nonsharedTotal = BigInt.zero;

  factory _Book.fromRecords(
    Iterable<SettlementExpenseRow> rows,
    String baseCurrency,
    Map<String, CurrencyCatalogEntry> catalog, {
    _BatchProof? proof,
  }) {
    final book = _Book(baseCurrency, _exponent(catalog, baseCurrency));
    final ids = <String>{};
    final participantIds = <String>{};
    String? trip;
    for (final row in rows) {
      proof?.include(row);
      final expense = row.expense;
      book.visibleCount++;
      final public = expense.visibility == ExpenseVisibility.trip;
      if (public) book.publicCount++;
      trip ??= expense.tripId;
      if (expense.tripId != trip) book.reasons.add('trip_mismatch');
      if (!ids.add(expense.id)) book.reasons.add('duplicate_id');
      for (final participant in row.participants.values) {
        if (!participantIds.add(participant.id)) {
          book.reasons.add('duplicate_participant');
        }
      }
      book.reasons.addAll(row.reasons);
      if (row.reasons.isNotEmpty) continue;
      final ledger = row.ledger;
      if (ledger == null) {
        if (public) book.reasons.add('legacy');
        continue;
      }
      final base = book.exponent;
      final original = _exponent(catalog, expense.currency);
      if (ledger.baseCurrency != baseCurrency ||
          original == null ||
          base == null ||
          !row.matchesDisplay(original, base)) {
        book.reasons.add('currency_mismatch');
        continue;
      }
      if (!row.isShared) {
        if (public) book.nonsharedTotal += ledger.baseAmountMinor;
        continue;
      }
      book.record(row, ledger.baseAmountMinor);
      if (row.serverReceiptGrant &&
          (row.settlementKind == SettlementKind.open ||
              row.settlementKind == SettlementKind.direct)) {
        book.receipts.add(row);
      }
    }
    return book;
  }

  final String currency;
  final int? exponent;
  final reasons = <String>{};
  final members = <String, SettlementBalance>{};
  final receipts = <SettlementExpenseRow>{};
  var total = BigInt.zero;

  SettlementBalance _member(String id) =>
      members[id] ??
      (
        userId: id,
        paidMinor: BigInt.zero,
        owedMinor: BigInt.zero,
        netMinor: BigInt.zero,
      );

  void record(SettlementExpenseRow row, BigInt amount) {
    final payer = row.expense.paidBy;
    var outstanding = BigInt.zero;
    for (final share in row.shares) {
      final id = share.userId;
      // Only reconciled rows enter this book, including exact zero shares.
      final minor = share.amountMinor!;
      final open =
          id != payer &&
          !share.isSettled &&
          row.settlementKind == SettlementKind.open;
      final debt = open ? minor : BigInt.zero;
      outstanding += debt;
      final person = _member(id);
      members[id] = (
        userId: id,
        paidMinor: person.paidMinor,
        owedMinor: person.owedMinor + minor,
        netMinor: person.netMinor - debt,
      );
    }
    total += amount;
    final person = _member(payer);
    members[payer] = (
      userId: payer,
      paidMinor: person.paidMinor + amount,
      owedMinor: person.owedMinor,
      netMinor: person.netMinor + outstanding,
    );
  }

  SettlementProjection finish({bool activeBatch = false}) {
    if (exponent case null || < 0 || > 4) {
      reasons.add('currency_mismatch');
    }
    var net = BigInt.zero;
    var paid = BigInt.zero;
    var owed = BigInt.zero;
    for (final b in members.values) {
      net += b.netMinor;
      paid += b.paidMinor;
      owed += b.owedMinor;
      if (b.netMinor > b.paidMinor || -b.netMinor > b.owedMinor) {
        reasons.add('invalid_net');
      }
    }
    if (net != BigInt.zero || paid != total || owed != total) {
      reasons.add('sum_mismatch');
    }
    List<SettlementMinorTransfer>? proposal;
    if (reasons.isEmpty && !activeBatch) {
      proposal = _match(members.values);
      if (proposal == null) reasons.add('residual_balance');
    }
    return SettlementProjection._(
      baseCurrency: currency,
      exponent: exponent,
      sharedTotalMinor: reasons.isEmpty ? total : null,
      status:
          reasons.isNotEmpty
              ? SettlementProjectionStatus.review
              : activeBatch
              ? SettlementProjectionStatus.activeBatch
              : SettlementProjectionStatus.ready,
      reasons: List.unmodifiable(reasons),
      balances: reasons.isEmpty ? Map.unmodifiable(members) : const {},
      transfers: proposal,
      receipts:
          reasons.isEmpty && !activeBatch
              ? Set.unmodifiable(receipts)
              : const {},
    );
  }
}

final class _Residual {
  _Residual(SettlementBalance balance)
    : id = balance.userId,
      amount = balance.netMinor.abs();

  final String id;
  BigInt amount;

  static int compare(_Residual a, _Residual b) {
    final order = b.amount.compareTo(a.amount);
    return order == 0 ? a.id.compareTo(b.id) : order;
  }
}

List<SettlementMinorTransfer>? _match(Iterable<SettlementBalance> balances) {
  final debtors = <_Residual>[];
  final creditors = <_Residual>[];
  for (final b in balances) {
    if (b.netMinor == BigInt.zero) continue;
    (b.netMinor.isNegative ? debtors : creditors).add(_Residual(b));
  }
  debtors.sort(_Residual.compare);
  creditors.sort(_Residual.compare);
  final transfers = <SettlementMinorTransfer>[];
  var i = 0;
  var j = 0;
  while (i < debtors.length && j < creditors.length) {
    final from = debtors[i];
    final to = creditors[j];
    final amount = from.amount < to.amount ? from.amount : to.amount;
    transfers.add((fromUserId: from.id, toUserId: to.id, amountMinor: amount));
    from.amount -= amount;
    to.amount -= amount;
    if (from.amount == BigInt.zero) i++;
    if (to.amount == BigInt.zero) j++;
  }
  if (i != debtors.length || j != creditors.length) return null;
  return List.unmodifiable(transfers);
}
