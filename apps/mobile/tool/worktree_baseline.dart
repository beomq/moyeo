import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

Future<void> main(List<String> arguments) async {
  try {
    if (arguments.isEmpty) throw const _BaselineError('Expected a subcommand.');
    final command = arguments.first;
    final rest = arguments.sublist(1);
    switch (command) {
      case 'baseline-suite':
        exit(await _BaselineSuite.parse(rest).run());
      case 'verify':
        _Verifier.parse(rest).verify();
      case 'format-verify':
        exit(await _FormatVerifier.parse(rest).verify());
      case 'source-tree-hash':
        await _SourceTreeHash.parse(rest).run();
      default:
        throw _BaselineError('Unknown subcommand: $command');
    }
  } on _BaselineError catch (error) {
    stderr.writeln(error.message);
    exit(65);
  }
}

class _BaselineSuite {
  const _BaselineSuite({
    required this.repoRoot,
    required this.mobileRoot,
    required this.attemptRoot,
    required this.manifest,
    required this.allowlist,
  });

  final String repoRoot;
  final String mobileRoot;
  final String attemptRoot;
  final String manifest;
  final String allowlist;

  static _BaselineSuite parse(List<String> arguments) {
    final values = _parseOptions(arguments, <String>{
      '--repo-root',
      '--mobile-root',
      '--attempt-root',
      '--manifest',
      '--allowlist',
    });
    return _BaselineSuite(
      repoRoot: _required(values, '--repo-root'),
      mobileRoot: _required(values, '--mobile-root'),
      attemptRoot: _required(values, '--attempt-root'),
      manifest: _required(values, '--manifest'),
      allowlist: _required(values, '--allowlist'),
    );
  }

  Future<int> run() async {
    final roots = await _Roots.resolve(repoRoot, mobileRoot);
    final attempt = await _canonicalDirectory(attemptRoot, 'attempt-root');
    final list = _Allowlist.read(allowlist, roots.repo);
    _verifyBootstrap(attempt);
    final preEdit = _readMap(File('$attempt/baseline/pre-edit-paths.json'));
    final originalFiles = _readMap(
      File('$attempt/baseline/original-files.json'),
    );
    _verifyOriginalSnapshots(attempt, originalFiles);
    final manifestFile = File(manifest);
    _requireWithin(attempt, manifestFile.absolute.path, 'manifest');
    final payload = <String, Object?>{
      'schemaVersion': 1,
      'repoRoot': roots.repo,
      'mobileRoot': roots.mobile,
      'allowlistSha256': _sha256File(File(allowlist)),
      'preEditSha256': _sha256File(
        File('$attempt/baseline/pre-edit-paths.json'),
      ),
      'paths': preEdit['paths'],
      'plannedPaths': preEdit['plannedPaths'],
      'originalFilesSha256': _sha256File(
        File('$attempt/baseline/original-files.json'),
      ),
      'allowlistedPathCount': list.paths.length,
    };
    _writeAtomic(manifestFile, utf8.encode('${_canonicalJson(payload)}\n'));
    _Verifier(
      mode: 'baseline',
      repoRoot: roots.repo,
      mobileRoot: roots.mobile,
      manifest: manifestFile.path,
      allowlist: allowlist,
    ).verify();
    final commands = <List<String>>[
      <String>['fvm', 'flutter', 'analyze'],
      <String>['fvm', 'flutter', 'test', '--reporter', 'expanded'],
      <String>[
        'fvm',
        'flutter',
        'test',
        'test/goldens/expense_privacy_golden_test.dart',
        '--reporter',
        'expanded',
      ],
      <String>[
        'fvm',
        'flutter',
        'test',
        'test/goldens/profile_personal_cost_golden_test.dart',
        '--reporter',
        'expanded',
      ],
      <String>[
        'fvm',
        'flutter',
        'test',
        'test/goldens/responsive_surfaces_golden_test.dart',
        '--reporter',
        'expanded',
      ],
    ];
    for (final command in commands) {
      final exitCode = await _runForwarded(command, roots.mobile);
      if (exitCode != 0) return exitCode;
    }
    return 0;
  }
}

class _Verifier {
  const _Verifier({
    required this.mode,
    required this.repoRoot,
    required this.mobileRoot,
    required this.manifest,
    required this.allowlist,
  });

  final String mode;
  final String repoRoot;
  final String mobileRoot;
  final String manifest;
  final String allowlist;

  static _Verifier parse(List<String> arguments) {
    final values = _parseOptions(arguments, <String>{
      '--mode',
      '--repo-root',
      '--mobile-root',
      '--manifest',
      '--allowlist',
    });
    return _Verifier(
      mode: _required(values, '--mode'),
      repoRoot: _required(values, '--repo-root'),
      mobileRoot: _required(values, '--mobile-root'),
      manifest: _required(values, '--manifest'),
      allowlist: _required(values, '--allowlist'),
    );
  }

  void verify() {
    if (mode != 'baseline' && mode != 'final') {
      throw const _BaselineError('verify --mode must be baseline or final.');
    }
    final roots = _Roots.resolveSync(repoRoot, mobileRoot);
    final list = _Allowlist.read(allowlist, roots.repo);
    final manifestFile = _regularFile(manifest, 'manifest');
    final document = _readMap(manifestFile);
    if (document['schemaVersion'] != 1 ||
        document['repoRoot'] != roots.repo ||
        document['mobileRoot'] != roots.mobile ||
        document['allowlistSha256'] != _sha256File(File(allowlist)) ||
        document['allowlistedPathCount'] != list.paths.length) {
      throw const _BaselineError(
        'Baseline manifest identity does not match this worktree.',
      );
    }
    final attempt = manifestFile.parent.parent.path;
    if (document['preEditSha256'] !=
            _sha256File(
              _regularFile('$attempt/baseline/pre-edit-paths.json', 'pre-edit'),
            ) ||
        document['originalFilesSha256'] !=
            _sha256File(
              _regularFile(
                '$attempt/baseline/original-files.json',
                'original-file snapshot',
              ),
            )) {
      throw const _BaselineError('Baseline manifest source artifacts changed.');
    }
    final rows = _baselineRecords(document['paths']);
    final planned = _plannedRecords(document['plannedPaths']);
    final baselineByPath = <String, Map<String, Object?>>{
      for (final row in rows) row['path'] as String: row,
    };
    final current = _walk(Directory(roots.mobile));
    final allowed = list.paths.toSet();
    final errors = <String>[];
    for (final entry in current.entries) {
      final path = entry.key;
      if (_isEphemeralPath(path)) continue;
      final baseline = baselineByPath[path];
      if (baseline == null &&
          !allowed.contains(path) &&
          !_isParentOfAllowed(path, allowed)) {
        errors.add('Unlisted new path: $path');
        continue;
      }
      if (baseline != null &&
          !_recordMatches(baseline, entry.value) &&
          !allowed.contains(path)) {
        errors.add('Unlisted baseline drift: $path');
      }
      if (mode == 'baseline' &&
          allowed.contains(path) &&
          (baseline == null || !_recordMatches(baseline, entry.value)) &&
          !list.isOwnedBy(path, 1) &&
          !_isTodoOneResolverLock(path)) {
        errors.add('Future-owned path changed before its Todo: $path');
      }
    }
    for (final entry in baselineByPath.entries) {
      if (_isEphemeralPath(entry.key)) continue;
      if (!current.containsKey(entry.key) && !allowed.contains(entry.key)) {
        errors.add('Unlisted baseline path disappeared: ${entry.key}');
      }
    }
    for (final row in planned) {
      final path = row['path'] as String;
      if (row['exists'] == false &&
          current.containsKey(path) &&
          !allowed.contains(path)) {
        errors.add('Unexpected planned path: $path');
      }
      if (mode == 'final' && allowed.contains(path)) {
        final currentRecord = current[path];
        if (currentRecord == null || currentRecord['type'] != 'file') {
          errors.add('Final allowlisted path must be a regular file: $path');
        }
      }
    }
    _verifyGitState(manifestFile, roots, allowed, errors);
    _verifyProtectedBaselineBytes(manifestFile, roots.mobile, errors);
    if (errors.isNotEmpty) throw _BaselineError(errors.join('\n'));
  }

  static void _verifyGitState(
    File manifest,
    _Roots roots,
    Set<String> allowed,
    List<String> errors,
  ) {
    final attempt = manifest.parent.parent;
    final baselineIndex = _readRegularFile('${attempt.path}/baseline/index.z');
    final currentIndex = _runGitBytes(<String>[
      'ls-files',
      '--stage',
      '-z',
    ], roots.mobile);
    final expectedIndex = _indexRecords(baselineIndex);
    final actualIndex = _indexRecords(currentIndex);
    final indexPaths = <String>{...expectedIndex.keys, ...actualIndex.keys};
    for (final path in indexPaths) {
      if (_isAllowedRepoPath(path, allowed)) continue;
      if (!_stringListsEqual(
        expectedIndex[path] ?? const <String>[],
        actualIndex[path] ?? const <String>[],
      )) {
        errors.add('Unlisted staged index drift: $path');
      }
    }

    final baselineStatus = _readRegularFile(
      '${attempt.path}/baseline/status-v2.z',
    );
    final currentStatus = _runGitBytes(<String>[
      'status',
      '--porcelain=v2',
      '-z',
      '--untracked-files=all',
    ], roots.mobile);
    final expectedStatus = _unallowedStatusRecords(baselineStatus, allowed);
    final actualStatus = _unallowedStatusRecords(currentStatus, allowed);
    if (!_stringListsEqual(expectedStatus, actualStatus)) {
      errors.add('Unlisted Git status drift detected.');
    }
  }

  static bool _isAllowedRepoPath(String path, Set<String> allowed) {
    const mobilePrefix = 'apps/mobile/';
    if (!path.startsWith(mobilePrefix)) return false;
    return allowed.contains(path.substring(mobilePrefix.length));
  }

  static Map<String, List<String>> _indexRecords(List<int> bytes) {
    final result = <String, List<String>>{};
    for (final raw in _nulStrings(bytes)) {
      final separator = raw.indexOf('\t');
      if (separator <= 0 || separator == raw.length - 1) {
        throw const _BaselineError('Invalid NUL-delimited Git index record.');
      }
      final path = raw.substring(separator + 1);
      (result[path] ??= <String>[]).add(raw);
    }
    for (final records in result.values) {
      records.sort(_compareUtf8);
    }
    return result;
  }

  static List<String> _unallowedStatusRecords(
    List<int> bytes,
    Set<String> allowed,
  ) {
    final result = <String>[];
    final records = _nulStrings(bytes);
    for (var index = 0; index < records.length; index++) {
      final raw = records[index];
      final parsed = _parseStatusRecord(raw, records, index);
      index += parsed.additionalRecordCount;
      if (parsed.paths.every((path) => _isAllowedRepoPath(path, allowed))) {
        continue;
      }
      result.add(parsed.canonicalRecord);
    }
    result.sort(_compareUtf8);
    return result;
  }

  static _StatusRecord _parseStatusRecord(
    String raw,
    List<String> records,
    int index,
  ) {
    if (raw.startsWith('1 ')) {
      return _StatusRecord(raw, <String>[_pathAfterFields(raw, 8)], 0);
    }
    if (raw.startsWith('2 ')) {
      if (index + 1 >= records.length) {
        throw const _BaselineError('Truncated renamed Git status record.');
      }
      final destination = _pathAfterFields(raw, 9);
      final source = records[index + 1];
      if (source.isEmpty) {
        throw const _BaselineError('Invalid renamed Git status source path.');
      }
      return _StatusRecord('$raw\u0000$source', <String>[
        destination,
        source,
      ], 1);
    }
    if (raw.startsWith('u ')) {
      return _StatusRecord(raw, <String>[_pathAfterFields(raw, 10)], 0);
    }
    if (raw.startsWith('? ') || raw.startsWith('! ')) {
      final path = raw.substring(2);
      if (path.isEmpty) {
        throw const _BaselineError('Invalid Git status path.');
      }
      return _StatusRecord(raw, <String>[path], 0);
    }
    throw _BaselineError('Unsupported Git status record: $raw');
  }

  static String _pathAfterFields(String value, int fieldCount) {
    var cursor = 0;
    for (var field = 0; field < fieldCount; field++) {
      final separator = value.indexOf(' ', cursor);
      if (separator < 0) {
        throw const _BaselineError('Malformed Git status record.');
      }
      cursor = separator + 1;
    }
    final path = value.substring(cursor);
    if (path.isEmpty) {
      throw const _BaselineError('Git status path is empty.');
    }
    return path;
  }

  static void _verifyProtectedBaselineBytes(
    File manifest,
    String mobileRoot,
    List<String> errors,
  ) {
    final attempt = manifest.parent.parent;
    final snapshot = File(
      '${attempt.path}/baseline/original-files/pubspec.yaml',
    );
    if (!snapshot.existsSync()) return;
    final current = File('$mobileRoot${Platform.pathSeparator}pubspec.yaml');
    if (!current.existsSync()) {
      errors.add('Pinned pubspec disappeared.');
      return;
    }
    final baselineLines = _withoutPinnedLines(snapshot.readAsLinesSync());
    final currentLines = _withoutPinnedLines(current.readAsLinesSync());
    if (!_stringListsEqual(baselineLines, currentLines)) {
      errors.add('pubspec changed outside the exact Todo-1 pin lines.');
    }
  }

  static List<String> _withoutPinnedLines(List<String> lines) {
    const pins = <String>{
      '  sign_in_with_apple: 8.0.0',
      '  crypto: 3.0.7',
      '  fake_async: 1.3.3',
    };
    return lines.where((line) => !pins.contains(line)).toList(growable: false);
  }
}

class _FormatVerifier {
  const _FormatVerifier({
    required this.mode,
    required this.repoRoot,
    required this.mobileRoot,
    required this.manifest,
    required this.allowlist,
  });

  final String mode;
  final String repoRoot;
  final String mobileRoot;
  final String manifest;
  final String allowlist;

  static _FormatVerifier parse(List<String> arguments) {
    final values = _parseOptions(arguments, <String>{
      '--mode',
      '--repo-root',
      '--mobile-root',
      '--manifest',
      '--allowlist',
    });
    return _FormatVerifier(
      mode: _required(values, '--mode'),
      repoRoot: _required(values, '--repo-root'),
      mobileRoot: _required(values, '--mobile-root'),
      manifest: _required(values, '--manifest'),
      allowlist: _required(values, '--allowlist'),
    );
  }

  Future<int> verify() async {
    if (mode != 'baseline' && mode != 'final') {
      throw const _BaselineError(
        'format-verify --mode must be baseline or final.',
      );
    }
    final roots = await _Roots.resolve(repoRoot, mobileRoot);
    final list = _Allowlist.read(allowlist, roots.repo);
    final manifestFile = _regularFile(manifest, 'manifest');
    final attempt = manifestFile.parent.parent.path;
    final document = _readMap(manifestFile);
    if (document['schemaVersion'] != 1 ||
        document['repoRoot'] != roots.repo ||
        document['mobileRoot'] != roots.mobile ||
        document['allowlistSha256'] != _sha256File(File(allowlist)) ||
        document['allowlistedPathCount'] != list.paths.length) {
      throw const _BaselineError(
        'Format manifest identity does not match this worktree.',
      );
    }
    if (document['preEditSha256'] !=
            _sha256File(
              _regularFile('$attempt/baseline/pre-edit-paths.json', 'pre-edit'),
            ) ||
        document['originalFilesSha256'] !=
            _sha256File(
              _regularFile(
                '$attempt/baseline/original-files.json',
                'original-file snapshot',
              ),
            )) {
      throw const _BaselineError('Format manifest source artifacts changed.');
    }
    final expected = _readRegularFile('$attempt/baseline/format-raw.txt');
    final paths = _dartPaths(Directory(roots.mobile));
    final result = await Process.run(
      'fvm',
      <String>[
        'dart',
        'format',
        '--output=none',
        '--set-exit-if-changed',
        ...paths,
      ],
      workingDirectory: roots.mobile,
      runInShell: false,
    );
    final actual = Uint8List.fromList(<int>[
      ...utf8.encode(result.stdout.toString()),
      ...utf8.encode(result.stderr.toString()),
    ]);
    final expectedFingerprint = _FormatFingerprint.parse(expected);
    final actualFingerprint = _FormatFingerprint.parse(actual);
    if (result.exitCode != 1 ||
        actualFingerprint.fileCount != paths.length ||
        !_stringListsEqual(
          expectedFingerprint.changedPaths,
          actualFingerprint.changedPaths,
        )) {
      throw const _BaselineError(
        'Formatting drifted from the pre-edit changed-path fingerprint.',
      );
    }
    return 0;
  }
}

class _FormatFingerprint {
  const _FormatFingerprint(this.fileCount, this.changedPaths);

  final int fileCount;
  final List<String> changedPaths;

  static _FormatFingerprint parse(List<int> bytes) {
    final text = utf8.decode(bytes, allowMalformed: false);
    final changed = <String>[];
    int? fileCount;
    int? changedCount;
    for (final line in text.split('\n')) {
      if (line.isEmpty) continue;
      if (line.startsWith('Changed ')) {
        changed.add(line.substring('Changed '.length));
        continue;
      }
      final summary = RegExp(
        r'^Formatted (\d+) file(?:s)? \((\d+) changed\) in [0-9.]+ seconds\.$',
      ).firstMatch(line);
      if (summary == null || fileCount != null) {
        throw const _BaselineError(
          'Formatter output fingerprint is malformed.',
        );
      }
      fileCount = int.parse(summary.group(1)!);
      changedCount = int.parse(summary.group(2)!);
    }
    if (fileCount == null ||
        changedCount == null ||
        changedCount != changed.length) {
      throw const _BaselineError(
        'Formatter output changed-count is malformed.',
      );
    }
    return _FormatFingerprint(fileCount, changed);
  }
}

class _SourceTreeHash {
  const _SourceTreeHash({
    required this.repoRoot,
    required this.mobileRoot,
    required this.allowlist,
    required this.includes,
    required this.writeStdout,
    required this.expect,
  });

  final String repoRoot;
  final String mobileRoot;
  final String allowlist;
  final List<String> includes;
  final bool writeStdout;
  final String? expect;

  static _SourceTreeHash parse(List<String> arguments) {
    String? repoRoot;
    String? mobileRoot;
    String? allowlist;
    String? expect;
    var stdout = false;
    final includes = <String>[];
    for (var index = 0; index < arguments.length; index++) {
      final option = arguments[index];
      switch (option) {
        case '--repo-root':
          repoRoot = _optionValue(arguments, ++index, option);
        case '--mobile-root':
          mobileRoot = _optionValue(arguments, ++index, option);
        case '--allowlist':
          allowlist = _optionValue(arguments, ++index, option);
        case '--include':
          includes.add(
            _strictRelative(_optionValue(arguments, ++index, option)),
          );
        case '--stdout':
          if (stdout) throw const _BaselineError('Duplicate --stdout.');
          stdout = true;
        case '--expect':
          if (expect != null) throw const _BaselineError('Duplicate --expect.');
          expect = _optionValue(arguments, ++index, option);
        default:
          throw _BaselineError('Unknown source-tree-hash argument: $option');
      }
    }
    if (repoRoot == null ||
        mobileRoot == null ||
        allowlist == null ||
        stdout == (expect != null)) {
      throw const _BaselineError(
        'Expected roots/allowlist and exactly one of --stdout or --expect.',
      );
    }
    return _SourceTreeHash(
      repoRoot: repoRoot,
      mobileRoot: mobileRoot,
      allowlist: allowlist,
      includes: includes,
      writeStdout: stdout,
      expect: expect,
    );
  }

  Future<void> run() async {
    final roots = await _Roots.resolve(repoRoot, mobileRoot);
    final list = _Allowlist.read(allowlist, roots.repo);
    final paths = <String>{...list.paths};
    for (final include in includes) {
      if (!list.paths.contains(include)) {
        throw _BaselineError('Explicit include is not allowlisted: $include');
      }
      paths.add(include);
    }
    final ordered = paths.toList()..sort(_compareUtf8);
    final builder = BytesBuilder(copy: false);
    for (final path in ordered) {
      final file = _safeFile(roots.mobile, path);
      final type = FileSystemEntity.typeSync(file.path, followLinks: false);
      if (type != FileSystemEntityType.file) {
        throw _BaselineError('Source-tree hash requires a regular file: $path');
      }
      final stat = file.statSync();
      final mode = (stat.mode & 0x0fff).toRadixString(8).padLeft(4, '0');
      final size = stat.size.toString();
      final contentSha = await sha256.bind(file.openRead()).first;
      builder
        ..add(utf8.encode(path))
        ..addByte(0)
        ..add(utf8.encode('file'))
        ..addByte(0)
        ..add(utf8.encode(mode))
        ..addByte(0)
        ..add(utf8.encode(size))
        ..addByte(0)
        ..add(utf8.encode(contentSha.toString()))
        ..addByte(0);
    }
    final output = '${sha256.convert(builder.takeBytes())}\n';
    if (writeStdout) {
      stdout.write(output);
      return;
    }
    if (!_bytesEqual(utf8.encode(output), _readRegularFile(expect!))) {
      throw const _BaselineError('Expected source-tree hash does not match.');
    }
  }
}

class _Allowlist {
  const _Allowlist(this.entries);

  final List<_AllowlistEntry> entries;

  List<String> get paths => entries.map((entry) => entry.path).toList();

  bool isOwnedBy(String path, int todo) => entries.any(
    (entry) =>
        entry.path == path && entry.owners.any((owner) => owner.todo == todo),
  );

  static _Allowlist read(String path, String repoRoot) {
    final document = _readMap(_regularFile(path, 'allowlist'));
    if (document['schemaVersion'] != 1 ||
        document['gitRoot'] != repoRoot ||
        document['mobileRoot'] != 'apps/mobile') {
      throw const _BaselineError('Allowlist root identity is invalid.');
    }
    final rawPaths = document['paths'];
    if (rawPaths is! List) {
      throw const _BaselineError('Allowlist paths must be an array.');
    }
    final entries = <_AllowlistEntry>[];
    final seen = <String>{};
    for (final value in rawPaths) {
      if (value is! Map) {
        throw const _BaselineError('Allowlist path entry is invalid.');
      }
      final item = value.cast<String, Object?>();
      final raw = item['path'];
      if (raw is! String) {
        throw const _BaselineError('Allowlist path must be a string.');
      }
      final normalized = _strictRelative(raw);
      if (!seen.add(normalized)) {
        throw _BaselineError('Duplicate allowlist path: $normalized');
      }
      final rawOwners = item['owners'];
      if (rawOwners is! List || rawOwners.isEmpty) {
        throw _BaselineError('Allowlist owners must be a non-empty array.');
      }
      final owners = <_AllowlistOwner>[];
      for (final rawOwner in rawOwners) {
        if (rawOwner is! Map) {
          throw const _BaselineError('Allowlist owner is invalid.');
        }
        final owner = rawOwner.cast<String, Object?>();
        final todo = owner['todo'];
        final region = owner['region'];
        if (todo is! int ||
            todo < 1 ||
            todo > 8 ||
            region is! String ||
            region.isEmpty) {
          throw const _BaselineError('Allowlist owner fields are invalid.');
        }
        owners.add(_AllowlistOwner(todo, region));
      }
      entries.add(_AllowlistEntry(normalized, owners));
    }
    return _Allowlist(entries);
  }
}

class _AllowlistEntry {
  const _AllowlistEntry(this.path, this.owners);

  final String path;
  final List<_AllowlistOwner> owners;
}

class _AllowlistOwner {
  const _AllowlistOwner(this.todo, this.region);

  final int todo;
  final String region;
}

class _StatusRecord {
  const _StatusRecord(
    this.canonicalRecord,
    this.paths,
    this.additionalRecordCount,
  );

  final String canonicalRecord;
  final List<String> paths;
  final int additionalRecordCount;
}

class _Roots {
  const _Roots(this.repo, this.mobile);

  final String repo;
  final String mobile;

  static Future<_Roots> resolve(String repoRoot, String mobileRoot) async {
    final repo = await _canonicalDirectory(repoRoot, 'repo-root');
    final mobile = await _canonicalDirectory(mobileRoot, 'mobile-root');
    _ensureRelation(repo, mobile);
    return _Roots(repo, mobile);
  }

  static _Roots resolveSync(String repoRoot, String mobileRoot) {
    final repo = _canonicalDirectorySync(repoRoot, 'repo-root');
    final mobile = _canonicalDirectorySync(mobileRoot, 'mobile-root');
    _ensureRelation(repo, mobile);
    return _Roots(repo, mobile);
  }

  static void _ensureRelation(String repo, String mobile) {
    if (mobile != '$repo/apps/mobile') {
      throw const _BaselineError(
        'mobile-root must be the canonical apps/mobile child of repo-root.',
      );
    }
  }
}

Map<String, String> _parseOptions(List<String> arguments, Set<String> allowed) {
  final values = <String, String>{};
  for (var index = 0; index < arguments.length; index++) {
    final option = arguments[index];
    if (!allowed.contains(option)) {
      throw _BaselineError('Unknown argument: $option');
    }
    if (values.containsKey(option)) {
      throw _BaselineError('Duplicate argument: $option');
    }
    values[option] = _optionValue(arguments, ++index, option);
  }
  return values;
}

String _required(Map<String, String> values, String option) {
  final value = values[option];
  if (value == null) throw _BaselineError('Missing $option.');
  return value;
}

String _optionValue(List<String> arguments, int index, String option) {
  if (index >= arguments.length || arguments[index].isEmpty) {
    throw _BaselineError('Missing value for $option.');
  }
  return arguments[index];
}

String _strictRelative(String path) {
  if (path.isEmpty || path.startsWith('/') || path.contains('\\')) {
    throw _BaselineError('Path must be a non-empty POSIX relative path: $path');
  }
  final parts = path.split('/');
  if (parts.any((part) => part.isEmpty || part == '.' || part == '..')) {
    throw _BaselineError('Path escapes the mobile root: $path');
  }
  return path;
}

Future<String> _canonicalDirectory(String raw, String label) async {
  final absolute = _withoutMacVarAlias(Directory(raw).absolute.path);
  _assertNoLinkComponents(absolute);
  if (FileSystemEntity.typeSync(absolute, followLinks: false) !=
      FileSystemEntityType.directory) {
    throw _BaselineError('$label must be an existing non-link directory.');
  }
  final resolved = await Directory(absolute).resolveSymbolicLinks();
  _assertNoLinkComponents(resolved);
  return resolved;
}

String _canonicalDirectorySync(String raw, String label) {
  final absolute = _withoutMacVarAlias(Directory(raw).absolute.path);
  _assertNoLinkComponents(absolute);
  if (FileSystemEntity.typeSync(absolute, followLinks: false) !=
      FileSystemEntityType.directory) {
    throw _BaselineError('$label must be an existing non-link directory.');
  }
  final resolved = Directory(absolute).resolveSymbolicLinksSync();
  _assertNoLinkComponents(resolved);
  return resolved;
}

void _assertNoLinkComponents(String path) {
  final absolute = _withoutMacVarAlias(Directory(path).absolute.path);
  var current =
      Platform.isWindows ? absolute.substring(0, 3) : Platform.pathSeparator;
  final remainder =
      Platform.isWindows ? absolute.substring(3) : absolute.substring(1);
  for (final part in remainder.split(Platform.pathSeparator)) {
    if (part.isEmpty) continue;
    current =
        current.endsWith(Platform.pathSeparator)
            ? '$current$part'
            : '$current${Platform.pathSeparator}$part';
    if (FileSystemEntity.typeSync(current, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const _BaselineError('Symlink path components are forbidden.');
    }
  }
}

String _withoutMacVarAlias(String path) {
  if (Platform.isMacOS && (path == '/var' || path.startsWith('/var/'))) {
    return '/private$path';
  }
  return path;
}

File _safeFile(String root, String relative) {
  final normalized = _strictRelative(relative);
  final path =
      '$root${Platform.pathSeparator}${normalized.replaceAll('/', Platform.pathSeparator)}';
  _requireWithin(root, path, 'path');
  _assertNoLinkComponentsWithin(root, path);
  return File(path);
}

void _assertNoLinkComponentsWithin(String root, String candidate) {
  _requireWithin(root, candidate, 'path');
  final relative = candidate.substring(root.length);
  var current = root;
  for (final part in relative.split(Platform.pathSeparator)) {
    if (part.isEmpty) continue;
    current = '$current${Platform.pathSeparator}$part';
    if (FileSystemEntity.typeSync(current, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const _BaselineError('Symlink path components are forbidden.');
    }
  }
}

void _requireWithin(String root, String candidate, String label) {
  final prefix = '$root${Platform.pathSeparator}';
  if (candidate != root && !candidate.startsWith(prefix)) {
    throw _BaselineError('$label escapes its canonical root.');
  }
}

File _regularFile(String path, String label) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw _BaselineError('$label must be a regular, non-link file.');
  }
  return File(path);
}

Map<String, Object?> _readMap(File file) {
  try {
    final decoded = jsonDecode(utf8.decode(file.readAsBytesSync()));
    if (decoded is! Map) throw const FormatException();
    return decoded.cast<String, Object?>();
  } on FormatException {
    throw _BaselineError('Expected canonical JSON object: ${file.path}');
  }
}

List<Map<String, Object?>> _baselineRecords(Object? raw) {
  if (raw is! List) throw const _BaselineError('paths must be an array.');
  final result = <Map<String, Object?>>[];
  final seen = <String>{};
  for (final value in raw) {
    if (value is! Map) {
      throw const _BaselineError('paths contains an invalid record.');
    }
    final record = value.cast<String, Object?>();
    final path = record['path'];
    if (path is! String ||
        !_isSnapshotRecord(record) ||
        !seen.add(_strictRelative(path))) {
      throw const _BaselineError('paths record is malformed or duplicated.');
    }
    result.add(Map<String, Object?>.from(record));
  }
  return result;
}

List<Map<String, Object?>> _plannedRecords(Object? raw) {
  if (raw is! List) {
    throw const _BaselineError('plannedPaths must be an array.');
  }
  final result = <Map<String, Object?>>[];
  final seen = <String>{};
  for (final value in raw) {
    if (value is! Map) {
      throw const _BaselineError('plannedPaths contains an invalid record.');
    }
    final record = value.cast<String, Object?>();
    final path = record['path'];
    final exists = record['exists'];
    if (path is! String ||
        exists is! bool ||
        !seen.add(_strictRelative(path))) {
      throw const _BaselineError(
        'plannedPaths record is malformed or duplicated.',
      );
    }
    if (exists && !_isSnapshotRecord(record)) {
      throw const _BaselineError(
        'Existing planned path is missing snapshot fields.',
      );
    }
    result.add(Map<String, Object?>.from(record));
  }
  return result;
}

bool _isSnapshotRecord(Map<String, Object?> record) {
  final type = record['type'];
  final mode = record['mode'];
  final size = record['size'];
  final hash = record['sha256'];
  return type is String &&
      const <String>{'file', 'dir', 'link', 'other'}.contains(type) &&
      mode is int &&
      mode >= 0 &&
      size is int &&
      size >= 0 &&
      hash is String &&
      RegExp(r'^[0-9a-f]{64}$').hasMatch(hash);
}

List<String> _nulStrings(List<int> bytes) {
  if (bytes.isEmpty) return const <String>[];
  if (bytes.last != 0) {
    throw const _BaselineError('Expected NUL-delimited Git output.');
  }
  final strings = <String>[];
  var start = 0;
  for (var index = 0; index < bytes.length; index++) {
    if (bytes[index] != 0) continue;
    final record = utf8.decode(
      bytes.sublist(start, index),
      allowMalformed: false,
    );
    if (record.isEmpty) {
      throw const _BaselineError('Git output contains an empty record.');
    }
    strings.add(record);
    start = index + 1;
  }
  return strings;
}

List<int> _runGitBytes(List<String> arguments, String workingDirectory) {
  final result = Process.runSync(
    'git',
    arguments,
    workingDirectory: workingDirectory,
    runInShell: false,
    stdoutEncoding: null,
    stderrEncoding: null,
  );
  if (result.exitCode != 0 || result.stdout is! List<int>) {
    throw const _BaselineError('Unable to inspect Git worktree state.');
  }
  return List<int>.from(result.stdout as List<int>);
}

Map<String, Map<String, Object?>> _walk(Directory root) {
  final result = <String, Map<String, Object?>>{};
  final ignored = <String>{
    '.git',
    '.dart_tool',
    'build',
    '.fvm',
    '.omo',
    '.codegraph',
    '.worktrees',
  };
  void visit(Directory directory) {
    final children =
        directory.listSync(followLinks: false).toList()
          ..sort((left, right) => _compareUtf8(left.path, right.path));
    for (final entity in children) {
      final name =
          entity.uri.pathSegments.where((part) => part.isNotEmpty).last;
      if (entity is Directory && ignored.contains(name)) continue;
      final relative = entity.path
          .substring('${root.absolute.path}${Platform.pathSeparator}'.length)
          .replaceAll(Platform.pathSeparator, '/');
      if (_isEphemeralPath(relative)) continue;
      final stat = entity.statSync();
      final kind = FileSystemEntity.typeSync(entity.path, followLinks: false);
      final type = switch (kind) {
        FileSystemEntityType.file => 'file',
        FileSystemEntityType.directory => 'dir',
        FileSystemEntityType.link => 'link',
        _ => 'other',
      };
      final hash =
          type == 'file'
              ? _sha256File(File(entity.path))
              : type == 'link'
              ? sha256
                  .convert(utf8.encode(Link(entity.path).targetSync()))
                  .toString()
              : sha256.convert(const <int>[]).toString();
      result[relative] = <String, Object?>{
        'path': relative,
        'type': type,
        'mode': stat.mode & 0x0fff,
        'size': stat.size,
        'sha256': hash,
      };
      if (entity is Directory) visit(entity);
    }
  }

  visit(root);
  return result;
}

bool _recordMatches(Map<String, Object?> left, Map<String, Object?> right) {
  if (left['type'] != right['type'] || left['mode'] != right['mode']) {
    return false;
  }
  if (left['type'] == 'dir') return true;
  return left['size'] == right['size'] && left['sha256'] == right['sha256'];
}

bool _isParentOfAllowed(String path, Set<String> allowed) =>
    allowed.any((entry) => entry.startsWith('$path/'));

bool _isTodoOneResolverLock(String path) => const {
  'ios/Runner.xcworkspace/xcshareddata/swiftpm/Package.resolved',
  'ios/Runner.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved',
}.contains(path);

bool _isEphemeralPath(String path) {
  const exact = <String>{
    '.flutter-plugins-dependencies',
    'android/app/src/main/java/io/flutter/plugins/GeneratedPluginRegistrant.java',
    'ios/Flutter/Generated.xcconfig',
    'ios/Flutter/flutter_export_environment.sh',
    'ios/Runner/GeneratedPluginRegistrant.m',
  };
  if (exact.contains(path)) return true;
  const prefixes = <String>[
    '.codegraph/',
    '.omo/',
    'apps/mobile/.omo/',
    '.worktrees/',
    'ios/Flutter/ephemeral/',
  ];
  return path == '.codegraph' ||
      path == '.omo' ||
      path == 'apps/mobile/.omo' ||
      path == '.worktrees' ||
      prefixes.any(path.startsWith);
}

void _verifyBootstrap(String attempt) {
  final bootstrap = _readMap(
    _regularFile('$attempt/baseline/bootstrap-sha256.json', 'bootstrap'),
  );
  if (bootstrap['schemaVersion'] != 1 || bootstrap['files'] is! List) {
    throw const _BaselineError('Bootstrap hash manifest is invalid.');
  }
  for (final value in bootstrap['files']! as List) {
    if (value is! Map) {
      throw const _BaselineError('Bootstrap hash entry is invalid.');
    }
    final row = value.cast<String, Object?>();
    final path = row['path'];
    final expected = row['sha256'];
    if (path is! String ||
        expected is! String ||
        _sha256File(
              _regularFile(
                _safeFile('$attempt/baseline', path).path,
                'bootstrap artifact',
              ),
            ) !=
            expected) {
      throw const _BaselineError('Bootstrap artifact hash mismatch.');
    }
  }
}

void _verifyOriginalSnapshots(
  String attempt,
  Map<String, Object?> originalFiles,
) {
  if (originalFiles['schemaVersion'] != 1 || originalFiles['files'] is! List) {
    throw const _BaselineError('Original file snapshot manifest is invalid.');
  }
  for (final value in originalFiles['files']! as List) {
    if (value is! Map) {
      throw const _BaselineError('Original snapshot entry is invalid.');
    }
    final row = value.cast<String, Object?>();
    final path = row['path'];
    final expected = row['sha256'];
    if (path is! String ||
        expected is! String ||
        _sha256File(
              _regularFile(
                _safeFile('$attempt/baseline/original-files', path).path,
                'original snapshot',
              ),
            ) !=
            expected) {
      throw const _BaselineError('Original snapshot hash mismatch.');
    }
  }
}

Future<int> _runForwarded(List<String> command, String workingDirectory) async {
  final process = await Process.start(
    command.first,
    command.sublist(1),
    workingDirectory: workingDirectory,
    runInShell: false,
  );
  await Future.wait<void>(<Future<void>>[
    stdout.addStream(process.stdout),
    stderr.addStream(process.stderr),
  ]);
  final exitCode = await process.exitCode;
  return exitCode < 0 ? 128 + -exitCode : exitCode;
}

List<String> _dartPaths(Directory root) {
  final paths = <String>[];
  for (final name in <String>[
    'lib',
    'test',
    'integration_test',
    'test_driver',
    'scripts',
    'tool',
  ]) {
    final directory = Directory('${root.path}${Platform.pathSeparator}$name');
    if (!directory.existsSync()) continue;
    for (final entity in directory.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File ||
          !entity.path.endsWith('.dart') ||
          entity.path.endsWith('.freezed.dart') ||
          entity.path.endsWith('.g.dart')) {
        continue;
      }
      paths.add(
        entity.path.substring(
          '${root.absolute.path}${Platform.pathSeparator}'.length,
        ),
      );
    }
  }
  paths.sort(_compareUtf8);
  return paths;
}

List<int> _readRegularFile(String path) =>
    _regularFile(path, 'file').readAsBytesSync();

String _sha256File(File file) =>
    sha256.convert(file.readAsBytesSync()).toString();

void _writeAtomic(File destination, List<int> bytes) {
  destination.parent.createSync(recursive: true);
  final temporary = File(
    '${destination.path}.tmp-$pid-${DateTime.now().microsecondsSinceEpoch}',
  );
  try {
    temporary.writeAsBytesSync(bytes, flush: true);
    Process.runSync('/bin/chmod', <String>['600', temporary.path]);
    temporary.renameSync(destination.path);
  } finally {
    if (temporary.existsSync()) temporary.deleteSync();
  }
}

String _canonicalJson(Object? value) {
  if (value is Map) {
    final entries =
        value.entries
            .map((entry) => MapEntry(entry.key.toString(), entry.value))
            .toList()
          ..sort((left, right) => left.key.compareTo(right.key));
    return '{${entries.map((entry) => '${jsonEncode(entry.key)}:${_canonicalJson(entry.value)}').join(',')}}';
  }
  if (value is List) return '[${value.map(_canonicalJson).join(',')}]';
  return jsonEncode(value);
}

int _compareUtf8(String left, String right) {
  final a = utf8.encode(left);
  final b = utf8.encode(right);
  final length = a.length < b.length ? a.length : b.length;
  for (var index = 0; index < length; index++) {
    final comparison = a[index].compareTo(b[index]);
    if (comparison != 0) return comparison;
  }
  return a.length.compareTo(b.length);
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}

bool _stringListsEqual(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}

class _BaselineError implements Exception {
  const _BaselineError(this.message);

  final String message;
}
