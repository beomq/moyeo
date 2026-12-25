import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_route_button.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Launcher extends UrlLauncherPlatform {
  _Launcher({required this.hasApp});
  final bool hasApp;
  final launches = <(Uri, PreferredLaunchMode)>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launches.add((Uri.parse(url), options.mode));
    return hasApp ||
        options.mode != PreferredLaunchMode.externalNonBrowserApplication;
  }
}

RouteStop _stop(int i, {bool placed = true}) => (
  title: '일정 $i',
  place:
      placed
          ? Place(
            id: 'p$i',
            tripId: 't',
            name: '장소 $i',
            address: '',
            lat: 37.0 + i / 100,
            lng: 127,
            category: '',
            memo: '',
            review: '',
            isWishlist: false,
          )
          : null,
);

Future<_Launcher> _pump(
  WidgetTester tester,
  List<RouteStop> stops, {
  bool hasApp = true,
}) async {
  final launcher = _Launcher(hasApp: hasApp);
  UrlLauncherPlatform.instance = launcher;
  await tester.pumpWidget(
    MaterialApp(
      theme: lightTheme,
      home: Scaffold(body: ScheduleRouteButton(stops: stops)),
    ),
  );
  return launcher;
}

Future<void> _tap(WidgetTester tester) async {
  await tester.tap(find.text('지도에서 경로 보기'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens the places in the order of the list', (tester) async {
    final launcher = await _pump(tester, [for (var i = 1; i <= 4; i++) _stop(i)]);
    await _tap(tester);
    final url = launcher.launches.single.$1;
    expect(url.queryParameters['origin'], '37.01,127.0');
    expect(url.queryParameters['waypoints'], '37.02,127.0|37.03,127.0');
    expect(url.queryParameters['destination'], '37.04,127.0');
    expect(tester.getSize(find.byType(OutlinedButton)).height, greaterThanOrEqualTo(44));
  });

  testWidgets('names a schedule without a place instead of dropping it', (
    tester,
  ) async {
    await _pump(tester, [_stop(1), _stop(2, placed: false)]);
    expect(find.textContaining('일정 2'), findsOneWidget);
  });

  testWidgets('a day without a place on the map has no button', (tester) async {
    await _pump(tester, [_stop(1, placed: false)]);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('twelve places open nothing and say the limit', (tester) async {
    final launcher = await _pump(tester, [for (var i = 1; i <= 12; i++) _stop(i)]);
    await _tap(tester);
    expect(launcher.launches, isEmpty);
    expect(find.textContaining('11곳까지'), findsOneWidget);
  });

  testWidgets('seven places without the app do not go to a browser', (
    tester,
  ) async {
    final launcher = await _pump(tester, [
      for (var i = 1; i <= 7; i++) _stop(i),
    ], hasApp: false);
    await _tap(tester);
    expect(launcher.launches.map((l) => l.$2), [
      PreferredLaunchMode.externalNonBrowserApplication,
    ]);
    expect(find.textContaining('5곳까지만'), findsOneWidget);
  });

  testWidgets('three places without the app open in the browser', (tester) async {
    final launcher = await _pump(tester, [
      for (var i = 1; i <= 3; i++) _stop(i),
    ], hasApp: false);
    await _tap(tester);
    expect(launcher.launches.last.$2, PreferredLaunchMode.externalApplication);
    expect(find.byType(SnackBar), findsNothing);
  });
}
