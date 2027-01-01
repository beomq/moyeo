import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/screens/trip_list_screen.dart';

import '../../../support/golden_fonts.dart';

const _code = 'abcdefghijklmnopqrstuv';

class _Trips implements TripRepository {
  Exception? refusal;
  final attempts = <String>[];
  final refresh = Completer<void>();
  int reads = 0;
  Completer<void>? pending;
  bool joined = false;

  @override
  Future<Result<List<Trip>, Exception>> listTrips() async {
    if (++reads > 1) await refresh.future;
    return Result.success([
      if (joined) const Trip(id: 'tokyo', title: '도쿄 여행', startDate: '2026-12-27',
          endDate: '2026-12-29', description: '', baseCurrency: 'KRW'),
    ]);
  }

  @override
  Future<Result<List<TripMember>, Exception>> listAcceptedTripMembers(String tripId) async =>
      const Result.success([]);

  @override
  Future<Result<String, Exception>> acceptTripInvite(String token) async {
    attempts.add(token);
    await pending?.future;
    if (refusal case final error?) return Result.failure(error);
    joined = pending != null && token == _code;
    return token == _code
        ? const Result.success('tokyo')
        : Result.failure(Exception('만료된 초대'));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _open(WidgetTester tester, _Trips trips) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => const TripListScreen()),
      GoRoute(
        path: '/trips/:id',
        builder: (_, state) => Scaffold(body: Text(state.uri.path)),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tripRepositoryProvider.overrideWithValue(trips),
        currentWorkspaceViewerProvider.overrideWithValue(
          const WorkspaceViewerIdentity(userId: 'traveller', generation: 1),
        ),
        notificationUnreadCountProvider.overrideWithValue(0),
      ],
      child: MaterialApp.router(theme: lightTheme, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('초대 코드로 참여'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(loadGoldenFonts);

  for (final success in [true, false]) {
    testWidgets('코드 참여 중 바깥을 눌러 닫은 뒤 응답: $success', (tester) async {
      final trips = _Trips()..pending = Completer<void>();
      if (!success) trips.refusal = InviteRefusal.unavailable;
      await _open(tester, trips);
      await tester.enterText(find.byType(TextField), _code);
      await tester.tap(find.text('참여하기'));
      await tester.pump();
      await tester.tapAt(const Offset(8, 8));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      trips.refresh.complete();
      trips.pending!.complete();
      await tester.pumpAndSettle();
      expect(trips.attempts, [_code]);
      expect(find.text('/trips/tokyo'), findsNothing);
      expect(find.text('도쿄 여행'), success ? findsOneWidget : findsNothing);
      expect(trips.reads, success ? 2 : 1);
      expect(find.textContaining(success ? '참여했어요' : '다시 초대해'), findsOneWidget);
    });
  }

  for (final (name, error, reason) in [
    ('expired', InviteRefusal.unavailable, '다시 초대해'),
    ('email', InviteRefusal.emailMismatch, '초대받은 계정'),
    ('format', null, '초대 코드 형식'),
    ('network', Exception('PostgrestException: https://example.invalid'), '다시 시도'),
  ]) {
    testWidgets('초대 거절: $name 안내는 창 안에서 누를 수 있고 고치면 사라진다', (tester) async {
      final trips = _Trips()..refusal = error;
      await _open(tester, trips);
      final field = find.byType(TextField);
      await tester.enterText(field, name == 'format' ? 'TOKYO-1227' : _code);
      await tester.tap(find.text('참여하기'));
      await tester.pumpAndSettle();
      final notice = find.descendant(
        of: find.byType(Dialog),
        matching: find.textContaining(reason),
      );
      expect(notice.hitTestable(), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.textContaining('InviteRefusal'), findsNothing);
      expect(find.textContaining('example.invalid'), findsNothing);
      expect(trips.attempts, name == 'format' ? isEmpty : [_code]);
      await tester.enterText(field, '다른 코드');
      await tester.pump();
      expect(notice, findsNothing);
      expect(find.text('참여하기').hitTestable(), findsOneWidget);
    });
  }

  testWidgets('목록을 새로 읽는 중 같은 위치를 다시 눌러도 초대는 한 번만 수락한다', (tester) async {
    final trips = _Trips();
    await _open(tester, trips);
    await tester.enterText(find.byType(TextField), _code);
    final join = tester.getCenter(find.text('참여하기'));
    await tester.tapAt(join);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(trips.reads, 2);
    await tester.tapAt(join);
    await tester.pump();
    expect(trips.attempts, [_code]);

    trips.refresh.complete();
    await tester.pumpAndSettle();
    expect(find.text('/trips/tokyo'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('나의 여행'), findsOneWidget);
  });

  testWidgets('거절되면 다른 초대 코드를 입력해 다시 참가할 수 있다', (tester) async {
    final trips = _Trips()..refresh.complete();
    await _open(tester, trips);
    const expired = 'abcdefghijklmnopqrstuw';
    await tester.enterText(find.byType(TextField), expired);
    await tester.tap(find.text('참여하기'));
    await tester.pumpAndSettle();
    expect(find.text('참여하지 못했어요. 만료된 초대'), findsOneWidget);
    expect(find.text('참여하지 못했어요. 만료된 초대').hitTestable(), findsOneWidget);
    await tester.enterText(find.byType(TextField), '  $_code  ');
    await tester.tap(find.text('참여하기'));
    await tester.pumpAndSettle();
    expect(trips.attempts, [expired, _code]);
    expect(find.text('/trips/tokyo'), findsOneWidget);
  });

  testWidgets('참여 후 목록 갱신 중 창을 닫으면 뒤늦게 화면을 열지 않는다', (tester) async {
    final trips = _Trips();
    await _open(tester, trips);
    await tester.enterText(find.byType(TextField), _code);
    await tester.tap(find.text('참여하기'));
    await tester.pump();
    expect(trips.reads, 2);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    trips.refresh.complete();
    await tester.pumpAndSettle();
    expect(find.text('나의 여행'), findsOneWidget);
    expect(find.text('/trips/tokyo'), findsNothing);
  });
}
