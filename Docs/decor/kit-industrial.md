# Kit: industrial

Warehouses and workshops: pallet racks and loads, forklifts and movers, workbenches with pegboards, tool chests, machine tools
(lathe, CNC centre, drill press, press), drums, gas bottles, conveyors, parts cages, a welding bay, and hangar gear (a small plane, ground
power units, engine stands, scissor lifts, access stands, a two-post car lift). It belongs in the warehouse district, the east-side
workshops and garages, loading docks, the airport hangars and any "back of house" storeroom. Most pieces also work outdoors in yards
and lots (forklifts, pallet loads and stacks, drums, cable reels, hoppers, conveyors, tyres, gas bottles, the plane, the lifts).

Everything is built from boxes (a few cylinder shapes and a handful of beams) and one prop, the hanging lamp. Indoors the Placer's
defaults apply (solid | detail | interior); on an outdoor placer they become solid | small.

## Conventions

- Back of the piece at v = 0, facing +v, centred on u = 0, unless a row says otherwise (double-sided rack, island bench: centred on
  v = 0; floor markings, ducts and lamps: see "paint and ceiling gear").
- Every piece reserves its own footprint (with the usual 0.45 m walking gap) and returns false without building if it does not fit.
- Colours come from `KitIndustrial.Paint`: `.yellow .orange .blue .navy .red .green .grey .black .white .steel`. Pallet loads come from
  `KitIndustrial.Load`: `.cartons .wrapped .sacks .bricks .crates .drums .steel .lumber`.
- Variation inside a piece (which loads sit on a rack, which tools hang on a wall) comes from a hash of where the piece stands, so it is
  repeatable and needs no rng argument.
- Cover: **low** < 0.9 m (stand behind it), **chest** 0.9 to 1.3 m (crouch behind it), **tall** over 1.5 m, **see-through** = rails or
  posts with gaps.
- Windows: wall racks are capped at 2 levels (3.0 m) so they stay under warehouse windows (sills at 3.4 m). Other tall wall pieces
  (shelves, cabinets, cages) can still end up in front of a ground-floor window in a building that has them low; a section that cares
  should place those itself.

## Room furnishers

All take `(_ room: DecorRoom, _ ctx: DecorContext)`, use `ctx.rng` and `ctx.placer(...)` only, reserve every footprint (so doors, stairs,
doorways and loot are never blocked) and cope with any size from about 3 x 3 m up to 40 x 25 m and either orientation. They read
`room.height` for racking levels, lamps and ducts (lamps need 3.2 m or more, ducts 3.6 m or more). If a room comes out sparse because
doors and stairs refused most wall spots, they scatter a few extra pieces on the floor.

| Function | What it does | Good for |
| --- | --- | --- |
| `KitIndustrial.furnishWarehouse(_ room: DecorRoom, _ ctx: DecorContext)` | Pallet racks in 3 m aisles: single racks on the long walls (2 levels), double-sided islands down the middle (2 to 4 levels by ceiling height) in 3-bay runs with 2.4 m cross aisles; loose pallet loads and a forklift working the open lanes; in rooms 22 m and longer a floor-marked staging yard at one end with a grid of loads, two more forklifts and a pallet jack; safety stations; hanging lamps along the aisles. Under 5 m across it becomes a stockroom. Rooms 5 to 9.5 m across get one rack wall and a shelf, bench and cabinet wall instead. | Warehouses and big storage buildings 8 m and up; ceilings 4.5 m and up for full racking (it still works under 3.2 m with single-level racks) |
| `KitIndustrial.furnishWorkshop(_ room: DecorRoom, _ ctx: DecorContext)` | Workbenches with pegboards and tool chests along one wall, machine tools (lathes, drill presses, a press, compressor, and from 7.5 m across a welding bay, from 8.5 m across CNC centres) along the other, an island of benches in shops 9.5 m across or more, a parts cage at one end, gas bottles / compressor / cabinets at the other, scattered hoppers and reels in big shops; ducts and lamps overhead. | Machine shops, fabrication buildings, workshops 4.5 m across and up; strongest at 6 to 14 m across |
| `KitIndustrial.furnishLoadingBay(_ room: DecorRoom, _ ctx: DecorContext)` | Roller shutter doors with bollards and hazard-marked aprons every 5.4 m along one wall (from 7 m across), rows of staged pallet loads with lanes kept open in front of every door, conveyors / parts cage / shelves / hoppers along the far wall, up to three forklifts and several pallet jacks, a safety station, ducts and lamps. Under 6 m across it becomes a stockroom. | Goods-in rooms, dock areas, big warehouse fronts |
| `KitIndustrial.furnishHangar(_ room: DecorRoom, _ ctx: DecorContext)` | In rooms 15 x 12.5 m or bigger a small plane in the middle (random heading) with a hazard-marked bay and clear apron around it; engine stands, ground power units, benches, tool chests, gas bottles, access stands and shelving along the walls, racks and cages on the end walls (rooms 16 m long and up), scissor lifts and access stands scattered in the open; lamps and ducts. | Airport hangars, big open sheds; 14 x 9 m and up |
| `KitIndustrial.furnishGarage(_ room: DecorRoom, _ ctx: DecorContext)` | Bench and pegboard, tool chests, tyre stacks, compressor, oil drums, shelves and engine stands along the walls; from 8 m across and 6.5 m long, two-post car lifts in clear 4.8 m bays down the middle (put a car from the vehicles kit in a bay: it is `u` ±1.1, `v` 0.2...4.6 of the lift's placer); ducts and lamps. | Auto repair bays, vehicle workshops, car dealerships' back rooms; 5 m across and up |
| `KitIndustrial.furnishStockroom(_ room: DecorRoom, _ ctx: DecorContext)` | Boltless shelving, drums, a flammables cabinet and tool chest along the long wall, a pallet load / stack / hopper along the other, shelving on the end wall, loads down the middle of rooms 6 m across or more. Keeps the middle open. | Back rooms, supply closets, 3 x 3 m up to about 9 x 7 m |

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint and builds only if it fits,
returning whether it did. Box counts are the most seen in the gallery; "+N beams" are rods (no collision, drawn at any distance).

### Racking, pallets and stock

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitIndustrial.palletRack(_ p: Placer, bays: Int = 2, levels: Int = 3, loaded: Bool = true, doubleSided: Bool = false, frame: Paint = .blue, beams: Paint = .orange)` | ±(1.35 x bays) × 0...1.1 (doubleSided: -1.1...1.1), 0.1 + 1.45 x levels (levels 1 to 4, bays 1 to 6) | tall, solid where loaded | bays are 2.7 m; the lowest level sits on the floor, loads of cartons, wrap, sacks and crates; 20 boxes (1 bay x 2 levels), 49 (2 x 3), 74 (3 x 3), 97 (2 x 3 double) |
| `KitIndustrial.cantileverRack(_ p: Placer, bays: Int = 2, lumber: Bool = false)` | ±(1.5 x bays) × 0...1.3, 2.6 m | see-through | bays of 3 m, three levels of arms, pipes and bars (or lumber); 27 boxes (2 bays) |
| `KitIndustrial.palletLoad(_ p: Placer, kind: Load = .cartons, height: Float = 1.1)` | ±0.6 × 0...1.0, 0.14 + height (0.4 to 1.6) | chest at 1.0 | pallet plus a load; 6 to 12 boxes; `.drums` puts four drums on it |
| `KitIndustrial.palletStack(_ p: Placer, count: Int = 8)` | ±0.6 × 0...1.0, 0.14 x count (2 to 14) | chest at 8 | empty pallets, slightly skewed; 16 boxes at 8 |
| `KitIndustrial.binShelf(_ p: Placer, width: Float = 1.8, levels: Int = 5, stocked: Bool = true)` | ±width/2 × 0...0.5, up to 2.35 m (levels 2 to 5, width 0.9 to 3) | tall, see-through | blue uprights, grey shelves every 0.45 m, bins and cartons; 29 boxes |
| `KitIndustrial.partsCage(_ p: Placer, width: Float = 2.4)` | ±width/2 × 0...1.6, 2.1 m (width 1.8 to 4) | see-through (0.65 m gaps, people cannot pass) | wire-mesh cage with a 1 m door in the front middle, shelving and cartons inside; 27 boxes |
| `KitIndustrial.hopperBin(_ p: Placer, paint: Paint = .green)` | ±0.62 × 0...1.1, 0.95 m | chest | scrap hopper on fork pockets, heaped; 9 boxes |
| `KitIndustrial.cableReel(_ p: Placer)` | ±0.6 × 0...1.2, 0.8 m | low | big wooden reel lying flat; 4 boxes (cylinders) |
| `KitIndustrial.tireStack(_ p: Placer, height: Int = 4, stacks: Int = 2)` | ±(0.35 x stacks) × 0...0.7, 0.2 x height | chest at 5 | tyres as cylinders (stacks 1 to 5); 10 boxes at 4 x 2 |
| `KitIndustrial.drum(_ p: Placer, paint: Paint = .blue)` | ±0.3 × 0...0.6, 0.88 m | low | steel drum (cylinder with hoops); 3 boxes |
| `KitIndustrial.drumGroup(_ p: Placer, cols: Int = 2, rows: Int = 2, spill: Bool = true)` | ±(0.31 x cols + 0.05) × 0...(0.62 x rows + 0.1), 1.08 m with the spill base | chest | mixed-colour drums on a yellow containment base; 14 boxes at 2 x 2 |
| `KitIndustrial.gasCylinders(_ p: Placer, count: Int = 3)` | ±(0.14 x count + 0.06) × 0...0.3, 1.5 m | see-through, thin | chained bottles, mixed colours (count 1 to 8); 12 boxes at 3 |

### Movers and lifts

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitIndustrial.forklift(_ p: Placer, paint: Paint = .yellow, fork: Float = 0.08, loaded: Bool = false)` | ±0.66 × 0...3.6, 2.27 m (mast 2.2) | chest at the rear, see-through cab | forks toward +v, counterweight at v = 0; `fork` is the fork height (0.04 to 1.5), `loaded` puts a pallet load on the forks; 26 boxes (32 loaded) |
| `KitIndustrial.palletJack(_ p: Placer, paint: Paint = .red, loaded: Bool = false)` | ±0.3 × 0...1.7, 1.14 m | low | handle at the back, forks toward +v; 6 boxes |
| `KitIndustrial.scissorLift(_ p: Placer, paint: Paint = .orange, raised: Float = 2.2)` | ±0.66 × 0...2.5, raised + 1.2 (raised 0.8 to 2.6) | deck is a roof, rails are see-through | deck can be mantled; the chassis is 0.62 m high; 21 boxes +8 beams |
| `KitIndustrial.accessStand(_ p: Placer, paint: Paint = .yellow)` | ±0.62 × 0...2.9, 2.7 m | chest to tall | platform 1.62 m up at the back (v 0...1.1), five solid steps down the front (walkable), rails; high ground; 24 boxes +1 beam each side |
| `KitIndustrial.carLift(_ p: Placer, paint: Paint = .grey)` | ±1.9 × 0...4.8, posts 2.8 m | posts tall, thin | two posts at u ±1.6 and four arms at 0.15 m; keeps a clear 2.8 x 4.4 m car bay (u ±1.1, v 0.2...4.6 is free of anything but the arms) and paints a yellow outline; 15 boxes |
| `KitIndustrial.lightPlane(_ p: Placer, stripe: Paint = .red)` | ±5.3 × 0...8.2, 3.05 m | fuselage tall, wing a roof at 2.05 m | tail at v = 0, nose at 7.6, wingspan 10.4 m; 19 boxes +5 beams |
| `KitIndustrial.engineStand(_ p: Placer, paint: Paint = .blue)` | ±0.58 × 0...1.0, 1.22 m | chest | rolling stand with an engine; 18 boxes |
| `KitIndustrial.groundPowerUnit(_ p: Placer, paint: Paint = .yellow)` | ±0.55 × 0...1.95, 1.3 m | chest | tow bar toward +v; 13 boxes |

### Benches, cabinets and machines

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitIndustrial.workbench(_ p: Placer, width: Float = 2.0, vise: Bool = true, pegboard: Bool = true, island: Bool = false)` | ±width/2 × 0...0.75, 0.9 m (pegboard to 2.1 m); island: v -0.6...0.6, no pegboard | low | width 0.6 to 3; wood top, drawer pedestal, lower shelf, vise, clutter; the pegboard is flat on the wall at v = 0 (needs a wall); 40 boxes (21 island) |
| `KitIndustrial.toolChest(_ p: Placer, paint: Paint = .red)` | ±0.4 × 0...0.55, 1.0 m | chest | roll-away chest with drawer pulls; 12 boxes |
| `KitIndustrial.flammableCabinet(_ p: Placer)` | ±0.56 × 0...0.47, 1.65 m | tall | yellow safety cabinet; 8 boxes |
| `KitIndustrial.lathe(_ p: Placer, paint: Paint = .green)` | ±0.96 × 0...0.8, 1.35 m | chest | 13 boxes |
| `KitIndustrial.cncMachine(_ p: Placer, paint: Paint = .grey)` | ±1.25 × 0...1.9, 2.24 m | tall | enclosure with window, pendant, beacon; 13 boxes |
| `KitIndustrial.drillPress(_ p: Placer, paint: Paint = .blue)` | ±0.3 × 0...0.7, 1.92 m | thin | 8 boxes |
| `KitIndustrial.shopPress(_ p: Placer, paint: Paint = .blue)` | ±0.72 × 0...0.7, 2.05 m | see-through | H-frame hydraulic press; 9 boxes |
| `KitIndustrial.compressor(_ p: Placer, paint: Paint = .red)` | ±0.4 × 0...0.75, 1.72 m | chest | upright tank with pump; 7 boxes |
| `KitIndustrial.weldingStation(_ p: Placer)` | ±1.4 × 0...1.6, 1.95 m | low table, screen is not solid | table, orange curtain screen, welder cart, green bottle; 20 boxes |
| `KitIndustrial.conveyor(_ p: Placer, length: Float = 3.0, cartons: Bool = true)` | ±length/2 × 0...0.7, 0.8 m (cartons 1.1) | low | belt along u (length 1.5 to 8); 15 boxes at 3 m |

### Paint, wall and ceiling gear (some do not reserve)

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitIndustrial.guardRail(_ p: Placer, length: Float = 3.0, paint: Paint = .yellow)` | ±length/2 × 0...0.1, 1.05 m | see-through | posts every 1.5 m, two rails, toe plate (length 1 to 12); reserves with a 0.3 m gap; 6 boxes at 3 m |
| `KitIndustrial.floorMarking(_ p: Placer, width: Float = 2.0, depth: Float = 1.5, hazard: Bool = false, line: Float = 0.1)` | ±width/2 × 0...depth, 8 mm | none | yellow outline or yellow-and-black hazard blocks; not solid and **does not reserve** (it is paint: only has to be inside the room); 4 boxes (24 hazard) |
| `KitIndustrial.rollerDoor(_ p: Placer, width: Float = 3.6, height: Float = 3.4, bollards: Bool = true)` | ±(width/2 + 0.38) × 0...0.9, up to height + 0.4 | bollards low | shutter painted flat on the wall (not solid) with hood, slats and hazard foot, plus two yellow bollards in front (width 1.2 to 6, height 3 to 4.5); 21 boxes |
| `KitIndustrial.safetyStation(_ p: Placer)` | ±0.45 × 0...0.15, 0.4 to 1.9 m | none | extinguisher, first-aid box and sign on a wall board; not solid, does not reserve; 8 boxes |
| `KitIndustrial.toolWall(_ p: Placer, width: Float = 2.4)` | ±width/2 × 0...0.06, 1.0 to 2.1 m | none | pegboard of hanging tools flat on the wall; not solid, does not reserve (width 0.6 to 6); 30 boxes at 2.4 m |
| `KitIndustrial.hangingLamp(_ p: Placer, ceiling: Float = 6.0)` | none | none | the game's `hanging_industrial_lamp` prop hung from a ceiling `ceiling` m above the floor (3.0 or more), scaled down in low rooms; 1 prop, no boxes |
| `KitIndustrial.ductRun(_ p: Placer, length: Float = 6.0, y: Float = 3.2)` | ±length/2 × 0...0.7, y to y + 0.9 | none | overhead duct with hangers and two pipes (y at least 2.6 m); not solid, does not reserve; 14 boxes at 6 m |

## Notes for section decorators

- To furnish a whole building, call a furnisher per room: ground-floor warehouses `furnishWarehouse` (or `furnishLoadingBay` for the room
  by the dock side), workshops `furnishWorkshop`, auto shops `furnishGarage`, hangars `furnishHangar`, back rooms `furnishStockroom`.
  Call them before adding anything else to the room so the keep-clear areas are applied first; call `ctx.plainFurniture` only for rooms
  you do not furnish.
- Typical cost: a stockroom 15 to 125 boxes, a 9 x 6 m warehouse about 50, a 38 x 24 m warehouse about 1 300 boxes and 24 props, a
  24 x 14 m workshop about 600, a 34 x 24 m hangar about 1 300. Racks are the dearest piece (up to about 75 boxes); use `levels` 2 and
  `loaded: false` for cheap ones.
- Outdoors use `ctx.outdoors(x, z, turn:)` placers: forklifts, loads, drums, reels, hoppers, conveyors and the plane need flat ground
  (the area refuses slopes over 0.9 m). Pieces that need a wall (`toolWall`, `safetyStation`, `rollerDoor`, a workbench's pegboard) only
  make sense indoors or against a building.
- Wall-hugging items (benches, shelves, racks, cabinets) leave their 0.45 m gap, so two of them side by side are a continuous wall
  with no gap anyone can squeeze through; the furnishers rely on this and keep real lanes of 1 m or more in front.
- `scissorLift`, `accessStand`, `lightPlane` use a few beams (rods). They have no collision.

## Pictures

`--decor-gallery industrial <dir>` writes `row1.png` to `row3.png` (a row of slots each) and one picture per slot, numbered in the
order below. Slots: `palletRack` (3 bays x 3 levels), `palletRackDouble` (island, 4 levels, colours swapped), `palletRackEmpty` (empty and
loaded), `cantileverRack` (pipes and lumber), `palletLoads` (every `Load` kind), `palletStack`, `forklift` (loaded; fork raised),
`forkliftColours`, `palletJack`, `scissorLift`, `accessStand`, `carLift`, `lightPlane`, `workbench` (three widths), `workbenchIsland`,
`toolWall`, `toolChest` (three colours), `flammableCabinet`, `binShelf` (stocked, short, empty), `partsCage`, `hopperBin`, `cableReel`,
`drums` (three drums and a 3 x 2 group), `gasCylinders`, `tireStack`, `lathe`, `cncMachine`, `drillPress`, `shopPress`, `compressor`,
`weldingStation`, `conveyor`, `engineStand` (with the ground power unit), `guardRailMarking` (rail, outline, hazard outline), `rollerDoor`,
`safetyStation`, `overhead` (lamps and a duct run), then the furnishers at two sizes: `stockroomSmall` 3.5 x 3.5, `stockroomLarge` 9 x 6,
`warehouseSmall` 9 x 6, `warehouseLarge` 38 x 24, `workshopSmall` 6.5 x 5, `workshopLarge` 24 x 14, `workshopPortrait` 7 x 13 (long axis across
the other way), `loadingBaySmall` 10 x 7.5, `loadingBayLarge` 32 x 18, `hangarSmall` 14 x 9, `hangarLarge` 34 x 24, `garageSmall` 7 x 5.5,
`garageLarge` 18 x 11. The gallery rooms have their doorway keep-clear (5 x 6 m at the front middle), so small rooms look emptier than
most real ones.
