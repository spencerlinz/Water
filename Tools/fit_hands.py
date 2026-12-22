#!/usr/bin/env python3
"""Works out how a hand holds each gun: Assets/human/holds.json, read by Slipstream/Game/PresenterHands.swift.

  1. build the game, then: Slipstream --hand-shots <dir> --dump <dump>     (the skeleton, the guns, everyone's hands)
  2. python3 Tools/fit_hands.py <dump> [--guns pistol,carbine] [--look <dir>]

Each hand starts where a trained shooter puts it (GUNS below: the way the fingers and the knuckles run, where the web
sits, where the trigger is) and is moved, and each knuckle bent, until the skin lies on the gun: palm and fingers
touching, nothing through the metal, no knuckle past what it does. A pistol's support hand is fitted to the gun and the
firing hand together. `--look` draws what came out, from four sides, without the game. Needs numpy and clang.

Everything in the gun's own space: metres, x to the muzzle, y up, z to the right; the firing grip at the origin."""
import argparse, ctypes, json, os, subprocess, sys, tempfile
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Assets", "human", "holds.json")
F4 = ctypes.POINTER(ctypes.c_float)


def fast():
    lib = os.path.join(tempfile.gettempdir(), "fit_hands_fast.dylib")
    src = os.path.join(HERE, "fit_hands.c")
    if not os.path.exists(lib) or os.path.getmtime(lib) < os.path.getmtime(src):
        subprocess.run(["clang", "-O3", "-ffast-math", "-shared", "-o", lib, src], check=True)
    return ctypes.CDLL(lib)


FAST = fast()


def ptr(a):
    return a.ctypes.data_as(F4)


def field(pts, tris, near=0.024):
    """How far each point is from the triangles, negative inside (judged only this near the surface)."""
    tris = np.ascontiguousarray(tris, np.float32)
    def run(p):
        p = np.ascontiguousarray(p, np.float32)
        d, w = np.zeros(len(p), np.float32), np.zeros(len(p), np.float32)
        return p, d, w
    p, d, w = run(pts)
    FAST.distance(ptr(p), len(p), ptr(tris), len(tris) // 3, ptr(d))
    i = np.flatnonzero(d < near)
    q, e, w = run(pts[i])
    FAST.winding(ptr(q), len(q), ptr(tris), len(tris) // 3, ptr(w))
    d[i] = np.where(np.abs(w) > 0.5, -d[i], d[i])
    return d


class Solid:
    """The signed distance to a set of triangles, on a grid (negative inside)."""

    def __init__(self, tris, lo, hi, step=0.0025, cache=None, hollow=False):
        self.lo, self.step = np.array(lo, float), step
        self.n = n = np.ceil((np.array(hi) - self.lo) / step).astype(int) + 1
        if cache and os.path.exists(cache):
            self.v = np.load(cache)
            if self.v.shape == tuple(n):
                return
        t = tris.reshape(-1, 3, 3)
        keep = np.all(t.max(1) > self.lo - 0.06, 1) & np.all(t.min(1) < np.array(hi) + 0.06, 1)
        g = np.stack(np.meshgrid(*[np.arange(k) for k in n], indexing="ij"), -1).reshape(-1, 3) * step + self.lo
        self.v = field(g, t[keep].reshape(-1, 3)).reshape(n).astype(np.float32)
        if hollow:
            self.fill()
        if cache:
            np.save(cache, self.v)

    def fill(self):
        """Guns are modelled hollow (a pistol's grip is a shell round its magazine), and a hand in the hollow is as wrong
        as one in the metal: whatever has gun to its left and right, and before and behind it, counts as inside."""
        wall = self.v < 0.0009
        shut = np.ones_like(wall)
        for axis in (0, 2):
            for flip in (False, True):
                w = np.flip(wall, axis) if flip else wall
                seen = np.logical_or.accumulate(w, axis)
                shut &= np.flip(seen, axis) if flip else seen
        solid = shut | (self.v < 0)
        # How deep each such place is: the way out to the nearest place that is not.
        d = np.where(solid, 1e6, 0.0).astype(np.float32)
        for axis in range(3):
            m = np.moveaxis(d, axis, 0)
            k = np.arange(len(m))
            m[:] = np.stack([(m + ((k - i) ** 2)[:, None, None]).min(0) for i in k])
        deep = -(np.sqrt(d) - 0.5) * self.step
        self.v = np.where(solid, np.where((self.v < 0) & (d < 3), self.v, deep), self.v).astype(np.float32)

    def join(self, other):
        s = object.__new__(Solid)
        s.lo, s.step, s.n, s.v = self.lo, self.step, self.n, np.minimum(self.v, other.v)
        return s

    def __call__(self, p):
        q = (p - self.lo) / self.step
        c = np.clip(q, 0, self.n - 1.001)
        i = c.astype(int)
        f = c - i
        out = 0
        for dx in (0, 1):
            for dy in (0, 1):
                for dz in (0, 1):
                    w = (f[..., 0] if dx else 1 - f[..., 0]) * (f[..., 1] if dy else 1 - f[..., 1]) * (f[..., 2] if dz else 1 - f[..., 2])
                    out = out + w * self.v[i[..., 0] + dx, i[..., 1] + dy, i[..., 2] + dz]
        # Off the grid: at least as far as the way back to it.
        return out + np.linalg.norm(q - c, axis=-1) * self.step


def rot(axis, a):
    """Rotation matrices about unit axes; `a` may be an array (batch)."""
    axis = np.asarray(axis, float)
    a = np.asarray(a, float)
    K = np.array([[0, -axis[2], axis[1]], [axis[2], 0, -axis[0]], [-axis[1], axis[0], 0]])
    s, c = np.sin(a)[..., None, None], np.cos(a)[..., None, None]
    return np.eye(3) + s * K + (1 - c) * (K @ K)


def rotvec(v):
    a = np.linalg.norm(v, axis=-1)
    u = v / np.maximum(a, 1e-9)[..., None]
    K = np.zeros(v.shape[:-1] + (3, 3))
    K[..., 0, 1], K[..., 0, 2], K[..., 1, 0], K[..., 1, 2], K[..., 2, 0], K[..., 2, 1] = -u[..., 2], u[..., 1], u[..., 2], -u[..., 0], -u[..., 1], u[..., 0]
    return np.eye(3) + np.sin(a)[..., None, None] * K + (1 - np.cos(a))[..., None, None] * (K @ K)


def unit(v):
    v = np.asarray(v, float)
    return v / np.linalg.norm(v)


def quat(m):
    """x y z w of a rotation matrix."""
    t = np.trace(m)
    if t > 0:
        s = 2 * np.sqrt(t + 1)
        q = [(m[2, 1] - m[1, 2]) / s, (m[0, 2] - m[2, 0]) / s, (m[1, 0] - m[0, 1]) / s, s / 4]
    else:
        i = int(np.argmax(np.diag(m)))
        j, k = (i + 1) % 3, (i + 2) % 3
        s = 2 * np.sqrt(1 + m[i, i] - m[j, j] - m[k, k])
        q = [0, 0, 0, (m[k, j] - m[j, k]) / s]
        q[i], q[j], q[k] = s / 4, (m[j, i] + m[i, j]) / s, (m[k, i] + m[i, k]) / s
    return [round(float(x), 6) for x in q]


FINGERS = ["Index", "Middle", "Ring", "Pinky"]
# How each finger swings in to lie against the next when closed (degrees), and how its hinge leans so that closed
# fingertips point at the base of the thumb.
INWARD = {"Index": -6, "Middle": 3, "Ring": 9, "Pinky": 12}
LEAN = {"Index": 0, "Middle": 3, "Ring": 8, "Pinky": 14}
D = np.pi / 180
# What a relaxed thumb can do (degrees from the open hand): its root over the palm and out from the fingers, its roll,
# then its two knuckles. Its middle knuckle hardly goes back at all, and its end one bends no further than the
# middle one leads it to: the other way about is a thumb being broken, not one holding anything.
THUMB = np.array([(-35, 22), (-48, 12), (-14, 14), (-4, 45), (-6, 45)], float)
LEAD = 14


class Hand:
    """One hand of the skeleton, with a character's skin on it.

    Its numbers: wrist (3), turn (3, a small rotation), each finger's sway, base, middle and end knuckle (4 x 4), the
    thumb's base (3) and its two knuckles, and how much further each finger's curl leans towards the thumb (4): 31."""

    def __init__(self, info, dump, left, skins):
        names, parents = info["names"], info["parents"]
        B = np.array(info["bind"], float).reshape(-1, 4, 4)
        self.left, self.side = left, "Left" if left else "Right"
        J = lambda n: names.index(f"{self.side}Hand{n}")
        self.hand = J("")
        self.order = [self.hand] + [J(f"{f}{k}") for f in FINGERS + ["Thumb"] for k in (1, 2, 3)]
        self.names = [names[j] for j in self.order]
        self.B = B[self.order]
        at = {j: i for i, j in enumerate(self.order)}
        P = lambda n: B[J(n)][:3, 3]
        wrist = B[self.hand][:3, 3]
        self.along = unit(P("Middle1") - wrist)
        across = unit(np.cross(self.along, P("Index1") - P("Pinky1")))
        self.palm = across if left else -across
        self.thumbside = np.cross(across, self.along)
        self.curl = np.cross(self.along, self.palm)
        fore = parents[self.hand]
        self.straight = unit(wrist - B[fore][:3, 3])
        # The skins: points, what carries them (as places in `order`), and which part of the hand each is on.
        pts, nrm, jn, wt, tri, who = [], [], [], [], [], []
        look = np.full(len(names), 0)
        for j, i in at.items():
            look[j] = i
        for n, s in enumerate(skins):
            f = lambda e, t: np.fromfile(os.path.join(dump, f"{s}.{e}"), t)
            p, m = f("pos", np.float32).reshape(-1, 3), f("nrm", np.float32).reshape(-1, 3)
            j, w = f("jnt", np.int32).reshape(-1, 4), f("wgt", np.float32).reshape(-1, 4)
            t = f("idx", np.uint32).reshape(-1, 3).astype(int)
            mine = np.isin(j, list(at)) & (w > 0)
            keep = (w * mine).sum(1) > 0.35
            place = np.cumsum(keep) - 1 + sum(len(x) for x in pts)
            t = t[keep[t].all(1)]
            tri.append((place[t], n))
            # (What little hangs on the forearm goes with the hand.)
            pts.append(p[keep]); nrm.append(m[keep]); jn.append(np.where(mine, look[j], 0)[keep]); wt.append(w[keep]); who.append(np.full(keep.sum(), n))
        self.p, self.n = np.concatenate(pts).astype(float), np.concatenate(nrm).astype(float)
        self.j, self.w, self.who = np.concatenate(jn), np.concatenate(wt).astype(float), np.concatenate(who)
        self.w /= self.w.sum(1, keepdims=True)
        self.tris = tri
        self.main = self.j[np.arange(len(self.j)), self.w.argmax(1)]
        # The thumb's own hinge: across its flat end.
        th = [i for i, n in enumerate(self.names) if "Thumb" in n]
        self.th = th
        bone = unit(self.B[th[2]][:3, 3] - self.B[th[1]][:3, 3])
        q = self.p[(self.main == th[2]) & (self.who == 0)]
        q = q - q.mean(0)
        q = q - np.outer(q @ bone, bone)
        val, vec = np.linalg.eigh(q.T @ q)
        pad = vec[:, 1]
        pad = pad - bone * (pad @ bone)
        # (The pad faces the fingers and the palm.)
        if pad @ (self.palm - self.thumbside) < 0:
            pad = -pad
        self.pad = unit(pad)
        self.thumbaxis = np.cross(bone, self.pad)
        self.rows, self.keep = {}, []
        self.regions()
        lo = [-9] * 3 + [-1.2] * 3 + [-18 * D, -25 * D, 5 * D, 3 * D] + [-6 * D, 5 * D, 15 * D, 5 * D] * 3 + [-0.95] * 3 + [-12 * D, -15 * D] + [-6 * D, -13 * D, -24 * D, -36 * D]
        hi = [9] * 3 + [1.2] * 3 + [18 * D, 90 * D, 105 * D, 62 * D] + [6 * D, 92 * D, 108 * D, 65 * D] * 3 + [0.95] * 3 + [55 * D, 65 * D] + [0.0] * 4
        self.lo, self.hi = np.array(lo, float), np.array(hi, float)

    def regions(self):
        """The skin that should lie on something: the palm, and the underside of each joint of each finger."""
        out = self.n @ self.palm
        rel = self.p - self.B[0][:3, 3]
        a, t = rel @ self.along, rel @ self.thumbside
        self.region = {}
        body = (self.main == 0) & (out > 0.5) & (a > 0.02)
        self.region["heel"] = body & (a < 0.055)
        self.region["palm"] = body & (a >= 0.055)
        for f in FINGERS:
            for k in (1, 2, 3):
                i = self.names.index(f"{self.side}Hand{f}{k}")
                self.region[f"{f}{k}"] = (self.main == i) & (out > 0.55)
        for k in (2, 3):
            i = self.names.index(f"{self.side}HandThumb{k}")
            self.region[f"Thumb{k}"] = (self.main == i) & (self.n @ self.pad > 0.5)
        # The web: between the thumb's base and the index's, facing neither palm nor back.
        i1, t2 = self.B[self.names.index(f"{self.side}HandIndex1")][:3, 3], self.B[self.th[1]][:3, 3]
        self.webat = 0.5 * i1 + 0.5 * self.B[self.th[0]][:3, 3] + 0.012 * self.thumbside
        d = np.linalg.norm(self.p - self.webat, axis=1)
        self.region["web"] = d < 0.016

    def pose(self, x, base):
        """Joint frames for a batch of numbers: (batch, 16, 4, 4). `base` is the hand's turn before the small one."""
        x = np.atleast_2d(x)
        n = len(x)
        R = np.zeros((n, 16, 3, 3))
        T = np.zeros((n, 16, 3))
        H = rotvec(x[:, 3:6]) @ base          # hand turned from how it was bound
        T[:, 0] = x[:, :3]
        R[:, 0] = np.eye(3)                    # turns from bound, before H
        for f, name in enumerate(FINGERS):
            i = 1 + 3 * f
            sway, a, b, c = (x[:, 6 + 4 * f + k] for k in range(4))
            sign = 1 if self.left else -1
            swing = rot(np.cross(self.along, -self.curl) * 1.0, 0 * a) @ rot(self.palm * sign, INWARD[name] * D + sway)
            axis = rot(self.palm * sign, LEAN[name] * D) @ self.curl
            lean = rot(self.palm * sign, x[:, 27 + f])
            turn = (lambda t: rot(axis, t)) if not x[:, 27 + f].any() else lambda t: lean @ rot(axis, t) @ lean.transpose(0, 2, 1)
            R[:, i] = turn(a) @ swing
            R[:, i + 1] = turn(a + b) @ swing
            R[:, i + 2] = turn(a + b + c) @ swing
        t0 = rotvec(x[:, 22:25])
        R[:, 13] = t0
        R[:, 14] = t0 @ rot(self.thumbaxis, x[:, 25])
        R[:, 15] = t0 @ rot(self.thumbaxis, x[:, 25] + x[:, 26])
        b0 = self.B[0][:3, 3]
        P = np.zeros((n, 16, 3))
        for i in range(1, 16):
            up = 0 if (i - 1) % 3 == 0 else i - 1
            P[:, i] = P[:, up] + np.einsum("nij,j->ni", R[:, up], self.B[i][:3, 3] - self.B[up][:3, 3])
        G = np.zeros((n, 16, 4, 4))
        G[..., 3, 3] = 1
        G[..., :3, :3] = H[:, None] @ R @ self.B[None, :, :3, :3]
        G[..., :3, 3] = np.einsum("nij,nkj->nki", H, P) + T[:, :1]
        return G

    def thumb(self, x):
        """What a real thumb's joints are doing, in degrees (batch, 5): how far its root has swung over the palm and out
        from the fingers, how far it has rolled, and how far its two knuckles are bent."""
        x = np.atleast_2d(x)
        b0 = unit(self.B[self.th[1]][:3, 3] - self.B[self.th[0]][:3, 3])
        b = rotvec(x[:, 22:25]) @ b0
        over = lambda v: np.arcsin(np.clip(v @ self.palm, -1, 1))
        out = lambda v: np.arctan2(v @ self.thumbside, v @ self.along)
        return np.stack([over(b) - over(b0), out(b) - out(b0), x[:, 22:25] @ b0, x[:, 25], x[:, 26]], 1) / D

    def skin(self, G, sel=None):
        """The skin's points for a batch of poses: every point is one row of weights times places, so it is one product."""
        if sel is None:
            sel = slice(None)
        j, w, p = self.j[sel], self.w[sel], np.c_[self.p, np.ones(len(self.p))][sel]
        key = id(sel) if not isinstance(sel, slice) else "all"
        rows = self.rows.get(key)
        if rows is None:
            rows = np.zeros((len(p), 16, 4), np.float32)
            for k in range(4):
                np.add.at(rows, (np.arange(len(p)), j[:, k]), w[:, k:k + 1] * p)
            rows = rows.reshape(len(p), 64)
            self.rows[key] = rows
            self.keep.append(sel)
        A = (G @ np.linalg.inv(self.B))[..., :3, :]            # batch, 16, 3, 4
        A = A.transpose(1, 3, 0, 2).reshape(64, -1).astype(np.float32)
        return (rows @ A).reshape(len(p), len(G), 3).transpose(1, 0, 2)

    def frame(self, fingers, thumb):
        """The turn from bound that has the fingers and the thumb's side run so."""
        x = unit(fingers)
        z = unit(np.cross(x, thumb))
        a = np.stack([x, np.cross(z, x), z], 1)
        x0, z0 = self.along, unit(np.cross(self.along, self.thumbside))
        b = np.stack([x0, np.cross(z0, x0), z0], 1)
        return a @ b.T


class Fit:
    """The pull on each number and each patch of skin, and the search for the least of it."""

    def __init__(self, hand, solid, base, at, web=None, webfirm=(1, 1, 1), curls=None, thumb=None, tip=None, touch=None, turnfirm=0.12,
                 fixed=None, together=200, keepfrom=None, seed=1):
        self.h, self.solid, self.base = hand, solid, base
        self.web, self.webfirm, self.tip, self.keepfrom = web, np.array(webfirm, float), tip, keepfrom
        rng = np.random.default_rng(seed)
        n = len(hand.p)
        # A share of the skin for what may not go through, and patches of it for what should touch.
        self.sel = np.sort(rng.choice(np.flatnonzero(hand.main > 0), min(1100, (hand.main > 0).sum()), replace=False))
        palm = np.flatnonzero((hand.main == 0) & ((hand.p - hand.B[0][:3, 3]) @ hand.along > -0.005))
        self.sel = np.r_[self.sel, rng.choice(palm, min(700, len(palm)), replace=False)]
        self.patch = {}
        k = len(self.sel)
        extra = []
        for r, mask in hand.region.items():
            if r == "web" and web is None:
                continue
            for s in range(hand.who.max() + 1):
                i = np.flatnonzero(mask & (hand.who == s))
                if len(i) > 40:
                    i = rng.choice(i, 40, replace=False)
                if len(i) < 4:
                    continue
                self.patch.setdefault(r, []).append((k, k + len(i)))
                extra.append(i); k += len(i)
        self.sel = np.r_[self.sel, np.concatenate(extra)]
        self.main = hand.main[self.sel]
        # How far skin may press in: the palm's flesh gives more than a finger's.
        self.give = np.where(self.main == 0, 0.0022, 0.0012)
        self.touch = {"palm": 1.0, "heel": 0.5}
        for f in FINGERS:
            self.touch.update({f"{f}1": 0.5, f"{f}2": 0.8, f"{f}3": 1.0})
        self.touch.update({"Thumb2": 0.3, "Thumb3": 0.7})
        self.touch.update(touch or {})
        # (mean, how freely) for each number.
        c = {"Index": (45, 50, 28), "Middle": (58, 62, 34), "Ring": (60, 64, 36), "Pinky": (58, 62, 36)}
        c.update(curls or {})
        mean = list(at) + [0, 0, 0]
        free = [0.05] * 3 + [turnfirm] * 3
        for f in FINGERS:
            mean += [0] + [v * D for v in c[f]]
            free += [5 * D, 24 * D, 24 * D, 12 * D]
        t = thumb or {}
        mean += list(t.get("base", (0, 0, 0))) + [t.get("bend", (6, 4))[0] * D, t.get("bend", (6, 4))[1] * D]
        mean += [0] * 4
        free += [t.get("free", 0.28)] * 3 + [t.get("ease", 6) * D] * 2 + [8 * D] * 4
        self.mean, self.free = np.array(mean, float), np.array(free, float)
        self.together = together
        self.active = np.arange(27)
        self.mind = 1
        self.stack = False
        if fixed is not None:
            self.active = np.array(fixed)

    def residual(self, X):
        h = self.h
        G = h.pose(X, self.base)
        P = h.skin(G, self.sel)
        d = self.solid(P)
        out = [np.maximum(0, -d - self.give) * 420 * self.mind]
        for r, spans in self.patch.items():
            w = self.touch.get(r, 0)
            if w <= 0:
                continue
            for a, b in spans:
                q = np.sort(d[:, a:b], 1)[:, :max(3, (b - a) // 4)].mean(1)
                # Touching is a pull that lets go of what is far out of reach.
                q = np.clip(q, -0.004, 0.05)
                out.append((w * 34 * np.maximum(q, 0) / np.sqrt(1 + (q / 0.02) ** 2) / np.sqrt(len(spans)) * 3)[:, None])
        out.append((X - self.mean) / self.free * 0.16)
        if self.web is not None:
            p = np.einsum("bij,j->bi", G[:, 0, :3, :3], (np.linalg.inv(h.B[0]) @ np.r_[h.webat, 1])[:3]) + G[:, 0, :3, 3]
            out.append((p - self.web) * 90 * self.webfirm)
        tips = {}
        for f, name in enumerate(FINGERS + ["Thumb"]):
            i = 3 + 3 * f
            seg = np.linalg.norm(h.B[i][:3, 3] - h.B[i - 1][:3, 3])
            tips[name] = G[:, i, :3, 3] + (G[:, i, :3, 3] - G[:, i - 1, :3, 3]) * 0 + np.einsum("bij,j->bi", G[:, i, :3, :3], h.B[i][:3, :3].T @ unit(h.B[i][:3, 3] - h.B[i - 1][:3, 3])) * seg * 0.75
        for name, target, firm in self.tip or ():
            out.append((tips[name] - target) * firm)
        # The thumb turns at its root but hardly twists there, or its skin wrings and the web opens.
        bone = unit(h.B[h.th[1]][:3, 3] - h.B[h.th[0]][:3, 3])
        out.append((X[:, 22:25] @ bone)[:, None] / 0.12 * 0.16 * 3)
        # The thumb goes only where a thumb goes.
        t = h.thumb(X)
        out.append((np.maximum(0, THUMB[:, 0] - t) + np.maximum(0, t - THUMB[:, 1])) * 0.35)
        out.append((np.maximum(0, t[:, 4] - np.maximum(t[:, 3], 0) - LEAD) * 0.35)[:, None])
        # An end knuckle follows the middle one.
        for f in range(4):
            b, c = X[:, 8 + 4 * f], X[:, 9 + 4 * f]
            out.append((np.maximum(0, c - 0.7 * b - 6 * D) * 3)[:, None])
        # Closed fingers lie side by side.
        for a, b in ((0, 1), (1, 2), (2, 3)):
            if a == 0 and not h.left:
                continue
            for k in (2, 3):
                gap = np.linalg.norm(G[:, k + 3 * a, :3, 3] - G[:, k + 3 * b, :3, 3], axis=1)
                out.append((np.maximum(0, gap - 0.0205) * self.together)[:, None])
        if self.stack:
            # Closing: each finger lies along the one above it, neither through it nor away from it.
            line = []
            for f, name in enumerate(FINGERS):
                k = 1 + 3 * f
                line.append(np.stack([G[:, k, :3, 3], G[:, k + 1, :3, 3], G[:, k + 2, :3, 3], tips[name]], 1))
            along = np.linspace(0, 1, 5)[:-1, None]
            fine = [np.concatenate([a[:, i:i + 1] * (1 - along) + a[:, i + 1:i + 2] * along for i in range(3)] + [a[:, 3:]], 1) for a in line]
            for a, b in ((0, 1), (1, 2), (2, 3))[0 if self.h.left else 1:]:
                near = np.linalg.norm(fine[b][:, 3:, None] - fine[a][:, None], axis=-1).min(2)
                out += [np.maximum(0, 0.0168 - near) * 700, np.maximum(0, near - 0.0185) * 160]
        # The thumb and the fingers keep out of each other.
        th = [G[:, 14, :3, 3], G[:, 15, :3, 3], tips["Thumb"]]
        th += [(th[0] + th[1]) / 2, (th[1] + th[2]) / 2]
        for f, name in enumerate(FINGERS[:3]):
            fi = [G[:, 2 + 3 * f, :3, 3], G[:, 3 + 3 * f, :3, 3], tips[name]]
            fi += [(fi[0] + fi[1]) / 2, (fi[1] + fi[2]) / 2]
            for a in th:
                for b in fi:
                    out.append((np.maximum(0, 0.0185 - np.linalg.norm(a - b, axis=1)) * 200)[:, None])
        return np.concatenate(out, 1)

    def clear(self, x):
        """Where to start: an open hand, drawn back the way its palm faces until it is clear of everything. It then closes,
        as a hand does; one that starts through the metal can end up holding the gun from the inside."""
        x = x.copy()
        x[6:22] = [0, 12 * D, 14 * D, 6 * D] * 4
        back = -(self.base @ self.h.palm)
        for k in range(16):
            y = x.copy()
            y[:3] += back * 0.004 * k
            if self.solid(self.h.skin(self.h.pose(y, self.base), self.sel))[0][self.main < 13].min() > -0.003:
                break
        return y

    def solve(self, x, rounds=60):
        x = np.clip(np.array(x, float), self.h.lo, self.h.hi)
        lam, act = 1e-2, self.active
        r = self.residual(x[None])[0]
        for n in range(rounds):
            eps = 1e-4
            X = np.repeat(x[None], len(act), 0)
            X[np.arange(len(act)), act] += eps
            J = ((self.residual(X) - r) / eps).T
            A, g = J.T @ J, J.T @ r
            better = False
            for _ in range(6):
                step = np.linalg.solve(A + lam * np.diag(np.diag(A) + 1e-3), -g)
                y = x.copy()
                y[act] += np.clip(step, -0.25, 0.25)
                y = np.clip(y, self.h.lo, self.h.hi)
                q = self.residual(y[None])[0]
                if q @ q < r @ r:
                    gain = (r @ r - q @ q) / (r @ r)
                    x, r, lam, better = y, q, lam * 0.4, True
                    break
                lam *= 4
            if not better or gain < 1e-5:
                break
        return x, float(r @ r)


# Each gun, for the firing hand. `lean`: how far the grip leans back from upright. `web`: the point of the backstrap the
# web of the hand is pushed up into. `trigger`: the middle of the trigger's face. `frame`: where the first finger's end
# lies when it is off the trigger. `thumb`: where the thumb's end lies on the far side. `turn`: how far the hand comes
# round from the right (degrees), `up`: how far it is tipped up from square to the grip, as a neutral wrist holds a bar
# (more on a long gun, whose elbow is down below it: the straighter the wrist).
GUNS = {
    "pistol": dict(lean=13, web=(-0.026, 0.031), trigger=(0.054, 0.024), frame=(0.078, 0.036, 0.026), thumb=(0.046, 0.043, -0.025), turn=-4, up=12, side=0.0),
    "heavyPistol": dict(lean=15, web=(-0.028, 0.034), trigger=(0.050, 0.031), frame=(0.076, 0.043, 0.029), thumb=(0.046, 0.049, -0.027), turn=-6, up=14, side=0.0),
    "pistolShotgun": dict(lean=31, web=(-0.008, 0.020), trigger=(0.064, 0.016), frame=(0.082, 0.032, 0.036), thumb=(0.044, 0.010, -0.027), turn=-2, up=29, firm=0.08, side=0.002),
}
# (A short grip ends above the little finger: it closes with the others rather than reach for metal.)
TUCKED = {"Pinky": (66, 74, 42)}
LOOSE = {"Pinky1": 0.3, "Pinky2": 0.4, "Pinky3": 0.4}
GUNS |= {
    "rifle": dict(curls=TUCKED, touch=LOOSE, lean=18, web=(-0.018, 0.042), trigger=(0.056, 0.048), frame=(0.082, 0.088, 0.026), thumb=(0.046, 0.056, -0.027), turn=16, up=24, firm=0.03, side=0.0, round={"Middle": (-0.008, -0.004, -0.018), "Ring": (-0.010, -0.026, -0.018)}),
    "carbine": dict(lean=30, web=(-0.002, 0.040), trigger=(0.067, 0.030), frame=(0.090, 0.068, 0.022), thumb=(0.052, 0.050, -0.026), turn=14, up=40, firm=0.05, side=0.0),
    "smg": dict(curls=TUCKED, touch=LOOSE, lean=10, web=(-0.030, 0.028), trigger=(0.058, 0.026), frame=(0.082, 0.068, 0.026), thumb=(0.040, 0.048, -0.027), turn=16, up=24, firm=0.03, side=0.0),
    "machineGun": dict(lean=10, web=(-0.033, 0.020), trigger=(0.058, 0.018), frame=(0.080, 0.036, 0.028), thumb=(0.036, 0.040, -0.027), turn=2, up=26, firm=0.07, side=0.0),
    "fal": dict(curls=TUCKED, touch=LOOSE, lean=22, web=(-0.020, 0.032), trigger=(0.080, 0.032), frame=(0.092, 0.072, 0.028), thumb=(0.044, 0.050, -0.029), turn=16, up=24, firm=0.03, side=0.0),
    # (No pistol grip: the narrow wrist of the stock, thumb over the top.)
    "marksman": dict(lean=55, web=(-0.142, 0.036), trigger=(-0.086, 0.003), frame=(-0.060, 0.016, 0.018), thumb=(-0.105, 0.028, -0.029), turn=14, up=30, firm=0.05, side=-0.004, at=-0.11),
    "fifty": dict(curls=TUCKED, touch=LOOSE, lean=18, web=(-0.018, 0.036), trigger=(0.079, 0.038), frame=(0.088, 0.076, 0.032), thumb=(0.046, 0.054, -0.031), turn=16, up=24, firm=0.03, side=0.0),
    "pumpShotgun": dict(curls=TUCKED, touch=LOOSE, lean=18, web=(-0.015, 0.036), trigger=(0.066, 0.032), frame=(0.088, 0.070, 0.026), thumb=(0.046, 0.052, -0.027), turn=16, up=24, firm=0.03, side=0.0),
    "autoShotgun": dict(curls=TUCKED, touch=LOOSE, lean=20, web=(-0.015, 0.036), trigger=(0.069, 0.033), frame=(0.088, 0.072, 0.028), thumb=(0.046, 0.052, -0.027), turn=16, up=24, firm=0.03, side=0.0),
    "rocketLauncher": dict(lean=14, web=(-0.022, 0.032), trigger=(0.045, 0.030), frame=(0.078, 0.048, 0.034), thumb=(0.036, 0.034, -0.026), turn=20, up=40, firm=0.03, side=0.0),
}
# A pistol's support hand: the way its fingers and knuckles run, where the middle of its palm goes, and its thumb's end.
SUPPORT = {
    "pistol": dict(fingers=(0.80, -0.22, 0.56), thumb=(0.27, 0.96, 0.0), palm=(0.008, -0.018, -0.034), tip=(0.084, 0.040, -0.024), index=(0.040, -0.006, 0.040)),
    "heavyPistol": dict(fingers=(0.80, -0.22, 0.56), thumb=(0.27, 0.96, 0.0), palm=(0.010, -0.016, -0.036), tip=(0.086, 0.050, -0.028), index=(0.044, 0.0, 0.042)),
    "pistolShotgun": dict(fingers=(0.80, -0.22, 0.56), thumb=(0.27, 0.96, 0.0), palm=(0.006, -0.036, -0.036), tip=(0.080, 0.012, -0.026), index=(0.036, -0.020, 0.042)),
}
# A long gun's: under the handguard `x` ahead of the grip, cradling it from below and the left: the palm's heel under it,
# the fingers up its right side and the thumb forward along its left.
SUPPORT |= {n: dict(x=x, across=z) for n, x, z in (("rifle", 0.295, 0), ("carbine", 0.28, 0), ("smg", 0.27, 0), ("marksman", 0.28, -0.005), ("machineGun", 0.37, -0.024),
                                                   ("fal", 0.36, 0), ("fifty", 0.35, 0), ("pumpShotgun", 0.3786, 0), ("autoShotgun", 0.37, 0))}
SUPPORT["rifle"]["firm"] = SUPPORT["carbine"]["firm"] = 0.05
SUPPORT["rifle"] |= dict(beside=0.002, above=0.012, off=0.008)
SUPPORT["machineGun"]["far"] = SUPPORT["pumpShotgun"]["far"] = 0      # (the bipod's leg; the short pump)
# (Closed round the launcher's upright foregrip.)
SUPPORT["rocketLauncher"] = dict(fingers=(0.72, 0.16, 0.67), thumb=(-0.12, 1, -0.10), palm=(0.200, 0.004, -0.018), tip=(0.232, 0.040, 0.004), x=0.207,
                                 curls={"Index": (62, 62, 34), "Middle": (62, 62, 34), "Ring": (62, 62, 34), "Pinky": (62, 62, 34)})
SKINS = ["fp_hale", "fp_osei", "body_hale"]
BOX = ((-0.10, -0.10, -0.085), (0.14, 0.09, 0.085))


def box(g):
    """The space round the support hand: beside the grip on a handgun."""
    if "x" in g:
        return (g["x"] - 0.13, -0.09, -0.10), (g["x"] + 0.13, 0.15, 0.10)
    return tuple((b[0] + g.get("at", 0), b[1], b[2]) for b in BOX)


def cradle(g, tris):
    """A long gun's support hand from where its handguard's underside and left side really are."""
    if "x" not in g or "palm" in g:
        return g
    t = tris.reshape(-1, 3, 3)
    t = t[(t[:, :, 0].min(1) < g["x"] + 0.03) & (t[:, :, 0].max(1) > g["x"] - 0.03)]
    mid = t[(t[:, :, 2].min(1) < g["across"] + 0.008) & (t[:, :, 2].max(1) > g["across"] - 0.008)]
    low = mid[:, :, 1].min()
    left = t[(t[:, :, 1].min(1) < low + 0.03)][:, :, 2].min()
    print(f"   (handguard: underside {low * 100:.1f} cm, left side {left * 100:.1f} cm)")
    # (Further out the arm is straighter, and the hand turns with it.)
    far = g.get("far", min(max((g["x"] - 0.28) / 0.08, 0), 1))
    return dict(fingers=(0.42 + 0.22 * far, 0.16, 0.89 - 0.15 * far), thumb=(0.85 - 0.12 * far, 0.0, -0.42 - 0.2 * far), palm=(g["x"], low, g["across"] + g.get("beside", 0)),
                tip=(g["x"] + 0.080, low + g.get("above", 0.015), left - g.get("off", 0.007)), tipfirm=90, curls={"Index": (56, 62, 34), "Middle": (64, 68, 38), "Ring": (66, 72, 40), "Pinky": (66, 72, 40)},
                touch={"palm": 1.6, "Middle1": 1.0, "Middle3": 1.6, "Ring1": 1.0, "Ring3": 1.6, "Pinky3": 1.4, "Thumb2": 0.8, "Thumb3": 1.6}, firm=0.08) | g


def right_dirs(g):
    a = (g["up"] - g["lean"]) * D
    y = g["turn"] * D
    f = np.array([np.cos(a) * np.cos(y), np.sin(a), -np.cos(a) * np.sin(y)])
    return f, np.array([-np.sin(a), np.cos(a), 0])


def fit_right(hand, solid, g):
    f, t = right_dirs(g)
    base = hand.frame(f, t)
    web = np.array(list(g["web"]) + [g.get("side", 0.020)])
    # The wrist that puts the web there.
    at = web - base @ (hand.webat - hand.B[0][:3, 3])
    trig = np.array([g["trigger"][0] + 0.010, g["trigger"][1], min(-0.001, g["side"] - 0.001)])
    best = None
    for bend in (0.0, 0.35, -0.35):
        fit = Fit(hand, solid, base, at, web=web, webfirm=(0.6, 1.4, 0.35), curls={"Index": (15, 42, 22), **g.get("curls", {})},
                  tip=[("Index", trig, 130), ("Thumb", np.array(g["thumb"]), 28)] + [(k, np.array(v), 45) for k, v in g.get("round", {}).items()], touch={"Index1": 0.2, "Index2": 0, "Index3": 0.3, "web": 2.5, "heel": 2.0, **g.get("touch", {})}, turnfirm=g.get("firm", 0.12))
        x = fit.mean.copy()
        x[22:25] += bend * hand.curl
        x = fit.clear(x)
        # First without minding the thumb, which has to get round to the far side; then all of it.
        fit.mind = (fit.main < 13).astype(float)
        x, _ = fit.solve(x, 40)
        fit.mind = 1
        x, cost = fit.solve(x)
        if best is None or cost < best[1]:
            best = (x, cost, fit)
    x, cost, fit = best
    # The first finger again, straight along the frame.
    off = Fit(hand, solid, base, at, curls={"Index": (0, 10, 5)}, tip=[("Index", np.array(g["frame"]), 130)],
              touch={k: 0 for k in fit.touch} | {"Index1": 0.2, "Index2": 0, "Index3": 0.2}, fixed=[6, 7, 8, 9])
    y = x.copy()
    y[6:10] = 0.1, -5 * D, 8 * D, 5 * D
    y, _ = off.solve(y)
    return x, y, base, cost, fit


def close(hand, solid, x, base):
    """The three fingers under the trigger closed round the grip, with the hand, the thumb and the first finger left as
    they are. A curling finger leans in towards the base of the thumb, the little one most: so they come round the front
    of the grip level and stacked, and a little finger the grip is too short for tucks up under it. A handgun's support
    hand, all four of its fingers over that fist, the same way."""
    best = None
    first = 0 if hand.left else 1
    for a, b, c in ((60, 55, 35), (80, 60, 40), (88, 85, 50), (70, 90, 50)):
        fit = Fit(hand, solid, base, x[:3], curls={f: (a, b, c) for f in FINGERS},
                  touch={k: 0 for k in hand.region} | {f"{f}{k}": w for f in FINGERS[first:] for k, w in ((1, 1.5), (2, 4), (3, 4))},
                  fixed=[*range(6 + 4 * first, 22), *range(27 + first, 31)])
        fit.stack = True
        fit.mean[27:] = [0, -7 * D, -15 * D, -25 * D]
        fit.free[6:22] = [12 * D, 60 * D, 60 * D, 40 * D] * 4
        fit.free[27:] = 12 * D
        y = x.copy()
        y[6 + 4 * first:22] = np.array([0, a, b, c] * (4 - first)) * D * 0.6
        y[27:] = fit.mean[27:]
        y, cost = fit.solve(y, 80)
        if best is None or cost < best[1]:
            best = (y, cost)
    return best[0]


def fit_support(hand, solid, g):
    base = hand.frame(g["fingers"], g["thumb"])
    f = unit(g["fingers"])
    out = base @ hand.palm
    middle = 0.055 * hand.along + 0.018 * hand.palm
    at = np.array(g["palm"]) - base @ middle
    tips = [("Thumb", np.array(g["tip"]), g.get("tipfirm", 36))]
    if "index" in g:
        tips.append(("Index", np.array(g["index"]), 40))
    best = None
    for bend in (0.0, 0.5, -0.5):
        for swing in (0.0, 0.5, -0.5):
            fit = Fit(hand, solid, base, at, curls={"Index": (48, 48, 24), "Middle": (50, 50, 26), "Ring": (50, 50, 26), "Pinky": (48, 50, 26), **g.get("curls", {})},
                      tip=tips, touch={"palm": 1.2, "heel": 0.8, **g.get("touch", {})}, turnfirm=g.get("firm", 0.1))
            fit.free[:3] = 0.02
            x = fit.mean.copy()
            x[22:25] += bend * hand.curl + swing * hand.palm
            x = fit.clear(x)
            x, cost = fit.solve(x, 80)
            if best is None or cost < best[1]:
                best = (x, cost, fit)
    x, cost, fit = best
    return x, base, cost, fit


def world(hand, x, base, skin=0):
    """The hand's triangles in the gun's space, on one of its skins."""
    G = hand.pose(x, base)
    P = hand.skin(G)[0]
    t = next(t for t, n in hand.tris if n == skin)
    return P[t].reshape(-1, 3), G[0]


def report(name, hand, x, base, solid):
    G = hand.pose(x, base)
    d = solid(hand.skin(G))[0]
    out = []
    for s in range(hand.who.max() + 1):
        w = hand.who == s
        r = {k: d[m & w].min() * 1000 for k, m in hand.region.items() if (m & w).any()}
        deep = {n: d[(hand.main == i) & w].min() * 1000 for i, n in enumerate(hand.names)}
        worst = min(deep, key=deep.get)
        out.append(f"   {SKINS[s]:10} palm {r['palm']:.1f} heel {r['heel']:.1f} " + " ".join(f"{f[:2]} " + "/".join(f"{r[f + str(k)]:.0f}" for k in (1, 2, 3)) for f in FINGERS) + f" thumb {r['Thumb3']:.0f}  deepest {worst} {deep[worst]:.1f}")
    a = np.degrees(x[6:22]).round().astype(int).reshape(4, 4)
    print(f"{name}: turned {np.degrees(x[3:6]).round(1)}, fingers {a.tolist()}, thumb {x[22:25].round(2)} {np.degrees(x[25:27]).round()}, its joints {hand.thumb(x)[0].round().astype(int).tolist()}")
    print("\n".join(out))


def swap(G, hand, other):
    """A hand's joints as the other hand has them, mirrored across the gun."""
    M = np.diag([1.0, 1, -1])
    out = G.copy()
    for i in range(len(G)):
        out[i][:3, :3] = M @ G[i][:3, :3] @ np.linalg.inv(hand.B[i][:3, :3]) @ M @ other.B[i][:3, :3]
        out[i][:3, 3] = M @ G[i][:3, 3]
    return out


def hold(hand, x, base, off=None, swapped=None):
    """What the game reads. `swapped`: for that hand instead, the same hold mirrored."""
    G = hand.pose(x, base)[0]
    if swapped:
        G = swap(G, hand, swapped)
        hand = swapped
    def turns(G):
        return {hand.names[i]: quat(G[0 if (i - 1) % 3 == 0 else i - 1][:3, :3].T @ G[i][:3, :3]) for i in range(1, 16)}
    out = {"wrist": [round(float(v), 5) for v in G[0][:3, 3]], "turn": quat(G[0][:3, :3]), "fingers": turns(G)}
    if off is not None:
        out["index"] = {k: v for k, v in turns(hand.pose(off, base)[0]).items() if "Index" in k}
    return out


def turned(q):
    """The rotation matrix of x y z w."""
    v, w = np.array(q[:3]), q[3]
    K = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + 2 * w * K + 2 * K @ K


def numbers(hand, made):
    """A hold as it was written, back as the hand's numbers and its turn, all but the four fingers' (which start open)."""
    B = hand.B[:, :3, :3]
    H = turned(made["turn"])
    t = H @ turned(made["fingers"][hand.names[13]])
    W = [t @ B[13].T]
    for i in (14, 15):
        t = t @ turned(made["fingers"][hand.names[i]])
        W.append(t @ B[i].T)
    base = H @ B[0].T
    def vec(R):
        a = np.arccos(np.clip((np.trace(R) - 1) / 2, -1, 1))
        return np.zeros(3) if a < 1e-6 else a / (2 * np.sin(a)) * np.array([R[2, 1] - R[1, 2], R[0, 2] - R[2, 0], R[1, 0] - R[0, 1]])
    x = np.zeros(31)
    x[:3], x[22:25] = made["wrist"], vec(base.T @ W[0])
    for k in (0, 1):
        x[25 + k] = vec(W[k].T @ W[k + 1]) @ unit(hand.thumbaxis)
    return x, base


def frames(hand, made):
    """A hold's joints in the gun's space."""
    G = np.tile(np.eye(4), (16, 1, 1))
    G[0, :3, :3], G[0, :3, 3] = turned(made["turn"]), made["wrist"]
    for i in range(1, 16):
        up = 0 if (i - 1) % 3 == 0 else i - 1
        G[i] = G[up] @ np.linalg.inv(hand.B[up]) @ hand.B[i]
        G[i][:3, :3] = G[up][:3, :3] @ turned(made["fingers"][hand.names[i]])
    return G


def reclose(right, left, solid, g, handgun):
    """The three fingers under the trigger of a hold already made, closed again, and a handgun's support fingers over
    them; nothing else in it moves."""
    x, base = numbers(right, g["right"])
    x = close(right, solid, x, base)
    for part, made in (("right", hold(right, x, base)), ("other", hold(right, x, base, swapped=left))):
        if part in g:
            g[part]["fingers"] |= {n: q for n, q in made["fingers"].items() if any(f in n for f in FINGERS[1:])}
    if handgun:
        G = frames(right, g["right"])
        t = next(t for t, n in right.tris if n == 0)
        fist = right.skin(G[None])[0][t].reshape(-1, 3)
        y, base = numbers(left, g["left"])
        y = close(left, solid.join(Solid(fist.astype(np.float32), *BOX)), y, base)
        g["left"]["fingers"] |= {n: q for n, q in hold(left, y, base)["fingers"].items() if "Thumb" not in n}


VIEWS = {"right": [[1, 0, 0], [0, 1, 0], [0, 0, 1]], "left": [[-1, 0, 0], [0, 1, 0], [0, 0, -1]],
         "front": [[-0.35, 0, -0.94], [0, 1, 0], [0.94, 0, -0.35]], "eye": [[-0.45, 0, 0.89], [0.34, 0.92, 0.17], [-0.82, 0.38, -0.42]]}


def look(path, tris, centre=(0.02, 0.0, 0), scale=3000, size=(640, 600)):
    """The gun (grey), the firing hand (warm) and the support hand (blue) from four sides."""
    from PIL import Image
    W, H = size
    S = Image.new("RGB", (W * len(VIEWS), H))
    col = np.concatenate([np.repeat([c], len(t) // 3, 0) for t, c in tris])
    all_ = np.concatenate([t for t, c in tris])
    for n, R in enumerate(VIEWS.values()):
        R = np.array([unit(r) for r in R])
        v = np.ascontiguousarray((all_ - np.array(centre)) @ R.T * scale + np.array([W / 2, H / 2, 0]), np.float32)
        rgb, z = np.full((H, W, 3), 26, np.float32), np.full((H, W), -1e9, np.float32)
        c = np.ascontiguousarray(col, np.float32)
        FAST.raster(ptr(v), len(v) // 3, ptr(c), W, H, ptr(rgb), ptr(z))
        S.paste(Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8)), (n * W, 0))
    S.save(path)


def main():
    a = argparse.ArgumentParser()
    a.add_argument("dump"); a.add_argument("--guns"); a.add_argument("--look")
    a.add_argument("--out", default=OUT)
    a.add_argument("--close", action="store_true", help="only close the fingers under the trigger of the holds in --out")
    a = a.parse_args()
    info = json.load(open(os.path.join(a.dump, "info.json")))
    right, left = Hand(info, a.dump, False, SKINS), Hand(info, a.dump, True, SKINS)
    made = json.load(open(a.out)) if os.path.exists(a.out) else {"guns": {}}
    names = a.guns.split(",") if a.guns else list(GUNS)
    for name in names:
        g = GUNS[name]
        tris = np.fromfile(os.path.join(a.dump, f"gun_{name}.f32"), np.float32).reshape(-1, 3)
        solid = Solid(tris, *box({k: v for k, v in g.items() if k == "at"}), cache=os.path.join(a.dump, f"gun_{name}.npy"), hollow=True)
        if a.close:
            reclose(right, left, solid, made["guns"][name], "x" not in SUPPORT[name])
            print(f"{name}: closed")
            continue
        x, off, base, cost, fit = fit_right(right, solid, g)
        mine, _ = world(right, x, base)
        # Now the fingers below the trigger close round the grip.
        x = close(right, solid, x, base)
        off[10:22], off[28:] = x[10:22], x[28:]
        print(f"{name} firing hand, cost {cost:.2f}")
        report(name, right, x, base, solid)
        sup = SUPPORT[name]
        if "x" in sup:
            both = Solid(tris, *box(sup), cache=os.path.join(a.dump, f"gun_{name}_left.npy"), hollow=True)
        else:
            both = solid.join(Solid(mine.astype(np.float32), *BOX))
        y, lbase, cost, _ = fit_support(left, both, cradle(sup, tris))
        if "x" not in sup:
            y = close(left, solid.join(Solid(world(right, x, base)[0].astype(np.float32), *BOX)), y, lbase)
        print(f"{name} support hand, cost {cost:.2f}")
        report(name, left, y, lbase, both)
        made["guns"][name] = {"right": hold(right, x, base, off), "left": hold(left, y, lbase)}
        if "x" not in sup:
            # (A sidearm on its own in the left hand, as the anti-mech suit has it.)
            made["guns"][name]["other"] = hold(right, x, base, swapped=left)
        if a.look:
            os.makedirs(a.look, exist_ok=True)
            aside = dict(centre=(0.02 + sup.get("x", 0) * 0.55, 0.03 if "x" in sup else 0, 0), scale=1700 if "x" in sup else 3000)
            for s in range(2):
                R, L = world(right, x, base, s)[0], world(left, y, lbase, s)[0]
                look(os.path.join(a.look, f"{name}_{s}.png"), [(tris, (120, 125, 130)), (R, (235, 170, 120)), (L, (120, 170, 235))], **aside)
            look(os.path.join(a.look, f"{name}_r.png"), [(tris, (120, 125, 130)), (world(right, off, base, 1)[0], (235, 170, 120))], centre=(0.02 + g.get("at", 0), 0, 0))
            if "x" in sup:
                look(os.path.join(a.look, f"{name}_l.png"), [(tris, (120, 125, 130)), (world(left, y, lbase, 1)[0], (120, 170, 235))], centre=(sup["x"], 0.05, 0))
    done = {n: made["guns"][n] for n in names}
    made = json.load(open(a.out)) if os.path.exists(a.out) else made
    made["guns"].update(done)
    with open(a.out, "w") as f:
        json.dump(made, f, separators=(",", ":"))


if __name__ == "__main__":
    main()
