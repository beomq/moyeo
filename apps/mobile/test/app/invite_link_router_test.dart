import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/golden_fonts.dart';
import 'invite_router_fixture.dart';

void main() {
  testWidgets('초대 거절: 잘못된 링크에서 여행 목록으로 빠져나온다', (tester) async {
    final app = InviteFixture(stored: false);
    await app.pump(tester);
    app.router.go('/invite/bad-token');
    await tester.pumpAndSettle();
    expect(find.text('쓸 수 없는 초대 링크예요.'), findsOneWidget);
    await tester.tap(find.text('여행 목록으로'));
    await tester.pumpAndSettle();
    expect(app.path, '/trips');
    expect(app.calls, isEmpty);
  });

  setUpAll(loadGoldenFonts);
  for (final stored in [false, true]) {
    testWidgets('로그인 뒤에도 직접 눌러야 참여한다 (보관: $stored)', (tester) async {
      final f = InviteFixture(stored: stored, signedIn: false);
      await f.pump(tester);
      if (!stored) {
        expect(find.text('초대 링크로 들어왔어요'), findsNothing);
        f.router.go('/invite/$token');
        await tester.pumpAndSettle();
      } else {
        f.router.go('/login');
        await tester.pumpAndSettle();
      }
      expect(f.path, '/login');
      if (!stored) {
        expect(
          f.router.routeInformationProvider.value.uri.queryParameters['next'],
          '/invite/$token',
        );
      }
      expect(find.text('초대 링크로 들어왔어요'), findsOneWidget);
      expect(f.store.token, token);
      expect(f.calls, isEmpty);
      f.auth.signIn();
      await tester.pumpAndSettle();
      expect(f.path, '/invite/$token');
      expect(f.calls, [preview]);
      expect(find.text('도쿄와 요코하마 겨울 여행'), findsOneWidget);
      expect(find.text('2026년 12월 27~31일 · 5일'), findsOneWidget);
      await tester.tap(find.text('참여하기'));
      await tester.idle();
      expect(f.calls, [preview, accept]);
      expect(f.authorization, 'Bearer fixture');
      expect(f.store.token, isNull);
      expect(f.path, '/trips/$trip');
    });
  }

  testWidgets('로그인한 채로 링크를 열면 참여하지 않고 먼저 묻는다', (tester) async {
    final f = InviteFixture(stored: false);
    await f.pump(tester);
    f.router.go('/invite/$token');
    await tester.pumpAndSettle();
    expect(f.calls, [preview]);
    expect(find.text('참여하기'), findsOneWidget);
  });

  testWidgets('나중에는 서버에 더 요청하지 않고 보관한 초대를 지운다', (tester) async {
    final f = InviteFixture();
    await f.pump(tester);
    await tester.tap(find.text('나중에'));
    await tester.pumpAndSettle();
    expect(f.calls, [preview]);
    expect(f.store.token, isNull);
    expect(find.text('trips-route'), findsOneWidget);
  });

  testWidgets('멤버가 여행을 열 때 참여 요청을 보내지 않는다', (tester) async {
    final f =
        InviteFixture()
          ..respond =
              (_) async => reply({...card, 'is_member': true, 'trip_id': trip});
    await f.pump(tester);
    expect(find.text('참여하기'), findsNothing);
    await tester.tap(find.text('여행 열기'));
    await tester.idle();
    expect(f.path, '/trips/$trip');
    expect(f.calls, [preview]);
    expect(f.store.token, isNull);
  });

  for (final refusal in ['invite_unavailable', 'invite_email_mismatch']) {
    testWidgets('$refusal drops the stored invite and leads to the trips', (
      tester,
    ) async {
      final f =
          InviteFixture()
            ..respond =
                (_) async => reply({'code': 'P0001', 'message': refusal}, 400);
      await f.pump(tester);
      expect(f.path, '/invite/$token');
      expect(find.textContaining(refusal), findsNothing);
      expect(find.text('다시 시도'), findsNothing);
      expect(f.store.token, isNull);
      await tester.tap(find.text('내 여행으로 가기'));
      await tester.pumpAndSettle();
      expect(find.text('trips-route'), findsOneWidget);
      final next = InviteFixture(stored: false)..store.token = f.store.token;
      await next.pump(tester);
      expect(next.path, '/trips');
      expect(next.calls, isEmpty);
      expect(f.calls, [preview]);
    });
  }

  for (final failure in ['offline', 'missing', 'malformed', 'expired']) {
    testWidgets('$failure 확인 실패 시 재시도와 나가기는 초대를 보관한다', (tester) async {
      final f =
          InviteFixture()
            ..respond =
                (_) async => switch (failure) {
                  'missing' => reply({
                    'code': 'PGRST202',
                    'message': 'internal',
                  }, 404),
                  'expired' => reply({
                    'code': 'PGRST301',
                    'message': 'internal',
                  }, 401),
                  'malformed' => reply({...card, 'is_member': true}),
                  _ => throw http.ClientException('internal'),
                };
      await f.pump(tester);
      expect(f.store.token, token);
      expect(find.textContaining('internal'), findsNothing);
      if (failure == 'expired') {
        expect(find.textContaining('다시 로그인'), findsOneWidget);
      }
      await tester.tap(find.text('다시 시도'));
      await tester.pumpAndSettle();
      expect(f.calls, [preview, preview]);
      await tester.tap(find.text('내 여행으로 가기'));
      await tester.pumpAndSettle();
      expect(f.path, '/trips');
      expect(f.store.token, token);
    });
  }

  testWidgets('두 번 눌러도 한 번만 참여하고 실패 후 다시 시도할 수 있다', (tester) async {
    final pending = Completer<http.Response>();
    final f =
        InviteFixture()
          ..respond =
              (rpc) async => rpc == preview ? reply(card) : pending.future;
    await f.pump(tester);
    await tester.tap(find.text('참여하기'));
    await tester.tap(find.text('참여하기'));
    await tester.pump();
    expect(f.calls, [preview, accept]);
    pending.completeError(http.ClientException('internal'));
    await tester.pumpAndSettle();
    expect(find.textContaining('internal'), findsNothing);
    expect(find.textContaining('여행에 참여하지 못했어요.'), findsOneWidget);
    expect(f.store.token, token);
    f.respond =
        (_) async =>
            reply({'code': 'P0001', 'message': 'invite_unavailable'}, 400);
    await tester.tap(find.text('참여하기'));
    await tester.pumpAndSettle();
    expect(f.calls, [preview, accept, accept]);
    expect(f.store.token, isNull);
    expect(find.text('내 여행으로 가기'), findsOneWidget);
  });

  testWidgets('이전 계정의 화면에서 누른 참여는 새 계정으로 보내지 않는다', (tester) async {
    final f = InviteFixture();
    await f.pump(tester);
    f.auth.signIn('other');
    await tester.tap(find.text('참여하기'));
    await tester.pumpAndSettle();
    expect(f.calls, [preview]);
    expect(find.text('도쿄와 요코하마 겨울 여행'), findsNothing);
    expect(find.text('내 여행으로 가기'), findsOneWidget);
  });

  testWidgets('다른 계정으로 바꾼 뒤 도착한 참여 성공은 여행을 열지 않는다', (tester) async {
    final pending = Completer<http.Response>();
    final f =
        InviteFixture()
          ..respond =
              (rpc) async => rpc == preview ? reply(card) : pending.future;
    await f.pump(tester);
    await tester.tap(find.text('참여하기'));
    await tester.pump();
    f.auth.signIn('other');
    pending.complete(reply(trip));
    await tester.pumpAndSettle();
    expect(f.path, '/invite/$token');
    expect(f.calls, [preview, accept]);
    expect(find.text('도쿄와 요코하마 겨울 여행'), findsNothing);
  });

  for (final size in const [
    Size(320, 568),
    Size(390, 844),
    Size(466, 678),
    Size(951, 669),
  ]) {
    for (final scale in [1.0, 1.2]) {
      for (final dark in [false, true]) {
        testWidgets('긴 이름과 두 버튼이 안전 영역에 남는다 $size $scale dark=$dark', (
          tester,
        ) async {
          setView(tester, size, scale);
          final f = InviteFixture(signedIn: false)
            ..respond = (_) async => reply(longCard);
          await f.pump(tester, dark: dark);
          final right = size.width - tester.view.padding.right;
          expect(
            tester.getRect(find.text('초대 링크로 들어왔어요')).right,
            lessThanOrEqualTo(right),
          );
          f.auth.signIn();
          await tester.pumpAndSettle();
          expect(f.calls, [preview]);
          for (final label in [
            longCard['title'] as String,
            '2026년 12월 28일~2027년 1월 9일 · 13일',
            '참여하기',
            '나중에',
          ]) {
            final item = find.text(label);
            await tester.ensureVisible(item);
            expect(tester.getRect(item).right, lessThanOrEqualTo(right));
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
