import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/core/util/result.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/data/providers/auth_provider.dart';
import 'package:moyeo/data/providers/trip_provider.dart';
import 'package:moyeo/data/repositories/trip_repository.dart';
import 'package:moyeo/presentation/notification/viewmodels/notification_viewmodel.dart';
import 'package:moyeo/presentation/profile/screens/profile_screen.dart';
import 'package:moyeo/presentation/profile/viewmodels/my_page_stats_viewmodel.dart';
import 'package:moyeo/presentation/trip_list/screens/trip_list_screen.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_state.dart';
import 'package:moyeo/presentation/trip_list/viewmodels/trip_list_viewmodel.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../support/flutter_sdk.dart';
import 'profile_projection_fixture.dart';

class _Trips extends TripListViewModel {
  void showUpcoming() {
    const upcoming = Trip(
      id: 'future',
      title: '예정 여행',
      startDate: '2026-12-24',
      endDate: '2026-12-25',
      description: '',
      baseCurrency: 'KRW',
    );
    state = const TripListState.success([upcoming], upcoming, [], [], []);
  }

  @override
  Future<Result<List<TripMember>, Exception>> loadTripMembers(String tripId) async =>
      const Result.success([]);

  @override
  TripListState build() {
    final trips = List.generate(20, (index) => Trip(
      id: '$index',
      title: '동명 여행',
      startDate: '2020-01-01',
      endDate: '2099-01-01',
      description: '',
      baseCurrency: 'KRW',
    ));
    return TripListState.success(trips, trips.first, [], [], [],
        ongoingList: trips.sublist(1));
  }
}

const _capture = String.fromEnvironment('PROFILE_CAPTURE');
const _root = Key('profile-capture');

Future<void> _snap(WidgetTester tester, String name) async {
  if (_capture.isEmpty) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_root));
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_capture-$name.png').writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  setUpAll(() async {
    final suit = FontLoader('SUIT');
    for (final weight in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      suit.addFont(rootBundle.load('assets/fonts/SUIT-$weight.ttf'));
    }
    await suit.load();
    await (FontLoader('MaterialIcons')..addFont(Future.value(
      ByteData.sublistView(File(materialIconsFontPath).readAsBytesSync()),
    ))).load();
  });
  for (final cold in [true, false]) {
    testWidgets(cold ? 'cold list defers profile and stats' :
        'same-names: 20 ongoing trips use the representative badge', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final paths = <String>[];
      final generation = StateProvider((ref) => 1);
      var displayName = '여행자';
      final trips = _Trips();
      const profile = '/rest/v1/profiles';
      const stats = '/rest/v1/rpc/my_travel_stats_page';
      late SupabaseClient client;
      await tester.runAsync(() async {
        client = SupabaseClient('http://test.invalid', 'test-key',
        accessToken: () async => 'test-token',
        httpClient: MockClient((request) async {
          paths.add(request.url.path);
          final response = switch (request.url.path) {
            profile => {'id': me, 'name': displayName, 'email': 'demo@example.invalid',
              'created_at': '2026-01-01', 'base_currency': 'KRW'},
            stats => {'viewer_id': me, 'rows': List.generate(20, (i) => row(i+1)), 'next': null},
            _ => fail('Unexpected request: ${request.url.path}'),
          };
          return http.Response.bytes(utf8.encode(jsonEncode(response)), 200,
            request: request,
            headers: {'content-type': 'application/json; charset=utf-8'});
        }),
        );
      });
      addTearDown(client.dispose);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWithValue(const User(
            id: me, appMetadata: {}, userMetadata: {}, aud: 'authenticated',
            createdAt: '2026-01-01',
          )),
          currentWorkspaceViewerProvider.overrideWith((ref) =>
            WorkspaceViewerIdentity(userId: me, generation: ref.watch(generation))),
          tripListViewModelProvider.overrideWith(() => trips),
          tripListClockProvider.overrideWithValue(() => DateTime(2026, 12, 21)),
          tripRepositoryProvider.overrideWithValue(TripRepository(client: client)),
          profileStatsClientProvider.overrideWithValue(client),
          notificationUnreadCountProvider.overrideWithValue(3),
        ],
        child: RepaintBoundary(key: _root, child: MaterialApp(
          debugShowCheckedModeBanner: false, theme: cold ? lightTheme : darkTheme,
          home: cold ? const TripListScreen() : const ProfileScreen())),
      ));
      await tester.pumpAndSettle();
      if (cold) {
        await _snap(tester, 'cold');
        expect(find.text('3'), findsOneWidget);
        expect(paths, isEmpty);
        expect(find.byType(ProfileScreen, skipOffstage: false), findsNothing);
        await tester.tap(find.text('마이페이지'));
        await tester.pumpAndSettle();
      }
      final mode = cold ? 'light' : 'dark';
      await _snap(tester, mode);
      expect(find.text('진행 중인 여행 보유'), findsOneWidget);
      expect(paths, [profile, stats]);
      final container = ProviderScope.containerOf(tester.element(find.byType(ProfileScreen)));
      final projection = container.read(myPageStatsProvider);
      expect(projection.totalTrips, 20);
      expect(projection.categorySpending['식비'], 2500);
      expect(projection.tripMapRegions.single.visitCount, 20);
      expect(find.text('동행'), findsNWidgets(2));
      expect(find.text('20회'), findsNWidgets(2));
      trips.showUpcoming();
      await tester.pumpAndSettle();
      expect(find.text('D-3 활성 여행 보유'), findsOneWidget);
      expect(paths, [profile, stats]);
      await tester.ensureVisible(find.text('동행').last);
      await tester.pumpAndSettle();
      await _snap(tester, '$mode-companions');
      if (cold) {
        final card = tester.state(find.byType(ProfileScreen));
        final input = tester.widget<TextField>(find.byType(TextField));
        input.controller!.text = '미저장';
        await tester.tap(find.text('여행'));
        await tester.pumpAndSettle();
        container.invalidate(myPageStatsProvider);
        await tester.pumpAndSettle();
        expect(paths, [profile, stats]);
        await tester.tap(find.text('마이페이지'));
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(ProfileScreen)), same(card));
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '미저장');
        expect(paths, [profile, stats, profile, stats]);
        await tester.tap(find.text('여행'));
        await tester.pumpAndSettle();
        displayName = '재로그인';
        container.read(generation.notifier).state++;
        await tester.pumpAndSettle();
        expect(find.text('미저장', skipOffstage: false), findsNothing);
        expect(find.text('여행자', skipOffstage: false), findsNothing);
        expect(paths, [profile, stats, profile, stats]);
        await tester.tap(find.text('마이페이지'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '재로그인');
        expect(paths, [profile, stats, profile, stats, profile, stats]);
        await _snap(tester, 'reauth');
      }
    });
  }
}
