# Kit: waterfront

The water's edge and the wild ground: docks and boardwalks, kayak racks and boats, a boathouse, a lifeguard tower, rock
piles and boulders, fallen logs, creek crossings (stepping stones, log bridge, footbridge) and stone ruins. It belongs
on the lake and river banks (Lady Bird Lake, Barton Springs, the creek), in the Greenbelt and the wild far south, in
the cedar hills of Tarrytown and West Lake Hills, and anywhere a section wants an overgrown or ruined corner. All of it
is outdoor: pieces use `solid | small` (the boathouse is `solid` only, so it is drawn from far as a landmark).

Everything is built from boxes, shapes and a few beams; the only models used are the lantern, a crate and the two bushes.

Source: `Slipstream/Game/Decor/Kits/KitWaterfront.swift`. Conventions: `u` right, `v` forward, back of the piece at
`v = 0`, centred on `u = 0` unless a row says otherwise. Every piece reserves its own footprint (with the default 0.45 m
walking gap) and builds only if it fits.

## Over-water pieces (read this first)

`ctx.outdoors` refuses water, so a piece that reaches over the water cannot reserve all of its footprint. These pieces
reserve only a **land stub** (the first 1.5 to 2 m from `v = 0`) and build the rest unchecked:
`dock`, `footbridge`, `logBridge`, `steppingStones`, `divingBoard`. Put the placer **on the bank, facing the water**,
about 2 m back from where the water starts, and the piece runs out over it. The arrangements below do this for you by
probing for water (`ctx.space.at(x, z) == 3`); to do it by hand:

```swift
// find the first water square going south from (x, z), then stand 3 m short of it
var k: Float = 0
while k < 20 && ctx.space.at(x, z + k) != 3 { k += 1 }
if k < 20, KitWaterfront.dock(ctx.outdoors(x, z + k - 3, turn: 0), length: 9, tHead: true) { ... }
```

The deck sits 0.4 m above the bank (a step up); piles go down to below the water level. Ground-level pieces beside the
water (kayaks, boats, rocks, reeds) should start at least 2 m back from the first water square.

## Arrangements

Each has a `DecorContext` form for sections. (The same functions also take a `KitWaterfront.Site`, which is how the gallery
runs them on its platform; sections never need it.) All use `ctx.rng`, build only through `ctx.outdoors`, and so respect
roads, buildings, water, slopes, trees, loot and other sections' ground. Each returns what it built (an `Int` count, or
`Bool`); all are `@discardableResult`.

| Function | What it does | Good for |
| --- | --- | --- |
| `KitWaterfront.dressShore(_ ctx, from: float2, to: float2, density: Float = 1) -> Int` | Walks the line from `from` to `to` every ~5.5 m; wherever water is within 16 m in any of the four directions, builds one feature facing the water: a dock (6 to 11 m, sometimes T-headed or railed, with a life ring, mooring posts, a lantern, a bait stand or cleaning table at its foot), a kayak rack with kayaks, a rowboat or an overturned boat, a lifeguard tower (one per 55 m at most), reeds with a rock pile, or rocks/boulders/driftwood/brush. At most one dock per 24 m. `density` 2 doubles the features. Pass a line 5 to 12 m inland of the shore, parallel to it. | Lady Bird Lake banks, Auditorium Shores, Barton Springs, any lakeside |
| `KitWaterfront.boathouseLanding(_ ctx, at: float2, toward: float2) -> Bool` | A boathouse set back from the water (found by probing from `at` in the direction `toward`, up to 40 m), a dock running out from its front door, kayak racks and kayak rows to both sides, a rowboat and an overturned boat on the bank, a lifeguard tower along the shore, a lantern and life ring. Returns false if the boathouse does not fit. About 26 m wide. | One landmark per lakeside section: a rowing club, a rental dock |
| `KitWaterfront.creekCrossing(_ ctx, at: float2, toward: float2) -> Bool` | Finds the water between `at` (on the near bank) and the far bank in direction `toward` (rounded to the nearest quarter turn) and bridges it: stepping stones when 5 m or less, a log bridge up to 9 m, a plank footbridge with railings up to 24 m; rocks and reeds on both banks, a lantern at the near end. False if no water ahead or wider than 24 m. | The creek, Barton Creek, any narrow water; trail meets creek |
| `KitWaterfront.boardwalkRun(_ ctx, from: float2, to: float2, width: Float = 2.4) -> Int` | A raised plank walk (0.34 m) from `from` to `to` in at most two straight legs (longer axis first), in 6 m tiles, with a railing on whichever side water is within 7 m, and a lantern post every other tile. Tiles are reserved without a walking gap so they join. Returns tiles and posts built. | Lakeside trails, park paths, a promenade along a bank |
| `KitWaterfront.wildGround(_ ctx, at: float2, radius: Float, density: Float = 1) -> Int` | Fills a circle with rock piles, boulders, fallen logs, log piles, stumps, brush, rubble, and reeds or driftwood near water, on a jittered ~5.2 m grid. A lane about 3 m wide is kept open through the middle both ways and about a fifth of the cells stay empty; `reserve` keeps 0.45 m or more between pieces. | Greenbelt, cedar hills, Mount Bonnell, lot corners, creek banks, the empty parts of any park |
| `KitWaterfront.ruins(_ ctx, at: float2, size: float2 = float2(14, 12)) -> Int` | A ruined compound about `size` (minimum 6 x 6): ruined corners (70 % each), ragged walls along the four sides with doorways, 2.4 m gaps between runs and the odd fallen stretch, a half-collapsed arch in the middle of one side (sides 9 m or longer), a row of broken columns, rubble heaps and boulders inside. Leaves its doorways and gaps as lanes. | A POI in the wild: an old mill, a mission, a foundation by the creek |
| `KitWaterfront.campsite(_ ctx, at: float2, radius: Float = 6) -> Int` | A fire pit with three log seats at the middle (fire at `at`), then 14 attempts at log piles, stumps, boulders, brush and fallen logs 0.55 to 1.15 radius out. | Greenbelt camps, riverside, loot clearings |

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint and builds
only if it fits, returning whether it did. `seed` makes a piece's variations deterministic: pass `ctx.rng.next()`.
"Boxes" counts boxes and beams together at the default options. Heights are above the ground at the placer.

### Docks, boardwalks, water edge

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitWaterfront.dock(_ p, length: 8, width: 2.2, tHead: false, rails: false, lantern: true, overWater: true, stub: 2.0)` | land stub ±width/2 × 0...stub (rest unchecked); runs `length` m; deck 0.4 m, rails to 1.35 m | none; rails give waist-high (0.95 m over the deck) | ~32 boxes with rails, 19 with a T-head (the T is max(2.2 x width, 4.4) wide, 2 m deep), plus 2 lanterns on the tip posts. `overWater: false` reserves the whole footprint (a dock on a pond cell the section owns). Deck boards alternate two shades. |
| `KitWaterfront.boardwalk(_ p, length: 6, width: 2.4, rail: .none, gap: 0.45)` | ±length/2 × 0...width, 0.34 m (rail top 1.29 m) | waist-high if railed | 12 boxes. `rail`: `.none .back .front .both` (back is the v = 0 edge). Runs along u. Pass `gap: 0` to join tiles end to end (`boardwalkRun` does). |
| `KitWaterfront.mooringPosts(_ p, count: 3, spacing: 2.2)` | ±((count-1) x spacing/2 + 0.2) × 0...0.5, 0.92 m | low (posts only) | 6 boxes + 4 rope beams. A row along u. |
| `KitWaterfront.divingBoard(_ p, length: 4, tint:)` | u -1.6...0.6 × 0...1.5 stub; board runs to `length`; block 1.0 m | none | 6 boxes. Concrete block with three steps on its left (-u) side and a board out the front over the water. |
| `KitWaterfront.reedBed(_ p, width: 3, depth: 2, seed:)` | ±width/2 × 0...depth, stalks 1.0 to 1.9 m | none (not solid: concealment only) | ~28 thin boxes (capped at 24 stalks plus cattail heads). Put at the water's edge. |
| `KitWaterfront.driftwood(_ p, seed:)` | ±1.3 × 0...1.4, 0.2 m | none (not solid, shin high) | 5 beams. |
| `KitWaterfront.lifeRingPost(_ p)` | ±0.5 × 0...0.6, 1.7 m | none | 8 boxes. Post with an orange and white life ring on a sign board. |
| `KitWaterfront.lanternPost(_ p)` | ±0.3 × 0...0.5, 2.6 m | none | 2 boxes, 2 beams, 1 prop. A stone-footed wooden post with an arm and a lantern. |
| `KitWaterfront.cleaningTable(_ p)` | ±1.0 × 0...0.9, 0.93 m (backsplash 1.1 m) | low | 10 boxes. Steel fish-cleaning table with a sink, a faucet and a hose reel. |
| `KitWaterfront.baitStand(_ p, tint:)` | ±1.8 × 0...2.5, walls 2.2 m, counter 1.1 m, awning to 2.7 m | counter is waist cover; walls are full cover on three sides | 20 boxes + 1 crate prop. Open on the right (+u) side; striped awning. |

### Boats and buildings

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitWaterfront.kayakRack(_ p, tiers: 3, seed:)` | ±1.7 × 0...0.95, 0.3 + 0.55 m per tier (1.95 m for 3) | tall, solid hulls with open frame | 22 boxes at 3 tiers. Kayaks lie along u in random paints. Against a wall or facing the water. |
| `KitWaterfront.kayaks(_ p, count: 3, seed:)` | ±(count x 0.375 + 0.1) × 0...3.4, 0.3 m | low | 12 boxes at 3. Pulled up on the bank, bows toward +v (the water). |
| `KitWaterfront.rowboat(_ p, tint:, length: 3.6)` | ±0.77 × 0...length, 0.62 m | crouch (sides 0.6 m) | 10 boxes + 2 oars. Stern at v = 0, bow toward +v. Painted hull. |
| `KitWaterfront.overturnedBoat(_ p, tint:, length: 3.9)` | ±0.85 × 0...length, 1.0 m | **chest** (crouch cover 1.0 m) | 8 boxes. Bow toward +v, on two cross-timbers. |
| `KitWaterfront.boathouse(_ p, width: 7, depth: 5.5, tint:, racks: true, backDoor: true)` | u ±(width/2 + 0.4) × 0...depth + 0.6; walls 2.7 m, ridge 4.0 m | full cover; walk-in | 51 boxes. Plank walls with a window in each side, a 3.2 m doorway at the front (+v, the water side), a person door at the back (right end), floor, gable roof, two 2-tier kayak racks and a bench inside. `solid` only (drawn from far). Minimum 5 x 4.2 m. |
| `KitWaterfront.lifeguardStand(_ p, tint:)` | u -1.3...2.3 × 0...1.9; platform 1.7 m, canopy 3.33 m | a perch: 0.6 m front rail on the platform | 21 boxes + 4 braces. Stairs up the right (+u) side (rises of 0.42 m), 2 m platform with a chair; orange and white. |

### Rocks and wild ground

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitWaterfront.rockPile(_ p, size: 2.6, seed:)` | ±size/2 × 0...size, tallest about 0.55 x size | **crouch to chest**, solid, rounded | ~31 boxes at 2.6 m (3 + size/2 base rocks, stacked tops, small ones round the edge). size 1.2 to 6. |
| `KitWaterfront.boulder(_ p, size: 2.0, seed:)` | ±size/2 × 0...size, 0.74 x size | **chest to tall** | 3 boxes. One dome with a second leaning on it. size 1 to 4. |
| `KitWaterfront.fallenLog(_ p, length: 5, radius: 0.34, seed:)` | ±length/2 × 0...max(2 x radius + 0.4, 1.7), top at 2 x radius | **crouch** (0.68 m; radius 0.45 gives 0.9 m) | 2 boxes + 9 beams. Collision is a hidden box the width of the trunk. Root ball with roots at the -u end, broken branch stubs. |
| `KitWaterfront.logPile(_ p, length: 3, rows: 3)` | ±length/2 × 0...(rows x 0.44 + 0.2), 0.83 m (2 rows), 1.21 m (3), 1.6 m (4) | **crouch to chest** | 15 boxes + 6 beams at 3 rows. Logs along u, stacked in a pyramid, with pale cut ends. |
| `KitWaterfront.stumps(_ p, count: 3, seed:)` | ±1.3 × 0...1.8, 0.35 to 0.6 m | low | 6 boxes. Cylinder stumps with pale tops. |
| `KitWaterfront.brush(_ p, kind: 0, size: 2.2)` | ±size/2 × 0...size, about 0.5 x size | none: not solid, concealment | 1 prop (`fr_bush_a` for even kinds, `fr_bush_b` for odd), drawn within about 150 m. |

### Creek crossings

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitWaterfront.steppingStones(_ p, length: 6, top: -0.1, seed:)` | ±1.0 × 0...1.6 stub; stones out to `length` | none | 7 boxes. Cylinder stones 0.7 to 0.95 m wide, spaced 1.0 to 1.2 m, tops at `top` relative to the bank (-0.1 m: just below it; the stones reach 2.5 m down). |
| `KitWaterfront.footbridge(_ p, length: 8, width: 1.8, rails: true, overWater: true)` | ±(width/2 + 0.3) × 0...1.5 stub; runs `length`; deck 0.4 m, rails to 1.35 m | waist-high rails | 32 boxes at 12 m. Plank deck on stone abutments (reaching 3 m down), a support pair every 3.5 m, rails on both sides. |
| `KitWaterfront.logBridge(_ p, length: 7, seed:)` | ±0.9 × 0...1.4 stub; runs `length`; top 0.42 m | none | 5 boxes + 4 beams. Two logs with a hewn plank 1.0 m wide on top, stone ends, a rope hand-line on the right. |

### Ruins

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitWaterfront.ruinWall(_ p, length: 6, height: 2.4, thickness: 0.5, seed:, doorway: true)` | ±length/2 × 0...(thickness + 0.9), up to `height` | **chest to tall**, ragged top | 10 boxes at 7 m. Sandstone blocks 40 to 100 per cent of `height`, a 1.4 m doorway when length is 4.5 m or more, rubble at the foot (+v side). |
| `KitWaterfront.ruinCorner(_ p, size: 4.5, height: 2.8, seed:)` | ±size/2 × 0...size, up to `height` | tall | 15 boxes. Back wall along u at v = 0, side wall along v at the left (u = -size/2) with a 1.4 m window gap (0.9 m sill). size 3 to 8. |
| `KitWaterfront.ruinArch(_ p, seed:)` | ±2.2 × 0...2.6, left pier 4.2 m, right pier 3.0 m | piers are tall cover; fallen blocks 0.45 to 0.7 m | 11 boxes. A 2.2 m gap with half a lintel and a fallen block. |
| `KitWaterfront.ruinColumns(_ p, count: 4, seed:)` | ±count x 1.3 × 0...2.9, standing columns to 4.65 m | tall, thin | 14 boxes at 4. Ends always standing; the rest snapped at 0.9 to 2.8 m; two fallen drums in front. 2 to 7 columns. |
| `KitWaterfront.rubblePile(_ p, width: 3, depth: 2.5, seed:)` | ±width/2 × 0...depth, up to 0.9 m in the middle | **crouch**; pieces under 0.4 m are not solid (step over) | ~19 boxes, capped at 26. Cut stone and brick. |

### Camp

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitWaterfront.campfire(_ p, seed:)` | ±2.1 × 0...4.0; fire at u = 0, v = 2.0 | none (not solid) | 12 boxes + 5 beams. Stone ring, charred logs, a two-tone flame, three log seats (0.35 m). |

## Playability notes for section decorators

- **Cover, by height**: crouch (about 0.6 to 0.9 m): rowboat, fallen log, rubble, small rock piles, stumps, kayaks (too low:
  decorative). Chest (1.0 to 1.3 m): overturned boat, log pile (3 rows), rock piles of 2.6 m and up, boulders, ruin wall
  stubs. Tall (1.5 m and up, breaks lines of sight): kayak racks, ruin walls, corners, arches and columns, big boulders,
  the boathouse and the bait stand. Reeds and brush hide but stop nothing.
- **Perches**: the lifeguard tower (1.7 m platform, 2 m wide, steps on its +u side) and the boathouse are sniper spots near
  the water; put one tower per 50 m of shore, not more.
- **Lanes**: `wildGround` and `ruins` keep lanes open (the middle cross, the doorways). Docks, bridges and boardwalks are
  1.8 to 2.4 m wide corridors: good for a chokepoint, one or two per stretch of shore is plenty.
- Heights are measured from the ground at the placer; on a bank sloping more than 0.9 m across a footprint the area
  refuses the piece.
- Docks, bridges, the log bridge, the stepping stones and the diving board are solid and walkable (the deck is a 0.1 m
  slab, so nobody walks under it: the water below is open).
- The tint arguments take `CityTint` indices; the kayak and boat paints come from `KitWaterfront.paints`.
- Budget: a 40 m stretch of `dressShore` is roughly 140 boxes; `boathouseLanding` about 160; `ruins` at 18 x 16 about 120;
  `wildGround` radius 15 about 100 boxes and beams.

## Pictures

`--decor-gallery waterfront <dir>`: one slot per piece, named as above, then the arrangements. Slot names, in order:
`dock`, `dock_thead`, `boardwalk`, `mooringPosts`, `divingBoard`, `kayakRack`, `kayaks`, `rowboat`, `overturnedBoat`,
`boathouse`, `lifeguardStand`, `rockPile` (three sizes), `boulder`, `fallenLog`, `logPile`, `stumps`, `reedBed`, `driftwood`,
`brush` (both models), `steppingStones`, `footbridge`, `logBridge`, `ruinWall`, `ruinCorner`, `ruinArch`, `ruinColumns`,
`rubblePile`, `campfire`, `baitStand`, `lifeRingPost`, `cleaningTable`, `lanternPost`, then the arrangements `dressShore`,
`wildGround`, `ruins`, `creekCrossing` (three creeks: 3, 7 and 11 m wide), `boathouseLanding`, `campsite`, `boardwalkRun`.
Water in the gallery is a flat teal decal on the platform (the real map's water is lower than the bank).

For close inspection: `WF_ONLY=<slot name> WF_SIZE=<metres>` builds just that slot with the camera nearer (for example
`WF_ONLY=dock WF_SIZE=10`), and `WF_ASCII=1` with an arrangement prints its plan as text. `SLIPSTREAM_KITSTATS=1`
prints each slot's box, beam and prop counts.
