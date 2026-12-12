#!/bin/zsh
# Sets up the AI sound generator for the sound editor: Stability AI's Stable Audio 3 Small SFX, run on this Mac.
# Everything goes outside the repo, in ~/Library/Application Support/Slipstream/sfx-gen:
#   - the stable-audio-3 code (github.com/Stability-AI/stable-audio-3) and a Python 3.11 venv with its packages
#     (PyTorch 2.7.1 and friends, about 1 GB);
#   - the model itself (stabilityai/stable-audio-3-small-sfx on Hugging Face, about 2.3 GB plus its T5Gemma text
#     encoder), fetched into the Hugging Face cache the first time it runs.
# The model is gated: first accept its terms on https://huggingface.co/stabilityai/stable-audio-3-small-sfx while signed
# in to Hugging Face, then sign in here when this script asks (it runs `hf auth login`; paste your own token there).
# Licence: Stability AI Community License (free under $1M a year in revenue; you own what it makes) plus the Gemma Terms
# of Use for its text encoder. See https://stability.ai/license.
set -e
GEN="$HOME/Library/Application Support/Slipstream/sfx-gen"
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$GEN"
cd "$GEN"
if [ ! -d src ]; then
  git clone --depth 1 https://github.com/Stability-AI/stable-audio-3 src
fi
if [ ! -x venv/bin/python ]; then
  /opt/homebrew/bin/python3.11 -m venv venv
fi
venv/bin/python -m pip install --upgrade pip
venv/bin/python -m pip install -e src soundfile
if ! venv/bin/hf auth whoami >/dev/null 2>&1; then
  echo
  echo "Sign in to Hugging Face (after accepting the model's terms on its page):"
  venv/bin/hf auth login
fi
echo
echo "Fetching the model and making a test sound..."
venv/bin/python -I "$HERE/generate.py" --check
echo "The generator is ready: open the sound editor (Tools/sound_editor/open.sh) and press \"New with AI\" on a sound."
