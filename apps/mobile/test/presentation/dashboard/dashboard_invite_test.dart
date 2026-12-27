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
            theme: lightTheme,
            home: const Scaffold(
              body: DashboardDdayHeader(workspace: _workspace),
            ),
          ),
        ),
      );
      Future<void> copy() async {
        for (final label in ['멤버 초대', '게스트 (조회 권한)', '초대 링크 복사']) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }
      }

      await copy();
      expect(copied, isEmpty);
      expect(find.textContaining('복사 완료'), findsNothing);
      final message =
          tester
              .widget<Text>(
                find.descendant(
                  of: find.byType(SnackBar),
                  matching: find.byType(Text),
                ),
              )
              .data!;
      expect(message, contains(failure == '발급' ? '생성' : '복사'));
      expect('실패'.allMatches(message), hasLength(1));
      expect(message, isNot(contains('PlatformException')));

      invites.unavailable = false;
      denied = false;
      await copy();
      expect(invites.roles, ['viewer', 'viewer']);
      expect(parseInviteInput(copied.single)?.token, 'abcdefghijklmnopqrstuv');
      expect(find.textContaining('복사 완료'), findsOneWidget);
    });
  }
}
