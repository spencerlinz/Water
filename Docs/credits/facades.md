# Facade credits

The window units, door surrounds, cornices, plinth course, fire escapes, roller shutters and gutters that dress Austin's
buildings come from these Poly Haven models. All are **CC0** (public domain): no attribution is required, but here it is.

`Tools/build_facade_models.py` (run in Blender) cuts the pieces out of each kit, takes out door leaves (the doors
hung in the city's doorways are its own: `Tools/build_door_models.py`), decimates each piece into a near and a far version, and writes them with smaller copies of their
textures to `Assets/models/facade_kit/`.

| Model | Author | Licence | Link | Used for (pieces in `facade_kit.gltf`) |
| --- | --- | --- | --- | --- |
| Modular Urban Apartments Facade | James Ray Cock | CC0 | https://polyhaven.com/a/modular_urban_apartments_facade | sash windows with moulded heads (`win_sash`, `win_sash_pair`), plain sash windows (`win_plain`, `win_plain_pair`), the classical door surround (`door_classic`), the dentil cornice (`crown`), string course (`cornice`), plinth course (`plinth`); textures `apt_objects`, `apt_trim1`, `apt_trim2` |
| Modular Factory Facade | James Ray Cock | CC0 | https://polyhaven.com/a/modular_factory_facade | steel factory windows (`win_steel`, `win_steel_wide`), the recessed steel door surround (`door_steel`), parapet coping (`coping`); textures `fac_windows`, `fac_trim1`, `fac_garage`, `fac_doors` |
| Modular Fire Escape | Juniix | CC0 | https://polyhaven.com/a/modular_fire_escape | platforms, railings, hatch rail, stairs and drop ladder (`fe_*`); textures `fe_01`, `fe_02` |
| Rollershutter Door | MP | CC0 | https://polyhaven.com/a/rollershutter_door | roller shutter housing and curtain over doors (`rs_door_box`, `rs_door_curtain`), with and without graffiti; textures `rs_door`, `rs_door_graffiti` |
| Rollershutter Window 01 | MP | CC0 | https://polyhaven.com/a/rollershutter_window_01 | roller shutter housing and curtain over shop windows (`rs_window_box`, `rs_window_curtain`), with and without graffiti; textures `rs_window`, `rs_window_graffiti` |
| Modular Metal Gutter | Maxim Domnin | CC0 | https://polyhaven.com/a/modular_metal_gutter | eaves gutters and their end caps (`gutter`, `gutter_end`), down pipes, swan necks, shoes and clamps (`pipe`, `pipe_bend`, `pipe_shoe`, `pipe_clamp`); texture `gutter` |

Downloaded (not used): Rollershutter Window 02 and 03 (MP, CC0), fetched with the others by `Tools/fetch_swap_assets.py`.

The rest of the facade dressing is drawn with textures the game already had (see `CREDITS.md`): parapet caps, quoins,
string courses, corner boards and storefront frames use the city's `dressed`, `concrete`, `white`, `wood`, `metal`,
`iron` and `steel` materials. Glass, blinds, curtains, the rooms seen through windows from afar and the weathering
(grime at the foot of walls, streaks under sills and parapets) are drawn by the shaders in `Shaders/Facades.msl`:
original work, CC0.
