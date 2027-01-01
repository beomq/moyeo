import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:moyeo/core/di/injection_container.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/repositories/trip_metadata_repository.dart';
import 'package:moyeo/presentation/dashboard/viewmodels/trip_weather_provider.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/schedule/schedule_setup_controller.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_trip_actions.dart';
import 'package:moyeo/presentation/trip_list/screens/trip_list_screen.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:moyeo/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient, User;

import '../../../tool/profile_support/fixture.dart';
import '../../support/golden_fonts.dart';
import '../dashboard/home_phase_fixture.dart';

class _DelayedSave extends HomeServer {
  late final allow = Completer<bool>();
  var title = '도쿄 겨울 여행';
  var writes = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    http.StreamedResponse answer(Object data, [int status = 200]) =>
        http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(data))), status,
          headers: const {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
    final name = request.url.pathSegments.last;
    if (name == 'patch_trip_metadata') {
      writes++;
      final body = jsonDecode((request as http.Request).body);
      if (!await allow.future) return answer({'message': 'internal error'}, 403);
      title = body['p_patch']['title'] as String;
      return answer({'id': profileTrip, 'affected_rows': 1});
    }
    if (name == 'trip_members' && request.url.queryParameters['select'] == 'trip_id') {
      return answer([{'trip_id': profileTrip}]);
    }
    final response = await super.send(request);
    if (name != 'trips') return response;
    final rows = jsonDecode(await response.stream.bytesToString()) as List;
    return answer([{...rows.single as Map, 'title': title}]);
  }
}

void main() {
  setUpAll(loadGoldenFonts);
  for (final (success, away, switched) in [
    (true, true, false), (false, true, false), (true, false, false), (true, true, true),
  ]) {
    testWidgets('관리 완료: 성공 $success, 목록으로 이동 $away, 계정 전환 $switched', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final server = (await tester.runAsync(() async => _DelayedSave()))!;
      addTearDown(server.dispose);
      final viewer = StateProvider((_) =>
          const WorkspaceViewerIdentity(userId: profileViewer, generation: 1));
      final router = GoRouter(initialLocation: '/trips', routes: [
        GoRoute(path: '/trips', builder: (_, _) => const TripListScreen(), routes: [
          GoRoute(path: ':tripId', builder: (_, _) => const TripWorkspaceScreen(tripId: profileTrip)),
        ]),
      ]);
      addTearDown(router.dispose);
      await http.runWithClient(() async {
        await tester.pumpWidget(ProviderScope(
          overrides: [
            currentWorkspaceViewerProvider.overrideWith((ref) => ref.watch(viewer)),
            currentUserProvider.overrideWithValue(const User(id: profileViewer,
                appMetadata: {}, userMetadata: {}, aud: 'authenticated', createdAt: stamp)),
            workspaceCacheStoreProvider.overrideWithValue(server.cache),
            scheduleSetupStoreProvider.overrideWith((_) async => server.cache),
            scheduleClockProvider.overrideWithValue(() => server.now),
            tripListClockProvider.overrideWithValue(() => server.now),
            weatherNowProvider.overrideWithValue(server.now),
            weatherHttpClientProvider.overrideWithValue(server),
            notificationUnreadCountProvider.overrideWithValue(0),
            tripMetadataRepositoryProvider.overrideWithValue(
              TripMetadataRepository(client: sl<SupabaseClient>()),
            ),
          ],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: lightTheme,
            routerConfig: router,
          ),
        ));
        await tester.pumpAndSettle();
        final scope = ProviderScope.containerOf(tester.element(find.byType(TripListScreen)));
        await tester.tap(find.text(server.title));
        await tester.pumpAndSettle();
        await tester.tap(find.text('여행 관리'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '도쿄와 하코네 여행');
        await tester.ensureVisible(find.text('관리 완료'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('관리 완료'));
        await tester.pumpAndSettle();
        expect(server.writes, 1);
        if (away) {
          router.pop();
          await tester.pumpAndSettle();
        }
        if (switched) {
          scope.read(viewer.notifier).state =
              const WorkspaceViewerIdentity(userId: 'other', generation: 2);
          await tester.pumpAndSettle();
        }
        server.allow.complete(success);
        await tester.pumpAndSettle();
        expect(server.title, success ? '도쿄와 하코네 여행' : '도쿄 겨울 여행');
        if (!away) {
          router.pop();
          await tester.pumpAndSettle();
        }
        expect(find.byType(TripListScreen), findsOneWidget);
        expect(find.text(success && !switched ? '도쿄와 하코네 여행' : '도쿄 겨울 여행'), findsOneWidget);
        expect(find.textContaining('internal error'), findsNothing);
        expect(find.byType(SnackBar), switched ? findsNothing : findsOneWidget);
        if (!success) expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
      }, () => server);
    });
  }
}
