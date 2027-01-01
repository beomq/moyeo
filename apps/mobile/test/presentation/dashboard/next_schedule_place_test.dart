import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moyeo/presentation/workspace/screens/trip_workspace_screen.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../../tool/profile_support/fixture.dart';
import '../../support/golden_fonts.dart';
import 'home_phase_fixture.dart';

class _Maps extends UrlLauncherPlatform {
  final opened = <Uri>[];
  Completer<void>? hold;
  bool refuses = false;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => !refuses;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(Uri.parse(url));
    await hold?.future;
    return !refuses;
  }
}

class _Router extends Fake implements GoRouter {
  final routes = <String>[];
  final closed = Completer<void>();

  @override
  Future<T?> push<T extends Object?>(String location, {Object? extra}) async {
    routes.add(location);
    await closed.future;
    return null;
  }
}

Future<(_Maps, _Router)> _open(
  WidgetTester tester,
  HomeServer server, {
  String? place = 'cafe',
  String role = 'owner',
}) async {
  final previous = UrlLauncherPlatform.instance;
  addTearDown(() => UrlLauncherPlatform.instance = previous);
  final maps = _Maps();
  UrlLauncherPlatform.instance = maps;
  final router = _Router();
  server
    ..role = role
    ..schedules = [visit(1, '18:30', '커피 마시기', place: place)];
  await openHome(
    tester,
    server,
    home: InheritedGoRouter(
      goRouter: router,
      child: const TripWorkspaceScreen(tripId: profileTrip),
    ),
  );
  return (maps, router);
}

void main() {
  setUpAll(loadGoldenFonts);

  for (final role in ['owner', 'viewer']) {
    homeTest('$role: 다음 일정의 장소를 보고 그곳까지의 길을 한 번만 연다', (tester, server) async {
      final semantics = tester.ensureSemantics();
      final (maps, _) = await _open(tester, server, role: role);
      expect(find.text('아침 식사'), findsOneWidget);
      expect(find.text('도쿄 다이토구 우에노 7-1'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('아침 식사 길찾기')),
        isSemantics(isButton: true, hasTapAction: true),
      );

      maps.hold = Completer();
      await tester.tap(find.text('길찾기'));
      await tester.tap(find.text('길찾기'));
      maps.hold!.complete();
      await tester.pumpAndSettle();
      final url = maps.opened.single;
      expect(url.queryParameters['destination'], '35.7,139.7');
      // 떠나는 곳을 적지 않아야 지금 있는 자리에서 가는 길이 나온다.
      expect(url.queryParameters, isNot(contains('origin')));
      semantics.dispose();
    });
  }

  homeTest('지도를 열지 못하면 알리고 다시 누를 수 있다', (tester, server) async {
    final (maps, _) = await _open(tester, server);
    maps.refuses = true;
    await tester.tap(find.text('길찾기'));
    await tester.pumpAndSettle();
    expect(find.text('지도를 열지 못했어요.'), findsOneWidget);
    maps
      ..refuses = false
      ..opened.clear();
    await tester.tap(find.text('길찾기'));
    await tester.pumpAndSettle();
    expect(maps.opened, hasLength(1));
  });

  homeTest('다음 일정을 연달아 눌러도 상세는 한 번만 열린다', (tester, server) async {
    final (_, router) = await _open(tester, server);
    await tester.tap(find.text('커피 마시기'));
    await tester.tap(find.text('커피 마시기'));
    await tester.pumpAndSettle();
    expect(router.routes, ['/trips/$profileTrip/schedule/visit-1']);
    router.closed.complete();
  });

  homeTest('장소가 없는 일정에는 길찾기가 없다', (tester, server) async {
    await _open(tester, server, place: null);
    expect(find.text('커피 마시기'), findsOneWidget);
    expect(find.text('길찾기'), findsNothing);
  });
}
