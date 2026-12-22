#!/usr/bin/env bash
# Writes the client configuration that release builds read, from the environment:
#   NEXT_PUBLIC_SUPABASE_URL, NEXT_PUBLIC_SUPABASE_ANON_KEY, KAKAO_NATIVE_APP_KEY
set -euo pipefail
cd "$(dirname "$0")/../.."

env_file="$(mktemp)"
trap 'rm -f -- "$env_file"' EXIT
for name in NEXT_PUBLIC_SUPABASE_URL NEXT_PUBLIC_SUPABASE_ANON_KEY KAKAO_NATIVE_APP_KEY; do
  [ -n "${!name:-}" ] || { echo "missing client configuration: $name" >&2; exit 1; }
  printf '%s=%s\n' "$name" "${!name}" >> "$env_file"
done

fvm dart run scripts/dev/materialize_client_config.dart \
  --source "$env_file" --output .dart_tool/client-config.release.json
fvm dart run scripts/dev/materialize_ios_kakao_config.dart \
  --source "$env_file" --output ios/Flutter/KakaoConfig.xcconfig
