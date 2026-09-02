import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('iOS launch screen is fixed neutral branding without copy', () {
    // Given
    final storyboard =
        File(
          'ios/Runner/Base.lproj/LaunchScreen.storyboard',
        ).readAsStringSync();
    final colors =
        jsonDecode(
              File(
                'ios/Runner/Assets.xcassets/LaunchBackground.colorset/Contents.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;

    // Then
    expect(storyboard, isNot(contains('Moyeo-Launch-Tagline')));
    expect((colors['colors'] as List<dynamic>).length, 1);
  });

  test(
    'pre-Android 12 splash is neutral while API 31 follows app night mode',
    () {
      // Given
      final base =
          File('android/app/src/main/res/values/colors.xml').readAsStringSync();
      final baseNight =
          File(
            'android/app/src/main/res/values-night/colors.xml',
          ).readAsStringSync();

      // Then
      expect(base, contains('#0D0D0F'));
      expect(baseNight, contains('#0D0D0F'));
      expect(
        File('android/app/src/main/res/values-v31/colors.xml').existsSync(),
        isTrue,
      );
      expect(
        File(
          'android/app/src/main/res/values-night-v31/colors.xml',
        ).existsSync(),
        isTrue,
      );
    },
  );
}
