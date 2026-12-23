import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/data/models/trip_models.dart';

void main() {
  late Directory cacheDirectory;

  setUp(() async {
    cacheDirectory = await Directory.systemTemp.createTemp('moyeo-cache-test-');
    LocalCacheHelper.debugSetCacheDirectoryProvider(() async => cacheDirectory);
  });

  tearDown(() async {
    LocalCacheHelper.debugSetCacheDirectoryProvider(null);
    if (await cacheDirectory.exists()) {
      await cacheDirectory.delete(recursive: true);
    }
  });

  group('LocalCacheHelper viewer workspace cache', () {
    for (final mode in ['sign', 'authenticated', 'public']) {
      for (final legacy in [false, true]) {
        test('padded cover $mode legacy=$legacy removes credentials on disk', () async {
          const key = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
          const other = ViewerWorkspaceKey(userId: 'viewer-b', tripId: 'trip-1');
          const path = 'trips/trip-1/cover_1.jpg';
          final file = File('${cacheDirectory.path}/${key.cacheFileName}');
          final workspace = _workspaceWithPrivateRows();
          final description = '\n \t${jsonEncode({
            'coverImageUrl': 'https://fixture.invalid/storage/v1/object/$mode/trip-assets/$path?token=old#secret',
            'key': 1,
          })}\r\n ';
          final padded = workspace.copyWith(
            trip: workspace.trip.copyWith(description: description),
          );
          if (legacy) {
            await file.writeAsString(jsonEncode({
              'schemaVersion': key.version,
              'userId': key.userId,
              'tripId': key.tripId,
              'workspace': padded.toJson(),
            }));
          } else {
            await LocalCacheHelper.saveWorkspaceCache(key, padded);
            expect((await file.readAsString()).contains('token='), isFalse);
          }
          final restored = await LocalCacheHelper.readWorkspaceCache(key);
          expect(restored?.trip.description.contains('token='), isFalse);
          expect(jsonDecode(restored!.trip.description), {'coverImageUrl': path, 'key': 1});
          final bytes = await file.readAsString();
          expect(bytes.contains('token='), isFalse);
          expect(bytes.contains('#secret'), isFalse);
          expect(bytes.contains('private-b'), isFalse);
          expect(await LocalCacheHelper.readWorkspaceCache(other), isNull);
        });
      }
    }
    test('late-reload old logout cannot erase a new same-user publication', () async {
      const key = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
      final workspace = _workspaceWithPrivateRows();
      await LocalCacheHelper.saveWorkspaceCache(key, workspace);
      final gate = Completer<Directory>();
      LocalCacheHelper.debugSetCacheDirectoryProvider(() => gate.future);
      final cleanup = LocalCacheHelper.deleteWorkspaceCachesForUser(key.userId);
      LocalCacheHelper.debugSetCacheDirectoryProvider(() async => cacheDirectory);
      final updated = workspace.copyWith(trip: workspace.trip.copyWith(
        title: 'new',
        description: '{"coverImageUrl":"https://fixture.invalid/storage/v1/object/sign/trip-assets/trips/trip-1/cover_1.jpg?token=expired"}',
      ));
      await LocalCacheHelper.saveWorkspaceCache(key, updated);
      gate.complete(cacheDirectory);
      await cleanup;
      final saved = await LocalCacheHelper.readWorkspaceCache(key);
      expect(saved?.trip.title, 'new');
      final raw = await File('${cacheDirectory.path}/${key.cacheFileName}').readAsString();
      expect(raw, isNot(contains('token=')));
      expect(saved?.trip.description, '{"coverImageUrl":"trips/trip-1/cover_1.jpg"}');
    });

    test(
      'Given a legacy trip-only file, when reading v2, then it deletes it without decoding',
      () async {
        // Given
        const key = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        final legacyFile = File('${cacheDirectory.path}/workspace_trip-1.json');
        await legacyFile.writeAsString('{ this is intentionally not JSON');

        // When
        final cached = await LocalCacheHelper.readWorkspaceCache(key);

        // Then
        expect(cached, isNull);
        expect(await legacyFile.exists(), isFalse);
      },
    );

    test(
      'Given corrupt or mismatched v2 files, when reading, then it fails closed and removes them',
      () async {
        // Given
        const key = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        final cacheFile = File('${cacheDirectory.path}/${key.cacheFileName}');
        await cacheFile.writeAsString(
          jsonEncode({
            'schemaVersion': 1,
            'userId': key.userId,
            'tripId': key.tripId,
            'workspace': '{not a workspace}',
          }),
        );

        // When
        final mismatched = await LocalCacheHelper.readWorkspaceCache(key);

        // Then
        expect(mismatched, isNull);
        expect(await cacheFile.exists(), isFalse);

        // Given
        await cacheFile.writeAsString('{corrupt');

        // When
        final corrupt = await LocalCacheHelper.readWorkspaceCache(key);

        // Then
        expect(corrupt, isNull);
        expect(await cacheFile.exists(), isFalse);

        // Given
        await cacheFile.writeAsString(
          jsonEncode({
            'schemaVersion': ViewerWorkspaceKey.schemaVersion,
            'userId': 'viewer-b',
            'tripId': key.tripId,
            'workspace': _workspaceWithPrivateRows().toJson(),
          }),
        );

        // When
        final otherViewer = await LocalCacheHelper.readWorkspaceCache(key);

        // Then
        expect(otherViewer, isNull);
        expect(await cacheFile.exists(), isFalse);
      },
    );

    test(
      'Given a valid envelope with an injected other-viewer private row, when A reads it, then the row is removed after decode',
      () async {
        // Given
        const key = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        final cacheFile = File('${cacheDirectory.path}/${key.cacheFileName}');
        await cacheFile.writeAsString(
          jsonEncode({
            'schemaVersion': ViewerWorkspaceKey.schemaVersion,
            'userId': key.userId,
            'tripId': key.tripId,
            'workspace': _workspaceWithPrivateRows().toJson(),
          }),
        );

        // When
        final workspace = await LocalCacheHelper.readWorkspaceCache(key);

        // Then
        expect(workspace?.expenses.map((expense) => expense.id), [
          'trip-visible',
          'private-a',
        ]);
      },
    );

    test(
      'Given A and B share a trip, when both save, then files and sanitized rows remain viewer-scoped',
      () async {
        // Given
        const aKey = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        const bKey = ViewerWorkspaceKey(userId: 'viewer-b', tripId: 'trip-1');
        final workspace = _workspaceWithPrivateRows();

        // When
        await LocalCacheHelper.saveWorkspaceCache(aKey, workspace);
        await LocalCacheHelper.saveWorkspaceCache(bKey, workspace);
        final aWorkspace = await LocalCacheHelper.readWorkspaceCache(aKey);
        final bWorkspace = await LocalCacheHelper.readWorkspaceCache(bKey);

        // Then
        expect(aKey.cacheFileName, isNot(bKey.cacheFileName));
        expect(aWorkspace?.expenses.map((expense) => expense.id), [
          'trip-visible',
          'private-a',
        ]);
        expect(bWorkspace?.expenses.map((expense) => expense.id), [
          'trip-visible',
          'private-b',
        ]);
      },
    );

    test(
      'Given viewer-scoped files, when deleting a trip or viewer, then only that scoped cache is removed',
      () async {
        // Given
        const aTripOne = ViewerWorkspaceKey(
          userId: 'viewer-a',
          tripId: 'trip-1',
        );
        const aTripTwo = ViewerWorkspaceKey(
          userId: 'viewer-a',
          tripId: 'trip-2',
        );
        const bTripOne = ViewerWorkspaceKey(
          userId: 'viewer-b',
          tripId: 'trip-1',
        );
        await LocalCacheHelper.saveWorkspaceCache(
          aTripOne,
          _workspaceWithPrivateRows(),
        );
        await LocalCacheHelper.saveWorkspaceCache(
          aTripTwo,
          _workspaceWithPrivateRows(tripId: 'trip-2'),
        );
        await LocalCacheHelper.saveWorkspaceCache(
          bTripOne,
          _workspaceWithPrivateRows(),
        );

        // When
        await LocalCacheHelper.deleteWorkspaceCache(aTripOne);

        // Then
        expect(await LocalCacheHelper.readWorkspaceCache(aTripOne), isNull);
        expect(await LocalCacheHelper.readWorkspaceCache(aTripTwo), isNotNull);
        expect(await LocalCacheHelper.readWorkspaceCache(bTripOne), isNotNull);

        // When
        await LocalCacheHelper.deleteWorkspaceCachesForUser('viewer-a');

        // Then
        expect(await LocalCacheHelper.readWorkspaceCache(aTripTwo), isNull);
        expect(await LocalCacheHelper.readWorkspaceCache(bTripOne), isNotNull);
      },
    );

    test(
      'Given a save that loses its viewer before a directory resolves, when it resumes, then it writes no cache file',
      () async {
        // Given
        const key = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        final directory = Completer<Directory>();
        LocalCacheHelper.debugSetCacheDirectoryProvider(() => directory.future);
        var isCurrent = true;

        // When
        final save = LocalCacheHelper.saveWorkspaceCache(
          key,
          _workspaceWithPrivateRows(),
          isCurrent: () => isCurrent,
        );
        isCurrent = false;
        directory.complete(cacheDirectory);
        await save;

        // Then
        final cacheFile = File('${cacheDirectory.path}/${key.cacheFileName}');
        expect(await cacheFile.exists(), isFalse);
      },
    );
  });
}

TripWorkspace _workspaceWithPrivateRows({String tripId = 'trip-1'}) {
  Expense expense({
    required String id,
    required String creator,
    required ExpenseVisibility visibility,
  }) {
    return Expense(
      id: id,
      tripId: tripId,
      title: id,
      totalAmount: 100,
      currency: 'KRW',
      fxRate: 1,
      amountBase: 100,
      paidBy: creator,
      createdBy: creator,
      visibility: visibility,
      splitType: 'equal',
      expenseDate: '2026-07-16',
      note: '',
      payerType: 'individual',
      payMethod: 'card',
      isDeposit: false,
      splitMembers: const [],
    );
  }

  return TripWorkspace(
    trip: Trip(
      id: tripId,
      title: 'trip',
      startDate: '2026-07-16',
      endDate: '2026-07-17',
      description: '',
      baseCurrency: 'KRW',
    ),
    members: const [],
    places: const [],
    schedules: const [],
    expenses: [
      expense(
        id: 'trip-visible',
        creator: 'viewer-a',
        visibility: ExpenseVisibility.trip,
      ),
      expense(
        id: 'private-a',
        creator: 'viewer-a',
        visibility: ExpenseVisibility.private,
      ),
      expense(
        id: 'private-b',
        creator: 'viewer-b',
        visibility: ExpenseVisibility.private,
      ),
    ],
    photos: const [],
    scheduleVotes: const [],
    shoppingItems: const [],
  );
}
