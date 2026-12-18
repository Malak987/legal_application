#!/usr/bin/env bash
# Samaha Legal — one-command iOS App Store archive & export (run on your Mac).
#
# Usage:
#   cd legal_app
#   cp supabase.local.example.json supabase.local.json   # paste PUBLIC publishable/anon key once
#   bash tool/build_ios_archive.sh                       # preflight + archive + .ipa + open Organizer
#   bash tool/build_ios_archive.sh --upload --apple-id 1234567890   # validate + upload to TestFlight/ASC
#   bash tool/build_ios_archive.sh --release-track internal-testflight --ci-use-profiles \
#     --export-options-plist "$HOME/samaha_export/ExportOptions.plist" \
#     --upload --apple-id 1234567890   # Codemagic CI: manual profile + internal-only TestFlight
#   bash tool/build_ios_archive.sh --skip-remote-checks  # local pre-backend compile only (NEVER with --upload)
#   bash tool/build_ios_archive.sh --self-test           # Linux/macOS offline decision-table unit tests
#
# Release tracks:
#   store-candidate (default)   full live gates: delete-my-account JWT + public Hosting legal URLs
#                               + published Samaha directory manifest when enabled; repo ExportOptions.plist (automatic).
#   --without-editorial-directory   disables the separate editorial feature in the actual binary;
#                                   its manifest check is not applicable, all other gates remain.
#   internal-testflight         keeps ALL security/quality gates (public key only, delete-my-account JWT
#                               fail-closed, generated LegalContent pages, analyze/test, icons, Distribution
#                               cert + App Store profile); records D-06 Hosting URLs and unpublished D-05
#                               directory as EXTERNAL_RELEASE_BLOCKERs, and REQUIRES
#                               testFlightInternalTestingOnly=true so Apple bars external/App Store use.
#
# Optional environment variables:
#   SUPABASE_ANON_KEY / SUPABASE_URL      overrides supabase.local.json (PUBLIC key only)
#   IOS_BUILD_NAME / IOS_BUILD_NUMBER     e.g. 1.0.0 / 2 (increment build number on every upload)
#   DEVELOPMENT_TEAM                      Apple Team ID (default: CU9J745SUJ); written to git-ignored
#                                         ios/Flutter/SamahaSigning.xcconfig (600), included LAST by
#                                         Debug/Release.xcconfig after Pods + Generated.xcconfig, and
#                                         must match teamID in the effective ExportOptions.plist.
#   PRIVACY_POLICY_URL / TERMS_URL        override public policy URLs checked in preflight
#   APP_STORE_CONNECT_KEY_ID              App Store Connect API Key ID (10 chars, for --upload)
#   APP_STORE_CONNECT_ISSUER_ID           App Store Connect Issuer ID (UUID, for --upload)
#   APP_STORE_CONNECT_APPLE_ID            NUMERIC App Apple ID from App Information (for --upload)
#   APP_STORE_CONNECT_API_KEY_PATH        path to AuthKey_<KEY_ID>.p8 (default: ~/private_keys/AuthKey_<KEY_ID>.p8)
#   APP_STORE_CONNECT_ASC_PUBLIC_ID       optional provider public ID for multi-provider accounts (altool)
#
# Scope: TestFlight / App Store Connect validation & upload ONLY. Never submits
# a build for TestFlight Beta Review or App Store Review automatically.
# Keeps Bash 3.2 compatibility for stock macOS /bin/bash.
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# A standalone checkout keeps legal pages inside the app repository. The older
# monorepo keeps them beside legal_app/ and admin_panel/.
if [ ! -d "$APP_DIR/legal_pages" ] && [ -d "$APP_DIR/../admin_panel" ]; then
  REPO_ROOT="$(cd "$APP_DIR/.." && pwd)"
else
  REPO_ROOT="$APP_DIR"
fi
cd "$APP_DIR"

PINNED_FLUTTER_VERSION="3.47.2"
DEFAULT_DEVELOPMENT_TEAM="CU9J745SUJ"
MIN_IPHONEOS_SDK_MAJOR=26

UPLOAD=0
SKIP_REMOTE=0
SELF_TEST=0
CI_USE_PROFILES=0
RELEASE_TRACK="store-candidate"
EDITORIAL_DIRECTORY_ENABLED=1
CLI_APPLE_ID=""
CLI_EXPORT_OPTIONS=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --upload) UPLOAD=1; shift ;;
    --apple-id)
      [ "$#" -ge 2 ] || { echo "--apple-id requires a numeric App Store Connect Apple ID" >&2; exit 64; }
      CLI_APPLE_ID="$2"; shift 2 ;;
    --apple-id=*) CLI_APPLE_ID="${1#--apple-id=}"; shift ;;
    --release-track)
      [ "$#" -ge 2 ] || { echo "--release-track requires store-candidate|internal-testflight" >&2; exit 64; }
      RELEASE_TRACK="$2"; shift 2 ;;
    --release-track=*) RELEASE_TRACK="${1#--release-track=}"; shift ;;
    --export-options-plist)
      [ "$#" -ge 2 ] || { echo "--export-options-plist requires a path" >&2; exit 64; }
      CLI_EXPORT_OPTIONS="$2"; shift 2 ;;
    --export-options-plist=*) CLI_EXPORT_OPTIONS="${1#--export-options-plist=}"; shift ;;
    --without-editorial-directory) EDITORIAL_DIRECTORY_ENABLED=0; shift ;;
    --ci-use-profiles) CI_USE_PROFILES=1; shift ;;
    --skip-remote-checks) SKIP_REMOTE=1; shift ;;
    --self-test) SELF_TEST=1; shift ;;
    -h|--help) sed -n '1,40p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 64 ;;
  esac
done

log()  { printf '\033[1;34m[Samaha iOS]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[تحذير / WARNING]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[خطأ / ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Pure input validators (tested offline on Linux/macOS via --self-test).
# ---------------------------------------------------------------------------
is_valid_team_id() {
  case "${1:-}" in ''|*[!A-Z0-9]*) return 1 ;; esac
  [ "${#1}" -eq 10 ]
}

is_numeric_apple_id() {
  local value="${1:-}"
  case "$value" in ''|*[!0-9]*) return 1 ;; esac
  [ "${#value}" -ge 6 ] && [ "${#value}" -le 12 ] || return 1
  # Reject all-zero placeholders such as 0000000000.
  case "$value" in *[!0]*) return 0 ;; *) return 1 ;; esac
}

is_valid_key_id() {
  case "${1:-}" in ''|*[!A-Z0-9]*) return 1 ;; esac
  [ "${#1}" -eq 10 ]
}

is_valid_issuer_id() {
  printf '%s' "${1:-}" | grep -Eq '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
}

is_min_sdk_ok() {
  local major="${1:-}"
  case "$major" in ''|*[!0-9]*) return 1 ;; esac
  [ "$major" -ge "$MIN_IPHONEOS_SDK_MAJOR" ]
}

is_valid_release_track() {
  case "${1:-}" in store-candidate|internal-testflight) return 0 ;; *) return 1 ;; esac
}

is_valid_short_version() {
  printf '%s' "${1:-}" | grep -Eq '^[0-9]+([.][0-9]+){0,2}$'
}

is_valid_bundle_version() {
  local value="${1:-}"
  printf '%s' "$value" | grep -Eq '^[0-9]+([.][0-9]+){0,2}$' || return 1
  case "$value" in *[!0.]*) return 0 ;; *) return 1 ;; esac
}

upload_flag_combo_ok() {
  # $1 UPLOAD, $2 SKIP_REMOTE: --skip-remote-checks is NEVER valid with --upload.
  ! { [ "${1:-0}" = "1" ] && [ "${2:-0}" = "1" ]; }
}

check_bundled_legal_pages() {
  # $1 repo root containing legal_pages/{privacy,terms}.html generated from LegalContent.
  # Structural check for internal-testflight preflight; `generate_legal_pages.dart --check`
  # additionally enforces word-for-word parity with the in-app legal reader.
  local repo="${1:-}" pair slug title file
  for pair in "privacy|Privacy Policy" "terms|Terms of Service"; do
    slug="${pair%%|*}"
    title="${pair#*|}"
    file="$repo/legal_pages/${slug}.html"
    [ -f "$file" ] || { printf '[خطأ] الصفحة القانونية المولّدة مفقودة: %s\n' "$file" >&2; return 1; }
    [ "$(wc -c < "$file" | tr -d ' ')" -gt 4000 ] || { printf '[خطأ] الصفحة القانونية أقصر من الحد الأدنى: %s\n' "$slug" >&2; return 1; }
    grep -qF 'Generated by legal_app/tool/generate_legal_pages.dart from LegalContent.' "$file" || return 1
    grep -qF "<title>${title} | Samaha Legal</title>" "$file" || return 1
    grep -qF 'data-lang="en"' "$file" || return 1
    grep -qF 'data-lang="ar"' "$file" || return 1
    grep -qF 'سماحة' "$file" || return 1
  done
  log "Bundled/generated bilingual legal pages verified (LegalContent-derived privacy + terms)."
  return 0
}

validate_export_options_plist() {
  # $1 plist path, $2 expected team, $3 bundle id, $4 track, $5 mode (repo-automatic|ci-manual),
  # $6 normalize (1 = normalize Codemagic use-profiles output in place for Xcode 16+/26).
  # Fails closed on wrong team, empty manual provisioningProfiles (Codemagic's use-profiles
  # only warns when no profile matches!), wrong signing style, version auto-management, or
  # an internal-testflight export without testFlightInternalTestingOnly=true.
  python3 - "${1:-}" "${2:-}" "${3:-com.samaha.legal}" "${4:-store-candidate}" "${5:-repo-automatic}" "${6:-0}" <<'PY'
import os, pathlib, plistlib, sys
path_s, team, bundle, track, mode, normalize = sys.argv[1:7]
normalize = normalize == '1'
p = pathlib.Path(path_s)
try:
    if not p.is_file():
        raise ValueError('export options plist missing')
    d = plistlib.loads(p.read_bytes())
    if not isinstance(d, dict):
        raise ValueError('root must be a dict')
    if track not in ('store-candidate', 'internal-testflight'):
        raise ValueError('invalid release track')
    if mode not in ('repo-automatic', 'ci-manual'):
        raise ValueError('invalid export validation mode')

    if normalize:
        if d.get('method') not in ('app-store', 'app-store-connect'):
            raise ValueError(f"unsupported export method: {d.get('method')!r}")
        d['method'] = 'app-store-connect'
        d['destination'] = 'export'
        d['manageAppVersionAndBuildNumber'] = False
        d['uploadBitcode'] = False
        d['compileBitcode'] = False
        d['uploadSymbols'] = True
        d['stripSwiftSymbols'] = True
        if track == 'internal-testflight':
            d['testFlightInternalTestingOnly'] = True

    if d.get('teamID') != team or not team:
        raise ValueError(f"teamID {d.get('teamID')!r} != expected team")
    if d.get('method') != 'app-store-connect':
        raise ValueError(f"method must be app-store-connect (got {d.get('method')!r})")
    if d.get('manageAppVersionAndBuildNumber') is not False:
        raise ValueError('manageAppVersionAndBuildNumber must be false')
    if mode == 'repo-automatic':
        if d.get('signingStyle') != 'automatic':
            raise ValueError('repo ExportOptions.plist must use automatic signing')
        profile_bound = False
    else:
        if d.get('signingStyle') != 'manual':
            raise ValueError('CI manual export must use signingStyle=manual')
        profiles = d.get('provisioningProfiles')
        if not isinstance(profiles, dict) or not isinstance(profiles.get(bundle), str) or not profiles[bundle].strip():
            raise ValueError(f'no provisioning profile bound to {bundle} (empty provisioningProfiles)')
        profile_bound = True
    if track == 'internal-testflight' and d.get('testFlightInternalTestingOnly') is not True:
        raise ValueError('internal-testflight requires testFlightInternalTestingOnly=true')

    if normalize:
        fd = os.open(str(p), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, 'wb') as fh:
            plistlib.dump(d, fh, sort_keys=False)
        os.chmod(p, 0o600)
    internal_only = d.get('testFlightInternalTestingOnly') is True
    print(
        f'EXPORT_OPTIONS_OK mode={mode} method=app-store-connect '
        f'signingStyle={d.get("signingStyle")} teamID={team} '
        f'profileBound={str(profile_bound).lower()} internalOnly={str(internal_only).lower()}'
    )
except Exception as exc:
    print(f'EXPORT_OPTIONS_INVALID: {exc}', file=sys.stderr)
    sys.exit(1)
PY
}

verify_pbxproj_manual_release() {
  # $1 project.pbxproj, $2 validated manual export plist, $3 team, $4 bundle id.
  # Guards against "Runner is automatically signed, but profile was manually specified".
  python3 - "${1:-}" "${2:-}" "${3:-}" "${4:-com.samaha.legal}" <<'PY'
import pathlib, plistlib, re, sys
pbx_path, plist_path, team, bundle = sys.argv[1:5]
try:
    opts = plistlib.loads(pathlib.Path(plist_path).read_bytes())
    profile_name = opts['provisioningProfiles'][bundle]
    text = pathlib.Path(pbx_path).read_text(encoding='utf-8')
    marker = '97C147071CF9000F007C117D /* Release */ = {'
    start = text.index(marker)
    block = text[start:text.index('\n\t\t};', start)]
    if 'CODE_SIGN_STYLE = Manual;' not in block:
        raise ValueError('Runner Release CODE_SIGN_STYLE is not Manual after use-profiles')
    m = re.search(r'PROVISIONING_PROFILE_SPECIFIER = ("(?:[^"\\]|\\.)*"|[^;]+);', block)
    if not m:
        raise ValueError('Runner Release PROVISIONING_PROFILE_SPECIFIER missing')
    raw = m.group(1).strip()
    actual = raw[1:-1].replace('\\"', '"') if raw.startswith('"') else raw
    if actual != profile_name:
        raise ValueError('Runner Release profile specifier does not match export plist')
    if f'DEVELOPMENT_TEAM = {team};' not in block:
        raise ValueError('Runner Release DEVELOPMENT_TEAM mismatch')
except Exception as exc:
    print(f'PBXPROJ_SIGNING_INVALID: {exc}', file=sys.stderr)
    sys.exit(1)
print('PBXPROJ_SIGNING_OK target=Runner config=Release style=Manual profileMatch=yes')
PY
}

run_ci_use_profiles() {
  # $1 output export plist (outside tracked ios/ExportOptions.plist), $2 track, $3 team.
  local out_plist="$1" track="$2" team="$3" custom_json
  command -v xcode-project >/dev/null 2>&1 || { echo "أداة xcode-project (Codemagic CLI) غير موجودة." >&2; return 1; }
  [ "$out_plist" != "$APP_DIR/ios/ExportOptions.plist" ] || { echo "لا يجوز الكتابة فوق ios/ExportOptions.plist المُتتبَّع؛ استخدم مساراً مؤقتاً." >&2; return 1; }
  mkdir -p "$(dirname "$out_plist")"
  chmod 700 "$(dirname "$out_plist")"
  custom_json='{"manageAppVersionAndBuildNumber":false,"uploadBitcode":false,"uploadSymbols":true,"stripSwiftSymbols":true,"compileBitcode":false'
  if [ "$track" = "internal-testflight" ]; then
    custom_json="${custom_json},\"testFlightInternalTestingOnly\":true}"
  else
    custom_json="${custom_json}}"
  fi
  xcode-project use-profiles \
    --project "$APP_DIR/ios/Runner.xcodeproj" \
    --export-options-plist "$out_plist" \
    --custom-export-options "$custom_json" || return 1
  validate_export_options_plist "$out_plist" "$team" "com.samaha.legal" "$track" ci-manual 1 || return 1
  verify_pbxproj_manual_release "$APP_DIR/ios/Runner.xcodeproj/project.pbxproj" "$out_plist" "$team" "com.samaha.legal" || return 1
}

signing_xcconfig_body() {
  # Emits ONLY the override assignments: Generated.xcconfig is already included
  # by Debug/Release.xcconfig before SamahaSigning.xcconfig (no duplicate include).
  local team="${1:-}"
  is_valid_team_id "$team" || return 1
  printf '// Generated locally by tool/build_ios_archive.sh (git-ignored, mode 600).\n'
  printf '// Included LAST by Debug/Release.xcconfig after Pods and Generated.xcconfig.\n'
  printf 'DEVELOPMENT_TEAM = %s\n' "$team"
}

xcconfig_include_chain_ok() {
  # $1 xcconfig file, $2 flavor (debug|release).
  # Active lines (ignoring blank lines and // comments) must be exactly:
  #   1. optional CocoaPods xcconfig for this flavor (pre-existing user include)
  #   2. #include "Generated.xcconfig"
  #   3. #include? "SamahaSigning.xcconfig"   (optional so clean clones still open)
  local file="$1" flavor="$2" line trimmed step=0
  [ -f "$file" ] || return 1
  while IFS= read -r line || [ -n "$line" ]; do
    trimmed="$(printf '%s\n' "$line" | sed -e 's|//.*$||' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
    [ -n "$trimmed" ] || continue
    case "$step:$trimmed" in
      "0:#include? \"Pods/Target Support Files/Pods-Runner/Pods-Runner.${flavor}.xcconfig\"") step=1 ;;
      '1:#include "Generated.xcconfig"') step=2 ;;
      '2:#include? "SamahaSigning.xcconfig"') step=3 ;;
      *) return 1 ;;
    esac
  done < "$file"
  [ "$step" -eq 3 ]
}

signed_team_matches() {
  # Empty/missing TeamIdentifier is NEVER accepted as a match.
  local actual="${1:-}" expected="${2:-}"
  is_valid_team_id "$expected" || return 1
  [ -n "$actual" ] && [ "$actual" = "$expected" ]
}

signing_identity_is_distribution() {
  local identity="${1:-}"
  case "$identity" in
    *Distribution*) return 0 ;;
    *) return 1 ;;
  esac
}

find_single_ipa() {
  # Deterministic export check: exactly ONE regular *.ipa file; never `ls | head -1`.
  local dir="${1:-}" count=0 found="" candidate
  [ -d "$dir" ] || return 1
  for candidate in "$dir"/*.ipa; do
    [ -f "$candidate" ] || continue
    count=$((count + 1))
    found="$candidate"
  done
  [ "$count" -eq 1 ] || return 1
  printf '%s\n' "$found"
}

signing_body_has_no_include() {
  ! signing_xcconfig_body "$1" | grep -q '#include'
}

signing_body_has_team() {
  signing_xcconfig_body "$1" | grep -qx "DEVELOPMENT_TEAM = $1"
}

file_sha256() {
  if command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print $1}'
  else
    sha256sum "$1" | awk '{print $1}'
  fi
}

# ---------------------------------------------------------------------------
# Remote preflight: prevents archiving an app whose account-deletion endpoint
# returns 404, whose Samaha public directory has no published release, or whose
# App Store privacy/terms URLs silently serve the SPA index.html.
# Injectable wrappers make this logic testable on any OS via --self-test.
# ---------------------------------------------------------------------------
http_status() {
  # $1 method, $2 url
  curl -sS -o /dev/null -m 15 -w '%{http_code}' -X "$1" "$2" 2>/dev/null || echo "000"
}

http_body() {
  curl -sSL -m 15 "$1" 2>/dev/null || true
}

# Public directory manifest RPC: anon key ONLY, never an Authorization header.
directory_manifest_response() {
  # $1 supabase_url, $2 public anon key -> prints "<http_code>\n<body>"
  local url="${1%/}/rest/v1/rpc/rpc_samaha_directory_manifest"
  local body_file code
  body_file="$(mktemp "${TMPDIR:-/tmp}/samaha-manifest.XXXXXX")"
  code="$(curl -sS -o "$body_file" -m 15 -w '%{http_code}' -X POST "$url" \
    -H "apikey: $2" -H 'Accept: application/json' -H 'Content-Type: application/json' \
    --data '{"p_dataset_id":null}' 2>/dev/null || echo "000")"
  printf '%s\n' "$code"
  cat "$body_file"
  rm -f "$body_file"
}

read_local_define() {
  # $1 key name; env wins, then supabase.local.json, then $2 fallback.
  local key="$1" fallback="${2:-}" val=""
  val="$(printenv "$key" 2>/dev/null || true)"
  if [ -z "$val" ] && [ -f "supabase.local.json" ]; then
    val="$(python3 -c 'import json,sys; d=json.load(open("supabase.local.json")); print(str(d.get(sys.argv[1], "")).strip())' "$key" 2>/dev/null || true)"
  fi
  printf '%s' "${val:-$fallback}"
}

check_directory_manifest() {
  # Return codes: 0 = published & valid; 2 = legitimately not yet published / RPC
  # pending backend migration (EXTERNAL_RELEASE_BLOCKER in internal-testflight);
  # 1 = transport failure or contract violation (FATAL in every track).
  local supabase_url="$1" anon_key="$2" response code body
  response="$(directory_manifest_response "$supabase_url" "$anon_key")"
  code="$(printf '%s\n' "$response" | sed -n '1p')"
  body="$(printf '%s\n' "$response" | tail -n +2)"
  if [ "$code" != "200" ]; then
    if printf '%s' "$body" | grep -q 'SAMAHA_DIRECTORY_UNPUBLISHED'; then
      printf '[DIRECTORY_D05_PENDING] دليل سماحة العام غير منشور بعد (SAMAHA_DIRECTORY_UNPUBLISHED). انشر إصداراً مُراجعاً من لوحة التحكم → Samaha Directory قبل التوزيع الخارجي / App Store.\n' >&2
      return 2
    elif printf '%s' "$body" | grep -Eq 'PGRST202|42883'; then
      printf '[DIRECTORY_D05_PENDING] دالة rpc_samaha_directory_manifest غير موجودة بعد على PROD (HTTP %s). تُطبَّق مع migration 20261207120000_samaha_directory.sql بعد بوابة الاستعادة وموافقة المالك.\n' "$code" >&2
      return 2
    else
      printf '\033[1;31m[خطأ]\033[0m تعذّر قراءة إصدار دليل سماحة العام (HTTP %s). تأكد من الاتصال والمفتاح العام؛ لا يُتجاوز خطأ النقل.\n' "$code" >&2
      return 1
    fi
  fi
  if ! printf '%s' "$body" | python3 -c '
import json, re, sys
try:
    doc = json.load(sys.stdin)
except Exception:
    sys.exit(1)
if not isinstance(doc, dict):
    sys.exit(1)
dataset = doc.get("dataset_id")
sha = str(doc.get("content_sha256") or "")
counts = doc.get("counts")
if not isinstance(dataset, str) or not dataset.strip():
    sys.exit(1)
if not re.fullmatch(r"[0-9a-f]{64}", sha.lower()):
    sys.exit(1)
if not isinstance(counts, dict):
    sys.exit(1)
'; then
    printf '\033[1;31m[خطأ]\033[0m استجابة دليل سماحة ناقصة (dataset_id / content_sha256 / counts غير صالحة).\n' >&2
    return 1
  fi
  log "Samaha public directory has an active release with a valid 64-hex content SHA-256."
  return 0
}

check_delete_account_endpoint() {
  # Security gate — identical and FAIL-CLOSED in every track.
  local supabase_url="$1" fn code
  for fn in delete-my-account; do
    code="$(http_status POST "${supabase_url%/}/functions/v1/$fn")"
    case "$code" in
      401|403)
        log "Edge Function '$fn' is deployed and rejects unauthenticated calls ($code)."
        ;;
      404)
        printf '\033[1;31m[خطأ]\033[0m Edge Function "%s" غير منشورة على Supabase (HTTP 404).\n' "$fn" >&2
        echo "  انشرها أولاً: supabase functions deploy $fn --project-ref <PROJECT_REF>" >&2
        return 1
        ;;
      200)
        # An unauthenticated POST must never succeed; verify_jwt may be disabled!
        printf '\033[1;31m[خطأ]\033[0m Edge Function "%s" ردّت 200 بدون JWT! فعّل verify_jwt = true قبل النشر.\n' "$fn" >&2
        return 1
        ;;
      *)
        printf '\033[1;31m[خطأ]\033[0m تعذّر التأكد من حماية Edge Function "%s" (HTTP %s). بوابة حذف الحساب تفشل إغلاقاً (fail-closed) ولا تكتفي بتحذير.\n' "$fn" "$code" >&2
        return 1
        ;;
    esac
  done
  return 0
}

check_public_legal_urls() {
  # D-06 public Hosting legal URLs (read-only probe; this script never deploys Hosting).
  local privacy_url="$1" terms_url="$2" failed=0 pair label url code body
  for pair in "Privacy Policy|$privacy_url" "Terms of Service|$terms_url"; do
    label="${pair%%|*}"
    url="${pair#*|}"
    code="$(http_status GET "$url")"
    body="$(http_body "$url")"
    if [ "$code" != "200" ]; then
      printf '[HOSTING_D06_BLOCKER] رابط %s لا يعمل (HTTP %s): %s\n' "$label" "$code" "$url" >&2
      echo "  نشر legal_pages على Firebase Hosting أو samaha-group.com (D-06) مطلوب قبل المراجعة الخارجية / App Store." >&2
      failed=1
    elif ! printf '%s' "$body" | grep -qi 'Samaha'; then
      printf '[HOSTING_D06_BLOCKER] رابط %s لا يعرض مستند سماحة (يرجع index.html الخاص بالوحة التحكم): %s\n' "$label" "$url" >&2
      failed=1
    else
      log "$label URL verified (HTTP 200, Samaha content): $url"
    fi
  done
  [ "$failed" -eq 0 ]
}

remote_preflight() {
  local supabase_url="$1" anon_key="$2" privacy_url="$3" terms_url="$4"
  local track="${5:-store-candidate}" repo_root="${6:-$REPO_ROOT}" directory_enabled="${7:-1}"
  local failed=0 dir_rc=0 host_rc=0
  local sec_state="PASS" bundled_state="NOT_APPLICABLE" host_state="OK" dir_state="PUBLISHED" external_state="YES"
  is_valid_release_track "$track" || return 1

  if ! check_delete_account_endpoint "$supabase_url"; then
    sec_state="FAIL"
    failed=1
  fi

  case "$directory_enabled" in 0|1) ;; *) return 1 ;; esac
  if [ "$directory_enabled" -eq 0 ]; then
    dir_state="DISABLED_IN_BINARY"
    log "Editorial directory is disabled in this release; manifest not applicable."
  else
  if check_directory_manifest "$supabase_url" "$anon_key"; then
    dir_rc=0
  else
    dir_rc=$?
  fi
  case "$dir_rc" in
    0) dir_state="PUBLISHED" ;;
    2)
      dir_state="PENDING"
      if [ "$track" = "store-candidate" ]; then
        failed=1
      else
        printf '[EXTERNAL_RELEASE_BLOCKER] Samaha public directory is not live yet (0810/D-05 pending); allowed ONLY for internal TestFlight.\n' >&2
      fi
      ;;
    *)
      dir_state="ERROR"
      failed=1
      ;;
  esac
  fi

  if check_public_legal_urls "$privacy_url" "$terms_url"; then
    host_rc=0
  else
    host_rc=$?
  fi
  if [ "$host_rc" -ne 0 ]; then
    host_state="BLOCKED"
    if [ "$track" = "store-candidate" ]; then
      failed=1
    else
      printf '[EXTERNAL_RELEASE_BLOCKER] D-06 Hosting legal URLs are not serving Samaha legal pages; allowed ONLY for internal TestFlight (external beta review & App Store remain blocked).\n' >&2
    fi
  fi

  if [ "$track" = "internal-testflight" ]; then
    if check_bundled_legal_pages "$repo_root"; then
      bundled_state="PASS"
    else
      bundled_state="FAIL"
      printf '\033[1;31m[خطأ]\033[0m الصفحات القانونية المولّدة من LegalContent مفقودة أو غير مكتملة؛ لا يُبنى حتى مسار TestFlight الداخلي بدونها.\n' >&2
      failed=1
    fi
    if [ "$host_state" != "OK" ] || { [ "$dir_state" != "PUBLISHED" ] && [ "$dir_state" != "DISABLED_IN_BINARY" ]; }; then
      external_state="NO"
    fi
  fi

  log "PREFLIGHT_SUMMARY track=$track security=$sec_state bundled_legal=$bundled_state hosting_d06=$host_state directory_d05=$dir_state external_review_preflight=$external_state"
  [ "$failed" -eq 0 ] || return 1
}

if [ "$SELF_TEST" -eq 1 ]; then
  # Offline decision-table tests: pure validators + remote_preflight matrix.
  # Runs on Linux CI and macOS without Flutter/Xcode/network.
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

  assert_true is_valid_team_id CU9J745SUJ
  assert_false is_valid_team_id ""
  assert_false is_valid_team_id cu9j745suj
  assert_false is_valid_team_id CU9J745SU
  assert_false is_valid_team_id "CU9J745SU!"

  assert_true is_numeric_apple_id 1234567890
  assert_true is_numeric_apple_id 6471234567
  assert_false is_numeric_apple_id ""
  assert_false is_numeric_apple_id com.samaha.legal
  assert_false is_numeric_apple_id 12345
  assert_false is_numeric_apple_id 1234567890123
  assert_false is_numeric_apple_id 0000000000
  assert_false is_numeric_apple_id "12345abc90"
  assert_false is_numeric_apple_id " 1234567890"
  assert_false is_numeric_apple_id 1234-67890

  assert_true is_valid_key_id ABCD1234EF
  assert_false is_valid_key_id abcd1234ef
  assert_false is_valid_key_id SHORT
  assert_true is_valid_issuer_id 69a6e7c8-1234-4abc-8def-0123456789ab
  assert_false is_valid_issuer_id 1234567890
  assert_false is_valid_issuer_id not-a-uuid

  assert_true is_min_sdk_ok 26
  assert_true is_min_sdk_ok 27
  assert_false is_min_sdk_ok 25
  assert_false is_min_sdk_ok 18
  assert_false is_min_sdk_ok unknown
  assert_false is_min_sdk_ok ""

  assert_true is_valid_release_track store-candidate
  assert_true is_valid_release_track internal-testflight
  assert_false is_valid_release_track production
  assert_false is_valid_release_track ""

  assert_true upload_flag_combo_ok 0 0
  assert_true upload_flag_combo_ok 0 1
  assert_true upload_flag_combo_ok 1 0
  assert_false upload_flag_combo_ok 1 1

  assert_true is_valid_short_version 1.0.0
  assert_true is_valid_short_version 2.1
  assert_false is_valid_short_version '$(FLUTTER_BUILD_NAME)'
  assert_false is_valid_short_version 1.0.0.0
  assert_false is_valid_short_version ""
  assert_true is_valid_bundle_version 1
  assert_true is_valid_bundle_version 42
  assert_false is_valid_bundle_version 0
  assert_false is_valid_bundle_version '$(FLUTTER_BUILD_NUMBER)'
  assert_false is_valid_bundle_version ""

  run_mock_case() {
    local mock="$1" want="$2" track="${3:-store-candidate}" legal_root="${4:-$REPO_ROOT}" directory_enabled="${5:-1}"
    local label="$mock" rc out
    if [ "$track" != "store-candidate" ]; then label="${track}:${mock}"; fi
    if [ "$directory_enabled" -eq 0 ]; then label="${label}:without-editorial-directory"; fi
    MOCK_CASE="$mock"
    http_status() {
      case "$MOCK_CASE:$2" in
        *:*/functions/v1/*)
          if [ "$MOCK_CASE" = "fn-404" ]; then echo 404
          elif [ "$MOCK_CASE" = "fn-nojwt" ]; then echo 200
          elif [ "$MOCK_CASE" = "fn-offline" ] || [ "$MOCK_CASE" = "int-fn-offline" ]; then echo 000
          else echo 401; fi ;;
        *:*/privacy.html|*:*/terms.html)
          if [ "$MOCK_CASE" = "page-404" ]; then echo 404; else echo 200; fi ;;
        *) echo "000" ;;
      esac
    }
    http_body() {
      if [ "$MOCK_CASE" = "spa" ] || [ "$MOCK_CASE" = "int-blocked" ]; then echo '<html>Admin Dashboard</html>'
      else echo '<html>Samaha Legal Privacy</html>'; fi
    }
    directory_manifest_response() {
      case "$MOCK_CASE" in
        dir-unpublished|int-unpublished) printf '404\n{"code":"PT404","message":"SAMAHA_DIRECTORY_UNPUBLISHED"}\n' ;;
        dir-missing|int-blocked) printf '404\n{"code":"PGRST202","message":"function not found"}\n' ;;
        dir-bad-sha|int-dir-bad-sha) printf '200\n{"dataset_id":"samaha-local-2026-11-02-visual","content_sha256":"abc","counts":{}}\n' ;;
        dir-offline|int-dir-offline) printf '000\n{}\n' ;;
        *) printf '200\n{"dataset_id":"samaha-local-2026-11-02-visual","content_sha256":"5b8c148ac0abf0d0f4e6bf78954b558057318f5be4cda5dc89b5031924be3263","counts":{"entries":66}}\n' ;;
      esac
    }
    SELF_TOTAL=$((SELF_TOTAL + 1))
    set +e
    out="$(remote_preflight "https://example.supabase.co" "sb_publishable_test" \
      "https://x.test/privacy.html" "https://x.test/terms.html" "$track" "$legal_root" "$directory_enabled" 2>&1)"
    rc=$?
    set -e
    if [ "$rc" -ne "$want" ]; then
      echo "FAIL preflight $label: rc=$rc want=$want" >&2
      SELF_FAILED=$((SELF_FAILED + 1))
      return
    fi
    if [ "$mock" = "int-blocked" ]; then
      case "$out" in
        *"security=PASS"*"bundled_legal=PASS"*"hosting_d06=BLOCKED"*"directory_d05=PENDING"*"external_review_preflight=NO"*) : ;;
        *) echo "FAIL int-blocked summary mismatch: $out" >&2; SELF_FAILED=$((SELF_FAILED + 1)); return ;;
      esac
    fi
    echo "SELF_TEST($label): OK"
  }

  # Default store-candidate track: unchanged strict gates (+ fail-closed fn-offline).
  run_mock_case ok 0
  run_mock_case fn-404 1
  run_mock_case fn-nojwt 1
  run_mock_case fn-offline 1
  run_mock_case page-404 1
  run_mock_case spa 1
  run_mock_case dir-unpublished 1
  run_mock_case dir-missing 1
  run_mock_case dir-bad-sha 1
  run_mock_case dir-offline 1
  run_mock_case dir-missing 0 store-candidate "$REPO_ROOT" 0
  run_mock_case fn-404 1 store-candidate "$REPO_ROOT" 0
  run_mock_case fn-nojwt 1 store-candidate "$REPO_ROOT" 0
  run_mock_case spa 1 store-candidate "$REPO_ROOT" 0

  # internal-testflight: D-06 SPA Hosting + pending 0810/D-05 are external blockers ONLY;
  # security, transport/contract errors, and missing LegalContent pages stay FATAL.
  run_mock_case int-blocked 0 internal-testflight
  run_mock_case int-unpublished 0 internal-testflight
  run_mock_case ok 0 internal-testflight
  run_mock_case fn-404 1 internal-testflight
  run_mock_case fn-nojwt 1 internal-testflight
  run_mock_case int-fn-offline 1 internal-testflight
  run_mock_case int-dir-bad-sha 1 internal-testflight
  run_mock_case int-dir-offline 1 internal-testflight

  # L4: signing include chain, non-empty team/identity gates, single-IPA selection.
  assert_true signing_body_has_team CU9J745SUJ
  assert_true signing_body_has_no_include CU9J745SUJ
  assert_false signing_xcconfig_body ""

  assert_true signed_team_matches CU9J745SUJ CU9J745SUJ
  assert_false signed_team_matches "" CU9J745SUJ
  assert_false signed_team_matches ABCD1234EF CU9J745SUJ
  assert_false signed_team_matches CU9J745SUJ ""

  assert_true signing_identity_is_distribution "Apple Distribution: Samaha (CU9J745SUJ)"
  assert_true signing_identity_is_distribution "iPhone Distribution: Samaha"
  assert_false signing_identity_is_distribution ""
  assert_false signing_identity_is_distribution "Apple Development: Dev (CU9J745SUJ)"
  assert_false signing_identity_is_distribution "-"

  assert_true xcconfig_include_chain_ok "$APP_DIR/ios/Flutter/Debug.xcconfig" debug
  assert_true xcconfig_include_chain_ok "$APP_DIR/ios/Flutter/Release.xcconfig" release

  SELF_TMP="$(mktemp -d "${TMPDIR:-/tmp}/samaha-archive-selftest.XXXXXX")"
  trap 'rm -rf "$SELF_TMP"' EXIT

  # Comments and blank lines around the three active lines are fine.
  cat > "$SELF_TMP/good.xcconfig" <<'EOF'
// leading comment

#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.release.xcconfig"
#include "Generated.xcconfig" // generated by Flutter
// trailing override stays optional
#include? "SamahaSigning.xcconfig"
EOF
  cat > "$SELF_TMP/missing_override.xcconfig" <<'EOF'
#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.release.xcconfig"
#include "Generated.xcconfig"
EOF
  cat > "$SELF_TMP/hard_override.xcconfig" <<'EOF'
#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.release.xcconfig"
#include "Generated.xcconfig"
#include "SamahaSigning.xcconfig"
EOF
  cat > "$SELF_TMP/wrong_order.xcconfig" <<'EOF'
#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.release.xcconfig"
#include? "SamahaSigning.xcconfig"
#include "Generated.xcconfig"
EOF
  cat > "$SELF_TMP/missing_pods.xcconfig" <<'EOF'
#include "Generated.xcconfig"
#include? "SamahaSigning.xcconfig"
EOF
  cat > "$SELF_TMP/extra_line.xcconfig" <<'EOF'
#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.release.xcconfig"
#include "Generated.xcconfig"
#include? "SamahaSigning.xcconfig"
DEVELOPMENT_TEAM = ABCD1234EF
EOF
  assert_true xcconfig_include_chain_ok "$SELF_TMP/good.xcconfig" release
  assert_false xcconfig_include_chain_ok "$SELF_TMP/missing_override.xcconfig" release
  assert_false xcconfig_include_chain_ok "$SELF_TMP/hard_override.xcconfig" release
  assert_false xcconfig_include_chain_ok "$SELF_TMP/wrong_order.xcconfig" release
  assert_false xcconfig_include_chain_ok "$SELF_TMP/missing_pods.xcconfig" release
  assert_false xcconfig_include_chain_ok "$SELF_TMP/extra_line.xcconfig" release

  mkdir -p "$SELF_TMP/ipa_empty" "$SELF_TMP/ipa_one" "$SELF_TMP/ipa_two" "$SELF_TMP/ipa_dironly/fake.ipa"
  : > "$SELF_TMP/ipa_one/Samaha Legal.ipa"
  : > "$SELF_TMP/ipa_two/old.ipa"
  : > "$SELF_TMP/ipa_two/new.ipa"
  : > "$SELF_TMP/ipa_dironly/Runner.ipa"
  assert_false find_single_ipa "$SELF_TMP/ipa_empty"
  assert_true find_single_ipa "$SELF_TMP/ipa_one" >/dev/null
  assert_true test "$(find_single_ipa "$SELF_TMP/ipa_one")" = "$SELF_TMP/ipa_one/Samaha Legal.ipa"
  assert_false find_single_ipa "$SELF_TMP/ipa_two"
  assert_true test "$(find_single_ipa "$SELF_TMP/ipa_dironly")" = "$SELF_TMP/ipa_dironly/Runner.ipa"

  # Bundled/generated LegalContent pages: real repo pages pass; missing/truncated fail.
  assert_true check_bundled_legal_pages "$REPO_ROOT"
  mkdir -p "$SELF_TMP/no_legal/legal_pages" "$SELF_TMP/short_legal/legal_pages"
  assert_false check_bundled_legal_pages "$SELF_TMP/no_legal" >/dev/null 2>&1
  run_mock_case ok 1 internal-testflight "$SELF_TMP/no_legal"
  printf '<html>Samaha</html>\n' > "$SELF_TMP/short_legal/legal_pages/privacy.html"
  cp "$REPO_ROOT/legal_pages/terms.html" "$SELF_TMP/short_legal/legal_pages/terms.html"
  assert_false check_bundled_legal_pages "$SELF_TMP/short_legal" >/dev/null 2>&1

  # ExportOptions.plist contract + Codemagic use-profiles normalization (Xcode 26).
  python3 - "$SELF_TMP" <<'PY'
import pathlib, plistlib, sys
d = pathlib.Path(sys.argv[1])
def dump(name, obj):
    with open(d / name, 'wb') as fh:
        plistlib.dump(obj, fh)
base = {
    'method': 'app-store',
    'signingStyle': 'manual',
    'teamID': 'CU9J745SUJ',
    'provisioningProfiles': {'com.samaha.legal': 'Samaha App Store'},
}
dump('ci_internal.plist', dict(base, testFlightInternalTestingOnly=True))
dump('ci_store.plist', dict(base, method='app-store-connect', manageAppVersionAndBuildNumber=False))
dump('ci_empty_profiles.plist', {'method': 'app-store', 'signingStyle': 'manual', 'teamID': ''})
dump('ci_wrong_team.plist', dict(base, teamID='ABCD1234EF', manageAppVersionAndBuildNumber=False, testFlightInternalTestingOnly=True))
dump('ci_auto_style.plist', dict(base, signingStyle='automatic', manageAppVersionAndBuildNumber=False, testFlightInternalTestingOnly=True))
dump('ci_automanage.plist', dict(base, method='app-store-connect', manageAppVersionAndBuildNumber=True, testFlightInternalTestingOnly=True))
dump('ci_wrong_bundle.plist', dict(base, method='app-store-connect', provisioningProfiles={'com.other.app': 'X'}, manageAppVersionAndBuildNumber=False, testFlightInternalTestingOnly=True))
PY
  chmod 644 "$SELF_TMP/ci_internal.plist"
  assert_true validate_export_options_plist "$SELF_TMP/ci_internal.plist" CU9J745SUJ com.samaha.legal internal-testflight ci-manual 1
  assert_true validate_export_options_plist "$SELF_TMP/ci_internal.plist" CU9J745SUJ com.samaha.legal internal-testflight ci-manual 0
  assert_true test "$(stat -c '%a' "$SELF_TMP/ci_internal.plist" 2>/dev/null || stat -f '%Lp' "$SELF_TMP/ci_internal.plist")" = "600"
  assert_true python3 -c 'import plistlib,sys; d=plistlib.load(open(sys.argv[1],"rb")); assert d["method"]=="app-store-connect" and d["testFlightInternalTestingOnly"] is True and d["manageAppVersionAndBuildNumber"] is False' "$SELF_TMP/ci_internal.plist"
  assert_true validate_export_options_plist "$SELF_TMP/ci_store.plist" CU9J745SUJ com.samaha.legal store-candidate ci-manual 0
  assert_false validate_export_options_plist "$SELF_TMP/ci_store.plist" CU9J745SUJ com.samaha.legal internal-testflight ci-manual 0 >/dev/null 2>&1
  assert_false validate_export_options_plist "$SELF_TMP/ci_empty_profiles.plist" CU9J745SUJ com.samaha.legal internal-testflight ci-manual 1 >/dev/null 2>&1
  assert_false validate_export_options_plist "$SELF_TMP/ci_wrong_team.plist" CU9J745SUJ com.samaha.legal internal-testflight ci-manual 0 >/dev/null 2>&1
  assert_false validate_export_options_plist "$SELF_TMP/ci_auto_style.plist" CU9J745SUJ com.samaha.legal internal-testflight ci-manual 0 >/dev/null 2>&1
  assert_false validate_export_options_plist "$SELF_TMP/ci_automanage.plist" CU9J745SUJ com.samaha.legal internal-testflight ci-manual 0 >/dev/null 2>&1
  assert_false validate_export_options_plist "$SELF_TMP/ci_wrong_bundle.plist" CU9J745SUJ com.samaha.legal internal-testflight ci-manual 0 >/dev/null 2>&1
  assert_false validate_export_options_plist "$SELF_TMP/missing.plist" CU9J745SUJ com.samaha.legal store-candidate repo-automatic 0 >/dev/null 2>&1
  assert_true validate_export_options_plist "$APP_DIR/ios/ExportOptions.plist" CU9J745SUJ com.samaha.legal store-candidate repo-automatic 0
  assert_false validate_export_options_plist "$APP_DIR/ios/ExportOptions.plist" CU9J745SUJ com.samaha.legal internal-testflight repo-automatic 0 >/dev/null 2>&1
  assert_false run_ci_use_profiles "$APP_DIR/ios/ExportOptions.plist" internal-testflight CU9J745SUJ >/dev/null 2>&1

  # Runner Release manual-signing binding check on synthetic pbxproj snippets.
  cat > "$SELF_TMP/pbx_ok" <<'EOF'
		97C147071CF9000F007C117D /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Manual;
				DEVELOPMENT_TEAM = CU9J745SUJ;
				PROVISIONING_PROFILE_SPECIFIER = "Samaha App Store";
			};
		};
EOF
  sed 's/CODE_SIGN_STYLE = Manual;/CODE_SIGN_STYLE = Automatic;/' "$SELF_TMP/pbx_ok" > "$SELF_TMP/pbx_auto"
  sed 's/PROVISIONING_PROFILE_SPECIFIER = "Samaha App Store";/PROVISIONING_PROFILE_SPECIFIER = Other;/' "$SELF_TMP/pbx_ok" > "$SELF_TMP/pbx_wrong"
  assert_true verify_pbxproj_manual_release "$SELF_TMP/pbx_ok" "$SELF_TMP/ci_internal.plist" CU9J745SUJ com.samaha.legal
  assert_false verify_pbxproj_manual_release "$SELF_TMP/pbx_auto" "$SELF_TMP/ci_internal.plist" CU9J745SUJ com.samaha.legal >/dev/null 2>&1
  assert_false verify_pbxproj_manual_release "$SELF_TMP/pbx_wrong" "$SELF_TMP/ci_internal.plist" CU9J745SUJ com.samaha.legal >/dev/null 2>&1

  rm -rf "$SELF_TMP"
  trap - EXIT

  if [ "$SELF_FAILED" -ne 0 ]; then
    echo "SELF_TEST FAILED: $SELF_FAILED / $SELF_TOTAL assertions failed" >&2
    exit 1
  fi
  echo "SELF_TEST PASS: $SELF_TOTAL/$SELF_TOTAL assertions"
  exit 0
fi

# ---------------------------------------------------------------------------
# 1. Local macOS toolchain checks
# ---------------------------------------------------------------------------
[ "$(uname -s)" = "Darwin" ] || die "هذا السكريبت يعمل على macOS فقط (Xcode / xcodebuild مطلوبان لبناء iOS). استخدم --self-test للفحص بدون بناء."
for cmd in flutter dart xcodebuild xcrun pod python3 plutil curl; do
  command -v "$cmd" >/dev/null 2>&1 || die "الأداة '$cmd' غير مثبتة أو ليست في PATH."
done

FLUTTER_VERSION_RESOLVED="$(flutter --version --machine 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin).get("frameworkVersion", ""))' 2>/dev/null || true)"
[ "$FLUTTER_VERSION_RESOLVED" = "$PINNED_FLUTTER_VERSION" ] || \
  die "إصدار Flutter الحالي '${FLUTTER_VERSION_RESOLVED:-unknown}' — الإصدار المعتمد للإصدار هو $PINNED_FLUTTER_VERSION (Dart 3.13.2). ثبّت Flutter $PINNED_FLUTTER_VERSION أولاً."

XCODE_VERSION="$(xcodebuild -version | head -n 1)"
SDK_VERSION="$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null || echo unknown)"
log "Toolchain: Flutter $FLUTTER_VERSION_RESOLVED · $XCODE_VERSION · iOS SDK $SDK_VERSION"
SDK_MAJOR="${SDK_VERSION%%.*}"
is_min_sdk_ok "$SDK_MAJOR" || \
  die "إصدار iOS SDK هو $SDK_VERSION. الرفع يتطلب iOS $MIN_IPHONEOS_SDK_MAJOR SDK أو أحدث — حدّث Xcode واضبط xcode-select قبل الأرشفة."

# Ensure Xcode command-line license & active developer dir point to Xcode.app.
if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
  die "شغّل: sudo xcodebuild -runFirstLaunch  وتأكد من: sudo xcode-select -s /Applications/Xcode.app/Contents/Developer"
fi

DEVELOPMENT_TEAM="${DEVELOPMENT_TEAM:-$DEFAULT_DEVELOPMENT_TEAM}"
is_valid_team_id "$DEVELOPMENT_TEAM" || die "DEVELOPMENT_TEAM غير صالح: '$DEVELOPMENT_TEAM' (متوقع 10 أحرف/أرقام إنجليزية كبيرة مثل $DEFAULT_DEVELOPMENT_TEAM)."
is_valid_release_track "$RELEASE_TRACK" || die "--release-track غير صالح: '$RELEASE_TRACK' (القيم المسموحة: store-candidate | internal-testflight)."
if ! upload_flag_combo_ok "$UPLOAD" "$SKIP_REMOTE"; then
  die "لا يمكن الجمع بين --upload و --skip-remote-checks في أي مسار."
fi
if [ "$RELEASE_TRACK" = "internal-testflight" ]; then
  log "Release track: internal-testflight — التصدير يُلزم testFlightInternalTestingOnly=true (ممنوع للاختبار الخارجي أو App Store)."
fi

# Validate upload credentials BEFORE slow compile so misconfiguration fails fast.
APPLE_ID="${CLI_APPLE_ID:-${APP_STORE_CONNECT_APPLE_ID:-}}"
if [ "$UPLOAD" -eq 1 ]; then
  KEY_ID="${APP_STORE_CONNECT_KEY_ID:-}"
  ISSUER_ID="${APP_STORE_CONNECT_ISSUER_ID:-}"
  is_valid_key_id "$KEY_ID" || die "اضبط APP_STORE_CONNECT_KEY_ID (10 أحرف/أرقام كبيرة) للرفع التلقائي."
  is_valid_issuer_id "$ISSUER_ID" || die "اضبط APP_STORE_CONNECT_ISSUER_ID بصيغة UUID من App Store Connect → Integrations."
  is_numeric_apple_id "$APPLE_ID" || \
    die "معرّف التطبيق الرقمي مطلوب: مرّر --apple-id <NUMERIC_APPLE_ID> أو APP_STORE_CONNECT_APPLE_ID من App Store Connect → App Information → Apple ID (أرقام فقط، وليس Bundle ID)."
  KEY_PATH="${APP_STORE_CONNECT_API_KEY_PATH:-$HOME/private_keys/AuthKey_${KEY_ID}.p8}"
  [ -f "$KEY_PATH" ] || die "ملف مفتاح API غير موجود: $KEY_PATH"
fi

# ---------------------------------------------------------------------------
# 2. Validate public Supabase config & remote readiness BEFORE slow compile
# ---------------------------------------------------------------------------
log "Validating Supabase public configuration (secret keys are rejected)..."
dart run tool/supabase_flutter.dart validate

SUPABASE_URL_RESOLVED="$(read_local_define SUPABASE_URL 'https://qqfzbecwhewswkyxgebu.supabase.co')"
SUPABASE_ANON_KEY_RESOLVED="$(read_local_define SUPABASE_ANON_KEY '')"
[ -n "$SUPABASE_ANON_KEY_RESOLVED" ] || die "SUPABASE_ANON_KEY العام غير مضبوط."
PRIVACY_URL_RESOLVED="${PRIVACY_POLICY_URL:-https://legal-dashboard-1.web.app/privacy.html}"
TERMS_URL_RESOLVED="${TERMS_URL:-https://legal-dashboard-1.web.app/terms.html}"

if [ "$SKIP_REMOTE" -eq 1 ]; then
  [ "$UPLOAD" -eq 0 ] || die "لا يمكن الجمع بين --upload و --skip-remote-checks: الرفع النهائي يتطلب فحص السيرفر والدليل والروابط كاملاً."
  warn "تم تخطي فحوصات السيرفر ودليل سماحة وروابط الخصوصية (--skip-remote-checks). لا ترفع النسخة النهائية لـ App Review قبل تشغيل الفحص كاملاً."
else
  remote_preflight "$SUPABASE_URL_RESOLVED" "$SUPABASE_ANON_KEY_RESOLVED" "$PRIVACY_URL_RESOLVED" "$TERMS_URL_RESOLVED" \
    "$RELEASE_TRACK" "$REPO_ROOT" "$EDITORIAL_DIRECTORY_ENABLED" || \
    die "أوقفنا البناء لحمايتك من رفض Apple أو خلل أمني/تعاقدي. أصلح النقاط المميزة بـ [خطأ] أعلاه (أو راجع APP_STORE_IOS_GUIDE_AR.md)."
fi

# ---------------------------------------------------------------------------
# 3. Strict static quality & test gates
# ---------------------------------------------------------------------------
log "Running flutter analyze (warnings fatal; infos non-fatal)..."
flutter analyze --no-fatal-infos

log "Running flutter test..."
flutter test
if [ "$EDITORIAL_DIRECTORY_ENABLED" -eq 0 ]; then
  log "Testing disabled editorial directory in the exact release configuration..."
  flutter test --dart-define=ENABLE_SAMAHA_EDITORIAL_DIRECTORY=false --plain-name "store release hides editorial directory and makes no directory request" test/samaha_offline_navigation_test.dart
fi

log "Checking legal web pages drift..."
dart run tool/generate_legal_pages.dart --check

log "Checking App Store icon opacity (no alpha channel allowed)..."
python3 - <<'PY'
import json, pathlib, sys
icon_dir = pathlib.Path('ios/Runner/Assets.xcassets/AppIcon.appiconset')
images = json.loads((icon_dir / 'Contents.json').read_text())['images']
count = 0
for entry in images:
    fname = entry.get('filename')
    if not fname:
        continue
    count += 1
    data = (icon_dir / fname).read_bytes()
    # PNG IHDR color type at byte 25: 2 = RGB, 0 = grayscale (no alpha).
    if data[:8] != b'\x89PNG\r\n\x1a\n' or data[25] not in (2, 0):
        sys.exit(f'App icon {fname} has an alpha channel or invalid format (color type {data[25]}).')
if count == 0:
    sys.exit('AppIcon.appiconset contains no image files.')
print(f'All {count} AppIcon slots are opaque PNG (no alpha).')
PY

# ---------------------------------------------------------------------------
# 4. Flutter + locked CocoaPods + Archive + Export IPA
# ---------------------------------------------------------------------------
BUILD_ARGS=()
if [ "$EDITORIAL_DIRECTORY_ENABLED" -eq 0 ]; then
  BUILD_ARGS+=("--dart-define=ENABLE_SAMAHA_EDITORIAL_DIRECTORY=false")
fi
if [ -n "${IOS_BUILD_NAME:-}" ]; then BUILD_ARGS+=("--build-name=$IOS_BUILD_NAME"); fi
if [ -n "${IOS_BUILD_NUMBER:-}" ]; then BUILD_ARGS+=("--build-number=$IOS_BUILD_NUMBER"); fi

EXPORT_OPTIONS="${CLI_EXPORT_OPTIONS:-$APP_DIR/ios/ExportOptions.plist}"
if [ "$CI_USE_PROFILES" -eq 0 ]; then
  [ -f "$EXPORT_OPTIONS" ] || die "ملف التصدير مفقود: $EXPORT_OPTIONS"
  EXPORT_STYLE="$(plutil -extract signingStyle raw -o - "$EXPORT_OPTIONS" 2>/dev/null || true)"
  case "$EXPORT_STYLE" in
    automatic) EXPORT_MODE="repo-automatic" ;;
    manual) EXPORT_MODE="ci-manual" ;;
    *) die "signingStyle في $EXPORT_OPTIONS يجب أن يكون automatic أو manual." ;;
  esac
  validate_export_options_plist "$EXPORT_OPTIONS" "$DEVELOPMENT_TEAM" "com.samaha.legal" "$RELEASE_TRACK" "$EXPORT_MODE" 0 || \
    die "ملف خيارات التصدير لم يجتز بوابة الفريق/التوقيع/المسار ($RELEASE_TRACK): $EXPORT_OPTIONS"
else
  EXPORT_MODE="ci-manual"
  [ "$EXPORT_OPTIONS" != "$APP_DIR/ios/ExportOptions.plist" ] || \
    die "--ci-use-profiles يتطلب --export-options-plist خارج ios/ExportOptions.plist المُتتبَّع."
fi

log "Using Apple Team ID: $DEVELOPMENT_TEAM"
# Xcode reads target baseConfigurationReference (Flutter/{Debug,Release}.xcconfig),
# NOT XCODE_XCCONFIG_FILE by itself. Verify the include chain (Pods -> Generated ->
# optional SamahaSigning LAST) before writing the git-ignored local override.
xcconfig_include_chain_ok "$APP_DIR/ios/Flutter/Debug.xcconfig" debug || \
  die "سلسلة ios/Flutter/Debug.xcconfig غير سليمة: يجب تضمين Pods (اختياري) ثم Generated.xcconfig ثم #include? \"SamahaSigning.xcconfig\" في النهاية."
xcconfig_include_chain_ok "$APP_DIR/ios/Flutter/Release.xcconfig" release || \
  die "سلسلة ios/Flutter/Release.xcconfig غير سليمة: يجب تضمين Pods (اختياري) ثم Generated.xcconfig ثم #include? \"SamahaSigning.xcconfig\" في النهاية حتى يسري DEVELOPMENT_TEAM فعلياً."

export XCODE_XCCONFIG_FILE="$APP_DIR/ios/Flutter/SamahaSigning.xcconfig"
# Contains only the non-secret Team ID; create with 0600 from the first byte and
# never leave temporary files inside ios/Flutter/.
umask 077
: > "$XCODE_XCCONFIG_FILE"
chmod 600 "$XCODE_XCCONFIG_FILE"
signing_xcconfig_body "$DEVELOPMENT_TEAM" > "$XCODE_XCCONFIG_FILE"
chmod 600 "$XCODE_XCCONFIG_FILE"

log "Fetching Flutter packages (lockfile enforced)..."
flutter pub get --enforce-lockfile

POD_LOCK="$APP_DIR/ios/Podfile.lock"
[ -f "$POD_LOCK" ] || \
  die "ملف ios/Podfile.lock غير موجود. على macOS نفّذ مرة واحدة: (cd ios && pod install) ثم راجع Podfile.lock واحتفظ به قبل بناء الإصدار المقفل."
POD_LOCK_BEFORE="$(file_sha256 "$POD_LOCK")"
log "Installing locked CocoaPods (iOS 15.0+, no --repo-update)..."
( cd ios && pod install )
POD_LOCK_AFTER="$(file_sha256 "$POD_LOCK")"
[ "$POD_LOCK_BEFORE" = "$POD_LOCK_AFTER" ] || \
  die "تغيّر ios/Podfile.lock أثناء pod install. راجع تحديث الـ pods عمداً على macOS وثبّت Podfile.lock قبل إعادة الأرشفة."

if [ "$CI_USE_PROFILES" -eq 1 ]; then
  log "Binding App Store provisioning profile to Runner Release via xcode-project use-profiles (ephemeral CI project only)..."
  run_ci_use_profiles "$EXPORT_OPTIONS" "$RELEASE_TRACK" "$DEVELOPMENT_TEAM" || \
    die "فشل ربط بروفايل App Store بمشروع Runner أو توليد/تطبيع ExportOptions.plist (تأكد من وجود بروفايل IOS_APP_STORE صالح لـ com.samaha.legal على الفريق $DEVELOPMENT_TEAM)."
fi

log "Building Release .xcarchive and exporting App Store .ipa (this takes several minutes)..."
dart run tool/supabase_flutter.dart build ipa \
  --release \
  --export-options-plist="$EXPORT_OPTIONS" \
  "${BUILD_ARGS[@]}"

ARCHIVE_PATH="$APP_DIR/build/ios/archive/Runner.xcarchive"
[ -d "$ARCHIVE_PATH" ] || die "Archive was not produced at $ARCHIVE_PATH"
IPA_DIR="$APP_DIR/build/ios/ipa"
if ! IPA_PATH="$(find_single_ipa "$IPA_DIR")"; then
  printf '[Samaha iOS] IPA candidates in %s:\n' "$IPA_DIR" >&2
  for candidate in "$IPA_DIR"/*.ipa; do
    if [ -e "$candidate" ]; then printf '  %s\n' "$candidate" >&2; fi
  done
  die "يجب وجود ملف .ipa واحد بالضبط في build/ios/ipa/ (لا يوجد أو يوجد أكثر من واحد). راجع/انقل ملفات .ipa القديمة ثم أعد التصدير؛ لا يُختار أول ملف من ls."
fi
[ -f "$IPA_PATH" ] || die "IPA export is not a regular file: $IPA_PATH"

ARCHIVED_APP="$ARCHIVE_PATH/Products/Applications/Runner.app"
verify_signed_app() {
  local app="$1" details team identity bundle
  [ -d "$app" ] || die "Signed app missing: $app"
  codesign --verify --deep --strict "$app" || die "Invalid code signature: $app"
  details="$(codesign -dvv "$app" 2>&1)" || die "Cannot inspect signature: $app"
  team="$(printf '%s\n' "$details" | sed -n 's/^TeamIdentifier=//p')"
  identity="$(printf '%s\n' "$details" | sed -n 's/^Authority=//p' | head -n 1)"
  signed_team_matches "$team" "$DEVELOPMENT_TEAM" || die "Actual signature TeamIdentifier '$team' does not match $DEVELOPMENT_TEAM"
  signing_identity_is_distribution "$identity" || die "Actual signing identity '$identity' is not Distribution"
  bundle="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")"
  [ "$bundle" = "com.samaha.legal" ] || die "Wrong signed bundle: $bundle"
  [ -f "$app/embedded.mobileprovision" ] || die "Missing embedded provisioning profile: $app"
}
SIGNED_BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$ARCHIVED_APP/Info.plist" 2>/dev/null || true)"
[ "$SIGNED_BUNDLE_ID" = "com.samaha.legal" ] || die "Signed bundle ID is '$SIGNED_BUNDLE_ID', expected com.samaha.legal."
SIGNED_TEAM_ID="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:TeamIdentifier' "$ARCHIVE_PATH/Info.plist" 2>/dev/null || true)"
if [ -n "$SIGNED_TEAM_ID" ]; then
  signed_team_matches "$SIGNED_TEAM_ID" "$DEVELOPMENT_TEAM" || die "Archive metadata team mismatch: $SIGNED_TEAM_ID"
fi
SIGNED_IDENTITY="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:SigningIdentity' "$ARCHIVE_PATH/Info.plist" 2>/dev/null || true)"
if [ -n "$SIGNED_IDENTITY" ]; then
  signing_identity_is_distribution "$SIGNED_IDENTITY" || die "Archive metadata identity is not Distribution: $SIGNED_IDENTITY"
fi
verify_signed_app "$ARCHIVED_APP"
(
  IPA_VERIFY_DIR="$(mktemp -d)"
  trap 'rm -rf "$IPA_VERIFY_DIR"' EXIT
  ditto -x -k "$IPA_PATH" "$IPA_VERIFY_DIR"
  set -- "$IPA_VERIFY_DIR"/Payload/*.app
  [ "$#" -eq 1 ] && [ -d "$1" ] || die "Expected exactly one app inside IPA Payload"
  verify_signed_app "$1"
)
log "Verified actual archive and IPA distribution signatures for $DEVELOPMENT_TEAM"
SHORT_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ARCHIVED_APP/Info.plist" 2>/dev/null || true)"
BUNDLE_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$ARCHIVED_APP/Info.plist" 2>/dev/null || true)"
is_valid_short_version "$SHORT_VERSION" || \
  die "CFBundleShortVersionString في التطبيق المؤرشف غير محلول أو غير صالح: '${SHORT_VERSION:-فارغ}'."
is_valid_bundle_version "$BUNDLE_VERSION" || \
  die "CFBundleVersion في التطبيق المؤرشف غير محلول أو غير صالح: '${BUNDLE_VERSION:-فارغ}'."
# Defense in depth: re-verify export plist immediately before any upload so an
# internal-testflight build can never be uploaded without internal-only marking.
validate_export_options_plist "$EXPORT_OPTIONS" "$DEVELOPMENT_TEAM" "com.samaha.legal" "$RELEASE_TRACK" "$EXPORT_MODE" 0 >/dev/null || \
  die "ملف التصدير لم يعد مطابقاً لعقد المسار $RELEASE_TRACK قبل الرفع."

log "SUCCESS! Archive: $ARCHIVE_PATH"
log "SUCCESS! IPA:     $IPA_PATH"
log "Version: $SHORT_VERSION ($BUNDLE_VERSION) · track=$RELEASE_TRACK"

# ---------------------------------------------------------------------------
# 5. Optional direct TestFlight/App Store Connect upload via API key + numeric
#    Apple ID. Uses current `altool --upload-package` (Apple deprecated
#    `--upload-app`). Validation/upload ONLY — never submits for Beta/App Review.
# ---------------------------------------------------------------------------
if [ "$UPLOAD" -eq 1 ]; then
  KEY_DIR="$(cd "$(dirname "$KEY_PATH")" && pwd)"
  if [ "$KEY_DIR" != "$HOME/private_keys" ]; then
    mkdir -p "$HOME/private_keys"
    chmod 700 "$HOME/private_keys"
    cp "$KEY_PATH" "$HOME/private_keys/AuthKey_${KEY_ID}.p8"
    chmod 600 "$HOME/private_keys/AuthKey_${KEY_ID}.p8"
  fi

  # Positional params safely carry optional multi-provider flag under Bash 3.2 + set -u.
  set --
  if [ -n "${APP_STORE_CONNECT_ASC_PUBLIC_ID:-}" ]; then
    set -- --asc-public-id "$APP_STORE_CONNECT_ASC_PUBLIC_ID"
  fi

  log "Validating IPA with App Store Connect (numeric Apple ID: $APPLE_ID)..."
  xcrun altool --validate-app -f "$IPA_PATH" -t ios \
    --apiKey "$KEY_ID" --apiIssuer "$ISSUER_ID" --apple-id "$APPLE_ID" "$@"

  log "Uploading IPA to App Store Connect / TestFlight via --upload-package (no Beta/App Review submission; track=$RELEASE_TRACK)..."
  xcrun altool --upload-package "$IPA_PATH" -t ios \
    --apiKey "$KEY_ID" --apiIssuer "$ISSUER_ID" --apple-id "$APPLE_ID" \
    --bundle-id "$SIGNED_BUNDLE_ID" \
    --bundle-short-version-string "$SHORT_VERSION" \
    --bundle-version "$BUNDLE_VERSION" "$@"
  if [ "$RELEASE_TRACK" = "internal-testflight" ]; then
    log "Uploaded (INTERNAL TESTFLIGHT ONLY). بعد معالجة Apple (5–20 دقيقة) أضف البناء إلى مجموعة مختبرين داخلية فقط؛ التوزيع الخارجي/App Store محجوب حتى استكمال D-06 وD-05."
  else
    log "Uploaded! انتظر معالجة البيلد في App Store Connect / TestFlight (عادة 5–20 دقيقة)، ثم أرسله للمراجعة يدوياً عند الجاهزية."
  fi
else
  if [ "$CI_USE_PROFILES" -eq 1 ]; then
    log "اكتمل التصدير على عامل CI دون فتح Xcode Organizer (CI_USE_PROFILES=1)."
  else
    log "فتح Xcode Organizer — اختر Distribute App ← App Store Connect ← Upload (TestFlight)، والإرسال لـ App Review يدوياً بعد الاختبار."
    open -a Xcode "$ARCHIVE_PATH" || true
  fi
fi
