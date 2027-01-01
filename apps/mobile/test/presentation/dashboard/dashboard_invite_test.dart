import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/native_invite_link.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/presentation/dashboard/widgets/dashboard_dday_header.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../../support/golden_fonts.dart';

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip',
    title: '도쿄 여행',
    startDate: '2026-07-01',
    endDate: '2026-07-03',
    description: '',
    baseCurrency: 'KRW',
  ),
  members: [
    TripMember(id: 'me', name: '하늘', role: 'owner', status: 'accepted'),
  ],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

class _Invites extends CurrentUserTripWorkspaceViewModel {
  final roles = <String>[];
  bool unavailable = false;

  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);

  @override
  Future<Result<String, Exception>> createTripInvite({
    required String role,
  }) async {
    roles.add(role);
    if (unavailable) return Result.failure(Exception('초대 링크 생성 실패: 연결 끊김'));
    return const Result.success('abcdefghijklmnopqrstuv');
  }
}

Future<void> _open(
  WidgetTester tester,
  _Invites invites, {
  ThemeData? theme,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(
          const User(
            id: 'me',
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: '2026-01-01',
          ),
        ),
        currentUserTripWorkspaceProvider.overrideWith(() => invites),
      ],
      child: MaterialApp(
        theme: theme ?? lightTheme,
        home: const Scaffold(body: DashboardDdayHeader(workspace: _workspace)),
      ),
    ),
  );
}

void main() {
  setUpAll(loadGoldenFonts);

  for (final failure in ['발급', '복사']) {
    testWidgets('게스트 초대 $failure 실패 후 다시 복사할 수 있다', (tester) async {
      final invites = _Invites()..unavailable = failure == '발급';
      var denied = failure == '복사';
      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          if (denied) throw PlatformException(code: 'denied');
          copied.add(call.arguments['text'] as String);
        }
        return null;
      });
      await _open(tester, invites);
      Future<void> copy() async {
        for (final label in [
          if (find.text('보기만').evaluate().isEmpty) '멤버 초대',
          '보기만',
          '링크만 복사',
        ]) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }
      }

      await copy();
      expect(copied, isEmpty);
      expect(find.text('초대 링크를 복사했어요.'), findsNothing);
      // 까닭은 창 안에 뜬다. 창 뒤의 안내는 가려져 보이지 않는다.
      final message = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.textContaining('못했어요'),
      );
      expect(message.hitTestable(), findsOneWidget);
      final words = tester.widget<Text>(message).data!;
      expect(words, contains(failure == '발급' ? '만들지' : '복사하지'));
      expect(words, isNot(contains('PlatformException')));
      expect(words, isNot(contains('연결 끊김')));

      invites.unavailable = false;
      denied = false;
      await copy();
      // 만들어 둔 링크는 다시 쓴다. 쓰지 않는 초대를 서버에 남기지 않는다.
      expect(invites.roles, ['viewer', if (failure == '발급') 'viewer']);
      expect(parseInviteInput(copied.single)?.token, 'abcdefghijklmnopqrstuv');
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('초대 링크를 복사했어요.').hitTestable(), findsOneWidget);
    });
  }

  for (final theme in [lightTheme, darkTheme]) {
    testWidgets('고른 권한의 글자가 바탕과 구분된다 · ${theme.brightness.name}', (
      tester,
    ) async {
      await _open(tester, _Invites(), theme: theme);
      await tester.tap(find.text('멤버 초대'));
      await tester.pumpAndSettle();
      for (final chosen in ['같이 고치기', '보기만']) {
        await tester.tap(find.text(chosen));
        await tester.pumpAndSettle();
        for (final label in ['같이 고치기', '보기만']) {
          final element = tester.element(find.text(label));
          final colors = element.colors;
          final behind =
              label == chosen
                  ? colors.surface
                  : Color.alphaBlend(
                    colors.primary.withValues(alpha: .08),
                    colors.surface,
                  );
          final light = [
            (element.widget as Text).style!.color!.computeLuminance(),
            behind.computeLuminance(),
          ];
          expect(
            (light.reduce(max) + .05) / (light.reduce(min) + .05),
            greaterThanOrEqualTo(4.5),
            reason: '$label, 고른 것 $chosen',
          );
        }
      }
    });
  }

  testWidgets('초대 링크 보내기는 여행 이름과 날짜, 링크를 공유 창에 넘긴다', (tester) async {
    final shared = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        shared.add(call.arguments['text'] as String);
        return 'done';
      },
    );
    final invites = _Invites();
    await _open(tester, invites);
    for (final label in ['멤버 초대', '초대 링크 보내기']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(invites.roles, ['editor']);
    final lines = shared.single.split('\n');
    expect(lines.first, '도쿄 여행');
    expect(lines, contains('2026년 7월 1~3일'));
    expect(parseInviteInput(lines.last)?.token, 'abcdefghijklmnopqrstuv');
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('공유 창을 닫으면 초대 창이 남고, 연달아 눌러도 링크는 하나다', (tester) async {
    var answer = Completer<String>();
    final shared = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) {
        shared.add(call.arguments['text'] as String);
        return answer.future;
      },
    );
    final invites = _Invites();
    await _open(tester, invites);
    await tester.tap(find.text('멤버 초대'));
    await tester.pumpAndSettle();
    final send = find.text('초대 링크 보내기');
    final point = tester.getCenter(send);
    await tester.tapAt(point);
    await tester.tapAt(point);
    await tester.pump();
    expect(shared, hasLength(1));
    // share_plus가 보내지 않고 닫았다고 알리는 값이다.
    answer.complete('');
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.textContaining('못했어요'), findsNothing);

    answer = Completer()..complete('done');
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(shared, hasLength(2));
    expect(shared.first, shared.last);
    expect(invites.roles, ['editor']);
    expect(find.byType(BottomSheet), findsNothing);
  });
}
