"""What the sound critic measures of one sound. Needs numpy and scipy."""
import warnings

import numpy as np
from scipy import signal
from scipy.io import wavfile

# A chunk of a WAV other than its sound is no matter.
warnings.filterwarnings("ignore", category=wavfile.WavFileWarning)

THIRDS = np.array([25, 31.5, 40, 50, 63, 80, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, 1000, 1250, 1600, 2000,
                   2500, 3150, 4000, 5000, 6300, 8000, 10000, 12500, 16000])
EPS = 1e-12


def db(x):
    return 10 * np.log10(np.maximum(x, EPS))


def load(path):
    """Samples as floats, (frames, channels), and the rate."""
    sr, x = wavfile.read(path)
    if x.dtype.kind == "i":
        x = x / float(np.iinfo(x.dtype).max)
    x = np.asarray(x, dtype=np.float64)
    if x.ndim == 1:
        x = x[:, None]
    return x, sr


def k_weight(x, sr):
    """ITU-R BS.1770's weighting: a shelf for the head, and a high pass."""
    f0, g, q = 1681.974450955533, 3.999843853973347, 0.7071752369554196
    k = np.tan(np.pi * f0 / sr)
    vh = 10 ** (g / 20)
    vb = vh ** 0.4996667741545416
    a0 = 1 + k / q + k * k
    b = [(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0]
    a = [1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
    y = signal.lfilter(b, a, x, axis=0)
    f0, q = 38.13547087602444, 0.5003270373238773
    k = np.tan(np.pi * f0 / sr)
    a0 = 1 + k / q + k * k
    return signal.lfilter([1, -2, 1], [1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0], y, axis=0)


def loudness(x, sr, window=0.4):
    """The loudest `window` seconds, in LUFS (momentary, by default). A sound shorter than that is as loud as it is spread over
    it, as the ear has it. One channel counts as heard in both ears."""
    y = k_weight(x, sr) ** 2
    e = y.sum(axis=1) * (2 if x.shape[1] == 1 else 1)
    n = int(window * sr)
    e = np.concatenate([np.zeros(n), e, np.zeros(n)])
    c = np.cumsum(e)
    return -0.691 + db((c[n:] - c[:-n]).max() / n)


def integrated(x, sr):
    """Programme loudness, gated (BS.1770-4), for a whole scene."""
    y = k_weight(x, sr) ** 2
    e = y.sum(axis=1) * (2 if x.shape[1] == 1 else 1)
    n, hop = int(0.4 * sr), int(0.1 * sr)
    if len(e) < n:
        return loudness(x, sr)
    c = np.concatenate([[0], np.cumsum(e)])
    b = np.array([(c[i + n] - c[i]) / n for i in range(0, len(e) - n, hop)])
    b = b[b > 10 ** ((-70 + 0.691) / 10)]
    if len(b) == 0:
        return -70.0
    b = b[b > b.mean() * 0.1]
    return -0.691 + db(b.mean())


def third_octaves(x, sr, nfft=2048, hop=256):
    """Energy in third-octave bands over time: (bands, frames), and the time of each frame."""
    pad = np.concatenate([np.zeros(nfft // 2), x, np.zeros(nfft // 2)])
    f, t, z = signal.stft(pad, sr, nperseg=nfft, noverlap=nfft - hop, window="hann", boundary=None, padded=True)
    p = np.abs(z) ** 2
    out = []
    for c in THIRDS:
        lo, hi = c * 2 ** (-1 / 6), c * 2 ** (1 / 6)
        m = (f >= lo) & (f < hi)
        if not m.any():
            m = np.zeros_like(f, bool)
            m[np.argmin(np.abs(f - c))] = True
        out.append(p[m].sum(axis=0))
    return np.array(out), t - nfft / 2 / sr, p, f


def envelope(x, sr, ms=1.0):
    n = max(1, int(sr * ms / 1000))
    m = len(x) // n
    return (x[: m * n].reshape(m, n) ** 2).mean(axis=1)


def decay_time(x, sr, drop, lo=None, hi=None, ms=8):
    """Seconds for the loudest moment to fall by `drop` dB for good (in a band, if given)."""
    if lo:
        x = signal.sosfiltfilt(signal.butter(3, [lo, min(hi, sr * 0.45)], "band", fs=sr, output="sos"), x)
    e = db(envelope(x, sr, ms))
    k = int(e.argmax())
    above = np.nonzero(e[k:] > e[k] - drop)[0]
    return (above[-1] + 1) * ms / 1000 if len(above) else 0.0


def measure(x2, sr, loop=False):
    """Every number the critic judges by, of one sound."""
    m = {}
    stereo = x2.shape[1] > 1
    x = x2.mean(axis=1)
    n = len(x)
    m["seconds"] = n / sr
    m["channels"] = x2.shape[1]
    peak = np.abs(x2).max() if n else 0
    m["peak"] = 20 * np.log10(max(peak, EPS))
    m["true_peak"] = 20 * np.log10(max(np.abs(signal.resample_poly(x2, 4, 1, axis=0)).max(), EPS)) if n else -200
    m["lufs"] = float(loudness(x2, sr))
    # Flat tops: three samples or more in a row stuck at the very top.
    top = np.abs(x) >= peak * 0.999
    runs = np.diff(np.flatnonzero(np.diff(np.concatenate([[0], top.view(np.int8), [0]]))))[::2]
    m["clipped_runs"] = int((runs >= 3).sum())
    e = envelope(x, sr, 1)
    total = float((x ** 2).sum()) + EPS
    m["dc"] = 20 * np.log10(abs(x.mean()) / (np.sqrt((x ** 2).mean()) + EPS) + 1e-6)
    active = e > e.max() * 1e-4
    rms = np.sqrt(e[active].mean()) if active.any() else EPS
    m["crest"] = 20 * np.log10(max(peak, EPS) / max(rms, EPS))

    bands, t, p, f = third_octaves(x, sr)
    per = bands.sum(axis=1)
    whole = per.sum() + EPS
    m["bands_db"] = db(per / per.max())
    m["full_bands"] = int((m["bands_db"] > -30).sum())
    share = lambda lo, hi: float(per[(THIRDS >= lo) & (THIRDS < hi)].sum() / whole)
    m["sub"], m["low"], m["mid"], m["pres"], m["air"] = share(20, 71), share(71, 224), share(224, 1800), share(1800, 5700), share(5700, 20000)
    m["low_db"], m["pres_db"], m["air_db"] = db(m["sub"] + m["low"]), db(m["pres"]), db(m["air"])
    fp = p.sum(axis=1)
    m["subsonic"] = float(fp[f < 22].sum() / (fp.sum() + EPS))
    m["centroid"] = float((f * fp).sum() / (fp.sum() + EPS))

    # The attack: from 20 dB under the loudest millisecond to within 3 dB of it.
    k = int(np.flatnonzero(e >= e.max() * 0.5)[0]) if len(e) else 0
    up = np.flatnonzero(e[: k + 1] > e[k] * 0.01)
    m["attack_ms"] = float(k - up[0]) if len(up) else 0.0
    m["start_ms"] = float(np.flatnonzero(e > e[k] * 1e-3)[0]) if e[k] > 0 else 0.0
    first = e[k: k + 4].sum()
    later = e[k + 10: k + 60].sum() + EPS
    m["punch"] = float(db(first / 4 / (later / 50)))
    m["t20"] = decay_time(x, sr, 20)
    m["t40"] = decay_time(x, sr, 40)
    m["t20_low"], m["t20_high"] = decay_time(x, sr, 20, 60, 250, 12), decay_time(x, sr, 20, 2500, 10000)
    m["dark_tail"] = m["t20_low"] / max(m["t20_high"], 0.004)
    # Cut short: how loud it still is 25 ms from its end (before the last fade), against its loudest 20 ms.
    e20 = envelope(x, sr, 20)
    endk = max(0, n - int(0.045 * sr))
    end = float((x[endk: endk + int(0.02 * sr)] ** 2).mean()) if n > int(0.05 * sr) else 0
    m["end_db"] = float(db(end / (e20.max() + EPS))) if len(e20) else -120.0
    m["first_sample"] = float(abs(x[0]) / (peak + EPS)) if n else 0

    # Life: how far its spectrum changes shape as it goes. One envelope on one filtered noise only ever gets quieter: each
    # band is the same curve. A recording's bands each go their own way.
    spec = db(bands / (bands.max() + EPS))
    w = np.where(spec > -50, 10 ** (spec / 20), 0)
    lev = np.clip(spec, -50, 0)
    if w.sum() > 0 and lev.shape[1] > 6:
        lev = signal.convolve2d(lev, np.ones((1, 5)) / 5, mode="same", boundary="symm")
        row = (lev * w).sum(1, keepdims=True) / (w.sum(1, keepdims=True) + EPS)
        for _ in range(6):
            col = ((lev - row) * w).sum(0, keepdims=True) / (w.sum(0, keepdims=True) + EPS)
            row = ((lev - col) * w).sum(1, keepdims=True) / (w.sum(1, keepdims=True) + EPS)
        m["life"] = float(np.sqrt(((lev - row - col) ** 2 * w).sum() / w.sum()))
    else:
        m["life"] = 0.0

    # Tones: how much of it is in narrow peaks that stand out of their surroundings.
    med = signal.medfilt(fp, 41)
    tonal = fp > med * 40
    m["tonal"] = float(fp[tonal & (f > 60)].sum() / (fp.sum() + EPS))
    # Harsh: what the ear is sorest to (2.3-5.7 kHz), in a narrow peak or as most of the sound.
    sore = (f > 2300) & (f < 5700)
    m["sore"] = float(fp[sore].sum() / (fp.sum() + EPS))
    m["whistle"] = float(fp[sore & tonal].sum() / (fp.sum() + EPS))
    d = np.abs(np.diff(x))
    m["edges"] = float((d > peak * 1.1).sum() / max(m["seconds"], 0.01))
    # White: hiss with as much at the top as in the middle, per hertz, which nothing real has.
    hi = fp[(f > 9000) & (f < 15000)].mean()
    mi = fp[(f > 1000) & (f < 3000)].mean()
    m["white"] = float(db((hi + EPS) / (mi + EPS)))
    if stereo:
        l, r = x2[:, 0], x2[:, 1]
        m["width"] = float(1 - np.dot(l, r) / (np.sqrt(np.dot(l, l) * np.dot(r, r)) + EPS))
    else:
        m["width"] = 0.0

    if loop:
        e10 = envelope(x, sr, 10)
        mid = np.median(e10)
        m["seam_dip"] = float(db(min(e10[-1], e10[0], (x[-441:] ** 2).mean()) / (mid + EPS)))
        m["seam_jump"] = float(abs(x[0] - x[-1]) / (np.percentile(d, 99.9) + EPS))
        g = db(envelope(x, sr, 100))
        m["wander"] = float(g.max() - g.min())
    return m
