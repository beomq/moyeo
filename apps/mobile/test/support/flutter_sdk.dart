import 'dart:convert';
import 'dart:io';

final String flutterDartExecutable = _sdkFile(
  'bin${Platform.pathSeparator}dart${Platform.isWindows ? '.exe' : ''}',
);

final String materialIconsFontPath = _materialFontFile(
  'MaterialIcons-Regular.otf',
);

final String robotoRegularFontPath = _materialFontFile('Roboto-Regular.ttf');

String _materialFontFile(String filename) => _sdkFile(
  'bin${Platform.pathSeparator}cache${Platform.pathSeparator}artifacts'
  '${Platform.pathSeparator}material_fonts${Platform.pathSeparator}$filename',
);

String _sdkFile(String relativePath) {
  final file = File(
    '${_flutterSdkRoot().path}${Platform.pathSeparator}$relativePath',
  );
  if (!file.existsSync()) {
    throw StateError('Flutter SDK file not found: ${file.path}');
  }
  return file.absolute.path;
}

Directory _flutterSdkRoot() {
  final environmentRoot = Platform.environment['FLUTTER_ROOT'];
  if (environmentRoot != null && environmentRoot.isNotEmpty) {
    final root = Directory(environmentRoot);
    if (_isFlutterSdk(root)) return root;
  }

  final packageConfig = _findPackageConfig();
  final decoded = jsonDecode(packageConfig.readAsStringSync());
  final packages = (decoded as Map<String, Object?>)['packages'] as List;
  for (final package in packages.cast<Map<String, Object?>>()) {
    if (package['name'] != 'flutter') continue;
    final rootUri = packageConfig.uri.resolve(package['rootUri']! as String);
    final root = Directory.fromUri(rootUri).parent.parent;
    if (_isFlutterSdk(root)) return root;
  }

  throw StateError(
    'Unable to locate Flutter SDK from FLUTTER_ROOT or ${packageConfig.path}',
  );
}

File _findPackageConfig() {
  var directory = Directory.current.absolute;
  while (true) {
    final candidate = File(
      '${directory.path}${Platform.pathSeparator}.dart_tool'
      '${Platform.pathSeparator}package_config.json',
    );
    if (candidate.existsSync()) return candidate;
    final parent = directory.parent;
    if (parent.path == directory.path) break;
    directory = parent;
  }
  throw StateError(
    'Unable to find .dart_tool/package_config.json from ${Directory.current.path}',
  );
}

bool _isFlutterSdk(Directory root) =>
    File(
      '${root.path}${Platform.pathSeparator}packages${Platform.pathSeparator}'
      'flutter${Platform.pathSeparator}pubspec.yaml',
    ).existsSync();
