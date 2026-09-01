import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract interface class SecureRandomByteSource {
  int nextByte();
}

class RandomSecureByteSource implements SecureRandomByteSource {
  RandomSecureByteSource() : _random = Random.secure();

  final Random _random;

  @override
  int nextByte() => _random.nextInt(256);
}

class SecureNonceGenerator {
  SecureNonceGenerator({SecureRandomByteSource? byteSource})
    : _byteSource = byteSource ?? RandomSecureByteSource();

  static const byteLength = 32;

  final SecureRandomByteSource _byteSource;

  String generate() => base64Url
      .encode(List<int>.generate(byteLength, (_) => _byteSource.nextByte()))
      .replaceAll('=', '');

  static String sha256Hex(String rawNonce) =>
      sha256.convert(utf8.encode(rawNonce)).toString();
}

class AppleIdentityCredential {
  const AppleIdentityCredential({
    required this.identityToken,
    this.givenName,
    this.familyName,
  });

  final String? familyName;
  final String? givenName;
  final String? identityToken;
}

sealed class AppleCredentialRequestResult {
  const AppleCredentialRequestResult();
}

class AppleCredentialRequestReceived extends AppleCredentialRequestResult {
  const AppleCredentialRequestReceived(this.credential);

  final AppleIdentityCredential credential;
}

class AppleCredentialRequestCancelled extends AppleCredentialRequestResult {
  const AppleCredentialRequestCancelled();
}

class AppleCredentialRequestFailed extends AppleCredentialRequestResult {
  const AppleCredentialRequestFailed();
}

abstract interface class AppleCredentialGateway {
  Future<AppleCredentialRequestResult> requestCredential({
    required List<AppleIDAuthorizationScopes> scopes,
    required String hashedNonce,
  });
}

class SignInWithAppleCredentialGateway implements AppleCredentialGateway {
  @override
  Future<AppleCredentialRequestResult> requestCredential({
    required List<AppleIDAuthorizationScopes> scopes,
    required String hashedNonce,
  }) async {
    try {
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: scopes,
        nonce: hashedNonce,
      );
      return AppleCredentialRequestReceived(
        AppleIdentityCredential(
          identityToken: credential.identityToken,
          givenName: credential.givenName,
          familyName: credential.familyName,
        ),
      );
    } on SignInWithAppleAuthorizationException catch (error) {
      return switch (error.code) {
        AuthorizationErrorCode.canceled =>
          const AppleCredentialRequestCancelled(),
        _ => const AppleCredentialRequestFailed(),
      };
    } catch (_) {
      return const AppleCredentialRequestFailed();
    }
  }
}

abstract interface class AppleIdTokenAuthenticator {
  Future<String?> signInWithAppleIdToken({
    required String identityToken,
    required String rawNonce,
  });
}

class SupabaseAppleIdTokenAuthenticator implements AppleIdTokenAuthenticator {
  SupabaseAppleIdTokenAuthenticator(this._client);

  final SupabaseClient _client;

  @override
  Future<String?> signInWithAppleIdToken({
    required String identityToken,
    required String rawNonce,
  }) async {
    final response = await _client.auth.signInWithIdToken(
      provider: OAuthProvider.apple,
      idToken: identityToken,
      nonce: rawNonce,
    );
    return response.user?.id;
  }
}

enum AppleAuthenticationFailureCode {
  providerFailure,
  missingIdentityToken,
  backendFailure,
  missingAuthenticatedUser,
}

sealed class AppleNativeAuthenticationResult {
  const AppleNativeAuthenticationResult();
}

class AppleNativeAuthenticated extends AppleNativeAuthenticationResult {
  const AppleNativeAuthenticated({
    required this.userId,
    this.givenName,
    this.familyName,
  });

  final String? familyName;
  final String? givenName;
  final String userId;
}

class AppleNativeCancelled extends AppleNativeAuthenticationResult {
  const AppleNativeCancelled();
}

class AppleNativeAuthenticationFailed extends AppleNativeAuthenticationResult {
  const AppleNativeAuthenticationFailed(this.code);

  final AppleAuthenticationFailureCode code;
}

class AppleSignInDataSource {
  AppleSignInDataSource({
    required AppleCredentialGateway credentialGateway,
    required AppleIdTokenAuthenticator idTokenAuthenticator,
    SecureNonceGenerator? nonceGenerator,
  }) : _credentialGateway = credentialGateway,
       _idTokenAuthenticator = idTokenAuthenticator,
       _nonceGenerator = nonceGenerator ?? SecureNonceGenerator();

  final AppleCredentialGateway _credentialGateway;
  final AppleIdTokenAuthenticator _idTokenAuthenticator;
  final SecureNonceGenerator _nonceGenerator;

  Future<AppleNativeAuthenticationResult> authenticate() async {
    late final String rawNonce;
    try {
      rawNonce = _nonceGenerator.generate();
    } catch (_) {
      return const AppleNativeAuthenticationFailed(
        AppleAuthenticationFailureCode.providerFailure,
      );
    }

    final credentialResult = await _requestCredential(rawNonce);
    return switch (credentialResult) {
      AppleCredentialRequestCancelled() => const AppleNativeCancelled(),
      AppleCredentialRequestFailed() => const AppleNativeAuthenticationFailed(
        AppleAuthenticationFailureCode.providerFailure,
      ),
      AppleCredentialRequestReceived(:final credential) =>
        _authenticateCredential(credential, rawNonce),
    };
  }

  Future<AppleCredentialRequestResult> _requestCredential(
    String rawNonce,
  ) async {
    try {
      return await _credentialGateway.requestCredential(
        scopes: const [
          AppleIDAuthorizationScopes.fullName,
          AppleIDAuthorizationScopes.email,
        ],
        hashedNonce: SecureNonceGenerator.sha256Hex(rawNonce),
      );
    } catch (_) {
      return const AppleCredentialRequestFailed();
    }
  }

  Future<AppleNativeAuthenticationResult> _authenticateCredential(
    AppleIdentityCredential credential,
    String rawNonce,
  ) async {
    final identityToken = credential.identityToken;
    if (identityToken == null || identityToken.trim().isEmpty) {
      return const AppleNativeAuthenticationFailed(
        AppleAuthenticationFailureCode.missingIdentityToken,
      );
    }

    try {
      final userId = await _idTokenAuthenticator.signInWithAppleIdToken(
        identityToken: identityToken,
        rawNonce: rawNonce,
      );
      if (userId == null || userId.trim().isEmpty) {
        return const AppleNativeAuthenticationFailed(
          AppleAuthenticationFailureCode.missingAuthenticatedUser,
        );
      }
      return AppleNativeAuthenticated(
        userId: userId,
        givenName: credential.givenName,
        familyName: credential.familyName,
      );
    } catch (_) {
      return const AppleNativeAuthenticationFailed(
        AppleAuthenticationFailureCode.backendFailure,
      );
    }
  }
}
