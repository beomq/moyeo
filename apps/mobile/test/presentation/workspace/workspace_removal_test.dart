import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/local_cache_helper.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';
import 'package:moyeo/presentation/expenses/screens/add_expense_screen.dart';
import 'package:moyeo/presentation/expenses/screens/expense_detail_screen.dart';
import 'package:moyeo/presentation/expenses/viewmodels/expense_currency_defaults.dart';
import 'package:moyeo/presentation/expenses/widgets/settlement_batch_sheet.dart';
import 'package:moyeo/presentation/global_itinerary/screens/partial_attendance_screen.dart';
import 'package:moyeo/presentation/global_trip/route_editor/trip_route_editor_screen.dart';
import 'package:moyeo/presentation/schedule/screens/schedule_reorder_screen.dart';
import 'package:moyeo/presentation/schedule/widgets/edit_schedule_bottom_sheet.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_photo_grid.dart';
import 'package:moyeo/presentation/schedule/screens/trip_schedule_detail_screen.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:moyeo/presentation/workspace/widgets/workspace_tab_bar.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient, User;

import '../../../tool/profile_support/fixture.dart';
import '../dashboard/home_phase_fixture.dart';

/// 삭제가 끝난 뒤에도 기기 파일을 정리하는 동안 한 프레임이 지날 수 있다.
class _Cache extends ProfileCache {
  final finish = Completer<void>();
  bool deleting = false;

  @override
  Future<void> deleteWorkspaceCache(ViewerWorkspaceKey key) async {
    deleting = true;
    await finish.future;
    await super.deleteWorkspaceCache(key);
  }
}

class _Trips extends TripRepository {
  _Trips()
    : super(
        client: sl<SupabaseClient>(),
        currentUserIdReader: () => profileViewer,
      );

  final reply = Completer<Result<void, Exception>>();
  Completer<void>? reopening;

  @override
  Future<Result<TripWorkspace, Exception>> getWorkspaceSections(
    String tripId,
    Set<WorkspaceSection> sections, {
    TripWorkspace? base,
    bool Function()? current,
    Future<List<Expense>> Function()? completeExpenses,
  }) async {
    if (reopening != null) await reopening!.future;
    return super.getWorkspaceSections(
      tripId, sections, base: base, current: current, completeExpenses: completeExpenses,
    );
  }

  @override
  Future<Result<void, Exception>> deleteTrip(String tripId) => reply.future;

  @override
  Future<Result<void, Exception>> leaveTrip({
    required String tripId,
    required String userId,
  }) => reply.future;
}

class _List extends TripListViewModel {
  final removed = <String>[];
  @override
  TripListState build() => const TripListState.initial();
  @override
  Future<void> loadTrips() async {}
  @override
  void removeTrip(String id) => removed.add(id);
}

void main() {
  for (final (leaving, covered, child) in [
    for (final leave in [true, false])
      for (final result in [null, true, false]) (leave, result, ''),
    for (final page in ['schedule/visit-1', 'expense/meal', 'expense/add', 'expense/meal/edit',
      'schedule/reorder', 'route', 'attendance', 'settlement', 'photo', 'edit'])
      (true, true, page),
    (true, null, 'reopen'),
  ]) {
    final action = leaving ? '나가기' : '삭제';
    final name = child.isNotEmpty ? '나간 여행 재진입: $child' : covered == null
        ? '$action 성공 후 여행 화면이 먼저 닫혀도 목록에 반영한다'
        : '다른 화면에서 $action 결과 확인: 성공 $covered';
    testWidgets(name, (tester) async {
      final server = (await tester.runAsync(() async => HomeServer()))!;
      addTearDown(server.dispose);
      if (leaving) server.role = 'viewer';
      final cache = _Cache();
      final trips = _Trips();
      final list = _List();
      final router = GoRouter(
        initialLocation: child.isEmpty ? '/' : '/trips/$profileTrip',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const TripWorkspaceScreen(tripId: profileTrip),
          ),
          GoRoute(
            path: '/trips',
            builder: (_, _) => const Scaffold(body: Text('전체 목록')),
            routes: [
              GoRoute(
                path: ':tripId',
                builder: (_, _) => const TripWorkspaceScreen(tripId: profileTrip),
                routes: [
                  for (final path in ['schedule/visit-1', 'expense/meal', 'expense/add', 'expense/meal/edit',
                    'schedule/reorder', 'route', 'attendance'])
                    GoRoute(
                      path: path,
                      builder: (_, _) => KeyedSubtree(
                        key: ValueKey(path),
                        child: switch (path) {
                          'schedule/visit-1' => const TripScheduleDetailScreen(tripId: profileTrip, scheduleId: 'visit-1'),
                          'expense/meal' => const ExpenseDetailScreen(tripId: profileTrip, expenseId: 'meal'),
                          'expense/add' => const AddExpenseScreen(tripId: profileTrip),
                          'expense/meal/edit' => const AddExpenseScreen(tripId: profileTrip, expenseId: 'meal'),
                          'schedule/reorder' => const ScheduleReorderScreen(
                            tripId: profileTrip,
                            tripStartDate: '2026-12-27',
                            tripEndDate: '2026-12-29',
                          ),
                          'route' => const TripRouteEditorScreen(tripId: profileTrip),
                          'attendance' => const PartialAttendanceScreen(tripId: profileTrip),
                          _ => throw StateError(path),
                        },
                      ),
                    ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await http.runWithClient(() async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              currentWorkspaceViewerProvider.overrideWithValue(
                const WorkspaceViewerIdentity(userId: profileViewer, generation: 1),
              ),
              currentUserProvider.overrideWithValue(
                const User(
                  id: profileViewer,
                  appMetadata: {},
                  userMetadata: {},
                  aud: 'authenticated',
                  createdAt: stamp,
                ),
              ),
              workspaceCacheStoreProvider.overrideWithValue(cache),
              expenseCurrencyDefaultsProvider.overrideWith(
                (_, __) async => const Result.success(
                  ExpenseCurrencyDefaults(
                    currencyByStopId: {},
                    orderedCurrencies: ['KRW'],
                  ),
                ),
              ),
              scheduleSetupStoreProvider.overrideWith((_) async => cache),
              scheduleClockProvider.overrideWithValue(() => server.now),
              weatherNowProvider.overrideWithValue(server.now),
              weatherHttpClientProvider.overrideWithValue(server),
              tripRepositoryProvider.overrideWithValue(trips),
              tripListViewModelProvider.overrideWith(() => list),
            ],
            child: MaterialApp.router(theme: lightTheme, routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text(leaving ? '여행 나가기' : '여행 관리'));
        await tester.pumpAndSettle();
        if (!leaving) {
          await tester.ensureVisible(find.text('여행 삭제하기'));
          await tester.tap(find.text('여행 삭제하기'));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.widgetWithText(TextButton, action));
        await tester.pumpAndSettle();
        if (covered != null) {
          if (child.isNotEmpty) {
            final host = tester.element(find.byType(TripWorkspaceScreen));
            if (child == 'settlement') {
              unawaited(showSettlementBatchSheet(host, tripId: profileTrip));
            } else if (child == 'edit') {
              final workspace = ProviderScope.containerOf(host, listen: false)
                  .read(currentUserTripWorkspaceProvider(profileTrip))
                  .whenOrNull(success: (value) => value)!;
              unawaited(EditScheduleBottomSheet.show(
                context: host,
                tripId: profileTrip,
                schedule: workspace.schedules.first,
                places: workspace.places,
              ));
            } else if (child == 'photo') {
              unawaited(Navigator.push(host, MaterialPageRoute<void>(
                builder: (_) => const Scaffold(
                  body: CustomScrollView(slivers: [
                    SchedulePhotoGrid(photos: [
                      Photo(id: 'p', tripId: profileTrip, storagePath: 'p', uploadedBy: profileViewer,
                          uploadedAt: stamp, lat: null, lng: null, takenAt: null, displayUrl: '', thumbnailUrl: ''),
                    ]),
                  ]),
                ),
              )));
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 600));
              await tester.tapAt(const Offset(35, 35));
            } else {
              unawaited(router.push<void>('/trips/$profileTrip/$child'));
            }
          } else if (leaving) {
            await tester.tap(find.byIcon(Icons.manage_accounts_outlined));
          } else {
            // 삭제할 때는 관리 창도 살아 있으므로 그 위에 화면을 연다.
            final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
            unawaited(nav.push(MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Center(child: Text('다른 화면'))),
            )));
          }
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 600));
          await tester.pump();
          if (child.isNotEmpty) {
            expect(switch (child) {
              'photo' => find.byType(InteractiveViewer),
              'edit' => find.byType(EditScheduleBottomSheet),
              'settlement' => find.byType(BottomSheet),
              _ => find.byKey(ValueKey(child)),
            }, findsOneWidget);
          }
        }
        trips.reply.complete(
          covered == false
              ? Result.failure(Exception('offline'))
              : const Result.success(null),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        if (covered == false) {
          await tester.pumpAndSettle();
          expect(cache.deleting, isFalse);
          expect(list.removed, isEmpty);
          expect(find.textContaining('$action 실패').hitTestable(), findsOneWidget);
          expect(find.textContaining('offline'), findsNothing);
          return;
        }
        expect(cache.deleting, isTrue);
        expect(find.byType(WorkspaceTabBar), findsNothing);
        cache.finish.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(list.removed, [profileTrip]);
        if (covered == true) {
          expect(find.text('전체 목록'), findsNothing);
          if (child.isEmpty) await tester.binding.handlePopRoute();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          await tester.pump(const Duration(seconds: 30));
          expect(find.byType(CircularProgressIndicator), findsNothing);
          expect(find.text(leaving ? '여행을 탈퇴했습니다.' : '여행이 삭제되었습니다.'), findsOneWidget);
          await tester.tap(find.text('여행 목록으로'));
          await tester.pumpAndSettle();
        }
        expect(find.text('전체 목록'), findsOneWidget);
        if (child == 'reopen') {
          trips.reopening = Completer<void>();
          router.go('/trips/$profileTrip');
          await tester.pump();
          await tester.pump(const Duration(seconds: 3));
          expect(find.text('여행 목록으로'), findsNothing);
          trips.reopening!.complete();
          await tester.pumpAndSettle();
          expect(find.byType(WorkspaceTabBar), findsOneWidget);
        }
      }, () => server);
    });
  }
}
