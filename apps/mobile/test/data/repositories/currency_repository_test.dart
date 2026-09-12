import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/global_currency_models.dart';
import 'package:moyeo/data/models/global_currency_requests.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('CurrencyRepository write boundary', () {
    test('create v2 sends the exact RPC and lossless provenance payload', () async {
      final fixture = _fixture((request) => _json('expense-1'));
      addTearDown(fixture.client.dispose);

      final result = await fixture.repository.createExpenseV2(
        ExpenseV2Create(
          tripId: 'trip-1',
          title: 'Dinner',
          originalAmountMinor: BigInt.from(10000),
          originalCurrency: 'CHF',
          baseAmountMinor: BigInt.from(160000),
          fx: FxSnapshot.reference(
            rate: '1600.000000000000',
            provider: 'ecb',
            quotedAt: DateTime.parse('2026-09-11T10:00:00Z'),
            rateDate: '2026-09-11',
            fetchedAt: DateTime.parse('2026-09-11T10:01:00Z'),
          ),
          paidBy: 'user-1',
          expenseDate: '2026-09-11',
          usageType: ExpenseUsageType.shared,
          participantIds: const ['user-1', 'user-2', 'user-3'],
          participantAmountsMinor: [
            BigInt.from(53334),
            BigInt.from(53333),
            BigInt.from(53333),
          ],
          idempotencyKey: 'create-1',
        ),
      );

      expect(_success(result), 'expense-1');
      expect(fixture.requests.single.endpoint, 'create_expense_v2');
      expect(fixture.requests.single.json, {
        'p_trip_id': 'trip-1',
        'p_schedule_id': null,
        'p_place_id': null,
        'p_title': 'Dinner',
        'p_original_amount_minor': '10000',
        'p_original_currency': 'CHF',
        'p_base_amount_minor': '160000',
        'p_fx_to_base': '1600.000000000000',
        'p_fx_kind': 'reference',
        'p_provider': 'ecb',
        'p_quoted_at': '2026-09-11T10:00:00.000Z',
        'p_rate_date': '2026-09-11',
        'p_fetched_at': '2026-09-11T10:01:00.000Z',
        'p_paid_by': 'user-1',
        'p_expense_date': '2026-09-11',
        'p_memo': null,
        'p_usage_type': 'shared',
        'p_participant_ids': ['user-1', 'user-2', 'user-3'],
        'p_participant_amounts_minor': ['53334', '53333', '53333'],
        'p_idempotency_key': 'create-1',
      });
    });

    test('same-currency true rate 1 is explicit on update', () async {
      final fixture = _fixture((request) => _json('expense-1'));
      addTearDown(fixture.client.dispose);

      await fixture.repository.updateExpenseV2Amounts(
        ExpenseV2Update(
          expenseId: 'expense-1',
          originalAmountMinor: BigInt.one,
          originalCurrency: 'KWD',
          baseAmountMinor: BigInt.one,
          fx: FxSnapshot.sameCurrency(),
          participantIds: const ['user-1'],
          participantAmountsMinor: [BigInt.one],
        ),
      );

      expect(fixture.requests.single.endpoint, 'update_expense_v2_amounts');
      expect(fixture.requests.single.json['p_fx_to_base'], '1');
      expect(fixture.requests.single.json['p_fx_kind'], 'same_currency');
      expect(fixture.requests.single.json['p_provider'], isNull);
      expect(fixture.requests.single.json['p_original_amount_minor'], '1');
    });

    test('save/finalize draft and preview/apply use canonical APIs', () async {
      final responses = ['draft-1', 'expense-1', 'review-1', true];
      final fixture = _fixture((request) => _json(responses.removeAt(0)));
      addTearDown(fixture.client.dispose);

      await fixture.repository.saveDraft(
        ExpenseCurrencyDraftCreate(
          tripId: 'trip-1',
          title: 'No rate',
          originalAmountMinor: BigInt.from(10000),
          originalCurrency: 'EUR',
          paidBy: 'user-1',
          expenseDate: '2026-09-11',
          usageType: ExpenseUsageType.shared,
          participantIds: const ['user-1'],
          idempotencyKey: 'draft-key',
        ),
      );
      await fixture.repository.finalizeDraft(
        ExpenseCurrencyDraftFinalize(
          draftId: 'draft-1',
          baseAmountMinor: BigInt.from(150000),
          fx: FxSnapshot.manualActual(rate: '1500'),
          participantAmountsMinor: [BigInt.from(150000)],
        ),
      );
      await fixture.repository.previewBaseCurrencyChange(
        tripId: 'trip-1',
        newBaseCurrency: 'KRW',
        rates: {
          'EUR': FxSnapshot.reference(
            rate: '1500',
            provider: 'ecb',
            quotedAt: DateTime.parse('2026-09-11T10:00:00Z'),
            rateDate: '2026-09-11',
            fetchedAt: DateTime.parse('2026-09-11T10:01:00Z'),
          ),
        },
      );
      final apply = await fixture.repository.applyBaseCurrencyChange('review-1');

      expect(fixture.requests.map((e) => e.endpoint), [
        'save_expense_currency_draft',
        'finalize_expense_currency_draft',
        'preview_trip_base_currency_change',
        'apply_trip_base_currency_change',
      ]);
      expect(fixture.requests[2].json['p_rates'], {
        'EUR': {
          'fx_to_new_base': '1500',
          'fx_kind': 'reference',
          'provider': 'ecb',
          'quoted_at': '2026-09-11T10:00:00.000Z',
          'rate_date': '2026-09-11',
          'fetched_at': '2026-09-11T10:01:00.000Z',
        },
      });
      expect(_success(apply), isTrue);
    });
  });

  group('CurrencyRepository read boundary', () {
    test('queries catalog, ledgers, drafts and incomplete summary exactly', () async {
      final fixture = _fixture((request) {
        return switch (request.endpoint) {
          'currency_catalog' => _json([
              {'code': 'KWD', 'exponent': 3, 'active': true},
            ]),
          'expense_currency_ledger' => _json([
              {
                'expense_id': 'expense-1',
                'original_amount_minor': 1,
                'original_currency': 'KWD',
                'base_amount_minor': '1',
                'base_currency': 'KWD',
                'fx_to_base': 1,
                'fx_kind': 'same_currency',
                'provider': null,
                'quoted_at': null,
                'rate_date': null,
                'fetched_at': null,
                'confirmed_by': null,
                'confirmed_at': '2026-09-11T10:00:00Z',
                'expenses': {'trip_id': 'trip-1'},
              },
            ]),
          'expense_currency_drafts' => _json([
              {
                'id': 'draft-1',
                'trip_id': 'trip-1',
                'schedule_id': null,
                'place_id': null,
                'title': 'No FX',
                'total_amount_minor': '10000',
                'currency': 'GBP',
                'paid_by': 'user-1',
                'expense_date': '2026-09-11',
                'memo': null,
                'usage_type': 'shared',
                'participant_ids': ['user-1'],
                'created_by': 'user-1',
                'idempotency_key': 'draft-1',
                'created_at': '2026-09-11T10:00:00Z',
                'updated_at': '2026-09-11T10:00:00Z',
              },
            ]),
          'trip_currency_summary' => _json([
              {
                'base_currency': 'KRW',
                'confirmed_total_minor': 490000,
                'draft_count': 1,
                'is_complete': false,
              },
            ]),
          _ => _json({'message': 'unexpected'}, statusCode: 400),
        };
      });
      addTearDown(fixture.client.dispose);

      final catalog = await fixture.repository.listCurrencies();
      final ledgers = await fixture.repository.listLedgers('trip-1');
      final drafts = await fixture.repository.listDrafts('trip-1');
      final summary = await fixture.repository.getSummary('trip-1');

      expect(_success(catalog).single.exponent, 3);
      expect(_success(ledgers).single.fx.rate, '1');
      expect(_success(drafts).single.originalAmountMinor, BigInt.from(10000));
      expect(_success(summary).confirmedTotalMinor, BigInt.from(490000));
      expect(_success(summary).isComplete, isFalse);
      expect(fixture.requests.map((e) => e.endpoint), [
        'currency_catalog',
        'expense_currency_ledger',
        'expense_currency_drafts',
        'trip_currency_summary',
      ]);
      expect(fixture.requests[3].json, {'p_trip_id': 'trip-1'});
    });

    test('returns Result failure for malformed or failed boundaries', () async {
      final fixture = _fixture(
        (request) => _json({'message': 'denied', 'code': '42501'}, statusCode: 403),
      );
      addTearDown(fixture.client.dispose);

      final result = await fixture.repository.getSummary('trip-1');

      expect(result, isA<Failure<TripCurrencySummary, Exception>>());
    });
  });
}

T _success<T>(Result<T, Exception> result) => result.when(
      success: (value) => value,
      failure: (error) => throw TestFailure('expected success: $error'),
    );

_Fixture _fixture(Future<http.Response> Function(_Request) responder) {
  final transport = _RecordingClient(responder);
  final client = SupabaseClient(
    'http://test.invalid',
    'test-key',
    accessToken: () async => 'token',
    httpClient: transport,
  );
  return _Fixture(client, CurrencyRepository(client: client), transport.requests);
}

class _Fixture {
  _Fixture(this.client, this.repository, this.requests);
  final SupabaseClient client;
  final CurrencyRepository repository;
  final List<_Request> requests;
}

class _Request {
  _Request(this.method, this.uri, this.body);
  final String method;
  final Uri uri;
  final String body;
  String get endpoint => uri.pathSegments.last;
  Map<String, dynamic> get json =>
      body.isEmpty ? <String, dynamic>{} : jsonDecode(body) as Map<String, dynamic>;
}

class _RecordingClient extends http.BaseClient {
  _RecordingClient(this.responder);
  final Future<http.Response> Function(_Request) responder;
  final List<_Request> requests = [];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await utf8.decoder.bind(request.finalize()).join();
    final recorded = _Request(request.method, request.url, body);
    requests.add(recorded);
    final response = await responder(recorded);
    return http.StreamedResponse(
      Stream.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}

Future<http.Response> _json(Object? body, {int statusCode = 200}) async =>
    http.Response(
      jsonEncode(body),
      statusCode,
      headers: const {'content-type': 'application/json'},
    );
