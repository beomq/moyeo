import 'dart:convert';
import 'dart:io';

const _androidEnvironment = <String>[
  'MOYEO_ANDROID_KEYSTORE_B64',
  'MOYEO_ANDROID_KEYSTORE_PASSWORD',
  'MOYEO_ANDROID_KEY_ALIAS',
  'MOYEO_ANDROID_KEY_PASSWORD',
  'MOYEO_ANDROID_CERT_SHA256',
  'MOYEO_ANDROID_APPLICATION_ID',
];

void main(List<String> arguments) {
  try {
    final options = _Options.parse(arguments);
    if (options.platform != 'android') {
      throw const _SigningException('unsupported signing platform');
    }
    _verifySchema(options.schema);
    final environment = _readAndroidEnvironment();
    final keystore = _decodeKeystore(environment);
    final output = _createPrivateDirectory(options.output);

    try {
      final keystoreFile = File('${output.path}/upload.jks');
      final keystorePasswordFile = File('${output.path}/ks.pass');
      final keyPasswordFile = File('${output.path}/key.pass');
      _writePrivateBytes(keystoreFile, keystore);
      _writePrivateText(
        keystorePasswordFile,
        environment['MOYEO_ANDROID_KEYSTORE_PASSWORD']!,
      );
      _writePrivateText(
        keyPasswordFile,
        environment['MOYEO_ANDROID_KEY_PASSWORD']!,
      );

      stdout.writeln(
        jsonEncode(<String, Object>{
          'ok': true,
          'platform': 'android',
          'output': output.absolute.path,
          'environment': <String, String>{
            'MOYEO_ANDROID_KEYSTORE_PATH': keystoreFile.absolute.path,
          },
          'files': <String, String>{
            'keystore': keystoreFile.absolute.path,
            'keystorePassword': keystorePasswordFile.absolute.path,
            'keyPassword': keyPasswordFile.absolute.path,
          },
        }),
      );
    } catch (_) {
      if (output.existsSync()) output.deleteSync(recursive: true);
      rethrow;
    }
  } on _SigningException catch (error) {
    stderr.writeln(error.message);
    exitCode = 64;
  } on FileSystemException {
    stderr.writeln('invalid release signing configuration: filesystem error');
    exitCode = 74;
  } on FormatException {
    stderr.writeln('invalid release signing configuration: malformed schema');
    exitCode = 65;
  } catch (_) {
    stderr.writeln('invalid release signing configuration');
    exitCode = 70;
  }
}

void _verifySchema(String path) {
  final source = File(path);
  if (FileSystemEntity.typeSync(source.path) != FileSystemEntityType.file) {
    throw const _SigningException(
      'invalid release signing configuration: schema unavailable',
    );
  }
  final schema = jsonDecode(source.readAsStringSync()) as Map<String, Object?>;
  final android = schema['android'] as Map<String, Object?>?;
  final declared = android?['requiredEnvironment'];
  if (declared is! List ||
      declared.length != _androidEnvironment.length ||
      !_sameStrings(declared, _androidEnvironment)) {
    throw const _SigningException(
      'invalid release signing configuration: Android schema contract',
    );
  }
}

bool _sameStrings(List<Object?> actual, List<String> expected) {
  for (var index = 0; index < expected.length; index++) {
    if (actual[index] != expected[index]) return false;
  }
  return true;
}

Map<String, String> _readAndroidEnvironment() {
  final values = <String, String>{};
  for (final name in _androidEnvironment) {
    final value = Platform.environment[name];
    if (value == null || value.isEmpty) {
      throw _SigningException('missing release signing configuration: $name');
    }
    values[name] = value;
  }
  final digest = values['MOYEO_ANDROID_CERT_SHA256']!.replaceAll(':', '');
  if (!RegExp(r'^[0-9A-Fa-f]{64}$').hasMatch(digest)) {
    throw const _SigningException(
      'invalid release signing configuration: MOYEO_ANDROID_CERT_SHA256',
    );
  }
  if (!RegExp(
    r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$',
  ).hasMatch(values['MOYEO_ANDROID_APPLICATION_ID']!)) {
    throw const _SigningException(
      'invalid release signing configuration: MOYEO_ANDROID_APPLICATION_ID',
    );
  }
  return values;
}

List<int> _decodeKeystore(Map<String, String> environment) {
  final encoded = environment['MOYEO_ANDROID_KEYSTORE_B64']!;
  try {
    if (encoded.trim() != encoded || encoded.isEmpty) {
      throw const FormatException();
    }
    return base64Decode(encoded);
  } on FormatException {
    throw const _SigningException(
      'invalid release signing configuration: MOYEO_ANDROID_KEYSTORE_B64',
    );
  }
}

Directory _createPrivateDirectory(String path) {
  final entityType = FileSystemEntity.typeSync(path, followLinks: false);
  if (entityType != FileSystemEntityType.notFound) {
    throw const _SigningException(
      'invalid release signing configuration: output already exists',
    );
  }
  final output = Directory(path)..createSync(recursive: false);
  _chmod(output.path, '700');
  return output;
}

void _writePrivateBytes(File file, List<int> contents) {
  file.writeAsBytesSync(contents, flush: true);
  _chmod(file.path, '600');
}

void _writePrivateText(File file, String contents) {
  file.writeAsStringSync(contents, flush: true);
  _chmod(file.path, '600');
}

void _chmod(String path, String mode) {
  if (Platform.isWindows) return;
  final result = Process.runSync('chmod', <String>[mode, path]);
  if (result.exitCode != 0) {
    throw const FileSystemException('chmod failed');
  }
}

final class _Options {
  const _Options({
    required this.platform,
    required this.schema,
    required this.output,
  });

  final String platform;
  final String schema;
  final String output;

  static _Options parse(List<String> arguments) {
    if (arguments.length != 5 ||
        arguments[1] != '--schema' ||
        arguments[3] != '--output' ||
        arguments[0].startsWith('-') ||
        arguments[2].isEmpty ||
        arguments[4].isEmpty) {
      throw const _SigningException(
        'usage: materialize_signing.dart android '
        '--schema PATH --output PATH',
      );
    }
    return _Options(
      platform: arguments[0],
      schema: arguments[2],
      output: arguments[4],
    );
  }
}

final class _SigningException implements Exception {
  const _SigningException(this.message);

  final String message;
}
