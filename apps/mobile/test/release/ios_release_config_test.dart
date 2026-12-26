import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  if (Platform.isMacOS) {
    test('iOS connects a single Flutter scene to Main at launch', () async {
      final result = await Process.run('/usr/bin/plutil', [
        '-extract',
        'UIApplicationSceneManifest',
        'json',
        '-o',
        '-',
        'ios/Runner/Info.plist',
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(jsonDecode(result.stdout as String), {
        'UIApplicationSupportsMultipleScenes': false,
        'UISceneConfigurations': {
          'UIWindowSceneSessionRoleApplication': [
            {
              'UISceneClassName': 'UIWindowScene',
              'UISceneConfigurationName': 'flutter',
              'UISceneDelegateClassName':
                  r'$(PRODUCT_MODULE_NAME).SceneDelegate',
              'UISceneStoryboardFile': 'Main',
            },
          ],
        },
      });
    });

    test('Flutter links Sign in with Apple into the iOS app', () async {
      final result = await Process.run('fvm', [
        'dart',
        'tool/assert_apple_entitlement.dart',
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(result.stdout, contains('"linked_product":"sign_in_with_apple"'));
    });
  }

  test('iOS allows querying the KakaoTalk authentication scheme', () {
    // Given the schemes iOS permits UIApplication.canOpenURL to query.
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
    final queryArray = RegExp(
      r'<key>LSApplicationQueriesSchemes</key>\s*<array>([\s\S]*?)</array>',
    ).firstMatch(infoPlist);
    final schemes =
        RegExp(r'<string>([^<]+)</string>')
            .allMatches(queryArray?.group(1) ?? '')
            .map((match) => match.group(1))
            .toSet();

    // Then the SDK can detect an installed KakaoTalk app.
    expect(schemes, contains('kakaokompassauth'));
  });

  test('iOS declares a Korean camera usage description', () {
    // Given
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

    // When
    final hasCameraUsageDescription = infoPlist.contains(
      '<key>NSCameraUsageDescription</key>',
    );

    // Then
    expect(hasCameraUsageDescription, isTrue);
    expect(infoPlist, contains('여행 사진을 촬영하고 프로필 사진을 등록하려면 카메라 접근이 필요합니다.'));
  });

  test('iOS declares a Korean photo library usage description', () {
    // Given
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();

    // When
    final hasPhotoLibraryUsageDescription = infoPlist.contains(
      '<key>NSPhotoLibraryUsageDescription</key>',
    );

    // Then
    expect(hasPhotoLibraryUsageDescription, isTrue);
    expect(infoPlist, contains('여행 사진과 프로필 이미지를 선택하려면 사진 보관함 접근이 필요합니다.'));
  });

  test('iOS launch screen bundles and renders the official wordmark', () {
    // Given
    final storyboard =
        File(
          'ios/Runner/Base.lproj/LaunchScreen.storyboard',
        ).readAsStringSync();
    final project =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();

    // When
    final usesOfficialWordmark = storyboard.contains(
      'image="moyeo_wordmark.png"',
    );

    // Then
    expect(usesOfficialWordmark, isTrue);
    expect(storyboard, isNot(contains('image="LaunchImage"')));
    expect(project, contains('moyeo_wordmark.png in Resources'));
    expect(project, contains('../assets/brand/moyeo_wordmark.png'));
    expect(
      Directory('ios/Runner/Assets.xcassets/LaunchImage.imageset').existsSync(),
      isFalse,
    );
  });

  test('iOS Release uses production APNs entitlements only', () {
    // Given
    final debugEntitlements =
        File('ios/Runner/Runner.entitlements').readAsStringSync();
    final releaseEntitlements =
        File('ios/Runner/RunnerRelease.entitlements').readAsStringSync();
    final project =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();

    // When
    final releaseConfigurationUsesProductionEntitlements = project.contains(
      'CODE_SIGN_ENTITLEMENTS = Runner/RunnerRelease.entitlements;',
    );

    // Then
    expect(debugEntitlements, contains('<string>development</string>'));
    expect(releaseEntitlements, contains('<string>production</string>'));
    expect(releaseEntitlements, contains('com.apple.developer.applesignin'));
    expect(
      debugEntitlements,
      contains('<string>applinks:moyeo-invite.pages.dev</string>'),
    );
    expect(
      releaseEntitlements,
      contains('<string>applinks:moyeo-invite.pages.dev</string>'),
    );
    expect(debugEntitlements, isNot(contains('applinks:beomq.github.io')));
    expect(releaseEntitlements, isNot(contains('applinks:beomq.github.io')));
    expect(releaseConfigurationUsesProductionEntitlements, isTrue);
  });

  test('iOS bundles an app privacy manifest with required API reasons', () {
    // Given
    final privacyManifest =
        File('ios/Runner/PrivacyInfo.xcprivacy').readAsStringSync();
    final project =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();

    // When
    final requiredApiCategories = <String>[
      'NSPrivacyAccessedAPICategoryUserDefaults',
      'NSPrivacyAccessedAPICategoryFileTimestamp',
      'NSPrivacyAccessedAPICategorySystemBootTime',
      'NSPrivacyAccessedAPICategoryDiskSpace',
    ];

    // Then
    expect(privacyManifest, contains('<key>NSPrivacyTracking</key>'));
    expect(privacyManifest, contains('<false/>'));
    for (final category in requiredApiCategories) {
      expect(privacyManifest, contains(category), reason: category);
    }
    expect(project, contains('PrivacyInfo.xcprivacy in Resources'));
  });

  test('iOS injects the Kakao callback scheme from ignored build config', () {
    // Given
    final infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
    final debugConfig = File('ios/Flutter/Debug.xcconfig').readAsStringSync();
    final releaseConfig =
        File('ios/Flutter/Release.xcconfig').readAsStringSync();
    final gitignore = File('.gitignore').readAsStringSync();

    // Then
    expect(infoPlist, contains('<string>\$(KAKAO_URL_SCHEME)</string>'));
    expect(debugConfig, contains('#include? "KakaoConfig.xcconfig"'));
    expect(releaseConfig, contains('#include? "KakaoConfig.xcconfig"'));
    expect(gitignore, contains('/ios/Flutter/KakaoConfig.xcconfig'));
  });
}
