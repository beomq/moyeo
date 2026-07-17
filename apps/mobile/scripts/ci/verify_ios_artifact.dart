import 'dart:convert';
import 'dart:io';

const _defaultBundleId = 'com.beomseok.moyeo';
const _defaultTeamId = 'Q4E6NKD9VN';
const _defaultApsEnvironment = 'production';

Future<void> main(List<String> arguments) async {
  Directory? extraction;
  try {
    final invocation = _Invocation.parse(arguments);
    final expectations = _Expectations.from(invocation.schema);

    final ipa = File(invocation.ipa);
    if (FileSystemEntity.typeSync(ipa.path) != FileSystemEntityType.file ||
        ipa.lengthSync() == 0) {
      throw const _VerificationException('missing_ipa');
    }
    extraction = await Directory.systemTemp.createTemp('moyeo-ios-verify-');
    final result = await Process.run(
      'ditto',
      <String>['-x', '-k', ipa.path, extraction.path],
    );
    _require(result.exitCode == 0, 'invalid_ipa');
    final payload = Directory('${extraction.path}/Payload');
    final apps = payload
        .listSync()
        .whereType<Directory>()
        .where((entry) => entry.path.endsWith('.app'))
        .toList();
    _require(apps.length == 1, 'runner_app_count');
    final app = apps.single;

    final info = File('${app.path}/Info.plist');
    _require(info.existsSync(), 'missing_app_info');
    final bundleId = await _plistRaw(info, 'CFBundleIdentifier');
    _require(bundleId == expectations.bundleId, 'runner_bundle_id');

    await _verifyCodeSignature(app);
    final entitlements = await _codesignEntitlements(app);
    _require(
      _stringForKey(entitlements, 'aps-environment') ==
          expectations.apsEnvironment,
      'aps_environment',
    );
    _require(
      _stringForKey(
            entitlements,
            'com.apple.developer.team-identifier',
          ) ==
          expectations.teamId,
      'runner_team_id',
    );
    await _verifyProvisioning(app, bundleId, expectations.teamId);

    stdout.writeln(
      jsonEncode(<String, Object?>{
        'ok': true,
        'surface': 'ipa',
        'bundle_id': bundleId,
        'team_id': expectations.teamId,
        'aps_environment': expectations.apsEnvironment,
      }),
    );
  } on _VerificationException catch (error) {
    stderr.writeln(jsonEncode(<String, Object?>{
      'ok': false,
      'error': error.code,
    }));
    exitCode = 1;
  } on ProcessException {
    stderr.writeln(jsonEncode(<String, Object?>{
      'ok': false,
      'error': 'tool_unavailable',
    }));
    exitCode = 69;
  } on FileSystemException {
    stderr.writeln(jsonEncode(<String, Object?>{
      'ok': false,
      'error': 'missing_input',
    }));
    exitCode = 1;
  } on FormatException catch (error) {
    stderr.writeln(jsonEncode(<String, Object?>{
      'ok': false,
      'error': error.message,
    }));
    exitCode = 64;
  } finally {
    if (extraction != null && extraction.existsSync()) {
      extraction.deleteSync(recursive: true);
    }
  }
}

Future<void> _verifyCodeSignature(Directory bundle) async {
  final result = await Process.run(
    'codesign',
    <String>['--verify', '--deep', '--strict', bundle.path],
  );
  _require(result.exitCode == 0, 'invalid_code_signature');
}

Future<String> _codesignEntitlements(Directory bundle) async {
  final result = await Process.run(
    'codesign',
    <String>['-d', '--entitlements', ':-', bundle.path],
  );
  _require(result.exitCode == 0, 'missing_signed_entitlements');
  final output = '${result.stdout}\n${result.stderr}';
  _require(output.contains('<plist'), 'missing_signed_entitlements');
  return output;
}

Future<void> _verifyProvisioning(
  Directory bundle,
  String bundleId,
  String teamId,
) async {
  final profile = File('${bundle.path}/embedded.mobileprovision');
  _require(profile.existsSync(), 'runner_profile');
  final result = await Process.run(
    'security',
    <String>['cms', '-D', '-i', profile.path],
  );
  _require(result.exitCode == 0, 'runner_profile');
  final xml = result.stdout.toString();
  final applicationIdentifier = _stringForKey(xml, 'application-identifier');
  _require(
    applicationIdentifier != null &&
        applicationIdentifier.endsWith('.$bundleId'),
    'runner_application_identifier',
  );
  _require(
    _arrayForKey(xml, 'TeamIdentifier').contains(teamId),
    'runner_profile_team',
  );
  _require(
    !_boolForKey(xml, 'get-task-allow') &&
        !xml.contains('ProvisionedDevices') &&
        !xml.contains('ProvisionsAllDevices'),
    'runner_export_method',
  );
}

Future<String> _plistRaw(File plist, String keyPath) async {
  _require(plist.existsSync(), 'missing_plist');
  final result = await Process.run(
    'plutil',
    <String>['-extract', keyPath, 'raw', '-o', '-', plist.path],
  );
  _require(result.exitCode == 0, 'missing_plist_key');
  return result.stdout.toString().trim();
}

List<String> _arrayForKey(String xml, String key) {
  final match = RegExp(
    '<key>\\s*${RegExp.escape(key)}\\s*</key>\\s*<array>(.*?)</array>',
    dotAll: true,
  ).firstMatch(xml);
  if (match == null) return const <String>[];
  return RegExp(r'<string>\s*(.*?)\s*</string>', dotAll: true)
      .allMatches(match.group(1)!)
      .map((entry) => entry.group(1)!.trim())
      .toList();
}

String? _stringForKey(String xml, String key) {
  return RegExp(
    '<key>\\s*${RegExp.escape(key)}\\s*</key>\\s*<string>\\s*(.*?)\\s*</string>',
    dotAll: true,
  ).firstMatch(xml)?.group(1)?.trim();
}

bool _boolForKey(String xml, String key) {
  return RegExp(
    '<key>\\s*${RegExp.escape(key)}\\s*</key>\\s*<true\\s*/>',
  ).hasMatch(xml);
}

void _require(bool condition, String code) {
  if (!condition) throw _VerificationException(code);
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
      if (!<String>{'--ipa', '--schema'}.contains(option)) {
        throw const FormatException('usage_error');
      }
      if (values.containsKey(option)) {
        throw const FormatException('usage_error');
      }
      values[option] = arguments[index + 1];
    }
    final ipa = values['--ipa'];
    if (ipa == null || ipa.isEmpty) {
      throw const FormatException('usage_error');
    }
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
      if (FileSystemEntity.typeSync(schema.path) !=
          FileSystemEntityType.file) {
        throw const _VerificationException('missing_schema');
      }
      final decoded = jsonDecode(schema.readAsStringSync());
      if (decoded is! Map<String, Object?> ||
          decoded['ios'] is! Map<String, Object?>) {
        throw const _VerificationException('missing_ios_schema');
      }
    }
    final environment = Platform.environment;
    return _Expectations(
      bundleId: environment['MOYEO_IOS_BUNDLE_ID'] ?? _defaultBundleId,
      teamId: environment['MOYEO_IOS_TEAM_ID'] ?? _defaultTeamId,
      apsEnvironment:
          environment['MOYEO_IOS_APS_ENVIRONMENT'] ?? _defaultApsEnvironment,
    );
  }

  final String bundleId;
  final String teamId;
  final String apsEnvironment;
}

final class _VerificationException implements Exception {
  const _VerificationException(this.code);

  final String code;
}
