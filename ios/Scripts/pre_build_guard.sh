#!/bin/bash
# Samaha Legal — Xcode pre-build release guard.
# Fails fast in Xcode before archiving with a placeholder bundle ID, a missing
# public Supabase key, or an accidental server secret key.
set -euo pipefail

fail() {
  echo "error: [Samaha Release Guard] $1" >&2
  exit 1
}

CONFIG="${CONFIGURATION:-Debug}"
BUNDLE_ID="${PRODUCT_BUNDLE_IDENTIFIER:-${LEGAL_IOS_BUNDLE_ID:-}}"

case "$BUNDLE_ID" in
  com.example.*|""|unconfigured)
    fail "Bundle Identifier must be com.samaha.legal (found '${BUNDLE_ID:-empty}')."
    ;;
esac

if [ "$BUNDLE_ID" != "com.samaha.legal" ]; then
  fail "Unexpected Bundle Identifier '$BUNDLE_ID'; expected com.samaha.legal."
fi

# Only enforce compiled Dart defines on distribution (Release) archives.
if [ "$CONFIG" != "Release" ]; then
  exit 0
fi

DART_DEFINES="${DART_DEFINES:-}"
[ -n "$DART_DEFINES" ] || fail "Release build has no DART_DEFINES. Build via tool/build_ios_archive.sh or pass --dart-define=SUPABASE_ANON_KEY=<public publishable/anon key>."

DECODED=""
IFS=',' read -ra ITEMS <<< "$DART_DEFINES"
for item in "${ITEMS[@]}"; do
  [ -n "$item" ] || continue
  # GNU base64 (Linux) and newer macOS accept -d; older macOS BSD base64
  # accepts -D only (neither BSD variant supports GNU --decode). Re-print the
  # item on fallback because a failed decoder may already have consumed stdin.
  if ! line="$(printf '%s' "$item" | base64 -d 2>/dev/null)"; then
    line="$(printf '%s' "$item" | base64 -D 2>/dev/null || true)"
  fi
  [ -n "$line" ] || continue
  DECODED+="$line"$'\n'
done

ANON_KEY="$(printf '%s' "$DECODED" | sed -n 's/^SUPABASE_ANON_KEY=//p' | tail -n 1)"
REDIRECT_URL="$(printf '%s' "$DECODED" | sed -n 's/^SUPABASE_AUTH_REDIRECT_URL=//p' | tail -n 1)"
ENABLE_SIGNUP="$(printf '%s' "$DECODED" | sed -n 's/^ENABLE_CLIENT_SIGNUP=//p' | tail -n 1)"

[ -n "$ANON_KEY" ] || fail "SUPABASE_ANON_KEY is missing from Release DART_DEFINES."

case "$ANON_KEY" in
  sb_secret_*|*service_role*|*PUBLIC*|*anon-key*|*your_*|placeholder*)
    fail "SUPABASE_ANON_KEY is a secret key or placeholder. Only a public anon / sb_publishable_ key is allowed in the app."
    ;;
esac

if printf '%s' "$DECODED" | grep -qE '^SUPABASE_(SERVICE_ROLE_KEY|SECRET_KEY)='; then
  fail "Server-only Supabase keys must never be compiled into the iOS app."
fi

if [ -n "$REDIRECT_URL" ] && [ "$REDIRECT_URL" != "com.samaha.legal://auth/callback" ]; then
  fail "SUPABASE_AUTH_REDIRECT_URL must be com.samaha.legal://auth/callback for the iOS app (found '$REDIRECT_URL')."
fi

if [ "$ENABLE_SIGNUP" = "false" ]; then
  fail "ENABLE_CLIENT_SIGNUP=false would prevent Apple Review from creating an account."
fi

echo "[Samaha Release Guard] OK: com.samaha.legal, public Supabase key present, signup enabled."
