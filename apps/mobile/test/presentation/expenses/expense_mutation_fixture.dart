import 'dart:async';
import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart'
    show scheduleClockProvider;
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/settlement_snapshot.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/expense_mutation_provider.dart';
import 'package:moyeo/data/providers/trip_destination_currencies_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_currency_defaults.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/util/settlement_contract_test.dart' as contract;
import '../../core/util/settlement_wire_test.dart' show Json, id, stamp;

final journey = id(4),
    mealId = id(3),
    writer = id(8),
    payer = id(1),
    debtor = id(2);
final schedule = ScheduleItem(
  id: id(11),
  tripId: journey,
  title: '점심 식사',
  description: '',
  startAt: null,
  endAt: null,
  localStartDate: '2026-12-20',
  sortOrder: 0,
  createdBy: writer,
  status: 'confirmed',
);

class ExpenseFixture implements WorkspaceCacheStore {
  final String endDate;
  ExpenseFixture({
    String? user,
    this.warm = false,
    this.endDate = '2026-12-21',
    DateTime? now,
  }) {
    session = StateProvider(
      (_) => WorkspaceViewerIdentity(userId: user ?? writer, generation: 1),
    );
    client = SupabaseClient(
      'http://test.invalid',
      'fixture',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      accessToken: () async => 'fixture',
      httpClient: MockClient(reply),
    );
    addTearDown(client.dispose);
    sl.registerSingleton<SupabaseClient>(client);
    addTearDown(() => sl.unregister<SupabaseClient>());
    sl.registerSingleton<CurrencyRepository>(
      CurrencyRepository(client: client),
    );
    addTearDown(() => sl.unregister<CurrencyRepository>());
    box = ProviderContainer(
      overrides: [
        if (now != null) scheduleClockProvider.overrideWithValue(() => now),
        currentWorkspaceViewerProvider.overrideWith(
          (ref) => ref.watch(session),
        ),
        currentUserProvider.overrideWith(
          (ref) => User(
            id: account ?? ref.watch(session).userId,
            appMetadata: const {},
            userMetadata: const {},
            aud: 'authenticated',
            createdAt: stamp,
          ),
        ),
        workspaceCacheStoreProvider.overrideWithValue(this),
        tripRepositoryProvider.overrideWithValue(
          TripRepository(client: client, currentUserIdReader: () => viewer),
        ),
        tripDestinationCurrenciesLoaderProvider.overrideWithValue(
          (_) async => const Result.success([]),
        ),
        expenseCurrencyDefaultsProvider.overrideWith(
          (_, __) async => const Result.success(
            ExpenseCurrencyDefaults(
              currencyByStopId: {},
              orderedCurrencies: ['USD'],
            ),
          ),
        ),
      ],
    );
    addTearDown(box.dispose);
  }
  late final ProviderContainer box;
  late final SupabaseClient client;
  late final StateProvider<WorkspaceViewerIdentity> session;
  final bool warm;
  String get viewer => box.read(session).userId;
  final writes = <(String, Json)>[];
  final inserted = <String>{};
  int revision = 1, viewerRevision = 42, snapshots = 0;
  final privateCreates = <String, Json>{};
  String writerRole = 'owner';
  bool payerDeparted = false;
  String? account;
  int stats = 0;
  bool legacy = false, ambiguous = false, kept = false, stale = false;
  bool catalogUnavailable = false, hasDraft = false;
  bool received = false,
      offline = false,
      lose = false,
      review = false,
      deleted = false;
  String memo = '{"memo":"여행 메모","other":{"tag":7}}';
  Completer<void>? hold, page;
  Object? malformed;
  final started = Completer<void>();
  Json get pair => {
    'revision': '$revision',
    'viewer_revision': '$viewerRevision',
  };
  ExpenseAccess get access => box.read(expenseAccessProvider(journey))!;
  Future<void> open() async {
    final vm = box.read(currentUserTripWorkspaceProvider(journey).notifier);
    box.listen(expenseAccessProvider(journey), (_, __) {});
    expect(await vm.ensureHome(), isA<Success>());
    expect(
      await box
          .read(currentUserTripWorkspaceProvider(journey).notifier)
          .ensureSections(expenseSection),
      isA<Success>(),
    );
    expect(access.read.current, isTrue);
  }

  Json get row {
    final data = contract.expense(3, 5)..addAll({
      'title': '점심 식사',
      'created_by': writer,
      'total_amount': 10.25,
      'amount_base': 1025,
      'memo': memo,
      'can_confirm_direct_receipt': viewer == payer,
      'settlement_kind': received ? 'direct' : 'open',
      'settlement_status': received ? 'settled' : 'unsplit',
    });
    data['ledger'].addAll({
      'original_amount_minor': '1025',
      'base_amount_minor': '1025',
    });
    data['expense_participants'][0]['amount'] = 1025;
    data['shares'][0]['amount_minor'] = '1025';
    for (final key in ['shares', 'expense_participants']) {
      data[key][0].addAll({
        'is_settled': received,
        'settled_at': received ? stamp : null,
      });
    }
    if (legacy) {
      data.addAll({
        'ledger': null,
        'shares': [],
        'settlement_kind': 'review',
        'reasons': ['legacy'],
        'can_confirm_direct_receipt': false,
      });
    }
    if (ambiguous || kept) {
      data.addAll({
        'settlement_status': 'settled',
        'settlement_kind': kept ? 'batch' : 'review',
        'legacy_closed': kept,
        'batch_id': null,
        'can_confirm_direct_receipt': false,
        'reasons': kept ? [] : ['ambiguous_status'],
      });
    }
    return data;
  }

  @override
  Future<TripWorkspace?> readWorkspaceCache(ViewerWorkspaceKey key) async =>
      !warm
          ? null
          : TripWorkspace(
            trip: Trip(
              id: journey,
              title: '여행',
              startDate: '2026-12-20',
              endDate: '2026-12-21',
              description: '',
              baseCurrency: 'KRW',
            ),
            members: [],
            places: [],
            schedules: [],
            photos: [],
            expenses: [
              SettlementExpenseRow.fromJson(
                row,
              ).expense.copyWith(totalAmount: 10),
            ],
            shoppingItems: [],
            scheduleVotes: [],
          );
  @override
  Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    required bool Function() isCurrent,
  }) async {}
  @override
  Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) async {}

  Future<http.Response> reply(http.Request req) async {
    final op = req.url.pathSegments.last;
    final args =
        req.body.isEmpty ? <String, dynamic>{} : jsonDecode(req.body) as Json;
    http.Response json(Object data, [int code = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(data)),
      code,
      request: req,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
    switch (op) {
      case 'profiles':
        return json({
          'id': viewer,
          'email': 'test@example.invalid',
          'created_at': stamp,
          'base_currency': 'KRW',
        });
      case 'my_travel_stats_page':
        stats++;
        return json({'viewer_id': viewer, 'next': null, 'rows': []});
      case 'trip_expense_detail':
        return json(row);
      case 'expenses':
        if (req.method != 'GET' ||
            req.url.queryParameters['id'] != 'eq.$mealId' ||
            !req.url.queryParameters['select']!.contains(
              'total_amount::text',
            )) {
          fail('unsafe compatibility read');
        }
        return json({
          'id': mealId,
          'trip_id': journey,
          'currency': 'USD',
          'total_amount': '10.2500',
          'amount_base': '1025.0000',
          'fx_rate': '100.000000',
          'expense_participants': [
            {'user_id': debtor, 'amount': '1025.000'},
          ],
        });
      case 'trips':
        return json({
          'id': journey,
          'title': '여행',
          'start_date': '2026-12-20',
          'end_date': endDate,
          'base_currency': 'KRW',
        });
      case 'trip_members':
        return json([
          for (final user in [writer, if (!payerDeparted) payer, debtor])
            {
              'user_id': user,
              'role': user == writer ? writerRole : 'viewer',
              'status': 'accepted',
            },
        ]);
      case 'list_trip_member_displays':
        return json([
          {'id': writer, 'name': '작성자'},
          if (!payerDeparted) {'id': payer, 'name': '결제자'},
          {'id': debtor, 'name': '동행인'},
        ]);
      case 'places' || 'schedules' || 'schedule_votes' || 'shopping_items':
        return json([]);
      case 'expense_currency_drafts':
        return json([
          if (hasDraft)
            {
              'id': id(81),
              'trip_id': journey,
              'title': '환율 대기',
              'total_amount_minor': '1025',
              'currency': 'USD',
              'paid_by': payer,
              'expense_date': '2026-12-20',
              'memo': '{}',
              'usage_type': 'shared',
              'participant_ids': [debtor],
              'created_by': writer,
              'idempotency_key': id(82),
              'created_at': stamp,
              'updated_at': stamp,
            },
        ]);
      case 'finalize_expense_currency_draft':
        writes.add((op, args));
        if (!started.isCompleted) started.complete();
        await hold?.future;
        if (malformed case final value?) return json(value);
        hasDraft = false;
        revision++;
        return json(id(83));
      case 'currency_catalog':
        if (catalogUnavailable) {
          return json({'code': 'P0001', 'message': 'offline'}, 400);
        }
        return json([
          {'code': 'KRW', 'exponent': 0, 'active': true},
          {'code': 'USD', 'exponent': 2, 'active': true},
        ]);
      case 'trip_settlement_snapshot':
        snapshots++;
        if (offline) return json({'code': 'P0001', 'message': 'offline'}, 400);
        return json({
          ...pair,
          'base_currency': 'KRW',
          'exponent': 0,
          'public_count': deleted ? 0 : 1,
          'visible_count': deleted ? 0 : 1,
          'ledger_count': deleted || legacy ? 0 : 1,
          'confirmed_total_minor': deleted ? '0' : '1025',
          'shared_total_minor': deleted ? '0' : '1025',
          'complete': !review && !legacy && !ambiguous,
          'reasons': review ? ['incomplete'] : [],
          'active_batch': null,
          'balances':
              deleted
                  ? []
                  : [
                    {
                      'user_id': payer,
                      'paid_minor': '1025',
                      'owed_minor': '0',
                      'net_minor': received ? '0' : '1025',
                    },
                    {
                      'user_id': debtor,
                      'paid_minor': '0',
                      'owed_minor': '1025',
                      'net_minor': received ? '0' : '-1025',
                    },
                  ],
        });
      case 'trip_expense_page':
        await page?.future;
        return json({
          ...pair,
          'rows': deleted ? [] : [row],
          'next': null,
        });
      case 'create_expense_v2' ||
          'save_expense_currency_draft' ||
          'save_private_expense' ||
          'set_direct_receipt' ||
          'save_expense_change' ||
          'review_expense':
        writes.add((op, args));
        if (!started.isCompleted) started.complete();
        await hold?.future;
        if (malformed case final value?) return json(value);
        if (stale) return json({'code': 'P0001', 'message': 'stale'}, 400);
        if (op == 'save_private_expense' && args['p_expense_id'] == null) {
          final key = args['p_request_id'] as String;
          if (privateCreates[key] case final result?) return json(result);
          if (args['p_expected_revision'] != '$revision' ||
              args['p_expected_viewer_revision'] != '$viewerRevision') {
            return json({'code': 'P0001', 'message': 'stale'}, 400);
          }
          viewerRevision++;
          final target = id(19 + privateCreates.length);
          final result = {
            ...pair,
            'trip_id': journey,
            'expense_id': target,
            'affected_ids': [target],
            'changed': true,
          };
          privateCreates[key] = result;
          if (lose) {
            lose = false;
            throw TimeoutException('private reply lost');
          }
          return json(result);
        }
        if (op == 'review_expense') {
          legacy = false;
          ambiguous = false;
          kept = args['p_decision'] == 'keep_closed';
        }
        if (args['p_idempotency_key'] case final String key) {
          inserted.add(key);
          if (lose) {
            lose = false;
            throw http.ClientException('reply lost');
          }
          return json(id(19));
        }
        if (op == 'set_direct_receipt') received = args['p_received'] as bool;
        if (args['p_command'] == 'delete') deleted = true;
        if (args['p_data']?['memo'] case final Map patch) {
          memo = jsonEncode({...jsonDecode(memo) as Json, ...patch});
        }
        revision++;
        final target = args['p_expense_id'] ?? id(19);
        return json({
          ...pair,
          'trip_id': journey,
          'expense_id': target,
          'affected_ids': [target],
          'changed': true,
        });
      default:
        fail('Unexpected $op');
    }
  }
}
