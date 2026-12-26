# 앱 배포

`v버전` 태그를 푸시하면 `.github/workflows/release-app.yml`이 서버와 앱 테스트를 모두 돌린 뒤 TestFlight와 Play 내부 테스트에 올린다. 스토어 공개는 App Store Connect와 Play Console에서 직접 한다.

## 순서

1. 앱이 새 서버 기능을 쓰면 서버를 먼저 배포한다. 정산 묶음은 `docs/settlement-operations.md`를 따른다.
2. `apps/mobile/pubspec.yaml`의 `version`을 올려 `main`에 합친다. `+` 뒤의 빌드 번호는 이미 올린 번호보다 커야 한다.
3. `main`의 해당 커밋에 같은 버전의 태그를 붙여 푸시한다.

   ```bash
   git tag v1.0.6+16
   git push origin v1.0.6+16
   ```

태그와 `pubspec.yaml`의 버전이 다르면 멈춘다. 한쪽 스토어만 실패하면 GitHub의 Actions에서 `Release app`을 수동으로 실행하고 해당 플랫폼을 고른다.

## 저장소 비밀키

| 이름 | 내용 |
| --- | --- |
| `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8` | App Store Connect API 키 |
| `PLAY_SERVICE_ACCOUNT_JSON` | Play Console 서비스 계정 키 |
| `MOYEO_ANDROID_KEYSTORE_B64`, `MOYEO_ANDROID_KEYSTORE_PASSWORD`, `MOYEO_ANDROID_KEY_ALIAS`, `MOYEO_ANDROID_KEY_PASSWORD`, `MOYEO_ANDROID_CERT_SHA256`, `MOYEO_ANDROID_APPLICATION_ID` | Android 업로드 서명 |
| `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_ANON_KEY`, `KAKAO_NATIVE_APP_KEY` | 앱에 들어가는 공개용 설정 |

App Store Connect 키, Play 서비스 계정, Android 업로드 키는 `beomq/moldo` 저장소도 함께 쓴다. 교체하면 두 저장소를 모두 바꿔야 한다.

iOS 인증서와 프로필은 보관하지 않는다. `scripts/ci/build_ipa.sh`가 App Store Connect 키로 Apple의 클라우드 서명을 받는다.

## 로컬에서 IPA 만들기

위 표의 공개용 설정 세 개와 `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_PATH`(`.p8` 파일 경로)를 환경 변수로 넣고 `apps/mobile`에서 실행한다.

iOS 의존성은 Xcode의 Swift Package Manager가 설치한다. 처음 받거나 Flutter 버전이 바뀌면 `.fvmrc`에 맞게 `fvm install`을 실행한 뒤 다음 순서로 준비한다. 이전 SDK의 빌드 산출물이 남아 있으면 `fvm flutter clean`을 먼저 실행한다.

```bash
fvm flutter pub get --enforce-lockfile
scripts/ci/write_client_config.sh
scripts/ci/build_ipa.sh build/ios/ipa/moyeo.ipa
```

Xcode에서 직접 빌드할 때도 먼저 위의 패키지와 설정을 준비하고 `ios/Runner.xcworkspace`를 연다. 플러그인 버전을 바꿀 때는 `pubspec.lock`과 두 Xcode 공유 경로의 `Package.resolved` 변경을 함께 검토한다.
