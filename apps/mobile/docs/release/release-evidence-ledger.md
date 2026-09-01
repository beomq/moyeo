# Mobile release evidence ledger

Generated: 2026-09-01 KST  
Branch: `fix/mobile-release-readiness`  
Base commit: `bdce6a1`

## Release candidate

- Version: `1.0.0+2`
- iOS bundle: `com.beomseok.moyeo`
- Android application ID: `com.beomseok.moyeo`
- Apple team: `Q4E6NKD9VN`
- Native scheme: `com.beomseok.moyeo`

## Local verification

| Gate | Result | Evidence |
| --- | --- | --- |
| Flutter analyze | PASS | `fvm flutter analyze` — no issues |
| Flutter tests | PASS | `fvm flutter test` — 398 tests |
| Web typecheck/tests/build | PASS | `bun run typecheck`, 79 Bun tests, `next build` |
| Database security | PASS | 9 pgTAP files, 185 tests |
| Edge Functions | PASS | Deno check/lint plus focused HTTP attack tests |
| iOS archive/export | BLOCKED | Real `KAKAO_NATIVE_APP_KEY` is not available locally; the preflight IPA is not the final release artifact |
| iOS artifact verifier | PASS (preflight) | production APNs, personal team, Apple `[Default]` entitlement |
| Android artifact verifier | PASS (preflight) | signed AAB, expected upload-certificate SHA-256 |
| Camera/photo purpose strings | PASS | Korean strings present in signed app `Info.plist` |
| Privacy Manifest | PASS | `PrivacyInfo.xcprivacy` bundled |
| Launch screen | PASS | official `moyeo_wordmark.png` bundled; default LaunchImage removed |

## Preflight artifact hashes

- IPA `moyeo.ipa`: `bb9975884787b6c65c914f3aa071a22ce4517ef6674626f845e8bdaf232e9a47`
- AAB `app-release.aab`: `929dd14e6e1924f077b281aca1bcddfbb1adbbf61d5ce3e1f9b9b2d8b95afdd0`

These hashes predate Kakao client configuration injection and are invalidated
for store submission. Final hashes must be recorded after a real
`KAKAO_NATIVE_APP_KEY` is supplied. Artifacts and signing material remain
ignored and are not committed.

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
- A real Kakao Native App Key from the Kakao developer console. The checked-out
  local `.env` contains only a placeholder, which is rejected by the
  materializer.

## Production deployment state

The source and local attack tests for `send-push` and `google-places` are complete.
Production migration/function deployment and the new
`GOOGLE_PLACES_PHOTO_SIGNING_KEY` secret are intentionally not changed without
explicit user approval. Until that approval and the physical-device/store gates
are complete, the release decision remains:

`BLOCKED_KAKAO_NATIVE_KEY_AND_USER_GATES`
