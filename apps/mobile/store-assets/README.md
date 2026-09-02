# Moyeo store screenshots

Korean store-listing screenshots generated from the checked-in real-app
portfolio captures.

## Upload sets

- App Store (iPhone 6.9", PNG, no alpha, `1320x2868`):
  `app-store/ko-KR/`
- Google Play phone (PNG, no alpha, `1080x1920`, 9:16):
  `google-play/ko-KR/`
- Korean headline and alt-text manifest: `ko-KR-manifest.json`

Both sets contain the same six-feature flow:

1. Trip list
2. Trip dashboard
3. Schedule timeline
4. Preparation wishlist
5. Expense settlement
6. Member permissions

## Regenerate

```bash
cd apps/mobile
uv run tool/generate_store_screenshots.py
```

Sources are read from `portfolio/screens/`. The generator always writes
opaque RGB PNG files.

## Specifications

- [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/screenshot-specifications/)
- [Google Play preview asset requirements](https://support.google.com/googleplay/android-developer/answer/9866151)
