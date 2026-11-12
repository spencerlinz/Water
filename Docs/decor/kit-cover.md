# Kit: cover

Everything you hide behind in a fight: sandbag walls and nests, jersey barriers, concrete blocks and HESCO cells, tank
traps, shipping containers (closed, stacked, walk-in), dumpsters and skips, crate stacks, hay and tyres, low and broken
walls, rubble, a full construction site (scaffolding, hoarding, site trailer, excavator, material piles), and wrecks
(burnt car, flipped car, burnt truck). It is mostly an **outdoor** kit (streets, lots, yards, plazas, alleys, roofs),
with a room furnisher for barricaded rooms. Cover pieces are not furniture: use them to make a fight, then leave lanes.

Everything is `KitCover.<name>`; the code is `Slipstream/Game/Decor/Kits/KitCover.swift`.

## How to use it

- **Pieces** (`KitCover.sandbagWall(p, ...)`): take a `Placer`, reserve their own footprint, build only if it fits and
  return whether they did. The back of the piece is at v = 0, it faces +v, centred on u = 0. Seen from +v, you look at
  the "front". Containers, wrecks and the excavator are built **side-on**: long axis along u, doors / nose at +u.
- Every piece has a trailing `gap: Float = 0.45`: the walking room kept free round it. Outdoors the ground is a 1 m grid,
  so the effective gap is a bit larger. Raise it (0.9 to 1.2) where lanes matter; **pass 0.2 or less** when you
  deliberately want things to touch (the arrangements do this for barrier runs).
- **By name:** `KitCover.Piece` lists every piece with sensible default options. `KitCover.place(.dumpster, ctx, x, z,
  turn: 2, variant: n)` puts one **centred** on a world point, its front toward `turn` (0 faces +z, 1 -x, 2 -z, 3 +x).
  `KitCover.build(.dumpster, placer, variant:, gap:)` does the same on a placer you made (back at v = 0, not centred).
  `piece.size` is (half width, depth), `piece.height` a rough height. `variant` (any Int) varies colour and details
  deterministically; pass `ctx.rng.int(1000)`.
- **Arrangements** (below) are the quick way to do a whole job. They use `ctx.rng` and only place through `ctx`
  (so the keep-clear areas, other sections' ground, roads, water and loot are respected) and return how many things they built.
- Outdoor boxes are sunk 0.45 m into the ground so nothing floats on a slope. Indoors they stand on the floor.
- **Collision:** everything collides as its whole box (pyramids and cylinders too). Beams (scaffold rails, hedgehog
  arms, excavator boom, container rods) are drawn only. Sandbag walls, blocks of tyres and heaps use one invisible
  collision box plus drawn courses, so a bullet hits the heap, not each bag.
- **Cover values:** *low* is up to 0.9 m (you can shoot over it standing and hide only a prone or kneeling person; people
  are 1.22 m crouched), *chest* is 1.0 to 1.4 m (crouch behind it), *tall* is 1.8 m and up (blocks sight: stand behind it). A person mantles up to about
  3 m: containers (2.59 m), the 2 m scaffold deck, HESCO double and crate pyramids are things to climb and shoot from; the
  3.4 m blast wall and the stacks of containers are not.

### Tints and colours

`KitCover.Paint` has the tint indices the kit uses (`sand`, `dryGrass`, `olive`, `grey`, `light`, `orange`, `tar`, `yellow`,
`blue`, `paleBlue`, `darkGlass`, `mud`, `limestone`). `KitCover.Colour` (`.rust .blue .green .orange .grey .yellow .white`)
is the paint job for containers, dumpsters, skips, toilets and wrecks. Note that dark tints (6, 11, 48 to 55) turn
concrete and plain material very dark; the kit keeps to light ones on concrete.

## Arrangements

All are `@discardableResult static func ...(_ ctx: DecorContext, ...) -> Int` (the number of pieces or runs built) unless
noted. They cope with any size and shape of ground: whatever does not fit is skipped, never forced. None of them blocks a
door, the stairs, a doorway or loot (the areas refuse those footprints) and each leaves lanes.

| Function | What it does | Good for |
| --- | --- | --- |
| `KitCover.barricadeLine(_ ctx, from: float2, to: float2, kind: BarrierKind = .jersey, runLength: Float = 9, gapWidth: Float = 2.0, onRoad: Bool = false)` | A line of barriers from a to b (world x, z) in runs of `runLength` m with `gapWidth` m openings (0 for a solid wall). Kinds: `.jersey .jerseyTall .sandbag .blocks .hesco .lowWall .hay .tires .water .mixed`. A diagonal line steps along its dominant axis. `onRoad: true` allows roads (a roadblock) | Roadblocks and checkpoints across a street, fences between plazas, the front of a position, a line across a bridge approach |
| `KitCover.sandbagPosition(_ ctx, at: float2, turn: Int)` | A defensive position: sandbag nest facing `turn`, sandbag wings, ammo crates and drums behind it, hedgehogs and a pile in front. About 8 x 8 m; returns 0 if the nest does not fit | Corners of plazas, bridge heads, a hill top, a street junction, a perimeter |
| `KitCover.dressAlley(_ ctx, from: float2, to: float2, width: Float = 5.0, density: Float = 1.0)` | Dumpsters (some open), garbage heaps, crate stacks, drums and tyres pushed against both walls of an alley or back lane, nothing in the middle. `width` is the clear width (it finds each wall itself within about 1.5 m of the stated one); under 3.6 m only heaps and crates | Back lanes behind shops (Sixth Street, South Congress), service alleys, loading docks |
| `KitCover.cluster(_ ctx, at: float2, radius: Float, density: Float = 1.0, style: ClusterStyle = .mixed)` | A fight pocket: cover pieces on a ring (about 0.09 per m2 of the disc) facing outward, open ground in the middle, lanes between. Styles: `.urban .military .construction .junk .mixed` | An open plaza, a parking lot, a field next to loot, a street crossing, anywhere that needs "something to hide behind" |
| `KitCover.constructionSite(_ ctx, rect: WRect, fenced: Bool = true)` | A building site on a rectangle: hoarding round most of the edge with gaps to get in, a site trailer, toilets, skip, excavator, scaffolding (sheeted on big sites), sand and gravel piles, pipes, pallets of bricks, timber and cement, spools, jersey barriers, a container. Scales with area; best from about 20 x 20 m | Empty lots, a building going up beside a tower, campus works, the Mueller airfield |
| `KitCover.containerYard(_ ctx, rect: WRect)` | Rows of 6 m and 12 m containers one to three high with 3.6 m lanes between rows, a few open ones, loose crates and drums. Needs about 16 x 12 m | Docks, a rail yard (East Side), warehouse yards, airfield aprons |
| `KitCover.wreckField(_ ctx, at: float2, radius: Float, count: Int = 0)` | Burnt cars, a flipped car, a burnt truck, tyres, rubble, heaps and drums scattered in a disc (`count` 0 = by area). Reads as a scrapyard or an old fight | Scrapyards, an abandoned corner of a lot, the end of a road, under a highway, an emptied car park |
| `KitCover.dressLot(_ ctx, rect: WRect, theme: LotTheme)` | One call for a rectangle of open ground. Themes: `.construction .containers .junkyard .military .urban` | When you only know "this lot is a ..." |
| `KitCover.roofCover(_ roof: DecorRoof, _ ctx, density: Float = 1.0)` | Cover for a flat roof: low walls, crate stacks, sandbag and concrete barriers on a loose grid about 7 m apart, each turned a random way. Roofs 14 m each way also get a container. Placed through `ctx.placer(roof, ...)` so the hatch, stairs and loot stay clear | Every roof with `hasFlatRoofAccess`: roofs are fought over and are open to snipers: this gives people something to crouch behind |
| `KitCover.furnishRoom(_ room: DecorRoom, _ ctx, density: Float = 1.0)` | Barricades a room: crate stacks, ammo crates, sandbag walls, blocks, drums, pallets on a loose grid in the middle (0.9 m lanes), and a few pieces at most 1 m high against the walls so no window is blocked. Rooms from 4.5 x 4.5 m. Does not furnish: the caller decides | Warehouse floors, ground floors of shops being held, lobbies, a gutted building, hangars (use after or instead of the plain furniture) |

Notes for decorators:
- On roads (`barricadeLine(onRoad: true)`) the arrangement flips `ctx.space.allowRoad` for the call and restores it.
- The ring/lot arrangements pick random facings; run them early, before filling the ground with other kits, so there is
  room to find.
- Typical cost: `cluster` of radius 10 is about 9 pieces (200 to 400 boxes), a `constructionSite` of 40 x 30 is about
  60 pieces (700 boxes), a `containerYard` of 40 x 26 about 20 stacks (500 boxes), `roofCover` about 8 pieces (100 boxes).

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...options, gap: Float = 0.45) -> Bool`: it
reserves its own footprint and builds only if it fits, returning whether it did. "Boxes" counts boxes and beams (props
extra) for the default options.

### Sandbags and concrete

| Function | Footprint u x v, height | Cover | Notes |
| --- | --- | --- | --- |
| `sandbagWall(_ p, length: 3.0, height: 1.1, variant: 0)` | -L/2...L/2 x 0...0.62, 0.34 to 1.5 m | low at 0.5, chest at 1.1, tall at 1.5 | Stacked tapering courses, two tones; `variant` 0 sand, 1 olive, 2 grey. About 19 boxes (3 m x 1.1), 8 for 2 m x 0.5. Walls, line fronts, rooftops |
| `sandbagNest(_ p, width: 3.4, depth: 2.4, height: 1.15, variant: 0)` | -w/2...w/2 x 0...d, 1.15 m | chest, three-sided | U shape open toward +v, 2 ammo boxes inside. 48 boxes + 2 props. Positions, corners |
| `sandbagPile(_ p, variant: 0)` | -0.8...0.8 x 0...0.9, 0.5 m | low | A step of loose bags. 10 boxes. Ends of walls, filler |
| `jerseyBarrier(_ p, length: 3.0, tall: false, tint: 7)` | -L/2...L/2 x 0...0.6, 0.82 m (tall 1.07) | low (tall: chest) | Stepped profile, joined 3 m segments. 3 boxes per segment (4 tall). Roads, sidewalks, parking lots |
| `barrierChicane(_ p, segments: 3, tall: false)` | -W/2...W/2 x 0...2.0, W = 4n - 1, 0.82 m | low, staggered | Two rows with 1 m gaps people walk through diagonally. 9 boxes for 3. Street entrances |
| `concreteBlocks(_ p, length: 3.6, courses: 2, variant: 0)` | -L/2...L/2 x 0...0.6, 0.6 m per course (1 to 4) | low to tall | 1.2 x 0.6 x 0.6 m blocks, bricked; a top block is sometimes missing. About 3 boxes per course per 3.6 m. Barricades, yards |
| `hescoWall(_ p, cells: 3, double: false)` | -n*0.535...n*0.535 x 0...1.07, 1.37 m (double 2.74) | chest (double: tall, climbable) | Gabion cells with wire posts, sand on top. 14 boxes for 3 cells, 21 for 2 double. Military, perimeters, bridge heads |
| `blastWall(_ p, length: 2.4, height: 3.4)` | -L/2...L/2 x 0...1.5, 2.0 to 4.2 m | tall (blocks sight) | Inverted T section with a foot slab, 1.2 m segments. 2 boxes per segment. Splits an open area; too tall to mantle at 3.4 |
| `czechHedgehog(_ p)` | -0.7...0.7 x 0...1.4, 1.2 m | low, see-through | Three crossed girders (beams) + collision core. 4 boxes. Defence lines in front of nests |
| `dragonsTeeth(_ p, count: 4, rows: 1)` | -W/2...W/2 x 0...1.2 per row, 0.95 m | low | Concrete pyramids, `rows` 1 or 2 staggered. 1 box each. Riverbanks, road edges |

### Road hardware

| Function | Footprint u x v, height | Cover | Notes |
| --- | --- | --- | --- |
| `roadBarricade(_ p, width: 2.0)` | -w/2...w/2 x 0...0.7, 1.2 m | low (rails) | Type III barricade, striped rails on two frames. 26 boxes. Roadworks, closures |
| `waterBarrier(_ p, count: 1)` | -0.925n...0.925n x 0...0.5, 0.82 m | low | Orange plastic barriers, 1.8 m each. 4 boxes each. Sidewalks, event fences |
| `trafficDrums(_ p, count: 3)` | -0.45n...0.45n x 0...0.6, 0.9 m | none to low | Orange and white drums. 4 boxes each. Roadworks mood |
| `trafficCones(_ p, count: 3)` | -0.35n...0.35n x 0...0.5, 0.7 m | none | Not solid. 3 boxes each. Mood only |

### Containers, dumpsters, crates

| Function | Footprint u x v, height | Cover | Notes |
| --- | --- | --- | --- |
| `shippingContainer(_ p, length: 6.06, colour: .rust)` | -3.03...3.03 x 0...2.44 (12.19 m long when `length` >= 9), 2.59 m | tall; roof mantleable | Side-on, doors at +u, ribs, frame. 26 boxes (about 40 long). Yards, lots, roofs |
| `containerStack(_ p, levels: 2, length: 6.06, colour: .rust, colour2: .blue)` | -L/2-0.8...L/2+0.8 x 0...2.44, 5.18 m (3 levels 7.77 m) | tall; first roof climbable | Each level shifted along u so it steps like stairs. 26 boxes per level. Yards, docks |
| `containerOpen(_ p, length: 6.06, colour: .rust)` | -1.3...1.3 x 0...length+1.25, 2.59 m | tall, walk-in pocket | End-on, doors swung open as 1.2 m wings. Floor, walls, roof solid. 28 boxes. Ambush spots |
| `dumpster(_ p, colour: .green, open: false)` | -1...1 x 0...1.3, 1.3 m (open lid 2.1 m) | chest | Front-loader on wheels with fork pockets; `open` raises the lid and shows garbage. 19 / 22 boxes + 2 props. Alleys, backs of shops |
| `skip(_ p, colour: .orange, filled: true, variant: 0)` | -1.85...1.85 x 0...1.85, 1.2 m | chest, walk-in when empty | Roll-off construction skip. 29 / 19 boxes. Construction, demolition |
| `trashPile(_ p, variant: 0)` | -1.1...1.1 x 0...1.3, 0.9 m | low | Bags on mounds plus a bin. 3 boxes + 15 props. Alleys, dumpsters' sides |
| `crateStack(_ p, cols: 3, rows: 2, variant: 0)` | -cols/2...cols/2 x 0...1.0, 1 m per row (up to 5 x 5) | chest to tall; climbable | Pyramid of 1 m freight crates, some upper ones missing. 6 boxes per crate (30 for 3 + 2). Everywhere, indoors too |
| `ammoCrateStack(_ p, cols: 2, layers: 3)` | -hw...hw x 0...0.75, hw = (1.24 cols + 0.31)/2, 0.42 per layer | chest at 3 | The game's military crates in brick bond. Props only (solid via hidden boxes). Positions, military |
| `hayBales(_ p, length: 3.6, courses: 2)` | -L/2...L/2 x 0...0.8, 0.6 per course | low to chest | Bricked bales with twine. About 19 boxes. Farms, Zilker, rodeos |
| `drumBarricade(_ p, cols: 3, rows: 2)` | -0.31 cols...0.31 cols x 0...0.64, 0.88 per row | chest at 2 | A pyramid of the game's barrels. Props only. Industrial, roadworks |
| `tireStack(_ p, count: 4)` | -0.35...0.35 x 0...0.7, 0.2 per tyre | low | Tyres flat, 6 boxes. Junk, tracks |
| `tireWall(_ p, length: 3.5, height: 4)` | -L/2...L/2 x 0...0.7, 0.2 per tyre | low to chest | A row of tyre stacks. 28 boxes. Tracks, junkyards |

### Walls and rubble

| Function | Footprint u x v, height | Cover | Notes |
| --- | --- | --- | --- |
| `lowWall(_ p, length: 4.0, height: 1.0, style: .brick, tint: 0)` | -L/2...L/2 x 0...0.4, 0.5 to 1.6 m | low to chest | Capped wall with pilasters; styles `.brick .stucco .stone .block`. 8 boxes. Garden walls, plazas, roofs |
| `brokenWall(_ p, length: 4.0, height: 1.8, style: .brick, variant: 0)` | -L/2...L/2 x 0...1.0, up to 3 m | chest to tall, ragged top | Stepped broken top with its own bricks in front. 15 boxes. Ruins, war damage |
| `rubblePile(_ p, size: 2.6, variant: 0)` | -size/2...size/2 x 0...0.8 size, up to 1.3 m | low to chest | Mound of concrete and brick chunks with rebar. 10 to 25 boxes. Collapsed buildings, demolition |

### Construction

| Function | Footprint u x v, height | Cover | Notes |
| --- | --- | --- | --- |
| `scaffolding(_ p, bays: 2, levels: 2, sheeted: false)` | -(1.25 bays + 0.6)...(1.25 bays + 0.6) x 0...1.2, decks at 2, 4, 6 m, rails to +1.05 | a platform to climb (2 m deck), see-through | 2.5 m bays, boards, rails, braces, leaning ladder at either end; `sheeted` hangs plywood on the back. 58 boxes (2 x 2). Building sites, facades |
| `hoarding(_ p, length: 4.8, paint: orange)` | -n*1.2...n*1.2 x 0...0.5, n = round(L / 2.4) panels, 2.4 m | tall, blocks sight | Plywood panels, painted band, sign, posts, braces. 8 to 9 boxes per panel. Fences round sites. Front faces +v |
| `portaToilet(_ p, colour: .blue)` | -0.6...0.6 x 0...1.2, 2.38 m | tall (small) | Door toward +v. 7 boxes |
| `siteOffice(_ p)` | -3...3 x 0...3.3, 2.72 m (AC unit 3.1) | tall | Site trailer with door, windows, steps (+v), roof unit. 18 boxes |
| `materialPile(_ p, kind: .sand)` | -1.4...1.4 x 0...2.6, 1.3 m | chest, one big lump | Sand, gravel or soil heaps (pyramids). 2 boxes. Construction |
| `culvertRings(_ p, count: 2)` | -0.7n...0.7n x 0...1.4, 1.0 m | chest, round | Concrete pipe sections on end. 3 boxes each |
| `cableSpool(_ p)` | -0.78...0.78 x 0...1.56, 0.87 m | low | Drum lying flat, wound with cable. 5 boxes |
| `brickPallet(_ p)` | -0.6...0.6 x 0...1.0, 1.0 m | chest | Strapped bricks on a pallet. 8 boxes |
| `lumberStack(_ p)` | -1.2...1.2 x 0...1.0, 1.16 m | chest | Timber on a pallet. 15 boxes |
| `cementBags(_ p)` | -0.6...0.6 x 0...0.9, 1.1 m | chest | The game's cement bags on a pallet. 6 boxes + 10 props |
| `miniExcavator(_ p)` | -2.3...2.3 x 0...2.2, 2.55 m | tall (body and cab) | Side-on, arm toward +u; boom and stick are drawn only. 23 boxes. Sites, lots |

### Wrecks

| Function | Footprint u x v, height | Cover | Notes |
| --- | --- | --- | --- |
| `carWreck(_ p, colour: .rust, burnt: true, variant: 0)` | -2.3...2.3 x 0...1.85, 1.46 m | chest, open cabin | Burnt-out car, nose at +u, hood and trunk open, a few wheels left. 20 boxes. Streets, lots |
| `carFlipped(_ p, colour: .rust, burnt: false)` | -2.3...2.3 x 0...1.75, 1.85 m | tall slab | Car on its side: underside (axles, wheels) toward +v. 13 boxes |
| `truckWreck(_ p, colour: .white, burnt: true)` | -3.4...3.4 x 0...2.5, 3.1 m | tall | Box truck, cab at +u. About 21 boxes |

## Using it from a section: examples

```swift
// A roadblock across a street, with a way through, plus a sandbag position at one end.
KitCover.barricadeLine(ctx, from: float2(x0, z), to: float2(x1, z), kind: .jersey, runLength: 8, gapWidth: 3, onRoad: true)
KitCover.sandbagPosition(ctx, at: float2(x0 - 6, z + 5), turn: 3)

// Back lanes, an empty lot, a flat roof, a held ground floor.
KitCover.dressAlley(ctx, from: float2(ax, az0), to: float2(ax, az1), width: 5)
KitCover.dressLot(ctx, rect: WRect(x0, x1, z0, z1), theme: .construction)
if let roof = DecorRoof(record: record) { KitCover.roofCover(roof, ctx) }
KitCover.furnishRoom(record.room(floor: 0, part: 0)!, ctx)

// One dumpster by hand, centred on a point, facing north, in whatever colour variant 3 picks.
KitCover.place(.dumpster, ctx, x, z, turn: 2, variant: 3)
```

## Pictures

`--decor-gallery cover <dir>` makes 71 slots, in this order: the pieces (one slot each, some in a second variant:
`sandbagWall`, `sandbagWall low`, `sandbagNest`, `sandbagPile`, `jerseyBarrier`, `jerseyBarrier tall`, `barrierChicane`,
`concreteBlocks`, `concreteBlocks tall`, `hescoWall`, `hescoWall double`, `blastWall`, `czechHedgehog`, `dragonsTeeth`,
`roadBarricade`, `waterBarrier`, `trafficDrums`, `trafficCones`, `shippingContainer`, `shippingContainer blue`,
`containerOpen`, `containerStack`, `dumpster`, `dumpster open`, `skip`, `skip empty`, `trashPile`, `crateStack`,
`crateStack big`, `ammoCrateStack`, `ammoCrateStack tall`, `hayBales`, `drumBarricade`, `tireStack`, `tireWall`,
`lowWall brick / stone / stucco / block`, `brokenWall`, `rubblePile`, `scaffolding`, `scaffolding sheeted`, `hoarding`,
`portaToilet`, `siteOffice`, `materialPile sand / gravel`, `culvertRings`, `cableSpool`, `brickPallet`, `lumberStack`,
`cementBags`, `miniExcavator`, `carWreck`, `carWreck blue`, `carFlipped`, `truckWreck`), then the arrangements on slots
big enough for them: `barricadeLine jersey / sandbag / mixed`, `sandbagPosition`, `furnishRoom` (a room), `dressAlley`
(between two brick walls), `roofCover`, `cluster military / urban / construction`, `wreckField`, `containerYard`,
`constructionSite`. The arrangement slots are large; look at the row pictures for the layout.
