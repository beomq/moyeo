import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Runs a trusted producer without a shell and atomically stores stdout only
/// after the producer exits successfully.
Future<void> main(List<String> arguments) async {
  try {
    final invocation = _Invocation.parse(arguments);
    exit(await invocation.run());
  } on _UsageError catch (error) {
    stderr.writeln(error.message);
    exit(64);
  } on FileSystemException catch (error) {
    stderr.writeln(error.message);
    exit(65);
  }
}

enum _OutputMode { exactPrivate, redacted }

class _Invocation {
  const _Invocation({
    required this.attemptRoot,
    required this.relativePath,
    required this.mode,
    required this.program,
    required this.programArguments,
  });

  final String attemptRoot;
  final String relativePath;
  final _OutputMode mode;
  final String program;
  final List<String> programArguments;

  static _Invocation parse(List<String> arguments) {
    final separator = arguments.indexOf('--');
    if (separator < 0 || separator == arguments.length - 1) {
      throw const _UsageError(
        'Expected -- followed by a program and arguments.',
      );
    }

    String? attemptRoot;
    String? relativePath;
    _OutputMode? mode;
    var hasExec = false;
    var index = 0;
    while (index < separator) {
      final argument = arguments[index];
      switch (argument) {
        case '--attempt-root':
          attemptRoot = _valueAfter(arguments, ++index, separator, argument);
        case '--relative-path':
          relativePath = _valueAfter(arguments, ++index, separator, argument);
        case '--mode':
          final rawMode = _valueAfter(arguments, ++index, separator, argument);
          mode = switch (rawMode) {
            'exact-private' => _OutputMode.exactPrivate,
            'redacted' => _OutputMode.redacted,
            _ => throw _UsageError('Unsupported mode: $rawMode'),
          };
        case '--exec':
          if (hasExec) throw const _UsageError('Duplicate --exec.');
          hasExec = true;
        default:
          throw _UsageError('Unknown argument: $argument');
      }
      index++;
    }

    if (!hasExec ||
        attemptRoot == null ||
        relativePath == null ||
        mode == null) {
      throw const _UsageError(
        'Expected --attempt-root, --relative-path, --mode, and --exec.',
      );
    }
    _validateRelativePath(relativePath);
    return _Invocation(
      attemptRoot: attemptRoot,
      relativePath: relativePath,
      mode: mode,
      program: arguments[separator + 1],
      programArguments: arguments.sublist(separator + 2),
    );
  }

  static String _valueAfter(
    List<String> arguments,
    int index,
    int separator,
    String option,
  ) {
    if (index >= separator || arguments[index].isEmpty) {
      throw _UsageError('Missing value for $option.');
    }
    return arguments[index];
  }

  static void _validateRelativePath(String path) {
    if (path.isEmpty || path.startsWith('/') || path.contains('\\')) {
      throw const _UsageError(
        'relative-path must be a non-empty POSIX relative path.',
      );
    }
    final segments = path.split('/');
    if (segments.any(
      (segment) => segment.isEmpty || segment == '.' || segment == '..',
    )) {
      throw const _UsageError(
        'relative-path may not contain empty, . or .. segments.',
      );
    }
  }

  Future<int> run() async {
    final root = await _canonicalDirectory(attemptRoot, 'attempt-root');
    final workingDirectory = await _canonicalMobileRoot();
    final childResult = await _runChild(workingDirectory);
    if (childResult.exitCode != 0) {
      _forwardDiagnostics(childResult.stdout, childResult.stderr);
      return _portableExitCode(childResult.exitCode);
    }

    final destination = await _safeDestination(root, relativePath);
    await _writeAtomically(destination, _artifactBytes(childResult.stdout));
    _forwardStderrOnly(childResult.stderr);
    return 0;
  }

  Future<_ChildResult> _runChild(String workingDirectory) async {
    if (program.contains(Platform.pathSeparator) &&
        !File(program).existsSync()) {
      return _ChildResult(
        exitCode: 127,
        stdout: Uint8List(0),
        stderr: Uint8List.fromList(utf8.encode('Program was not found.')),
      );
    }
    try {
      final process = await Process.start(
        program,
        programArguments,
        workingDirectory: workingDirectory,
        runInShell: false,
      );
      final output = await Future.wait<Uint8List>(<Future<Uint8List>>[
        _collect(process.stdout),
        _collect(process.stderr),
      ]);
      final exitCode = await process.exitCode;
      return _ChildResult(
        exitCode: exitCode,
        stdout: output[0],
        stderr: output[1],
      );
    } on ProcessException catch (error) {
      final diagnostic = Uint8List.fromList(utf8.encode(error.message));
      return _ChildResult(
        exitCode: 127,
        stdout: Uint8List(0),
        stderr: diagnostic,
      );
    }
  }

  Future<String> _canonicalDirectory(String rawPath, String label) async {
    final rawPathWithoutAliases = _withoutMacVarAlias(
      Directory(rawPath).absolute.path,
    );
    await _assertNoLinkComponents(rawPathWithoutAliases);
    final raw = Directory(rawPathWithoutAliases);
    final kind = FileSystemEntity.typeSync(raw.path, followLinks: false);
    if (kind != FileSystemEntityType.directory) {
      throw _UsageError('$label must be an existing non-link directory.');
    }
    final canonical = await raw.resolveSymbolicLinks();
    await _assertNoLinkComponents(canonical);
    return canonical;
  }

  Future<String> _canonicalMobileRoot() async {
    final mobile = await Directory.current.resolveSymbolicLinks();
    final git = await Process.run(
      'git',
      const <String>['rev-parse', '--show-toplevel'],
      workingDirectory: mobile,
      runInShell: false,
    );
    if (git.exitCode != 0 || git.stdout is! String) {
      throw const _UsageError(
        'artifact_writer must run from the canonical mobile root.',
      );
    }
    final gitRoot = (git.stdout as String).trim();
    if (gitRoot.isEmpty) {
      throw const _UsageError(
        'artifact_writer must run from the canonical mobile root.',
      );
    }
    final canonicalGit = await _canonicalDirectory(gitRoot, 'git root');
    if (mobile !=
            '$canonicalGit${Platform.pathSeparator}apps${Platform.pathSeparator}mobile' ||
        FileSystemEntity.typeSync(
              '$mobile${Platform.pathSeparator}pubspec.yaml',
              followLinks: false,
            ) !=
            FileSystemEntityType.file) {
      throw const _UsageError(
        'artifact_writer must run from the canonical mobile root.',
      );
    }
    return mobile;
  }

  Future<String> _safeDestination(String root, String relative) async {
    var current = root;
    final segments = relative.split('/');
    for (final segment in segments.take(segments.length - 1)) {
      current = '$current${Platform.pathSeparator}$segment';
      final kind = FileSystemEntity.typeSync(current, followLinks: false);
      if (kind == FileSystemEntityType.notFound) {
        await Directory(current).create();
        continue;
      }
      if (kind != FileSystemEntityType.directory) {
        throw _UsageError('Destination parent is not a regular directory.');
      }
    }
    final destination =
        '$root${Platform.pathSeparator}${relative.replaceAll('/', Platform.pathSeparator)}';
    final kind = FileSystemEntity.typeSync(destination, followLinks: false);
    if (kind != FileSystemEntityType.notFound &&
        kind != FileSystemEntityType.file) {
      throw _UsageError('Destination must be a regular file or absent.');
    }
    await _assertNoLinkComponents(destination);
    return destination;
  }

  Future<void> _writeAtomically(String destination, Uint8List bytes) async {
    final destinationFile = File(destination);
    final parent = destinationFile.parent.path;
    final temp = File(
      '$parent${Platform.pathSeparator}.${destinationFile.uri.pathSegments.last}.tmp-${DateTime.now().microsecondsSinceEpoch}-$pid',
    );
    try {
      await temp.create(exclusive: true);
      final permissions = await Process.run('/bin/chmod', <String>[
        '600',
        temp.path,
      ]);
      if (permissions.exitCode != 0) {
        throw FileSystemException(
          'Unable to set private artifact permissions.',
          temp.path,
        );
      }
      final handle = await temp.open(mode: FileMode.writeOnly);
      try {
        await handle.writeFrom(bytes);
        await handle.flush();
      } finally {
        await handle.close();
      }
      await temp.rename(destination);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  }

  void _forwardDiagnostics(Uint8List stdoutBytes, Uint8List stderrBytes) {
    _forward(stdoutBytes, stdout);
    _forward(stderrBytes, stderr);
  }

  void _forwardStderrOnly(Uint8List stderrBytes) =>
      _forward(stderrBytes, stderr);

  Uint8List _artifactBytes(Uint8List bytes) {
    if (mode == _OutputMode.exactPrivate) return bytes;
    return Uint8List.fromList(
      utf8.encode(_redact(utf8.decode(bytes, allowMalformed: true))),
    );
  }

  void _forward(Uint8List bytes, IOSink sink) {
    if (bytes.isEmpty) return;
    final text = utf8.decode(bytes, allowMalformed: true);
    sink.write(mode == _OutputMode.redacted ? _redact(text) : text);
  }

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
            r'([?&](?:access_token|token|secret|password|api_key)=)[^&#\s]+',
            caseSensitive: false,
          ),
          (match) => '${match.group(1)}[REDACTED]',
        );
  }

  static Future<void> _assertNoLinkComponents(String path) async {
    final absolute = _withoutMacVarAlias(Directory(path).absolute.path);
    var current =
        Platform.isWindows ? absolute.substring(0, 3) : Platform.pathSeparator;
    final remainder =
        Platform.isWindows ? absolute.substring(3) : absolute.substring(1);
    for (final segment in remainder.split(Platform.pathSeparator)) {
      if (segment.isEmpty) continue;
      current =
          current.endsWith(Platform.pathSeparator)
              ? '$current$segment'
              : '$current${Platform.pathSeparator}$segment';
      if (FileSystemEntity.typeSync(current, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const _UsageError('Symlink components are not permitted.');
      }
    }
  }

  static String _withoutMacVarAlias(String path) {
    if (Platform.isMacOS && (path == '/var' || path.startsWith('/var/'))) {
      return '/private$path';
    }
    return path;
  }

  static Future<Uint8List> _collect(Stream<List<int>> stream) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in stream) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  static int _portableExitCode(int code) => code < 0 ? 128 + -code : code;
}

class _ChildResult {
  const _ChildResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final Uint8List stdout;
  final Uint8List stderr;
}

class _UsageError implements Exception {
  const _UsageError(this.message);

  final String message;
}
