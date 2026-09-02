# Sign in with Apple release gates

The native capability and local verification code can be completed in this
repository. Production account, signing, device, provider, and agreement gates
remain owner-controlled. Until every gate is supplied through the external
owner-evidence contract, the machine status is
`CODE_COMPLETE_USER_GATES_PENDING`.

- [ ] `apple_app_id_capability` | Sign in with Apple capability is enabled for the production App ID | authority: `owner_console`
- [ ] `distribution_provisioning_profile` | Distribution provisioning profile contains com.apple.developer.applesignin = [Default] | authority: `owner_signing`
- [ ] `supabase_apple_provider` | Apple provider is enabled for the production Supabase project | authority: `owner_console`
- [ ] `signed_release_ipa` | Release IPA app and embedded profile pass the local Apple entitlement verifier | authority: `owner_artifact`
- [ ] `first_authorization_hide_my_email` | First authorization succeeds with Hide My Email and creates no leaked identifier | authority: `owner_device`
- [ ] `returning_authorization_profile_preservation` | Returning authorization succeeds without replacing the existing profile name | authority: `owner_device`
- [ ] `cancel_flow` | Apple authorization cancellation returns to idle without error or navigation | authority: `owner_device`
- [ ] `single_router_redirect` | A completed sign-in causes exactly one router redirect | authority: `agent_automated_and_owner_device`
- [ ] `google_kakao_regression` | Google and Kakao sign-in still complete through the auth router | authority: `agent_automated_and_owner_device`
- [ ] `app_store_agreements` | Apple Developer and App Store agreements required for release are active | authority: `owner_console`

## Owner evidence contract

Owner evidence stays outside the repository under
`$MOYEO_ATTEMPT_DIR/owner-gates`. A verified gate uses a relative path
beginning with `owner-gates/`, a UTC RFC 3339 timestamp ending in
`Z`, and a non-empty regular file reached without symbolic links. Any
ledger containing a verified owner gate must itself be stored below that same
external `owner-gates` directory. The verifier never writes or
upgrades gate state.

Run the checked-in pending ledger:

```sh
fvm dart run tool/verify_apple_sign_in_release_status.dart \
  --status docs/release/apple-sign-in.status.json \
  --checklist docs/release/apple-sign-in.md
```

Run a user-supplied external ledger only after the owner has created it:

```sh
fvm dart run tool/verify_apple_sign_in_release_status.dart \
  --status "$MOYEO_ATTEMPT_DIR/owner-gates/apple-sign-in.status.json" \
  --checklist docs/release/apple-sign-in.md \
  --attempt-root "$MOYEO_ATTEMPT_DIR"
```

Do not put Services IDs, client secrets, signing keys, tokens, certificates,
profile contents, or other credentials in the ledger, checklist, evidence
filenames, command output, or repository.

The signed IPA gate uses:

```sh
fvm dart run scripts/ci/verify_ios_artifact.dart \
  --ipa "$MOYEO_RELEASE_IPA" \
  --schema config/release-signing.schema.json
```

It passes only when both the signed app and its single embedded distribution
profile contain
`com.apple.developer.applesignin = [Default]`.
