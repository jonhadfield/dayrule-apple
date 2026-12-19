#!/bin/sh
# Pick an iPhone simulator on iOS 18+, erase, boot, and wait until SpringBoard
# is ready. Writes the UDID for later xcodebuild steps. Used by CI (overlapped
# with package resolve + Mac build) and local-sync e2e (overlapped with
# SyncE2ETests). Decision 33: erase + bootstatus before xcodebuild test.
set -euo pipefail

UDID_FILE="${DAYRULE_CI_SIM_UDID_FILE:-/tmp/dayrule-ci-sim.udid}"
STATUS_FILE="${DAYRULE_CI_SIM_STATUS_FILE:-/tmp/dayrule-ci-sim.status}"

rm -f "$STATUS_FILE" "$UDID_FILE"

UDID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys,re
devices=json.load(sys.stdin)['devices']
# Prefer iPhone 16 on iOS 18+ (deployment target).
candidates=[]
for runtime,devs in devices.items():
  m=re.search(r'iOS[^\d]*(\d+)', runtime)
  if not m or int(m.group(1)) < 18: continue
  for d in devs:
    if d.get('isAvailable') and 'iPhone' in d['name']:
      score = 0
      if 'iPhone 16' in d['name']: score += 10
      if 'Pro' in d['name']: score += 1
      candidates.append((score, d['udid'], d['name']))
if not candidates:
  raise SystemExit('no iPhone simulator on iOS 18+')
candidates.sort(reverse=True)
print(candidates[0][1])
")
echo "$UDID" > "$UDID_FILE"
echo "Using simulator $UDID"

boot_sim() {
  xcrun simctl shutdown "$UDID" >/dev/null 2>&1 || true
  xcrun simctl erase "$UDID"
  xcrun simctl boot "$UDID"
  # macOS has no GNU timeout; perl alarm bounds a stuck bootstatus.
  perl -e 'alarm shift; exec @ARGV' 180 xcrun simctl bootstatus "$UDID" -b
}

# Erase + boot can stall on shared runners; retry once before giving up.
if ! boot_sim; then
  echo "simulator boot failed; retrying once" >&2
  boot_sim
fi

echo 0 > "$STATUS_FILE"
echo "simulator $UDID ready"
