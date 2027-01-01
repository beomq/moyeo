import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/global_currency_requests.dart';
import 'package:moyeo/data/repositories/ordered_pages.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Typed Supabase boundary for the global-trip currency ledger contract.
class CurrencyRepository {
  CurrencyRepository({required SupabaseClient client}) : _client = client;

  final SupabaseClient _client;

  Future<Result<List<CurrencyCatalogEntry>, Exception>> listCurrencies({
    bool activeOnly = true,
  }) async {
    try {
      var query = _client
          .from('currency_catalog')
          .select('code,exponent,active');
      if (activeOnly) query = query.eq('active', true);
      final response = await orderedPages(() => query.order('code'), key: 'code');
      return Result.success(
        _rows(response).map(CurrencyCatalogEntry.fromJson).toList(),
      );
    } catch (error) {
      return Result.failure(_failure('통화 목록 조회 실패', error));
    }
  }

  Future<Result<List<ExpenseCurrencyLedger>, Exception>> listLedgers(
    String tripId,
  ) async {
    try {
      final response = await orderedPages(() => _client
          .from('expense_currency_ledger')
          .select(
            'expense_id,original_amount_minor::text,original_currency,'
            'base_amount_minor::text,base_currency,fx_to_base::text,fx_kind,provider,'
            'quoted_at,rate_date,fetched_at,confirmed_by,confirmed_at,'
            'expenses!inner(trip_id)',
          )
          .eq('expenses.trip_id', tripId)
          .order('expense_id'), key: 'expense_id');
      if (response.any((row) => row['expenses']['trip_id'] != tripId)) {
        throw const FormatException('Invalid ledger trip');
      }
      return Result.success(
        _rows(response).map(ExpenseCurrencyLedger.fromJson).toList(),
      );
    } catch (error) {
      return Result.failure(_failure('경비 기록 조회 실패', error));
    }
  }

  Future<Result<List<ExpenseCurrencyDraft>, Exception>> listDrafts(
    String tripId,
  ) async {
    try {
      final response = await orderedPages(() => _client
          .from('expense_currency_drafts')
          .select(
            'id,trip_id,schedule_id,place_id,title,total_amount_minor::text,'
            'currency,paid_by,expense_date,memo,usage_type,participant_ids,'
            'created_by,idempotency_key,created_at,updated_at',
          )
          .eq('trip_id', tripId)
          .order('created_at')
          .order('id'), tripId: tripId);
      return Result.success(
        _rows(response).map(ExpenseCurrencyDraft.fromJson).toList(),
      );
    } catch (error) {
      return Result.failure(_failure('환율을 정하지 않은 경비 조회 실패', error));
    }
  }

  Future<Result<TripCurrencySummary, Exception>> getSummary(
    String tripId,
  ) async {
    try {
      final response = await _client.rpc(
        'trip_currency_summary',
        params: {'p_trip_id': tripId},
      );
      final rows = _rows(response);
      if (rows.length != 1) {
        throw const FormatException('Expected one trip currency summary');
      }
      return Result.success(TripCurrencySummary.fromJson(rows.single));
    } catch (error) {
      return Result.failure(_failure('통화 합계 조회 실패', error));
    }
  }

  Future<Result<String, Exception>> createExpenseV2(
    ExpenseV2Create request,
  ) async {
    try {
      _validateConfirmedWrite(
        fx: request.fx,
        baseAmountMinor: request.baseAmountMinor,
        participantIds: request.participantIds,
        participantAmountsMinor: request.participantAmountsMinor,
      );
      final response = await _client.rpc(
        'create_expense_v2',
        params: request.toRpcParams(),
      );
      return Result.success(_uuidResponse(response));
    } catch (error) {
      return Result.failure(_failure('비용 생성 실패', error));
    }
  }

  Future<Result<String, Exception>> updateExpenseV2Amounts(
    ExpenseV2Update request,
  ) async {
    try {
      _validateConfirmedWrite(
        fx: request.fx,
        baseAmountMinor: request.baseAmountMinor,
        participantIds: request.participantIds,
        participantAmountsMinor: request.participantAmountsMinor,
      );
      final response = await _client.rpc(
        'update_expense_v2_amounts',
        params: request.toRpcParams(),
      );
      return Result.success(_uuidResponse(response));
    } catch (error) {
      return Result.failure(_failure('비용 금액 수정 실패', error));
    }
  }

  Future<Result<String, Exception>> saveDraft(
    ExpenseCurrencyDraftCreate request,
  ) async {
    try {
      if (request.originalAmountMinor.isNegative ||
          request.participantIds.isEmpty ||
          request.participantIds.toSet().length !=
              request.participantIds.length) {
        throw const FormatException('Invalid currency draft');
      }
      final response = await _client.rpc(
        'save_expense_currency_draft',
        params: request.toRpcParams(),
      );
      return Result.success(_uuidResponse(response));
    } catch (error) {
      return Result.failure(_failure('환율을 정하지 않은 경비 저장 실패', error));
    }
  }

  Future<Result<String, Exception>> finalizeDraft(
    ExpenseCurrencyDraftFinalize request,
  ) async {
    try {
      _validateFxForWrite(request.fx);
      if (request.baseAmountMinor.isNegative ||
          request.participantAmountsMinor.isEmpty ||
          request.participantAmountsMinor.any((amount) => amount.isNegative) ||
          request.participantAmountsMinor.fold<BigInt>(
                BigInt.zero,
                (sum, amount) => sum + amount,
              ) !=
              request.baseAmountMinor) {
        throw const FormatException('Invalid finalized draft allocation');
      }
      final response = await _client.rpc(
        'finalize_expense_currency_draft',
        params: request.toRpcParams(),
      );
      return Result.success(_uuidResponse(response));
    } catch (error) {
      return Result.failure(_failure('환율 저장 실패', error));
    }
  }

  Future<Result<String, Exception>> previewBaseCurrencyChange({
    required String tripId,
    required String newBaseCurrency,
    required Map<String, FxSnapshot> rates,
  }) async {
    try {
      for (final rate in rates.values) {
        _validateFxForWrite(rate);
      }
      final response = await _client.rpc(
        'preview_trip_base_currency_change',
        params: {
          'p_trip_id': tripId,
          'p_new_base_currency': newBaseCurrency,
          'p_rates': rates.map(
            (currency, rate) => MapEntry(
              currency,
              rate.toBaseChangeJson(),
            ),
          ),
        },
      );
      return Result.success(_uuidResponse(response));
    } catch (error) {
      return Result.failure(_failure('기준 통화 변경 검토 실패', error));
    }
  }

  Future<Result<bool, Exception>> applyBaseCurrencyChange(
    String reviewId,
  ) async {
    try {
      final response = await _client.rpc(
        'apply_trip_base_currency_change',
        params: {'p_review_id': reviewId},
      );
      if (response is! bool) {
        throw const FormatException('Invalid base currency apply response');
      }
      return Result.success(response);
    } catch (error) {
      return Result.failure(_failure('기준 통화 변경 적용 실패', error));
    }
  }
}

void _validateConfirmedWrite({
  required FxSnapshot fx,
  required BigInt baseAmountMinor,
  required List<String> participantIds,
  required List<BigInt> participantAmountsMinor,
}) {
  _validateFxForWrite(fx);
  if (baseAmountMinor.isNegative ||
      participantIds.isEmpty ||
      participantIds.length != participantAmountsMinor.length ||
      participantIds.toSet().length != participantIds.length ||
      participantAmountsMinor.any((amount) => amount.isNegative) ||
      participantAmountsMinor.fold<BigInt>(
            BigInt.zero,
            (sum, amount) => sum + amount,
          ) !=
          baseAmountMinor) {
    throw const FormatException('Invalid expense participant allocation');
  }
}

void _validateFxForWrite(FxSnapshot fx) {
  if (fx.kind == FxKind.legacyUnknown) {
    throw const FormatException('legacy_unknown cannot be written');
  }
}

List<Map<String, dynamic>> _rows(Object? response) {
  if (response is! List) {
    throw const FormatException('Expected a row list');
  }
  return response.map((row) {
    if (row is Map<String, dynamic>) return row;
    if (row is Map) return Map<String, dynamic>.from(row);
    throw const FormatException('Invalid row');
  }).toList();
}

String _uuidResponse(Object? response) {
  if (response is String && response.isNotEmpty) return response;
  throw const FormatException('Expected a UUID response');
}

Exception _failure(String operation, Object error) {
  if (error is PostgrestException) {
    return Exception('$operation: ${error.message}');
  }
  return Exception('$operation: $error');
}
