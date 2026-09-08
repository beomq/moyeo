import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/repositories/pending_invite_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const token = 'abcdefghijklmnopqrstuv';

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('persists only a valid opaque token across store recreation', () async {
    final preferences = await SharedPreferences.getInstance();
    final first = SharedPreferencesPendingInviteStore(preferences);

    await first.remember(token);
    final restored = SharedPreferencesPendingInviteStore(preferences);

    expect(restored.token, token);
    expect(preferences.getKeys(), {
      SharedPreferencesPendingInviteStore.preferenceKey,
    });
  });

  test(
    'rejects a UUID, arbitrary text, and a full link at storage boundary',
    () async {
      final preferences = await SharedPreferences.getInstance();
      final store = SharedPreferencesPendingInviteStore(preferences);

      await store.remember('550e8400-e29b-41d4-a716-446655440000');
      await store.remember('not-an-invite');
      await store.remember(
        'https://moyeo-invite.pages.dev/invite/?token=abcdefghijklmnopqrstuv',
      );

      expect(store.token, isNull);
      expect(preferences.getKeys(), isEmpty);
    },
  );

  test('does not clear a newer token when an older invite completes', () async {
    const newerToken = 'ABCDEFGHIJKLMNOPQRSTUV';
    final preferences = await SharedPreferences.getInstance();
    final store = SharedPreferencesPendingInviteStore(preferences);
    await store.remember(token);
    await store.remember(newerToken);

    final result = await store.clearIfMatches(token);

    expect(_success(result), isFalse);
    expect(store.token, newerToken);
    expect(
      preferences.getString(SharedPreferencesPendingInviteStore.preferenceKey),
      newerToken,
    );
  });

  test('clears pending intent after it is no longer needed', () async {
    final preferences = await SharedPreferences.getInstance();
    final store = SharedPreferencesPendingInviteStore(preferences);
    await store.remember(token);

    await store.clear();

    expect(store.token, isNull);
    expect(
      preferences.containsKey(
        SharedPreferencesPendingInviteStore.preferenceKey,
      ),
      isFalse,
    );
  });

  test('ignores malformed persisted values on startup', () async {
    SharedPreferences.setMockInitialValues({
      SharedPreferencesPendingInviteStore.preferenceKey: 'malformed',
    });
    final preferences = await SharedPreferences.getInstance();

    final store = SharedPreferencesPendingInviteStore(preferences);

    expect(store.token, isNull);
  });
}

bool _success(Result<bool, Exception> result) {
  late bool value;
  result.when(
    success: (bool data) => value = data,
    failure: (error) => fail('$error'),
  );
  return value;
}
