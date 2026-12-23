#!/usr/bin/env bash
# Sync current ThreadDeck checkout to Mac mini (M4, macOS 26.6) and run local Apple Silicon iOS CI.
# Usage: ./scripts/mini-build.sh [testflight|sign_only|compile|doctor]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_KEY="${MINI_CI_APP:-threaddeck-ios}"
MODE="${1:-testflight}"
MINI_HOST="${MINI_CI_HOST:-mini}"

if [ "$MODE" != "doctor" ]; then
  echo "==> Syncing $ROOT -> ${MINI_HOST}:~/ios-ci/work/${APP_KEY}"
  rsync -az --delete \
    --exclude '.git' \
    --exclude 'build' \
    --exclude 'out-screenshots' \
    --exclude 'ThreadDeck.xcodeproj/xcuserdata' \
    --exclude '._*' \
    "$ROOT/" "${MINI_HOST}:~/ios-ci/work/${APP_KEY}/"
fi

echo "==> Running mini iOS CI: app=${APP_KEY} mode=${MODE}"
ssh "$MINI_HOST" "~/ios-ci/build.sh $(printf '%q' "$APP_KEY") $(printf '%q' "$MODE")"
