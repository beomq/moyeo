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
| iOS archive/export | PASS | App Store IPA, version `1.0.0` build `2` |
| iOS artifact verifier | PASS | production APNs, personal team, Apple `[Default]` entitlement |
| Android artifact verifier | PASS | signed AAB, expected upload-certificate SHA-256 |
| Camera/photo purpose strings | PASS | Korean strings present in signed app `Info.plist` |
| Privacy Manifest | PASS | `PrivacyInfo.xcprivacy` bundled |
| Launch screen | PASS | official `moyeo_wordmark.png` bundled; default LaunchImage removed |

## Artifact hashes

- IPA `moyeo.ipa`: `bb9975884787b6c65c914f3aa071a22ce4517ef6674626f845e8bdaf232e9a47`
- AAB `app-release.aab`: `929dd14e6e1924f077b281aca1bcddfbb1adbbf61d5ce3e1f9b9b2d8b95afdd0`

Artifacts and signing material remain ignored and are not committed.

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

## Production deployment state

The source and local attack tests for `send-push` and `google-places` are complete.
Production migration/function deployment and the new
`GOOGLE_PLACES_PHOTO_SIGNING_KEY` secret are intentionally not changed without
explicit user approval. Until that approval and the physical-device/store gates
are complete, the release decision remains:

`CODE_COMPLETE_USER_GATES_PENDING`
