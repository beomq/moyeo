import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:moyeo/presentation/global_trip/global_trip_gateway.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_screen.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_state.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_settings_sheet.dart';

import '../global_trip/fake_global_trip_gateway.dart';

void main() {
  testWidgets(
    'legacy settings retain CHF and cannot silently relabel currency',
    (tester) async {
      _SettingsWorkspaceController.savedStartDate = null;
      _SettingsWorkspaceController.savedEndDate = null;
      _SettingsWorkspaceController.savedCover = null;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(
              FakeGlobalTripGateway(),
            ),
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
            ),
            currentUserTripWorkspaceProvider.overrideWith(
              _SettingsWorkspaceController.new,
            ),
          ],
          child: MaterialApp(
            theme: lightTheme,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            supportedLocales: const [Locale('ko', 'KR')],
            home: Consumer(
              builder:
                  (context, ref, _) => Scaffold(
                    body: TextButton(
                      onPressed:
                          () => showWorkspaceSettingsDialog(
                            context,
                            ref,
                            _workspace,
                            true,
                          ),
                      child: const Text('설정'),
                    ),
                  ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('설정'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('workspace-base-currency')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('workspace-currency-review')),
        findsNothing,
      );
      expect(find.textContaining('수정 불가'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('workspace-start-date')));
      await tester.pumpAndSettle();
      final dateDialog = find.byType(DatePickerDialog);
      expect(dateDialog, findsOneWidget);
      final calendar = tester.widget<CalendarDatePicker>(
        find.descendant(
          of: dateDialog,
          matching: find.byType(CalendarDatePicker),
        ),
      );
      calendar.onDateChanged(DateTime(2026, 9, 2));
      await tester.pump();
      await tester.tap(
        find.descendant(of: dateDialog, matching: find.text('확인')),
      );
      await tester.pumpAndSettle();

      expect(find.text('2026-09-02'), findsOneWidget);
      expect(find.text('2026-09-10'), findsOneWidget);

      final save = find.widgetWithText(ElevatedButton, '관리 완료');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(_SettingsWorkspaceController.savedStartDate, '2026-09-02');
      expect(_SettingsWorkspaceController.savedEndDate, '2026-09-10');
      expect(_SettingsWorkspaceController.savedCover, isA<KeepTripCover>());
    },
  );

  for (final (key, day, sent) in [
    (
      'workspace-start-date',
      DateTime(2026, 9, 2),
      ('2026-09-02', '2026-09-12'),
    ),
    ('workspace-end-date', DateTime(2026, 9, 8), ('2026-08-31', '2026-09-08')),
  ]) {
    testWidgets('날짜 하나만 바꾸면 다른 날짜는 그새 온 서버 값을 보낸다 · $key', (tester) async {
      final server = await _openSettings(tester);
      server.answer(startDate: '2026-08-31', endDate: '2026-09-12');
      await _pickDate(tester, key, day);
      await _save(tester);
      expect((
        _SettingsWorkspaceController.savedStartDate,
        _SettingsWorkspaceController.savedEndDate,
      ), sent);
    });
  }

  for (final (key, day, answer, fixed, sent) in [
    (
      'workspace-end-date',
      DateTime(2026, 9, 8),
      ('2026-09-09', '2026-09-12'),
      DateTime(2026, 9, 11),
      ('2026-09-09', '2026-09-11'),
    ),
    (
      'workspace-start-date',
      DateTime(2026, 9, 8),
      ('2026-09-01', '2026-09-05'),
      DateTime(2026, 9, 3),
      ('2026-09-03', '2026-09-05'),
    ),
  ]) {
    testWidgets('그새 온 서버 값과 합쳐 날짜가 거꾸로면 창을 열어 둔 채 알린다 · $key', (tester) async {
      const notice = '종료일은 시작일보다 빠를 수 없습니다.';
      final server = await _openSettings(tester);
      await _pickDate(tester, key, day);
      server.answer(startDate: answer.$1, endDate: answer.$2);
      expect(find.text(notice), findsNothing);
      // 다시 눌러도 거꾸로 된 날짜는 나가지 않는다.
      for (var press = 0; press < 2; press++) {
        await _save(tester);
        expect(_SettingsWorkspaceController.savedStartDate, isNull);
        // 창에 가려지지 않고 실제로 보인다.
        expect(find.text(notice).hitTestable(), findsOneWidget);
        expect(find.text('관리 완료'), findsOneWidget);
      }
      // 왜 거꾸로인지 알 수 있게 서버에서 바뀐 날짜가 보인다.
      expect(
        find.text(key == 'workspace-end-date' ? answer.$1 : answer.$2),
        findsOneWidget,
      );

      await _pickDate(tester, key, fixed);
      expect(find.text(notice), findsNothing);
      await _save(tester);
      expect((
        _SettingsWorkspaceController.savedStartDate,
        _SettingsWorkspaceController.savedEndDate,
      ), sent);
      expect(find.text('관리 완료'), findsNothing);
    });
  }

  testWidgets(
    'trip settings opens the real city-date editor and retains unknown dates',
    (tester) async {
      final gateway = FakeGlobalTripGateway();
      await gateway.upsertStop(
        stopId: 'zurich-stop',
        tripId: 'trip-1',
        destinationId: 'zurich',
        position: 0,
        localStartDate: null,
        localEndDate: null,
        timezone: 'Europe/Zurich',
      );
      await gateway.upsertStop(
        stopId: 'milan-stop',
        tripId: 'trip-1',
        destinationId: 'milan',
        position: 1,
        localStartDate: '2026-09-05',
        localEndDate: '2026-09-08',
        timezone: 'Europe/Rome',
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder:
                (_, _) => Consumer(
                  builder:
                      (context, ref, _) => Scaffold(
                        body: TextButton(
                          onPressed:
                              () => showWorkspaceSettingsDialog(
                                context,
                                ref,
                                _workspaceWithCover,
                                true,
                              ),
                          child: const Text('여행 수정 열기'),
                        ),
                      ),
                ),
          ),
          GoRoute(
            path: '/trips/:tripId/route',
            builder:
                (_, state) => TripRouteEditorScreen(
                  tripId: state.pathParameters['tripId']!,
                ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(gateway),
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
            ),
            currentUserTripWorkspaceProvider.overrideWith(
              _WorkspaceController.new,
            ),
          ],
          child: MaterialApp.router(theme: lightTheme, routerConfig: router),
        ),
      );
      await tester.tap(find.text('여행 수정 열기'));
      await tester.pumpAndSettle();

      expect(find.text('여행 관리'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller?.text,
        '유럽 여행',
      );
      expect(find.text('기존 이미지 사용 중'), findsOneWidget);
      expect(find.text('커버 이미지 업로드'), findsOneWidget);
      expect(find.text('2026-09-01'), findsOneWidget);
      expect(find.text('2026-09-10'), findsOneWidget);
      expect(find.text('1. 스위스 · Zurich · 날짜 미정'), findsOneWidget);
      expect(
        find.text('2. 이탈리아 · Milan · 2026-09-05 - 2026-09-08'),
        findsOneWidget,
      );

      expect(find.text('내 참여 날짜'), findsOneWidget);
      expect(find.byKey(const Key('workspace-personal-dates')), findsOneWidget);

      final routeEntry = find.byKey(const Key('workspace-route-editor'));
      await tester.ensureVisible(routeEntry);
      await tester.tap(routeEntry);
      await tester.pumpAndSettle();

      expect(find.text('여행 관리: 방문 도시와 날짜'), findsOneWidget);
      expect(find.text('1  Zurich'), findsOneWidget);
      expect(find.text('날짜 미정'), findsOneWidget);

      await tester.tap(find.byTooltip('구간 수정').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('save-stop-edit')));
      await tester.pumpAndSettle();

      final zurich = gateway.stops.firstWhere(
        (stop) => stop.id == 'zurich-stop',
      );
      expect(zurich.localStartDate, isNull);
      expect(zurich.localEndDate, isNull);
      expect(zurich.timezone, 'Europe/Zurich');

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('여행 수정 열기'), findsOneWidget);
      expect(find.text('여행 관리'), findsNothing);
    },
  );

  testWidgets(
    'empty-stop settings deletion shows success and navigates to trips',
    (tester) async {
      _DeleteWorkspaceController.deletedTripId = null;
      final router = GoRouter(
        initialLocation: '/workspace',
        routes: [
          GoRoute(
            path: '/workspace',
            builder:
                (_, _) => Consumer(
                  builder:
                      (context, ref, _) => Scaffold(
                        body: TextButton(
                          onPressed:
                              () => showWorkspaceSettingsDialog(
                                context,
                                ref,
                                _workspace,
                                true,
                              ),
                          child: const Text('설정'),
                        ),
                      ),
                ),
          ),
          GoRoute(
            path: '/trips',
            builder: (_, _) => const Scaffold(body: Text('여행 목록 화면')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            globalTripGatewayProvider.overrideWithValue(
              FakeGlobalTripGateway(),
            ),
            currentWorkspaceViewerProvider.overrideWithValue(
              const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
            ),
            currentUserTripWorkspaceProvider.overrideWith(
              _DeleteWorkspaceController.new,
            ),
            tripListViewModelProvider.overrideWith(_NoopTripListViewModel.new),
          ],
          child: MaterialApp.router(theme: lightTheme, routerConfig: router),
        ),
      );
      await tester.tap(find.text('설정'));
      await tester.pumpAndSettle();
      expect(find.text('등록된 방문 도시가 없어요.'), findsOneWidget);

      final deleteButton = find.widgetWithText(ElevatedButton, '여행 삭제하기');
      await tester.ensureVisible(deleteButton);
      await tester.tap(deleteButton);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '삭제'));
      await tester.pumpAndSettle();

      expect(_DeleteWorkspaceController.deletedTripId, 'trip-1');
      expect(find.text('여행 목록 화면'), findsOneWidget);
      expect(find.text('여행이 삭제되었습니다.'), findsOneWidget);
    },
  );
}

class _NoopTripListViewModel extends TripListViewModel {
  @override
  TripListState build() => const TripListState.initial();

  @override
  Future<void> loadTrips() async {}
}

/// 2026-09-01부터 10일까지인 여행의 관리 창을 연다.
Future<_SettingsWorkspaceController> _openSettings(WidgetTester tester) async {
  _SettingsWorkspaceController.savedStartDate = null;
  _SettingsWorkspaceController.savedEndDate = null;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        globalTripGatewayProvider.overrideWithValue(FakeGlobalTripGateway()),
        currentWorkspaceViewerProvider.overrideWithValue(
          const WorkspaceViewerIdentity(userId: 'user-1', generation: 1),
        ),
        currentUserTripWorkspaceProvider.overrideWith(
          _SettingsWorkspaceController.new,
        ),
      ],
      child: MaterialApp(
        theme: lightTheme,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('ko', 'KR')],
        home: Consumer(
          builder:
              (context, ref, _) => Scaffold(
                body: TextButton(
                  onPressed:
                      () => showWorkspaceSettingsDialog(
                        context,
                        ref,
                        _workspace,
                        true,
                      ),
                  child: const Text('설정'),
                ),
              ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('설정'));
  await tester.pumpAndSettle();
  final scope = ProviderScope.containerOf(
    tester.element(find.text('설정')),
    listen: false,
  );
  return scope.read(currentUserTripWorkspaceProvider('trip-1').notifier)
      as _SettingsWorkspaceController;
}

Future<void> _pickDate(WidgetTester tester, String key, DateTime day) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  final picker = find.byType(DatePickerDialog);
  tester
      .widget<CalendarDatePicker>(
        find.descendant(of: picker, matching: find.byType(CalendarDatePicker)),
      )
      .onDateChanged(day);
  await tester.pump();
  await tester.tap(find.descendant(of: picker, matching: find.text('확인')));
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  final save = find.widgetWithText(ElevatedButton, '관리 완료');
  await tester.ensureVisible(save);
  await tester.tap(save);
  await tester.pumpAndSettle();
}

class _DeleteWorkspaceController extends CurrentUserTripWorkspaceViewModel {
  static String? deletedTripId;

  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);

  @override
  Future<Result<void, Exception>> deleteTrip() async {
    deletedTripId = arg;
    return const Result.success(null);
  }
}

class _SettingsWorkspaceController extends CurrentUserTripWorkspaceViewModel {
  static String? savedStartDate;
  static String? savedEndDate;
  static TripCoverEdit? savedCover;

  void answer({required String startDate, required String endDate}) {
    state = TripWorkspaceState.success(
      _workspace.copyWith(
        trip: _workspace.trip.copyWith(startDate: startDate, endDate: endDate),
      ),
    );
  }

  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspace);

  @override
  Future<Result<void, Exception>> patchTripMetadata(
    TripMetadataPatch patch,
  ) async {
    final details = patch as TripDetailsPatch;
    savedStartDate = details.startDate;
    savedEndDate = details.endDate;
    savedCover = details.cover;
    return const Result.success(null);
  }
}

class _WorkspaceController extends CurrentUserTripWorkspaceViewModel {
  @override
  TripWorkspaceState build(String tripId) =>
      const TripWorkspaceState.success(_workspaceWithCover);
}

const _workspaceWithCover = TripWorkspace(
  trip: Trip(
    id: 'trip-1',
    title: '유럽 여행',
    startDate: '2026-09-01',
    endDate: '2026-09-10',
    description:
        '{"country":"스위스","city":"취리히","coverImageUrl":"/api/places/photo?ref=trip-cover"}',
    baseCurrency: 'CHF',
  ),
  members: [],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);

const _workspace = TripWorkspace(
  trip: Trip(
    id: 'trip-1',
    title: '유럽 여행',
    startDate: '2026-09-01',
    endDate: '2026-09-10',
    description: '',
    baseCurrency: 'CHF',
  ),
  members: [],
  places: [],
  schedules: [],
  expenses: [],
  photos: [],
  scheduleVotes: [],
  shoppingItems: [],
);
