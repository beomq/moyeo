import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const _defaultBundleId = 'com.beomseok.moyeo';
const _defaultTeamId = 'Q4E6NKD9VN';
const _defaultApsEnvironment = 'production';
const _appleSignInEntitlement = 'com.apple.developer.applesignin';

Future<void> main(List<String> arguments) async {
  try {
    final invocation = _Invocation.parse(arguments);
    final verification = await verifyIosArtifact(
      invocation.ipa,
      schemaPath: invocation.schema,
    );
    stdout.writeln(
      jsonEncode(<String, Object?>{
        'ok': true,
        'surface': 'ipa',
        'bundle_id': verification.bundleId,
        'team_id': verification.teamId,
        'aps_environment': verification.apsEnvironment,
        'apple_sign_in_entitlements': <String, Object?>{
          'signed_app': const <String>['Default'],
          'embedded_profile': const <String>['Default'],
        },
      }),
    );
  } on ArtifactVerificationException catch (error) {
    _writeFailure(error.code, 1);
  } on ProcessException {
    _writeFailure('tool_unavailable', 69);
  } on FileSystemException {
    _writeFailure('missing_input', 1);
  } on FormatException {
    _writeFailure('usage_error', 64);
  }
}

Future<IosArtifactVerification> verifyIosArtifact(
  String ipaPath, {
  String? schemaPath,
  ArtifactProcessRunner? processRunner,
}) async {
  final ipa = File(ipaPath);
  if (!_isRegularFile(ipa.path) || ipa.lengthSync() == 0) {
    throw const ArtifactVerificationException('missing_ipa');
  }

  _inspectIpaArchive(ipa);
  final expectations = _Expectations.from(schemaPath);
  final runner = processRunner ?? const _SystemArtifactProcessRunner();
  Directory? extraction;

  try {
    extraction = await _createPrivateExtraction(runner);
    final extracted = await runner.run('/usr/bin/ditto', <String>[
      '-x',
      '-k',
      ipa.path,
      extraction.path,
    ]);
    _require(extracted.exitCode == 0, 'invalid_ipa');
    _rejectExtractedLinks(extraction);
    final app = _findRunnerApp(extraction);
    final profile = _findEmbeddedProfile(extraction, app);

    final info = File('${app.path}/Info.plist');
    _require(_isRegularFile(info.path), 'missing_app_info');
    final bundleId = await _plistRaw(runner, info, 'CFBundleIdentifier');
    _require(bundleId == expectations.bundleId, 'runner_bundle_id');

    await _verifyCodeSignature(runner, app);
    final entitlements = await _codesignEntitlements(runner, app, extraction);
    _require(
      _stringForKey(entitlements, 'aps-environment') ==
          expectations.apsEnvironment,
      'aps_environment',
    );
    _require(
      _stringForKey(entitlements, 'com.apple.developer.team-identifier') ==
          expectations.teamId,
      'runner_team_id',
    );
    _require(
      _hasExactAppleSignInEntitlement(entitlements),
      'runner_apple_sign_in_entitlement',
    );
    await _verifyProvisioning(runner, profile, extraction, expectations);

    return IosArtifactVerification(
      bundleId: bundleId,
      teamId: expectations.teamId,
      apsEnvironment: expectations.apsEnvironment,
    );
  } finally {
    if (extraction != null) _deleteExtraction(extraction);
  }
}

final class ArtifactProcessResult {
  const ArtifactProcessResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
}

abstract interface class ArtifactProcessRunner {
  Future<ArtifactProcessResult> run(String executable, List<String> arguments);
}

final class IosArtifactVerification {
  const IosArtifactVerification({
    required this.bundleId,
    required this.teamId,
    required this.apsEnvironment,
  });

  final String bundleId;
  final String teamId;
  final String apsEnvironment;
}

final class ArtifactVerificationException implements Exception {
  const ArtifactVerificationException(this.code);

  final String code;
}

final class _SystemArtifactProcessRunner implements ArtifactProcessRunner {
  const _SystemArtifactProcessRunner();

  @override
  Future<ArtifactProcessResult> run(
    String executable,
    List<String> arguments,
  ) async {
    final result = await Process.run(executable, arguments, runInShell: false);
    return ArtifactProcessResult(
      exitCode: result.exitCode,
      stdout: '${result.stdout}',
      stderr: '${result.stderr}',
    );
  }
}

Future<Directory> _createPrivateExtraction(ArtifactProcessRunner runner) async {
  final extraction = await Directory.systemTemp.createTemp('moyeo-ios-verify-');
  try {
    final permissions = await runner.run('/bin/chmod', <String>[
      '700',
      extraction.path,
    ]);
    _require(permissions.exitCode == 0, 'extraction_permissions');
    _require(
      extraction.statSync().mode & 0x1ff == 0x1c0,
      'extraction_permissions',
    );
    return extraction;
  } catch (_) {
    _deleteExtraction(extraction);
    rethrow;
  }
}

void _inspectIpaArchive(File ipa) {
  try {
    final bytes = ipa.readAsBytesSync();
    final data = ByteData.sublistView(bytes);
    final endOfDirectory = _findEndOfCentralDirectory(data, bytes.length);
    final diskNumber = _unsigned16(data, endOfDirectory + 4);
    final centralDisk = _unsigned16(data, endOfDirectory + 6);
    final entriesOnDisk = _unsigned16(data, endOfDirectory + 8);
    final entryCount = _unsigned16(data, endOfDirectory + 10);
    final centralSize = _unsigned32(data, endOfDirectory + 12);
    final centralOffset = _unsigned32(data, endOfDirectory + 16);
    _require(
      diskNumber == 0 &&
          centralDisk == 0 &&
          entriesOnDisk == entryCount &&
          entryCount > 0 &&
          entryCount != 0xffff &&
          centralSize != 0xffffffff &&
          centralOffset != 0xffffffff,
      'invalid_ipa',
    );
    _require(centralOffset + centralSize == endOfDirectory, 'invalid_ipa');

    final paths = <String>{};
    final foldedPaths = <String>{};
    final localOffsets = <int>{};
    var cursor = centralOffset;
    for (var index = 0; index < entryCount; index++) {
      _require(cursor + 46 <= bytes.length, 'invalid_ipa');
      _require(_unsigned32(data, cursor) == 0x02014b50, 'invalid_ipa');
      final flags = _unsigned16(data, cursor + 8);
      final nameLength = _unsigned16(data, cursor + 28);
      final extraLength = _unsigned16(data, cursor + 30);
      final commentLength = _unsigned16(data, cursor + 32);
      final externalAttributes = _unsigned32(data, cursor + 38);
      final localOffset = _unsigned32(data, cursor + 42);
      final recordLength = 46 + nameLength + extraLength + commentLength;
      _require(cursor + recordLength <= endOfDirectory, 'invalid_ipa');
      _require(flags & 0x0001 == 0 && localOffset != 0xffffffff, 'invalid_ipa');

      final nameBytes = bytes.sublist(cursor + 46, cursor + 46 + nameLength);
      final path = utf8.decode(nameBytes, allowMalformed: false);
      _validateArchivePath(path);
      _require(paths.add(path), 'unsafe_ipa_archive');
      _require(foldedPaths.add(path.toLowerCase()), 'unsafe_ipa_archive');
      _require(localOffsets.add(localOffset), 'invalid_ipa');
      _require(
        ((externalAttributes >> 16) & 0xf000) != 0xa000,
        'unsafe_ipa_archive',
      );
      _rejectUnicodePathExtraField(
        bytes,
        cursor + 46 + nameLength,
        extraLength,
      );
      _validateLocalHeader(bytes, data, localOffset, path, centralOffset);
      cursor += recordLength;
    }
    _require(cursor == centralOffset + centralSize, 'invalid_ipa');
  } on ArtifactVerificationException {
    rethrow;
  } on FormatException {
    throw const ArtifactVerificationException('invalid_ipa');
  } on RangeError {
    throw const ArtifactVerificationException('invalid_ipa');
  }
}

void _validateLocalHeader(
  Uint8List bytes,
  ByteData data,
  int offset,
  String centralPath,
  int centralOffset,
) {
  _require(offset + 30 <= centralOffset, 'invalid_ipa');
  _require(_unsigned32(data, offset) == 0x04034b50, 'invalid_ipa');
  final flags = _unsigned16(data, offset + 6);
  final nameLength = _unsigned16(data, offset + 26);
  final extraLength = _unsigned16(data, offset + 28);
  final headerEnd = offset + 30 + nameLength + extraLength;
  _require(flags & 0x0001 == 0 && headerEnd <= centralOffset, 'invalid_ipa');

  final localNameBytes = bytes.sublist(offset + 30, offset + 30 + nameLength);
  final localPath = utf8.decode(localNameBytes, allowMalformed: false);
  _validateArchivePath(localPath);
  _require(localPath == centralPath, 'unsafe_ipa_archive');
  _rejectUnicodePathExtraField(bytes, offset + 30 + nameLength, extraLength);
}

void _rejectUnicodePathExtraField(Uint8List bytes, int offset, int length) {
  final data = ByteData.sublistView(bytes);
  final end = offset + length;
  _require(end <= bytes.length, 'invalid_ipa');
  var cursor = offset;
  while (cursor < end) {
    _require(cursor + 4 <= end, 'invalid_ipa');
    final fieldId = _unsigned16(data, cursor);
    final fieldLength = _unsigned16(data, cursor + 2);
    cursor += 4;
    _require(cursor + fieldLength <= end, 'invalid_ipa');
    _require(fieldId != 0x7075, 'unsafe_ipa_archive');
    cursor += fieldLength;
  }
  _require(cursor == end, 'invalid_ipa');
}

int _findEndOfCentralDirectory(ByteData data, int length) {
  for (
    var offset = length - 22;
    offset >= 0 && offset >= length - 65557;
    offset--
  ) {
    if (_unsigned32(data, offset) != 0x06054b50) continue;
    final commentLength = _unsigned16(data, offset + 20);
    if (offset + 22 + commentLength == length) return offset;
  }
  throw const ArtifactVerificationException('invalid_ipa');
}

void _validateArchivePath(String path) {
  _require(path.isNotEmpty, 'unsafe_ipa_archive');
  _require(!path.contains('\u0000'), 'unsafe_ipa_archive');
  _require(
    !path.startsWith('/') && !path.startsWith('\\'),
    'unsafe_ipa_archive',
  );
  _require(!RegExp(r'^[A-Za-z]:').hasMatch(path), 'unsafe_ipa_archive');
  _require(!path.contains('\\'), 'unsafe_ipa_archive');

  final segments = path.split('/');
  if (segments.last.isEmpty) segments.removeLast();
  _require(segments.isNotEmpty, 'unsafe_ipa_archive');
  _require(
    segments.every(
      (segment) => segment.isNotEmpty && segment != '.' && segment != '..',
    ),
    'unsafe_ipa_archive',
  );
}

void _rejectExtractedLinks(Directory directory) {
  for (final entry in directory.listSync(followLinks: false)) {
    final type = FileSystemEntity.typeSync(entry.path, followLinks: false);
    _require(type != FileSystemEntityType.link, 'unsafe_ipa_archive');
    _require(
      type == FileSystemEntityType.file ||
          type == FileSystemEntityType.directory,
      'unsafe_ipa_archive',
    );
    if (type == FileSystemEntityType.directory) {
      _rejectExtractedLinks(Directory(entry.path));
    }
  }
}

Directory _findRunnerApp(Directory extraction) {
  final payload = Directory('${extraction.path}/Payload');
  _require(
    FileSystemEntity.typeSync(payload.path, followLinks: false) ==
        FileSystemEntityType.directory,
    'missing_payload',
  );
  final apps = payload
      .listSync(followLinks: false)
      .whereType<Directory>()
      .where((entry) => entry.path.endsWith('.app'))
      .toList(growable: false);
  _require(apps.length == 1, 'runner_app_count');
  return apps.single;
}

File _findEmbeddedProfile(Directory extraction, Directory app) {
  final profiles = extraction
      .listSync(recursive: true, followLinks: false)
      .where(
        (entry) =>
            entry.uri.pathSegments.isNotEmpty &&
            entry.uri.pathSegments.last == 'embedded.mobileprovision',
      )
      .toList(growable: false);
  final expectedPath = '${app.path}/embedded.mobileprovision';
  _require(
    profiles.length == 1 &&
        profiles.single.path == expectedPath &&
        _isRegularFile(expectedPath),
    'runner_profile_count',
  );
  return File(expectedPath);
}

Future<void> _verifyCodeSignature(
  ArtifactProcessRunner runner,
  Directory bundle,
) async {
  final result = await runner.run('/usr/bin/codesign', <String>[
    '--verify',
    '--deep',
    '--strict',
    bundle.path,
  ]);
  _require(result.exitCode == 0, 'invalid_code_signature');
}

Future<String> _codesignEntitlements(
  ArtifactProcessRunner runner,
  Directory bundle,
  Directory extraction,
) async {
  final result = await runner.run('/usr/bin/codesign', <String>[
    '-d',
    '--entitlements',
    ':-',
    bundle.path,
  ]);
  final output = '${result.stdout}\n${result.stderr}';
  _require(result.exitCode == 0, 'missing_signed_entitlements');
  return _validatedPlist(
    runner,
    extraction,
    '.signed-entitlements.plist',
    output,
    'missing_signed_entitlements',
  );
}

Future<void> _verifyProvisioning(
  ArtifactProcessRunner runner,
  File profile,
  Directory extraction,
  _Expectations expectations,
) async {
  final result = await runner.run('/usr/bin/security', <String>[
    'cms',
    '-D',
    '-i',
    profile.path,
  ]);
  _require(result.exitCode == 0, 'runner_profile');
  final xml = await _validatedPlist(
    runner,
    extraction,
    '.decoded-profile.plist',
    result.stdout,
    'runner_profile',
  );
  final applicationIdentifier = _stringForKey(xml, 'application-identifier');
  _require(
    applicationIdentifier == '${expectations.teamId}.${expectations.bundleId}',
    'runner_application_identifier',
  );
  final profileTeams = _arrayForKey(xml, 'TeamIdentifier');
  _require(
    profileTeams.length == 1 && profileTeams.single == expectations.teamId,
    'runner_profile_team',
  );
  _require(
    _isFalseForKey(xml, 'get-task-allow') &&
        !xml.contains('ProvisionedDevices') &&
        !xml.contains('ProvisionsAllDevices'),
    'runner_export_method',
  );
  _require(
    _hasExactAppleSignInEntitlement(xml),
    'runner_profile_apple_sign_in_entitlement',
  );
}

Future<String> _validatedPlist(
  ArtifactProcessRunner runner,
  Directory extraction,
  String fileName,
  String output,
  String errorCode,
) async {
  final xml = _extractSinglePlist(output, errorCode);
  final plist = File('${extraction.path}/$fileName')
    ..writeAsStringSync(xml, flush: true);
  final lint = await runner.run('/usr/bin/plutil', <String>[
    '-lint',
    plist.path,
  ]);
  _require(lint.exitCode == 0, errorCode);
  return xml;
}

String _extractSinglePlist(String output, String errorCode) {
  final start = output.indexOf('<plist');
  final end = output.indexOf('</plist>');
  _require(start >= 0 && end > start, errorCode);
  _require(output.indexOf('<plist', start + 1) < 0, errorCode);
  _require(output.indexOf('</plist>', end + 8) < 0, errorCode);
  return output.substring(start, end + 8);
}

Future<String> _plistRaw(
  ArtifactProcessRunner runner,
  File plist,
  String keyPath,
) async {
  final result = await runner.run('/usr/bin/plutil', <String>[
    '-extract',
    keyPath,
    'raw',
    '-o',
    '-',
    plist.path,
  ]);
  _require(result.exitCode == 0, 'missing_plist_key');
  return result.stdout.trim();
}

bool _hasExactAppleSignInEntitlement(String xml) {
  final values = _arrayForKey(xml, _appleSignInEntitlement);
  return values.length == 1 && values.single == 'Default';
}

List<String> _arrayForKey(String xml, String key) {
  final keyPattern = RegExp('<key>\\s*${RegExp.escape(key)}\\s*</key>');
  if (keyPattern.allMatches(xml).length != 1) return const <String>[];
  final arrayPattern = RegExp(
    '<key>\\s*${RegExp.escape(key)}\\s*</key>\\s*<array>(.*?)</array>',
    dotAll: true,
  );
  final matches = arrayPattern.allMatches(xml).toList(growable: false);
  if (matches.length != 1) return const <String>[];
  final body = matches.single.group(1)!;
  final stringPattern = RegExp(r'<string>\s*([^<]*?)\s*</string>');
  final values = stringPattern
      .allMatches(body)
      .map((entry) => entry.group(1)!.trim())
      .toList(growable: false);
  final residue =
      body
          .replaceAll(stringPattern, '')
          .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '')
          .trim();
  return residue.isEmpty ? values : const <String>[];
}

String? _stringForKey(String xml, String key) {
  final keyPattern = RegExp('<key>\\s*${RegExp.escape(key)}\\s*</key>');
  if (keyPattern.allMatches(xml).length != 1) return null;
  final matches = RegExp(
    '<key>\\s*${RegExp.escape(key)}\\s*</key>\\s*<string>\\s*([^<]*?)\\s*</string>',
  ).allMatches(xml).toList(growable: false);
  return matches.length == 1 ? matches.single.group(1)!.trim() : null;
}

bool _isFalseForKey(String xml, String key) {
  final keyPattern = RegExp('<key>\\s*${RegExp.escape(key)}\\s*</key>');
  return keyPattern.allMatches(xml).length == 1 &&
      RegExp(
            '<key>\\s*${RegExp.escape(key)}\\s*</key>\\s*<false\\s*/>',
          ).allMatches(xml).length ==
          1;
}

int _unsigned16(ByteData data, int offset) {
  return data.getUint16(offset, Endian.little);
}

int _unsigned32(ByteData data, int offset) {
  return data.getUint32(offset, Endian.little);
}

bool _isRegularFile(String path) {
  return FileSystemEntity.typeSync(path, followLinks: false) ==
      FileSystemEntityType.file;
}

void _deleteExtraction(Directory extraction) {
  final type = FileSystemEntity.typeSync(extraction.path, followLinks: false);
  if (type == FileSystemEntityType.directory) {
    extraction.deleteSync(recursive: true);
  } else if (type == FileSystemEntityType.link) {
    Link(extraction.path).deleteSync();
  }
}

void _require(bool condition, String code) {
  if (!condition) throw ArtifactVerificationException(code);
}

void _writeFailure(String code, int value) {
  stderr.writeln(jsonEncode(<String, Object?>{'ok': false, 'error': code}));
  exitCode = value;
}

final class _Invocation {
  const _Invocation({required this.ipa, required this.schema});

  factory _Invocation.parse(List<String> arguments) {
    final values = <String, String>{};
    for (var index = 0; index < arguments.length; index += 2) {
      if (index + 1 >= arguments.length || !arguments[index].startsWith('--')) {
        throw const FormatException('usage_error');
      }
      final option = arguments[index];
      if (!<String>{'--ipa', '--schema'}.contains(option) ||
          values.containsKey(option)) {
        throw const FormatException('usage_error');
      }
      values[option] = arguments[index + 1];
    }
    final ipa = values['--ipa'];
    if (ipa == null || ipa.isEmpty) throw const FormatException('usage_error');
    return _Invocation(ipa: ipa, schema: values['--schema']);
  }

  final String ipa;
  final String? schema;
}

final class _Expectations {
  const _Expectations({
    required this.bundleId,
    required this.teamId,
    required this.apsEnvironment,
  });

  factory _Expectations.from(String? schemaPath) {
    if (schemaPath != null) {
      final schema = File(schemaPath);
      if (!_isRegularFile(schema.path)) {
        throw const ArtifactVerificationException('missing_schema');
      }
      Object? decoded;
      try {
        decoded = jsonDecode(schema.readAsStringSync());
      } on FormatException {
        throw const ArtifactVerificationException('invalid_schema');
      }
      if (decoded is! Map || decoded['ios'] is! Map) {
        throw const ArtifactVerificationException('missing_ios_schema');
      }
    }
    final environment = Platform.environment;
    final bundleId = environment['MOYEO_IOS_BUNDLE_ID'] ?? _defaultBundleId;
    final teamId = environment['MOYEO_IOS_TEAM_ID'] ?? _defaultTeamId;
    final apsEnvironment =
        environment['MOYEO_IOS_APS_ENVIRONMENT'] ?? _defaultApsEnvironment;
    _require(
      RegExp(r'^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$').hasMatch(bundleId) &&
          RegExp(r'^[A-Z0-9]{10}$').hasMatch(teamId) &&
          apsEnvironment == 'production',
      'invalid_ios_expectations',
    );
    return _Expectations(
      bundleId: bundleId,
      teamId: teamId,
      apsEnvironment: apsEnvironment,
    );
  }

  final String bundleId;
  final String teamId;
  final String apsEnvironment;
}
