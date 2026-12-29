import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart' as kakao;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/datasources/apple_sign_in_data_source.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/presentation/auth/screens/login_screen.dart';
import 'package:moyeo/presentation/auth/viewmodels/apple_login_viewmodel.dart';
import 'package:moyeo/presentation/auth/viewmodels/post_login_registrar.dart';
import 'package:moyeo/presentation/common_widgets/custom_button.dart';
import 'package:moyeo/presentation/common_widgets/app_logo.dart';

void main() {
  group('retained Google/Kakao login characterization', () {
    for (final installed in [true, false]) {
      testWidgets('동의 취소 뒤 오류 없이 다시 시도한다 (카카오톡 설치: $installed)', (
        tester,
      ) async {
        var talks = 0;
        var accounts = 0;
        final cancellation = kakao.KakaoAuthException.fromJson({
          'error': 'access_denied',
          'error_description': 'User denied access',
        });
        final sdk = KakaoSdkLogin(
          isTalkInstalled: () async => installed,
          loginWithTalk: () async {
            talks++;
            throw cancellation;
          },
          loginWithAccount: () async {
            accounts++;
            throw cancellation;
          },
        );
        final client =
            (await tester.runAsync(
              () async => SupabaseClient(
                'https://fixture.invalid',
                'fixture',
                authOptions: const AuthClientOptions(autoRefreshToken: false),
              ),
            ))!;
        addTearDown(client.dispose);
        final registrar = _RecordingPostLoginRegistrar();
        await _pumpLogin(
          tester,
          AuthRepository(client: client, kakaoLogin: sdk.call),
          registrar: registrar,
        );

        final button = _buttonOfType(ButtonType.kakao);
        for (var attempt = 1; attempt <= 2; attempt++) {
          await tester.tap(button);
          await tester.pumpAndSettle();
          expect(talks, installed ? attempt : 0);
          expect(accounts, installed ? 0 : attempt);
          expect(find.byType(SnackBar), findsNothing);
          expect(tester.widget<CustomButton>(button).enabled, isTrue);
          expect(registrar.calls, 0);
        }
      });
    }

    testWidgets('Kakao cancellation clears loading without registering push', (
      tester,
    ) async {
      final repository = _CharacterizationAuthRepository(
        kakaoResult: const Result.success(false),
      );
      final registrar = _RecordingPostLoginRegistrar();
      await _pumpLogin(tester, repository, registrar: registrar);

      await tester.tap(_buttonOfType(ButtonType.kakao));
      await tester.pump();

      expect(repository.kakaoCalls, 1);
      expect(registrar.calls, 0);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        tester.widget<CustomButton>(_buttonOfType(ButtonType.kakao)).enabled,
        isTrue,
      );
    });

    testWidgets('Kakao action calls Kakao auth once and surfaces its failure', (
      tester,
    ) async {
      final repository = _CharacterizationAuthRepository();
      final registrar = _RecordingPostLoginRegistrar();
      await _pumpLogin(tester, repository, registrar: registrar);

      await tester.tap(_buttonOfType(ButtonType.kakao));
      await tester.pumpAndSettle();

      expect(repository.kakaoCalls, 1);
      expect(repository.googleCalls, 0);
      expect(registrar.calls, 0);
      expect(find.text('로그인하지 못했어요. 잠시 뒤 다시 눌러 주세요.'), findsOneWidget);
      expect(find.textContaining('characterized Kakao'), findsNothing);
    });

    testWidgets('Kakao never registers push without a Supabase session', (
      tester,
    ) async {
      final repository = _CharacterizationAuthRepository(
        kakaoResult: const Result.success(true),
      );
      final registrar = _RecordingPostLoginRegistrar();
      await _pumpLogin(tester, repository, registrar: registrar);

      await tester.tap(_buttonOfType(ButtonType.kakao));
      await tester.pump();

      expect(repository.currentSession, isNull);
      expect(registrar.calls, 0);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('로그인하지 못했어요. 잠시 뒤 다시 눌러 주세요.'), findsOneWidget);
      expect(find.textContaining('세션'), findsNothing);
    });

    testWidgets('Google cancellation clears loading without registering push', (
      tester,
    ) async {
      final repository = _CharacterizationAuthRepository(
        googleResult: const Result.success(false),
      );
      final registrar = _RecordingPostLoginRegistrar();
      await _pumpLogin(tester, repository, registrar: registrar);

      await tester.tap(_buttonOfType(ButtonType.google));
      await tester.pump();

      expect(repository.googleCalls, 1);
      expect(repository.currentSession, isNull);
      expect(registrar.calls, 0);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets(
      'Google action calls Google auth once and surfaces its failure',
      (tester) async {
        final repository = _CharacterizationAuthRepository();
        await _pumpLogin(tester, repository);

        await tester.tap(_buttonOfType(ButtonType.google));
        await tester.pumpAndSettle();

        expect(repository.googleCalls, 1);
        expect(repository.kakaoCalls, 0);
        expect(find.text('로그인하지 못했어요. 잠시 뒤 다시 눌러 주세요.'), findsOneWidget);
        expect(find.textContaining('characterized Google'), findsNothing);
      },
    );
  });

  testWidgets(
    '[RED:apple_button_or_single_router_missing] renders the official iOS Apple action',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await _pumpLogin(
        tester,
        _CharacterizationAuthRepository(),
        appleAvailable: true,
      );

      expect(find.text('Apple로 계속하기'), findsOneWidget);
      expect(find.byKey(const Key('apple')), findsOneWidget);
      expect(_buttonOfType(ButtonType.apple), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('apple'))).height,
        greaterThanOrEqualTo(44),
      );
      expect(
        tester.getSemantics(find.byKey(const Key('apple'))),
        matchesSemantics(
          label: 'Apple로 계속하기',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      semantics.dispose();
    },
  );

  testWidgets('owns the exact Apple, Kakao, and Google login copy', (
    tester,
  ) async {
    await _pumpLogin(
      tester,
      _CharacterizationAuthRepository(),
      appleAvailable: true,
    );

    expect(find.text('Apple로 계속하기'), findsOneWidget);
    expect(find.text('카카오로 계속하기'), findsOneWidget);
    expect(find.text('Google로 계속하기'), findsOneWidget);
    expect(find.text('카카오톡으로 시작하기'), findsNothing);
    expect(find.text('Google 계정으로 시작하기'), findsNothing);
  });

  testWidgets('uses branded provider marks instead of generic Material icons', (
    tester,
  ) async {
    await _pumpLogin(
      tester,
      _CharacterizationAuthRepository(),
      appleAvailable: true,
    );

    expect(find.byIcon(Icons.flight_takeoff_rounded), findsNothing);
    expect(find.byIcon(Icons.chat_bubble), findsNothing);
    expect(find.byIcon(Icons.g_mobiledata), findsNothing);
    expect(find.byType(AppLogo), findsOneWidget);
  });

  testWidgets('uses one typography scale across every social login action', (
    tester,
  ) async {
    await _pumpLogin(
      tester,
      _CharacterizationAuthRepository(),
      appleAvailable: true,
    );

    for (final label in const ['카카오로 계속하기', 'Google로 계속하기', 'Apple로 계속하기']) {
      final text = tester.widget<Text>(find.text(label));
      expect(text.style?.fontSize, 16, reason: '$label font size');
      expect(text.style?.fontWeight, FontWeight.w600, reason: '$label weight');
    }
  });

  testWidgets('renders the official Moyeo wordmark asset', (tester) async {
    await _pumpLogin(tester, _CharacterizationAuthRepository());

    expect(find.byKey(const Key('moyeo-official-wordmark')), findsOneWidget);
    expect(find.byKey(const Key('moyeo-brand-mark')), findsNothing);
  });

  for (final theme in [lightTheme, darkTheme]) {
    testWidgets(
      'login surface follows ${theme.brightness.name} theme without losing provider copy',
      (tester) async {
        await _pumpLogin(
          tester,
          _CharacterizationAuthRepository(),
          appleAvailable: true,
          theme: theme,
        );

        expect(find.text('Apple로 계속하기'), findsOneWidget);
        expect(find.text('카카오로 계속하기'), findsOneWidget);
        expect(find.text('Google로 계속하기'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('hides the Apple control outside the overrideable iOS surface', (
    tester,
  ) async {
    await _pumpLogin(
      tester,
      _CharacterizationAuthRepository(),
      appleAvailable: false,
    );

    expect(find.byKey(const Key('apple')), findsNothing);
    expect(_buttonOfType(ButtonType.apple), findsNothing);
    expect(find.text('카카오로 계속하기'), findsOneWidget);
    expect(find.text('Google로 계속하기'), findsOneWidget);
  });

  testWidgets(
    'keeps one request in flight, disables every action, and cancels quietly',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final appleResult = Completer<AppleAuthenticationResult>();
      final repository = _CharacterizationAuthRepository(
        appleHandler: () => appleResult.future,
      );
      await _pumpLogin(tester, repository, appleAvailable: true);

      await tester.tap(find.byKey(const Key('apple')));
      await tester.tap(find.byKey(const Key('apple')));
      await tester.pump();

      expect(repository.appleCalls, 1);
      expect(find.text('Apple 로그인 중'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester.widget<CustomButton>(_buttonOfType(ButtonType.apple)).enabled,
        isFalse,
      );
      expect(
        tester.widget<CustomButton>(_buttonOfType(ButtonType.kakao)).enabled,
        isFalse,
      );
      expect(
        tester.widget<CustomButton>(_buttonOfType(ButtonType.google)).enabled,
        isFalse,
      );
      expect(
        tester.getSemantics(find.byKey(const Key('apple'))),
        matchesSemantics(
          label: 'Apple 로그인 중',
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
        ),
      );

      appleResult.complete(const AppleAuthenticationCancelled());
      await tester.pumpAndSettle();

      expect(find.text('Apple로 계속하기'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(repository.appleCalls, 1);
      semantics.dispose();
    },
  );

  for (final code in AppleAuthenticationFailureCode.values) {
    testWidgets('maps ${code.name} to the same sanitized Apple failure', (
      tester,
    ) async {
      final repository = _CharacterizationAuthRepository(
        appleHandler: () async => AppleAuthenticationFailed(code),
      );
      await _pumpLogin(tester, repository, appleAvailable: true);

      await tester.tap(find.byKey(const Key('apple')));
      await tester.pump();

      expect(find.text(appleLoginFailureMessage), findsOneWidget);
      expect(find.textContaining(code.name), findsNothing);
      expect(find.text('Apple로 계속하기'), findsOneWidget);
    });
  }

  testWidgets('redacts unexpected Apple exceptions from user feedback', (
    tester,
  ) async {
    final repository = _CharacterizationAuthRepository(
      appleHandler:
          () =>
              throw StateError(
                'identityToken=private-token rawNonce=private-nonce',
              ),
    );
    await _pumpLogin(tester, repository, appleAvailable: true);

    await tester.tap(find.byKey(const Key('apple')));
    await tester.pump();

    expect(find.text(appleLoginFailureMessage), findsOneWidget);
    expect(find.textContaining('private-token'), findsNothing);
    expect(find.textContaining('private-nonce'), findsNothing);
  });
}

Finder _buttonOfType(ButtonType type) => find.byWidgetPredicate(
  (widget) => widget is CustomButton && widget.type == type,
);

Future<void> _pumpLogin(
  WidgetTester tester,
  AuthRepository repository, {
  bool appleAvailable = false,
  PostLoginRegistrar? registrar,
  ThemeData? theme,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(repository),
        postLoginRegistrarProvider.overrideWithValue(
          registrar ?? _RecordingPostLoginRegistrar(),
        ),
        appleLoginAvailabilityProvider.overrideWithValue(
          _FixedAppleLoginAvailability(appleAvailable),
        ),
      ],
      child: MaterialApp(theme: theme ?? lightTheme, home: const LoginScreen()),
    ),
  );
}

class _CharacterizationAuthRepository extends AuthRepository {
  _CharacterizationAuthRepository({
    this.appleHandler,
    this.googleResult,
    this.kakaoResult,
  }) : super(
         client: SupabaseClient(
           'https://characterization.invalid',
           'characterization-anon-key',
           authOptions: const AuthClientOptions(autoRefreshToken: false),
         ),
       );

  final Future<AppleAuthenticationResult> Function()? appleHandler;
  final Result<bool, Exception>? googleResult;
  final Result<bool, Exception>? kakaoResult;

  int appleCalls = 0;
  int googleCalls = 0;
  int kakaoCalls = 0;

  @override
  Future<AppleAuthenticationResult> signInWithApple() async {
    appleCalls += 1;
    return appleHandler?.call() ?? const AppleAuthenticationCancelled();
  }

  @override
  Future<Result<bool, Exception>> signInWithGoogle() async {
    googleCalls += 1;
    return googleResult ??
        Result.failure(Exception('characterized Google failure'));
  }

  @override
  Future<Result<bool, Exception>> signInWithKakao() async {
    kakaoCalls += 1;
    return kakaoResult ??
        Result.failure(Exception('characterized Kakao failure'));
  }
}

class _FixedAppleLoginAvailability implements AppleLoginAvailability {
  const _FixedAppleLoginAvailability(this.isAvailable);

  @override
  final bool isAvailable;
}

class _RecordingPostLoginRegistrar implements PostLoginRegistrar {
  int calls = 0;

  @override
  Future<void> register() async {
    calls += 1;
  }
}
