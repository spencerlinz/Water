#!/usr/bin/env python3
"""The anti-mech suit, fitted to each character as the game draws them: run by Tools/build_suit_kit.py (`suit`).

Each piece is a set of armour plates laid out in a parameter space round a joint of the skeleton, which every character
shares: azimuthal round the middle of the skull for the helmet, longitude and latitude round the middle of the trunk for
the chest and the belly, along and round the bone for a gauntlet or a shin guard, azimuthal over the top of the
shoulder for a shoulder plate. For each character the reach of their body (with whatever they wear) is found in every
direction of that space, padded and smoothed into a shell that clears it, and the plates are built on that shell. So
every character's copy of a piece has the same triangles and the same texture layout, only moved to fit, and all of them
share one atlas (Assets/textures/suit_*.jpg), painted once from the first character's copy.

A plate is a convex outline in the parameter space at a height over the shell: its top, a chamfer round its edge, a
wall down to its underside, and the underside. Plates overlap and stand at different heights, so the pieces read as
layered armour: gunmetal base plates, dark chrome over them, cyan light lines, black underneath.

The thruster pack is one rigid model (suit_thruster) for everyone, placed on each character's back plate.

Writes Assets/models/suit_<piece>_<id>/, Assets/models/suit_thruster/, Assets/textures/suit_*.jpg and
Assets/human/suit.json. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os

import numpy as np

from suitlib import Mesh, bake, box, lathe, layout, obox, prism, taper, unit, write_gltf, write_model

# Every made character (a CharacterLook) is fitted as the made characters' own base body is (Assets/human/custom.bin).
CUSTOM = "custom"

# What the suit replaces, by character: gear that would stand out through it. The game should not draw these parts of
# the outfit while the suit is worn; everything else is inside the suit.
HIDE = {
    "rook": ["Soldier.pack"],
    "hale": ["Soldier.antenna", "Soldier.radio"],
    "mina": ["Soldier.brim", "Soldier.ponytail01"],
    "osei": ["Soldier.brim", "Soldier.scarf"],
    CUSTOM: ["hair_afro01", "hair_long01", "hair_ponytail01", "helmet", "headset"],
}


# MARK: bodies

class Body:
    def __init__(self, cid, p, lead, idx, parts):
        self.id, self.p, self.lead, self.idx, self.parts = cid, p, lead, idx, parts
        # Which vertices are drawn while the suit is worn.
        hidden = set(HIDE.get(cid, []))
        keep = np.zeros(len(p), bool)
        for part in parts:
            if part["object"] in hidden:
                continue
            keep[np.unique(idx[part["start"]:part["start"] + part["count"]])] = True
        self.keep = keep

    def hidden_parts(self):
        hidden = set(HIDE.get(self.id, []))
        return [(k, part["object"]) for k, part in enumerate(self.parts) if part["object"] in hidden]


def load_rig(root):
    d = json.load(open(os.path.join(root, "Assets", "human", "soldier.json")))
    names = [j["name"] for j in d["joints"]]
    bind = {j["name"]: np.array(j["bind"], dtype=np.float64).reshape(4, 4) for j in d["joints"]}
    return d, names, bind


def load_bodies(root, d):
    human = os.path.join(root, "Assets", "human")
    out = []

    def read(path, n, ni):
        raw = np.fromfile(path, dtype=np.float32, count=n * 20)
        v, sk = raw[:n * 12].reshape(n, 12), raw[n * 12:].reshape(n, 8)
        idx = np.fromfile(path, dtype=np.uint32, offset=n * 80, count=ni)
        lead = sk[np.arange(n), np.argmax(sk[:, 4:], axis=1)].astype(int)
        return v[:, :3].astype(np.float64), lead, idx

    for o in d["outfits"]:
        if "@" in o["id"]:
            continue
        p, lead, idx = read(os.path.join(human, o["id"] + ".bin"), o["vertices"], o["indices"])
        parts = [{"start": s["start"], "count": s["count"], "object": s.get("object", "")} for s in o["submeshes"]]
        out.append(Body(o["id"], p, lead, idx, parts))
    cpath = os.path.join(human, "custom.json")
    if os.path.exists(cpath):
        lv = json.load(open(cpath))["levels"][0]
        p, lead, idx = read(os.path.join(human, lv["file"]), lv["vertices"], lv["indices"])
        # A made character wears one hairstyle at a time: fitted round the short ones, the long ones hidden.
        parts = [{"start": s["start"], "count": s["count"], "object": s["group"]} for s in lv["submeshes"]]
        out.append(Body(CUSTOM, p, lead, idx, parts))
    return out


# MARK: the parameter spaces

class Surface:
    """A shell round a joint: points C(u, v) + D(u, v) * (R(u, v) + h), R fitted to a body.

    kinds: "azimuthal" (u, v an azimuthal-equidistant map round the pole n: the angle from n is |(u, v)|, u toward e1,
    v toward e2), "lonlat" (u the longitude round e2... see dirs), "cylinder" (u the angle round the axis from e1 toward
    e2, v the distance along it from the centre)."""

    def __init__(self, kind, centre, n, e1, e2, su, sv, urange, vrange, step):
        self.kind = kind
        self.c = np.asarray(centre, dtype=np.float64)
        self.n, self.e1, self.e2 = (unit(x) for x in (n, e1, e2))
        self.su, self.sv = su, sv
        self.u0, self.u1 = urange
        self.v0, self.v1 = vrange
        self.du = step[0]
        self.dv = step[1]
        # Round a bone the angle wraps: the grid goes once round with no seam.
        self.periodic = kind == "cylinder"
        if self.periodic:
            nper = int(round(2 * math.pi / self.du))
            self.du = 2 * math.pi / nper
            self.u0, self.u1 = -math.pi, math.pi - self.du
            self.U = self.u0 + self.du * np.arange(nper)
        else:
            self.U = np.arange(self.u0, self.u1 + self.du * 0.5, self.du)
        self.V = np.arange(self.v0, self.v1 + self.dv * 0.5, self.dv)
        self.R = None

    def mirrored(self):
        m = np.array([1.0, 1.0, -1.0])
        return Surface(self.kind, self.c * m, self.n * m, self.e1 * m, self.e2 * m, self.su, self.sv, (self.u0, self.u1),
                       (self.v0, self.v1), (self.du, self.dv))

    def copy(self):
        return Surface(self.kind, self.c, self.n, self.e1, self.e2, self.su, self.sv, (self.u0, self.u1), (self.v0, self.v1),
                       (self.du, self.dv))

    def dirs(self, u, v):
        u, v = np.asarray(u, dtype=np.float64), np.asarray(v, dtype=np.float64)
        if self.kind == "azimuthal":
            th = np.hypot(u, v)
            sinc = np.where(th > 1e-9, np.sin(th) / np.maximum(th, 1e-12), 1.0)
            D = np.cos(th)[..., None] * self.n + (sinc * u)[..., None] * self.e1 + (sinc * v)[..., None] * self.e2
            C = np.broadcast_to(self.c, D.shape)
        elif self.kind == "lonlat":
            # n: longitude 0 (front); e1: longitude pi/2 (up); e2: the pole, latitude pi/2 (right).
            D = (np.cos(v) * np.cos(u))[..., None] * self.n + (np.cos(v) * np.sin(u))[..., None] * self.e1 + np.sin(v)[..., None] * self.e2
            C = np.broadcast_to(self.c, D.shape)
        else:
            # n: the axis; e1, e2 round it.
            D = np.cos(u)[..., None] * self.e1 + np.sin(u)[..., None] * self.e2
            C = self.c + v[..., None] * self.n
        return C, D

    def inverse(self, p):
        d = np.asarray(p, dtype=np.float64) - self.c
        if self.kind == "azimuthal":
            r = np.linalg.norm(d, axis=1)
            th = np.arccos(np.clip(d @ self.n / np.maximum(r, 1e-12), -1, 1))
            az = np.arctan2(d @ self.e2, d @ self.e1)
            return th * np.cos(az), th * np.sin(az), r
        if self.kind == "lonlat":
            r = np.linalg.norm(d, axis=1)
            v = np.arcsin(np.clip(d @ self.e2 / np.maximum(r, 1e-12), -1, 1))
            u = np.arctan2(d @ self.e1, d @ self.n)
            u = np.where(u < -np.pi / 2, u + 2 * np.pi, u)
            return u, v, r
        t = d @ self.n
        q = d - t[:, None] * self.n
        return np.arctan2(q @ self.e2, q @ self.e1), t, np.linalg.norm(q, axis=1)

    def fit(self, pts, standoff, window, blur_passes=24, blur_radius=2, design=None, floor=None, cap=None):
        """The shell's radius over the grid: in each direction the furthest point of `pts` within `window` metres of it,
        padded by `standoff`, then smoothed outward only (never in past the padded reach), and no less than `design`
        (a function of the grid's directions) where given."""
        u, v, r = self.inverse(pts)
        nu, nv = len(self.U), len(self.V)
        if self.periodic:
            inside = (v >= self.v0 - self.dv) & (v <= self.v1 + self.dv)
        else:
            inside = (u >= self.u0 - self.du) & (u <= self.u1 + self.du) & (v >= self.v0 - self.dv) & (v <= self.v1 + self.dv)
        u, v, r = u[inside], v[inside], r[inside]
        grid = np.full((nu, nv), -1.0)
        if self.periodic:
            iu = np.round((u - self.u0) / self.du).astype(int) % nu
        else:
            iu = np.clip(np.round((u - self.u0) / self.du).astype(int), 0, nu - 1)
        iv = np.clip(np.round((v - self.v0) / self.dv).astype(int), 0, nv - 1)
        np.maximum.at(grid, (iu, iv), r)
        wu = max(1, int(math.ceil(window / (self.su * self.du))))
        wv = max(1, int(math.ceil(window / (self.sv * self.dv))))
        env = grid.copy()
        for a in range(-wu, wu + 1):
            for b in range(-wv, wv + 1):
                if (a / wu) ** 2 + (b / wv) ** 2 > 1.0001:
                    continue
                sh = np.full_like(grid, -1.0)
                if self.periodic:
                    rolled = np.roll(grid, a, 0)
                    src = rolled[:, max(0, -b):nv - max(0, b)]
                    sh[:, max(0, b):max(0, b) + src.shape[1]] = src
                else:
                    src = grid[max(0, -a):nu - max(0, a), max(0, -b):nv - max(0, b)]
                    sh[max(0, a):max(0, a) + src.shape[0], max(0, b):max(0, b) + src.shape[1]] = src
                env = np.maximum(env, sh)
        known = env > 0
        if floor is not None:
            env = np.where(known, np.maximum(env, floor), floor)
            known = np.ones_like(known)
        # Directions nothing reaches take what their neighbours have.
        filled = env.copy()
        have = known.astype(np.float64)
        for _ in range(max(nu, nv)):
            if have.min() > 0:
                break
            acc = np.zeros_like(filled)
            wsum = np.zeros_like(filled)
            for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                acc += np.roll(np.roll(filled * have, a, 0), b, 1)
                wsum += np.roll(np.roll(have, a, 0), b, 1)
            new = (have == 0) & (wsum > 0)
            filled[new] = acc[new] / wsum[new]
            have[new] = 1
        base = filled + standoff
        if design is not None:
            UU, VV = np.meshgrid(self.U, self.V, indexing="ij")
            base = np.maximum(base, design(UU, VV))
        if cap is not None:
            base = np.minimum(base, cap)
        R = base.copy()
        k = blur_radius
        for _ in range(blur_passes):
            pad = np.pad(R, ((k, k), (0, 0)), mode="wrap" if self.periodic else "edge")
            pad = np.pad(pad, ((0, 0), (k, k)), mode="edge")
            sm = np.zeros_like(R)
            for a in range(-k, k + 1):
                for b in range(-k, k + 1):
                    sm += pad[k + a:k + a + nu, k + b:k + b + nv]
            R = np.maximum(base, sm / (2 * k + 1) ** 2)
        self.R = R
        self.env = filled
        return R

    def radius(self, u, v):
        nu = len(self.U)
        if self.periodic:
            fu = np.mod((np.asarray(u) - self.u0) / self.du, nu)
        else:
            fu = np.clip((np.asarray(u) - self.u0) / self.du, 0, nu - 1.0001)
        fv = np.clip((np.asarray(v) - self.v0) / self.dv, 0, len(self.V) - 1.0001)
        i, j = np.floor(fu).astype(int), np.floor(fv).astype(int)
        i1 = (i + 1) % nu if self.periodic else i + 1
        a, b = fu - i, fv - j
        R = self.R
        return (R[i, j] * (1 - a) * (1 - b) + R[i1, j] * a * (1 - b) + R[i, j + 1] * (1 - a) * b + R[i1, j + 1] * a * b)

    def point(self, uvh):
        uvh = np.asarray(uvh, dtype=np.float64)
        C, D = self.dirs(uvh[:, 0], uvh[:, 1])
        return C + D * (self.radius(uvh[:, 0], uvh[:, 1]) + uvh[:, 2])[:, None]


# MARK: plates

def inset_convex(M, d):
    """A convex polygon (counter-clockwise) with every side moved in by d."""
    k = len(M)
    out = []
    for i in range(k):
        a, b, c = M[i - 1], M[i], M[(i + 1) % k]
        n1 = unit(np.array([(b - a)[1], -(b - a)[0]]))
        n2 = unit(np.array([(c - b)[1], -(c - b)[0]]))
        bis = unit(n1 + n2)
        out.append(b - bis * d / max(np.dot(bis, n1), 0.25))
    return np.array(out)


def lattice(B, spacing):
    """Points of a hex lattice inside a convex polygon (its border points B, in order), kept half a spacing clear of it."""
    lo, hi = B.min(0), B.max(0)
    dy = spacing * math.sqrt(3) / 2
    pts = []
    for r, y in enumerate(np.arange(lo[1] + dy / 2, hi[1], dy)):
        off = spacing / 2 if r % 2 else 0.0
        for x in np.arange(lo[0] + off + spacing / 2, hi[0], spacing):
            pts.append((x, y))
    if not pts:
        return np.zeros((0, 2))
    pts = np.array(pts)
    k = len(B)
    keep = np.ones(len(pts), bool)
    area = 0.5 * np.sum(B[:, 0] * np.roll(B[:, 1], -1) - np.roll(B[:, 0], -1) * B[:, 1])
    sgn = 1.0 if area > 0 else -1.0
    for i in range(k):
        a, b = B[i], B[(i + 1) % k]
        e = b - a
        L = np.hypot(*e)
        if L < 1e-12:
            continue
        # Signed distance to the side's line, positive inside.
        dist = sgn * (e[0] * (pts[:, 1] - a[1]) - e[1] * (pts[:, 0] - a[0])) / L
        keep &= dist > spacing * 0.5
    # A tiny fixed jitter keeps the lattice from having four points on one circle.
    rng = np.random.default_rng(len(pts))
    return pts[keep] + rng.uniform(-1e-6, 1e-6, (int(keep.sum()), 2))


def delaunay(P):
    """Bowyer-Watson triangulation of 2D points (whose hull is convex), triangles counter-clockwise."""
    P = np.asarray(P, dtype=np.float64)
    n = len(P)
    mn, mx = P.min(0), P.max(0)
    d = float((mx - mn).max()) * 20 + 1.0
    c = (mn + mx) / 2
    pts = np.vstack([P, [c + (-d, -d), c + (d, -d), c + (0, d)]])

    def circ(t):
        a, b, cc = pts[t[:, 0]], pts[t[:, 1]], pts[t[:, 2]]
        dd = 2 * (a[:, 0] * (b[:, 1] - cc[:, 1]) + b[:, 0] * (cc[:, 1] - a[:, 1]) + cc[:, 0] * (a[:, 1] - b[:, 1]))
        dd = np.where(np.abs(dd) < 1e-18, 1e-18, dd)
        a2, b2, c2 = (a ** 2).sum(1), (b ** 2).sum(1), (cc ** 2).sum(1)
        ux = (a2 * (b[:, 1] - cc[:, 1]) + b2 * (cc[:, 1] - a[:, 1]) + c2 * (a[:, 1] - b[:, 1])) / dd
        uy = (a2 * (cc[:, 0] - b[:, 0]) + b2 * (a[:, 0] - cc[:, 0]) + c2 * (b[:, 0] - a[:, 0])) / dd
        cen = np.stack([ux, uy], 1)
        return cen, ((a - cen) ** 2).sum(1)

    tris = np.array([[n, n + 1, n + 2]])
    cen, r2 = circ(tris)
    for i in range(n):
        p = pts[i]
        bad = ((cen - p) ** 2).sum(1) < r2 * (1 - 1e-12)
        bt = tris[bad]
        e = np.concatenate([bt[:, [0, 1]], bt[:, [1, 2]], bt[:, [2, 0]]])
        key = np.sort(e, 1)
        _, inv, cnt = np.unique(key, axis=0, return_inverse=True, return_counts=True)
        edge = e[cnt[inv.ravel()] == 1]
        new = np.column_stack([edge, np.full(len(edge), i)])
        ncen, nr2 = circ(new)
        tris = np.vstack([tris[~bad], new])
        cen = np.vstack([cen[~bad], ncen])
        r2 = np.concatenate([r2[~bad], nr2])
    tris = tris[(tris < n).all(1)]
    a, b, cc = P[tris[:, 0]], P[tris[:, 1]], P[tris[:, 2]]
    cross = (b[:, 0] - a[:, 0]) * (cc[:, 1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (cc[:, 0] - a[:, 0])
    tris = np.where((cross < 0)[:, None], tris[:, [0, 2, 1]], tris)
    return tris[np.abs(cross) > 1e-14]


class TChart:
    """A chart of a template: its points as (u, v, h), its layout, triangles, and which way it should face."""

    def __init__(self, mat, uvh, loc, tris, edges, kind, tags, face):
        self.mat, self.uvh, self.loc, self.tris, self.edges, self.kind = mat, np.asarray(uvh, float), np.asarray(loc, float), \
            np.asarray(tris, int).reshape(-1, 3), edges, kind
        self.tags = dict(tags or {})
        self.face = face        # ("top"|"under", None) or ("side", (uv, outward uv))
        self.flip = None
        self.flip_l = None      # the same for the mirror image


class Template:
    def __init__(self, name, coarse=1.0):
        self.name = name
        self.charts = []
        # How much coarser than the plates' own `sub` to sample them: the triangle budget.
        self.coarse = coarse

    def plate(self, poly, h, mat, bevel=0.004, drop=0.0025, thick=0.006, tags=None, wall_mat=None, bevel_mat=None,
              under_mat="black", sub=0.012, lines=None, su=1.0, sv=1.0, under=True, top_kind="face"):
        """A convex outline `poly` in (u, v) at height h: its top, a chamfer `bevel` wide falling `drop`, a wall down to
        h - thick and the underside. `lines`: (a, b, width, kind) in (u, v), drawn on the top."""
        P = np.asarray(poly, dtype=np.float64)
        S = np.array([su, sv])
        sub = sub * self.coarse
        M = P * S
        area = 0.5 * np.sum(M[:, 0] * np.roll(M[:, 1], -1) - np.roll(M[:, 0], -1) * M[:, 1])
        if area < 0:
            M = M[::-1]
        e = np.roll(M, -1, 0) - M
        turn = e[:, 0] * np.roll(e, -1, 0)[:, 1] - e[:, 1] * np.roll(e, -1, 0)[:, 0]
        assert (turn > -1e-9).all(), "%s: a plate's outline is not convex: %s" % (self.name, np.round(P, 3).tolist())
        # A height that varies over the plate (a function of u, v) lifts its top, chamfer, wall and underside alike.
        hgiven = h
        if callable(hgiven):
            def hf(uv):
                return np.asarray(hgiven(uv[:, 0], uv[:, 1]), float)
        else:
            def hf(uv):
                return np.full(len(uv), float(hgiven))
        h = 0.0
        Q = inset_convex(M, bevel) if bevel > 0 else M.copy()
        k = len(M)
        counts = [max(1, int(math.ceil(np.linalg.norm(M[(i + 1) % k] - M[i]) / sub))) for i in range(k)]

        def samples(X):
            out = []
            for i in range(k):
                a, b = X[i], X[(i + 1) % k]
                for j in range(counts[i]):
                    out.append(a + (b - a) * j / counts[i])
            return np.array(out)

        Pb, Qb = samples(M), samples(Q)
        nb = len(Pb)
        tg = dict(tags or {})
        if lines:
            tg["lines"] = [((a[0] * su, a[1] * sv), (b[0] * su, b[1] * sv), w, what) for a, b, w, what in lines]

        def disc(B, hh, mat_, kind, face, tags_, texel=1.0, spacing=sub):
            # The border's own points and a hex lattice inside it, triangulated evenly.
            inner = lattice(B, spacing)
            pts = np.vstack([B, inner])
            tris = delaunay(pts)
            uvh = np.column_stack([pts / S, hh + hf(pts / S)])
            edges = [(tuple(B[j]), tuple(B[(j + 1) % nb])) for j in range(nb)]
            t = dict(tags_)
            if texel != 1.0:
                t["texel"] = texel
            self.charts.append(TChart(mat_, uvh, pts.copy(), tris, edges, kind, t, face))

        disc(Qb, h, mat, top_kind, ("top", None), tg)
        starts = np.cumsum([0] + counts)
        w_b = math.hypot(bevel, drop)
        for i in range(k):
            sl = list(range(starts[i], starts[i + 1] + 1))
            sl = [j % nb for j in sl]
            Po, Qi = Pb[sl], Qb[sl]
            along = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Po, axis=0), axis=1))])
            n = len(sl)
            tris = []
            for j in range(n - 1):
                tris += [(j, j + 1, n + j + 1), (j, n + j + 1, n + j)]
            mid = (M[i] + M[(i + 1) % k]) / 2
            e = M[(i + 1) % k] - M[i]
            out_uv = unit(np.array([e[1], -e[0]]))
            face = ("side", (mid / S, out_uv / S))
            et = {kk: vv for kk, vv in (tags or {}).items() if kk in ("texel",)}
            if bevel > 0:
                uvh = np.vstack([np.column_stack([Po / S, h - drop + hf(Po / S)]), np.column_stack([Qi / S, h + hf(Qi / S)])])
                loc = np.vstack([np.column_stack([along, np.zeros(n)]), np.column_stack([along, np.full(n, w_b)])])
                self.charts.append(TChart(bevel_mat or mat, uvh, loc, tris, [], "edge", et, face))
            hw = thick - drop
            if hw > 1e-4:
                uvh = np.vstack([np.column_stack([Po / S, h - thick + hf(Po / S)]), np.column_stack([Po / S, h - drop + hf(Po / S)])])
                loc = np.vstack([np.column_stack([along, np.zeros(n)]), np.column_stack([along, np.full(n, hw)])])
                edges = [((0.0, 0.0), (along[-1], 0.0)), ((0.0, hw), (along[-1], hw))]
                self.charts.append(TChart(wall_mat or mat, uvh, loc, tris, edges, "face", et, face))
        if under:
            disc(Pb, h - thick, under_mat, "face", ("under", None), {}, texel=0.3, spacing=sub * 2.5)


def chart_normals(pos, tris):
    g = np.cross(pos[tris[:, 1]] - pos[tris[:, 0]], pos[tris[:, 2]] - pos[tris[:, 0]])
    n = np.zeros_like(pos)
    for k in range(3):
        np.add.at(n, tris[:, k], g)
    return n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12), g


def realise(template, surf, flips_key="flip"):
    """A Mesh of the template on a fitted surface. The first time a template is realised, each chart's winding is set
    so that it faces the way it should; every later copy keeps that winding, so all copies have the same triangles."""
    m = Mesh()
    for tc in template.charts:
        pos = surf.point(tc.uvh)
        tris = tc.tris
        flip = getattr(tc, flips_key)
        if flip is None:
            _, g = chart_normals(pos, tris)
            gsum = g.sum(0)
            if tc.face[0] in ("top", "under"):
                c = pos.mean(0)
                cu, cv = tc.uvh[:, 0].mean(), tc.uvh[:, 1].mean()
                _, D = surf.dirs(np.array([cu]), np.array([cv]))
                want = D[0] if tc.face[0] == "top" else -D[0]
            else:
                (mu, mv), (ou, ov) = tc.face[1]
                hh = tc.uvh[:, 2].mean()
                a = surf.point(np.array([[mu, mv, hh]]))[0]
                b = surf.point(np.array([[mu + ou * 1e-3, mv + ov * 1e-3, hh]]))[0]
                want = b - a
            flip = bool(np.dot(gsum, want) < 0)
            setattr(tc, flips_key, flip)
        if flip:
            tris = tris[:, [0, 2, 1]]
        nrm, _ = chart_normals(pos, tris)
        m.add_raw(tc.mat, pos, nrm, tc.loc.copy(), tris, list(tc.edges), tc.kind, tc.tags)
    return m


# MARK: the skeleton's frames

def jpos(bind, name):
    return bind[name][:3, 3].copy()


def frames(bind):
    """Every piece's parameter space for the right side (the left ones are their mirror images)."""
    F = {}
    # The helmet: azimuthal round the middle of the skull, the crown straight up, u forward, v to the right.
    F["helmet"] = Surface("azimuthal", (0.035, 1.672, 0.0), (0, 1, 0), (1, 0, 0), (0, 0, 1), 0.13, 0.13, (-2.75, 2.75), (-2.75, 2.75),
                          (0.03, 0.03))
    # The trunk: longitude round the left-right axis from the front (0) up (pi/2) over to the back (pi) and down, and
    # latitude to the right.
    # The neck: along it from the neck joint up toward the head's, round it from the front.
    p0, p1 = jpos(bind, "Neck"), jpos(bind, "Head")
    ax = unit(p1 - p0)
    e1 = unit(np.array([1.0, 0, 0]) - ax * ax[0])
    F["neck"] = Surface("cylinder", p0, ax, e1, np.cross(ax, e1), 0.06, 1.0, (-math.pi, math.pi), (-0.09, 0.07), (0.06, 0.004))
    F["trunk"] = Surface("lonlat", (0.0, 1.3, 0.0), (1, 0, 0), (0, 1, 0), (0, 0, 1), 0.19, 0.19, (-1.6, 4.7), (-1.5, 1.5), (0.03, 0.03))
    # The right shoulder: azimuthal round a pole up and out from the top of the arm, u forward, v down the arm.
    a = jpos(bind, "RightArm")
    n = unit((0.0, 0.8, 0.6))
    e1 = np.array([1.0, 0.0, 0.0])
    e2 = unit(np.cross(e1, n))
    if e2[2] < 0:
        e2 = -e2
    F["shoulder"] = Surface("azimuthal", a, n, e1, e2, 0.11, 0.11, (-1.6, 1.6), (-1.6, 1.6), (0.03, 0.03))
    # The upper arm round its outer side (u = 0 up and out, away from the trunk), the thigh round its front.
    for key, j0, j1, ref, su in (("upperarm", "RightArm", "RightForeArm", (0, 0.66, 0.75), 0.06), ("thigh", "RightUpLeg", "RightLeg", (1, 0, 0), 0.09)):
        p0, p1 = jpos(bind, j0), jpos(bind, j1)
        ax = unit(p1 - p0)
        r = np.asarray(ref, dtype=np.float64)
        e1 = unit(r - ax * np.dot(r, ax))
        e2 = np.cross(ax, e1)
        F[key] = Surface("cylinder", p0, ax, e1, e2, su, 1.0, (-math.pi, math.pi), (0.0, 0.45), (0.04, 0.005))
    # The right forearm: along the bone from the elbow, round it from the top.
    for key, j0, j1, ref in (("gauntlet", "RightForeArm", "RightHand", (0, 1, 0)), ("shin", "RightLeg", "RightFoot", (1, 0, 0))):
        p0, p1 = jpos(bind, j0), jpos(bind, j1)
        ax = unit(p1 - p0)
        r = np.asarray(ref, dtype=np.float64)
        e1 = unit(r - ax * np.dot(r, ax))
        e2 = np.cross(ax, e1)
        F[key] = Surface("cylinder", p0, ax, e1, e2, 0.055 if key == "gauntlet" else 0.1, 1.0, (-math.pi, math.pi),
                         (-0.1, 0.48) if key == "shin" else (-0.02, 0.3), (0.04, 0.005))
        F[key].length = float(np.linalg.norm(p1 - p0))
    return F


# MARK: the pieces' plates

def mirror_t(pts):
    return [(u, -v) for u, v in pts]


def pol(th, az):
    """A point of the helmet's map from its angle down from the crown and its bearing (degrees, 0 straight ahead,
    positive to the right)."""
    a = math.radians(az)
    return (th * math.cos(a), th * math.sin(a))


def helmet_template():
    T = Template("helmet", 1.6)
    su = sv = 0.13
    kw = dict(su=su, sv=sv)

    def th_az(u, v):
        return np.hypot(u, v), np.degrees(np.arctan2(v, u))

    # The bottom edge: lowest under the chin, highest over the ears.
    rim = []
    for k in range(40):
        az = 2 * math.pi * k / 40
        th = 2.3 + 0.13 * max(math.cos(az), 0) ** 1.5 - 0.03 * abs(math.sin(az)) + 0.03 * max(-math.cos(az), 0)
        rim.append((th * math.cos(az), th * math.sin(az)))
    seams = []
    for k in range(48):
        a0, a1 = 2 * math.pi * k / 48, 2 * math.pi * (k + 1) / 48
        if abs(math.atan2(math.sin(a0), math.cos(a0))) < 1.15:
            continue
        seams.append(((1.95 * math.cos(a0), 1.95 * math.sin(a0)), (1.95 * math.cos(a1), 1.95 * math.sin(a1)), 0.006, "seam"))
    seams += [((-0.2, -1.2), (-1.9, -0.8), 0.005, "seam"), ((-0.2, 1.2), (-1.9, 0.8), 0.005, "seam")]
    T.plate(rim, 0.0, "panel", bevel=0.005, drop=0.003, thick=0.009, sub=0.016, lines=seams, **kw)
    # The visor: a light slit in a V, its middle lowest, between a brow that juts over it and a mask below.
    vt_c, vb_c, vt_e, vb_e, ve = 1.47, 1.6, 1.35, 1.46, 42.0
    for s in (1, -1):
        T.plate([pol(vt_c, 0), pol(vb_c, 0), pol(vb_e, s * ve), pol(vt_e, s * ve)], 0.003, "visor", bevel=0.0015, drop=0.001,
                thick=0.004, sub=0.009, **kw)
    gap = 0.016

    def brow_h(u, v):
        th, az = th_az(u, v)
        return 0.007 + 0.009 * np.clip(1 - np.abs(az) / 42, 0, 1) * np.clip((th - 1.0) / 0.45, 0, 1)

    brow = [pol(0.97, -34), pol(0.97, 34), pol(vt_e - gap, ve + 1), pol(vt_c - gap, 0), pol(vt_e - gap, -ve - 1)]
    T.plate(brow, brow_h, "chrome", bevel=0.004, drop=0.003, thick=0.01, sub=0.011, **kw)

    def mask_h(u, v):
        th, az = th_az(u, v)
        return 0.007 + 0.02 * np.clip((th - 1.85) / 0.55, 0, 1) * np.clip(1 - np.abs(az) / 40, 0, 1)

    # The mask in two halves meeting down the middle, the chin jutting forward in a wedge.
    for s in (1, -1):
        mask = [pol(vb_c + gap, s * 0.6), pol(2.42, s * 0.5), pol(2.33, s * 24), pol(2.1, s * 46), pol(1.62, s * 56),
                pol(vb_e + gap, s * (ve + 1))]
        T.plate(mask, mask_h, "chrome", bevel=0.004, drop=0.003, thick=0.01, sub=0.011,
                lines=[(pol(1.75, s * 30), pol(2.02, s * 40), 0.006, "seam")], **kw)
        # Breathing vents low on each side of the chin.
        T.plate([pol(2.02, s * 7), pol(2.26, s * 6), pol(2.22, s * 19), pol(2.0, s * 22)], lambda u, v: mask_h(u, v) + 0.004, "black",
                bevel=0.002, drop=0.001, thick=0.008, sub=0.01, tags={"vents": (0.011, 0.004, 0.02)}, **kw)
    # The crest down the middle of the top, light lines along both its sides.
    crest = [(1.0, -0.05), (1.0, 0.05), (-1.95, 0.1), (-1.95, -0.1)]
    T.plate(crest, 0.011, "chrome", bevel=0.004, drop=0.004, thick=0.014, sub=0.012,
            lines=[((0.9, -0.03), (-1.85, -0.07), 0.008, "glow"), ((0.9, 0.03), (-1.85, 0.07), 0.008, "glow")], **kw)
    for s in (1, -1):
        # The ear pods: an octagon over each ear, a light ring in it.
        cu, cv, rr = 0.12, s * 1.78, 0.3
        octa = [(cu + rr * math.cos(math.pi / 8 + k * math.pi / 4), cv + rr * math.sin(math.pi / 8 + k * math.pi / 4)) for k in range(8)]
        ring_ = [(cu + 0.18 * math.cos(math.pi / 8 + k * math.pi / 4), cv + 0.18 * math.sin(math.pi / 8 + k * math.pi / 4)) for k in range(9)]
        T.plate(octa, 0.012, "chrome", bevel=0.004, drop=0.003, thick=0.014, sub=0.01,
                lines=[(ring_[k], ring_[k + 1], 0.007, "glow") for k in range(8)], **kw)
        # A plate over each temple, from the brow back toward the pod.
        T.plate([pol(0.98, s * 40), pol(1.32, s * 57), pol(1.45, s * 78), pol(0.82, s * 72)], 0.006, "chrome", bevel=0.004, drop=0.003,
                thick=0.01, sub=0.012, **kw)
    # A guard over the nape, in slats.
    for k, (a, b) in enumerate(((-1.8, -1.98), (-2.0, -2.18), (-2.2, -2.36))):
        T.plate([(a, -0.7 + 0.1 * k), (a, 0.7 - 0.1 * k), (b, 0.62 - 0.1 * k), (b, -0.62 + 0.1 * k)], 0.006 - 0.0015 * k, "chrome",
                bevel=0.003, drop=0.002, thick=0.009, sub=0.012, **kw)
    return T


def neck_template():
    """A black ribbed seal round the neck, from inside the chest's collar up inside the helmet's rim: two halves that
    overlap at the sides."""
    T = Template("neck", 1.4)
    kw = dict(su=0.06, sv=1.0)
    ribs = [((-1.9, v), (1.9, v), 0.0035, "seam") for v in np.arange(-0.05, 0.05, 0.011)]
    T.plate([(-1.75, -0.07), (1.75, -0.07), (1.75, 0.055), (-1.75, 0.055)], 0.0, "black", bevel=0.002, drop=0.001, thick=0.004, sub=0.01,
            lines=ribs, **kw)
    T.plate([(1.55, -0.07), (4.73, -0.07), (4.73, 0.055), (1.55, 0.055)], -0.002, "black", bevel=0.002, drop=0.001, thick=0.004, sub=0.01,
            lines=[((1.5, v), (4.8, v), 0.0035, "seam") for v in np.arange(-0.05, 0.05, 0.011)], **kw)
    return T


def helmet_design(U, V):
    """No smaller than a sleek full-face helmet, whatever is under it: an egg a little longer in front."""
    th = np.hypot(U, V)
    az = np.arctan2(V, U)
    d = np.stack([np.sin(th) * np.cos(az), np.cos(th), np.sin(th) * np.sin(az)], -1)
    a = np.where(d[..., 0] > 0, 0.148, 0.14)
    b = np.where(d[..., 1] > 0, 0.152, 0.17)
    c = 0.122
    return 1.0 / np.sqrt((d[..., 0] / a) ** 2 + (d[..., 1] / b) ** 2 + (d[..., 2] / c) ** 2)


def trunk_templates():
    """The chest (carried by Spine2) covers the upper trunk; the belly (Spine1) reaches up over the chest's lower edges,
    front and back. The game leans the two joints apart by a third of the aim's pitch: a rigid edge turned about the
    spine always moves inward, so the chest's lower edges slide in under the belly's top bands rather than out through
    them."""
    chest, belly = Template("chest", 2.2), Template("abs", 2.2)
    kw = dict(su=0.19, sv=0.19)
    # The chest: a gunmetal base plate in front, two chrome pectoral plates on it, a light line down the breastbone.
    chest.plate([(0.05, -1.04), (0.05, 1.04), (0.62, 1.12), (1.08, 0.95), (1.08, -0.95), (0.62, -1.12)], 0.0, "panel", bevel=0.005,
                drop=0.003, thick=0.007, sub=0.014, lines=[((0.12, 0.0), (1.0, 0.0), 0.012, "glow")], **kw)
    for s in (1, -1):
        pec = [(0.14, s * 0.08), (0.95, s * 0.08), (1.0, s * 0.55), (0.6, s * 1.0), (0.14, s * 0.88)]
        chest.plate(pec if s > 0 else pec[::-1], 0.006, "chrome", bevel=0.005, drop=0.003, thick=0.008, sub=0.012,
                    lines=[((0.24, s * 0.84), (0.55, s * 0.93), 0.009, "glow")], **kw)
        # Over the shoulder from front to back: a strap plate.
        chest.plate([(1.0, s * 0.42), (1.0, s * 0.93), (2.15, s * 0.93), (2.15, s * 0.42)], 0.003, "panel", bevel=0.004, drop=0.002,
                    thick=0.007, sub=0.012, lines=[((1.15, s * 0.675), (2.0, s * 0.675), 0.006, "seam")], **kw)
        # Side plates over the ribs, under the arms' reach.
        chest.plate([(0.12, s * 1.02), (0.6, s * 1.1), (0.5, s * 1.32), (0.15, s * 1.25)][::s], 0.002, "panel", bevel=0.004, drop=0.002,
                    thick=0.007, sub=0.012, **kw)
    # The back: a base plate, two shoulder-blade plates, a spine ridge with light lines.
    chest.plate([(2.05, -1.05), (2.05, 1.05), (3.45, 1.0), (3.45, -1.0)], 0.0, "panel", bevel=0.005, drop=0.003, thick=0.007, sub=0.014,
                lines=[((2.4, -0.55), (3.35, -0.55), 0.005, "seam"), ((2.4, 0.55), (3.35, 0.55), 0.005, "seam")], **kw)
    for s in (1, -1):
        blade = [(2.15, s * 0.1), (2.95, s * 0.1), (2.85, s * 0.92), (2.2, s * 0.95)]
        chest.plate(blade if s > 0 else blade[::-1], 0.006, "chrome", bevel=0.005, drop=0.003, thick=0.008, sub=0.012, **kw)
    chest.plate([(2.1, -0.07), (2.1, 0.07), (3.42, 0.07), (3.42, -0.07)], 0.01, "chrome", bevel=0.004, drop=0.003, thick=0.012, sub=0.012,
                lines=[((2.2, -0.035), (3.35, -0.035), 0.006, "glow"), ((2.2, 0.035), (3.35, 0.035), 0.006, "glow")], **kw)
    # The belly: a chrome band over the chest's lower edge with light lines, two bands below it stepping in, and a
    # plate over the small of the back reaching up over the back plate's lower edge.
    bands = ((-0.22, 0.35, 1.0, 0.013, "chrome"), (-0.5, -0.24, 0.94, 0.007, "panel"), (-0.76, -0.52, 0.84, 0.002, "panel"))
    for k, (a, b, w, h, mat) in enumerate(bands):
        lines = [((a + 0.07, -w + 0.15), (a + 0.07, -0.08), 0.006, "glow"), ((a + 0.07, 0.08), (a + 0.07, w - 0.15), 0.006, "glow")] if k == 0 else None
        belly.plate([(a, -w), (a, w), (b, w + 0.04), (b, -w - 0.04)], h, mat, bevel=0.004, drop=0.0025, thick=0.007, sub=0.012, lines=lines, **kw)
    belly.plate([(3.3, -1.0), (3.3, 1.0), (4.0, 0.88), (4.0, -0.88)], 0.012, "panel", bevel=0.005, drop=0.003, thick=0.008, sub=0.012,
                lines=[((3.42, -0.7), (3.42, 0.7), 0.006, "glow"), ((3.7, -0.6), (3.7, 0.6), 0.005, "seam")], **kw)
    return chest, belly


def shoulder_template():
    T = Template("shoulder", 1.7)
    kw = dict(su=0.11, sv=0.11)
    # The cap, over the top of the arm and down its outside; a lame under its lower edge; a ridge along the top.
    cap = [(-0.95, -0.55), (0.95, -0.55), (1.12, 0.1), (0.85, 0.78), (-0.85, 0.78), (-1.12, 0.1)]
    T.plate(cap, 0.0, "chrome", bevel=0.006, drop=0.004, thick=0.01, sub=0.01,
            lines=[((-0.75, 0.66), (0.75, 0.66), 0.012, "glow")], **kw)
    T.plate([(-0.82, 0.62), (0.82, 0.62), (0.7, 1.2), (-0.7, 1.2)], -0.008, "panel", bevel=0.005, drop=0.003, thick=0.008, sub=0.01, **kw)
    T.plate([(-0.75, -0.12), (0.75, -0.12), (0.7, 0.12), (-0.7, 0.12)], 0.008, "chrome", bevel=0.004, drop=0.003, thick=0.012, sub=0.01, **kw)
    return T


def gauntlet_template():
    T = Template("gauntlet", 1.4)
    su = 0.055
    kw = dict(su=su, sv=1.0)
    # Back of the forearm: a chrome plate, a raised ridge with a light line; under it a dark flexible sleeve; cuffs at
    # each end, the wrist's with a light ring.
    T.plate([(-1.65, 0.07), (1.65, 0.07), (1.5, 0.235), (-1.5, 0.235)], 0.003, "chrome", bevel=0.004, drop=0.0025, thick=0.008, sub=0.01, **kw)
    T.plate([(1.45, 0.06), (4.83, 0.06), (4.83, 0.245), (1.45, 0.245)], -0.002, "carbon", bevel=0.003, drop=0.002, thick=0.006, sub=0.01,
            tags={"weave": 0.004}, **kw)
    T.plate([(-0.42, 0.09), (0.42, 0.09), (0.3, 0.215), (-0.3, 0.215)], 0.008, "chrome", bevel=0.004, drop=0.003, thick=0.012, sub=0.008,
            lines=[((0.0, 0.1), (0.0, 0.205), 0.0055, "glow")], **kw)
    for v0, v1, h, glow in ((0.035, 0.07, 0.006, False), (0.232, 0.262, 0.007, True)):
        lines = [((-1.7, (v0 + v1) / 2), (1.7, (v0 + v1) / 2), 0.006, "glow")] if glow else None
        T.plate([(-1.75, v0), (1.75, v0), (1.75, v1), (-1.75, v1)], h, "panel", bevel=0.003, drop=0.002, thick=0.009, sub=0.01, lines=lines, **kw)
        T.plate([(1.6, v0), (4.7, v0), (4.7, v1), (1.6, v1)], h - 0.002, "panel", bevel=0.003, drop=0.002, thick=0.008, sub=0.01,
                lines=[((1.65, (v0 + v1) / 2), (4.65, (v0 + v1) / 2), 0.006, "glow")] if glow else None, **kw)
    return T


def upperarm_template():
    T = Template("upperarm", 1.5)
    kw = dict(su=0.06, sv=1.0)
    # A plate round the outside of the upper arm under the shoulder plate, a narrower one over it.
    T.plate([(-1.35, 0.085), (1.35, 0.085), (1.2, 0.19), (-1.2, 0.19)], 0.0, "panel", bevel=0.004, drop=0.0025, thick=0.008, sub=0.011,
            lines=[((-1.05, 0.175), (1.05, 0.175), 0.005, "seam")], **kw)
    T.plate([(-0.7, 0.1), (0.7, 0.1), (0.58, 0.165), (-0.58, 0.165)], 0.006, "chrome", bevel=0.004, drop=0.003, thick=0.01, sub=0.01, **kw)
    return T


def thigh_template():
    T = Template("thigh", 1.7)
    kw = dict(su=0.09, sv=1.0)
    # A plate down the front of the thigh, a raised chrome one on it with a light line, a band above the knee.
    T.plate([(-1.1, 0.155), (1.1, 0.155), (1.2, 0.335), (-1.2, 0.335)], 0.0, "panel", bevel=0.005, drop=0.003, thick=0.008, sub=0.012,
            lines=[((-0.9, 0.305), (0.9, 0.305), 0.005, "seam")], **kw)
    T.plate([(-0.55, 0.175), (0.55, 0.175), (0.42, 0.29), (-0.42, 0.29)], 0.006, "chrome", bevel=0.004, drop=0.003, thick=0.01, sub=0.011,
            lines=[((0.0, 0.19), (0.0, 0.275), 0.006, "glow")], **kw)
    return T


def shin_template():
    T = Template("shin", 1.7)
    kw = dict(su=0.1, sv=1.0)
    # The knee cap over the front of the knee; the greave down the front and sides; a ridge with a light line; an
    # ankle band; a dark strap round the calf.
    T.plate([(-1.8, 0.07), (1.8, 0.07), (1.7, 0.40), (-1.7, 0.40)], 0.0, "panel", bevel=0.005, drop=0.003, thick=0.008, sub=0.012,
            lines=[((-1.3, 0.12), (-1.3, 0.36), 0.005, "seam"), ((1.3, 0.12), (1.3, 0.36), 0.005, "seam")], **kw)
    T.plate([(-0.2, 0.1), (0.2, 0.1), (0.15, 0.37), (-0.15, 0.37)], 0.007, "chrome", bevel=0.004, drop=0.003, thick=0.012, sub=0.01,
            lines=[((0.0, 0.12), (0.0, 0.35), 0.007, "glow")], **kw)
    T.plate([(-0.85, -0.075), (0.85, -0.075), (1.05, 0.03), (0.75, 0.115), (-0.75, 0.115), (-1.05, 0.03)], 0.008, "chrome", bevel=0.005,
            drop=0.003, thick=0.012, sub=0.01, lines=[((-0.6, 0.09), (0.6, 0.09), 0.006, "glow")], **kw)
    T.plate([(-1.85, 0.375), (1.85, 0.375), (1.85, 0.42), (-1.85, 0.42)], 0.005, "chrome", bevel=0.003, drop=0.002, thick=0.01, sub=0.01, **kw)
    return T


# MARK: the thruster pack

NOZZLE_DIR = unit((-0.32, -1.0, 0.0))


def thruster():
    """Built with its mounting face at x = 0 facing +X (onto the back), the pack behind it along -X, centred on
    y = 0, z = 0. Returns the mesh and the two nozzles' exits."""
    m = Mesh()
    # Mounting frame, reaching forward into the back plate so no gap shows whatever the back's curve.
    box(m, -0.02, 0.045, -0.13, 0.12, -0.09, 0.09, "black", bevel=0.006)
    # The core housing: a tapered block, vents on its back, a light line round its edge.
    taper(m, "x", -0.015, -0.1, (-0.14, 0.13, -0.075, 0.075), (-0.12, 0.11, -0.06, 0.06), "panel", bevel=0.008,
          face_tags={"-x": {"vents": (0.018, 0.006, 0.06), "vent_glow": True},
                     "+y": {"lines3d": [((-0.03, 0.13, 0.0), (-0.09, 0.115, 0.0), 0.006, "glow")]}})
    taper(m, "x", -0.1, -0.118, (-0.1, 0.09, -0.045, 0.045), (-0.09, 0.08, -0.04, 0.04), "chrome", bevel=0.005)
    exits = []
    for s in (-1, 1):
        z = s * 0.09
        top = np.array([-0.055, 0.105, z])
        bot = top + NOZZLE_DIR * 0.205
        ax = unit(bot - top)
        # A thruster can: a chrome cylinder with a cap, banded, ending in a gunmetal bell dark inside with a light ring
        # deep in its throat.
        lathe(m, top, ax, [(-0.02, 0.0), (-0.02, 0.03), (0.0, 0.042), (0.14, 0.042), (0.14, 0.036), (0.16, 0.034), (0.205, 0.048),
                           (0.205, 0.042), (0.17, 0.028), (0.17, 0.0)],
              ["chrome", "chrome", "chrome", "chrome", "panel", "panel", "panel", "dark", "glow"], 28, caps=False, phase=0.0)
        for t in (0.03, 0.09):
            lathe(m, top + ax * t, ax, [(0, 0.042), (0, 0.0445), (0.012, 0.0445), (0.012, 0.042)], "panel", 28, caps=False)
        lathe(m, top + ax * 0.06, ax, [(0, 0.0446), (0.006, 0.0446)], "glow", 28, caps=False)
        # Its saddle onto the core.
        obox(m, top + ax * 0.07 - np.array([0, 0, s * 0.03]), (ax, (1, 0, 0), (0, 0, 1)), (0.06, 0.02, 0.022), "panel", bevel=0.004)
        exits.append(bot)
    # A finned heat sink between the cans' tops.
    for k in range(5):
        y = 0.02 + 0.022 * k
        box(m, -0.125, -0.1, y, y + 0.008, -0.045, 0.045, "chrome", bevel=0.002)
    return m, exits


# MARK: fitting each character

def torso_points(body, names):
    J = names.index
    torso = [J(n) for n in ("Spine", "Spine1", "Spine2", "LeftShoulder", "RightShoulder")]
    sel = body.keep & (np.isin(body.lead, torso) | ((body.lead == J("Neck")) & (body.p[:, 1] < 1.6))
                       | ((body.lead == J("Hips")) & (body.p[:, 1] > 1.0)))
    return body.p[sel]


def limb_points(body, names, joints, surf, vrange, rmax):
    J = names.index
    sel = body.keep & np.isin(body.lead, [J(n) for n in joints])
    p = body.p[sel]
    u, v, r = surf.inverse(p)
    ok = (v >= vrange[0]) & (v <= vrange[1]) & (r < rmax)
    return p[ok]


def fit_character(body, names, F):
    J = names.index
    S = {}
    # Helmet: everything the head carries and the top of the neck.
    h = F["helmet"]
    hs = h.copy()
    sel = body.keep & ((body.lead == J("Head")) | ((body.lead == J("Neck")) & (body.p[:, 1] > 1.55)))
    hs.fit(body.p[sel], 0.009, 0.012, blur_passes=30, blur_radius=3, design=helmet_design)
    S["helmet"] = hs
    # Neck: what the neck and the top of the trunk carry close round it (not the jaw, which the helmet has).
    nk = F["neck"].copy()
    sel = body.keep & np.isin(body.lead, [J("Neck"), J("Spine2")])
    p = body.p[sel]
    u, v, r = nk.inverse(p)
    nk.fit(p[(v > -0.08) & (v < 0.06) & (r < 0.092)], 0.005, 0.01, blur_passes=16, blur_radius=2, floor=0.05)
    S["neck"] = nk
    # Trunk.
    t = F["trunk"]
    ts = t.copy()
    # Capped, so a whip antenna or the like comes out through the armour rather than lifting it into a spike.
    ts.fit(torso_points(body, names), 0.018, 0.015, blur_passes=30, blur_radius=2, cap=0.3)
    S["trunk"] = ts
    # Limbs, right then left.
    for side, sgn in (("R", 1), ("L", -1)):
        pre = "Right" if sgn > 0 else "Left"
        for key, joints, vr, rmax, so in (("gauntlet", ("ForeArm", "Hand", "Arm"), (-0.02, 0.27), 0.11, 0.009),
                                          ("shin", ("Leg", "Foot", "UpLeg"), (-0.12, 0.45), 0.16, 0.011)):
            base = F[key] if sgn > 0 else F[key].mirrored()
            s = base.copy()
            s.fit(limb_points(body, names, [pre + j for j in joints], s, vr, rmax), so, 0.01, blur_passes=16, blur_radius=2)
            S[key + side] = s
        for key, joints, vr, rmax, so in (("upperarm", ("Arm", "ForeArm", "Shoulder"), (0.05, 0.24), 0.11, 0.008),
                                          ("thigh", ("UpLeg", "Leg"), (0.05, 0.37), 0.16, 0.01)):
            base = F[key] if sgn > 0 else F[key].mirrored()
            s = base.copy()
            s.fit(limb_points(body, names, [pre + j for j in joints], s, vr, rmax), so, 0.01, blur_passes=16, blur_radius=2)
            S[key + side] = s
        base = F["shoulder"] if sgn > 0 else F["shoulder"].mirrored()
        s = base.copy()
        sel = body.keep & np.isin(body.lead, [J(pre + "Arm"), J(pre + "Shoulder"), J("Spine2"), J(pre + "ForeArm")])
        p = body.p[sel]
        u, v, r = s.inverse(p)
        p = p[(r < 0.2) & (np.hypot(u, v) < 1.6)]
        S["shoulder" + side + "_body"] = p
        S["shoulder" + side] = s
    return S


def fit_shoulders(S, chest_mesh):
    """The shoulder plates go over the chest's strap plates too: fitted to the body and to the chest piece as made."""
    pts = np.concatenate([ch.pos for ch in chest_mesh.charts])
    for side in ("R", "L"):
        s = S["shoulder" + side]
        u, v, r = s.inverse(pts)
        extra = pts[(r < 0.2) & (np.hypot(u, v) < 1.6)]
        s.fit(np.concatenate([S["shoulder" + side + "_body"], extra]), 0.01, 0.012, blur_passes=20, blur_radius=2, cap=0.145)


PIECES = [
    # piece, template key, surface key, joint, mirrored
    ("helmet", "helmet", "helmet", "Head", False),
    ("neck", "neck", "neck", "Neck", False),
    ("chest", "chest", "trunk", "Spine2", False),
    ("abs", "abs", "trunk", "Spine1", False),
    ("shoulder_r", "shoulder", "shoulderR", "RightArm", False),
    ("shoulder_l", "shoulder", "shoulderL", "LeftArm", True),
    ("upperarm_r", "upperarm", "upperarmR", "RightArm", False),
    ("upperarm_l", "upperarm", "upperarmL", "LeftArm", True),
    ("gauntlet_r", "gauntlet", "gauntletR", "RightForeArm", False),
    ("gauntlet_l", "gauntlet", "gauntletL", "LeftForeArm", True),
    ("thigh_r", "thigh", "thighR", "RightUpLeg", False),
    ("thigh_l", "thigh", "thighL", "LeftUpLeg", True),
    ("shin_r", "shin", "shinR", "RightLeg", False),
    ("shin_l", "shin", "shinL", "LeftLeg", True),
]


def r5(v):
    return [round(float(x), 5) + 0.0 for x in v]


def build(root):
    d, names, bind = load_rig(root)
    bodies = load_bodies(root, d)
    F = frames(bind)
    chest_t, abs_t = trunk_templates()
    templates = {"helmet": helmet_template(), "neck": neck_template(), "chest": chest_t, "abs": abs_t, "shoulder": shoulder_template(),
                 "gauntlet": gauntlet_template(), "shin": shin_template(), "upperarm": upperarm_template(), "thigh": thigh_template()}
    models = os.path.join(root, "Assets", "models")
    textures = os.path.join(root, "Assets", "textures")

    # The thruster pack: one model for everyone.
    tm, exits = thruster()
    tout = write_model(root, "suit_thruster", tm, 1024, 61, wear_amount=0.8)
    tshift = tout["shift"].astype(np.float64)
    tlo, thi = tout["lo"].astype(np.float64), tout["hi"].astype(np.float64)

    meshes = {}
    fits = {}
    for body in bodies:
        S = fit_character(body, names, F)
        ms = {}
        ms["chest"] = realise(templates["chest"], S["trunk"])
        fit_shoulders(S, ms["chest"])
        for piece, tkey, skey, joint, mirrored in PIECES:
            if piece == "chest":
                continue
            ms[piece] = realise(templates[tkey], S[skey], "flip_l" if mirrored else "flip")
        meshes[body.id] = ms
        fits[body.id] = S
        print("suit fitted to %-7s %s" % (body.id, ", ".join("%s %d" % (k, sum(len(c.tris) for c in v.charts)) for k, v in ms.items())), flush=True)

    # One atlas for every fitted piece, laid out and painted from the first character's copies (the right-hand ones;
    # the left are their mirror images and use the same layout).
    ref = meshes[bodies[0].id]
    order = ["helmet", "neck", "chest", "abs", "shoulder_r", "upperarm_r", "gauntlet_r", "thigh_r", "shin_r"]
    charts = [ch for piece in order for ch in ref[piece].charts]
    for ch in ref["helmet"].charts:
        ch.tags["texel"] = ch.tags.get("texel", 1.0) * 1.25
    dens, glows = bake(charts, 2048, 71, textures, "suit", wear_amount=0.55)
    print("suit atlas: 2048 px at %.0f texels/m" % dens)
    px = {}
    for piece in order:
        px[piece] = [ch.px for ch in ref[piece].charts]
    for piece in ("shoulder", "upperarm", "gauntlet", "thigh", "shin"):
        px[piece + "_l"] = px[piece + "_r"]

    manifest = {
        "note": "The anti-mech suit, fitted to each character (Tools/build_suit_kit.py). Each piece is built in the body's "
                "own bind-pose space (x forward, y up, z right) and carried by one joint, as the bandana is: draw it with "
                "root * (globals[joint] * invBind[joint]) * translate(place). `place` is where the loader's move (XZ middle "
                "to the origin, lowest point to y = 0) puts back. `hide`: parts of the character's outfit (submesh "
                "index and object or group name) not to draw while the suit is worn; everything else is inside it. "
                "Thruster `nozzles` are in the same bind-pose space (carried by the thruster's joint like the pack), "
                "`nozzleDir` the way each blows. Made characters (CharacterLook ids) use `custom`, fitted to their "
                "base body with its default shape and the short hairstyles.",
        "pieces": [p for p, *_ in PIECES] + ["thruster"],
        "characters": {},
    }
    for body in bodies:
        ms = meshes[body.id]
        entry = {}
        for piece, tkey, skey, joint, mirrored in PIECES:
            name = "suit_%s_%s" % (piece, body.id)
            mesh = ms[piece]
            for ch, p in zip(mesh.charts, px[piece]):
                ch.px = p
            out = write_gltf(os.path.join(models, name), name, mesh.charts, 2048, "../../textures/suit", glows)
            lo, hi = out["lo"], out["hi"]
            place = [float((lo[0] + hi[0]) / 2), float(lo[1]), float((lo[2] + hi[2]) / 2)]
            # Exactly the loader's move, undone.
            place = [-float(x) for x in out["shift"]]
            entry[piece] = {"model": name, "joint": joint, "place": r5(place)}
        # The thruster on the back plate, its mounting face against the plate's outer surface.
        ts = fits[body.id]["trunk"]
        us, vs = np.meshgrid(np.linspace(math.pi - 0.75, math.pi + 0.55, 30), np.linspace(-0.55, 0.55, 23), indexing="ij")
        uvh = np.column_stack([us.ravel(), vs.ravel(), np.full(us.size, 0.004)])
        back = ts.point(uvh)
        y0 = float(ts.point(np.array([[math.pi - 0.05, 0.0, 0.0]]))[0, 1])
        foot = (np.abs(back[:, 1] - y0) < 0.13) & (np.abs(back[:, 2]) < 0.09)
        x0 = float(back[foot, 0].min()) + 0.004
        at = np.array([x0, y0, 0.0])
        # The pack as written is at its own origin: the loader moves it by tshift, so place = at - tshift.
        entry["thruster"] = {"model": "suit_thruster", "joint": "Spine2", "place": r5(at - tshift),
                             "nozzles": [r5(at + e) for e in exits], "nozzleDir": r5(NOZZLE_DIR)}
        entry["hide"] = [{"submesh": k, "object": o} for k, o in body.hidden_parts()]
        manifest["characters"][body.id] = entry
    with open(os.path.join(root, "Assets", "human", "suit.json"), "w") as f:
        json.dump(manifest, f, indent=1)
        f.write("\n")
    return meshes, fits
