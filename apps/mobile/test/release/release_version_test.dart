import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mobile release uses the next immutable store build number', () {
    // Given
    final pubspec = File('pubspec.yaml').readAsStringSync();

    // When
    final versionLine = pubspec
        .split('\n')
        .firstWhere((line) => line.startsWith('version:'));

    // Then
    expect(versionLine.trim(), 'version: 1.0.5+14');
  });
}
