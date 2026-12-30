import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'invite_router_fixture.dart';

Future<NavigatorState> _cover(WidgetTester tester) async {
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(
    navigator.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('다른 화면')),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  return navigator;
}

Future<void> _return(WidgetTester tester, NavigatorState navigator) async {
  await tester.pump();
  expect(find.text('다른 화면'), findsOneWidget);
  navigator.pop();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pump();
  expect(find.byType(CircularProgressIndicator), findsNothing);
}

void main() {
  for (final success in [true, false]) {
    testWidgets('다른 화면에 머무르고 돌아오면 참여 결과를 반영한다 (성공: $success)', (tester) async {
      final pending = Completer<http.Response>();
      final f =
          InviteFixture()
            ..respond =
                (rpc) async => rpc == preview ? reply(card) : pending.future;
      await f.pump(tester);
      await tester.tap(find.text('참여하기'));
      await tester.pump();
      final navigator = await _cover(tester);
      if (success) {
        pending.complete(reply(trip));
      } else {
        pending.completeError(http.ClientException('offline'));
      }
      await _return(tester, navigator);
      expect(f.path, '/invite/$token');
      expect(f.calls, [preview, accept]);
      if (success) {
        expect(find.text('이미 함께하는 여행이에요'), findsOneWidget);
        expect(find.text('참여하기'), findsNothing);
        await tester.tap(find.text('여행 열기'));
        await tester.idle();
        expect(f.calls, [preview, accept]);
      } else {
        expect(find.textContaining('여행에 참여하지 못했어요.'), findsOneWidget);
        f.respond = (_) async => reply(trip);
        await tester.tap(find.text('참여하기'));
        await tester.idle();
        expect(f.calls, [preview, accept, accept]);
      }
      expect(f.path, '/trips/$trip');
    });
  }

  testWidgets('다른 화면에서 갱신이 끝나면 자동 참여 없이 선택을 다시 받는다', (tester) async {
    final pending = Completer<Session>();
    final f = InviteFixture();
    await f.pump(tester);
    final old = f.auth.currentSession!..expiresAt = 1;
    f.auth.refresh = () => pending.future;
    await tester.tap(find.text('참여하기'));
    await tester.pump();
    final navigator = await _cover(tester);
    pending.complete(old.copyWith(accessToken: 'renewed'));
    await _return(tester, navigator);
    expect(f.calls, [preview]);
    await tester.tap(find.text('나중에'));
    await tester.pumpAndSettle();
    expect(f.path, '/trips');
  });

  testWidgets('나중에 처리 중 다른 화면이 열려도 돌아와서 다시 누를 수 있다', (tester) async {
    final pending = Completer<void>();
    final f = InviteFixture()..store.beforeClear = pending.future;
    await f.pump(tester);
    await tester.tap(find.text('나중에'));
    await tester.pump();
    final navigator = await _cover(tester);
    pending.complete();
    await _return(tester, navigator);
    expect(f.store.token, isNull);
    await tester.tap(find.text('나중에'));
    await tester.pumpAndSettle();
    expect(f.path, '/trips');
    expect(f.calls, [preview]);
  });
}
