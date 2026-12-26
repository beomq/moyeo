import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

const _defaultEntitlements = 'ios/Runner/Runner.entitlements';
const _defaultReleaseEntitlements = 'ios/Runner/RunnerRelease.entitlements';
const _defaultProject = 'ios/Runner.xcodeproj/project.pbxproj';
const _defaultPubLock = 'pubspec.lock';
const _defaultManifest =
    'ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/Package.swift';
const _appleEntitlement = 'com.apple.developer.applesignin';
const _appleCapability = 'com.apple.SignInWithApple';

void main(List<String> arguments) {
  try {
    final invocation = _Invocation.parse(arguments);
    final entitlements = _readRegularFile(
      invocation.entitlements,
      'missing_entitlements',
    );
    final releaseEntitlements = _readRegularFile(
      invocation.releaseEntitlements,
      'missing_release_entitlements',
    );
    final project = _readRegularFile(invocation.project, 'missing_project');
    final pubLock = _readRegularFile(invocation.pubLock, 'missing_pub_lock');
    final manifest = invocation.manifest;

    _assertEntitlements(entitlements);
    _assertEntitlements(releaseEntitlements);
    _assertProject(project);
    _assertPackageManager(_readRegularFile('pubspec.yaml', 'missing_pubspec'));
    _assertApplePackage(pubLock);
    if (manifest != null) {
      _assertLinkedProduct(_readRegularFile(manifest, 'missing_manifest'));
    }

    stdout.writeln(
      jsonEncode(<String, Object?>{
        'ok': true,
        'apple_sign_in_entitlement': <String>['Default'],
        'system_capability': 'enabled',
        'configurations': const <String>['Debug', 'Profile', 'Release'],
        'linked_product':
            manifest == null ? 'not_checked' : 'sign_in_with_apple',
      }),
    );
  } on _AssertionFailure catch (error) {
    stderr.writeln(
      jsonEncode(<String, Object?>{'ok': false, 'error': error.code}),
    );
    exitCode = 1;
  } on FormatException {
    stderr.writeln(
      jsonEncode(<String, Object?>{'ok': false, 'error': 'usage_error'}),
    );
    exitCode = 64;
  } on FileSystemException {
    stderr.writeln(
      jsonEncode(<String, Object?>{'ok': false, 'error': 'missing_input'}),
    );
    exitCode = 1;
  }
}

void _assertEntitlements(String xml) {
  final keyPattern = RegExp(
    '<key>\\s*${RegExp.escape(_appleEntitlement)}\\s*</key>',
  );
  _require(
    keyPattern.allMatches(xml).length == 1,
    'apple_entitlement_key_count',
  );
  final match = RegExp(
    '<key>\\s*${RegExp.escape(_appleEntitlement)}\\s*</key>'
    r'\s*<array>(.*?)</array>',
    dotAll: true,
  ).firstMatch(xml);
  _require(match != null, 'apple_entitlement_shape');
  final body = match!.group(1)!;
  final valuePattern = RegExp(r'<string>\s*([^<]*?)\s*</string>');
  final values = valuePattern
      .allMatches(body)
      .map((entry) => entry.group(1)!.trim())
      .toList(growable: false);
  final residue =
      body
          .replaceAll(valuePattern, '')
          .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '')
          .trim();
  _require(
    residue.isEmpty && values.length == 1 && values.single == 'Default',
    'apple_entitlement_not_default',
  );
}

void _assertProject(String project) {
  _require(
    RegExp(
      r'^\s*[A-F0-9]+ /\* FlutterGeneratedPluginSwiftPackage in Frameworks \*/,$',
      multiLine: true,
    ).hasMatch(project),
    'swift_package_not_linked',
  );
  final capabilityPattern = RegExp(
    '${RegExp.escape(_appleCapability)}\\s*=\\s*\\{'
    r'\s*enabled\s*=\s*1;\s*\};',
  );
  _require(
    RegExp(RegExp.escape(_appleCapability)).allMatches(project).length == 1 &&
        capabilityPattern.allMatches(project).length == 1,
    'apple_system_capability',
  );

  final runnerConfigurations = _configurationBlocks(project)
      .where(
        (entry) => entry.body.contains(
          'PRODUCT_BUNDLE_IDENTIFIER = com.beomseok.moyeo;',
        ),
      )
      .toList(growable: false);
  _require(runnerConfigurations.length == 3, 'runner_configuration_count');
  final names = runnerConfigurations.map((entry) => entry.name).toSet();
  _require(
    names.length == 3 &&
        names.containsAll(const <String>{'Debug', 'Profile', 'Release'}),
    'runner_configuration_names',
  );
  for (final configuration in runnerConfigurations) {
    final entitlementPath =
        configuration.name == 'Release'
            ? 'Runner/RunnerRelease.entitlements'
            : 'Runner/Runner.entitlements';
    _require(
      RegExp(
            'CODE_SIGN_ENTITLEMENTS\\s*=\\s*'
            '${RegExp.escape(entitlementPath)};',
          ).allMatches(configuration.body).length ==
          1,
      'code_sign_entitlements_${configuration.name.toLowerCase()}',
    );
  }
}

List<_ConfigurationBlock> _configurationBlocks(String project) {
  final lines = const LineSplitter().convert(project);
  final blocks = <_ConfigurationBlock>[];
  final startPattern = RegExp(
    r'^\s*[A-F0-9]+ /\* (Debug|Profile|Release) \*/ = \{$',
  );
  for (var index = 0; index < lines.length; index++) {
    final start = startPattern.firstMatch(lines[index]);
    if (start == null) continue;
    final buffer = StringBuffer();
    var depth = 0;
    var finished = false;
    for (; index < lines.length; index++) {
      final line = lines[index];
      buffer.writeln(line);
      depth += '{'.allMatches(line).length;
      depth -= '}'.allMatches(line).length;
      if (depth == 0) {
        finished = true;
        break;
      }
    }
    _require(finished, 'malformed_project_configuration');
    blocks.add(
      _ConfigurationBlock(name: start.group(1)!, body: buffer.toString()),
    );
  }
  return blocks;
}

// Flutter generates the native dependency graph only on a Mac. Also check
// the checked-in opt-in on hosts where that graph cannot be generated.
void _assertPackageManager(String pubspec) {
  try {
    final settings = loadYaml(pubspec);
    _require(switch (settings) {
      {'flutter': {'config': {'enable-swift-package-manager': true}}} => true,
      _ => false,
    }, 'swift_package_manager_disabled');
  } on YamlException {
    throw const _AssertionFailure('invalid_pubspec');
  }
}

// Apple is a local path dependency in Flutter's generated Swift package,
// not a remote pin in Package.resolved. Pub owns its source and checksum.
void _assertApplePackage(String pubLock) {
  try {
    final lock = loadYaml(pubLock);
    _require(switch (lock) {
      {
        'packages': {
          'sign_in_with_apple': {
            'dependency': 'direct main',
            'source': 'hosted',
            'description': {
              'name': 'sign_in_with_apple',
              'url': 'https://pub.dev',
              'sha256': final String checksum,
            },
          },
        },
      } =>
        RegExp(r'^[0-9a-f]{64}$').hasMatch(checksum),
      _ => false,
    }, 'apple_package_lock');
  } on YamlException {
    throw const _AssertionFailure('apple_package_lock');
  }
}

void _assertLinkedProduct(String manifest) {
  final entries = const LineSplitter()
      .convert(manifest)
      .map((line) => line.trim().replaceFirst(RegExp(r',$'), ''));
  _require(
    entries.contains(
          '.package(name: "sign_in_with_apple", path: "../.packages/sign_in_with_apple")',
        ) &&
        entries.contains(
          '.product(name: "sign-in-with-apple", package: "sign_in_with_apple")',
        ),
    'apple_swift_dependency',
  );
}

String _readRegularFile(String path, String code) {
  _require(
    FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.file,
    code,
  );
  final file = File(path);
  _require(file.lengthSync() <= 2 * 1024 * 1024, 'input_too_large');
  return file.readAsStringSync();
}

void _require(bool condition, String code) {
  if (!condition) throw _AssertionFailure(code);
}

final class _ConfigurationBlock {
  const _ConfigurationBlock({required this.name, required this.body});

  final String name;
  final String body;
}

final class _Invocation {
  const _Invocation({
    required this.entitlements,
    required this.releaseEntitlements,
    required this.project,
    required this.pubLock,
    required this.manifest,
  });

  static _Invocation parse(List<String> arguments) {
    final values = <String, String>{};
    for (var index = 0; index < arguments.length; index += 2) {
      if (index + 1 >= arguments.length) throw const FormatException();
      final option = arguments[index];
      if (!const <String>{
            '--entitlements',
            '--release-entitlements',
            '--project',
            '--pub-lock',
            '--manifest',
          }.contains(option) ||
          values.containsKey(option) ||
          arguments[index + 1].isEmpty) {
        throw const FormatException();
      }
      values[option] = arguments[index + 1];
    }
    return _Invocation(
      entitlements: values['--entitlements'] ?? _defaultEntitlements,
      releaseEntitlements:
          values['--release-entitlements'] ?? _defaultReleaseEntitlements,
      project: values['--project'] ?? _defaultProject,
      pubLock: values['--pub-lock'] ?? _defaultPubLock,
      manifest:
          values['--manifest'] ?? (Platform.isMacOS ? _defaultManifest : null),
    );
  }

  final String entitlements;
  final String releaseEntitlements;
  final String project;
  final String pubLock;
  final String? manifest;
}

final class _AssertionFailure implements Exception {
  const _AssertionFailure(this.code);

  final String code;
}
