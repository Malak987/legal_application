#!/usr/bin/env bash
# Samaha Legal — Codemagic macOS signing bootstrap & monotonic build numbering.
#
# Usage (from legal_app/ on a Codemagic mac_mini runner):
#   bash tool/codemagic_ios_signing.sh --validate-env          # secret-safe shape checks (any OS)
#   bash tool/codemagic_ios_signing.sh --stage-api-key         # ~/private_keys/AuthKey_<KEY_ID>.p8 (0600)
#   bash tool/codemagic_ios_signing.sh --provision             # keychain + cert + App Store profile (macOS)
#   bash tool/codemagic_ios_signing.sh --resolve-build-number  # max(pubspec floor, ASC latest + 1) -> $CM_ENV
#   bash tool/codemagic_ios_signing.sh --self-test             # offline decision-table tests (Linux/macOS)
#
# Environment groups (Codemagic app settings; values are NEVER printed):
#   samaha_public_client: SUPABASE_URL, SUPABASE_ANON_KEY (public only), SUPABASE_AUTH_REDIRECT_URL
#   samaha_apple_upload:  APP_STORE_CONNECT_KEY_ID, APP_STORE_CONNECT_ISSUER_ID,
#                         APP_STORE_CONNECT_APPLE_ID (numeric), APP_STORE_CONNECT_API_KEY (secure .p8 file)
#   samaha_ios_signing (exactly ONE mode):
#     api-auto:     CERTIFICATE_PRIVATE_KEY (secret PEM private key of Apple Distribution cert)
#     manual-files: CM_CERTIFICATE (base64 .p12) + CM_PROVISIONING_PROFILE (base64 .mobileprovision)
#                   [+ optional CM_CERTIFICATE_PASSWORD]
#
# Scope: keychain/profile preparation and build-number selection ONLY. Never submits
# anything to TestFlight Beta App Review or App Store Review. Bash 3.2 compatible.
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$APP_DIR"

DEFAULT_DEVELOPMENT_TEAM="CU9J745SUJ"
EXPECTED_BUNDLE_ID="com.samaha.legal"
EXPECTED_SUPABASE_URL="https://qqfzbecwhewswkyxgebu.supabase.co"
EXPECTED_REDIRECT_URL="com.samaha.legal://auth/callback"

ACTION=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --validate-env|--stage-api-key|--provision|--resolve-build-number|--self-test)
      [ -z "$ACTION" ] || { echo "Only one action may be supplied." >&2; exit 64; }
      ACTION="$1"; shift ;;
    -h|--help) sed -n '1,24p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 64 ;;
  esac
done
[ -n "$ACTION" ] || { sed -n '1,24p' "${BASH_SOURCE[0]}" >&2; exit 64; }

log()  { printf '\033[1;34m[Samaha CI signing]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[خطأ / ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Pure validators (no secret values in output).
# ---------------------------------------------------------------------------
is_valid_team_id() {
  case "${1:-}" in ''|*[!A-Z0-9]*) return 1 ;; esac
  [ "${#1}" -eq 10 ]
}

is_valid_key_id() {
  case "${1:-}" in ''|*[!A-Z0-9]*) return 1 ;; esac
  [ "${#1}" -eq 10 ]
}

is_valid_issuer_id() {
  printf '%s' "${1:-}" | grep -Eq '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
}

is_numeric_apple_id() {
  local value="${1:-}"
  case "$value" in ''|*[!0-9]*) return 1 ;; esac
  [ "${#value}" -ge 6 ] && [ "${#value}" -le 12 ] || return 1
  case "$value" in *[!0]*) return 0 ;; *) return 1 ;; esac
}

is_valid_short_version() {
  printf '%s' "${1:-}" | grep -Eq '^[0-9]+([.][0-9]+){0,2}$'
}

public_key_shape_ok() {
  # Fast CI guard only; `dart run tool/supabase_flutter.dart validate` remains
  # the authoritative JWT-claim / publishable-key validator before archiving.
  local key="${1:-}"
  case "$key" in
    ''|sb_secret_*|*service_role*|*PUBLIC*|*anon-key*|*your_*|*placeholder*) return 1 ;;
    sb_publishable_*)
      printf '%s' "$key" | grep -Eq '^sb_publishable_[A-Za-z0-9_-]{10,}$'
      return $? ;;
    *.*.*)
      case "$key" in *[!A-Za-z0-9._-]*) return 1 ;; esac
      return 0 ;;
    *) return 1 ;;
  esac
}

# $1 cert_private_key present (0/1), $2 cm_certificate present, $3 cm_profile present.
detect_signing_mode() {
  local has_key="${1:-0}" has_p12="${2:-0}" has_profile="${3:-0}"
  if [ "$has_key" = "1" ] && { [ "$has_p12" = "1" ] || [ "$has_profile" = "1" ]; }; then
    return 2 # ambiguous: both modes configured
  fi
  if [ "$has_p12" = "1" ] || [ "$has_profile" = "1" ]; then
    [ "$has_p12" = "1" ] && [ "$has_profile" = "1" ] || return 3 # incomplete pair
    printf 'manual-files\n'
    return 0
  fi
  if [ "$has_key" = "1" ]; then
    printf 'api-auto\n'
    return 0
  fi
  return 1 # missing
}

pem_file_shape_ok() {
  # $1 file, $2 allow_rsa (1 permits BEGIN RSA PRIVATE KEY for cert keys).
  # Reads header/footer lines only; never emits file contents.
  local file="${1:-}" allow_rsa="${2:-0}" first last
  [ -f "$file" ] && [ -s "$file" ] || return 1
  first="$(sed -n '1p' "$file" | tr -d '\r')"
  last="$(awk 'NF{line=$0} END{print line}' "$file" | tr -d '\r')"
  if [ "$first" = "-----BEGIN PRIVATE KEY-----" ] && [ "$last" = "-----END PRIVATE KEY-----" ]; then
    return 0
  fi
  if [ "$allow_rsa" = "1" ] && [ "$first" = "-----BEGIN RSA PRIVATE KEY-----" ] && [ "$last" = "-----END RSA PRIVATE KEY-----" ]; then
    return 0
  fi
  return 1
}

# Writes ONLY non-secret single-line scalars to Codemagic's $CM_ENV file.
write_cm_env_scalar() {
  local env_file="${1:-}" key="${2:-}" value="${3:-}"
  [ -n "$env_file" ] || return 0
  case "$key" in ''|*[!A-Z0-9_]*) return 1 ;; esac
  case "$key" in
    *PRIVATE_KEY*|*PASSWORD*|*SECRET*|*TOKEN*|*ANON_KEY|APP_STORE_CONNECT_API_KEY|CERTIFICATE_PRIVATE_KEY|CM_CERTIFICATE*|CM_PROVISIONING_PROFILE*) return 1 ;;
  esac
  case "$value" in
    *'
'*|*''*) return 1 ;;
  esac
  case "$value" in
    *'-----BEGIN '*|sb_secret_*|*service_role*) return 1 ;;
  esac
  printf '%s=%s\n' "$key" "$value" >> "$env_file"
}

normalize_uint() {
  local raw="${1:-}" stripped
  case "$raw" in ''|*[!0-9]*) return 1 ;; esac
  stripped="$(printf '%s' "$raw" | sed 's/^0*//')"
  printf '%s\n' "${stripped:-0}"
}

# $1 pubspec floor, $2 latest ASC build ('' or 0 when none), $3 requested ('' = auto).
compute_next_build_number() {
  local floor latest requested next req
  floor="$(normalize_uint "${1:-1}")" || return 1
  if [ -z "${2:-}" ]; then latest=0; else latest="$(normalize_uint "$2")" || return 1; fi
  next=$((latest + 1))
  if [ "$floor" -gt "$next" ]; then next="$floor"; fi
  if [ "$next" -lt 1 ]; then next=1; fi
  if [ -n "${3:-}" ]; then
    req="$(normalize_uint "$3")" || return 1
    [ "$req" -ge 1 ] || return 1
    [ "$req" -gt "$latest" ] || return 1 # never reuse an existing CFBundleVersion
    next="$req"
  fi
  printf '%s\n' "$next"
}

# $1 CM_TAG ('' on manual run), $2 marketing version, $3 build number.
tag_matches_version() {
  local tag="${1:-}" name="${2:-}" number="${3:-}" rest tag_name tag_num
  [ -n "$tag" ] || return 0
  case "$tag" in ios-v*) rest="${tag#ios-v}" ;; *) return 1 ;; esac
  is_valid_short_version "$name" || return 1
  case "$rest" in
    *+*) tag_name="${rest%%+*}"; tag_num="${rest#*+}" ;;
    *) tag_name="$rest"; tag_num="" ;;
  esac
  [ "$tag_name" = "$name" ] || return 1
  if [ -n "$tag_num" ]; then
    tag_num="$(normalize_uint "$tag_num")" || return 1
    [ "$tag_num" = "$number" ] || return 1
  fi
  return 0
}

read_pubspec_version() {
  # Prints "<marketing>\n<floor>"; reads pubspec.yaml without modifying it.
  python3 - "$APP_DIR/pubspec.yaml" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding='utf-8')
m = re.search(r'^version:\s*([0-9]+(?:\.[0-9]+){0,2})(?:\+([0-9]+))?\s*$', text, re.M)
if not m:
    sys.exit(1)
print(m.group(1))
print(int(m.group(2) or '1'))
PY
}

decode_base64_to_file() {
  # $1 base64 text, $2 destination (created 0600). Whitespace-wrapped base64 is
  # normalized first so GNU (-d) and BSD (-D) decoders behave identically.
  local encoded="${1:-}" dest="${2:-}"
  [ -n "$encoded" ] && [ -n "$dest" ] || return 1
  umask 077
  if ! printf '%s' "$encoded" | tr -d '[:space:]' | base64 -d > "$dest" 2>/dev/null; then
    if ! printf '%s' "$encoded" | tr -d '[:space:]' | base64 -D > "$dest" 2>/dev/null; then
      rm -f "$dest"
      return 1
    fi
  fi
  chmod 600 "$dest"
  [ -s "$dest" ]
}

bool_presence() { if [ -n "${1:-}" ]; then printf '1'; else printf '0'; fi; }

resolve_signing_mode_or_die() {
  local has_key has_p12 has_profile mode rc
  has_key="$(bool_presence "${CERTIFICATE_PRIVATE_KEY:-}")"
  has_p12="$(bool_presence "${CM_CERTIFICATE:-}")"
  has_profile="$(bool_presence "${CM_PROVISIONING_PROFILE:-}")"
  rc=0
  mode="$(detect_signing_mode "$has_key" "$has_p12" "$has_profile")" || rc=$?
  case "$rc" in
    0) printf '%s\n' "$mode" ;;
    2) die "مجموعة samaha_ios_signing تجمع بين CERTIFICATE_PRIVATE_KEY و CM_CERTIFICATE/CM_PROVISIONING_PROFILE. اختر وضعاً واحداً فقط." ;;
    3) die "الوضع اليدوي يتطلب CM_CERTIFICATE و CM_PROVISIONING_PROFILE معاً (base64)." ;;
    *) die "لا توجد مدخلات توقيع في samaha_ios_signing: اضبط CERTIFICATE_PRIVATE_KEY (سري) أو CM_CERTIFICATE + CM_PROVISIONING_PROFILE (base64)." ;;
  esac
}

validate_environment() {
  if [ -n "${SUPABASE_SERVICE_ROLE_KEY:-}" ] || [ -n "${SUPABASE_SECRET_KEY:-}" ]; then
    die "مفاتيح Supabase الخادمية ممنوعة في بيئة بناء iOS."
  fi
  # Per-item base64 DART_DEFINES are decoded and checked by ios/Scripts/pre_build_guard.sh;
  # here also reject accidental plaintext server-key assignments or raw PEM in DART_DEFINES.
  case "${DART_DEFINES:-}" in
    *SUPABASE_SERVICE_ROLE_KEY=*|*SUPABASE_SECRET_KEY=*|*'-----BEGIN '*)
      die "DART_DEFINES يحتوي مفتاحاً خادمياً أو مادة مفتاح خاص." ;;
  esac
  public_key_shape_ok "${SUPABASE_ANON_KEY:-}" || \
    die "SUPABASE_ANON_KEY يجب أن يكون مفتاحاً عاماً sb_publishable_... أو anon JWT صالح الشكل (بدون طباعة القيمة)."
  local supabase_url redirect_url team bundle key_id issuer apple_id p8_src
  supabase_url="${SUPABASE_URL:-$EXPECTED_SUPABASE_URL}"
  [ "${supabase_url%/}" = "$EXPECTED_SUPABASE_URL" ] || \
    die "SUPABASE_URL يجب أن يكون $EXPECTED_SUPABASE_URL في مسار إصدار Samaha."
  redirect_url="${SUPABASE_AUTH_REDIRECT_URL:-$EXPECTED_REDIRECT_URL}"
  [ "$redirect_url" = "$EXPECTED_REDIRECT_URL" ] || \
    die "SUPABASE_AUTH_REDIRECT_URL يجب أن يكون $EXPECTED_REDIRECT_URL لنسخة iOS."

  team="${DEVELOPMENT_TEAM:-$DEFAULT_DEVELOPMENT_TEAM}"
  is_valid_team_id "$team" || die "DEVELOPMENT_TEAM غير صالح (متوقع $DEFAULT_DEVELOPMENT_TEAM)."
  [ "$team" = "$DEFAULT_DEVELOPMENT_TEAM" ] || die "هذا المسار مقفل على فريق $DEFAULT_DEVELOPMENT_TEAM."
  bundle="${LEGAL_IOS_BUNDLE_ID:-$EXPECTED_BUNDLE_ID}"
  [ "$bundle" = "$EXPECTED_BUNDLE_ID" ] || die "LEGAL_IOS_BUNDLE_ID يجب أن يكون $EXPECTED_BUNDLE_ID."

  key_id="${APP_STORE_CONNECT_KEY_ID:-}"
  issuer="${APP_STORE_CONNECT_ISSUER_ID:-}"
  apple_id="${APP_STORE_CONNECT_APPLE_ID:-}"
  is_valid_key_id "$key_id" || die "APP_STORE_CONNECT_KEY_ID يجب أن يتكون من 10 أحرف/أرقام كبيرة."
  is_valid_issuer_id "$issuer" || die "APP_STORE_CONNECT_ISSUER_ID يجب أن يكون UUID صالحاً."
  is_numeric_apple_id "$apple_id" || die "APP_STORE_CONNECT_APPLE_ID يجب أن يكون Apple ID الرقمي (6–12 خانة) من App Information."

  p8_src="${APP_STORE_CONNECT_API_KEY_PATH:-${APP_STORE_CONNECT_API_KEY:-}}"
  pem_file_shape_ok "$p8_src" 0 || \
    die "ملف مفتاح App Store Connect (.p8) مفقود أو ليس PEM PKCS#8 (متغير ملف آمن APP_STORE_CONNECT_API_KEY)."

  local mode
  mode="$(resolve_signing_mode_or_die)"
  log "ENV_OK team=$team bundle=$bundle ascKeyId=$key_id signingMode=$mode (no secret values printed)"
}

staged_p8_path() {
  printf '%s/private_keys/AuthKey_%s.p8\n' "$HOME" "${APP_STORE_CONNECT_KEY_ID}"
}

stage_api_key() {
  local src dest
  src="${APP_STORE_CONNECT_API_KEY:-${APP_STORE_CONNECT_API_KEY_PATH:-}}"
  pem_file_shape_ok "$src" 0 || die "ملف APP_STORE_CONNECT_API_KEY (.p8) غير موجود أو غير صالح."
  dest="$(staged_p8_path)"
  umask 077
  mkdir -p "$HOME/private_keys"
  chmod 700 "$HOME/private_keys"
  if [ "$src" != "$dest" ]; then
    cp "$src" "$dest"
  fi
  chmod 600 "$dest"
  pem_file_shape_ok "$dest" 0 || die "فشل تجهيز ملف .p8 في ~/private_keys."
  export APP_STORE_CONNECT_API_KEY_PATH="$dest"
  write_cm_env_scalar "${CM_ENV:-}" APP_STORE_CONNECT_API_KEY_PATH "$dest" || die "تعذّر كتابة APP_STORE_CONNECT_API_KEY_PATH إلى CM_ENV."
  write_cm_env_scalar "${CM_ENV:-}" APP_STORE_CONNECT_KEY_IDENTIFIER "${APP_STORE_CONNECT_KEY_ID}" || die "تعذّر كتابة KEY_IDENTIFIER إلى CM_ENV."
  log "Staged AuthKey_${APP_STORE_CONNECT_KEY_ID}.p8 (0700 dir / 0600 file); path exported via CM_ENV."
}

asc_cli() {
  app-store-connect "$@" \
    --issuer-id "${APP_STORE_CONNECT_ISSUER_ID}" \
    --key-id "${APP_STORE_CONNECT_KEY_ID}" \
    --private-key "@file:$(staged_p8_path)"
}

inspect_mobileprovision() {
  # macOS only: verifies App Store profile for exact bundle/team, unexpired,
  # distribution entitlements (no device list, no get-task-allow, beta reports).
  local profile="$1" team="$2" bundle="$3" decoded
  decoded="$(mktemp "${TMPDIR:-/tmp}/samaha-profile.XXXXXX.plist")"
  chmod 600 "$decoded"
  security cms -D -i "$profile" -o "$decoded" >/dev/null 2>&1 || { rm -f "$decoded"; return 1; }
  python3 - "$decoded" "$team" "$bundle" <<'PY'
import datetime, plistlib, sys
path, team, bundle = sys.argv[1:4]
try:
    p = plistlib.load(open(path, 'rb'))
    ent = p.get('Entitlements') or {}
    exp = p.get('ExpirationDate')
    now = datetime.datetime.now(exp.tzinfo) if exp is not None and exp.tzinfo else datetime.datetime.now()
    assert team in (p.get('TeamIdentifier') or []), 'team mismatch'
    assert ent.get('application-identifier') == f'{team}.{bundle}', 'application-identifier mismatch'
    assert exp is not None and (exp - now).total_seconds() > 300, 'profile expired or expiring'
    assert not p.get('ProvisionedDevices'), 'not an App Store profile (device list present)'
    assert ent.get('get-task-allow') is False, 'development profile'
    assert ent.get('beta-reports-active') is True, 'missing beta-reports-active'
except Exception as exc:
    print(f'PROFILE_INVALID: {exc}', file=sys.stderr)
    sys.exit(1)
print(f'PROFILE_OK bundle={bundle} team={team} type=app-store')
PY
  local rc=$?
  rm -f "$decoded"
  return "$rc"
}

provision_signing() {
  [ "$(uname -s)" = "Darwin" ] || die "--provision يتطلب macOS (keychain / security / Codemagic CLI)."
  for cmd in keychain app-store-connect security python3; do
    command -v "$cmd" >/dev/null 2>&1 || die "الأداة '$cmd' غير موجودة في PATH على عامل Codemagic."
  done
  validate_environment
  stage_api_key
  local team bundle mode
  team="${DEVELOPMENT_TEAM:-$DEFAULT_DEVELOPMENT_TEAM}"
  bundle="${LEGAL_IOS_BUNDLE_ID:-$EXPECTED_BUNDLE_ID}"
  mode="$(resolve_signing_mode_or_die)"

  umask 077
  keychain initialize

  if [ "$mode" = "api-auto" ]; then
    local cert_key
    cert_key="$(mktemp "${TMPDIR:-/tmp}/samaha-cert-key.XXXXXX")"
    chmod 600 "$cert_key"
    trap 'rm -f "${cert_key:-}"' EXIT
    printf '%s\n' "$CERTIFICATE_PRIVATE_KEY" > "$cert_key"
    chmod 600 "$cert_key"
    pem_file_shape_ok "$cert_key" 1 || die "CERTIFICATE_PRIVATE_KEY ليس PEM RSA/PKCS#8 صالح الشكل."
    log "Fetching/creating IOS_APP_STORE signing files for $bundle via App Store Connect API..."
    asc_cli fetch-signing-files "$bundle" \
      --type IOS_APP_STORE \
      --create \
      --certificate-key "@file:$cert_key"
    rm -f "$cert_key"
    trap - EXIT
    keychain add-certificates
  else
    local certs_dir profiles_dir p12_path profile_path
    certs_dir="$HOME/Library/MobileDevice/Certificates"
    profiles_dir="$HOME/Library/MobileDevice/Provisioning Profiles"
    mkdir -p "$certs_dir" "$profiles_dir"
    chmod 700 "$certs_dir" "$profiles_dir"
    p12_path="$certs_dir/samaha_distribution.p12"
    profile_path="$profiles_dir/samaha_app_store.mobileprovision"
    decode_base64_to_file "$CM_CERTIFICATE" "$p12_path" || die "CM_CERTIFICATE ليس base64 صالحاً لملف .p12."
    decode_base64_to_file "$CM_PROVISIONING_PROFILE" "$profile_path" || die "CM_PROVISIONING_PROFILE ليس base64 صالحاً لملف .mobileprovision."
    inspect_mobileprovision "$profile_path" "$team" "$bundle" || die "بروفايل التوفير لا يطابق $bundle / $team أو ليس App Store profile صالحاً."
    if [ -n "${CM_CERTIFICATE_PASSWORD:-}" ]; then
      keychain add-certificates --certificate "$p12_path" --certificate-password @env:CM_CERTIFICATE_PASSWORD
    else
      keychain add-certificates --certificate "$p12_path"
    fi
  fi
  log "Keychain & signing files ready (mode=$mode). Runner.xcodeproj is bound in build_ios_archive.sh --ci-use-profiles."
}

resolve_build_number() {
  validate_environment
  local p8 dest pubspec pub_name pub_floor name latest_file rc latest next
  p8="${APP_STORE_CONNECT_API_KEY_PATH:-${APP_STORE_CONNECT_API_KEY:-}}"
  dest="$(staged_p8_path)"
  if [ -f "$dest" ] && pem_file_shape_ok "$dest" 0; then
    p8="$dest"
  else
    stage_api_key
    p8="$dest"
  fi
  command -v app-store-connect >/dev/null 2>&1 || die "أداة app-store-connect (Codemagic CLI) غير موجودة."
  app-store-connect get-latest-build-number --help 2>&1 | grep -q -- '--all-versions' || \
    die "إصدار codemagic-cli-tools قديم ولا يدعم get-latest-build-number --all-versions؛ حدّث صورة Xcode على Codemagic."

  pubspec="$(read_pubspec_version)" || die "تعذّر قراءة version: من pubspec.yaml."
  pub_name="$(printf '%s\n' "$pubspec" | sed -n '1p')"
  pub_floor="$(printf '%s\n' "$pubspec" | sed -n '2p')"
  name="${IOS_BUILD_NAME:-$pub_name}"
  is_valid_short_version "$name" || die "IOS_BUILD_NAME غير صالح: متوقع Major[.Minor[.Patch]] رقمي."

  latest_file="$(mktemp "${TMPDIR:-/tmp}/samaha-asc-build.XXXXXX")"
  chmod 600 "$latest_file"
  set +e
  app-store-connect get-latest-build-number "${APP_STORE_CONNECT_APPLE_ID}" \
    --all-versions --platform IOS \
    --issuer-id "${APP_STORE_CONNECT_ISSUER_ID}" \
    --key-id "${APP_STORE_CONNECT_KEY_ID}" \
    --private-key "@file:$p8" > "$latest_file"
  rc=$?
  set -e
  if [ "$rc" -ne 0 ]; then
    rm -f "$latest_file"
    die "فشل الاستعلام عن آخر رقم بناء من App Store Connect (rc=$rc). تحقق من API key ودور App Manager ومن Apple ID الرقمي؛ لن يُفترض رقم 1 عند خطأ الاتصال."
  fi
  latest="$(tr -d '[:space:]' < "$latest_file")"
  rm -f "$latest_file"
  if [ -n "$latest" ]; then
    case "$latest" in *[!0-9]*) die "App Store Connect أعاد رقم بناء غير صحيح الصيغة؛ اضبط IOS_BUILD_NUMBER يدوياً بقيمة أعلى بعد المراجعة." ;; esac
  fi

  next="$(compute_next_build_number "$pub_floor" "$latest" "${IOS_BUILD_NUMBER:-}")" || \
    die "IOS_BUILD_NUMBER المطلوب يجب أن يكون عدداً صحيحاً أكبر من آخر بناء على App Store Connect (وألا يُعاد استخدام CFBundleVersion)."
  tag_matches_version "${CM_TAG:-}" "$name" "$next" || \
    die "الوسم '${CM_TAG:-}' لا يطابق الإصدار $name+$next (الصيغة: ios-v<name>[+<build>])."

  export IOS_BUILD_NAME="$name" IOS_BUILD_NUMBER="$next"
  write_cm_env_scalar "${CM_ENV:-}" IOS_BUILD_NAME "$name" || die "تعذّر كتابة IOS_BUILD_NAME إلى CM_ENV."
  write_cm_env_scalar "${CM_ENV:-}" IOS_BUILD_NUMBER "$next" || die "تعذّر كتابة IOS_BUILD_NUMBER إلى CM_ENV."
  write_cm_env_scalar "${CM_ENV:-}" LATEST_ASC_BUILD_NUMBER "${latest:-0}" || die "تعذّر كتابة LATEST_ASC_BUILD_NUMBER إلى CM_ENV."
  log "BUILD_VERSION_OK name=$name number=$next latestAsc=${latest:-none} pubspecFloor=$pub_floor tag=${CM_TAG:-manual}"
}

if [ "$ACTION" = "--self-test" ]; then
  SELF_FAILED=0
  SELF_TOTAL=0
  assert_true() {
    SELF_TOTAL=$((SELF_TOTAL + 1))
    if "$@"; then :; else echo "FAIL expected true: $*" >&2; SELF_FAILED=$((SELF_FAILED + 1)); fi
  }
  assert_false() {
    SELF_TOTAL=$((SELF_TOTAL + 1))
    if "$@"; then echo "FAIL expected false: $*" >&2; SELF_FAILED=$((SELF_FAILED + 1)); else :; fi
  }

  assert_true public_key_shape_ok "sb_publishable_abcdefghijkl"
  assert_true public_key_shape_ok "eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.c2ln"
  assert_false public_key_shape_ok "sb_secret_abcdefghijkl"
  assert_false public_key_shape_ok "sb_publishable_short"
  assert_false public_key_shape_ok "PUBLIC-anon-key-placeholder"
  assert_false public_key_shape_ok ""

  assert_true test "$(detect_signing_mode 1 0 0)" = "api-auto"
  assert_true test "$(detect_signing_mode 0 1 1)" = "manual-files"
  assert_false detect_signing_mode 0 0 0
  assert_false detect_signing_mode 1 1 0
  assert_false detect_signing_mode 0 1 0
  assert_false detect_signing_mode 0 0 1

  assert_true test "$(compute_next_build_number 1 '' '')" = "1"
  assert_true test "$(compute_next_build_number 1 0 '')" = "1"
  assert_true test "$(compute_next_build_number 1 7 '')" = "8"
  assert_true test "$(compute_next_build_number 4 1 '')" = "4"
  assert_true test "$(compute_next_build_number 1 07 '')" = "8"
  assert_true test "$(compute_next_build_number 1 7 9)" = "9"
  assert_false compute_next_build_number 1 7 7
  assert_false compute_next_build_number 1 7 6
  assert_false compute_next_build_number 1 7 0
  assert_false compute_next_build_number 1 7 abc
  assert_false compute_next_build_number 1 '7;id' ''

  assert_true tag_matches_version "" "1.0.0" "2"
  assert_true tag_matches_version "ios-v1.0.0" "1.0.0" "2"
  assert_true tag_matches_version "ios-v1.0.0+2" "1.0.0" "2"
  assert_false tag_matches_version "ios-v1.0.1" "1.0.0" "2"
  assert_false tag_matches_version "ios-v1.0.0+1" "1.0.0" "2"
  assert_false tag_matches_version "main" "1.0.0" "2"

  SELF_TMP="$(mktemp -d "${TMPDIR:-/tmp}/samaha-ci-signing-selftest.XXXXXX")"
  trap 'rm -rf "$SELF_TMP"' EXIT
  chmod 700 "$SELF_TMP"
  printf -- '-----BEGIN PRIVATE KEY-----\nZmFrZS1ub25zZWNyZXQ=\n-----END PRIVATE KEY-----\n' > "$SELF_TMP/good.p8"
  printf -- '-----BEGIN RSA PRIVATE KEY-----\nZmFrZQ==\n-----END RSA PRIVATE KEY-----\n' > "$SELF_TMP/rsa.pem"
  printf 'not a key\n' > "$SELF_TMP/bad.p8"
  : > "$SELF_TMP/empty.p8"
  assert_true pem_file_shape_ok "$SELF_TMP/good.p8" 0
  assert_false pem_file_shape_ok "$SELF_TMP/rsa.pem" 0
  assert_true pem_file_shape_ok "$SELF_TMP/rsa.pem" 1
  assert_false pem_file_shape_ok "$SELF_TMP/bad.p8" 0
  assert_false pem_file_shape_ok "$SELF_TMP/empty.p8" 0
  assert_false pem_file_shape_ok "$SELF_TMP/missing.p8" 0

  : > "$SELF_TMP/cm.env"
  assert_true write_cm_env_scalar "$SELF_TMP/cm.env" IOS_BUILD_NUMBER 8
  assert_true write_cm_env_scalar "$SELF_TMP/cm.env" APP_STORE_CONNECT_API_KEY_PATH "/Users/builder/private_keys/AuthKey_ABCD1234EF.p8"
  assert_false write_cm_env_scalar "$SELF_TMP/cm.env" CERTIFICATE_PRIVATE_KEY "redacted"
  assert_false write_cm_env_scalar "$SELF_TMP/cm.env" CM_CERTIFICATE_PASSWORD "redacted"
  assert_false write_cm_env_scalar "$SELF_TMP/cm.env" SUPABASE_ANON_KEY "sb_publishable_abcdefghijkl"
  assert_false write_cm_env_scalar "$SELF_TMP/cm.env" BAD_KEY $'line1\nline2'
  assert_false write_cm_env_scalar "$SELF_TMP/cm.env" BAD_KEY "$(printf 'line1\rline2')"
  assert_false write_cm_env_scalar "$SELF_TMP/cm.env" APP_STORE_CONNECT_API_KEY "redacted"
  assert_true test "$(wc -l < "$SELF_TMP/cm.env" | tr -d ' ')" = "2"
  assert_false grep -q "redacted\|sb_publishable_" "$SELF_TMP/cm.env"

  decode_base64_to_file "$(printf 'samaha-bytes' | base64)" "$SELF_TMP/decoded.bin"
  assert_true test "$(cat "$SELF_TMP/decoded.bin")" = "samaha-bytes"
  assert_false decode_base64_to_file '!!!not-base64!!!' "$SELF_TMP/bad.bin"

  pubspec_v="$(read_pubspec_version)"
  assert_true is_valid_short_version "$(printf '%s\n' "$pubspec_v" | sed -n '1p')"
  assert_true test "$(printf '%s\n' "$pubspec_v" | sed -n '2p')" -ge 1

  rm -rf "$SELF_TMP"
  trap - EXIT
  if [ "$SELF_FAILED" -ne 0 ]; then
    echo "CI_SIGNING_SELF_TEST FAILED: $SELF_FAILED / $SELF_TOTAL assertions failed" >&2
    exit 1
  fi
  echo "CI_SIGNING_SELF_TEST PASS: $SELF_TOTAL/$SELF_TOTAL assertions"
  exit 0
fi

case "$ACTION" in
  --validate-env) validate_environment ;;
  --stage-api-key) validate_environment; stage_api_key ;;
  --provision) provision_signing ;;
  --resolve-build-number) resolve_build_number ;;
esac
