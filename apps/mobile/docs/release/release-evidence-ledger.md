# Mobile release evidence ledger

Generated: 2026-09-01 KST  
Branch: `fix/mobile-release-readiness`  
Base commit: `bdce6a1`

## Release candidate

- Version: `1.0.0+2`
- Artifact source commit: `720fff4`
- iOS bundle: `com.beomseok.moyeo`
- Android application ID: `com.beomseok.moyeo`
- Apple team: `Q4E6NKD9VN`
- Native scheme: `com.beomseok.moyeo`

## Local verification

| Gate | Result | Evidence |
| --- | --- | --- |
| Flutter analyze | PASS | `fvm flutter analyze` — no issues |
| Flutter tests | PASS | `fvm flutter test` — 401 tests |
| Web typecheck/tests/build | PASS | `bun run typecheck`, 79 Bun tests, `next build` |
| Database security | PASS | 9 pgTAP files, 185 tests |
| Edge Functions | PASS | Deno check/lint plus focused HTTP attack tests |
| iOS archive/export | PASS | App Store IPA, version `1.0.0` build `2` |
| iOS artifact verifier | PASS | production APNs, personal team, Apple `[Default]` entitlement |
| Android artifact verifier | PASS | signed AAB, expected upload-certificate SHA-256 |
| Kakao client configuration | PASS | production client ID injected into Dart and a 37-character iOS callback scheme |
| Camera/photo purpose strings | PASS | Korean strings present in signed app `Info.plist` |
| Privacy Manifest | PASS | `PrivacyInfo.xcprivacy` bundled |
| Launch screen | PASS | official `moyeo_wordmark.png` bundled; default LaunchImage removed |

## Final artifact hashes

- IPA `moyeo.ipa`: `4b92b8608a0c57baec717bf28ca3cba4d48373ea86eedf0860524d9cd8e1ac1f`
- AAB `app-release.aab`: `376f7c82b4557dcab0ea6a9b76e76828e7b77cff26d0f46a6a65a4093babe32b`

Artifacts and signing material remain ignored and are not committed.

The final build must materialize both client-safe Dart defines and the ignored
iOS callback setting from the same production client env file:

```bash
fvm dart scripts/dev/materialize_client_config.dart \
  --source <production-client.env> \
  --output .dart_tool/client-config.release.json
fvm dart scripts/dev/materialize_ios_kakao_config.dart \
  --source <production-client.env> \
  --output ios/Flutter/KakaoConfig.xcconfig
```

Both store builds then use
`--dart-define-from-file=.dart_tool/client-config.release.json`.

## Apple external gates

Verified from read-only production evidence:

- App ID includes Sign in with Apple.
- Distribution profile is App Store scoped, `get-task-allow=false`, and includes Apple `[Default]`.
- Supabase Apple, Google, and Kakao providers are enabled.
- Signed IPA passes the checked-in verifier.

User-owned evidence still required:

- First Apple authorization with Hide My Email on a physical device.
- Returning Apple authorization and profile-name preservation.
- Physical-device cancel flow.
- Physical-device single-router redirect.
- Physical-device Google/Kakao regression.
- App Store Connect agreements.

Read-only external-state audit on 2026-09-01:

- Xcode reports the registered iPhone and iPad as offline, so neither is an
  available physical QA target.
- App Store Connect JWT authentication succeeds with the available API
  credential, but querying `com.beomseok.moyeo` returns zero app records for
  that issuer. App record ownership/creation and agreement status therefore
  remain owner-console gates.

## Production deployment state

The source and local attack tests for `send-push` and `google-places` are complete.
Production migration/function deployment and the new
`GOOGLE_PLACES_PHOTO_SIGNING_KEY` secret are intentionally not changed without
explicit user approval. Until that approval and the physical-device/store gates
are complete, the release decision remains:

`CODE_COMPLETE_USER_GATES_PENDING`
