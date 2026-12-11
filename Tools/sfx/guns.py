"""Gunfire: each gun's own shot, in stereo with the street round it, and as others hear it from four distances."""
import numpy as np
import dsp as D

# What each gun is: how hard its first snap, its blast (ms long: the bigger the round the longer), the note its body
# barks on, how far down its thump goes and how long that lasts, how bright it is, how long its body and the street
# answer, and the sound of its action: when its bolt goes back and home (s; none for a gun worked by hand), how loud.
GUNS = {
    "pistol":      dict(snap=0, ms=0.45, bark=720, bark_db=5, thump=(190, 85), thump_s=0.10, weight=-7, bright=1, body=0.75, street=-13, length=0.75, action=(0.018, 0.047), act_db=-21, act_hz=2900),
    "rifle":       dict(snap=-1, ms=0.75, bark=410, bark_db=6, thump=(150, 58), thump_s=0.16, weight=-1, bright=-1, body=1.1, street=-11, length=1.0, action=(0.028, 0.072), act_db=-20, act_hz=1700),
    "marksman":    dict(snap=1, ms=1.0, bark=330, bark_db=5, thump=(140, 48), thump_s=0.24, weight=1, bright=1, body=1.35, street=-8, length=1.7, action=(), act_db=-20, act_hz=2000),
    "carbine":     dict(snap=2, ms=0.55, bark=560, bark_db=4, thump=(165, 70), thump_s=0.12, weight=-4, bright=3, body=0.9, street=-12, length=0.9, action=(0.024, 0.062), act_db=-20, act_hz=2500),
    "smg":         dict(snap=-2, ms=0.4, bark=850, bark_db=6, thump=(200, 100), thump_s=0.08, weight=-9, bright=-1, body=0.6, street=-16, length=0.6, action=(0.016, 0.040), act_db=-16, act_hz=2300),
    "heavyPistol": dict(snap=1, ms=0.9, bark=380, bark_db=5, thump=(150, 52), thump_s=0.20, weight=1, bright=0, body=1.2, street=-9, length=1.3, action=(0.030, 0.085), act_db=-21, act_hz=1900),
    "machineGun":  dict(snap=0, ms=0.65, bark=470, bark_db=5, thump=(155, 60), thump_s=0.15, weight=-2.8, bright=0, body=1.0, street=-12, length=0.95, action=(0.022, 0.058), act_db=-15, act_hz=1500),
    "fal":         dict(snap=1, ms=0.95, bark=350, bark_db=5, thump=(145, 48), thump_s=0.22, weight=1.6, bright=1, body=1.3, street=-9, length=1.5, action=(0.032, 0.088), act_db=-20, act_hz=1600),
    "fifty":       dict(snap=2, ms=1.7, bark=230, bark_db=5, thump=(120, 36), thump_s=0.40, weight=2, bright=2, body=1.8, street=-6, length=2.3, action=(), act_db=-20, act_hz=1500),
}


def clack(r, hz, seconds=0.09):
    """Steel on steel: a bolt coming up against its stop."""
    f = np.concatenate([D.plate(r, hz * 0.5, 14, top=11000)])
    ring = D.modal(seconds, r, f, {300: 0.05, 2000: 0.035, 9000: 0.018}, amps=np.linspace(1, 0.5, len(f)), strike_ms=0.6)
    knock = D.burst(seconds, r, {60: -10, 300: -4, hz: 0, 9000: -6}, {60: 0.05, 400: 0.03, 4000: 0.015, 12000: 0.01}, alive=1)
    return D.unit(D.fit((D.unit(ring), -3), (D.unit(knock), 0)))


def action(g, r):
    """The bolt back, the case out, the bolt home."""
    out = np.zeros(D.secs(0.28))
    for i, at in enumerate(g["action"]):
        c = clack(r, g["act_hz"] * (1.12 if i else 1) * r.uniform(0.97, 1.03))
        k = D.secs(at * r.uniform(0.95, 1.05))
        out[k: k + len(c)] += c * (1.0 if i else 0.75)
    return out


def core(g, r, seconds, slow=-17):
    """The shot itself, dry: the snap, the blast, the body and the thump."""
    n = g["body"]
    lows, highs = g["weight"], g["bright"]
    wave = D.unit(D.blast(seconds, g["ms"] * r.uniform(0.94, 1.06)))
    snap = D.burst(seconds, r, {200: -14, 1000: -6, 3000: 0, 9000: 1 + highs, 16000: -1 + highs}, {200: 0.03, 2000: 0.02, 8000: 0.014, 16000: 0.01}, attack=0.00005, alive=0)
    body = D.burst(seconds, r,
                   {40: -13 + lows, 90: -5 + lows, 180: -2 + lows * 0.7, 400: 0, 1200: -1, 3000: -3 + highs * 0.5, 7000: -7 + highs, 15000: -13 + highs},
                   {40: 0.34 * n, 120: 0.26 * n, 400: 0.17 * n, 1200: 0.11 * n, 4000: 0.065 * n, 14000: 0.04 * n},
                   attack=0.0003, alive=3.5, slow_part=slow, slow_t60={40: 0.8 * n, 400: 0.5 * n, 3000: 0.24 * n, 14000: 0.1 * n})
    f0, f1 = g["thump"]
    thump = D.thump(seconds, f0 * r.uniform(0.96, 1.04), f1, 0.022, g["thump_s"], drive=2.0)
    # The gun's own note, short and rough: a resonance of the body, not a tone.
    bark = D.bandpass(D.burst(seconds, r, {60: 0, 14000: 0}, {60: 0.11 * n, 14000: 0.07 * n}, alive=2), g["bark"] * 0.75 * r.uniform(0.97, 1.03), g["bark"] * 1.4, 2)
    x = D.fit((wave, -1), (D.unit(snap), -5 + g["snap"]), (D.unit(body), 0), (D.unit(bark), -9 + g["bark_db"]), (thump, -9 + lows * 0.6))
    # Every microphone near a gun is overdriven by it: that is the sound people know.
    x = D.saturate(D.unit(x), 3.0, even=0.15)
    # Its very front put back over that, so it still hits first and hardest.
    front = D.fit((wave, 0), (D.unit(snap), -2))
    return D.fit((x, -2.5), (D.unit(front), -1))


def own(name, r):
    g = GUNS[name]
    dry = core(g, r, min(g["length"], 1.0))
    ir = D.street(r, seconds=g["length"], near=0.018, gap=(0.025, 0.12 + 0.12 * g["body"]), echoes=11, lows=0.55 * g["body"] + 0.3,
                  highs=0.16 + 0.07 * g["body"], diffuse=-17, wide=0.9)
    wet = D.trim(D.through(D.lowpass(dry, 9000), ir), g["length"])
    wet = D.highpass(wet, 130)
    parts = [(dry, 0), (wet / (np.abs(wet).max() + 1e-9), g["street"])]
    if g["action"]:
        a = action(g, r)
        # The action is under the right hand: a little to that side.
        parts.append((np.stack([a * 0.75, a], axis=1), g["act_db"] + 3))
    x = D.fit(*parts)
    x = D.squash(D.unit(x), -22, 2.2, 0.006, 0.14)
    x = D.saturate(D.unit(x), 1.3)
    x = D.shelf(x, 6500, 2.0 + g["bright"] * 0.4)
    return D.close(D.trim(x, g["length"]), g["length"] * 0.3)


def heard(name, band, r):
    """Another's shot: close, the shot and a short answer; a way off, its snap dulled by the air and the street louder;
    far, a report with the city's echo behind it; further, a low thud and its roll. One channel: the game places it."""
    g = GUNS[name]
    small = g["weight"] < -5
    # Short, and shorter the smaller the round: in a battle, tails are what run together into a roar (`--gunfire-test`).
    tail = np.clip(g["body"], 0.6, 1.8)
    if band == "close":
        big = tail >= 1.2
        L = 0.8 if big else 0.28 + 0.25 * tail
        # (A full-power round, the FAL's and up, rings on clearly longer than the rest.)
        dry = core(dict(g, body=g["body"] * (1.1 if big else 0.8)), r, L, slow=-18 if big else -24)
        ir = D.street(r, seconds=L, near=0.02, gap=(0.03, 0.1 + 0.06 * tail), echoes=7, lows=0.62 * tail if big else 0.08 + 0.26 * tail, highs=0.2 if big else 0.16, diffuse=-13 if big else -21)
        wet = D.mono(D.trim(D.through(dry, ir), L))
        x = D.fit((dry, 0), (D.unit(D.highpass(wet, 80)), g["street"] + (1.5 if big else -5)))
        if g["action"]:
            x = D.fit((x, 0), (action(g, r), g["act_db"] - 4))
        x = D.squash(D.unit(x), -16, 1.7, 0.002, 0.08)
        fade = 0.3
    elif band == "mid":
        L = 0.6
        dry = D.lowpass(core(g, r, L, slow=-22), 6500, 1)
        ir = D.street(r, seconds=L, near=0.04, gap=(0.04, 0.24), echoes=8, lows=0.2 + 0.22 * tail, highs=0.16, diffuse=-18)
        wet = D.mono(D.trim(D.through(dry, ir), L))
        x = D.fit((dry, 0), (D.unit(D.highpass(wet, 90)), g["street"] - 1))
        x = D.squash(D.unit(x), -16, 1.5, 0.003, 0.06)
        fade = 0.35
    else:
        far = band == "far"
        L = 0.8 if far else 1.0
        dry = core(g, r, L, slow=-24)
        cut = (2600 if far else 900) * (1.15 if small else 1)
        dry = D.lowpass(dry, cut, 2 if far else 3)
        # What is left of the snap, to place it by.
        edge = D.bandpass(core(g, r, 0.05), 1200, 5200 if far else 2600)
        ir = D.street(r, seconds=L, near=0.09 if far else 0.16, gap=(0.09, 0.36) if far else (0.16, 0.5), echoes=7, lows=0.5, highs=0.2, diffuse=-17)
        wet = D.lowpass(D.mono(D.trim(D.through(dry, ir), L)), 1500 if far else 600)
        x = D.fit((D.unit(dry), 0), (D.unit(edge), -14 if far else -20), (D.unit(D.highpass(wet, 50)), -8 if far else -5))
        # The thump goes down into the ground on the way: less of the bottom, so a busy fight doesn't rumble.
        x = D.shelf(x, 90, -5 if far else -3, high=False)
        fade = 0.55
    return D.close(D.trim(x, L), fade)
