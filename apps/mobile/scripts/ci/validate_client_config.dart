import 'dart:convert';
import 'dart:io';

import 'package:moyeo/core/client_key.dart' as client_key;

const _canonicalScheme = 'com.beomseok.moyeo';
const _allowedDefines = <String>{
  'NEXT_PUBLIC_SUPABASE_URL',
  'NEXT_PUBLIC_SUPABASE_ANON_KEY',
  'KAKAO_NATIVE_APP_KEY',
  'MOYEO_NATIVE_SCHEME',
};

void main(List<String> arguments) {
  try {
    final options = _Options.parse(arguments);
    final defines = _readObject(options.defines);
    _rejectSecretShapes(defines);
    final summary = _validateDefines(defines);
    final scannedFiles = _scanClientSurface(options.root);
    stdout.writeln(
      jsonEncode(<String, Object>{
        'ok': true,
        'defineCount': summary,
        'scannedFiles': scannedFiles,
      }),
    );
  } on _ValidationException catch (error) {
    stderr.writeln(
      jsonEncode(<String, Object>{'ok': false, 'error': error.code}),
    );
    exitCode = error.exitCode;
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

Map<String, dynamic> _readObject(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    throw const _ValidationException('input_unavailable', 66);
  }
  final decoded = jsonDecode(file.readAsStringSync());
  if (decoded is! Map<String, dynamic>) {
    throw const _ValidationException('malformed_input', 65);
  }
  return decoded;
}

int _validateDefines(Map<String, dynamic> defines) {
  if (defines.keys.any((key) => !_allowedDefines.contains(key))) {
    throw const _ValidationException('unknown_define', 64);
  }
  for (final required in const <String>[
    'NEXT_PUBLIC_SUPABASE_URL',
    'NEXT_PUBLIC_SUPABASE_ANON_KEY',
    'MOYEO_NATIVE_SCHEME',
  ]) {
    final value = defines[required];
    if (value is! String || value.trim().isEmpty) {
      throw _ValidationException('missing_define', 64);
    }
  }

  final url = defines['NEXT_PUBLIC_SUPABASE_URL'] as String;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const _ValidationException('invalid_supabase_url', 64);
  }

  final publishableKey = defines['NEXT_PUBLIC_SUPABASE_ANON_KEY'] as String;
  final isModern =
      publishableKey.startsWith('sb_publishable_') &&
      publishableKey.length > 15;
  final isLegacy = client_key.isClientSafeLegacyPublishableKey(publishableKey);
  if ((!isModern && !isLegacy) || publishableKey != publishableKey.trim()) {
    throw const _ValidationException('invalid_supabase_publishable_key', 64);
  }
  if (defines['MOYEO_NATIVE_SCHEME'] != _canonicalScheme) {
    throw const _ValidationException('invalid_native_scheme', 64);
  }
  final kakao = defines['KAKAO_NATIVE_APP_KEY'];
  if (kakao != null &&
      (kakao is! String ||
          kakao.trim().isEmpty ||
          kakao != kakao.trim() ||
          kakao.length < 8)) {
    throw const _ValidationException('invalid_kakao_native_key', 64);
  }
  return defines.length;
}

void _rejectSecretShapes(Object? value) {
  if (value is Map<String, dynamic>) {
    for (final entry in value.entries) {
      if (_isSecretField(entry.key) || _isSecretValue(entry.value)) {
        throw const _ValidationException('secret_field', 64);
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
  const denied = <String>{
    'supabaseservicerolekey',
    'servicerolekey',
    'firebase service account key',
    'firebase service account',
    'fcmprivatekey',
    'privatekey',
    'keystorepassword',
    'keypassword',
    'keystoreb64',
    'serviceaccount',
  };
  return denied.any(
    (candidate) => normalized.contains(candidate.replaceAll(' ', '')),
  );
}

bool _isSecretValue(Object? value) {
  if (value is! String) return false;
  final normalized = value.toLowerCase();
  return normalized.contains('service_role') ||
      normalized.contains('service-role') ||
      normalized.contains('private key') ||
      normalized.contains('private_key') ||
      normalized.contains('-----begin');
}

int _scanClientSurface(String root) {
  final rootDirectory = Directory(root);
  if (!rootDirectory.existsSync()) {
    throw const _ValidationException('input_unavailable', 66);
  }
  final paths = <String>['$root/lib', '$root/pubspec.yaml', '$root/assets'];
  var count = 0;
  for (final path in paths) {
    final entity = FileSystemEntity.typeSync(path);
    if (entity == FileSystemEntityType.file) {
      _scanFile(File(path));
      count++;
    } else if (entity == FileSystemEntityType.directory) {
      for (final file
          in Directory(path).listSync(recursive: true).whereType<File>()) {
        if (_isTextFile(file.path)) {
          _scanFile(file);
          count++;
        }
      }
    }
  }
  return count;
}

bool _isTextFile(String path) {
  final fileName = path.split(Platform.pathSeparator).last;
  if (fileName.startsWith('.')) return false;
  final lower = path.toLowerCase();
  return !lower.endsWith('.ttf') &&
      !lower.endsWith('.otf') &&
      !lower.endsWith('.png') &&
      !lower.endsWith('.jpg') &&
      !lower.endsWith('.jpeg') &&
      !lower.endsWith('.webp') &&
      !lower.endsWith('.gif');
}

void _scanFile(File file) {
  final contents = file.readAsStringSync();
  final deniedName = RegExp(
    r'\b(?:SUPABASE_SERVICE_ROLE_KEY|FIREBASE_SERVICE_ACCOUNT_KEY|'
    r'FCM_PRIVATE_KEY|PRIVATE_KEY|KEYSTORE_PASSWORD|KEY_PASSWORD)\b',
  );
  if (deniedName.hasMatch(contents)) {
    throw const _ValidationException('secret_in_client_surface', 64);
  }
  final deniedLiteral = RegExp(
    r'''(?:=|:)\s*['"][^'"]*(?:service[_-]role|private[_ ]key|-----begin)[^'"]*['"]''',
    caseSensitive: false,
  );
  if (deniedLiteral.hasMatch(contents)) {
    throw const _ValidationException('secret_in_client_surface', 64);
  }
}

final class _Options {
  const _Options({required this.defines, required this.root});

  final String defines;
  final String root;

  static _Options parse(List<String> arguments) {
    if (arguments.length != 2 ||
        arguments[0] != '--defines' ||
        arguments[1].isEmpty) {
      throw const _ValidationException('usage', 64);
    }
    return _Options(defines: arguments[1], root: '.');
  }
}

final class _ValidationException implements Exception {
  const _ValidationException(this.code, this.exitCode);

  final String code;
  final int exitCode;
}
