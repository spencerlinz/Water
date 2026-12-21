"""Whisper (whisper.cpp, large-v3-turbo) on a WAV, and a word error rate against what it should say."""
import os, re, subprocess, tempfile
import numpy as np
import soundfile as sf
from math import gcd
from scipy.signal import resample_poly

CLI = os.path.expanduser("~/whisper.cpp/build/bin/whisper-cli")
MODEL = os.path.expanduser("~/whisper.cpp/models/ggml-large-v3-turbo.bin")
# What whisper writes for a word she said rightly: numbers, and words it hears as their twin.
SAME = {"5000": "five thousand", "5,000": "five thousand", "mech": "mech", "meck": "mech", "mek": "mech", "hexes": "hexes",
        "squad mate": "squadmate", "round one": "round won", "phasm": "fazm"}


def words(s):
    s = s.lower()
    for k, v in SAME.items():
        s = s.replace(k, v)
    return re.findall(r"[a-z']+", s)


def hear(path):
    a, sr = sf.read(path, dtype="float32")
    if a.ndim > 1:
        a = a.mean(axis=1)
    g = gcd(16000, sr)
    a = resample_poly(a, 16000 // g, sr // g).astype(np.float32)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as f:
        tmp = f.name
    sf.write(tmp, a, 16000)
    r = subprocess.run([CLI, "-m", MODEL, "-f", tmp, "-nt", "-np", "-l", "en"], capture_output=True, text=True)
    os.unlink(tmp)
    return r.stdout.strip()


def wer(ref, hyp):
    r, h = words(ref), words(hyp)
    d = list(range(len(h) + 1))
    for i in range(1, len(r) + 1):
        prev, d[0] = d[0], i
        for j in range(1, len(h) + 1):
            cur = d[j]
            d[j] = min(d[j] + 1, d[j - 1] + 1, prev + (r[i - 1] != h[j - 1]))
            prev = cur
    return d[len(h)] / max(len(r), 1)


if __name__ == "__main__":
    # python -I heard.py voice.json <set> <dir>: each of the set's lines in <dir> (<id>.wav or <id>@<k>.wav) heard,
    # and its word error.
    import json
    import sys
    group = json.load(open(sys.argv[1]))["sets"][sys.argv[2]]
    text = {line["id"]: line["text"] for line in group["lines"]}
    worst = 0.0
    for name in sorted(os.listdir(sys.argv[3])):
        lid = name[:-4].split("@")[0]
        if not name.endswith(".wav") or lid not in text:
            continue
        said = hear(os.path.join(sys.argv[3], name))
        w = wer(text[lid], said)
        worst = max(worst, w)
        print(f"{name[:-4]}: through the radio, word error {w:.2f}, heard {said!r}", flush=True)
    sys.exit(1 if worst > 0.1 else 0)
