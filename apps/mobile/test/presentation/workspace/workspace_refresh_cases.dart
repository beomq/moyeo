part of 'trip_workspace_identity_test.dart';

void _workspaceRefreshCases() {
  const key = ViewerWorkspaceKey(userId: 'viewer-a', tripId: 'trip-1');
  const first = WorkspaceViewerIdentity(userId: 'viewer-a', generation: 1);

  _boundedTest(
    'an older full save finishing last cannot replace newer photos',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'workspace-write-',
      );
      LocalCacheHelper.debugSetCacheDirectoryProvider(() async => directory);
      addTearDown(() async {
        LocalCacheHelper.debugSetCacheDirectoryProvider(null);
        await directory.delete(recursive: true);
      });
      final repo = _ControlledTripRepository();
      final c = _container(
        viewerProvider: StateProvider((_) => first),
        cache: const LocalWorkspaceCacheStore(),
        repository: repo,
      );
      addTearDown(c.dispose);
      final provider = currentUserTripWorkspaceProvider(key.tripId);
      c.listen(provider, (_, _) {});
      await repo.waitUntilRequest(0);
      final vm = c.read(provider.notifier);
      final oldLoad = vm.loadWorkspace(key.tripId);
      await repo.waitUntilRequest(1);
      final started = Completer<void>();
      final release = Completer<Directory>();
      LocalCacheHelper.debugSetCacheDirectoryProvider(() {
        if (started.isCompleted) return Future.value(directory);
        started.complete();
        return release.future;
      });
      final old = _workspace(key.tripId, privateOwner: key.userId);
      repo.complete(1, Result.success(old));
      await started.future;
      final fresh = old.copyWith(photos: [_photo('new')]);
      final newLoad = c.read(provider.notifier).loadWorkspace(key.tripId);
      await repo.waitUntilRequest(2);
      expect(
        await vm.loadWorkspace('wrong-trip'),
        isA<Failure<TripWorkspace, Exception>>(),
      );
      repo.complete(2, Result.success(fresh));
      expect(await newLoad, Result<TripWorkspace, Exception>.success(fresh));
      release.complete(directory);
      expect(await oldLoad, isA<Failure<TripWorkspace, Exception>>());
      repo.complete(0, Result.success(old));
      await c.pump();
      expect(c.read(provider).whenOrNull(success: (w) => w), fresh);
      expect(await LocalCacheHelper.readWorkspaceCache(key), fresh);
    },
  );

  _boundedTest(
    'newer partial refresh owns the result, not the photo file',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'workspace-refresh-',
      );
      LocalCacheHelper.debugSetCacheDirectoryProvider(() async => directory);
      addTearDown(() async {
        LocalCacheHelper.debugSetCacheDirectoryProvider(null);
        await directory.delete(recursive: true);
      });
      final cached = _workspace(
        key.tripId,
        privateOwner: key.userId,
        photos: [_photo('cached')],
      );
      await LocalCacheHelper.saveWorkspaceCache(key, cached);
      final repo = _ControlledTripRepository();
      final c = _container(
        viewerProvider: StateProvider((_) => first),
        cache: const LocalWorkspaceCacheStore(),
        repository: repo,
      );
      addTearDown(c.dispose);
      final provider = currentUserTripWorkspaceProvider(key.tripId);
      c.listen(provider, (_, _) {});
      await repo.waitUntilRequest(0);
      final vm = c.read(provider.notifier);
      final refresh = vm.loadWorkspace(key.tripId, includePhotos: false);
      await repo.waitUntilRequest(1);
      final updated = cached.copyWith(
        trip: cached.trip.copyWith(title: 'updated'),
      );
      repo.complete(1, Result.success(updated.copyWith(photos: [])));
      expect(await refresh, Result<TripWorkspace, Exception>.success(updated));
      final settled = repo.waitUntilCompletionProcessed(0);
      repo.complete(
        0,
        Result.success(cached.copyWith(photos: [_photo('obsolete')])),
      );
      await settled;
      expect(c.read(provider).whenOrNull(success: (w) => w), updated);
      expect(await LocalCacheHelper.readWorkspaceCache(key), cached);
    },
  );

  _boundedTest(
    'late old A save acknowledgement cannot delete new A disk cache',
    () async {
      final directory = await Directory.systemTemp.createTemp('workspace-ack-');
      LocalCacheHelper.debugSetCacheDirectoryProvider(() async => directory);
      addTearDown(() async {
        LocalCacheHelper.debugSetCacheDirectoryProvider(null);
        await directory.delete(recursive: true);
      });
      final viewer = StateProvider<WorkspaceViewerIdentity?>((_) => first);
      final cache = _HeldAcknowledgement();
      final repo = _ControlledTripRepository();
      final c = _container(
        viewerProvider: viewer,
        cache: cache,
        repository: repo,
      );
      addTearDown(c.dispose);
      final provider = currentUserTripWorkspaceProvider(key.tripId);
      c.listen(provider, (_, _) {});
      await repo.waitUntilRequest(0);
      final oldLoad = c.read(provider.notifier).loadWorkspace(key.tripId);
      await repo.waitUntilRequest(1);
      final old = _workspace(
        key.tripId,
        privateOwner: key.userId,
        photos: [_photo('old')],
      );
      repo.complete(1, Result.success(old));
      await cache.firstWritten.future;
      c.read(viewer.notifier).state = const WorkspaceViewerIdentity(
        userId: 'viewer-b',
        generation: 2,
      );
      await repo.waitUntilRequest(2);
      c.read(viewer.notifier).state = const WorkspaceViewerIdentity(
        userId: 'viewer-a',
        generation: 3,
      );
      await repo.waitUntilRequest(3);
      final fresh = old.copyWith(photos: [_photo('current')]);
      c.read(provider.notifier).replaceWorkspace(fresh);
      await cache.nextWritten.future;
      cache.ack.complete();
      expect(await oldLoad, isA<Failure<TripWorkspace, Exception>>());
      repo.complete(0, Result.success(old));
      repo.complete(
        2,
        Result.success(_workspace(key.tripId, privateOwner: 'viewer-b')),
      );
      repo.complete(3, Result.failure(Exception('obsolete failure')));
      await c.pump();
      expect(c.read(provider).whenOrNull(success: (w) => w), fresh);
      expect(await cache.readWorkspaceCache(key), fresh);
      expect(await directory.list().length, 1);
    },
  );
}

class _HeldAcknowledgement extends LocalWorkspaceCacheStore {
  final firstWritten = Completer<void>();
  final nextWritten = Completer<void>();
  final ack = Completer<void>();

  @override
  Future<void> saveWorkspaceCache(
    ViewerWorkspaceKey key,
    TripWorkspace workspace, {
    required bool Function() isCurrent,
  }) async {
    await super.saveWorkspaceCache(key, workspace, isCurrent: isCurrent);
    if (!firstWritten.isCompleted) {
      firstWritten.complete();
      await ack.future;
    } else {
      nextWritten.complete();
    }
  }
}
