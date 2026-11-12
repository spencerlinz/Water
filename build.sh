#!/bin/zsh
# Builds Slipstream with the installed Xcode. Unlike Strike, builds are not signed for in-game updates.
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodegen generate --quiet
RESULT=$(xcodebuild -project Slipstream.xcodeproj -scheme Slipstream -configuration Release -derivedDataPath build/dd CURRENT_PROJECT_VERSION="$(date +%s)" build 2>&1 | grep -E "error:|BUILD " || true)
echo "$RESULT"
case "$RESULT" in *"BUILD SUCCEEDED"*) ;; *) exit 1 ;; esac
echo "App: build/dd/Build/Products/Release/Slipstream.app"
