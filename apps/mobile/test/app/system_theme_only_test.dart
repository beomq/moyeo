import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('app appearance is controlled only by the operating system', () {
    // Given
    final app = File('lib/app/app.dart').readAsStringSync();
    final main = File('lib/main.dart').readAsStringSync();
    final profile =
        File(
          'lib/presentation/profile/widgets/profile_settings_card.dart',
        ).readAsStringSync();

    // Then
    expect(app, contains('themeMode: ThemeMode.system'));
    expect(app, isNot(contains('themeModeProvider')));
    expect(main, isNot(contains('SharedPreferences')));
    expect(profile, isNot(contains('RadioListTile<ThemeMode>')));
    expect(profile, isNot(contains('setThemeMode')));
  });
}
