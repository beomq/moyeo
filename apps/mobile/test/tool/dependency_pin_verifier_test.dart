import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('dependency pin verifier accepts exact direct and dev pins', () async {
    final temporary = await Directory.systemTemp.createTemp('moyeo-deps-red-');
    addTearDown(() => temporary.delete(recursive: true));
    final pubspec = File('${temporary.path}/pubspec.yaml')
      ..writeAsStringSync('''
dependencies:
  sign_in_with_apple: 7.0.1
  crypto: 3.0.7
dev_dependencies:
  fake_async: 1.3.3
''');
    final lock = File('${temporary.path}/pubspec.lock')..writeAsStringSync('''
packages:
  crypto:
    dependency: "direct main"
    version: "3.0.7"
  fake_async:
    dependency: "direct dev"
    version: "1.3.3"
  sign_in_with_apple:
    dependency: "direct main"
    version: "7.0.1"
''');

    final result = await Process.run(
      File('.fvm/flutter_sdk/bin/dart').absolute.path,
      <String>[
        'tool/verify_dependency_pins.dart',
        '--pubspec',
        pubspec.path,
        '--lock',
        lock.path,
        '--expect',
        'sign_in_with_apple=7.0.1',
        '--expect',
        'crypto=3.0.7',
        '--expect-dev',
        'fake_async=1.3.3',
      ],
    );

    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stdout, isEmpty);
    expect(result.stderr, isEmpty);
  });

  test(
    'dependency pin verifier rejects section and lock-resolution drift',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-deps-bad-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final pubspec = File('${temporary.path}/pubspec.yaml')
        ..writeAsStringSync('''
dependencies:
  sign_in_with_apple: 7.0.1
  crypto: 3.0.7
  fake_async: 1.3.3
dev_dependencies:
''');
      final lock = File('${temporary.path}/pubspec.lock')..writeAsStringSync('''
packages:
  crypto:
    dependency: "direct main"
    version: "3.0.7"
  fake_async:
    dependency: "direct main"
    version: "1.3.3"
  sign_in_with_apple:
    dependency: "direct main"
    version: "7.0.1"
''');
      final result = await Process.run(
        File('.fvm/flutter_sdk/bin/dart').absolute.path,
        <String>[
          'tool/verify_dependency_pins.dart',
          '--pubspec',
          pubspec.path,
          '--lock',
          lock.path,
          '--expect',
          'sign_in_with_apple=7.0.1',
          '--expect',
          'crypto=3.0.7',
          '--expect-dev',
          'fake_async=1.3.3',
        ],
      );
      expect(result.exitCode, 65);
      expect(result.stdout, isEmpty);
    },
  );
}
