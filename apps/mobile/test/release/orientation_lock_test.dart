import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('iPhone defaults to portrait and iPad supports resizable scenes', () {
    // Given
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

    // When
    final phone = _arrayFor(infoPlist, 'UISupportedInterfaceOrientations');
    final ipad = _arrayFor(infoPlist, 'UISupportedInterfaceOrientations~ipad');

    // Then
    expect(phone, ['UIInterfaceOrientationPortrait']);
    expect(
      ipad,
      unorderedEquals([
        'UIInterfaceOrientationPortrait',
        'UIInterfaceOrientationPortraitUpsideDown',
        'UIInterfaceOrientationLandscapeLeft',
        'UIInterfaceOrientationLandscapeRight',
      ]),
    );
  });

  test('Duo is not forced into a fixed compatibility window', () {
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

    expect(infoPlist, isNot(contains('<key>UIRequiresFullScreen</key>')));
  });

  test('Android locks the launcher activity to portrait', () {
    // Given
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    // Then
    expect(manifest, contains('android:screenOrientation="portrait"'));
  });

  test('Dart only forces portrait on Android', () {
    // Given
    final entrypoint = File('lib/main.dart').readAsStringSync();

    // Then
    expect(
      entrypoint,
      matches(
        RegExp(
          r'if \(defaultTargetPlatform == TargetPlatform.android\) \{\s*'
          r'await SystemChrome.setPreferredOrientations',
        ),
      ),
    );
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
