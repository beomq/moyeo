import 'dart:async';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/app/app_bootstrap.dart';
import 'package:moyeo/core/util/trip_pictures.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Cache implements BaseCacheManager {
  int emptied = 0;

  @override
  Future<void> emptyCache() async => emptied++;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final signedIn in [true, false]) {
    test('an auth error with a session left ($signedIn) or gone', () async {
      final changes = StreamController<AuthState>();
      addTearDown(changes.close);
      final cache = _Cache();
      final session = Session(
        accessToken: 'x',
        tokenType: 'bearer',
        user: const User(
          id: 'a',
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: '2026-01-01T00:00:00Z',
        ),
      );
      watchPictureSession(
        changes.stream,
        () => signedIn ? session : null,
        TripPictures(
          links: PictureLinks((paths, life) async => {}),
          cache: cache,
          keys: () async => [],
        ),
      );

      changes.addError(AuthException('sign out failed'));
      await pumpEventQueue();

      // A lost connection keeps the pictures; a dropped session does not.
      expect(cache.emptied, signedIn ? 0 : 1);
    });
  }
}
