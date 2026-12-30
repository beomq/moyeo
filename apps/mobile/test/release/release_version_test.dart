import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('mobile release uses the next immutable store build number', () {
    // Keep the independent release pin in sync with the manifest and tag.
    final expected =
        File('test/release/expected_version.txt').readAsStringSync();
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = expected.trim();
    expect(expected, '$version\n');
    expect(version, matches(RegExp(r'^\d+\.\d+\.\d+\+[1-9]\d*$')));
    final versionLines = pubspec
        .split('\n')
        .where((line) => line.startsWith('version:'));
    expect(versionLines, ['version: $version']);
  });
}
