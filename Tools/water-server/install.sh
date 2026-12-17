#!/bin/zsh
# Turns on Water's always-on server: a login agent (com.spencerlinz.water-server) that starts it now and at every
# login, and starts it again if it stops. Its log is ~/Library/Logs/Water Server.log. `uninstall.sh` turns it off.
# It needs a game in Applications with the server in it; until then it waits, and never opens the game.
set -e
LABEL=com.spencerlinz.water-server
DIR="$HOME/Library/Application Support/Water Server"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/Water Server.log"
mkdir -p "$DIR" "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cp "$(dirname "$0")/water-server.sh" "$DIR/water-server.sh"
chmod +x "$DIR/water-server.sh"
cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/zsh</string>
    <string>$DIR/water-server.sh</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLIST
plutil -lint "$PLIST" > /dev/null
launchctl bootout "gui/$(id -u)/$LABEL" 2> /dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Water server is on. Its log: $LOG"
