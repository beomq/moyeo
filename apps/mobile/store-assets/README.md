# Moyeo store screenshots

Korean store-listing screenshots generated from the checked-in real-app
portfolio captures.

## Upload sets

- App Store (iPhone 6.9", PNG, no alpha, `1320x2868`):
  `app-store/ko-KR/`
- App Store (iPhone 6.5", PNG, no alpha, `1284x2778`):
  `app-store/6.5-ko-KR/`
- App Store (iPad 13", PNG, no alpha, `2064x2752`):
  `app-store/ipad-13-ko-KR/`
  Required because the app ships with `TARGETED_DEVICE_FAMILY = "1,2"`.
  The app constrains tablet content to one centred column, so these reuse the
  same captures rather than a separate tablet layout.
- Google Play phone (PNG, no alpha, `1080x1920`, 9:16):
  `google-play/ko-KR/`
- Google Play feature graphic (PNG, no alpha, `1024x500`):
  `google-play/feature-graphic.png`
- Feature graphic alt text: `google-play/feature-graphic-alt.txt`
- Korean short description: `google-play/short-description-ko-KR.txt`
- Korean full description: `google-play/full-description-ko-KR.txt`
- App Store Korean metadata (name, subtitle, promo, description, keywords):
  `app-store/*-ko-KR.txt`
- Korean headline and alt-text manifest: `ko-KR-manifest.json`
- Privacy policy source: `legal/index.html`, `legal/privacy-policy-ko-KR.md`
  Published at <https://beomq.github.io/moyeo-privacy/> from the public
  `beomq/moyeo-privacy` repository; update both places together.

All sets contain the same six-feature flow:

1. Trip list
2. Trip dashboard
3. Schedule timeline
4. Preparation wishlist
5. Expense settlement
6. Member permissions

## Regenerate

```bash
cd apps/mobile
uv run --with "pillow>=11,<13" -m tool.generate_store_screenshots
```

Sources are read from `portfolio/screens/`. The generator always writes
opaque RGB PNG files.

## Specifications

- [Apple screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/screenshot-specifications/)
- [Google Play preview asset requirements](https://support.google.com/googleplay/android-developer/answer/9866151)
