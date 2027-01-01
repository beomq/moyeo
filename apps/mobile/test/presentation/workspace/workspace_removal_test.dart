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
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';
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

  @override
  Future<Result<void, Exception>> deleteTrip(String tripId) async =>
      const Result.success(null);

  @override
  Future<Result<void, Exception>> leaveTrip({
    required String tripId,
    required String userId,
  }) async => const Result.success(null);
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
  for (final leaving in [true, false]) {
    final action = leaving ? '나가기' : '삭제';
    testWidgets('$action 성공 후 여행 화면이 먼저 닫혀도 목록에 반영한다', (tester) async {
      final server = (await tester.runAsync(() async => HomeServer()))!;
      addTearDown(server.dispose);
      if (leaving) server.role = 'viewer';
      final cache = _Cache();
      final list = _List();
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const TripWorkspaceScreen(tripId: profileTrip),
          ),
          GoRoute(
            path: '/trips',
            builder: (_, _) => const Scaffold(body: Text('전체 목록')),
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
              scheduleSetupStoreProvider.overrideWith((_) async => cache),
              scheduleClockProvider.overrideWithValue(() => server.now),
              weatherNowProvider.overrideWithValue(server.now),
              weatherHttpClientProvider.overrideWithValue(server),
              tripRepositoryProvider.overrideWithValue(_Trips()),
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
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(cache.deleting, isTrue);
        expect(find.byType(WorkspaceTabBar), findsNothing);
        cache.finish.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(list.removed, [profileTrip]);
        expect(find.text('전체 목록'), findsOneWidget);
      }, () => server);
    });
  }
}
