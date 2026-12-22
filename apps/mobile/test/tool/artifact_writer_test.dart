import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/flutter_sdk.dart';

void main() {
  test(
    'artifact writer commits a successful child payload atomically and privately',
    () async {
      final temporary = await _temporary('moyeo-writer-success-');
      addTearDown(() => temporary.delete(recursive: true));
      final child = _child(
        temporary,
        "import 'dart:io'; void main() => stdout.write('ok');",
      );

      final result = await _runWriter(temporary, <String>[
        '--relative-path',
        'output.txt',
        '--mode',
        'exact-private',
        '--',
        _dart,
        child.path,
      ]);

      final output = File('${temporary.path}/output.txt');
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(output.readAsStringSync(), 'ok');
      expect(output.statSync().mode & 0x1ff, 0x180);
    },
  );

  test(
    'artifact writer preserves destination and child exits 1, 2, and 64',
    () async {
      for (final exitCode in <int>[1, 2, 64]) {
        final temporary = await _temporary('moyeo-writer-exit-$exitCode-');
        addTearDown(() => temporary.delete(recursive: true));
        final destination = File('${temporary.path}/preserved.txt')
          ..writeAsStringSync('baseline');
        final child = _child(
          temporary,
          "import 'dart:io'; void main() { stdout.write('success-looking'); exit($exitCode); }",
        );
        final result = await _runWriter(temporary, <String>[
          '--relative-path',
          'preserved.txt',
          '--mode',
          'exact-private',
          '--',
          _dart,
          child.path,
        ]);
        expect(result.exitCode, exitCode);
        expect(destination.readAsStringSync(), 'baseline');
        expect(result.stdout, contains('success-looking'));
      }
    },
  );

  test(
    'artifact writer overwrites a regular destination only after child success',
    () async {
      final temporary = await _temporary('moyeo-writer-overwrite-');
      addTearDown(() => temporary.delete(recursive: true));
      final destination = File('${temporary.path}/existing.txt')
        ..writeAsStringSync('baseline');
      final child = _child(
        temporary,
        "import 'dart:io'; void main() => stdout.write('replacement');",
      );

      final result = await _runWriter(temporary, <String>[
        '--relative-path',
        'existing.txt',
        '--mode',
        'exact-private',
        '--',
        _dart,
        child.path,
      ]);

      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(destination.readAsStringSync(), 'replacement');
      expect(destination.statSync().mode & 0x1ff, 0x180);
    },
  );

  test(
    'artifact writer maps spawn failure, signals, and no-shell arguments safely',
    () async {
      final temporary = await _temporary('moyeo-writer-process-');
      addTearDown(() => temporary.delete(recursive: true));
      final spawnFailure = await _runWriter(temporary, <String>[
        '--relative-path',
        'missing.txt',
        '--mode',
        'redacted',
        '--',
        '${temporary.path}/not-a-program',
      ]);
      expect(spawnFailure.exitCode, 127);
      expect(File('${temporary.path}/missing.txt').existsSync(), isFalse);

      if (!Platform.isWindows) {
        final signalled = await _runWriter(temporary, <String>[
          '--relative-path',
          'signal.txt',
          '--mode',
          'exact-private',
          '--',
          '/bin/sh',
          '-c',
          r'kill -TERM $$',
        ]);
        expect(signalled.exitCode, 143);
        expect(File('${temporary.path}/signal.txt').existsSync(), isFalse);
      }

      final argumentChild = _child(
        temporary,
        "import 'dart:io'; void main(List<String> args) => stdout.write(args.single);",
      );
      final literal = await _runWriter(temporary, <String>[
        '--relative-path',
        'literal.txt',
        '--mode',
        'exact-private',
        '--',
        _dart,
        argumentChild.path,
        r'$NOT_EXPANDED',
      ]);
      expect(
        literal.exitCode,
        0,
        reason: '${literal.stdout}\n${literal.stderr}',
      );
      expect(
        File('${temporary.path}/literal.txt').readAsStringSync(),
        r'$NOT_EXPANDED',
      );
    },
  );

  test(
    'artifact writer redacts failure diagnostics and rejects symlink roots',
    () async {
      final temporary = await _temporary('moyeo-writer-redaction-');
      addTearDown(() => temporary.delete(recursive: true));
      final child = _child(
        temporary,
        "import 'dart:io'; void main() { stderr.write('API_KEY=do-not-leak'); exit(64); }",
      );
      final redacted = await _runWriter(temporary, <String>[
        '--relative-path',
        'redacted.txt',
        '--mode',
        'redacted',
        '--',
        _dart,
        child.path,
      ]);
      expect(redacted.exitCode, 64);
      expect(redacted.stderr, isNot(contains('do-not-leak')));
      expect(File('${temporary.path}/redacted.txt').existsSync(), isFalse);

      final link = Link('${temporary.path}/attempt-link')
        ..createSync(temporary.path);
      final linked = await Process.run(_dart, <String>[
        'tool/artifact_writer.dart',
        '--attempt-root',
        link.path,
        '--relative-path',
        'never.txt',
        '--mode',
        'exact-private',
        '--exec',
        '--',
        '/bin/echo',
        'never',
      ]);
      expect(linked.exitCode, 64);

      final linkedParentTarget = Directory('${temporary.path}/parent-target')
        ..createSync();
      final nestedAttempt = Directory('${linkedParentTarget.path}/attempt')
        ..createSync();
      final linkedParent = Link('${temporary.path}/parent-link')
        ..createSync(linkedParentTarget.path);
      final intermediateLinked = await Process.run(_dart, <String>[
        'tool/artifact_writer.dart',
        '--attempt-root',
        '${linkedParent.path}/${nestedAttempt.uri.pathSegments.last}',
        '--relative-path',
        'never.txt',
        '--mode',
        'exact-private',
        '--exec',
        '--',
        '/bin/echo',
        'never',
      ]);
      expect(intermediateLinked.exitCode, 64);
    },
  );

  test(
    'artifact writer redacts successful output and rejects symlink parents',
    () async {
      final temporary = await _temporary('moyeo-writer-output-redaction-');
      addTearDown(() => temporary.delete(recursive: true));
      final secretChild = _child(
        temporary,
        "import 'dart:io'; void main() => stdout.write(r'{\"access_token\":\"do-not-store\"}');",
      );
      final redacted = await _runWriter(temporary, <String>[
        '--relative-path',
        'public.json',
        '--mode',
        'redacted',
        '--',
        _dart,
        secretChild.path,
      ]);
      expect(
        redacted.exitCode,
        0,
        reason: '${redacted.stdout}\n${redacted.stderr}',
      );
      final artifact = File('${temporary.path}/public.json').readAsStringSync();
      expect(artifact, isNot(contains('do-not-store')));
      expect(artifact, contains('[REDACTED]'));

      final queryChild = _child(
        temporary,
        "import 'dart:io'; void main() => stdout.write('https://example.test/callback?access_token=do-not-store&safe=1');",
      );
      final queryRedacted = await _runWriter(temporary, <String>[
        '--relative-path',
        'query.txt',
        '--mode',
        'redacted',
        '--',
        _dart,
        queryChild.path,
      ]);
      expect(
        queryRedacted.exitCode,
        0,
        reason: '${queryRedacted.stdout}\n${queryRedacted.stderr}',
      );
      final queryArtifact =
          File('${temporary.path}/query.txt').readAsStringSync();
      expect(queryArtifact, isNot(contains('do-not-store')));
      expect(queryArtifact, contains('safe=1'));

      final outside = await _temporary('moyeo-writer-outside-');
      addTearDown(() => outside.delete(recursive: true));
      final parentLink = Link('${temporary.path}/linked-parent')
        ..createSync(outside.path);
      final blocked = await _runWriter(temporary, <String>[
        '--relative-path',
        'linked-parent/never.txt',
        '--mode',
        'exact-private',
        '--',
        '/bin/echo',
        'never',
      ]);
      expect(parentLink.existsSync(), isTrue);
      expect(blocked.exitCode, 64);
      expect(File('${outside.path}/never.txt').existsSync(), isFalse);
    },
  );

  test(
    'artifact writer preserves exact leading bytes in exact-private mode',
    () async {
      final temporary = await _temporary('moyeo-writer-exact-leading-');
      addTearDown(() => temporary.delete(recursive: true));
      final child = _child(
        temporary,
        r'''import 'dart:io'; void main() => stdout.write('\n{"ok":true}\n');''',
      );
      final result = await _runWriter(temporary, <String>[
        '--relative-path',
        'exact.json',
        '--mode',
        'exact-private',
        '--',
        _dart,
        child.path,
      ]);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(
        File('${temporary.path}/exact.json').readAsStringSync(),
        '\n{"ok":true}\n',
      );
    },
  );

  test('exact-private preserves the legacy wrapper leading LF', () async {
    final temporary = await _temporary('moyeo-writer-legacy-wrapper-');
    addTearDown(() => temporary.delete(recursive: true));
    final producer = _child(
      temporary,
      '''void main() => print('{"ok":true}');''',
    );
    final wrapper = [
      '-c',
      r'''printf '\n' && exec "$@"''',
      'legacy-wrapper',
      _dart,
      producer.path,
    ];
    final expected = '\n{"ok":true}\n'.codeUnits;
    final raw = await Process.run('/bin/sh', wrapper, stdoutEncoding: null);
    expect(raw.exitCode, 0, reason: '${raw.stderr}');
    expect(raw.stdout, expected);

    final result = await _runWriter(temporary, [
      '--relative-path',
      'legacy.json',
      '--mode',
      'exact-private',
      '--',
      '/bin/sh',
      ...wrapper,
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(File('${temporary.path}/legacy.json').readAsBytesSync(), expected);
  });

  test(
    'artifact writer requires a real Git mobile root and direct Dart preserves canonical bytes',
    () async {
      final temporary = await _temporary('moyeo-writer-canonical-root-');
      addTearDown(() => temporary.delete(recursive: true));
      final fakeMobile = Directory('${temporary.path}/fake/apps/mobile')
        ..createSync(recursive: true);
      File('${fakeMobile.path}/pubspec.yaml').writeAsStringSync('name: fake\n');
      final fakeAttempt = Directory('${temporary.path}/attempt')..createSync();
      final rejected = await Process.run(_dart, <String>[
        '${Directory.current.path}/tool/artifact_writer.dart',
        '--attempt-root',
        fakeAttempt.path,
        '--relative-path',
        'never.txt',
        '--mode',
        'exact-private',
        '--exec',
        '--',
        '/bin/echo',
        'never',
      ], workingDirectory: fakeMobile.path);
      expect(rejected.exitCode, 64);
      expect(File('${fakeAttempt.path}/never.txt').existsSync(), isFalse);

      final child = _child(
        temporary,
        "import 'dart:io'; void main() => stdout.write('{\\\"ok\\\":true}\\n');",
      );
      final direct = await Process.run(_dart, <String>[
        child.path,
      ], stdoutEncoding: null);
      final wrapped = await Process.run('fvm', <String>[
        'dart',
        child.path,
      ], stdoutEncoding: null);
      expect(direct.exitCode, 0, reason: '${direct.stdout}\n${direct.stderr}');
      expect(
        wrapped.exitCode,
        0,
        reason: '${wrapped.stdout}\n${wrapped.stderr}',
      );
      expect(direct.stdout, _canonical);
      expect(wrapped.stdout, _canonical);

      final exact = await _runWriter(temporary, <String>[
        '--relative-path',
        'direct.json',
        '--mode',
        'exact-private',
        '--',
        _dart,
        child.path,
      ]);
      expect(exact.exitCode, 0, reason: '${exact.stdout}\n${exact.stderr}');
      expect(
        File('${temporary.path}/direct.json').readAsBytesSync(),
        _canonical,
      );

      final viaFvm = await _runWriter(temporary, <String>[
        '--relative-path',
        'wrapped.json',
        '--mode',
        'exact-private',
        '--',
        'fvm',
        'dart',
        child.path,
      ]);
      expect(viaFvm.exitCode, 0, reason: '${viaFvm.stdout}\n${viaFvm.stderr}');
      expect(
        File('${temporary.path}/wrapped.json').readAsBytesSync(),
        _canonical,
      );
    },
  );
}

final _dart = flutterDartExecutable;
final _canonical = '{"ok":true}\n'.codeUnits;

Future<Directory> _temporary(String prefix) =>
    Directory.systemTemp.createTemp(prefix);

File _child(Directory temporary, String source) {
  final file = File(
    '${temporary.path}/child-${DateTime.now().microsecondsSinceEpoch}.dart',
  );
  file.writeAsStringSync(source);
  return file;
}

Future<ProcessResult> _runWriter(Directory temporary, List<String> arguments) {
  return Process.run(_dart, <String>[
    'tool/artifact_writer.dart',
    '--attempt-root',
    temporary.path,
    ...arguments.take(4),
    '--exec',
    ...arguments.skip(4),
  ]);
}
