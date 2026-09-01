import 'dart:convert';
import 'dart:io';

import 'package:moyeo/core/config.dart';

void main(List<String> arguments) async {
  try {
    final options = _Options.parse(arguments);
    final source = await File(options.source).readAsString();
    final values = _parseDotEnv(source);
    final config =
        ClientConfig(
          supabaseUrl: values['NEXT_PUBLIC_SUPABASE_URL'] ?? '',
          supabasePublishableKey: values['NEXT_PUBLIC_SUPABASE_ANON_KEY'] ?? '',
          nativeScheme: Config.nativeScheme,
          kakaoNativeAppKey: values['KAKAO_NATIVE_APP_KEY'] ?? '',
        ).validated();
    final defines = <String, String>{
      'NEXT_PUBLIC_SUPABASE_URL': config.supabaseUrl,
      'NEXT_PUBLIC_SUPABASE_ANON_KEY': config.supabasePublishableKey,
      if (config.kakaoNativeAppKey.isNotEmpty)
        'KAKAO_NATIVE_APP_KEY': config.kakaoNativeAppKey,
      'MOYEO_NATIVE_SCHEME': config.nativeScheme,
    };
    final output = File(options.output);
    await output.parent.create(recursive: true);
    await output.writeAsString('${jsonEncode(defines)}\n', flush: true);
    stdout.writeln(
      jsonEncode(<String, Object>{'ok': true, 'defineCount': defines.length}),
    );
  } on ConfigException catch (error) {
    stderr.writeln(
      jsonEncode(<String, Object>{'ok': false, 'error': error.stableCode}),
    );
    exitCode = 64;
  } on FileSystemException {
    stderr.writeln(
      jsonEncode(<String, Object>{'ok': false, 'error': 'input_unavailable'}),
    );
    exitCode = 66;
  } on FormatException {
    stderr.writeln(
      jsonEncode(<String, Object>{'ok': false, 'error': 'malformed_input'}),
    );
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
