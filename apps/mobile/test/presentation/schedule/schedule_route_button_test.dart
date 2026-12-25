import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/app_theme.dart';
import 'package:moyeo/data/models/trip_models.dart';
import 'package:moyeo/presentation/schedule/widgets/schedule_route_button.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Answers as each platform's url_launcher does. On Android the two external
/// modes are the same, a browser takes the link when the Maps app is missing,
/// and with nothing to take it the call throws instead of answering false.
class _Launcher extends UrlLauncherPlatform {
  _Launcher({required this.hasApp, this.hasBrowser = true});
  final bool hasApp;
  final bool hasBrowser;
  final launches = <(Uri, PreferredLaunchMode)>[];

  bool get _android => defaultTargetPlatform == TargetPlatform.android;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async =>
      url.startsWith('google.navigation:') ? _android && hasApp : hasBrowser;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    if (!_android &&
        !hasApp &&
        options.mode == PreferredLaunchMode.externalNonBrowserApplication) {
      return false;
    }
    if (!hasApp && !hasBrowser) {
      throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
    }
    launches.add((Uri.parse(url), options.mode));
    return true;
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
  bool hasBrowser = true,
}) async {
  final launcher = _Launcher(hasApp: hasApp, hasBrowser: hasBrowser);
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

  final both = TargetPlatformVariant({TargetPlatform.android, TargetPlatform.iOS});

  testWidgets('seven places without the app open nothing and say why', (
    tester,
  ) async {
    final launcher = await _pump(tester, [
      for (var i = 1; i <= 7; i++) _stop(i),
    ], hasApp: false);
    await _tap(tester);
    expect(launcher.launches, isEmpty);
    expect(find.textContaining('5곳까지만'), findsOneWidget);
  }, variant: both);

  testWidgets('seven places with the app open', (tester) async {
    final launcher = await _pump(tester, [for (var i = 1; i <= 7; i++) _stop(i)]);
    await _tap(tester);
    expect(launcher.launches, hasLength(1));
    expect(find.byType(SnackBar), findsNothing);
  }, variant: both);

  testWidgets('three places without the app open in the browser', (tester) async {
    final launcher = await _pump(tester, [
      for (var i = 1; i <= 3; i++) _stop(i),
    ], hasApp: false);
    await _tap(tester);
    expect(launcher.launches.single.$2, PreferredLaunchMode.externalApplication);
    expect(find.byType(SnackBar), findsNothing);
  }, variant: both);

  testWidgets('nothing that could open it ends in a sentence, not an error', (
    tester,
  ) async {
    await _pump(tester, [
      for (var i = 1; i <= 3; i++) _stop(i),
    ], hasApp: false, hasBrowser: false);
    await _tap(tester);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('지도를 열지 못했어요'), findsOneWidget);
  }, variant: both);
}
