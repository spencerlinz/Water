#!/usr/bin/env python3
"""Makes the mech battery the buy station sells: a heavy power cell as long as a forearm, carried in both hands by the
grab bar on its back. Olive drab like the mechs, hazard-striped at the ends, steel ribs and end caps with a copper
terminal at each end, a lightning bolt stencilled on each side, and a ring of lit amber cells round its middle that
shows from any side. Lies on the ground along X at y = 0. Built with build_loot.py's meshes and pictures.

Usage: python3 -I Tools/build_mech_battery.py <project root>

Writes Assets/models/mech_battery/. Needs numpy and Pillow. Original work, dedicated to the public domain (CC0).
"""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_loot as L  # noqa: E402  (reads the project root from argv[1] as well)

OLIVE = L.lin(84, 90, 66)
STEEL = L.lin(150, 152, 150)
DARK_STEEL = L.lin(62, 64, 66)
COPPER = L.lin(205, 120, 70)
RUBBER = L.lin(26, 27, 27)
YELLOW = L.lin(238, 178, 30)
GLASS = L.lin(26, 16, 8)
# The lit cells: as bright an amber as a picture holds.
LIT_AMBER = L.lin(255, 176, 52)
STENCIL = L.lin(232, 230, 222)


def faces(m, profile, region, sides=40, lying=None):
    """A turned shape, each step of its profile a face of its own so the edges between them stay sharp."""
    for k in range(len(profile) - 1):
        L.lathe(m, profile[k:k + 2], sides, lambda r, al: L.region_uv(region)(r, al), lying)


def bolt(d, w, h, u0, u1, v0, v1):
    """A lightning bolt stood upright on the side of the cell: its height runs round the cell (u), its width along it (v)."""
    pts = [(0.62, 0.0), (0.18, 0.56), (0.46, 0.56), (0.30, 1.0), (0.86, 0.38), (0.56, 0.38), (0.80, 0.0)]
    d.polygon([(w * (u0 + (u1 - u0) * by), h * (v0 + (v1 - v0) * bx)) for bx, by in pts], fill=255)


def cell(d, w, h, u0):
    """A battery stood upright beside the bolt, its terminal up, three bars of charge in it."""
    du = 0.14
    d.rectangle([w * u0, h * 0.4, w * (u0 + du * 0.08), h * 0.6], fill=255)
    d.rectangle([w * (u0 + du * 0.08), h * 0.28, w * (u0 + du), h * 0.72], outline=255, width=max(2, int(h * 0.022)))
    for k in range(3):
        a = u0 + du * (0.25 + 0.24 * k)
        d.rectangle([w * a, h * 0.37, w * (a + du * 0.14), h * 0.63], fill=255)


def mech_battery():
    m, a = L.Mesh(), L.Atlas()
    body_a, body_b = (0, 0, 0.6, 0.25), (0, 0.25, 0.6, 0.5)
    hazard, steel = (0.6, 0, 1, 0.25), (0.6, 0.25, 1, 0.5)
    window, rubber = (0, 0.5, 0.6, 0.7), (0.6, 0.5, 1, 0.7)
    copper, cap = (0, 0.7, 0.3, 1), (0.3, 0.7, 0.65, 1)

    for i, region in enumerate((body_a, body_b)):
        a.fill(region, OLIVE, 0.58, 0.12, grain=0.05, blotch=0.1, seed=120 + i)
        a.wear(region, 0.5, STEEL, width=0.05, seed=124 + i)
    # A bolt on either side of one half; on the other, a battery, full.
    a.drawn(body_a, lambda d, w, h: [bolt(d, w, h, u0, u0 + 0.16, 0.24, 0.76) for u0 in (0.17, 0.67)], STENCIL, 0.5, 0.0, blur=1.2)
    a.drawn(body_b, lambda d, w, h: [cell(d, w, h, u0) for u0 in (0.18, 0.68)], STENCIL, 0.5, 0.0, blur=1.2)
    a.fill(hazard, YELLOW, 0.5, 0.05, grain=0.05, seed=126)
    # Stripes at 45 degrees on the cell itself: the band is 4 cm along and 63 cm round, so across the picture they lean
    # only a little.
    x0, y0, x1, y1 = hazard
    lean = (0.04 / (2 * 3.14159 * 0.1)) * (x1 - x0) / (y1 - y0)
    a.drawn(hazard, lambda d, w, h: [d.polygon([(x, 0), (x + w / 48, 0), (x + w / 48 - h * lean, h), (x - h * lean, h)], fill=255)
                                     for x in [w * k / 24 for k in range(-4, 28)]],
            L.lin(20, 20, 18), 0.55, 0.0, blur=0.8)
    a.wear(hazard, 0.6, STEEL, width=0.12, seed=127)
    a.fill(steel, STEEL, 0.32, 1.0, seed=128)
    a.fill(window, GLASS, 0.1, 0.0, seed=129)
    a.drawn(window, lambda d, w, h: [d.rectangle([w * (i + 0.16) / 12, h * 0.14, w * (i + 0.84) / 12, h * 0.86], fill=255) for i in range(12)],
            LIT_AMBER, 0.1, 0.0, blur=2)
    a.fill(rubber, RUBBER, 0.9, 0.0, grain=0.15, seed=130)
    a.drawn(rubber, lambda d, w, h: [d.rectangle([w * (k + 0.1) / 16, 0, w * (k + 0.5) / 16, h], fill=255) for k in range(16)],
            L.lin(16, 16, 16), 0.95, 0.0, blur=1)
    a.fill(copper, COPPER, 0.28, 1.0, seed=131)
    a.fill(cap, DARK_STEEL, 0.4, 0.9, seed=132)
    a.drawn(cap, lambda d, w, h: [d.rectangle([0, h * f, w, h * f + 3], fill=255) for f in (0.3, 0.55, 0.8)], L.lin(30, 30, 32), 0.6, 0.9)

    R, half = 0.1, 0.28
    rim = 0.118
    lying = L.translate(0, rim, 0)
    # The body, from the middle out each way: the lit ring, a rib either side of it, the painted halves, another rib,
    # the hazard bands, and the steel end caps with their terminals.
    faces(m, [(-0.05, R * 0.97), (0.05, R * 0.97)], window, lying=lying)
    for sign, body in ((-1, body_a), (1, body_b)):
        def run(profile, region):
            faces(m, profile if sign > 0 else [(-x, r) for x, r in reversed(profile)], region, lying=lying)

        run([(0.05, R * 0.97), (0.05, R + 0.008), (0.064, R + 0.008), (0.064, R)], steel)
        run([(0.064, R), (0.196, R)], body)
        run([(0.196, R), (0.196, R + 0.008), (0.21, R + 0.008), (0.21, R)], steel)
        run([(0.21, R), (0.25, R)], hazard)
        run([(0.25, R), (0.25, rim - 0.006), (0.256, rim), (0.272, rim), (half, rim - 0.008), (half, 0.07)], steel)
        run([(half, 0.07), (half - 0.008, 0.06), (half - 0.008, 0.03)], cap)
        run([(half - 0.008, 0.03), (half - 0.008, 0.024), (half + 0.012, 0.022), (half + 0.016, 0.014), (half + 0.016, 0.0001)], copper)
    # The grab bar along its back: two steel posts and a ribbed rubber grip.
    for x in (-0.14, 0.14):
        L.rbox(m, (x, rim + R + 0.026, 0), (0.024, 0.056, 0.032), 0.006, lambda f, u, v: L.region_uv(steel)(u, v))
    L.rbox(m, (0, rim + R + 0.062, 0), (0.33, 0.026, 0.034), 0.011, lambda f, u, v: L.region_uv(rubber)(u, v))
    L.write("mech_battery", m, a)


if __name__ == "__main__":
    mech_battery()
