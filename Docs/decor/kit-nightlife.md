# Kit: nightlife

Bars, pubs, music venues, dance clubs, pool halls, taprooms and lounges, plus a beer garden and a door queue for the
pavement outside. Built for Sixth Street and Rainey, but any building that is a bar, club or venue can use it. Everything is
`KitNightlife.<function>`. Colours: dark woods, red/black/green/blue upholstery, black stage gear, and pale "lit" tints
(unshaded boxes, so they glow against dim rooms) for neon, LED, bottles and the dance floor.

Shared options: `Finish` (`.walnut .mahogany .oak .black`) for wood and paint, `Upholstery` (`.red .black .green .blue .tan`),
`Felt` (`.green .blue .red`), `NeonKind` (`.cocktail .beer .note .open .arrow`). Neon tints: `neonPink neonYellow neonBlue
neonOrange neonViolet neonMint neonCyan`.

## Room furnishers

All take `(_ room: DecorRoom, _ ctx: DecorContext)`, work for any room size and shape (they use the room's long wall as the
frame, fall back to a smaller layout, or place nothing if a door/stair/loot area is in the way), use `ctx.rng`, place only
through `ctx.placer(...)`, keep a lane at least 1 m wide through the middle, and put cover (counters, booth backs, tables) between
lanes. Ceiling height is read from the room (lamps, truss and mirror ball stay under it). Note that a real door keeps clear
about 5 m wide and 3 m deep inside it: tiny rooms (under about 5 x 5 m) mostly end up with a few pieces along the far wall.

| Function | What it does | Good for |
| --- | --- | --- |
| `furnishBar` | Back bar and counter with stools (a drink rail if shallow) on a long wall, booths (or banquettes) on the opposite wall, pool table and rows of high and barrel tables in the middle, jukebox, dartboard, pinball, keg rack at the ends, neon, posters, pendant lamps | Any bar or pub from 3 x 3 m to 40 x 25 m; best 7 x 5 m and up |
| `furnishMusicVenue` | Stage with band gear, truss lights and curtain on a wall (short wall in a long room), mixing desk in the crowd, bar at the far wall or side, tables along the sides, scattered barrel tables for cover in big rooms, merch table, mirror ball, neon. Under about 5 x 5.5 m it builds a bar instead | Live venues, Rainey and Sixth Street clubs, 8 x 6 m and up |
| `furnishDanceClub` | DJ booth with speaker towers and light towers, lit checker dance floor in front (as large as the door area allows), mirror ball, bar (far wall, side or rail), banquettes (with cocktail tables when 11 m wide), velvet rope, neon. Under 6 x 5.5 m it builds a lounge | Clubs, 9 x 7 m and up |
| `furnishPoolHall` | Arcade machines along the back wall, rows of pool tables with lamps (1.2 m cue room), bar or shuffleboard and foosball at the front, banquettes, dartboard, jukebox, cue rack | Pool halls and game rooms, 6 x 5 m and up |
| `furnishTaproom` | Tap bar with keg racks beside it, rows of communal long tables with benches, barrel tables along the walls, strings of bulbs across, neon | Breweries and beer halls, 5 x 5 m and up (kegs and barrel tables below) |
| `furnishLounge` | Small bar or island bar (large rooms), banquettes with cocktail tables, booths and high tables, pendants, jukebox, neon | Cocktail lounges and hotel bars, 3 x 3 m and up |
| `furnishBackroom` | Keg racks, kegs and crate stacks along the walls (or amps, speaker stack and a banquette in a green room), a merch table in bigger rooms; middle left clear | Storerooms, cellars, backstage, any size |

## Arrangements (outdoors)

Both stand on the ground under each piece (through `ctx.outdoors`), are refused by roads, buildings, water, slopes and other
sections' ground, and return how many pieces were placed. `(x, z)` is the middle of the back edge and `turn` the way the area faces
(+v runs that way).

| Function | What it does | Good for |
| --- | --- | --- |
| `furnishBeerGarden(_ ctx, x:, z:, turn:, width:, depth:) -> Int` | Drink rail along the back, a grid of long tables, high tables and barrel tables, kegs and a keg rack along the front, string lights between poles | Patios behind or beside bars, 6 x 5 m and up |
| `furnishDoorQueue(_ ctx, x:, z:, turn:, length: = 5) -> Int` | Door podium with lit board and a velvet-rope line running out from it | The pavement outside a venue door (turn faces out) |

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint and
builds only if it fits, returning whether it did. Back at v = 0, facing +v, centred on u = 0, unless noted. Box counts exclude
beams (rails, ropes, tubes). "Lit" parts are non-solid unshaded boxes. Pieces that already contain stools or gear reserve their
whole area, so the extras are never placed separately next to them.

### Bars

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `bar(_ p, length: 4, finish:, stools: true, opening: 1, taps: true, upholstery:)` | ±length/2 × 0...2.3 (2.85 with stools), 2.4 m | counter 1.1 m: full crouch cover; 0.9 m gap at one end (`opening` 1 right, -1 left, 0 none) | back bar + bartender walkway + counter + stools, about 80 boxes. The centrepiece of a bar |
| `barIsland(_ p, length: 3.6, finish:, upholstery:)` | ±length/2 × 0...2.75, 2.2 m | counter 1.1 m, solid | freestanding, stools both sides, glass rack overhead, about 64 boxes. Large lounges |
| `barCounter(_ p, length: 3, finish:, taps: false)` | ±length/2 × 0...0.78, 1.1 m | 1.1 m solid | counter only; customer side +v; foot rail |
| `backBar(_ p, length: 3, finish:)` | ±length/2 × 0...0.58, 2.4 m | cabinet 0.95 m | mirror, 3 shelves of bottles (lit) |
| `drinkRail(_ p, length: 2.4, stools: 3, finish:, upholstery:)` | ±length/2 × 0...0.95, 1.6 m | none | wall ledge with stools facing the wall; for rooms too small for a bar |
| `barStool(_ p, back: false, upholstery:)` | ±0.22 × 0...0.44, 0.76 m (1.08 backed) | low | 5 boxes |
| `barStools(_ p, count: 4, spacing: 0.65, back:, upholstery:)` | ±count x spacing/2 × 0...0.44 | low | a row |

### Seating and tables

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `booth(_ p, bays: 2, finish:, upholstery:)` | ±1.04 × 0...(0.12 + 0.85 x bays), backs 1.25 m | high backs: good cover | U-shaped, open at +v, 1 to 3 bays; about 21 boxes |
| `banquette(_ p, length: 2.4, finish:, upholstery:)` | ±length/2 × 0...0.56, 1.05 m | low | wall bench |
| `cocktailTable(_ p, poufs: 2, upholstery:, finish:)` | ±0.85 × 0...1.0 (1.45 with 3 poufs), 0.62 m | none | low round table with poufs |
| `highTable(_ p, stools: 2, finish:, upholstery:)` | ±0.85 × 0...1.1 (1.65 with 3 or more stools), 1.07 m | chest-high pedestal | 0 to 4 stools |
| `barrelTable(_ p, finish: .oak)` | ±0.42 × 0...0.84, 1.05 m | solid round, chest-high | 4 boxes; cheapest cover in the kit |
| `longTable(_ p, length: 2.4, benches: true, finish:)` | ±length/2 × 0...1.75, 0.75 m | low | beer-hall table with two benches |

### Stage and sound

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `stage(_ p, width: 6, depth: 3.5, height: 0.8, steps: 1, trussY: 2.7, curtain: true, band: false)` | ±width/2 (+0.95 each side with a step) × 0...depth, deck 0.8 m | deck low; speakers on it 2 m | deck, step (`steps` 1 right, -1 left, 0 none), curtain along the wall, truss with par cans at `trussY` (non-solid; keep under the ceiling). `band: true` adds drums, 2 amps, mic stands, monitors and speaker stacks on the deck (about 73 boxes); gear cannot be placed on a stage with the separate pieces, because the stage takes the footprint |
| `speakerStack(_ p, tiers: 2)` | ±0.4 × 0...0.65, 0.75 / 1.42 / 1.9 m | solid; tall stacks are cover | PA sub with 0 to 2 cabinets on top |
| `monitorWedge(_ p)` | ±0.32 × 0...0.45, 0.38 m | none (non-solid) | low at front |
| `ampStack(_ p)` | ±0.4 × 0...0.4, 1.05 m | medium | cab with head |
| `drumKit(_ p)` | ±1.1 × 0...1.5, 1.6 m to the crash | core 0.6 m solid | on a rug; drummer at the back |
| `micStand(_ p)` | ±0.2 × 0...0.4, 1.65 m | none | non-solid |
| `mixingDesk(_ p)` | ±0.85 × 0...0.9, 0.92 m | low | faces +v; the stage is at -v |
| `djBooth(_ p, width: 2.6, tintA:, tintB:)` | ±(width/2 + 0.2) × 0...1.65, console 1.1 m | 1.1 m solid: chest cover | on a 0.25 m riser with lit front, decks, mixer, laptop |

### Games and machines

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `poolTable(_ p, felt:, lampY: 1.95, ceiling: 3, finish:)` | ±1.4 × 0...1.5, rails 0.87 m | waist-high | long side along u, hanging lamp (non-solid); pass the room's ceiling height; leave 1.2 m round it |
| `cueRack(_ p)` | wall, none | none | non-solid, always builds |
| `dartboard(_ p, oche: true)` | board on the wall, checks ±0.35 × 0...0.2 | none | non-solid; throw line drawn 2.37 m out |
| `jukebox(_ p, tint:)` | ±0.45 × 0...0.6, 1.55 m | solid, tall | lit front |
| `arcadeCabinet(_ p, tint:)` | ±0.38 × 0...0.8, 1.85 m | solid, tall | lit screen and marquee |
| `pinball(_ p, tint:)` | ±0.38 × 0...1.4, 0.96 m (backbox 1.92) | medium | backbox at the back |
| `shuffleboard(_ p, finish:)` | ±2.15 × 0...0.65, 0.8 m | long waist-high cover | |
| `foosball(_ p)` | ±0.75 × 0...0.85, 0.9 m | waist-high | |

### Signs, door, kegs, lights

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `neonSign(_ p, kind: .cocktail, tint:, y: 1.9, size: 1)` | wall, none | none | square board with beam tubes; non-solid; always builds |
| `posterWall(_ p, width: 2.4, height: 1.6, y: 0.9)` | wall, none | none | non-solid, always builds |
| `velvetRope(_ p, length: 3)` | ±(length/2 + 0.15) × 0...0.3, posts 1.04 m | posts only | ropes do not collide |
| `doorPodium(_ p, tint:)` | ±0.95 × 0...0.7, podium 1.1 m | low | podium, stool, lit board |
| `merchTable(_ p)` | ±1.0 × 0...0.95, table 0.78 m | low | banner behind |
| `keg(_ p, band:)` | ±0.25 × 0...0.5, 0.64 m | low | steel keg |
| `kegRack(_ p, cols: 3, tiers: 2)` | ±(cols x 0.23 + 0.05) × 0...0.55, 0.62 m per tier | 1.3 m with two tiers | about 30 boxes |
| `bottleCrates(_ p)` | ±0.45 × 0...0.35, 0.6 m | low | |
| `discoBall(_ p, y: 2.5, ceiling: 3, size: 0.45)` | hangs, none | none | non-solid; always builds |
| `lightTower(_ p, height: 2.4)` | ±0.5 × 0...0.5, 2.4 m | thin pole | lit lens colours |
| `danceFloor(_ p, width: 4, depth: 4, tintA:, tintB:)` | ±width/2 × 0...depth, 3 cm | none | lit checker tiles, non-solid, takes no walking gap |
| `stringLights(_ p, length: 6, y: 2.7, posts: true)` | poles at u ±length/2 (0.2 m each) | none | wire and bulbs non-solid; `posts: false` hangs from existing walls and reserves nothing |
| `pendantLamps(_ p, count: 3, spacing: 1.2, y: 2.05, ceiling: 3, tint:)` | hangs, none | none | non-solid; always builds |

Pieces marked "always builds" place nothing on the floor and do not check the area, so call them after the furniture.

## Tips for section decorators

- For a building that is a bar, club or venue call one furnisher per room, e.g. `KitNightlife.furnishMusicVenue(room, ctx)` for the big
  ground-floor room and `furnishBackroom` for small side rooms; upper floors suit `furnishLounge` or `furnishBar`.
- Do not use `bar(...)` and then `barStool` next to it: the bar already has stools and reserves their space.
- Pass the room's real ceiling to `poolTable(ceiling:)`, `pendantLamps(ceiling:)` and `discoBall(ceiling:)` (`room.height`).
- Outdoors, `furnishBeerGarden` needs open ground about 6 x 5 m; the arrangement refuses roads, slopes and buildings itself.

## Pictures

`--decor-gallery nightlife <dir>`: one slot per piece (named after the function), plus rooms `furnishBar`, `furnishMusicVenue`,
`furnishDanceClub`, `furnishPoolHall`, `furnishTaproom`, `furnishLounge` at small (about 9 x 7 m) and large (18 x 12 m), `furnishBackroom`
small and large, `furnishBeerGarden` and `furnishDoorQueue` (shown on flat ground). In the gallery rooms the door keep-clear
(5 x 6 m at the front) hides part of every room: that is what real doors do too.
