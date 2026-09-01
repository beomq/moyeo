import 'dart:convert';
import 'dart:io';

void main(List<String> arguments) async {
  try {
    final options = _Options.parse(arguments);
    final source = await File(options.source).readAsString();
    final sourceKey = _parseDotEnv(source)['KAKAO_NATIVE_APP_KEY'];
    final environmentKey = Platform.environment['KAKAO_NATIVE_APP_KEY'];
    final nativeKey =
        environmentKey != null && environmentKey.isNotEmpty
            ? environmentKey
            : sourceKey;
    if (nativeKey == null || !_isValidNativeKey(nativeKey)) {
      throw const _ConfigException('missing_kakao_native_key');
    }

    final output = File(options.output);
    await output.parent.create(recursive: true);
    await output.writeAsString(
      'KAKAO_URL_SCHEME=kakao$nativeKey\n',
      flush: true,
    );
    stdout.writeln('{"ok":true,"settingCount":1}');
  } on _ConfigException catch (error) {
    stderr.writeln('{"ok":false,"error":"${error.code}"}');
    exitCode = 64;
  } on FileSystemException {
    stderr.writeln('{"ok":false,"error":"input_unavailable"}');
    exitCode = 66;
  } on FormatException {
    stderr.writeln('{"ok":false,"error":"malformed_input"}');
    exitCode = 65;
  }
}

Map<String, String> _parseDotEnv(String source) {
  final values = <String, String>{};
  for (final rawLine in const LineSplitter().convert(source)) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final separator = line.indexOf('=');
    if (separator <= 0) throw const FormatException();
    final key = line.substring(0, separator).trim();
    var value = line.substring(separator + 1).trim();
    if (value.length >= 2 &&
        ((value.startsWith('"') && value.endsWith('"')) ||
            (value.startsWith("'") && value.endsWith("'")))) {
      value = value.substring(1, value.length - 1);
    }
    values[key] = value;
  }
  return values;
}

bool _isValidNativeKey(String value) {
  return value == value.trim() &&
      value.length >= 8 &&
      value.codeUnits.every(
        (codeUnit) =>
            (codeUnit >= 48 && codeUnit <= 57) ||
            (codeUnit >= 65 && codeUnit <= 90) ||
            (codeUnit >= 97 && codeUnit <= 122),
      );
}

final class _Options {
  const _Options({required this.source, required this.output});

  final String source;
  final String output;

  static _Options parse(List<String> arguments) {
    if (arguments.length != 4 ||
        arguments[0] != '--source' ||
        arguments[1].isEmpty ||
        arguments[2] != '--output' ||
        arguments[3].isEmpty) {
      throw const FormatException();
    }
    return _Options(source: arguments[1], output: arguments[3]);
  }
}

final class _ConfigException implements Exception {
  const _ConfigException(this.code);

  final String code;
}
