#!/bin/zsh
# Builds Slipstream with the installed Xcode and signs the build with this Mac's Slipstream update key, so that it can
# be passed on to friends from inside the game (UPDATE FROM HOST). The key is Slipstream's own, never Strike's.
set -e
cd "$(dirname "$0")"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
KEY="$HOME/Library/Application Support/Slipstream/update-signing.key"
PUBLIC=Slipstream/Net/UpdatePublicKey.swift
# The first build on the Mac that makes them: a key, and its public half in the source.
if grep -q 'publicKey = ""' "$PUBLIC"; then
  swift Tools/update_key.swift "$KEY" "$PUBLIC"
fi
xcodegen generate --quiet
# The bundle's version is when it was built: a later build is a newer one.
RESULT=$(xcodebuild -project Slipstream.xcodeproj -scheme Slipstream -configuration Release -derivedDataPath build/dd CURRENT_PROJECT_VERSION="$(date +%s)" build 2>&1 | grep -E "error:|BUILD " || true)
echo "$RESULT"
# A build that failed leaves the last one where it was: it is not signed again as if it were new.
case "$RESULT" in *"BUILD SUCCEEDED"*) ;; *) exit 1 ;; esac
APP=build/dd/Build/Products/Release/Slipstream.app
if [ -f "$KEY" ]; then
  "$APP/Contents/MacOS/Slipstream" --sign-build || echo "warning: the build was not signed: friends can't be updated to it from inside the game"
else
  echo "warning: no update key at $KEY: this build can't be passed on to friends from inside the game"
fi
echo "App: $APP"
