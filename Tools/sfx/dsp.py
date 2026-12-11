"""What the sound effects are built from (`make.py`): noise with a life of its own in every band, struck metal and stone,
blast waves, echoes off a city, debris, and the desk it all goes through. Needs numpy and scipy."""
import numpy as np
from scipy import signal

SR = 44100
OVER = 4


def secs(s):
    return int(round(s * SR))


def times(n):
    return np.arange(n) / SR


def undb(d):
    return 10 ** (np.asarray(d, float) / 20)


# ---------------------------------------------------------------- noise

def white(n, r):
    return r.standard_normal(n)


def slow(n, r, hz):
    """A slow random wander, about -1 to 1, that changes about `hz` times a second."""
    k = max(4, int(np.ceil(n / SR * hz * 2)) + 4)
    pts = r.standard_normal(k)
    x = np.linspace(1, k - 3, n)
    i = x.astype(int)
    f = x - i
    a, b, c, d = pts[i - 1], pts[i], pts[i + 1], pts[np.minimum(i + 2, k - 1)]
    return (b + 0.5 * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)))) * 0.6


def bands_of(x, centres, width=0.5):
    """`x` split into bands `width` octaves apart that add back up to it, without moving anything in time."""
    n = len(x)
    size = int(2 ** np.ceil(np.log2(n + 2048)))
    sp = np.fft.rfft(x, size)
    f = np.fft.rfftfreq(size, 1 / SR)
    lf = np.log2(np.maximum(f, 1))
    out = []
    for i, c in enumerate(centres):
        d = (lf - np.log2(c)) / width
        w = np.where(np.abs(d) < 1, 0.5 + 0.5 * np.cos(np.pi * np.clip(d, -1, 1)), 0)
        if i == 0:
            w = np.where(d < 0, 1, w) * (f > 12)
        if i == len(centres) - 1:
            w = np.where(d > 0, 1, w)
        out.append(np.fft.irfft(sp * w, size)[:n])
    return out


CENTRES = 31.5 * 2 ** (np.arange(0, 19) * 0.5)


def curve(points, f):
    """A value given at some frequencies, at any: straight lines over log frequency. A number alone is that everywhere."""
    if not isinstance(points, dict):
        return points
    k = sorted(points)
    return np.interp(np.log2(f), np.log2(k), [points[x] for x in k])


def burst(seconds, r, level, t60, attack=0.0004, alive=3.0, slow_part=0.0, slow_t60=None, hold=0.0):
    """A burst of noise with each band's own loudness, length and wander. `level` (dB) and `t60` (s) are given at some
    frequencies; `attack` in seconds, a number or by frequency too. A part of each band (`slow_part`, dB under) may
    go on longer (`slow_t60`)."""
    n = secs(seconds)
    t = times(n)
    out = np.zeros(n)
    for b, c in zip(bands_of(white(n, r), CENTRES), CENTRES):
        g = undb(curve(level, c))
        a = curve(attack, c) if isinstance(attack, dict) else attack
        td = np.maximum(t - hold, 0)
        e = np.exp(-6.9 * td / curve(t60, c))
        if slow_part and slow_t60:
            e += undb(slow_part) * np.exp(-6.9 * td / curve(slow_t60, c))
        e *= np.minimum(1, t / max(a, 1e-5)) ** 0.7
        if alive:
            e *= undb(alive * slow(n, r, min(45, 6 + c / 25)))
        out += b * g * e
    return out


def wash(seconds, r, level, env, alive=3.0, rate=None):
    """Steady noise shaped by `env(t, hz)` in each band: for roars, hisses, wind."""
    n = secs(seconds)
    t = times(n)
    out = np.zeros(n)
    for b, c in zip(bands_of(white(n, r), CENTRES), CENTRES):
        e = env(t, c) * undb(curve(level, c))
        if alive:
            e = e * undb(alive * slow(n, r, rate or min(30, 4 + c / 60)))
        out += b * e
    return out


# ---------------------------------------------------------------- blasts and tones

def blast(seconds, ms, r=None, ground=2.2):
    """The pressure wave of a blast: up at once, down and under in `ms`, and its bounce off the ground `ground` ms on."""
    n = secs(seconds)
    t = times(n)
    T = ms / 1000
    p = (1 - t / T) * np.exp(-1.1 * t / T) * np.minimum(1, t / 0.00004)
    out = p.copy()
    if ground:
        k = secs(ground / 1000)
        out[k:] += 0.55 * lowpass(p, 7000)[: n - k]
    return out


def thump(seconds, f0, f1, fall, t60, attack=0.001, drive=1.0):
    """A falling low note: the weight of a blow. `fall` is how fast its pitch drops (s)."""
    n = secs(seconds)
    t = times(n)
    f = f1 + (f0 - f1) * np.exp(-t / fall)
    x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-6.9 * t / t60) * np.minimum(1, t / attack)
    return saturate(x, drive) if drive > 1 else x


def chirp(seconds, f, env, phase=0.0):
    """A tone whose pitch over time is `f` (an array or function of t), under `env`."""
    n = secs(seconds)
    t = times(n)
    fr = f(t) if callable(f) else f
    e = env(t) if callable(env) else env
    return np.sin(2 * np.pi * np.cumsum(np.broadcast_to(fr, n)) / SR + phase) * e


def modal(seconds, r, freqs, t60, amps=None, spread=0.004, strike_ms=0.8, beat=0.35):
    """Something struck: its modes ringing. `t60` by frequency or a list. Each mode is a pair a hair apart, so it beats."""
    n = secs(seconds)
    t = times(n)
    out = np.zeros(n)
    freqs = np.asarray(freqs, float)
    amps = np.ones(len(freqs)) if amps is None else np.asarray(amps, float)
    for i, f in enumerate(freqs):
        if f > 18000:
            continue
        d = curve(t60, f) if isinstance(t60, dict) else (t60[i] if np.ndim(t60) else t60)
        a = amps[i] * r.uniform(0.6, 1.3)
        e = np.exp(-6.9 * t / d)
        f2 = f * (1 + r.uniform(-spread, spread))
        out += a * e * (np.sin(2 * np.pi * f * t + r.uniform(0, 0.6)) + beat * np.sin(2 * np.pi * f2 * t))
    if strike_ms:
        # What struck it: a short rough blow rather than a perfect tap.
        k = secs(strike_ms / 1000)
        h = r.standard_normal(k) * np.hanning(2 * k)[k:] * 0.6
        h[0] = 1.5
        out = signal.fftconvolve(out, h)[:n]
    return out * np.minimum(1, t / 0.0002)


def plate(r, base, count, aspect=1.7, top=12000):
    """The modes of a sheet of metal: crowded and out of tune with each other, as a real plate's are."""
    f = sorted(base * ((m * m + (k / aspect) ** 2) / (1 + 1 / aspect ** 2)) for m in range(1, 14) for k in range(1, 14))
    f = [x for x in f if x < top]
    if len(f) > count:
        keep = np.unique(np.concatenate([np.arange(min(6, count)), np.sort(r.choice(len(f), count - 6, replace=False))]))
        f = [f[i] for i in keep]
    return np.array(f) * r.uniform(0.985, 1.015, len(f))


def tube(base, count=6):
    """A bar's or pipe's modes."""
    return np.array([base * k for k in (1, 2.757, 5.404, 8.933, 13.34, 18.64)][:count])


# ---------------------------------------------------------------- pieces falling

def grain(r, f, q_ms, kind="stone"):
    """One small piece striking: stone clicks, metal rings, dirt puffs."""
    n = secs(max(0.02, q_ms / 1000 * 5))
    t = times(n)
    e = np.exp(-t / (q_ms / 1000))
    if kind == "metal":
        x = sum(np.sin(2 * np.pi * f * k * t + r.uniform(0, 6)) * a for k, a in ((1, 1), (2.76, 0.6), (5.4, 0.35), (1.51, 0.4)) if f * k < 17000)
        return x * e * 0.5 + r.standard_normal(n) * np.exp(-t / 0.0012) * 0.6
    x = r.standard_normal(n)
    lo, hi = f * 0.55, min(f * 1.9, SR * 0.45)
    x = signal.sosfilt(signal.butter(2, [lo, hi], "band", fs=SR, output="sos"), x) * 2
    if kind == "glass":
        x = x * 0.3 + sum(np.sin(2 * np.pi * f * k * t) * a for k, a in ((1, 1), (2.32, 0.7), (4.25, 0.4)) if f * k < 18000) * 0.6
    return x * e * np.minimum(1, t / 0.0003)


def debris(seconds, r, count, start=0.05, spread=0.6, freqs=(700, 5000), q_ms=(1.5, 9), kind="stone", bounce=0.5, level=1.0):
    """Pieces coming down: `count` of them, thinning out over about `spread` seconds from `start`, some bouncing."""
    n = secs(seconds)
    out = np.zeros(n + secs(0.3))

    def put(at, x, g):
        k = secs(at)
        if 0 <= k < n:
            out[k: k + len(x)] += x[: len(out) - k] * g

    for _ in range(count):
        at = start + r.gamma(1.6, spread / 1.6)
        f = np.exp(r.uniform(np.log(freqs[0]), np.log(freqs[1])))
        q = r.uniform(*q_ms)
        # The last to come down are the small ones: none rings out alone after the rest.
        g = min(1.0, 0.16 * r.pareto(1.6) + 0.06) * undb(-10 * max(0, (at - start) / spread - 0.7))
        put(at, grain(r, f, q, kind), g)
        if r.uniform() < bounce:
            gap, gg = r.uniform(0.05, 0.16), g
            for _ in range(r.integers(1, 5)):
                at += gap
                gap *= r.uniform(0.5, 0.75)
                gg *= r.uniform(0.35, 0.6)
                put(at, grain(r, f * r.uniform(0.9, 1.12), q * 0.8, kind), gg)
    return out[:n] * level


# ---------------------------------------------------------------- places

def street(r, seconds=1.4, near=0.03, gap=(0.03, 0.32), echoes=9, lows=1.1, highs=0.28, diffuse=-20.0, wide=1.0):
    """A city street's answer to a loud sound, in stereo: the fronts of buildings, each at its own distance to one side or
    the other, duller the further, and then everything else at once, its highs gone first."""
    n = secs(seconds)
    out = np.zeros((n, 2))
    t = times(n)
    at = np.sort(r.uniform(gap[0], gap[1], echoes) * r.uniform(0.6, 1.1, echoes))
    for a in at:
        g = 0.5 * (near / (near + a)) ** 0.75 * r.uniform(0.5, 1.0)
        side = r.uniform(-1, 1) * wide
        for ch, s in ((0, -side), (1, side)):
            k = secs(a + 0.0006 * max(0, -s) + r.uniform(0, 0.0015))
            m = min(secs(0.03), n - k)
            if m < 8:
                continue
            # A wall isn't flat: it answers in a small smear.
            smear = r.standard_normal(m) * np.exp(-times(m) / 0.0035) * 0.35
            smear[0] += 1
            out[k: k + m, ch] += lowpass(smear, 9000 / (1 + a * 18)) * g * (0.62 + 0.38 * s)
    for ch in (0, 1):
        d = burst(seconds, r, {60: -3, 250: 0, 1000: -2, 4000: -7, 12000: -16},
                  {40: lows * 1.1, 200: lows, 1000: (lows + highs) / 2, 4000: highs, 14000: highs * 0.45}, attack=near, alive=3.5)
        out[:, ch] += d * undb(diffuse)
    mid = out.mean(axis=1, keepdims=True)
    return mid + (out - mid) * wide


def through(x, ir):
    """A mono sound answered by a place: stereo, and as long as the two together."""
    return np.stack([signal.fftconvolve(x, ir[:, c]) for c in range(ir.shape[1])], axis=1)


# ---------------------------------------------------------------- the desk

def lowpass(x, hz, order=2):
    return signal.sosfilt(signal.butter(order, min(hz, SR * 0.47), "low", fs=SR, output="sos"), x, axis=0)


def highpass(x, hz, order=2):
    return signal.sosfilt(signal.butter(order, hz, "high", fs=SR, output="sos"), x, axis=0)


def bandpass(x, lo, hi, order=2):
    return signal.sosfilt(signal.butter(order, [lo, min(hi, SR * 0.47)], "band", fs=SR, output="sos"), x, axis=0)


def peak_eq(x, f, gain, q=1.0):
    a = 10 ** (gain / 40)
    w = 2 * np.pi * f / SR
    al = np.sin(w) / (2 * q)
    b = np.array([1 + al * a, -2 * np.cos(w), 1 - al * a])
    d = np.array([1 + al / a, -2 * np.cos(w), 1 - al / a])
    return signal.lfilter(b / d[0], d / d[0], x, axis=0)


def shelf(x, f, gain, high=True):
    a = 10 ** (gain / 40)
    w = 2 * np.pi * f / SR
    al = np.sin(w) / 2 * np.sqrt(2)
    c, s = np.cos(w), 2 * np.sqrt(a) * al
    if high:
        b = [a * ((a + 1) + (a - 1) * c + s), -2 * a * ((a - 1) + (a + 1) * c), a * ((a + 1) + (a - 1) * c - s)]
        d = [(a + 1) - (a - 1) * c + s, 2 * ((a - 1) - (a + 1) * c), (a + 1) - (a - 1) * c - s]
    else:
        b = [a * ((a + 1) - (a - 1) * c + s), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - s)]
        d = [(a + 1) + (a - 1) * c + s, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - s]
    b, d = np.array(b), np.array(d)
    return signal.lfilter(b / d[0], d / d[0], x, axis=0)


def saturate(x, drive, even=0.0):
    """Driven like tape, at four times the rate so nothing folds back: thickens it and rounds its peaks."""
    y = signal.resample_poly(x, OVER, 1, axis=0) * drive
    y = np.tanh(y + even * y * y / (1 + y * y)) / np.tanh(drive)
    return signal.resample_poly(y, 1, OVER, axis=0)[: len(x)]


def squash(x, threshold=-18.0, ratio=3.0, attack=0.004, release=0.09):
    """A compressor: what is over `threshold` (dB under the loudest) brought down, so the body comes up."""
    m = x if x.ndim == 1 else np.abs(x).max(axis=1)
    top = np.abs(m).max() + 1e-9
    e = np.abs(m) / top
    hop = 16
    k = np.maximum.reduceat(e, np.arange(0, len(e), hop))
    ca, cr = np.exp(-hop / SR / attack), np.exp(-hop / SR / release)
    g, env = np.zeros(len(k)), 0.0
    for i, v in enumerate(k):
        env = v + (env - v) * (ca if v > env else cr)
        over = 20 * np.log10(max(env, 1e-6)) - threshold
        g[i] = -max(0, over) * (1 - 1 / ratio)
    g = undb(np.interp(np.arange(len(m)), np.arange(len(k)) * hop + hop / 2, g))
    return x * (g if x.ndim == 1 else g[:, None])


def limit(x, ceiling=-0.3, release=0.05):
    """Nothing over `ceiling` dB, seen coming 1.5 ms off."""
    top = undb(ceiling)
    up = np.abs(signal.resample_poly(x, OVER, 1, axis=0))
    up = up if up.ndim == 1 else up.max(axis=1)
    n = len(x)
    pk = up[: n * OVER].reshape(n, OVER).max(axis=1)
    need = np.minimum(1, top / np.maximum(pk, 1e-9))
    ahead = secs(0.0015)
    from scipy.ndimage import minimum_filter1d, uniform_filter1d
    g = minimum_filter1d(need, 2 * ahead + 1)
    c = np.exp(-1 / SR / release)
    if g.min() < 1:
        # Let go slowly.
        rel = g.copy()
        v = 1.0
        for i in range(n):
            v = min(rel[i], 1 + (v - 1) * c)
            rel[i] = v
        g = uniform_filter1d(rel, ahead)
        g = np.minimum(g, need)
    return x * (g if x.ndim == 1 else g[:, None])


def fit(*parts):
    """Layers added together, each (sound, level in dB[, starting at s]); mono ones heard in both ears if any is stereo."""
    n = max(secs(p[2] if len(p) > 2 else 0) + len(p[0]) for p in parts)
    st = any(p[0].ndim == 2 for p in parts)
    out = np.zeros((n, 2) if st else n)
    for p in parts:
        x, g, at = p[0], undb(p[1]), secs(p[2]) if len(p) > 2 else 0
        if st and x.ndim == 1:
            x = x[:, None]
        out[at: at + len(x)] += x * g
    return out


def unit(x):
    """Its loudest at 1, to set layers against each other."""
    return x / (np.abs(x).max() + 1e-12)


def close(x, fade=0.06, fade_in=0.0):
    """Its ends brought to nothing, smoothly."""
    n = len(x)
    k = min(secs(fade), n)
    w = np.ones(n)
    w[n - k:] = 0.5 + 0.5 * np.cos(np.pi * np.arange(k) / k)
    if fade_in:
        j = min(secs(fade_in), n)
        w[:j] *= 0.5 - 0.5 * np.cos(np.pi * np.arange(j) / j)
    return x * (w if x.ndim == 1 else w[:, None])


def trim(x, seconds):
    return x[: secs(seconds)]


def pad(x, seconds):
    n = secs(seconds)
    if len(x) >= n:
        return x[:n]
    return np.concatenate([x, np.zeros((n - len(x),) + x.shape[1:])])


def loop(x, seam=0.4):
    """Made to go round: its overrun of `seam` seconds faded, equally loud all through, into its start."""
    k = secs(seam)
    n = len(x) - k
    a = np.linspace(0, np.pi / 2, k)
    up, down = np.sin(a), np.cos(a)
    if x.ndim == 2:
        up, down = up[:, None], down[:, None]
    out = x[:n].copy()
    out[:k] = x[:k] * up + x[n:] * down
    return out


def darken(x, start, fall, hz=900, left=0.0):
    """Its highs going first, as a big sound's do: from `start` (s) on, all over `hz` fading with a time of `fall`."""
    t = times(len(x))
    k = left + (1 - left) * np.exp(-np.maximum(t - start, 0) / fall)
    if x.ndim == 2:
        k = k[:, None]
    low = lowpass(x, hz, 1)
    return low + (x - low) * k


def mono(x):
    return x if x.ndim == 1 else x.mean(axis=1)


def k_loud(x, window=0.4):
    """The loudest 0.4 s in LUFS, mono heard in both ears (as the critic measures it)."""
    import os
    import sys
    here = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sound_critic")
    if here not in sys.path:
        sys.path.insert(0, here)
    import measure
    return measure.loudness(x if x.ndim == 2 else x[:, None], SR, window)


def desk(x, lufs=None, peak=-0.5, drive=0.0, low_cut=24, squeeze=None):
    """The last of it: what can't be heard cut away, driven, levelled to `lufs` (or to `peak` dB) and held under `peak`."""
    x = highpass(x, low_cut)
    if squeeze:
        x = squash(unit(x), *squeeze)
    if drive:
        x = saturate(unit(x), drive)
    x = unit(x) * undb(peak)
    if lufs is not None:
        for _ in range(4):
            x = limit(x * undb(lufs - k_loud(x)), peak)
    return x
