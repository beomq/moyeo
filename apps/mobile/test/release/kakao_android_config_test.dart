import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android routes SDK account callbacks to the SDK activity', () {
    // Given the application manifest merged with Kakao SDK 1.9.5.
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    final callbackActivity = RegExp(
      r'<activity\s+android:name="com\.kakao\.sdk\.flutter\.AuthCodeCustomTabsActivity"[\s\S]*?</activity>',
    ).firstMatch(manifest)?.group(0);

    // Then the native SDK receives its oauth callback, not the app router.
    expect(callbackActivity, isNotNull);
    expect(callbackActivity, contains('android.intent.action.VIEW'));
    expect(callbackActivity, contains('android.intent.category.BROWSABLE'));
    expect(callbackActivity, contains(r'android:scheme="${kakaoUrlScheme}"'));
    expect(callbackActivity, contains('android:host="oauth"'));
  });
}
