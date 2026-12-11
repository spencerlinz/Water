"""Explosions and the mechs (`recipes.py` has the small sounds)."""
import numpy as np
import dsp as D
import guns
from recipes import SOUNDS, sound, steel, cloth, slide, swish, thud  # noqa: F401


# ---------------------------------------------------------------- explosions

def explosion(r, seconds, size, crack=0.0, rocks=40, fire=-10.0, street_db=-9.0, low_from=95, low_to=30, low_db=-9.0):
    """A blast: its wave, a wall of sound that darkens as it opens, the ground heaving, fire, what it threw coming down,
    and the city answering. `size` stretches all of it."""
    wave = D.unit(D.blast(seconds, 2.2 * size, ground=4))
    snap = D.burst(seconds, r, {300: -8, 2000: 0, 8000: -1, 16000: -4}, {300: 0.05, 3000: 0.025, 16000: 0.012}, attack=0.00005, alive=0)
    body = D.burst(seconds, r, {35: -7, 70: -2, 150: 0, 400: 0, 1200: -2, 4000: -5, 12000: -12},
                   {40: 1.3 * size, 120: 0.95 * size, 400: 0.6 * size, 1500: 0.36 * size, 5000: 0.22 * size, 14000: 0.1 * size},
                   attack={40: 0.006, 400: 0.002, 4000: 0.0006}, alive=5, slow_part=-11, slow_t60={40: 3.2 * size, 300: 2.0 * size, 2000: 1.0 * size, 12000: 0.4 * size})
    low = D.thump(seconds, low_from, low_to, 0.09 * size, 0.85 * size, attack=0.003, drive=2.6)
    burn = D.wash(seconds, r, {80: -4, 300: 0, 900: -2, 3000: -8, 9000: -16},
                  lambda t, f: np.minimum(1, t / 0.06) * np.exp(-t / (0.34 * size * (1 + 120 / f))), alive=8, rate=26)
    dry = D.fit((wave, -2), (D.unit(snap), -5 + crack), (D.unit(body), 0), (low, low_db), (D.unit(burn), fire))
    dry = D.saturate(D.unit(dry), 3.4, even=0.2)
    dry = D.fit((dry, -1.5), (D.unit(D.fit((wave, 0), (D.unit(snap), -3 + crack))), -2))
    ir = D.street(r, seconds=min(seconds, 2.6), near=0.03, gap=(0.04, 0.5), echoes=12, lows=1.1 * size, highs=0.35, diffuse=-15)
    wet = D.highpass(D.trim(D.through(D.lowpass(dry, 7000), ir), seconds), 60)
    bits = D.debris(seconds, r, rocks, 0.16, 0.45 * size, (500, 5500), (1.5, 8), "stone", 0.6)
    tin = D.debris(seconds, r, rocks // 7, 0.3, 0.6 * size, (900, 3600), (6, 22), "metal", 0.6)
    sand = D.wash(seconds, r, {400: -22, 1800: -4, 5000: 0, 12000: -8}, lambda t, f: np.minimum(1, t / 0.2) * np.exp(-t / (0.5 * size)), alive=8, rate=50)
    place = lambda x, s: D.through(x, np.array([[1 - max(0, s)], [1 + min(0, s)]]).T)
    x = D.fit((dry, 0), (wet / np.abs(wet).max(), street_db), (place(D.unit(bits), -0.35), -19), (place(D.unit(tin), 0.4), -25), (D.unit(sand), -27))
    x = D.squash(D.unit(x), -20, 2.4, 0.005, 0.22)
    x = D.darken(x, 0.12 * size, 0.42 * size, 800, left=0.03)
    return D.close(D.trim(x, seconds), seconds * 0.35)


@sound("boom", takes=3, lufs=-9.5, peak=-0.3)
def boom(r):
    return explosion(r, 4.0, 1.5, rocks=80)


@sound("frag", takes=4, lufs=-11.5, peak=-0.3)
def frag(r):
    return explosion(r, 2.4, 0.8, crack=3, rocks=46, fire=-18, street_db=-8, low_from=120, low_to=42, low_db=-14)


@sound("flashbang", takes=2, lufs=-12, peak=-0.3)
def flashbang(r):
    """All crack: magnesium, a hard report off every wall, next to no weight."""
    wave = D.unit(D.blast(1.6, 0.7))
    snap = D.burst(1.6, r, {400: -5, 2000: 0, 8000: 1, 16000: 0}, {400: 0.07, 3000: 0.05, 16000: 0.03}, attack=0.00003, alive=1)
    body = D.burst(1.6, r, {100: -8, 300: -1, 1000: 0, 4000: -2, 14000: -8}, {100: 0.25, 1000: 0.14, 8000: 0.08}, attack=0.0002)
    fizz = D.debris(1.6, r, 60, 0.03, 0.25, (4000, 11000), (0.5, 2), "stone", 0)
    dry = D.saturate(D.unit(D.fit((wave, 0), (D.unit(snap), -1), (D.unit(body), -2), (D.thump(1.6, 220, 80, 0.02, 0.12), -7))), 3)
    wet = D.trim(D.through(dry, D.street(r, seconds=1.4, gap=(0.02, 0.2), echoes=14, lows=0.6, highs=0.35, diffuse=-12)), 1.6)
    return D.close(D.fit((dry, 0), (D.unit(wet), -6), (D.unit(fizz), -20)), 0.5)


@sound("megaboom", takes=1, lufs=-8.5, peak=-0.3, low_cut=22)
def megaboom(r):
    """A hex's bomb: the flash of it, the ground coming up, and the sky rolling for eight seconds."""
    a = explosion(r, 8.0, 3.2, rocks=160, fire=-7, street_db=-7, low_from=80, low_to=24)
    roll = D.wash(8.0, r, {35: 0, 80: 0, 180: -4, 500: -12, 2000: -26}, lambda t, f: np.minimum(1, t / 0.5) * np.exp(-np.maximum(t - 0.4, 0) / (2.2 if f < 120 else 1.4)), alive=9, rate=3.5)
    # A second, deeper blow as what it lifted comes down.
    second = explosion(r, 5.0, 2.2, crack=-14, rocks=60, street_db=-8, low_from=60, low_to=24)
    x = D.fit((a, 0), (D.unit(roll), -7), (D.lowpass(second, 1800), -8, 0.62))
    return D.close(D.trim(x, 8.0), 2.5)


@sound("plasmaHit", takes=4, lufs=-15, peak=-0.8)
def plasma_hit(r):
    """A bolt bursting: a crack of electricity, hot metal spitting, and a push of air."""
    z = zap(r, 0.9, 1900, 140, 0.03, rough=3.5)
    crack = D.burst(0.9, r, {100: -6, 600: 0, 3000: -1, 10000: -3}, {100: 0.3, 600: 0.16, 4000: 0.1, 14000: 0.06}, attack=0.0001, alive=5, slow_part=-14, slow_t60={100: 0.6, 8000: 0.5})
    spit = D.debris(0.9, r, 70, 0.02, 0.2, (3000, 11000), (0.4, 1.8), "stone", 0.1)
    return D.close(D.saturate(D.unit(D.fit((D.unit(crack), 0), (D.unit(z), -4), (D.thump(0.9, 110, 44, 0.04, 0.3, drive=2), -7), (D.unit(spit), -12))), 1.6), 0.3)


def zap(r, seconds, f0, f1, fall, rough=2.0):
    """An electric discharge: a tone falling fast, torn by its own sidebands and never quite steady."""
    n = D.secs(seconds)
    t = D.times(n)
    f = f1 + (f0 - f1) * np.exp(-t / fall)
    wob = 1 + 0.06 * D.slow(n, r, 60)
    ph = 2 * np.pi * np.cumsum(f * wob) / D.SR
    e = np.exp(-t / (fall * 3.2 + 0.05))
    x = np.sin(ph + rough * e * np.sin(ph * 0.5 + 0.7) + 0.6 * rough * e * np.sin(ph * 1.497))
    x2 = np.sin(ph * 1.006 + rough * 0.8 * e * np.sin(ph * 0.501))
    buzz = D.bandpass(D.white(n, r), 2500, 9000) * np.clip(D.slow(n, r, 130), 0, 2)
    y = (x + 0.7 * x2) * e * np.minimum(1, t / 0.0008) + 0.5 * buzz * np.exp(-t / 0.09)
    return D.saturate(D.unit(D.lowpass(y, 11000)), 1.8)


@sound("smoke.pop", takes=2, lufs=-18, peak=-1)
def smoke_pop(r):
    jet = D.wash(1.4, r, {200: -20, 900: -6, 3000: 0, 8000: -1, 15000: -6}, lambda t, f: np.clip((t - 0.03) / 0.14, 0, 1) * (0.55 + 0.45 * np.exp(-t / 0.35)), alive=4, rate=28)
    pop = D.burst(1.4, r, {100: -6, 400: 0, 2000: -2, 9000: -5}, {100: 0.16, 1000: 0.07, 9000: 0.03}, attack=0.0002)
    can = D.modal(0.5, r, np.array([430, 985, 1610, 2480]), {400: 0.2, 2500: 0.1})
    return D.close(D.fit((D.unit(pop), 0), (D.unit(can), -8), (D.thump(0.3, 230, 90, 0.02, 0.1), -4), (D.unit(jet), -13)), 0.5)


# ---------------------------------------------------------------- the mechs' guns

def cannon_core(r, seconds=0.7):
    """A rotary cannon's round: 25 mm going off at the end of a machine's arm."""
    wave = D.unit(D.blast(seconds, 1.3 * r.uniform(0.95, 1.05), ground=3))
    snap = D.burst(seconds, r, {300: -8, 2500: 0, 9000: 0, 16000: -3}, {300: 0.03, 3000: 0.016, 14000: 0.008}, attack=0.00004, alive=0)
    body = D.burst(seconds, r, {40: -15, 90: -7, 220: -1, 500: 2, 1400: 1, 4000: -2, 12000: -9}, {40: 0.3, 120: 0.24, 400: 0.15, 1500: 0.095, 5000: 0.055, 14000: 0.03},
                   attack=0.0003, alive=3, slow_part=-16, slow_t60={60: 0.7, 600: 0.45, 5000: 0.2})
    low = D.thump(seconds, 125 * r.uniform(0.96, 1.04), 44, 0.03, 0.26, attack=0.001, drive=2.6)
    # The barrel cluster and the arm it hangs from, rung by it.
    frame = D.modal(seconds, r, D.plate(r, 190, 20, top=4200), {200: 0.28, 800: 0.2, 3500: 0.08}, np.linspace(1, 0.35, 20), strike_ms=1.2)
    links = np.zeros(D.secs(seconds))
    for at in (0.026, 0.047):
        c = guns.clack(r, 2100 * r.uniform(0.95, 1.05), 0.07)
        k = D.secs(at + r.uniform(-0.003, 0.003))
        links[k: k + len(c)] += c
    x = D.fit((wave, -1), (D.unit(snap), -5), (D.unit(body), 0), (low, -14), (D.unit(frame), -7))
    x = D.saturate(D.unit(x), 3.2, even=0.2)
    return D.fit((x, -2), (D.unit(D.fit((wave, 0), (D.unit(snap), -3))), -2), (D.unit(links), -17))


@sound("mech.cannon.near", takes=5, lufs=-13.5, peak=-0.5)
def cannon(r):
    x = cannon_core(r)
    wet = D.mono(D.trim(D.through(x, D.street(r, seconds=0.7, echoes=8, gap=(0.03, 0.22), lows=0.6, highs=0.2, diffuse=-17)), 0.7))
    return D.close(D.squash(D.unit(D.fit((x, 0), (D.unit(D.highpass(wet, 90)), -11))), -18, 2.2, 0.003, 0.1), 0.3)


@sound("mech.cannon.own", takes=5, lufs=-13.5, peak=-0.5)
def cannon_own(r):
    x = cannon_core(r, 0.8)
    wet = D.highpass(D.trim(D.through(x, D.street(r, seconds=0.8, echoes=10, gap=(0.02, 0.2), lows=0.55, highs=0.2, diffuse=-16)), 0.8), 110)
    return D.close(D.squash(D.unit(D.fit((x, 0), (D.unit(wet), -10))), -20, 2.4, 0.003, 0.1), 0.35)


@sound("mech.cannon.mid", takes=5, lufs=-14.5, peak=-0.8)
def cannon_mid(r):
    x = D.lowpass(cannon_core(r), 3800)
    wet = D.mono(D.trim(D.through(x, D.street(r, seconds=0.8, near=0.04, gap=(0.04, 0.3), echoes=9, lows=0.6, highs=0.2, diffuse=-15)), 0.8))
    return D.close(D.fit((D.unit(x), 0), (D.unit(D.highpass(wet, 80)), -7)), 0.4)


@sound("mech.cannon.far", takes=5, lufs=-16, peak=-1)
def cannon_far(r):
    x = D.lowpass(cannon_core(r), 900, 3)
    wet = D.lowpass(D.mono(D.trim(D.through(x, D.street(r, seconds=1.0, near=0.12, gap=(0.12, 0.5), echoes=7, lows=0.7, highs=0.2, diffuse=-14)), 1.0)), 600)
    return D.close(D.fit((D.unit(x), 0), (D.unit(D.highpass(wet, 45)), -5)), 0.5)


@sound("mech.mechRocket.near", takes=4, lufs=-14.5, peak=-0.6)
def rocket(r):
    """A rocket leaving its pod: the kick of it lighting, and the motor tearing away into the distance."""
    L = 1.7
    n = D.secs(L)
    t = D.times(n)
    kick = D.burst(L, r, {50: -1, 160: 0, 600: -3, 2500: -5, 10000: -10}, {60: 0.35, 400: 0.2, 3000: 0.1, 12000: 0.05}, attack=0.0004)
    # The motor: a torn roar, its top going first as it goes away, its pitch sinking.
    motor = D.wash(L, r, {60: -6, 150: -1, 450: 0, 1300: 0, 3500: -3, 8000: -7, 15000: -13},
                   lambda t, f: np.clip(t / 0.05, 0, 1) * np.exp(-np.maximum(t - 0.08, 0) / (0.16 + 0.3 * (500 / (f + 250)))), alive=4, rate=60)
    crackle = np.zeros(n)
    for at in np.cumsum(r.exponential(0.006, 260)):
        k = D.secs(at + 0.03)
        if k + 60 < n:
            crackle[k: k + 60] += r.uniform(-1, 1) * r.pareto(2.2) * np.exp(-np.arange(60) / 9)
    crackle = D.bandpass(crackle, 400, 7000) * np.exp(-t / 0.3) * np.clip(t / 0.04, 0, 1)
    tube = D.bandpass(D.white(n, r), 260, 420) * np.exp(-t / 0.09)
    x = D.fit((D.unit(kick), -1), (D.unit(motor), 0), (D.unit(crackle), -7), (D.unit(tube), -9), (D.thump(L, 120, 46, 0.05, 0.35, drive=2.2), -7))
    x = D.saturate(D.unit(x), 2.4)
    wet = D.mono(D.trim(D.through(x, D.street(r, seconds=1.2, echoes=8, lows=0.7, highs=0.25, diffuse=-16)), L))
    return D.close(D.fit((x, 0), (D.unit(D.highpass(wet, 100)), -12)), 0.5)


@sound("plasma", takes=5, lufs=-14, peak=-0.5)
def plasma(r):
    """The ANVIL's fist: a capacitor letting go. A falling tear of electricity over a blow you feel."""
    z = zap(r, 0.7, 2300 * r.uniform(0.94, 1.06), 130, 0.038, rough=2.6)
    punch = D.burst(0.7, r, {60: -2, 160: 0, 500: -3, 2000: -5, 8000: -8}, {60: 0.3, 400: 0.16, 2000: 0.09, 9000: 0.05}, attack=0.0003, alive=4)
    low = D.thump(0.7, 135, 46, 0.035, 0.34, drive=2.4)
    arcs = D.debris(0.7, r, 26, 0.02, 0.13, (3500, 10000), (0.3, 1.6), "stone", 0)
    t = D.times(D.secs(0.7))
    hum = np.sin(2 * np.pi * 110 * t + 1.6 * np.sin(2 * np.pi * 220.7 * t)) * np.exp(-t / 0.14) * (0.7 + 0.3 * D.slow(len(t), r, 24))
    x = D.saturate(D.unit(D.fit((D.unit(z), 0), (D.unit(punch), -2), (low, -6), (D.unit(arcs), -13), (hum, -14))), 1.8)
    wet = D.mono(D.trim(D.through(x, D.street(r, seconds=0.7, echoes=7, gap=(0.03, 0.2), lows=0.5, highs=0.25, diffuse=-17)), 0.7))
    return D.close(D.fit((x, 0), (D.unit(D.highpass(wet, 120)), -13)), 0.3)


@sound("sniperShot", takes=2, lufs=-10.5, peak=-0.3)
def sniper_shot(r):
    """SYLVARA's rifle: a rail gun. A whip of electricity, a crack that splits the sky, and thunder going away."""
    L = 2.6
    z = zap(r, L, 5200, 90, 0.016, rough=1.6)
    crack = D.burst(L, r, {200: -6, 1200: 0, 5000: 0, 14000: -2}, {200: 0.25, 1500: 0.1, 8000: 0.05, 16000: 0.03}, attack=0.00003, alive=1)
    body = D.burst(L, r, {40: -5, 120: -1, 400: 0, 1500: -1, 6000: -7}, {40: 1.1, 200: 0.7, 1500: 0.35, 8000: 0.14}, attack=0.0005, alive=4, slow_part=-12, slow_t60={40: 2.2, 400: 1.5, 4000: 0.5})
    dry = D.fit((D.unit(D.blast(L, 1.6)), 0), (D.unit(crack), -2), (D.unit(z), -6), (D.unit(body), -1), (D.thump(L, 120, 34, 0.06, 0.7, drive=2.6), -8))
    dry = D.fit((D.saturate(D.unit(dry), 3), -1), (D.unit(crack), -5))
    wet = D.mono(D.trim(D.through(dry, D.street(r, seconds=2.4, gap=(0.06, 0.6), echoes=13, lows=1.4, highs=0.4, diffuse=-13)), L))
    return D.close(D.squash(D.unit(D.fit((dry, 0), (D.unit(D.highpass(wet, 60)), -7))), -20, 2.2, 0.004, 0.2), 0.9)


# ---------------------------------------------------------------- the mechs' bodies

FEET = {
    # weight (dB), the note it lands on, how long it rolls, its plate's note, its hydraulics' pitch and loudness
    "0": dict(low=(92, 36), t=0.42, plate=175, weight=0, hiss=2600, hyd=-21, size=1.0),
    "1": dict(low=(78, 33), t=0.55, plate=120, weight=2, hiss=1700, hyd=-19, size=1.25),
    "2": dict(low=(120, 50), t=0.30, plate=290, weight=-3, hiss=3800, hyd=-24, size=0.8),
    "3": dict(low=(70, 31), t=0.66, plate=100, weight=3, hiss=1400, hyd=-19, size=1.45),
    "4": dict(low=(135, 58), t=0.24, plate=360, weight=-5, hiss=4400, hyd=-26, size=0.65),
}


def mech_step(r, v, landing=False):
    """Tons of it coming down: the ground taking it, the plates of the foot, what is under it crushed, and the pistons."""
    z = v["size"] * (1.5 if landing else 1)
    L = 0.75 + 0.45 * z
    w = v["weight"]
    f0, f1 = v["low"]
    low = D.thump(L, f0 * r.uniform(0.95, 1.05), f1, 0.035 * z, v["t"] * (1.4 if landing else 1), attack=0.004, drive=2.4)
    hit = D.burst(L, r, {40: -6 + w, 90: -1 + w * 0.5, 220: 1, 600: 0, 1800: -4, 6000: -10, 14000: -20},
                  {40: 0.5 * z, 150: 0.34 * z, 600: 0.2 * z, 2500: 0.12 * z, 10000: 0.06 * z}, attack={40: 0.008, 400: 0.003, 4000: 0.001}, alive=5, slow_part=-15, slow_t60={40: 1.2 * z, 600: 0.6 * z, 5000: 0.3 * z})
    modes = D.plate(r, v["plate"], 24, aspect=1.5, top=3200)
    ring = D.modal(L, r, modes, {100: 0.5 * z, 500: 0.32 * z, 2500: 0.12}, np.linspace(1, 0.3, len(modes)), strike_ms=2.5)
    crush = D.debris(L, r, int((26 if landing else 14) * z), 0.012, 0.13 * z, (350, 3800), (1.5, 7), "stone", 0.35)
    grit = D.wash(L, r, {200: -14, 900: -2, 3000: 0, 9000: -9}, lambda t, f: np.minimum(1, t / 0.012) * np.exp(-t / (0.09 * z)), alive=7, rate=55)
    n = D.secs(L)
    t = D.times(n)
    # The knee taking the weight: oil pushed through a valve.
    at = r.uniform(0.07, 0.12) * z
    hiss = D.wash(L, r, {300: -24, v["hiss"] * 0.6: -3, v["hiss"]: 0, v["hiss"] * 2.2: -6, 15000: -20},
                  lambda t, f: np.clip((t - at) / 0.04, 0, 1) * np.exp(-np.maximum(t - at, 0) / (0.11 * z)), alive=4, rate=30)
    servo = D.chirp(L, (190 - 70 * np.clip((t - at) / 0.3, 0, 1)) * (1 + 0.004 * D.slow(n, r, 18)), np.clip((t - at) / 0.05, 0, 1) * np.exp(-np.maximum(t - at, 0) / 0.11))
    servo = D.saturate(servo + 0.4 * D.bandpass(D.white(n, r), 300, 900) * np.abs(servo), 2)
    x = D.fit((low, -6), (D.unit(hit), 0), (D.unit(ring), -8), (D.unit(crush), -11), (D.unit(grit), -14), (D.unit(hiss), v["hyd"]), (D.unit(servo), v["hyd"] - 3))
    if landing:
        x = D.fit((x, 0), (D.unit(hit), -5, 0.06), (low, -13, 0.065), (D.unit(D.debris(L, r, 40, 0.08, 0.35, (400, 4500), (1.5, 8), "stone", 0.6)), -16))
    x = D.saturate(D.unit(x), 1.7)
    if landing:
        x = D.darken(x, 0.12 * z, 0.22 * z, 700, left=0.04)
    return D.close(D.trim(x, L), L * 0.4)


for _k, _v in FEET.items():
    sound(f"mech.step{_k}.near", takes=6, lufs=-14.5 + _v["weight"] * 0.7, peak=-0.8)(lambda r, v=_v: mech_step(r, v))
    sound(f"mech.land{_k}.near", takes=4, lufs=-11.5 + _v["weight"] * 0.4, peak=-0.4, low_cut=34)(lambda r, v=_v: mech_step(r, v, landing=True))


@sound("mech.hullHit0.near", takes=5, lufs=-19, peak=-1)
def hull0(r):
    """Small arms on your hull, heard from inside it: ticks on thick plate."""
    parts = []
    at = 0.0
    for _ in range(r.integers(2, 4)):
        f = D.plate(r, r.uniform(420, 640), 12, top=4500)
        tick = D.fit((D.unit(D.modal(0.3, r, f, {400: 0.12, 3000: 0.05}, np.linspace(1, 0.4, len(f)), strike_ms=0.4)), -3), (D.unit(D.burst(0.3, r, {100: -3, 500: 0, 2500: -4, 8000: -12}, {100: 0.06, 3000: 0.02})), 0))
        parts.append((tick, -r.uniform(0, 5), at))
        at += r.uniform(0.018, 0.05)
    return D.close(D.lowpass(D.fit(*parts), 6000), 0.12)


@sound("mech.hullHit1.near", takes=4, lufs=-15.5, peak=-0.8)
def hull1(r):
    f = D.plate(r, r.uniform(200, 260), 22, top=4500)
    ring = D.modal(0.9, r, f, {200: 0.6, 800: 0.35, 3500: 0.13}, np.linspace(1, 0.35, len(f)), strike_ms=1.2)
    blow = D.burst(0.9, r, {50: -2, 140: 0, 500: -2, 2000: -6, 8000: -14}, {50: 0.3, 500: 0.13, 4000: 0.05}, attack=0.0004)
    return D.close(D.saturate(D.unit(D.fit((D.unit(blow), 0), (D.unit(ring), -4), (D.thump(0.9, 120, 55, 0.03, 0.22, drive=2), -6))), 1.5), 0.3)


@sound("mech.hullHit2.near", takes=3, lufs=-11.5, peak=-0.4)
def hull2(r):
    """A heavy blow: the whole machine rung like a bell, and its frame groaning as it takes it."""
    L = 1.6
    n = D.secs(L)
    t = D.times(n)
    f = D.plate(r, 86, 30, top=3800)
    ring = D.modal(L, r, f, {90: 1.3, 400: 0.7, 3000: 0.2}, np.linspace(1, 0.35, len(f)), strike_ms=3)
    blow = D.burst(L, r, {35: -4, 100: 0, 350: 1, 1200: -1, 5000: -7, 12000: -14}, {40: 0.9, 300: 0.4, 2000: 0.2, 9000: 0.09}, attack=0.0006, alive=5, slow_part=-14, slow_t60=1.2)
    # Metal bending: it sticks and slips.
    slip = np.zeros(n)
    at = 0.14
    while at < 1.0:
        k = D.secs(at)
        slip[k] += r.uniform(0.4, 1)
        at += r.uniform(0.009, 0.026) * (1 + at)
    groan = D.unit(sum(np.convolve(slip, np.sin(2 * np.pi * fr * D.times(D.secs(0.12))) * np.exp(-D.times(D.secs(0.12)) / 0.03))[:n] for fr in (148, 263, 417)))
    groan *= np.clip((t - 0.1) / 0.15, 0, 1) * np.exp(-t / 0.45)
    bits = D.debris(L, r, 20, 0.12, 0.4, (900, 3800), (4, 16), "metal", 0.6)
    return D.close(D.saturate(D.unit(D.fit((D.unit(blow), 0), (D.unit(ring), -5), (D.thump(L, 105, 34, 0.05, 0.6, drive=2.6), -7), (groan, -14), (D.unit(bits), -20))), 1.8), 0.5)


@sound("mech.mechSwing.near", takes=3, lufs=-17, peak=-1)
def mech_swing(r):
    s = swish(r, 0.9, 0.34, 0.13, 160, 1500)
    s2 = swish(r, 0.9, 0.36, 0.09, 900, 5000)
    t = D.times(D.secs(0.9))
    mot = D.saturate(D.chirp(0.9, 110 + 160 * np.clip(t / 0.35, 0, 1), np.clip(t / 0.04, 0, 1) * np.exp(-np.maximum(t - 0.3, 0) / 0.1)) * (0.7 + 0.3 * D.slow(len(t), r, 40)), 3)
    return D.close(D.fit((D.unit(s), 0), (D.unit(s2), -10), (D.unit(D.bandpass(mot, 90, 2400)), -15)), 0.2)


def big_strike(r, punch):
    L = 1.9
    f = D.plate(r, 110 if punch else 230, 30, top=6000)
    ring = D.modal(L, r, f, {120: 1.0, 600: 0.6, 4000: 0.22} if punch else {250: 1.2, 1500: 0.7, 5000: 0.35}, np.linspace(1, 0.35, len(f)), strike_ms=2 if punch else 1)
    blow = D.burst(L, r, {40: 0, 120: 1, 400: 0, 1500: -3, 6000: -8, 14000: -16}, {40: 0.7, 400: 0.32, 2500: 0.16, 10000: 0.08}, attack=0.0004, alive=5, slow_part=-13, slow_t60=0.9)
    tear = D.wash(L, r, {400: -16, 1500: -3, 4000: 0, 9000: -4}, lambda t, hz: np.clip(t / 0.01, 0, 1) * np.exp(-t / (0.06 if punch else 0.22)), alive=8, rate=90)
    bits = D.debris(L, r, 34, 0.08, 0.45, (700, 4200), (4, 20), "metal", 0.7)
    x = D.fit((D.unit(blow), 0), (D.unit(ring), -6), (D.thump(L, 120, 38, 0.05, 0.6, drive=2.6), -8), (D.unit(tear), -12 if punch else -7), (D.unit(bits), -18))
    return D.close(D.saturate(D.unit(x), 1.9), 0.6)


sound("mech.mechPunch.near", takes=3, lufs=-11.5, peak=-0.4)(lambda r: big_strike(r, True))
sound("mech.mechSword.near", takes=3, lufs=-12, peak=-0.4)(lambda r: big_strike(r, False))


@sound("vent", takes=2, lufs=-17, peak=-1)
def vent(r):
    """Steam let go: a valve, a scream of it that breaks up as the pressure falls."""
    steam = D.wash(2.4, r, {150: -16, 500: -7, 1500: -2, 4000: 0, 9000: -2, 15000: -7}, lambda t, f: np.clip(t / 0.03, 0, 1) * np.exp(-t / (0.34 + 0.4 * (1500 / (f + 900)))), alive=5, rate=34)
    low = D.wash(2.4, r, {60: 0, 150: -3, 500: -14}, lambda t, f: np.clip(t / 0.05, 0, 1) * np.exp(-t / 0.5), alive=5)
    return D.close(D.fit((D.unit(steam), 0), (steel(r, 700, 0.25, 0.4), -6), (D.unit(low), -10)), 0.7)


@sound("mech.buildingCrash.near", takes=2, lufs=-9.5, peak=-0.3)
def building(r):
    """A building coming down: the blow, floor after floor, a river of masonry, and dust settling long after."""
    L = 6.0
    first = explosion(r, 3.5, 1.5, crack=-8, rocks=40, fire=-30, street_db=-9, low_from=70, low_to=26)
    parts = [(first, 0)]
    at = 0.3
    for i in range(6):
        at += r.uniform(0.2, 0.42)
        b = explosion(r, 1.8, 0.7 * r.uniform(0.8, 1.2), crack=-12, rocks=16, fire=-40, street_db=-12, low_from=74, low_to=r.uniform(30, 44))
        parts.append((D.lowpass(b, 3200), -4 - i * 1.3 + r.uniform(-1.5, 1), at))
    river = D.wash(L, r, {50: -2, 150: 0, 500: -1, 1500: -3, 4500: -7, 12000: -15}, lambda t, f: np.clip(t / 0.35, 0, 1) * np.exp(-np.maximum(t - 1.0, 0) / (1.1 if f < 400 else 0.75)), alive=8, rate=20)
    rocks = D.debris(L, r, 320, 0.2, 1.3, (260, 3600), (2, 11), "stone", 0.7)
    small = D.debris(L, r, 240, 0.6, 1.8, (1500, 7000), (0.8, 3), "stone", 0.5)
    tin = D.debris(L, r, 26, 0.4, 1.4, (500, 2600), (8, 40), "metal", 0.7)
    x = D.fit(*parts, (D.unit(river), -6), (D.unit(rocks), -9), (D.unit(small), -17), (D.unit(tin), -19))
    return D.mono(D.close(D.trim(D.squash(D.unit(x), -18, 2.5, 0.006, 0.25), L), 1.8))


@sound("mech.mechCollapse.near", takes=2, lufs=-11, peak=-0.4)
def collapse(r):
    L = 2.8
    f = D.plate(r, 74, 34, top=3600)
    ring = D.modal(L, r, f, {80: 1.4, 400: 0.8, 3000: 0.25}, np.linspace(1, 0.3, len(f)), strike_ms=4)
    step = mech_step(r, FEET["1"], landing=True)
    tin = D.debris(L, r, 46, 0.1, 0.8, (400, 3600), (6, 34), "metal", 0.75)
    rocks = D.debris(L, r, 50, 0.1, 0.5, (400, 4000), (1.5, 8), "stone", 0.5)
    crumple = D.wash(L, r, {80: -4, 300: 0, 1200: -1, 4000: -5, 10000: -12}, lambda t, f: np.clip(t / 0.01, 0, 1) * np.exp(-t / 0.22), alive=9, rate=45)
    return D.close(D.saturate(D.unit(D.fit((step, 0), (D.unit(ring), -6), (D.unit(crumple), -4), (D.thump(L, 80, 27, 0.07, 1.0, drive=2.6), -8), (D.unit(tin), -14), (D.unit(rocks), -17))), 1.7), 1.0)


def breaking(kind):
    def make(r):
        L = 1.9
        fq = {"wood": (260, 2400), "metal": (350, 3200), "stone": (280, 4200)}[kind]
        snaps = []
        at = 0.0
        for i in range(r.integers(3, 6)):
            hit = D.burst(0.4, r, {80: -3, fq[0]: 0, 1200: -1, 4000: -3, 12000: -10}, {80: 0.16, 600: 0.09, 4000: 0.045}, attack=0.0001)
            if kind == "wood":
                body = D.modal(0.4, r, np.array([fq[0], fq[0] * 1.9, fq[0] * 3.3, fq[0] * 5.1]) * r.uniform(0.85, 1.2), {250: 0.09, 1500: 0.04}, [1, 0.8, 0.5, 0.3])
            elif kind == "metal":
                m = D.plate(r, r.uniform(140, 240), 22, top=5000)
                body = D.modal(0.4, r, m, {150: 0.7, 800: 0.4, 4000: 0.15}, np.linspace(1, 0.3, len(m)))
            else:
                body = D.burst(0.4, r, {150: 0, 400: 0, 1500: -8}, {150: 0.12, 1500: 0.04}, attack=0.0005)
            snaps.append((D.fit((D.unit(hit), 0), (D.unit(body), -3)), -i * 2.5 - r.uniform(0, 2), at))
            at += r.uniform(0.03, 0.12)
        fall = D.debris(L, r, {"wood": 26, "metal": 14, "stone": 60}[kind], 0.15, 0.45, fq, {"wood": (4, 14), "metal": (12, 60), "stone": (1.5, 8)}[kind], "metal" if kind == "metal" else "stone", 0.7)
        low = D.thump(L, 120, 48, 0.04, 0.35, drive=2) * 0.5
        rip = D.wash(L, r, {300: -12, 1200: 0, 4000: -2, 10000: -8}, lambda t, f: np.clip(t / 0.02, 0, 1) * np.exp(-t / 0.16), alive=9, rate=70)
        return D.close(D.saturate(D.unit(D.fit(*snaps, (D.unit(fall), -9), (low, -3), (D.unit(rip), -12))), 1.5), 0.6)
    return make


for _k in ("wood", "metal", "stone"):
    sound(f"mech.piece{_k.capitalize()}.near", takes=4, lufs=-14, peak=-0.6)(breaking(_k))


# ---------------------------------------------------------------- the launchers

def launch(r, L):
    """A shoulder-fired rocket: the kick and back-blast out of the tube, then the motor lighting and tearing away."""
    n = D.secs(L)
    t = D.times(n)
    wave = D.unit(D.blast(L, 1.8 * r.uniform(0.95, 1.05), ground=3))
    snap = D.burst(L, r, {300: -6, 2500: 0, 9000: -1, 16000: -4}, {300: 0.04, 3000: 0.02, 14000: 0.01}, attack=0.00005, alive=0)
    back = D.burst(L, r, {45: -7, 110: -1, 300: 0, 900: -1, 3000: -4, 10000: -10}, {45: 0.5, 150: 0.36, 600: 0.22, 2500: 0.12, 12000: 0.05}, attack=0.0004, alive=4, slow_part=-15, slow_t60={60: 1.0, 800: 0.6, 6000: 0.25})
    tube = D.bandpass(D.white(n, r), 180, 330) * np.exp(-t / 0.07)
    motor = D.wash(L, r, {60: -8, 160: -2, 500: 0, 1500: 0, 4000: -3, 9000: -8, 15000: -14},
                   lambda t, f: np.clip((t - 0.07) / 0.06, 0, 1) * np.exp(-np.maximum(t - 0.16, 0) / (0.09 + 0.4 * (500 / (f + 250)))), alive=4, rate=60)
    x = D.fit((wave, -1), (D.unit(snap), -5), (D.unit(back), 0), (D.unit(tube), -8), (D.thump(L, 130, 44, 0.04, 0.36, drive=2.4), -6), (D.unit(motor), -4))
    return D.darken(D.saturate(D.unit(x), 2.8, even=0.15), 0.25, 0.3, 900, left=0.05)


def lob(r, L):
    """A grenade out of a fat barrel: a hollow thoonk, the air let go behind it, and the launcher's frame."""
    push = D.burst(L, r, {60: -6, 160: 0, 420: -1, 1400: -6, 5000: -12, 12000: -20}, {60: 0.22, 200: 0.14, 800: 0.07, 6000: 0.03}, attack=0.0008, alive=2)
    hollow = D.modal(L, r, D.tube(176 * r.uniform(0.97, 1.03), 5), {150: 0.2, 700: 0.1, 2000: 0.05}, np.array([1, 0.5, 0.35, 0.2, 0.12]), strike_ms=2.5)
    puff = D.burst(L, r, {500: -10, 2000: 0, 7000: -4, 14000: -10}, {500: 0.12, 3000: 0.07, 12000: 0.04}, attack=0.002, alive=3)
    frame = guns.clack(r, 1500, 0.1)
    x = D.fit((D.unit(push), 0), (D.unit(hollow), -8), (D.thump(L, 190, 78, 0.02, 0.14, drive=1.8), -7), (D.unit(puff), -13), (D.unit(D.blast(L, 0.8)), -8), (frame, -19, 0.028))
    return D.saturate(D.unit(x), 1.8, even=0.1)


def shot_from(x, band, r, L):
    """A launcher's shot as others hear it, dulled by the way it comes (as `guns.heard` does a gun's)."""
    if band == "close":
        ir = D.street(r, seconds=0.7, near=0.02, gap=(0.03, 0.2), echoes=8, lows=0.6, highs=0.22, diffuse=-18)
        return D.fit((x, 0), (D.unit(D.highpass(D.mono(D.trim(D.through(x, ir), L)), 80)), -13))
    cut, order, lo, hi, db = {"mid": (6000, 1, 0.04, 0.28, -8), "far": (2400, 2, 0.09, 0.42, -5), "distant": (850, 3, 0.16, 0.6, -3)}[band]
    dry = D.lowpass(x, cut, order)
    ir = D.street(r, seconds=L, near=lo, gap=(lo, hi), echoes=8, lows=0.7, highs=0.2, diffuse=-15)
    wet = D.lowpass(D.mono(D.trim(D.through(dry, ir), L)), cut * 0.7)
    return D.shelf(D.fit((D.unit(dry), 0), (D.unit(D.highpass(wet, 60)), db)), 90, -4, high=False)


def launcher(name, fn, L, own, bands):
    @sound(f"gun.{name}.own", takes=4, lufs=own, peak=-0.3)
    def _(r):
        x = fn(r, L)
        wet = D.highpass(D.trim(D.through(D.lowpass(x, 9000), D.street(r, seconds=L, near=0.02, gap=(0.025, 0.24), echoes=11, lows=0.7, highs=0.22, diffuse=-16, wide=0.9)), L), 110)
        return D.close(D.squash(D.unit(D.fit((x, 0), (D.unit(wet), -9))), -20, 2.2, 0.005, 0.14), L * 0.35)
    for band, l in bands.items():
        @sound(f"gun.{name}.{band}", takes=4, lufs=l, peak=-0.5)
        def _(r, band=band):
            return D.close(D.trim(shot_from(fn(r, min(L, 1.1)), band, r, 1.1), 1.1), 0.5)


launcher("rocketLauncher", launch, 1.8, -12, {"close": -13.5, "mid": -15, "far": -15.5, "distant": -16.5})
launcher("grenadeLauncher", lob, 0.8, -15, {"close": -16.5, "mid": -18, "far": -18.5, "distant": -20})


# ---------------------------------------------------------------- the katana, and a building about to go

def blade(r, seconds, base=1480):
    """A long blade ringing: its own few modes, beating, over the crowded ones of its edge."""
    f = np.concatenate([D.tube(base * r.uniform(0.97, 1.03) / 2.757, 5)[1:], D.plate(r, 900, 16, top=11000)])
    a = np.concatenate([[1, 0.7, 0.5, 0.3], np.linspace(0.5, 0.2, len(f) - 4)])
    return D.unit(D.modal(seconds, r, f, {700: 0.5, 2500: 0.42, 6000: 0.22, 11000: 0.1}, a, strike_ms=0.4))


def edge_hum(r, seconds, env, hz=118):
    """The light along the edge: a low electric buzz, never still."""
    n = D.secs(seconds)
    t = D.times(n)
    ph = 2 * np.pi * np.cumsum(hz * (1 + 0.02 * D.slow(n, r, 9) + 0.25 * env(t))) / D.SR
    x = np.sin(ph) + 0.6 * np.sin(2 * ph + 0.5 * np.sin(ph * 0.5)) + 0.45 * np.sin(5.02 * ph) + 0.3 * np.sin(9.03 * ph)
    fizz = D.bandpass(D.white(n, r), 2200, 8000) * np.clip(D.slow(n, r, 110), 0, 2)
    return D.unit(D.saturate(x * 0.6, 2.2) + 0.35 * fizz) * env(t)


@sound("katanaSwing", takes=4, lufs=-15, peak=-1)
def katana_swing(r):
    at = 0.15 * r.uniform(0.92, 1.08)
    air = swish(r, 0.46, at, 0.062, 480, 3800)
    top = swish(r, 0.46, at + 0.012, 0.04, 2600, 8500)
    hum = edge_hum(r, 0.46, lambda t: np.exp(-((t - at) / 0.085) ** 2))
    return D.close(D.fit((air, 0), (top, -9), (hum, -13)), 0.1)


@sound("katanaDraw", takes=2, lufs=-16, peak=-1)
def katana_draw(r):
    """Out of its scabbard: steel along the mouth of it, let go with a ring, and the edge lighting."""
    rasp = D.wash(0.34, r, {300: -24, 1200: -8, 3500: 0, 8000: -1, 15000: -9}, lambda t, f: np.clip(t / 0.04, 0, 1) * (0.35 + 0.65 * t / 0.34) * np.clip((0.34 - t) / 0.02, 0, 1), alive=6, rate=70)
    hum = D.close(edge_hum(r, 0.6, lambda t: np.clip(t / 0.06, 0, 1) * np.exp(-t / 0.13)), 0.25)
    return D.close(D.fit((D.unit(rasp), -4), (guns.clack(r, 2600, 0.09), -9), (blade(r, 0.75), -8, 0.3), (hum, -18, 0.31), (cloth(0.4, r), -20)), 0.3)


@sound("katanaDeflect", takes=5, lufs=-14.5, peak=-0.8)
def katana_deflect(r):
    """A round off the blade: the strike, the blade singing, sparks."""
    hit = D.burst(0.8, r, {150: -10, 600: -3, 2500: 0, 7000: -1, 14000: -5}, {150: 0.08, 2000: 0.045, 9000: 0.025}, attack=0.00004, alive=1)
    spit = D.debris(0.8, r, 26, 0.01, 0.1, (4000, 11000), (0.3, 1.2), "stone", 0)
    buzz = edge_hum(r, 0.35, lambda t: np.exp(-t / 0.06))
    low = D.modal(0.5, r, D.plate(r, 310, 10, top=1800), {300: 0.16, 1500: 0.09})
    return D.close(D.fit((D.unit(hit), 0), (blade(r, 0.8, 1750), -8), (D.unit(low), -8), (D.unit(spit), -15), (D.close(buzz, 0.15), -19)), 0.3)


@sound("wallPing", takes=4, lufs=-15, peak=-0.8)
def wall_ping(r):
    """A cannon's round skipping off a wall: the blow, chips of it, and the round howling off end over end."""
    s = 0.7
    n = D.secs(s)
    t = D.times(n)
    hit = D.burst(s, r, {60: -4, 200: 0, 900: -1, 3500: -3, 11000: -8}, {60: 0.22, 400: 0.12, 3000: 0.06, 11000: 0.03}, attack=0.0001, alive=3)
    bits = D.debris(s, r, 30, 0.03, 0.18, (700, 6000), (1, 5), "stone", 0.5)
    spin = r.uniform(26, 44)
    fr = r.uniform(1100, 1500) * np.exp(-t / r.uniform(0.5, 0.8)) * (1 + 0.03 * np.sin(2 * np.pi * spin * t))
    e = np.minimum(1, t / 0.03) * np.exp(-t / 0.16) * (0.6 + 0.4 * np.sin(2 * np.pi * spin * t)) * np.clip((s - t) / 0.15, 0, 1)
    howl = D.saturate(D.chirp(s, fr, e), 2.2) * (0.7 + 0.5 * D.slow(n, r, 80)) + 0.8 * D.bandpass(D.white(n, r), 900, 3200) * e
    return D.close(D.fit((D.unit(hit), 0), (D.unit(bits), -12), (D.unit(howl), -12, 0.012)), 0.25)


@sound("mech.buildingGroan.near", takes=3, lufs=-11, peak=-0.5)
def building_groan(r):
    """A building about to go: its steel bending, rebar letting go one by one, and the first of the masonry."""
    L = 3.0
    n = D.secs(L)
    t = D.times(n)
    # Stick and slip: steel catching and letting go, a rough sawing that slides about in pitch, through the frame's own ring.
    rate = 34 * np.exp(0.5 * D.slow(n, r, 1.6)) * (0.7 + 0.5 * t / L)
    ph = np.cumsum(rate) / D.SR
    saw = (ph % 1) * 2 - 1 + 0.5 * D.white(n, r) * ((ph % 1) < 0.12)
    body = sum(D.bandpass(saw, f * 0.94, f * 1.06, 1) * g for f, g in ((92, 1.0), (151, 1.0), (247, 0.9), (410, 0.8), (690, 0.5), (1130, 0.3), (1900, 0.15)))
    swell = np.clip(t / 0.5, 0, 1) * np.clip((L - t) / 0.9, 0, 1) * D.undb(5 * D.slow(n, r, 3))
    rumble = D.wash(L, r, {32: 0, 70: 0, 140: -5, 400: -16}, lambda t, f: np.clip(t / 0.4, 0, 1) * np.clip((L - t) / 1.0, 0, 1), alive=7, rate=6)
    parts = [(D.unit(D.saturate(D.unit(body) * 2, 2) * swell), -1), (D.unit(rumble), -3), (D.unit(D.debris(L, r, 70, 0.4, 1.3, (500, 4500), (1, 6), "stone", 0.6)), -10)]
    for _ in range(4):
        snap = D.fit((D.unit(D.burst(0.5, r, {70: -4, 250: 0, 1200: -2, 5000: -6, 12000: -12}, {70: 0.3, 500: 0.14, 5000: 0.06}, attack=0.0002)), 0), (D.unit(D.modal(0.5, r, D.plate(r, 130, 18, top=3000), {130: 0.35, 2500: 0.12})), -4))
        parts.append((snap, r.uniform(-11, -5), r.uniform(0.2, 2.1)))
    return D.close(D.trim(D.squash(D.unit(D.fit(*parts)), -18, 2, 0.006, 0.2), L), 0.7)
