# Mobile release evidence ledger

Generated: 2026-09-02 KST
Branch: `fix/mobile-release-readiness`  
Base commit: `bdce6a1`

## Release candidate

- Version: `1.0.0+8`
- Artifact source commit: `55dbe2e`
- iOS bundle: `com.beomseok.moyeo`
- Android application ID: `com.beomseok.moyeo`
- Apple team: `Q4E6NKD9VN`
- Native scheme: `com.beomseok.moyeo`

## Local verification

| Gate | Result | Evidence |
| --- | --- | --- |
| Flutter analyze | PASS | `fvm flutter analyze` — no issues |
| Flutter tests | PASS | `fvm flutter test` — 434 tests |
| Kakao key type | PASS | `verify_kakao_key_type.dart` rejects the Supabase REST API key; IPA scheme uses the native app key |
| Web typecheck/tests/build | PASS | `bun run typecheck`, 79 Bun tests, `next build` |
| Database security | PASS | 9 pgTAP files, 185 tests |
| Edge Functions | PASS | Deno check/lint plus 190 Bun tests across 50 files |
| Google photo signing | PASS | authenticated short-lived URL exchange; unauthenticated and anon requests return `401` |
| System text scale | PASS | app pixels below the status area were identical at default and maximum iOS content sizes |
| Store screenshots | PASS | 6 App Store, 6 Google Play, and one `1024x500` feature graphic; two independent full-set visual reviews |
| iOS archive/export | PASS | App Store IPA, version `1.0.0` build `8` |
| Portrait orientation | PASS | iPhone/iPad IPA supports portrait only; iPad full-screen required; Android launcher locked to portrait |
| Startup appearance | PASS | Native-only splash includes wordmark and tagline; app follows OS theme with no persisted override |
| iOS artifact verifier | PASS | production APNs, personal team, Apple `[Default]` entitlement |
| Android artifact verifier | PASS | signed AAB, expected upload-certificate SHA-256 |
| Kakao client configuration | PASS | production client ID injected into Dart and a 37-character iOS callback scheme |
| Camera/photo purpose strings | PASS | Korean strings present in signed app `Info.plist` |
| Privacy Manifest | PASS | `PrivacyInfo.xcprivacy` bundled |
| Launch screen | PASS | official `moyeo_wordmark.png` bundled; default LaunchImage removed |

## Final artifact hashes

- IPA `moyeo.ipa`: `648440e0dd9f2cf132700b61e9907e9f87fad8e8e422dce0f567f1f6048a76ab`
- AAB `app-release.aab`: `b1ac681924bbd3446f6a0a361af78145308b8cbb3c8cd43eefa4a98528936d61`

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

Deployed to Supabase project `cxtswiucbejfbiycotss` with explicit user
approval:

- `GOOGLE_PLACES_PHOTO_SIGNING_KEY` registered.
- `202609010001_secure_push_events.sql` applied.
- `202609010002_google_places_quota.sql` applied.
- `send-push` deployed.
- `google-places` deployed, including the stored-photo signing action.
- Unauthenticated and anon-key function probes return `401`.

The web client was intentionally not deployed because the current release is
mobile-app-only. Until the physical-device/store gates are complete, the
release decision remains:

`CODE_COMPLETE_USER_GATES_PENDING`
