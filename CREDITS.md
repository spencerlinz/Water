# Asset credits

Third-party assets are public domain (CC0 1.0) unless a row says otherwise. CC0 needs no attribution;
it is listed here so the sources stay traceable. CC BY 4.0 assets are allowed too: each one is credited
here by author, title and link, as that license requires. Nothing under a non-commercial, no-derivatives
or no-redistribution license is used.

| Source | What | Where it is used | License |
| --- | --- | --- | --- |
| [Poly Haven](https://polyhaven.com) | 22 scanned 3D models (service pistol, bolt-action rifle, crates, barrels, barriers, covered car, ...) | `Assets/models/` | CC0 |
| [Poly Haven](https://polyhaven.com) | 12 PBR ground and wall texture sets | `Assets/textures/` | CC0 |
| [Poly Haven](https://polyhaven.com) and Sketchfab (CC BY 4.0) | The scanned props that replace the decor kits' box pieces (furniture, street furniture, cover, vehicles...): every source, author, link and licence is in [Docs/credits/props.md](Docs/credits/props.md) | `Assets/models/` (`props.json`) | CC0 / CC BY 4.0 |
| [Poly Haven](https://polyhaven.com) | Austin's ground: [withered grass](https://polyhaven.com/a/withered_grass) (`drygrass`), [aerial asphalt 01](https://polyhaven.com/a/aerial_asphalt_01) (`asphalt`), [concrete pavement](https://polyhaven.com/a/concrete_pavement) (`sidewalk`) | `Assets/textures/` | CC0 |
| [ambientCG](https://ambientcg.com) | Austin's ground: [Grass004](https://ambientcg.com/view?id=Grass004) (`turf`), [Ground105](https://ambientcg.com/view?id=Ground105) (`caliche`); AO and roughness packed into the ARM map by `Tools/fetch_assets.py` | `Assets/textures/` | CC0 |
| [Poly Haven](https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky) | Kloofendal 48d Partly Cloudy sky (tonemapped) | `Assets/textures/sky.jpg` | CC0 |
| [Poly Haven](https://polyhaven.com/a/qwantani_dusk_2_puresky) | Qwantani Dusk 2 sky (tonemapped, downscaled): the Foundry map | `Assets/textures/sky_foundry.jpg` | CC0 |
| [Poly Haven](https://polyhaven.com) | Foundry map models: [overhead crane](https://polyhaven.com/a/overhead_crane), [hanging industrial lamp](https://polyhaven.com/a/hanging_industrial_lamp) | `Assets/models/` | CC0 |
| [Poly Haven](https://polyhaven.com) | Foundry map textures: [brick wall 10](https://polyhaven.com/a/brick_wall_10) (`sootbrick`), [metal plate 02](https://polyhaven.com/a/metal_plate_02) (`steel`, metalness reduced by `Tools/fetch_assets.py`), [rusty painted metal](https://polyhaven.com/a/rusty_painted_metal) (`wagon`), [worn asphalt](https://polyhaven.com/a/worn_asphalt) (`cinder`) | `Assets/textures/` | CC0 |
| [Poly Haven](https://polyhaven.com/a/kloofendal_28d_misty_puresky) | Kloofendal 28d Misty sky (tonemapped, downscaled): the Cloister map | `Assets/textures/sky_cloister.jpg` | CC0 |
| Made for this game | The weather's skies (overcast, rain, thunderstorm, and night over a city), painted by `Tools/make_weather_skies.py` | `Assets/textures/sky_overcast.jpg`, `sky_rain.jpg`, `sky_storm.jpg`, `sky_city_night.jpg` | CC0 |
| Made for this game | The neon signs of the night streets (made-up names, drawn as glass tubes by `Tools/make_neon_signs.py`; letter shapes traced from fonts that come with macOS) | `Assets/textures/neon_signs.jpg` | Original work |
| [Poly Haven](https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky), [Poly Haven](https://polyhaven.com/a/qwantani_dusk_2_puresky) | Morning and golden-hour skies: the midday and Foundry skies above, turned and colour-graded by `Tools/make_weather_skies.py` | `Assets/textures/sky_morning.jpg`, `sky_golden.jpg` | CC0 |
| Made for this game | Every sky as the game now draws it: worked out by `Shaders/Gfx/SkyBake.msl` from the recipes below. The sky pictures above are no longer drawn; their names still say which recipe a map or a weather uses | `Assets/skies.json` | CC0 |
| [Poly Haven](https://polyhaven.com) | Cloister map models: [gothic statue](https://polyhaven.com/a/gothic_statue), [clay planter pot](https://polyhaven.com/a/planter_pot_clay), [wine barrel](https://polyhaven.com/a/wine_barrel_01), [wooden lantern](https://polyhaven.com/a/wooden_lantern_01) | `Assets/models/` | CC0 |
| [Poly Haven](https://polyhaven.com) | Cloister map textures: [cobblestone floor 08](https://polyhaven.com/a/cobblestone_floor_08) (`cobble`), [white sandstone bricks 03](https://polyhaven.com/a/white_sandstone_bricks_03) (`ashlar`), [monastery stone floor](https://polyhaven.com/a/monastery_stone_floor) (`flagstone`), [sandstone blocks 08](https://polyhaven.com/a/sandstone_blocks_08) (`dressed`), [white rough plaster](https://polyhaven.com/a/white_rough_plaster) (`limewash`), [aerial grass rock](https://polyhaven.com/a/aerial_grass_rock) (`lawn`) | `Assets/textures/` | CC0 |
| [Poly Haven](https://polyhaven.com/a/forest_leaves_03) | Forest leaves 03, resized and tinted for the Cloister map's trees and hedges | `Assets/textures/leaf_*.jpg`, `Assets/models/cl_*/textures/leaf_diff.jpg` | CC0 |
| Made for this game | Cloister map roofs, arches, arcades, columns, fountain, wells, bell, doors, headstones, rose window, cypresses, olives and hedges, generated by script, with the `shade` and `linen` textures | `Assets/models/cl_*/`, `Assets/textures/shade_*.jpg`, `Assets/textures/linen_*.jpg` | CC0 |
| Made for this game | The battle royale dropship: a four-engined high-wing transport with its ramp lowered, its six-bladed propeller, and their paint, glass and trim textures, generated by `Tools/blender/build_dropship.py` | `Assets/models/dropship/`, `Assets/models/dropship_prop/` | CC0 |
| Made for this game | Mech Royale's bombers: a twin-engined delta-wing fighter-bomber with its bombs, generated by `Tools/blender/build_bomber.py` and painted with the dropship's textures | `Assets/models/bomber/`, `Assets/models/bomber_bomb/` | CC0 |
| Made for this game | Picture books of a fireball, a burst of smoke and a flame: fluid simulations run and rendered in Blender, lit from six sides, by `Tools/gfx/fx_sim.py`, packed by `Tools/gfx/fx_pack.py` | `Assets/fx/` | CC0 |
| Made for this game, **Built with Fish Audio** | The announcer (every kind of match, zombie mode's night and waves included): a voice designed from a written description with [Qwen3-TTS VoiceDesign](https://huggingface.co/Qwen/Qwen3-TTS-12Hz-1.7B-VoiceDesign) (Apache 2.0), then performing the lines with [Fish Audio Drama 3](https://huggingface.co/fishaudio/drama-3) (Fish Audio Community License v1.0), both run on this Mac. No real person's voice was cloned. The model weights are not shipped. | `Assets/audio/announcer/` | Fish Audio Community License: "Built with Fish Audio" |
| [MakeHuman](http://www.makehumancommunity.org) via the [MPFB](https://static.makehumancommunity.org/mpfb.html) Blender extension | Character bodies, faces, skin, eyes, brows, lashes, hair (afro01, ponytail01, short02, bob02, long01), trousers and boots; the face and body targets and the skins and eye colours the character creator offers (`Tools/blender/build_custom.py`) | `Assets/human/` | CC0 |
| [Quaternius, "Animated Human"](https://opengameart.org/content/animated-human-low-poly) | Animation clips, retargeted onto the MakeHuman skeleton | `Assets/human/soldier.json` | CC0 |
| [Quaternius, "Universal Animation Library" (Standard)](https://quaternius.itch.io/universal-animation-library) | Idle, walk, jog, crouch, jump, landing, hit and death clips (the `UAL_` clips), retargeted onto the MakeHuman skeleton | `Assets/human/soldier.json` | CC0 |
| [nisu, "M4A1 Assault Rifle"](https://opengameart.org/content/m4a1-assault-rifle) (originally from 3DModelsCC0) | M4 carbine mesh and PBR textures | `Assets/models/m4_carbine/` | CC0 |
| [LonesomeDucky, "AKM"](https://opengameart.org/content/akm) | AK mesh and PBR textures | `Assets/models/ak_rifle/` | CC0 |
| [SirDraco65, "Desert Eagle"](https://opengameart.org/content/desert-eagle-0) | Desert Eagle mesh and PBR textures | `Assets/models/desert_eagle/` | CC0 |

| [Poly Haven](https://polyhaven.com) and [ambientCG](https://ambientcg.com) | Austin's vegetation and limestone: bark, leaf, grass and weed sets, scanned shrubs, weeds and rock faces, built into trees, shrubs, grass cards and ledges by `Tools/build_austin_trees.py`, `Tools/render_tree_sprays.py` and `Tools/build_veg_scans.py` | `Assets/vegetation/`, `Assets/models/ls_*` | CC0, but the bald cypresses' wood and the palm's collision are from CC BY 4.0 models by BaptisteBerard and PlantCatalog; full list in [Docs/credits/vegetation.md](Docs/credits/vegetation.md) |
| [Poly Haven](https://polyhaven.com) | 65 scanned props for the decor kits (furniture, kitchen, office, workshop, street, yard, waterfront), decimated into three levels by `Tools/blender/build_props.py` | `Assets/models/` | CC0; full list in [Docs/credits/props.md](Docs/credits/props.md) |
| [Poly Haven](https://polyhaven.com) | Modular urban apartment and factory facades, fire escape, roller shutters and gutters, cut into window units and trim by `Tools/build_facade_models.py` | `Assets/models/facade_kit/` | CC0; full list in [Docs/credits/facades.md](Docs/credits/facades.md) |

CC BY 4.0 models from Sketchfab (vehicles, cypress, palm and further props) are fetched with `Tools/fetch_sketchfab.py`
and credited in [Docs/credits/props.md](Docs/credits/props.md) and [Docs/credits/vegetation.md](Docs/credits/vegetation.md)
when they are used: author, title, link and "CC BY 4.0" for each.

The MP5 (`Assets/models/mp5_smg/`), M249 (`Assets/models/m249_lmg/`) and frag grenade (`Assets/models/frag_grenade/`) are modelled and textured from scratch by
`Tools/blender/build_weapons.py`, which also prepares the three guns above.

The sights a gun can be fitted with at a buy station (`Assets/models/optic_*`: holographic, red dot, and
the handgun's small red dot) are modelled and textured from scratch by `Tools/build_optics.py`, and are CC0.

The battle royale's loot on the ground (`Assets/models/loot_*`: the ammo cans, the marksman cartridges, the box of shotgun shells, the three shield
plates, the patch kit, the med pack, the shield cell, the shield pack and the cash) is modelled and textured from scratch by
`Tools/build_loot.py`, and is CC0.

The piloted mech (`Assets/models/mech_*`: its pelvis, cockpit hull, thigh, shin, foot, the chaingun arm and its barrels,
and the rocket-pod arm, with `mech_parts.json` saying where their joints are) is original work, modelled and textured
from scratch by `Tools/build_mech.py`, and is CC0.

What the mechs' surfaces are worked over with (`Assets/textures/mech_grunge.png`, wear and dirt, and
`Assets/textures/mech_decals.png`, their stencils, hull numbers and the figures on their cabs' displays) is generated by
`Tools/gfx/make_mech_textures.py` (`Tools/gfx/make_mech_numbers.py` places the numbers); the rails, rungs, cable, cans and hoses on the first mech and the ANVIL
(`Assets/models/mech_*_kit/`, `Assets/models/anvil_*_kit/`, `mech_kits.json`) by `Tools/gfx/make_mech_kits.py`. Both are
original work, CC0.

The FN FAL battle rifle (`Assets/models/fal_rifle/`: an L1A1-pattern FAL with oiled wood furniture, a parkerized
receiver, its folding carry handle and cocking handle on the left, the 20-round magazine as a part of its own for the
reload, the slotted flash hider, and its eight finishes) and the 6x PSO-style sniper scope on its side mount
(`Assets/models/optic_sniper/`) are original work, modelled and textured from scratch by `Tools/build_fal.py` (on the
framework of `Tools/build_launchers.py`), with the finishes painted by `Tools/build_weapon_skins.py`, and are CC0. No
free CC0 FAL was found to use instead.

The second piloted mech, the ANVIL (`Assets/models/anvil_*`: its pelvis and segmented waist, the hull with its ribbed
dome canopy and two sensor eyes, thigh, shin, splayed claw foot, upper arm, the hexagonal fist with its plasma cannon,
and the shoulder rocket box, with `anvil_parts.json` saying where their joints are), drawn from a sketch by the game's
players, is original work, modelled and textured from scratch by `Tools/build_mech_anvil.py`, and is CC0.

The two anti-mech shoulder weapons and their rounds (`Assets/models/rocket_launcher/`, `Assets/models/grenade_launcher/`,
`Assets/models/rocket_projectile/`, `Assets/models/launcher_grenade/`: an 84 mm recoilless launcher with its fire-control
sight, a six-shot revolver 40 mm grenade launcher with its reflex sight, the rocket and the grenade in flight) are
original work, modelled and textured from scratch by `Tools/build_launchers.py`, and are CC0.

The shotguns and their shell (`Assets/models/pistol_shotgun/`, `Assets/models/pump_shotgun/`,
`Assets/models/auto_shotgun/`, `Assets/models/shotgun_shell/`: a double-barrelled 12-gauge howdah-style break-action
pistol with walnut furniture and its barrels as a part of their own for the reload, a pump-action with a tube magazine
and its pump forend as a part of its own, an original select-fire automatic with a railed handguard and its box magazine
as a part of its own, and a red 12-gauge shell) are original work, modelled and textured from scratch by
`Tools/build_shotguns.py` (on the framework of `Tools/build_launchers.py`), and are CC0.

The rail attachments (`Assets/models/ugl_launcher/`, `Assets/models/weapon_light/`, `Assets/models/weapon_light_pistol/`,
`Assets/models/laser_module/`: an underbarrel 40 mm grenade launcher, a tube weapon light for a side rail, a compact
pistol light and a laser aiming module, the lenses and the emitter each a material of its own) are original work,
modelled and textured from scratch by `Tools/build_attachments.py`, and are CC0.

The combat knife every soldier carries for the quick melee (`Assets/models/combat_knife/`, with
`Assets/models/combat_knife.json` saying where its grip and point are): a 7-inch clip-point blade with a blackened finish,
a fuller, a swedge and a bright sharpened edge, an oval steel guard, a grip of stacked leather washers and a steel pommel,
is original work, modelled and textured from scratch (geometry, albedo, roughness/metal and normal atlases) by
`Tools/build_knife.py`, and is CC0. Rebuild with `python3 -I Tools/build_knife.py .` (needs numpy and Pillow).

The windows and shop fronts of the city's buildings (`Assets/models/window_kit/`: 23 units of frames, sashes, sills,
lintels, arches, shutters, flower boxes, awnings and signboards) are original work, modelled from scratch by
`Tools/build_window_models.py`, and are CC0. Their signs (`signs.png`, by `Tools/build_window_signs.py`) are for made-up
shops, set in fonts that come with macOS.

The anti-mech suit and its weapons are original work, modelled and textured from scratch by `Tools/build_suit_kit.py`
(with `Tools/suitlib.py` and `Tools/build_suit_fit.py`), and are CC0: the left-hand machine pistol (`Assets/models/uzi/`),
the right-hand rocket pistol, its four-round drum and its rocket (`Assets/models/rocket_pistol/`,
`Assets/models/rocket_pistol_drum/`, `Assets/models/suit_rocket/`), the mech's forearm blade and its bracket
(`Assets/models/mech_sword/`, `Assets/models/mech_sword_mount/`, `Assets/models/mech_sword.json`), the thruster pack
(`Assets/models/suit_thruster/`), and the helmet and armour plates fitted to each character (`Assets/models/suit_*_<id>/`,
their shared textures `Assets/textures/suit_*.jpg`, and `Assets/human/suit.json`). Rebuild with
`python3 -I Tools/build_suit_kit.py .` (needs numpy and Pillow).

The sound effects are the project's own, made from nothing but arithmetic: most ahead of time by `Tools/sfx/make.py` (kept in
`Assets/audio/sfx/`), the rest in code at launch (`Slipstream/Engine/Audio.swift`, `ZombieAudio.swift`). No recordings are used. Any sound
listed in `Assets/audio/sfx/generated.json` was instead made with the sound editor (`Tools/sound_editor`) by Stability AI's
[Stable Audio 3 Small SFX](https://huggingface.co/stabilityai/stable-audio-3-small-sfx), run on this Mac, from the prompt
listed there, under the [Stability AI Community License](https://stability.ai/license) (outputs owned by the user; the
model is not shipped).

The characters' shirts, vests, pouches, packs, straps, scarf, headgear, gloves and camouflage are generated by
`Tools/blender/build_soldiers.py`, as are the gear's nylon, webbing and paint textures, the shirt creases and the baked
occlusion. It also paints each character's MakeHuman brows and lashes, and stubble, into their own copy of their skin
(`Assets/human/textures/skin_*.jpg`).

The first-person arms are cut from the same MakeHuman bodies by `Tools/blender/build_fp_arms.py`, which also makes
their gloves, glove textures, sleeves, cuffs and the ripstop cloth texture.

To re-download and rebuild everything: `python3 -I Tools/fetch_assets.py`, then
`python3 -I Tools/convert_assets.py`, then download the Universal Animation Library from the page above (itch.io,
free) and unzip it into `Tools/raw/universal_animation_library/`, then (with Blender and MPFB installed)
`/Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P Tools/blender/convert_ual.py -- "Tools/raw/universal_animation_library/Universal Animation Library[Standard]/Unreal-Godot/UAL1_Standard.glb" Tools/raw/ual_clips.json`,
then `/Applications/Blender.app/Contents/MacOS/Blender -b -P Tools/blender/build_soldiers.py`, then
`/Applications/Blender.app/Contents/MacOS/Blender -b -P Tools/blender/build_fp_arms.py`, and
`/Applications/Blender.app/Contents/MacOS/Blender -b --disable-autoexec -P Tools/blender/build_weapons.py`.

The character creator's soldier (`Assets/human/custom*`, `Assets/human/textures/hd_custom_*`) is built by
`Tools/blender/build_custom.py -- --palette attackers` and then `-- --palette defenders`: the same kit as Reyes and Varga
on a body every face and body slider starts from, with the sliders' morph targets, skins cleared of MakeHuman's painted
hair, and hair, beards and brows as masks the game colours.

The music on the dropship (`Assets/audio/dropship_music.m4a`) is the game owner's own recording, supplied for the game.
The music in the menus and the lobby (`Assets/audio/lobby_music.m4a`, "CLM4S") was supplied by the game owner for the game.
Every other sound, the dropship's engines among them, is made in code (`Engine/Audio.swift`).

The city's doors (`Assets/models/doors/`: eleven pairs of leaves with their frames, thresholds, hinges, handles, lamps and
number plates, each at three distances) are original work, modelled from scratch by `Tools/build_door_models.py` (run in
Blender), and so are their textures (`Assets/textures/doors/`: grain, wear, brush marks, and the sheet of made-up signs,
stickers, shop names and numerals) by `Tools/build_door_textures.py` (needs numpy and Pillow). Both are CC0.

The battle royale's buy station (`Assets/models/buy_station/`, `Assets/models/buy_station_beacon/` and
`Assets/models/buy_station.json`) is made by `Tools/build_buy_station.py`: original work, CC0, its cabinet, skid, cases,
fuel can, sign, beacon, touchscreen picture, stickers and weathering all generated by the script. Its deck tiles Poly
Haven's [metal plate](https://polyhaven.com/a/metal_plate) scan (CC0, read from `Assets/textures/metal_*`), and the rain
streaks on its paint follow Poly Haven's [rusty painted metal](https://polyhaven.com/a/rusty_painted_metal) (CC0, `wagon`).

The natural ground (`Assets/textures/ground/`: cliff, pavement, gravel, scree, caliche, soil and leaf litter, and the noise
they are mixed by) is made by `Tools/blender/build_ground_scatter.py` and `Tools/build_ground.py`: original work, CC0, its
stones, clods, beds, cracks and stains all modelled or computed by the scripts. The leaves in it are cut from ambientCG's
[LeafSet009](https://ambientcg.com/view?id=LeafSet009) and [LeafSet030](https://ambientcg.com/view?id=LeafSet030) (CC0), and
the fine grain of the bare rock follows Poly Haven's [rock face 01](https://polyhaven.com/a/rock_face_01) (CC0).

The finishes of rooms (`Assets/textures/rooms/`: floorboards, planks, carpet tile, ceiling tile, paint, terrazzo, stone, vinyl,
glazed tile, veneer, wallpaper, block, roof deck, a rug, a concrete floor and beadboard) are original work, drawn from
nothing but noise by `Tools/gfx/interior_textures.py`, and are CC0.
