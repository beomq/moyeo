import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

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

Future<void> main(List<String> arguments) async {
  try {
    _Request.parse(arguments).verify();
  } on _VerificationError catch (error) {
    stderr.writeln(error.message);
    exit(65);
  }
}

class _Request {
  const _Request({
    required this.plan,
    required this.directory,
    required this.baselineTasks,
    required this.redGreenTasks,
  });

  final String plan;
  final String directory;
  final Set<int> baselineTasks;
  final Set<int> redGreenTasks;

  static _Request parse(List<String> arguments) {
    final values = <String, String>{};
    const allowed = <String>{
      '--plan',
      '--dir',
      '--required-baseline',
      '--required-red-green',
    };
    for (var index = 0; index < arguments.length; index++) {
      final option = arguments[index];
      if (!allowed.contains(option) ||
          values.containsKey(option) ||
          ++index >= arguments.length) {
        throw _VerificationError('Invalid verifier option: $option');
      }
      values[option] = arguments[index];
    }
    return _Request(
      plan: _required(values, '--plan'),
      directory: _required(values, '--dir'),
      baselineTasks: _tasks(_required(values, '--required-baseline')),
      redGreenTasks:
          values.containsKey('--required-red-green')
              ? _tasks(values['--required-red-green']!)
              : const <int>{},
    );
  }

  void verify() {
    final roots = _Roots.fromCurrentDirectory();
    final planFile = _regularFile(plan, 'plan');
    final planPath = planFile.resolveSymbolicLinksSync();
    final planSha = _planHash(planFile);
    final receipts = _canonicalDirectory(directory, 'receipt dir');
    final attempt = _canonicalDirectory(
      Directory(receipts).parent.path,
      'attempt root',
    );
    if (receipts != '$attempt${Platform.pathSeparator}receipts') {
      throw const _VerificationError(
        'Receipt directory must be the canonical receipts child of attempt root.',
      );
    }
    final rulesFile = _regularFileWithin(
      roots.mobile,
      'tool/task_receipt_rules.json',
      'task receipt rules',
    );
    final rulesPath = rulesFile.resolveSymbolicLinksSync();
    _assertNoLinkComponents(rulesPath);
    final rulesSha256 = sha256.convert(rulesFile.readAsBytesSync()).toString();
    final rules = _Rules.read(rulesFile);
    final expected = <String, _Rule>{};
    for (final task in baselineTasks) {
      expected['task-$task-baseline.json'] = rules.require(task, 'baseline');
    }
    for (final task in redGreenTasks) {
      expected['task-$task-red.json'] = rules.require(task, 'red');
      expected['task-$task-green.json'] = rules.require(task, 'green');
    }

    final timings = <_ReceiptTiming>[];
    final seen = <String>{};
    for (final entity in Directory(receipts).listSync(followLinks: false)) {
      final name = _basename(entity.path);
      if (name == 'output' &&
          FileSystemEntity.typeSync(entity.path, followLinks: false) ==
              FileSystemEntityType.directory) {
        _assertNoLinkComponents(entity.path);
        continue;
      }
      if (entity is! File ||
          FileSystemEntity.typeSync(entity.path, followLinks: false) !=
              FileSystemEntityType.file) {
        throw _VerificationError(
          'Receipt directory contains a non-regular entry: $name',
        );
      }
      final rule = expected[name];
      if (rule == null || !seen.add(name)) {
        throw _VerificationError('Unexpected or duplicate receipt: $name');
      }
      timings.add(
        _verifyReceipt(
          entity,
          rule,
          planPath,
          planSha,
          rulesPath,
          rulesSha256,
          roots,
          attempt,
        ),
      );
    }
    if (seen.length != expected.length) {
      throw const _VerificationError('Required receipt is missing.');
    }
    _verifyOutputDirectory(
      receipts,
      timings.expand((timing) => timing.outputPaths).toSet(),
    );
    _verifyOrdering(timings);
  }
}

class _Rules {
  const _Rules(this.rules);

  final List<_Rule> rules;

  static _Rules read(File file) {
    final document = _readMap(file);
    final rawRules = document['rules'];
    if (document['schemaVersion'] != 1 || rawRules is! List) {
      throw const _VerificationError('Task receipt rules schema is invalid.');
    }
    final rules = <_Rule>[];
    for (final raw in rawRules) {
      if (raw is! Map) {
        throw const _VerificationError('Task receipt rule is invalid.');
      }
      rules.add(_Rule.fromMap(raw.cast<String, Object?>()));
    }
    return _Rules(rules);
  }

  _Rule require(int task, String phase) {
    final matches = rules
        .where((rule) => rule.task == task && rule.phase == phase)
        .toList(growable: false);
    if (matches.length != 1) {
      throw _VerificationError('Expected one rule for task $task $phase.');
    }
    return matches.single;
  }
}

class _Rule {
  const _Rule({
    required this.id,
    required this.task,
    required this.phase,
    required this.expectExit,
    required this.argv,
    required this.artifacts,
    required this.redMarker,
  });

  final String id;
  final int task;
  final String phase;
  final String expectExit;
  final List<String> argv;
  final List<String> artifacts;
  final String? redMarker;

  static _Rule fromMap(Map<String, Object?> value) {
    final id = value['id'];
    final task = value['task'];
    final phase = value['phase'];
    final expectExit = value['expectExit'];
    final argv = value['argv'];
    final artifacts = value['artifacts'];
    final marker = value['redMarker'];
    if (id is! String ||
        task is! int ||
        task < 1 ||
        task > 8 ||
        phase is! String ||
        !const <String>{'baseline', 'red', 'green'}.contains(phase) ||
        expectExit is! String ||
        !const <String>{'zero', 'nonzero'}.contains(expectExit) ||
        argv is! List ||
        artifacts is! List ||
        (marker != null && marker is! String)) {
      throw const _VerificationError('Task receipt rule fields are invalid.');
    }
    if ((phase == 'red') != (marker is String)) {
      throw const _VerificationError('Task receipt RED marker is invalid.');
    }
    return _Rule(
      id: id,
      task: task,
      phase: phase,
      expectExit: expectExit,
      argv: _stringList(argv, 'rule argv'),
      artifacts: _stringList(artifacts, 'rule artifacts'),
      redMarker: marker as String?,
    );
  }
}

_ReceiptTiming _verifyReceipt(
  File file,
  _Rule rule,
  String planPath,
  String planSha,
  String rulesPath,
  String rulesSha256,
  _Roots roots,
  String attempt,
) {
  final receipt = _readMap(file);
  const required = <String>{
    'schemaVersion',
    'task',
    'phase',
    'rule',
    'planPath',
    'planSha256',
    'rulesPath',
    'rulesSha256',
    'cwdToken',
    'logicalArgv',
    'resolvedArgv',
    'startedAtUtc',
    'finishedAtUtc',
    'exitCode',
    'stdoutSha256',
    'stderrSha256',
    'stdoutArtifact',
    'stderrArtifact',
    'artifacts',
  };
  final optional = <String>{
    if (rule.phase == 'red') 'redMarker',
    if (rule.task == 1) 'trustedInputs',
  };
  if (!receipt.keys.toSet().containsAll(required) ||
      receipt.keys.any(
        (key) => !required.contains(key) && !optional.contains(key),
      ) ||
      receipt['schemaVersion'] != 1 ||
      receipt['task'] != rule.task ||
      receipt['phase'] != rule.phase ||
      receipt['rule'] != rule.id ||
      receipt['planPath'] != planPath ||
      receipt['planSha256'] != planSha ||
      receipt['rulesPath'] != rulesPath ||
      receipt['rulesSha256'] != rulesSha256 ||
      receipt['cwdToken'] != '@mobileRoot') {
    throw _VerificationError('Receipt identity is invalid: ${file.path}');
  }
  final logical = _stringList(receipt['logicalArgv'], 'logicalArgv');
  final resolved = _stringList(receipt['resolvedArgv'], 'resolvedArgv');
  if (!_sameStrings(logical, rule.argv) ||
      !_sameStrings(resolved, _resolveTokens(logical, roots, attempt))) {
    throw _VerificationError('Receipt argv contract is invalid: ${file.path}');
  }
  final exitCode = receipt['exitCode'];
  if (exitCode is! int || ((exitCode == 0) != (rule.expectExit == 'zero'))) {
    throw _VerificationError('Receipt exit contract is invalid: ${file.path}');
  }
  if (rule.phase == 'red') {
    if (receipt['redMarker'] != rule.redMarker) {
      throw _VerificationError('RED receipt marker is invalid: ${file.path}');
    }
  }
  _verifyHash(receipt['stdoutSha256'], 'stdoutSha256');
  _verifyHash(receipt['stderrSha256'], 'stderrSha256');
  final stdout = _verifyStoredOutput(
    receipt['stdoutArtifact'],
    attempt,
    receipt['stdoutSha256'] as String,
  );
  final stderr = _verifyStoredOutput(
    receipt['stderrArtifact'],
    attempt,
    receipt['stderrSha256'] as String,
  );
  if (rule.phase == 'red') {
    final output = utf8.decode(<int>[
      ...stdout,
      ...stderr,
    ], allowMalformed: true);
    if (!output.contains(rule.redMarker!)) {
      throw _VerificationError('RED output marker is absent: ${file.path}');
    }
  }
  _verifyRuleArtifacts(receipt['artifacts'], rule.artifacts, attempt);
  if (rule.task == 1) {
    _verifyTrustedInputs(receipt['trustedInputs'], roots.mobile);
  }
  final timing = _receiptTiming(receipt, file);
  return _ReceiptTiming(rule.task, rule.phase, timing.$1, timing.$2, <String>[
    (receipt['stdoutArtifact'] as Map)['path'] as String,
    (receipt['stderrArtifact'] as Map)['path'] as String,
  ]);
}

List<int> _verifyStoredOutput(
  Object? value,
  String attempt,
  String expectedHash,
) {
  final descriptor = _descriptor(value, 'output artifact');
  if (descriptor.hash != expectedHash) {
    throw const _VerificationError(
      'Output artifact hash is not receipt-bound.',
    );
  }
  return _verifyDescriptorFile(descriptor, attempt, 'output artifact');
}

void _verifyRuleArtifacts(
  Object? value,
  List<String> expected,
  String attempt,
) {
  if (value is! List || value.length != expected.length) {
    throw const _VerificationError('Receipt artifacts are invalid.');
  }
  for (var index = 0; index < expected.length; index++) {
    final descriptor = _descriptor(value[index], 'receipt artifact');
    if (descriptor.path != _strictRelative(expected[index])) {
      throw const _VerificationError(
        'Receipt artifact path does not match rule.',
      );
    }
    _verifyDescriptorFile(descriptor, attempt, 'receipt artifact');
  }
}

void _verifyTrustedInputs(Object? value, String mobileRoot) {
  if (value is! List || value.length != _trustedInputPaths.length) {
    throw const _VerificationError('Task-1 trusted input set is invalid.');
  }
  for (var index = 0; index < _trustedInputPaths.length; index++) {
    final descriptor = _descriptor(value[index], 'trusted input');
    final expected = _trustedInputPaths[index];
    if (descriptor.path != expected) {
      throw const _VerificationError('Task-1 trusted input order is invalid.');
    }
    _verifyDescriptorFile(descriptor, mobileRoot, 'trusted input');
  }
}

class _Descriptor {
  const _Descriptor(this.path, this.size, this.hash);

  final String path;
  final int size;
  final String hash;
}

_Descriptor _descriptor(Object? value, String label) {
  if (value is! Map) throw _VerificationError('$label shape is invalid.');
  final map = value.cast<String, Object?>();
  if (map.length != 3 ||
      map['path'] is! String ||
      map['size'] is! int ||
      map['sha256'] is! String) {
    throw _VerificationError('$label fields are invalid.');
  }
  final path = _strictRelative(map['path'] as String);
  final size = map['size'] as int;
  final hash = map['sha256'] as String;
  if (size < 0) throw _VerificationError('$label size is invalid.');
  _verifyHash(hash, '$label sha256');
  return _Descriptor(path, size, hash);
}

List<int> _verifyDescriptorFile(
  _Descriptor descriptor,
  String root,
  String label,
) {
  final file = _regularFileWithin(root, descriptor.path, label);
  final bytes = file.readAsBytesSync();
  if (bytes.length != descriptor.size ||
      sha256.convert(bytes).toString() != descriptor.hash) {
    throw _VerificationError('$label hash mismatch: ${descriptor.path}');
  }
  return bytes;
}

(DateTime, DateTime) _receiptTiming(Map<String, Object?> receipt, File file) {
  final started = receipt['startedAtUtc'];
  final finished = receipt['finishedAtUtc'];
  if (started is! String ||
      finished is! String ||
      !started.endsWith('Z') ||
      !finished.endsWith('Z')) {
    throw _VerificationError('Receipt timestamps must be UTC: ${file.path}');
  }
  try {
    final start = DateTime.parse(started).toUtc();
    final end = DateTime.parse(finished).toUtc();
    if (end.isBefore(start) ||
        end.isAfter(DateTime.now().toUtc().add(const Duration(minutes: 1)))) {
      throw _VerificationError('Receipt timestamps are forged: ${file.path}');
    }
    return (start, end);
  } on FormatException {
    throw _VerificationError('Receipt timestamps are invalid: ${file.path}');
  }
}

class _ReceiptTiming {
  const _ReceiptTiming(
    this.task,
    this.phase,
    this.started,
    this.finished,
    this.outputPaths,
  );

  final int task;
  final String phase;
  final DateTime started;
  final DateTime finished;
  final List<String> outputPaths;
}

void _verifyOutputDirectory(String receipts, Set<String> expectedPaths) {
  final output = Directory('$receipts${Platform.pathSeparator}output');
  if (FileSystemEntity.typeSync(output.path, followLinks: false) !=
      FileSystemEntityType.directory) {
    throw const _VerificationError('Receipt output directory is missing.');
  }
  _assertNoLinkComponents(output.path);
  final actualPaths = <String>{};
  final attempt = Directory(receipts).parent.path;
  for (final entity in output.listSync(recursive: true, followLinks: false)) {
    if (entity is! File ||
        FileSystemEntity.typeSync(entity.path, followLinks: false) !=
            FileSystemEntityType.file) {
      throw const _VerificationError(
        'Receipt output directory contains a non-regular entry.',
      );
    }
    actualPaths.add(
      entity.path
          .substring('$attempt${Platform.pathSeparator}'.length)
          .replaceAll(Platform.pathSeparator, '/'),
    );
  }
  if (actualPaths.length != expectedPaths.length ||
      !actualPaths.containsAll(expectedPaths)) {
    throw const _VerificationError(
      'Receipt output set does not match receipts.',
    );
  }
}

void _verifyOrdering(List<_ReceiptTiming> timings) {
  final baselines = timings.where((timing) => timing.phase == 'baseline');
  for (final baseline in baselines) {
    for (final later in timings.where(
      (timing) => timing.task != baseline.task,
    )) {
      if (baseline.finished.isAfter(later.started)) {
        throw const _VerificationError('Receipt ordering is invalid.');
      }
    }
  }
  for (final task in <int>{for (final timing in timings) timing.task}) {
    final red = timings.where(
      (timing) => timing.task == task && timing.phase == 'red',
    );
    final green = timings.where(
      (timing) => timing.task == task && timing.phase == 'green',
    );
    if (red.length == 1 &&
        green.length == 1 &&
        red.single.finished.isAfter(green.single.started)) {
      throw _VerificationError(
        'Task $task RED/GREEN receipt ordering is invalid.',
      );
    }
  }
}

class _Roots {
  const _Roots(this.git, this.mobile);

  final String git;
  final String mobile;

  static _Roots fromCurrentDirectory() {
    final mobile = Directory.current.resolveSymbolicLinksSync();
    if (!mobile.endsWith(
          '${Platform.pathSeparator}apps${Platform.pathSeparator}mobile',
        ) ||
        !File('$mobile${Platform.pathSeparator}pubspec.yaml').existsSync()) {
      throw const _VerificationError(
        'Verifier cwd must be the canonical mobile root.',
      );
    }
    final git = Directory(mobile).parent.parent.resolveSymbolicLinksSync();
    if (mobile !=
        '$git${Platform.pathSeparator}apps${Platform.pathSeparator}mobile') {
      throw const _VerificationError('Unable to resolve canonical git root.');
    }
    return _Roots(git, mobile);
  }
}

List<String> _resolveTokens(List<String> tokens, _Roots roots, String attempt) {
  return tokens
      .map((token) => _resolveToken(token, roots, attempt))
      .toList(growable: false);
}

String _resolveToken(String token, _Roots roots, String attempt) {
  if (token.contains(r'$') || token.contains('`')) {
    throw const _VerificationError('Literal shell interpolation is forbidden.');
  }
  const rootsByToken = <String, String>{
    '@gitRoot': 'git',
    '@mobileRoot': 'mobile',
    '@attemptRoot': 'attempt',
  };
  for (final entry in rootsByToken.entries) {
    if (token == entry.key || token.startsWith('${entry.key}/')) {
      final suffix = token.substring(entry.key.length);
      if (suffix.contains('..') || suffix.contains('\\')) {
        throw const _VerificationError('Placeholder suffix escapes its root.');
      }
      final root = switch (entry.value) {
        'git' => roots.git,
        'mobile' => roots.mobile,
        _ => attempt,
      };
      return '$root$suffix';
    }
  }
  if (token.contains('@')) {
    throw const _VerificationError('Unknown logical argv placeholder.');
  }
  return token;
}

Set<int> _tasks(String raw) {
  final result = <int>{};
  for (final value in raw.split(',')) {
    final task = int.tryParse(value);
    if (task == null || task < 1 || task > 8 || !result.add(task)) {
      throw _VerificationError('Task list is invalid: $raw');
    }
  }
  return result;
}

String _required(Map<String, String> values, String key) {
  final value = values[key];
  if (value == null || value.isEmpty) throw _VerificationError('Missing $key.');
  return value;
}

List<String> _stringList(Object? value, String label) {
  if (value is! List || value.any((item) => item is! String)) {
    throw _VerificationError('$label must be a string list.');
  }
  return value.cast<String>();
}

bool _sameStrings(List<String> left, List<String> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

void _verifyHash(Object? value, String label) {
  if (value is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(value)) {
    throw _VerificationError('$label must be a lowercase SHA-256.');
  }
}

String _planHash(File plan) {
  final source = utf8.decode(plan.readAsBytesSync(), allowMalformed: false);
  final normalized = source.replaceAllMapped(
    RegExp(r'^- \[x\] ((?:[1-8]|F[1-4])\.)', multiLine: true),
    (match) => '- [ ] ${match.group(1)}',
  );
  return sha256.convert(utf8.encode(normalized)).toString();
}

String _strictRelative(String path) {
  if (path.isEmpty ||
      path.startsWith('/') ||
      path.contains('\\') ||
      path
          .split('/')
          .any((part) => part.isEmpty || part == '.' || part == '..')) {
    throw _VerificationError('Artifact path escapes its root: $path');
  }
  return path;
}

String _canonicalDirectory(String path, String label) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.directory) {
    throw _VerificationError('$label must be an existing non-link directory.');
  }
  final canonical = Directory(path).resolveSymbolicLinksSync();
  _assertNoLinkComponents(canonical);
  return canonical;
}

File _regularFileWithin(String root, String relative, String label) {
  final path =
      '$root${Platform.pathSeparator}${relative.replaceAll('/', Platform.pathSeparator)}';
  _assertNoLinkComponents(path);
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw _VerificationError('$label must be a regular no-follow file.');
  }
  return File(path);
}

void _assertNoLinkComponents(String path) {
  final absolute = File(path).absolute.path;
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
      throw const _VerificationError('Symlink components are forbidden.');
    }
  }
}

File _regularFile(String path, String label) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw _VerificationError('$label must be a regular, non-link file.');
  }
  return File(path);
}

Map<String, Object?> _readMap(File file) {
  try {
    final decoded = jsonDecode(utf8.decode(file.readAsBytesSync()));
    if (decoded is! Map) throw const FormatException();
    return decoded.cast<String, Object?>();
  } on FormatException {
    throw _VerificationError('Receipt is not a JSON object: ${file.path}');
  }
}

String _basename(String path) =>
    Uri.file(path).pathSegments.where((segment) => segment.isNotEmpty).last;

class _VerificationError implements Exception {
  const _VerificationError(this.message);

  final String message;
}
