#!/usr/bin/env python3
"""Downloads the CC0 assets the game uses from Poly Haven and OpenGameArt.

Run from the project root:  python3 -I Tools/fetch_assets.py
Already-downloaded files are skipped. Everything lands in Assets/ and
Tools/raw/ (the raw packs consumed by convert_assets.py).
"""
import concurrent.futures as cf
import json
import os
import subprocess
import sys
import urllib.parse
import urllib.request
import zipfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
ASSETS = os.path.join(ROOT, "Assets")
RAW = os.path.join(ROOT, "Tools", "raw")
UA = {"User-Agent": "StrikeGameDev/1.0"}

MODELS = [
    "bolt_action_rifle_7_62", "service_pistol", "ammo_box",
    "wooden_crate_01", "wooden_crate_02", "wooden_military_crate", "old_military_crate",
    "concrete_road_barrier", "covered_car", "Barrel_01", "barrel_03",
    "metal_jerrycan_green", "exterior_aircon_unit", "propane_tank", "utility_box_01",
    "street_lamp_01", "cardboard_box_01", "old_tyre", "trashbag", "metal_trash_can",
    "plastic_crate_01", "cement_bag",
    # Cloister
    "gothic_statue", "planter_pot_clay", "wine_barrel_01", "wooden_lantern_01",
    # Foundry
    "overhead_crane", "hanging_industrial_lamp",
]

# PBR material name in the game -> Poly Haven texture id
TEXTURES = {
    "ground": "sandy_gravel",
    "pavers": "concrete_pavers",
    "plaster": "yellow_plaster",
    "white": "white_plaster_rough_01",
    "sandstone": "large_sandstone_blocks",
    "concrete": "concrete_wall_008",
    "floor": "concrete_floor_02",
    "iron": "rusty_corrugated_iron",
    "metal": "metal_plate",
    "roof": "clay_roof_tiles",
    "wood": "wood_plank_wall",
    "brick": "red_brick_03",
    # Cloister
    "cobble": "cobblestone_floor_08",
    "ashlar": "white_sandstone_bricks_03",
    "flagstone": "monastery_stone_floor",
    "dressed": "sandstone_blocks_08",
    "limewash": "white_rough_plaster",
    "lawn": "aerial_grass_rock",
    # Foundry
    "sootbrick": "brick_wall_10",
    "steel": "metal_plate_02",
    "wagon": "rusty_painted_metal",
    "cinder": "worn_asphalt",
}

# Austin's ground (the city maps only): file prefix in Assets/textures -> Poly Haven id.
AUSTIN_GROUND = {
    "drygrass": "withered_grass",
    "asphalt": "aerial_asphalt_01",
    "sidewalk": "concrete_pavement",
}
# The same from ambientCG (CC0): file prefix -> asset id. Its 2K zip holds Color, NormalGL, Roughness and
# AmbientOcclusion maps; the AO, roughness and (no) metal are packed into the game's ARM map here.
AMBIENTCG = {
    "turf": "Grass004",
    "caliche": "Ground105",
}

SKY = "kloofendal_48d_partly_cloudy_puresky"

# Skies for other maps: file in Assets/textures -> Poly Haven puresky id. Downscaled to 4096x2048 after download.
MAP_SKIES = {
    "sky_cloister.jpg": "kloofendal_28d_misty_puresky",
    "sky_foundry.jpg": "qwantani_dusk_2_puresky",
}

PACKS = {
    "human.zip": "https://opengameart.org/sites/default/files/Animated%20Human%20by%20%40Quaternius_0.zip",
    # Sources of Tools/blender/build_weapons.py
    "m4a1.zip": "https://opengameart.org/sites/default/files/m4a1_0.zip",
    "desert_eagle.zip": "https://opengameart.org/sites/default/files/desert_eagle_0.zip",
    "akm54.blend": "https://opengameart.org/sites/default/files/akm54.blend",
}


def fetch(url):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=180) as r:
        return r.read()


def save(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return 0
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = fetch(url)
    tmp = path + ".part"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)
    return len(data)


def jobs():
    out = []
    for name in MODELS:
        info = json.loads(fetch(f"https://api.polyhaven.com/files/{name}"))
        g = info["gltf"]["1k"]["gltf"]
        d = os.path.join(ASSETS, "models", name)
        out.append((g["url"], os.path.join(d, name + ".gltf")))
        for rel, inc in g.get("include", {}).items():
            out.append((inc["url"], os.path.join(d, rel)))
    for mat, tid in TEXTURES.items():
        info = json.loads(fetch(f"https://api.polyhaven.com/files/{tid}"))
        for key, suffix in (("Diffuse", "diff"), ("nor_gl", "nor"), ("arm", "arm")):
            entry = info.get(key, {}).get("2k", {})
            f = entry.get("jpg") or entry.get("png")
            if not f:
                print("missing", tid, key, list(info.get(key, {}).get("2k", {})), file=sys.stderr)
                continue
            out.append((f["url"], os.path.join(ASSETS, "textures", f"{mat}_{suffix}.jpg")))
    out.append((
        "https://dl.polyhaven.org/file/ph-assets/HDRIs/extra/Tonemapped%20JPG/" + urllib.parse.quote(SKY) + ".jpg",
        os.path.join(ASSETS, "textures", "sky.jpg"),
    ))
    for fname, sky in MAP_SKIES.items():
        out.append((
            "https://dl.polyhaven.org/file/ph-assets/HDRIs/extra/Tonemapped%20JPG/" + urllib.parse.quote(sky) + ".jpg",
            os.path.join(ASSETS, "textures", fname),
        ))
    for fname, url in PACKS.items():
        out.append((url, os.path.join(RAW, fname)))
    return out


def ground_jobs():
    out = []
    for mat, tid in AUSTIN_GROUND.items():
        info = json.loads(fetch(f"https://api.polyhaven.com/files/{tid}"))
        for key, suffix in (("Diffuse", "diff"), ("nor_gl", "nor"), ("arm", "arm")):
            f = info[key]["2k"]["jpg"]
            out.append((f["url"], os.path.join(ASSETS, "textures", f"{mat}_{suffix}.jpg")))
    for mat, aid in AMBIENTCG.items():
        out.append((f"https://ambientcg.com/get?file={aid}_2K-JPG.zip", os.path.join(RAW, "ambientcg", f"{aid}_2K-JPG.zip")))
    return out


def unpack_ambientcg():
    """Each ambientCG zip into the game's three maps: colour, OpenGL normal, and AO/roughness/metal."""
    from PIL import Image  # Pillow
    for mat, aid in AMBIENTCG.items():
        out = os.path.join(ASSETS, "textures", f"{mat}_arm.jpg")
        if os.path.exists(out):
            continue
        z = zipfile.ZipFile(os.path.join(RAW, "ambientcg", f"{aid}_2K-JPG.zip"))
        names = z.namelist()
        def part(tag):
            hit = [n for n in names if n.endswith(f"_{tag}.jpg")]
            return Image.open(z.open(hit[0])) if hit else None
        color, normal, rough, ao = part("Color"), part("NormalGL"), part("Roughness"), part("AmbientOcclusion")
        size = color.size
        color.convert("RGB").save(os.path.join(ASSETS, "textures", f"{mat}_diff.jpg"), quality=92)
        normal.convert("RGB").save(os.path.join(ASSETS, "textures", f"{mat}_nor.jpg"), quality=92)
        r = ao.convert("L") if ao else Image.new("L", size, 255)
        g = rough.convert("L")
        b = Image.new("L", size, 0)
        Image.merge("RGB", (r, g, b)).save(out, quality=92)


def soften_foundry_steel():
    """Baked lamps only light diffuse surfaces, so a fully metallic plate is black indoors. Keep a quarter of it."""
    from PIL import Image  # Pillow
    path = os.path.join(ASSETS, "textures", "steel_arm.jpg")
    r, g, b = Image.open(path).convert("RGB").split()
    if sum(b.resize((64, 64)).getdata()) / 4096 > 100:  # not done yet
        Image.merge("RGB", (r, g, b.point(lambda v: v // 4))).save(path, quality=92)


def main():
    if "--austin-ground" in sys.argv:
        # Only Austin's ground textures, nothing else.
        all_jobs = ground_jobs()
        total = 0
        for u, p in all_jobs:
            total += save(u, p)
        unpack_ambientcg()
        print(f"{len(all_jobs)} files checked, {total / 1e6:.1f} MB downloaded")
        return
    all_jobs = jobs() + ground_jobs()
    total = 0
    with cf.ThreadPoolExecutor(8) as ex:
        futs = {ex.submit(save, u, p): (u, p) for u, p in all_jobs}
        for fut in cf.as_completed(futs):
            try:
                total += fut.result()
            except Exception as e:
                print("FAILED", futs[fut], e, file=sys.stderr)
    for fname in MAP_SKIES:
        # The sources are 8K; macOS's sips brings them down to the size the game uses.
        path = os.path.join(ASSETS, "textures", fname)
        if os.path.getsize(path) > 8_000_000:
            subprocess.run(["sips", "-z", "2048", "4096", "-s", "formatOptions", "90", path], check=True, stdout=subprocess.DEVNULL)
    soften_foundry_steel()
    unpack_ambientcg()
    for fname in PACKS:
        if not fname.endswith(".zip"):
            continue
        dest = os.path.join(RAW, fname[:-4])
        if not os.path.isdir(dest):
            with zipfile.ZipFile(os.path.join(RAW, fname)) as z:
                z.extractall(dest)
    print(f"{len(all_jobs)} files checked, {total / 1e6:.1f} MB downloaded")


if __name__ == "__main__":
    main()
