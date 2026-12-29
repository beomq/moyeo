import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/auth_repository.dart';
import 'package:moyeo/presentation/auth/viewmodels/post_login_registrar.dart';

const appleLoginFailureMessage = 'Apple로 로그인하지 못했어요. 잠시 뒤 다시 눌러 주세요.';

const _loginFailure = '로그인하지 못했어요. 잠시 뒤 다시 눌러 주세요.';

enum LoginMethod { apple, kakao, google }

@immutable
class LoginFeedback {
  const LoginFeedback({required this.id, required this.message});

  final int id;
  final String message;
}

@immutable
class AppleLoginState {
  const AppleLoginState({this.activeMethod, this.feedback});

  final LoginMethod? activeMethod;
  final LoginFeedback? feedback;

  bool get isLoading => activeMethod != null;

  bool isLoadingMethod(LoginMethod method) => activeMethod == method;
}

abstract interface class AppleLoginAvailability {
  bool get isAvailable;
}

class PlatformAppleLoginAvailability implements AppleLoginAvailability {
  const PlatformAppleLoginAvailability();

  @override
  bool get isAvailable => Platform.isIOS;
}

final appleLoginAvailabilityProvider = Provider<AppleLoginAvailability>(
  (ref) => const PlatformAppleLoginAvailability(),
);

class AppleLoginViewModel extends Notifier<AppleLoginState> {
  late AuthRepository _repository;
  late PostLoginRegistrar _registrar;
  var _feedbackId = 0;

  @override
  AppleLoginState build() {
    _repository = ref.watch(authRepositoryProvider);
    _registrar = ref.watch(postLoginRegistrarProvider);
    return const AppleLoginState();
  }

  Future<void> signInWithApple() async {
    if (!_begin(LoginMethod.apple)) return;

    try {
      final result = await _repository.signInWithApple();
      switch (result) {
        case AppleAuthenticated():
          await _completeAuthenticated();
        case AppleAuthenticationCancelled():
          state = const AppleLoginState();
        case AppleAuthenticationFailed():
          _completeFailure(appleLoginFailureMessage);
      }
    } catch (_) {
      _completeFailure(appleLoginFailureMessage);
    }
  }

  Future<void> signInWithKakao() async {
    if (!_begin(LoginMethod.kakao)) return;

    try {
      final result = await _repository.signInWithKakao();
      await result.when(
        success: (authenticated) async {
          if (!authenticated) {
            state = const AppleLoginState();
          } else if (_repository.currentSession == null) {
            _completeFailure(_loginFailure);
          } else {
            await _completeAuthenticated();
          }
        },
        failure: (_) async => _completeFailure(_loginFailure),
      );
    } catch (_) {
      _completeFailure(_loginFailure);
    }
  }

  Future<void> signInWithGoogle() async {
    if (!_begin(LoginMethod.google)) return;

    try {
      final result = await _repository.signInWithGoogle();
      await result.when(
        success: (authenticated) async {
          if (authenticated) {
            await _completeAuthenticated();
          } else {
            state = const AppleLoginState();
          }
        },
        failure: (_) async => _completeFailure(_loginFailure),
      );
    } catch (_) {
      _completeFailure(_loginFailure);
    }
  }

  bool _begin(LoginMethod method) {
    if (state.isLoading) return false;
    state = AppleLoginState(activeMethod: method);
    return true;
  }

  Future<void> _completeAuthenticated() async {
    try {
      await _registrar.register();
    } catch (_) {
      // Push registration must never change an authenticated login outcome.
    }
    state = const AppleLoginState();
  }

  void _completeFailure(String message) {
    _feedbackId += 1;
    state = AppleLoginState(
      feedback: LoginFeedback(id: _feedbackId, message: message),
    );
  }
}

final appleLoginViewModelProvider =
    NotifierProvider<AppleLoginViewModel, AppleLoginState>(
      AppleLoginViewModel.new,
    );
