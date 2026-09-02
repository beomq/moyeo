import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyeo/core/theme/theme_mode_provider.dart';

void main() {
  test('startup theme is applied synchronously without a second frame', () {
    // Given a mode already resolved before runApp
    final notifier = ThemeModeNotifier(initialMode: ThemeMode.dark);
    final observed = <ThemeMode>[notifier.state];
    notifier.addListener(observed.add, fireImmediately: false);

    // Then no asynchronous load overwrites it
    expect(observed, [ThemeMode.dark]);
    expect(notifier.state, ThemeMode.dark);
  });

  test('defaults to following the system appearance', () {
    // A device with no stored preference must inherit the OS appearance so the
    // first Flutter frame matches the native launch screen.
    final notifier = ThemeModeNotifier();

    expect(notifier.state, ThemeMode.system);
  });
}
