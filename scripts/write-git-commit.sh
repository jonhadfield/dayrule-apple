#!/bin/sh
# Write the short git SHA for Info.plist expansion. Safe to run before
# xcodegen and xcodebuild; scheme pre-actions call this too.
set -eu

ROOT="${SRCROOT:-}"
if [ -z "$ROOT" ]; then
  ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
fi

mkdir -p "${ROOT}/.dayrule-git"
COMMIT=$(git -C "${ROOT}" rev-parse --short=12 HEAD 2>/dev/null || echo unknown)
printf '%s\n' "DAYRULE_GIT_COMMIT = ${COMMIT}" > "${ROOT}/.dayrule-git/GitCommit.xcconfig"
