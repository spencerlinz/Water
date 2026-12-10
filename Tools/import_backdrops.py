#!/usr/bin/env python3
"""Imports the Water concept art picked for the game into Assets/backdrops (CC0, made for the game).

Usage: python3 -I Tools/import_backdrops.py <art/water-concept folder> [--menu <file in it>]

Reads the folder's game_picks.json ("menu": the main menu's picture, "loading": the loading screens' pictures with a
title and caption each) and writes, for each picture named there, a JPEG of it into Assets/backdrops (same size as
drawn, 1280x720, scaled to fill the screen in the game) and Assets/backdrops/index.json, which the game reads
(`Backdrops.swift`). Pictures it can't find are left out and said so; the game shows whatever the index lists. Run it
again when the list grows: pictures already there are kept, and ones no longer listed are removed.

--menu picks the menu's picture instead of the list's first choice: the game uses out/fight/fight_17_last_outfit.png,
one of the list's alternates, because the logo's SYLVARA lands on open sky there (on the first choice it covers the
machine's head).

It never writes into the art folder: out/ is Grok Bot's record of what it drew.
"""
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Assets", "backdrops")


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
    if menu or picks.get("menu"):
        index["menu"] = take(menu or picks["menu"]["file"])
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
