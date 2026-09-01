import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'source-tree hash canonicalizes duplicate includes and writes only a digest',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-baseline-red-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final repository = Directory('${temporary.path}/repo')..createSync();
      final mobile = Directory('${repository.path}/apps/mobile')
        ..createSync(recursive: true);
      final repositoryPath = await repository.resolveSymbolicLinks();
      final mobilePath = await mobile.resolveSymbolicLinks();
      final source =
          File('${mobile.path}/tool/a.txt')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('a');
      final allowlist = File(
        '${mobile.path}/allowlist.json',
      )..writeAsStringSync(
        '{"schemaVersion":1,"gitRoot":"$repositoryPath","mobileRoot":"apps/mobile","paths":[{"path":"tool/a.txt","owners":[{"todo":1,"region":"test fixture"}]}]}',
      );
      final result = await Process.run(
        File('.fvm/flutter_sdk/bin/dart').absolute.path,
        <String>[
          'tool/worktree_baseline.dart',
          'source-tree-hash',
          '--repo-root',
          repositoryPath,
          '--mobile-root',
          mobilePath,
          '--allowlist',
          allowlist.path,
          '--include',
          'tool/a.txt',
          '--include',
          'tool/a.txt',
          '--stdout',
        ],
      );

      expect(source.existsSync(), isTrue);
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(result.stdout, matches(RegExp(r'^[0-9a-f]{64}\n$')));
      expect(result.stderr, isEmpty);
    },
  );

  test(
    'source-tree hash rejects path escapes, symlinks, directories, and bad expects',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-baseline-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final repository = Directory('${temporary.path}/repo')..createSync();
      final mobile = Directory('${repository.path}/apps/mobile')
        ..createSync(recursive: true);
      final repositoryPath = await repository.resolveSymbolicLinks();
      final mobilePath = await mobile.resolveSymbolicLinks();
      final source =
          File('${mobile.path}/tool/a.txt')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('before');
      final allowlist = File(
        '${mobile.path}/allowlist.json',
      )..writeAsStringSync(
        '{"schemaVersion":1,"gitRoot":"$repositoryPath","mobileRoot":"apps/mobile","paths":[{"path":"tool/a.txt","owners":[{"todo":1,"region":"test fixture"}]}]}',
      );
      final initial = await _hash(
        repositoryPath,
        mobilePath,
        allowlist.path,
        const <String>['--stdout'],
      );
      expect(initial.exitCode, 0);
      source.writeAsStringSync('after');
      final changed = await _hash(
        repositoryPath,
        mobilePath,
        allowlist.path,
        const <String>['--stdout'],
      );
      expect(changed.exitCode, 0);
      expect(changed.stdout, isNot(initial.stdout));

      final chmod = await Process.run('/bin/chmod', <String>[
        '600',
        source.path,
      ]);
      expect(chmod.exitCode, 0, reason: '${chmod.stdout}\n${chmod.stderr}');
      final modeChanged = await _hash(
        repositoryPath,
        mobilePath,
        allowlist.path,
        const <String>['--stdout'],
      );
      expect(modeChanged.exitCode, 0);
      expect(modeChanged.stdout, isNot(changed.stdout));

      final badExpected = File('${temporary.path}/bad.sha')
        ..writeAsStringSync('0' * 64 + '\n');
      final mismatch = await _hash(
        repositoryPath,
        mobilePath,
        allowlist.path,
        <String>['--expect', badExpected.path],
      );
      expect(mismatch.exitCode, 65);
      final escaped = await _hash(
        repositoryPath,
        mobilePath,
        allowlist.path,
        <String>['--include', '../outside.txt', '--stdout'],
      );
      expect(escaped.exitCode, 65);

      final link = Link('${mobile.path}/tool/a-link')..createSync(source.path);
      allowlist.writeAsStringSync(
        '{"schemaVersion":1,"gitRoot":"$repositoryPath","mobileRoot":"apps/mobile","paths":[{"path":"tool/a-link","owners":[{"todo":1,"region":"test fixture"}]}]}',
      );
      final linked = await _hash(
        repositoryPath,
        mobilePath,
        allowlist.path,
        const <String>['--stdout'],
      );
      expect(linked.exitCode, 65);
      expect(link.existsSync(), isTrue);

      final directory = Directory('${mobile.path}/tool/a-directory')
        ..createSync(recursive: true);
      allowlist.writeAsStringSync(
        '{"schemaVersion":1,"gitRoot":"$repositoryPath","mobileRoot":"apps/mobile","paths":[{"path":"tool/a-directory","owners":[{"todo":1,"region":"test fixture"}]}]}',
      );
      final directoryHash = await _hash(
        repositoryPath,
        mobilePath,
        allowlist.path,
        const <String>['--stdout'],
      );
      expect(directory.existsSync(), isTrue);
      expect(directoryHash.exitCode, 65);

      allowlist.writeAsStringSync(
        '{"schemaVersion":1,"gitRoot":"$repositoryPath","mobileRoot":"apps/mobile","paths":[{"path":"tool/missing.txt","owners":[{"todo":1,"region":"test fixture"}]}]}',
      );
      final missing = await _hash(
        repositoryPath,
        mobilePath,
        allowlist.path,
        const <String>['--stdout'],
      );
      expect(missing.exitCode, 65);
    },
  );

  test('source-tree hash uses UTF-8 path order and path identity', () async {
    final temporary = await Directory.systemTemp.createTemp(
      'moyeo-baseline-utf8-',
    );
    addTearDown(() => temporary.delete(recursive: true));
    final repository = Directory('${temporary.path}/repo')..createSync();
    final mobile = Directory('${repository.path}/apps/mobile')
      ..createSync(recursive: true);
    final repositoryPath = await repository.resolveSymbolicLinks();
    final mobilePath = await mobile.resolveSymbolicLinks();
    for (final name in <String>['z.txt', '가.txt']) {
      File('${mobile.path}/tool/$name')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('same');
    }
    final allowlist = File('${mobile.path}/allowlist.json');
    String document(List<String> paths) => jsonEncode(<String, Object?>{
      'schemaVersion': 1,
      'gitRoot': repositoryPath,
      'mobileRoot': 'apps/mobile',
      'paths':
          paths
              .map(
                (path) => <String, Object?>{
                  'path': path,
                  'owners': <Object?>[
                    <String, Object?>{'todo': 1, 'region': 'test fixture'},
                  ],
                },
              )
              .toList(),
    });
    allowlist.writeAsStringSync(document(<String>['tool/가.txt', 'tool/z.txt']));
    final first = await _hash(
      repositoryPath,
      mobilePath,
      allowlist.path,
      const <String>['--stdout'],
    );
    allowlist.writeAsStringSync(document(<String>['tool/z.txt', 'tool/가.txt']));
    final reversed = await _hash(
      repositoryPath,
      mobilePath,
      allowlist.path,
      const <String>['--stdout'],
    );
    expect(first.exitCode, 0);
    expect(reversed.exitCode, 0);
    expect(reversed.stdout, first.stdout);

    allowlist.writeAsStringSync(document(<String>['tool/z.txt']));
    final differentPath = await _hash(
      repositoryPath,
      mobilePath,
      allowlist.path,
      const <String>['--stdout'],
    );
    expect(differentPath.exitCode, 0);
    expect(differentPath.stdout, isNot(first.stdout));
  });

  test(
    'source-tree hash uses the exact record bytes and ignores unlisted files',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-baseline-record-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final repository = Directory('${temporary.path}/repo')..createSync();
      final mobile = Directory('${repository.path}/apps/mobile')
        ..createSync(recursive: true);
      final repositoryPath = await repository.resolveSymbolicLinks();
      final mobilePath = await mobile.resolveSymbolicLinks();
      final source =
          File('${mobile.path}/tool/a.txt')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('payload');
      final allowlist = File('${mobile.path}/allowlist.json')
        ..writeAsStringSync(
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'gitRoot': repositoryPath,
            'mobileRoot': 'apps/mobile',
            'paths': <Object?>[
              <String, Object?>{
                'path': 'tool/a.txt',
                'owners': <Object?>[
                  <String, Object?>{'todo': 1, 'region': 'fixture'},
                ],
              },
            ],
          }),
        );
      final first = await _hash(
        repositoryPath,
        mobilePath,
        allowlist.path,
        const <String>['--stdout'],
      );
      final mode = (source.statSync().mode & 0x0fff)
          .toRadixString(8)
          .padLeft(4, '0');
      final contentHash = sha256.convert(source.readAsBytesSync()).toString();
      final record = utf8.encode(
        'tool/a.txt\u0000file\u0000$mode\u0000${source.lengthSync()}\u0000$contentHash\u0000',
      );
      expect(
        first.stdout,
        '${sha256.convert(record)}\n',
        reason: '${first.stdout}\n${first.stderr}',
      );

      File('${mobile.path}/lib/unlisted.txt')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('ignored');
      final withUnlisted = await _hash(
        repositoryPath,
        mobilePath,
        allowlist.path,
        const <String>['--stdout'],
      );
      expect(withUnlisted.exitCode, 0);
      expect(withUnlisted.stdout, first.stdout);
    },
  );

  test('worktree roots reject intermediate raw symlink components', () async {
    final temporary = await Directory.systemTemp.createTemp(
      'moyeo-baseline-root-link-',
    );
    addTearDown(() => temporary.delete(recursive: true));
    final target = Directory('${temporary.path}/target')..createSync();
    final repository = Directory('${target.path}/repo')..createSync();
    final mobile = Directory('${repository.path}/apps/mobile')
      ..createSync(recursive: true);
    final repositoryPath = await repository.resolveSymbolicLinks();
    final source =
        File('${mobile.path}/tool/a.txt')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('a');
    final allowlist = File('${mobile.path}/allowlist.json')..writeAsStringSync(
      jsonEncode(<String, Object?>{
        'schemaVersion': 1,
        'gitRoot': repositoryPath,
        'mobileRoot': 'apps/mobile',
        'paths': <Object?>[
          <String, Object?>{
            'path': 'tool/a.txt',
            'owners': <Object?>[
              <String, Object?>{'todo': 1, 'region': 'fixture'},
            ],
          },
        ],
      }),
    );
    final parentLink = Link('${temporary.path}/linked-parent')
      ..createSync(target.path);
    final linkedRepository = '${parentLink.path}/repo';
    final linkedMobile = '$linkedRepository/apps/mobile';
    final linked = await _hash(
      linkedRepository,
      linkedMobile,
      allowlist.path,
      const <String>['--stdout'],
    );
    expect(source.existsSync(), isTrue);
    expect(linked.exitCode, 65);
  });

  test(
    'baseline verifier default-denies unknown and future-owned worktree drift',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-baseline-verifier-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final repository = Directory('${temporary.path}/repo')..createSync();
      final mobile = Directory('${repository.path}/apps/mobile')
        ..createSync(recursive: true);
      final locked =
          File('${mobile.path}/lib/locked.txt')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('baseline');
      await _git(repository.path, <String>['init']);
      await _git(repository.path, <String>[
        'config',
        'user.email',
        'test@example.com',
      ]);
      await _git(repository.path, <String>['config', 'user.name', 'Test']);
      await _git(repository.path, <String>['add', '.']);
      await _git(repository.path, <String>['commit', '-m', 'baseline']);
      final repositoryPath = await repository.resolveSymbolicLinks();
      final mobilePath = await mobile.resolveSymbolicLinks();
      final attempt = Directory('${temporary.path}/attempt')
        ..createSync(recursive: true);
      final baseline = Directory('${attempt.path}/baseline')..createSync();
      final allowed = <Object?>[
        <String, Object?>{
          'path': 'tool/owned.txt',
          'owners': <Object?>[
            <String, Object?>{'todo': 1, 'region': 'fixture owner'},
          ],
        },
        <String, Object?>{
          'path': 'lib/future.txt',
          'owners': <Object?>[
            <String, Object?>{'todo': 2, 'region': 'fixture future owner'},
          ],
        },
      ];
      final allowlist = File('${temporary.path}/allowlist.json')
        ..writeAsStringSync(
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'gitRoot': repositoryPath,
            'mobileRoot': 'apps/mobile',
            'paths': allowed,
          }),
        );
      final paths = _snapshot(mobile);
      final planned = <Object?>[
        <String, Object?>{'path': 'tool/owned.txt', 'exists': false},
        <String, Object?>{'path': 'lib/future.txt', 'exists': false},
      ];
      final preEdit = File('${baseline.path}/pre-edit-paths.json')
        ..writeAsStringSync(
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'paths': paths,
            'plannedPaths': planned,
          }),
        );
      final originals = File('${baseline.path}/original-files.json')
        ..writeAsStringSync('{"schemaVersion":1,"files":[]}');
      File('${baseline.path}/index.z').writeAsBytesSync(
        await _gitBytes(mobilePath, <String>['ls-files', '--stage', '-z']),
      );
      File('${baseline.path}/status-v2.z').writeAsBytesSync(
        await _gitBytes(mobilePath, <String>[
          'status',
          '--porcelain=v2',
          '-z',
          '--untracked-files=all',
        ]),
      );
      final manifest = File('${baseline.path}/manifest.json')
        ..writeAsStringSync(
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'repoRoot': repositoryPath,
            'mobileRoot': mobilePath,
            'allowlistSha256': _sha(allowlist),
            'preEditSha256': _sha(preEdit),
            'originalFilesSha256': _sha(originals),
            'allowlistedPathCount': allowed.length,
            'paths': paths,
            'plannedPaths': planned,
          }),
        );

      final clean = await _verify(
        repositoryPath,
        mobilePath,
        manifest.path,
        allowlist.path,
        'baseline',
      );
      expect(clean.exitCode, 0, reason: '${clean.stdout}\n${clean.stderr}');

      locked.writeAsStringSync('unstaged drift');
      final unstaged = await _verify(
        repositoryPath,
        mobilePath,
        manifest.path,
        allowlist.path,
        'baseline',
      );
      expect(unstaged.exitCode, 65);
      locked.writeAsStringSync('baseline');

      File('${mobile.path}/tool/owned.txt')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('allowed');
      final todoOne = await _verify(
        repositoryPath,
        mobilePath,
        manifest.path,
        allowlist.path,
        'baseline',
      );
      expect(
        todoOne.exitCode,
        0,
        reason: '${todoOne.stdout}\n${todoOne.stderr}',
      );

      final futureFile = File('${mobile.path}/lib/future.txt')
        ..writeAsStringSync('not yet');
      final premature = await _verify(
        repositoryPath,
        mobilePath,
        manifest.path,
        allowlist.path,
        'baseline',
      );
      expect(premature.exitCode, 65);
      final finalMode = await _verify(
        repositoryPath,
        mobilePath,
        manifest.path,
        allowlist.path,
        'final',
      );
      expect(
        finalMode.exitCode,
        0,
        reason: '${finalMode.stdout}\n${finalMode.stderr}',
      );

      futureFile.deleteSync();
      await _git(repository.path, <String>[
        'add',
        'apps/mobile/tool/owned.txt',
      ]);
      final allowedStaged = await _verify(
        repositoryPath,
        mobilePath,
        manifest.path,
        allowlist.path,
        'baseline',
      );
      expect(allowedStaged.exitCode, 65);

      locked.writeAsStringSync('staged drift');
      await _git(repository.path, <String>[
        'add',
        'apps/mobile/lib/locked.txt',
      ]);
      final staged = await _verify(
        repositoryPath,
        mobilePath,
        manifest.path,
        allowlist.path,
        'baseline',
      );
      expect(staged.exitCode, 65);
    },
  );

  test(
    'format verifier permits new formatted Todo1 files without changing baseline drift paths',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-format-fingerprint-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final repository = Directory('${temporary.path}/repo')..createSync();
      final mobile = Directory('${repository.path}/apps/mobile')
        ..createSync(recursive: true);
      final baselinePaths = <String>[];
      for (var index = 0; index < 198 - _preEditChangedPaths.length; index++) {
        final path = 'lib/formatted-$index.dart';
        File('${mobile.path}/$path')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('void formatted$index() {}\n');
        baselinePaths.add(path);
      }
      for (var index = 0; index < _preEditChangedPaths.length; index++) {
        final path = _preEditChangedPaths[index];
        File('${mobile.path}/$path')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync("void dirty$index(){print('$index');}\n");
        baselinePaths.add(path);
      }
      baselinePaths.sort();
      expect(baselinePaths, hasLength(198));
      final baselineOutput = await Process.run('fvm', <String>[
        'dart',
        'format',
        '--output=none',
        '--set-exit-if-changed',
        ...baselinePaths,
      ], workingDirectory: mobile.path);
      expect(baselineOutput.exitCode, 1);
      expect(
        '${baselineOutput.stdout}${baselineOutput.stderr}',
        contains('Formatted 198 files (23 changed)'),
      );
      final attempt = Directory('${temporary.path}/attempt')
        ..createSync(recursive: true);
      final baseline = Directory('${attempt.path}/baseline')..createSync();
      final manifest = File('${baseline.path}/manifest.json');
      final paths = _snapshot(mobile);
      final planned = <Object?>[
        <String, Object?>{'path': 'tool/new.dart', 'exists': false},
      ];
      final preEdit = File('${baseline.path}/pre-edit-paths.json')
        ..writeAsStringSync(
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'paths': paths,
            'plannedPaths': planned,
          }),
        );
      final originals = File('${baseline.path}/original-files.json')
        ..writeAsStringSync('{"schemaVersion":1,"files":[]}');
      File(
        '${baseline.path}/format-raw.txt',
      ).writeAsStringSync('${baselineOutput.stdout}${baselineOutput.stderr}');
      final repositoryPath = await repository.resolveSymbolicLinks();
      final mobilePath = await mobile.resolveSymbolicLinks();
      final allowlist = File('${temporary.path}/allowlist.json')
        ..writeAsStringSync(
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'gitRoot': repositoryPath,
            'mobileRoot': 'apps/mobile',
            'paths': <Object?>[
              <String, Object?>{
                'path': 'tool/new.dart',
                'owners': <Object?>[
                  <String, Object?>{'todo': 1, 'region': 'fixture'},
                ],
              },
            ],
          }),
        );
      manifest.writeAsStringSync(
        jsonEncode(<String, Object?>{
          'schemaVersion': 1,
          'repoRoot': repositoryPath,
          'mobileRoot': mobilePath,
          'allowlistSha256': _sha(allowlist),
          'preEditSha256': _sha(preEdit),
          'originalFilesSha256': _sha(originals),
          'allowlistedPathCount': 1,
          'paths': paths,
          'plannedPaths': planned,
        }),
      );
      File('${mobile.path}/tool/new.dart')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('void added() {}\n');
      final result = await Process.run(
        File('.fvm/flutter_sdk/bin/dart').absolute.path,
        <String>[
          'tool/worktree_baseline.dart',
          'format-verify',
          '--mode',
          'baseline',
          '--repo-root',
          repositoryPath,
          '--mobile-root',
          mobilePath,
          '--manifest',
          manifest.path,
          '--allowlist',
          allowlist.path,
        ],
      );
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      expect(File('${mobile.path}/lib/formatted-0.dart').existsSync(), isTrue);
    },
  );

  test(
    'format verifier rejects a forged post-edit baseline fingerprint',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-format-forged-',
      );
      addTearDown(() => temporary.delete(recursive: true));
      final repository = Directory('${temporary.path}/repo')..createSync();
      final mobile = Directory('${repository.path}/apps/mobile')
        ..createSync(recursive: true);
      File('${mobile.path}/lib/dirty.dart')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync("void main(){print('dirty');}\n");
      final captured = await Process.run('fvm', <String>[
        'dart',
        'format',
        '--output=none',
        '--set-exit-if-changed',
        'lib/dirty.dart',
      ], workingDirectory: mobile.path);
      expect(captured.exitCode, 1);
      final attempt = Directory('${temporary.path}/attempt')..createSync();
      final baseline = Directory('${attempt.path}/baseline')..createSync();
      final manifest = File('${baseline.path}/manifest.json')
        ..writeAsStringSync('{}');
      File(
        '${baseline.path}/format-raw.txt',
      ).writeAsStringSync('${captured.stdout}${captured.stderr}');
      final repositoryPath = await repository.resolveSymbolicLinks();
      final mobilePath = await mobile.resolveSymbolicLinks();
      final allowlist = File('${temporary.path}/allowlist.json')
        ..writeAsStringSync(
          jsonEncode(<String, Object?>{
            'schemaVersion': 1,
            'gitRoot': repositoryPath,
            'mobileRoot': 'apps/mobile',
            'paths': <Object?>[
              <String, Object?>{
                'path': 'lib/dirty.dart',
                'owners': <Object?>[
                  <String, Object?>{'todo': 1, 'region': 'fixture'},
                ],
              },
            ],
          }),
        );
      final result = await Process.run(
        File('.fvm/flutter_sdk/bin/dart').absolute.path,
        <String>[
          'tool/worktree_baseline.dart',
          'format-verify',
          '--mode',
          'baseline',
          '--repo-root',
          repositoryPath,
          '--mobile-root',
          mobilePath,
          '--manifest',
          manifest.path,
          '--allowlist',
          allowlist.path,
        ],
      );
      expect(result.exitCode, 65);
    },
  );
}

const _preEditChangedPaths = <String>[
  'lib/core/constants.dart',
  'lib/core/util/currency_util.dart',
  'lib/core/util/ocr_parser.dart',
  'lib/core/util/photo_pipeline.dart',
  'lib/core/util/push_notification_helper.dart',
  'lib/core/util/settlement_helper.dart',
  'lib/core/util/storage_url.dart',
  'lib/data/providers/trip_provider.dart',
  'lib/presentation/expenses/screens/expense_detail_screen.dart',
  'lib/presentation/expenses/screens/trip_expenses_tab.dart',
  'lib/presentation/expenses/viewmodels/expense_detail_viewmodel.dart',
  'lib/presentation/expenses/viewmodels/expense_memo.dart',
  'lib/presentation/expenses/viewmodels/expense_split_viewmodel.dart',
  'lib/presentation/expenses/viewmodels/expenses_list_viewmodel.dart',
  'lib/presentation/expenses/widgets/add_expense_bottom_sheet.dart',
  'lib/presentation/expenses/widgets/expense_badges.dart',
  'lib/presentation/expenses/widgets/expense_split_editor.dart',
  'lib/presentation/workspace/viewmodels/trip_workspace_viewmodel.dart',
  'scripts/ci/verify_android_artifact.dart',
  'scripts/ci/verify_ios_artifact.dart',
  'test/core/util/lifecycle_response_test.dart',
  'test/data/repositories/trip_repository_expense_writer_test.dart',
  'test/presentation/expenses/expense_noncreator_surface_test.dart',
];

Future<ProcessResult> _hash(
  String repository,
  String mobile,
  String allowlist,
  List<String> tail,
) {
  return Process.run(File('.fvm/flutter_sdk/bin/dart').absolute.path, <String>[
    'tool/worktree_baseline.dart',
    'source-tree-hash',
    '--repo-root',
    repository,
    '--mobile-root',
    mobile,
    '--allowlist',
    allowlist,
    ...tail,
  ]);
}

Future<ProcessResult> _verify(
  String repository,
  String mobile,
  String manifest,
  String allowlist,
  String mode,
) {
  return Process.run(File('.fvm/flutter_sdk/bin/dart').absolute.path, <String>[
    'tool/worktree_baseline.dart',
    'verify',
    '--mode',
    mode,
    '--repo-root',
    repository,
    '--mobile-root',
    mobile,
    '--manifest',
    manifest,
    '--allowlist',
    allowlist,
  ]);
}

Future<void> _git(String root, List<String> arguments) async {
  final result = await Process.run('git', arguments, workingDirectory: root);
  expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
}

Future<List<int>> _gitBytes(String root, List<String> arguments) async {
  final result = await Process.run(
    'git',
    arguments,
    workingDirectory: root,
    stdoutEncoding: null,
    stderrEncoding: null,
  );
  expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  return List<int>.from(result.stdout! as List<int>);
}

List<Map<String, Object?>> _snapshot(Directory root) {
  final records = <Map<String, Object?>>[];
  void visit(Directory directory) {
    final children =
        directory.listSync(followLinks: false).toList()
          ..sort((left, right) => left.path.compareTo(right.path));
    for (final child in children) {
      final relative = child.path
          .substring('${root.path}${Platform.pathSeparator}'.length)
          .replaceAll(Platform.pathSeparator, '/');
      final type = FileSystemEntity.typeSync(child.path, followLinks: false);
      final stat = child.statSync();
      final hash =
          type == FileSystemEntityType.file
              ? sha256.convert(File(child.path).readAsBytesSync()).toString()
              : sha256.convert(const <int>[]).toString();
      records.add(<String, Object?>{
        'path': relative,
        'type': type == FileSystemEntityType.file ? 'file' : 'dir',
        'mode': stat.mode & 0x0fff,
        'size': stat.size,
        'sha256': hash,
      });
      if (child is Directory) visit(child);
    }
  }

  visit(root);
  return records;
}

String _sha(File file) => sha256.convert(file.readAsBytesSync()).toString();
