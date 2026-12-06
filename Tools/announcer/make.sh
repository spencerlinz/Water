#!/bin/zsh
# Makes the announcer's lines in her voice, the way the game's were made (README, "The announcer").
#   Tools/announcer/make.sh <set> [line ids...]        sets in voice.json: mech_royale, matches, zombies
# Writes <work>/m4a/<id>.m4a to copy into Assets/audio/announcer/ (<work> is $ANNOUNCER_WORK, else a new temporary
# folder). Needs the models and their venv in ~/Library/Application Support/LOTRGameMaker/tts (Qwen3-TTS VoiceDesign
# and Fish Audio Drama 3, MLX) and whisper.cpp with large-v3-turbo in ~/whisper.cpp. A new line goes in a set in
# voice.json (at the end, so the others keep their seeds), or in a new set with an n of its own.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
TTS="$HOME/Library/Application Support/LOTRGameMaker/tts"
PY="$TTS/venv/bin/python"
export HF_HOME="$TTS/hf" HF_HUB_OFFLINE=1
WORK="${ANNOUNCER_WORK:-$(mktemp -d -t announcer)}"
mkdir -p "$WORK/raw" "$WORK/radio" "$WORK/m4a"
# The models' chatter (warnings, loading) goes to a log, so there is no need to pipe this script's output (which
# would hide its exit code); on a failure the end of the log is shown.
LOG="$WORK/stderr.log"
: > "$LOG"
trap 'echo "make.sh failed; the end of $LOG:"; tail -20 "$LOG"' ERR
"$PY" -I "$HERE/design.py" "$HERE/voice.json" "$WORK/design.wav" 2>> "$LOG"
"$PY" -I "$HERE/perform.py" "$HERE/voice.json" "$WORK/design.wav" "$1" "$WORK/raw" "${@:2}" 2>> "$LOG"
for f in "$WORK"/raw/*.wav; do
  n=$(basename "$f" .wav)
  "$PY" -I "$HERE/radio.py" "$f" "$WORK/radio/$n.wav" 2>> "$LOG"
  afconvert -f m4af -d aac -b 128000 -c 1 "$WORK/radio/$n.wav" "$WORK/m4a/$n.m4a"
done
"$PY" -I "$HERE/heard.py" "$HERE/voice.json" "$1" "$WORK/radio" 2>> "$LOG"
echo "Lines: $WORK/m4a (copy into Assets/audio/announcer/)"
