# Moyeo invite links

> **Status: deployed association verification passed; physical-device dispatch pending.** Cloudflare Pages deployment `1c0c2651-e57d-415a-a3db-c1fd1a1e1a56` serves `https://moyeo-invite.pages.dev`. Shared links now use the canonical HTTPS URL. The landing page's explicit “open app” action and parsers retain custom-scheme compatibility.

Dependency-free static invitation handoff for the canonical URL:

```text
https://moyeo-invite.pages.dev/invite/?token=<22-character URL-safe token>
```

It never accepts an invite, calls a backend, auto-opens the app, loads a tracker, or embeds credentials. The only app action is the user-initiated custom-scheme link `com.beomseok.moyeo://trips/invite/{token}`. Legacy `/trips/invite/{token}` and `/invite/{token}` requests are converted by the static `404.html` bridge to the canonical query URL when the token is valid.

## Local verification

Requires Bun only for tests; the deployment bundle is plain HTML, CSS, JavaScript, Cloudflare-compatible `_headers`, association documents, and one optimized image.

```bash
cd apps/links
bun test
bun run check
python3 -m http.server 43127
# open http://localhost:43127/invite/?token=AbCdEfGhIjKlMnOpQrSt_1
```

`showcase.html` is the primitive/state harness used before product-page composition.

## Store configuration (blocked)

`config.js` contains the production identifiers `appleAppStoreId: "6791827980"` and `googlePlayPackageName: "com.beomseok.moyeo"`. Both explicit listing-verification flags remain `false`: read-only checks of the App Store and Play Store URLs returned HTTP 404 on 2026-09-08. A store CTA becomes a real link only when both its identifier and explicit listing-verification flag are valid.

Before release:

1. Confirm `https://apps.apple.com/app/id6791827980` returns the public production listing, then set `appleListingVerified: true`.
2. Confirm `https://play.google.com/store/apps/details?id=com.beomseok.moyeo` returns the public production listing, then set `googlePlayListingVerified: true`.
3. Re-run the tests and browser QA. Do not enable either flag based only on the bundle/package identity.

The checked privacy and account-deletion destination is `https://beomq.github.io/moyeo-privacy/`.

## Association files

### iOS: generated and ready

`.well-known/apple-app-site-association` is shipped from the verified application ID `Q4E6NKD9VN.com.beomseok.moyeo`. It is generated independently and needs no Android input:

```bash
bun run generate:apple-association
```

### Android: generated from the production signing fingerprint

`.well-known/assetlinks.json` is generated for package `com.beomseok.moyeo`. The release owner supplied the fingerprint on 2026-09-08 and explicitly identified it as the **Play App Signing** SHA-256, not the upload certificate:

```bash
bun run generate:android-assetlinks -- \
  --android-sha256 '42:EE:47:D0:41:54:A8:40:C9:6D:3A:06:10:47:40:0E:F8:EE:03:F4:C8:A7:83:66:36:BD:64:FB:92:EF:33:63'
```

The generator continues to reject missing or malformed fingerprints. Do not substitute a debug or upload fingerprint.

### Cloudflare Pages deployment evidence

The Cloudflare Pages project `moyeo-invite` serves this directory at `https://moyeo-invite.pages.dev`; the verified deployment ID is `1c0c2651-e57d-415a-a3db-c1fd1a1e1a56`. Direct fetches of both association endpoints returned HTTP 200 with no redirect and `Content-Type: application/json`. The AASA response contained application ID `Q4E6NKD9VN.com.beomseok.moyeo` and the expected invite paths, while assetlinks contained the production package and Play App Signing fingerprint.

Platform verification services also succeeded:

- Apple CDN `https://app-site-association.cdn-apple.com/a/v1/moyeo-invite.pages.dev` returned HTTP 200, `application/json`, and the expected application ID and paths.
- Google Digital Asset Links `assetlinks:check` returned HTTP 200 with `linked: true` for the production origin, package, Play App Signing SHA-256, and `delegate_permission/common.handle_all_urls` relation.

Reference requirements:

- https://developer.apple.com/library/archive/documentation/General/Conceptual/AppSearch/UniversalLinks.html
- https://developer.apple.com/documentation/xcode/supporting-associated-domains
- https://developers.cloudflare.com/pages/configuration/headers/

`Config.tripInviteDeepLink` now emits the canonical HTTPS URL based on the verified deployment and association-service results. Universal Link and Android App Link dispatch on fresh physical-device installs has not been exercised and remains a release check; the landing page's custom-scheme button remains the explicit fallback.

### Domain synchronization record

The following values are synchronized to `moyeo-invite.pages.dev` in this source:

- `apps/links/assets/app.js`: `canonicalInviteUrl` default origin.
- `apps/links/invite/index.html`: canonical link URL.
- `apps/links/tests/app.test.js`: canonical URL expectations.
- `apps/links/README.md`: provisional URL and deployment evidence.
- `apps/mobile/lib/core/config.dart`: `Config.inviteHttpsHost`.
- `apps/mobile/ios/Runner/Runner.entitlements` and `RunnerRelease.entitlements`: `applinks:` domain.
- `apps/mobile/android/app/src/main/AndroidManifest.xml`: verified HTTPS intent-filter host.
- Mobile invite-link parser/config/release tests under `apps/mobile/test/core/` and `apps/mobile/test/release/` that pin the HTTPS host.

`apps/links/_headers`, `.well-known/apple-app-site-association`, `.well-known/assetlinks.json`, and the Android generator are path/application-identity based and do not embed a hostname, but they must deploy on that same approved origin. After deployment, verify both association endpoints return HTTP 200, no redirect, valid JSON, and `Content-Type: application/json` before testing fresh installed builds.

## Deployment boundary

This directory is the deploy root for the production Cloudflare Pages project. Deployment and association-service verification are complete for the recorded deployment; physical-device dispatch and store availability remain separate release checks.
