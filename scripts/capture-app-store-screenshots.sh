#!/usr/bin/env bash
# Capture App Store screenshots (agent test account → production API).
# Usage: scripts/capture-app-store-screenshots.sh [path/to/creds]
# Default creds: agent-creds.txt (not App Review creds.txt). See docs/agent-test-account.md
# Env:   CAPTURE=iphone|ipad|macos|all  (default: all)
#        SEED=1     force dense seed even when the agent vault is already populated
#        KEEP_SHOTS=1  keep existing PNGs (default deletes them first)
#        IPHONE_DEST / IPAD_DEST / MAC_DEST  override xcodebuild destinations
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CREDS="${1:-$ROOT/agent-creds.txt}"
OUT="${SCREENSHOT_DIR:-$ROOT/docs/app-store-screenshots}"
CAPTURE="${CAPTURE:-all}"
SEED="${SEED:-0}"
KEEP_SHOTS="${KEEP_SHOTS:-0}"
DERIVED="${DERIVED_DATA:-/tmp/dayrule-asc-dd}"
mkdir -p "$OUT/iphone" "$OUT/ipad" "$OUT/macos"
CFG=/tmp/dayrule-asc-capture.json

if [[ ! -f "$CREDS" ]]; then
  echo "missing creds file: $CREDS (email then password, one per line)" >&2
  exit 1
fi
EMAIL="$(grep -v '^[[:space:]]*$' "$CREDS" | sed -n '1p')"
PASSWORD="$(grep -v '^[[:space:]]*$' "$CREDS" | sed -n '2p')"
echo "capturing as ${EMAIL} (CAPTURE=$CAPTURE SEED=$SEED)"

write_cfg() {
  local dir="$1"
  python3 - "$CFG" "$EMAIL" "$PASSWORD" "$dir" "$SEED" <<'PY'
import json, sys
path, email, password, out, seed = sys.argv[1:6]
with open(path, "w") as f:
    json.dump({
        "email": email,
        "password": password,
        "outDir": out,
        "skipSeed": seed.strip().lower() not in ("1", "true", "yes"),
    }, f)
PY
  chmod 600 "$CFG"
}

IPHONE_DEST="${IPHONE_DEST:-platform=iOS Simulator,name=iPhone 16 Pro,OS=18.0}"
IPAD_DEST="${IPAD_DEST:-platform=iOS Simulator,name=iPad Pro 13-inch (M4),OS=18.0}"
MAC_DEST="${MAC_DEST:-platform=macOS}"

BUILT_IOS=0
BUILT_MAC=0

build_for() {
  local dest="$1" kind="$2"
  if [[ "$kind" == "ios" && "$BUILT_IOS" == 1 ]]; then
    return
  fi
  if [[ "$kind" == "mac" && "$BUILT_MAC" == 1 ]]; then
    return
  fi
  echo "→ build-for-testing ($dest)"
  xcodebuild \
    -project "$ROOT/Dayrule.xcodeproj" \
    -scheme Dayrule \
    -destination "$dest" \
    -derivedDataPath "$DERIVED" \
    -only-testing:DayruleUITests/AppStoreScreenshotTests/testCaptureScreenshots \
    build-for-testing
  if [[ "$kind" == "ios" ]]; then
    BUILT_IOS=1
  else
    BUILT_MAC=1
  fi
}

run() {
  local dest="$1" subdir="$2" kind="$3"
  local dir="$OUT/$subdir"
  # Mac UITest runner is sandboxed and cannot write into the repo docs/ tree;
  # capture into /tmp then copy PNGs across.
  local work="$dir"
  if [[ "$subdir" == "macos" ]]; then
    work="/tmp/dayrule-asc-macos"
  fi
  mkdir -p "$dir" "$work"
  if [[ "$KEEP_SHOTS" != "1" ]]; then
    rm -f "$dir"/*.png "$work"/*.png
  fi
  write_cfg "$work"
  build_for "$dest" "$kind"
  echo "→ $subdir ($dest) work=$work"
  xcodebuild \
    -project "$ROOT/Dayrule.xcodeproj" \
    -scheme Dayrule \
    -destination "$dest" \
    -derivedDataPath "$DERIVED" \
    -only-testing:DayruleUITests/AppStoreScreenshotTests/testCaptureScreenshots \
    test-without-building
  if [[ "$work" != "$dir" ]]; then
    cp -f "$work"/*.png "$dir"/ 2>/dev/null || true
  fi
  local n missing=0
  n="$(ls -1 "$dir"/*.png 2>/dev/null | wc -l | tr -d ' ')"
  echo "wrote $n pngs in $dir"
  local required=()
  case "$subdir" in
    iphone) required=(01-today 02-inbox 03-scheduled 04-browse 05-project-kitchen 06-editor-checklist 07-when) ;;
    ipad) required=(01-today 02-inbox 03-scheduled 04-backlog 05-project-kitchen 06-editor-checklist 07-when) ;;
    macos) required=(01-today 02-inbox 03-scheduled 04-backlog 05-project-kitchen 06-editor-checklist) ;;
  esac
  local stem
  for stem in "${required[@]}"; do
    if [[ ! -f "$dir/$stem.png" ]]; then
      echo "missing screenshot: $dir/$stem.png" >&2
      missing=1
    fi
  done
  if [[ "$n" -lt 1 || "$missing" -ne 0 ]]; then
    echo "incomplete screenshot set in $dir" >&2
    exit 1
  fi
}

want() {
  [[ "$CAPTURE" == "all" || "$CAPTURE" == "$1" ]]
}

want iphone && run "$IPHONE_DEST" iphone ios
want ipad && run "$IPAD_DEST" ipad ios
want macos && run "$MAC_DEST" macos mac

# iPad capture runs in landscape so NavigationSplitView is side-by-side (portrait
# overlays the sidebar on the list). XCUIScreen still writes a portrait buffer —
# rotate to ASC 13″ landscape size 2752×2064.
if want ipad; then
  for f in "$OUT"/ipad/*.png; do
    [[ -f "$f" ]] || continue
    w="$(sips -g pixelWidth "$f" 2>/dev/null | awk '/pixelWidth/ {print $2}')"
    h="$(sips -g pixelHeight "$f" 2>/dev/null | awk '/pixelHeight/ {print $2}')"
    if [[ "$w" -lt "$h" ]]; then
      sips -r 270 "$f" --out "$f" >/dev/null
    fi
  done
fi

rm -f "$CFG"

echo "Done. Upload from $OUT"
shopt -s nullglob
sips -g pixelWidth -g pixelHeight \
  "$OUT"/iphone/*.png "$OUT"/ipad/*.png "$OUT"/macos/*.png 2>/dev/null | paste - - -
