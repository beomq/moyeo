import 'dart:io';

Future<void> main(List<String> arguments) async {
  try {
    final request = _Request.parse(arguments);
    request.verify();
  } on _VerificationError catch (error) {
    stderr.writeln(error.message);
    exit(65);
  }
}

class _Request {
  const _Request({
    required this.pubspec,
    required this.lock,
    required this.mainPins,
    required this.devPins,
  });

  final File pubspec;
  final File lock;
  final Map<String, String> mainPins;
  final Map<String, String> devPins;

  static _Request parse(List<String> arguments) {
    String? pubspec;
    String? lock;
    final mainPins = <String, String>{};
    final devPins = <String, String>{};
    for (var index = 0; index < arguments.length; index++) {
      final option = arguments[index];
      if (option case '--pubspec' || '--lock' || '--expect' || '--expect-dev') {
        if (++index >= arguments.length) {
          throw _VerificationError('Missing value for $option.');
        }
        final value = arguments[index];
        switch (option) {
          case '--pubspec':
            if (pubspec != null) {
              throw _VerificationError('Duplicate --pubspec.');
            }
            pubspec = value;
          case '--lock':
            if (lock != null) throw _VerificationError('Duplicate --lock.');
            lock = value;
          case '--expect':
            _addPin(mainPins, value, '--expect');
          case '--expect-dev':
            _addPin(devPins, value, '--expect-dev');
        }
      } else {
        throw _VerificationError('Unknown argument: $option');
      }
    }
    if (pubspec == null ||
        lock == null ||
        mainPins.isEmpty ||
        devPins.isEmpty) {
      throw const _VerificationError(
        'Expected --pubspec, --lock, at least one --expect, and --expect-dev.',
      );
    }
    return _Request(
      pubspec: File(pubspec),
      lock: File(lock),
      mainPins: mainPins,
      devPins: devPins,
    );
  }

  static void _addPin(Map<String, String> pins, String value, String option) {
    final separator = value.indexOf('=');
    if (separator <= 0 || separator == value.length - 1) {
      throw _VerificationError('$option expects package=exact-version.');
    }
    final package = value.substring(0, separator);
    final version = value.substring(separator + 1);
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(package) ||
        !RegExp(r'^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$').hasMatch(version) ||
        pins.containsKey(package)) {
      throw _VerificationError('Invalid or duplicate $option value: $value');
    }
    pins[package] = version;
  }

  void verify() {
    if (!pubspec.existsSync() || !lock.existsSync()) {
      throw const _VerificationError(
        'pubspec and lock must both be regular files.',
      );
    }
    final sections = _parsePubspec(pubspec.readAsLinesSync());
    final lockPackages = _parseLock(lock.readAsLinesSync());
    _verifyPins(mainPins, sections.dependencies, lockPackages, 'direct main');
    _verifyPins(devPins, sections.devDependencies, lockPackages, 'direct dev');
  }

  static _PubspecSections _parsePubspec(List<String> lines) {
    final dependencies = <String, String>{};
    final devDependencies = <String, String>{};
    Map<String, String>? current;
    for (final line in lines) {
      if (line == 'dependencies:') {
        current = dependencies;
        continue;
      }
      if (line == 'dev_dependencies:') {
        current = devDependencies;
        continue;
      }
      if (!line.startsWith(' ') && line.trim().isNotEmpty) {
        current = null;
      }
      if (current == null) continue;
      final match = RegExp(
        r'^  ([a-z][a-z0-9_]*): ([^#\s]+)(?:\s+#.*)?$',
      ).firstMatch(line);
      if (match == null) continue;
      final package = match.group(1)!;
      final value = match.group(2)!;
      if (current.containsKey(package)) {
        throw _VerificationError('Duplicate pubspec dependency: $package');
      }
      current[package] = value;
    }
    return _PubspecSections(dependencies, devDependencies);
  }

  static Map<String, _LockPackage> _parseLock(List<String> lines) {
    final packages = <String, _LockPackage>{};
    String? package;
    String? dependency;
    String? version;
    void finish() {
      if (package == null) return;
      if (dependency == null || version == null) {
        throw _VerificationError('Incomplete lock entry: $package');
      }
      if (packages.containsKey(package)) {
        throw _VerificationError('Duplicate lock entry: $package');
      }
      packages[package] = _LockPackage(dependency, version);
    }

    for (final line in lines) {
      final packageMatch = RegExp(r'^  ([a-z][a-z0-9_]*):$').firstMatch(line);
      if (packageMatch != null) {
        finish();
        package = packageMatch.group(1)!;
        dependency = null;
        version = null;
        continue;
      }
      if (package == null) continue;
      final dependencyMatch = RegExp(
        r'^    dependency: "?([^"\s]+(?: [^"\s]+)?)"?$',
      ).firstMatch(line);
      if (dependencyMatch != null) {
        dependency = dependencyMatch.group(1)!;
        continue;
      }
      final versionMatch = RegExp(r'^    version: "([^"]+)"$').firstMatch(line);
      if (versionMatch != null) version = versionMatch.group(1)!;
    }
    finish();
    return packages;
  }

  static void _verifyPins(
    Map<String, String> expected,
    Map<String, String> pubspec,
    Map<String, _LockPackage> lock,
    String expectedDependency,
  ) {
    for (final entry in expected.entries) {
      if (pubspec[entry.key] != entry.value) {
        throw _VerificationError(
          'pubspec must declare ${entry.key}: ${entry.value} in ${expectedDependency == 'direct main' ? 'dependencies' : 'dev_dependencies'}.',
        );
      }
      final resolved = lock[entry.key];
      if (resolved == null ||
          resolved.dependency != expectedDependency ||
          resolved.version != entry.value) {
        throw _VerificationError(
          'pubspec.lock must resolve ${entry.key} ${entry.value} as $expectedDependency.',
        );
      }
    }
  }
}

class _PubspecSections {
  const _PubspecSections(this.dependencies, this.devDependencies);

  final Map<String, String> dependencies;
  final Map<String, String> devDependencies;
}

class _LockPackage {
  const _LockPackage(this.dependency, this.version);

  final String dependency;
  final String version;
}

class _VerificationError implements Exception {
  const _VerificationError(this.message);

  final String message;
}
