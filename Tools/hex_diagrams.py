"""Diagrams of Mech Royale matches played out between bots, from what `--hex-maps <dir>` writes
(`Slipstream/App/HexMaps.swift`).

    python3 Tools/hex_diagrams.py <dir>

writes, beside the data:
  games.png                   every match on one map each: the hexes played first, second and last, the way each hex
                              moved on, each hex's three rings and the final ring, the winners' path, and where people
                              died and how
  game_<k>_played_out.png     one match turn by turn: who was still in it where, the rings closing, the hexes about to
                              be bombed and those bombed flat

Original work, dedicated to the public domain (CC0).
"""
import json
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

SS = 2  # drawn at twice the size, then halved: smooth lines
FONT = "/System/Library/Fonts/Supplemental/Arial.ttf"
BOLD = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"

STAGE = {1: (80, 190, 255), 2: (255, 196, 64), 3: (255, 72, 96)}
CAUSE = {"shot": (235, 70, 70), "bombed": (255, 150, 40), "ring": (110, 160, 255)}
GOLD = (255, 214, 90)


def font(size, bold=False):
    return ImageFont.truetype(BOLD if bold else FONT, int(size * SS))


class View:
    """World (x across, z down; north up) to pixels in a square panel `px` wide."""

    def __init__(self, game, px):
        self.minx, self.minz, maxx, maxz = game["playable"]
        self.span = max(maxx - self.minx, maxz - self.minz)
        self.px = px * SS

    def __call__(self, x, z):
        return ((x - self.minx) / self.span * self.px, (z - self.minz) / self.span * self.px)

    def r(self, metres):
        return metres / self.span * self.px


def hex_poly(game, view, h):
    return [view(x, z) for x, z in game["corners"][h]]


def mask(size, polys):
    m = Image.new("L", size, 0)
    d = ImageDraw.Draw(m)
    for p in polys:
        d.polygon(p, fill=255)
    return m


def base(data_dir, game, view, ruined_hexes, dim_outside=True):
    """The map, with the hexes in `ruined_hexes` bombed flat and the ground off the board dimmed."""
    size = (view.px, view.px)
    pic = Image.open(os.path.join(data_dir, "map.png")).convert("RGB").resize(size, Image.LANCZOS)
    ruin = Image.open(os.path.join(data_dir, "map_ruined.png")).convert("RGB").resize(size, Image.LANCZOS)
    board = mask(size, [hex_poly(game, view, h) for h in range(19)])
    if dim_outside:
        dark = Image.blend(pic, Image.new("RGB", size, (12, 14, 18)), 0.6)
        pic = Image.composite(pic, dark, board)
    if ruined_hexes:
        flat = mask(size, [hex_poly(game, view, h) for h in ruined_hexes])
        pic = Image.composite(ruin, pic, flat)
    return pic.convert("RGBA")


def overlay(img, draw_fn):
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    draw_fn(ImageDraw.Draw(layer))
    return Image.alpha_composite(img, layer)


def circle(d, c, r, colour, width):
    d.ellipse([c[0] - r, c[1] - r, c[0] + r, c[1] + r], outline=colour, width=int(width * SS))


def arrow(d, a, b, colour, width):
    d.line([a, b], fill=colour, width=int(width * SS))
    dx, dy = b[0] - a[0], b[1] - a[1]
    n = math.hypot(dx, dy) or 1
    dx, dy = dx / n, dy / n
    sx, sy = -dy, dx
    k = 7 * SS
    d.polygon([(b[0] + dx * k * 0.6, b[1] + dy * k * 0.6), (b[0] - dx * k + sx * k, b[1] - dy * k + sy * k),
               (b[0] - dx * k - sx * k, b[1] - dy * k - sy * k)], fill=colour)


def label(d, at, text, size, colour=(255, 255, 255, 255), bg=(0, 0, 0, 150), bold=True):
    f = font(size, bold)
    box = d.textbbox((0, 0), text, font=f)
    w, h = box[2] - box[0], box[3] - box[1]
    pad = 4 * SS
    x, y = at[0] - w / 2, at[1] - h / 2
    if bg:
        d.rounded_rectangle([x - pad, y - pad - box[1] * 0.0, x + w + pad, y + h + pad], radius=4 * SS, fill=bg)
    d.text((x - box[0], y - box[1]), text, font=f, fill=colour)


def squad_colour(sq):
    h = (sq * 0.61803) % 1
    r, g, b = [int(255 * v) for v in hsv(h, 0.55, 1)]
    return (r, g, b)


def hsv(h, s, v):
    i = int(h * 6) % 6
    f = h * 6 - int(h * 6)
    p, q, t = v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)
    return [(v, t, p), (q, v, p), (p, v, t), (p, q, v), (t, p, v), (v, p, q)][i]


def compass(game, x, z):
    if 0 in game["trio"]:
        return "the middle"
    cx, cz = game["centers"][0]
    dx, dz = x - cx, z - cz
    if math.hypot(dx, dz) < game["size"] * 0.6:
        return "the middle"
    a = math.degrees(math.atan2(dx, -dz)) % 360  # 0 north, 90 east
    names = ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"]
    return "the " + names[int((a + 22.5) // 45) % 8]


def clock(t):
    return f"{int(t // 60)}:{int(t % 60):02d}"


def stages_of(game, h):
    s = []
    if h in game["first"]:
        s.append(1)
    if h in game["second"]:
        s.append(2)
    if h in game["trio"]:
        s.append(3)
    return s


def winners_path(game):
    """The trail of the winning squad's member who lasted longest: [(t, x, z)]."""
    sq = game["winnerSquad"]
    best = []
    for i, trail in enumerate(game["trails"]):
        if game["squads"][i] == sq and len(trail) > len(best):
            best = trail
    return best


def overview_panel(data_dir, game, k, px=900):
    view = View(game, px)
    img = base(data_dir, game, view, game["ruined"])
    trio = game["trio"]

    def shade(d):
        for h in range(19):
            st = stages_of(game, h)
            if h in game["ruined"]:
                d.polygon(hex_poly(game, view, h), fill=(90, 10, 0, 70))
            elif st:
                d.polygon(hex_poly(game, view, h), fill=STAGE[st[0]] + (62,))
    img = overlay(img, shade)

    def lines(d):
        for h in range(19):
            p = hex_poly(game, view, h)
            d.line(p + [p[0]], fill=(90, 255, 210, 150), width=int(1.5 * SS))
        for h in trio:
            p = hex_poly(game, view, h)
            d.line(p + [p[0]], fill=STAGE[3] + (255,), width=int(4 * SS), joint="curve")
        # Each hex's three rings, the last against the side it is left by.
        for h in set(game["first"]) | set(game["second"]):
            for c in game["circles"][h][1:]:
                circle(d, view(c[0], c[1]), view.r(c[2]), (255, 255, 255, 120), 1.2)
        ff, ft = game["finalFrom"], game["finalTo"]
        circle(d, view(ff[0], ff[1]), view.r(ff[2]), (255, 120, 140, 230), 2.2)
        c, r = view(ft[0], ft[1]), max(view.r(ft[2]), 5 * SS)
        d.ellipse([c[0] - r, c[1] - r, c[0] + r, c[1] + r], fill=(255, 255, 255, 255), outline=(0, 0, 0, 255), width=SS)
        # Where each hex moves on.
        for h in game["first"] + game["second"]:
            n = game["next"][h]
            if n == h or n < 0:
                continue
            a, b = game["centers"][h], game["centers"][n]
            st = 1 if h in game["first"] else 2
            arrow(d, view(a[0] + (b[0] - a[0]) * 0.28, a[1] + (b[1] - a[1]) * 0.28),
                  view(a[0] + (b[0] - a[0]) * 0.74, a[1] + (b[1] - a[1]) * 0.74), STAGE[st] + (255,), 4)
    img = overlay(img, lines)

    def people(d):
        for death in game["deaths"]:
            c = CAUSE.get(death["cause"], (200, 200, 200))
            p = view(death["x"], death["z"])
            r = 2.6 * SS
            d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=c + (230,), outline=(0, 0, 0, 200), width=SS)
        path = winners_path(game)
        if len(path) > 1:
            pts = [view(x, z) for _, x, z in path]
            d.line(pts, fill=(0, 0, 0, 200), width=int(6 * SS), joint="curve")
            d.line(pts, fill=GOLD + (255,), width=int(3.2 * SS), joint="curve")
            s, e = pts[0], pts[-1]
            r = 6 * SS
            d.ellipse([s[0] - r, s[1] - r, s[0] + r, s[1] + r], fill=(255, 255, 255, 255), outline=(0, 0, 0, 255), width=2 * SS)
            star = [(e[0] + math.cos(a) * (12 if i % 2 == 0 else 5) * SS, e[1] + math.sin(a) * (12 if i % 2 == 0 else 5) * SS)
                    for i, a in enumerate([-math.pi / 2 + j * math.pi / 5 for j in range(10)])]
            d.polygon(star, fill=GOLD + (255,), outline=(0, 0, 0, 255))
        for h in range(19):
            st = stages_of(game, h)
            c = view(*game["centers"][h])
            if h in game["ruined"]:
                label(d, c, "bombed from the start", 11, colour=(255, 200, 180, 255), bg=(40, 0, 0, 170), bold=False)
            elif st:
                text = " then ".join(str(s) for s in st).replace("3", "final")
                label(d, (c[0], c[1] - view.r(game["size"]) * 0.55), text, 13, colour=(255, 255, 255, 255), bg=STAGE[st[0]][:3] + (200,))
    img = overlay(img, people)

    img = img.resize((px, px), Image.LANCZOS)
    tx, tz = [sum(game["centers"][h][i] for h in trio) / 3 for i in (0, 1)]
    causes = {}
    for death in game["deaths"]:
        causes[death["cause"]] = causes.get(death["cause"], 0) + 1
    title = f"Match {k}: ends in {compass(game, tx, tz)}, won by squad {game['winnerSquad'] + 1} at {clock(game['time'])}"
    sub = (f"{len(game['first'])} hexes first, {len(game['second'])} second, the final three; "
           f"{len(game['ruined'])} bombed from the start.  Died: {causes.get('shot', 0)} shot, "
           f"{causes.get('ring', 0)} to the ring, {causes.get('bombed', 0)} bombed")
    head = 70
    out = Image.new("RGB", (px, px + head), (16, 18, 22))
    d = ImageDraw.Draw(out)
    d.text((14, 10), title, font=ImageFont.truetype(BOLD, 24), fill=(255, 255, 255))
    d.text((14, 42), sub, font=ImageFont.truetype(FONT, 15), fill=(200, 205, 212))
    out.paste(img.convert("RGB"), (0, head))
    return out


def legend(width):
    h = 120
    img = Image.new("RGB", (width, h), (16, 18, 22))
    d = ImageDraw.Draw(img)
    f = ImageFont.truetype(FONT, 17)
    fb = ImageFont.truetype(BOLD, 17)
    x, y = 20, 16
    items = [("fill", STAGE[1], "played first"), ("fill", STAGE[2], "played second"), ("edge", STAGE[3], "the final three"),
             ("ruin", (70, 40, 30), "bombed flat from the start")]
    for kind, c, text in items:
        if kind == "fill":
            d.rectangle([x, y, x + 26, y + 20], fill=tuple(int(v * 0.6) for v in c), outline=c, width=2)
        elif kind == "edge":
            d.rectangle([x, y, x + 26, y + 20], outline=c, width=4)
        else:
            d.rectangle([x, y, x + 26, y + 20], fill=c)
        d.text((x + 34, y), text, font=f, fill=(230, 230, 230))
        x += 60 + d.textlength(text, font=f)
    x, y = 20, 52
    d.line([x, y + 10, x + 26, y + 10], fill=STAGE[1], width=4)
    d.polygon([(x + 30, y + 10), (x + 20, y + 4), (x + 20, y + 16)], fill=STAGE[1])
    d.text((x + 38, y), "where each hex moves on", font=f, fill=(230, 230, 230))
    x += 70 + d.textlength("where each hex moves on", font=f)
    d.ellipse([x, y, x + 20, y + 20], outline=(255, 255, 255), width=1)
    d.text((x + 28, y), "each hex's three rings", font=f, fill=(230, 230, 230))
    x += 60 + d.textlength("each hex's three rings", font=f)
    d.ellipse([x, y, x + 20, y + 20], outline=(255, 120, 140), width=2)
    d.text((x + 28, y), "the final ring, closing to the white dot", font=f, fill=(230, 230, 230))
    x, y = 20, 86
    d.line([x, y + 10, x + 30, y + 10], fill=GOLD, width=4)
    d.text((x + 38, y), "the winners' path, from the drop to the star", font=f, fill=(230, 230, 230))
    x += 80 + d.textlength("the winners' path, from the drop to the star", font=f)
    for cause, c in CAUSE.items():
        d.ellipse([x, y + 4, x + 12, y + 16], fill=c, outline=(0, 0, 0))
        text = {"shot": "killed", "ring": "lost to the ring", "bombed": "bombed out"}[cause]
        d.text((x + 18, y), text, font=f, fill=(230, 230, 230))
        x += 44 + d.textlength(text, font=f)
    return img


def played_out(data_dir, game, k, px=620):
    """One match, a panel per turn."""
    snaps = game["snapshots"]
    picks = []

    def first(pred, caption):
        for s in snaps:
            if pred(s):
                picks.append((s, caption))
                return

    first(lambda s: s["label"] == "drop", "The drop: everyone falls into a hex played first")
    first(lambda s: s["stage"] == 0 and s["ring"] == 1 and s["phase"] == "rings", "Each hex's own ring closes")
    first(lambda s: s["stage"] == 0 and s["phase"] == "move", "Walls down: into the next hex")
    first(lambda s: s["stage"] == 1 and s["label"] == "bombers", "Walls up: the hexes left behind are bombed")
    first(lambda s: s["stage"] == 1 and s["phase"] == "move", "Walls down again")
    first(lambda s: s["phase"] == "final" and s["label"] == "final", "The final three, one ring")
    picks.append((snaps[-1], "The last squad standing"))
    win = game["winnerSquad"]
    cols = 4 if len(picks) > 6 else 3
    rows = (len(picks) + cols - 1) // cols
    cap = 56
    sheet = Image.new("RGB", (cols * px, rows * (px + cap) + 60), (16, 18, 22))
    d0 = ImageDraw.Draw(sheet)
    d0.text((14, 14), f"Match {k} played out, turn by turn", font=ImageFont.truetype(BOLD, 26), fill=(255, 255, 255))
    for i, (s, caption) in enumerate(picks):
        view = View(game, px)
        img = base(data_dir, game, view, s["flattened"])

        def draw(d, s=s):
            for h in s["doomed"]:
                d.polygon(hex_poly(game, view, h), fill=(230, 30, 20, 95))
            for h in s["flattened"]:
                d.polygon(hex_poly(game, view, h), fill=(80, 10, 0, 50))
            for h in range(19):
                p = hex_poly(game, view, h)
                d.line(p + [p[0]], fill=(90, 255, 210, 140), width=int(1.3 * SS))
            for h, cx, cz, r in s["rings"]:
                # Not while it is still the circle round the whole hex: the walls are the edge then (as in the game).
                if s["phase"] == "final" or r < game["size"] * 0.98:
                    circle(d, view(cx, cz), view.r(r), (110, 170, 255, 255), 2.4)
            if s["phase"] == "move":
                for h in (game["first"] if s["stage"] == 0 else game["second"]):
                    n = game["next"][h]
                    if n == h or n < 0:
                        continue
                    a, b = game["centers"][h], game["centers"][n]
                    arrow(d, view(a[0] + (b[0] - a[0]) * 0.28, a[1] + (b[1] - a[1]) * 0.28),
                          view(a[0] + (b[0] - a[0]) * 0.74, a[1] + (b[1] - a[1]) * 0.74), (255, 210, 80, 255), 4)
            for x, z, sq in s["alive"]:
                p = view(x, z)
                mine = int(sq) == win
                r = (5.5 if mine else 3.4) * SS
                d.ellipse([p[0] - r, p[1] - r, p[0] + r, p[1] + r], fill=(GOLD if mine else squad_colour(int(sq))) + (255,),
                          outline=(0, 0, 0, 255), width=SS)
        img = overlay(img, draw).resize((px, px), Image.LANCZOS).convert("RGB")
        x, y = (i % cols) * px, 60 + (i // cols) * (px + cap)
        sheet.paste(img, (x, y + cap))
        d0.text((x + 10, y + 6), f"{clock(s['time'])}   {caption}", font=ImageFont.truetype(BOLD, 17), fill=(255, 255, 255))
        stage = "final three" if s["phase"] == "final" else f"hex {s['stage'] + 1}/3, ring {s['ring'] + 1}/3" if s["phase"] == "rings" else "the move"
        d0.text((x + 10, y + 30), f"{len(s['alive'])} still in it   {stage}   {len(s['flattened'])} hexes flat",
                font=ImageFont.truetype(FONT, 15), fill=(200, 205, 212))
    return sheet


def main():
    data_dir = sys.argv[1]
    games = []
    k = 1
    while os.path.exists(os.path.join(data_dir, f"game_{k}.json")):
        with open(os.path.join(data_dir, f"game_{k}.json")) as f:
            games.append(json.load(f))
        k += 1
    if not games:
        sys.exit(f"no game_<k>.json in {data_dir}")
    px = 900
    panels = [overview_panel(data_dir, g, i + 1, px) for i, g in enumerate(games)]
    cols = 2 if len(panels) > 1 else 1
    rows = (len(panels) + cols - 1) // cols
    ph = panels[0].height
    lg = legend(cols * px)
    sheet = Image.new("RGB", (cols * px, rows * ph + lg.height), (16, 18, 22))
    for i, p in enumerate(panels):
        sheet.paste(p, ((i % cols) * px, (i // cols) * ph))
    sheet.paste(lg, (0, rows * ph))
    sheet.save(os.path.join(data_dir, "games.png"))
    print("wrote", os.path.join(data_dir, "games.png"))
    for i, g in enumerate(games):
        out = os.path.join(data_dir, f"game_{i + 1}_played_out.png")
        played_out(data_dir, g, i + 1).save(out)
        print("wrote", out)


if __name__ == "__main__":
    main()
