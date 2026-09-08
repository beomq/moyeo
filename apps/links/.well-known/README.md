`apple-app-site-association` is generated and shipped independently from the verified Apple team and bundle IDs.

`assetlinks.json` is generated from the production Play App Signing SHA-256 supplied by the release owner on 2026-09-08. The supplied value was explicitly identified as the app-signing certificate, not the upload certificate. Regenerate it with:

```bash
bun run generate:android-assetlinks -- \
  --android-sha256 '42:EE:47:D0:41:54:A8:40:C9:6D:3A:06:10:47:40:0E:F8:EE:03:F4:C8:A7:83:66:36:BD:64:FB:92:EF:33:63'
```

Do not replace it with a debug or upload certificate.
