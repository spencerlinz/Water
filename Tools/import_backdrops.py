#!/usr/bin/env python3
"""Imports the Water concept art picked for the game into Assets/backdrops (CC0, made for the game).

Usage: python3 -I Tools/import_backdrops.py <art/water-concept folder> [--menu <file in it>]

Reads the folder's game_picks.json ("menu": the main menu's picture, "loading": the loading screens' pictures with a
title and caption each) and writes, for each picture named there, a JPEG of it into Assets/backdrops (same size as
drawn, 1280x720, scaled to fill the screen in the game) and Assets/backdrops/index.json, which the game reads
(`Backdrops.swift`). Pictures it can't find are left out and said so; the game shows whatever the index lists. Run it
again when the list grows: pictures already there are kept, and ones no longer listed are removed.

The main menu is not concept art any more: it is the game's own morning sky (the weather's `sky_morning.jpg`, clouds
over a calm mirror of water), written here as menu_morning_sky.jpg and kept. --menu <file in the art folder> puts a
picture of the art back behind the menu instead (before, the game used out/fight/fight_17_last_outfit.png).

It never writes into the art folder: out/ is Grok Bot's record of what it drew.
"""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Assets", "backdrops")


SKY_MENU = "menu_morning_sky.jpg"


def sky_menu():
    """The menu's picture: the morning sky, the whole of it (the game fills the screen with its middle)."""
    dst = os.path.join(OUT, SKY_MENU)
    if not os.path.isfile(dst):
        src = os.path.join(HERE, "..", "Assets", "textures", "sky_morning.jpg")
        subprocess.run(["sips", "-z", "1600", "3200", "-s", "format", "jpeg", "-s", "formatOptions", "92", src,
                        "--out", dst], check=True, stdout=subprocess.DEVNULL)
    return SKY_MENU


def main():
    args = sys.argv[1:]
    menu = None
    if "--menu" in args:
        i = args.index("--menu")
        menu = args[i + 1]
        del args[i:i + 2]
    if len(args) != 1:
        print(__doc__)
        sys.exit(1)
    art = args[0]
    picks = json.load(open(os.path.join(art, "game_picks.json")))
    os.makedirs(OUT, exist_ok=True)
    wanted = {}

    def take(rel):
        src = os.path.join(art, rel)
        if not os.path.isfile(src):
            print("missing, left out:", rel)
            return None
        name = os.path.splitext(os.path.basename(rel))[0] + ".jpg"
        dst = os.path.join(OUT, name)
        if not os.path.isfile(dst) or os.path.getmtime(dst) < os.path.getmtime(src):
            subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "88", src, "--out", dst],
                           check=True, stdout=subprocess.DEVNULL)
        wanted[name] = True
        return name

    index = {"menu": None, "loading": []}
    if menu:
        index["menu"] = take(menu)
    else:
        index["menu"] = sky_menu()
        wanted[index["menu"]] = True
    for p in picks.get("loading", []):
        name = take(p["file"])
        if name:
            index["loading"].append({"file": name, "title": p["title"], "caption": p["caption"]})
    for f in os.listdir(OUT):
        if f.endswith(".jpg") and f not in wanted:
            os.remove(os.path.join(OUT, f))
            print("no longer listed, removed:", f)
    with open(os.path.join(OUT, "index.json"), "w") as fh:
        json.dump(index, fh, indent=1, ensure_ascii=False)
        fh.write("\n")
    print("menu:", index["menu"], "| loading:", len(index["loading"]))


main()
