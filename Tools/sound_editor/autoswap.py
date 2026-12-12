"""Swaps many sounds at once for AI-made ones, picking each sound's takes by measurement rather than by ear: run in the
generator's venv (setup_generator.sh), from the repo:

  "$HOME/Library/Application Support/Slipstream/sfx-gen/venv/bin/python" -I Tools/sound_editor/autoswap.py plan.json

plan.json: [{"group": ..., "prompt": ..., "takes": 3, "tries": 8, "seconds": 2.0, "negative": "..."}, ...]. For each,
it makes `tries` candidates and keeps the `takes` that score best against the sound they replace:
- a frequency balance near the old one's (a footstep stays low, a ping high),
- a length near the old one's, a clean start, and a one-shot dying away rather than going on (a loop instead holding
  steady), no clipping.
Swapped as the editor's Use button does (server.replace), marked "by": "Claude" in generated.json so they can be found
and reviewed in the editor ("Claude's swaps") and restored one by one.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import numpy as np  # noqa: E402

import generate  # noqa: E402
import server  # noqa: E402

RATE = server.SAMPLE_RATE


def mono(path):
    ch, sr, c = server.read_wav(path)
    return np.mean([np.frombuffer(x, dtype=np.float32) for x in c], axis=0), sr


def bands(x):
    """Log energy in third-octave bands, 40 Hz to 16 kHz, as a shape (its mean taken off)."""
    spec = np.abs(np.fft.rfft(x * np.hanning(len(x)), n=1 << int(np.ceil(np.log2(max(len(x), 2048)))))) ** 2
    freqs = np.linspace(0, RATE / 2, len(spec))
    edges = 40 * 2 ** (np.arange(0, 26) / 3)
    e = np.array([spec[(freqs >= lo) & (freqs < hi)].sum() + 1e-12 for lo, hi in zip(edges[:-1], edges[1:])])
    db = 10 * np.log10(e)
    return db - db.max()


def active(x):
    """The stretch of x above 2% of its peak: (start, end) in samples."""
    pk = np.abs(x).max() or 1
    idx = np.nonzero(np.abs(x) > pk * 0.02)[0]
    return (idx[0], idx[-1] + 1) if len(idx) else (0, 0)


def isolate(chans, rdur):
    """The one strongest event in a generated clip, as a sound designer would cut it: from the start of its attack to
    where it has died away (at most 2.5 times as long as the old sound, 0.3 s at least). Returns (channels, notes, penalty):
    cut off by the clip's end, or a second hit as loud inside it, count against it."""
    x = np.mean(chans, axis=0)
    w = int(0.01 * RATE)
    env = np.array([np.sqrt(np.mean(x[i:i + w] ** 2)) for i in range(0, len(x) - w + 1, w)]) + 1e-9
    m = int(np.argmax(env))
    top = env[m]
    s = m
    while s > 0 and env[s - 1] > top * 0.08:
        s -= 1
    cap = int(max(rdur * 2.5, 0.3) / 0.01)
    e, quiet = m, 0
    while e < len(env) - 1 and e - s < cap:
        e += 1
        quiet = quiet + 1 if env[e] < top * 0.02 else 0
        if quiet >= 5:
            break
    penalty, notes = 0.0, []
    if e >= len(env) - 1 and env[-1] > top * 0.1:
        penalty += 2
        notes.append("cut off")
    after = env[m:e + 1]
    low = np.minimum.accumulate(after)
    if np.any((low < top * 0.25) & (after > top * 0.6)):
        penalty += 1.5
        notes.append("two hits")
    a, b = max(0, s * w - int(0.005 * RATE)), min(len(x), (e + 1) * w)
    return [c[a:b] for c in chans], notes, penalty


def score(x, ref, loop):
    """Higher is better: how well a candidate (as it would go in) fits the sound it replaces."""
    if np.abs(x).max() < 1e-3:
        return -99, "silent"
    a0, a1 = active(x)
    r0, r1 = active(ref)
    dur, rdur = (a1 - a0) / RATE, max((r1 - r0) / RATE, 0.02)
    shape = -np.mean(np.abs(np.clip(bands(x), -60, 0) - np.clip(bands(ref), -60, 0))) / 10  # 0 alike .. -6 unlike
    notes = [f"shape {shape:.2f}"]
    s = shape
    clip = np.mean(np.abs(x) > 0.985)
    if clip > 0.002:
        s -= 1 + clip * 50
        notes.append(f"clips {clip:.3f}")
    w = int(0.05 * RATE)
    env = np.array([np.sqrt(np.mean(x[i:i + w] ** 2)) for i in range(0, max(len(x) - w, 1), w)]) + 1e-9
    if loop:
        steady = np.std(np.log(env[2:-2] if len(env) > 6 else env))
        s -= steady * 1.5
        notes.append(f"steady {steady:.2f}")
    else:
        s -= abs(np.log(max(dur, 0.02) / rdur)) * 0.8
        notes.append(f"{dur:.2f}s vs {rdur:.2f}s")
        # A one-shot dies away: its last quarter well under its loudest moment.
        tail = env[int(len(env) * 0.75):].mean() / env.max()
        if rdur < 4 and tail > 0.35:
            s -= (tail - 0.35) * 4
            notes.append(f"tail {tail:.2f}")
        # And starts at once: the loudest moment soon after it begins.
        lead = np.argmax(env) * 0.05
        if lead > max(0.25, rdur * 0.5):
            s -= 0.5
            notes.append(f"peaks late {lead:.2f}s")
    return s, ", ".join(notes)


def main():
    args = sys.argv[1:]
    suggest = 0
    if "--suggest" in args:
        i = args.index("--suggest")
        suggest = int(args[i + 1])
        del args[i:i + 2]
    plan = json.load(open(args[0]))
    only = set(args[1:])
    if suggest:
        return suggest_only(plan, only, suggest)
    m = server.manifest()
    by_group = {s["group"]: s for s in m["sounds"]}
    report = []
    # Swapping exports every sound again; once at the end does for all of them.
    real_export = server.export
    server.export = lambda: None
    for item in plan:
        g = item["group"]
        if only and g not in only:
            continue
        s = by_group.get(g)
        if not s or not s["replaceable"]:
            print(f"skip {g}: not swappable", flush=True)
            continue
        first = next((t for t in s["takes"] if not t["far"]), s["takes"][0])
        ref, _ = mono(os.path.join(server.WORK, first["file"]))
        takes = max(item.get("takes", 1), s["minTakes"])
        tries = max(item.get("tries", takes * 3), takes)
        rdur = len(ref) / RATE
        # Room round a one-shot for the model to place it anywhere: it is cut out afterwards (`isolate`).
        # Whole seconds only: asked for a fraction of one, the model makes noise.
        seconds = item.get("seconds") or int(min(30, max(2, np.ceil(rdur * 1.3) if s["loop"] else np.ceil(rdur * 1.5 + 1))))
        out = os.path.join(server.GENERATED, f"{g}-auto")
        os.makedirs(out, exist_ok=True)
        files = []
        while len(files) < tries:
            n = min(4, tries - len(files))
            r = generate.generate({"prompt": item["prompt"], "negative": item.get("negative", "music, speech, voice, low quality"),
                                   "seconds": seconds, "count": n, "out": os.path.join(out, "batch")})
            for f in r["files"]:
                dst = os.path.join(out, f"{len(files)}.wav")
                os.replace(f, dst)
                files.append(dst)
        with open(os.path.join(out, "prompt.txt"), "w") as fh:
            fh.write(item["prompt"] + "\n")
        scored = []
        r0, r1 = active(ref)
        for f in files:
            ch, sr, c = server.read_wav(f)
            chans = [np.frombuffer(p, dtype=np.float32).copy() for p in c]
            extra, pen = [], 0.0
            if not s["loop"]:
                chans, extra, pen = isolate(chans, max((r1 - r0) / RATE, 0.05))
                f = f[:-4] + ".cut.wav"
                server.write_wav(f, RATE, [server.array.array("f", c.tolist()) for c in chans])
            prepared = server.prepared([server.array.array("f", c.tolist()) for c in chans], RATE, s["loop"], s["channels"])
            x = np.mean([np.frombuffer(p, dtype=np.float32) for p in prepared], axis=0)
            sc, why = score(x, ref, s["loop"])
            scored.append((sc - pen, f, ", ".join([why] + extra)))
        scored.sort(key=lambda t: -t[0])
        keep = [f for sc, f, why in scored[:takes] if sc > -90]
        if len(keep) < s["minTakes"]:
            print(f"FAILED {g}: too few usable takes", flush=True)
            continue
        server.replace(g, keep, by="Claude")
        best = scored[0]
        line = f"{g}: kept {len(keep)} of {len(files)}; best {best[0]:.2f} ({best[2]}); worst kept {scored[len(keep) - 1][0]:.2f}"
        print(line, flush=True)
        report.append({"group": g, "kept": len(keep), "of": len(files), "scores": [round(t[0], 2) for t in scored],
                       "best": best[2], "prompt": item["prompt"]})
    server.export = real_export
    server.export()
    with open(os.path.join(server.WORK, "autoswap-report.json"), "w") as fh:
        json.dump(report, fh, indent=1)


def candidates(s, item, ref, out):
    """`item["tries"]` takes for one plan entry, each cut and scored against `ref`: [(score, file, notes, prompt)]."""
    rdur = len(ref) / RATE
    tries = item.get("tries", 6)
    seconds = item.get("seconds") or int(min(30, max(2, np.ceil(rdur * 1.3) if s["loop"] else np.ceil(rdur * 1.5 + 1))))
    os.makedirs(out, exist_ok=True)
    files = []
    while len(files) < tries:
        r = generate.generate({"prompt": item["prompt"], "negative": item.get("negative", "music, speech, voice, low quality"),
                               "seconds": seconds, "count": min(4, tries - len(files)), "out": os.path.join(out, "batch")})
        for f in r["files"]:
            dst = os.path.join(out, f"{len(os.listdir(out))}.wav")
            os.replace(f, dst)
            files.append(dst)
    r0, r1 = active(ref)
    got = []
    for f in files:
        ch, sr, c = server.read_wav(f)
        chans = [np.frombuffer(p, dtype=np.float32).copy() for p in c]
        extra, pen = [], 0.0
        if not s["loop"]:
            chans, extra, pen = isolate(chans, max((r1 - r0) / RATE, 0.05))
        prepared = server.prepared([server.array.array("f", c.tolist()) for c in chans], RATE, s["loop"], s["channels"])
        x = np.mean([np.frombuffer(p, dtype=np.float32) for p in prepared], axis=0)
        sc, why = score(x, ref, s["loop"])
        cut = f[:-4] + ".ready.wav"
        server.write_wav(cut, RATE, prepared)
        got.append((sc - pen, cut, ", ".join([why] + extra), item["prompt"]))
    return got


def suggest_only(plan, only, keep):
    """`--suggest N`: for each sound, candidates from all its plan entries (several prompts), the best N kept, ready to
    play, in build/sound-editor/generated/<sound>-suggest for the editor to offer (nothing swapped). Scored against
    the sound as it was first made (the backup), not a swap being replaced."""
    import shutil
    m = server.manifest()
    by_group = {s["group"]: s for s in m["sounds"]}
    groups = []
    for item in plan:
        if (not only or item["group"] in only) and item["group"] not in groups:
            groups.append(item["group"])
    for g in groups:
        s = by_group[g]
        first = next((t for t in s["takes"] if not t["far"]), s["takes"][0])
        ref, _ = mono(os.path.join(server.WORK, first["file"]))
        work = os.path.join(server.GENERATED, f"{g}-pool")
        shutil.rmtree(work, ignore_errors=True)
        pool = []
        for n, item in enumerate(i for i in plan if i["group"] == g):
            pool += candidates(s, item, ref, os.path.join(work, str(n)))
        pool.sort(key=lambda t: -t[0])
        out = os.path.join(server.GENERATED, f"{g}-suggest")
        shutil.rmtree(out, ignore_errors=True)
        os.makedirs(out)
        listed = []
        for k, (sc, f, why, prompt) in enumerate(pool[:keep]):
            dst = os.path.join(out, f"{k}.wav")
            shutil.copy(f, dst)
            listed.append({"file": os.path.relpath(dst, server.WORK), "prompt": prompt, "score": round(sc, 2), "notes": why})
        with open(os.path.join(out, "suggestions.json"), "w") as fh:
            json.dump(listed, fh, indent=1)
        print(f"{g}: {len(listed)} suggestions from {len(pool)} takes", flush=True)


if __name__ == "__main__":
    main()
