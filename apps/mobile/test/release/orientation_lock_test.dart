import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('iOS ships portrait only on both idioms', () {
    // Given
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

    // When
    final phone = _arrayFor(infoPlist, 'UISupportedInterfaceOrientations');
    final ipad = _arrayFor(infoPlist, 'UISupportedInterfaceOrientations~ipad');

    // Then
    expect(phone, ['UIInterfaceOrientationPortrait']);
    expect(ipad, ['UIInterfaceOrientationPortrait']);
  });

  test('iPad opts out of multitasking so portrait-only is accepted', () {
    // App Store review rejects an iPad app that drops landscape while still
    // advertising Slide Over and Split View support.
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

    expect(infoPlist, contains('<key>UIRequiresFullScreen</key>'));
  });

  test('Android locks the launcher activity to portrait', () {
    // Given
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    // Then
    expect(manifest, contains('android:screenOrientation="portrait"'));
  });

  test('Dart entrypoint locks rotation at startup', () {
    // Given
    final entrypoint = File('lib/main.dart').readAsStringSync();

    // Then
    expect(entrypoint, contains('SystemChrome.setPreferredOrientations'));
    expect(entrypoint, contains('DeviceOrientation.portraitUp'));
  });
}

List<String> _arrayFor(String plist, String key) {
  final keyMarker = '<key>$key</key>';
  final keyStart = plist.indexOf(keyMarker);
  expect(keyStart, isNot(-1), reason: 'missing $key');

  final arrayStart = plist.indexOf('<array>', keyStart);
  final arrayEnd = plist.indexOf('</array>', arrayStart);
  final body = plist.substring(arrayStart + '<array>'.length, arrayEnd);

  return RegExp(
    r'<string>([^<]+)</string>',
  ).allMatches(body).map((match) => match.group(1)!).toList();
}
