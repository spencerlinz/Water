#!/usr/bin/env python3
"""Makes the SEEKER: a huge, slow, hunched biped about twenty metres tall, drawn from the players' sketch, about 80%
creature and 20% machine: a body of knotted black root muscle over swollen, wet, dark flesh, burls at its shoulders and
knees, gnarled root toes, all of it under a mass of black vines and hair-like strands hanging from its crown and
shoulders so that it reads as a hairy cone. The machine is a small robot lodged in its upper chest, half swallowed by the
growth, cables and roots grown into it: its two red eyes are the creature's. A few bolts show at the knees and elbows,
and a metal cuff at the right wrist holds three hooked root talons that open and close round a chunk of building to
throw; the left arm ends in a huge knotted club of root. Built, like the other mechs (Tools/build_mech.py), as separate
rigid parts the game puts together and turns about their joints.

    pelvis        a knot of flesh at the hips, burls over the hip joints, roots wound round it, vines hanging
    torso         the hunched body, root muscle over flesh; the robot in the chest under a root brow, a nest of burls
                  and root loops above it; the mane over it all
    thigh, shin   swollen flesh under twisting root muscle, burls; a bolt each side of the knee, a cable over it
    foot          a flat mass over the ground, four root toes with horn claws, a heel root, rootlets creeping out
    upper_arm_r/l a cluster of burls for a shoulder, the arm's root muscle, a bolt and a cable at the elbow, long hair
    forearm_l     the punching arm: root muscle down to a club of root and burls, its striking end at -Y
    forearm_r     the opening arm: root muscle down to the metal cuff with three hinges, a root tendon to each talon
    claw          one of the three talons (used three times): a knotted root finger ending in a horn hook
    vines_front   a curtain of hanging vines from the belly; it swings about its top edge
    vines_back    a mane of vines from high on the back down behind the legs; it swings about its top edge
    rock, rock_b  boulders torn from buildings: broken reinforced concrete with rebar and a rendered face; a chunk of
                  brick wall with a window frame
    tendril       one long grabbing vine up +Y, curled into a hook at its end
    coil          vines wound round a held person
    trail         a faint patch of creeping vines on the ground

Usage: python3 Tools/build_mech_seeker.py <project root> [part ...]   (none named: all)
SEEKER_DRAFT=1 writes quarter-size textures (no smaller than 512), for a quick look.

Metres, +Y up, the mech faces -Z, +X is its right, at the parts' scale (the game draws them three times as big). Each
part is built round its own joint at the origin; Assets/models/seeker_parts.json records where that joint ends up when
the loader re-centres the model (`pivot`) and the part's child joints and named points (`points`).

The vines are real geometry (thin tubes and ribbons with thickness, the renderer having no alpha cut-out): every strand
of a part goes into one patch of its atlas, packed strip by strip, at a lower texel density than the plate. The
painting is build_mech.py's, the glow map and writing build_mech_anvil.py's, the shapes build_mech_sylvara.py's and
build_mech_cleric.py's (all imported); over them go the flesh, the bark of the roots, the wet black of the vines, the
robot's rivets and rust, and the stone, brick and render of the boulders. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_mech as bm  # noqa: E402
import build_mech_anvil as ba  # noqa: E402
import build_mech_sylvara as bs  # noqa: E402
import build_mech_cleric as bc  # noqa: E402  (its shape helpers; its livery and painting are undone below)

ROOT = bm.ROOT
lin, unit = bm.lin, bm.unit
_paint = bc._paint          # build_mech.py's own painting, before the cleric's cracks
bm.paint = _paint

# MARK: livery and glow

bm.MATS.clear()
bm.MATS.update({
    #            albedo                rough  metal
    "paint":    (lin(64, 65, 66), 0.55, 0.45),      # the plate: dark, oxidised iron
    "paint2":   (lin(46, 47, 48), 0.58, 0.45),     # darker under-plate
    "frame":    (lin(40, 41, 43), 0.48, 0.85),     # gunmetal structure
    "chrome":   (lin(160, 158, 154), 0.24, 1.0),   # piston rods, dulled
    "rubber":   (lin(22, 21, 20), 0.86, 0.0),      # hoses, the soles, grip pads
    "glass":    (lin(16, 20, 22), 0.05, 0.0),
    "lens":     (lin(22, 12, 12), 0.05, 0.0),
    "dark":     (lin(9, 9, 9), 0.92, 0.0),         # recesses, eye sockets
    "gunmetal": (lin(52, 54, 58), 0.32, 0.9),
    "warhead":  (lin(132, 126, 98), 0.5, 0.1),     # (unused; build_mech.py's painting asks for it by name)
    "vine":     (lin(10, 10, 11), 0.4, 0.0),       # wet black vines
    "flesh":    (lin(34, 18, 20), 0.5, 0.0),      # the wet dark skin between the roots
    "root":     (lin(22, 19, 16), 0.7, 0.0),       # knotted black root, bark-skinned: the creature's muscle
    "horn":     (lin(14, 12, 10), 0.45, 0.0),       # the talons' and toes' hooks
    "eye":      (lin(255, 20, 16), 0.1, 0.0),
    "ember":    (lin(60, 10, 4), 0.5, 0.0),
    "concrete": (lin(132, 130, 124), 0.92, 0.0),
    "render":   (lin(170, 172, 150), 0.82, 0.0),   # painted plaster on the concrete's outer face
    "rebar":    (lin(92, 58, 40), 0.72, 0.5),
    "brick":    (lin(128, 60, 42), 0.86, 0.0),
    "wood":     (lin(196, 192, 182), 0.62, 0.0),   # the window frame, painted
    "screen":   (lin(7, 10, 10), 0.06, 0.0),        # the cab's displays and lamps, lit by their own glow
    "panel":    (lin(30, 30, 31), 0.62, 0.4),       # the cab's consoles: the robot's dark iron
    "red":      (lin(138, 30, 24), 0.5, 0.0),       # the hatch's manual release
})
bm.MAT_NAMES[:] = list(bm.MATS)
bm.PRIMER = lin(78, 42, 24)     # chipped through the coating: rust first
bm.BARE = lin(120, 118, 114)    # then bright steel
bm.GRIME = lin(28, 25, 21)
bm.DUST = lin(84, 78, 68)
bm.WEAR = 0.6
ba.GLOW.clear()
ba.GLOW.update({
    # Saturated, so that after tone mapping the eyes read red, not white or orange.
    "eye": np.array([1.0, 0.0, 0.0]),
    "ember": np.array([0.07, 0.0, 0.0]),
})
ba.EMISSIVE_STRENGTH = 4.0
_glow_by_material = ba.glow_maps


def _glow_maps(mesh, size, maps):
    """The eyes' and embers' glow by material, and the cab's displays and lamps (charts tagged "glow", drawn by
    build_mech.py's glow_map) as bright as the first mech's, under this file's stronger emissive."""
    glow, lit = _glow_by_material(mesh, size, maps)
    shown = bm.glow_map(mesh, maps)
    if shown is not None:
        tagged = np.isin(maps[0], [k for k, ch in enumerate(mesh.charts) if "glow" in ch.tags])
        glow[tagged] = shown[tagged] * (bm.GLOW_STRENGTH / ba.EMISSIVE_STRENGTH)
        lit = lit | tagged
    return glow, lit


ba.glow_maps = _glow_maps

Mesh = bm.Mesh
taper, box, lathe, cylinder, polygon, obox = bm.taper, bm.box, bm.lathe, bm.cylinder, bm.polygon, bm.obox


def piston(m, top, bottom, r_sleeve, r_rod):
    bm.piston(m, top, bottom, r_sleeve, r_rod, sides=8)

loft, plate, sring, shell_y, surface, ellipsoid = bs.loft, bs.plate, bs.sring, bs.shell_y, bs.surface, bs.ellipsoid
fin, beam, light, frame, tg = bs.fin, bs.beam, bs.light, bs.frame, bs.tg
sheet, mframe, bulge, on_surface, spec_at = bc.sheet, bc.mframe, bc.bulge, bc.on_surface, bc.spec_at
back_surface, ring_band, offset_convex = bc.back_surface, bc.ring_band, bc.offset_convex
TAU = 2 * math.pi
VAR = 0     # which variant is being built: every random choice of the vine-limb parts is seeded with it


def vrng(seed):
    return np.random.default_rng(seed + 7919 * VAR)

# MARK: the body's numbers (the game's spec holds the same, times three)

HIP_HALF = 0.7
WAIST = 0.5
THIGH = 1.55
SHIN = 1.6
ANKLE = 0.33
SHOULDER = (1.6, 1.7, 0.15)
EYE = (0.0, 2.11, -0.62)    # the pilot's eyes in the seat in the robot's head (the game's cockpit point; `SEAT_EYE`)
EYE_DX = 0.24
GOGGLE = 0.85            # the goggles' size, of the dome head's
VINE_FRONT = (0.0, 0.3, -0.8)
VINE_BACK = (0.0, 2.1, 0.7)
UPPER = 1.5
GRIP_L = 1.5
KNUCKLE = 1.85
WRIST = 1.25
HOLD = 1.95
RING_R = 0.42          # the claws' hinges sit on this radius round the wrist
CLAW_CLOSED = 0.30     # rotX that closes the bud (worked out from the claw's shape; see claw_angles)
CLAW_OPEN = -0.62
BOULDER_R = 0.62
# The torso: (y, half width, front, back, z of the middle), a hunched barrel.
TORSO = [(-0.02, 0.62, 0.5, 0.44, 0.0), (0.3, 0.82, 0.74, 0.5, -0.04), (0.7, 1.02, 0.78, 0.62, -0.02),
         (1.1, 1.15, 0.72, 0.74, 0.02), (1.5, 1.2, 0.62, 0.8, 0.02), (1.85, 1.08, 0.5, 0.78, 0.04),
         (2.1, 0.82, 0.36, 0.66, 0.06), (2.32, 0.48, 0.22, 0.42, 0.1), (2.43, 0.0, 0.0, 0.0, 0.14)]
TORSO_E = (2.2, 2.2)


# MARK: the painting: rivets, rust, the vines, the flesh and root, the boulders

def fibre_noise(p, lc, ids, charts, across3, along3, across2, along2, seed):
    """Noise in about -1..1 streaked along each chart's grain: along a 3D `fibre` axis where the chart has one (its
    tag), else along its strips in the atlas (the strands' `along`)."""
    out = np.zeros(len(p))
    fib = [ch.tags.get("fibre") for ch in charts] + [None]
    has3 = np.array([f is not None for f in fib])[ids]
    if (~has3).any():
        al = np.array([ch.tags.get("along", 1) for ch in charts] + [1])[ids[~has3]]
        l = lc[~has3]
        a = np.where(al == 1, l[:, 1], l[:, 0])
        c = np.where(al == 1, l[:, 0], l[:, 1])
        out[~has3] = bm.vnoise(np.stack([c * across2, a * along2, ids[~has3] * 0.37], 1), 1.0, seed) * 2 - 1
    for k in np.unique(ids[has3]):
        sel = ids == k
        f, a, b = fibre_basis(fib[k])
        q = p[sel]
        out[sel] = bm.vnoise(np.stack([q @ a * across3, q @ b * across3, q @ f * along3], 1), 1.0, seed) * 2 - 1
    return out


def paint(mesh, size, dens, maps, ground, seed):
    col, rough, metal, ao, covered = _paint(mesh, size, dens, maps, ground, seed)
    cid, pos, nrm, loc = maps
    charts = mesh.charts
    mats = np.array([ch.mat for ch in charts] + ["none"])
    M = mats[cid]
    rng_seed = seed * 7 + 3

    # Rivets: domed heads lit from above, a dark ring round each, rust running down from it.
    for k, ch in enumerate(charts):
        R = ch.tags.get("rivets")
        if R is None or len(R) == 0:
            continue
        here = cid == k
        if not here.any():
            continue
        p = pos[here].astype(np.float64)
        best = np.full(len(p), 9.0)
        shade = np.zeros(len(p))
        trail = np.zeros(len(p))
        rr = ch.tags.get("rivet_r", 0.016)
        for c in np.asarray(R):
            d = p - c
            r = np.linalg.norm(d, axis=1)
            closer = r < best
            best = np.where(closer, r, best)
            shade = np.where(closer, d[:, 1] / rr, shade)
            drop = -d[:, 1]
            side = np.sqrt(np.maximum(r * r - drop * drop, 0))
            trail = np.maximum(trail, np.clip(1 - side / (rr * 0.9), 0, 1) * (drop > rr) * np.clip(1 - drop / 0.16, 0, 1))
        c2, r2 = col[here], rough[here]
        head = best < rr
        ring = (best >= rr) & (best < rr * 1.45)
        c2[head] *= (0.75 * (1 + 0.5 * np.clip(shade[head], -1, 1)))[:, None]
        r2[head] = 0.5
        c2[ring] *= 0.45
        streak = trail * np.clip(0.4 + bm.vnoise(p, (60, 6, 60), rng_seed), 0, 1)
        rust = lin(82, 40, 20)
        c2[:] = c2 * (1 - 0.6 * streak[:, None]) + rust * (0.6 * streak[:, None])
        col[here], rough[here] = c2, r2

    # Rust: in the crevices and seams of the iron, running down the upright faces, blooming in patches.
    sel = np.isin(M, ["paint", "paint2", "frame"])
    if sel.any():
        p = pos[sel].astype(np.float64)
        n = nrm[sel].astype(np.float64)
        occl = 1 - ao[sel]
        patch = np.clip(bm.fbm(p, 3.5, 3, rng_seed + 1) * 0.6 + 0.1, 0, 1)
        upright = np.clip(1 - np.abs(n[:, 1]) * 1.3, 0, 1)
        streak = np.clip((bm.vnoise(p, (26, 1.4, 26), rng_seed + 2) - 0.58) * 3, 0, 1) * upright
        amount = np.clip(occl * 1.2 - 0.45, 0, 1) * 0.6 + patch * 0.1 + streak * 0.25
        amount = np.clip(amount * (0.5 + 0.7 * bm.vnoise(p, 14, rng_seed + 3)), 0, 0.7)
        tone = np.clip(0.5 + 0.5 * bm.fbm(p, 9, 2, rng_seed + 4), 0, 1)[:, None]
        rust = lin(64, 30, 16) * (1 - tone) + lin(124, 60, 26) * tone
        col[sel] = col[sel] * (1 - amount[:, None]) + rust * amount[:, None]
        rough[sel] = rough[sel] * (1 - amount) + 0.88 * amount
        metal[sel] = metal[sel] * (1 - amount)

    # The vines: wet black, a faint green or purple sheen deep in it, ridges running along each strand, drier in
    # patches; shadowed where they bunch.
    sel = M == "vine"
    if sel.any():
        p = pos[sel].astype(np.float64)
        ids = cid[sel]
        along = np.array([ch.tags.get("along", 1) for ch in charts] + [1])[ids]
        lc = loc[sel].astype(np.float64)
        a = np.where(along == 1, lc[:, 1], lc[:, 0])
        c = np.where(along == 1, lc[:, 0], lc[:, 1])
        q = np.stack([c * 70, a * 4, ids * 0.37], 1)
        ridge = bm.vnoise(q, 1.0, rng_seed + 10)
        fine = bm.vnoise(np.stack([c * 220, a * 14, ids * 0.37], 1), 1.0, rng_seed + 11)
        tint = np.clip(0.5 + 0.8 * bm.fbm(p, 1.2, 2, rng_seed + 12), 0, 1)[:, None]
        base = lin(9, 12, 10) * (1 - tint) + lin(12, 9, 13) * tint
        dry = np.clip((bm.vnoise(p, 3.0, rng_seed + 13) - 0.62) * 3, 0, 1)
        v = base * (0.7 + 0.45 * ridge + 0.15 * fine)[:, None] * (1 + 0.6 * dry)[:, None]
        aos = ao[sel]
        col[sel] = v * (0.35 + 0.65 * aos)[:, None]
        rough[sel] = np.clip(0.4 + 0.22 * ridge + 0.3 * dry + 0.1 * (1 - aos), 0.25, 0.95)
        metal[sel] = 0.0

    # Root: black bark furrowed along its length, the ridges between the furrows a little lighter and dry, the furrows
    # dark and damp; horn: glossy, streaked along the hook.
    sel = np.isin(M, ["root", "horn"])
    if sel.any():
        p = pos[sel].astype(np.float64)
        fn = fibre_noise(p, loc[sel].astype(np.float64), cid[sel], charts, 30.0, 1.5, 60.0, 3.0, rng_seed + 60)
        fine = fibre_noise(p, loc[sel].astype(np.float64), cid[sel], charts, 80.0, 4.0, 160.0, 8.0, rng_seed + 61)
        furrow = np.clip(1 - np.abs(fn) * 3.0, 0, 1)
        ridge = np.clip(fn * 0.5 + 0.5, 0, 1)
        mott = np.clip(0.5 + 0.6 * bm.fbm(p, 4.0, 2, rng_seed + 62), 0, 1)[:, None]
        bark = lin(18, 17, 13) * (1 - mott) + lin(34, 32, 22) * mott          # near-black, brown-green
        bark = bark * (0.7 + 0.7 * ridge + 0.15 * fine)[:, None] * (1 - 0.7 * furrow)[:, None]
        crease = np.clip((0.75 - ao[sel]) * 2.2, 0, 1)[:, None]
        bark = bark * (1 - 0.5 * crease) + lin(40, 8, 8) * (0.5 * crease)
        # Old growth: moss, dark green, on the upper sides and in patches, the bark showing through it.
        up = np.clip(nrm[sel][:, 1].astype(np.float64), -1, 1)
        moss = np.clip((bm.fbm(p, 2.2, 3, rng_seed + 63) * 0.7 + up * 0.55 - 0.05) * 1.6, 0, 0.75)
        moss *= np.clip(0.6 + bm.vnoise(p, 45.0, rng_seed + 64), 0, 1)
        moss = moss[:, None] * (M[sel] == "root")[:, None]
        bark = bark * (1 - moss) + lin(20, 30, 12) * (0.8 + 0.4 * ridge)[:, None] * moss
        horn = lin(15, 12, 10) * (0.8 + 0.5 * np.clip(fine * 0.5 + 0.5, 0, 1))[:, None]
        is_horn = M[sel] == "horn"
        out = np.where(is_horn[:, None], horn, bark) * (0.4 + 0.6 * ao[sel])[:, None]
        col[sel] = out
        rough[sel] = np.where(is_horn, 0.42 + 0.12 * np.abs(fine),
                              np.clip(0.86 + 0.1 * ridge - 0.55 * furrow - 0.3 * crease[:, 0] + 0.1 * moss[:, 0], 0.22, 0.95))
        metal[sel] = 0.0

    # Flesh: wet, nearly black, maroon and purple in its mottling, deep red in its folds, fine cords running along it.
    sel = M == "flesh"
    if sel.any():
        p = pos[sel].astype(np.float64)
        fn = fibre_noise(p, loc[sel].astype(np.float64), cid[sel], charts, 22.0, 1.2, 50.0, 2.5, rng_seed + 70)
        cord = np.clip(1 - np.abs(fn) * 2.5, 0, 1)
        mott = np.clip(0.5 + 0.7 * bm.fbm(p, 2.5, 3, rng_seed + 71), 0, 1)[:, None]
        base = lin(14, 12, 10) * (1 - mott) + lin(30, 16, 16) * mott
        aos = ao[sel]
        crev = np.clip((0.8 - aos) * 2.5, 0, 1)[:, None]
        out = base * (0.85 + 0.3 * (fn * 0.5 + 0.5))[:, None] * (1 - 0.35 * cord)[:, None]
        out = out * (1 - 0.6 * crev) + lin(60, 10, 12) * (0.6 * crev)
        col[sel] = out * (0.45 + 0.55 * aos)[:, None]
        dry = np.clip((bm.fbm(p, 3.0, 2, rng_seed + 72) - 0.3) * 1.5, 0, 1)
        speck = bm.vnoise(p, 40.0, rng_seed + 73)
        rough[sel] = np.clip(0.62 + 0.2 * cord + 0.15 * dry - 0.45 * crev[:, 0] - 0.25 * (speck > 0.6), 0.18, 0.85)
        metal[sel] = 0.0

    # Concrete: grey, aggregate showing through, stained.
    sel = np.isin(M, ["concrete", "render"])
    if sel.any():
        p = pos[sel].astype(np.float64)
        agg = bm.vnoise(p, 70, rng_seed + 20)
        stones = np.clip((agg - 0.62) * 6, 0, 1)
        dark = np.clip((bm.vnoise(p, 110, rng_seed + 21) - 0.7) * 5, 0, 1)
        mott = 1 + 0.12 * bm.fbm(p, 5, 3, rng_seed + 22)
        conc = lin(128, 126, 120) * mott[:, None]
        conc = conc * (1 - 0.35 * stones[:, None]) + lin(170, 164, 150) * (0.35 * stones[:, None])
        conc *= (1 - 0.4 * dark)[:, None]
        is_render = M[sel] == "render"
        peel = np.clip((bm.fbm(p, 5, 3, rng_seed + 23) + 0.15) * 4, 0, 1)
        texel = 1.0 / dens
        cr = bc.cracks(p, texel, rng_seed + 24)
        paintc = lin(150, 160, 132) * (1 + 0.08 * bm.fbm(p, 12, 2, rng_seed + 25))[:, None]
        rend = paintc * (1 - peel[:, None]) + conc * peel[:, None]
        out = np.where(is_render[:, None], rend * (1 - 0.8 * cr)[:, None], conc)
        aos = ao[sel]
        out *= (0.45 + 0.55 * aos)[:, None]
        col[sel] = out
        rough[sel] = np.where(is_render, 0.75 + 0.15 * peel, 0.9)
        metal[sel] = 0.0

    # Brick: running bond in three dimensions, so a broken face shows the bricks cut through.
    sel = M == "brick"
    if sel.any():
        p = pos[sel].astype(np.float64)
        L, H, W, mort = 0.074, 0.026, 0.036, 0.0042
        course = np.floor(p[:, 1] / H)
        odd = np.mod(course, 2)
        fx = (p[:, 0] + odd * L / 2) / L
        fz = (p[:, 2] + odd * W / 2) / W
        bx, bz = np.floor(fx), np.floor(fz)
        gx = np.minimum(fx - bx, 1 - fx + bx) * L
        gy = np.minimum(p[:, 1] / H - course, 1 - p[:, 1] / H + course) * H
        gz = np.minimum(fz - bz, 1 - fz + bz) * W
        joint = np.minimum(np.minimum(gx, gy), gz) < mort / 2
        hb = bm._hash(bx.astype(np.int64), course.astype(np.int64), bz.astype(np.int64), rng_seed + 30)
        hb2 = bm._hash(bx.astype(np.int64), course.astype(np.int64), bz.astype(np.int64), rng_seed + 31)
        brick = lin(134, 58, 40) * (0.7 + 0.5 * hb)[:, None]
        brick = brick * (1 - 0.3 * hb2[:, None]) + lin(110, 80, 60) * (0.3 * hb2[:, None])
        brick *= (1 + 0.1 * bm.fbm(p, 40, 2, rng_seed + 32))[:, None]
        mortar = lin(150, 144, 132) * (1 + 0.1 * bm.fbm(p, 30, 2, rng_seed + 33))[:, None] * 0.8
        out = np.where(joint[:, None], mortar, brick)
        soot = np.clip(bm.fbm(p, 2.5, 3, rng_seed + 34) * 0.8, 0, 0.6)
        out = out * (1 - soot[:, None]) + lin(30, 26, 24) * soot[:, None]
        out *= (0.45 + 0.55 * ao[sel])[:, None]
        col[sel] = out
        rough[sel] = np.where(joint, 0.95, 0.84)
        metal[sel] = 0.0

    # The window frame: white paint, peeling to grey wood.
    sel = M == "wood"
    if sel.any():
        p = pos[sel].astype(np.float64)
        peel = np.clip((bm.fbm(p, 9, 3, rng_seed + 40) + 0.05) * 3, 0, 1)
        grain = bm.vnoise(p * np.array([4, 60, 4]), 1.0, rng_seed + 41)
        wood = lin(104, 92, 78) * (0.8 + 0.3 * grain)[:, None]
        out = lin(200, 196, 186) * (1 - peel[:, None]) + wood * peel[:, None]
        out *= (0.45 + 0.55 * ao[sel])[:, None]
        col[sel] = out
        rough[sel] = 0.6 + 0.3 * peel
        metal[sel] = 0.0

    # Rebar: rusted, ribbed.
    sel = M == "rebar"
    if sel.any():
        p = pos[sel].astype(np.float64)
        ids = cid[sel]
        along = np.array([ch.tags.get("along", 1) for ch in charts] + [1])[ids]
        lc = loc[sel].astype(np.float64)
        a = np.where(along == 1, lc[:, 1], lc[:, 0])
        rib = (np.mod(a / 0.022, 1.0) < 0.3).astype(np.float64)
        tone = np.clip(0.5 + bm.fbm(p, 20, 2, rng_seed + 50), 0, 1)[:, None]
        out = lin(70, 36, 20) * (1 - tone) + lin(130, 70, 34) * tone
        out *= (0.75 + 0.3 * rib)[:, None] * (0.5 + 0.5 * ao[sel])[:, None]
        col[sel] = out
        rough[sel] = 0.8
        metal[sel] = 0.25
    return col, rough, metal, ao, covered


bm.paint = paint

# MARK: strands
#
# A strand is a tube (or a ribbon: a flattened tube) along a polyline, its frames carried along it without twisting.
# All the strands of a part are packed, each as a strip (round it by along it), into one patch of the atlas per
# material: a patch made of hundreds of strips needs no padding between them, the vines being one colour.


def pt_frames(P, face=None):
    P = np.asarray(P, dtype=np.float64)
    T = np.gradient(P, axis=0)
    T /= np.maximum(np.linalg.norm(T, axis=1, keepdims=True), 1e-12)
    n = len(P)
    N = np.zeros_like(P)
    if face is not None:
        F = np.broadcast_to(np.asarray(face, dtype=np.float64), P.shape)
        for i in range(n):
            v = np.cross(F[i], T[i])
            N[i] = unit(v) if np.linalg.norm(v) > 1e-6 else (N[i - 1] if i else unit(np.cross(T[i], [0.3, 0.2, 0.9])))
    else:
        ref = np.array([0.0, 0.0, 1.0]) if abs(T[0, 2]) < 0.9 else np.array([1.0, 0.0, 0.0])
        N[0] = unit(np.cross(T[0], ref))
        for i in range(1, n):
            v = N[i - 1] - T[i] * np.dot(N[i - 1], T[i])
            N[i] = unit(v) if np.linalg.norm(v) > 1e-9 else N[i - 1]
    B = np.cross(T, N)
    return T, N, B


class Strands:
    def __init__(self, texscale=0.5):
        self.strips = {}
        self.texscale = texscale

    def tube(self, P, R, sides=4, flat=1.0, roll=0.0, mat="vine", face=None):
        P = np.asarray(P, dtype=np.float64)
        R = np.broadcast_to(np.asarray(R, dtype=np.float64), (len(P),)).copy()
        if len(P) < 2:
            return
        T, N, B = pt_frames(P, face)
        a = roll + TAU * np.arange(sides + 1) / sides
        ca, sa = np.cos(a), np.sin(a)
        off = R[:, None, None] * (ca[None, :, None] * N[:, None, :] + flat * sa[None, :, None] * B[:, None, :])
        pos = P[:, None, :] + off
        nrm = ca[None, :, None] * N[:, None, :] + (sa / flat)[None, :, None] * B[:, None, :]
        nrm /= np.maximum(np.linalg.norm(nrm, axis=2, keepdims=True), 1e-12)
        seg = np.linalg.norm(np.diff(P, axis=0), axis=1)
        v = np.concatenate([[0.0], np.cumsum(seg)])
        circ = TAU * max(R.max(), 2e-3) * (1 + flat) / 2
        u = (a - roll) / TAU * circ
        loc = np.stack([np.broadcast_to(u, (len(P), sides + 1)), np.broadcast_to(v[:, None], (len(P), sides + 1))], -1)
        self.strips.setdefault(mat, []).append((pos.reshape(-1, 3), nrm.reshape(-1, 3), loc.reshape(-1, 2) * self.texscale,
                                                np.asarray(bs.grid_tris(len(P), sides + 1))))

    def thorn(self, c, along, out, r, h, mat="vine"):
        out = unit(np.asarray(out, dtype=np.float64))
        base = np.asarray(c, dtype=np.float64) - out * h * 0.15
        tip = base + out * h + unit(along) * h * 0.55
        self.tube([base, tip], [r, 0.0], 3, mat=mat)

    def drop_inside(self, inside):
        """Leaves out every strand with a point where `inside` (points to booleans) says: the space a moving part
        sweeps, or a view kept clear."""
        for mat in list(self.strips):
            self.strips[mat] = [st for st in self.strips[mat] if not inside(st[0]).any()]
            if not self.strips[mat]:
                del self.strips[mat]

    def flush(self, m):
        for mat, strips in self.strips.items():
            gap = 0.008
            boxes = []
            for k, (_, _, lc, _) in enumerate(strips):
                lo, hi = lc.min(0), lc.max(0)
                boxes.append((k, lo, hi[0] - lo[0] + gap, hi[1] - lo[1] + gap))
            area = sum(w * h for _, _, w, h in boxes)
            W = max(max(w for _, _, w, _ in boxes), math.sqrt(area) * 1.7)
            boxes.sort(key=lambda b: -b[3])
            x = y = shelf = 0.0
            pos, nrm, loc, tris = [], [], [], []
            count = 0
            for k, lo, w, h in boxes:
                if x + w > W:
                    x, y, shelf = 0.0, y + shelf, 0.0
                p, n, lc, t = strips[k]
                pos.append(p)
                nrm.append(n)
                loc.append(lc - lo + np.array([x, y]))
                tris.append(t + count)
                count += len(p)
                x += w
                shelf = max(shelf, h)
            loc = np.concatenate(loc)
            span = loc.max(0) - loc.min(0)
            along = 1
            if span[1] * 1.06 >= span[0]:
                loc = loc[:, ::-1].copy()
                along = 0
            m.add(mat, np.concatenate(pos), np.concatenate(nrm), loc, np.concatenate(tris), [], "band",
                  tg({"along": along}))
        self.strips = {}


def resample(P, n):
    P = np.asarray(P, dtype=np.float64)
    seg = np.linalg.norm(np.diff(P, axis=0), axis=1)
    s = np.concatenate([[0.0], np.cumsum(seg)])
    t = np.linspace(0, s[-1], n)
    return np.stack([np.interp(t, s, P[:, k]) for k in range(3)], 1), s[-1]


def smooth_noise(rng, n, scale, octaves=2):
    """A smooth random 3D wiggle along a strand: n points, about `scale` big."""
    out = np.zeros((n, 3))
    for o in range(octaves):
        knots = max(2, int(3 * 2 ** o))
        ctrl = rng.normal(0, scale / 2 ** o, (knots, 3))
        xs = np.linspace(0, 1, knots)
        t = np.linspace(0, 1, n)
        out += np.stack([np.interp(t, xs, ctrl[:, k]) for k in range(3)], 1)
    return out


def smooth_path(P, passes=3):
    P = np.asarray(P, dtype=np.float64).copy()
    for _ in range(passes):
        P[1:-1] = 0.25 * P[:-2] + 0.5 * P[1:-1] + 0.25 * P[2:]
    return P


def hair(S, P, w, rng, face=None, flat=None, tip=0.05, fray=0.25, ymin=-99.0):
    """A lock of hair-like strands: a ribbon `w` half wide lying flat on the body (`face`), tapering, its end often
    frayed into two or three fine strands."""
    P = smooth_path(P)
    L = np.sum(np.linalg.norm(np.diff(P, axis=0), axis=1))
    n = int(np.clip(L / 0.25, 4, 8))
    Q, L = resample(P, n)
    t = np.linspace(0, 1, n)
    R = w * (1 - (1 - tip) * t ** 1.6)
    F = None
    if face is not None:
        F = np.asarray(face, dtype=np.float64)
        F = resample(F, n)[0] if F.ndim == 2 else F
    S.tube(Q, R, 4, flat=flat if flat is not None else rng.uniform(0.18, 0.3), roll=math.pi / 4, face=F)
    if rng.random() < fray and n >= 5:
        T, N, B = pt_frames(Q, F)
        i = int(n * rng.uniform(0.5, 0.7))
        for k in range(2):
            side = rng.uniform(-1, 1)
            p0 = Q[i] + N[i] * side * R[i] * 0.7
            d = unit(T[i] + N[i] * side * 0.25 + rng.normal(0, 0.08, 3))
            ext = L * (1 - i / (n - 1)) * rng.uniform(0.9, 1.2)
            pts = np.array([p0 + d * ext * u for u in np.linspace(0, 1, 4)])
            pts[:, 1] = np.maximum(pts[:, 1], ymin)
            S.tube(np.array(pts), np.array([R[i] * 0.3, R[i] * 0.22, R[i] * 0.12, 0.002]), 4, roll=rng.uniform(0, 3))


def vine(S, P, r, rng, thorns=0.5, wiggle=0.6, sides=5, tip=0.25):
    """A gnarled vine: knotted and twisting, swelling at its nodes, a few thorns."""
    L = np.sum(np.linalg.norm(np.diff(P, axis=0), axis=1))
    n = int(np.clip(L / 0.13, 5, 14))
    Q, L = resample(P, n)
    t = np.linspace(0, 1, n)
    Q = Q + smooth_noise(rng, n, r * wiggle) * np.minimum(t * 4, 1)[:, None]
    bumps = np.zeros(n)
    for _ in range(max(1, int(L / 0.35))):
        c = rng.uniform(0.05, 0.95)
        bumps += 0.45 * np.exp(-((t - c) * L / 0.05) ** 2)
    R = r * (1 - (1 - tip) * t) * (1 + bumps + 0.12 * np.sin(t * L / 0.06 + rng.uniform(0, 6)))
    R[-1] = r * 0.05
    S.tube(Q, R, sides, roll=rng.uniform(0, TAU))
    if thorns > 0:
        T, N, B = pt_frames(Q)
        for i in range(1, n - 1):
            if rng.random() < thorns:
                a = rng.uniform(0, TAU)
                out = math.cos(a) * N[i] + math.sin(a) * B[i]
                S.thorn(Q[i] + out * R[i] * 0.8, T[i], out, R[i] * 0.35, R[i] * rng.uniform(0.9, 1.6))


def rope(S, P, r, rng, strands=3, pitch=0.55, thorns=0.4, sides=4, tip=0.35):
    """A thick rope of vines: `strands` twisted round each other, knotted, thorned."""
    L = np.sum(np.linalg.norm(np.diff(P, axis=0), axis=1))
    n = int(np.clip(L / 0.14, 6, 16))
    Q, L = resample(P, n)
    t = np.linspace(0, 1, n)
    Q = Q + smooth_noise(rng, n, r * 0.5) * np.minimum(t * 4, 1)[:, None]
    T, N, B = pt_frames(Q)
    s = np.linspace(0, L, n)
    taper_ = 1 - (1 - tip) * t
    ph0 = rng.uniform(0, TAU)
    for k in range(strands):
        ph = ph0 + TAU * k / strands + TAU * s / pitch
        rr = r * 0.52 * taper_
        off = (np.cos(ph)[:, None] * N + np.sin(ph)[:, None] * B) * (r * 0.5 * taper_)[:, None]
        bump = 1 + 0.25 * np.sin(s / 0.09 + k * 2.1) ** 8
        S.tube(Q + off, rr * bump, sides, roll=rng.uniform(0, TAU))
    for i in range(1, n - 1):
        if rng.random() < thorns:
            a = rng.uniform(0, TAU)
            out = math.cos(a) * N[i] + math.sin(a) * B[i]
            S.thorn(Q[i] + out * r * taper_[i] * 0.85, T[i], out, r * 0.18, r * rng.uniform(0.5, 0.9))


# MARK: draping: strands fall from their roots under gravity, sliding over the body (a signed distance field)

class Body:
    def __init__(self):
        self.ells, self.caps, self.shells, self.planes = [], [], [], []

    def ell(self, c, r):
        self.ells.append((np.asarray(c, dtype=np.float64), np.asarray(r, dtype=np.float64)))
        return self

    def cap(self, a, b, ra, rb=None):
        self.caps.append((np.asarray(a, dtype=np.float64), np.asarray(b, dtype=np.float64), ra, ra if rb is None else rb))
        return self

    def shell(self, spec, e=2.2, grow=0.0):
        spec = [tuple(r) + (0.0,) * (5 - len(r)) for r in spec]
        self.shells.append((np.array(sorted(spec, key=lambda r: r[0]), dtype=np.float64), e, grow))
        return self

    def floor(self, y):
        self.planes.append(y)
        return self

    def sdf(self, p):
        d = 9.0
        for c, r in self.ells:
            q = (p - c) / r
            k0 = np.linalg.norm(q)
            k1 = np.linalg.norm((p - c) / (r * r))
            d = min(d, k0 * (k0 - 1) / max(k1, 1e-9))
        for a, b, ra, rb in self.caps:
            e = b - a
            t = np.clip(np.dot(p - a, e) / np.dot(e, e), 0, 1)
            d = min(d, np.linalg.norm(p - (a + t * e)) - (ra + t * (rb - ra)))
        for spec, e, grow in self.shells:
            ys = spec[:, 0]
            y = np.clip(p[1], ys[0], ys[-2])
            hw, f, b, zc = (np.interp(y, ys, spec[:, k]) for k in (1, 2, 3, 4))
            dz = p[2] - zc
            dep = (f if dz < 0 else b) + grow
            hw += grow
            k = (abs(p[0] / hw) ** e + abs(dz / dep) ** e) ** (1 / e)
            ds = (k - 1) * min(hw, dep)
            dy = max(ys[0] - p[1], p[1] - ys[-1])
            dd = math.hypot(ds, dy) if (ds > 0 and dy > 0) else max(ds, dy)
            d = min(d, dd)
        for y in self.planes:
            d = min(d, p[1] - y)
        return d

    def grad(self, p):
        e = 1e-3
        g = np.array([self.sdf(p + np.array(v) * e) - self.sdf(p - np.array(v) * e) for v in ((1, 0, 0), (0, 1, 0), (0, 0, 1))])
        return unit(g)

    def project(self, p, off=0.0):
        p = np.asarray(p, dtype=np.float64).copy()
        for _ in range(12):
            s = self.sdf(p) - off
            if abs(s) < 5e-4:
                break
            p -= self.grad(p) * s
        return p


def drape(body, root, length, off, rng, step=0.05, ymin=-9.0, stiff=0.6, flare=None, jitter=0.05, start=None):
    """A strand from `root` on the body: out from the surface at first, then down under gravity, kept `off` clear of
    the body. `flare`: (point on an axis, strength): a push away from a vertical axis, so the mass spreads into a cone.
    Returns the points and, at each, the body's normal (for laying a ribbon flat)."""
    root = np.asarray(root, dtype=np.float64)
    n0 = body.grad(root)
    off_full = off
    p = root + n0 * min(off, 0.015)
    pts = [root - n0 * 0.02, p]
    faces = [n0, n0]
    g = np.array([0.0, -1.0, 0.0])
    # Off at first along the surface, down its slope, lifted a little off it.
    tang = g - n0 * np.dot(g, n0)
    d = unit(start) if start is not None else unit((unit(tang) if np.linalg.norm(tang) > 1e-3 else g) + n0 * 0.08)
    run = 0.0
    while run < length:
        push = np.zeros(3)
        if flare is not None:
            c, s = flare
            h = np.array([p[0] - c[0], 0.0, p[2] - c[2]])
            if np.linalg.norm(h) > 1e-6:
                push = unit(h) * s
        d = unit(d * stiff + g * (1 - stiff) + push + rng.normal(0, jitter, 3))
        q = p + d * step
        s = body.sdf(q)
        off = min(off_full, 0.015 + run * 0.3)
        if s < off:
            q = q + body.grad(q) * (off - s)
        if q[1] < ymin:
            break
        mv = q - p
        if np.linalg.norm(mv) < step * 0.2:
            break
        d = unit(mv)
        faces.append(body.grad(q))
        run += np.linalg.norm(mv)
        p = q
        pts.append(p)
    return np.array(pts), np.array(faces)


def grow_mane(S, body, roots, rng, ymin, kinds, flare=None, off0=0.02, layers=0.03, lengths=(0.5, 1.6), stiff=0.45,
              widths=(0.03, 0.065)):
    """Strands from each root in `roots` (points on the body), of the kinds given per root ('h' hair, 'v' vine,
    'r' rope), layered at different heights off the body."""
    for root, kind in zip(roots, kinds):
        L = rng.uniform(*lengths)
        if kind == "h":
            off = off0 + rng.uniform(0, layers)
            P, F = drape(body, root, L, off, rng, ymin=ymin + rng.uniform(0, 0.3), stiff=stiff, flare=flare)
            if len(P) > 3:
                hair(S, P, widths[0] * 0.45 + (widths[1] - widths[0] * 0.45) * rng.random() ** 1.6, rng, face=F, ymin=ymin)
        elif kind == "v":
            r = rng.uniform(0.012, 0.02)
            P, _ = drape(body, root, L, off0 + r + rng.uniform(0, layers * 0.6), rng, ymin=ymin + rng.uniform(0, 0.3),
                         stiff=stiff, flare=flare)
            if len(P) > 3:
                vine(S, P, r, rng)
        else:
            r = rng.uniform(0.03, 0.042)
            P, _ = drape(body, root, L, off0 + r * 0.8, rng, ymin=ymin + rng.uniform(0, 0.2), stiff=stiff, flare=flare)
            if len(P) > 3:
                rope(S, P, r, rng)


def wrap_helix(S, body, axis_a, axis_b, r_line, turns, rng, r=0.03, off=0.03, phase=0.0, kind="vine"):
    """A vine wound round a limb: a helix about the line a-b, laid on the body."""
    a, b = np.asarray(axis_a, dtype=np.float64), np.asarray(axis_b, dtype=np.float64)
    e = b - a
    T, N, B = pt_frames(np.array([a, b]))
    n = int(max(12, turns * 14))
    pts = []
    for i in range(n):
        t = i / (n - 1)
        ang = phase + TAU * turns * t
        c = a + e * t
        p = c + (math.cos(ang) * N[0] + math.sin(ang) * B[0]) * r_line
        pts.append(body.project(p, off + r))
    pts = np.array(pts)
    if kind == "vine":
        vine(S, pts, r, rng, thorns=0.35, wiggle=0.2, tip=0.5)
    else:
        rope(S, pts, r, rng, thorns=0.3, tip=0.6)


def sample_roots(body, gen, count, rng, off=0.0):
    """`count` points on the body: candidates from `gen(rng)` projected onto its surface."""
    return [body.project(gen(rng), off) for _ in range(count)]


def kinds_for(n, rng, vines=0.18, ropes=0.04):
    out = []
    for _ in range(n):
        x = rng.random()
        out.append("r" if x < ropes else ("v" if x < ropes + vines else "h"))
    return out


# MARK: organic helpers: fibrous masses, knotted roots, and the few machine parts left

def fibre_basis(f):
    f = unit(np.asarray(f, dtype=np.float64))
    a = unit(np.cross(f, [0.3, 0.1, 0.9] if abs(f[2]) < 0.9 else [1.0, 0.0, 0.0]))
    return f, a, np.cross(f, a)


def fibrous(P, fibre, seed, across, along):
    """Noise in about -1..1, streaked along `fibre`: cords and furrows running that way."""
    f, a, b = fibre_basis(fibre)
    P = np.asarray(P, dtype=np.float64)
    q = np.stack([P @ a * across, P @ b * across, P @ f * along], 1)
    return bm.vnoise(q, 1.0, seed) * 2 - 1


def swell(m, G, seed, amp, mat, fibre, cen, lumps=1.8):
    """Pushes a closed grid of rings (rows of unique points round an axis) in and out along its normals: long cords
    along `fibre` and broad lumps; then one smooth chart. `cen`: per row, the points the normals turn away from."""
    seed = seed + 7919 * VAR
    dA = np.gradient(G, axis=0)
    dB = np.roll(G, -1, 1) - np.roll(G, 1, 1)
    N = np.cross(dA, dB)
    if np.einsum("ijk,ijk->", N, G - cen) < 0:
        N = -N
    N = bs.fill_normals(N, G)
    rr = np.linalg.norm(G - cen, axis=2).mean(1)
    circ = TAU * max(rr.max(), 0.05)
    across = 0.8 * G.shape[1] / circ
    flat = G.reshape(-1, 3)
    d = (0.6 * fibrous(flat, fibre, seed, across, across * 0.25) + 0.7 * (1 - 2 * np.abs(fibrous(flat, fibre, seed + 5, across * 0.7, 1.2)))
         + 0.8 * bm.fbm(flat, lumps, 2, seed + 1)).reshape(G.shape[:2])
    d *= np.clip(rr / 0.2, 0, 1)[:, None]
    G = G + N * (amp * d)[..., None]
    G = np.concatenate([G, G[:, :1]], 1)
    cen = np.broadcast_to(cen, (G.shape[0], 1, 3))
    smooth_grid(m, G, mat, G - cen, tags={"fibre": tuple(float(v) for v in unit(np.asarray(fibre, dtype=np.float64)))})


def organ(m, spec, seed, e=2.2, n=16, rows=None, amp=0.04, mat="flesh", caps=(0.5, 0.5), fibre=(0, 1, 0)):
    """A swollen fibrous mass along Y: the shell of `spec` (y, half width, front, back[, z of its middle]) in rings,
    its ends rounded off (caps: how far, in its radius there; 0 leaves it open), its skin pushed into cords."""
    spec = sorted(spec, key=lambda r: r[0])
    at = spec_at(spec)
    y0, y1 = spec[0][0], spec[-1][0]
    nr = rows or int(np.clip((y1 - y0) / 0.09, 6, 30))

    def ring(y, k=1.0, dy=0.0):
        hw, fr, bk, zc = at(y)
        return sring((0, y + dy, zc), (1, 0, 0), (0, 0, -1), max(hw * k, 1e-9), (max(fr * k, 1e-9), max(bk * k, 1e-9)),
                     (e, e), (e, e), n)

    def rad(y):
        hw, fr, bk, _ = at(y)
        return min(hw, (fr + bk) / 2)

    rings = [ring(y) for y in np.linspace(y0, y1, nr)]
    if caps[0]:
        r0 = rad(y0) * caps[0]
        rings = [ring(y0, 0.0, -r0), ring(y0, 0.72, -r0 * 0.7)] + rings
    if caps[1]:
        r1 = rad(y1) * caps[1]
        rings = rings + [ring(y1, 0.72, r1 * 0.7), ring(y1, 0.0, r1)]
    G = np.array(rings)
    swell(m, G, seed, amp, mat, fibre, G.mean(1, keepdims=True))


def blob(m, c, r, seed, axes=((0, 1, 0), (1, 0, 0), (0, 0, -1)), amp=0.03, mat="flesh", nt=8, nphi=14, fibre=(0, 1, 0),
         lumps=2.5, t_max=math.pi):
    """A lumpy ellipsoid: a knot, a burl, a swelling. Its pole along the first axis; `t_max` short of pi leaves it
    open at the other end (where it is buried)."""
    c = np.asarray(c, dtype=np.float64)
    T, P = np.meshgrid(np.linspace(0, t_max, nt + 1), np.linspace(-math.pi, math.pi, nphi + 1)[:-1], indexing="ij")
    G = ellipsoid(c, axes, r, T, P)
    swell(m, G, seed, amp, mat, fibre, np.broadcast_to(c, (G.shape[0], 1, 3)), lumps)


def on_body(body, ctrl, off, n=12):
    """A path through the control points `ctrl`, laid on the body `off` out from it."""
    Q, _ = resample(np.asarray(ctrl, dtype=np.float64), n)
    Q = smooth_path(Q, 2)
    return np.array([body.project(q, off) for q in Q])


def knot(m, S, rng, c, r, seed, out, axes=((0, 1, 0), (1, 0, 0), (0, 0, -1)), roots=5, rr=(0.035, 0.06), amp=0.06,
         nt=7, nphi=12, fibre=(0, 1, 0)):
    """A burl of root: a lumpy knot (`r` its radii along `axes`), roots wound over the side of it that shows (`out`)."""
    blob(m, c, r, seed, axes, amp, "root", nt, nphi, fibre, lumps=3.0)
    c = np.asarray(c, dtype=np.float64)
    a, b, cc = (unit(v) for v in axes)
    out = unit(np.asarray(out, dtype=np.float64))

    def surf(d):
        # The point of the ellipsoid along the direction d from its middle.
        k = 1.0 / math.sqrt((d @ a / r[0]) ** 2 + (d @ b / r[1]) ** 2 + (d @ cc / r[2]) ** 2)
        return c + d * k

    for _ in range(roots):
        d1 = unit(out + rng.normal(0, 0.9, 3))
        d2 = unit(out + rng.normal(0, 0.9, 3))
        if d1 @ d2 > 0.7:
            d2 = unit(d2 - d1 * 1.2)
        w = rng.uniform(*rr)
        pts = []
        for t in np.linspace(0, 1, 9):
            d = unit(d1 * (1 - t) + d2 * t + out * 0.5 * math.sin(math.pi * t))
            pts.append(surf(d) + d * w * (0.15 + 0.5 * math.sin(math.pi * t)))
        root(S, np.array(pts), w * np.array([0.3, 0.9, 1.0, 0.9, 0.3]), rng, knots=0.8, wiggle=0.15)


def gnarl(m, S, rng, c, size, seed, out, count=4, roots=1):
    """A cluster of burls of different sizes, crowded together and leaning toward `out`: an uneven knot of root, never
    one clean ball."""
    c = np.asarray(c, dtype=np.float64)
    out = unit(np.asarray(out, dtype=np.float64))
    for k in range(count):
        d = unit(out * 0.8 + rng.normal(0, 0.7, 3))
        cc = c + d * size * rng.uniform(0.15, 0.55)
        r = size * rng.uniform(0.4, 0.75) * rng.uniform(0.7, 1.3, 3)
        knot(m, S, rng, cc, r, seed + k, d, axes=fibre_basis(rng.normal(0, 1, 3)), roots=roots, rr=(0.025, 0.05), amp=0.05,
             nt=5, nphi=9, fibre=rng.normal(0, 1, 3))


def root(S, P, R, rng, knots=0.6, wiggle=0.25, sides=5, mat="root", strands=0, thorns=0.0):
    """A knotted root along P: `R` a radius, or a profile of radii along it; swollen at knots, and with `strands`
    thinner roots wound round it."""
    P = smooth_path(np.asarray(P, dtype=np.float64), 2)
    L = np.sum(np.linalg.norm(np.diff(P, axis=0), axis=1))
    n = int(np.clip(L / 0.14, 5, 13))
    Q, L = resample(P, n)
    t = np.linspace(0, 1, n)
    R = np.atleast_1d(np.asarray(R, dtype=np.float64))
    Rb = np.interp(t, np.linspace(0, 1, len(R)), R) if len(R) > 1 else np.full(n, R[0])
    Q = Q + smooth_noise(rng, n, Rb.mean() * wiggle) * np.sin(np.pi * t)[:, None]
    bumps = np.zeros(n)
    for _ in range(max(1, int(round(L * knots / 0.45)))):
        c = rng.uniform(0.12, 0.88)
        bumps += rng.uniform(0.2, 0.45) * np.exp(-((t - c) * L / (Rb.mean() * 1.6)) ** 2)
    Rr = Rb * (1 + bumps) * (1 + 0.07 * np.sin(t * L / 0.05 + rng.uniform(0, 6)))
    S.tube(Q, Rr, sides, roll=rng.uniform(0, TAU), mat=mat)
    T, N, B = pt_frames(Q)
    s = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(Q, axis=0), axis=1))])
    for k in range(strands):
        ph = rng.uniform(0, TAU) + TAU * s / rng.uniform(0.5, 0.9) * rng.choice([-1, 1])
        a0, a1 = sorted(rng.uniform(0.0, 1.0, 2))
        a1 = max(a1, a0 + 0.35)
        sel = (t >= a0) & (t <= min(a1, 1.0))
        if sel.sum() < 3:
            continue
        off = (np.cos(ph)[:, None] * N + np.sin(ph)[:, None] * B) * (Rr * 0.92)[:, None]
        rr = Rr[sel] * rng.uniform(0.22, 0.32) * np.sin(np.linspace(0.15, np.pi - 0.15, sel.sum())) ** 0.5
        S.tube((Q + off)[sel], rr, 4, roll=rng.uniform(0, 3), mat=mat)
    for i in range(1, n - 1):
        if rng.random() < thorns:
            a = rng.uniform(0, TAU)
            out = math.cos(a) * N[i] + math.sin(a) * B[i]
            S.thorn(Q[i] + out * Rr[i] * 0.8, T[i], out, Rr[i] * 0.3, Rr[i] * rng.uniform(0.8, 1.5), mat=mat)


def sinews(S, body, rng, y0, y1, count, r=(0.045, 0.075), twist=0.9, reach=0.8, zc=0.0, knots=0.6, strands=1):
    """Root muscle down a limb from y0 to y1: `count` knotted roots laid on the body, twisting round it, swelling in
    the middle and sinking into the flesh at their ends."""
    for k in range(count):
        a0 = TAU * (k + rng.uniform(-0.3, 0.3)) / count
        tw = rng.uniform(0.4, 1.0) * twist * rng.choice([-1, 1])
        ya, yb = y0 + rng.uniform(-0.12, 0.05), y1 + rng.uniform(-0.05, 0.15)
        ctrl = [np.array([math.sin(a0 + tw * t) * reach, ya + (yb - ya) * t, zc - math.cos(a0 + tw * t) * reach])
                for t in np.linspace(0, 1, 10)]
        rr = rng.uniform(*r)
        P = on_body(body, ctrl, rr * 0.35)
        root(S, P, rr * np.array([0.35, 0.85, 1.0, 0.95, 0.8, 0.35]), rng, knots=knots,
             strands=strands if rng.random() < 0.5 else strands + 1)


def tendril_tail(S, p, out, r, rng, mat="vine", length=None):
    """A loose tendril leaving the bundle at p: out from it, drooping, curling at its end, tapering to nothing."""
    out = unit(np.asarray(out, dtype=np.float64))
    L = length or rng.uniform(0.15, 0.4)
    side = unit(np.cross(out, [0, 1, 0]) + rng.normal(0, 0.3, 3)) * rng.choice([-1, 1])
    pts = []
    for s in np.linspace(0, 1, 6):
        curl = math.sin(s * math.pi * 1.4)
        pts.append(p + out * L * s * 0.5 + np.array([0, -L * 0.8 * s * s, 0]) + side * L * 0.4 * curl * s)
    S.tube(np.array(pts), r * np.array([1.0, 0.8, 0.6, 0.4, 0.2, 0.03]), 4, roll=rng.uniform(0, 3), mat=mat)


def vine_limb(m, S, rng, prof, count, seed, zc=0.0, twist=1.0, core=0.55, loose=0.22, wander=0.18, fork=0.2, burls=5,
              thick=0.14, mid=0.3, sizes=1.0, over=0.1):
    """A limb that is nothing but vines: `count` strands braided down it from joint to joint, round a thin dark core
    hidden inside. `prof`: (y, radius) from the top joint down, the bundle's outer radius there. Every strand differs:
    a few thick old trunks deep in the bundle, many thin ones over them; each with its own twist, weaving in and out;
    some wander out and loop back, fork, or leave the bundle as a loose tendril; burls where the trunks cross."""
    prof = sorted(prof, key=lambda r: r[0])
    ys = np.array([r[0] for r in prof])
    rs = np.array([r[1] for r in prof])
    R_at = lambda y: np.interp(y, ys, rs)
    y_bot, y_top = ys[0], ys[-1]
    organ(m, [(y, r * core, r * core, r * core, zc) for y, r in prof], seed, n=10, rows=10, amp=0.02, caps=(0.5, 0.5))
    trunks = []
    for i in range(count):
        x = rng.random()
        if x < thick:
            kind, r, sides, u0 = 0, rng.uniform(0.055, 0.085), 6, rng.uniform(0.4, 0.7)
        elif x < thick + mid:
            kind, r, sides, u0 = 1, rng.uniform(0.032, 0.05), 5, rng.uniform(0.6, 0.92)
        else:
            kind, r, sides, u0 = 2, rng.uniform(0.013, 0.028), 4, rng.uniform(0.78, 1.06)
        r *= sizes
        mat = "vine" if kind == 2 and rng.random() < 0.35 else "root"
        ya = y_top + rng.uniform(-0.04, over)
        yb = y_bot - rng.uniform(-0.08, over)
        tail = kind > 0 and rng.random() < loose
        t_end = rng.uniform(0.45, 0.92) if tail else 1.0
        turns = (rng.normal(0, 0.35) + rng.choice([-1, 1]) * rng.uniform(0.25, 0.85)) * twist
        arc = math.hypot(ya - yb, TAU * abs(turns) * rs.mean() * u0) * t_end
        n = int(np.clip(arc / (0.14 if kind == 0 else 0.18), 6, 18))
        t = np.linspace(0, t_end, n)
        y = ya + (yb - ya) * t
        phi = rng.uniform(0, TAU) + TAU * turns * t + smooth_noise(rng, n, 0.15, 1)[:, 0]
        d = R_at(y) * u0 * (1 + 0.2 * np.sin(TAU * rng.uniform(1.5, 3.5) * t + rng.uniform(0, TAU)))
        if kind > 0 and rng.random() < wander:
            c, w = rng.uniform(0.2, 0.75), rng.uniform(0.06, 0.12)
            d = d + rng.uniform(0.1, 0.25) * np.exp(-((t - c) / w) ** 2)
        P = np.stack([np.sin(phi) * d, y, zc - np.cos(phi) * d], 1)
        env = np.clip(np.minimum(t, t_end - t if not tail else 9) / 0.08, 0, 1)
        Rr = r * (0.35 + 0.65 * env) * (1 + 0.12 * np.sin(t * 23 + rng.uniform(0, 6)))
        S.tube(P, Rr, sides, roll=rng.uniform(0, TAU), mat=mat)
        if tail:
            outd = np.array([P[-1][0], 0.0, P[-1][2] - zc])
            tendril_tail(S, P[-1], outd + rng.normal(0, 0.3, 3), Rr[-1], rng, mat)
        if kind == 0:
            trunks.append(P)
        if kind < 2 and rng.random() < fork:
            j = rng.integers(1, max(2, n - 4))
            k = n - j
            tt = np.linspace(0, 1, k)
            sgn = rng.choice([-1, 1])
            phi2 = phi[j:] + sgn * rng.uniform(0.35, 0.8) * np.sin(np.pi * np.minimum(tt * 1.4, 1)) ** 0.7
            d2 = d[j:] * (1 + 0.15 * np.sin(np.pi * tt))
            Q = np.stack([np.sin(phi2) * d2, y[j:], zc - np.cos(phi2) * d2], 1)
            rq = r * 0.45 * (1 - 0.7 * tt)
            if rng.random() < 0.5:
                cut = max(3, int(k * rng.uniform(0.4, 0.8)))
                S.tube(Q[:cut], rq[:cut], 4, roll=rng.uniform(0, 3), mat=mat)
                tendril_tail(S, Q[cut - 1], Q[cut - 1] - np.array([0, Q[cut - 1][1], zc]), rq[cut - 1], rng, mat)
            else:
                S.tube(Q, rq, 4, roll=rng.uniform(0, 3), mat=mat)
    # Burls where the old trunks cross.
    for _ in range(burls if trunks else 0):
        P = trunks[rng.integers(len(trunks))]
        p = P[rng.integers(1, len(P) - 1)]
        outd = unit(np.array([p[0], 0.0, p[2] - zc]) + 1e-6)
        rb = rng.uniform(0.06, 0.11) * sizes
        blob(m, p + outd * rb * 0.3, (rb * 0.8, rb * 1.3, rb), seed + 50 + _, axes=fibre_basis(outd), amp=0.02, mat="root",
             nt=4, nphi=7, lumps=8)


def wrap(S, body, rng, count, y0, y1, avoid=None, thick=0.3, span=(1.5, 3.5), turns_y=(-0.6, 0.6)):
    """Vines wound over a body (a Body): arcs round it at random heights and slants, mostly thin, some old trunks;
    `avoid(p)` true where they must not pass (they stop there)."""
    for _ in range(count):
        a0 = rng.uniform(0, TAU)
        sp = rng.uniform(*span) * rng.choice([-1, 1])
        ya = rng.uniform(y1, y0)
        yb = ya + rng.uniform(*turns_y)
        big = rng.random() < thick
        r = rng.uniform(0.035, 0.06) if big else rng.uniform(0.014, 0.028)
        pts = []
        for t in np.linspace(0, 1, 14):
            a = a0 + sp * t
            p = body.project(np.array([math.sin(a) * 2.0, ya + (yb - ya) * t, -math.cos(a) * 2.0]), r * 0.7)
            if avoid is not None and avoid(p):
                if len(pts) >= 4:
                    break
                pts = []
                continue
            pts.append(p)
        if len(pts) < 4:
            continue
        P = np.array(pts)
        if big:
            root(S, P, r * np.array([0.4, 1.0, 1.0, 0.4]), rng, knots=0.8, wiggle=0.15)
        else:
            S.tube(resample(smooth_path(P, 2), max(5, len(P)))[0], r * np.array([0.3] + [1.0] * (max(5, len(P)) - 2) + [0.3]),
                   4, roll=rng.uniform(0, 3), mat="vine" if rng.random() < 0.4 else "root")


def bolt(m, p, n, r=0.09):
    """A machine bolt showing through the growth: a flanged head with a ring of smaller bolts."""
    n = unit(np.asarray(n, dtype=np.float64))
    lathe(m, np.asarray(p, dtype=np.float64) - n * 0.05, n, [(0, r * 1.25), (0.06, r * 1.25), (0.06, r * 0.8), (0.1, r * 0.8)],
          ["frame", "frame", "frame"], 12, cap_tags={"boltcircle": (r * 0.5, 6)})


# MARK: plate helpers (for the machine in the chest)

def border_points(f, poly, inset, lift, step=0.085):
    """Points `inset` in from each side of a convex outline laid on a surface: rows of rivets."""
    P = offset_convex(poly, -inset)
    pts = []
    for i in range(len(P)):
        a, b = np.asarray(P[i]), np.asarray(P[(i + 1) % len(P)])
        L = np.linalg.norm(b - a)
        k = max(1, int(L / step))
        for j in range(k):
            u, v = a + (b - a) * j / k
            p, n = f(u, v)
            pts.append(p + n * lift)
    return np.array(pts)


def rsheet(m, f, poly, lift, thick, mat="paint", nu=6, nv=6, inset=0.04, step=0.085, cuts=None):
    """A riveted plate laid on a surface."""
    tags = {"rivets": border_points(f, poly, inset, lift, step)}
    if cuts:
        tags["cuts"] = cuts
    sheet(m, f, poly, lift, thick, mat, nu, nv, tags=tags)


def rplate(m, G, thick, mat, inside, rows=True, step=0.085, inset=0.035):
    """`bs.plate` with rivets along its long borders."""
    G = np.asarray(G, dtype=np.float64)
    pts = []
    if rows:
        N = np.cross(np.gradient(G, axis=0), np.gradient(G, axis=1))
        if np.einsum("ijk,ijk->", N, G - np.asarray(inside)) < 0:
            N = -N
        N /= np.maximum(np.linalg.norm(N, axis=2, keepdims=True), 1e-12)
        for line, toward in ((G[0], G[1]), (G[-1], G[-2])):
            seg = np.linalg.norm(np.diff(line, axis=0), axis=1)
            s = np.concatenate([[0.0], np.cumsum(seg)])
            for d in np.arange(inset, s[-1] - inset * 0.5, step):
                i = min(np.searchsorted(s, d), len(line) - 1)
                p = line[i]
                q = toward[i]
                pts.append(p + unit(q - p) * inset)
    plate(m, G, thick, mat, inside, tags={"rivets": np.array(pts) if pts else None})


def smooth_grid(m, G, mat, out, tags=None):
    """One smooth chart over a grid of points, its normals turned toward `out` (a vector, or a grid of them)."""
    G = np.asarray(G, dtype=np.float64)
    N = np.cross(np.gradient(G, axis=0), np.gradient(G, axis=1))
    O = np.broadcast_to(np.asarray(out, dtype=np.float64), G.shape)
    if np.einsum("ijk,ijk->", N, O) < 0:
        N = -N
    N = bs.fill_normals(N, G)
    loc = bs.grid_loc(G)
    na, nb = G.shape[:2]
    m.add(mat, G.reshape(-1, 3), N.reshape(-1, 3), loc.reshape(-1, 2), bs.grid_tris(na, nb), [], "band", tg(tags))


# MARK: the parts

PEL = [(-0.46, 0.42, 0.36, 0.34, 0.0), (-0.28, 0.6, 0.48, 0.44, 0.0), (-0.05, 0.68, 0.54, 0.5, 0.0),
       (0.2, 0.66, 0.52, 0.48, 0.0), (0.42, 0.58, 0.46, 0.44, 0.0), (0.6, 0.52, 0.42, 0.4, 0.0)]


def pelvis():
    m = Mesh()
    S = Strands()
    rng = vrng(101)
    # A heavy knot of flesh at the hips, a burl of root over each hip joint, roots wound round it all.
    organ(m, PEL, 11, e=2.3, n=20, amp=0.06, caps=(0.6, 0.0))
    for s in (-1, 1):
        knot(m, S, rng, (s * 0.64, -0.02, 0.0), (0.3, 0.32, 0.33), 12 + s, (s, -0.2, 0), axes=((s, 0, 0), (0, 1, 0), (0, 0, -1)),
             roots=4, fibre=(0, 1, 0.3))
    body = Body().shell(PEL, 2.3, 0.0)
    for s in (-1, 1):
        body.ell((s * 0.64, -0.02, 0), (0.3, 0.32, 0.33))
    sinews(S, body, rng, 0.55, -0.4, 7, r=(0.05, 0.08), twist=2.0, reach=1.0)
    wrap(S, body, rng, 12, 0.5, -0.4)
    # Vines hanging over the hips, from the belt.
    hang = Body().shell([(r[0], r[1], r[2], r[3], 0.0) for r in PEL], 2.3, 0.1)
    for s in (-1, 1):
        hang.ell((s * 0.7, -0.05, 0), (0.36, 0.4, 0.42))
    roots = []
    for _ in range(12):
        a = rng.uniform(0.6, 5.7)
        roots.append(hang.project(np.array([math.sin(a) * 0.9, rng.uniform(0.15, 0.35), -math.cos(a) * 0.8]), 0.0))
    grow_mane(S, hang, roots, rng, -0.9, kinds_for(len(roots), rng, 0.25, 0.04), lengths=(0.3, 0.8))
    S.flush(m)
    return m, {"hipL": [-HIP_HALF, 0, 0], "hipR": [HIP_HALF, 0, 0], "waist": [0, WAIST, 0]}


# The machine in the chest: a small robot's head and shoulders, sunk to the collar in the growth, its two red eyes
# the creature's. Its head:
RB_C = np.array([0.0, 2.1, -0.4])
RB_R = np.array([0.36, 0.3, 0.29])
EYE_Z = -0.6959          # the eyes stay where the dome head had them (the game's eyeL / eyeR)
# The hood: a hump of flesh and root over the robot's head, the top of the creature.
HOOD_C = np.array([0.0, 2.36, -0.08])
HOOD_R = np.array([0.62, 0.25, 0.52])
TORSO_FLESH = [(-0.2, 0.56, 0.44, 0.4, 0.0)] + TORSO[:-2] + [(2.26, 0.6, 0.28, 0.5, 0.09)]   # its crown left to the nest


def torso_body(grow=0.04):
    b = Body().shell(TORSO, TORSO_E[0], grow + 0.04)
    b.ell(HOOD_C, HOOD_R + grow)
    b.ell(RB_C, RB_R + 0.04)
    b.ell((0, 1.66, -0.52), (0.42, 0.22, 0.2))
    for s in (-1, 1):
        b.ell((s * 1.25, 1.72, 0.12), (0.34 + grow, 0.34 + grow, 0.34 + grow))   # the shoulder knots
        b.ell((s * 1.72, 1.75, 0.15), (0.6, 0.62, 0.62))     # the upper arms' burls, roughly
        b.cap((s * 1.65, 1.5, 0.15), (s * 1.7, 0.2, 0.05), 0.4)  # and the upper arms hanging
        b.ell((s * EYE_DX, 2.1, -0.66), (0.15, 0.15, 0.14))   # keep the eyes clear
    return b


def eye_spot(s):
    """Where an eye's lens sits (the game's eye point), and which way it looks: ahead, splayed a little."""
    return np.array([s * EYE_DX, 2.1, EYE_Z]), unit(np.array([s * 0.22, 0.0, -1.0]))


def robot_surface(u, v, grow=0.0):
    """The robot head's front at x = u, y = v: the point and its normal."""
    R = RB_R + grow
    q = max(1e-4, 1 - (u / R[0]) ** 2 - ((v - RB_C[1]) / R[1]) ** 2)
    p = RB_C + np.array([u, v - RB_C[1], -R[2] * math.sqrt(q)])
    return p, unit((p - RB_C) / R ** 2)


def chest_robot(m, S, rng):
    """The pilot: a small robot's head and shoulders lodged in the upper chest, half swallowed by the growth; cables
    and vines grown into it; its two red eyes the creature's."""
    axes = HEAD_AXES
    # Its head is the cab (`cab_fixed`): a shell with the face cut out for the hatch, lined inside.
    cab_fixed(m)
    # A riveted brow band, the visor round the eyes, a cheek plate down each side, a grille for a mouth.
    band = [ellipsoid(RB_C, axes, RB_R + 0.022, np.full(15, t), np.linspace(math.pi / 2 - 1.35, math.pi / 2 + 1.35, 15))
            for t in (0.98, 1.2)]
    rplate(m, np.array(band), 0.03, "frame", RB_C, step=0.06)
    # (The visor, the goggle eyes and the grille are on the hatch: `hatch`.)
    for s in (-1, 1):
        lathe(m, RB_C + np.array([s * 0.31, -0.03, 0.04]), (s, 0, 0),
              [(0, 0.14), (0.06, 0.14), (0.06, 0.1), (0.09, 0.1)], "frame", 14, cap_tags={"boltcircle": (0.06, 6)})
    # A broken antenna out of the left side of its head.
    cylinder(m, RB_C + (-0.3, 0.08, 0.02), RB_C + (-0.5, 0.3, 0.1), 0.018, "chrome", 6)
    cylinder(m, RB_C + (-0.5, 0.3, 0.1), RB_C + (-0.55, 0.42, 0.22), 0.012, "chrome", 6)
    # Its shoulders and the top of its chest, all but buried (the footwell goes down into the chest, where its neck was).
    box(m, -0.36, 0.36, 1.48, 1.8, -0.7, -0.34, "paint", bevel=0.045, tags={"cuts": [((0, 1.64, -0.6), (0, 1, 0))]})
    for s in (-1, 1):
        Tq, Pq = np.meshgrid(np.linspace(0, 1.75, 6), np.linspace(-math.pi, math.pi, 15), indexing="ij")
        c = np.array([s * 0.44, 1.76, -0.48])
        Gq = ellipsoid(c, ((s * 0.4, 1, 0), (s, -0.4, 0), (0, 0, -1)), (0.17, 0.2, 0.21), Tq, Pq)
        rplate(m, Gq, 0.03, "paint", c, rows=False)
    # Dim red glints: a status lamp each side of its chest, and the seam under the visor.
    for x in (-0.22, 0.22):
        light(m, (x - 0.05, 1.71, -0.7), (x + 0.05, 1.71, -0.7), 0.014, (0, 0, -1), "ember")
    light(m, (-0.08, 1.58, -0.7), (0.08, 1.58, -0.7), 0.01, (0, 0, -1), "ember")
    # Cables out of it into the flesh: from behind its ears down into the chest, from its chest into the belly.
    for s in (-1, 1):
        ba.hose(m, RB_C + (s * 0.3, -0.12, 0.1), (s * 0.62, 1.92, -0.3), (s * 0.78, 1.7, -0.42), (s * 0.78, 1.48, -0.5), 0.032, 5)
        ba.hose(m, (s * 0.2, 1.5, -0.62), (s * 0.24, 1.36, -0.72), (s * 0.3, 1.24, -0.74), (s * 0.34, 1.1, -0.72), 0.028, 4)


# MARK: the cab (Docs/COCKPIT-ENTRY.md, THE SEEKER)
#
# The robot's head is the cab. Its face, from the brow band down to the chin, is a hatch hinged at the chin, along the
# front of the collar its head sits on: it drops forward like a jaw, 90 degrees, and lies level, its inside a step. Two
# rams inside the head, one each side of the pilot, drive it and hold it; two bolts in its top rail shoot up into
# keepers behind the brow band to lock it. The pilot sits low in the head, legs down a footwell into the robot's chest,
# eyes just behind a curved window between the two goggles.
HEAD_AXES = ((0, 1, 0), (1, 0, 0), (0, 0, -1))
SHELL = 0.035                 # the head's shell, and the hatch's
HT0, HT1 = 1.2, 2.3           # the hatch from the brow band's lower edge (T from the head's top) down to the chin
HP = 1.05                     # its sides, round from the front either way (P, about the head's up axis)
WT0, WT1, WP = 1.25, 1.704, 0.42  # the window in it (its foot just over the instrument dash inside)
SEAT_DZ = -0.12               # the seat, its consoles and controls: this far forward of where they were first, the eye near the glass
TREAD_T = 1.96                # the rubber tread inside the chin, from here down: the step
HINGE_S = np.array([0.0, 1.85, -0.645])    # the hatch's hinge pin, along X, at the front of the collar
SEAT_EYE = np.array(EYE)                 # the pilot's eyes, seated
RAM_BASE = np.array([0.18, 2.0, -0.32])   # each ram's clevis on the head's inside wall (x mirrored)
RAM_LUG = np.array([0.16, 1.93, -0.0])    # each ram's lug on the hatch: x, y as shut; z on its inner face (set below)
LATCH_P = 0.55                # the two latch bolts in the top rail, round from the front
HATCH_OPEN = math.pi / 2
FRONT = math.pi / 2           # P of the head's front


def head_pt(T, P, grow=0.0):
    return ellipsoid(RB_C, HEAD_AXES, RB_R + grow, np.asarray(T, dtype=np.float64), np.asarray(P, dtype=np.float64))


def head_grid(t0, t1, p0, p1, nt, np_, grow=0.0):
    T, P = np.meshgrid(np.linspace(t0, t1, nt), np.linspace(p0, p1, np_), indexing="ij")
    return head_pt(T, P, grow)


# The hatch's outline narrows at the chin: below JAW_T its sides come in from HP to JAW_P at its foot, so that nothing of
# it lies far behind the hinge line (those parts would swing up into the cab, through the pilot's consoles, as it
# opens). The fixed shell fills the corners either side.
JAW_T, JAW_P = 1.96, 0.62


def jaw_half(T):
    """How far round from the front the hatch reaches at T (its half-width, in P)."""
    u = np.clip((np.asarray(T, dtype=np.float64) - JAW_T) / (HT1 - JAW_T), 0, 1)
    return HP + (JAW_P - HP) * u * u * (3 - 2 * u)


def jaw_grid(t0, t1, side, nt, np_, grow=0.0, inner=True):
    """The chin's grid: the hatch's own (side 0, from one edge to the other), or a corner the fixed shell fills
    (side -1 or 1: from the hatch's edge out to HP)."""
    Ts = np.linspace(t0, t1, nt)
    rows = []
    for T in Ts:
        h = float(jaw_half(T))
        if side == 0:
            P = np.linspace(FRONT - h, FRONT + h, np_)
        else:
            a, b = sorted((FRONT + side * h, FRONT + side * HP))
            P = np.linspace(a, b, np_)
        rows.append(head_pt(np.full(np_, T), P, grow))
    return np.array(rows)


def inner_z(x, y, grow=-SHELL):
    """The head's front at (x, y), `grow` out from its outer shell (inward if negative). (The head's radii are in its
    axes' order: up 0.36, across 0.3, forward 0.29.)"""
    R = RB_R + grow
    q = max(1e-4, 1 - (x / R[1]) ** 2 - ((y - RB_C[1]) / R[0]) ** 2)
    return RB_C[2] - R[2] * math.sqrt(q)


def face_surface(u, v):
    """The head's front at x = u, y = v: the point and its outward normal."""
    p = np.array([u, v, inner_z(u, v, 0.0)])
    R = np.array([RB_R[1], RB_R[0], RB_R[2]])
    return p, unit((p - RB_C) / R ** 2)


def hatch_open_frame(angle):
    """Torso frame to where the hatch's parts are at `angle` open: about the hinge, its top going forward (rotX(-a))."""
    c, s_ = math.cos(-angle), math.sin(-angle)
    R = np.array([[1, 0, 0], [0, c, -s_], [0, s_, c]])
    M = np.eye(4)
    M[:3, :3] = R
    M[:3, 3] = HINGE_S - R @ HINGE_S
    return M


def hatch_clear(P):
    """Where nothing of the torso may hang: what the hatch sweeps opening (a quarter of a disc about the hinge, out to
    its top edge, as wide as it is), and the pilot's view out of the window, ahead and below."""
    P = np.asarray(P, dtype=np.float64)
    d = P - HINGE_S
    r = np.hypot(d[:, 1], d[:, 2])
    swing = (np.abs(d[:, 0]) < 0.36) & (r < 0.48) & (d[:, 2] < 0.06) & (d[:, 1] > -0.12)
    e = P - SEAT_EYE
    ahead = -e[:, 2]
    view = (ahead > 0.05) & (np.abs(e[:, 0]) < ahead * 1.3 + 0.05) & (e[:, 1] < ahead * 1.0 + 0.04) & (e[:, 1] > -ahead * 1.2 - 0.1)
    return swing | view


def cab_fixed(m):
    """The head as it stays: its shell less the hatch's face (lined: the plates' inner faces are the cab's walls), the
    collar it sits on, the footwell down into the chest, the seat, the knuckles and pin of the hatch's hinge, the
    rams' clevises and the latches' keepers."""
    nt = 9
    # The crown, down to the brow band's lower edge; round the sides and back between the hatch's two sides.
    plate(m, head_grid(0.0, HT0, -math.pi, math.pi, nt, 49), SHELL, "paint", RB_C)
    plate(m, head_grid(HT0, HT1, FRONT + HP, FRONT - HP + 2 * math.pi, 13, 37), SHELL, "paint", RB_C)
    # (And the two corners either side of the hatch's chin, where its outline narrows.)
    for side in (-1, 1):
        plate(m, jaw_grid(JAW_T, HT1, side, 6, 5), SHELL, "paint", RB_C)
    # The collar under it: from the ring the hatch's foot closes on, down into the chest plate.
    ring = head_grid(HT1, HT1, -math.pi, math.pi, 1, 33)[0]
    rings = []
    for y, k in ((None, 1.0), (1.83, 1.04), (1.78, 1.06)):
        r = (ring - RB_C) * np.array([k, 0, k]) + RB_C
        r[:, 1] = ring[:, 1] if y is None else y
        rings.append(r)
    smooth_grid(m, np.array(rings), "frame", np.array(rings) - np.array([RB_C[0], 0, RB_C[2]]) * np.array([1, 0, 1]))
    # The footwell: from the inside of that ring down into the chest plate, square below the collar.
    inner = head_grid(HT1, HT1, -math.pi, math.pi, 1, 33, -SHELL)[0]
    ang = np.linspace(-math.pi, math.pi, 33)
    sq = np.stack([np.clip(np.cos(ang) * 1.5, -1, 1) * 0.2, np.zeros_like(ang),
                   -0.46 + np.clip(np.sin(ang) * 1.5, -1, 1) * 0.18], 1)
    well = [inner, inner * np.array([1, 0, 1]) + np.array([0, 1.8, 0])]
    for y in (1.74, 1.52):
        well.append(sq + np.array([0, y, 0]))
    W = np.array(well)
    axis = np.stack([np.zeros(W.shape[:2]), W[:, :, 1], np.full(W.shape[:2], -0.43)], -1)
    smooth_grid(m, W, "paint2", axis - W)
    bm.polygon(m, sq[:-1:4][::-1] + np.array([0, 1.52, 0]), "rubber", outward=(0, 1, 0))
    # The seat: a bucket low in the head, a headrest behind the pilot's head; a console with a stick at each hand.
    bm.box(m, -0.1, 0.1, 1.79, 1.82, -0.585, -0.48, "rubber", bevel=0.012)
    bm.obox(m, (0, 1.98, -0.385 + SEAT_DZ), ((1, 0, 0), unit((0, 1, 0.1)), unit((0, -0.1, 1))), (0.1, 0.16, 0.018), "rubber", bevel=0.012)
    bm.obox(m, (0, 2.1, -0.44 + SEAT_DZ), ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.055, 0.045, 0.018), "rubber", bevel=0.012)
    bm.box(m, -0.012, 0.012, 1.8, 2.08, -0.42 + SEAT_DZ, -0.4 + SEAT_DZ, "frame", bevel=0.004)
    # The hinge: three knuckles on brackets at the front of the collar, a chrome pin through them and the hatch's two.
    for x0, x1 in ((-0.17, -0.11), (-0.025, 0.025), (0.11, 0.17)):
        cylinder(m, HINGE_S + (x0, 0, 0), HINGE_S + (x1, 0, 0), 0.022, "frame", 12)
        foot = np.array([(x0 + x1) / 2, 1.81, inner_z((x0 + x1) / 2, 1.86, 0.0) + 0.02])
        bm.obox(m, (HINGE_S + (x0 + x1) / 2 * np.array([1, 0, 0]) + foot) / 2, ((1, 0, 0), unit(HINGE_S + [(x0 + x1) / 2, 0, 0] - foot),
                np.cross((1, 0, 0), unit(HINGE_S + [(x0 + x1) / 2, 0, 0] - foot))),
                ((x1 - x0) / 2, np.linalg.norm(HINGE_S + [(x0 + x1) / 2, 0, 0] - foot) / 2 + 0.01, 0.014), "frame", bevel=0.005)
    cylinder(m, HINGE_S + (-0.18, 0, 0), HINGE_S + (0.18, 0, 0), 0.01, "chrome", 8)
    # The rams' clevises, on the head's inside wall behind the pilot's shoulders.
    for sx in (-1, 1):
        b = RAM_BASE * np.array([sx, 1, 1])
        bm.obox(m, b + (sx * 0.03, 0, 0), ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.025, 0.035, 0.035), "frame", bevel=0.008)
        cylinder(m, b - (0.03, 0, 0), b + (0.03, 0, 0), 0.012, "chrome", 8)
    # The latches' keepers, on the inside of the shell just over the opening, behind the brow band.
    for sx in (-1, 1):
        k = head_pt(HT0 - 0.06, FRONT - sx * LATCH_P, -SHELL - 0.015)
        bm.obox(m, k, ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.03, 0.022, 0.02), "frame", bevel=0.006)


# MARK: the cab's instruments (Docs/COCKPIT-ENTRY.md, "Inside the cab" and THE SEEKER)
#
# The head is small: the pilot's eye is a hand's breadth behind the window. What they need to see rides on the hatch,
# in front of them, and goes out with it: a dash under the window (its foot raised to make room, the dash just above
# the game's HUD), and a lamp panel either side of the glass. What their hands need stays put: a console at each hip
# (the stick on the right, the throttle on the left), and overhead, in the brow, breakers, a dome lamp and the hatch's
# manual release.
# Its instruments glow the red of its eyes (and an ember orange, and a pale red for the dials): the creature's light,
# not a soldier's green.
BLOOD = np.array([1.0, 0.07, 0.04])
EMBER = np.array([1.0, 0.33, 0.07])
PALE = np.array([1.0, 0.5, 0.4])
_on, _axes_facing = bm._on, bm._axes_facing
DASH_TOP = np.array([0.0, 2.05, -0.648])
DASH_FOOT = np.array([0.0, 2.01, -0.613])
DASH_HALF_W = 0.092


def small_mfd(m, F, x, v, hw, hh, kind, ink, seed, keys=3):
    """A display in a narrow bezel, a few soft keys down each side (build_mech.py's `_mfd`, cut down to fit the head)."""
    c, R, U, N = F
    bw, d = 0.007, 0.004
    ax = (R, U, N)
    for sv in (-1, 1):
        obox(m, _on(F, x, v + sv * (hh + bw / 2), d), ax, (hw + bw, bw / 2, d), "panel", bevel=0.0015)
    for sx in (-1, 1):
        obox(m, _on(F, x + sx * (hw + bw / 2), v, d), ax, (bw / 2, hh, d), "panel", bevel=0.0015)
        for k in range(keys):
            obox(m, _on(F, x + sx * (hw + bw / 2), v - hh * 0.6 + k * hh * 1.2 / max(keys - 1, 1), 2 * d + 0.0012), ax,
                 (0.0026, 0.0024, 0.0012), "rubber", bevel=0.0007)
    obox(m, _on(F, x, v, 0.0012), ax, (hw + 0.001, hh + 0.001, 0.0012), "dark", bevel=0.0003)
    bm._glow_quad(m, F, x, v, hw, hh, 0.0028, {"kind": kind, "ink": ink, "seed": seed})


def small_dial(m, F, x, v, r, ink, seed):
    c, R, U, N = F
    at = _on(F, x, v)
    # (Open at its top: a cap there would cover the face.)
    lathe(m, at, N, [(0, r + 0.003), (0.004, r + 0.003), (0.004, r + 0.0006)], "frame", 18, ref=U, caps=False)
    ring = [at + N * 0.0025 + R * (r * math.cos(a)) + U * (r * math.sin(a)) for a in np.linspace(0, 2 * np.pi, 18, endpoint=False)]
    polygon(m, ring, "screen", N, tags={"glow": {"kind": "dial", "c": at + N * 0.0025, "r": R, "u": U, "w": r, "h": r, "ink": ink,
                                                  "seed": seed}, "bolts": False})


def small_lamp(m, F, x, v, hw, hh, ink, level=1.0):
    obox(m, _on(F, x, v, 0.0025), F[1:], (hw + 0.0018, hh + 0.0018, 0.0025), "panel", bevel=0.0008)
    bm._glow_quad(m, F, x, v, hw, hh, 0.0052, {"kind": "lamp", "ink": ink, "level": level})


def small_toggle(m, F, x, v, up=1, guard=False):
    c, R, U, N = F
    at = _on(F, x, v)
    lathe(m, at, N, [(0, 0.005), (0.003, 0.005), (0.003, 0.003), (0.005, 0.003)], "chrome", 6, ref=U)
    cylinder(m, at + N * 0.004, at + N * 0.017 + U * (0.006 * up), 0.0015, "chrome", 6)
    if guard:
        for sx in (-1, 1):
            obox(m, _on(F, x + sx * 0.008, v, 0.008), F[1:], (0.001, 0.008, 0.008), "frame", bevel=0.0006, tags={"hazard": True})


def hatch_instruments(m):
    """The dash under the window and the lamp panels either side of it, on the hatch's inside, built where they sit
    shut (in the torso's frame, before the hatch is moved to its hinge)."""
    U = unit(DASH_TOP - DASH_FOOT)
    R = np.array([1.0, 0.0, 0.0])
    N = np.cross(R, U)
    D = (DASH_TOP + DASH_FOOT) / 2
    hh = np.linalg.norm(DASH_TOP - DASH_FOOT) / 2
    F = (D, R, U, N)
    # Its body back to the shell, narrower behind, where the head curves in; a rubber lip along its top against the glass.
    obox(m, D - N * 0.008, (R, U, N), (DASH_HALF_W, hh, 0.008), "panel", bevel=0.003)
    obox(m, D - N * 0.022 - U * 0.004, (R, U, N), (DASH_HALF_W - 0.03, hh * 0.8, 0.008), "frame", bevel=0.003)
    cylinder(m, DASH_TOP + N * 0.001 + (-DASH_HALF_W, 0, 0), DASH_TOP + N * 0.001 + (DASH_HALF_W, 0, 0), 0.0035, "rubber", 8)
    # The radar in the middle; either side a dial over a row of switches, warning lamps along the top.
    small_mfd(m, F, 0.0, 0.0045, 0.03, 0.0165, "radar", BLOOD, 31)
    for sx in (-1, 1):
        small_dial(m, F, sx * 0.07, 0.003, 0.0115, PALE if sx < 0 else EMBER, 32 + sx)
        for k in range(3):
            small_toggle(m, F, sx * (0.052 + 0.014 * k), -0.018, 1 if k != 1 else -1, guard=(sx < 0 and k == 0))
    inks = [BLOOD, EMBER, BLOOD, BLOOD]
    levels = [1, 0.15, 0.6, 1]
    for sx in (-1, 1):
        for k in range(4):
            small_lamp(m, F, sx * (0.048 + 0.011 * k), 0.0195, 0.0042, 0.0026, inks[k] if sx < 0 else inks[3 - k],
                       levels[k] if sx < 0 else levels[3 - k])
    # Either side of the window, a narrow panel facing the pilot: the master caution over its lamps, a dial below.
    for sx in (-1, 1):
        y = 2.115
        T = math.acos((y - RB_C[1]) / RB_R[0])
        p = head_pt(T, FRONT - sx * 0.55, -SHELL - 0.004)
        # (Turned to a point a hand behind the pilot's eye: turned to the eye itself, so close, they'd stand edge-on.)
        Rc, Uc, Nc = _axes_facing(SEAT_EYE + np.array([0.0, 0.0, 0.12]) - p)
        P = (p, Rc, Uc, Nc)
        obox(m, p - Nc * 0.003, (Rc, Uc, Nc), (0.019, 0.045, 0.006), "panel", bevel=0.003)
        small_lamp(m, P, 0.0, 0.032, 0.009, 0.004, BLOOD, 0.25)
        for k in range(4):
            small_lamp(m, P, 0.0, 0.018 - 0.009 * k, 0.0065, 0.0024, [BLOOD, EMBER, BLOOD, BLOOD][k] if sx > 0 else
                       [BLOOD, BLOOD, EMBER, BLOOD][k], [1, 0.12, 0.7, 0.12][k] if sx > 0 else [0.7, 1, 0.12, 1][k])
        small_dial(m, P, 0.0, -0.034, 0.011, PALE if sx > 0 else EMBER, 40 + sx)
    # Its vines have grown in after it: over the ends of the dash from the window's lower corners, and down the outer
    # edge of each lamp panel, rooted in the shell.
    S = Strands()
    rng = vrng(311)
    for sx in (-1, 1):
        vine(S, [np.array([sx * 0.125, 2.062, inner_z(0.125, 2.062) + 0.004]), _on(F, sx * 0.094, 0.022, 0.012),
                 _on(F, sx * 0.09, -0.004, 0.013), _on(F, sx * 0.084, -0.024, 0.011),
                 np.array([sx * 0.07, 1.99, inner_z(0.07, 1.99) + 0.004])], 0.0065, rng, thorns=0.3, wiggle=0.3, sides=5)
        y = 2.115
        p = head_pt(math.acos((y - RB_C[1]) / RB_R[0]), FRONT - sx * 0.55, -SHELL - 0.004)
        Rc, Uc, Nc = _axes_facing(SEAT_EYE + np.array([0.0, 0.0, 0.12]) - p)
        out = Rc if np.dot(Rc, (sx, 0, 0)) > 0 else -Rc
        vine(S, [p + Uc * 0.07 + out * 0.03 - Nc * 0.004, p + Uc * 0.04 + out * 0.024 + Nc * 0.008,
                 p + out * 0.025 + Nc * 0.01, p - Uc * 0.045 + out * 0.023 + Nc * 0.007, p - Uc * 0.075 + out * 0.03 - Nc * 0.004],
             0.006, rng, thorns=0.3, wiggle=0.3, sides=5)
    S.flush(m)


def cab_controls(m):
    """A rail at each of the pilot's thighs with the stick on the right and the throttle on the left, switches and a knob
    behind each; and the panel overhead, in the brow. (The rails are low and inboard: the rams run above them, and the
    rams' lugs on the hatch sit just in front of the stick's grip, rising away from it as the hatch opens.)"""
    for sx in (-1, 1):
        bm.box(m, sx * 0.1, sx * 0.135, 1.80, 1.845, -0.53, -0.39, "panel", bevel=0.006)
        top = (np.array([sx * 0.1175, 1.845, -0.44]), np.array([1.0, 0.0, 0.0]), np.array([0.0, 0.0, -1.0]), np.array([0.0, 1.0, 0.0]))
        for k in range(3):
            small_toggle(m, top, 0.0, -0.03 + k * 0.016, 1 if k % 2 else -1)
        bm._knob(m, top, 0.0, -0.043, 0.007)
    # The stick, on the right: a rubber boot, the shaft and a grip a hand high (about 12 cm), hat, button and trigger.
    base = np.array([0.11, 1.845, -0.505])
    lathe(m, base, (0, 1, 0), [(0, 0.016), (0.006, 0.015), (0.011, 0.011), (0.015, 0.008), (0.017, 0.006)], "rubber", 12)
    tip = base + np.array([0.0, 0.034, -0.005])
    cylinder(m, base + (0, 0.012, 0), tip, 0.0045, "chrome", 8)
    gax = unit(np.array([0.0, 1.0, -0.15]))
    fwd = np.cross((1, 0, 0), gax)
    grip = tip + gax * 0.02
    obox(m, grip, ((1, 0, 0), gax, fwd), (0.009, 0.02, 0.0105), "root", bevel=0.0065)
    lathe(m, grip + gax * 0.02 - fwd * 0.003, gax, [(0, 0.0038), (0.0038, 0.0038), (0.0056, 0.0024)], "frame", 8)
    obox(m, grip - fwd * 0.0115 + gax * 0.005, ((1, 0, 0), gax, fwd), (0.0042, 0.0065, 0.0028), "frame", bevel=0.0014)
    cylinder(m, grip + gax * 0.011 + np.array([-0.009, 0, 0]), grip + gax * 0.011 + np.array([-0.012, 0, 0]), 0.0026, "red", 8)
    # The throttle, on the left: a slotted quadrant and two levers with T-handles.
    for dx in (-0.008, 0.008):
        bm.box(m, -0.1175 + dx - 0.004, -0.1175 + dx + 0.004, 1.845, 1.853, -0.53, -0.465, "frame", bevel=0.002)
    for x, z in ((-0.1215, -0.505), (-0.1135, -0.495)):
        a = np.array([x, 1.847, z])
        b = a + np.array([0.0, 0.036, -0.012])
        cylinder(m, a, b, 0.003, "chrome", 8)
        cylinder(m, b + np.array([-0.007, 0, 0]), b + np.array([0.007, 0, 0]), 0.0045, "horn", 10)
    S = Strands()
    rng = vrng(312)
    for sx in (-1, 1):
        vine(S, [np.array([sx * 0.2, 1.87, -0.38]), np.array([sx * 0.16, 1.85, -0.41]), np.array([sx * 0.137, 1.835, -0.45]),
                 np.array([sx * 0.138, 1.825, -0.48]), np.array([sx * 0.132, 1.805, -0.52])], 0.007, rng, thorns=0.3, wiggle=0.3, sides=5)
    S.flush(m)
    # Overhead, in the brow between the latches' keepers: breakers, the dome lamp, and the hatch's manual release (it
    # bleeds the rams and draws the bolts; the hatch falls open on its own weight).
    T = 0.98
    c = head_pt(T, FRONT, -SHELL - 0.016)
    Ro, Uo, No = _axes_facing(SEAT_EYE - c)
    over = (c, Ro, Uo, No)
    obox(m, c - No * 0.004, (Ro, Uo, No), (0.07, 0.034, 0.006), "panel", bevel=0.003)
    for j in range(2):
        for i in range(6):
            at = _on(over, -0.05 + i * 0.02, -0.022 + j * 0.015)
            cylinder(m, at, at + No * 0.007, 0.0042, "dark", 8)
            cylinder(m, at + No * 0.007, at + No * 0.0095, 0.0055, "rubber", 8)
    lathe(m, _on(over, -0.045, 0.017), No, [(0, 0.012), (0.003, 0.012), (0.003, 0.0095)], "frame", 14, ref=Uo)
    ring = [_on(over, -0.045 + 0.0095 * math.cos(a), 0.017 + 0.0095 * math.sin(a), 0.0025) for a in np.linspace(0, 2 * np.pi, 14, endpoint=False)]
    polygon(m, ring, "screen", No, tags={"glow": {"kind": "lamp", "c": _on(over, -0.045, 0.017, 0.0025), "r": Ro, "u": Uo, "w": 0.0095,
                                                   "h": 0.0095, "ink": EMBER, "level": 0.45}, "bolts": False})
    h = _on(over, 0.03, 0.018, 0.0)
    for sx in (-1, 1):
        cylinder(m, h + Ro * (sx * 0.018), h + Ro * (sx * 0.018) + No * 0.016, 0.0028, "chrome", 6)
    obox(m, h + No * 0.016, (Ro, Uo, No), (0.024, 0.005, 0.004), "red", bevel=0.002, tags={"hazard": True})
    bm._label(m, over, 0.03, 0.004, "HATCH", 0.0045)
    # Its vines in here too: down the back wall over each console's outer edge to the floor (above), and along the
    # overhead.
    S = Strands()
    rng = vrng(313)
    vine(S, [head_pt(0.6, FRONT + 0.4, -SHELL - 0.004), _on(over, 0.078, 0.03, 0.004), _on(over, 0.08, -0.01, 0.006),
             _on(over, 0.076, -0.036, 0.004), head_pt(1.06, FRONT - 0.2, -SHELL - 0.006)], 0.006, rng, thorns=0.2, wiggle=0.3, sides=5)
    S.flush(m)


def hatch_dash():
    """The instruments on the hatch's inside (their own part, for a finer atlas than the hatch's), turning with it."""
    m = Mesh()
    hatch_instruments(m)
    return bm.shift(m, HINGE_S), {}


def cab():
    """The controls that stay in the cab (their own part, for a finer atlas than the torso's)."""
    m = Mesh()
    cab_controls(m)
    return m, {}


def hatch():
    """The face, the hatch: built where it sits shut, in the torso's frame, then moved to turn about its hinge. Its
    shell (the head's own curve, from the brow band to the chin), a window between the goggle eyes, the visor plates
    round it, the grille, the rubber tread inside its chin, the rams' lugs, the latch bolts and its two knuckles."""
    m = Mesh()
    nt, np_ = 5, 9
    # The shell round the window: above it, below it, and either side.
    plate(m, head_grid(HT0, WT0, FRONT - HP, FRONT + HP, 3, 17), SHELL, "paint", RB_C)
    plate(m, head_grid(WT1, JAW_T, FRONT - HP, FRONT + HP, 4, 17), SHELL, "paint", RB_C)
    plate(m, jaw_grid(JAW_T, HT1, 0, 6, 17), SHELL, "paint", RB_C)
    plate(m, head_grid(WT0, WT1, FRONT + WP, FRONT + HP, nt, np_), SHELL, "paint", RB_C)
    plate(m, head_grid(WT0, WT1, FRONT - HP, FRONT - WP, nt, np_), SHELL, "paint", RB_C)
    # The visor: gunmetal plates either side of the window, out to the goggles and past them; a frame round the glass.
    for sg in (-1, 1):
        a, b = sorted((FRONT + sg * (WP + 0.04), FRONT + sg * (HP - 0.03)))
        plate(m, head_grid(1.24, 1.96, a, b, 6, 8, 0.012), 0.022, "gunmetal", RB_C)
    # (And under the window, over the dash inside, down to the grille: the visor goes on across.)
    plate(m, head_grid(WT1 + 0.05, 1.96, FRONT - WP - 0.04, FRONT + WP + 0.04, 3, 8, 0.012), 0.022, "gunmetal", RB_C)
    for t0, t1, p0, p1 in ((WT0 - 0.05, WT0, -WP - 0.04, WP + 0.04), (WT1, WT1 + 0.05, -WP - 0.04, WP + 0.04),
                           (WT0, WT1, WP, WP + 0.04), (WT0, WT1, -WP - 0.04, -WP)):
        plate(m, head_grid(t0, t1, FRONT + p0, FRONT + p1, 4, 6, 0.01), 0.028, "frame", RB_C)
    # The goggle eyes, standing out of the visor plates, their red lenses: the creature's eyes, which go down with it.
    for sg in (-1, 1):
        p, n = eye_spot(sg)
        # (A shallow socket: deep, it stood inside the cab either side of the pilot's face; and a little smaller than
        # the dome head's, so that from the seat they are out to the sides, past the window's edge.)
        g = GOGGLE
        lathe(m, p - n * 0.065, n, [(0, 0.118 * g), (0.035, 0.118 * g), (0.035, 0.098 * g), (0.015, 0.092 * g)],
              ["frame", "frame", "dark"], 14, caps=False)
        lathe(m, p - n * 0.05, n, [(0, 0.092 * g), (0.025, 0.088 * g), (0.04, 0.068 * g), (0.048, 0.04 * g), (0.052, 0.0)], "eye", 14,
              caps=False, tags={"glow_core": True})
    # The grille, a mouth under the window.
    # (Thin enough to stay within the shell: thicker, its back stood into the cab and swept the stick opening.)
    rsheet(m, face_surface, [(-0.12, 1.89), (0.12, 1.89), (0.16, 1.965), (-0.16, 1.965)], 0.012, 0.016, "paint", nu=6, nv=3,
           inset=0.02, step=0.06)
    for x in np.linspace(-0.1, 0.1, 5):
        pa, na = face_surface(x, 1.905)
        pb, nb = face_surface(x, 1.95)
        light(m, pa + na * 0.034, pb + nb * 0.034, 0.016, (na + nb) / 2, "dark")
    # Inside the chin: a rubber tread, the step it becomes lying open.
    G = head_grid(TREAD_T, HT1 - 0.03, FRONT - 0.55, FRONT + 0.55, 4, 9, -SHELL - 0.01)
    plate(m, G, 0.01, "rubber", RB_C + np.array([0, 0, -3.0]))
    # The rams' lugs on its inner face, a web to the shell behind each.
    lugs = {}
    for sx, name in ((1, "lugR"), (-1, "lugL")):
        lug = np.array([sx * RAM_LUG[0], RAM_LUG[1], inner_z(RAM_LUG[0], RAM_LUG[1]) + 0.035])
        bm.obox(m, lug, ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.03, 0.025, 0.035), "frame", bevel=0.008)
        lugs[name] = bm.r3(lug - HINGE_S)
    # The latch bolts' guides in its top rail, inside (the bolts are `latch_bolt`: each slides up out of its guide into a
    # keeper behind the brow band).
    bolts = {}
    for sx, name in ((1, "boltR"), (-1, "boltL")):
        b = head_pt(HT0 + 0.05, FRONT - sx * LATCH_P, -SHELL - 0.015)
        bm.obox(m, b + (0, -0.03, 0.01), ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.03, 0.02, 0.012), "frame", bevel=0.005)
        bolts[name] = bm.r3(b + (0, -0.035, 0) - HINGE_S)
    # Its two knuckles on the pin, between the collar's three, each on an arm up to its foot.
    for x0, x1 in ((-0.1, -0.035), (0.035, 0.1)):
        xm = (x0 + x1) / 2
        cylinder(m, HINGE_S + (x0, 0, 0), HINGE_S + (x1, 0, 0), 0.022, "frame", 12)
        top = np.array([xm, 1.9, inner_z(xm, 1.9, -SHELL * 0.5)])
        d = top - (HINGE_S + (xm, 0, 0))
        bm.obox(m, HINGE_S + (xm, 0, 0) + d / 2, ((1, 0, 0), unit(d), np.cross((1, 0, 0), unit(d))),
                ((x1 - x0) / 2, np.linalg.norm(d) / 2 + 0.012, 0.014), "frame", bevel=0.005)
    bm.shift(m, HINGE_S)
    eyes = {}
    for sg, side in ((-1, "L"), (1, "R")):
        p, _ = eye_spot(sg)
        eyes["eye" + side] = bm.r3(p - HINGE_S)
    return m, dict(lugs, **eyes, **bolts)


def hatch_glass():
    """The window's glass by itself, the head's curve: its pilot looks through it, so for them it is not drawn."""
    m = Mesh()
    plate(m, head_grid(WT0 - 0.01, WT1 + 0.01, FRONT - WP - 0.01, FRONT + WP + 0.01, 5, 7, -0.012), 0.014, "glass", RB_C)
    bm.shift(m, HINGE_S)
    return m, {}


def latch_bolt():
    """A latch bolt, drawn back into its guide (the origin its foot); it slides up LATCH_THROW to lock."""
    m = Mesh()
    bm.obox(m, (0, 0.035, 0), ((1, 0, 0), (0, 1, 0), (0, 0, 1)), (0.02, 0.035, 0.012), "chrome", bevel=0.005)
    return m, {}


LATCH_THROW = 0.04


def ram_body():
    """A hatch ram's sleeve, from the eye it turns on at its clevis (the origin) out along -Z."""
    m = Mesh()
    cylinder(m, (-0.028, 0, 0), (0.028, 0, 0), 0.02, "frame", 12)
    lathe(m, (0, 0, -0.015), (0, 0, -1), [(0, 0.016), (0.015, 0.024), (0.2, 0.024), (0.2, 0.029), (0.225, 0.029),
                                         (0.225, 0.016)], "frame", 14)
    cylinder(m, (0, 0.024, -0.04), (0, 0.024, -0.18), 0.006, "rubber", 6)
    return m, {"end": [0, 0, -0.225]}


def ram_rod():
    """A hatch ram's rod, from its eye on the hatch's lug (the origin) out along -Z, into the sleeve."""
    m = Mesh()
    cylinder(m, (-0.022, 0, 0), (0.022, 0, 0), 0.016, "frame", 12)
    lathe(m, (0, 0, -0.012), (0, 0, -1), [(0, 0.012), (0.24, 0.012)], "chrome", 12)
    return m, {"end": [0, 0, -0.24]}


def torso():
    m = Mesh()
    S = Strands()
    rng = vrng(202)
    # The body: a hunched mass of dark flesh, the hood over the machine at its top, knots at the shoulders.
    organ(m, TORSO_FLESH, 21, e=TORSO_E[0], n=30, amp=0.09, caps=(0.4, 0.5))
    # Over the machine's head no dome but a nest: uneven burls crowded behind and above it, roots looped round it.
    gnarl(m, S, rng, (-0.22, 2.34, 0.02), 0.42, 25, (-0.3, 1, 0.3), count=2, roots=2)
    gnarl(m, S, rng, (0.28, 2.28, -0.08), 0.36, 29, (0.4, 1, 0.1), count=2, roots=2)
    gnarl(m, S, rng, (0.05, 2.2, 0.32), 0.38, 33, (0, 0.7, 1), count=2)
    nest = Body().shell(TORSO, TORSO_E[0], 0.0).ell(RB_C, RB_R + 0.02).ell(HOOD_C, HOOD_R * 0.85)
    for k in range(7):
        tilt = rng.uniform(-0.5, 0.5)
        lift = rng.uniform(-0.1, 0.12)
        ctrl = []
        for a in np.linspace(-1.35, 1.35, 9):
            ctrl.append(RB_C + np.array([math.sin(a) * 0.55, math.cos(a) * 0.42 + lift + tilt * math.sin(a) * 0.3,
                                         -0.1 + 0.12 * math.cos(a) + rng.uniform(-0.05, 0.05)]))
        w = rng.uniform(0.035, 0.06)
        root(S, on_body(nest, ctrl, w * 0.6, 14), w * np.array([0.4, 1.0, 1.0, 1.0, 0.4]), rng, knots=0.9, strands=1)
    for s in (-1, 1):
        gnarl(m, S, rng, (s * 1.22, 1.74, 0.12), 0.36, 23 + 7 * s, (s, 0.6, -0.1), count=3)
    chest_robot(m, S, rng)
    # Lips of flesh where the growth closes round the machine, swollen and wet.
    flesh = Body().shell(TORSO, TORSO_E[0], 0.0)
    lip = [(-0.46, 2.28, -0.5), (-0.56, 2.02, -0.48), (-0.62, 1.74, -0.52), (-0.5, 1.5, -0.62), (-0.26, 1.42, -0.7),
           (0.0, 1.4, -0.72), (0.26, 1.42, -0.7), (0.5, 1.5, -0.62), (0.62, 1.74, -0.52), (0.56, 2.02, -0.48),
           (0.46, 2.28, -0.5)]
    for k in range(2):
        P = on_body(flesh, np.asarray(lip) + rng.normal(0, 0.03, (len(lip), 3)), 0.03 + 0.03 * k, 16)
        root(S, P, rng.uniform(0.05, 0.075) * np.array([0.5, 1.0, 0.8, 1.1, 0.9, 1.0, 0.5]), rng, knots=1.2, strands=1)
    # The brow: a thick knotted root arched over the eyes along the hood's front edge; roots over the hood and down over
    # the machine's head, which they grip.
    brow = [(-0.66, 1.98, -0.4), (-0.48, 2.2, -0.58), (-0.24, 2.32, -0.69), (0.0, 2.35, -0.72), (0.24, 2.32, -0.69),
            (0.48, 2.2, -0.58), (0.66, 1.98, -0.4)]
    root(S, resample(np.array(brow), 16)[0], np.array([0.05, 0.08, 0.075, 0.085, 0.075, 0.08, 0.05]), rng, knots=1.2,
         strands=2, wiggle=0.15)
    hood = Body().ell(HOOD_C, HOOD_R).ell(RB_C, RB_R + 0.01)
    for k in range(7):
        x0 = -0.5 + k / 6 + rng.uniform(-0.05, 0.05)
        ctrl = [(x0 * 0.9, 2.3, -0.66), (x0, 2.62, -0.35), (x0 * 1.05, 2.66, 0.05), (x0 * 1.1, 2.5, 0.4)]
        root(S, on_body(hood, ctrl, 0.03, 12), rng.uniform(0.04, 0.065) * np.array([0.4, 1.0, 1.0, 0.8, 0.3]), rng)
    for s in (-1, 1):
        for k in range(2):
            ctrl = [(s * (0.2 + 0.15 * k), 2.36, -0.55), (s * (0.3 + 0.07 * k), 2.24, -0.66), (s * (0.36 + 0.02 * k), 2.0, -0.6),
                    (s * 0.42, 1.86, -0.5)]
            root(S, on_body(hood, ctrl, 0.025, 10), rng.uniform(0.022, 0.032) * np.array([0.8, 1.0, 1.0, 0.6]), rng,
                 knots=0.8, sides=5)
    # Vines across its chest plate. (Those that were round its neck would be in the footwell: grown, for the same
    # random draws after them, and dropped.)
    for k in range(2):
        z = -0.42
        pts = [(math.cos(a) * 0.18, 1.82 + 0.06 * k + 0.03 * math.sin(a * 2), z + math.sin(a) * 0.18)
               for a in np.linspace(-0.4, math.pi + 0.4, 10)]
        vine(Strands(), np.array(pts), 0.022, rng, thorns=0.3, wiggle=0.15, tip=0.5)
    for s in (-1, 1):
        vine(S, np.array([(s * 0.56, 1.82, -0.6), (s * 0.3, 1.74, -0.74), (s * 0.0, 1.62, -0.74), (-s * 0.22, 1.5, -0.73)]),
             0.024, rng, thorns=0.4, wiggle=0.2, tip=0.4)
    # Root muscle over the body: chest, belly, flanks, back, and up from the shoulders to the hood.
    shell = Body().shell(TORSO, TORSO_E[0], 0.0)
    groups = []
    for s in (-1, 1):
        groups += [
            (2, 0.085, [(s * 1.2, 1.78, -0.05), (s * 0.98, 1.56, -0.5), (s * 0.66, 1.32, -0.7), (s * 0.28, 1.18, -0.78)]),
            (2, 0.075, [(s * 0.6, 1.36, -0.75), (s * 0.5, 0.85, -0.85), (s * 0.36, 0.1, -0.55)]),
            (2, 0.08, [(s * 1.15, 1.4, -0.15), (s * 0.95, 0.8, -0.55), (s * 0.5, 0.05, -0.5)]),
            (1, 0.075, [(s * 0.95, 2.0, 0.5), (s * 1.1, 1.3, 0.6), (s * 0.65, 0.2, 0.5)]),
            (1, 0.07, [(s * 0.3, 2.25, 0.5), (s * 0.4, 1.3, 0.85), (s * 0.22, 0.1, 0.5)]),
            (1, 0.075, [(s * 0.3, 2.45, 0.15), (s * 0.8, 2.15, 0.25), (s * 1.25, 1.85, 0.15)]),
                        (2, 0.065, [(s * 1.05, 0.95, -0.4), (s * 0.55, 0.68, -0.85), (-s * 0.15, 0.5, -0.85)]),
        ]
    for count, r, ctrl in groups:
        for k in range(count):
            jit = np.asarray(ctrl) + rng.normal(0, 0.06, (len(ctrl), 3)) * np.array([1, 0.5, 1])
            rr = r * rng.uniform(0.8, 1.15)
            P = on_body(shell, jit, rr * 0.3, 14)
            root(S, P, rr * np.array([0.35, 0.85, 1.0, 1.0, 0.85, 0.35]), rng, knots=0.7, strands=1)
    # Vines wound all over it, old trunks and thin new growth, everywhere but across the machine's face.
    wrap(S, shell, rng, 20, 2.2, 0.0, avoid=lambda p: abs(p[0]) < 0.66 and p[1] > 1.34 and p[2] < -0.2)
    # The mane: strands from the hood's crown, sides and back, the hump and the shoulders, falling over the body; a few
    # locks at the sides of the machine's face, never over its eyes.
    body = torso_body()

    def gen_back(r):
        y = r.uniform(1.25, 2.4)
        a = r.uniform(-2.5, 2.5)
        hw, fr, bk, zc = spec_at(TORSO)(y)
        return np.array([math.sin(a) * hw * 1.2, y, zc + math.cos(a) * bk * 1.2])

    def gen_front(r):
        y = r.uniform(1.35, 2.0)
        a = r.choice([-1, 1]) * r.uniform(0.85, 1.8)
        hw, fr, bk, zc = spec_at(TORSO)(y)
        return np.array([math.sin(a) * hw * 1.2, y, zc - math.cos(a) * fr * 1.2])

    def gen_hood(r):
        while True:
            t = r.uniform(0.0, 1.7)
            a = r.uniform(0, TAU)
            d = np.array([math.sin(t) * math.sin(a), math.cos(t), math.sin(t) * math.cos(a)])
            if d[2] > -0.25 or abs(d[0]) > 0.75:
                return HOOD_C + d * HOOD_R * 1.25

    def gen_side(r):
        return np.array([r.choice([-1, 1]) * r.uniform(0.6, 0.72), r.uniform(2.2, 2.4), -0.42])

    flare = None
    for gen, count, lengths, ymin, vines in ((gen_hood, 16, (0.7, 1.6), -0.2, 0.1), (gen_back, 17, (0.9, 1.9), -0.3, 0.12),
                                             (gen_front, 16, (0.8, 1.6), -0.2, 0.12), (gen_side, 6, (0.5, 0.9), 1.2, 0.0)):
        roots = sample_roots(body, gen, count, rng)
        grow_mane(S, body, roots, rng, ymin, kinds_for(count, rng, vines, 0.0), flare=flare, lengths=lengths)
    # Thick ropes over the shoulders, front and back; vines wound across the belly and back, shoulder to hip.
    for s in (-1, 1):
        for z0 in (0.55,):
            root_ = body.project(np.array([s * 0.95, 2.3, z0]))
            P, _ = drape(body, root_, 1.7, 0.05, rng, ymin=-0.3, stiff=0.5)
            rope(S, P, 0.04, rng)
    for k in range(3):
        s = 1 if k % 2 else -1
        front = k < 2
        y0, y1 = rng.uniform(1.4, 1.7), rng.uniform(-0.1, 0.5)
        pts = []
        for t in np.linspace(0, 1, 16):
            y = y0 + (y1 - y0) * t
            hw, fr, bk, zc = spec_at(TORSO)(y)
            a = s * (1.4 - 2.4 * t + rng.uniform(-0.1, 0.1))
            if front:
                p = np.array([math.sin(a) * hw, y, zc - math.cos(a) * fr])
            else:
                p = np.array([math.sin(a) * hw, y, zc + math.cos(a) * bk])
            pts.append(body.project(p, 0.04))
        vine(S, smooth_path(np.array(pts)), rng.uniform(0.03, 0.045), rng, thorns=0.5, wiggle=0.3, tip=0.6)
    S.drop_inside(hatch_clear)
    S.flush(m)
    points = {"shoulderL": [-SHOULDER[0], SHOULDER[1], SHOULDER[2]], "shoulderR": list(SHOULDER), "eye": list(EYE),
              "vineFront": list(VINE_FRONT), "vineBack": list(VINE_BACK)}
    for s, side in ((-1, "L"), (1, "R")):
        p, _ = eye_spot(s)
        points["eye" + side] = [float(v) for v in p]
    return m, points


def hang(S, body, rng, y0, y1, count, ymin, lengths=(0.3, 0.9), reach=0.5):
    lengths = np.asarray(lengths)
    roots = sample_roots(body, lambda r: np.array([math.sin(a := r.uniform(0, TAU)) * reach, r.uniform(y1, y0),
                                                   math.cos(a) * reach]), count, rng)
    grow_mane(S, body, roots, rng, ymin, kinds_for(len(roots), rng, 0.3, 0.0), lengths=lengths * 0.6, widths=(0.025, 0.05))


def thigh():
    m = Mesh()
    S = Strands()
    rng = vrng(303)
    # A bundle of vines from the hip to the knee, a knot of root at the hip.
    blob(m, (0, 0.0, 0.0), (0.22, 0.26, 0.26), 32, amp=0.03, mat="root", nt=6, nphi=10)
    vine_limb(m, S, rng, [(0.08, 0.3), (-0.35, 0.42), (-0.85, 0.43), (-1.25, 0.35), (-1.62, 0.28)], 26, 31)
    gnarl(m, S, rng, (0.3, -0.7, -0.26) * np.array([rng.choice([-1, 1]), 1, 1]), 0.17, 35, (0.6, 0, -1), count=2)
    # The knee: the machine shows through, a bolt each side and a cable over the joint.
    for s in (-1, 1):
        bolt(m, (s * 0.34, -THIGH, 0.0), (s, 0, 0), 0.08)
    ba.hose(m, (0.38, -1.2, 0.12), (0.46, -1.42, 0.16), (0.44, -1.64, 0.14), (0.34, -1.82, 0.08), 0.03, 4)
    drape_body = Body().cap((0, 0, 0), (0, -1.6, 0), 0.46, 0.34)
    hang(S, drape_body, rng, -0.1, -0.5, 8, -1.5, (0.4, 1.0))
    S.flush(m)
    return m, {"knee": [0, -THIGH, 0]}


def shin():
    m = Mesh()
    S = Strands()
    rng = vrng(404)
    gnarl(m, S, rng, (0.03, 0.0, -0.12), 0.27, 42, (0.2, 0.2, -1), count=3)
    vine_limb(m, S, rng, [(0.1, 0.3), (-0.4, 0.38), (-0.9, 0.36), (-1.3, 0.3), (-1.66, 0.25)], 22, 41)
    drape_body = Body().cap((0, 0, 0), (0, -1.6, 0), 0.42, 0.3)
    hang(S, drape_body, rng, -0.15, -0.6, 6, -1.62, (0.3, 0.9))
    S.flush(m)
    return m, {"ankle": [0, -SHIN, 0]}



def foot():
    m = Mesh()
    S = Strands()
    rng = vrng(505)
    # The ankle knot, a flat swollen mass over the ground, and gnarled toes of root clawing forward; a heel root.
    blob(m, (0, 0.0, 0.0), (0.26, 0.28, 0.28), 51, amp=0.04, mat="root", nt=7, nphi=12)
    blob(m, (0, -0.16, -0.22), (0.18, 0.44, 0.56), 52, amp=0.035, nt=8, nphi=16, fibre=(0, 0, 1))
    g = -ANKLE
    for k, (x, zt, rt) in enumerate(((-0.44, -0.98, 0.1), (-0.15, -1.12, 0.115), (0.15, -1.12, 0.115), (0.44, -0.98, 0.1))):
        ctrl = [(x * 0.25, -0.02, -0.15), (x * 0.65, -0.12, -0.5), (x * 0.95, g + rt * 1.1, -0.78), (x * 1.05, g + rt * 0.9, zt + 0.12)]
        P = resample(smooth_path(resample(np.array(ctrl), 10)[0], 2), 10)[0]
        P[1:-1] += rng.normal(0, 0.025, (len(P) - 2, 3)) * np.array([1, 0.3, 1])
        root(S, P, rt * np.array([0.8, 1.15, 1.0, 0.85]), rng, knots=1.0, wiggle=0.15, strands=1)
        # Thin vines twisting round the toe.
        T_, N_, B_ = pt_frames(P)
        sarc = np.linspace(0, 1, len(P))
        for j in range(1 + (k % 2)):
            ph = rng.uniform(0, TAU) + TAU * sarc * rng.uniform(1.5, 3.0) * rng.choice([-1, 1])
            off = (np.cos(ph)[:, None] * N_ + np.sin(ph)[:, None] * B_) * rt * 1.05
            Q = P + off
            Q[:, 1] = np.maximum(Q[:, 1], g + 0.015)
            S.tube(Q, rng.uniform(0.014, 0.022) * np.sin(np.linspace(0.3, np.pi - 0.3, len(P))), 4, roll=rng.uniform(0, 3),
                   mat="vine" if j else "root")
        # The claw at its end, hooked down into the ground.
        e = P[-1]
        d = unit(P[-1] - P[-3])
        tip = np.array([e[0] + d[0] * 0.08, g + 0.012, zt - 0.06])
        mid = (e + tip) / 2 + np.array([0, 0.04, 0])
        S.tube(resample(np.array([e - d * 0.06, mid, tip]), 6)[0], rt * np.array([0.75, 0.7, 0.55, 0.38, 0.2, 0.02]), 6,
               mat="horn")
    heel = [(0, -0.06, 0.12), (0.0, -0.18, 0.34), (0.0, g + 0.075, 0.5)]
    P = resample(smooth_path(resample(np.array(heel), 8)[0], 2), 8)[0]
    root(S, P, np.array([0.1, 0.11, 0.085]), rng, knots=1.0, wiggle=0.1)
    S.tube(np.array([P[-1] - unit(P[-1] - P[-2]) * 0.04, (0.0, g + 0.05, 0.56), (0.0, g + 0.015, 0.58)]),
           np.array([0.06, 0.045, 0.01]), 6, mat="horn")
    for s in (-1, 1):
        ctrl = [(s * 0.2, -0.05, 0.0), (s * 0.48, -0.2, 0.05), (s * 0.62, g + 0.05, 0.2)]
        root(S, resample(smooth_path(resample(np.array(ctrl), 8)[0], 2), 8)[0], np.array([0.07, 0.06, 0.03]), rng, knots=0.8)
    # Vines wound over the ankle and the mass of the foot; rootlets creeping out over the ground.
    wrap(S, Body().ell((0, -0.16, -0.22), (0.44, 0.18, 0.56)).ell((0, 0.0, 0.0), (0.26, 0.28, 0.28)), rng, 8, 0.15, -0.22,
         thick=0.25, turns_y=(-0.2, 0.2))
    body = Body().ell((0, -0.15, -0.2), (0.48, 0.22, 0.62)).cap((0, 0.1, 0), (0, -0.2, 0), 0.3).floor(g)
    for k in range(8):
        a = rng.uniform(0, TAU)
        root_ = body.project(np.array([math.sin(a) * 0.3, 0.1, math.cos(a) * 0.3 - 0.05]))
        P, _ = drape(body, root_, rng.uniform(0.6, 1.2), 0.02, rng, stiff=0.7, ymin=g - 0.01,
                     flare=(np.array([0, 0, -0.1]), 0.35), jitter=0.2, step=0.04)
        if len(P) > 3:
            vine(S, P, rng.uniform(0.012, 0.024), rng, thorns=0.25, wiggle=0.4, sides=4, tip=0.1)
    S.flush(m)
    # Nothing below the sole: the model stands on it.
    for ch in m.charts:
        ch.pos[:, 1] = np.maximum(ch.pos[:, 1], g)
    return m, {"sole": [0, -ANKLE, 0]}


def upper_arm(s):
    m = Mesh()
    S = Strands()
    rng = vrng(606 if s > 0 else 607)
    # A cluster of burls for a shoulder, the arm a bundle of vines down to the elbow, a bolt there.
    c = np.array([s * 0.08, 0.04, 0.0])
    gnarl(m, S, rng, c, 0.42, 61 + 10 * s, (s, 0.8, 0), count=4)
    vine_limb(m, S, rng, [(0.38, 0.28), (0.05, 0.47), (-0.5, 0.36), (-1.0, 0.34), (-1.58, 0.27)], 25, 63 + s)
    bolt(m, (s * 0.34, -UPPER, 0.0), (s, 0, 0), 0.085)
    ba.hose(m, (-s * 0.16, -1.18, 0.32), (-s * 0.22, -1.45, 0.4), (-s * 0.18, -1.66, 0.36), (-s * 0.08, -1.82, 0.24), 0.03, 4)
    # Hair over the shoulder, lying close down the arm.
    drape_body = Body().ell(c, (0.56, 0.56, 0.56)).cap((0, -0.2, 0), (0, -1.6, 0), 0.52, 0.36)

    def gen(r):
        a = r.uniform(-2.6, 2.6)
        t = r.uniform(0.1, 1.5)
        d = np.array([s * math.sin(t) * abs(math.cos(a)) * 0.8 + s * 0.2, math.cos(t), math.sin(t) * math.sin(a)])
        return c + unit(d) * 0.9

    roots = sample_roots(drape_body, gen, 11, rng)
    grow_mane(S, drape_body, roots, rng, -1.55, kinds_for(len(roots), rng, 0.12, 0.03), lengths=(0.7, 1.5))
    S.flush(m)
    return m, {"elbow": [0, -UPPER, 0]}


def forearm_l():
    m = Mesh()
    S = Strands()
    rng = vrng(707)
    blob(m, (0, 0, 0), (0.24, 0.25, 0.25), 71, amp=0.035, mat="root", nt=6, nphi=10)
    # The fist: the bundle swells into a huge knotted club of vines over a core of root, burls on its striking end,
    # broken root stubs for knuckles.
    blob(m, (0, -1.6, 0), (0.24, 0.3, 0.3), 73, amp=0.04, mat="root", nt=6, nphi=12, lumps=3.5)
    vine_limb(m, S, rng, [(0.08, 0.25), (-0.5, 0.31), (-1.0, 0.34), (-1.3, 0.4), (-1.58, 0.44), (-1.8, 0.36), (-1.92, 0.16)],
              25, 72, twist=1.2, over=0.04, burls=6)
    club_c = np.array([0.0, -1.58, 0.0])
    for k in range(6):
        a = TAU * (k + rng.uniform(-0.25, 0.25)) / 6
        y = rng.uniform(-1.82, -1.66)
        d = unit(np.array([math.sin(a), (y - club_c[1]) * 1.6, -math.cos(a)]))
        rb = rng.uniform(0.09, 0.13)
        blob(m, club_c + d * np.array([0.36, 0.26, 0.36]), (rb, rb * 0.9, rb), 74 + k, axes=fibre_basis(d), amp=0.025,
             mat="root", nt=4, nphi=8, lumps=6)
    for k in range(5):
        a = TAU * k / 5 + rng.uniform(-0.3, 0.3)
        x, z = math.sin(a) * 0.16, -math.cos(a) * 0.16
        base = np.array([x, -1.8, z])
        tip = np.array([x * 1.5, -1.9 - rng.uniform(0, 0.03), z * 1.5]) + rng.normal(0, 0.015, 3)
        S.tube(np.array([base, (base + tip) / 2, tip]), np.array([0.075, 0.06, 0.045]), 6, roll=rng.uniform(0, 3), mat="root")
    hang(S, Body().cap((0, 0, 0), (0, -1.2, 0), 0.36, 0.42), rng, -0.1, -0.5, 6, -1.5, (0.3, 0.8))
    S.flush(m)
    return m, {"grip": [0, -GRIP_L, 0], "knuckle": [0, -KNUCKLE, 0]}


# MARK: the claws
#
# Three hooked talons of root round the wrist: each a knotted root finger ending in a horn hook, curving out and then in
# toward the wrist's axis so that the three close round what they hold. Built in the bud's frame (the wrist at the
# origin, its axis -Y) for claw 0, on the +Z side, then carried into the claw's own frame: claw = rotX(-closed) .
# T(0, 0, -R) . bud.

TALON = [(0.0, 0.42), (0.15, 0.48), (0.35, 0.5), (0.55, 0.45), (0.75, 0.33), (0.9, 0.19), (1.0, 0.08), (1.06, 0.0)]
TALON_R = [(0.0, 0.13), (0.12, 0.125), (0.42, 0.11), (0.62, 0.09), (0.78, 0.07), (0.9, 0.048), (1.06, 0.006)]
TIP_H = 1.06


def talon(n):
    """The talon's middle line in the bud's frame and its radius there (with its knuckles swollen)."""
    hs = np.linspace(0.0, TIP_H, n)
    rc = np.interp(hs, *zip(*TALON))
    R = np.interp(hs, *zip(*TALON_R))
    R = R * (1 + 0.22 * np.exp(-((hs - 0.42) / 0.05) ** 2) + 0.18 * np.exp(-((hs - 0.68) / 0.045) ** 2))
    return hs, np.stack([np.zeros(n), -hs, rc], 1), R


def to_claw(P):
    """Bud frame (wrist at the origin, axis -Y) to claw 0's own frame."""
    M = bm.rot_x(-CLAW_CLOSED) @ bm.translate(0, 0, -RING_R)
    return bm.apply(M, P)


def claw():
    m = Mesh()
    S = Strands()
    rng = np.random.default_rng(808)
    hs, C, R = talon(20)
    Cc = to_claw(C)
    root_part = hs <= 0.82
    horn_part = hs >= 0.72
    S.tube(Cc[root_part], R[root_part] * np.where(hs[root_part] > 0.74, 1.12, 1.0), 7, roll=0.3, mat="root")
    S.tube(Cc[horn_part], R[horn_part], 7, roll=0.3, mat="horn")
    # Thinner roots wound round the finger, thorns down its back, a knot of root over the hinge.
    T, N, B = pt_frames(Cc)
    s = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(Cc, axis=0), axis=1))])
    for k in range(2):
        ph = k * math.pi + TAU * s / 0.7 * (1 if k else -1)
        sel = hs <= 0.66
        off = (np.cos(ph)[:, None] * N + np.sin(ph)[:, None] * B) * (R * 0.95)[:, None]
        rr = R[sel] * 0.3 * np.sin(np.linspace(0.2, np.pi - 0.2, sel.sum())) ** 0.5
        S.tube((Cc + off)[sel], rr, 4, mat="root")
    back = to_claw(np.array([[0, 0, 1.0]]))[0] - to_claw(np.zeros((1, 3)))[0]
    for h in (0.25, 0.5, 0.62):
        i = int(np.argmin(np.abs(hs - h)))
        S.thorn(Cc[i] + back * R[i] * 0.85, -T[i], back, R[i] * 0.3, R[i] * 1.1, mat="horn")
    blob(m, (0, -0.02, 0.02), (0.15, 0.17, 0.17), 81, axes=((0, 1, 0), (1, 0, 0), (0, 0, -1)), amp=0.025, mat="root",
         nt=6, nphi=10)
    # The hinge pin, through the cuff's lugs: the machine underneath.
    cylinder(m, (-0.25, 0, 0), (0.25, 0, 0), 0.06, "chrome", 10)
    for k in range(2):
        ph = rng.uniform(-0.6, 0.6)
        pts = [C[i] + np.array([math.sin(ph + 0.4 * h) * R[i], 0, math.cos(ph + 0.4 * h) * R[i] * 1.05]) for i, h in
               enumerate(hs) if h < 0.6]
        vine(S, to_claw(np.array(pts)), rng.uniform(0.012, 0.018), rng, thorns=0.3, wiggle=0.2, sides=4, tip=0.2)
    S.flush(m)
    return m, {"tip": [float(v) for v in to_claw(np.array([[0, -TIP_H, 0]]))[0]]}


def claw_world(theta, pts_claw):
    """Claw 0's points (its own frame) in the wrist's frame at rotX(theta)."""
    M = bm.translate(0, 0, RING_R) @ bm.rot_x(theta)
    return bm.apply(M, pts_claw)


def claw_angles():
    """[open, grip, closed]: grip is where the talons just close on a boulder of BOULDER_R at the hold point."""
    hs, C, R = talon(60)
    pts = []
    for a in np.linspace(-math.pi, math.pi, 13)[:-1]:
        pts.append(C + np.stack([np.sin(a) * R, np.zeros_like(R), np.cos(a) * R], 1))
    inner = to_claw(np.concatenate(pts))
    centre = np.array([0.0, -(HOLD - WRIST), 0.0])
    lo, hi = -1.2, CLAW_CLOSED
    for _ in range(40):
        mid = (lo + hi) / 2
        d = np.linalg.norm(claw_world(mid, inner) - centre, axis=1).min()
        if d > BOULDER_R + 0.012:
            lo = mid
        else:
            hi = mid
    return [CLAW_OPEN, round(lo, 4), CLAW_CLOSED]


FORE_R = [(-0.1, 0.25, 0.26, 0.26), (-0.45, 0.3, 0.31, 0.31), (-0.8, 0.34, 0.35, 0.35), (-1.1, 0.4, 0.41, 0.41)]


def forearm_r():
    m = Mesh()
    S = Strands()
    rng = vrng(909)
    blob(m, (0, 0, 0), (0.24, 0.25, 0.25), 91, amp=0.035, mat="root", nt=6, nphi=10)
    vine_limb(m, S, rng, [(0.08, 0.25), (-0.5, 0.31), (-0.9, 0.36), (-1.06, 0.44)], 22, 92, over=0.04)
    # The metal cuff at the wrist, its three hinges: the machine the talons are bolted to.
    y = -WRIST
    lathe(m, (0, -1.04, 0), (0, -1, 0), [(0, 0.44), (0.06, 0.5), (0.24, 0.5), (0.27, 0.46), (0.27, 0.3)],
          ["frame", "paint", "frame", "frame"], 30, cap_tags={"boltcircle": (0.22, 9)})
    blob(m, (0, -1.27, 0), (0.06, 0.3, 0.3), 93, amp=0.015, nt=5, nphi=14, t_max=math.pi)
    body = Body().shell(FORE_R, 2.2, 0.0)
    for k in range(3):
        R3 = bm.rot_y(k * TAU / 3)
        hinge = bm.apply(R3, np.array([[0, y, RING_R]]))[0]
        tang = bm.apply(R3, np.array([[1.0, 0, 0]]))[0] - bm.apply(R3, np.zeros((1, 3)))[0]
        out = unit(np.array([hinge[0], 0, hinge[2]]))
        for sd in (-1, 1):
            c = hinge + tang * sd * 0.21
            obox(m, c + np.array([0, 0.04, 0]) + out * 0.02, (tang, (0, 1, 0), out), (0.035, 0.13, 0.12), "frame", bevel=0.015)
        # A tendon of root down the forearm and over the cuff to each talon.
        ctrl = bm.apply(R3, np.array([[0, -0.3, 0.4], [0, -0.6, 0.45], [0, -0.9, 0.5]]))
        P = on_body(body, ctrl, 0.03, 9)
        P = np.concatenate([P, bm.apply(R3, np.array([[0, -1.02, 0.56], [0, -1.12, 0.57], [0, -1.18, 0.52]]))])
        root(S, P, np.array([0.04, 0.07, 0.075, 0.07, 0.065, 0.05]), rng, knots=0.8, wiggle=0.1)
    for k in range(2):
        a0 = k * 2.4 + 0.5
        pts = [(math.sin(a0 + t * 1.6) * 0.53, -1.0 - 0.3 * t, -math.cos(a0 + t * 1.6) * 0.53) for t in np.linspace(0, 1, 8)]
        root(S, np.array(pts), np.array([0.02, 0.035, 0.035, 0.02]), rng, knots=0.5, wiggle=0.1, sides=5)
    hang(S, Body().cap((0, 0, 0), (0, -1.0, 0), 0.36, 0.44), rng, -0.1, -0.45, 6, -1.15, (0.4, 1.0))
    S.flush(m)
    return m, {"wrist": [0, -WRIST, 0], "hold": [0, -HOLD, 0], "ring": [0, 0, RING_R], "angles": claw_angles()}


# MARK: the curtains

def curtain(width_top, width_bot, length, path_z, count, seed, ropes=3, vines=0.15, wmin=0.05, wmax=0.1, rise_max=0.0,
            top_r=0.05):
    m = Mesh()
    S = Strands()
    rng = np.random.default_rng(seed)
    # The top: a twisted bundle across the hinge, which every strand hangs from.
    xs = np.linspace(-width_top / 2 - 0.05, width_top / 2 + 0.05, 14)
    top = np.array([(x, 0.02 * math.sin(x * 3), path_z(x, 0.0) + 0.02) for x in xs])
    rope(S, top, top_r, rng, thorns=0.2, tip=0.9, pitch=0.4)
    kinds = ["r"] * ropes + kinds_for(count - ropes, rng, vines, 0.0)
    for k, kind in enumerate(kinds):
        u = (k + rng.uniform(-0.4, 0.4)) / (count - 1) * 2 - 1 if kind != "r" else rng.uniform(-0.8, 0.8)
        u = float(np.clip(u, -1, 1))
        L = length * (rng.uniform(0.7, 1.0) if kind == "h" else rng.uniform(0.8, 1.0))
        if rng.random() < 0.12:
            L *= rng.uniform(0.5, 0.75)
        depth = rng.uniform(-0.06, 0.06)
        sway = rng.uniform(-0.15, 0.15)
        n = 14
        pts = []
        rise = rng.uniform(0.0, rise_max)
        for i in range(n):
            t = i / (n - 1) * (L + rise) / length - rise / length
            w = width_top + (width_bot - width_top) * t
            x = u * w / 2 + sway * t * t + 0.04 * math.sin(t * 7 + k) + 0.08 * u * math.sin(t * 3 + k * 0.7)
            pts.append((x, -t * length, path_z(x, max(t, 0.0)) + depth * min(1.0, max(t, 0.0) * 6)))
        P = np.array(pts)
        face = np.array([0.0, 0.0, -1.0])
        if kind == "h":
            hair(S, P, wmin * 0.45 + (wmax - wmin * 0.45) * rng.random() ** 1.6, rng, face=face, flat=rng.uniform(0.25, 0.45),
                 ymin=-length)
        elif kind == "v":
            vine(S, P, rng.uniform(0.012, 0.02), rng, thorns=0.4)
        else:
            rope(S, P, rng.uniform(0.03, 0.042), rng)
    S.flush(m)
    return m


def vines_front():
    def z(x, t):
        # Back against the belly and the hips under it (+Z), curving round the sides at the top.
        return 0.2 * (x / 1.0) ** 2 * max(0.0, 1 - t * 1.5) + 0.24 * min(1.0, t / 0.45)
    m = curtain(1.9, 2.0, 1.5, z, 24, 1001, ropes=2, wmin=0.035, wmax=0.07, rise_max=0.3, top_r=0.035)
    return m, {"bottom": [0, -2.4, 0]}


def vines_back():
    def z(x, t):
        y = -t * 2.8
        over = 0.1 * min(1.0, -y / 0.5) ** 0.7      # over the hump, down the back
        wrap = -0.4 * (x / 1.3) ** 2 * max(0.0, 1 - t / 0.25)
        tuck = -0.25 * min(1.0, max(0.0, (-y - 1.9) / 0.6))   # in under the torso, against the hips
        return over + wrap + tuck
    m = curtain(2.5, 2.7, 2.8, z, 34, 1002, ropes=3, wmin=0.04, wmax=0.08, rise_max=0.25, top_r=0.03)
    return m, {"bottom": [0, -4.4, 0]}


# MARK: the boulders

def icosphere(sub):
    t = (1 + 5 ** 0.5) / 2
    V = [(-1, t, 0), (1, t, 0), (-1, -t, 0), (1, -t, 0), (0, -1, t), (0, 1, t), (0, -1, -t), (0, 1, -t),
         (t, 0, -1), (t, 0, 1), (-t, 0, -1), (-t, 0, 1)]
    V = [unit(v) for v in V]
    F = [(0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11), (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
         (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9), (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1)]
    for _ in range(sub):
        cache = {}

        def mid(a, b):
            key = (min(a, b), max(a, b))
            if key not in cache:
                cache[key] = len(V)
                V.append(unit((V[a] + V[b]) / 2))
            return cache[key]
        F2 = []
        for a, b, c in F:
            ab, bc_, ca = mid(a, b), mid(b, c), mid(c, a)
            F2 += [(a, ab, ca), (b, bc_, ab), (c, ca, bc_), (ab, bc_, ca)]
        F = F2
    return np.array(V), np.array(F)


def faceted_mesh(m, V, F, mat_of, tags_of=None):
    """Flat-shaded triangles, grouped into charts by the way they face (six ways) and laid out by projection."""
    P = V[F]
    n = np.cross(P[:, 1] - P[:, 0], P[:, 2] - P[:, 0])
    n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-12)
    centre = V.mean(0)
    flip = np.einsum("ij,ij->i", n, P.mean(1) - centre) < 0
    n[flip] *= -1
    groups = {}
    for i in range(len(F)):
        k = int(np.argmax(np.abs(n[i])))
        key = (k, n[i, k] > 0, mat_of(i))
        groups.setdefault(key, []).append(i)
    for (k, pos_, mat), idx in groups.items():
        idx = np.array(idx)
        pts = P[idx].reshape(-1, 3)
        nr = np.repeat(n[idx], 3, 0)
        a, b = [j for j in range(3) if j != k]
        loc = np.stack([pts[:, a], pts[:, b]], 1) * (1 if pos_ else np.array([-1, 1]))
        tris = np.arange(len(pts)).reshape(-1, 3)
        m.add(mat, pts, nr, loc, tris, [], "band", tg(tags_of(i) if tags_of else None))


def rock():
    m = Mesh()
    S = Strands(texscale=1.0)
    rng = np.random.default_rng(1101)
    V, F = icosphere(3)
    V = V * np.array([0.66, 0.56, 0.6])
    FACE_Z = -0.4
    # Broken off along fracture planes; one side is the building's outer face (flat, rendered).
    planes = [((0, 0, -1), -FACE_Z)]
    for _ in range(10):
        d = unit(rng.normal(0, 1, 3))
        if d[2] < -0.6:
            continue
        planes.append((d, rng.uniform(0.36, 0.5)))
    for d, off in planes:
        d = np.asarray(d, dtype=np.float64)
        s = V @ d - off
        V = V - np.maximum(s, 0)[:, None] * d
    on_face = np.abs(V[:, 2] - FACE_Z) < 1e-6
    rough = bm.fbm(V * 1.0, 3.0, 3, 77) * 0.05 + bm.fbm(V, 9.0, 2, 78) * 0.015
    nv = V / np.maximum(np.linalg.norm(V, axis=1, keepdims=True), 1e-9)
    V = V + nv * np.where(on_face, 0.0, rough)[:, None]
    V[on_face, 2] = FACE_Z + bm.fbm(V[on_face], 6, 2, 79) * 0.004
    face_tri = on_face[F].all(1)
    faceted_mesh(m, V, F, lambda i: "render" if face_tri[i] else "concrete")
    # Rebar: bent bars near the face, broken off where the concrete was.
    for k in range(4):
        y = rng.uniform(-0.3, 0.3)
        z = FACE_Z + 0.08 + rng.uniform(0, 0.08)
        horiz = k % 2 == 0
        a = np.array([-0.3, y, z]) if horiz else np.array([y, -0.2, z])
        dirv = np.array([1.0, 0, 0]) if horiz else np.array([0, 1.0, 0])
        if rng.random() < 0.5:
            dirv = -dirv
        L0 = 0.5
        pts = [a + dirv * t for t in np.linspace(0, L0, 5)]
        bend = unit(dirv * 0.4 + unit(rng.normal(0, 1, 3)) * 0.9)
        for t in np.linspace(0.08, rng.uniform(0.3, 0.55), 5):
            pts.append(pts[4] + unit(dirv * (1 - t) + bend * t * 2) * t)
        S.tube(np.array(pts), 0.022, 6, mat="rebar")
    S.flush(m)
    return m, {}


def rock_b():
    m = Mesh()
    rng = np.random.default_rng(1202)
    V, F = icosphere(3)
    V = V * np.array([0.74, 0.7, 0.5])
    FACE_Z = -0.32
    # A chunk of brick wall: its two faces flat, broken round its edges; on one side it broke along a window's
    # opening, a straight reveal with the frame's jamb still fixed in it and the stub of the sill.
    REVEAL = 0.44
    planes = [((0, 0, -1), -FACE_Z), ((0, 0, 1), 0.34), ((1, 0, 0), REVEAL)]
    for k in range(12):
        a = k * TAU / 12 + rng.uniform(-0.15, 0.15)
        d = unit(np.array([math.cos(a), math.sin(a), rng.uniform(-0.25, 0.25)]))
        planes.append((d, rng.uniform(0.54, 0.64)))
    for d, off in planes:
        d = np.asarray(d, dtype=np.float64)
        s = V @ d - off
        V = V - np.maximum(s, 0)[:, None] * d
    flat = (np.abs(V[:, 2] - FACE_Z) < 1e-6) | (np.abs(V[:, 2] - 0.34) < 1e-6) | (np.abs(V[:, 0] - REVEAL) < 1e-6)
    rough = bm.fbm(V, 4.0, 3, 88) * 0.03
    nv = V / np.maximum(np.linalg.norm(V, axis=1, keepdims=True), 1e-9)
    V = V + nv * np.where(flat, 0.0, rough)[:, None]
    faceted_mesh(m, V, F, lambda i: "brick")
    on = np.abs(V[:, 0] - REVEAL) < 1e-6
    y0, y1 = (V[on, 1].min(), V[on, 1].max()) if on.sum() > 2 else (-0.3, 0.3)
    # The jamb, in the reveal at the wall's outer face, with its rebate and a shard of glass; the sill's stub.
    zf = FACE_Z
    box(m, REVEAL - 0.01, REVEAL + 0.08, y0 + 0.06, y1 - 0.04, zf - 0.04, zf + 0.12, "wood", bevel=0.012)
    box(m, REVEAL + 0.08, REVEAL + 0.12, y0 + 0.12, y1 - 0.1, zf + 0.04, zf + 0.08, "wood", bevel=0.008)
    box(m, REVEAL - 0.02, REVEAL + 0.26, y0 + 0.02, y0 + 0.1, zf - 0.07, zf + 0.14, "wood", bevel=0.012)
    M = frame((REVEAL + 0.15, (y0 + y1) / 2, zf + 0.06), (0, 1, 0), (1, 0, 0))
    fin(m, [(-0.12, 0.0), (0.16, 0.0), (0.02, 0.13)], M, 0.006, "glass", bevel=0.0)
    return m, {}


# MARK: the tendril, the coil, the trail

def tendril():
    m = Mesh()
    S = Strands()
    rng = np.random.default_rng(1301)
    RH = 0.3
    straight = np.array([(0.0, y, 0.0) for y in np.linspace(0.0, 10 - RH, 34)])
    arc = np.array([(0.0, 10 - RH + RH * math.sin(a), -RH + RH * math.cos(a)) for a in np.linspace(0, 3.85, 16)[1:]])
    C = np.concatenate([straight, arc])
    s = np.concatenate([[0.0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))])
    t = s / s[-1]
    C = C + smooth_noise(rng, len(C), 0.08, 3) * (np.clip(s / 0.8, 0, 1) * np.clip((9.4 - C[:, 1]) / 0.5, 0, 1))[:, None]
    T, N, B = pt_frames(C)
    radius = 0.17 + (0.05 - 0.17) * t ** 0.8
    twist = TAU * (s / 1.5 + 0.25 * np.sin(s / 1.1))
    for k in range(3):
        ph = TAU * k / 3 + twist
        spread = 0.5 + 0.08 * np.sin(s / 0.7 + k * 2.0)
        off = (np.cos(ph)[:, None] * N + np.sin(ph)[:, None] * B) * (radius * spread)[:, None]
        off += smooth_noise(rng, len(C), 0.025, 3) * np.clip(s / 0.5, 0, 1)[:, None]
        rr = radius * (0.5 + 0.08 * k) * (1 + 0.22 * np.sin(s / 0.23 + k * 1.7) ** 6)
        rr[-1] = 0.012
        S.tube(C + off, rr, 6, roll=rng.uniform(0, TAU))
    for i in range(2, len(C) - 2):
        for _ in range(2):
            if rng.random() < 0.55:
                a = rng.uniform(0, TAU)
                out = math.cos(a) * N[i] + math.sin(a) * B[i]
                S.thorn(C[i] + out * radius[i] * 0.95, T[i], out, radius[i] * 0.18, radius[i] * rng.uniform(0.35, 0.6))
    # Rootlets peeling off the bundle.
    for k in range(12):
        i = rng.integers(2, 30)
        a = rng.uniform(0, TAU)
        out = math.cos(a) * N[i] + math.sin(a) * B[i]
        p0 = C[i] + out * radius[i] * 0.8
        L = rng.uniform(0.3, 0.8)
        pts = [p0 + (out * 0.6 + T[i] * 0.5 * (1 if rng.random() < 0.7 else -1)) * L * u + np.array([0, -0.15, 0]) * L * u * u
               for u in np.linspace(0, 1, 6)]
        vine(S, np.array(pts), radius[i] * 0.14, rng, thorns=0.0, wiggle=1.2, sides=4, tip=0.1)
    S.flush(m)
    return m, {"tip": [float(v) for v in C[-1]], "top": [0, 10.0, 0]}


def coil():
    m = Mesh()
    S = Strands()
    rng = np.random.default_rng(1401)
    for k, (r, turns, ph) in enumerate(((0.045, 3.2, 0.0), (0.035, 2.7, 2.1), (0.03, 3.6, 4.2))):
        n = int(turns * 16)
        t = np.linspace(0, 1, n)
        a = ph + TAU * turns * t
        rad = 0.15 + r + 0.02 * k + 0.012 * np.sin(a * 3 + k)
        y = 0.03 + (0.6 - 0.06) * t + 0.02 * np.sin(a * 2 + k)
        P = np.stack([np.cos(a) * rad, y, np.sin(a) * rad], 1)
        R = r * (1 + 0.15 * np.sin(a * 5) ** 6)
        R[0], R[-1] = r * 0.5, r * 0.3
        S.tube(P, R, 6, roll=k)
        T, N, B = pt_frames(P)
        for i in range(2, n - 2, 3):
            if rng.random() < 0.5:
                out = unit(np.array([P[i, 0], 0, P[i, 2]]))
                S.thorn(P[i] + out * R[i] * 0.9, T[i], out, R[i] * 0.3, R[i] * 0.9)
    # Loose ends hanging off it.
    for k in range(5):
        a = rng.uniform(0, TAU)
        y0 = rng.uniform(0.1, 0.55)
        p0 = np.array([math.cos(a) * 0.2, y0, math.sin(a) * 0.2])
        out = unit(np.array([p0[0], 0, p0[2]]))
        pts = [p0 + out * 0.12 * u + np.array([0, -0.32, 0]) * u * u + np.array([0.02, 0, 0.02]) * math.sin(u * 5)
               for u in np.linspace(0, 1, 7)]
        vine(S, np.array(pts), rng.uniform(0.008, 0.015), rng, thorns=0.0, wiggle=0.6, sides=4, tip=0.1)
    S.flush(m)
    return m, {"top": [0, 0.6, 0]}


def trail():
    m = Mesh()
    S = Strands(texscale=1.0)
    rng = np.random.default_rng(1501)
    half = 1.2

    def lie(pts, r0, r1, flat=0.6):
        P = np.array(pts)
        n = len(P)
        R = np.linspace(r0, r1, n)
        P[:, 1] = R * flat
        S.tube(P, R, 4, flat=flat, roll=math.pi / 4, face=np.array([0, 1.0, 0]))

    def runner(p, d, L, r0, depth):
        pts = [np.array(p, dtype=np.float64)]
        d = unit(np.array([d[0], 0, d[2]]))
        step = L / 8
        for _ in range(8):
            d = unit(d + np.array([rng.normal(0, 0.35), 0, rng.normal(0, 0.35)]))
            q = pts[-1] + d * step
            if abs(q[0]) > half or abs(q[2]) > half:
                break
            pts.append(q)
        if len(pts) < 3:
            return
        edge = max(abs(pts[-1][0]), abs(pts[-1][2])) / half
        lie(pts, r0, r0 * 0.12 * (1 - 0.5 * edge))
        if depth < 1:
            for _ in range(rng.integers(1, 3)):
                j = rng.integers(1, len(pts) - 1)
                a = rng.choice([-1, 1]) * rng.uniform(0.5, 1.1)
                dd = pts[j + 1] - pts[j]
                nd = np.array([dd[0] * math.cos(a) - dd[2] * math.sin(a), 0, dd[0] * math.sin(a) + dd[2] * math.cos(a)])
                runner(pts[j], nd, L * 0.45, r0 * 0.6, depth + 1)

    knots = [np.array([0.5 * math.cos(a), 0, 0.5 * math.sin(a)]) + rng.uniform(-0.15, 0.15, 3) * (1, 0, 1)
             for a in rng.uniform(0, TAU) + np.arange(3) * TAU / 3]
    for c in knots:
        # A knot: a few short thick loops tangled together.
        for k in range(3):
            a0 = rng.uniform(0, TAU)
            pts = [c + np.array([math.cos(a0 + u) * 0.07 * (1 + 0.5 * u), 0, math.sin(a0 + u) * 0.06 * (1 + 0.3 * u)])
                   for u in np.linspace(0, 3.5, 9)]
            lie(pts, 0.02, 0.012, 0.7)
        for k in range(4):
            a = rng.uniform(0, TAU)
            runner(c, (math.cos(a), 0, math.sin(a)), rng.uniform(0.8, 1.3), 0.014, 0)
    S.flush(m)
    return m, {}


PARTS = [
    # name, maker, atlas size, world height of the pivot standing (for dust low down), seed
    ("pelvis", pelvis, 1024, 3.48, 121),
    ("torso", torso, 2048, 3.98, 122),
    ("thigh", thigh, 1024, 3.48, 123),
    ("shin", shin, 1024, 1.93, 124),
    ("foot", foot, 1024, 0.33, 125),
    ("upper_arm_r", lambda: upper_arm(1), 1024, 5.68, 126),
    ("upper_arm_l", lambda: upper_arm(-1), 1024, 5.68, 127),
    ("forearm_r", forearm_r, 1024, 4.18, 128),
    ("forearm_l", forearm_l, 1024, 4.18, 129),
    ("claw", claw, 1024, 2.9, 130),
    ("vines_front", vines_front, 1024, 4.28, 131),
    ("vines_back", vines_back, 1024, 6.08, 132),
    ("rock", rock, 1024, 3.0, 133),
    ("rock_b", rock_b, 1024, 3.0, 134),
    ("tendril", tendril, 512, 0.0, 135),
    ("coil", coil, 512, 0.3, 136),
    ("trail", trail, 512, 0.0, 137),
    ("hatch", hatch, 1024, 5.6, 138),
    ("hatch_glass", hatch_glass, 512, 5.6, 139),
    ("latch_bolt", latch_bolt, 256, 5.6, 142),
    ("ram_body", ram_body, 512, 5.6, 140),
    ("ram_rod", ram_rod, 512, 5.6, 141),
    ("hatch_dash", hatch_dash, 2048, 5.6, 143),
    ("cab", cab, 2048, 5.6, 144),
]


def model_name(part):
    return "seeker_" + part


# The parts built four times over, each from its own seed: the game picks one of each per mech, so no two Seekers
# look quite alike. All four share the first's pivot and points: each is given the same bounds (a speck of a triangle
# at two opposite corners of the box round all four), which is what the loader centres a model by.
VARIANTS = 4
VARIANT_PARTS = ("pelvis", "torso", "thigh", "shin", "foot", "upper_arm_r", "upper_arm_l", "forearm_r", "forearm_l")
MECH = {"pelvis": 1, "torso": 1, "thigh": 2, "shin": 2, "foot": 2, "upper_arm_r": 1, "upper_arm_l": 1, "forearm_r": 1,
        "forearm_l": 1, "claw": 3, "vines_front": 1, "vines_back": 1}


def anchor(mesh, lo, hi):
    e = 0.002
    for c, sg in ((np.asarray(lo, dtype=np.float64), 1.0), (np.asarray(hi, dtype=np.float64), -1.0)):
        pos = np.array([c, c + sg * np.array([e, 0, 0]), c + sg * np.array([0, e, 0])])
        mesh.add("root", pos, np.tile([0.0, 0.0, sg], (3, 1)), pos[:, :2], [[0, 1, 2]], [], "band", tg())


def main():
    global VAR
    only = set(sys.argv[2:])
    manifest_path = os.path.join(ROOT, "Assets", "models", "seeker_parts.json")
    parts = {}
    if only and os.path.exists(manifest_path):
        parts = json.load(open(manifest_path))["parts"]
    total = 0
    counts = {}
    for name, maker, size, ground, seed in PARTS:
        if only and name not in only:
            continue
        if os.environ.get("SEEKER_DRAFT"):
            size = max(size // 4, 512)
        nv = VARIANTS if name in VARIANT_PARTS else 1
        built = []
        for v in range(nv):
            VAR = v
            built.append(maker())
        VAR = 0
        if nv > 1:
            P = np.concatenate([ch.pos for mesh, _ in built for ch in mesh.charts])
            for mesh, points in built:
                anchor(mesh, P.min(0), P.max(0))
                assert json.dumps(points) == json.dumps(built[0][1]), name
        pivots, names = [], []
        for v, (mesh, points) in enumerate(built):
            model = model_name(name) + ("_v%d" % v if v else "")
            pivot, tris = ba.write(model, mesh, size, ground, seed + 1000 * v)
            pivots.append(pivot)
            names.append(model)
            counts[(name, v)] = tris
            total += tris
        assert all(np.allclose(q, pivots[0], atol=1e-5) for q in pivots), (name, pivots)
        pts = {}
        for k, v in built[0][1].items():
            pts[k] = [round(float(x), 4) + 0.0 for x in v]
        parts[name] = {"model": names[0], "pivot": bm.r3(pivots[0], 5), "points": pts}
        if nv > 1:
            parts[name]["variants"] = names[1:]
    ordered = {name: parts[name] for name, *_ in PARTS if name in parts}
    lines = []
    for k, (name, entry) in enumerate(ordered.items()):
        pts = ", ".join('"%s": %s' % (pn, json.dumps(pv)) for pn, pv in entry["points"].items())
        var = (",\n%s\"variants\": %s" % (" " * (10 + len(name)), json.dumps(entry["variants"]))) if "variants" in entry else ""
        lines.append('    "%s": {"model": "%s", "pivot": %s,\n%s"points": {%s}%s}%s' % (
            name, entry["model"], json.dumps(entry["pivot"]), " " * (10 + len(name)), pts, var,
            "," if k < len(ordered) - 1 else ""))
    os.makedirs(os.path.dirname(manifest_path), exist_ok=True)
    with open(manifest_path, "w") as f:
        f.write('{\n  "parts": {\n' + "\n".join(lines) + "\n  }\n}\n")
    json.load(open(manifest_path))
    print("%d triangles in all (every model once)" % total)
    if all((k, 0) in counts for k in MECH):
        for v in range(VARIANTS):
            mech = sum(n * counts.get((k, v), counts[(k, 0)]) for k, n in MECH.items())
            print("variant %d: %d triangles in the whole mech as drawn (legs twice, the claw three times)" % (v, mech))


if __name__ == "__main__":
    main()
