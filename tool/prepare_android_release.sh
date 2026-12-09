#!/usr/bin/env bash
# Samaha Legal — Android upload-key & App Bundle release helper (Phase 14).
#
# Portable to macOS /bin/bash 3.2 and Linux bash. Never echoes passwords, never
# accepts passwords as CLI arguments (uses keytool `-storepass:env` / `-keypass:env`),
# never overwrites an existing keystore, and never signs release with debug keys.
#
# Modes:
#   --self-test
#       Offline synthetic verification in a 0700 mktemp dir (deleted on exit).
#   --generate-upload-keystore <path.jks> [--alias <alias>] [--dname <DN>]
#       [--validity-days <N>=10950, min 10000] [--write-key-properties [path]]
#       [--overwrite-key-properties]
#       Passwords come from SAMAHA_UPLOAD_STORE_PASSWORD / SAMAHA_UPLOAD_KEY_PASSWORD
#       (>=12 chars, no CR/LF) or hidden TTY prompts.
#   --inspect-keystore <path.jks> [--alias <alias>]
#       Prints public cert metadata + SHA-256 (colon & bare) for assetlinks.json.
#   --verify-bundle <app-release.aab> [--keystore <path.jks> --alias <alias>]
#       Checks AAB structure and, when apksigner/jarsigner is available, verifies
#       the signer certificate matches the supplied upload keystore.
set -euo pipefail
umask 077

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$APP_DIR/.." && pwd)"
GRADLE_FILE="$APP_DIR/android/app/build.gradle.kts"
DEFAULT_KEY_PROPERTIES="$APP_DIR/android/key.properties"
ASSETLINKS_MJS="$REPO_ROOT/admin_panel/scripts/assetlinks.mjs"
MIN_REAL_VALIDITY_DAYS=10000
MIN_EXPIRY_YEAR=2034
MIN_PASSWORD_LEN=12
DEFAULT_ALIAS="samaha-upload"
DEFAULT_DNAME="CN=Samaha Legal Upload, OU=Mobile Engineering, O=Samaha Group, C=AE"
SELF_TEST_TMP=""
VERIFY_WORK=""
CR="$(printf '\r')"
LF='
'
[ -n "$CR" ] && [ -n "$LF" ] || { printf 'ERROR: CR/LF sentinel init failed\n' >&2; exit 1; }

usage() {
  cat <<'EOF'
Usage:
  prepare_android_release.sh --self-test
  prepare_android_release.sh --generate-upload-keystore <path.jks> [--alias <alias>]
      [--dname <DN>] [--validity-days <N>=10950] [--write-key-properties [path]]
      [--overwrite-key-properties]
  prepare_android_release.sh --inspect-keystore <path.jks> [--alias <alias>]
  prepare_android_release.sh --verify-bundle <app-release.aab> [--keystore <path.jks> [--alias <alias>]]

Secrets: SAMAHA_UPLOAD_STORE_PASSWORD and SAMAHA_UPLOAD_KEY_PASSWORD (env or hidden TTY prompt).
Passwords on the command line (-storepass / --keypass / etc.) are refused.
EOF
}

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
usage_error() { printf 'ERROR: %s\n' "$*" >&2; usage >&2; exit 2; }
log() { printf '[android-release] %s\n' "$*"; }

is_uint() { case "$1" in ''|*[!0-9]*) return 1 ;; *) return 0 ;; esac; }

reject_cli_secret_args() {
  local arg
  for arg in "$@"; do
    case "$arg" in
      -storepass*|--storepass*|-keypass*|--keypass*|--store-password*|--key-password*)
        usage_error "Passwords are never accepted as CLI arguments; use SAMAHA_UPLOAD_* environment variables or the hidden TTY prompt."
        ;;
    esac
  done
}

validate_password() {
  local value="$1" label="$2"
  [ "${#value}" -ge "$MIN_PASSWORD_LEN" ] || die "$label must be at least $MIN_PASSWORD_LEN characters."
  case "$value" in
    *"$CR"*|*"$LF"*) die "$label must not contain CR/LF." ;;
  esac
}

ensure_secret_env() {
  local var_name="$1" prompt="$2" confirm="${3:-0}"
  local current="" first="" second=""
  eval "current=\${$var_name-}"
  if [ -n "$current" ]; then
    validate_password "$current" "$var_name"
    export "$var_name"
    return 0
  fi
  if [ ! -t 0 ]; then
    usage_error "$var_name is required in non-interactive mode (set it in the environment)."
  fi
  printf '%s: ' "$prompt" >&2
  stty -echo 2>/dev/null || true
  IFS= read -r first || true
  stty echo 2>/dev/null || true
  printf '\n' >&2
  if [ "$confirm" -eq 1 ]; then
    printf 'Confirm %s: ' "$prompt" >&2
    stty -echo 2>/dev/null || true
    IFS= read -r second || true
    stty echo 2>/dev/null || true
    printf '\n' >&2
    [ "$first" = "$second" ] || die "$var_name confirmation did not match."
  fi
  validate_password "$first" "$var_name"
  eval "$var_name=\$first"
  export "$var_name"
}

# Escape for java.util.Properties values: backslashes doubled, leading spaces
# escaped (unescaped leading spaces are stripped by Properties.load).
properties_escape() {
  local value="$1" out="" rest=""
  while [ "${value# }" != "$value" ]; do
    out="${out}\\ "
    value="${value# }"
  done
  rest="$(printf '%s' "$value" | sed 's/\\/\\\\/g')"
  printf '%s%s' "$out" "$rest"
}

abs_path_for_new_file() {
  local target="$1" parent base
  parent="$(dirname "$target")"
  base="$(basename "$target")"
  [ "$base" != "." ] && [ "$base" != ".." ] && [ -n "$base" ] || usage_error "Invalid file path: $target"
  mkdir -p "$parent"
  chmod 700 "$parent" 2>/dev/null || true
  parent="$(cd "$parent" && pwd -P)"
  if [ "$parent" = "/" ]; then printf '/%s\n' "$base"; else printf '%s/%s\n' "$parent" "$base"; fi
}

abs_existing_file() {
  local target="$1"
  [ -f "$target" ] || usage_error "File not found: $target"
  local parent base
  parent="$(cd "$(dirname "$target")" && pwd -P)"
  base="$(basename "$target")"
  if [ "$parent" = "/" ]; then printf '/%s\n' "$base"; else printf '%s/%s\n' "$parent" "$base"; fi
}

refuse_unignored_repo_path() {
  local abs="$1" rel=""
  case "$abs" in
    "$REPO_ROOT"/*) rel="${abs#"$REPO_ROOT"/}" ;;
    *) return 0 ;;
  esac
  if git -C "$REPO_ROOT" check-ignore -q "$rel" 2>/dev/null; then
    return 0
  fi
  die "Refusing to write secret material at a non-git-ignored repository path: $rel"
}

check_debug_keystore_name() {
  local abs="$1" base
  base="$(basename "$abs")"
  case "$base" in
    debug.keystore) die "Refusing Android debug keystore: $abs" ;;
  esac
  case "$abs" in
    */.android/*) die "Refusing keystore under ~/.android (debug/development store location): $abs" ;;
  esac
}

write_key_properties() {
  local props_path="$1" ks_abs="$2" alias="$3" overwrite="$4"
  local abs esc_store esc_sp esc_alias esc_kp
  abs="$(abs_path_for_new_file "$props_path")"
  if [ -e "$abs" ] && [ "$overwrite" != "1" ]; then
    die "Refusing to overwrite existing $abs without --overwrite-key-properties."
  fi
  refuse_unignored_repo_path "$abs"
  esc_store="$(properties_escape "$ks_abs")"
  esc_sp="$(properties_escape "$SAMAHA_UPLOAD_STORE_PASSWORD")"
  esc_alias="$(properties_escape "$alias")"
  esc_kp="$(properties_escape "$SAMAHA_UPLOAD_KEY_PASSWORD")"
  {
    printf 'storeFile=%s\n' "$esc_store"
    printf 'storePassword=%s\n' "$esc_sp"
    printf 'keyAlias=%s\n' "$esc_alias"
    printf 'keyPassword=%s\n' "$esc_kp"
  } > "$abs"
  chmod 600 "$abs"
  log "Wrote $abs (mode 600; keep it git-ignored and backed up securely)."
}

# Parses keytool -list -v into global INSPECT_* variables; never prints secrets.
inspect_keystore() {
  local ks="$1" alias="$2"
  local ks_abs list entry_count entry_type valid_line sha_line algo_line bits alg
  ks_abs="$(abs_existing_file "$ks")"
  check_debug_keystore_name "$ks_abs"
  ensure_secret_env SAMAHA_UPLOAD_STORE_PASSWORD "Keystore password" 0
  set +e
  list="$(keytool -J-Duser.language=en -J-Duser.country=US -list -v \
    -keystore "$ks_abs" -storepass:env SAMAHA_UPLOAD_STORE_PASSWORD \
    ${alias:+ -alias "$alias"} 2>/dev/null)"
  local rc=$?
  set -e
  [ "$rc" -eq 0 ] || die "Could not read keystore/alias (wrong password, missing alias, or unsupported file)."
  entry_count="$(printf '%s\n' "$list" | grep -c '^Alias name:' || true)"
  [ "$entry_count" = "1" ] || die "Expected exactly one key entry (pass --alias when the store has multiple entries); found $entry_count."
  INSPECT_ALIAS="$(printf '%s\n' "$list" | sed -n 's/^Alias name: //p' | head -n 1)"
  entry_type="$(printf '%s\n' "$list" | sed -n 's/^Entry type: //p' | head -n 1)"
  [ "$entry_type" = "PrivateKeyEntry" ] || die "Alias '$INSPECT_ALIAS' is '$entry_type', not PrivateKeyEntry."
  valid_line="$(printf '%s\n' "$list" | grep '^Valid from: ' | head -n 1)"
  INSPECT_VALID_UNTIL="${valid_line##* until: }"
  INSPECT_EXPIRY_YEAR="$(printf '%s\n' "$INSPECT_VALID_UNTIL" | sed -n 's/.* \([0-9][0-9][0-9][0-9]\)$/\1/p')"
  is_uint "${INSPECT_EXPIRY_YEAR:-}" || die "Could not parse certificate expiry year from: $INSPECT_VALID_UNTIL"
  [ "$INSPECT_EXPIRY_YEAR" -ge "$MIN_EXPIRY_YEAR" ] || \
    die "Upload key expires in $INSPECT_EXPIRY_YEAR (< $MIN_EXPIRY_YEAR); Google Play requires long-lived upload keys (use >= $MIN_REAL_VALIDITY_DAYS days)."
  algo_line="$(printf '%s\n' "$list" | sed -n 's/^Subject Public Key Algorithm: \([0-9][0-9]*\)-bit \([A-Za-z0-9]*\) key$/\1 \2/p' | head -n 1)"
  bits="${algo_line%% *}"
  alg="${algo_line#* }"
  [ "$alg" = "RSA" ] || die "Upload key algorithm must be RSA (got: ${algo_line:-unknown})."
  is_uint "$bits" && [ "$bits" -ge 2048 ] || die "Upload RSA key must be >= 2048 bits (got: ${bits:-unknown})."
  INSPECT_KEY_ALG="$alg"
  INSPECT_KEY_BITS="$bits"
  sha_line="$(printf '%s\n' "$list" | sed -n 's/^[[:space:]]*SHA-\{0,1\}256:[[:space:]]*//p' | grep -E '^[0-9A-F]{2}(:[0-9A-F]{2}){31}$' | head -n 1)"
  [ -n "$sha_line" ] || die "Could not extract a valid 32-byte SHA-256 certificate fingerprint."
  INSPECT_SHA256_COLON="$sha_line"
  INSPECT_SHA256_BARE="$(printf '%s' "$sha_line" | tr -d ':' | tr 'A-F' 'a-f')"
}

print_inspection() {
  printf 'KEY_ALIAS=%s\n' "$INSPECT_ALIAS"
  printf 'KEY_ALGORITHM=%s\n' "$INSPECT_KEY_ALG"
  printf 'KEY_SIZE_BITS=%s\n' "$INSPECT_KEY_BITS"
  printf 'VALID_UNTIL=%s\n' "$INSPECT_VALID_UNTIL"
  printf 'EXPIRY_YEAR=%s\n' "$INSPECT_EXPIRY_YEAR"
  printf 'CERT_SHA256_COLON=%s\n' "$INSPECT_SHA256_COLON"
  printf 'CERT_SHA256_BARE=%s\n' "$INSPECT_SHA256_BARE"
  cat <<'EOF'
NOTE: This is the UPLOAD key certificate fingerprint. For Google Play store
installs with Play App Signing, ALSO add the Play Console -> Setup -> App
integrity -> App signing key certificate SHA-256 to ANDROID_APP_LINKS_SHA256
before the Hosting release build. Never add the Android debug certificate.
EOF
}

generate_keystore() {
  local ks_arg="$1" alias="$2" dname="$3" validity="$4" write_props="$5" props_path="$6" overwrite_props="$7"
  local ks_abs before_props
  is_uint "$validity" || usage_error "--validity-days must be an integer."
  [ "$validity" -ge "$MIN_REAL_VALIDITY_DAYS" ] || \
    usage_error "--validity-days must be >= $MIN_REAL_VALIDITY_DAYS (Google Play upload keys must remain valid well past 2033)."
  case "$alias" in ''|*[!A-Za-z0-9_-]*) usage_error "--alias must match [A-Za-z0-9_-]+." ;; esac
  [ -n "$dname" ] || usage_error "--dname must not be empty."
  ks_abs="$(abs_path_for_new_file "$ks_arg")"
  case "$ks_abs" in *.jks|*.keystore) : ;; *) usage_error "Keystore path must end in .jks or .keystore so git-ignore rules cover it." ;; esac
  check_debug_keystore_name "$ks_abs"
  refuse_unignored_repo_path "$ks_abs"
  [ ! -e "$ks_abs" ] || die "Keystore already exists (never overwritten): $ks_abs"

  ensure_secret_env SAMAHA_UPLOAD_STORE_PASSWORD "New keystore password (>=12 chars)" 1
  ensure_secret_env SAMAHA_UPLOAD_KEY_PASSWORD "New key password (>=12 chars)" 1

  keytool -J-Duser.language=en -J-Duser.country=US -genkeypair \
    -keystore "$ks_abs" -storetype JKS -alias "$alias" \
    -keyalg RSA -keysize 2048 -validity "$validity" -dname "$dname" \
    -storepass:env SAMAHA_UPLOAD_STORE_PASSWORD -keypass:env SAMAHA_UPLOAD_KEY_PASSWORD \
    >/dev/null || die "keytool failed to generate the upload key."
  chmod 600 "$ks_abs"
  log "Generated RSA-2048 upload keystore: $ks_abs (mode 600)."
  log "Back up the keystore AND passwords offline before uploading to Play; losing the upload key requires a Play Console upload-key reset."
  inspect_keystore "$ks_abs" "$alias"
  print_inspection
  if [ "$write_props" = "1" ]; then
    write_key_properties "$props_path" "$ks_abs" "$alias" "$overwrite_props"
  fi
}

find_apksigner() {
  if [ -n "${APKSIGNER:-}" ] && [ -x "${APKSIGNER:-}" ]; then printf '%s\n' "$APKSIGNER"; return 0; fi
  if command -v apksigner >/dev/null 2>&1; then command -v apksigner; return 0; fi
  local sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}" candidate best=""
  [ -n "$sdk" ] && [ -d "$sdk/build-tools" ] || return 1
  for candidate in "$sdk/build-tools/"*/apksigner; do
    [ -x "$candidate" ] && best="$candidate"
  done
  [ -n "$best" ] || return 1
  printf '%s\n' "$best"
}

find_jarsigner() {
  if command -v jarsigner >/dev/null 2>&1; then command -v jarsigner; return 0; fi
  local candidate
  for candidate in "${JAVA_HOME:-}/bin/jarsigner" /usr/lib/jvm/*/bin/jarsigner; do
    [ -n "$candidate" ] && [ -x "$candidate" ] && { printf '%s\n' "$candidate"; return 0; }
  done
  return 1
}

# Verifies JAR (v1) AAB signing: apksigner verify targets APKs (root
# AndroidManifest.xml), whereas Play App Bundles carry META-INF/MANIFEST.MF +
# .SF + .RSA/.DSA/.EC. Note `jarsigner -verify` exits 0 on unsigned JARs and on
# JARs with extra unsigned entries, so both are rejected explicitly here.
check_manifest_covers_payload() {
  local bundle="$1" work="$2"
  unzip -p "$bundle" META-INF/MANIFEST.MF > "$work/MANIFEST.MF" 2>/dev/null || \
    die "AAB has no META-INF/MANIFEST.MF (unsigned)."
  unzip -Z1 "$bundle" > "$work/entries.txt"
  awk '
    function trim_cr(s) { sub(/\r$/, "", s); return s }
    FNR == NR {
      line = trim_cr($0)
      if (line == "") {
        if (name != "" && has_digest) signed[name] = 1
        name = ""; has_digest = 0; cont_name = 0; next
      }
      if (substr(line, 1, 1) == " ") {
        if (cont_name) name = name substr(line, 2)
        next
      }
      if (index(line, "Name: ") == 1) { name = substr(line, 7); cont_name = 1; next }
      cont_name = 0
      if (line ~ /^[A-Za-z0-9-]+-Digest: /) has_digest = 1
      next
    }
    {
      entry = trim_cr($0)
      if (entry ~ /\/$/) next
      if (entry == "META-INF/MANIFEST.MF") next
      if (entry ~ /^META-INF\/[^\/]+\.(SF|RSA|DSA|EC)$/) next
      if (entry ~ /^META-INF\/SIG-[^\/]+$/) next
      payload++
      if (!(entry in signed)) {
        printf "UNSIGNED_ENTRY=%s\n", entry > "/dev/stderr"
        bad++
      }
    }
    END {
      if (name != "" && has_digest) signed[name] = 1
      if (payload == 0) { print "NO_PAYLOAD_ENTRIES" > "/dev/stderr"; exit 1 }
      if (bad > 0) exit 1
    }
  ' "$work/MANIFEST.MF" "$work/entries.txt" || \
    die "AAB contains payload entries not covered by MANIFEST.MF digests (unsigned or post-signing addition)."
}

verify_bundle() {
  local bundle="$1" ks="$2" alias="$3"
  local bundle_abs listing jarsigner_tool js_out work signed_bare="" block=""
  bundle_abs="$(abs_existing_file "$bundle")"
  [ -s "$bundle_abs" ] || die "Bundle is empty: $bundle_abs"
  listing="$(unzip -l "$bundle_abs")" || die "Not a readable ZIP/AAB: $bundle_abs"
  printf '%s\n' "$listing" | grep -qE '[[:space:]]BundleConfig\.pb$' || die "Missing BundleConfig.pb (not an Android App Bundle)."
  printf '%s\n' "$listing" | grep -qE '[[:space:]]base/manifest/AndroidManifest\.xml$' || die "Missing base/manifest/AndroidManifest.xml."
  log "AAB structure OK: $bundle_abs"

  if [ -z "$ks" ]; then
    die "Pass --keystore <path.jks> so the AAB signer certificate can be verified against the upload key."
  fi
  inspect_keystore "$ks" "$alias"
  jarsigner_tool="$(find_jarsigner)" || die "jarsigner is required to verify JAR-signed AABs (install a JDK)."
  VERIFY_WORK="$(mktemp -d "${TMPDIR:-/tmp}/samaha-aab-verify.XXXXXX")"
  chmod 700 "$VERIFY_WORK"
  local work="$VERIFY_WORK"
  trap 'if [ -n "${VERIFY_WORK:-}" ] && [ -d "${VERIFY_WORK:-}" ]; then rm -rf -- "$VERIFY_WORK"; VERIFY_WORK=""; fi' RETURN

  block="$(unzip -Z1 "$bundle_abs" | grep -E '^META-INF/[^/]+\.(RSA|DSA|EC)$' | head -n 1 || true)"
  [ -n "$block" ] || die "AAB has no META-INF/*.RSA|DSA|EC signature block (unsigned)."
  local sf_count
  sf_count="$(unzip -Z1 "$bundle_abs" | grep -cE '^META-INF/[^/]+\.SF$' || true)"
  [ "$sf_count" -ge 1 ] || die "AAB has no META-INF/*.SF signature file (unsigned)."
  check_manifest_covers_payload "$bundle_abs" "$work"

  set +e
  js_out="$("$jarsigner_tool" -verify "$bundle_abs" 2>&1)"
  local js_rc=$?
  set -e
  [ "$js_rc" -eq 0 ] && printf '%s\n' "$js_out" | grep -q '^jar verified\.\r\?$' && \
    ! printf '%s\n' "$js_out" | grep -q 'jar is unsigned' || \
    die "jarsigner did not verify all signed AAB digests (tampered, corrupt, or unsigned)."

  if command -v openssl >/dev/null 2>&1; then
    unzip -p "$bundle_abs" "$block" > "$work/signer.p7"
    openssl pkcs7 -inform DER -in "$work/signer.p7" -print_certs -out "$work/signer.pem" 2>/dev/null || \
      die "Could not parse PKCS#7 signer block $block."
    [ -s "$work/signer.pem" ] || die "PKCS#7 signer block contained no certificate."
    signed_bare="$(openssl x509 -in "$work/signer.pem" -outform DER 2>/dev/null | sha256sum | awk '{print $1}')"
  else
    signed_bare="$(keytool -J-Duser.language=en -J-Duser.country=US -printcert -jarfile "$bundle_abs" 2>/dev/null \
      | sed -n 's/^[[:space:]]*SHA-\{0,1\}256:[[:space:]]*//p' | grep -E '^[0-9A-F]{2}(:[0-9A-F]{2}){31}$' | head -n 1 \
      | tr -d ':' | tr 'A-F' 'a-f')"
  fi
  [ -n "$signed_bare" ] || die "Could not compute AAB signer certificate SHA-256."
  [ "$signed_bare" = "$INSPECT_SHA256_BARE" ] || \
    die "AAB signer SHA-256 ($signed_bare) does NOT match upload keystore ($INSPECT_SHA256_BARE)."
  log "AAB JAR signature + full manifest coverage VERIFIED against upload keystore alias '$INSPECT_ALIAS' (SHA-256 $INSPECT_SHA256_COLON)."
}

static_release_gate() {
  [ -f "$GRADLE_FILE" ] || die "Missing $GRADLE_FILE"
  local release_tail
  release_tail="$(sed -n '/buildTypes {/,$p' "$GRADLE_FILE")"
  case "$release_tail" in
    *'getByName("debug")'*|*'TODO: Add your own signing'*) die "Release build type still references debug signing." ;;
  esac
  grep -q 'create("upload")' "$GRADLE_FILE" || die "Missing upload signing config."
  grep -q 'checkNotNull(uploadSigning)' "$GRADLE_FILE" || die "Missing fail-closed release upload guard."
  grep -q 'fun isDebugKeystore' "$GRADLE_FILE" || die "Missing debug-keystore refusal guard."
  git -C "$REPO_ROOT" check-ignore -q legal_app/android/key.properties || die "key.properties must be git-ignored."
  git -C "$REPO_ROOT" check-ignore -q legal_app/android/samaha-upload.jks || die "*.jks must be git-ignored."
}

# ---------------------------------------------------------------------------
# Offline self-test (synthetic keys in a 0700 temp dir; zero repo writes).
# ---------------------------------------------------------------------------
self_test() {
  local pass=0 total=0
  SELF_TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/samaha-android-selftest.XXXXXX")"
  chmod 700 "$SELF_TEST_TMP"
  local tmp="$SELF_TEST_TMP"
  trap 'if [ -n "${SELF_TEST_TMP:-}" ] && [ -d "${SELF_TEST_TMP:-}" ]; then rm -rf -- "$SELF_TEST_TMP"; fi' EXIT

  _pass() { pass=$((pass + 1)); printf '  ok %d - %s\n' "$pass" "$1"; }
  _run_rc() {
    local expected="$1"; shift
    total=$((total + 1))
    set +e
    ( "$@" ) > "$tmp/case.out" 2> "$tmp/case.err"
    local rc=$?
    set -e
    [ "$rc" -eq "$expected" ] || {
      printf 'FAIL rc=%s expected=%s: %s\n' "$rc" "$expected" "$*" >&2
      cat "$tmp/case.out" "$tmp/case.err" >&2
      exit 1
    }
  }
  _ok() { local label="$1"; shift; _run_rc 0 "$@"; _pass "$label"; }
  _rc() { local label="$1" expected="$2"; shift 2; _run_rc "$expected" "$@"; _pass "$label"; }
  _contains() { local file="$1" needle="$2"; grep -qF -- "$needle" "$file" || { cat "$file" >&2; exit 1; }; }
  _not_contains() { local file="$1" needle="$2"; ! grep -qF -- "$needle" "$file" || { printf 'leak: %s\n' "$needle" >&2; exit 1; }; }

  command -v keytool >/dev/null 2>&1 || die "keytool is required (OpenJDK 17/21)."
  command -v node >/dev/null 2>&1 || die "node is required for assetlinks.mjs verification."
  command -v unzip >/dev/null 2>&1 || die "unzip is required."

  local self="$APP_DIR/tool/prepare_android_release.sh"
  local ks="$tmp/keys/synthetic-upload.jks"
  local props="$tmp/cfg/key.properties"
  local sp=' Store:Pass=SelfTest!2026'
  local kp='Key\Pass:Self=Test!2026'
  export SAMAHA_UPLOAD_STORE_PASSWORD="$sp"
  export SAMAHA_UPLOAD_KEY_PASSWORD="$kp"

  _ok 'bash -n syntax' bash -n "$self"
  _rc 'no arguments exits 2' 2 bash "$self" < /dev/null
  _rc 'unknown mode exits 2' 2 bash "$self" --bogus < /dev/null
  _rc 'CLI --storepass refused before any file creation' 2 bash "$self" --generate-upload-keystore "$ks" --storepass 'SecretPassw0rd!23' < /dev/null
  [ ! -e "$ks" ] || exit 1
  _rc 'validity < 10000 days refused' 2 bash "$self" --generate-upload-keystore "$ks" --validity-days 365 < /dev/null
  _rc 'non-integer validity refused' 2 bash "$self" --generate-upload-keystore "$ks" --validity-days 30x < /dev/null
  _rc 'non-keystore extension refused' 2 bash "$self" --generate-upload-keystore "$tmp/probe.txt" < /dev/null

  export SAMAHA_UPLOAD_STORE_PASSWORD='short'
  _rc 'short password refused' 1 bash "$self" --generate-upload-keystore "$ks" < /dev/null
  export SAMAHA_UPLOAD_STORE_PASSWORD="$sp"
  export SAMAHA_UPLOAD_KEY_PASSWORD="BadLine
BreakPassword!"
  _rc 'CR/LF password refused' 1 bash "$self" --generate-upload-keystore "$ks" < /dev/null
  export SAMAHA_UPLOAD_KEY_PASSWORD="$kp"

  _rc 'tracked non-ignored repo path refused by secret-path guard' 1     refuse_unignored_repo_path "$REPO_ROOT/supabase/config.toml"
  _rc 'debug.keystore filename refused' 1 bash "$self" --generate-upload-keystore "$tmp/debug.keystore" < /dev/null

  _ok 'generate RSA-2048 long-lived upload keystore + 0600 key.properties' \
    bash "$self" --generate-upload-keystore "$ks" --alias samaha-upload --write-key-properties "$props" < /dev/null
  [ "$(stat -c '%a' "$ks" 2>/dev/null || stat -f '%Lp' "$ks")" = "600" ] || exit 1
  [ "$(stat -c '%a' "$props" 2>/dev/null || stat -f '%Lp' "$props")" = "600" ] || exit 1
  _not_contains "$tmp/case.out" "$sp"
  _not_contains "$tmp/case.err" "$sp"
  _not_contains "$tmp/case.out" "$kp"
  _not_contains "$tmp/case.err" "$kp"
  _contains "$tmp/case.out" 'KEY_ALGORITHM=RSA'
  _contains "$tmp/case.out" 'KEY_SIZE_BITS=2048'
  total=$((total + 1)); _pass 'generated keystore & properties are 0600, RSA-2048, and logs contain neither password'

  local ks_sha
  ks_sha="$(sha256sum "$ks" | awk '{print $1}')"
  _rc 'existing keystore is never overwritten' 1 bash "$self" --generate-upload-keystore "$ks" < /dev/null
  [ "$(sha256sum "$ks" | awk '{print $1}')" = "$ks_sha" ] || exit 1
  total=$((total + 1)); _pass 'keystore bytes unchanged after refused overwrite'

  _rc 'key.properties overwrite refused without explicit flag' 1 \
    bash "$self" --generate-upload-keystore "$tmp/keys/second.jks" --write-key-properties "$props" < /dev/null

  _ok 'inspect-keystore succeeds with correct store password' \
    bash "$self" --inspect-keystore "$ks" --alias samaha-upload < /dev/null
  cp "$tmp/case.out" "$tmp/inspect.out"
  local fp_colon fp_bare
  fp_colon="$(sed -n 's/^CERT_SHA256_COLON=//p' "$tmp/inspect.out")"
  fp_bare="$(sed -n 's/^CERT_SHA256_BARE=//p' "$tmp/inspect.out")"
  printf '%s' "$fp_colon" | grep -qE '^[0-9A-F]{2}(:[0-9A-F]{2}){31}$' || exit 1
  total=$((total + 1)); _pass 'SHA-256 fingerprint is 32-byte colon-hex and expiry >= 2034'

  export SAMAHA_UPLOAD_STORE_PASSWORD='WrongPassword!999'
  _rc 'wrong keystore password fails closed' 1 bash "$self" --inspect-keystore "$ks" < /dev/null
  export SAMAHA_UPLOAD_STORE_PASSWORD="$sp"

  # Real java.util.Properties.load round-trip (backslash, leading space, ':', '=').
  cat > "$tmp/PropsRoundTrip.java" <<'EOF'
import java.io.*; import java.util.*; import java.nio.file.*;
public class PropsRoundTrip {
  public static void main(String[] a) throws Exception {
    Properties p = new Properties();
    try (InputStream in = new FileInputStream(a[0])) { p.load(in); }
    List<String> lines = Files.readAllLines(Paths.get(a[1]));
    if (!p.getProperty("storePassword").equals(lines.get(0))) throw new AssertionError("storePassword");
    if (!p.getProperty("keyPassword").equals(lines.get(1))) throw new AssertionError("keyPassword");
    if (!new File(p.getProperty("storeFile")).isFile()) throw new AssertionError("storeFile");
    System.out.println("PROPS_ROUNDTRIP_OK");
  }
}
EOF
  printf '%s\n%s\n' "$sp" "$kp" > "$tmp/expected_secrets"
  chmod 600 "$tmp/expected_secrets"
  _ok 'java.util.Properties.load round-trips escaped passwords & storeFile exactly' \
    java "$tmp/PropsRoundTrip.java" "$props" "$tmp/expected_secrets"
  _contains "$tmp/case.out" 'PROPS_ROUNDTRIP_OK'

  # Digital Asset Links integration: colon & bare forms produce identical statements.
  _ok 'assetlinks.mjs accepts extracted colon & bare SHA-256 identically' \
    node --input-type=module -e '
      const { renderAssetLinksJson } = await import(process.argv[1]);
      const [colon, bare] = [process.argv[2], process.argv[3]];
      const a = renderAssetLinksJson({ rawFingerprints: colon });
      const b = renderAssetLinksJson({ rawFingerprints: bare });
      if (a !== b) throw new Error("colon vs bare mismatch");
      const doc = JSON.parse(a);
      if (doc[0].target.package_name !== "com.samaha.legal") throw new Error("package");
      if (doc[0].target.sha256_cert_fingerprints[0] !== colon) throw new Error("fp");
      console.log("ASSETLINKS_KEYTOOL_OK");
    ' "file://$ASSETLINKS_MJS" "$fp_colon" "$fp_bare"
  _contains "$tmp/case.out" 'ASSETLINKS_KEYTOOL_OK'

  _rc 'verify-bundle missing file exits 2' 2 bash "$self" --verify-bundle "$tmp/missing.aab" < /dev/null
  mkdir -p "$tmp/fakeaab/base/manifest"
  : > "$tmp/fakeaab/base/manifest/AndroidManifest.xml"
  ( cd "$tmp/fakeaab" && zip -q -r "$tmp/fake.aab" . )
  _rc 'verify-bundle rejects ZIP without BundleConfig.pb' 1 bash "$self" --verify-bundle "$tmp/fake.aab" < /dev/null

  _ok 'Gradle release signing + git-ignore static gate' static_release_gate

  local apksigner_bin=""
  if apksigner_bin="$(find_apksigner)"; then
    mkdir -p "$tmp/miniaab/base/manifest" "$tmp/miniaab/base/assets"
    printf 'P14-SYNTHETIC-BUNDLE-CONFIG\n' > "$tmp/miniaab/BundleConfig.pb"
    printf 'P14-SYNTHETIC-AXML-NOT-PLAY-VALID\n' > "$tmp/miniaab/base/manifest/AndroidManifest.xml"
    printf 'P14-SYNTHETIC-ASSET\n' > "$tmp/miniaab/base/assets/probe.txt"
    ( cd "$tmp/miniaab" && zip -q -r "$tmp/unsigned.aab" . )
    _ok 'apksigner JAR-signs synthetic AAB (v1 only) with env-passed secrets' \
      "$apksigner_bin" sign --min-sdk-version 24 --v1-signing-enabled true \
        --v2-signing-enabled false --v3-signing-enabled false \
        --ks "$ks" --ks-key-alias samaha-upload \
        --ks-pass env:SAMAHA_UPLOAD_STORE_PASSWORD --key-pass env:SAMAHA_UPLOAD_KEY_PASSWORD \
        --out "$tmp/signed.aab" "$tmp/unsigned.aab"
    _ok 'verify-bundle accepts JAR-signed AAB matching upload keystore' \
      bash "$self" --verify-bundle "$tmp/signed.aab" --keystore "$ks" --alias samaha-upload < /dev/null
    _contains "$tmp/case.out" 'full manifest coverage VERIFIED'

    cp "$tmp/signed.aab" "$tmp/tampered.aab"
    mkdir -p "$tmp/tamper/base" "$tmp/added/base"
    printf 'TAMPERED\n' > "$tmp/tamper/base/probe.txt"
    ( cd "$tmp/tamper" && zip -q "$tmp/tampered.aab" base/probe.txt )
    _rc 'verify-bundle rejects tampered signed entry' 1 \
      bash "$self" --verify-bundle "$tmp/tampered.aab" --keystore "$ks" --alias samaha-upload < /dev/null

    cp "$tmp/signed.aab" "$tmp/added.aab"
    printf 'POST-SIGNING-ADDITION\n' > "$tmp/added/base/unlisted.txt"
    ( cd "$tmp/added" && zip -q "$tmp/added.aab" base/unlisted.txt )
    _rc 'verify-bundle rejects post-signing unsigned entry addition' 1 \
      bash "$self" --verify-bundle "$tmp/added.aab" --keystore "$ks" --alias samaha-upload < /dev/null
    _contains "$tmp/case.err" 'not covered by MANIFEST.MF digests'

    local other_ks="$tmp/keys/other-upload.jks"
    export SAMAHA_UPLOAD_STORE_PASSWORD='OtherStorePass!2026'
    export SAMAHA_UPLOAD_KEY_PASSWORD='OtherKeyPass!2026'
    keytool -J-Duser.language=en -J-Duser.country=US -genkeypair \
      -keystore "$other_ks" -storetype JKS -alias samaha-upload \
      -keyalg RSA -keysize 2048 -validity 10950 -dname "CN=P14 Other Synthetic, C=AE" \
      -storepass:env SAMAHA_UPLOAD_STORE_PASSWORD -keypass:env SAMAHA_UPLOAD_KEY_PASSWORD >/dev/null 2>&1
    _rc 'verify-bundle rejects AAB signed by a different key' 1 \
      bash "$self" --verify-bundle "$tmp/signed.aab" --keystore "$other_ks" --alias samaha-upload < /dev/null
    _contains "$tmp/case.err" 'does NOT match upload keystore'
    _rc 'verify-bundle rejects unsigned AAB (jarsigner rc=0 trap)' 1 \
      bash "$self" --verify-bundle "$tmp/unsigned.aab" --keystore "$other_ks" --alias samaha-upload < /dev/null
    _rc 'verify-bundle requires --keystore' 1 \
      bash "$self" --verify-bundle "$tmp/signed.aab" < /dev/null
    export SAMAHA_UPLOAD_STORE_PASSWORD="$sp"
    export SAMAHA_UPLOAD_KEY_PASSWORD="$kp"
  else
    printf '  skip - apksigner not installed; cryptographic AAB round-trip skipped\n'
  fi

  [ "$pass" -eq "$total" ] || die "self-test count mismatch pass=$pass total=$total"
  printf 'ANDROID_RELEASE_SELF_TEST PASS: %d/%d assertions\n' "$pass" "$total"
}

main() {
  reject_cli_secret_args "$@"
  [ "$#" -gt 0 ] || { usage >&2; exit 2; }
  local mode="$1"; shift
  case "$mode" in
    --self-test)
      [ "$#" -eq 0 ] || usage_error "--self-test takes no extra arguments."
      self_test
      ;;
    --generate-upload-keystore)
      [ "$#" -ge 1 ] || usage_error "--generate-upload-keystore requires <path.jks>."
      local ks="$1" alias="$DEFAULT_ALIAS" dname="$DEFAULT_DNAME" validity="10950"
      local write_props="0" props_path="$DEFAULT_KEY_PROPERTIES" overwrite="0"
      shift
      while [ "$#" -gt 0 ]; do
        case "$1" in
          --alias) [ "$#" -ge 2 ] || usage_error "--alias requires a value"; alias="$2"; shift 2 ;;
          --dname) [ "$#" -ge 2 ] || usage_error "--dname requires a value"; dname="$2"; shift 2 ;;
          --validity-days) [ "$#" -ge 2 ] || usage_error "--validity-days requires a value"; validity="$2"; shift 2 ;;
          --write-key-properties)
            shift; write_props="1"
            if [ "$#" -gt 0 ] && [ "${1#--}" = "$1" ]; then props_path="$1"; shift; fi
            ;;
          --overwrite-key-properties) overwrite="1"; shift ;;
          *) usage_error "Unknown generate option: $1" ;;
        esac
      done
      generate_keystore "$ks" "$alias" "$dname" "$validity" "$write_props" "$props_path" "$overwrite"
      ;;
    --inspect-keystore)
      [ "$#" -ge 1 ] || usage_error "--inspect-keystore requires <path.jks>."
      local ks="$1" alias=""
      shift
      while [ "$#" -gt 0 ]; do
        case "$1" in
          --alias) [ "$#" -ge 2 ] || usage_error "--alias requires a value"; alias="$2"; shift 2 ;;
          *) usage_error "Unknown inspect option: $1" ;;
        esac
      done
      inspect_keystore "$ks" "$alias"
      print_inspection
      ;;
    --verify-bundle)
      [ "$#" -ge 1 ] || usage_error "--verify-bundle requires <app-release.aab>."
      local bundle="$1" ks="" alias=""
      shift
      while [ "$#" -gt 0 ]; do
        case "$1" in
          --keystore) [ "$#" -ge 2 ] || usage_error "--keystore requires a value"; ks="$2"; shift 2 ;;
          --alias) [ "$#" -ge 2 ] || usage_error "--alias requires a value"; alias="$2"; shift 2 ;;
          *) usage_error "Unknown verify-bundle option: $1" ;;
        esac
      done
      verify_bundle "$bundle" "$ks" "$alias"
      ;;
    -h|--help) usage ;;
    *) usage_error "Unknown mode: $mode" ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
