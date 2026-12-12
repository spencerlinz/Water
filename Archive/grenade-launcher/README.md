# The grenade launcher (retired)

A six-shot revolver 40 mm launcher, carried in the launcher slot in a battle royale on a map with mechs, firing the frag
grenades its carrier had. Retired on 2026-12-12 when guns got an underbarrel 40 mm launcher from the gunsmith
(`Slipstream/Game/Attachments.swift`): on the AK, the M4, the R-12 pump and the AUTO-12. The underbarrel fires the same
grenade at the same speed (`Launchers.grenadeSpeed`), from the frags carried, as this did.

Nothing here is in the build or the app bundle.

- `models/grenade_launcher/` — the model, moved out of `Assets/models`. `Tools/build_launchers.py` still builds it
  (`GUNS`); building it puts it back in `Assets/models`.
- `icons/gun_grenade_launcher.png` — its inventory icon (Grok Bot's), moved out of `Assets/icons`; its `index.json` entry
  was `"gun_grenade_launcher": {"w": 384, "h": 116, "tint": false}`.
- `code/Launchers.swift`, `code/BotLaunchers.swift` — both files as they were, with its firing (the `else` branch of
  `launcherLogic`) and bots that used it (lobbed at mechs, led ahead of them).
- `code/Pieces.swift` — its `WeaponDef`, its loot, its row at a buy station, its HUD lines.

What stays in the game: `WeaponKind.grenadeLauncher` (raw 9) and its `WeaponDef`, so that every other kind keeps its
number on the wire and in saved skins; `Explosive.grenadeLauncher` and `RoyaleShopItem.grenadeLauncher`, likewise. It is
`WeaponKind.retired`: never found, sold or given. Its shot sound's slot is the underbarrel launcher's thump.

To bring it back: move the model and icon back, restore the `index.json` entry, the loot line in `Royale.scatterLoot`, the
buy station row in `RoyaleShop.royaleShop`, and the `else` branch of `launcherLogic`.
