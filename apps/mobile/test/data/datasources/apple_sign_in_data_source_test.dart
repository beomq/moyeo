import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/data/datasources/apple_sign_in_data_source.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  group('SecureNonceGenerator', () {
    test(
      '[RED:apple_native_auth_missing] creates exactly 32 base64url bytes without padding',
      () {
        // Given
        final bytes = _RecordingBytes(List<int>.generate(32, (index) => index));
        final generator = SecureNonceGenerator(byteSource: bytes);

        // When
        final rawNonce = generator.generate();

        // Then
        expect(rawNonce, 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8');
        expect(rawNonce, isNot(contains('=')));
        expect(bytes.calls, 32);
        expect(
          SecureNonceGenerator.sha256Hex('abc'),
          'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
        );
      },
    );
  });

  group('AppleSignInDataSource', () {
    test(
      'sends a SHA-256 nonce to Apple and the raw nonce to Supabase',
      () async {
        // Given
        final bytes = _RecordingBytes(List<int>.generate(32, (index) => index));
        final gateway = _RecordingGateway(
          const AppleCredentialRequestReceived(
            AppleIdentityCredential(
              identityToken: 'identity-token',
              givenName: 'Jisu',
              familyName: 'Kim',
            ),
          ),
        );
        final authenticator = _RecordingAuthenticator(userId: 'user-1');
        final dataSource = AppleSignInDataSource(
          nonceGenerator: SecureNonceGenerator(byteSource: bytes),
          credentialGateway: gateway,
          idTokenAuthenticator: authenticator,
        );

        // When
        final result = await dataSource.authenticate();

        // Then
        expect(
          result,
          isA<AppleNativeAuthenticated>()
              .having((value) => value.userId, 'user id', 'user-1')
              .having((value) => value.givenName, 'given name', 'Jisu')
              .having((value) => value.familyName, 'family name', 'Kim'),
        );
        final expectedRawNonce = 'AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8';
        expect(
          gateway.hashedNonce,
          sha256.convert(utf8.encode(expectedRawNonce)).toString(),
        );
        expect(authenticator.rawNonce, expectedRawNonce);
        expect(authenticator.identityToken, 'identity-token');
        expect(gateway.scopes, const [
          AppleIDAuthorizationScopes.fullName,
          AppleIDAuthorizationScopes.email,
        ]);
      },
    );

    test('cancellation skips both Supabase and profile-capable data', () async {
      // Given
      final gateway = _RecordingGateway(
        const AppleCredentialRequestCancelled(),
      );
      final authenticator = _RecordingAuthenticator(userId: 'user-1');
      final dataSource = AppleSignInDataSource(
        nonceGenerator: SecureNonceGenerator(
          byteSource: _RecordingBytes(List<int>.filled(32, 1)),
        ),
        credentialGateway: gateway,
        idTokenAuthenticator: authenticator,
      );

      // When
      final result = await dataSource.authenticate();

      // Then
      expect(result, isA<AppleNativeCancelled>());
      expect(authenticator.calls, 0);
    });

    test(
      'fails safely when Apple returns a missing or blank identity token',
      () async {
        // Given
        final gateway = _RecordingGateway(
          const AppleCredentialRequestReceived(
            AppleIdentityCredential(identityToken: '   '),
          ),
        );
        final authenticator = _RecordingAuthenticator(userId: 'user-1');
        final dataSource = _dataSource(gateway, authenticator);

        // When
        final result = await dataSource.authenticate();

        // Then
        expect(
          result,
          isA<AppleNativeAuthenticationFailed>().having(
            (value) => value.code,
            'sanitized code',
            AppleAuthenticationFailureCode.missingIdentityToken,
          ),
        );
        expect(authenticator.calls, 0);
      },
    );

    test('fails safely when Supabase returns no authenticated user', () async {
      // Given
      final gateway = _RecordingGateway(
        const AppleCredentialRequestReceived(
          AppleIdentityCredential(identityToken: 'identity-token'),
        ),
      );
      final authenticator = _RecordingAuthenticator();
      final dataSource = _dataSource(gateway, authenticator);

      // When
      final result = await dataSource.authenticate();

      // Then
      expect(
        result,
        isA<AppleNativeAuthenticationFailed>().having(
          (value) => value.code,
          'sanitized code',
          AppleAuthenticationFailureCode.missingAuthenticatedUser,
        ),
      );
    });

    test(
      'maps provider and backend failures to sanitized typed codes',
      () async {
        // Given
        final providerFailure = _dataSource(
          _RecordingGateway(const AppleCredentialRequestFailed()),
          _RecordingAuthenticator(userId: 'user-1'),
        );
        final backendFailure = _dataSource(
          _RecordingGateway(
            const AppleCredentialRequestReceived(
              AppleIdentityCredential(identityToken: 'identity-token'),
            ),
          ),
          _RecordingAuthenticator(error: StateError('provider-private-detail')),
        );

        // When
        final providerResult = await providerFailure.authenticate();
        final backendResult = await backendFailure.authenticate();

        // Then
        expect(
          providerResult,
          isA<AppleNativeAuthenticationFailed>().having(
            (value) => value.code,
            'provider code',
            AppleAuthenticationFailureCode.providerFailure,
          ),
        );
        expect(
          backendResult,
          isA<AppleNativeAuthenticationFailed>().having(
            (value) => value.code,
            'backend code',
            AppleAuthenticationFailureCode.backendFailure,
          ),
        );
        expect(
          backendResult.toString(),
          isNot(contains('provider-private-detail')),
        );
      },
    );

    test(
      'uses the concrete Supabase Apple boundary with the raw nonce',
      () async {
        // Given
        final transport = _AuthRecordingHttpClient();
        final client = SupabaseClient(
          'http://test.invalid',
          'test-key',
          httpClient: transport,
        );
        addTearDown(client.dispose);
        final authenticator = SupabaseAppleIdTokenAuthenticator(client);

        // When
        await expectLater(
          authenticator.signInWithAppleIdToken(
            identityToken: 'identity-token',
            rawNonce: 'raw-nonce',
          ),
          throwsA(isA<AuthException>()),
        );

        // Then
        final request = transport.requests.single;
        expect(request.method, 'POST');
        expect(request.url.path, '/auth/v1/token');
        expect(request.url.queryParameters['grant_type'], 'id_token');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['provider'], 'apple');
        expect(body['id_token'], 'identity-token');
        expect(body['nonce'], 'raw-nonce');
      },
    );
  });
}

AppleSignInDataSource _dataSource(
  AppleCredentialGateway gateway,
  AppleIdTokenAuthenticator authenticator,
) => AppleSignInDataSource(
  nonceGenerator: SecureNonceGenerator(
    byteSource: _RecordingBytes(List<int>.filled(32, 1)),
  ),
  credentialGateway: gateway,
  idTokenAuthenticator: authenticator,
);

class _RecordingBytes implements SecureRandomByteSource {
  _RecordingBytes(this._values);

  final List<int> _values;
  var calls = 0;

  @override
  int nextByte() => _values[calls++];
}

class _RecordingGateway implements AppleCredentialGateway {
  _RecordingGateway(this._result);

  final AppleCredentialRequestResult _result;
  String? hashedNonce;
  List<AppleIDAuthorizationScopes>? scopes;

  @override
  Future<AppleCredentialRequestResult> requestCredential({
    required List<AppleIDAuthorizationScopes> scopes,
    required String hashedNonce,
  }) async {
    this.scopes = List<AppleIDAuthorizationScopes>.of(scopes);
    this.hashedNonce = hashedNonce;
    return _result;
  }
}

class _RecordingAuthenticator implements AppleIdTokenAuthenticator {
  _RecordingAuthenticator({this.userId, this.error});

  final Object? error;
  final String? userId;
  var calls = 0;
  String? identityToken;
  String? rawNonce;

  @override
  Future<String?> signInWithAppleIdToken({
    required String identityToken,
    required String rawNonce,
  }) async {
    calls += 1;
    this.identityToken = identityToken;
    this.rawNonce = rawNonce;
    if (error case final Object failure) {
      throw failure;
    }
    return userId;
  }
}

class _AuthRecordedRequest {
  const _AuthRecordedRequest(this.method, this.url, this.body);

  final String body;
  final String method;
  final Uri url;
}

class _AuthRecordingHttpClient extends http.BaseClient {
  final requests = <_AuthRecordedRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await utf8.decoder.bind(request.finalize()).join();
    requests.add(_AuthRecordedRequest(request.method, request.url, body));
    return http.StreamedResponse(
      Stream<List<int>>.value(
        utf8.encode(
          jsonEncode({'code': 'invalid_credentials', 'message': 'x'}),
        ),
      ),
      400,
      headers: const {'content-type': 'application/json'},
      request: request,
    );
  }
}
