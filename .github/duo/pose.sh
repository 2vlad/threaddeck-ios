#!/usr/bin/env bash
# Headless iPhone Duo Simulator hinge and orientation control via baguette CLI.
# Usage: pose.sh <closed|open|flat|portrait|landscape-left|landscape-right> <udid>
set -euo pipefail

ACTION="${1:-}"
UDID="${2:-}"

if [ -z "$ACTION" ] || [ -z "$UDID" ]; then
  echo "Usage: $0 <closed|open|flat|portrait|landscape-left|landscape-right> <udid>" >&2
  exit 2
fi

case "$ACTION" in
  closed|open|flat)
    baguette hinge --udid "$UDID" --pose "$ACTION"
    sleep 2
    baguette hinge --udid "$UDID" || true
    ;;
  portrait|landscape-left|landscape-right|portrait-upside-down)
    baguette orientation --udid "$UDID" "$ACTION"
    sleep 2
    ;;
  *)
    echo "Unknown action: $ACTION" >&2
    exit 2
    ;;
esac
