"""The announcer's lines performed with Fish Audio Drama 3 (4-bit MLX), cloned from the designed take.

usage: python -I perform.py voice.json <design.wav> <set> <outdir> [line ids...]

A line id may be <id>@<k>: exactly attempt k of that line, to <outdir>/<id>@<k>.wav, with no retry: how another take is
tried beside the first.

Each line is "[<style>, <cue>] <text>". A line's seed is 9000 + 100*n + 10*i + attempt, n the set's and i the line's
place in it, so a line comes out the same each time. Whisper hears each take; a take with a word wrong is done again
with the next attempt (four at most, the best kept). A set's `takes` names the attempt kept for a line where another
take sounded more like her than the first that passed. Writes <outdir>/<id>.wav, the voice before the radio.
"""
import json
import os
import sys

import mlx.core as mx
import numpy as np
import soundfile as sf
from mlx_audio.tts.utils import load_model
from mlx_audio.utils import load_audio

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import heard  # noqa: E402

voice = json.load(open(sys.argv[1]))
design, name, out = sys.argv[2], sys.argv[3], sys.argv[4]
asked = sys.argv[5:]
group = voice["sets"][name]
known = {line["id"] for line in group["lines"]}
for a in asked:
    if a.split("@")[0] not in known:
        sys.exit(f"no line {a.split('@')[0]!r} in the set {name!r}")
# Each wanted line and the attempts to make of it: None for the usual (its `takes`, else the first that passes).
wanted = {}
for a in asked:
    lid, _, k = a.partition("@")
    wanted.setdefault(lid, []).append(int(k) if k else None)
model = load_model("mlx-community/fish-audio-drama-3-4bit")
ref = np.asarray(load_audio(design, sample_rate=model.sample_rate), dtype=np.float32)
os.makedirs(out, exist_ok=True)
def perform(i, line, fixed):
    chosen = fixed if fixed is not None else group.get("takes", {}).get(line["id"])
    attempts = [chosen] if chosen is not None else range(4)
    stem = line["id"] if fixed is None else f"{line['id']}@{fixed}"
    best = None
    for attempt in attempts:
        seed = 9000 + 100 * group["n"] + 10 * i + attempt
        mx.random.seed(seed)
        chunks, sr = [], None
        for r in model.generate(text=f"[{voice['style']}, {line['cue']}] {line['text']}", ref_audio=ref, ref_text=voice["design_text"]):
            chunks.append(np.array(r.audio, dtype=np.float32).reshape(-1))
            sr = r.sample_rate
        audio = np.concatenate(chunks)
        path = os.path.join(out, f"{stem}.wav")
        sf.write(path, audio, sr)
        said = heard.hear(path)
        w = heard.wer(line["text"], said)
        if best is None or w < best[0]:
            best = (w, audio, sr, said, seed)
        if w <= 0.1:
            break
    w, audio, sr, said, seed = best
    sf.write(os.path.join(out, f"{stem}.wav"), audio, sr)
    print(f"{stem}: seed {seed}, {len(audio) / sr:.2f}s, word error {w:.2f}, heard {said!r}", flush=True)


for i, line in enumerate(group["lines"]):
    if asked and line["id"] not in wanted:
        continue
    for fixed in wanted.get(line["id"], [None]):
        perform(i, line, fixed)
