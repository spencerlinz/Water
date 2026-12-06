"""The announcer's voice, designed from its written brief with Qwen3-TTS VoiceDesign: the take every line is cloned from.

usage: python -I design.py voice.json <out.wav>

The same seed gives the same take, to the sample, so it need not be kept: `make.sh` makes it again each time.
"""
import json
import sys

import mlx.core as mx
import numpy as np
import soundfile as sf
from mlx_audio.tts.utils import load_model

voice = json.load(open(sys.argv[1]))
model = load_model("mlx-community/Qwen3-TTS-12Hz-1.7B-VoiceDesign-bf16")
seed = voice["design_seed"]
mx.random.seed(seed)
np.random.seed(seed)
chunks, sr = [], None
for r in model.generate_voice_design(text=voice["design_text"], instruct=voice["brief"], language="English"):
    chunks.append(np.array(r.audio, dtype=np.float32).reshape(-1))
    sr = r.sample_rate
audio = np.concatenate(chunks)
sf.write(sys.argv[2], audio, sr)
print(f"{voice['name']}: {len(audio) / sr:.2f}s at {sr} Hz (seed {seed})", flush=True)
