#!/bin/zsh
# Water's always-on server (`DedicatedServer`), as the login agent com.spencerlinz.water-server runs it (`install.sh`
# sets that up). It runs a copy of the game in Applications kept beside this script, never the game itself, so the game
# can be opened, played and replaced by a new build as usual. When Applications gets another build, the server stops
# once nobody is playing, the agent starts this again, and it comes back on the new one.
set -u
APP=/Applications/Water.app
HOME_DIR="$HOME/Library/Application Support/Water Server"
COPY="$HOME_DIR/Water.app"
FLAG=--dedicated-server
say() { echo "$(date '+%Y-%m-%d %H:%M:%S')  $*" }
build_of() { /usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$1/Contents/Info.plist" 2>/dev/null }

mkdir -p "$HOME_DIR"
installed=$(build_of "$APP")
if [[ -z "$installed" ]]; then
  say "no Water in Applications: looking again in a minute"
  sleep 60
  exit 1
fi
if [[ "$(build_of "$COPY")" != "$installed" ]]; then
  # A game from before the server would open its window instead: it is never started with the flag.
  if ! grep -q -a -e "$FLAG" "$APP/Contents/MacOS/Slipstream"; then
    say "build $installed in Applications has no server in it: looking again in five minutes"
    sleep 300
    exit 1
  fi
  say "copying build $installed from Applications"
  rm -rf "$COPY.new"
  if ! ditto "$APP" "$COPY.new" || ! codesign --verify "$COPY.new" 2>/dev/null; then
    say "couldn't copy it: trying again in a minute"
    rm -rf "$COPY.new"
    sleep 60
    exit 1
  fi
  rm -rf "$COPY"
  mv "$COPY.new" "$COPY"
fi
exec "$COPY/Contents/MacOS/Slipstream" "$FLAG"
