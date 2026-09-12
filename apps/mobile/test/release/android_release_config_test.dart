import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String manifest;
  late String buildScript;

  setUpAll(() {
    manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    buildScript = File('android/app/build.gradle.kts').readAsStringSync();
  });

  test('Android explicitly declares required production permissions', () {
    expect(manifest, contains('android.permission.INTERNET'));
    expect(manifest, contains('android.permission.POST_NOTIFICATIONS'));
  });

  test(
    'Android disables cleartext traffic and configures backup exclusions',
    () {
      expect(manifest, contains('android:usesCleartextTraffic="false"'));
      expect(manifest, contains('android:allowBackup="false"'));
      expect(
        manifest,
        contains('android:fullBackupContent="@xml/backup_rules"'),
      );
      expect(
        manifest,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );

      final backupRules =
          File(
            'android/app/src/main/res/xml/backup_rules.xml',
          ).readAsStringSync();
      final extractionRules =
          File(
            'android/app/src/main/res/xml/data_extraction_rules.xml',
          ).readAsStringSync();
      for (final domain in <String>['sharedpref', 'database', 'file', 'root']) {
        expect(backupRules, contains('domain="$domain" path="."'));
        expect(extractionRules, contains('domain="$domain" path="."'));
      }
    },
  );

  test('Android preserves custom schemes and allowlists the HTTPS invite', () {
    expect(manifest, contains('<intent-filter android:autoVerify="true">'));
    expect(manifest, isNot(contains('android:scheme="http"')));
    expect(
      manifest,
      contains(
        'android:scheme="https" android:host="moyeo-invite.pages.dev" '
        'android:pathPrefix="/invite/"',
      ),
    );
    expect(manifest, isNot(contains('android:host="beomq.github.io"')));
    expect(
      manifest,
      contains(
        'android:scheme="com.beomseok.moyeo" android:host="login-callback"',
      ),
    );
    expect(
      manifest,
      contains(
        'android:scheme="com.beomseok.moyeo" android:host="trips" '
        'android:pathPrefix="/invite/"',
      ),
    );
  });

  test('Android exports only the required entry and Kakao callback activities', () {
    final exportedActivities = RegExp(
      r'<activity\b(?=[^>]*android:exported="true")[^>]*android:name="([^"]+)"[^>]*>',
    ).allMatches(manifest).map((match) => match.group(1)).toSet();

    expect(
      exportedActivities,
      <String>{
        '.MainActivity',
        'com.kakao.sdk.flutter.AuthCodeCustomTabsActivity',
      },
    );

    final kakaoActivity = RegExp(
      r'<activity\s+android:name="com\.kakao\.sdk\.flutter\.AuthCodeCustomTabsActivity"[\s\S]*?</activity>',
    ).firstMatch(manifest)?.group(0);
    expect(kakaoActivity, isNotNull);
    expect(
      RegExp(r'<intent-filter\b').allMatches(kakaoActivity!).length,
      1,
    );
    expect(
      RegExp(r'<action android:name="([^"]+)"')
          .allMatches(kakaoActivity)
          .map((match) => match.group(1))
          .toSet(),
      <String>{'android.intent.action.VIEW'},
    );
    expect(
      RegExp(r'<category android:name="([^"]+)"')
          .allMatches(kakaoActivity)
          .map((match) => match.group(1))
          .toSet(),
      <String>{
        'android.intent.category.DEFAULT',
        'android.intent.category.BROWSABLE',
      },
    );
    expect(
      RegExp(r'<data\s+([^>]+)/>')
          .allMatches(kakaoActivity)
          .map((match) => match.group(1))
          .toList(),
      <String>['android:scheme="\${kakaoUrlScheme}" android:host="oauth" '],
    );
  });

  test('Android release signing is variant-aware and fail-closed', () {
    expect(buildScript, contains('applicationId = productionApplicationId'));
    expect(buildScript, contains('androidComponents'));
    expect(buildScript, contains('withBuildType("release")'));
    expect(buildScript, contains('validateSigning'));
    expect(
      buildScript,
      isNot(contains('taskName.contains("release", ignoreCase = true)')),
    );
    for (final name in <String>[
      'MOYEO_ANDROID_KEYSTORE_B64',
      'MOYEO_ANDROID_KEYSTORE_PASSWORD',
      'MOYEO_ANDROID_KEY_ALIAS',
      'MOYEO_ANDROID_KEY_PASSWORD',
      'MOYEO_ANDROID_CERT_SHA256',
      'MOYEO_ANDROID_APPLICATION_ID',
      'MOYEO_ANDROID_KEYSTORE_PATH',
    ]) {
      expect(buildScript, contains('"$name"'), reason: name);
    }
  });
}
