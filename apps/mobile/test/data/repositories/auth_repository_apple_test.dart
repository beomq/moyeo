import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/datasources/apple_profile_name_writer.dart';
import 'package:moyeo/data/datasources/apple_sign_in_data_source.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('AuthRepository Google/Kakao baseline contract', () {
    test('keeps the existing Google and Kakao result contracts', () {
      // Given
      final contracts =
          <Future<Result<bool, Exception>> Function(AuthRepository)>[
            (repository) => repository.signInWithGoogle(),
            (repository) => repository.signInWithKakao(),
          ];

      // When
      final contractCount = contracts.length;

      // Then
      expect(contractCount, 2);
    });
  });

  group('AuthRepository Apple authentication', () {
    test(
      '[RED:apple_native_auth_missing] retains authentication when profile persistence warns',
      () async {
        // Given
        final profileStore = _FakeProfileStore(
          readActions: [
            () => Future<AppleProfileNameRecord?>.error(
              StateError('RLS private detail'),
            ),
          ],
        );
        final fixture = _fixture(
          credentialResult: const AppleCredentialRequestReceived(
            AppleIdentityCredential(
              identityToken: 'identity-token',
              givenName: 'Jisu',
              familyName: 'Kim',
            ),
          ),
          profileWriter: AppleProfileNameWriter(store: profileStore),
          userId: 'user-1',
        );
        addTearDown(fixture.dispose);

        // When
        final result = await fixture.repository.signInWithApple();

        // Then
        switch (result) {
          case AppleAuthenticated(:final userId, :final profileNameOutcome):
            expect(userId, 'user-1');
            expect(
              profileNameOutcome,
              AppleProfileNameWriteOutcome.warningReadFailed,
            );
          case AppleAuthenticationCancelled():
            fail('expected authenticated result');
          case AppleAuthenticationFailed():
            fail('expected authenticated result');
        }
        expect(profileStore.readCalls, 1);
      },
    );

    test(
      'cancellation is typed and never reaches backend or profile storage',
      () async {
        // Given
        final profileStore = _FakeProfileStore(readActions: []);
        final fixture = _fixture(
          credentialResult: const AppleCredentialRequestCancelled(),
          profileWriter: AppleProfileNameWriter(store: profileStore),
        );
        addTearDown(fixture.dispose);

        // When
        final result = await fixture.repository.signInWithApple();

        // Then
        expect(result, isA<AppleAuthenticationCancelled>());
        expect(fixture.authenticator.calls, 0);
        expect(profileStore.readCalls, 0);
        expect(profileStore.compareAndSetCalls, 0);
      },
    );

    test(
      'provider failure remains typed, sanitized, and non-writing',
      () async {
        // Given
        final profileStore = _FakeProfileStore(readActions: []);
        final fixture = _fixture(
          credentialResult: const AppleCredentialRequestFailed(),
          profileWriter: AppleProfileNameWriter(store: profileStore),
        );
        addTearDown(fixture.dispose);

        // When
        final result = await fixture.repository.signInWithApple();

        // Then
        switch (result) {
          case AppleAuthenticationFailed(:final code):
            expect(code, AppleAuthenticationFailureCode.providerFailure);
            expect(result.toString(), isNot(contains('identity-token')));
          case AppleAuthenticated():
            fail('expected failed result');
          case AppleAuthenticationCancelled():
            fail('expected failed result');
        }
        expect(profileStore.readCalls, 0);
      },
    );

    test(
      'missing token fails before backend and profile persistence',
      () async {
        // Given
        final profileStore = _FakeProfileStore(readActions: []);
        final fixture = _fixture(
          credentialResult: const AppleCredentialRequestReceived(
            AppleIdentityCredential(identityToken: null),
          ),
          profileWriter: AppleProfileNameWriter(store: profileStore),
        );
        addTearDown(fixture.dispose);

        // When
        final result = await fixture.repository.signInWithApple();

        // Then
        expect(
          result,
          isA<AppleAuthenticationFailed>().having(
            (value) => value.code,
            'code',
            AppleAuthenticationFailureCode.missingIdentityToken,
          ),
        );
        expect(fixture.authenticator.calls, 0);
        expect(profileStore.readCalls, 0);
      },
    );

    for (final outcome in AppleProfileNameWriteOutcome.values) {
      test(
        'retains authenticated user for profile outcome ${outcome.name}',
        () async {
          // Given
          final fixture = _fixture(
            credentialResult: const AppleCredentialRequestReceived(
              AppleIdentityCredential(
                identityToken: 'identity-token',
                givenName: 'Jisu',
                familyName: 'Kim',
              ),
            ),
            profileWriter: _OutcomeWriter(outcome),
            userId: 'user-1',
          );
          addTearDown(fixture.dispose);

          // When
          final result = await fixture.repository.signInWithApple();

          // Then
          switch (result) {
            case AppleAuthenticated(:final userId, :final profileNameOutcome):
              expect(userId, 'user-1');
              expect(profileNameOutcome, outcome);
            case AppleAuthenticationCancelled():
              fail('expected authenticated result');
            case AppleAuthenticationFailed():
              fail('expected authenticated result');
          }
        },
      );
    }
  });
}

_Fixture _fixture({
  required AppleCredentialRequestResult credentialResult,
  required AppleProfileNameWriter profileWriter,
  String? userId,
}) {
  final client = SupabaseClient('http://test.invalid', 'test-key');
  final authenticator = _FakeAuthenticator(userId: userId);
  final repository = AuthRepository(
    client: client,
    appleSignInDataSource: AppleSignInDataSource(
      nonceGenerator: SecureNonceGenerator(
        byteSource: _FixedBytes(List<int>.filled(32, 1)),
      ),
      credentialGateway: _FakeGateway(credentialResult),
      idTokenAuthenticator: authenticator,
    ),
    appleProfileNameWriter: profileWriter,
  );
  return _Fixture(client, authenticator, repository);
}

class _Fixture {
  const _Fixture(this.client, this.authenticator, this.repository);

  final _FakeAuthenticator authenticator;
  final SupabaseClient client;
  final AuthRepository repository;

  void dispose() => client.dispose();
}

typedef _ReadAction = Future<AppleProfileNameRecord?> Function();

class _FakeProfileStore implements AppleProfileNameStore {
  _FakeProfileStore({required List<_ReadAction> readActions})
    : _readActions = List<_ReadAction>.of(readActions);

  final List<_ReadAction> _readActions;
  var compareAndSetCalls = 0;
  var readCalls = 0;

  @override
  Future<bool> compareAndSetName(AppleProfileNameCompareAndSet command) async {
    compareAndSetCalls += 1;
    return true;
  }

  @override
  Future<AppleProfileNameRecord?> readProfileName(String userId) {
    readCalls += 1;
    return _readActions.removeAt(0)();
  }
}

class _FakeGateway implements AppleCredentialGateway {
  const _FakeGateway(this._result);

  final AppleCredentialRequestResult _result;

  @override
  Future<AppleCredentialRequestResult> requestCredential({
    required List<AppleIDAuthorizationScopes> scopes,
    required String hashedNonce,
  }) async => _result;
}

class _FakeAuthenticator implements AppleIdTokenAuthenticator {
  _FakeAuthenticator({this.userId});

  final String? userId;
  var calls = 0;

  @override
  Future<String?> signInWithAppleIdToken({
    required String identityToken,
    required String rawNonce,
  }) async {
    calls += 1;
    return userId;
  }
}

class _FixedBytes implements SecureRandomByteSource {
  _FixedBytes(this._bytes);

  final List<int> _bytes;
  var _index = 0;

  @override
  int nextByte() => _bytes[_index++ % _bytes.length];
}

class _OutcomeWriter extends AppleProfileNameWriter {
  _OutcomeWriter(this._outcome) : super(store: _UnusedProfileStore());

  final AppleProfileNameWriteOutcome _outcome;

  @override
  Future<AppleProfileNameWriteOutcome> writeNameIfMissing({
    required String userId,
    String? givenName,
    String? familyName,
  }) async => _outcome;
}

class _UnusedProfileStore implements AppleProfileNameStore {
  @override
  Future<bool> compareAndSetName(AppleProfileNameCompareAndSet command) {
    throw UnimplementedError();
  }

  @override
  Future<AppleProfileNameRecord?> readProfileName(String userId) {
    throw UnimplementedError();
  }
}
