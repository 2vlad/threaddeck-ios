#!/usr/bin/env bash
# Toggle iPhone Duo Simulator hinge/orientation on macOS xcode-27 runners.
# Usage: pose.sh <open|rotate> [udid]
set -euo pipefail

ACTION="${1:-}"
UDID="${2:-booted}"

if [ "$ACTION" != "open" ] && [ "$ACTION" != "rotate" ]; then
  echo "Usage: $0 <open|rotate> [udid]" >&2
  exit 2
fi

# Prefer baguette CLI when available on the runner.
if command -v baguette >/dev/null 2>&1; then
  if [ "$ACTION" = "open" ]; then
    baguette hinge --udid "$UDID" --pose flat 2>/dev/null || baguette hinge --pose flat
    exit 0
  fi
fi

# Launch Simulator and DeviceHub UI for hinge/orientation controls.
open -a Simulator || true
sleep 2

if [ "$ACTION" = "rotate" ]; then
  osascript <<'APPLESCRIPT'
tell application "Simulator" to activate
delay 0.5
tell application "System Events"
  tell process "Simulator"
    keystroke (character id 28) using command down
  end tell
end tell
APPLESCRIPT
  sleep 2
  exit 0
fi

# ACTION == open: try Simulator menu items first (Hardware/Device -> Unfold / Open / Hinge),
# then fall back to DeviceHub / Xcode Simulator Device Controls.
if osascript <<'APPLESCRIPT'
tell application "Simulator" to activate
delay 1
tell application "System Events"
  tell process "Simulator"
    repeat with m in menu bar items of menu bar 1
      try
        set itemsList to menu items of menu 1 of m
        repeat with itm in itemsList
          set n to name of itm
          if n contains "Unfold" or n contains "Open" or n contains "Flat" then
            click itm
            return "CLICKED:" & n
          end if
          try
            set subItems to menu items of menu 1 of itm
            repeat with subItm in subItems
              set sn to name of subItm
              if sn contains "Unfold" or sn contains "Open" or sn contains "Flat" then
                click subItm
                return "CLICKED:" & sn
              end if
            end repeat
          end try
        end repeat
      end try
    end repeat
  end tell
end tell
error "No hinge menu item found"
APPLESCRIPT
then
  sleep 3
  exit 0
fi

# Fallback: open DeviceHub (if present in Xcode) and click Open/Flat button via UI scripting.
DEVICEHUB=$(find /Applications/Xcode_27.1.app -maxdepth 6 -name "*DeviceHub*.app" 2>/dev/null | head -n 1 || true)
if [ -n "$DEVICEHUB" ]; then
  open "$DEVICEHUB"
  sleep 2
  osascript <<'APPLESCRIPT' || true
tell application "System Events"
  repeat with p in (every application process whose name contains "DeviceHub" or name contains "Simulator")
    try
      repeat with w in windows of p
        repeat with b in (every button of w)
          set bn to name of b
          if bn contains "Open" or bn contains "Flat" or bn contains "Unfold" then
            click b
            return "CLICKED_BTN:" & bn
          end if
        end repeat
      end repeat
    end try
  end repeat
end tell
APPLESCRIPT
  sleep 3
fi
