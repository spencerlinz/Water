# Kit: art

The wall art drawn by Grok Imagine (`art/austin-wall-art/`), imported by `Tools/import_wall_art.py` into `Assets/art/`
(58 pictures: 20 murals, 14 gig posters, 8 billboards, 16 shop signs; each in its own style, no text). A picture is a
panel: a thin box whose chosen faces show it (`CityArt`, `Placer.art`). Make the panel the picture's shape
(`KitArt.aspect(layer)` is width over height). Pictures are paint and paper: not solid, except billboards.

`DecorArt` (run after the sections) already puts murals on warehouse walls, posters between shop windows where the bars
and music are, picture signs over shop doors and billboards on roofs over roads. Sections can add more with the pieces
below. Pick pictures with `CityArt.pictures("mural" | "poster" | "billboard" | "sign")` or `CityArt.layer("mural_09_longhorn")`.

| Function | Footprint, height | Notes |
| --- | --- | --- |
| `KitArt.mural(_ p, _ layer, height:, y0:)` | height × aspect wide, 2 cm proud of the wall | Back at v = 0 against the wall's outer face |
| `KitArt.poster(_ p, _ layer, height: 0.9, y0: 1.25)` | 0.9 m tall | Pasted flat on a wall |
| `KitArt.posterRow(_ p, _ layers, height:, y0:, gap:)` | side by side, centred on u = 0 | A venue's wall or a hoarding |
| `KitArt.bladeSign(_ p, _ layer, size: 0.9, y0: 2.7)` | sticks out 1.2 m from the wall | Two-sided, on an iron bracket; over a door |
| `KitArt.wallSign(_ p, _ layer, size: 1.1, y0: 2.6)` | flat, framed | Over a shopfront |
| `KitArt.billboard(_ p, _ layer, width: 9, lift: 4)` | width × 1.6 m, legs behind | On a roof or a lot; the board is solid cover |

`--decor-gallery art <dir>` shows every picture; `--art-shots <dir>` shows some of each kind where the art pass put them.
