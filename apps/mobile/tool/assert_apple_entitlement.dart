import 'dart:convert';
import 'dart:io';

const _defaultEntitlements = 'ios/Runner/Runner.entitlements';
const _defaultReleaseEntitlements =
    'ios/Runner/RunnerRelease.entitlements';
const _defaultProject = 'ios/Runner.xcodeproj/project.pbxproj';
const _defaultPodLock = 'ios/Podfile.lock';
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
    final podLock = _readRegularFile(invocation.podLock, 'missing_pod_lock');

    _assertEntitlements(entitlements);
    _assertEntitlements(releaseEntitlements);
    _assertProject(project);
    _assertPodLock(podLock);

    stdout.writeln(
      jsonEncode(<String, Object?>{
        'ok': true,
        'apple_sign_in_entitlement': <String>['Default'],
        'system_capability': 'enabled',
        'configurations': const <String>['Debug', 'Profile', 'Release'],
        'pod': 'sign_in_with_apple',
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

void _assertPodLock(String podLock) {
  _require(
    RegExp(
          r'^  - sign_in_with_apple \(0\.0\.1\):$',
          multiLine: true,
        ).allMatches(podLock).length ==
        1,
    'apple_pod_missing',
  );
  _require(
    RegExp(
          r'^  - sign_in_with_apple \(from `\.symlinks/plugins/sign_in_with_apple/darwin`\)$',
          multiLine: true,
        ).allMatches(podLock).length ==
        1,
    'apple_pod_dependency',
  );
  _require(
    RegExp(
          r'^  sign_in_with_apple: [a-f0-9]{40}$',
          multiLine: true,
        ).allMatches(podLock).length ==
        1,
    'apple_pod_checksum',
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
    required this.podLock,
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
            '--pod-lock',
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
      podLock: values['--pod-lock'] ?? _defaultPodLock,
    );
  }

  final String entitlements;
  final String releaseEntitlements;
  final String project;
  final String podLock;
}

final class _AssertionFailure implements Exception {
  const _AssertionFailure(this.code);

  final String code;
}
