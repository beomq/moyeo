import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('native launch screen includes the branded tagline', () {
    // The native launch screen is the only splash. It must contain the same
    // branded context users previously saw on the removed Flutter splash.
    final storyboard =
        File('ios/Runner/Base.lproj/LaunchScreen.storyboard').readAsStringSync();

    expect(storyboard, contains('메이트와 함께하는 스마트한 여행'));
    expect(storyboard, contains('name="LaunchText"'));
  });

  test('Flutter does not render a second splash after native launch', () {
    final router = File('lib/app/app_router.dart').readAsStringSync();

    expect(router, isNot(contains('SplashScreen(')));
    expect(router, isNot(contains('splashReady')));
  });
}
