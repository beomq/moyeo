import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/currency_provider.dart';
import 'package:moyeo/data/providers/settlement_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/currency_repository.dart';
import 'package:moyeo/data/repositories/settlement_repository.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/util/settlement_contract_test.dart' show expense;
import '../../core/util/settlement_wire_test.dart' show Json, id;

SupabaseClient _client(Future<Object> Function(http.Request) reply) {
  final client = SupabaseClient(
    'http://test.invalid',
    'fixture',
    accessToken: () async => 'fixture',
    httpClient: MockClient((request) async {
      final data = await reply(request);
      return http.Response(
        jsonEncode(data),
        data is Map && data.containsKey('code') ? 400 : 200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    }),
  );
  addTearDown(client.dispose);
  return client;
}

void main() {
  group('late-reload home recovery', () {
    const metadata = WorkspaceSection.metadata;
    const expenses = WorkspaceSection.expenses;
    const photos = WorkspaceSection.photos;
    const shopping = WorkspaceSection.shopping;
    final wp = currentUserTripWorkspaceProvider(id(4));
    final ledger = settlementProvider(id(4));
    final status = workspaceReadStatusProvider(id(4));
    final key = ViewerWorkspaceKey(userId: id(1), tripId: id(4));
    final viewer = StateProvider<WorkspaceViewerIdentity?>(
      (_) => WorkspaceViewerIdentity(userId: id(1), generation: 1),
    );
    late ProviderContainer box;
    late _RecoveryServer server;
    CurrentUserTripWorkspaceViewModel vm() => box.read(wp.notifier);
    TripWorkspace ok(Result<TripWorkspace, Exception> result) =>
        result.when(success: (w) => w, failure: (e) => throw e);

    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('moyeo-home-recovery-');
      LocalCacheHelper.debugSetCacheDirectoryProvider(() async => dir);
      addTearDown(() async {
        LocalCacheHelper.debugSetCacheDirectoryProvider(null);
        await dir.delete(recursive: true);
      });
      server = _RecoveryServer();
      final client = _client(server.reply);
      box = ProviderContainer(overrides: [
        currentWorkspaceViewerProvider.overrideWith((ref) => ref.watch(viewer)),
        tripRepositoryProvider.overrideWithValue(
          TripRepository(client: client, currentUserIdReader: () => id(1)),
        ),
        settlementClientProvider.overrideWithValue(client),
      ]);
      addTearDown(box.dispose);
    });

    for (final withDisk in [false, true]) {
      test('preserves a complete ledger and unrequested rows, disk=$withDisk', () async {
        final home = ok(await vm().ensureHome());
        box.listen(ledger, (_, _) {});
        final before = ok(await vm().ensureSections({
          expenses, if (withDisk) photos, if (withDisk) shopping,
        }));
        final read = box.read(ledger).requireValue;
        final ids = read.rows.map((r) => r.expense.id).toList();
        expect(ids.length, 101);
        if (withDisk) {
          await LocalCacheHelper.saveWorkspaceCache(key, home.copyWith(
            expenses: before.expenses.take(1).toList(),
            photos: [before.photos.single.copyWith(id: 'old-photo')],
            shoppingItems: [before.shoppingItems.single.copyWith(id: 'old-item')],
          ));
        }
        server.fail.add('trips');
        expect(await vm().refreshSections({metadata}), isA<Failure>());
        expect(box.read(status).readOnly, isTrue);
        server.fail.clear();
        server.calls.clear();
        server.title = 'updated';
        final recovered = ok(await vm().ensureHome());
        expect(recovered.trip.title, 'updated');
        expect(recovered.expenses.map((e) => e.id), ids);
        expect(recovered.photos, before.photos);
        expect(recovered.shoppingItems, before.shoppingItems);
        expect(box.read(status).canWrite(expenses), isTrue);
        expect(box.read(status).photosLoaded, withDisk);
        expect(box.read(status).canWrite(shopping), withDisk);
        expect(box.read(ledger).requireValue, same(read));
        expect(server.calls, ['trips']);
        server.calls.clear();
        expect(ok(await vm().ensureSections({expenses})), recovered);
        expect(server.calls, isEmpty);
      });
    }

    test('offline seed never grants missing sections; retry only requested failures', () async {
      final seed = ok(await vm().ensureHome());
      await LocalCacheHelper.saveWorkspaceCache(key, seed);
      box.read(viewer.notifier).state = WorkspaceViewerIdentity(userId: id(1), generation: 2);
      server.fail.add('trips');
      expect(await vm().ensureHome(), isA<Failure>());
      expect(box.read(status).readOnly, isTrue);
      server.fail.clear();
      ok(await vm().ensureHome());
      for (final section in [expenses, shopping, photos]) {
        expect(box.read(status).canWrite(section), isFalse);
      }
      server.fail.addAll(['shopping_items', 'photos']);
      expect(await vm().ensureSections({expenses, photos, shopping}), isA<Failure>());
      expect(box.read(status).failed, {shopping, photos});
      server.calls.clear();
      server.fail.clear();
      expect(ok(await vm().ensureHome()).expenses.length, 101);
      expect(server.calls, isEmpty);
      final restored = ok(await vm().ensureWorkspace());
      expect(restored.shoppingItems.single.id, 'item');
      expect(server.calls, ['shopping_items']);
      expect(box.read(status).failed, {photos});
      expect(box.read(status).photosLoaded, isFalse);
      final result = ok(await vm().ensurePhotos());
      expect(result.photos.single.id, 'photo');
      expect(result.expenses, restored.expenses);
      expect(server.calls, ['shopping_items', 'photos']);
      expect(box.read(status).failed, isEmpty);
    });

    for (final interrupted in [false, true]) {
      test('late metadata preserves concurrent sections, interrupted=$interrupted', () async {
        ok(await vm().ensureHome());
        server.fail.add('trips');
        expect(await vm().refreshSections({metadata}), isA<Failure>());
        server.fail.clear();
        server.calls.clear();
        server.title = 'recovered';
        server.hold = true;
        final pending = vm().ensureHome();
        await server.started.future.timeout(const Duration(seconds: 3));
        final joined = vm().ensureHome();
        try {
          ok(await vm().ensureSections({photos, shopping}).timeout(
            const Duration(seconds: 3),
          ));
          if (interrupted) server.fail.add('trips');
        } finally {
          server.release.complete();
        }
        final responses = await Future.wait([pending, joined]);
        expect(server.calls, unorderedEquals(['trips', 'photos', 'shopping_items']));
        if (interrupted) {
          expect(responses, everyElement(isA<Failure>()));
          expect(box.read(status).failed, {metadata});
          server.fail.clear();
          ok(await vm().retryFailedReads());
          expect(server.calls.where((s) => s == 'trips').length, 2);
        } else {
          for (final result in responses) {
            expect(ok(result).photos.single.id, 'photo');
            expect(ok(result).shoppingItems.single.id, 'item');
          }
        }
        server.calls.clear();
        final current = ok(await vm().ensureSections({metadata, photos, shopping}));
        expect(current.trip.title, 'recovered');
        expect(current.photos.single.id, 'photo');
        expect(current.shoppingItems.single.id, 'item');
        expect(box.read(status).failed, isEmpty);
        expect(box.read(status).canWrite(expenses), isFalse);
        expect(server.calls, isEmpty);
      });
    }

    test('metadata recovery merges concurrent reads and loses to a newer write', () async {
      ok(await vm().ensureHome());
      server.fail.add('trips');
      expect(await vm().refreshSections({metadata}), isA<Failure>());
      server.fail.clear();
      server.hold = true;
      final old = vm().ensureHome();
      await server.started.future.timeout(const Duration(seconds: 3));
      final items = vm().ensureSections({photos, shopping});
      try {
        final loaded = ok(await items.timeout(const Duration(seconds: 3)));
        expect(loaded.photos.single.id, 'photo');
        expect(loaded.shoppingItems.single.id, 'item');
        server.title = 'saved';
        final latest = ok(await vm().refreshSections({metadata}, afterWrite: true));
        expect(latest.trip.title, 'saved');
        expect(latest.photos, loaded.photos);
        expect(latest.shoppingItems, loaded.shoppingItems);
      } finally {
        server.release.complete();
      }
      expect(await old, isA<Failure>());
      expect(box.read(wp).whenOrNull(success: (w) => w.trip.title), 'saved');
      expect(box.read(status).failed, isEmpty);
    });

    test('late recovery cannot populate a fresh generation', () async {
      ok(await vm().ensureHome());
      ok(await vm().ensureSections({expenses}));
      server.fail.add('trips');
      expect(await vm().refreshSections({metadata}), isA<Failure>());
      server.fail.clear();
      server.hold = true;
      final old = vm().ensureHome();
      await server.started.future.timeout(const Duration(seconds: 3));
      box.read(viewer.notifier).state = null;
      expect(box.read(wp).whenOrNull(success: (w) => w), isNull);
      box.read(viewer.notifier).state = WorkspaceViewerIdentity(userId: id(1), generation: 3);
      server.title = 'new session';
      final current = ok(await vm().ensureHome());
      server.release.complete();
      expect(await old, isA<Failure>());
      expect(current.expenses, isEmpty);
      expect(box.read(status).canWrite(expenses), isFalse);
      expect(box.read(wp).whenOrNull(success: (w) => w), current);
      server.calls.clear();
      expect(ok(await vm().ensureSections({expenses})).expenses.length, 101);
      expect(server.calls.where((s) => s == 'trip_expense_page').length, 2);
    });
  });

  for (final afterWrite in [false, true]) {
    test('late-reload live deletion revokes the held grant afterWrite=$afterWrite', () async {
      var deleted = false;
      var snapshots = 0;
      final server = _Server();
      final client = _client((request) async {
        final table = request.url.pathSegments.last;
        final count = deleted ? 0 : 1;
        final pair = {'revision': deleted ? '2' : '1', 'viewer_revision': '1'};
        switch (table) {
          case 'trips':
            return {
              'id': id(4), 'title': 'trip', 'start_date': '2026-09-01',
              'end_date': '2026-09-02', 'base_currency': 'KRW',
            };
          case 'trip_members':
            return [{'user_id': id(1), 'role': 'owner', 'status': 'accepted'}];
          case 'list_trip_member_displays':
            return [{'id': id(1), 'name': 'member'}];
          case 'schedules' || 'schedule_votes' || 'places':
            return [];
          case 'trip_settlement_snapshot':
            snapshots++;
            return {
              ...pair, 'base_currency': 'KRW', 'exponent': 0,
              'public_count': count, 'visible_count': count, 'ledger_count': count,
              'confirmed_total_minor': '$count', 'shared_total_minor': '$count',
              'complete': true, 'reasons': [], 'active_batch': null,
              'balances': deleted ? [] : [
                {'user_id': id(1), 'paid_minor': '1', 'owed_minor': '0', 'net_minor': '1'},
                {'user_id': id(2), 'paid_minor': '0', 'owed_minor': '1', 'net_minor': '-1'},
              ],
            };
          case 'trip_expense_page':
            expect(jsonDecode(request.body)['p_revision'], pair['revision']);
            return {...pair, 'rows': [if (!deleted) expense(101, 401)], 'next': null};
          default:
            return server.reply(request);
        }
      });
      final c = ProviderContainer(overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(
          WorkspaceViewerIdentity(userId: id(1), generation: 1),
        ),
        tripRepositoryProvider.overrideWithValue(
          TripRepository(client: client, currentUserIdReader: () => id(1)),
        ),
        settlementClientProvider.overrideWithValue(client),
      ]);
      addTearDown(c.dispose);
      final workspace = currentUserTripWorkspaceProvider(id(4));
      final ledger = settlementProvider(id(4));
      const sections = {WorkspaceSection.expenses};
      await c.read(workspace.notifier).ensureHome();
      c.listen(ledger, (_, _) {});
      await c.read(workspace.notifier).ensureSections(sections);
      final old = c.read(ledger).requireValue;
      final row = old.rows.single;
      expect(old.canConfirmDirectReceipt(row), isTrue);
      deleted = true;
      final pending = c.read(workspace.notifier).refreshSections(
        sections, afterWrite: afterWrite,
      );
      expect(old.canConfirmDirectReceipt(row), isFalse);
      final result = await pending;
      expect(result.when(success: (w) => w.expenses, failure: (e) => throw e), isEmpty);
      expect(c.read(workspace).whenOrNull(success: (w) => w.expenses), isEmpty);
      final fresh = c.read(ledger).requireValue;
      expect(fresh.byExpenseId, isEmpty);
      expect(fresh.ledgers, isEmpty);
      expect(fresh.canConfirmDirectReceipt(row), isFalse);
      expect(old.projection, isNull);
      await c.read(workspace.notifier).ensureSections(sections);
      expect(snapshots, 2);
    });
  }

  for (final scope in ['section', 'whole', 'retry']) {
    test('late-reload explicit $scope supersedes a warm read', () async {
      final server = _Server();
      final calls = <String>[];
      final held = Completer<void>();
      final started = Completer<void>();
      var hold = false;
      final client = _client((request) async {
        final table = request.url.pathSegments.last;
        calls.add(table);
        switch (table) {
          case 'trips':
            return {
              'id': id(4), 'title': 'trip', 'start_date': '2026-09-01',
              'end_date': '2026-09-02', 'base_currency': 'KRW',
            };
          case 'trip_members':
            return [{'user_id': id(1), 'role': 'owner', 'status': 'accepted'}];
          case 'list_trip_member_displays':
            return [{'id': id(1), 'name': 'member'}];
          case 'schedules' || 'schedule_votes' || 'places' || 'shopping_items':
            return [];
          case 'expenses':
            return [expense(101, 401)];
          default:
            final data = await server.reply(request);
            if (hold && table == 'trip_expense_page') {
              hold = false;
              started.complete();
              await held.future;
            }
            return data;
        }
      });
      final c = ProviderContainer(overrides: [
        currentWorkspaceViewerProvider.overrideWithValue(
          WorkspaceViewerIdentity(userId: id(1), generation: 1),
        ),
        tripRepositoryProvider.overrideWithValue(
          TripRepository(client: client, currentUserIdReader: () => id(1)),
        ),
        settlementClientProvider.overrideWithValue(client),
      ]);
      addTearDown(c.dispose);
      final workspace = currentUserTripWorkspaceProvider(id(4));
      final settlement = settlementProvider(id(4));
      CurrentUserTripWorkspaceViewModel vm() => c.read(workspace.notifier);
      const expenses = {WorkspaceSection.expenses};
      await vm().ensureHome();
      c.listen(settlement, (_, _) {});
      await vm().ensureSections(expenses);
      final old = c.read(settlement).requireValue;
      expect(old.rows.length, 101);
      calls.clear();
      await vm().ensureHome();
      await vm().ensureSections(expenses);
      expect(calls, isEmpty);
      expect(old.current, isTrue);
      server.version++;
      if (scope == 'retry') {
        server.fault = 'denied';
        expect(await vm().refreshSections(expenses), isA<Failure>());
        expect(old.current, isFalse);
        expect(c.read(settlement).hasError, isTrue);
        hold = true;
        final prior = vm().retryFailedReads();
        await started.future.timeout(const Duration(seconds: 3));
        server.version++;
        calls.clear();
        final next = vm().retryFailedReads();
        try {
          expect(await next.timeout(const Duration(seconds: 3)), isA<Success>());
        } finally {
          held.complete();
        }
        expect(await prior, isA<Failure>());
      } else {
        final pending = scope == 'section'
            ? vm().refreshSections(expenses)
            : vm().loadWorkspace(id(4), includePhotos: false);
        expect(old.current, isFalse);
        final concurrent = scope == 'section' ? vm().refreshSections(expenses) : null;
        final result = await pending;
        expect(result.when(success: (w) => w.expenses.length, failure: (e) => throw e), 101);
        if (concurrent != null) expect(await concurrent, result);
      }
      final fresh = c.read(settlement).requireValue;
      expect(fresh.current, isTrue);
      expect(fresh.snapshot.viewerRevision, BigInt.from(server.version));
      expect(fresh.rows.length, 101);
      expect(calls, unorderedEquals([
        if (scope == 'whole') ...['trips', 'trip_members', 'list_trip_member_displays',
          'schedules', 'schedule_votes', 'places', 'shopping_items'],
        'trip_settlement_snapshot', 'currency_catalog', 'expense_currency_drafts',
        'trip_expense_page', 'trip_expense_page',
      ]));
      calls.clear();
      await vm().ensureSections(expenses);
      expect(calls, isEmpty);
      expect(c.read(settlement).requireValue, same(fresh));
    });
  }

  test('bounded-pages padded cover is sanitized at repository entry', () async {
    const path = 'trips/t/cover_1.jpg';
    const description = ' \t\n{"coverImageUrl":"https://fixture.invalid/storage/v1/object/sign/trip-assets/$path?token=old","city":"Seoul"}\r\n';
    final client = _client((request) async {
      final row = {
        'id': 't', 'title': 'trip', 'start_date': '2026-09-01',
        'end_date': '2026-09-02', 'base_currency': 'KRW',
        'description': description,
      };
      return switch (request.url.pathSegments.last) {
        'trip_members' => [{'trip_id': 't'}],
        'trips' => request.url.queryParameters['id'] == 'eq.t' ? row : [row],
        _ => throw StateError('unexpected query'),
      };
    });
    final repo = TripRepository(client: client, currentUserIdReader: () => 'viewer');
    final listed = (await repo.listTrips()).when(success: (v) => v.single, failure: (e) => throw e);
    final loaded = (await repo.getWorkspaceSections('t', {WorkspaceSection.metadata}))
        .when(success: (w) => w.trip, failure: (e) => throw e);
    for (final trip in [listed, loaded]) {
      expect(trip.description.contains('token='), isFalse);
      expect(jsonDecode(trip.description), {'coverImageUrl': path, 'city': 'Seoul'});
    }
  });

  test('bounded-pages light home defers full collections without marking them empty', () async {
    final calls = <String>[];
    final server = _Server();
    final client = _client((request) async {
      final table = request.url.pathSegments.last;
      calls.add(table);
      switch (table) {
        case 'trips':
          return {
            'id': id(4), 'title': 'trip', 'start_date': '2026-09-01',
            'end_date': '2026-09-02', 'base_currency': 'KRW',
          };
        case 'trip_members':
          return [{'user_id': id(1), 'role': 'owner', 'status': 'accepted'}];
        case 'list_trip_member_displays':
          return [{'id': id(1), 'name': 'member'}];
        case 'schedules' || 'schedule_votes' || 'places' || 'shopping_items':
          return [];
        default:
          return server.reply(request);
      }
    });
    final c = ProviderContainer(overrides: [
      currentWorkspaceViewerProvider.overrideWithValue(
        WorkspaceViewerIdentity(userId: id(1), generation: 1),
      ),
      tripRepositoryProvider.overrideWithValue(
        TripRepository(client: client, currentUserIdReader: () => id(1)),
      ),
      settlementClientProvider.overrideWithValue(client),
    ]);
    addTearDown(c.dispose);
    final provider = currentUserTripWorkspaceProvider(id(4));
    final status = workspaceReadStatusProvider(id(4));
    final home = await c.read(provider.notifier).ensureHome();
    expect(home, isA<Success<TripWorkspace, Exception>>());
    expect(calls, unorderedEquals(['trips', 'trip_members', 'list_trip_member_displays',
      'schedules', 'schedule_votes', 'places']));
    expect(c.read(status).canWrite(WorkspaceSection.expenses), isFalse);
    calls.clear();
    final full = await c.read(provider.notifier).ensureWorkspace();
    expect(full.when(success: (w) => w.expenses.length, failure: (e) => throw e), 101);
    expect(c.read(status).canWrite(WorkspaceSection.expenses), isTrue);
    expect(c.read(status).photosLoaded, isFalse);
    expect(calls, unorderedEquals(['shopping_items', 'trip_settlement_snapshot',
        'currency_catalog', 'expense_currency_drafts', 'trip_expense_page', 'trip_expense_page']));
    calls.clear();
    await c.read(provider.notifier).ensureWorkspace();
    expect(calls, isEmpty);
  });

  test('bounded-pages shared section, empty photos, receipt and metadata retry', () async {
    final server = _Server();
    final calls = <String>[];
    var unavailable = false;
    var rejected = false;
    var title = 'old';
    final client = _client((request) async {
      final table = request.url.pathSegments.last;
      calls.add(table);
      switch (table) {
        case 'patch_trip_metadata':
          if (rejected) return {'code': '42501', 'message': 'trip_metadata_forbidden'};
          title = 'new';
          return {'id': id(4), 'affected_rows': 1};
        case 'trips':
          if (unavailable) return {'code': 'P0001', 'message': 'offline'};
          return {
            'id': id(4), 'title': title, 'start_date': '2026-09-01',
            'end_date': '2026-09-02', 'base_currency': 'KRW',
          };
        case 'trip_members':
          if (request.method == 'PATCH') return {'user_id': id(2), 'role': 'viewer'};
          return [{'user_id': id(1), 'role': 'owner', 'status': 'accepted'}];
        case 'list_trip_member_displays':
          return [{'id': id(1), 'name': 'member'}];
        case 'photos' || 'schedules' || 'schedule_votes' || 'places' || 'shopping_items':
          return [];
        case 'expenses':
          if (request.method == 'PATCH') return [];
          if (request.url.queryParameters.containsKey('id')) {
            return {'id': id(101), 'created_by': id(1), 'paid_by': id(1), 'visibility': 'trip'};
          }
          return [expense(101, 401)];
        case 'expense_participants':
          return request.method == 'PATCH' ? [] : {'id': id(401)};
        default:
          return server.reply(request);
      }
    });
    final repository = TripRepository(client: client, currentUserIdReader: () => id(1));
    final c = ProviderContainer(overrides: [
      currentWorkspaceViewerProvider.overrideWithValue(
        WorkspaceViewerIdentity(userId: id(1), generation: 1),
      ),
      tripRepositoryProvider.overrideWithValue(repository),
      settlementClientProvider.overrideWithValue(client),
      tripMetadataRepositoryProvider.overrideWithValue(TripMetadataRepository(client: client)),
    ]);
    addTearDown(c.dispose);
    final provider = currentUserTripWorkspaceProvider(id(4));
    final status = workspaceReadStatusProvider(id(4));
    CurrentUserTripWorkspaceViewModel vm() => c.read(provider.notifier);
    final initial = await Future.wait([
      vm().ensureWorkspace(),
      c.read(currentUserTripWorkspaceDataProvider(id(4)).future),
    ]);
    expect(initial, everyElement(isA<Success<TripWorkspace, Exception>>()));
    expect(calls.where((s) => s == 'trips').length, 1);
    expect(calls, isNot(contains('photos')));
    expect(c.read(status).photosLoaded, isFalse);
    await Future.wait([vm().ensurePhotos(), vm().ensurePhotos()]);
    await vm().ensurePhotos();
    expect(calls.where((s) => s == 'photos').length, 1);
    expect(c.read(status).photosLoaded, isTrue);
    final receipt = await repository.updateParticipantSettlement(
      expenseId: id(101), memberId: id(2), settled: true,
      memo: '{}', settlementStatus: 'settled',
    );
    expect(receipt, isA<Success<void, Exception>>());
    calls.clear();
    final refreshed = await vm().loadWorkspace(id(4), includePhotos: false);
    expect(refreshed.when(success: (v) => v.expenses.length, failure: (e) => throw e), 101);
    expect(calls, unorderedEquals(['trip_settlement_snapshot', 'currency_catalog',
      'expense_currency_drafts', 'trip_expense_page', 'trip_expense_page']));
    expect(c.read(status).photosLoaded, isTrue);
    expect(await repository.compareAndSetMemberRole(
      tripId: id(4), userId: id(2), role: 'viewer',
    ), isA<MemberRoleCasApplied>());
    calls.clear();
    await vm().loadWorkspace(id(4));
    expect(calls, unorderedEquals(['trip_members', 'list_trip_member_displays']));
    calls.clear();
    unavailable = true;
    const patch = TripDetailsPatch(title: 'new', startDate: '2026-09-01',
        endDate: '2026-09-02', cover: KeepTripCover());
    expect(await vm().patchTripMetadata(patch), isA<Success<void, Exception>>());
    expect(c.read(status).savedButRefreshFailed, isTrue);
    expect(c.read(status).readOnly, isTrue);
    expect(c.read(provider).whenOrNull(success: (w) => w.trip.title), 'old');
    unavailable = false;
    await vm().retryFailedReads();
    expect(c.read(provider).whenOrNull(success: (w) => w.trip.title), 'new');
    expect(calls, ['patch_trip_metadata', 'trips', 'trips']);
    expect(c.read(status).savedButRefreshFailed, isFalse);
    rejected = true;
    expect(await vm().patchTripMetadata(patch), isA<Failure<void, Exception>>());
    expect(c.read(status).savedButRefreshFailed, isFalse);
    expect(calls.last, 'patch_trip_metadata');
  });

  test('late-reload held A does not publish into new A or continue pages', () async {
    final gate = Completer<void>();
    final started = Completer<void>();
    final server = _Server();
    var hold = true;
    final client = _client((request) async {
      if (hold && request.url.pathSegments.last == 'trip_expense_page') {
        hold = false;
        started.complete();
        await gate.future;
      }
      return server.reply(request);
    });
    final viewer = StateProvider<WorkspaceViewerIdentity?>((_) =>
        WorkspaceViewerIdentity(userId: id(1), generation: 1));
    final c = ProviderContainer(overrides: [
      currentWorkspaceViewerProvider.overrideWith((ref) => ref.watch(viewer)),
      settlementClientProvider.overrideWithValue(client),
    ]);
    addTearDown(c.dispose);
    final provider = settlementProvider(id(4));
    c.listen(provider, (_, _) {});
    final old = c.read(provider.notifier).loadAll();
    await started.future;
    c.read(viewer.notifier).state = null;
    expect(c.read(provider).asData, isNull);
    c.read(viewer.notifier).state = WorkspaceViewerIdentity(userId: id(1), generation: 3);
    final fresh = await c.read(provider.notifier).loadAll();
    expect(fresh.requireValue.complete, isTrue);
    gate.complete();
    expect((await old).asData, isNull);
    expect(c.read(provider).requireValue, same(fresh.requireValue));
    expect(server.pages, [null, id(200), null]);
    c.invalidate(tripCurrencyRevisionProvider(id(4)));
    expect(c.read(provider).asData, isNull);
    expect(fresh.requireValue.projection, isNull);
    c.read(viewer.notifier).state = null;
  });
  test('bounded-pages detail outside page and exact receipt identity', () async {
    final server = _Server();
    final session = server.open();
    final first = await session.read();
    expect(first.rows.length, 100);
    expect(first.complete, isFalse);
    expect(first.projection?.transfers?.single.amountMinor, BigInt.from(101));
    final detail = await session.read(detailId: id(201));
    expect(detail.rows.length, 100);
    final row = detail.byExpenseId[id(201)]!;
    expect(detail.canConfirmDirectReceipt(row), isTrue);
    expect(first.projection, isNull);
    expect(detail.ledgers[id(201)]!.fx.rate, '100.000000000000');
    final full = await session.read(all: true);
    expect(full.complete, isTrue);
    expect(full.rows.length, 101);
    expect(full.canConfirmDirectReceipt(row), isFalse);
    expect(full.canConfirmDirectReceipt(full.rows.last), isTrue);
    expect(server.pages, [null, id(200)]);
    expect(await session.read(all: true), same(full));
    expect(server.pages.length, 2);
    session.invalidate();
    expect(full.projection, isNull);
    expect(full.canConfirmDirectReceipt(full.rows.last), isFalse);
  });

  test('bounded-pages one unseen 2-minor share cannot contribute only 1', () async {
    final server = _Server();
    final session = SettlementRepository(
      tripId: id(4),
      viewerId: id(1),
      isCurrent: () => true,
      client: _client((request) async {
        final response = await server.reply(request);
        if (request.url.pathSegments.last == 'trip_settlement_snapshot') {
          final data = response as Json;
          data['confirmed_total_minor'] = '102';
          data['shared_total_minor'] = '102';
          data['balances'][0]['paid_minor'] = '102';
          data['balances'][1]['owed_minor'] = '102';
        }
        return response;
      }),
    );
    final first = await session.read();
    expect(first.rows.length, 100);
    expect(first.projection!.transfers, isNull);
    expect(first.canConfirmDirectReceipt(first.rows.first), isFalse);
  });

  for (final fault in ['count', 'revision', 'viewer_revision', 'stale']) {
    test('late-reload $fault restarts once from first page', () async {
      final server = _Server()..fault = fault;
      final full = await server.open().read(all: true);
      expect(full.rows.length, 101);
      expect(server.pages, [null, id(200), null, id(200)]);
      expect(full.snapshot.viewerRevision, BigInt.from(2));
    });
  }

  test('late-reload repeated stale, middle denial and malformed FX close gates', () async {
    for (final fault in ['repeat', 'denied', 'fx', 'duplicate', 'foreign']) {
      final server = _Server()..fault = fault;
      final session = server.open();
      final initial = await session.read();
      await expectLater(session.read(all: true), throwsA(isA<Exception>()));
      expect(initial.projection, isNull);
      expect(server.pages.length, fault == 'repeat' ? 4 : 2);
    }
  });

  test('late-reload detail brackets both revisions and replaces retained page', () async {
    final server = _Server();
    final session = server.open();
    final first = await session.read();
    server.version++;
    final fresh = await session.read(detailId: id(101));
    expect(fresh.snapshot.viewerRevision, BigInt.two);
    expect(server.pages, [null, null]);
    expect(fresh.canConfirmDirectReceipt(first.rows.first), isFalse);
    expect(fresh.canConfirmDirectReceipt(fresh.byExpenseId[id(101)]!), isTrue);
  });

  test('bounded-pages same-day trips retain the last cover path', () async {
    final ids = List.generate(1001, (i) => i.toString().padLeft(4, '0'));
    final client = _client((request) async {
      final query = request.url.queryParameters;
      final offset = int.parse(query['offset'] ?? '0');
      final limit = int.parse(query['limit'] ?? '1000');
      if (request.url.pathSegments.last == 'trip_members') {
        return [
          for (final id in ids.skip(offset).take(limit)) {'trip_id': id},
        ];
      }
      final selected = query['id']!;
      return [
        for (final id in ids.where(selected.contains).skip(offset).take(limit))
          {
            'id': id,
            'title': 'same',
            'start_date': '2026-09-01',
            'end_date': '2026-09-02',
            'base_currency': 'KRW',
            'description': '{"coverImageUrl":"trips/$id/cover_1.jpg"}',
          },
      ];
    });
    final trips = (await TripRepository(
      client: client,
      currentUserIdReader: () => 'viewer',
    ).listTrips()).when(success: (v) => v, failure: (e) => throw e);
    expect(trips.length, 1001);
    expect(trips.map((t) => t.id), ids);
    expect(trips.last.description, '{"coverImageUrl":"trips/1000/cover_1.jpg"}');
  });

  test('late-reload invalidating warm currency reaches the network', () async {
    var count = 0;
    final client = _client((_) async => [
      {
        'base_currency': 'KRW',
        'confirmed_total_minor': '${++count}',
        'draft_count': 0,
        'is_complete': true,
      },
    ]);
    final c = ProviderContainer(overrides: [
      currentWorkspaceViewerProvider.overrideWithValue(
        const WorkspaceViewerIdentity(userId: 'viewer', generation: 1),
      ),
      currencyRepositoryProvider.overrideWithValue(CurrencyRepository(client: client)),
    ]);
    addTearDown(c.dispose);
    final provider = tripCurrencySummaryProvider('trip');
    c.listen(provider, (_, _) {});
    await c.read(provider.future);
    c.invalidate(provider);
    final next = await c.read(provider.future);
    expect(next.when(success: (v) => v.confirmedTotalMinor, failure: (e) => throw e), BigInt.two);
    expect(count, 2);
  });
}

class _RecoveryServer extends _Server {
  final calls = <String>[];
  final fail = <String>{};
  final started = Completer<void>();
  final release = Completer<void>();
  bool hold = false;
  String title = 'first';

  @override
  Future<Object> reply(http.Request request) async {
    final table = request.url.pathSegments.last;
    calls.add(table);
    if (fail.contains(table)) return {'code': 'P0001', 'message': 'offline'};
    switch (table) {
      case 'trips':
        final captured = title;
        if (hold) {
          hold = false;
          started.complete();
          await release.future;
          if (fail.contains(table)) return {'code': 'P0001', 'message': 'offline'};
        }
        return {
          'id': id(4), 'title': captured, 'start_date': '2026-09-01',
          'end_date': '2026-09-02', 'base_currency': 'KRW',
        };
      case 'trip_members':
        return [{'user_id': id(1), 'role': 'owner', 'status': 'accepted'}];
      case 'list_trip_member_displays':
        return [{'id': id(1), 'name': 'member'}];
      case 'schedules' || 'schedule_votes' || 'places':
        return [];
      case 'photos':
        return [{
          'id': 'photo', 'trip_id': id(4), 'uploaded_by': id(1),
          'thumbnail_url': '/thumb', 'compressed_url': '/preview',
        }];
      case 'shopping_items':
        return [{
          'id': 'item', 'trip_id': id(4), 'name': 'map', 'created_by': id(1),
          'created_at': '2026-09-01', 'updated_at': '2026-09-01',
        }];
      default:
        return super.reply(request);
    }
  }
}

class _Server {
  var version = 1;
  String? fault;
  final pages = <String?>[];
  SettlementRepository open() => SettlementRepository(
    client: _client(reply),
    viewerId: id(1),
    tripId: id(4),
    isCurrent: () => true,
  );

  Json get pair => {'revision': '9007199254740993', 'viewer_revision': '$version'};

  Future<Object> reply(http.Request request) async {
    final body = request.body.isEmpty ? <String, dynamic>{} : jsonDecode(request.body) as Json;
    switch (request.url.pathSegments.last) {
      case 'currency_catalog':
        return [
          {'code': 'KRW', 'exponent': 0, 'active': true},
          {'code': 'USD', 'exponent': 2, 'active': true},
        ];
      case 'expense_currency_drafts':
        return [];
      case 'trip_settlement_snapshot':
        return {
          ...pair,
          'base_currency': 'KRW', 'exponent': 0,
          'public_count': 101, 'visible_count': 101, 'ledger_count': 101,
          'confirmed_total_minor': '101', 'shared_total_minor': '101',
          'complete': true, 'reasons': [], 'active_batch': null,
          'balances': [
            {'user_id': id(1), 'paid_minor': '101', 'owed_minor': '0', 'net_minor': '101'},
            {'user_id': id(2), 'paid_minor': '0', 'owed_minor': '101', 'net_minor': '-101'},
          ],
        };
      case 'trip_expense_detail':
        return body['p_expense_id'] == id(201) ? expense(201, 501) : expense(101, 401);
      case 'trip_expense_page':
        expect(body['p_revision'], pair['revision']);
        final after = body['p_after_id'] as String?;
        pages.add(after);
        if (after == null) {
          final rows = [for (var i = 101; i <= 200; i++) expense(i, i + 300)];
          return {...pair, 'rows': rows, 'next': {'expense_date': rows.last['expense_date'], 'id': id(200)}};
        }
        final mode = fault;
        if (mode != 'repeat') fault = null;
        if (mode != null) version++;
        if (mode == 'denied' || mode == 'stale' || mode == 'repeat') {
          return {'code': 'P0001', 'message': mode == 'denied' ? 'denied' : 'stale'};
        }
        final last = expense(201, 501);
        if (mode == 'fx') last['ledger']['fx_to_base'] = 100;
        if (mode == 'foreign') last['trip_id'] = id(8);
        return {
          'revision': body['p_revision'], 'viewer_revision': body['p_viewer_revision'],
          if (mode == 'revision' || mode == 'viewer_revision') mode!: '88',
          'rows': [if (mode != 'count') mode == 'duplicate' ? expense(200, 500) : last],
          'next': null,
        };
      default:
        throw StateError('unexpected query');
    }
  }
}
