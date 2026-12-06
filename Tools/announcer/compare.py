"""New announcer lines beside the ones the game has: does she sound like herself, and does whisper hear every word.

usage: python -I compare.py voice.json <Assets/audio/announcer> <new m4a dir> [--preview <out.m4a>]

For the shipped lines it prints the range (lowest / middle / highest) of each measure; for each new line (<id>.m4a or
<id>@<k>.m4a, heard as the game has it, after the AAC) the same measures, with a ! by any outside the shipped range,
and what whisper hears:
  level     RMS in dBFS (the radio treatment sets every peak at -1 dB, so this is how dense the line is)
  centroid  the spectrum's centre of weight inside the radio band, in Hz: low is dark or breathy, high is bright
  f0        the middle pitch, in Hz, found in the radio band's harmonics
  pace      words a second of speech
  spectrum  how far the line's long-term spectrum is from the shipped lines' average, in dB
A line is like her when it sits inside the shipped range on all of them and whisper hears it word for word. One just
outside on one measure is worth another take or two (`make.sh <set> <id>@1 <id>@2`), keeping whichever sits nearest the
middle. --preview writes two shipped lines then each new one, with gaps, to listen to.
"""
import json
import os
import subprocess
import sys
import tempfile

import numpy as np
import soundfile as sf
from scipy.signal import welch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import heard  # noqa: E402

args = sys.argv[1:]
preview = None
if "--preview" in args:
    k = args.index("--preview")
    preview = args[k + 1]
    del args[k:k + 2]
voice_path, ship_dir, new_dir = args
voice = json.load(open(voice_path))
text = {line["id"]: line["text"] for group in voice["sets"].values() for line in group["lines"]}
tmp = tempfile.mkdtemp(prefix="announcer-compare-")


def decode(m4a):
    out = os.path.join(tmp, os.path.basename(os.path.dirname(m4a)) + "_" + os.path.basename(m4a)[:-4] + ".wav")
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@44100", "-c", "1", m4a, out], check=True)
    x, sr = sf.read(out, dtype="float64")
    return out, x, sr


def frames(x, sr):
    n = int(0.02 * sr)
    e = np.array([np.sqrt(np.mean(x[i * n:(i + 1) * n] ** 2)) for i in range(len(x) // n)])
    return e > 0.1 * e.max(), n


def pitch(x, sr):
    voiced, fn = frames(x, sr)
    n = int(0.04 * sr)
    found = []
    for i in range(0, len(x) - n, n // 2):
        if not voiced[min(i // fn, len(voiced) - 1)]:
            continue
        seg = x[i:i + n] * np.hanning(n)
        ac = np.correlate(seg, seg, "full")[n - 1:]
        lo, hi = int(sr / 320), int(sr / 75)
        k = lo + np.argmax(ac[lo:hi])
        if ac[k] > 0.35 * ac[0]:
            found.append(sr / k)
    return float(np.median(found)) if found else 0.0


def measure(x, sr, words):
    voiced, fn = frames(x, sr)
    f, p = welch(x, sr, nperseg=2048)
    keep = (f > 200) & (f < 6000)
    ltas = 10 * np.log10(p[keep] + 1e-12)
    return {
        "level": 20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-9),
        "centroid": float(np.sum(f[keep] * p[keep]) / np.sum(p[keep])),
        "f0": pitch(x, sr),
        "pace": words / max(voiced.sum() * fn / sr, 0.1),
        "ltas": ltas - ltas.max(),
    }


ship = {}
for name in sorted(os.listdir(ship_dir)):
    lid = name[:-4]
    if name.endswith(".m4a") and lid in text:
        path, x, sr = decode(os.path.join(ship_dir, name))
        ship[lid] = dict(measure(x, sr, len(heard.words(text[lid]))), path=path)
mean = np.mean([s["ltas"] for s in ship.values()], axis=0)
for s in ship.values():
    s["spectrum"] = float(np.sqrt(np.mean((s["ltas"] - mean) ** 2)))
keys = ["level", "centroid", "f0", "pace", "spectrum"]
fmt = {"level": "%.1f", "centroid": "%.0f", "f0": "%.0f", "pace": "%.2f", "spectrum": "%.2f"}
span = {k: (min(s[k] for s in ship.values()), float(np.median([s[k] for s in ship.values()])), max(s[k] for s in ship.values())) for k in keys}
print(f"her {len(ship)} shipped lines (lowest / middle / highest):")
for k in keys:
    print(f"  {k:9s} " + " / ".join(fmt[k] % v for v in span[k]))
print()
news = []
worst = 0.0
for name in sorted(os.listdir(new_dir)):
    lid = name[:-4].split("@")[0]
    if not name.endswith(".m4a") or lid not in text:
        continue
    path, x, sr = decode(os.path.join(new_dir, name))
    m = measure(x, sr, len(heard.words(text[lid])))
    m["spectrum"] = float(np.sqrt(np.mean((m["ltas"] - mean) ** 2)))
    said = heard.hear(path)
    w = heard.wer(text[lid], said)
    worst = max(worst, w)
    cells = []
    for k in keys:
        lo, _, hi = span[k]
        out = k != "spectrum" and not lo <= m[k] <= hi or k == "spectrum" and m[k] > hi
        cells.append(f"{k} " + fmt[k] % m[k] + ("!" if out else ""))
    print(f"{name[:-4]:16s} {len(x) / sr:.2f}s  " + "  ".join(cells) + f"  word error {w:.2f} {said!r}")
    news.append((x, sr))
if preview and news:
    parts = []
    for lid in ("back_in", "last_one"):
        if lid in ship:
            x, sr = sf.read(ship[lid]["path"], dtype="float64")
            parts += [x, np.zeros(int(0.8 * sr))]
    for x, sr in news:
        parts += [x, np.zeros(int(0.7 * sr))]
    wav = os.path.join(tmp, "preview.wav")
    sf.write(wav, np.concatenate(parts), 44100)
    subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", "-b", "160000", "-c", "1", wav, preview], check=True)
    print(f"\npreview (two of hers, then the new): {preview}")
sys.exit(1 if worst > 0.1 else 0)
