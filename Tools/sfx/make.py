"""Makes the game's sound effects: `Assets/audio/sfx/<name>.<take>.caf` (Apple Lossless), which `AudioSystem` plays in place of the
sound of that name it would have made itself.

    python3.11 Tools/sfx/make.py [name ...]      all of them, or those whose names start so
    python3.11 Tools/sfx/make.py --wav <dir> ... as WAVs, to listen to

Each take has its own seed, so a sound comes out the same every time it is made. Needs numpy and scipy, and macOS's
afconvert.
"""
import json
import os
import subprocess
import sys
import tempfile
import zlib
from concurrent.futures import ProcessPoolExecutor

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np  # noqa: E402
from scipy.io import wavfile  # noqa: E402

import dsp as D  # noqa: E402
import levels  # noqa: E402
import recipes  # noqa: E402,F401
import recipes_big  # noqa: E402,F401
import recipes_rest  # noqa: E402,F401

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
OUT = os.path.join(ROOT, "Assets", "audio", "sfx")


def one(job):
    name, k, out, wav = job
    s = recipes.SOUNDS[name]
    r = np.random.default_rng(zlib.crc32(f"{name}.{k}".encode()))
    x = s["fn"](r)
    x = D.desk(x, lufs=s["lufs"], peak=s["peak"], drive=s["drive"], low_cut=s["low_cut"])
    if not s["loop"]:
        # Nothing before it starts, and nothing after it has gone.
        e = np.abs(D.mono(x))
        last = np.flatnonzero(e > 10 ** (-72 / 20))
        x = D.close(x[: min(len(x), last[-1] + D.secs(0.03))], 0.02)
    y = np.clip(x, -1, 1) * 32767 + (np.random.default_rng(1).random(x.shape) - np.random.default_rng(2).random(x.shape))
    y = np.round(np.clip(y, -32768, 32767)).astype(np.int16)
    path = os.path.join(out, f"{name}.{k}." + ("wav" if wav else "caf"))
    if wav:
        wavfile.write(path, D.SR, y)
    else:
        with tempfile.NamedTemporaryFile(suffix=".wav") as t:
            wavfile.write(t.name, D.SR, y)
            subprocess.run(["afconvert", "-f", "caff", "-d", "alac", t.name, path], check=True)
    return name, k, len(x) / D.SR, D.k_loud(x), 20 * np.log10(np.abs(x).max()), os.path.getsize(path)


def main():
    args = sys.argv[1:]
    wav = "--wav" in args
    out = OUT
    if wav:
        i = args.index("--wav")
        out = args[i + 1]
        del args[i: i + 2]
    os.makedirs(out, exist_ok=True)
    names = [n for n in recipes.SOUNDS if not args or any(n.startswith(a) for a in args)]
    jobs = [(n, k, out, wav) for n in names for k in range(recipes.SOUNDS[n]["takes"])]
    total = 0
    loud = {}
    with ProcessPoolExecutor(max(2, (os.cpu_count() or 4) // 3)) as pool:
        for name, k, s, l, pk, size in pool.map(one, jobs, chunksize=4):
            total += size
            loud.setdefault(name, []).append(l)
            if k == 0:
                print(f"{name:26s} {recipes.SOUNDS[name]['takes']} takes  {s:5.2f} s  {l:6.1f} LUFS  {pk:5.1f} dB")
    if not wav:
        # What the game turns each file up or down by, to the loudness it has in the mix.
        path = os.path.join(out, "levels.json")
        gains = json.load(open(path)) if os.path.exists(path) else {}
        gains.update({n: round(levels.GAME[n] - float(np.mean(l)), 2) for n, l in loud.items() if n in levels.GAME})
        with open(path, "w") as f:
            json.dump(gains, f, indent=0, sort_keys=True)
        for n in loud:
            if n not in levels.GAME:
                print(f"no loudness for {n} in levels.py: played as its file is")
    print(f"{len(jobs)} files, {total / 1e6:.1f} MB, in {os.path.normpath(out)}")


if __name__ == "__main__":
    main()
