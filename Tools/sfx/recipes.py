"""How each sound effect is made (`make.py`). One function to a sound; `r` is that take's own random numbers, so the same
take always comes out the same."""
import numpy as np
import dsp as D
import guns

SOUNDS = {}


def sound(name, takes=1, lufs=None, peak=-1.0, loop=False, drive=0.0, low_cut=28):
    """A sound: `takes` of it, `lufs` loud (its loudest 0.4 s; None: as loud as `peak` allows)."""
    def put(fn):
        SOUNDS[name] = dict(fn=fn, takes=takes, lufs=lufs, peak=peak, loop=loop, drive=drive, low_cut=low_cut)
        return fn
    return put


# ---------------------------------------------------------------- gunfire

OWN_LUFS = {"pistol": -15, "rifle": -12.5, "marksman": -11.5, "carbine": -13, "smg": -15.5, "heavyPistol": -12.5, "machineGun": -13, "fal": -12, "fifty": -11}
BAND_LUFS = {"close": -15, "mid": -16, "far": -16.5, "distant": -17.5}

for _n in guns.GUNS:
    sound(f"gun.{_n}.own", takes=5, lufs=OWN_LUFS[_n], peak=-0.3)(lambda r, n=_n: guns.own(n, r))
    for _b in BAND_LUFS:
        # The bigger the gun, the louder it carries.
        _l = BAND_LUFS[_b] + (OWN_LUFS[_n] + 13) * 0.6
        sound(f"gun.{_n}.{_b}", takes=4, lufs=_l, peak=-0.5)(lambda r, n=_n, b=_b: guns.heard(n, b, r))


# ---------------------------------------------------------------- handling a gun

def steel(r, hz, seconds=0.16, hard=1.0):
    """A steel part seating: a knock with a short ring."""
    return D.fit((guns.clack(r, hz, seconds), 0), (D.unit(D.thump(seconds, 320, 170, 0.01, 0.05)), -8 * hard))


def slide(seconds, r, lo=1500, hi=7000):
    """One part drawn along another."""
    x = D.wash(seconds, r, {200: -30, lo: -4, hi: 0, 15000: -14}, lambda t, f: np.sin(np.pi * np.clip(t / seconds, 0, 1)) ** 0.8, alive=5, rate=60)
    # Over ridges: it chatters.
    t = D.times(len(x))
    return D.unit(x * (0.65 + 0.35 * np.sign(np.sin(2 * np.pi * r.uniform(70, 110) * t + 2 * D.slow(len(x), r, 9)))))


def cloth(seconds, r, at=0.4):
    """A sleeve, a strap: the soft rustle of whoever is doing it."""
    return D.unit(D.wash(seconds, r, {150: -14, 600: -3, 2500: 0, 6000: -5, 14000: -18},
                         lambda t, f: np.exp(-((t - at * seconds) / (0.28 * seconds)) ** 2), alive=7, rate=22))


@sound("reload", takes=3, lufs=-20, peak=-1.5)
def reload(r):
    j = lambda a: a * r.uniform(0.97, 1.03)
    return D.close(D.fit(
        (cloth(0.6, r), -20, 0.0),
        (steel(r, 1700, 0.10), -9, j(0.15)),                       # the catch
        (slide(0.16, r), -15, j(0.19)),                            # the magazine coming out
        (cloth(0.5, r), -19, 0.35),
        (steel(r, 900, 0.14, 0.6), -4, j(0.55)),                   # the new one up into the well
        (slide(0.07, r, 1200, 5000), -15, j(0.50)),
        (D.unit(D.thump(0.12, 190, 110, 0.02, 0.07)), -8, j(0.66)),  # the heel of the hand under it
        (steel(r, 1250, 0.09), -9, j(0.665)),
        (cloth(0.4, r), -21, 0.85),
        (slide(0.12, r, 900, 5500), -10, j(1.13)),                 # the bolt back
        (steel(r, 1400, 0.11), -6, j(1.15)),
        (steel(r, 1050, 0.18, 0.5), 0, j(1.28)),                   # and home
        (D.modal(0.22, r, [3100, 4450, 6200], 0.14, strike_ms=0.4), -30, j(1.28)),
    ), 0.12)


@sound("dry", takes=3, lufs=-24, peak=-3)
def dry(r):
    return D.close(D.fit((steel(r, 2600 * r.uniform(0.95, 1.05), 0.10), -2, 0.0), (steel(r, 1500, 0.09), -7, 0.018)), 0.04)


@sound("pickup", takes=4, lufs=-22, peak=-2)
def pickup(r):
    return D.close(D.fit((cloth(0.28, r, 0.3), -7), (steel(r, 1150 * r.uniform(0.9, 1.1), 0.13), -2, 0.05), (steel(r, 1900, 0.09), -9, r.uniform(0.1, 0.13))), 0.06)


@sound("pin", takes=2, lufs=-23, peak=-2)
def pin(r):
    ring = lambda s: D.modal(0.3, r, np.array([2350, 3610, 5230, 7480, 9900]) * s, {2000: 0.16, 9000: 0.06}, [1, 0.8, 0.5, 0.3, 0.2], strike_ms=0.4)
    return D.close(D.fit((slide(0.05, r, 2500, 9000), -10), (D.unit(ring(1)), -2, 0.05), (D.unit(ring(1.31)), -5, 0.125 + r.uniform(0, 0.02)), (cloth(0.3, r), -16)), 0.1)


# ---------------------------------------------------------------- bullets striking

@sound("tick", takes=6, lufs=-19, peak=-1)
def tick(r):
    """A round into a wall: the smack of it, the dust, and the bits of it coming down."""
    f = r.uniform(0.85, 1.2)
    smack = D.burst(0.5, r, {80: -8, 250 * f: 0, 900 * f: 1, 3000: -2, 8000: -5, 15000: -12}, {80: 0.10, 400: 0.075, 2000: 0.05, 9000: 0.03}, attack=0.0001, slow_part=-20, slow_t60=0.3)
    snap = D.burst(0.5, r, {500: -10, 3000: 0, 12000: 0}, {500: 0.012, 12000: 0.007}, attack=0.00003, alive=0)
    dust = D.wash(0.5, r, {200: -20, 1500: 0, 6000: -3, 14000: -12}, lambda t, hz: np.minimum(1, t / 0.02) * np.exp(-t / 0.09))
    bits = D.debris(0.5, r, int(r.integers(10, 20)), 0.03, 0.14, (1200, 6500), (1, 4), "stone", 0.4)
    return D.close(D.fit((D.unit(smack), 0), (D.unit(snap), -4), (D.unit(dust), -19), (D.unit(bits), -15)), 0.12)


@sound("ping", takes=6, lufs=-19, peak=-1)
def ping(r):
    """A round into steel plate: the crack, the plate answering, and (some of them) the round whining off."""
    base = np.exp(r.uniform(np.log(260), np.log(520)))
    f = D.plate(r, base, 26, aspect=r.uniform(1.3, 1.9), top=9000)
    ring = D.modal(0.7, r, f, {300: 0.4, 1200: 0.28, 3500: 0.14, 9000: 0.06}, amps=np.linspace(1, 0.25, len(f)), strike_ms=0.5)
    hit = D.burst(0.7, r, {80: -10, 300: -2, 1500: 0, 5000: -2, 14000: -6}, {100: 0.09, 1000: 0.05, 8000: 0.025}, attack=0.00005, alive=1)
    parts = [(D.unit(hit), 0), (D.unit(ring), -5)]
    if r.uniform() < 0.5:
        # The round going off end over end.
        s = 0.45
        t = D.times(D.secs(s))
        spin = r.uniform(38, 60)
        fr = (r.uniform(1900, 2500) * np.exp(-t / r.uniform(0.35, 0.6))) * (1 + 0.02 * np.sin(2 * np.pi * spin * t))
        wail = D.chirp(s, fr, np.minimum(1, t / 0.02) * np.exp(-t / 0.10) * np.clip((s - t) / 0.1, 0, 1) * (0.65 + 0.35 * np.sin(2 * np.pi * spin * t)))
        air = D.unit(D.bandpass(D.white(len(t), r), 1500, 4200)) * np.exp(-t / 0.1) * np.clip((s - t) / 0.1, 0, 1)
        parts.append((D.unit(D.saturate(wail, 2) * (0.7 + 0.5 * D.slow(len(t), r, 90)) + 0.5 * air), -19, 0.012))
    return D.close(D.fit(*parts), 0.2)


@sound("thud", takes=6, lufs=-18, peak=-1)
def thud(r):
    """A round into someone: a slap, the weight of it, and something wet."""
    slap = D.burst(0.34, r, {100: -4, 350: 0, 1200: -2, 4000: -6, 10000: -13}, {100: 0.12, 600: 0.07, 3000: 0.04, 9000: 0.02}, attack=0.0002, alive=2, slow_part=-18, slow_t60=0.2)
    low = D.thump(0.34, r.uniform(150, 180), 68, 0.02, 0.13, drive=2)
    n = D.secs(0.16)
    t = D.times(n)
    wet = D.bandpass(D.white(n, r), 500 * r.uniform(0.8, 1.2), 1700) * np.clip(D.slow(n, r, 70), 0, 2) * np.exp(-t / 0.045)
    vest = D.burst(0.2, r, {800: -12, 3000: 0, 8000: -4}, {1000: 0.05, 8000: 0.03}, attack=0.002)
    return D.close(D.fit((D.unit(slap), 0), (low, -7), (D.unit(wet), -7, 0.022), (D.unit(vest), -13, 0.006)), 0.1)


@sound("k.flesh", takes=3, lufs=-17, peak=-1)
def k_flesh(r):
    n = D.secs(0.2)
    t = D.times(n)
    wet = D.bandpass(D.white(n, r), 400, 2100) * np.clip(D.slow(n, r, 55), 0, 2) * np.exp(-t / 0.06)
    rip = D.wash(0.2, r, {500: -14, 2500: 0, 7000: -2, 14000: -10}, lambda t, f: np.exp(-((t - 0.03) / 0.03) ** 2), alive=8, rate=120)
    return D.close(D.fit((thud(r), 0), (D.unit(wet), -7, 0.015), (D.unit(rip), -9)), 0.1)


@sound("k.metal", takes=3, lufs=-19, peak=-1)
def k_metal(r):
    f = D.plate(r, 620 * r.uniform(0.9, 1.1), 22, top=10000)
    blade = D.modal(0.8, r, D.tube(1150 * r.uniform(0.95, 1.05), 4), {1000: 0.7, 6000: 0.3}, [1, 0.7, 0.4, 0.2], strike_ms=0.4)
    scrape = slide(0.1, r, 3000, 10000)
    return D.close(D.fit((guns.clack(r, 2300, 0.14), 0), (D.unit(D.modal(0.8, r, f, {500: 0.3, 4000: 0.15}, np.linspace(1, 0.3, len(f)))), -5), (D.unit(blade), -11), (scrape, -14, 0.004)), 0.25)


@sound("k.wall", takes=3, lufs=-20, peak=-1)
def k_wall(r):
    bits = D.debris(0.4, r, 14, 0.03, 0.1, (1500, 7000), (1, 3), "stone", 0.3)
    return D.close(D.fit((guns.clack(r, 3000, 0.1), -5), (slide(0.14, r, 1800, 8000), -4, 0.005), (D.unit(bits), -14), (D.unit(D.burst(0.3, r, {100: -5, 300: 0, 1200: -6, 9000: -16}, {100: 0.09, 5000: 0.03})), -4)), 0.1)


@sound("k.swing", takes=3, lufs=-21, peak=-2)
def k_swing(r):
    return swish(r, 0.26, 0.11, 0.042, 900, 5200)


def swish(r, seconds, at, wide, lo, hi):
    """A blade through the air: rising as it comes, falling as it goes by, and fluttering in its own wake."""
    n = D.secs(seconds)
    t = D.times(n)
    out = np.zeros(n)
    sweep = np.exp(-((t - at) / wide) ** 2)
    for b, c in zip(D.bands_of(D.white(n, r), D.CENTRES), D.CENTRES):
        centre = lo * (hi / lo) ** sweep
        g = np.exp(-(np.log2(c / centre) / 0.75) ** 2)
        out += b * g * sweep * D.undb(2.5 * D.slow(n, r, 35))
    return D.close(D.unit(out), 0.04)


# ---------------------------------------------------------------- telling you that you hit

@sound("confirm", takes=3, lufs=-22, peak=-2)
def confirm(r):
    """A hit: a dry tick with a little wood in it, that cuts through gunfire without shrilling."""
    v = r.uniform(0.98, 1.02)
    tick_ = D.modal(0.11, r, np.array([1180, 2350, 3640]) * v, [0.07, 0.045, 0.03], [1, 0.8, 0.35], spread=0.001, strike_ms=0.5, beat=0)
    snap = D.burst(0.11, r, {400: -12, 2500: 0, 9000: -3}, {1000: 0.016, 9000: 0.009}, attack=0.00005, alive=0)
    return D.close(D.fit((D.unit(tick_), 0), (D.unit(snap), -4), (D.thump(0.11, 260, 150, 0.01, 0.05), -12)), 0.03)


@sound("ding", takes=2, lufs=-19, peak=-1.5)
def ding(r):
    """A hit to the head: the tick, and a struck-steel ring over it."""
    ring = D.modal(0.6, r, np.array([1760, 2637, 4150, 5920, 8140]), [0.42, 0.36, 0.2, 0.11, 0.06], [0.8, 1, 0.55, 0.3, 0.15], spread=0.0015, strike_ms=0.4)
    return D.close(D.fit((confirm(r), 0), (D.unit(ring), -3), (D.thump(0.25, 210, 120, 0.02, 0.1), -9)), 0.2)


@sound("kill", takes=2, lufs=-18, peak=-1.5)
def kill(r):
    """One down: a low knock, and two notes up, struck rather than beeped."""
    def note(hz, s):
        return D.unit(D.modal(s, r, np.array([hz, hz * 2.0, hz * 3.01, hz * 4.2]), [0.34, 0.2, 0.1, 0.06], [1, 0.45, 0.25, 0.12], spread=0.0012, strike_ms=0.6))
    return D.close(D.fit((D.thump(0.4, 180, 78, 0.025, 0.16, drive=1.6), -3), (confirm(r), -5), (note(698.5, 0.4), -6, 0.0), (note(1046.5, 0.5), -3, 0.085)), 0.2)


@sound("headshot", takes=2, lufs=-15, peak=-0.5)
def headshot(r):
    """Shot in the head yourself: the helmet cracking, the blow, the world going under, and the ringing."""
    helm = D.modal(1.7, r, D.plate(r, 540, 18, top=8000), {500: 0.25, 4000: 0.12}, strike_ms=0.5)
    crack = D.burst(1.7, r, {200: -5, 1500: 0, 6000: 0, 14000: -5}, {200: 0.1, 2000: 0.05, 12000: 0.03}, attack=0.00005)
    low = D.thump(1.7, 110, 42, 0.05, 0.6, drive=2.2)
    under = D.wash(1.7, r, {50: 0, 200: -5, 800: -18, 5000: -45}, lambda t, f: np.minimum(1, t / 0.05) * np.exp(-t / 0.4))
    t = D.times(D.secs(1.7))
    ring = sum(D.chirp(1.7, f + 2 * np.sin(2 * np.pi * 0.8 * t), np.minimum(1, t / 0.12) * np.exp(-t / d)) * a for f, d, a in ((3920, 0.55, 1), (5873, 0.4, 0.5), (2790, 0.3, 0.3)))
    return D.close(D.fit((D.unit(crack), -1), (D.unit(helm), -7), (low, -1), (D.unit(under), -13), (D.unit(ring), -23)), 0.5)


# ---------------------------------------------------------------- feet

def footstep(r, hard=1.0, scuff=1.0):
    """A boot on a hard road: the heel, then the ball of the foot rolling down, grit under both, and the kit shifting."""
    def strike(g_low, s):
        k = D.burst(0.3, r, {60: -7, 120: 0, 260: -1, 700: -5, 1800: -8, 5000: -12, 12000: -20}, {80: 0.085, 250: 0.07, 900: 0.045, 4000: 0.03, 12000: 0.02}, attack=0.0015, alive=2)
        return D.fit((D.unit(k), 0), (D.thump(0.3, 150 * r.uniform(0.9, 1.1), 74, 0.012, 0.08), g_low))
    roll = r.uniform(0.062, 0.095)
    grit = D.debris(0.36, r, int(16 * scuff), 0.004, 0.06, (1800, 8000), (0.6, 2.4), "stone", 0.1)
    scrape = D.wash(0.2, r, {300: -22, 1500: -4, 4500: 0, 11000: -8}, lambda t, f: np.exp(-((t - 0.07) / 0.045) ** 2), alive=7, rate=90)
    return D.close(D.fit((strike(-4, 1), 0), (strike(-9, 0.8), -8 + r.uniform(-1.5, 1.5), roll), (D.unit(grit), -16), (D.unit(scrape), -22 + 3 * scuff, 0.02), (cloth(0.34, r, 0.5), -26)), 0.1)


@sound("step", takes=10, lufs=-21, peak=-1)
def step(r):
    return footstep(r, scuff=r.uniform(0.6, 1.4))


# The dead's feet: bare or half shod, on soft ground, as each kind goes.

@sound("zombie.rotter.step", takes=6, lufs=-24, peak=-1)
def rotter_step(r):
    """A shamble: the foot put down flat, then pulled along."""
    pull = D.wash(0.34, r, {150: -10, 600: 0, 2000: -3, 6000: -12, 14000: -24}, lambda t, f: np.exp(-((t - 0.17) / 0.07) ** 2), alive=8, rate=50)
    return D.close(D.fit((D.lowpass(footstep(r, scuff=0.8), 3200), 0), (D.unit(pull), -11), (cloth(0.36, r, 0.5), -20)), 0.1)


@sound("zombie.runner.step", takes=6, lufs=-23, peak=-1)
def runner_step(r):
    slap = D.burst(0.14, r, {120: -4, 350: 0, 1400: -3, 5000: -11, 12000: -22}, {120: 0.07, 1000: 0.04, 8000: 0.02}, attack=0.0008)
    return D.close(D.fit((footstep(r, scuff=1.3), 0), (D.unit(slap), -3)), 0.08)


@sound("zombie.brute.step", takes=6, lufs=-19, peak=-1)
def brute_step(r):
    bits = D.debris(0.5, r, 16, 0.01, 0.12, (500, 3500), (1.5, 6), "stone", 0.3)
    return D.close(D.fit((D.lowpass(footstep(r, scuff=1.6), 4200), -2), (D.thump(0.5, 112 * r.uniform(0.93, 1.07), 46, 0.025, 0.26, drive=2.2), -1), (D.unit(bits), -15), (cloth(0.45, r, 0.45), -19)), 0.16)


@sound("zombie.lurker.step", takes=6, lufs=-28, peak=-1)
def lurker_step(r):
    """Soft: a pad, and nails."""
    nails = D.debris(0.2, r, 4, 0.004, 0.03, (2600, 6000), (0.6, 1.6), "stone", 0)
    return D.close(D.fit((D.lowpass(footstep(r, scuff=0.3), 1500), 0), (D.unit(nails), -17), (cloth(0.22, r, 0.4), -24)), 0.09)


@sound("zombie.drag", takes=6, lufs=-20, peak=-1)
def zombie_drag(r):
    """A dead leg pulled through the dirt."""
    L = 0.62
    x = D.wash(L, r, {90: -12, 300: -3, 900: 0, 2800: -3, 8000: -11, 15000: -22}, lambda t, f: np.clip(t / 0.07, 0, 1) * np.exp(-((t - 0.2) / 0.2) ** 2), alive=9, rate=38)
    return D.close(D.fit((D.unit(x), 0), (D.unit(D.debris(L, r, 34, 0.04, 0.2, (1000, 6000), (0.8, 4), "stone", 0.2)), -10), (cloth(L, r, 0.4), -11), (D.lowpass(footstep(r, scuff=0.4), 900), -9, 0.02)), 0.15)


@sound("zombie.claw", takes=5, lufs=-18, peak=-1)
def zombie_claw(r):
    """A swipe, and what it finds: cloth and skin tearing, and the weight of the hand."""
    at = 0.055
    rip = D.wash(0.4, r, {200: -14, 700: -3, 2200: 0, 6000: -3, 13000: -12}, lambda t, f: np.clip((t - at) / 0.004, 0, 1) * np.exp(-np.maximum(t - at, 0) / 0.06), alive=10, rate=95)
    wet = D.burst(0.3, r, {110: -2, 320: 0, 1100: -4, 4000: -12}, {110: 0.13, 900: 0.07, 5000: 0.03}, attack=0.001, alive=5)
    return D.close(D.fit((swish(r, 0.2, 0.045, 0.028, 500, 3600), -5), (D.unit(rip), -2), (D.unit(wet), 0, at), (D.thump(0.3, 150, 66, 0.02, 0.13, drive=1.8), -5, at)), 0.12)


@sound("step.metal", takes=8, lufs=-20, peak=-1)
def step_metal(r):
    """On sheet or plate: the boot, and the hollow of what it stands on answering, dull and short."""
    f = D.plate(r, r.uniform(150, 185), 20, aspect=1.4, top=4200)
    ring = D.modal(0.42, r, f, {120: 0.2, 500: 0.15, 2500: 0.06}, np.linspace(1, 0.25, len(f)), strike_ms=1.8)
    ball = D.modal(0.42, r, f * 1.06, {120: 0.13, 500: 0.1, 2500: 0.04}, np.linspace(1, 0.2, len(f)), strike_ms=2.5)
    return D.close(D.fit((footstep(r, scuff=0.7), -2), (D.unit(ring), -3), (D.unit(ball), -11, r.uniform(0.06, 0.09))), 0.12)


@sound("step.wood", takes=8, lufs=-20, peak=-1)
def step_wood(r):
    """On boards over nothing: a knock, with the box under it in it."""
    f = np.array([r.uniform(88, 104), r.uniform(150, 172), r.uniform(236, 262), r.uniform(390, 450), r.uniform(700, 820), r.uniform(1150, 1400)])
    knock = D.modal(0.3, r, f, {90: 0.11, 400: 0.06, 1400: 0.03}, [1, 0.9, 0.65, 0.5, 0.3, 0.16], spread=0.012, strike_ms=1.6)
    toe = D.modal(0.3, r, f * 1.04, {90: 0.07, 400: 0.045, 1400: 0.025}, [1, 0.8, 0.6, 0.4, 0.3, 0.16], spread=0.012, strike_ms=2)
    return D.close(D.fit((footstep(r, scuff=0.8), -4), (D.unit(knock), -1), (D.unit(toe), -9, r.uniform(0.06, 0.09))), 0.1)


@sound("step.rubble", takes=8, lufs=-20, peak=-1)
def step_rubble(r):
    """On broken concrete: it takes the weight, shifts, and bits of it roll."""
    crunch = D.wash(0.4, r, {120: -14, 400: -5, 1200: 0, 4000: -2, 11000: -12}, lambda t, f: np.minimum(1, t / 0.006) * np.exp(-t / 0.055), alive=10, rate=85)
    shift = D.debris(0.5, r, 22, 0.01, 0.09, (600, 4200), (1.5, 6), "stone", 0.35)
    roll = D.debris(0.5, r, 5, 0.14, 0.12, (1500, 5200), (1, 4), "stone", 0.5)
    return D.close(D.fit((footstep(r, scuff=1.6), -2), (D.unit(crunch), -7), (D.unit(shift), -8), (D.unit(roll), -19)), 0.14)


@sound("m.jump", takes=2, lufs=-22, peak=-1)
def m_jump(r):
    return D.close(D.fit((footstep(r, scuff=2), -2), (cloth(0.4, r, 0.35), -10)), 0.1)


@sound("m.land", takes=3, lufs=-19, peak=-1)
def m_land(r):
    return D.close(D.fit((footstep(r), 0), (footstep(r, scuff=1.6), -2, r.uniform(0.02, 0.04)), (D.thump(0.35, 120, 58, 0.02, 0.16, drive=1.6), -2), (cloth(0.35, r, 0.25), -12)), 0.12)


@sound("m.hardland", takes=2, lufs=-15, peak=-0.5)
def m_hardland(r):
    dust = D.debris(0.8, r, 46, 0.02, 0.22, (900, 6000), (1, 5), "stone", 0.4)
    return D.close(D.fit((m_land(r), 0), (D.thump(0.8, 105, 42, 0.03, 0.3, drive=2.4), 0), (D.unit(D.burst(0.8, r, {60: 0, 300: -2, 1200: -8, 8000: -20}, {60: 0.3, 1000: 0.12, 8000: 0.05})), -3),
                        (D.unit(dust), -13), (cloth(0.5, r, 0.2), -13)), 0.25)


@sound("m.slide", takes=2, lufs=-20, peak=-1)
def m_slide(r):
    x = D.wash(0.6, r, {60: -14, 250: -5, 900: -1, 2800: 0, 7000: -4, 14000: -14}, lambda t, f: np.minimum(1, t / 0.02) * np.exp(-t / 0.22), alive=6, rate=45)
    return D.close(D.fit((D.unit(x), 0), (footstep(r, scuff=2), -4), (D.unit(D.debris(0.6, r, 40, 0.03, 0.2, (1500, 7000), (0.8, 3), "stone", 0.2)), -12)), 0.2)


@sound("m.kick", takes=2, lufs=-18, peak=-1)
def m_kick(r):
    return D.close(D.fit((footstep(r), 0), (D.thump(0.3, 170, 82, 0.015, 0.12, drive=2), -1), (D.unit(D.debris(0.4, r, 16, 0.04, 0.12, (1200, 5000), (1, 4))), -16)), 0.12)


@sound("m.mantle", takes=2, lufs=-20, peak=-1)
def m_mantle(r):
    hands = D.burst(0.2, r, {100: -8, 400: 0, 1500: -3, 5000: -8, 12000: -18}, {200: 0.07, 4000: 0.03}, attack=0.001)
    drag = D.wash(0.5, r, {100: -18, 600: -4, 2500: 0, 7000: -7}, lambda t, f: np.exp(-((t - 0.2) / 0.11) ** 2), alive=7, rate=35)
    return D.close(D.fit((D.unit(hands), 0), (D.unit(hands[::1]), -5, 0.06), (D.unit(drag), -7, 0.06), (cloth(0.55, r, 0.55), -10), (footstep(r), -9, 0.34)), 0.12)


@sound("m.zip", takes=2, lufs=-19, peak=-1)
def m_zip(r):
    cable = D.modal(0.9, r, np.array([410, 823, 1240, 1663, 2490, 3340]), {400: 0.7, 3000: 0.3}, [1, 0.7, 0.5, 0.35, 0.2, 0.12], spread=0.006)
    return D.close(D.fit((steel(r, 1100, 0.2, 0.4), 0), (D.unit(cable), -8), (slide(0.5, r, 1500, 6000), -12, 0.04), (cloth(0.4, r, 0.3), -14)), 0.3)


@sound("m.launch", takes=2, lufs=-15, peak=-0.5)
def m_launch(r):
    thrust = D.wash(1.5, r, {50: -2, 200: 0, 800: -3, 3000: -7, 9000: -13}, lambda t, f: np.minimum(1, t / (0.01 + 0.03 * min(1, 400 / f))) * np.exp(-t / (0.22 + 25 / f)), alive=4)
    air = D.wash(1.5, r, {200: -18, 1200: -2, 4000: 0, 12000: -8}, lambda t, f: np.minimum(1, t / 0.25) * np.exp(-np.maximum(t - 0.2, 0) / 0.35), alive=4)
    return D.close(D.fit((D.unit(thrust), 0), (D.thump(1.5, 130, 44, 0.06, 0.4, drive=2.2), -1), (D.unit(air), -11)), 0.5)


@sound("m.splash", takes=2, lufs=-18, peak=-1)
def m_splash(r):
    """Into deep water: the slap, the crown falling back, and the bubbles coming up."""
    slap = D.burst(1.4, r, {80: -3, 300: 0, 1200: -2, 4000: -6, 12000: -12}, {80: 0.3, 600: 0.22, 4000: 0.3, 12000: 0.25}, attack=0.004, alive=5)
    crown = D.wash(1.4, r, {300: -14, 1500: 0, 5000: -1, 12000: -7}, lambda t, f: np.exp(-((t - 0.3) / 0.2) ** 2) + 0.5 * np.exp(-((t - 0.6) / 0.25) ** 2), alive=7, rate=40)
    out = np.zeros(D.secs(1.4))
    for _ in range(46):
        at, f, d = 0.1 + r.gamma(2, 0.2), r.uniform(320, 1500), r.uniform(0.02, 0.06)
        k = D.secs(at)
        m = min(D.secs(0.09), len(out) - k)
        if m > 100:
            t = D.times(m)
            out[k: k + m] += np.sin(2 * np.pi * f * t * (1 + 2.2 * t)) * np.exp(-t / d) * np.minimum(1, t / 0.003) * r.uniform(0.1, 1)
    return D.close(D.fit((D.unit(slap), 0), (D.unit(crown), -8), (D.unit(out), -18), (D.thump(0.5, 120, 60, 0.04, 0.2), -6)), 0.4)
