"""Small fittings that say how big a mech is: guard rails, ladder rungs, tow cable, shackles, hoses, stowage, whip aerials.

    /opt/homebrew/bin/python3.14 -I Tools/gfx/make_mech_kits.py .

Writes `Assets/models/<part>_kit/` (glTF, one mesh, one little palette of a texture) for the parts in KITS, and
`Assets/models/mech_kits.json`, which says where in its part each goes (`MechLook.kits`, `Presenter.addPiece`). Everything is
set on the part's own surface by casting rays at it, in metres at a mech's true size (its parts are made a third of that):
x to its right, y up, -z its front, the part as the game loads it. Looks only: hit boxes know nothing of it.
Original work.
"""
import json, os, sys
import numpy as np
from PIL import Image

ROOT = sys.argv[1] if len(sys.argv) > 1 else "."
MODELS = os.path.join(ROOT, "Assets/models")
K = 3.0
PAINT, DARK, STEEL, RUBBER, CANVAS, RED, LENS, OLIVE = range(8)


def load(name):
    g = json.load(open(f"{MODELS}/{name}/{name}.gltf"))
    b = open(f"{MODELS}/{name}/{name}.bin", "rb").read()
    def acc(i):
        a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]
        t = {5126: np.float32, 5125: np.uint32, 5123: np.uint16}[a["componentType"]]; c = {"VEC3": 3, "VEC2": 2, "SCALAR": 1}[a["type"]]
        return np.frombuffer(b, t, a["count"] * c, v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, c)
    p = g["meshes"][0]["primitives"][0]
    P = acc(p["attributes"]["POSITION"]).astype(float); I = acc(p["indices"]).reshape(-1, 3)
    lo, hi = P.min(0), P.max(0)
    return (P - [(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2]) * K, I


def unit(v):
    v = np.asarray(v, float); return v / max(np.linalg.norm(v), 1e-9)


class Kit:
    def __init__(self, part):
        self.part = part
        P, I = load(part)
        self.a, self.b, self.c = P[I[:, 0]], P[I[:, 1]], P[I[:, 2]]
        self.P, self.N, self.U, self.I = [], [], [], []
        self.n = 0
        self.missed = 0

    def hit(self, o, d):
        """The first of the part's surface from `o` along `d`: the point and its normal, or None."""
        o = np.asarray(o, float); d = unit(d)
        e1, e2 = self.b - self.a, self.c - self.a
        h = np.cross(d, e2); det = (e1 * h).sum(1)
        ok = np.abs(det) > 1e-9
        f = np.where(ok, 1 / np.where(ok, det, 1), 0)
        s = o - self.a; u = f * (s * h).sum(1)
        q = np.cross(s, e1); v = f * (q @ d); t = f * (e2 * q).sum(1)
        m = ok & (u >= -1e-6) & (v >= -1e-6) & (u + v <= 1 + 1e-6) & (t > 1e-4)
        if not m.any():
            self.missed += 1
            return None
        i = np.where(m)[0][np.argmin(t[m])]
        n = unit(np.cross(e1[i], e2[i]))
        return o + d * t[i], n if n @ d < 0 else -n

    def add(self, P, N, I, cell):
        P = np.asarray(P, float); N = np.asarray(N, float)
        U = np.zeros((len(P), 2)); U[:, 0] = (cell + 0.5) / 8; U[:, 1] = 0.5
        # (A little up and down its cell, for the grain in it.)
        U[:, 0] += (np.sin(P @ [3.1, 7.7, 5.3] * 4) * 0.3) / 8; U[:, 1] += np.cos(P @ [6.1, 2.7, 8.3] * 4) * 0.4
        self.P.append(P); self.N.append(N); self.U.append(U); self.I.append(np.asarray(I) + self.n); self.n += len(P)

    def tube(self, pts, r, cell, sides=8, caps=True, taper=None):
        """A round bar along points."""
        pts = np.asarray(pts, float); n = len(pts)
        T = np.zeros_like(pts)
        for i in range(n):
            T[i] = unit(unit(pts[min(i + 1, n - 1)] - pts[i] + 1e-12) + unit(pts[i] - pts[max(i - 1, 0)] + 1e-12)) if 0 < i < n - 1 else unit(pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)])
        x = unit(np.cross(T[0], [0, 1, 0] if abs(T[0][1]) < 0.9 else [1, 0, 0]))
        P, N, I = [], [], []
        for i in range(n):
            x = unit(x - T[i] * (x @ T[i])); y = np.cross(T[i], x)
            k = 1.0
            if 0 < i < n - 1:
                k = 1 / max(np.sqrt((1 + unit(pts[i + 1] - pts[i]) @ unit(pts[i] - pts[i - 1])) / 2), 0.6)
            rr = r if taper is None else r + (taper - r) * i / (n - 1)
            for j in range(sides):
                a = 2 * np.pi * j / sides; d = x * np.cos(a) + y * np.sin(a)
                P.append(pts[i] + d * rr * (k if sides > 4 else 1)); N.append(d)
        for i in range(n - 1):
            for j in range(sides):
                a, b = i * sides + j, i * sides + (j + 1) % sides
                I += [[a, b, b + sides], [a, b + sides, a + sides]]
        if caps:
            for i, s in ((0, -1), (n - 1, 1)):
                c = len(P); P.append(pts[i]); N.append(T[i] * s)
                ring = len(P)
                for j in range(sides): P.append(P[i * sides + j]); N.append(T[i] * s)
                for j in range(sides):
                    a, b = ring + j, ring + (j + 1) % sides
                    I.append([c, a, b] if s > 0 else [c, b, a])
        self.add(P, N, I, cell)

    def box(self, at, x, y, z, half, cell, bevel=0.012):
        """A box, its edges taken off."""
        x, y, z = unit(x), unit(y), unit(z); ax = [x, y, z]; h = np.asarray(half, float); b = min(bevel, h.min() * 0.6)
        P, N, I = [], [], []
        def face(ps, n):
            i = len(P); P.extend(ps); N.extend([n] * len(ps))
            if np.cross(ps[1] - ps[0], ps[2] - ps[0]) @ n < 0: I.extend([[i, i + k + 1, i + k] for k in range(1, len(ps) - 1)])
            else: I.extend([[i, i + k, i + k + 1] for k in range(1, len(ps) - 1)])
        at = np.asarray(at, float)
        for i in range(3):
            j, k = (i + 1) % 3, (i + 2) % 3
            for s in (-1, 1):
                face([at + ax[i] * s * h[i] + ax[j] * u * (h[j] - b) + ax[k] * v * (h[k] - b) for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1))], ax[i] * s)
                for t in (-1, 1):   # the edge between this face and the next axis's
                    face([at + ax[i] * s * (h[i] - q) + ax[j] * t * (h[j] - (b - q)) + ax[k] * v * (h[k] - b)
                          for q, v in ((0, -1), (b, -1), (b, 1), (0, 1))], unit(ax[i] * s + ax[j] * t))
        for sx in (-1, 1):
            for sy in (-1, 1):
                for sz in (-1, 1):
                    s = [sx, sy, sz]; c = at + sum(ax[i] * s[i] * (h[i] - b) for i in range(3))
                    face([c + ax[i] * s[i] * b for i in range(3)], unit(sum(ax[i] * s[i] for i in range(3))))
        self.add(P, N, I, cell)

    # ---- what it is hung with

    def foot(self, p, n, r=0.045):
        """The flange a post stands on."""
        self.tube([p - n * 0.01, p + n * 0.014], r, DARK, 10)

    def rail(self, posts, height=0.95, mid=True, r=0.021, cell=PAINT):
        """A guard rail: posts where these (origin, direction) rays strike, a rail along their tops and one half way."""
        got = [h for h in (self.hit(o, d) for o, d in posts) if h]
        if len(got) < 2: return
        up = np.array([0, 1.0, 0])
        tops = [p + up * height for p, _ in got]
        for (p, n), t in zip(got, tops): self.foot(p, n); self.tube([p, t], r * 0.95, cell, 8)
        self.tube(tops, r * 1.1, cell, 10)
        if mid: self.tube([p + up * height * 0.52 for p, _ in got], r * 0.75, cell, 8)

    def grab(self, o, d, along, length=0.42, out=0.085, r=0.013, cell=STEEL):
        """A handle or a rung: a bar held off the surface at both ends."""
        a = unit(along); o = np.asarray(o, float)
        u, v = self.hit(o - a * length / 2, d), self.hit(o + a * length / 2, d)
        if not u or not v: return
        n = unit(u[1] + v[1]); p, q = u[0], v[0]; c = 0.03
        w = unit(q - p)
        self.foot(p, n, r * 2.1); self.foot(q, n, r * 2.1)
        self.tube([p, p + n * (out - c), p + n * (out - c * 0.3) + w * c * 0.3, p + n * out + w * c, q + n * out - w * c, q + n * (out - c * 0.3) - w * c * 0.3, q + n * (out - c), q], r, cell, 8)

    def rungs(self, foot, top, d, along, count, **kw):
        for i in range(count): self.grab(np.asarray(foot, float) + (np.asarray(top, float) - foot) * i / max(count - 1, 1), d, along, **kw)

    def ring(self, o, d, size=0.085, r=0.017, hang=True, cell=STEEL):
        """A lifting eye or a shackle on its pad."""
        h = self.hit(o, d)
        if not h: return
        p, n = h; x = unit(np.cross(n, [0, 1, 0] if abs(n[1]) < 0.9 else [0, 0, 1])); y = np.cross(x, n)
        self.box(p + n * 0.012, x, y, n, (size * 1.05, size * 0.8, 0.018), DARK, 0.006)
        self.tube([p + n * 0.03 - x * size * 0.55, p + n * 0.03 + x * size * 0.55], r * 1.2, DARK, 8)
        way = unit(n * 0.5 + np.array([0, -1.0, 0])) if hang and abs(n[1]) < 0.9 else unit(n + y * 0.5)
        c = p + n * 0.035 + way * size * 0.9
        self.tube([c + x * np.cos(a) * size * 0.62 + way * np.sin(a) * size for a in np.linspace(-2.3, np.pi + 2.3 - np.pi / 1.0 + 0.85, 14)], r, cell, 8)

    def run(self, rays, r, cell, lift=0.0, sag=0.0, clamps=True, steps=5):
        """A hose or a cable lying on the surface through where the rays strike, hanging `sag` between."""
        got = [h for h in (self.hit(o, d) for o, d in rays) if h]
        if len(got) < 2: return
        pts = []
        for i in range(len(got) - 1):
            (p, n), (q, m) = got[i], got[i + 1]
            for s in np.linspace(0, 1, steps, endpoint=False):
                e = s * s * (3 - 2 * s); w = unit(n * (1 - s) + m * s)
                pts.append(p + (q - p) * s + w * (r + lift) + np.array([0, -1, 0]) * sag * 4 * s * (1 - s) * (1 if i or True else 0) + w * 0 * e)
        pts.append(got[-1][0] + got[-1][1] * (r + lift))
        self.tube(pts, r, cell, 8)
        if clamps:
            for i, (p, n) in enumerate(got):
                j = min(i * steps, len(pts) - 1); t = unit(pts[min(j + 1, len(pts) - 1)] - pts[max(j - 1, 0)])
                side = unit(np.cross(n, t))
                self.box(p + n * (r + lift), side, t, n, (r * 1.55, 0.022, r + lift + 0.006), DARK, 0.004)

    def can(self, at, x, z, cell=OLIVE):
        """A twenty-litre can, standing: 0.35 by 0.165 by 0.47."""
        at = np.asarray(at, float); y = np.array([0, 1.0, 0])
        self.box(at + y * 0.215, x, y, z, (0.172, 0.215, 0.082), cell, 0.03)
        for s in (-1, 0, 1): self.tube([at + y * 0.425 + unit(z) * 0.045 * s - unit(x) * 0.07, at + y * 0.468 + unit(z) * 0.045 * s - unit(x) * 0.05,
                                        at + y * 0.468 + unit(z) * 0.045 * s + unit(x) * 0.06, at + y * 0.425 + unit(z) * 0.045 * s + unit(x) * 0.08], 0.009, cell, 6)
        self.tube([at + y * 0.42 + unit(x) * 0.13, at + y * 0.475 + unit(x) * 0.145], 0.028, DARK, 10)

    def roll(self, a, b, r=0.13, cell=CANVAS):
        """Something rolled up in canvas, strapped."""
        a, b = np.asarray(a, float), np.asarray(b, float); t = unit(b - a); n = 9
        pts = [a + (b - a) * i / (n - 1) for i in range(n)]
        self.tube(pts, r, cell, 14)
        self.tube([a + t * -0.012, a + t * 0.012], r * 0.55, DARK, 12); self.tube([b + t * -0.012, b + t * 0.012], r * 0.55, DARK, 12)
        for s in (0.2, 0.8):
            c = a + (b - a) * s; self.tube([c - t * 0.022, c + t * 0.022], r * 1.035, DARK, 14, caps=False)

    def crate(self, at, x, z, half=(0.26, 0.17, 0.17), cell=OLIVE):
        at = np.asarray(at, float); y = np.array([0, 1.0, 0]); x, z = unit(x), unit(z); h = half
        self.box(at + y * h[1], x, y, z, h, cell, 0.012)
        self.box(at + y * (2 * h[1] - 0.045), x, y, z, (h[0] + 0.010, 0.012, h[2] + 0.010), cell, 0.004)
        for s in (-1, 1):
            self.box(at + y * (2 * h[1] - 0.06) + x * s * h[0] * 0.55 - z * (h[2] + 0.012), x, y, z, (0.022, 0.035, 0.008), STEEL, 0.003)
            self.tube([at + y * h[1] + x * s * (h[0] + 0.004) - z * 0.07, at + y * h[1] + x * s * (h[0] + 0.04) - z * 0.06,
                       at + y * h[1] + x * s * (h[0] + 0.04) + z * 0.06, at + y * h[1] + x * s * (h[0] + 0.004) + z * 0.07], 0.008, STEEL, 6)

    def whip(self, o, tall=2.3, lean=(0.05, 0, 0.12)):
        h = self.hit(o, (0, -1, 0))
        if not h: return
        p, _ = h; y = np.array([0, 1.0, 0])
        self.tube([p, p + y * 0.05], 0.065, DARK, 12); self.tube([p + y * 0.05, p + y * 0.13], 0.034, RUBBER, 10)
        for i in range(5): self.tube([p + y * (0.14 + 0.022 * i), p + y * (0.152 + 0.022 * i)], 0.026, STEEL, 10)
        l = np.asarray(lean, float)
        self.tube([p + y * (0.13 + tall * s) + l * s * s * tall for s in np.linspace(0, 1, 9)], 0.011, DARK, 6, taper=0.0035)

    def lamp(self, o, d, size=0.05):
        """A marker lamp in its guard."""
        h = self.hit(o, d)
        if not h: return
        p, n = h
        self.tube([p, p + n * 0.02], size * 1.5, DARK, 12); self.tube([p + n * 0.02, p + n * 0.055, p + n * 0.07], size, LENS, 12)
        x = unit(np.cross(n, [0.3, 1, 0.2])); y = np.cross(n, x)
        for v in (x, y): self.tube([p + v * size * 1.25, p + v * size * 1.2 + n * 0.06, p + n * 0.092, p - v * size * 1.2 + n * 0.06, p - v * size * 1.25], 0.005, STEEL, 5)

    def tag(self, o, d, long=0.40):
        """A red streamer: taken off before it moves, or forgotten."""
        h = self.hit(o, d)
        if not h: return
        p, n = h; x = unit(np.cross([0, 1, 0], n)); y = np.array([0, 1.0, 0])
        self.tube([p, p + n * 0.03], 0.012, STEEL, 6)
        self.box(p + n * 0.03 - y * long / 2, x, y, n, (0.032, long / 2, 0.003), RED, 0.001)

    def tool(self, a, b, d, cell=PAINT, blade=True):
        """A long tool clipped to it."""
        u, v = self.hit(a, d), self.hit(b, d)
        if not u or not v: return
        n = unit(u[1] + v[1]); p, q = u[0] + n * 0.045, v[0] + n * 0.045; t = unit(q - p); s = unit(np.cross(n, t))
        self.tube([p, q], 0.018, CANVAS, 8)
        if blade: self.box(q + t * 0.13, s, t, n, (0.10, 0.15, 0.008), DARK, 0.006); self.box(p - t * 0.02, s, t, n, (0.06, 0.018, 0.016), CANVAS, 0.006)
        else: self.tube([q, q + t * 0.10 + n * 0.03], 0.020, DARK, 8)
        for k in (0.2, 0.75): self.box(p + (q - p) * k - n * 0.02, s, t, n, (0.036, 0.018, 0.034), DARK, 0.004)

    # ---- to a file

    def write(self, paint):
        name = f"{self.part}_kit"; d = f"{MODELS}/{name}"; os.makedirs(d, exist_ok=True)
        P = np.concatenate(self.P) / K; N = np.concatenate(self.N); U = np.concatenate(self.U); I = np.concatenate(self.I)
        lo, hi = P.min(0), P.max(0)
        at = [(lo[0] + hi[0]) / 2, lo[1], (lo[2] + hi[2]) / 2]      # what the loader takes off it again
        chunks = [P.astype(np.float32).tobytes(), N.astype(np.float32).tobytes(), U.astype(np.float32).tobytes(), I.astype(np.uint32).tobytes()]
        views, off = [], 0
        for c in chunks: views.append({"buffer": 0, "byteOffset": off, "byteLength": len(c)}); off += len(c)
        g = {"asset": {"version": "2.0", "generator": "Slipstream make_mech_kits.py", "copyright": "CC0"}, "scene": 0, "scenes": [{"nodes": [0]}],
             "nodes": [{"mesh": 0, "name": name}],
             "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3, "material": 0}]}],
             "materials": [{"name": name, "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "metallicRoughnessTexture": {"index": 1}, "metallicFactor": 1.0, "roughnessFactor": 1.0}}],
             "textures": [{"source": 0}, {"source": 1}], "images": [{"uri": f"{name}_albedo.png"}, {"uri": f"{name}_orm.png"}],
             "accessors": [{"bufferView": 0, "componentType": 5126, "count": len(P), "type": "VEC3", "min": lo.tolist(), "max": hi.tolist()},
                           {"bufferView": 1, "componentType": 5126, "count": len(P), "type": "VEC3"},
                           {"bufferView": 2, "componentType": 5126, "count": len(P), "type": "VEC2"},
                           {"bufferView": 3, "componentType": 5125, "count": int(I.size), "type": "SCALAR"}],
             "bufferViews": views, "buffers": [{"uri": f"{name}.bin", "byteLength": off}]}
        json.dump(g, open(f"{d}/{name}.gltf", "w")); open(f"{d}/{name}.bin", "wb").write(b"".join(chunks))
        #        paint  dark steel        bright steel      rubber        canvas           red            lens          olive
        colours = [paint, (46, 47, 48), (128, 126, 120), (24, 24, 25), (112, 98, 72), (150, 26, 20), (150, 66, 10), (74, 78, 50)]
        rough = [0.62, 0.55, 0.42, 0.85, 0.93, 0.80, 0.18, 0.66]; metal = [0, 0.85, 0.95, 0, 0, 0, 0, 0]
        rng = np.random.default_rng(5); n = rng.random((32, 256, 1))
        alb = np.zeros((32, 256, 3)); orm = np.zeros((32, 256, 3))
        for i in range(8):
            s = slice(i * 32, i * 32 + 32)
            alb[:, s] = np.array(colours[i]) * (0.88 + 0.24 * n[:, s]); orm[:, s] = [255, 255 * rough[i], 255 * metal[i]]
        Image.fromarray(alb.clip(0, 255).astype(np.uint8)).save(f"{d}/{name}_albedo.png"); Image.fromarray(orm.astype(np.uint8)).save(f"{d}/{name}_orm.png")
        print(f"{name}: {len(I)} triangles, {self.missed} rays missed, {np.round((hi - lo) * K, 2)} m")
        return {"model": name, "at": [round(float(v), 6) for v in at]}


def paint_of(part):
    """The commonest dull colour of a part's own picture."""
    f = json.load(open(f"{MODELS}/{part}/{part}.gltf"))["images"][0]["uri"]
    a = np.asarray(Image.open(f"{MODELS}/{part}/{f}").convert("RGB").resize((256, 256))).reshape(-1, 3).astype(int)
    q = a // 16; keys, count = np.unique(q[:, 0] * 256 + q[:, 1] * 16 + q[:, 2], return_counts=True)
    order = np.argsort(-count)
    for k in keys[order]:
        c = a[(q[:, 0] * 256 + q[:, 1] * 16 + q[:, 2]) == k].mean(0)
        if 38 < c.max() < 225: return tuple(int(v) for v in c)
    return (90, 92, 80)


D, F, B, R, L = (0, -1, 0), (0, 0, 1), (0, 0, -1), (-1, 0, 0), (1, 0, 0)     # looking down, at its front, at its back, at its right side, its left


def mech_torso(k):
    X = np.array([1.0, 0, 0]); Z = np.array([0, 0, 1.0])
    # A guard rail down both sides of the roof and across the back, open where the ladder comes up.
    k.rail([((-2.30, 9, -1.55), D), ((-2.36, 9, -0.55), D), ((-2.42, 9, 0.42), D)])
    k.rail([((2.30, 9, -1.55), D), ((2.36, 9, -0.55), D), ((2.45, 9, 0.98), D), ((1.25, 9, 0.98), D)])
    # The ladder: up its back beside the engine, over the edge.
    k.rungs((-2.84, 2.40, 9), (-2.56, 5.45, 9), B, X, 11, length=0.36, out=0.11, r=0.015)
    k.grab((-2.05, 9, 0.9), D, Z, length=0.34, out=0.16, r=0.016)
    for x in (-1.0, 1.0): k.grab((x * 1.62, 9, -0.2), D, Z, length=0.34)
    # Stowage: cans in their rack, a crate, a roll.
    for i in range(2):
        h = k.hit((1.88, 9, -0.25 + 0.20 * i), D)
        if h: k.can(h[0], X, Z)
    h = k.hit((1.88, 9, 0.42), D)
    if h: k.crate(h[0], X, Z)
    a, b = k.hit((-1.82, 9, -1.25), D), k.hit((-1.82, 9, -0.1), D)
    if a and b: k.roll(a[0] + [0, 0.125, 0], b[0] + [0, 0.125, 0])
    # Shackles to tow it by, eyes to lift it by.
    for x in (-2.35, 2.35): k.ring((x, 2.62, -9), F, 0.13, 0.026)
    for x in (-2.2, 2.2): k.ring((x, 9, -1.95), D, 0.09, 0.018, hang=False)
    # Hoses up its engine housing, and from it between the nozzles down into the waist.
    for x in (-1, 1):
        k.run([((x * 2.02, 5.0, 9), B), ((x * 2.05, 4.3, 9), B), ((x * 2.02, 3.55, 9), B)], 0.030, RUBBER, sag=0.0)
        k.run([((x * 0.34, 2.45, 9), B), ((x * 0.30, 1.7, 9), B), ((x * 0.34, 1.0, 9), B)], 0.045, RUBBER, sag=0.0)
    k.run([((0.12, 2.45, 9), B), ((0.08, 1.7, 9), B), ((0.12, 1.0, 9), B)], 0.026, DARK, sag=0.0)
    k.tool((2.72, 5.1, 9), (2.60, 3.9, 9), B)
    k.lamp((2.95, 3.75, 9), B); k.lamp((-2.95, 3.75, 9), B)
    k.lamp((-2.62, 5.75, -9), F, 0.045); k.lamp((2.62, 5.75, -9), F, 0.045)
    k.whip((-2.25, 9, 0.85), 2.1)
    k.tag((0.62, 3.6, 9), B); k.tag((-0.62, 3.6, 9), B)


def mech_shin(k):
    X = np.array([1.0, 0, 0])
    k.rungs((0, 1.45, -9), (0, 3.0, -9), F, X, 5, length=0.40, out=0.10)
    for x in (-0.34, 0.34): k.run([((x, 3.7, 9), B), ((x, 2.9, 9), B), ((x * 0.95, 1.9, 9), B), ((x * 0.9, 1.0, 9), B)], 0.032, RUBBER, sag=0.0)
    for s, d in ((9, R), (-9, L)): k.ring((s, 3.25, -0.2), d, 0.075, 0.015)


def mech_thigh(k):
    for s, d in ((9, R), (-9, L)):
        k.run([((s, 3.85, 0.55), d), ((s, 3.0, 0.62), d), ((s, 2.1, 0.5), d)], 0.030, RUBBER)
        k.run([((s, 3.85, 0.45), d), ((s, 3.0, 0.52), d), ((s, 2.1, 0.4), d)], 0.018, DARK)
        k.grab((s, 3.35, -0.35), d, (0, 1, 0), length=0.36)
    k.rungs((0, 2.15, -9), (0, 3.45, -9), F, (1, 0, 0), 4, length=0.40, out=0.10)


def mech_foot(k):
    for x in (-0.72, 0.72): k.ring((x, 0.28, -9), F, 0.085, 0.018)


def mech_arm_gun(k):
    k.run([((0.15, 9, 1.6), D), ((0.2, 9, 0.9), D), ((0.2, 9, 0.2), D)], 0.036, RUBBER, sag=0)
    k.grab((9, 1.45, 0.2), R, (0, 0, 1), length=0.9, out=0.11, r=0.018, cell=PAINT)
    k.tag((9, 0.95, -0.9), R)


def mech_arm_rockets(k):
    k.grab((-9, 1.75, -0.7), L, (0, 0, 1), length=0.8, out=0.10, r=0.017, cell=PAINT)
    k.grab((-9, 1.75, 0.7), L, (0, 0, 1), length=0.8, out=0.10, r=0.017, cell=PAINT)
    for z in (-2.2, 1.4): k.ring((-0.36, 9, z), D, 0.08, 0.016, hang=False)
    k.tag((-9, 0.7, -2.4), L); k.tag((-9, 0.7, 1.5), L)


def anvil_hull(k):
    X = np.array([1.0, 0, 0]); Z = np.array([0, 0, 1.0])
    # A low rail along each tower's top.
    for s in (-1, 1):
        k.rail([((s * 2.52, 9, -1.55), D), ((s * 2.52, 9, -0.45), D)], height=0.55, mid=False)
        k.ring((s * 2.25, 9, 1.35), D, 0.09, 0.018, hang=False)
    # Tow cable: hung across the chin between its shackles, and along both sides.
    for x in (-1.75, 1.75): k.ring((x, 1.45, -9), F, 0.14, 0.030)
    k.run([((-1.72, 1.30, -9), F), ((-1.1, 0.98, -9), F), ((-0.4, 0.80, -9), F), ((0.4, 0.80, -9), F), ((1.1, 0.98, -9), F), ((1.72, 1.30, -9), F)], 0.030, STEEL, sag=0.02)
    for s, d in ((9, R), (-9, L)):
        g = np.sign(s)
        k.run([((s, 1.62, -2.3), d), ((s, 1.50, -1.4), d), ((s, 1.56, -0.5), d), ((s, 1.50, 0.4), d)], 0.028, STEEL, sag=0.025)
        k.rungs((s, 1.55, 1.15), (s, 2.65, 1.15), d, Z, 4, length=0.42, out=0.11)
        k.tool((s, 2.72, -2.3), (s, 1.95, -2.0), d, blade=g > 0)
    # Up its back.
    k.rungs((0, 3.35, 9), (0, 4.25, 9), B, X, 4, length=0.44, out=0.11, r=0.015)
    k.rungs((0, 0.55, 9), (0, 1.15, 9), B, X, 3, length=0.44, out=0.11, r=0.015)
    # Stowage behind the cab, between the towers.
    for i in range(3):
        h = k.hit((-0.95 + 0.42 * i, 9, 1.52), D)
        if h: k.can(h[0], X, Z)
    h = k.hit((0.55, 9, 1.52), D)
    if h: k.crate(h[0], X, Z, (0.30, 0.16, 0.16))
    k.whip((2.3, 9, 0.9), 2.6); k.whip((-2.3, 9, 0.9), 1.7)
    for x in (-2.72, 2.72): k.lamp((x, 2.9, 9), B); k.lamp((x * 0.97, 2.95, -9), F, 0.045)
    k.tag((-1.2, 2.15, 9), B)


def anvil_shin(k):
    for x in (-0.3, 0.3): k.run([((x, 2.2, 9), B), ((x, 1.6, 9), B), ((x, 0.95, 9), B)], 0.034, RUBBER)
    for s, d in ((9, R), (-9, L)): k.grab((s, 3.3, 0), d, (0, 1, 0), length=0.38)
    k.rungs((0, 1.15, -9), (0, 2.05, -9), F, (1, 0, 0), 3, length=0.44, out=0.11)


def anvil_thigh(k):
    for s, d in ((9, R), (-9, L)): k.run([((s, 3.7, 0.35), d), ((s, 2.9, 0.35), d), ((s, 2.0, 0.3), d)], 0.032, RUBBER)


def anvil_foot(k):
    for x in (-0.8, 0.8): k.ring((x, 0.45, -9), F, 0.10, 0.021)


def anvil_pod(k):
    for s, d in ((9, R), (-9, L)): k.grab((s, 2.45, -0.9), d, (0, 0, 1), length=0.7, out=0.10, r=0.017, cell=PAINT)
    for z in (-1.4, -0.1): k.ring((0, 9, z), D, 0.09, 0.018, hang=False)
    k.tag((9, 1.0, -1.9), R); k.tag((-9, 1.0, -1.9), L)


def sylvara_torso(k):
    # Slim pegs up her spine between the boosters, lamps at the shoulders.
    k.rungs((0, 0.50, 9), (0, 1.02, 9), B, (1, 0, 0), 3, length=0.28, out=0.075, r=0.010)
    k.lamp((-0.72, 2.1, 9), B, 0.030); k.lamp((0.72, 2.1, 9), B, 0.030)


def sylvara_thigh(k):
    k.rungs((0, 0.75, 9), (0, 2.25, 9), B, (1, 0, 0), 6, length=0.26, out=0.070, r=0.010)


def sylvara_shin(k):
    k.rungs((0, 0.52, 9), (0, 0.80, 9), B, (1, 0, 0), 2, length=0.24, out=0.070, r=0.010)


KITS = [sylvara_torso, sylvara_thigh, sylvara_shin, mech_torso, mech_shin, mech_thigh, mech_foot, mech_arm_gun, mech_arm_rockets, anvil_hull, anvil_shin, anvil_thigh, anvil_foot, anvil_pod]

if __name__ == "__main__":
    out = {}
    for f in KITS:
        k = Kit(f.__name__); f(k); out[f.__name__] = k.write(paint_of(f.__name__))
    json.dump(out, open(f"{MODELS}/mech_kits.json", "w"), indent=1)
