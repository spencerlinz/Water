"""Downloads the CC0 source models and textures for the realism swap into Tools/raw/ (not shipped as they are: each
is decimated, given LODs and converted before it goes into Assets/).

    python3 -I Tools/fetch_swap_assets.py

Poly Haven models as glTF (2K textures for plants, rocks and facades, 1K for props) into Tools/raw/polyhaven/<id>/,
and ambientCG texture sets as 2K JPG zips into Tools/raw/ambientcg/. Everything here is CC0.
"""
import concurrent.futures as cf
import json
import os
import sys
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "Tools", "raw")
UA = {"User-Agent": "GameAssets/1.0"}

POLYHAVEN = {
    "vegetation": ["shrub_02", "shrub_03", "shrub_04", "weed_plant_02", "dandelion_01", "jacaranda_tree", "rock_face_01"],
    "facades": ["modular_urban_apartments_facade", "modular_factory_facade", "modular_fire_escape", "rollershutter_door",
                "rollershutter_window_01", "rollershutter_window_02", "rollershutter_window_03", "modular_metal_gutter"],
    "street": ["street_lamp_02", "fire_hydrant", "modular_street_seating", "modular_electricity_poles",
               "modular_electric_cables", "water_manhole_cover", "security_camera_01", "concrete_road_barrier_02"],
    "home": ["sofa_02", "sofa_03", "ArmChair_01", "modern_arm_chair_01", "Ottoman_01", "CoffeeTable_01",
             "modern_coffee_table_01", "side_table_01", "ClassicNightstand_01", "wooden_bookshelf_worn", "drawer_cabinet",
             "modern_wooden_cabinet", "Television_01", "television_02", "modern_ceiling_lamp_01", "desk_lamp_arm_01",
             "vintage_day_bed"],
    "kitchen_office_shop": ["electric_stove", "vintage_microwave", "dining_table", "dining_chair_02", "bar_chair_round_01",
                            "metal_stool_01", "metal_office_desk", "classic_laptop", "projector_screen",
                            "standing_chalkboard_01", "CashRegister_01", "steel_frame_shelves_01", "steel_frame_shelves_02",
                            "steel_frame_shelves_03", "wooden_display_shelves_01", "boombox"],
    "industrial_yard_water": ["metal_tool_chest", "tool_cart", "hand_truck", "portable_generator", "portable_welding_cart",
                              "old_drill_press", "modular_airduct_rectangular_01", "modular_airduct_circular_01",
                              "wooden_picnic_table", "outdoor_table_chair_set_01", "planter_box_01", "planter_box_02",
                              "planter_box_03", "modular_chainlink_fence", "modular_wooden_pier", "lifebuoy",
                              "life_jacket", "ocean_buoy"],
}
HIGH_RES = {"vegetation", "facades"}

AMBIENTCG = ["Foliage001", "Foliage003", "Foliage006", "Foliage007", "Foliage008",
             "LeafSet009", "LeafSet010", "LeafSet026", "LeafSet030",
             "Bark001", "Bark006", "Bark012", "Bark014"]


def fetch(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=300) as r:
        return r.read()


def save(url, path):
    if os.path.exists(path) and os.path.getsize(path) > 0:
        return 0
    os.makedirs(os.path.dirname(path), exist_ok=True)
    data = fetch(url)
    with open(path + ".part", "wb") as f:
        f.write(data)
    os.replace(path + ".part", path)
    return len(data)


def jobs():
    out = []
    for group, names in POLYHAVEN.items():
        res = "2k" if group in HIGH_RES else "1k"
        for name in names:
            g = json.loads(fetch(f"https://api.polyhaven.com/files/{name}"))["gltf"][res]["gltf"]
            d = os.path.join(RAW, "polyhaven", name)
            out.append((g["url"], os.path.join(d, name + ".gltf")))
            for rel, inc in g.get("include", {}).items():
                out.append((inc["url"], os.path.join(d, rel)))
    for aid in AMBIENTCG:
        out.append((f"https://ambientcg.com/get?file={aid}_2K-JPG.zip", os.path.join(RAW, "ambientcg", f"{aid}_2K-JPG.zip")))
    return out


def main():
    all_jobs = jobs()
    total, failed = 0, 0
    with cf.ThreadPoolExecutor(6) as ex:
        futs = {ex.submit(save, u, p): p for u, p in all_jobs}
        for fut in cf.as_completed(futs):
            try:
                total += fut.result()
            except Exception as e:
                failed += 1
                print("FAILED", futs[fut], e, file=sys.stderr)
    print(f"{len(all_jobs)} files, {total / 1e6:.0f} MB downloaded, {failed} failed")


if __name__ == "__main__":
    main()
