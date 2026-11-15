"""Downloads the CC BY 4.0 Sketchfab models the game uses, as glTF zips, into Tools/raw/sketchfab/.

Sketchfab only hands out downloads to a signed-in account, so this runs with YOUR API token, which you can find at
https://sketchfab.com/settings/password (API Token). Run it yourself in a terminal:

    SKETCHFAB_TOKEN=xxxxxxxx python3 -I Tools/fetch_sketchfab.py

The token is only sent to api.sketchfab.com and is never written anywhere. Each model's licence and author are read
from Sketchfab and saved beside it (Tools/raw/sketchfab/<uid>.json) for CREDITS.md; a model whose licence isn't
CC BY 4.0 or CC0 is skipped.
"""
import json
import os
import sys
import urllib.error
import urllib.request

MODELS = {
    # Vehicles
    "20f9af9b8a404d5cb022ac6fe87f21f5": "generic passenger car pack (comrade1280)",
    "8ff2a13f30914932a70c7950cfa58465": "generic civil service vehicles pack (comrade1280)",
    # Trees
    "feb56a05db3546d390d0957e03cf48a3": "bald cypress (BaptisteBerard)",
    "dca97787b1b24fd8a0fb6bb536e383e3": "great bald cypress (BaptisteBerard)",
    "94e5b980cb164cc6a8d56a3d5a004580": "Mexican fan palm (PlantCatalog)",
    # Street
    "9752f598cc5541acb3de07150d1a4ae4": "street asset pack 01 (crazyyuan)",
    "27a6775c51e44bfda8e1ac8725eb3e9e": "street and city props (spookyghostboo)",
    "f3eb47d02e2e4ab290e66752fa354b48": "street asset pack (vmatthew)",
    # Cover
    "772f4be391a245f699c54e6cf157c58d": "shipping container",
    "989ea7f01b924859b3484ee27103e8d9": "dumpster (YJ_)",
    "ab21217481094e9a84f989e71fd56a59": "hesco barrier",
    # Kitchen, office, nightlife
    "ebc5742566c1443183790d43f1b3e324": "kitchen furniture (nkilstrup)",
    "0b01a398fe1649aaacd6ebdf85bf5d6c": "kitchen appliances (nkilstrup)",
    "16c1a779bb0a4055a26367741d39e059": "office assets (EvanPetrov)",
    "e0b938c0c2e74eb794a49ebde2543977": "pool table",
    # Industrial, rooftop, yard
    "8ab650b3982243f8b661142de50f79c9": "forklift",
    "0bf1acaa6f1d4a9bb38cfc91fd115f9c": "HVAC unit (kubassa)",
    "53535fc3005741758c35a4b7227aaff5": "rooftop ventilation kit (Darko3DArt)",
    "99f8e23e8d38459eb75a82d5092251af": "BBQ grills",
    "fee40d7bf3e24de5b694d7aa3486066a": "abandoned playground",
}

OK_LICENCES = {"by", "cc0"}
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Tools", "raw", "sketchfab")


def get(url, token=None):
    headers = {"User-Agent": "GameAssets/1.0"}
    if token:
        headers["Authorization"] = f"Token {token}"
    with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=120) as r:
        return r.read()


def main():
    token = os.environ.get("SKETCHFAB_TOKEN", "").strip()
    if not token or token == "paste_your_token_here":
        sys.exit("Set SKETCHFAB_TOKEN to your own Sketchfab API token: sign in at sketchfab.com, open\n"
                 "https://sketchfab.com/settings/password and copy the \"API Token\" there into the command.")
    os.makedirs(OUT, exist_ok=True)
    for uid, what in MODELS.items():
        zip_path = os.path.join(OUT, f"{uid}.zip")
        if os.path.exists(zip_path):
            print("have", what)
            continue
        info = json.loads(get(f"https://api.sketchfab.com/v3/models/{uid}"))
        lic = (info.get("license") or {}).get("slug", "")
        if lic not in OK_LICENCES:
            print(f"SKIPPED {what}: licence is {lic or 'unknown'}")
            continue
        meta = {"uid": uid, "name": info.get("name"), "author": (info.get("user") or {}).get("displayName"),
                "author_url": (info.get("user") or {}).get("profileUrl"), "url": info.get("viewerUrl"),
                "license": (info.get("license") or {}).get("label")}
        try:
            links = json.loads(get(f"https://api.sketchfab.com/v3/models/{uid}/download", token))
        except urllib.error.HTTPError as e:
            if e.code == 401:
                sys.exit("Sketchfab refused the token (401): check it's the API Token from "
                         "https://sketchfab.com/settings/password, copied whole.")
            print(f"SKIPPED {what}: Sketchfab answered {e.code}")
            continue
        gltf = links.get("gltf")
        if not gltf:
            print(f"SKIPPED {what}: no glTF download offered")
            continue
        data = get(gltf["url"])
        with open(zip_path + ".part", "wb") as f:
            f.write(data)
        os.replace(zip_path + ".part", zip_path)
        with open(os.path.join(OUT, f"{uid}.json"), "w") as f:
            json.dump(meta, f, indent=2)
        print(f"got {what}: {len(data) / 1e6:.1f} MB, {meta['license']} by {meta['author']}")


if __name__ == "__main__":
    main()
