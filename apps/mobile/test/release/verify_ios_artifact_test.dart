@TestOn('mac-os')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../scripts/ci/verify_ios_artifact.dart';

const _scriptPath = 'scripts/ci/verify_ios_artifact.dart';
const _schemaPath = 'config/release-signing.schema.json';

void main() {
  test(
    'characterization preserves the current APNs and personal-team contract',
    () {
      final entitlements =
          File('ios/Runner/Runner.entitlements').readAsStringSync();
      final project =
          File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
      final verifier = File(_scriptPath).readAsStringSync();

      expect(entitlements, contains('<key>aps-environment</key>'));
      expect(project, contains('DEVELOPMENT_TEAM = Q4E6NKD9VN;'));
      expect(
        RegExp(r'DEVELOPMENT_TEAM = Q4E6NKD9VN;').allMatches(project).length,
        3,
      );
      expect(project, isNot(contains('DEVELOPMENT_TEAM = H7BDPST7YA;')));
      expect(verifier, contains("const _defaultTeamId = 'Q4E6NKD9VN';"));
      expect(
        verifier,
        contains("const _defaultApsEnvironment = 'production';"),
      );
      expect(verifier, contains('runInShell: false'));
    },
  );

  test(
    'characterization rejects non-file IPA input before archive extraction',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'moyeo-ios-artifact-characterization-',
      );
      addTearDown(() => temporary.delete(recursive: true));

      final result = await Process.run('fvm', <String>[
        'dart',
        _scriptPath,
        '--ipa',
        temporary.path,
        '--schema',
        _schemaPath,
      ]);

      expect(result.exitCode, 1, reason: _output(result));
      expect(_output(result), contains('missing_ipa'));
    },
  );

  test(
    '[RED:apple_entitlement_verification_missing] verifies Default in the signed app and embedded profile',
    () async {
      final temporary = await _temporary('moyeo-ios-artifact-valid-');
      addTearDown(() => temporary.delete(recursive: true));
      final ipa = _ipa(temporary, <_ZipEntry>[
        const _ZipEntry('Payload/Runner.app/Info.plist'),
      ]);
      final runner = _FakeArtifactProcessRunner();

      final verification = await verifyIosArtifact(
        ipa.path,
        schemaPath: _schemaPath,
        processRunner: runner,
      );

      expect(verification.bundleId, 'com.beomseok.moyeo');
      expect(verification.teamId, 'Q4E6NKD9VN');
      expect(verification.apsEnvironment, 'production');
      expect(runner.executableNames, <String>[
        '/bin/chmod',
        '/usr/bin/ditto',
        '/usr/bin/plutil',
        '/usr/bin/codesign',
        '/usr/bin/codesign',
        '/usr/bin/plutil',
        '/usr/bin/security',
        '/usr/bin/plutil',
      ]);
      expect(runner.extractionMode, 0x1c0);
      expect(Directory(runner.extractionPath!).existsSync(), isFalse);
    },
  );

  test(
    'rejects malformed, traversal, absolute, symlink, and duplicate archives before extraction',
    () async {
      final temporary = await _temporary('moyeo-ios-artifact-unsafe-');
      addTearDown(() => temporary.delete(recursive: true));

      final cases = <_ArchiveCase>[
        _ArchiveCase(<_ZipEntry>[], 'invalid_ipa'),
        _ArchiveCase(<_ZipEntry>[
          const _ZipEntry('../escape'),
        ], 'unsafe_ipa_archive'),
        _ArchiveCase(<_ZipEntry>[
          const _ZipEntry('/escape'),
        ], 'unsafe_ipa_archive'),
        _ArchiveCase(<_ZipEntry>[
          const _ZipEntry('Payload/link', isSymlink: true),
        ], 'unsafe_ipa_archive'),
        _ArchiveCase(<_ZipEntry>[
          const _ZipEntry('Payload/Runner.app/embedded.mobileprovision'),
          const _ZipEntry('Payload/Runner.app/embedded.mobileprovision'),
        ], 'unsafe_ipa_archive'),
        _ArchiveCase(<_ZipEntry>[
          const _ZipEntry('Payload/Safe', localPath: '../escape'),
        ], 'unsafe_ipa_archive'),
        _ArchiveCase(<_ZipEntry>[
          const _ZipEntry('Payload/Runner.app/Info.plist'),
          const _ZipEntry('payload/runner.app/info.plist'),
        ], 'unsafe_ipa_archive'),
      ];

      for (var index = 0; index < cases.length; index++) {
        final archiveCase = cases[index];
        final ipa = _ipa(temporary, archiveCase.entries, name: '$index.ipa');
        final runner = _FakeArtifactProcessRunner();

        await expectLater(
          verifyIosArtifact(
            ipa.path,
            schemaPath: _schemaPath,
            processRunner: runner,
          ),
          _throwsCode(archiveCase.code),
        );
        expect(runner.executableNames, isEmpty);
      }
    },
  );

  test(
    'rejects multiple apps, invalid profile layout, and extracted links',
    () async {
      final temporary = await _temporary('moyeo-ios-artifact-layout-');
      addTearDown(() => temporary.delete(recursive: true));
      final ipa = _ipa(temporary, <_ZipEntry>[
        const _ZipEntry('Payload/Runner.app/Info.plist'),
      ]);

      final cases = <_LayoutCase>[
        const _LayoutCase(_ExtractedLayout.multipleApps, 'runner_app_count'),
        const _LayoutCase(
          _ExtractedLayout.profileDirectory,
          'runner_profile_count',
        ),
        const _LayoutCase(
          _ExtractedLayout.extraProfile,
          'runner_profile_count',
        ),
        const _LayoutCase(_ExtractedLayout.profileLink, 'unsafe_ipa_archive'),
      ];
      for (final layoutCase in cases) {
        final runner = _FakeArtifactProcessRunner(layout: layoutCase.layout);
        await expectLater(
          verifyIosArtifact(
            ipa.path,
            schemaPath: _schemaPath,
            processRunner: runner,
          ),
          _throwsCode(layoutCase.code),
        );
        expect(Directory(runner.extractionPath!).existsSync(), isFalse);
      }
    },
  );

  test(
    'requires an exact Default Apple entitlement in both signed surfaces',
    () async {
      final temporary = await _temporary('moyeo-ios-artifact-entitlement-');
      addTearDown(() => temporary.delete(recursive: true));
      final ipa = _ipa(temporary, <_ZipEntry>[
        const _ZipEntry('Payload/Runner.app/Info.plist'),
      ]);

      for (final invalidValues in const <List<String>>[
        <String>[],
        <String>['default'],
        <String>['Default', 'Transfer'],
      ]) {
        final invalidApp = _FakeArtifactProcessRunner(
          appEntitlements: _appEntitlements(invalidValues),
        );
        await expectLater(
          verifyIosArtifact(
            ipa.path,
            schemaPath: _schemaPath,
            processRunner: invalidApp,
          ),
          _throwsCode('runner_apple_sign_in_entitlement'),
        );

        final invalidProfile = _FakeArtifactProcessRunner(
          profile: _profile(invalidValues),
        );
        await expectLater(
          verifyIosArtifact(
            ipa.path,
            schemaPath: _schemaPath,
            processRunner: invalidProfile,
          ),
          _throwsCode('runner_profile_apple_sign_in_entitlement'),
        );
      }
    },
  );
}

Matcher _throwsCode(String code) {
  return throwsA(
    isA<ArtifactVerificationException>().having(
      (error) => error.code,
      'code',
      code,
    ),
  );
}

Future<Directory> _temporary(String prefix) {
  return Directory.systemTemp.createTemp(prefix);
}

File _ipa(
  Directory directory,
  List<_ZipEntry> entries, {
  String name = 'app.ipa',
}) {
  final file = File('${directory.path}/$name');
  file.writeAsBytesSync(_zip(entries));
  return file;
}

Uint8List _zip(List<_ZipEntry> entries) {
  final bytes = BytesBuilder(copy: false);
  final localOffsets = <int>[];
  for (final entry in entries) {
    final name = Uint8List.fromList((entry.localPath ?? entry.path).codeUnits);
    localOffsets.add(bytes.length);
    _u32(bytes, 0x04034b50);
    _u16(bytes, 20);
    _u16(bytes, 0);
    _u16(bytes, 0);
    _u16(bytes, 0);
    _u16(bytes, 0);
    _u32(bytes, 0);
    _u32(bytes, 0);
    _u32(bytes, 0);
    _u16(bytes, name.length);
    _u16(bytes, 0);
    bytes.add(name);
  }

  final centralOffset = bytes.length;
  for (var index = 0; index < entries.length; index++) {
    final entry = entries[index];
    final name = Uint8List.fromList(entry.path.codeUnits);
    _u32(bytes, 0x02014b50);
    _u16(bytes, 0x0314);
    _u16(bytes, 20);
    _u16(bytes, 0);
    _u16(bytes, 0);
    _u16(bytes, 0);
    _u16(bytes, 0);
    _u32(bytes, 0);
    _u32(bytes, 0);
    _u32(bytes, 0);
    _u16(bytes, name.length);
    _u16(bytes, 0);
    _u16(bytes, 0);
    _u16(bytes, 0);
    _u16(bytes, 0);
    _u32(bytes, (entry.isSymlink ? 0xa1ff : 0x81a4) << 16);
    _u32(bytes, localOffsets[index]);
    bytes.add(name);
  }

  final centralSize = bytes.length - centralOffset;
  _u32(bytes, 0x06054b50);
  _u16(bytes, 0);
  _u16(bytes, 0);
  _u16(bytes, entries.length);
  _u16(bytes, entries.length);
  _u32(bytes, centralSize);
  _u32(bytes, centralOffset);
  _u16(bytes, 0);
  return bytes.takeBytes();
}

void _u16(BytesBuilder bytes, int value) {
  final data = ByteData(2)..setUint16(0, value, Endian.little);
  bytes.add(data.buffer.asUint8List());
}

void _u32(BytesBuilder bytes, int value) {
  final data = ByteData(4)..setUint32(0, value, Endian.little);
  bytes.add(data.buffer.asUint8List());
}

String _output(ProcessResult result) {
  return 'stdout: ${result.stdout}\nstderr: ${result.stderr}';
}

String _appEntitlements(List<String> appleValues) {
  return '''<plist><dict>
<key>aps-environment</key><string>production</string>
<key>com.apple.developer.team-identifier</key><string>Q4E6NKD9VN</string>
<key>com.apple.developer.applesignin</key><array>${appleValues.map((value) => '<string>$value</string>').join()}</array>
</dict></plist>''';
}

String _profile(List<String> appleValues) {
  return '''<plist><dict>
<key>application-identifier</key><string>Q4E6NKD9VN.com.beomseok.moyeo</string>
<key>TeamIdentifier</key><array><string>Q4E6NKD9VN</string></array>
<key>get-task-allow</key><false/>
<key>com.apple.developer.applesignin</key><array>${appleValues.map((value) => '<string>$value</string>').join()}</array>
</dict></plist>''';
}

enum _ExtractedLayout {
  single,
  multipleApps,
  profileDirectory,
  extraProfile,
  profileLink,
}

final class _FakeArtifactProcessRunner implements ArtifactProcessRunner {
  _FakeArtifactProcessRunner({
    this.layout = _ExtractedLayout.single,
    String? appEntitlements,
    String? profile,
  }) : appEntitlements =
           appEntitlements ?? _appEntitlements(const <String>['Default']),
       profile = profile ?? _profile(const <String>['Default']);

  final _ExtractedLayout layout;
  final String appEntitlements;
  final String profile;
  final executableNames = <String>[];
  String? extractionPath;
  int? extractionMode;

  @override
  Future<ArtifactProcessResult> run(
    String executable,
    List<String> arguments,
  ) async {
    executableNames.add(executable);
    switch (executable) {
      case '/bin/chmod':
        return _success;
      case '/usr/bin/ditto':
        final root = Directory(arguments.last);
        extractionPath = root.path;
        extractionMode = root.statSync().mode & 0x1ff;
        _materialize(root);
        return _success;
      case '/usr/bin/codesign':
        if (arguments.first == '--verify') return _success;
        return ArtifactProcessResult(
          exitCode: 0,
          stdout: appEntitlements,
          stderr: '',
        );
      case '/usr/bin/security':
        return ArtifactProcessResult(exitCode: 0, stdout: profile, stderr: '');
      case '/usr/bin/plutil':
        return const ArtifactProcessResult(
          exitCode: 0,
          stdout: 'com.beomseok.moyeo\n',
          stderr: '',
        );
    }
    throw StateError('Unexpected executable: $executable');
  }

  void _materialize(Directory root) {
    final payload = Directory('${root.path}/Payload')..createSync();
    final app = Directory('${payload.path}/Runner.app')..createSync();
    File('${app.path}/Info.plist').writeAsStringSync('<plist/>');
    final profilePath = '${app.path}/embedded.mobileprovision';
    switch (layout) {
      case _ExtractedLayout.single:
        File(profilePath).writeAsStringSync('profile');
      case _ExtractedLayout.multipleApps:
        File(profilePath).writeAsStringSync('profile');
        Directory('${payload.path}/Other.app').createSync();
      case _ExtractedLayout.profileDirectory:
        Directory(profilePath).createSync();
      case _ExtractedLayout.extraProfile:
        File(profilePath).writeAsStringSync('profile');
        File(
          '${root.path}/embedded.mobileprovision',
        ).writeAsStringSync('extra-profile');
      case _ExtractedLayout.profileLink:
        Link(profilePath).createSync('${app.path}/Info.plist');
    }
  }
}

const _success = ArtifactProcessResult(exitCode: 0, stdout: '', stderr: '');

final class _ZipEntry {
  const _ZipEntry(this.path, {this.isSymlink = false, this.localPath});

  final String path;
  final bool isSymlink;
  final String? localPath;
}

final class _ArchiveCase {
  const _ArchiveCase(this.entries, this.code);

  final List<_ZipEntry> entries;
  final String code;
}

final class _LayoutCase {
  const _LayoutCase(this.layout, this.code);

  final _ExtractedLayout layout;
  final String code;
}
