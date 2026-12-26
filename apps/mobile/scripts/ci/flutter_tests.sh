#!/usr/bin/env bash
# Run from apps/mobile. Keep whole files together: some mix goldens and widgets.
set -euo pipefail

case "${1:-}" in
  linux|macos) ;;
  *) echo 'Usage: bash scripts/ci/flutter_tests.sh linux|macos' >&2; exit 2 ;;
esac

work=$(mktemp -d "${TMPDIR:-/tmp}/flutter-tests.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
find test -type f -name '*_test.dart' -print0 > "$work/files"
linux=()
macos=()
mac_only="@TestOn[[:space:]]*\([[:space:]]*['\"]mac-os['\"][[:space:]]*\)"
while IFS= read -r -d '' file; do
  # Use *_golden_test.dart for indirect comparisons through a helper.
  # Also catch existing mixed files and tests registered only on macOS.
  source=$(<"$file")
  if [[ $file == *golden* || $source == *matchesGoldenFile* ||
        $source == *Platform.isMacOS* || $source =~ $mac_only ]]; then
    macos+=("$file")
  else
    linux+=("$file")
  fi
done < "$work/files"

# Check both partitions against an independent inventory, including duplicates.
# Never pass an empty list to Flutter: that would run the entire suite.
if (( ${#linux[@]} == 0 || ${#macos[@]} == 0 )); then
  echo 'Empty Flutter test partition' >&2
  exit 1
fi
git -c core.quotePath=false ls-files -- 'test/*_test.dart' | LC_ALL=C sort > "$work/all"
printf '%s\n' "${linux[@]}" "${macos[@]}" | LC_ALL=C sort > "$work/selected"
diff -u "$work/all" "$work/selected"

echo "Flutter test files: Linux ${#linux[@]}, macOS ${#macos[@]}"
case "$1" in
  linux) fvm flutter test --no-pub -r expanded "${linux[@]}" ;;
  macos) fvm flutter test --no-pub -r expanded "${macos[@]}" ;;
esac
