import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native launch screen keeps branding mode-neutral', () {
    // Native launch cannot read a Flutter preference on iOS or Android 11 and
    // lower, so it uses stable branding without theme-specific copy.
    final storyboard =
        File(
          'ios/Runner/Base.lproj/LaunchScreen.storyboard',
        ).readAsStringSync();

    expect(storyboard, contains('moyeo_wordmark.png'));
    expect(storyboard, isNot(contains('Moyeo-Launch-Tagline')));
    expect(storyboard, isNot(contains('name="LaunchText"')));
  });

  test('Flutter does not render a second splash after native launch', () {
    final router = File('lib/app/app_router.dart').readAsStringSync();

    expect(router, isNot(contains('SplashScreen(')));
    expect(router, isNot(contains('splashReady')));
  });
}
