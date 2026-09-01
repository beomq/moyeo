import 'dart:convert';
import 'dart:io';

const _canonicalScheme = 'com.beomseok.moyeo';
const _canonicalApplicationId = 'com.beomseok.moyeo';
const _canonicalBundleId = 'com.beomseok.moyeo';
const _canonicalTeamId = 'Q4E6NKD9VN';

void main(List<String> arguments) {
  try {
    final options = _Options.parse(arguments);
    _readSchemaContract(options.schema);
    final input = _readObject(options.input);
    _rejectSecretShapes(input);
    final summary = _validateInput(input);
    stdout.writeln(
      jsonEncode(<String, Object>{'ok': true, 'schemaVersion': 1, ...summary}),
    );
  } on _ValidationException catch (error) {
    stderr.writeln(
      jsonEncode(<String, Object>{'ok': false, 'error': error.code}),
    );
    exitCode = 64;
  } on FileSystemException {
    stderr.writeln(
      jsonEncode(<String, Object>{'ok': false, 'error': 'input_unavailable'}),
    );
    exitCode = 66;
  } catch (_) {
    stderr.writeln(
      jsonEncode(<String, Object>{'ok': false, 'error': 'malformed_input'}),
    );
    exitCode = 65;
  }
}

void _readSchemaContract(String path) {
  final schema = _readObject(path);
  final properties = schema['properties'];
  if (properties is! Map<String, dynamic> ||
      !_hasConst(properties['schemaVersion'], 1)) {
    throw const _ValidationException('schema_contract');
  }
  final native = properties['native'];
  if (native is! Map<String, dynamic>) {
    throw const _ValidationException('schema_contract');
  }
  final nativeProperties = native['properties'];
  if (nativeProperties is! Map<String, dynamic> ||
      !_hasConst(nativeProperties['scheme'], _canonicalScheme)) {
    throw const _ValidationException('schema_contract');
  }
  final android = nativeProperties['android'];
  final ios = nativeProperties['ios'];
  final androidProperties =
      android is Map<String, dynamic> ? android['properties'] : null;
  final iosProperties = ios is Map<String, dynamic> ? ios['properties'] : null;
  if (androidProperties is! Map<String, dynamic> ||
      iosProperties is! Map<String, dynamic> ||
      !_hasConst(androidProperties['applicationId'], _canonicalApplicationId) ||
      !_hasConst(iosProperties['bundleId'], _canonicalBundleId) ||
      !_hasConst(iosProperties['teamId'], _canonicalTeamId)) {
    throw const _ValidationException('schema_contract');
  }
}

bool _hasConst(Object? declaration, Object expected) {
  return declaration is Map<String, dynamic> &&
      declaration['const'] == expected;
}

Map<String, dynamic> _readObject(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    throw const _ValidationException('input_unavailable');
  }
  final decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    throw const _ValidationException('malformed_input');
  }
  return decoded;
}

void _rejectSecretShapes(Object? value) {
  if (value is Map<String, dynamic>) {
    for (final entry in value.entries) {
      if (_isSecretField(entry.key) || _isSecretValue(entry.value)) {
        throw const _ValidationException('secret_field');
      }
      _rejectSecretShapes(entry.value);
    }
  } else if (value is List<Object?>) {
    for (final item in value) {
      _rejectSecretShapes(item);
    }
  }
}

bool _isSecretField(String field) {
  final normalized = field.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  const denied = <String>[
    'secret',
    'password',
    'token',
    'private',
    'apikey',
    'accesskey',
    'serviceaccount',
    'servicerole',
    'keystore',
    'credential',
  ];
  return denied.any(normalized.contains);
}

bool _isSecretValue(Object? value) {
  if (value is! String) return false;
  final normalized = value.toLowerCase();
  return normalized.contains('secret') ||
      normalized.contains('password') ||
      normalized.contains('token') ||
      normalized.contains('private key') ||
      normalized.contains('service_role') ||
      normalized.contains('service-role') ||
      RegExp(r'-----begin [^-]*private key-----').hasMatch(normalized) ||
      RegExp(
        r'\beyj[a-z0-9_-]{20,}\.[a-z0-9_-]{10,}\.',
        caseSensitive: false,
      ).hasMatch(value);
}

Map<String, Object> _validateInput(Map<String, dynamic> input) {
  _expectKeys(input, const <String>{'schemaVersion', 'native', 'external'});
  if (input['schemaVersion'] != 1) {
    throw const _ValidationException('schema_version');
  }

  final native = _map(input['native'], 'native');
  _expectKeys(native, const <String>{'scheme', 'android', 'ios'});
  if (native['scheme'] != _canonicalScheme) {
    throw const _ValidationException('scheme');
  }

  final android = _map(native['android'], 'android');
  _expectKeys(android, const <String>{'applicationId'});
  if (android['applicationId'] != _canonicalApplicationId) {
    throw const _ValidationException('application_id');
  }

  final ios = _map(native['ios'], 'ios');
  _expectKeys(ios, const <String>{'bundleId', 'teamId'});
  if (ios['bundleId'] != _canonicalBundleId) {
    throw const _ValidationException('bundle_id');
  }
  if (ios['teamId'] != _canonicalTeamId ||
      !RegExp(r'^[A-Z0-9]{10}$').hasMatch('${ios['teamId']}')) {
    throw const _ValidationException('team_id');
  }

  final externalValue = input['external'];
  var optionalFieldCount = 0;
  if (externalValue != null) {
    final external = _map(externalValue, 'external');
    _expectKeys(external, const <String>{
      'privacyPolicyUrl',
      'supportUrl',
      'accountDeletionUrl',
      'appleAppStoreId',
      'googlePlayPackageName',
    });
    optionalFieldCount = external.length;
    for (final key in const <String>[
      'privacyPolicyUrl',
      'supportUrl',
      'accountDeletionUrl',
    ]) {
      if (!external.containsKey(key)) continue;
      final value = external[key];
      if (value == null) {
        throw const _ValidationException('external_field_type');
      }
      if (value is! String || !_isHttpsUrl(value)) {
        throw const _ValidationException('https_required');
      }
    }
    final appleAppStoreId = external['appleAppStoreId'];
    if (external.containsKey('appleAppStoreId') && appleAppStoreId == null) {
      throw const _ValidationException('external_field_type');
    }
    if (appleAppStoreId != null &&
        (appleAppStoreId is! String ||
            !RegExp(r'^[0-9]+$').hasMatch(appleAppStoreId))) {
      throw const _ValidationException('store_identifier');
    }
    final packageName = external['googlePlayPackageName'];
    if (external.containsKey('googlePlayPackageName') && packageName == null) {
      throw const _ValidationException('external_field_type');
    }
    if (packageName != null &&
        (packageName is! String || !_isPackageName(packageName))) {
      throw const _ValidationException('store_identifier');
    }
  }

  return <String, Object>{
    'scheme': _canonicalScheme,
    'androidApplicationId': _canonicalApplicationId,
    'iosBundleId': _canonicalBundleId,
    'iosTeamId': _canonicalTeamId,
    'optionalFieldCount': optionalFieldCount,
  };
}

Map<String, dynamic> _map(Object? value, String field) {
  if (value is! Map<String, dynamic>) {
    throw _ValidationException('missing_$field');
  }
  return value;
}

void _expectKeys(Map<String, dynamic> value, Set<String> allowed) {
  for (final key in value.keys) {
    if (!allowed.contains(key)) {
      throw const _ValidationException('unknown_field');
    }
  }
}

bool _isHttpsUrl(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

bool _isPackageName(String value) {
  return RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$').hasMatch(value);
}

final class _Options {
  const _Options({required this.schema, required this.input});

  final String schema;
  final String input;

  static _Options parse(List<String> arguments) {
    if (arguments.length != 4 ||
        arguments[0] != '--schema' ||
        arguments[2] != '--input' ||
        arguments[1].isEmpty ||
        arguments[3].isEmpty) {
      throw const _ValidationException('usage');
    }
    return _Options(schema: arguments[1], input: arguments[3]);
  }
}

final class _ValidationException implements Exception {
  const _ValidationException(this.code);

  final String code;
}
