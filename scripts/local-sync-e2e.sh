#!/bin/sh
# Run native Sync e2e against a local Go API (PLAN §14.2).
# Requires: sibling dayrule checkout, Docker Postgres on 55432 (or E2E_DATABASE_URL),
# Xcode, and xcodegen. Starts serve-api.sh if nothing answers on :8080.
#
# Steps:
#  1) SyncE2ETests on macOS (push + plaintext-check + second-device pull)
#  2) SyncUITests on iOS Simulator (Gate signup → Add)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WEB_ROOT="${DAYRULE_WEB:-$(cd "$ROOT/../dayrule" 2>/dev/null && pwd || true)}"
if [ -z "${WEB_ROOT:-}" ] || [ ! -d "$WEB_ROOT/web/e2e" ]; then
  echo "set DAYRULE_WEB to the dayrule repo root (expected sibling ../dayrule)" >&2
  exit 1
fi

export E2E_DATABASE_URL="${E2E_DATABASE_URL:-postgres://postgres:test@127.0.0.1:55432/dayrule_test?sslmode=disable}"
export DAYRULE_API="${DAYRULE_API:-http://127.0.0.1:8080}"
export DAYRULE_WEB="$WEB_ROOT"
export DAYRULE_E2E_OUT="${DAYRULE_E2E_OUT:-$WEB_ROOT/web/e2e/.out}"
export DAYRULE_E2E=1
export DAYRULE_HIBP_STUB=1
mkdir -p "$DAYRULE_E2E_OUT"

API_PID=""
STARTED_API=0
SIM_BOOT_PID=""
SIM_UDID_FILE="${DAYRULE_E2E_OUT}/sim.udid"
SIM_STATUS_FILE="${DAYRULE_E2E_OUT}/sim.status"
SIM_BOOT_LOG="${DAYRULE_E2E_OUT}/sim-boot.log"
api_reachable() {
  code=$(curl -s -o /dev/null -w '%{http_code}' --connect-timeout 1 "$DAYRULE_API/" 2>/dev/null || true)
  case "$code" in
    ''|000) return 1 ;;
    *) return 0 ;;
  esac
}

cleanup() {
  if [ "$STARTED_API" = 1 ] && [ -n "${API_PID}" ] && kill -0 "$API_PID" 2>/dev/null; then
    kill "$API_PID" 2>/dev/null || true
    wait "$API_PID" 2>/dev/null || true
  fi
  if [ -n "${SIM_BOOT_PID}" ] && kill -0 "$SIM_BOOT_PID" 2>/dev/null; then
    kill "$SIM_BOOT_PID" 2>/dev/null || true
    wait "$SIM_BOOT_PID" 2>/dev/null || true
  fi
  rm -f /tmp/dayrule-e2e-config.json
}
trap cleanup EXIT

if ! api_reachable; then
  echo "starting local API via web/e2e/serve-api.sh …"
  # nohup: xcodebuild / parent shell must not SIGHUP the API (macOS has no setsid).
  nohup env E2E_DATABASE_URL="$E2E_DATABASE_URL" \
    /bin/sh -c "cd \"$WEB_ROOT/web\" && exec ./e2e/serve-api.sh" \
    >>"$DAYRULE_E2E_OUT/serve-api.nohup.log" 2>&1 &
  API_PID=$!
  echo "$API_PID" >"$DAYRULE_E2E_OUT/api.pid"
  STARTED_API=1
  ready=0
  for i in $(seq 1 120); do
    if api_reachable; then
      ready=1
      break
    fi
    if ! kill -0 "$API_PID" 2>/dev/null; then
      echo "API exited early; last log lines:" >&2
      tail -n 40 "$DAYRULE_E2E_OUT/api.log" 2>/dev/null || true
      tail -n 40 "$DAYRULE_E2E_OUT/serve-api.nohup.log" 2>/dev/null || true
      exit 1
    fi
    sleep 1
  done
  if [ "$ready" != 1 ]; then
    echo "API failed to become ready on $DAYRULE_API" >&2
    tail -n 40 "$DAYRULE_E2E_OUT/api.log" 2>/dev/null || true
    exit 1
  fi
else
  # Reuse an already-running local API; do not kill it on exit.
  API_PID=$(cat "$DAYRULE_E2E_OUT/api.pid" 2>/dev/null || true)
fi

cd "$ROOT"
command -v xcodegen >/dev/null && xcodegen generate

# Erase + boot the simulator while the API is already up and SyncE2ETests run.
echo "==> Boot iOS simulator (overlaps SyncE2ETests)"
DAYRULE_CI_SIM_UDID_FILE="$SIM_UDID_FILE" \
DAYRULE_CI_SIM_STATUS_FILE="$SIM_STATUS_FILE" \
  ./scripts/ci-boot-ios-simulator.sh >"$SIM_BOOT_LOG" 2>&1 &
SIM_BOOT_PID=$!

python3 - <<'PY'
import json, os
with open("/tmp/dayrule-e2e-config.json", "w", encoding="utf-8") as f:
    json.dump({
        "enabled": "1",
        "api": os.environ["DAYRULE_API"],
        "web": os.environ["DAYRULE_WEB"],
        "out": os.environ["DAYRULE_E2E_OUT"],
        "database": os.environ["E2E_DATABASE_URL"],
    }, f)
print("wrote /tmp/dayrule-e2e-config.json")
PY
echo "==> SyncE2ETests (macOS)"
# DayruleCI omits DayruleUITests so the macOS compile does not build the UI bundle.
xcodebuild test \
  -project Dayrule.xcodeproj \
  -scheme DayruleCI \
  -destination 'platform=macOS' \
  -only-testing:DayruleTests/SyncE2ETests \
  COMPILER_INDEX_STORE_ENABLE=NO \
  ENABLE_PREVIEWS=NO \
  CODE_SIGNING_ALLOWED=NO

# Same erase+boot+bootstatus dance as CI unit tests. Without it, xcodebuild
# often finishes the SyncUITests compile then hangs until the workflow step
# timeout (weekly 2026-11-30: ~12m silence after build, orphan xcodebuild).
if ! wait "$SIM_BOOT_PID"; then
  echo "simulator boot failed; last log lines:" >&2
  tail -n 40 "$SIM_BOOT_LOG" >&2 || true
  exit 1
fi
SIM_BOOT_PID=""
if [ ! -f "$SIM_STATUS_FILE" ] || [ "$(cat "$SIM_STATUS_FILE")" != 0 ]; then
  echo "simulator boot did not report ready; last log lines:" >&2
  tail -n 40 "$SIM_BOOT_LOG" >&2 || true
  exit 1
fi
UDID=$(cat "$SIM_UDID_FILE")
DEST="platform=iOS Simulator,id=$UDID"
echo "Using simulator $UDID"

python3 - <<'PY'
import json, os
with open("/tmp/dayrule-e2e-config.json", "w", encoding="utf-8") as f:
    json.dump({
        "enabled": "1",
        "api": os.environ["DAYRULE_API"],
        "web": os.environ["DAYRULE_WEB"],
        "out": os.environ["DAYRULE_E2E_OUT"],
        "database": os.environ["E2E_DATABASE_URL"],
    }, f)
PY

echo "==> SyncUITests ($DEST)"
# Allow time for Argon2id during create-account (64 MiB × 3). Bound the whole
# xcodebuild so a post-compile hang fails before the workflow's 18m step cap.
perl -e 'alarm shift; exec @ARGV' 720 xcodebuild test \
  -project Dayrule.xcodeproj \
  -scheme Dayrule \
  -destination "$DEST" \
  -only-testing:DayruleUITests/SyncUITests \
  -disableAutomaticPackageResolution \
  -skipPackageUpdates \
  -test-timeouts-enabled YES \
  COMPILER_INDEX_STORE_ENABLE=NO \
  ENABLE_PREVIEWS=NO \
  CODE_SIGNING_ALLOWED=NO
