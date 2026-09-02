# Native release-input ownership

This contract is for the native Flutter app only. It does not define web callbacks,
Universal Links, Android App Links, Vercel routes, or any other web surface.

## Files and owners

| Artifact | Codex owns | User owns later |
| --- | --- | --- |
| `config/release-inputs.schema.json` | Shape, native identity contract, denylist, and validation rules | Approval when a planned external/store field is populated |
| `scripts/ci/validate_release_inputs.dart` | Fail-closed parsing, redacted diagnostics, and tests | Running it with locally supplied non-secret values |
| `test/fixtures/release_inputs_*.json` | Synthetic, non-secret regression fixtures | No production values may be copied into fixtures |
| `.omo/release-inputs.local.json` | Ignored local workflow and documentation | Real external identifiers/URLs, kept untracked and out of chat/logs |
| Apple/Google/Firebase/Kakao/Supabase consoles | Local contract only; no console mutation | Account ownership, agreements, signing/provider values, store records, and release approval |

## Input classes

The checked-in contract contains only native identifiers and optional future
privacy/store references. The required native identity is:

- reverse-domain scheme: `com.beomseok.moyeo`
- Android application ID: `com.beomseok.moyeo`
- iOS bundle ID: `com.beomseok.moyeo`
- iOS team ID: `Q4E6NKD9VN`

Optional external URLs must use `https://`; the validator rejects HTTP URLs.
Passwords, tokens, service-role keys, private keys, keystores, credentials, and
secret-shaped values are never valid release inputs. The validator reports only a
stable error code and never prints the rejected value.

## Local workflow

Copy a synthetic or user-provided non-secret object to the ignored path only when
the later user phase begins. No local file is required for this code phase.

```sh
fvm dart scripts/ci/validate_release_inputs.dart \
  --schema config/release-inputs.schema.json \
  --input test/fixtures/release_inputs_valid.json
```

The successful output is a redacted JSON summary. A non-zero exit code is the only
pass/fail signal for invalid input; log wording is not a release gate.

## Deferred release gate

External account configuration, signing credentials, provider secrets, store
agreements/listings, legal copy, tester/device access, and production release stay
user-owned. Until those gates are separately verified, the release state remains
`CODE_COMPLETE_USER_GATES_PENDING` rather than store-ready.
