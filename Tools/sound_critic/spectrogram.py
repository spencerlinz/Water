"""Spectrograms and waveforms of sounds, as PNGs, many to a sheet. Needs numpy, scipy and Pillow."""
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy import signal

# Black through violet, orange and yellow to white.
STOPS = [(0, (4, 4, 12)), (0.25, (60, 15, 110)), (0.5, (180, 45, 95)), (0.72, (248, 140, 40)), (0.9, (252, 222, 120)), (1, (255, 255, 245))]
LUT = np.array([[np.interp(i / 255, [s[0] for s in STOPS], [s[1][c] for s in STOPS]) for c in range(3)] for i in range(256)], dtype=np.uint8)


def font(size):
    for p in ("/System/Library/Fonts/SFNSMono.ttf", "/System/Library/Fonts/Menlo.ttc"):
        try:
            return ImageFont.truetype(p, size)
        except OSError:
            pass
    return ImageFont.load_default()


def panel(x, sr, title, w=420, h=250, span=None, note=""):
    """One sound: its waveform above, and below its spectrogram, 40 Hz to 18 kHz on a log scale, 80 dB deep."""
    img = Image.new("RGB", (w, h), (18, 18, 24))
    d = ImageDraw.Draw(img)
    d.text((4, 2), title, fill=(235, 235, 235), font=font(12))
    if note:
        d.text((4, 16), note, fill=(255, 170, 90), font=font(10))
    top, wave, left = 30, 40, 34
    span = span or max(len(x) / sr, 0.05)
    cols = w - left - 4
    # The waveform, its peaks.
    per = span * sr / cols
    for c in range(cols):
        a, b = int(c * per), int((c + 1) * per) + 1
        if a >= len(x):
            break
        s = x[a:b]
        y0 = top + wave / 2 - np.clip(s.max(), -1, 1) * wave / 2
        y1 = top + wave / 2 - np.clip(s.min(), -1, 1) * wave / 2
        d.line([(left + c, y0), (left + c, max(y1, y0 + 1))], fill=(120, 200, 255))
    sy, sh = top + wave + 4, h - top - wave - 18
    nfft = 2048
    hop = max(32, int(span * sr / cols / 1.5))
    pad = np.concatenate([np.zeros(nfft // 2), x, np.zeros(nfft // 2)])
    f, t, z = signal.stft(pad, sr, nperseg=nfft, noverlap=nfft - min(hop, nfft // 2), window="hann", boundary=None, padded=True)
    p = 20 * np.log10(np.abs(z) + 1e-9)
    freqs = np.geomspace(40, 18000, sh)[::-1]
    fi = np.clip(np.interp(freqs, f, np.arange(len(f))), 0, len(f) - 1).astype(int)
    ti = np.clip(np.linspace(0, span, cols) / ((t[1] - t[0]) if len(t) > 1 else 1), 0, 1e9)
    img_db = np.full((sh, cols), -200.0)
    ok = ti < p.shape[1] - 1
    img_db[:, ok] = p[np.ix_(fi, ti[ok].astype(int))]
    # Tilted 3 dB an octave, so a natural fall-off towards the top looks even.
    img_db += 3 * np.log2(freqs / 1000)[:, None]
    hi = img_db.max()
    v = np.clip((img_db - hi + 80) / 80, 0, 1)
    img.paste(Image.fromarray(LUT[(v * 255).astype(np.uint8)]), (left, sy))
    for fr, s in ((100, "100"), (1000, "1k"), (10000, "10k")):
        y = sy + np.interp(np.log(fr), [np.log(40), np.log(18000)], [sh, 0])
        d.line([(left - 3, y), (left, y)], fill=(160, 160, 160))
        d.text((2, y - 6), s, fill=(160, 160, 160), font=font(10))
    step = next(s for s in (0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5) if span / s <= 8)
    k = 0
    while k * step <= span:
        xx = left + k * step / span * cols
        d.text((xx, h - 13), f"{k * step:g}", fill=(160, 160, 160), font=font(9))
        k += 1
    return img


def sheet(panels, path, across=4):
    if not panels:
        return
    w, h = panels[0].size
    rows = (len(panels) + across - 1) // across
    img = Image.new("RGB", (w * across + 4 * (across - 1), h * rows + 4 * (rows - 1)), (40, 40, 46))
    for i, p in enumerate(panels):
        img.paste(p, ((i % across) * (w + 4), (i // across) * (h + 4)))
    img.save(path)
