#!/usr/bin/env bash
# Builds an IPA signed for the App Store.
#
#   ASC_KEY_PATH=... ASC_KEY_ID=... ASC_ISSUER_ID=... scripts/ci/build_ipa.sh <output.ipa>
#
# Run write_client_config.sh first. No certificate or profile is stored: the archive
# is built unsigned, and Apple's cloud signing signs it on export with the App Store
# Connect key.
set -euo pipefail

output="${1:?output path is required}"
: "${ASC_KEY_PATH:?}" "${ASC_KEY_ID:?}" "${ASC_ISSUER_ID:?}"
mkdir -p "$(dirname "$output")"
output="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"
cd "$(dirname "$0")/../.."

work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT
archive="$work/Runner.xcarchive"
app="$archive/Products/Applications/Runner.app"

fvm flutter build ios --release --config-only --no-codesign --no-pub \
  --dart-define-from-file=.dart_tool/client-config.release.json

xcodebuild archive -quiet \
  -workspace ios/Runner.xcworkspace \
  -scheme Runner \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$archive" \
  CODE_SIGNING_ALLOWED=NO

# Export reads the entitlements from the archive's signature, so an unsigned archive
# would ship without push, Sign in with Apple and universal links. An ad-hoc signature
# carries them. Frameworks are signed with their bundle ID, which the App Store requires.
for framework in "$app"/Frameworks/*.framework; do
  codesign --force --sign - \
    --identifier "$(plutil -extract CFBundleIdentifier raw "$framework/Info.plist")" \
    "$framework"
done
codesign --force --sign - --entitlements ios/Runner/RunnerRelease.entitlements "$app"

xcodebuild -exportArchive \
  -archivePath "$archive" \
  -exportPath "$work/export" \
  -exportOptionsPlist ios/exportOptions-appstore.plist \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$ASC_KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"

ipa="$(ls "$work"/export/*.ipa)"
fvm dart run scripts/ci/verify_ios_artifact.dart --ipa "$ipa"

# The verifier does not cover universal links or the frameworks' own signatures.
unzip -q "$ipa" -d "$work/ipa"
signed="$work/ipa/Payload/Runner.app"
codesign -d --entitlements - --xml "$signed" 2>/dev/null \
  | grep -qF 'applinks:moyeo-invite.pages.dev' \
  || { echo "universal links entitlement is missing" >&2; exit 1; }
for bundle in "$signed"/Frameworks/*.framework "$signed"; do
  codesign --verify --strict "$bundle"
done

cp "$ipa" "$output"
echo "$output"
