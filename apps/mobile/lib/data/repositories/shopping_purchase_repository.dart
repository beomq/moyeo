import 'package:moyeo/core/util/trip_pictures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/money_minor.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final shoppingPurchaseRepositoryProvider = Provider(
  (ref) => ShoppingPurchaseRepository(sl<SupabaseClient>()),
);

typedef ShoppingPrices = ({String? target, String? actual});

extension ShoppingAmounts on ShoppingItem {
  bool get hasTarget => targetPriceText != null || targetPrice != null;
  bool get hasActual => actualPriceText != null || actualPrice != null;
}

typedef PurchaseInput = ({String? minor, bool register, String? rate});

enum PurchaseOutcome { purchased, created, linked, unchecked }

class ShoppingFailure implements Exception {
  const ShoppingFailure(this.message);
  final String message;
}

String? shoppingMinor(String raw, int exponent) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  if (text.length > 24 || text.startsWith('-')) throw const FormatException();
  final minor = MoneyMinor.parse(text, exponent: exponent);
  if (minor > BigInt.parse('9223372036854775807')) {
    throw const FormatException();
  }
  return minor.toString();
}

class ShoppingPurchaseRepository {
  ShoppingPurchaseRepository(this._client);
  final SupabaseClient _client;

  static const stale = ShoppingFailure('목록이 변경됐습니다. 새로고침 후 다시 시도해 주세요.');
  static const unconfirmed = ShoppingFailure(
    '저장을 확인하지 못했습니다. 입력을 유지한 채 다시 시도해 주세요.',
  );
  static bool _validId(String id) =>
      id != '00000000-0000-0000-0000-000000000000' &&
      RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$').hasMatch(id);

  // Exact decimals travel with the workspace page. Numbers only indicate
  // missing legacy text; never round-trip them back into money.
  static Map<String, ShoppingPrices> prices(
    List<ShoppingItem> items,
    Map<String, int> catalog,
  ) {
    final result = <String, ShoppingPrices>{};
    for (final item in items) {
      if (!item.hasTarget && !item.hasActual) continue;
      if (result.containsKey(item.id)) throw stale;
      final digits = catalog[item.currency];
      String? read(String? raw) {
        if (raw == null ||
            digits == null ||
            !RegExp(r'^[0-9]+(?:\.[0-9]+)?$').hasMatch(raw)) {
          return null;
        }
        final decimal =
            raw.contains('.')
                ? raw
                    .replaceFirst(RegExp(r'0+$'), '')
                    .replaceFirst(RegExp(r'\.$'), '')
                : raw;
        try {
          final minor = shoppingMinor(decimal, digits);
          return minor == null
              ? null
              : MoneyMinor.format(BigInt.parse(minor), exponent: digits);
        } on FormatException {
          return null;
        }
      }

      result[item.id] = (
        actual: read(item.actualPriceText),
        target: read(item.targetPriceText),
      );
    }
    return result;
  }

  Future<PurchaseOutcome> purchase({
    required ShoppingItem item,
    required String viewer,
    required String base,
    required PurchaseInput input,
    required String key,
  }) async {
    if (!_validId(key)) throw const ShoppingFailure('구매 요청 번호가 올바르지 않습니다.');
    try {
      final Object? row = await _client
          .rpc(
            'complete_shopping_purchase',
            params: {
              'item_id': item.id,
              'expected_updated_at': item.updatedAt,
              'actual_minor': input.minor,
              'currency': item.currency,
              'add_private': input.register,
              'fx_to_base': input.rate,
              'request_id': key,
            },
          )
          .setHeader('x-shopping-viewer', viewer)
          .setHeader('x-shopping-trip', item.tripId)
          .setHeader('x-shopping-base', base);
      if (row is! Map<String, dynamic> ||
          row['buyer'] != viewer ||
          row['trip_id'] != item.tripId ||
          row['item_id'] != item.id ||
          row['request_id'] != key ||
          row['currency'] != item.currency ||
          row['is_purchased'] != true ||
          !row.containsKey('actual_minor') ||
          row['actual_minor'] != input.minor ||
          !row.containsKey('expense_id') ||
          row['created'] is! bool ||
          !_newer(row, item)) {
        throw unconfirmed;
      }
      final cost = row['expense_id'];
      if (cost == null && !input.register && row['created'] == false) {
        return PurchaseOutcome.purchased;
      }
      if (cost is! String || !_validId(cost)) {
        throw unconfirmed;
      }
      if (row['created'] == false) return PurchaseOutcome.linked;
      if (!input.register) throw unconfirmed;
      return PurchaseOutcome.created;
    } on PostgrestException catch (error) {
      if (error.message == 'stale') throw stale;
      if (error.message == 'purchase_denied' ||
          error.message == 'item_not_found') {
        throw const ShoppingFailure('구매 권한이나 항목이 변경됐습니다. 목록을 새로고침해 주세요.');
      }
      throw unconfirmed;
    }
  }

  bool _newer(Map<String, dynamic> row, ShoppingItem item) {
    final stamp = row['updated_at'];
    return stamp is String &&
        (DateTime.tryParse(stamp)?.isAfter(DateTime.parse(item.updatedAt)) ??
            false);
  }

  Future<Map<String, dynamic>> _one(
    PostgrestTransformBuilder<PostgrestList> query,
  ) async {
    try {
      final rows = await query;
      if (rows.length != 1) throw unconfirmed;
      return rows.single;
    } on TypeError {
      // Empty 204 / malformed JSON can fail in the typed PostgREST decoder.
      throw unconfirmed;
    }
  }

  Future<void> uncheck(ShoppingItem item) async {
    final row = await _one(
      _client
          .from('shopping_items')
          .update({'is_purchased': false})
          .eq('trip_id', item.tripId)
          .eq('id', item.id)
          .eq('is_purchased', true)
          .eq('updated_at', item.updatedAt)
          .select('id,trip_id,is_purchased,updated_at'),
    );
    if (row['id'] != item.id ||
        row['trip_id'] != item.tripId ||
        row['is_purchased'] != false ||
        !_newer(row, item)) {
      throw unconfirmed;
    }
  }

  Future<void> saveItem({
    required String id,
    required String trip,
    required String viewer,
    required ShoppingItem? prior,
    required String name,
    required String category,
    required String? target,
    required String currency,
    required String? memo,
    required String? image,
  }) async {
    final values = {
      'name': name,
      'category': category,
      'target_price': target,
      'currency': currency,
      'memo': memo,
      'image_url': storedPicture(image),
    };
    final table = _client.from('shopping_items');
    final query =
        prior == null
            ? table.insert({
              ...values,
              'id': id,
              'trip_id': trip,
              'created_by': viewer,
            })
            : table
                .update(values)
                .eq('id', id)
                .eq('trip_id', trip)
                .eq('updated_at', prior.updatedAt);
    final row = await _one(query.select('id,trip_id,updated_at'));
    if (row['id'] != id ||
        row['trip_id'] != trip ||
        DateTime.tryParse(
              row['updated_at'] is String ? row['updated_at'] : '',
            ) ==
            null ||
        (prior != null && !_newer(row, prior))) {
      throw unconfirmed;
    }
  }

  Future<void> delete(ShoppingItem item) async {
    final row = await _one(
      _client
          .from('shopping_items')
          .delete()
          .eq('id', item.id)
          .eq('trip_id', item.tripId)
          .eq('updated_at', item.updatedAt)
          .select('id'),
    );
    if (row['id'] != item.id) throw unconfirmed;
  }
}
