import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

Future<void> main(List<String> arguments) async {
  try {
    final request = _Request.parse(arguments);
    final output = request.audit();
    if (request.stdout) {
      stdout.write(output);
      return;
    }
    final expected = _readRegularFile(request.expectPath!);
    if (!_bytesEqual(utf8.encode(output), expected)) {
      throw const _AuditError(
        'Expected artifact bytes do not match the canonical audit.',
      );
    }
  } on _AuditError catch (error) {
    stderr.writeln(error.message);
    exit(65);
  }
}

enum _Mode { baselineInventory, finalEnforce }

class _Request {
  const _Request({
    required this.mode,
    required this.sourceRoot,
    required this.rules,
    required this.oracle,
    required this.stdout,
    required this.expectPath,
  });

  final _Mode mode;
  final String sourceRoot;
  final String rules;
  final String oracle;
  final bool stdout;
  final String? expectPath;

  static _Request parse(List<String> arguments) {
    String? mode;
    String? sourceRoot;
    String? rules;
    String? oracle;
    String? expectPath;
    var stdout = false;
    for (var index = 0; index < arguments.length; index++) {
      final option = arguments[index];
      switch (option) {
        case '--mode':
          mode = _value(arguments, ++index, option);
        case '--source-root':
          sourceRoot = _value(arguments, ++index, option);
        case '--rules':
          rules = _value(arguments, ++index, option);
        case '--oracle':
          oracle = _value(arguments, ++index, option);
        case '--stdout':
          if (stdout) throw const _AuditError('Duplicate --stdout.');
          stdout = true;
        case '--expect':
          if (expectPath != null) {
            throw const _AuditError('Duplicate --expect.');
          }
          expectPath = _value(arguments, ++index, option);
        default:
          throw _AuditError('Unknown argument: $option');
      }
    }
    if (mode == null || sourceRoot == null || rules == null || oracle == null) {
      throw const _AuditError(
        'Expected --mode, --source-root, --rules, and --oracle.',
      );
    }
    if (stdout == (expectPath != null)) {
      throw const _AuditError(
        'Exactly one of --stdout or --expect is required.',
      );
    }
    return _Request(
      mode: switch (mode) {
        'baseline-inventory' => _Mode.baselineInventory,
        'final-enforce' => _Mode.finalEnforce,
        _ => throw _AuditError('Unsupported mode: $mode'),
      },
      sourceRoot: sourceRoot,
      rules: rules,
      oracle: oracle,
      stdout: stdout,
      expectPath: expectPath,
    );
  }

  static String _value(List<String> arguments, int index, String option) {
    if (index >= arguments.length || arguments[index].isEmpty) {
      throw _AuditError('Missing value for $option.');
    }
    return arguments[index];
  }

  String audit() {
    final source = Directory(sourceRoot);
    if (FileSystemEntity.typeSync(source.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const _AuditError(
        'source-root must be an existing non-link directory.',
      );
    }
    final oracleBytes = _readRegularFile(oracle);
    final oracleValue = _decodeMap(oracleBytes, 'oracle');
    final oracleSha = sha256.convert(oracleBytes).toString();
    _validateOracle(oracleValue);
    final forbidden = _forbiddenLiterals(oracleValue);
    final rulesBytes = _readRegularFile(rules);
    final expectedRules = _canonicalBytes(
      _projectionFromOracle(oracleValue, oracleSha),
    );
    if (!_bytesEqual(expectedRules, rulesBytes)) {
      throw const _AuditError(
        'Rules are not the deterministic projection of the oracle.',
      );
    }
    final occurrences = _readRows(
      oracleValue['baselineOccurrences'],
      'baselineOccurrences',
    );
    final output = switch (mode) {
      _Mode.baselineInventory => _baselineInventory(
        source,
        oracleSha,
        occurrences,
        forbidden,
      ),
      _Mode.finalEnforce => _finalAudit(
        source,
        oracleValue,
        oracleSha,
        occurrences,
      ),
    };
    return '${_canonicalJson(output)}\n';
  }

  Map<String, Object?> _baselineInventory(
    Directory source,
    String oracleSha,
    List<Map<String, Object?>> baseline,
    Set<String> forbidden,
  ) {
    final literals = <String>{
      ...baseline.map((row) => row['literal'] as String),
      ...forbidden,
    };
    final observed = _scan(source, literals);
    final expectedKeys = <String>{
      for (final row in baseline)
        _baselineKey(
          row['path'] as String,
          row['literal'] as String,
          row['ordinal'] as int,
          row['count'] as int,
        ),
    };
    final observedKeys = <String>{
      for (final row in observed)
        _baselineKey(row.path, row.literal, row.ordinal, row.count),
    };
    if (expectedKeys.length != baseline.length ||
        observedKeys.length != observed.length ||
        !_sameStringSet(expectedKeys, observedKeys)) {
      throw const _AuditError(
        'Source literals do not match the immutable baseline inventory.',
      );
    }
    return <String, Object?>{
      'schemaVersion': 1,
      'mode': 'baseline-inventory',
      'oracleSha256': oracleSha,
      'occurrences': baseline,
    };
  }

  Map<String, Object?> _finalAudit(
    Directory source,
    Map<String, Object?> oracleValue,
    String oracleSha,
    List<Map<String, Object?>> baseline,
  ) {
    final expected = _readFinalExpected(
      oracleValue['finalExpectedOccurrences'],
    );
    final forbidden = _forbiddenLiterals(oracleValue);
    final vocabulary = <String>{
      ...baseline.map((row) => row['literal'] as String),
      ...expected.map((row) => row.literal),
      ...forbidden,
    };
    final observed = _scan(source, vocabulary);
    final errors = <String>[];
    for (final row in observed) {
      if (forbidden.contains(row.literal)) {
        errors.add('Forbidden literal remains: ${row.path} ${row.literal}');
      }
    }
    final observedCounts = <String, int>{};
    for (final row in observed) {
      final expectedContext = _contextFor(expected, row.path, row.literal);
      if (expectedContext == null) {
        errors.add('Unclassified final occurrence: ${row.path} ${row.literal}');
        continue;
      }
      observedCounts[_key(row.path, row.literal, expectedContext)] = row.count;
    }
    final expectedCounts = <String, int>{
      for (final row in expected)
        _key(row.path, row.literal, row.context): row.count,
    };
    if (!_mapsEqual(observedCounts, expectedCounts)) {
      errors.add('Final occurrence counts do not match the immutable policy.');
    }
    if (errors.isNotEmpty) throw _AuditError(errors.join('\n'));
    final outputRows = observed
        .map(
          (row) => <String, Object?>{
            'path': row.path,
            'literal': row.literal,
            'context': _contextFor(expected, row.path, row.literal)!,
            'ordinal': row.ordinal,
            'count': row.count,
            'category': 'contextual',
            'disposition': 'retain',
          },
        )
        .toList(growable: false);
    return <String, Object?>{
      'schemaVersion': 1,
      'mode': 'final-enforce',
      'oracleSha256': oracleSha,
      'occurrences': outputRows,
    };
  }
}

class _ExpectedRow {
  const _ExpectedRow({
    required this.path,
    required this.literal,
    required this.context,
    required this.count,
  });

  final String path;
  final String literal;
  final String context;
  final int count;
}

class _ObservedRow {
  const _ObservedRow({
    required this.path,
    required this.byteOffset,
    required this.literal,
    required this.ordinal,
    required this.count,
  });

  final String path;
  final int byteOffset;
  final String literal;
  final int ordinal;
  final int count;
}

List<_ExpectedRow> _readFinalExpected(Object? raw) {
  if (raw is! List) {
    throw const _AuditError('finalExpectedOccurrences must be an array.');
  }
  final rows = <_ExpectedRow>[];
  final keys = <String>{};
  for (final value in raw) {
    if (value is! Map) throw const _AuditError('Invalid final expected row.');
    final map = value.cast<String, Object?>();
    final path = _string(map, 'path');
    final literal = _string(map, 'literal');
    final context = _string(map, 'context');
    final count = map['count'];
    if (count is! int || count < 1) {
      throw const _AuditError(
        'Final expected count must be a positive integer.',
      );
    }
    final key = _key(path, literal, context);
    if (!keys.add(key)) {
      throw const _AuditError('Duplicate final expected occurrence.');
    }
    rows.add(
      _ExpectedRow(
        path: path,
        literal: literal,
        context: context,
        count: count,
      ),
    );
  }
  return rows;
}

String? _contextFor(List<_ExpectedRow> rows, String path, String literal) {
  final matches =
      rows.where((row) => row.path == path && row.literal == literal).toList();
  if (matches.length != 1) return null;
  return matches.single.context;
}

List<_ObservedRow> _scan(Directory root, Set<String> literals) {
  final files =
      root
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .where((file) => !file.path.endsWith('.freezed.dart'))
          .where((file) => !file.path.endsWith('.g.dart'))
          .toList()
        ..sort(
          (left, right) =>
              _compareUtf8(_utf8Path(root, left), _utf8Path(root, right)),
        );
  final raw = <_RawOccurrence>[];
  for (final file in files) {
    final path = _utf8Path(root, file);
    final bytes = file.readAsBytesSync();
    for (final range in _stringRanges(bytes)) {
      for (final literal in literals) {
        final token = utf8.encode(literal);
        var offset = 0;
        while (offset <= range.bytes.length - token.length) {
          final found = _indexOf(range.bytes, token, offset);
          if (found < 0) break;
          raw.add(_RawOccurrence(path, range.offset + found, literal));
          offset = found + token.length;
        }
      }
    }
  }
  final groups = <String, List<_RawOccurrence>>{};
  for (final occurrence in raw) {
    groups
        .putIfAbsent('${occurrence.path}\u0000${occurrence.literal}', () => [])
        .add(occurrence);
  }
  final output = <_ObservedRow>[];
  for (final entries in groups.values) {
    entries.sort((left, right) => left.offset.compareTo(right.offset));
    for (var index = 0; index < entries.length; index++) {
      final entry = entries[index];
      output.add(
        _ObservedRow(
          path: entry.path,
          byteOffset: entry.offset,
          literal: entry.literal,
          ordinal: index + 1,
          count: entries.length,
        ),
      );
    }
  }
  output.sort((left, right) {
    final path = _compareUtf8(left.path, right.path);
    if (path != 0) return path;
    final offset = left.byteOffset.compareTo(right.byteOffset);
    if (offset != 0) return offset;
    return _compareUtf8(left.literal, right.literal);
  });
  return output;
}

class _RawOccurrence {
  const _RawOccurrence(this.path, this.offset, this.literal);

  final String path;
  final int offset;
  final String literal;
}

class _StringRange {
  const _StringRange(this.offset, this.bytes);

  final int offset;
  final Uint8List bytes;
}

Iterable<_StringRange> _stringRanges(Uint8List bytes) sync* {
  var index = 0;
  while (index < bytes.length) {
    if (_starts(bytes, index, const <int>[47, 47])) {
      final newline = _indexOf(bytes, const <int>[10], index + 2);
      index = newline < 0 ? bytes.length : newline + 1;
      continue;
    }
    if (_starts(bytes, index, const <int>[47, 42])) {
      final end = _indexOf(bytes, const <int>[42, 47], index + 2);
      index = end < 0 ? bytes.length : end + 2;
      continue;
    }
    final quote = bytes[index];
    if (quote != 34 && quote != 39) {
      index++;
      continue;
    }
    final raw =
        index > 0 &&
        (bytes[index - 1] == 82 || bytes[index - 1] == 114) &&
        (index < 2 || !_isAsciiWord(bytes[index - 2]));
    final triple = _starts(bytes, index, <int>[quote, quote, quote]);
    final width = triple ? 3 : 1;
    final start = index + width;
    final marker = List<int>.filled(width, quote);
    var end = start;
    while (end < bytes.length) {
      if (!raw && bytes[end] == 92) {
        end += 2;
        continue;
      }
      if (_starts(bytes, end, marker)) break;
      end++;
    }
    final boundedEnd = end.clamp(start, bytes.length);
    yield _StringRange(start, Uint8List.sublistView(bytes, start, boundedEnd));
    index = end >= bytes.length ? bytes.length : end + width;
  }
}

bool _isAsciiWord(int value) =>
    value >= 48 && value <= 57 ||
    value >= 65 && value <= 90 ||
    value >= 97 && value <= 122 ||
    value == 95;

bool _starts(Uint8List bytes, int offset, List<int> target) {
  if (offset + target.length > bytes.length) return false;
  for (var index = 0; index < target.length; index++) {
    if (bytes[offset + index] != target[index]) return false;
  }
  return true;
}

int _indexOf(Uint8List haystack, List<int> needle, int start) {
  for (var index = start; index <= haystack.length - needle.length; index++) {
    var matches = true;
    for (var offset = 0; offset < needle.length; offset++) {
      if (haystack[index + offset] != needle[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return index;
  }
  return -1;
}

String _utf8Path(Directory root, File file) {
  final rootPath = root.absolute.path;
  final filePath = file.absolute.path;
  final prefix = '$rootPath${Platform.pathSeparator}';
  if (!filePath.startsWith(prefix)) {
    throw const _AuditError('Source path escaped root.');
  }
  final relative = filePath
      .substring(prefix.length)
      .replaceAll(Platform.pathSeparator, '/');
  final configuredRoot = root.path.replaceAll(Platform.pathSeparator, '/');
  if (!configuredRoot.startsWith('/') &&
      configuredRoot != '.' &&
      !configuredRoot.startsWith('../')) {
    return '$configuredRoot/$relative';
  }
  return relative;
}

int _compareUtf8(String left, String right) {
  final leftBytes = utf8.encode(left);
  final rightBytes = utf8.encode(right);
  final shortest =
      leftBytes.length < rightBytes.length
          ? leftBytes.length
          : rightBytes.length;
  for (var index = 0; index < shortest; index++) {
    final comparison = leftBytes[index].compareTo(rightBytes[index]);
    if (comparison != 0) return comparison;
  }
  return leftBytes.length.compareTo(rightBytes.length);
}

List<Map<String, Object?>> _readRows(Object? raw, String name) {
  if (raw is! List) throw _AuditError('$name must be an array.');
  final rows = <Map<String, Object?>>[];
  final ids = <String>{};
  for (final value in raw) {
    if (value is! Map) throw _AuditError('$name contains an invalid row.');
    final row = value.cast<String, Object?>();
    const required = <String>{
      'id',
      'path',
      'literal',
      'context',
      'ordinal',
      'count',
      'category',
      'disposition',
    };
    if (row.keys.toSet().length != required.length ||
        !row.keys.toSet().containsAll(required)) {
      throw _AuditError('$name row has an invalid schema.');
    }
    for (final key in <String>[
      'id',
      'path',
      'literal',
      'context',
      'category',
      'disposition',
    ]) {
      _string(row, key);
    }
    if (row['ordinal'] is! int || row['count'] is! int) {
      throw _AuditError('$name ordinal and count must be integers.');
    }
    if (!ids.add(row['id'] as String)) {
      throw _AuditError('$name has duplicate ids.');
    }
    rows.add(Map<String, Object?>.from(row));
  }
  return rows;
}

void _validateOracle(Map<String, Object?> oracle) {
  if (oracle['schemaVersion'] != 1 || oracle['sourceRoot'] != 'lib') {
    throw const _AuditError('Oracle schemaVersion/sourceRoot is invalid.');
  }
  final suffixes = oracle['excludedSuffixes'];
  if (suffixes is! List ||
      suffixes.length != 2 ||
      suffixes[0] != '.freezed.dart' ||
      suffixes[1] != '.g.dart') {
    throw const _AuditError('Oracle excludedSuffixes is invalid.');
  }
  final rows = _readRows(oracle['baselineOccurrences'], 'baselineOccurrences');
  if (rows.isEmpty) {
    throw const _AuditError('Oracle must contain baseline occurrences.');
  }
  _readFinalExpected(oracle['finalExpectedOccurrences']);
  if (oracle['finalPhraseLedger'] is! List) {
    throw const _AuditError('Oracle finalPhraseLedger must be an array.');
  }
  _forbiddenLiterals(oracle);
}

Set<String> _forbiddenLiterals(Map<String, Object?> oracle) {
  final raw = oracle['forbiddenLiterals'];
  if (raw is! List || raw.isEmpty || raw.any((value) => value is! String)) {
    throw const _AuditError('Oracle forbiddenLiterals must be a string array.');
  }
  final literals = raw.cast<String>().toSet();
  if (literals.length != raw.length || literals.any((value) => value.isEmpty)) {
    throw const _AuditError(
      'Oracle forbiddenLiterals must be unique and nonempty.',
    );
  }
  return literals;
}

Map<String, Object?> _projectionFromOracle(
  Map<String, Object?> oracle,
  String oracleSha,
) {
  return <String, Object?>{
    'schemaVersion': 1,
    'oracleSha256': oracleSha,
    'sourceRoot': oracle['sourceRoot'],
    'excludedSuffixes': oracle['excludedSuffixes'],
    'forbiddenLiterals': oracle['forbiddenLiterals'],
    'finalPhraseLedger': oracle['finalPhraseLedger'],
    'baselineOccurrences': oracle['baselineOccurrences'],
    'finalExpectedOccurrences': oracle['finalExpectedOccurrences'],
  };
}

Map<String, Object?> _decodeMap(List<int> bytes, String label) {
  try {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map) throw const FormatException();
    return decoded.cast<String, Object?>();
  } on FormatException {
    throw _AuditError('$label must be valid UTF-8 JSON object.');
  }
}

List<int> _readRegularFile(String path) {
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw const _AuditError('Expected a regular, non-link file.');
  }
  return File(path).readAsBytesSync();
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

List<int> _canonicalBytes(Object? value) =>
    utf8.encode('${_canonicalJson(value)}\n');

String _string(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is! String || value.isEmpty) {
    throw _AuditError('$key must be a non-empty string.');
  }
  return value;
}

String _key(String path, String literal, String context) =>
    '$path\u0000$literal\u0000$context';

String _baselineKey(String path, String literal, int ordinal, int count) =>
    '$path\u0000$literal\u0000$ordinal\u0000$count';

bool _sameStringSet(Set<String> left, Set<String> right) {
  if (left.length != right.length) return false;
  return left.every(right.contains);
}

bool _bytesEqual(List<int> left, List<int> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

bool _mapsEqual(Map<String, int> left, Map<String, int> right) {
  if (left.length != right.length) return false;
  for (final entry in left.entries) {
    if (right[entry.key] != entry.value) return false;
  }
  return true;
}

class _AuditError implements Exception {
  const _AuditError(this.message);

  final String message;
}
