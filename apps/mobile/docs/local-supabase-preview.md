# Local Supabase simulator run

This is a native Flutter debug build. It has no frontend development server.
The simulator app talks directly to the already-running local Supabase API at
`http://127.0.0.1:56321`.

The local entry uses the normal `MyApp`, router, DI container, and
repositories. Its only differences are:

- local email/password auth replaces real OAuth for the test fixture;
- Firebase, push, Kakao, and Google OAuth are not initialized;
- cleartext HTTP is accepted only in a debug build and only for the exact
  `127.0.0.1:56321` endpoint.

From this worktree:

```sh
cd apps/mobile
fvm flutter pub get
fvm flutter run \
  -d A2BE61A6-1005-46A7-802E-2114F8794260 \
  -t tool/main_local.dart \
  --dart-define-from-file=tool/local_preview_config.json
```

`tool/local_preview_config.json` is generated locally with mode `0600` and is
gitignored. It contains only the local stack's public client key plus a
disposable local user's credentials. It contains no service-role key and must
not be copied into a release configuration. The account is a retained fixture
inside `/tmp/moyeo-mobile-global-94c524ca`, not a production account.

Expected terminal evidence after startup:

```text
Local Supabase session ready on 127.0.0.1:56321
```

The imported country/city catalog and normal app data paths work locally.
Google Places live search/photo requests require a configured local Edge runtime
and provider credentials; they are not part of the catalog preview setup.

The `/tmp` workdir is disposable and may no longer exist after cleanup. Confirm
the local stack and fixture credentials before using the command above. Never
replace the loopback endpoint with production credentials for this entry point.
