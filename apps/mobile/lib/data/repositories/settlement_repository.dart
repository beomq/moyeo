import 'package:moyeo/core/util/settlement_projection.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef _Cursor = ({String date, String id});
typedef _Json = Map<String, dynamic>;

/// A single published revision. A detail may be outside [rows]; it participates
/// in integrity checks but never advances the list cursor or inflates its count.
final class SettlementRead {
  SettlementRead._(this._owner, _Window window)
    : snapshot = window.snapshot,
      catalog = window.catalog,
      drafts = window.drafts,
      rows = List.unmodifiable(window.listed.values),
      complete = window.finished,
      byExpenseId = Map.unmodifiable({...window.listed, ...window.details}) {
    ledgers = Map.unmodifiable({
      for (final entry in byExpenseId.entries)
        if (entry.value.ledger case final ledger?) entry.key: ledger,
    });
    _projection = SettlementProjection.fromSnapshot(
      snapshot,
      catalog: catalog,
      loadedRows: byExpenseId.values,
    );
  }

  final SettlementRepository _owner;
  final SettlementSnapshot snapshot;
  final Map<String, CurrencyCatalogEntry> catalog;
  final List<ExpenseCurrencyDraft> drafts;
  final List<SettlementExpenseRow> rows;
  final Map<String, SettlementExpenseRow> byExpenseId;
  late final Map<String, ExpenseCurrencyLedger> ledgers;
  late final SettlementProjection _projection;
  final bool complete;

  /// 이 경비에 대해 아직 누가 답해야 하는 것. 떠난 사람을 빼고 정산할 줄 아는 서버는
  /// 경비에 표시를 남겨 두고도 정산을 막지 않으므로, 막는다고 말한 것만 남긴다.
  List<String> questions(SettlementExpenseRow row) {
    if (!snapshot.knowsLeavers) return row.reasons;
    if (row.batchId != null) return const [];
    final asked = [
      for (final reason in row.reasons)
        if (reason != 'departed') reason,
    ];
    final start = snapshot.start;
    if (start == null) return asked;
    final payerAnswers = asked.every((reason) => reason == 'ambiguous_status');
    final who = payerAnswers ? row.expense.paidBy : row.expense.createdBy;
    return !start.notCounted.contains(row.expense.id) &&
            asked.any(start.blockers.contains) &&
            start.waitingFor.containsKey(who)
        ? asked
        : const [];
  }

  bool get current => _owner.isCurrent() && identical(_owner._published, this);
  SettlementProjection? get projection => current ? _projection : null;
  bool canConfirmDirectReceipt(SettlementExpenseRow row) =>
      row.expense.paidBy == _owner.viewerId &&
      projection?.canConfirmDirectReceipt(row) == true;
}

class _Window {
  _Window(this.snapshot, this.catalog, this.drafts);
  final SettlementSnapshot snapshot;
  final Map<String, CurrencyCatalogEntry> catalog;
  final List<ExpenseCurrencyDraft> drafts;
  final listed = <String, SettlementExpenseRow>{};
  final details = <String, SettlementExpenseRow>{};
  _Cursor? after;
  bool finished = false;
}

class _Stale implements Exception {}

/// Owned by one viewer generation and trip. Never persisted. Independent
/// consumers queue behind the same page rather than walking separate cursors.
final class SettlementRepository {
  SettlementRepository({
    required SupabaseClient client,
    required this.viewerId,
    required this.tripId,
    required this.isCurrent,
  }) : _client = client,
       _currency = CurrencyRepository(client: client);

  final SupabaseClient _client;
  final CurrencyRepository _currency;
  final String viewerId;
  final String tripId;
  final bool Function() isCurrent;
  int _epoch = 0;
  _Window? _window;
  SettlementRead? _published;
  Future<SettlementRead>? _flight;
  (bool, bool, String?)? _intent;

  void invalidate() {
    _epoch++;
    _window = null;
    _published = null;
    _flight = null;
  }

  void _check(int epoch) {
    if (epoch != _epoch || !isCurrent() || viewerId.isEmpty || tripId.isEmpty) {
      throw const FormatException('정산 조회가 취소됐어요.');
    }
  }

  Future<SettlementRead> read({
    bool all = false,
    bool next = false,
    String? detailId,
  }) {
    final epoch = _epoch;
    final pending = _flight;
    final intent = (all, next, detailId);
    if (pending != null) {
      if (intent == _intent) return pending;
      return pending.then((_) {
        _check(epoch);
        return read(all: all, next: next, detailId: detailId);
      });
    }
    final existing = _published;
    if (existing != null && existing.current && detailId == null &&
        (existing.complete || (!next && !all))) {
      return Future.value(existing);
    }
    _published = null;
    _intent = intent;
    return _flight = _load(epoch, all, detailId).whenComplete(() {
      if (epoch == _epoch) _flight = null;
    });
  }

  Future<SettlementRead> _load(int epoch, bool all, String? detailId) async {
    for (var attempt = 0; ; attempt++) {
      try {
        _check(epoch);
        final data = _window ?? await _start(epoch);
        _check(epoch);
        if (!data.finished && (detailId == null || data.listed.isEmpty)) {
          do {
            await _page(data, epoch);
            _check(epoch);
          } while (all && !data.finished);
        }
        if (detailId != null) await _detail(data, detailId, epoch);
        _check(epoch);
        _window = data;
        return _published = SettlementRead._(this, data);
      } catch (error) {
        _check(epoch);
        _window = null;
        if (error is! _Stale &&
            !(error is PostgrestException && error.message == 'stale')) {
          rethrow;
        }
        if (attempt != 0) {
          throw const FormatException('정산 내역이 변경됐어요. 다시 시도해 주세요.');
        }
      }
    }
  }

  Future<SettlementSnapshot> _snapshot() async =>
      SettlementSnapshot.fromJson(await _client.rpc(
        'trip_settlement_snapshot', params: {'p_trip_id': tripId},
      ) as _Json);

  Future<_Window> _start(int epoch) async {
    final snapshot = await _snapshot();
    _check(epoch);
    final (currencies, drafts) = await (
      _currency.listCurrencies(),
      _currency.listDrafts(tripId),
    ).wait;
    _check(epoch);
    final entries = currencies.when(success: (v) => v, failure: (e) => throw e);
    final catalog = {for (final entry in entries) entry.code: entry};
    final list = drafts.when(success: (v) => v, failure: (e) => throw e);
    if (catalog.length != entries.length || list.any((d) => d.tripId != tripId)) {
      throw const FormatException('잘못된 통화 또는 여행 정보예요.');
    }
    // The first page rechecks both revisions *after* all draft pages.
    return _Window(snapshot, Map.unmodifiable(catalog), List.unmodifiable(list));
  }

  SettlementExpenseRow _parse(_Json json) {
    final ledger = json['ledger'];
    if (ledger != null && (ledger is! _Json || ledger['fx_to_base'] is! String)) {
      throw const FormatException('Invalid decimal FX');
    }
    final row = SettlementExpenseRow.fromJson(json);
    final expense = row.expense;
    if (expense.tripId != tripId ||
        (expense.visibility == ExpenseVisibility.private && expense.createdBy != viewerId) ||
        (row.serverReceiptGrant && expense.paidBy != viewerId)) {
      throw const FormatException('Invalid settlement scope');
    }
    return row;
  }

  Future<void> _page(_Window data, int epoch) async {
    final s = data.snapshot;
    final page = await _client.rpc('trip_expense_page', params: {
      'p_trip_id': tripId,
      'p_revision': '${s.revision}',
      'p_viewer_revision': '${s.viewerRevision}',
      'p_after_date': data.after?.date,
      'p_after_id': data.after?.id,
      'p_limit': 100,
    }) as _Json;
    _check(epoch);
    if (page['revision'] != '${s.revision}' ||
        page['viewer_revision'] != '${s.viewerRevision}') {
      throw _Stale();
    }
    final rows = page['rows'] as List;
    if (!page.containsKey('next') || rows.length > 100) throw _Stale();
    for (final json in rows) {
      final row = _parse(json as _Json);
      final id = row.expense.id;
      final date = row.expense.expenseDate;
      final prior = data.after;
      if (data.listed.containsKey(id) || (prior != null &&
          (date.compareTo(prior.date) < 0 ||
           (date == prior.date && id.compareTo(prior.id) <= 0)))) {
        throw const FormatException('Invalid settlement page order');
      }
      data.listed[id] = row;
      data.details.remove(id);
      data.after = (id: id, date: date);
    }
    final next = page['next'];
    final count = data.listed.length;
    if (next != null) {
      if (count >= s.visibleCount || rows.length != 100 ||
          next['id'] != data.after?.id || next['expense_date'] != data.after?.date) {
        throw _Stale();
      }
      return;
    }
    final public = data.listed.values.where((row) =>
        row.expense.visibility == ExpenseVisibility.trip);
    if (count != s.visibleCount || public.length != s.publicCount ||
        public.where((row) => row.ledger != null).length != s.ledgerCount ||
        data.details.isNotEmpty) {
      throw _Stale();
    }
    data.finished = true;
  }

  Future<void> _detail(_Window data, String id, int epoch) async {
    final json = await _client.rpc('trip_expense_detail', params: {
      'p_trip_id': tripId, 'p_expense_id': id,
    }) as _Json;
    _check(epoch);
    final row = _parse(json);
    if (row.expense.id != id) throw const FormatException('Invalid detail ID');
    final after = await _snapshot();
    _check(epoch);
    final before = data.snapshot;
    if (after.revision != before.revision ||
        after.viewerRevision != before.viewerRevision ||
        after.visibleCount != before.visibleCount ||
        after.publicCount != before.publicCount ||
        after.ledgerCount != before.ledgerCount) {
      throw _Stale();
    }
    if (data.listed.containsKey(id)) {
      data.listed[id] = row;
    } else {
      if (data.finished) throw _Stale();
      data.details[id] = row;
    }
  }
}
