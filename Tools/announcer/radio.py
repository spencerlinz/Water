"""The squad radio the announcer speaks over: a narrow band, crunch, hiss while she talks, a squelch click at each end.

usage: python -I radio.py <in.wav> <out.wav>

Fixed seeds: the same voice in gives the same radio out, to the sample. Writes two equal channels; `make.sh` folds
them to one in the .m4a.
"""
import sys

import numpy as np
import soundfile as sf
from scipy.signal import butter, fftconvolve, sosfilt


def band(x, sr, lo=None, hi=None, order=2):
    if lo:
        x = sosfilt(butter(order, lo, "high", fs=sr, output="sos"), x)
    if hi:
        x = sosfilt(butter(order, hi, "low", fs=sr, output="sos"), x)
    return x


def compress(x, sr, thresh_db=-24.0, ratio=4.0, attack=0.004, release=0.15):
    a_att, a_rel = np.exp(-1 / (attack * sr)), np.exp(-1 / (release * sr))
    env = np.zeros_like(x)
    e = 0.0
    ax = np.abs(x)
    for i in range(len(x)):
        c = a_att if ax[i] > e else a_rel
        e = c * e + (1 - c) * ax[i]
        env[i] = e
    over = np.maximum(20 * np.log10(np.maximum(env, 1e-6)) - thresh_db, 0)
    return x * 10 ** (-(over - over / ratio) / 20)


def room(sr, seconds, seed, hi=5000):
    rng = np.random.default_rng(seed)
    n = int(seconds * sr)
    t = np.arange(n) / sr
    ir = band(rng.standard_normal(n) * np.exp(-t * 6.9 / seconds), sr, hi=hi)
    ir[: int(0.01 * sr)] = 0
    return ir / np.sqrt(np.sum(ir ** 2))


def main():
    src, dst = sys.argv[1], sys.argv[2]
    x, sr = sf.read(src, dtype="float64")
    if x.ndim > 1:
        x = x.mean(axis=1)
    x = band(x / max(np.max(np.abs(x)), 1e-6) * 0.5, sr, lo=70)
    tail = int(3.2 * sr)
    xp = np.pad(x, (int(0.4 * sr), tail))
    lead = int(0.4 * sr)
    # The band, squeezed and driven into crunch.
    v = band(xp, sr, lo=380, hi=3300, order=4)
    v = compress(v, sr, -28, 6)
    v = v / np.max(np.abs(v))
    v = np.tanh(3.2 * v) / np.tanh(3.2)
    # Hiss while the key is down, and the squelch as it goes down and up.
    rng = np.random.default_rng(5)
    speech = np.nonzero(np.abs(xp) > 0.01)[0]
    s0, s1 = (speech[0], speech[-1]) if len(speech) else (lead, len(xp) - tail)
    hiss = band(rng.standard_normal(len(xp)), sr, lo=800, hi=6000) * 0.035
    gate = np.zeros(len(xp))
    gate[max(0, s0 - int(0.12 * sr)): s1 + int(0.15 * sr)] = 1
    v = v + hiss * gate
    for at in (max(0, s0 - int(0.12 * sr)), s1 + int(0.15 * sr)):
        n = int(0.05 * sr)
        burst = band(rng.standard_normal(n), sr, lo=1200, hi=5000) * np.exp(-np.arange(n) / (0.012 * sr)) * 0.6
        v[at: at + n] += burst[: len(v) - at]
    # The handset's little box.
    v = v + fftconvolve(v, room(sr, 0.25, 3))[: len(v)] * 0.08
    y = np.stack([v, v], axis=1)
    loud = np.max(np.abs(y), axis=1)
    on = np.nonzero(loud > 1e-3 * loud.max())[0]
    y = y[on[0]: on[-1] + 1] if len(on) else y
    y = y / np.max(np.abs(y)) * 10 ** (-1 / 20)
    sf.write(dst, y.astype(np.float32), sr)


main()
