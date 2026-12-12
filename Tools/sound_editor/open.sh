#!/bin/zsh
# Opens Water's sound editor: exports every sound from this checkout's last build (./build.sh), then serves the editor
# at http://127.0.0.1:8737 and opens it in the browser. Ctrl-C stops it. Saving writes Assets/audio/tweaks.json.
set -e
cd "$(dirname "$0")/../.."
if [ ! -x build/dd/Build/Products/Release/Slipstream.app/Contents/MacOS/Slipstream ]; then
  echo "No build yet: running ./build.sh first"
  ./build.sh
fi
PORT=${PORT:-8737}
( sleep 4; open "http://127.0.0.1:$PORT/" ) &
exec python3 Tools/sound_editor/server.py --port "$PORT" "$@"
