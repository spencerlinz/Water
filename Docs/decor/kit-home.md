# Kit: home

Living rooms and bedrooms: sofas and armchairs, coffee tables and TV stands, beds (single to king, bunks, a crib), wardrobes,
dressers, bookshelves, rugs, lamps, plants, a fireplace, a piano, wall art and mirrors. It belongs in houses, bungalows,
apartments, condos, dorms and hostels, hotel lounges, clubhouses, student lounges and any room that should read as lived in.
All pieces are indoor by default (`solid | detail | interior`); most also work on a porch or patio (the Placer then makes
`solid | small` boxes). Palette: upholstery tints on the cream `.linen` material, `Wood` finishes for wood.

Everything is built from boxes: a piece is typically 3 to 35 boxes (a sofa 15, a bed 13, a bookcase 15, a wall unit 27).
Tints and finishes are options: `tint:`/`blanket:`/`accent:` take a `CityTint` index; `wood:` takes `KitHome.Wood`
(`.oak` light, `.walnut` dark, `.painted` cream, `.ebony` near black).

## Room furnishers

All eight are `static func furnishX(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false)`. Call them once per room,
usually from `for room in record.allRooms`, then set `record.furnished = true`. They work on any room from about 3 x 3 m to
40 x 25 m and any aspect ratio: a room is cut into cells of 3 to 10 m and each cell is laid out on its own. They place only
through `ctx.placer(...)`, so the keep-clear areas (stairs, doors, doorways, loot) are respected; they also keep a lane
in front of every real door of a ground-floor room and a metre round loot (the map's own door patch is centred on the wall,
but a door moved past the stairs can sit outside it, and unreachable doors showed up in `--decor-check`). Tall pieces
(over about 1 m) are never put in front of an outside wall's windows: a low stand-in (dresser, low bookshelf) goes there
or nothing. Pieces use at most about a third of the floor (about 20 percent with `lean`), leaving lanes and a central
open space; chest-high cover comes from sofa backs with consoles, wall units, wardrobes, bookcases, bookcase islands, bunks.
Randomness is `ctx.rng` only. With `lean: true` there are no books on the shelves, no handles and no wall art, and fewer
pieces: about 35 percent fewer boxes.

| Function | What it does | Good for |
| --- | --- | --- |
| `KitHome.furnishLivingRoom(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false)` | A TV, wall unit or fireplace wall with shelves beside it, a sofa group facing it (sofa, rug, coffee table, armchairs, side table with lamp; floating with a console behind it in deep rooms, art above it when against a wall), bookshelves, a reading nook, plants and art. Rooms over about 10 m get one group per cell (every third cell a library corner) | Living rooms, front rooms, common rooms; 3.5 m and wider. About 270 boxes at 9 x 7 m, 680 at 16 x 11 |
| `KitHome.furnishBedroom(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false)` | The bed (single, double, queen or king by room size) head to the best wall with a nightstand and lamp each side, rug, art over the headboard, wardrobe and dresser run, vanity, reading nook, plants; a big room gets a second bed or a crib and a sitting area | Bedrooms, hotel rooms, guest rooms; 3 x 3 m and up. About 165 boxes at 8 x 6.5 m, 590 at 15 x 10 |
| `KitHome.furnishStudioFlat(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false)` | Sleeping and sitting areas alternating along the room (bed with wardrobes, sofa group facing a TV wall, ...) | Studio flats, lofts, condos, small apartments, 6 m and wider. About 265 boxes at 9 x 7 m |
| `KitHome.furnishDormitory(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false)` | Bays of three bunk beds with lockers between, heads to the long walls, gaps every bay to cross, and in a hall over 10 m back-to-back double rows of bunks down the middle. Tall see-through cover everywhere, plenty of lanes | Dorms, hostels, barracks, bunkhouses, a camp's sleeping hall; 5 m and up, best at 8 x 6 and larger. About 270 boxes at 10 x 8, 740 at 18 x 14 |
| `KitHome.furnishLounge(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false)` | A big common room: conversation groups of sofas and armchairs on rugs spread over the floor (also in the middle of the room, away from walls), walls of books, plants, bookcase islands back to back as tall cover, a piano in a big room | Hotel lobbies' lounges, clubhouses, student lounges, a big open living area; 8 m and up. About 330 boxes at 10 x 8, 1130 at 22 x 15 |
| `KitHome.furnishDen(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false)` | Walls of bookshelves, a reading nook (armchair, lamp, side table), sometimes a fireplace, two wing chairs round a low table on a rug in the middle, a piano in a big den, bookcase islands | Dens, studies, libraries at home, a quiet corner; 3.5 m and up. About 270 boxes at 9 x 7, 740 at 16 x 11 |
| `KitHome.furnishEntry(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false)` | A hall, landing or entry as narrow as 1.7 m: a coat rack, console tables with mirrors and lamps, plants and art against the long walls, a clear lane down the middle | Entrance halls, corridors, landings, narrow rooms. About 50 boxes at 9 x 2.4 |
| `KitHome.furnishHome(_ room: DecorRoom, _ ctx: DecorContext, lean: Bool = false)` | Picks one of the above by the room's size and shape, and the dice: under 1.7 m nothing, under 2.6 m an entry, 14 x 8 m and up a lounge, very long rooms a living room or studio, small rooms a bedroom or living room, the rest living room (40 percent), bedroom (30), studio (20) or den (10) | Anything in a house or apartment you do not want to choose for |

Typical use:

```swift
for r in ctx.buildings where r.purpose == .house || r.purpose == .apartment {
    for room in r.allRooms { KitHome.furnishHome(room, ctx, lean: true) }
    r.furnished = true
}
```

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its footprint plus `gap` (a
walking gap, 0.45 m by default; pass a small `gap:` such as 0.05 to set pieces side by side) and builds only if that fits.
Back of the piece at v = 0, facing +v, centred on u = 0 (the side table and the nightstand too). Heights are in metres.
Cover: "none" under 0.5 m (people step over), "low" 0.5 to 0.9, "chest" 1.0 to 1.4 (crouch behind), "tall" over 1.5.

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitHome.sofa(_ p: Placer, seats: Int = 3, tint: UInt8 = navy, accent: UInt8 = rust, gap: Float = 0.45)` | seats 2/3/4: ±0.86 / ±1.20 / ±1.54 × 0...0.95, 0.86 (arms 0.64); 13/15/17 boxes | low (back 0.86) | with a throw pillow; `KitHome.sofaWidth(seats:)` gives the width |
| `KitHome.sectional(_ p: Placer, chaiseRight: Bool = true, tint: UInt8 = grey, accent: UInt8 = mustard, gap: Float = 0.45)` | ±1.55 × 0...1.8, 0.86; 19 boxes | low | L-shaped, chaise on the right or left |
| `KitHome.armchair(_ p: Placer, tint: UInt8 = leather, wing: Bool = false, gap: Float = 0.45)` | ±0.48 × 0...0.9, 0.88 (wing 1.12); 10 (wing 12) boxes | low | `wing` gives a tall back with side wings |
| `KitHome.ottoman(_ p: Placer, width: Float = 0.7, depth: Float = 0.5, tint: UInt8 = rust, gap: Float = 0.45)` | ±width/2 × 0...depth, 0.43; 3 boxes | none | footstool |
| `KitHome.beanBag(_ p: Placer, tint: UInt8 = teal, gap: Float = 0.45)` | ±0.45 × 0...0.9, 0.62; 1 box | low | dome |
| `KitHome.coffeeTable(_ p: Placer, width: Float = 1.1, depth: Float = 0.6, wood: Wood = .oak, glass: Bool = false, gap: Float = 0.45)` | ±width/2 × 0...depth, 0.45; 8 (glass 9) boxes | none | magazines and a bowl on top |
| `KitHome.sideTable(_ p: Placer, wood: Wood = .oak, lamp: Bool = true, gap: Float = 0.45)` | ±0.25 × 0...0.5, 0.55 (lamp 0.99); 9 boxes | none | end table |
| `KitHome.nightstand(_ p: Placer, wood: Wood = .oak, lamp: Bool = true, gap: Float = 0.45)` | ±0.235 × 0...0.44, 0.55 (lamp 0.99); 10 boxes | low | two drawers |
| `KitHome.consoleTable(_ p: Placer, width: Float = 1.1, wood: Wood = .walnut, mirror: Bool = true, gap: Float = 0.45)` | ±width/2 × 0...0.3, 0.82 (vase 1.0); 10 boxes | low | hall table; `mirror` hangs a thin mirror 1.15 to 2.05 m (not solid) |
| `KitHome.tvStand(_ p: Placer, width: Float = 1.5, wood: Wood = .walnut, tv: Bool = true, gap: Float = 0.45)` | ±width/2 × 0...0.46, 0.53 (with TV 1.1); 14 boxes | low, chest with the TV | |
| `KitHome.entertainmentCenter(_ p: Placer, width: Float = 2.6, wood: Wood = .walnut, gap: Float = 0.45)` | ±width/2 (2.2...3.2) × 0...0.47, 2.0; 27 boxes | tall | towers of cabinets and shelves round a TV bay |
| `KitHome.bookshelf(_ p: Placer, width: Float = 0.9, height: Float = 1.9, wood: Wood = .oak, books: Bool = true, gap: Float = 0.45)` | ±(width/2 + 0.01) × 0...0.34, height; 15 boxes at 1.9 m, 11 at 0.9 | tall at 1.9; chest at 1.2; low at 0.9 | shelves of colourful books; height 0.9 to 2.1 |
| `KitHome.wardrobe(_ p: Placer, width: Float = 1.2, wood: Wood = .oak, mirror: Bool = false, gap: Float = 0.45)` | ±(width/2 + 0.015) × 0...0.62, 2.04; 7 boxes (8 with mirror) | tall | 2 doors, 3 over 1.45 m wide; `mirror` on the last door |
| `KitHome.dresser(_ p: Placer, width: Float = 1.3, wood: Wood = .oak, mirror: Bool = true, gap: Float = 0.45)` | ±(width/2 + 0.012) × 0...0.5, 0.86; 20 boxes | low | `mirror` hangs a thin mirror to 1.95 m (not solid); without it a vase and a lamp stand on top |
| `KitHome.tallboy(_ p: Placer, wood: Wood = .walnut, gap: Float = 0.45)` | ±0.412 × 0...0.46, 1.26; 16 boxes | chest | five drawers |
| `KitHome.vanity(_ p: Placer, wood: Wood = .painted, tint: UInt8 = blush, gap: Float = 0.45)` | ±0.45 × 0...1.05, table 0.76, stool 0.47; 16 boxes | low | dressing table, wall mirror to 1.8 m (not solid), stool pulled out |
| `KitHome.hallTree(_ p: Placer, wood: Wood = .walnut, tint: UInt8 = charcoal, gap: Float = 0.45)` | ±0.42 × 0...0.38, 1.9; 13 boxes | tall but thin | entry bench with coat rack and coats |
| `KitHome.bed(_ p: Placer, size: BedSize = .queen, blanket: UInt8 = navy, wood: Wood = .oak, gap: Float = 0.45)` | single ±0.555 × 0...2.14; double ±0.78 × 0...2.14; queen ±0.88 × 0...2.24; king ±1.03 × 0...2.29; mattress 0.52 (blanket 0.57), headboard 1.0; 12 to 13 boxes | low (headboard end chest) | head at v = 0; `KitHome.bedFootprint(size)` gives (w, d) |
| `KitHome.bunkBed(_ p: Placer, blanket: UInt8 = forest, wood: Wood = .walnut, gap: Float = 0.45)` | ±0.52 × 0...2.15, 1.78; 22 boxes | tall, see-through (mattresses at 0.3 and 1.1 m) | head at v = 0, ladder at the foot; sleeps two |
| `KitHome.crib(_ p: Placer, wood: Wood = .painted, blanket: UInt8 = mustard, gap: Float = 0.45)` | ±0.36 × 0...1.3, 1.05; 35 boxes | low (slatted) | the priciest piece in boxes; use sparingly |
| `KitHome.rug(_ p: Placer, width: Float = 2.4, depth: Float = 1.7, style: RugStyle = .border, tint: UInt8 = blush, accent: UInt8 = navy)` | ±width/2 × 0...depth, 1.4 cm; 1 to 5 boxes | none, not solid | `.plain .border .stripes .round`. **Reserves nothing**: it only checks the room edge and the stairs, doors and loot, so lay it under furniture before or after. False when it does not fit: try a smaller one |
| `KitHome.floorLamp(_ p: Placer, arc: Bool = false, shade: UInt8 = 3, gap: Float = 0.3)` | ±0.22 × 0...0.42, 1.75; arc ±0.2 × 0...1.1, 2.0; 3 boxes (arc plus 2 beams) | none | the arc reaches 1.1 m out over a sofa |
| `KitHome.tableLamp(_ p: Placer, y: Float = 0.55)` | 0.26 round, 0.44 above `y`; 3 boxes | none | **Reserves nothing** (not a floor piece): stand it on a surface you placed, `tableLamp(p.moved(u, v, y: 0.75), y: 0)` |
| `KitHome.pottedPlant(_ p: Placer, size: Float = 1.0, pot: UInt8 = 10, gap: Float = 0.3)` | square 0.5 × size (0.52 at 1.0) at v 0...0.52, height 0.96 × size up to size 1.1, 1.5 × size above; 4 to 5 boxes | none (leaves are not solid; the pot is) | size 0.6 (desk) to 1.8 (a palm) |
| `KitHome.fireplace(_ p: Placer, width: Float = 1.8, height: Float = 2.4, brick: Bool = true, gap: Float = 0.45)` | ±(width/2 + 0.15) × 0...0.82, to `height` (keep it under the ceiling, `room.height - 0.4`); 10 boxes | tall | brick chimney breast, mantel at 1.17, hearth; `brick: false` is stone |
| `KitHome.piano(_ p: Placer, wood: Wood = .ebony, gap: Float = 0.45)` | ±0.77 × 0...1.34, 1.26; 22 boxes | chest | upright piano with its bench pulled out |
| `KitHome.aquarium(_ p: Placer, wood: Wood = .ebony, gap: Float = 0.45)` | ±0.61 × 0...0.43, 1.3; 15 boxes | chest | fish tank on a cabinet |
| `KitHome.roomDivider(_ p: Placer, panels: Int = 3, wood: Wood = .walnut, tint: UInt8 = sage, gap: Float = 0.45)` | ±(panels × 0.275) × -0.01...0.22, 1.7; 17 boxes at 3 panels | tall, blocks sight | folding screen, zig-zags 0.16 m; a free-standing sight-line breaker |
| `KitHome.wallArt(_ p: Placer, width: Float = 0.9, height: Float = 0.7, y: Float = 1.3, style: ArtStyle = .landscape, seed: Int = 0)` | ±width/2 × 0...0.04, bottom at `y`; 2 to 4 boxes | none, not solid | `.landscape .abstract .poster .mirror`. Checks the wall strip is free of doors, stairs and furniture but reserves nothing: **check windows yourself** (a picture over a window hangs in the hole) |

Constants: upholstery `KitHome.cream sand grey charcoal navy sage forest rust leather blush mustard plum denim teal`
(`CityTint` indices, multiplied into cream linen), palettes `KitHome.upholstery`, `KitHome.accents`, `KitHome.woods`.

## Notes for section decorators

- Rooms are laid out wall by wall; the pieces that must sit next to each other (a bed with two nightstands, a TV unit between
  bookcases) are reserved as one run with 0.15 m of gap, so a furnisher is the easy way to get a coherent room. To mix your own
  pieces with a furnisher's, place yours first (they are respected), or furnish a room and leave the rest for your own pieces:
  what the furnisher did not use is free.
- Do not put several pieces side by side with the default `gap`: each takes 0.45 m round itself, so the second one will be
  refused. Pass `gap: 0.05` to set pieces together, or place a run yourself.
- `--decor-check`: a whole district of 405 two-floor bungalows furnished with `furnishHome` gave 0 blocked floors, with and
  without `lean`. Cost: 110 000 boxes with `lean: true`, 160 000 without, for 405 buildings (about 270 and 400 per building):
  the section budget is 18 000, so furnish only the buildings that matter or use `lean`, and prefer the small rooms.
- Everything is `detail` (drawn within about 210 m) and `interior` for the dim light; the engine is cheap (0.25 s for those
  405 buildings).
- Upholstery tints are chosen from `KitHome.upholstery` by `ctx.rng`; the same seed gives the same rooms.

## Pictures

`--decor-gallery home <dir>` writes `row1.png` (everything from afar) and one picture per slot:

- Pieces: `sofa 2 and 3 seats`, `sofa 4 seats`, `sectional`, `armchairs`, `ottomans and bean bags`, `coffee tables`,
  `side tables and nightstands`, `tv stands`, `entertainment center`, `bookshelves`, `wardrobes`, `dressers and tallboy`,
  `beds single and double`, `beds queen and king`, `bunk bed and crib`, `rugs`, `floor lamps`, `potted plants`,
  `fireplace`, `piano`, `vanity and hall tree`, `aquarium and screen`, `wall art`.
- Furnished rooms, each a small and a large one (the gallery puts a door at the middle of the front edge, which keeps
  its 5 x 6 m patch clear, so the front of each room is empty): `living room`, `bedroom`, `studio flat`, `dormitory`,
  `lounge`, `den`, `entry hall`, `auto` (`furnishHome`).
