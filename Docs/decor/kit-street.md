# Kit: street

Streets and sidewalks: seating, bus shelters, bollards, planters and trees, street lamps, traffic signals, utility poles, newspaper boxes, hydrants,
bike racks, signs, bins, parking meters, cabinets, kiosks, an ad column, a food cart, cafe tables and crosswalk paint, plus arrangements that
dress a whole sidewalk, bus stop, street corner, plaza or cafe frontage. Everything is outdoor (flags `solid | small`); thin things (posters, lenses,
wires, road paint) are not solid. Use it on sidewalks, plazas, pavement edges and open lots in any section; Downtown, Sixth Street, South Congress, the
campus and the Capitol grounds will use it most.

Source: `Slipstream/Game/Decor/Kits/KitStreet.swift`. Colours are `limewash`, `linen`, `white` and `concrete` paints (tints), so a section can recolour
nothing except what the options below expose (slat tint, accent, poster tint, kiosk wall tint).

## Read this first (how to place street pieces)

- **Sidewalks count as road in the map's grid.** `ctx.outdoors(x, z, turn:)` refuses them (`DecorSpace.cell == 1`) unless `ctx.space.allowRoad`
  is set. To put one piece on a sidewalk, use **`KitStreet.sidewalkSpot(ctx, x, z, turn:)`**: a placer that accepts sidewalk cells (and lawn, plaza,
  pavers, open lots), still refuses asphalt, buildings, water, slopes, trees, loot, other sections' ground and anything already placed. Every
  arrangement below uses it, so arrangements never need `allowRoad`. `ctx.space.allowRoad` is not touched.
  ```swift
  let p = KitStreet.sidewalkSpot(ctx, x, z, turn: 2)      // facing north
  KitStreet.bench(p)                                       // true when it fitted
  ```
- **Facing:** a piece's back is at v = 0 and it faces +v. Benches, shelters, hydrants and kiosks face the street, so `turn` should point from the
  building toward the road (0 = +z, 1 = -x, 2 = -z, 3 = +x; `Placer.turn(facing:)` does it from a vector).
- **The grid is 1 m.** Footprints are rounded out to whole metres and each piece also takes a 0.45 m walking gap, so two pieces end up about 2 m
  apart at the least. For a bench with a hedge behind it, reserve once and build the parts with a free placer; the arrangements do this.
- **Heights:** poles, lamps, signals and utility poles are tall but thin; the arms, wires and canopies are above 2.5 m and not solid.
- **Cost:** `--decor-check` counts every box and beam. A sidewalk dressed at density 1 costs about 6 boxes per piece; on Downtown's narrow sidewalks that came to roughly 13 pieces and 80 to 100 boxes per 100 m.

## Arrangements

All take a `DecorContext`, use `ctx.rng`, and place only through `sidewalkSpot` placers, so doors, roads, buildings, loot, water and other
sections are respected and pieces leave walking room between them. They return how many pieces were placed (the bus stop returns whether anything was).
They cope with any length, size or shape (a line shorter than a metre or a rect under 3 m returns 0). Positions are world x, z (`float2(x, z)`).

| Function | What it does | Good for |
| --- | --- | --- |
| `KitStreet.dressSidewalk(_ ctx, from: float2, to: float2, density: Float = 1) -> Int` | Dresses a sidewalk along the line from to to. The line is where furniture stands, backs to it, facing the roadside (found by looking for asphalt either side; the left side if there is none). Lamps about every 22 m (some with banners), benches, hedge and flower planters, bins, hydrants, news boxes, bike racks (some with bikes), bollard runs, street trees, signs, utility cabinets, parking meters and pay stations beside parking, now and then an ad column, post box or post clock. Each rule has its own spacing and jitter and moves sideways to find room. `density` 0.5 to 2 (clamped to 4). | Every sidewalk: Congress Avenue, Sixth, Guadalupe, campus walks. Run it along the building side of the sidewalk, 1.5 to 2.5 m out from the wall |
| `KitStreet.busStop(_ ctx, at: float2, toward: float2) -> Bool` | A bus stop at `at`, the shelter's back away from `toward` (a direction toward the roadway, like `float2(0, 1)`): shelter 3.2 m (else 2.4 m, trying shifts to find room), bus-stop sign, bin, sometimes a bike rack and a concrete bench. Without room for a shelter: sign and bench. | Curbs on avenues, campus edges, near stations |
| `KitStreet.streetCorner(_ ctx, at: float2, toward: float2) -> Int` | The pedestrian corner of a crossing at `at`; `toward` is the diagonal toward the middle of the intersection (`float2(1, 1)`). Mast-arm traffic light, two pedestrian signals, hydrant, post box, news boxes, bollards, a bin, maybe a cabinet, a street-name sign and a lamp, on free ground within 6 m, nearest the corner first. Mostly low things so corners stay open. | Intersections; call once per corner |
| `KitStreet.plaza(_ ctx, rect: WRect) -> Int` | Dresses an open paved or grassed area, any size over 3 m: clock, ad column or moonlight tower with a bench ring in the middle of plazas 14 m and up; lamp posts and hedge-and-bench nooks round the edge facing in; street trees on a loose 9 m grid; up to 4 food carts or kiosks (area / 500 m2); and about one cover piece per 250 m2 (hedges, planters, cabinets, bollard runs, cafe tables, the odd ad column). | Plazas, courtyards, civic squares, big sidewalk corners, parking lots with pavers |
| `KitStreet.cafeTerrace(_ ctx, from: float2, to: float2, rows: Int = 1) -> Int` | Cafe tables with chairs and umbrellas every 3.3 m along a frontage, `rows` deep (3 m apart) toward the street, with planters and crowd barriers at the street edge now and then. | Shop and bar frontages on Sixth, South Congress, Rainey |
| `KitStreet.cluster(_ ctx, at: float2, radius: Float, theme: Int? = nil) -> Int` | A small street scene on whatever is free within `radius` of `at`, pieces facing the middle. Themes: 0 newsstand corner (kiosk, news boxes, bench, bin, lamp, hedge), 1 market (3 food carts, cafe tables, bins, lamp), 2 rest stop (benches, trees, planters, hedge), 3 utility yard (cabinets, utility pole, heavy bollards, signs, barrier), 4 transit stop (shelter, sign, bike share, bin, lamp). Random from `ctx.rng` when `theme` is nil. | Empty lots, odd corners, the ends of blocks, points of interest |
| `KitStreet.utilityLine(_ ctx, from: float2, to: float2, spacing: Float = 34) -> Int` | Utility poles along the line (spacing at least 6 m), crossarms across the line, three wires sagging from pole to pole. A pole that cannot be placed breaks the wires there. | Residential streets, the East Side, along railways and roads outside downtown |
| `KitStreet.bollardLine(_ ctx, from: float2, to: float2, run: Int = 4, heavy: Bool = false) -> Int` | Runs of `run` bollards 1.3 m apart (1.5 m for heavy concrete ones) with 3 m openings between runs. Returns the number of runs. | Plaza edges, building fronts, pedestrian streets |
| `KitStreet.treeLine(_ ctx, from: float2, to: float2, spacing: Float = 9) -> Int` | Street trees along the line (spacing at least 3 m), jittered, sliding sideways up to 0.7 m to find room. | Boulevards, campus walks, parks edges |
| `KitStreet.sidewalkSpot(_ ctx, _ x: Float, _ z: Float, turn: Int) -> Placer` | The placer for single pieces on sidewalks (see above). | Anything not covered by an arrangement |

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint and builds only if it fits,
returning whether it did. Box counts include beams (rods). Cover: *low* below 0.6 m (crouch behind, can be stepped over), *waist* 0.6 to 1.1 m,
*chest* 1.1 to 1.4 m (a crouching person is fully covered), *full* taller than 1.4 m.

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitStreet.bench(_ p, length: Float = 1.8, tint: UInt8 = 12)` | ±length/2 × 0...0.62, 0.9 m (seat 0.46) | low | Slatted bench with cast-iron ends and a back rail; `tint` colours the slats (on the floor texture). 8 boxes |
| `KitStreet.concreteBench(_ p, length: Float = 2.0, timber: Bool = true)` | ±length/2 × 0...0.56, 0.46 m | low | Backless slab on two plinths, with 3 timber planks when `timber`. 6 boxes (3 without timber) |
| `KitStreet.busShelter(_ p, width: Float = 3.2, accent: UInt8 = 48, ad: UInt8 = 36, bench: Bool = true)` | ±(width/2 + 0.15) × 0...1.7, 2.52 m | full from behind (back wall to 2.3 m), posts and bench in front | Roof, closed back with a lit poster on both sides, rails on the ends, bench inside. Roof at 2.5 m can be climbed. `accent` tints the fascia, `ad` the posters. 15 boxes |
| `KitStreet.cafeTable(_ p, seats: Int = 4, umbrella: Bool = true, tint: UInt8 = 42)` | ±0.95 × 0...1.9, table 0.75, chairs 0.88, umbrella 2.55 | low | Round table with 2 or 4 chairs and a pyramid umbrella (above heads, not solid). 17 boxes with 4 seats and umbrella, about 11 with 2 |
| `KitStreet.bollard(_ p, count: Int = 1, spacing: Float = 1.3, heavy: Bool = false)` | ±((count - 1) * spacing / 2 + r) × 0...2r (r 0.09, heavy 0.2), 0.95 m (heavy 0.85) | low (heavy: waist, partial) | A row of posts along u. Spacing 1.3 m leaves 1.1 m, a gap people can pass but cars cannot. 3 boxes per steel post, 2 per heavy post |
| `KitStreet.planterBox(_ p, length: Float = 2.4, depth: Float = 0.9, height: Float = 0.7, plants: PlanterPlants = .shrubs, tint: UInt8 = 7)` | ±length/2 × 0...depth, 0.7 m (plants up to 1.1, not solid) | waist | Concrete trough with soil; plants are `.shrubs`, `.flowers` or `.grass` (soft, not solid). 4 boxes shrubs, 12 flowers |
| `KitStreet.hedgePlanter(_ p, length: Float = 2.4)` | ±length/2 × 0...0.85, 1.4 m | chest (solid to 1.28 m) and blocks sight | Trough with a clipped hedge. 3 boxes. The best cheap cover in the kit |
| `KitStreet.flowerPot(_ p, large: Bool = false)` | ±r × 0...2r (r 0.28; large 0.45), 0.5 m + plant (large 0.8 m + plant) | low (large: waist) | Terracotta pot with a shrub on top (not solid). 4 boxes |
| `KitStreet.streetTree(_ p, height: Float = 5.2)` | ±0.6 × 0...1.2, `height` m | trunk only (0.3 m round) | Tree grate, solid trunk, a lumpy crown from 2.6 m up, ±1.9 m wide, not solid (you walk under it). 7 boxes |
| `KitStreet.streetLamp(_ p, height: Float = 6.5, arm: Float = 1.5, double: Bool = false, banner: UInt8? = nil)` | ±0.25 × 0...0.5, 6.5 m (arm reaches over +v) | pole only | Cobra-head lamp on a mast arm toward the road; `double` adds an arm behind, `banner` hangs a banner (tint). 6 boxes (+2 banner, +3 double) |
| `KitStreet.lampPost(_ p, height: Float = 3.8, branches: Int = 1)` | ±0.3 × 0...0.6, 4 m | pole only | Old cast-iron post with a globe lantern; `branches: 3` adds two side globes. 7 boxes (12 with 3) |
| `KitStreet.moonlightTower(_ p, height: Float = 16)` | ±1.4 × 0...2.8, `height` + 2.4 m mast | four footings only (0.4 m) | Austin's moonlight tower: lattice of rods (see-through, not solid), a ring of six lamps on top. 49 elements: use once or twice per section |
| `KitStreet.trafficLight(_ p, arm: Float = 5.0)` | ±0.3 × 0...0.6, 6.1 m; the arm runs `arm` m over +v above 4.5 m | pole only | Mast-arm signal: two heads (red, yellow, green lenses, both faces), pedestrian signal and button on the pole. Put it at the curb with +v toward the road. 16 boxes |
| `KitStreet.pedSignal(_ p)` | ±0.25 × 0...0.5, 3 m | pole only | Small pole with a pedestrian head and a button. 5 boxes |
| `KitStreet.utilityPole(_ p, toward: float2? = nil)` | ±0.35 × 0...0.7, 9.5 m | pole only (0.3 m) | Wooden pole, two crossarms across u..v (along v), insulators, transformer can. `toward` is the local (u, v) offset of the next pole: three wires with a sag. 9 boxes (+6 wire rods) |
| `KitStreet.postClock(_ p)` | ±0.5 × 0...0.9, 4.15 m | pole only | Iron post with a two-faced clock and a pyramid cap. 10 elements |
| `KitStreet.newspaperBox(_ p, count: Int = 1)` | ±(count * 0.28) × 0...0.5 (count 1 to 5), 1.04 m | waist to chest | Coin-op boxes side by side, each a different colour with a window and a headline. 6 boxes each |
| `KitStreet.hydrant(_ p)` | ±0.3 × 0...0.6, 0.8 m | low | Red hydrant with a yellow cap and nozzles. 8 boxes |
| `KitStreet.bikeRack(_ p, loops: Int = 4, bikes: Int = 0)` | ±(loops * 0.4) × 0...0.8 (0...1.9 with bikes), 0.9 m | low, see-through | Row of inverted-U staples 0.8 m apart; `bikes` parks that many bicycles (stylised, rods, not solid; about 19 elements each). 3 boxes per loop |
| `KitStreet.signPost(_ p, kind: SignKind = .stop)` | ±0.3 × 0...0.3, 2.5 m | none (pole 0.07 m) | Kinds `.stop`, `.speedLimit`, `.noParking`, `.oneWay`, `.busStop`, `.streetName` (two green blades). The sign faces +v. 4 to 5 boxes |
| `KitStreet.trashBin(_ p, kind: BinKind = .litter)` | ±0.3 × 0...0.6, 1.02 m | waist | Round bin with a lid and a slot; `.recycling` is blue. 6 boxes |
| `KitStreet.parkingMeter(_ p)` | ±0.2 × 0...0.3, 1.35 m | none | Meter with a solar head. 4 boxes. Put them along the curb |
| `KitStreet.payStation(_ p)` | ±0.3 × 0...0.45, 1.58 m | partial (0.4 m wide, 1.45 m tall) | Blue parking pay station with a screen and a solar roof. 5 boxes |
| `KitStreet.utilityCabinet(_ p, width: Float = 1.2, height: Float = 1.4, tint: UInt8 = 51)` | ±width/2 × 0...0.7, height + 0.05 | chest (1.4 m) | Traffic-signal or electrical locker with plinth, vents and door seam. 13 boxes |
| `KitStreet.postBox(_ p)` | ±0.35 × 0...0.7, 1.25 m | chest | Blue mail collection box with an arched top and chute. 6 boxes |
| `KitStreet.crowdBarrier(_ p, length: Float = 2.3)` | ±length/2 × 0...0.45, 1.1 m | none to bullets (rails only), stops people | Steel crowd barrier: end posts, feet, top and bottom rail (solid) and bars (not solid). 14 boxes |
| `KitStreet.kiosk(_ p, width: Float = 2.8, depth: Float = 2.2, tint: UInt8 = 33, door: Int = 1)` | ±(width/2 + 0.15) × 0...(depth + 1.0), 2.5 m (signboard 3.1) | full | A news or coffee stand you can walk into: serving window on the +v face, counter at 1.0 m, striped awning over the customers (above heads), shelves inside, a 0.95 m door on the right (`door` 1) or left (-1) side. `tint` colours the walls. 20 boxes |
| `KitStreet.adColumn(_ p, tint: UInt8 = 36)` | ±0.75 × 0...1.5, 3.6 m | full | A 1.1 m square pillar with four posters and a pyramid cap, solid to 2.85 m. `tint` colours one poster. 9 boxes |
| `KitStreet.foodCart(_ p, tint: UInt8 = 36)` | ±1.1 × 0...2.0, counter 1.1 m, umbrella 2.65 m | chest (counter) | Two-wheeled cart with a menu board and a striped umbrella (above heads); customers stand on +v. 10 elements |
| `KitStreet.bikeShare(_ p, docks: Int = 4)` | ±((docks * 0.62 + 0.9) / 2) × 0...2.0, 1.85 m | waist (kiosk), bikes see-through | Payment kiosk, `docks` docks, a bike in two of every three. About 4 + 20 per bike elements |
| `KitStreet.crosswalk(_ p, width: Float = 3.2, length: Float = 6.0)` | ±width/2 × 0...length, 0.03 m | none (not solid) | Zebra stripes along v. Reserves no walking gap. It is **on the road**, so the section must have set `ctx.space.allowRoad` and use `ctx.outdoors` (not `sidewalkSpot`, which refuses asphalt). 3 boxes |

Also exported: `KitStreet.PlanterPlants`, `KitStreet.SignKind`, `KitStreet.BinKind`.

## What to know when decorating

- **Cover by the metre.** On a normal sidewalk the arrangements give about one chest-high piece (hedge, planter, cabinet, ad column, news boxes) every 15 to 20 m, with a
  gap of 2 m or more between pieces and the sidewalk left free on the building side. Raise `density` for fighting spots; plazas get about one cover piece per 250 m2.
- **Never blocks anything.** Pieces refuse doors' keep-clear areas, buildings, loot, other sections and anything already placed. Kiosks have a door so nobody gets
  trapped inside; shelters are open at the front and the ends.
- **Sight lines.** Hedge planters, ad columns, kiosks and the back of the bus shelter block sight; the lattice tower, crowd barriers, bikes, lamps and trees (canopy from 2.6 m) do not.
- **Vertical gameplay.** Bus shelter roofs (2.5 m) and kiosk roofs (2.6 m) can be climbed onto; utility poles, lamps and the moonlight tower cannot.
- **Cost.** Typical piece 4 to 20 boxes (see the table). Dressing 100 m of sidewalk at density 1 adds roughly 80 to 100 boxes (more where the sidewalk is wide); a plaza of 28 x 28 m about 70 pieces.
- **Randomness.** Everything in the arrangements uses `ctx.rng`. The pieces themselves use no random numbers (only the placer's position picks a plant or newspaper colour).
- **Framework note.** `DecorSpace` treats sidewalks as road (`cell == 1`), so this kit brings its own `DecorArea` wrapper (`sidewalkSpot`) rather than touching the space.

## Pictures

`--decor-gallery street <dir>` saves a row picture per row and one picture per slot, numbered in this order:

1 `bench`, 2 `concrete_bench`, 3 `bus_shelter`, 4 `cafe_table` (4 seats with umbrella, 2 seats), 5 `bollards` (single, row of 4, 2 heavy), 6 `planters` (shrubs, flowers, grass),
7 `hedge_planter`, 8 `flower_pots`, 9 `street_tree`, 10 `street_lamps` (plain, double with banner), 11 `lamp_posts` (one globe, three), 12 `moonlight_tower`, 13 `traffic_light`,
14 `ped_signal`, 15 `utility_poles` (with wires), 16 `post_clock`, 17 `newspaper_boxes` (1 and 3), 18 `hydrant`, 19 `bike_racks` (empty, and with bikes), 20 `signposts` (all six kinds),
21 `bins`, 22 `parking` (meter, pay station), 23 `utility_cabinets`, 24 `post_box`, 25 `crowd_barrier`, 26 `kiosks` (door right, door left), 27 `ad_column`, 28 `food_cart`,
29 `bike_share`, 30 `crosswalk`.

Arrangements (each on a stage with a building wall, a sidewalk and roads where they matter): 31 `dressSidewalk` (48 m), 32 `busStop`, 33 `cafeTerrace` (two rows), 34 `utilityLine`,
35 `bollardLine`, 36 `treeLine`, 37 `streetCorner`, 38 `plaza` (40 x 30 m), 39 to 43 `cluster0` to `cluster4` (the five themes).
