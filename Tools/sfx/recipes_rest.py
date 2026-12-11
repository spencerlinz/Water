"""Loops (wind, water, engines, the cockpit) and the interface's sounds (`recipes.py`)."""
import numpy as np
import dsp as D
from recipes import sound, steel, cloth, slide


# ---------------------------------------------------------------- loops: each made `seam` too long, then joined to itself

def steady(seconds, r, level, seam=0.8, alive=3.0, rate=6, env=None):
    L = seconds + seam
    return D.loop(D.wash(L, r, level, env or (lambda t, f: np.ones_like(t)), alive=alive, rate=rate), seam)


@sound("m.wind", lufs=-18, peak=-2, loop=True)
def wind(r):
    """Falling: air tearing past the ears, buffeting."""
    n = D.secs(9)
    gust = D.undb(3.0 * D.slow(n, r, 0.7))
    buffet = D.undb(3.5 * D.slow(n, r, 9))
    low = D.wash(9, r, {40: -2, 120: 0, 300: -3, 900: -10, 3000: -22}, lambda t, f: np.ones_like(t), alive=5, rate=11) * buffet
    high = D.wash(9, r, {300: -16, 1200: -4, 3000: 0, 7000: -4, 14000: -14}, lambda t, f: np.ones_like(t), alive=3, rate=5)
    return D.loop(D.fit((D.unit(low * gust), 0), (D.unit(high * gust ** 1.5), -7)), 1.0)


@sound("m.zipwhine", lufs=-18, peak=-2, loop=True)
def zipwhine(r):
    """A trolley's wheels along a cable: a ring with the strand's rasp in it, rising and falling."""
    L = 5.0
    n = D.secs(L)
    f0 = 640 * (1 + 0.012 * D.slow(n, r, 1.5))
    ph = 2 * np.pi * np.cumsum(f0) / D.SR
    strand = 0.5 + 0.5 * np.sin(2 * np.pi * np.cumsum(58 * (1 + 0.03 * D.slow(n, r, 2))) / D.SR)
    tone = sum(a * np.sin(k * ph + r.uniform(0, 6)) * D.undb(3 * D.slow(n, r, 9)) for k, a in ((1, 1), (2.01, 0.5), (3.03, 0.3), (4.7, 0.18), (6.3, 0.1)))
    rasp = D.bandpass(D.white(n, r), 900, 6500) * (0.4 + 0.6 * strand ** 3)
    return D.loop(D.fit((D.unit(tone), -5), (D.unit(rasp), -2), (D.unit(D.bandpass(D.white(n, r), 90, 350)), -10)), 0.8)


@sound("m.scrape", lufs=-19, peak=-2, loop=True)
def scrape(r):
    """Sliding: boots and knees over grit."""
    L = 5.0
    n = D.secs(L)
    drag = D.wash(L, r, {60: -12, 200: -6, 700: -1, 2200: 0, 6000: -4, 13000: -13}, lambda t, f: np.ones_like(t), alive=6, rate=40)
    at = np.zeros(n)
    for _ in range(420):
        g = D.unit(D.grain(r, np.exp(r.uniform(np.log(1400), np.log(7500))), r.uniform(0.6, 2.6)))
        k = r.integers(0, n - len(g))
        at[k: k + len(g)] += g * min(1, 0.2 * r.pareto(1.8))
    return D.loop(D.fit((D.unit(drag), 0), (D.unit(at), -7)), 0.8)


@sound("c.reactor", lufs=-18, peak=-2, loop=True)
def reactor(r):
    """The cockpit: a big machine idling all round you."""
    L = 9.0
    n = D.secs(L)
    t = D.times(n)
    hum = sum(a * np.sin(2 * np.pi * f * t + r.uniform(0, 6)) * D.undb(2.2 * D.slow(n, r, 0.8)) for f, a in ((49, 0.8), (49.6, 0.5), (98.3, 0.6), (147.2, 0.3), (196.5, 0.22), (294.6, 0.12), (391, 0.07)))
    fans = D.wash(L, r, {60: -4, 180: 0, 500: -4, 1500: -11, 5000: -20, 12000: -30}, lambda t, f: np.ones_like(t), alive=2.5, rate=3)
    air = D.wash(L, r, {1500: -8, 4000: 0, 9000: -5}, lambda t, f: np.ones_like(t), alive=2, rate=2)
    coil = np.sin(2 * np.pi * np.cumsum(1870 * (1 + 0.002 * D.slow(n, r, 1))) / D.SR) * D.undb(5 * D.slow(n, r, 1.2))
    return D.loop(D.fit((D.unit(hum), 0), (D.unit(fans), -5), (D.unit(air), -26), (coil, -37)), 1.0)


@sound("c.servo", lufs=-19, peak=-2, loop=True)
def servo(r):
    """The torso turning: gears under load."""
    L = 4.0
    n = D.secs(L)
    f = 310 * (1 + 0.01 * D.slow(n, r, 5))
    ph = 2 * np.pi * np.cumsum(f) / D.SR
    mesh = sum(a * np.sin(k * ph + r.uniform(0, 6)) * D.undb(2.5 * D.slow(n, r, 16)) for k, a in ((1, 1), (2, 0.7), (3, 0.4), (4.02, 0.3), (5.97, 0.2), (8.1, 0.1)))
    teeth = D.bandpass(D.white(n, r), 700, 4200) * (0.3 + 0.7 * (0.5 + 0.5 * np.sin(ph / 7)) ** 4)
    motor = D.bandpass(D.white(n, r), 70, 260)
    return D.loop(D.saturate(D.unit(D.fit((D.unit(mesh), -2), (D.unit(teeth), -7), (D.unit(motor), -4))), 1.8), 0.6)


@sound("c.spin", lufs=-18, peak=-2, loop=True)
def spin(r):
    """The cannon's barrels going round, between rounds."""
    L = 4.0
    n = D.secs(L)
    turn = np.cumsum(31 * (1 + 0.006 * D.slow(n, r, 3))) / D.SR
    tick = (0.5 + 0.5 * np.cos(2 * np.pi * turn * 6)) ** 8
    metal = D.bandpass(D.white(n, r), 500, 5200) * (0.15 + 0.85 * tick)
    whine = sum(a * np.sin(2 * np.pi * turn * k + r.uniform(0, 6)) for k, a in ((6, 0.5), (12, 0.6), (18, 0.4), (24, 0.5), (36, 0.25), (54, 0.12)))
    low = D.bandpass(D.white(n, r), 60, 220) * (0.6 + 0.4 * np.sin(2 * np.pi * turn))
    return D.loop(D.saturate(D.unit(D.fit((D.unit(metal), -2), (D.unit(whine), -4), (D.unit(low), -5))), 1.6), 0.6)


@sound("smoke.hiss", lufs=-18, peak=-2, loop=True)
def smoke_hiss(r):
    n = D.secs(7)
    sputter = D.undb(2.2 * D.slow(n, r, 14) + 1.5 * D.slow(n, r, 2))
    x = D.wash(7, r, {150: -22, 600: -12, 1800: -3, 4000: 0, 8000: -1, 14000: -7}, lambda t, f: np.ones_like(t), alive=2.5, rate=24)
    return D.loop(x * sputter, 0.8)


@sound("w.babble", lufs=-19, peak=-2, loop=True)
def babble(r):
    """A riffle: water over stones, thousands of bubbles."""
    L = 10.0
    n = D.secs(L)
    out = np.zeros(n)
    for _ in range(2600):
        f = np.exp(r.uniform(np.log(260), np.log(3200)))
        d = 7 / f * r.uniform(0.7, 1.6)
        m = min(D.secs(d * 5), 6000)
        k = r.integers(0, n - m)
        t = D.times(m)
        out[k: k + m] += np.sin(2 * np.pi * f * t * (1 + r.uniform(0.2, 2.2) * t) + r.uniform(0, 6)) * np.exp(-t / d) * np.minimum(1, t / 0.001) * (300 / f) ** 0.4 * r.uniform(0.1, 1)
    rush = D.wash(L, r, {100: -12, 300: -5, 900: -1, 2500: 0, 6000: -4, 13000: -12}, lambda t, f: np.ones_like(t), alive=5, rate=5)
    return D.loop(D.fit((D.unit(out), 0), (D.unit(rush), -5)), 1.0)


@sound("w.roar", lufs=-17, peak=-2, loop=True)
def roar(r):
    x = D.wash(9, r, {40: -4, 110: 0, 300: 0, 900: -3, 2500: -5, 6000: -8, 14000: -16}, lambda t, f: np.ones_like(t), alive=4, rate=7)
    return D.loop(x, 1.0)


@sound("d.engine", lufs=-16, peak=-2, loop=True)
def engine(r):
    """Four turboprops, never quite together, through an airframe."""
    L = 11.0
    n = D.secs(L)
    drone = np.zeros(n)
    for detune in (0, 0.31, -0.22, 0.57):
        ph = 2 * np.pi * np.cumsum((102 + detune) * (1 + 0.0012 * D.slow(n, r, 0.6))) / D.SR
        drone += sum(a * np.sin(k * ph + r.uniform(0, 6)) for k, a in ((1, 1), (2, 0.6), (3, 0.36), (4, 0.22), (5, 0.12), (6, 0.1), (8, 0.06)))
    frame = D.wash(L, r, {35: -2, 80: 0, 250: -3, 800: -8, 2500: -14, 8000: -24}, lambda t, f: np.ones_like(t), alive=3, rate=4)
    air = D.wash(L, r, {400: -10, 1500: -2, 4000: 0, 9000: -7}, lambda t, f: np.ones_like(t), alive=2, rate=2)
    rivets = D.bandpass(D.white(n, r), 900, 3400) * np.clip(D.slow(n, r, 70), 0.4, 2)
    return D.loop(D.saturate(D.unit(D.fit((D.unit(drone), -2), (D.unit(frame), -2), (D.unit(air), -17), (D.unit(rivets), -24))), 1.5), 1.0)


# ---------------------------------------------------------------- the interface: struck glass and soft metal, not oscillators

def bell(hz, seconds, r, bright=1.0, soft=0.0):
    f = np.array([1, 2.0, 2.997, 4.07, 5.4]) * hz
    a = np.array([1, 0.5 * bright, 0.26 * bright, 0.12 * bright, 0.06 * bright])
    d = np.array([1, 0.62, 0.4, 0.24, 0.16]) * seconds
    x = D.modal(seconds * 1.15, r, f, d, a, spread=0.0012, strike_ms=0.7, beat=0.25)
    if soft:
        x = x * np.minimum(1, D.times(len(x)) / soft)
    return D.unit(x)


def airy(x, r, db=-15, seconds=0.5):
    """A little space round it, in stereo."""
    ir = D.street(r, seconds=seconds, near=0.01, gap=(0.008, 0.06), echoes=10, lows=0.3, highs=0.35, diffuse=-12)
    wet = D.highpass(D.through(x, ir), 300)
    return D.fit((x, 0), (D.unit(wet), db))


def chime(notes, r, bright=1.0, length=0.5, gap_db=0.0):
    return D.fit(*[(bell(hz, length * k, r, bright), g, at) for at, hz, k, g in notes])


@sound("pingPlace", lufs=-21, peak=-2)
def ping_place(r):
    return D.close(airy(chime([(0, 1046.5, 0.5, -3), (0.07, 1567.98, 1, 0)], r, 0.8, 0.45), r), 0.2)


@sound("pingEnemy", lufs=-18, peak=-1.5)
def ping_enemy(r):
    def hard(hz, s):
        return D.unit(D.saturate(bell(hz, s, r, 1.8), 2.5))
    return D.close(airy(D.fit((hard(740, 0.12), -2), (hard(740, 0.12), -2, 0.075), (hard(987.77, 0.4), 0, 0.15), (steel(r, 1600, 0.08), -14)), r), 0.15)


@sound("pingReply", lufs=-22, peak=-2)
def ping_reply(r):
    return D.close(airy(bell(587.33, 0.32, r, 0.6, soft=0.006), r), 0.12)


@sound("pingCancel", lufs=-22, peak=-2)
def ping_cancel(r):
    return D.close(airy(chime([(0, 1046.5, 0.5, -1), (0.06, 783.99, 0.8, -2)], r, 0.7, 0.3), r), 0.12)


@sound("buy", lufs=-21, peak=-2)
def buy(r):
    coin = D.modal(0.4, r, np.array([4180, 5630, 7220, 8890]), [0.16, 0.12, 0.08, 0.06], [1, 0.7, 0.5, 0.3], strike_ms=0.4)
    return D.close(airy(D.fit((chime([(0, 1318.5, 0.5, -2), (0.06, 1760, 1, 0)], r, 0.9, 0.4), 0), (D.unit(coin), -15, 0.055), (cloth(0.15, r), -20)), r), 0.15)


@sound("knock", takes=2, lufs=-18, peak=-1.5)
def knock(r):
    return D.close(airy(D.fit((D.thump(0.35, 170, 80, 0.025, 0.15, drive=1.6), -3), (chime([(0, 880, 0.6, -1), (0.1, 659.25, 1, 0)], r, 1.1, 0.4), -2), (steel(r, 1800, 0.08), -9)), r), 0.2)


@sound("knockedDown", lufs=-14, peak=-0.8)
def knocked_down(r):
    """You, put down: the blow, and the world sliding away under you."""
    t = D.times(D.secs(1.6))
    fall = sum(D.chirp(1.6, f * np.exp(-t * 0.55), np.clip(t / 0.06, 0, 1) * np.exp(-t / 0.42)) * a for f, a in ((392, 1), (394, 0.8), (588, 0.4), (785, 0.2)))
    under = D.wash(1.6, r, {50: 0, 160: -3, 500: -12, 3000: -38}, lambda t, f: np.clip(t / 0.05, 0, 1) * np.exp(-t / 0.4))
    hit = D.burst(1.6, r, {60: 0, 200: 0, 800: -4, 4000: -12}, {60: 0.4, 800: 0.12, 4000: 0.05}, attack=0.001)
    return D.close(airy(D.fit((D.unit(hit), 0), (D.thump(1.6, 105, 40, 0.06, 0.5, drive=2.2), -2), (D.unit(under), -8), (D.unit(D.lowpass(fall, 1800)), -13)), r, -16, 0.8), 0.5)


@sound("revived", lufs=-18, peak=-1.5)
def revived(r):
    breath = D.wash(0.6, r, {300: -12, 1200: 0, 4000: -3, 10000: -10}, lambda t, f: np.exp(-((t - 0.16) / 0.1) ** 2), alive=4)
    return D.close(airy(D.fit((chime([(0, 523.25, 0.5, -3), (0.12, 659.25, 0.6, -2), (0.24, 783.99, 1, 0)], r, 0.8, 0.6), 0), (D.unit(breath), -18)), r, -13), 0.25)


@sound("armed", lufs=-18, peak=-1.5)
def armed(r):
    return D.close(airy(D.fit((chime([(0, 880, 0.4, -2), (0.13, 1174.7, 0.4, -1), (0.26, 1568, 1, 0)], r, 1.4, 0.6), 0), (steel(r, 1200, 0.1), -10)), r), 0.25)


@sound("defused", lufs=-18, peak=-1.5)
def defused(r):
    return D.close(airy(chime([(0, 1568, 0.4, -1), (0.16, 1174.7, 0.5, -1), (0.32, 880, 1, 0)], r, 1.0, 0.7), r), 0.25)


@sound("win", lufs=-17, peak=-1.5)
def win(r):
    return D.close(airy(chime([(0, 523.25, 0.6, -3), (0.13, 659.25, 0.6, -3), (0.26, 783.99, 0.7, -2), (0.39, 1046.5, 1, 0), (0.39, 523.25, 1, -6), (0.39, 783.99, 1, -6)], r, 0.9, 1.1), r, -11, 0.9), 0.4)


@sound("lose", lufs=-17, peak=-1.5)
def lose(r):
    return D.close(airy(D.lowpass(chime([(0, 392, 0.6, -2), (0.2, 329.6, 0.7, -1), (0.4, 261.6, 1.1, 0), (0.4, 130.8, 1.2, -5)], r, 0.7, 1.0), 3000), r, -11, 0.9), 0.4)


@sound("radio", lufs=-21, peak=-2)
def radio(r):
    """A squad radio opening: the key, a breath of static, two tones through a cheap speaker."""
    n = D.secs(0.4)
    t = D.times(n)
    static = D.bandpass(D.white(n, r), 500, 3400) * np.clip(D.slow(n, r, 60), 0.3, 2) * np.where(t < 0.36, 1, 0)
    tone = np.where(t < 0.1, np.sin(2 * np.pi * 1180 * t), np.where((t > 0.13) & (t < 0.24), np.sin(2 * np.pi * 1480 * t), 0))
    tone = D.bandpass(D.saturate(D.lowpass(tone, 4000), 2), 450, 3200)
    return D.close(D.fit((D.unit(static), -13), (D.unit(tone), -2, 0.03), (steel(r, 2600, 0.06), -10), (steel(r, 2400, 0.06), -14, 0.33)), 0.03)


@sound("beep", lufs=-19, peak=-2)
def beep(r):
    """The bomb's beep: a piezo in a metal box."""
    n = D.secs(0.13)
    t = D.times(n)
    x = sum(np.sin(2 * np.pi * 1760 * k * t) * a for k, a in ((1, 1), (3, 0.28), (5, 0.1), (2, 0.06))) * np.minimum(1, t / 0.002) * np.clip((0.09 - t) / 0.012, 0, 1)
    box = D.modal(0.13, r, [620, 1130, 2270], 0.06)
    return D.close(D.fit((D.unit(x), 0), (D.unit(box), -18)), 0.03)


@sound("locking", lufs=-22, peak=-3)
def locking(r):
    t = D.times(D.secs(0.1))
    x = (np.sin(2 * np.pi * 1250 * t) + 0.3 * np.sin(2 * np.pi * 2500 * t) + 0.15 * np.sin(2 * np.pi * 3750 * t)) * np.minimum(1, t / 0.002) * np.exp(-t / 0.022)
    return D.close(x, 0.03)


@sound("locked", lufs=-19, peak=-2)
def locked(r):
    t = D.times(D.secs(0.14))
    x = sum(np.sin(2 * np.pi * 1900 * k * t) * a for k, a in ((1, 1), (2, 0.45), (3, 0.28), (4, 0.12))) * np.minimum(1, t / 0.002) * np.clip((0.11 - t) / 0.02, 0, 1)
    return D.close(D.saturate(x, 1.5), 0.02)


@sound("mechTargeted", lufs=-18, peak=-2)
def targeted(r):
    def b(hz):
        t = D.times(D.secs(0.12))
        return (np.sin(2 * np.pi * hz * t) + 0.4 * np.sin(4 * np.pi * hz * t) + 0.2 * np.sin(6 * np.pi * hz * t)) * np.minimum(1, t / 0.004) * np.clip((0.1 - t) / 0.02, 0, 1)
    return D.close(airy(D.fit((D.unit(b(1500)), -1), (D.unit(b(1900)), 0, 0.14)), r, -18, 0.3), 0.06)
