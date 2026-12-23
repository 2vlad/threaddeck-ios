#!/bin/sh
set -euo pipefail

echo "[Xcode Cloud] Regenerating ThreadDeck.xcodeproj from project.yml..."
cd "$CI_PRIMARY_REPOSITORY_PATH"

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1
if ! command -v xcodegen >/dev/null 2>&1; then
  brew install xcodegen
fi

xcodegen generate --spec project.yml
echo "[Xcode Cloud] ThreadDeck.xcodeproj regenerated cleanly."
