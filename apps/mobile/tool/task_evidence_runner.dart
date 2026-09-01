import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

Future<void> main(List<String> arguments) async {
  try {
    final request = _Request.parse(arguments);
    exit(await request.run());
  } on _ReceiptError catch (error) {
    stderr.writeln(error.message);
    exit(65);
  }
}

class _Request {
  const _Request({
    required this.plan,
    required this.rules,
    required this.attemptRoot,
    required this.task,
    required this.phase,
    required this.rule,
    required this.expectExit,
    required this.logicalArgv,
  });

  final String plan;
  final String rules;
  final String attemptRoot;
  final int task;
  final String phase;
  final String rule;
  final String expectExit;
  final List<String> logicalArgv;

  static _Request parse(List<String> arguments) {
    final separator = arguments.indexOf('--');
    if (separator < 0 || separator == arguments.length - 1) {
      throw const _ReceiptError('Expected -- followed by logical argv tokens.');
    }
    final values = <String, String>{};
    const allowed = <String>{
      '--plan',
      '--rules',
      '--attempt-root',
      '--task',
      '--phase',
      '--rule',
      '--expect-exit',
    };
    for (var index = 0; index < separator; index++) {
      final option = arguments[index];
      if (!allowed.contains(option) ||
          values.containsKey(option) ||
          ++index >= separator) {
        throw _ReceiptError('Invalid runner option: $option');
      }
      values[option] = arguments[index];
    }
    final task = int.tryParse(_required(values, '--task'));
    if (task == null || task < 1 || task > 8) {
      throw const _ReceiptError('--task must be 1 through 8.');
    }
    final phase = _required(values, '--phase');
    if (phase != 'baseline' && phase != 'red' && phase != 'green') {
      throw const _ReceiptError('--phase must be baseline, red, or green.');
    }
    final expectExit = _required(values, '--expect-exit');
    if (expectExit != 'zero' && expectExit != 'nonzero') {
      throw const _ReceiptError('--expect-exit must be zero or nonzero.');
    }
    return _Request(
      plan: _required(values, '--plan'),
      rules: _required(values, '--rules'),
      attemptRoot: _required(values, '--attempt-root'),
      task: task,
      phase: phase,
      rule: _required(values, '--rule'),
      expectExit: expectExit,
      logicalArgv: arguments.sublist(separator + 1),
    );
  }

  Future<int> run() async {
    final planPath = await _canonicalRegularFile(plan, 'plan');
    final attempt = await _canonicalDirectory(attemptRoot, 'attempt-root');
    final roots = await _Roots.fromCurrentDirectory();
    final rulesPath = await _canonicalRegularFile(rules, 'rules');
    final rulesFile = _regularFile(rulesPath, 'rules');
    final rulesSha256 = sha256.convert(rulesFile.readAsBytesSync()).toString();
    final ruleDocument = _readMap(rulesFile);
    final ruleEntry = _Rule.find(ruleDocument, rule, task, phase);
    if ((task == 1) != (phase == 'baseline')) {
      throw const _ReceiptError(
        'Only Task 1 uses baseline; Tasks 2-8 require red or green.',
      );
    }
    if (ruleEntry.expectExit != expectExit ||
        !_stringListsEqual(ruleEntry.argv, logicalArgv)) {
      throw const _ReceiptError(
        'Rule does not match task/phase/expected logical argv.',
      );
    }
    final planSha = _boundPlanHash(planPath);
    if (task == 1) {
      _verifyTaskOneRefreshIdentity(
        attempt,
        planPath,
        planSha,
        rulesPath,
        rulesSha256,
        rule,
      );
    } else {
      _verifyBoundPlan(attempt, planPath, planSha);
      _verifyBoundTrustedInputs(attempt, roots.mobile);
      _verifyBoundRules(attempt, rulesPath, rulesSha256);
    }
    final resolvedArgv = logicalArgv
        .map((token) => _resolveToken(token, roots, attempt))
        .toList(growable: false);
    _assertEvidenceDestinations(attempt, task, phase);
    final started = DateTime.now().toUtc();
    final child = await _run(resolvedArgv, roots.mobile);
    final finished = DateTime.now().toUtc();
    final expectsSuccess = expectExit == 'zero';
    if ((child.exitCode == 0) != expectsSuccess) {
      _forwardRedacted(child);
      throw _ReceiptError(
        'Child exit ${child.exitCode} does not satisfy $expectExit.',
      );
    }
    final marker = ruleEntry.redMarker;
    if (phase == 'red') {
      if (marker == null ||
          !utf8
              .decode(<int>[
                ...child.stdout,
                ...child.stderr,
              ], allowMalformed: true)
              .contains(marker)) {
        _forwardRedacted(child);
        throw const _ReceiptError(
          'RED output does not contain its exact marker.',
        );
      }
    }
    final stdoutBytes = _redactBytes(child.stdout);
    final stderrBytes = _redactBytes(child.stderr);
    final stdoutArtifact = _writeOutputArtifact(
      attempt,
      task,
      phase,
      'stdout',
      stdoutBytes,
    );
    final stderrArtifact = _writeOutputArtifact(
      attempt,
      task,
      phase,
      'stderr',
      stderrBytes,
    );
    final artifacts = _captureArtifacts(attempt, ruleEntry.artifacts);
    final receipt = <String, Object?>{
      'schemaVersion': 1,
      'task': task,
      'phase': phase,
      'rule': rule,
      'planPath': planPath,
      'planSha256': planSha,
      'rulesPath': rulesPath,
      'rulesSha256': rulesSha256,
      'cwdToken': '@mobileRoot',
      'logicalArgv': logicalArgv,
      'resolvedArgv': resolvedArgv,
      'startedAtUtc': started.toIso8601String(),
      'finishedAtUtc': finished.toIso8601String(),
      'exitCode': child.exitCode,
      'stdoutSha256': stdoutArtifact['sha256'],
      'stderrSha256': stderrArtifact['sha256'],
      'stdoutArtifact': stdoutArtifact,
      'stderrArtifact': stderrArtifact,
      'artifacts': artifacts,
      if (marker != null) 'redMarker': marker,
      if (task == 1) 'trustedInputs': _captureTrustedInputs(roots.mobile),
    };
    _writeAtomic(
      File('$attempt/${_receiptRelativePath(task, phase)}'),
      utf8.encode('${_canonicalJson(receipt)}\n'),
      allowExistingRegularFile: task == 1 && phase == 'baseline',
    );
    return 0;
  }
}

const _trustedInputPaths = <String>[
  'pubspec.yaml',
  'pubspec.lock',
  'tool/artifact_writer.dart',
  'tool/worktree_baseline.dart',
  'tool/worktree_baseline.schema.json',
  'tool/worktree_edit_allowlist.json',
  'tool/task_evidence_runner.dart',
  'tool/task_receipt_schema.json',
  'tool/task_receipt_rules.json',
  'tool/verify_task_receipts.dart',
  'tool/qa_surface_oracle.json',
  'tool/terminology_policy_oracle.json',
  'tool/terminology_audit.dart',
  'tool/verify_dependency_pins.dart',
];

List<Map<String, Object?>> _captureTrustedInputs(String mobileRoot) {
  return _trustedInputPaths
      .map((relative) {
        final file = _regularFileWithin(
          mobileRoot,
          relative,
          'trusted Task-1 input',
        );
        final bytes = file.readAsBytesSync();
        return <String, Object?>{
          'path': relative,
          'size': bytes.length,
          'sha256': sha256.convert(bytes).toString(),
        };
      })
      .toList(growable: false);
}

Map<String, Object?> _writeOutputArtifact(
  String attempt,
  int task,
  String phase,
  String stream,
  List<int> bytes,
) {
  final relative = _outputRelativePath(task, phase, stream);
  _writeAtomic(
    File('$attempt/$relative'),
    bytes,
    allowExistingRegularFile: task == 1 && phase == 'baseline',
  );
  return <String, Object?>{
    'path': relative,
    'size': bytes.length,
    'sha256': sha256.convert(bytes).toString(),
  };
}

String _receiptRelativePath(int task, String phase) =>
    'receipts/task-$task-$phase.json';

String _outputRelativePath(int task, String phase, String stream) =>
    'receipts/output/task-$task-$phase.$stream';

void _assertEvidenceDestinations(String attempt, int task, String phase) {
  final allowExistingRegularFile = task == 1 && phase == 'baseline';
  for (final relative in <String>[
    _outputRelativePath(task, phase, 'stdout'),
    _outputRelativePath(task, phase, 'stderr'),
    _receiptRelativePath(task, phase),
  ]) {
    final destination = File(
      '$attempt${Platform.pathSeparator}${relative.replaceAll('/', Platform.pathSeparator)}',
    );
    _assertNoLinkComponents(destination.parent.path);
    final type = FileSystemEntity.typeSync(
      destination.path,
      followLinks: false,
    );
    if (type == FileSystemEntityType.notFound ||
        (allowExistingRegularFile && type == FileSystemEntityType.file)) {
      continue;
    }
    throw _ReceiptError('Evidence destination is not replaceable: $relative');
  }
}

Uint8List _redactBytes(Uint8List bytes) => Uint8List.fromList(
  utf8.encode(_redact(utf8.decode(bytes, allowMalformed: true))),
);

String _redact(String value) {
  return value
      .replaceAllMapped(
        RegExp(
          r'(authorization\s*:\s*bearer\s+|bearer\s+)[^\s]+',
          caseSensitive: false,
        ),
        (match) => '${match.group(1)}[REDACTED]',
      )
      .replaceAllMapped(
        RegExp(
          r'''(["']?[A-Z][A-Z0-9_]*(?:TOKEN|SECRET|PASSWORD|KEY)["']?\s*[=:]\s*["']?)[^"'\s,}&]+''',
          caseSensitive: false,
          multiLine: true,
        ),
        (match) => '${match.group(1)}[REDACTED]',
      )
      .replaceAllMapped(
        RegExp(
          r'([?&](?:access_token|token|id_token|refresh_token|secret|password|api_key|key|code)=)[^&#\s]+',
          caseSensitive: false,
        ),
        (match) => '${match.group(1)}[REDACTED]',
      );
}

class _Rule {
  const _Rule({
    required this.expectExit,
    required this.argv,
    required this.artifacts,
    required this.redMarker,
  });

  final String expectExit;
  final List<String> argv;
  final List<String> artifacts;
  final String? redMarker;

  static _Rule find(
    Map<String, Object?> document,
    String id,
    int task,
    String phase,
  ) {
    if (document['schemaVersion'] != 1 || document['rules'] is! List) {
      throw const _ReceiptError('Rules schema is invalid.');
    }
    final matches = <Map<String, Object?>>[];
    for (final value in document['rules']! as List) {
      if (value is! Map) throw const _ReceiptError('Invalid rule entry.');
      final entry = value.cast<String, Object?>();
      if (entry['task'] == task && entry['phase'] == phase) {
        matches.add(entry);
      }
    }
    if (matches.length != 1 || matches.single['id'] != id) {
      throw const _ReceiptError('Rule identity is missing or ambiguous.');
    }
    final entry = matches.single;
    final expectExit = entry['expectExit'];
    final argv = entry['argv'];
    final artifacts = entry['artifacts'];
    if (expectExit is! String || argv is! List || artifacts is! List) {
      throw const _ReceiptError('Rule shape is invalid.');
    }
    final marker = entry['redMarker'];
    if (marker != null && marker is! String) {
      throw const _ReceiptError('Rule marker is invalid.');
    }
    return _Rule(
      expectExit: expectExit,
      argv: _strings(argv, 'rule argv'),
      artifacts: _strings(artifacts, 'rule artifacts'),
      redMarker: marker as String?,
    );
  }
}

class _Roots {
  const _Roots(this.git, this.mobile);

  final String git;
  final String mobile;

  static Future<_Roots> fromCurrentDirectory() async {
    final mobile = await Directory.current.resolveSymbolicLinks();
    final gitResult = await Process.run(
      'git',
      const <String>['rev-parse', '--show-toplevel'],
      workingDirectory: mobile,
      runInShell: false,
    );
    if (gitResult.exitCode != 0 || gitResult.stdout is! String) {
      throw const _ReceiptError(
        'Runner cwd must be the canonical mobile root.',
      );
    }
    final gitRaw = (gitResult.stdout as String).trim();
    if (gitRaw.isEmpty) {
      throw const _ReceiptError(
        'Runner cwd must be the canonical mobile root.',
      );
    }
    final git = await _canonicalDirectory(gitRaw, 'git root');
    if (mobile !=
            '$git${Platform.pathSeparator}apps${Platform.pathSeparator}mobile' ||
        FileSystemEntity.typeSync(
              '$mobile${Platform.pathSeparator}pubspec.yaml',
              followLinks: false,
            ) !=
            FileSystemEntityType.file) {
      throw const _ReceiptError('Unable to resolve canonical git root.');
    }
    return _Roots(git, mobile);
  }
}

class _Child {
  const _Child(this.exitCode, this.stdout, this.stderr);

  final int exitCode;
  final Uint8List stdout;
  final Uint8List stderr;
}

Future<_Child> _run(List<String> argv, String cwd) async {
  try {
    final process = await Process.start(
      argv.first,
      argv.sublist(1),
      workingDirectory: cwd,
      runInShell: false,
    );
    final streams = await Future.wait<Uint8List>(<Future<Uint8List>>[
      _collect(process.stdout),
      _collect(process.stderr),
    ]);
    final exitCode = await process.exitCode;
    return _Child(
      exitCode < 0 ? 128 + -exitCode : exitCode,
      streams[0],
      streams[1],
    );
  } on ProcessException catch (error) {
    return _Child(
      127,
      Uint8List(0),
      Uint8List.fromList(utf8.encode(error.message)),
    );
  }
}

Future<Uint8List> _collect(Stream<List<int>> stream) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    bytes.add(chunk);
  }
  return bytes.takeBytes();
}

String _resolveToken(String token, _Roots roots, String attempt) {
  if (token.contains(r'$') || token.contains('`')) {
    throw const _ReceiptError(
      'Literal shell interpolation is forbidden in logical argv.',
    );
  }
  const placeholders = <String, String>{
    '@gitRoot': 'git',
    '@mobileRoot': 'mobile',
    '@attemptRoot': 'attempt',
  };
  for (final entry in placeholders.entries) {
    if (token == entry.key || token.startsWith('${entry.key}/')) {
      final root = switch (entry.value) {
        'git' => roots.git,
        'mobile' => roots.mobile,
        _ => attempt,
      };
      final suffix = token.substring(entry.key.length);
      if (suffix.contains('..') || suffix.contains('\\')) {
        throw const _ReceiptError('Placeholder suffix escapes its root.');
      }
      return '$root$suffix';
    }
  }
  if (token.contains('@')) {
    throw const _ReceiptError('Unknown logical argv placeholder.');
  }
  return token;
}

String _boundPlanHash(String planPath) =>
    sha256.convert(_canonicalPlanBytes(planPath)).toString();

List<int> _canonicalPlanBytes(String planPath) {
  final source = utf8.decode(
    _regularFile(planPath, 'plan').readAsBytesSync(),
    allowMalformed: false,
  );
  final normalized = source.replaceAllMapped(
    RegExp(r'^- \[x\] ((?:[1-8]|F[1-4])\.)', multiLine: true),
    (match) => '- [ ] ${match.group(1)}',
  );
  return utf8.encode(normalized);
}

void _verifyBoundPlan(String attempt, String planPath, String currentHash) {
  final receipt = _readMap(
    _regularFile(
      '$attempt/receipts/task-1-baseline.json',
      'task-1 baseline receipt',
    ),
  );
  if (receipt['planPath'] != planPath || receipt['planSha256'] != currentHash) {
    throw const _ReceiptError(
      'Current plan bytes do not match the Task-1 baseline receipt.',
    );
  }
}

void _verifyBoundTrustedInputs(String attempt, String mobileRoot) {
  final receipt = _readMap(
    _regularFile(
      '$attempt/receipts/task-1-baseline.json',
      'task-1 baseline receipt',
    ),
  );
  final bound = receipt['trustedInputs'];
  if (bound is! List) {
    throw const _ReceiptError('Task-1 trusted inputs are missing.');
  }
  final current = _captureTrustedInputs(mobileRoot);
  if (_canonicalJson(bound) != _canonicalJson(current)) {
    throw const _ReceiptError('Task-1 trusted inputs changed after baseline.');
  }
}

void _verifyBoundRules(String attempt, String rulesPath, String rulesSha256) {
  final receipt = _readMap(
    _regularFile(
      '$attempt/receipts/task-1-baseline.json',
      'task-1 baseline receipt',
    ),
  );
  if (receipt['rulesPath'] != rulesPath ||
      receipt['rulesSha256'] != rulesSha256) {
    throw const _ReceiptError('Task-1 rules changed after baseline.');
  }
}

void _verifyTaskOneRefreshIdentity(
  String attempt,
  String planPath,
  String planSha256,
  String rulesPath,
  String rulesSha256,
  String rule,
) {
  final receiptFile = File('$attempt/receipts/task-1-baseline.json');
  final type = FileSystemEntity.typeSync(receiptFile.path, followLinks: false);
  if (type == FileSystemEntityType.notFound) return;
  if (type != FileSystemEntityType.file) {
    throw const _ReceiptError('Task-1 baseline receipt is not a regular file.');
  }
  final receipt = _readMap(receiptFile);
  if (receipt['schemaVersion'] != 1 ||
      receipt['task'] != 1 ||
      receipt['phase'] != 'baseline' ||
      receipt['rule'] != rule ||
      receipt['planPath'] != planPath ||
      receipt['planSha256'] != planSha256 ||
      receipt['rulesPath'] != rulesPath ||
      receipt['rulesSha256'] != rulesSha256) {
    throw const _ReceiptError(
      'Task-1 baseline receipt identity changed before refresh.',
    );
  }
}

List<Map<String, Object?>> _captureArtifacts(
  String attempt,
  List<String> paths,
) {
  final artifacts = <Map<String, Object?>>[];
  final seen = <String>{};
  for (final raw in paths) {
    final path = _strictRelative(raw);
    if (!seen.add(path)) throw _ReceiptError('Duplicate rule artifact: $path');
    final file = _regularFileWithin(attempt, path, 'rule artifact');
    artifacts.add(<String, Object?>{
      'path': path,
      'size': file.lengthSync(),
      'sha256': sha256.convert(file.readAsBytesSync()).toString(),
    });
  }
  return artifacts;
}

void _forwardRedacted(_Child child) {
  final stdoutBytes = _redactBytes(child.stdout);
  final stderrBytes = _redactBytes(child.stderr);
  if (stdoutBytes.isNotEmpty) {
    stdout.write(utf8.decode(stdoutBytes, allowMalformed: true));
  }
  if (stderrBytes.isNotEmpty) {
    stderr.write(utf8.decode(stderrBytes, allowMalformed: true));
  }
}

String _required(Map<String, String> values, String key) {
  final value = values[key];
  if (value == null || value.isEmpty) throw _ReceiptError('Missing $key.');
  return value;
}

List<String> _strings(List values, String label) {
  if (values.any((value) => value is! String)) {
    throw _ReceiptError('$label must contain strings.');
  }
  return values.cast<String>();
}

Future<String> _canonicalRegularFile(String path, String label) async {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw _ReceiptError('$label must be a regular, non-link file.');
  }
  _assertNoLinkComponents(path);
  return File(path).resolveSymbolicLinks();
}

Future<String> _canonicalDirectory(String path, String label) async {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.directory) {
    throw _ReceiptError('$label must be a regular, non-link directory.');
  }
  _assertNoLinkComponents(path);
  return Directory(path).resolveSymbolicLinks();
}

File _regularFile(String path, String label) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw _ReceiptError('$label must be a regular, non-link file.');
  }
  return File(path);
}

File _regularFileWithin(String root, String relative, String label) {
  final normalized = _strictRelative(relative);
  final candidate =
      '$root${Platform.pathSeparator}${normalized.replaceAll('/', Platform.pathSeparator)}';
  _assertNoLinkComponents(candidate);
  return _regularFile(candidate, label);
}

void _assertNoLinkComponents(String path) {
  var absolute = File(path).absolute.path;
  if (Platform.isMacOS &&
      (absolute == '/var' || absolute.startsWith('/var/'))) {
    absolute = '/private$absolute';
  }
  var current = Platform.isWindows ? absolute.substring(0, 3) : '/';
  final remaining =
      Platform.isWindows ? absolute.substring(3) : absolute.substring(1);
  for (final segment in remaining.split(Platform.pathSeparator)) {
    if (segment.isEmpty) continue;
    current =
        current.endsWith(Platform.pathSeparator)
            ? '$current$segment'
            : '$current${Platform.pathSeparator}$segment';
    if (FileSystemEntity.typeSync(current, followLinks: false) ==
        FileSystemEntityType.link) {
      throw const _ReceiptError('Symlink components are forbidden.');
    }
  }
}

String _strictRelative(String path) {
  if (path.isEmpty || path.startsWith('/') || path.contains('\\')) {
    throw _ReceiptError('Artifact path must be relative.');
  }
  if (path
      .split('/')
      .any((part) => part.isEmpty || part == '.' || part == '..')) {
    throw _ReceiptError('Artifact path escapes attempt root.');
  }
  return path;
}

Map<String, Object?> _readMap(File file) {
  try {
    final decoded = jsonDecode(utf8.decode(file.readAsBytesSync()));
    if (decoded is! Map) throw const FormatException();
    return decoded.cast<String, Object?>();
  } on FormatException {
    throw _ReceiptError('Expected a JSON object: ${file.path}');
  }
}

bool _stringListsEqual(List<String> left, List<String> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

void _writeAtomic(
  File destination,
  List<int> bytes, {
  required bool allowExistingRegularFile,
}) {
  _assertNoLinkComponents(destination.parent.path);
  destination.parent.createSync(recursive: true);
  _assertNoLinkComponents(destination.parent.path);
  _assertReplaceableEvidenceDestination(destination, allowExistingRegularFile);
  final temporary = File(
    '${destination.path}.tmp-$pid-${DateTime.now().microsecondsSinceEpoch}',
  );
  try {
    temporary.writeAsBytesSync(bytes, flush: true);
    final chmod = Process.runSync('/bin/chmod', <String>[
      '600',
      temporary.path,
    ]);
    if (chmod.exitCode != 0) {
      throw _ReceiptError('Unable to make evidence artifact private.');
    }
    _assertReplaceableEvidenceDestination(
      destination,
      allowExistingRegularFile,
    );
    temporary.renameSync(destination.path);
  } finally {
    if (temporary.existsSync()) temporary.deleteSync();
  }
}

void _assertReplaceableEvidenceDestination(
  File destination,
  bool allowExistingRegularFile,
) {
  final type = FileSystemEntity.typeSync(destination.path, followLinks: false);
  if (type == FileSystemEntityType.notFound ||
      (allowExistingRegularFile && type == FileSystemEntityType.file)) {
    return;
  }
  throw _ReceiptError(
    'Evidence destination is not replaceable: ${destination.path}',
  );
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

class _ReceiptError implements Exception {
  const _ReceiptError(this.message);

  final String message;
}
