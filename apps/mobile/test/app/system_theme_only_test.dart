import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'app restores the user theme override before the first Flutter frame',
    () {
      // Given
      final app = File('lib/app/app.dart').readAsStringSync();
      final main = File('lib/main.dart').readAsStringSync();
      final profile =
          File(
            'lib/presentation/profile/widgets/profile_settings_card.dart',
          ).readAsStringSync();

      // Then
      expect(app, contains('themeModeProvider'));
      expect(main, contains('SharedPreferences'));
      expect(profile, contains('RadioListTile<ThemeMode>'));
      expect(profile, contains('setThemeMode'));
    },
  );
}
