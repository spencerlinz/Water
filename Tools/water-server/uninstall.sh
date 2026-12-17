#!/bin/zsh
# Turns off Water's always-on server (`install.sh`): stops it, removes the login agent and the copy of the game it ran.
# The log stays, at ~/Library/Logs/Water Server.log.
LABEL=com.spencerlinz.water-server
launchctl bootout "gui/$(id -u)/$LABEL" 2> /dev/null
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf "$HOME/Library/Application Support/Water Server"
echo "Water server is off."
