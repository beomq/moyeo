import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_state.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_dashboard_viewmodel.dart';
import 'package:moyeo/presentation/global_itinerary/global_itinerary_controller.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/workspace_memo.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'workspace_refresh_cases.dart';

void _boundedTest(String description, FutureOr<void> Function() body) {
  test(description, body, timeout: const Timeout(Duration(seconds: 5)));
}

void main() {
  _workspaceRefreshCases();
  group('currentUserTripWorkspaceProvider identity boundary', () {
    _boundedTest(
      'Given an in-flight A cache read, when B becomes current, then A never publishes or starts a network load',
      () async {
        // Given
        final cache = _ControlledCacheStore();
        final repository = _ControlledTripRepository();
        final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
          (ref) =>
              const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
        );
        final container = _container(
          viewerProvider: viewerProvider,
          cache: cache,
          repository: repository,
        );
        addTearDown(container.dispose);
        final history = <TripWorkspaceState>[];
        final subscription = container.listen(
          currentUserTripWorkspaceProvider('trip-1'),
          (_, next) => history.add(next),
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        const aKey = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        const bKey = ViewerWorkspaceKey(userId: 'viewer-b', tripId: 'trip-1');

        await cache.waitUntilRead(aKey, 0);
        expect(cache.readKeys, [aKey]);
        history.clear();

        // When
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-b', generation: 2);
        expect(
          _isLoading(
            container.read(currentUserTripWorkspaceProvider('trip-1')),
          ),
          isTrue,
        );
        await cache.waitUntilRead(bKey, 0);
        final staleCacheCompletionProcessed = cache
            .waitUntilReadCompletionProcessed(aKey, 0);
        cache.completeRead(
          aKey,
          _workspace('trip-1', privateOwner: 'viewer-a'),
        );
        await staleCacheCompletionProcessed;

        // Then
        expect(history, isEmpty);
        expect(_privateIds(history), isEmpty);
        expect(cache.readKeys, [aKey, bKey]);
        expect(repository.requests, isEmpty);
        expect(cache.saveKeys, isEmpty);
        expect(
          _isLoading(
            container.read(currentUserTripWorkspaceProvider('trip-1')),
          ),
          isTrue,
        );
      },
    );

    _boundedTest(
      'Given A network work has started, when B becomes current, then A cannot publish or save after the switch',
      () async {
        // Given
        final cache = _ControlledCacheStore();
        final repository = _ControlledTripRepository();
        final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
          (ref) =>
              const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
        );
        final container = _container(
          viewerProvider: viewerProvider,
          cache: cache,
          repository: repository,
        );
        addTearDown(container.dispose);
        final history = <TripWorkspaceState>[];
        final subscription = container.listen(
          currentUserTripWorkspaceProvider('trip-1'),
          (_, next) => history.add(next),
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        const aKey = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        const bKey = ViewerWorkspaceKey(userId: 'viewer-b', tripId: 'trip-1');

        await cache.waitUntilRead(aKey, 0);
        cache.completeRead(
          aKey,
          _workspace('trip-1', privateOwner: 'viewer-a'),
        );
        await repository.waitUntilRequest(0);
        expect(repository.requests, hasLength(1));
        history.clear();

        // When
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-b', generation: 2);
        expect(
          _isLoading(
            container.read(currentUserTripWorkspaceProvider('trip-1')),
          ),
          isTrue,
        );
        await cache.waitUntilRead(bKey, 0);
        final staleNetworkCompletionProcessed = repository
            .waitUntilCompletionProcessed(0);
        repository.complete(
          0,
          Result.success(_workspace('trip-1', privateOwner: 'viewer-a')),
        );
        await staleNetworkCompletionProcessed;

        // Then
        expect(history, isEmpty);
        expect(_privateIds(history), isEmpty);
        expect(cache.readKeys, [aKey, bKey]);
        expect(repository.requests, hasLength(1));
        expect(cache.saveKeys, isEmpty);
        expect(
          _isLoading(
            container.read(currentUserTripWorkspaceProvider('trip-1')),
          ),
          isTrue,
        );
      },
    );

    _boundedTest(
      'Given an in-flight A workspace data provider, when B becomes current, then delayed A work cannot satisfy the current result',
      () async {
        // Given
        final repository = _ControlledTripRepository();
        final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
          (ref) =>
              const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
        );
        final container = _container(
          viewerProvider: viewerProvider,
          cache: _ImmediateCacheStore(),
          repository: repository,
        );
        addTearDown(container.dispose);
        final subscription = container.listen(
          currentUserTripWorkspaceDataProvider('trip-1'),
          (_, _) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        final aResultFuture = container.read(
          currentUserTripWorkspaceDataProvider('trip-1').future,
        );
        await repository.waitUntilRequest(0);

        // When
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-b', generation: 2);
        final bResultFuture = container.read(
          currentUserTripWorkspaceDataProvider('trip-1').future,
        );
        await repository.waitUntilRequest(1);
        repository.complete(
          0,
          Result.success(_workspace('trip-1', privateOwner: 'viewer-a')),
        );
        repository.complete(
          1,
          Result.success(_workspace('trip-1', privateOwner: 'viewer-b')),
        );

        // Then
        final aResult = await aResultFuture;
        final bResult = await bResultFuture;
        expect(
          aResult.when(
            success:
                (workspace) => workspace.expenses.map((expense) => expense.id),
            failure: (error) => <String>[],
          ),
          ['private-viewer-b'],
        );
        expect(
          bResult.when(
            success:
                (workspace) => workspace.expenses.map((expense) => expense.id),
            failure: (error) => throw error,
          ),
          ['private-viewer-b'],
        );
      },
    );

    _boundedTest(
      'Given offline A and B cache state, when switching A to B to A, then each render uses only the matching viewer key',
      () async {
        // Given
        const aKey = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        const bKey = ViewerWorkspaceKey(userId: 'viewer-b', tripId: 'trip-1');
        final cache = _ControlledCacheStore();
        final repository = _FailingTripRepository();
        final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
          (ref) =>
              const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
        );
        final container = _container(
          viewerProvider: viewerProvider,
          cache: cache,
          repository: repository,
        );
        addTearDown(container.dispose);
        final history = <TripWorkspaceState>[];
        var privateWorkspaceRendered = Completer<void>();
        final subscription = container.listen(
          currentUserTripWorkspaceProvider('trip-1'),
          (_, next) {
            history.add(next);
            if (_privateIds([next]).isNotEmpty &&
                !privateWorkspaceRendered.isCompleted) {
              privateWorkspaceRendered.complete();
            }
          },
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        await cache.waitUntilRead(aKey, 0);
        cache.completeRead(
          aKey,
          _workspace('trip-1', privateOwner: 'viewer-a'),
        );
        await privateWorkspaceRendered.future;
        expect(_privateIds(history), ['private-viewer-a']);
        history.clear();

        // When
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-b', generation: 2);

        // Then
        expect(_privateIds(history), isEmpty);
        expect(
          _isLoading(
            container.read(currentUserTripWorkspaceProvider('trip-1')),
          ),
          isTrue,
        );
        await cache.waitUntilRead(bKey, 0);
        cache.completeRead(bKey, null);
        history.clear();

        // When
        privateWorkspaceRendered = Completer<void>();
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 3);
        await cache.waitUntilRead(aKey, 1);
        cache.completeRead(
          aKey,
          _workspace('trip-1', privateOwner: 'viewer-a'),
          occurrence: 1,
        );
        await privateWorkspaceRendered.future;

        // Then
        expect(_privateIds(history), ['private-viewer-a']);
        expect(cache.readKeys, [aKey, bKey, aKey]);
      },
    );

    _boundedTest(
      'Given real A disk cache and offline B, when switching A to B to A, then only the matching v2 cache renders',
      () async {
        // Given
        final cacheDirectory = await Directory.systemTemp.createTemp(
          'moyeo-workspace-manual-qa-',
        );
        LocalCacheHelper.debugSetCacheDirectoryProvider(
          () async => cacheDirectory,
        );
        addTearDown(() async {
          LocalCacheHelper.debugSetCacheDirectoryProvider(null);
          if (await cacheDirectory.exists()) {
            await cacheDirectory.delete(recursive: true);
          }
        });
        const aKey = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        const bKey = ViewerWorkspaceKey(userId: 'viewer-b', tripId: 'trip-1');
        await LocalCacheHelper.saveWorkspaceCache(
          aKey,
          _workspace('trip-1', privateOwner: 'viewer-a'),
        );
        final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
          (ref) =>
              const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
        );
        final container = _container(
          viewerProvider: viewerProvider,
          cache: const LocalWorkspaceCacheStore(),
          repository: _FailingTripRepository(),
        );
        addTearDown(container.dispose);
        final history = <TripWorkspaceState>[];
        var aRender = Completer<void>();
        var bRender = Completer<void>();
        var waitingForB = false;
        final subscription = container.listen(
          currentUserTripWorkspaceProvider('trip-1'),
          (_, next) {
            history.add(next);
            if (waitingForB &&
                _privateIds([next]).isEmpty &&
                !bRender.isCompleted) {
              bRender.complete();
            }
            if (!waitingForB &&
                _privateIds([next]).contains('private-viewer-a') &&
                !aRender.isCompleted) {
              aRender.complete();
            }
          },
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        await aRender.future;
        final aFile = File('${cacheDirectory.path}/${aKey.cacheFileName}');
        final bFile = File('${cacheDirectory.path}/${bKey.cacheFileName}');
        expect(await aFile.exists(), isTrue);
        expect(await bFile.exists(), isFalse);
        expect(_privateIds(history), ['private-viewer-a']);

        // When
        history.clear();
        waitingForB = true;
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-b', generation: 2);

        // Then
        expect(
          _isLoading(
            container.read(currentUserTripWorkspaceProvider('trip-1')),
          ),
          isTrue,
        );
        await bRender.future;
        expect(_privateIds(history), isEmpty);
        expect(await LocalCacheHelper.readWorkspaceCache(bKey), isNull);

        // When
        history.clear();
        waitingForB = false;
        aRender = Completer<void>();
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 3);

        // Then
        await aRender.future;
        expect(_privateIds(history), ['private-viewer-a']);
        expect(await aFile.exists(), isTrue);
      },
    );

    _boundedTest(
      'Given a same-user token refresh and logout, when identity changes, then refresh keeps state while logout synchronously clears it',
      () async {
        // Given
        const aKey = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        final cache = _ControlledCacheStore();
        final repository = _ControlledTripRepository();
        final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
          (ref) =>
              const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
        );
        final container = _container(
          viewerProvider: viewerProvider,
          cache: cache,
          repository: repository,
        );
        addTearDown(container.dispose);
        final history = <TripWorkspaceState>[];
        final aPrivateRendered = Completer<void>();
        final subscription = container.listen(
          currentUserTripWorkspaceProvider('trip-1'),
          (_, next) {
            history.add(next);
            if (_privateIds([next]).isNotEmpty &&
                !aPrivateRendered.isCompleted) {
              aPrivateRendered.complete();
            }
          },
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        await cache.waitUntilRead(aKey, 0);
        cache.completeRead(
          aKey,
          _workspace('trip-1', privateOwner: 'viewer-a'),
        );
        await aPrivateRendered.future;
        await repository.waitUntilRequest(0);
        final historyBeforeRefresh = List<TripWorkspaceState>.from(history);

        // When
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1);

        // Then
        expect(history, historyBeforeRefresh);
        expect(cache.readKeys, [aKey]);
        expect(repository.requests, hasLength(1));

        // When
        history.clear();
        container.read(viewerProvider.notifier).state = null;
        expect(
          _isLoading(
            container.read(currentUserTripWorkspaceProvider('trip-1')),
          ),
          isTrue,
        );
        final staleNetworkCompletionProcessed = repository
            .waitUntilCompletionProcessed(0);
        repository.complete(
          0,
          Result.success(_workspace('trip-1', privateOwner: 'viewer-a')),
        );
        await staleNetworkCompletionProcessed;

        // Then
        expect(history.map(_isLoading), everyElement(isTrue));
        expect(_privateIds(history), isEmpty);
        expect(cache.saveKeys, isEmpty);
        expect(
          _isLoading(
            container.read(currentUserTripWorkspaceProvider('trip-1')),
          ),
          isTrue,
        );
      },
    );

    _boundedTest(
      'Given a full current-key photo cache, when a partial response arrives, then photos preserve only for that same key',
      () async {
        // Given
        const aKey = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        const bKey = ViewerWorkspaceKey(userId: 'viewer-b', tripId: 'trip-1');
        final aCachedWorkspace = _workspace(
          'trip-1',
          privateOwner: 'viewer-a',
          photos: [_photo('photo-a')],
        );
        final bCachedWorkspace = _workspace('trip-1', privateOwner: 'viewer-b');
        final cache = _ControlledCacheStore();
        final repository = _ControlledTripRepository();
        final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
          (ref) =>
              const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
        );
        final container = _container(
          viewerProvider: viewerProvider,
          cache: cache,
          repository: repository,
        );
        addTearDown(container.dispose);

        final subscription = container.listen(
          currentUserTripWorkspaceProvider('trip-1'),
          (_, _) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        await cache.waitUntilRead(aKey, 0);
        cache.completeRead(aKey, aCachedWorkspace);
        await repository.waitUntilRequest(0);
        repository.complete(0, Result.success(aCachedWorkspace));

        // When
        final aResultFuture = container
            .read(currentUserTripWorkspaceProvider('trip-1').notifier)
            .loadWorkspace('trip-1', includePhotos: false);
        await cache.waitUntilRead(aKey, 1);
        cache.completeRead(aKey, aCachedWorkspace, occurrence: 1);
        await repository.waitUntilRequest(1);
        repository.complete(
          1,
          Result.success(_workspace('trip-1', privateOwner: 'viewer-a')),
        );
        final aResult = await aResultFuture;
        final aWorkspace = aResult.when(
          success: (workspace) => workspace,
          failure: (error) => throw error,
        );

        // Then
        expect(aWorkspace.photos.map((photo) => photo.id), ['photo-a']);

        // When
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-b', generation: 2);
        await cache.waitUntilRead(bKey, 0);
        cache.completeRead(bKey, bCachedWorkspace);
        await repository.waitUntilRequest(2);
        repository.complete(2, Result.success(bCachedWorkspace));
        final bResultFuture = container
            .read(currentUserTripWorkspaceProvider('trip-1').notifier)
            .loadWorkspace('trip-1', includePhotos: false);
        await cache.waitUntilRead(bKey, 1);
        cache.completeRead(bKey, bCachedWorkspace, occurrence: 1);
        await repository.waitUntilRequest(3);
        repository.complete(
          3,
          Result.success(_workspace('trip-1', privateOwner: 'viewer-b')),
        );
        final bResult = await bResultFuture;
        final bWorkspace = bResult.when(
          success: (workspace) => workspace,
          failure: (error) => throw error,
        );

        // Then
        expect(bWorkspace.photos, isEmpty);
      },
    );

    _boundedTest(
      'Given a trip deletion, when it succeeds, then the exact current viewer cache is removed',
      () async {
        // Given
        final cache = _ImmediateCacheStore();
        final repository = _DeletingTripRepository();
        final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
          (ref) =>
              const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
        );
        final container = _container(
          viewerProvider: viewerProvider,
          cache: cache,
          repository: repository,
        );
        addTearDown(container.dispose);

        // When
        final result =
            await container
                .read(currentUserTripWorkspaceProvider('trip-1').notifier)
                .deleteTrip();

        // Then
        expect(
          result.when(success: (_) => true, failure: (_) => false),
          isTrue,
        );
        expect(cache.deletedKeys, [
          const ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1'),
        ]);
      },
    );

    _boundedTest(
      'Given the mobile source tree, when scanning workspace boundaries, then no trip-only workspace provider call site remains',
      () {
        // Given
        final dartSources = Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.dart'));

        // When
        final violations = <String>[];
        for (final source in dartSources) {
          final content = source.readAsStringSync();
          if (RegExp(r'\btripWorkspaceViewModelProvider\b').hasMatch(content) ||
              RegExp(r'\btripWorkspaceProvider\b').hasMatch(content)) {
            violations.add(source.path);
          }
        }

        // Then
        expect(violations, isEmpty);
      },
    );
  });

  group('WorkspaceViewerIdentityController', () {
    _boundedTest(
      'Given viewer A, when A refreshes then B signs in and logs out, then generations and cleanup follow identity only',
      () async {
        // Given
        final userProvider = StateProvider<User?>(
          (ref) => _viewerUser('viewer-a'),
        );
        final cleaner = _ControlledWorkspaceCacheCleaner();
        final container = ProviderContainer(
          overrides: [
            currentUserProvider.overrideWith((ref) => ref.watch(userProvider)),
            workspaceCacheCleanerProvider.overrideWithValue(cleaner),
          ],
        );
        addTearDown(container.dispose);
        final history = <WorkspaceViewerIdentity?>[];
        final subscription = container.listen(
          currentWorkspaceViewerProvider,
          (_, next) => history.add(next),
          fireImmediately: true,
        );
        addTearDown(subscription.close);
        final initial = container.read(currentWorkspaceViewerProvider)!;

        // When
        container.read(userProvider.notifier).state = _viewerUser('viewer-a');

        // Then
        expect(container.read(currentWorkspaceViewerProvider), same(initial));
        expect(cleaner.clearedViewerIds, isEmpty);
        expect(cleaner.legacyClearCount, 1);

        // When
        container.read(userProvider.notifier).state = _viewerUser('viewer-b');
        final bIdentity = container.read(currentWorkspaceViewerProvider)!;

        // Then
        expect(bIdentity.userId, 'viewer-b');
        expect(bIdentity.generation, initial.generation + 1);
        expect(cleaner.clearedViewerIds, ['viewer-a']);
        expect(cleaner.legacyClearCount, 2);

        // When
        container.read(userProvider.notifier).state = null;

        // Then
        expect(container.read(currentWorkspaceViewerProvider), isNull);
        expect(cleaner.clearedViewerIds, ['viewer-a', 'viewer-b']);
        expect(cleaner.legacyClearCount, 3);
        expect(history.map((identity) => identity?.userId), [
          'viewer-a',
          'viewer-b',
          null,
        ]);
      },
    );

    _boundedTest(
      'Given real viewer cache files, when auth changes A to B to logout, then each prior viewer file is removed',
      () async {
        // Given
        final cacheDirectory = await Directory.systemTemp.createTemp(
          'moyeo-auth-cache-lifecycle-',
        );
        LocalCacheHelper.debugSetCacheDirectoryProvider(
          () async => cacheDirectory,
        );
        addTearDown(() async {
          LocalCacheHelper.debugSetCacheDirectoryProvider(null);
          if (await cacheDirectory.exists()) {
            await cacheDirectory.delete(recursive: true);
          }
        });
        const aKey = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
        const bKey = ViewerWorkspaceKey(userId: 'viewer-b', tripId: 'trip-1');
        await LocalCacheHelper.saveWorkspaceCache(
          aKey,
          _workspace('trip-1', privateOwner: 'viewer-a'),
        );
        await LocalCacheHelper.saveWorkspaceCache(
          bKey,
          _workspace('trip-1', privateOwner: 'viewer-b'),
        );
        final legacyFile = File('${cacheDirectory.path}/workspace_trip-1.json');
        await legacyFile.writeAsString('{legacy data is never decoded}');
        final userProvider = StateProvider<User?>(
          (ref) => _viewerUser('viewer-a'),
        );
        final cleaner = _DelegatingWorkspaceCacheCleaner(
          const LocalWorkspaceCacheCleaner(),
        );
        final container = ProviderContainer(
          overrides: [
            currentUserProvider.overrideWith((ref) => ref.watch(userProvider)),
            workspaceCacheCleanerProvider.overrideWithValue(cleaner),
          ],
        );
        addTearDown(container.dispose);
        final subscription = container.listen(
          currentWorkspaceViewerProvider,
          (_, _) {},
          fireImmediately: true,
        );
        addTearDown(subscription.close);

        await cleaner.waitUntilLegacyClear(0);
        expect(await legacyFile.exists(), isFalse);
        expect(
          await File('${cacheDirectory.path}/${aKey.cacheFileName}').exists(),
          isTrue,
        );

        // When
        container.read(userProvider.notifier).state = _viewerUser('viewer-b');

        // Then
        expect(
          container.read(currentWorkspaceViewerProvider)?.userId,
          'viewer-b',
        );
        await cleaner.waitUntilViewerClear('viewer-a');
        expect(
          await File('${cacheDirectory.path}/${aKey.cacheFileName}').exists(),
          isFalse,
        );
        expect(
          await File('${cacheDirectory.path}/${bKey.cacheFileName}').exists(),
          isTrue,
        );

        // When
        container.read(userProvider.notifier).state = null;

        // Then
        expect(container.read(currentWorkspaceViewerProvider), isNull);
        await cleaner.waitUntilViewerClear('viewer-b');
        expect(
          await File('${cacheDirectory.path}/${bKey.cacheFileName}').exists(),
          isFalse,
        );
      },
    );
  });

  group('WorkspaceMemoRetention', () {
    _boundedTest(
      'Given cached A, when its refresh is loading or fails, then it remains only for the exact A generation and trip',
      () {
        // Given
        final retention = WorkspaceMemoRetention();
        const aTripOne = WorkspaceMemoRetentionKey(
          userId: 'viewer-a',
          generation: 1,
          tripId: 'trip-1',
        );
        final aWorkspace = _workspace('trip-1', privateOwner: 'viewer-a');

        // When
        final cachedMemo = retention.resolve(
          key: aTripOne,
          state: TripWorkspaceState.success(aWorkspace),
        );
        final loadingMemo = retention.resolve(
          key: aTripOne,
          state: const TripWorkspaceState.loading(),
        );
        final errorMemo = retention.resolve(
          key: aTripOne,
          state: const TripWorkspaceState.error('offline'),
        );

        // Then
        expect(_memoPrivateIds(cachedMemo), ['private-viewer-a']);
        expect(_memoPrivateIds(loadingMemo), ['private-viewer-a']);
        expect(_memoPrivateIds(errorMemo), ['private-viewer-a']);

        // When
        final bMemo = retention.resolve(
          key: const WorkspaceMemoRetentionKey(
            userId: 'viewer-b',
            generation: 2,
            tripId: 'trip-1',
          ),
          state: const TripWorkspaceState.loading(),
        );
        final newGenerationMemo = retention.resolve(
          key: const WorkspaceMemoRetentionKey(
            userId: 'viewer-a',
            generation: 3,
            tripId: 'trip-1',
          ),
          state: const TripWorkspaceState.error('offline'),
        );
        final otherTripMemo = retention.resolve(
          key: const WorkspaceMemoRetentionKey(
            userId: 'viewer-a',
            generation: 1,
            tripId: 'trip-2',
          ),
          state: const TripWorkspaceState.loading(),
        );
        final loggedOutMemo = retention.resolve(
          key: null,
          state: const TripWorkspaceState.loading(),
        );

        // Then
        expect(bMemo, isNull);
        expect(newGenerationMemo, isNull);
        expect(otherTripMemo, isNull);
        expect(loggedOutMemo, isNull);
      },
    );
  });

  group('TripWorkspaceScreen identity-bound snapshot', () {
    testWidgets(
      'retains the last success only for loading or error on the exact trip, user, and generation',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(() {
          tester.view.resetDevicePixelRatio();
          tester.view.resetPhysicalSize();
        });

        final userProvider = StateProvider<User?>(
          (ref) => _viewerUser('viewer-a'),
        );
        final viewerProvider = StateProvider<WorkspaceViewerIdentity?>(
          (ref) =>
              const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1),
        );
        final container = ProviderContainer(
          overrides: [
            currentUserProvider.overrideWith((ref) => ref.watch(userProvider)),
            currentWorkspaceViewerProvider.overrideWith(
              (ref) => ref.watch(viewerProvider),
            ),
            currentUserTripWorkspaceProvider.overrideWith(
              _SurfaceWorkspaceViewModel.new,
            ),
            tripRepositoryProvider.overrideWithValue(_ControlledTripRepository()),
            tripDashboardViewModelProvider.overrideWith(
              _NoopDashboardViewModel.new,
            ),
            scheduleSetupControllerProvider.overrideWith(
              _CompleteScheduleSetup.new,
            ),
            globalItineraryControllerProvider.overrideWith(
              _EmptyGlobalItineraryController.new,
            ),
          ],
        );
        addTearDown(container.dispose);
        final tripOneState = container.read(
          _surfaceWorkspaceStateProvider('trip-1').notifier,
        );
        final tripTwoState = container.read(
          _surfaceWorkspaceStateProvider('trip-2').notifier,
        );
        tripOneState.state = TripWorkspaceState.success(
          _workspace('trip-1', privateOwner: 'viewer-a'),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: lightTheme,
              home: const _TripWorkspaceSurfaceHarness(),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('trip-1-viewer-a'), findsWidgets);

        tripOneState.state = const TripWorkspaceState.loading();
        expect(
          container
              .read(currentUserWorkspaceMemoProvider('trip-1'))
              ?.workspace
              .trip
              .title,
          'trip-1-viewer-a',
        );
        await tester.pump();
        expect(find.text('trip-1-viewer-a'), findsWidgets);

        tripOneState.state = const TripWorkspaceState.error('offline');
        await tester.pump();
        expect(find.text('trip-1-viewer-a'), findsWidgets);
        expect(find.text('offline'), findsNothing);

        container.read(userProvider.notifier).state = null;
        container.read(viewerProvider.notifier).state = null;
        expect(
          container.read(currentUserWorkspaceMemoProvider('trip-1')),
          isNull,
        );
        await tester.pump();
        expect(find.text('trip-1-viewer-a'), findsNothing);

        container.read(userProvider.notifier).state = _viewerUser('viewer-a');
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1);
        tripOneState.state = TripWorkspaceState.success(
          _workspace('trip-1', privateOwner: 'viewer-a'),
        );
        await tester.pump();
        expect(find.text('trip-1-viewer-a'), findsWidgets);

        tripOneState.state = const TripWorkspaceState.loading();
        container.read(userProvider.notifier).state = _viewerUser('viewer-b');
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-b', generation: 2);
        expect(
          container.read(currentUserWorkspaceMemoProvider('trip-1')),
          isNull,
        );
        await tester.pump();
        expect(find.text('trip-1-viewer-a'), findsNothing);

        tripOneState.state = TripWorkspaceState.success(
          _workspace('trip-1', privateOwner: 'viewer-b'),
        );
        await tester.pump();
        expect(find.text('trip-1-viewer-b'), findsWidgets);

        tripOneState.state = const TripWorkspaceState.loading();
        container.read(viewerProvider.notifier).state =
            const WorkspaceViewerIdentity(userId: 'viewer-b', generation: 3);
        expect(
          container.read(currentUserWorkspaceMemoProvider('trip-1')),
          isNull,
        );
        await tester.pump();
        expect(find.text('trip-1-viewer-b'), findsNothing);

        tripOneState.state = TripWorkspaceState.success(
          _workspace('trip-1', privateOwner: 'viewer-b'),
        );
        await tester.pump();
        expect(find.text('trip-1-viewer-b'), findsWidgets);

        tripTwoState.state = const TripWorkspaceState.loading();
        expect(
          container.read(currentUserWorkspaceMemoProvider('trip-2')),
          isNull,
        );
        tester
            .state<_TripWorkspaceSurfaceHarnessState>(
              find.byType(_TripWorkspaceSurfaceHarness),
            )
            .showTrip('trip-2');
        await tester.pump();
        expect(find.text('trip-1-viewer-b'), findsNothing);
        expect(find.text('trip-2-viewer-b'), findsNothing);
      },
      timeout: const Timeout(Duration(seconds: 10)),
    );
  });
}

class _EmptyGlobalItineraryController extends GlobalItineraryController {
  @override
  GlobalItineraryState build(String tripId) => const GlobalItineraryState();
}

class _CompleteScheduleSetup extends ScheduleSetupController {
  @override
  ScheduleSetupState build(String tripId) => const ScheduleSetupState(
    cityPeriodComplete: true,
    personalComplete: true,
  );
}

final _surfaceWorkspaceStateProvider =
    StateProvider.family<TripWorkspaceState, String>(
      (ref, tripId) => const TripWorkspaceState.loading(),
    );

class _SurfaceWorkspaceViewModel extends CurrentUserTripWorkspaceViewModel {
  @override
  Future<Result<TripWorkspace, Exception>> ensureHome() =>
      loadWorkspace(tripId, includePhotos: false);

  @override
  TripWorkspaceState build(String tripId) =>
      ref.watch(_surfaceWorkspaceStateProvider(tripId));

  @override
  Future<Result<TripWorkspace, Exception>> loadWorkspace(
    String targetTripId, {
    bool includePhotos = true,
  }) async =>
      Result.success(_workspace(targetTripId, privateOwner: 'surface-viewer'));
}

class _NoopDashboardViewModel extends TripDashboardViewModel {
  @override
  TripDashboardState build(String tripId) => const TripDashboardState();

  @override
  void initialize(TripWorkspace workspace) {}
}

class _TripWorkspaceSurfaceHarness extends StatefulWidget {
  const _TripWorkspaceSurfaceHarness();

  @override
  State<_TripWorkspaceSurfaceHarness> createState() =>
      _TripWorkspaceSurfaceHarnessState();
}

class _TripWorkspaceSurfaceHarnessState
    extends State<_TripWorkspaceSurfaceHarness> {
  String _tripId = 'trip-1';

  void showTrip(String tripId) {
    setState(() => _tripId = tripId);
  }

  @override
  Widget build(BuildContext context) => TripWorkspaceScreen(tripId: _tripId);
}

ProviderContainer _container({
  required StateProvider<WorkspaceViewerIdentity?> viewerProvider,
  required WorkspaceCacheStore cache,
  required TripRepository repository,
}) {
  return ProviderContainer(
    overrides: [
      currentWorkspaceViewerProvider.overrideWith(
        (ref) => ref.watch(viewerProvider),
      ),
      workspaceCacheStoreProvider.overrideWithValue(cache),
      tripRepositoryProvider.overrideWithValue(repository),
    ],
  );
}

bool _isLoading(TripWorkspaceState state) =>
    state.maybeWhen(loading: () => true, orElse: () => false);

List<String> _privateIds(Iterable<TripWorkspaceState> history) {
  return [
    for (final state in history)
      ...state.whenOrNull(
            success:
                (workspace) =>
                    workspace.expenses
                        .where(
                          (expense) =>
                              expense.visibility == ExpenseVisibility.private,
                        )
                        .map((expense) => expense.id)
                        .toList(),
          ) ??
          const <String>[],
  ];
}

List<String> _memoPrivateIds(WorkspaceMemo? memo) =>
    _privateIds([TripWorkspaceState.success(memo!.workspace)]);

TripWorkspace _workspace(
  String tripId, {
  required String privateOwner,
  List<Photo> photos = const [],
}) {
  return TripWorkspace(
    trip: Trip(
      id: tripId,
      title: '$tripId-$privateOwner',
      startDate: '2026-07-16',
      endDate: '2026-07-17',
      description: '',
      baseCurrency: 'KRW',
    ),
    members: const [],
    places: const [],
    schedules: const [],
    expenses: [
      Expense(
        id: 'private-$privateOwner',
        tripId: tripId,
        title: 'private',
        totalAmount: 1,
        currency: 'KRW',
        fxRate: 1,
        amountBase: 1,
        paidBy: privateOwner,
        createdBy: privateOwner,
        visibility: ExpenseVisibility.private,
        splitType: 'equal',
        expenseDate: '2026-07-16',
        note: '',
        payerType: 'individual',
        payMethod: 'card',
        isDeposit: false,
        splitMembers: const [],
      ),
    ],
    photos: photos,
    scheduleVotes: const [],
    shoppingItems: const [],
  );
}

Photo _photo(String id) => Photo(
  id: id,
  tripId: 'trip-1',
  storagePath: 'photos/$id.webp',
  uploadedBy: 'viewer-a',
  uploadedAt: '2026-07-16',
  lat: null,
  lng: null,
  takenAt: null,
  displayUrl: 'https://example.test/$id.webp',
  thumbnailUrl: 'https://example.test/$id-thumb.webp',
);

User _viewerUser(String id) => User(
  id: id,
  appMetadata: const <String, dynamic>{},
  userMetadata: const <String, dynamic>{},
  aud: 'authenticated',
  createdAt: '2026-07-16T00:00:00Z',
);

class _ControlledCacheStore implements WorkspaceCacheStore {
  final Map<ViewerWorkspaceKey, List<_CacheRead>> _reads = {};
  final Map<ViewerWorkspaceKey, int> _readCounts = {};
  final List<ViewerWorkspaceKey> readKeys = [];
  final List<ViewerWorkspaceKey> saveKeys = [];
  final List<ViewerWorkspaceKey> deletedKeys = [];

  @override
  Future<TripWorkspace?> readWorkspaceCache(ViewerWorkspaceKey key) {
    final occurrence = _readCounts[key] ?? 0;
    _readCounts[key] = occurrence + 1;
    final read = _readAt(key, occurrence);
    readKeys.add(key);
    read.started.complete();
    return read.result.future;
  }

  Future<void> waitUntilRead(ViewerWorkspaceKey key, int occurrence) =>
      _readAt(key, occurrence).started.future;

  // `waitUntilRead` resumes after the production `await` is registered. This
  // callback is therefore queued after the production continuation it observes.
  Future<void> waitUntilReadCompletionProcessed(
    ViewerWorkspaceKey key,
    int occurrence,
  ) => _readAt(key, occurrence).result.future.then<void>((_) {});

  void completeRead(
    ViewerWorkspaceKey key,
    TripWorkspace? workspace, {
    int occurrence = 0,
  }) {
    _readAt(key, occurrence).result.complete(workspace);
  }

  _CacheRead _readAt(ViewerWorkspaceKey key, int occurrence) {
    final reads = _reads.putIfAbsent(key, () => []);
    final missingReadCount = occurrence + 1 - reads.length;
    if (missingReadCount > 0) {
      reads.addAll(
        List<_CacheRead>.generate(missingReadCount, (_) => _CacheRead()),
      );
    }
    return reads[occurrence];
  }

  @override
  Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    required bool Function() isCurrent,
  }) async {
    saveKeys.add(key);
  }

  @override
  Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) async {
    deletedKeys.add(key);
  }
}

class _CacheRead {
  final Completer<void> started = Completer<void>();
  final Completer<TripWorkspace?> result = Completer<TripWorkspace?>();
}

class _ImmediateCacheStore implements WorkspaceCacheStore {
  final List<ViewerWorkspaceKey> readKeys = [];
  final List<ViewerWorkspaceKey> saveKeys = [];
  final List<ViewerWorkspaceKey> deletedKeys = [];

  @override
  Future<TripWorkspace?> readWorkspaceCache(ViewerWorkspaceKey key) async {
    readKeys.add(key);
    return null;
  }

  @override
  Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    required bool Function() isCurrent,
  }) async {
    saveKeys.add(key);
  }

  @override
  Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) async {
    deletedKeys.add(key);
  }
}

class _ControlledWorkspaceCacheCleaner implements WorkspaceCacheCleaner {
  final List<String> clearedViewerIds = [];
  var legacyClearCount = 0;

  @override
  Future<void> clearLegacyCaches() async {
    legacyClearCount += 1;
  }

  @override
  Future<void> clearViewerCaches(String userId) async {
    clearedViewerIds.add(userId);
  }
}

class _DelegatingWorkspaceCacheCleaner implements WorkspaceCacheCleaner {
  _DelegatingWorkspaceCacheCleaner(this._delegate);

  final WorkspaceCacheCleaner _delegate;
  final Map<String, Completer<void>> _viewerClears = {};
  final List<Completer<void>> _legacyClears = [];
  var _completedLegacyClears = 0;

  @override
  Future<void> clearLegacyCaches() async {
    final clear = _legacyClearAt(_completedLegacyClears);
    await _delegate.clearLegacyCaches();
    if (!clear.isCompleted) {
      clear.complete();
    }
    _completedLegacyClears += 1;
  }

  @override
  Future<void> clearViewerCaches(String userId) async {
    final clear = _viewerClearFor(userId);
    await _delegate.clearViewerCaches(userId);
    if (!clear.isCompleted) {
      clear.complete();
    }
  }

  Future<void> waitUntilLegacyClear(int occurrence) =>
      _legacyClearAt(occurrence).future;

  Future<void> waitUntilViewerClear(String userId) =>
      _viewerClearFor(userId).future;

  Completer<void> _legacyClearAt(int occurrence) {
    final missingClearCount = occurrence + 1 - _legacyClears.length;
    if (missingClearCount > 0) {
      _legacyClears.addAll(
        List<Completer<void>>.generate(
          missingClearCount,
          (_) => Completer<void>(),
        ),
      );
    }
    return _legacyClears[occurrence];
  }

  Completer<void> _viewerClearFor(String userId) =>
      _viewerClears.putIfAbsent(userId, Completer<void>.new);
}

class _ControlledTripRepository implements TripRepository {
  final List<_WorkspaceRequest> _requests = [];
  final List<Completer<void>> _requestSignals = [];

  List<_WorkspaceRequest> get requests => List.unmodifiable(_requests);

  @override
  Future<Result<TripWorkspace, Exception>> getWorkspaceSections(
    String tripId,
    Set<WorkspaceSection> sections, {
    TripWorkspace? base,
    Future<List<Expense>> Function()? completeExpenses,
    bool Function()? current,
  }) {
    expect(sections, contains(WorkspaceSection.expenses));
    expect(completeExpenses, isNotNull);
    expect(current?.call(), isTrue);
    return getTripWorkspace(
      tripId,
      includePhotos: sections.contains(WorkspaceSection.photos),
    );
  }

  @override
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  }) {
    final request = _WorkspaceRequest(tripId, includePhotos);
    _requests.add(request);
    final index = _requests.length - 1;
    final requestSignal = _requestSignalAt(index);
    if (!requestSignal.isCompleted) {
      requestSignal.complete();
    }
    return request.completer.future;
  }

  Future<void> waitUntilRequest(int index) => _requestSignalAt(index).future;

  // The request signal resumes the test only after the production `await` is
  // registered, so this continuation trails the production result handling.
  Future<void> waitUntilCompletionProcessed(int index) =>
      _requests[index].completer.future.then<void>((_) {});

  Completer<void> _requestSignalAt(int index) {
    final missingSignalCount = index + 1 - _requestSignals.length;
    if (missingSignalCount > 0) {
      _requestSignals.addAll(
        List<Completer<void>>.generate(
          missingSignalCount,
          (_) => Completer<void>(),
        ),
      );
    }
    return _requestSignals[index];
  }

  void complete(int index, Result<TripWorkspace, Exception> result) {
    _requests[index].completer.complete(result);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingTripRepository implements TripRepository {
  @override
  Future<Result<TripWorkspace, Exception>> getTripWorkspace(
    String tripId, {
    bool includePhotos = true,
  }) async => Result.failure(Exception('offline'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DeletingTripRepository extends _FailingTripRepository {
  @override
  Future<Result<void, Exception>> deleteTrip(String tripId) async =>
      const Result.success(null);
}

class _WorkspaceRequest {
  _WorkspaceRequest(this.tripId, this.includePhotos);

  final String tripId;
  final bool includePhotos;
  final Completer<Result<TripWorkspace, Exception>> completer = Completer();
}
