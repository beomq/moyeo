import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'invite_router_fixture.dart';

void main() {
  testWidgets('오래 열어 둔 초대는 토큰을 갱신한 계정으로 한 번만 참여한다', (tester) async {
    final f = InviteFixture();
    await f.pump(tester);
    final session = f.auth.currentSession!;
    session.expiresAt = 1;
    final refresh = Completer<Session>();
    f.auth.refresh = () => refresh.future;
    await tester.tap(find.text('참여하기'));
    await tester.tap(find.text('참여하기'));
    await tester.pump();
    expect(f.calls, [preview]);
    refresh.complete(session.copyWith(accessToken: 'renewed'));
    await tester.idle();
    expect(f.calls, [preview, accept]);
    expect(f.authorization, 'Bearer renewed');
    expect(f.path, '/trips/$trip');
  });

  testWidgets('갱신 중 로그인 계정이 바뀌면 이전 응답으로 참여하지 않는다', (tester) async {
    final f = InviteFixture();
    await f.pump(tester);
    final session = f.auth.currentSession!;
    session.expiresAt = 1;
    final refresh = Completer<Session>();
    f.auth.refresh = () => refresh.future;
    await tester.tap(find.text('참여하기'));
    await tester.pump();
    f.auth.signIn('other');
    await tester.pump();
    refresh.complete(session.copyWith(accessToken: 'renewed'));
    await tester.pumpAndSettle();
    expect(f.calls, [preview]);
    expect(f.store.token, token);
    expect(find.text('참여하기'), findsNothing);
    expect(find.text('내 여행으로 가기'), findsOneWidget);
  });

  for (final offline in [true, false]) {
    testWidgets('갱신 실패 원인을 구분하고 참여하지 않는다 (통신 실패: $offline)', (tester) async {
      final f = InviteFixture();
      await f.pump(tester);
      f.auth.currentSession!.expiresAt = 1;
      f.auth.refresh =
          () async =>
              throw offline
                  ? AuthRetryableFetchException(statusCode: '503')
                  : AuthSessionMissingException();
      await tester.tap(find.text('참여하기'));
      await tester.pumpAndSettle();
      expect(f.calls, [preview]);
      expect(f.store.token, token);
      expect(
        find.textContaining(offline ? '인터넷 연결' : '다시 로그인'),
        findsOneWidget,
      );
    });
  }
}
