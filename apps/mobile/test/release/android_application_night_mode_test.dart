import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android 12 synchronizes the app night mode before its next splash', () {
    // Given
    final activity =
        File(
          'android/app/src/main/kotlin/com/beomseok/moyeo/MainActivity.kt',
        ).readAsStringSync();

    // Then
    expect(activity, contains('MethodChannel'));
    expect(activity, contains('UiModeManager'));
    expect(activity, contains('Build.VERSION_CODES.S'));
    expect(activity, contains('setApplicationNightMode'));
    expect(activity, contains('MODE_NIGHT_NO'));
    expect(activity, contains('MODE_NIGHT_YES'));
    expect(activity, contains('MODE_NIGHT_AUTO'));
  });
}
