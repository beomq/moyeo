import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('existing release-signing schema contract stays unchanged', () {
    final schema =
        jsonDecode(
              File('config/release-signing.schema.json').readAsStringSync(),
            )
            as Map<String, dynamic>;

    expect(schema['schemaVersion'], 1);
    expect(schema['android']['requiredEnvironment'], <String>[
      'MOYEO_ANDROID_KEYSTORE_B64',
      'MOYEO_ANDROID_KEYSTORE_PASSWORD',
      'MOYEO_ANDROID_KEY_ALIAS',
      'MOYEO_ANDROID_KEY_PASSWORD',
      'MOYEO_ANDROID_CERT_SHA256',
      'MOYEO_ANDROID_APPLICATION_ID',
    ]);
    expect(schema['ios']['requiredEnvironment'], <String>[
      'MOYEO_IOS_BUNDLE_ID',
      'MOYEO_IOS_TEAM_ID',
      'MOYEO_IOS_APS_ENVIRONMENT',
    ]);
  });

  test(
    'existing signing materializer and .omo ignore contract stay intact',
    () {
      final materializer =
          File('scripts/ci/materialize_signing.dart').readAsStringSync();
      expect(materializer, contains("'MOYEO_ANDROID_KEYSTORE_B64'"));
      expect(materializer, contains("'--schema'"));
      expect(materializer, contains("'--output'"));

      final gitIgnore = File('.gitignore').readAsLinesSync();
      expect(gitIgnore, contains('.omo/'));
      final checkIgnore = Process.runSync('git', <String>[
        'check-ignore',
        '-q',
        '.omo/release-inputs.local.json',
      ]);
      expect(checkIgnore.exitCode, 0);
    },
  );
}
