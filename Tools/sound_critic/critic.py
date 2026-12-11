"""The sound critic: measures every sound in the game and ranks them, worst first, with its reasons.

    Slipstream --sound-report <dir>
    python3.11 -I Tools/sound_critic/critic.py <dir> [--before <dir of an earlier report>] [--sheets]

Reads `<dir>/sounds.csv` and `<dir>/sounds/*.wav` (the sounds as the game holds them) and `<dir>/heard/*.wav` (each
event through the whole mix), and writes:

    <dir>/report.md          every sound's score, reasons and numbers, worst first; each family's levels side by side
    <dir>/scores.csv         the same, for a spreadsheet
    <dir>/sheets/*.png       with --sheets: spectrograms and waveforms, a sheet to a family

What it looks for is what separates a recording from a formula. Its limits were set by measuring recorded effects (doors,
thunder, footsteps, a jet, a hydraulic ram): the `life` of a recording was 2.5 to 5.2 dB, for instance.
"""
import argparse
import csv
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import numpy as np  # noqa: E402
import measure as M  # noqa: E402
import spectrogram as S  # noqa: E402

# How often a match plays each family, 1 to 5: what is heard most matters most.
HEARD = {"guns": 5, "guns far off": 5, "footsteps": 5, "impacts": 4, "explosions": 4, "mech weapons": 4, "mech weapons far off": 3,
         "mech feet": 4, "mech feet far off": 3, "gun handling": 4, "movement": 3, "interface": 3, "destruction": 3,
         "destruction far off": 2, "blades": 2, "mech body": 2, "mech body far off": 1, "ambience": 2, "zombies": 2,
         "impacts far off": 2, "explosions far off": 3}
# Single sounds heard more than the rest of their family, or less.
HEARD_NAME = {"mech.cannon.near": 5, "confirm": 5, "kill": 4, "ding": 4, "reload": 5, "boom": 5, "tick": 5, "thud": 5, "ping": 4,
              "c.reactor": 3, "j.low": 3, "j.high": 3, "fanfare": 1, "sad": 1, "pingCancel": 1, "zombie.owl": 1, "headshot": 2, "pin": 2,
              "armed": 1, "defused": 1, "beep": 1}

# What each family should be: (bands within 30 dB of the loudest, how far from one-curve-fits-all in dB, the slowest
# the attack may come in ms (None: free), how much longer the lows last than the highs, how long to fall 40 dB in s
# (least), takes wanted, stereo wanted, tones allowed).
WANT = {
    "guns":          dict(full=24, life=3.0, attack=6, dark=2.0, tail=0.45, takes=4, stereo=True),
    "guns far off":  dict(full=18, life=2.6, attack=40, dark=1.8, tail=0.5, takes=4),
    "explosions":    dict(full=24, life=3.0, attack=15, dark=2.5, tail=1.2, takes=3, stereo=True),
    "footsteps":     dict(full=20, life=2.5, attack=None, dark=None, tail=0.1, takes=6),
    "impacts":       dict(full=18, life=2.6, attack=12, dark=None, tail=0.12, takes=4),
    "mech weapons":  dict(full=22, life=2.8, attack=None, dark=1.5, tail=0.4, takes=3),
    "mech feet":     dict(full=20, life=2.8, attack=25, dark=1.8, tail=0.35, takes=4),
    "mech body":     dict(full=18, life=2.6, attack=None, dark=None, tail=0.2, takes=1),
    "destruction":   dict(full=22, life=3.0, attack=None, dark=1.5, tail=0.8, takes=2),
    "gun handling":  dict(full=16, life=2.6, attack=None, dark=None, tail=0.05, takes=1),
    "movement":      dict(full=18, life=2.4, attack=None, dark=None, tail=0.12, takes=2),
    "blades":        dict(full=16, life=2.4, attack=None, dark=None, tail=0.15, takes=2),
    "interface":     dict(full=3, life=0.8, attack=None, dark=None, tail=0.06, takes=1, tones=True),
    "ambience":      dict(full=18, life=1.2, attack=None, dark=None, tail=0.0, takes=1),
    "zombies":       dict(full=12, life=2.2, attack=None, dark=None, tail=0.2, takes=3, tones=True),
}
# Single sounds that aren't like the rest of their family. `light`: no weight wanted.
WANT_NAME = {
    "flashbang": dict(full=20, dark=1.5, tail=0.5, takes=2, light=True),
    "plasmaHit": dict(full=20, dark=1.5, tail=0.5, stereo=False),
    "smoke.pop": dict(full=18, dark=None, tail=0.8, takes=2, stereo=False, light=True),
    "megaboom": dict(takes=1),
    "c.alarm": dict(rests=True),
}
# Each event's loudness against the player's own rifle (own carbine's shot = 0), as heard in a match: (least, most).
LEVELS = [
    (r"^shot\.(rifle|carbine|machineGun|fal)@own", -2.5, 2.5, "your own rifles"),
    (r"^shot\.(marksman|fifty|heavyPistol)@own", -1, 5, "your own big guns"),
    (r"^shot\.(pistol|smg)@own", -6, 0, "your own small guns"),
    (r"^shot\..*@12m", -14, -3, "a gun 12 m off"),
    (r"^shot\..*@80m", -30, -12, "a gun 80 m off"),
    (r"^explosion@12m", -3, 6, "a blast 12 m off"),
    (r"^grenadeBlast@12m", -4, 4, "a frag 12 m off"),
    (r"^mechCannon@own", -6, 0, "your mech's cannon"),
    (r"^mechRocket@own", -10, -2, "your mech's rocket"),
    (r"^plasma@own", -6, 1, "your plasma"),
    (r"^sniperShot@own", -2, 5, "your mech's rifle"),
    (r"^mechStep\..*@own", -20, -8, "your mech's feet"),
    (r"^step@own", -34, -20, "your own feet"),
    (r"^step@6m", -34, -20, "someone's feet 6 m off"),
    (r"^impact\..*@6m", -30, -12, "a bullet striking 6 m off"),
    (r"^hit@6m", -26, -10, "someone hit 6 m off"),
    (r"^hitConfirm.*@own", -18, -6, "your hit's confirm"),
    (r"^kill@own", -16, -5, "your kill's confirm"),
    (r"^reload@own", -24, -9, "your reload"),
    (r"^(knock|revived|buy|roundWin|roundLose|ping\..*)@own", -22, -6, "the interface"),
]


def group_of(name):
    """A sound's name without its take's number."""
    return re.sub(r"\.\d+$", "", name)


def judge(name, ms, family, loop):
    """A score out of 100 for the takes of one sound, and the reasons it lost what it did."""
    base = family.replace(" far off", "")
    far = family.endswith("far off") and family != "guns far off"
    want = dict(WANT["guns far off"] if family == "guns far off" else WANT.get(base, WANT["mech body"]))
    if far:
        # Muffled on purpose: it need only not be cut, clipped or dead.
        want.update(full=9, life=1.8, attack=None, dark=None, stereo=False, tail=want["tail"] * 0.8)
    want.update(WANT_NAME.get(name, {}))
    lost = []

    def lose(points, why):
        if points >= 1:
            lost.append((round(points, 1), why))

    avg = lambda k: float(np.mean([m[k] for m in ms]))
    worst = lambda k: float(np.max([m[k] for m in ms]))
    if all(m["peak"] < -100 for m in ms):
        return 0, [(100, "silent")]

    # A formula's marks.
    life = avg("life")
    if life < want["life"] and not (loop and want["life"] > 1.2):
        lose(min(25, (want["life"] - life) * 12), f"lifeless: every band fades along one curve (moves {life:.1f} dB, a recording {want['life']:.1f}+)")
    full = avg("full_bands")
    if full < want["full"]:
        lose(min(20, (want["full"] - full) * 1.5), f"thin: {full:.0f} of 29 bands sound, wants {want['full']}")
    if want["dark"]:
        dark = avg("dark_tail")
        if dark < want["dark"]:
            lose(min(12, (want["dark"] - dark) * 8), f"its highs ring as long as its lows ({dark:.1f}x, wants {want['dark']}x): noise through a fader")
    if not want.get("tones"):
        tonal = avg("tonal")
        if tonal > 0.45 and full < 20:
            lose(min(15, (tonal - 0.45) * 35), f"beeps: {tonal * 100:.0f}% of it is bare tones")
        if avg("white") > -6 and avg("centroid") > 1500:
            lose(min(12, avg("white") + 10), f"white hiss on top ({avg('white'):+.0f} dB a hertz up there)")
    if worst("edges") > 60 and avg("tonal") > 0.2:
        lose(12, f"square edges ({worst('edges'):.0f} a second): buzzes and aliases")
    if avg("whistle") > 0.4 and avg("seconds") > 0.12 and base != "interface":
        lose(min(12, avg("whistle") * 14), f"harsh: a bare whistle at 2-6 kHz ({avg('whistle') * 100:.0f}%)")
    if family in ("guns", "explosions") and avg("air_db") < -22:
        lose(min(10, (-22 - avg("air_db")) * 0.8), f"dull: nothing over 6 kHz ({avg('air_db'):.0f} dB)")
    if base in ("guns", "explosions", "mech feet", "destruction") and not far and not want.get("light") and avg("low_db") < -8:
        lose(min(12, (-8 - avg("low_db")) * 1.5), f"no weight under 220 Hz ({avg('low_db'):.0f} dB)")

    # Its shape.
    if want["attack"] is not None and avg("attack_ms") > want["attack"]:
        lose(min(12, (avg("attack_ms") - want["attack"]) * 0.5), f"soft attack ({avg('attack_ms'):.0f} ms, wants {want['attack']})")
    if avg("start_ms") > 25 and base in ("guns", "impacts", "explosions", "footsteps", "interface", "gun handling"):
        lose(min(10, avg("start_ms") * 0.2), f"starts {avg('start_ms'):.0f} ms late")
    if not loop and avg("t40") < want["tail"]:
        lose(min(15, (want["tail"] - avg("t40")) / want["tail"] * 20), f"no tail: gone in {avg('t40'):.2f} s, wants {want['tail']:.2f}")
    if not loop and worst("end_db") > -30:
        lose(min(12, (worst("end_db") + 30) * 0.7 + 3), f"cut off {-worst('end_db'):.0f} dB down")

    # Faults.
    if worst("clipped_runs") > 2:
        lose(min(12, worst("clipped_runs") * 0.8), f"clipped ({worst('clipped_runs'):.0f} flat tops)")
    if worst("true_peak") > 0.5:
        lose(4, f"peaks {worst('true_peak'):+.1f} dB over full scale")
    if worst("dc") > -30 and worst("seconds") > 0.2:
        lose(4, f"off centre (DC {worst('dc'):.0f} dB)")
    if avg("subsonic") > 0.2:
        lose(min(8, avg("subsonic") * 12), f"{avg('subsonic') * 100:.0f}% of it under 22 Hz: unheard, and eats headroom")
    if loop:
        dip, jump = worst("seam_dip"), worst("seam_jump")
        dip = min(m["seam_dip"] for m in ms)
        if dip < -6 and not want.get("rests"):
            lose(min(20, -dip), f"a gap at the loop's seam ({dip:.0f} dB)")
        if jump > 1.5:
            lose(min(12, jump * 3), "a click at the loop's seam")
        if avg("seconds") < 2.5:
            lose(5, f"a short loop ({avg('seconds'):.1f} s): you hear it come round")

    # What it has been given.
    takes = len(ms)
    if takes < want["takes"] and not loop:
        lose((want["takes"] - takes) / want["takes"] * 14, f"{takes} take{'s' if takes > 1 else ''}, wants {want['takes']}: the very same sound each time")
    elif takes > 1:
        shapes = [m["bands_db"] for m in ms]
        d = np.mean([np.sqrt(np.mean((np.clip(a, -40, 0) - np.clip(b, -40, 0)) ** 2)) for i, a in enumerate(shapes) for b in shapes[i + 1:]])
        if d < 1.0 and base not in ("zombies",):
            lose(min(6, (1.0 - d) * 8), f"its takes are all but the same ({d:.1f} dB apart)")
    if want.get("stereo") and max(m["channels"] for m in ms) < 2:
        lose(8, "mono in both ears: no space round it")

    lost.sort(reverse=True)
    return max(0.0, 100 - sum(p for p, _ in lost)), lost


def read_report(d):
    """Every sound in a report, by group: (family, loop, [file names])."""
    groups = {}
    with open(f"{d}/sounds.csv") as f:
        for row in csv.DictReader(f):
            g = groups.setdefault(group_of(row["name"]), dict(family=row["family"], loop=row["loop"] == "1", names=[]))
            g["names"].append(row["name"])
    return groups


def score_report(d):
    out = {}
    for g, info in read_report(d).items():
        ms, xs = [], []
        for n in info["names"]:
            x, sr = M.load(f"{d}/sounds/{n}.wav")
            xs.append((n, x, sr))
            ms.append(M.measure(x, sr, info["loop"]))
        score, why = judge(g, ms, info["family"], info["loop"])
        heard = HEARD_NAME.get(g, HEARD.get(info["family"], 2))
        out[g] = dict(info, score=score, why=why, heard=heard, priority=(100 - score) * heard / 5, ms=ms, first=xs[0])
    return out


def heard_levels(d):
    levels = {}
    folder = f"{d}/heard"
    if os.path.isdir(folder):
        for f in sorted(os.listdir(folder)):
            if f.endswith(".wav"):
                x, sr = M.load(f"{folder}/{f}")
                levels[f[:-4]] = (M.loudness(x, sr), 20 * np.log10(max(np.abs(x).max(), 1e-10)))
    return levels


def level_findings(levels):
    ref = levels.get("shot.carbine@own", (None,))[0]
    out = []
    if ref is None:
        return ref, out
    for name, (l, pk) in levels.items():
        for pat, lo, hi, what in LEVELS:
            if re.search(pat, name):
                rel = l - ref
                verdict = "" if lo <= rel <= hi else (f"too quiet by {lo - rel:.1f} dB" if rel < lo else f"too loud by {rel - hi:.1f} dB")
                out.append((what, name, l, rel, lo, hi, verdict, pk))
                break
    return ref, out


def family_average(scores):
    fam = {}
    for g in scores.values():
        fam.setdefault(g["family"], []).append(g["score"])
    return {f: float(np.mean(v)) for f, v in fam.items()}


def overall(scores):
    w = [g["heard"] for g in scores.values()]
    return float(np.average([g["score"] for g in scores.values()], weights=w))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dir")
    ap.add_argument("--before")
    ap.add_argument("--sheets", action="store_true")
    a = ap.parse_args()
    scores = score_report(a.dir)
    before = score_report(a.before) if a.before else {}
    levels = heard_levels(a.dir)
    ref, findings = level_findings(levels)
    ranked = sorted(scores.items(), key=lambda kv: -kv[1]["priority"])

    L = ["# The sound critic's report", "",
         f"{sum(len(g['names']) for g in scores.values())} sounds, {len(scores)} different. Scores are out of 100, "
         "for how near a sound is to a studio recording of its kind; the order is by score and by how often a match plays it.", "",
         f"**Overall: {overall(scores):.0f}**" + (f", from **{overall(before):.0f}** before." if before else "."), "",
         "## By family", "", "| Family | Score |" + (" Before |" if before else "") + " Sounds |", "|---|---|" + ("---|" if before else "") + "---|"]
    fa, fb = family_average(scores), family_average(before) if before else {}
    for f, s in sorted(fa.items(), key=lambda kv: kv[1]):
        n = sum(1 for g in scores.values() if g["family"] == f)
        L.append(f"| {f} | {s:.0f} |" + (f" {fb[f]:.0f} |" if f in fb else " - |" if before else "") + f" {n} |")
    L += ["", "## Worst first", "", "| # | Sound | Family | Score |" + (" Before |" if before else "") + " Why |", "|---|---|---|---|" + ("---|" if before else "") + "---|"]
    for i, (n, g) in enumerate(ranked):
        why = "; ".join(w for _, w in g["why"][:5]) or "nothing"
        b = (f" {before[n]['score']:.0f} |" if n in before else " - |") if before else ""
        L.append(f"| {i + 1} | `{n}` | {g['family']} | {g['score']:.0f} |{b} {why} |")
    if findings:
        L += ["", "## Levels in a match", "", f"Loudest 0.4 s through the whole mix. Your own carbine's shot is {ref:.1f} LUFS; the rest are against it.", "",
              "| What | Event | LUFS | Against your rifle | Should be | |", "|---|---|---|---|---|---|"]
        for what, name, l, rel, lo, hi, v, pk in findings:
            L.append(f"| {what} | `{name}` | {l:.1f} | {rel:+.1f} dB | {lo:+.0f} to {hi:+.0f} | {v} |")
    L += ["", "## Every number", "", "| Sound | s | Peak dBFS | LUFS | Crest | Bands | Life | Lows/highs | Attack ms | -40 dB in s | Tonal | Sub/low/mid/presence/air % |", "|---|---|---|---|---|---|---|---|---|---|---|---|"]
    for n, g in sorted(scores.items()):
        av = lambda k: np.mean([m[k] for m in g["ms"]])
        L.append(f"| `{n}` x{len(g['ms'])} | {av('seconds'):.2f} | {av('peak'):.1f} | {av('lufs'):.1f} | {av('crest'):.0f} | {av('full_bands'):.0f} | {av('life'):.1f} | {av('dark_tail'):.1f} | "
                 f"{av('attack_ms'):.0f} | {av('t40'):.2f} | {av('tonal') * 100:.0f}% | {av('sub') * 100:.0f}/{av('low') * 100:.0f}/{av('mid') * 100:.0f}/{av('pres') * 100:.0f}/{av('air') * 100:.0f} |")
    open(f"{a.dir}/report.md", "w").write("\n".join(L) + "\n")
    with open(f"{a.dir}/scores.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["rank", "sound", "family", "score", "before", "heard", "reasons"])
        for i, (n, g) in enumerate(ranked):
            w.writerow([i + 1, n, g["family"], f"{g['score']:.1f}", f"{before[n]['score']:.1f}" if n in before else "", g["heard"], "; ".join(x for _, x in g["why"])])
    if a.sheets:
        os.makedirs(f"{a.dir}/sheets", exist_ok=True)
        fams = {}
        for n, g in scores.items():
            fams.setdefault(g["family"], []).append((n, g))
        for f, items in fams.items():
            panels = []
            for n, g in sorted(items, key=lambda kv: kv[1]["score"]):
                name, x, sr = g["first"]
                panels.append(S.panel(x.mean(axis=1), sr, f"{n}  {g['score']:.0f}", note=(g["why"][0][1][:66] if g["why"] else "")))
            for k in range(0, len(panels), 16):
                S.sheet(panels[k: k + 16], f"{a.dir}/sheets/{f.replace(' ', '_')}{'' if len(panels) <= 16 else '_' + str(k // 16 + 1)}.png")
    print(f"overall {overall(scores):.1f}" + (f" (before {overall(before):.1f})" if before else ""))
    for f, s in sorted(fa.items(), key=lambda kv: kv[1]):
        print(f"  {f:22s} {s:5.1f}" + (f"  before {fb[f]:5.1f}" if f in fb else ""))
    print("worst:")
    for n, g in ranked[:25]:
        print(f"  {g['score']:5.1f}  {n:28s} " + "; ".join(w for _, w in g["why"][:3]))


if __name__ == "__main__":
    main()
