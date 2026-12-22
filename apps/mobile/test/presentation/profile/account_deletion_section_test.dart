import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/presentation/profile/viewmodels/account_deletion_controller.dart';
import 'package:moyeo/presentation/profile/widgets/account_deletion_section.dart';

void main() {
  for (final dispose in [false, true]) {
    testWidgets('confirmation ignores ${dispose ? 'disposed section' : 'cancel'}', (tester) async {
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      var calls = 0;
      await tester.pumpWidget(MaterialApp(
        theme: lightTheme,
        home: Scaffold(body: ValueListenableBuilder<bool>(
          valueListenable: visible,
          builder: (_, show, _) => show
              ? AccountDeletionSection(
                  state: const AccountDeletionState(),
                  onRequestDeletion: () async => calls++,
                  onRetry: _Harness._noop,
                  onReauthenticate: _Harness._noop,
                )
              : const SizedBox.shrink(),
        )),
      ));
      await tester.tap(find.text('개인정보 및 계정'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('회원 탈퇴'));
      await tester.pumpAndSettle();
      expect(find.text('계정을 삭제할까요?'), findsOneWidget);
      if (dispose) {
        visible.value = false;
        await tester.pump();
        expect(find.byType(AccountDeletionSection), findsNothing);
      }
      await tester.tap(find.text(dispose ? '계정 삭제' : '취소'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(calls, 0);
    });
  }
  testWidgets(
    'account deletion stays collapsed until the user opens the section',
    (tester) async {
      await tester.pumpWidget(const _Harness(state: AccountDeletionState()));

      expect(find.text('개인정보 및 계정'), findsOneWidget);
      expect(find.text('회원 탈퇴'), findsNothing);
    },
  );

  testWidgets(
    'privacy section is discoverable and requires destructive confirmation',
    (tester) async {
      var requested = false;
      await tester.pumpWidget(
        _Harness(
          state: const AccountDeletionState(),
          onRequestDeletion: () async => requested = true,
        ),
      );

      expect(find.text('개인정보 및 계정'), findsOneWidget);

      await tester.tap(find.text('개인정보 및 계정'));
      await tester.pumpAndSettle();
      expect(find.text('회원 탈퇴'), findsOneWidget);

      await tester.tap(find.text('회원 탈퇴'));
      await tester.pumpAndSettle();

      expect(find.text('계정을 삭제할까요?'), findsOneWidget);
      expect(find.textContaining('되돌릴 수 없'), findsOneWidget);
      expect(requested, isFalse);

      await tester.tap(find.text('계정 삭제'));
      await tester.pump();
      expect(requested, isTrue);
    },
  );

  testWidgets('owner precondition explains the recovery action', (
    tester,
  ) async {
    await tester.pumpWidget(
      const _Harness(
        state: AccountDeletionState(
          status: AccountDeletionStatus.ownerTripBlocked,
        ),
      ),
    );

    expect(find.byIcon(Icons.group_outlined), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('compact dark surface tolerates large accessible text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: darkTheme,
        home: const MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(1.35)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(24),
              child: AccountDeletionSection(
                state: AccountDeletionState(
                  status: AccountDeletionStatus.ownerTripBlocked,
                ),
                onRequestDeletion: _Harness._noop,
                onRetry: _Harness._noop,
                onReauthenticate: _Harness._noop,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('개인정보 및 계정'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pending and error states are explicit and retryable', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      _Harness(
        state: const AccountDeletionState(
          status: AccountDeletionStatus.pending,
        ),
        onRetry: () async => retries++,
      ),
    );

    expect(find.text('삭제 처리 상태를 확인하고 있어요.'), findsOneWidget);
    expect(find.text('삭제 완료'), findsNothing);
    await tester.tap(find.text('상태 다시 확인'));
    expect(retries, 1);

    await tester.pumpWidget(
      _Harness(
        state: const AccountDeletionState(
          status: AccountDeletionStatus.error,
          message: '계정 삭제를 완료하지 못했습니다.',
        ),
        onRetry: () async => retries++,
      ),
    );
    await tester.pump();

    expect(find.text('계정 삭제를 완료하지 못했습니다.'), findsOneWidget);
    expect(find.text('다시 시도'), findsOneWidget);
  });
}

class _Harness extends StatelessWidget {
  const _Harness({
    required this.state,
    this.onRequestDeletion = _noop,
    this.onRetry = _noop,
  });

  final AccountDeletionState state;
  final Future<void> Function() onRequestDeletion;
  final Future<void> Function() onRetry;

  static Future<void> _noop() async {}

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: lightTheme,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: AccountDeletionSection(
            state: state,
            onRequestDeletion: onRequestDeletion,
            onRetry: onRetry,
            onReauthenticate: _noop,
          ),
        ),
      ),
    );
  }
}
