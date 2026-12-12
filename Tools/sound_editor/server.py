#!/usr/bin/env python3
"""Water's sound editor: a local web page that lists every sound in the game, plays and loops each, sets its volume and
pitch, saves those to Assets/audio/tweaks.json (the game reads it when it starts, so they take effect on the next build),
and swaps in new sounds made by the AI sound generator (generate.py).

Run it with Tools/sound_editor/open.sh. Python's standard library only; it listens on 127.0.0.1 alone.

The sounds come from the game itself (`Slipstream --sound-export`, as made, before tweaks.json), exported again after a
sound is swapped, so the page always plays what the game would.
"""
import argparse
import array
import json
import math
import os
import re
import shutil
import struct
import subprocess
import sys
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
ASSETS = os.path.join(REPO, "Assets")
SFX = os.path.join(ASSETS, "audio", "sfx")
TWEAKS = os.path.join(ASSETS, "audio", "tweaks.json")
LEVELS = os.path.join(SFX, "levels.json")
# Which sound files the AI generator made, from what prompt: kept with them, for the credits.
MADE = os.path.join(SFX, "generated.json")
WORK = os.path.join(REPO, "build", "sound-editor")
EXPORT = os.path.join(WORK, "export")
GENERATED = os.path.join(WORK, "generated")
BACKUP = os.path.join(WORK, "backup")
BINARY = os.path.join(REPO, "build", "dd", "Build", "Products", "Release", "Slipstream.app", "Contents", "MacOS", "Slipstream")
# The generator's own Python, set up by setup_generator.sh, outside the repo.
GEN_HOME = os.path.expanduser("~/Library/Application Support/Slipstream/sfx-gen")
GEN_PYTHON = os.environ.get("SFX_GEN_PYTHON") or os.path.join(GEN_HOME, "venv", "bin", "python")
SAMPLE_RATE = 44100

lock = threading.Lock()


# --- WAV, read and written without numpy -------------------------------------------------------------------------------

def read_wav(path):
    """(channels, sample rate, [one array('f') per channel]) of a 16/24/32-bit PCM or 32-bit float WAV."""
    with open(path, "rb") as f:
        data = f.read()
    if data[:4] != b"RIFF" or data[8:12] != b"WAVE":
        raise ValueError("not a WAV file")
    pos, fmt, frames = 12, None, None
    while pos + 8 <= len(data):
        cid, size = data[pos:pos + 4], struct.unpack("<I", data[pos + 4:pos + 8])[0]
        body = data[pos + 8:pos + 8 + size]
        if cid == b"fmt ":
            tag, ch, sr, _, _, bits = struct.unpack("<HHIIHH", body[:16])
            if tag == 0xFFFE and len(body) >= 26:
                tag = struct.unpack("<H", body[24:26])[0]
            fmt = (tag, ch, sr, bits)
        elif cid == b"data":
            frames = body
        pos += 8 + size + (size & 1)
    if not fmt or frames is None:
        raise ValueError("WAV without fmt or data")
    tag, ch, sr, bits = fmt
    if tag == 3 and bits == 32:
        a = array.array("f"); a.frombytes(frames[:len(frames) // 4 * 4])
    elif tag == 1 and bits == 16:
        i = array.array("h"); i.frombytes(frames[:len(frames) // 2 * 2]); a = array.array("f", (x / 32768 for x in i))
    elif tag == 1 and bits == 32:
        i = array.array("i"); i.frombytes(frames[:len(frames) // 4 * 4]); a = array.array("f", (x / 2147483648 for x in i))
    elif tag == 1 and bits == 24:
        n = len(frames) // 3
        a = array.array("f", (int.from_bytes(frames[3 * k:3 * k + 3], "little", signed=True) / 8388608 for k in range(n)))
    else:
        raise ValueError(f"unsupported WAV format {tag}/{bits}")
    return ch, sr, [a[c::ch] for c in range(ch)]


def write_wav(path, sr, chans):
    """32-bit float WAV."""
    n = len(chans[0]); ch = len(chans)
    inter = array.array("f", bytes(4 * n * ch))
    for c in range(ch):
        inter[c::ch] = chans[c]
    body = inter.tobytes()
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 36 + len(body)) + b"WAVE")
        f.write(b"fmt " + struct.pack("<IHHIIHH", 16, 3, ch, sr, sr * ch * 4, ch * 4, 32))
        f.write(b"data" + struct.pack("<I", len(body)) + body)


def write_wav16(path, sr, chans):
    """16-bit WAV (clipped at full scale)."""
    n = len(chans[0]); ch = len(chans)
    inter = array.array("h", bytes(2 * n * ch))
    for c in range(ch):
        inter[c::ch] = array.array("h", (max(-32767, min(32767, int(round(x * 32767)))) for x in chans[c]))
    body = inter.tobytes()
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", 36 + len(body)) + b"WAVE")
        f.write(b"fmt " + struct.pack("<IHHIIHH", 16, 1, ch, sr, sr * ch * 2, ch * 2, 16))
        f.write(b"data" + struct.pack("<I", len(body)) + body)


def store(stem, takes_chans, levels):
    """A sound's takes into Assets/audio/sfx as the game's other files are: compressed (Apple Lossless, 16-bit), at
    most full scale; how much louder they are played than that goes in levels.json (dB), as Tools/sfx/levels.py does."""
    peak = max(max(max(abs(x) for x in c) for c in chans) for chans in takes_chans) or 1
    scale = min(1.0, 0.98 / peak)
    names = []
    for k, chans in enumerate(takes_chans):
        tmp = os.path.join(WORK, f"store-{k}.wav")
        write_wav16(tmp, SAMPLE_RATE, [array.array("f", (x * scale for x in c)) for c in chans])
        out = os.path.join(SFX, f"{stem}.{k}.caf")
        r = subprocess.run(["afconvert", "-f", "caff", "-d", "alac", tmp, out], capture_output=True, text=True)
        os.remove(tmp)
        if r.returncode != 0:
            raise RuntimeError("afconvert: " + r.stderr)
        names.append(os.path.basename(out))
    if scale < 1:
        levels[stem] = round(-20 * math.log10(scale), 2)
    else:
        levels.pop(stem, None)
    return names


def loudness(chans):
    """How loud a sound is while it sounds: the RMS over the stretch above 1% of its peak (so a long tail or silence
    around it doesn't count)."""
    peak = max((max(abs(min(c)), abs(max(c))) for c in chans if len(c)), default=0)
    if peak <= 0:
        return 0.0
    gate = peak * 0.01
    s, n = 0.0, 0
    for c in chans:
        for x in c:
            if abs(x) > gate:
                s += x * x; n += 1
    return math.sqrt(s / n) if n else 0.0


def prepared(chans, sr, loop, want_channels):
    """A generated take made ready for the game: 44.1 kHz (generate.py makes it so), quiet tail trimmed, faded at the
    ends so it never clicks, or for a loop its end crossfaded into its start; in the channels the old sound had."""
    if sr != SAMPLE_RATE:
        raise ValueError(f"expected {SAMPLE_RATE} Hz, got {sr}")
    if want_channels == 1 and len(chans) == 2:
        chans = [array.array("f", ((a + b) * 0.5 for a, b in zip(chans[0], chans[1])))]
    elif want_channels == 2 and len(chans) == 1:
        chans = [chans[0], array.array("f", chans[0])]
    n = len(chans[0])
    if loop:
        fade = min(int(0.6 * sr), n // 3)
        out = []
        for c in chans:
            body = array.array("f", c[:n - fade])
            for i in range(fade):
                # Equal power: the tail fades out over the head fading in.
                t = (i + 0.5) / fade
                body[i] = c[i] * math.sin(t * math.pi / 2) + c[n - fade + i] * math.cos(t * math.pi / 2)
            out.append(body)
        return out
    peak = max(max(abs(x) for x in c) for c in chans) or 1
    # The silence the model leaves before the sound: gone, so it plays the moment the game asks (a few ms kept).
    first = next((i for i in range(n) if any(abs(c[i]) > peak * 0.05 for c in chans)), 0)
    start = max(0, first - int(0.004 * sr))
    chans = [array.array("f", c[start:]) for c in chans]
    n -= start
    end = n
    while end > 1 and all(abs(c[end - 1]) < peak * 0.001 for c in chans):
        end -= 1
    end = min(n, end + int(0.05 * sr))
    out = []
    fin, fout = int(0.002 * sr), int(0.03 * sr)
    for c in chans:
        b = array.array("f", c[:end])
        for i in range(min(fin, len(b))):
            b[i] *= i / fin
        for i in range(min(fout, len(b))):
            b[len(b) - 1 - i] *= i / fout
        out.append(b)
    return out


# --- the game's sounds -------------------------------------------------------------------------------------------------

INSTALLED = "/Applications/Water.app/Contents/MacOS/Slipstream"


def knows_export(path):
    """Whether a game binary has --sound-export: one that doesn't would start the real game instead. Looked for by
    --sound-tweak-test, which came with it: Swift keeps a string as short as "--sound-export" inside the code, not as
    text a search can find."""
    try:
        with open(path, "rb") as f:
            return b"--sound-tweak-test" in f.read()
    except OSError:
        return False


def game_binary():
    """This checkout's build if it can export, else the installed game (it reads this checkout's Assets all the same)."""
    for path in (BINARY, INSTALLED):
        if knows_export(path):
            return path
    raise RuntimeError("No game build that can export sounds: run ./build.sh in the repo first.")


def export():
    """Every sound as the game makes it, from this checkout's Assets, into build/sound-editor/export."""
    binary = game_binary()
    os.makedirs(EXPORT, exist_ok=True)
    env = dict(os.environ, SLIPSTREAM_ASSETS=ASSETS)
    r = subprocess.run([binary, "--sound-export", EXPORT], env=env, capture_output=True, text=True, timeout=600)
    if r.returncode != 0 or not os.path.exists(os.path.join(EXPORT, "manifest.json")):
        raise RuntimeError("The sound export failed:\n" + r.stdout[-2000:] + r.stderr[-2000:])
    print(r.stdout.strip().splitlines()[-1] if r.stdout.strip() else "exported")


def stems():
    """The sound files there are: name -> [file names, in take order]."""
    out = {}
    for f in sorted(os.listdir(SFX)):
        m = re.match(r"^(.*)\.(\d+)\.caf$", f)
        if m:
            out.setdefault(m.group(1), []).append((int(m.group(2)), f))
    return {k: [f for _, f in sorted(v)] for k, v in out.items()}


def files_for(group, have):
    """What a sound is as files: (the file name its new takes go under, the other files to take away with the old ones
    since the game makes them from that one), or None where it can't come from a file."""
    if group == "ownPlasma":
        return None  # made from "plasma"
    m = re.match(r"^gun\.(\w+)$", group)
    if m:
        k = m.group(1)
        return f"gun.{k}.close", [f"gun.{k}.mid", f"gun.{k}.far", f"gun.{k}.distant"]
    if group.startswith("mech.") and group != "mech.cannon.own":
        name = group[5:]
        if name in have and f"{group}.near" not in have:
            return name, []
        return f"{group}.near", [f"{group}.mid", f"{group}.far"]
    return group, []


def min_takes(group):
    # A mech's steps go left, right, left...: six takes, three of each foot.
    return 6 if re.match(r"^mech\.step\d$", group) else 1


def load_json(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def manifest():
    m = load_json(os.path.join(EXPORT, "manifest.json"), {"sounds": []})
    tweaks = load_json(TWEAKS, {})
    made = load_json(MADE, {})
    have = stems()
    for s in m["sounds"]:
        for t in s["takes"]:
            t["file"] = "export/" + t["file"]
        t = tweaks.get(s["group"], {})
        s["volume"] = t.get("volume", 1)
        s["semitones"] = t.get("semitones", 0)
        f = files_for(s["group"], have)
        s["replaceable"] = f is not None
        s["file"] = f[0] if f else None
        s["fromFile"] = bool(f and f[0] in have)
        s["replaced"] = bool(f and os.path.exists(os.path.join(BACKUP, f[0], "meta.json")))
        s["swappedBy"] = made.get(f[0], {}).get("by", "you") if s["replaced"] else None
        s["minTakes"] = min_takes(s["group"])
        s["suggestions"] = load_json(os.path.join(GENERATED, f"{s['group']}-suggest", "suggestions.json"), [])
    m["generator"] = generator_status()
    m["exportedAt"] = os.path.getmtime(os.path.join(EXPORT, "manifest.json")) if os.path.exists(os.path.join(EXPORT, "manifest.json")) else 0
    return m


def save_tweaks(tweaks):
    old = load_json(TWEAKS, {})
    out = {k: v for k, v in old.items() if k.startswith("_")}
    for name, t in tweaks.items():
        v = round(float(t.get("volume", 1)), 3)
        st = round(float(t.get("semitones", 0)), 2)
        v = max(0.0, min(v, 8.0)); st = max(-24.0, min(st, 24.0))
        if v != 1 or st != 0:
            out[name] = {"volume": int(v) if v.is_integer() else v, "semitones": int(st) if st.is_integer() else st}
    with open(TWEAKS, "w") as f:
        json.dump(out, f, indent=2, sort_keys=True)
        f.write("\n")
    return len([k for k in out if not k.startswith("_")])


# --- swapping a sound for a generated one ------------------------------------------------------------------------------

def replace(group, takes, by=None):
    """Puts generated takes in as the sound's files (Assets/audio/sfx/<file>.<k>.caf), as loud as the old one was. The
    old files, and its level in levels.json, are kept in build/sound-editor/backup/<file> (the first time only, so
    Restore always goes back to the sound as it was before any swap)."""
    m = manifest()
    s = next((x for x in m["sounds"] if x["group"] == group), None)
    if not s or not s["replaceable"]:
        raise ValueError(f"{group} can't be swapped")
    if len(takes) < s["minTakes"]:
        raise ValueError(f"{group} needs at least {s['minTakes']} takes")
    have = stems()
    stem, others = files_for(group, have)
    levels = load_json(LEVELS, {})
    # How loud the old sound is, as the game has it before tweaks: its first close-up take.
    first = next((t for t in s["takes"] if re.search(r"\.(near|close)\.\d+$", t["name"])), None) \
        or next((t for t in s["takes"] if not t["far"]), s["takes"][0])
    _, _, old = read_wav(os.path.join(WORK, first["file"]))
    target = loudness(old)
    backup = os.path.join(BACKUP, stem)
    meta_path = os.path.join(backup, "meta.json")
    if not os.path.exists(meta_path):
        os.makedirs(backup, exist_ok=True)
        moved = []
        for name in [stem] + others:
            for f in have.get(name, []):
                shutil.move(os.path.join(SFX, f), os.path.join(backup, f)); moved.append(f)
        meta = {"group": group, "moved": moved, "levels": {n: levels[n] for n in [stem] + others if n in levels}, "added": []}
    else:
        meta = load_json(meta_path, {})
        for f in meta.get("added", []):
            p = os.path.join(SFX, f)
            if os.path.exists(p):
                os.remove(p)
        for name in [stem] + others:
            for f in have.get(name, []):
                if os.path.exists(os.path.join(SFX, f)):
                    os.remove(os.path.join(SFX, f))
    for n in [stem] + others:
        levels.pop(n, None)
    ready = []
    for path in takes:
        ch, sr, chans = read_wav(path)
        chans = prepared(chans, sr, s["loop"], s["channels"])
        g = target / (loudness(chans) or 1) if target > 0 else 1
        ready.append([array.array("f", (x * g for x in c)) for c in chans])
    added = store(stem, ready, levels)
    meta["added"] = added
    with open(meta_path, "w") as f:
        json.dump(meta, f, indent=2)
    with open(LEVELS, "w") as f:
        json.dump(levels, f, indent=0, sort_keys=True)
    prompt_file = os.path.join(os.path.dirname(takes[0]), "prompt.txt")
    made = load_json(MADE, {})
    made[stem] = {"sound": group, "files": added, "model": "stabilityai/stable-audio-3-small-sfx",
                  "licence": "Stability AI Community License", "made": time.strftime("%Y-%m-%d"),
                  "prompt": open(prompt_file).read().strip() if os.path.exists(prompt_file) else ""}
    if by:
        made[stem]["by"] = by
    write_json(MADE, made)
    export()
    return added


def write_json(path, d):
    if d:
        with open(path, "w") as f:
            json.dump(d, f, indent=2, sort_keys=True)
            f.write("\n")
    elif os.path.exists(path):
        os.remove(path)


def restore(group):
    have = stems()
    f = files_for(group, have)
    if not f:
        raise ValueError(f"{group} has no files")
    stem = f[0]
    backup = os.path.join(BACKUP, stem)
    meta = load_json(os.path.join(backup, "meta.json"), None)
    if not meta:
        raise ValueError(f"{group} hasn't been swapped")
    for a in meta.get("added", []):
        p = os.path.join(SFX, a)
        if os.path.exists(p):
            os.remove(p)
    for m in meta.get("moved", []):
        shutil.move(os.path.join(backup, m), os.path.join(SFX, m))
    levels = load_json(LEVELS, {})
    levels.update(meta.get("levels", {}))
    with open(LEVELS, "w") as fh:
        json.dump(levels, fh, indent=0, sort_keys=True)
    shutil.rmtree(backup)
    made = load_json(MADE, {})
    made.pop(stem, None)
    write_json(MADE, made)
    export()


# --- the generator -----------------------------------------------------------------------------------------------------

class Generator:
    """generate.py kept running in the generator's own Python, so the model is loaded once."""

    def __init__(self):
        self.proc = None
        self.lock = threading.Lock()

    def status(self):
        if not os.path.exists(GEN_PYTHON):
            return {"state": "missing", "detail": "Not set up yet: run Tools/sound_editor/setup_generator.sh"}
        if self.proc and self.proc.poll() is None:
            return {"state": "ready", "detail": "Stable Audio 3 Small SFX, loaded"}
        return {"state": "installed", "detail": "Stable Audio 3 Small SFX (loads on first use, a few seconds)"}

    def run(self, request):
        with self.lock:
            if not self.proc or self.proc.poll() is not None:
                if not os.path.exists(GEN_PYTHON):
                    raise RuntimeError("The generator isn't set up: run Tools/sound_editor/setup_generator.sh")
                self.proc = subprocess.Popen([GEN_PYTHON, "-I", os.path.join(HERE, "generate.py"), "--serve"],
                                             stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)
            self.proc.stdin.write(json.dumps(request) + "\n")
            self.proc.stdin.flush()
            line = self.proc.stdout.readline()
            if not line:
                self.proc = None
                raise RuntimeError("The generator stopped: see the terminal running open.sh")
            reply = json.loads(line)
            if "error" in reply:
                raise RuntimeError(reply["error"])
            return reply


generator = Generator()


def generator_status():
    return generator.status()


def generate(group, prompt, seconds, count, negative):
    out = os.path.join(GENERATED, f"{re.sub(r'[^A-Za-z0-9._-]', '_', group)}-{int(time.time() * 1000)}")
    os.makedirs(out, exist_ok=True)
    reply = generator.run({"prompt": prompt, "negative": negative, "seconds": seconds, "count": count, "out": out})
    with open(os.path.join(out, "prompt.txt"), "w") as f:
        f.write(prompt + "\n")
    return [os.path.relpath(p, WORK) for p in reply["files"]]


# --- the web server ----------------------------------------------------------------------------------------------------

class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        if not (args and str(args[0]).startswith("GET /work/")):
            sys.stderr.write("%s\n" % (fmt % args))

    def send(self, code, body, kind="application/json"):
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        elif isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        if path in ("/", "/index.html"):
            with open(os.path.join(HERE, "editor.html"), "rb") as f:
                return self.send(200, f.read(), "text/html; charset=utf-8")
        if path == "/favicon.ico":
            return self.send(204, b"")
        if path == "/api/manifest":
            return self.send(200, manifest())
        if path.startswith("/work/"):
            # Only files under build/sound-editor.
            p = os.path.realpath(os.path.join(WORK, urllib.parse.unquote(path[len("/work/"):])))
            if not p.startswith(os.path.realpath(WORK) + os.sep) or not os.path.isfile(p):
                return self.send(404, {"error": "no such file"})
            with open(p, "rb") as f:
                return self.send(200, f.read(), "audio/wav")
        self.send(404, {"error": "not found"})

    def do_POST(self):
        # Only the page itself, served from here, may change anything.
        origin = self.headers.get("Origin")
        host = self.headers.get("Host", "")
        if origin and urllib.parse.urlparse(origin).netloc != host:
            return self.send(403, {"error": "wrong origin"})
        n = int(self.headers.get("Content-Length") or 0)
        try:
            req = json.loads(self.rfile.read(n) or b"{}")
            path = urllib.parse.urlparse(self.path).path
            if path == "/api/tweaks":
                with lock:
                    count = save_tweaks(req.get("tweaks", {}))
                return self.send(200, {"saved": count, "file": os.path.relpath(TWEAKS, REPO)})
            if path == "/api/generate":
                seconds = max(1, min(math.ceil(float(req.get("seconds", 3)) - 1e-9), 30))  # whole seconds only
                count = max(1, min(int(req.get("count", 1)), 8))
                files = generate(req["group"], str(req["prompt"])[:500], seconds, count, str(req.get("negative", ""))[:300])
                return self.send(200, {"files": files})
            if path == "/api/replace":
                takes = []
                for f in req["files"]:
                    p = os.path.realpath(os.path.join(WORK, f))
                    if not p.startswith(os.path.realpath(GENERATED) + os.sep):
                        raise ValueError("not a generated file")
                    takes.append(p)
                with lock:
                    added = replace(req["group"], takes)
                return self.send(200, {"added": added, "manifest": manifest()})
            if path == "/api/restore":
                with lock:
                    restore(req["group"])
                return self.send(200, {"manifest": manifest()})
            if path == "/api/reexport":
                with lock:
                    export()
                return self.send(200, {"manifest": manifest()})
            self.send(404, {"error": "not found"})
        except Exception as e:  # shown on the page
            self.send(500, {"error": str(e) or type(e).__name__})


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8737)
    ap.add_argument("--no-export", action="store_true", help="use the last export as it is")
    a = ap.parse_args()
    os.makedirs(WORK, exist_ok=True)
    if not a.no_export or not os.path.exists(os.path.join(EXPORT, "manifest.json")):
        export()
    server = ThreadingHTTPServer(("127.0.0.1", a.port), Handler)
    print(f"Sound editor: http://127.0.0.1:{a.port}/  (Ctrl-C to stop)")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
