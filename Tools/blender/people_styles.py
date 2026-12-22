"""What each of the eight wears: their colours (linear), patches, beard and kit, for build_operator.py, and the sleeves of
their first-person arms, for build_fp_arms.py. Muted, as real cloth is; their side shows in what is sewn and strapped on.
"""
import numpy as np

# Team colours, on armbands, panels and patches: how friend is told from foe at a glance.
ORANGE, BLUE = [0.50, 0.135, 0.022], [0.026, 0.125, 0.40]
STYLES = {
    # Attackers: earth colours.
    "rook": {"colours": {"NAVY": [0.074, 0.056, 0.041], "KNIT": [0.050, 0.042, 0.035], "TROUSERS": [0.086, 0.068, 0.051],
                         "CORDURA": [0.046, 0.041, 0.036], "WEBBING": [0.060, 0.053, 0.045], "HELMET": [0.050, 0.044, 0.037],
                         "LEATHER": [0.042, 0.034, 0.028], "BOOT_NYLON": [0.045, 0.040, 0.034], "HAIR": [0.050, 0.036, 0.026]},
             "patches": ("ROOK", "A POS|04", "FREE COMPANY", "FC|04", "BREACH"), "headset": True, "beard": 0.2,
             "head": "balaclava", "back": "charges", "side": "shells"},
    "sable": {"colours": {"NAVY": [0.245, 0.182, 0.118], "KNIT": [0.150, 0.112, 0.072], "TROUSERS": [0.220, 0.165, 0.108],
                          "CORDURA": [0.150, 0.106, 0.062], "WEBBING": [0.175, 0.128, 0.078], "HELMET": [0.15, 0.11, 0.07],
                          "LEATHER": [0.115, 0.074, 0.044], "BOOT_NYLON": [0.150, 0.110, 0.070], "HAIR": [0.016, 0.013, 0.012]},
              "camo": [([0.120, 0.078, 0.046], 0.055, 0.57, 1.7), ([0.165, 0.150, 0.092], 0.045, 0.58, 1.4), ([0.052, 0.038, 0.027], 0.030, 0.655, 2.2)],
              "patches": ("SABLE", "O NEG|21", "FREE COMPANY", "FC|21", "SCOUT"), "headset": True, "beard": None, "sleeve": "rolled",
              "head": "none", "scarf": "bandana", "bag": 0.014, "back": "slim", "side": "zip", "knees": False},
    "kade": {"colours": {"NAVY": [0.205, 0.155, 0.098], "KNIT": [0.185, 0.140, 0.088], "TROUSERS": [0.118, 0.090, 0.062],
                         "CORDURA": [0.088, 0.080, 0.050], "WEBBING": [0.110, 0.098, 0.064], "HELMET": [0.066, 0.062, 0.042],
                         "LEATHER": [0.105, 0.062, 0.034], "BOOT_NYLON": [0.100, 0.076, 0.048], "HAIR": [0.022, 0.019, 0.017]},
             "patches": ("KADE", "B NEG|09", "FREE COMPANY", "FC|09", "DEMO"), "headset": False, "beard": 0.3, "sleeve": "rolled",
             "head": "beanie", "back": "satchel", "side": "zip", "knees": True, "front": "grenades"},
    "varga": {"colours": {"NAVY": [0.128, 0.094, 0.058], "KNIT": [0.082, 0.068, 0.045], "TROUSERS": [0.128, 0.094, 0.058],
                          "CORDURA": [0.108, 0.084, 0.052], "WEBBING": [0.130, 0.102, 0.064], "HELMET": [0.110, 0.088, 0.056],
                          "BOOT_NYLON": [0.085, 0.064, 0.042], "LEATHER": [0.078, 0.048, 0.029], "HAIR": [0.024, 0.020, 0.017], "TAN": [0.90, 0.84, 0.78]},
              "camo": [([0.066, 0.066, 0.038], 0.060, 0.55, 1.6), ([0.058, 0.040, 0.027], 0.042, 0.61, 2.0), ([0.200, 0.158, 0.100], 0.028, 0.665, 1.5)],
              "patches": ("VARGA", "B POS|13", "FREE COMPANY", "FC|13", "RAIDER"), "headset": False, "beard": 0.86},
    # Defenders: slate, grey and navy.
    "hale": {"colours": {"NAVY": [0.062, 0.074, 0.094], "KNIT": [0.050, 0.058, 0.072], "TROUSERS": [0.058, 0.069, 0.088],
                         "CORDURA": [0.041, 0.044, 0.051], "WEBBING": [0.052, 0.056, 0.064], "HELMET": [0.050, 0.056, 0.068],
                         "LEATHER": [0.038, 0.036, 0.035], "BOOT_NYLON": [0.042, 0.043, 0.047], "HAIR": [0.082, 0.073, 0.064]},
             "patches": ("HALE", "A NEG|01", "COUNTER TERROR UNIT", "CTU|01", "ANCHOR"), "headset": True, "beard": 0.55, "goggles": False,
             "moustache": True, "back": "zip"},
    "mina": {"colours": {"NAVY": [0.150, 0.170, 0.200], "KNIT": [0.090, 0.104, 0.128], "TROUSERS": [0.130, 0.148, 0.176],
                         "CORDURA": [0.075, 0.086, 0.104], "WEBBING": [0.092, 0.104, 0.124], "HELMET": [0.080, 0.095, 0.120],
                         "LEATHER": [0.048, 0.050, 0.056], "BOOT_NYLON": [0.060, 0.066, 0.076], "HAIR": [0.020, 0.016, 0.015]},
             "camo": [([0.078, 0.092, 0.116], 0.050, 0.55, 1.5), ([0.225, 0.245, 0.272], 0.040, 0.615, 1.7), ([0.040, 0.048, 0.062], 0.030, 0.64, 2.2)],
             "patches": ("MINA", "AB POS|11", "COUNTER TERROR UNIT", "CTU|11", "MEDIC"), "headset": True, "beard": None, "head": "cap",
             "hair": "ponytail01", "front": "medic", "back": "medic", "side": "zip", "bag": 0.020},
    "osei": {"colours": {"NAVY": [0.090, 0.104, 0.122], "KNIT": [0.082, 0.094, 0.110], "TROUSERS": [0.064, 0.073, 0.087],
                         "CORDURA": [0.062, 0.070, 0.080], "WEBBING": [0.076, 0.085, 0.096], "HELMET": [0.092, 0.105, 0.122],
                         "LEATHER": [0.055, 0.045, 0.038], "BOOT_NYLON": [0.058, 0.060, 0.064], "HAIR": [0.082, 0.078, 0.074]},
             "camo": [([0.042, 0.050, 0.062], 0.030, 0.56, 4.5), ([0.150, 0.165, 0.182], 0.024, 0.66, 4.0)],
             "patches": ("OSEI", "O POS|30", "COUNTER TERROR UNIT", "CTU|30", "OVERWATCH"), "headset": False, "beard": 0.42, "sleeve": "rolled",
             "head": "boonie", "scarf": "shemagh", "bag": 0.014, "back": "slim", "side": "mags", "knees": "left"},
    "reyes": {"colours": {"NAVY": [0.036, 0.047, 0.074], "KNIT": [0.034, 0.043, 0.064], "TROUSERS": [0.036, 0.047, 0.074],
                          "CORDURA": [0.040, 0.043, 0.052], "WEBBING": [0.050, 0.054, 0.064], "HELMET": [0.040, 0.044, 0.053],
                          "LEATHER": [0.036, 0.034, 0.033], "BOOT_NYLON": [0.040, 0.041, 0.045]},
              "patches": ("REYES", "O POS|07", "COUNTER TERROR UNIT", "CTU|07", "POINT"), "headset": True, "beard": 0.24},
}


def camouflage(P, base, layers, fbm):
    """Cloth's colour at points in metres: `base`, with organic patches laid one over another, each (colour, size in
    metres, how rare, how much wider than tall)."""
    out = np.array(base, np.float64)
    for k, (colour, size, rare, wide) in enumerate(layers):
        q = P * np.array([1.0 / (size * wide), 1.0 / (size * wide), 1.0 / size]) + 31.7 * (k + 1)
        n = fbm(q, 3) + 0.10 * (fbm(P / 0.006 + 9.1 * k, 2) - 0.5)
        x = np.clip((n - (rare - 0.012)) / 0.024, 0, 1)
        cover = (x * x * (3 - 2 * x))[:, None]
        out = out * (1 - cover) + np.array(colour) * cover
    return out
