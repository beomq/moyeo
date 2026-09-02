import 'dart:convert';
import 'dart:io';

/// Fails when the Kakao key injected into the native SDK is the REST API key
/// that Supabase uses for its server-side OAuth exchange.
///
/// Both keys are 32-character hex strings, so a swapped value builds and signs
/// cleanly and only fails at runtime with Kakao error KOE008. This check makes
/// the mismatch a build-time failure instead.
void main(List<String> arguments) async {
  try {
    final options = _Options.parse(arguments);
    final nativeKey = await _readNativeKey(options.envFile);
    final restKey = options.supabaseKakaoClientId;

    if (nativeKey.isEmpty) {
      throw const _CheckException('missing_kakao_native_key');
    }
    if (restKey.isNotEmpty && nativeKey == restKey) {
      throw const _CheckException('kakao_native_key_is_rest_key');
    }

    stdout.writeln('{"ok":true,"check":"kakao_key_type"}');
  } on _CheckException catch (error) {
    stderr.writeln('{"ok":false,"error":"${error.code}"}');
    exitCode = 64;
  } on FileSystemException {
    stderr.writeln('{"ok":false,"error":"env_unavailable"}');
    exitCode = 66;
  } on FormatException {
    stderr.writeln('{"ok":false,"error":"malformed_env"}');
    exitCode = 65;
  }
}

Future<String> _readNativeKey(String path) async {
  final source = await File(path).readAsString();
  for (final rawLine in const LineSplitter().convert(source)) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final separator = line.indexOf('=');
    if (separator <= 0) throw const FormatException();
    if (line.substring(0, separator).trim() != 'KAKAO_NATIVE_APP_KEY') {
      continue;
    }
    return line.substring(separator + 1).trim();
  }
  return '';
}

final class _Options {
  const _Options({required this.envFile, required this.supabaseKakaoClientId});

  final String envFile;
  final String supabaseKakaoClientId;

  static _Options parse(List<String> arguments) {
    var envFile = '.env';
    var supabaseKakaoClientId = '';
    for (var index = 0; index < arguments.length; index++) {
      switch (arguments[index]) {
        case '--env':
          envFile = _valueAt(arguments, index + 1);
          index++;
        case '--supabase-kakao-client-id':
          supabaseKakaoClientId = _valueAt(arguments, index + 1);
          index++;
        default:
          throw const _CheckException('unknown_argument');
      }
    }
    return _Options(
      envFile: envFile,
      supabaseKakaoClientId: supabaseKakaoClientId,
    );
  }

  static String _valueAt(List<String> arguments, int index) {
    if (index >= arguments.length) {
      throw const _CheckException('missing_argument_value');
    }
    return arguments[index];
  }
}

final class _CheckException implements Exception {
  const _CheckException(this.code);

  final String code;
}
