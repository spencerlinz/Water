# Kit: kitchen

Kitchens and dining: home kitchen runs (cabinets, sink, cooker with hood, fridge, island), dining tables and chairs,
booths and a diner counter, and restaurant kitchen gear (cook line, prep tables, expo pass, walk-in cooler, dish pit,
shelving). It belongs in house and apartment kitchens, dining rooms, break rooms, restaurants and diners (Sixth Street,
South Congress, Hyde Park), canteens (campus, schools, state offices) and on patios and pavement cafés. Code is
`Slipstream/Game/Decor/Kits/KitKitchen.swift`; everything is a static function on `KitKitchen`.

Every piece stands with its **back at v = 0 facing +v** and is **centred on u = 0** unless this page says otherwise.
Every piece is `@discardableResult static func ...(_ p: Placer, ...) -> Bool`: it reserves its own footprint and builds
nothing (returns `false`) if it doesn't fit. Indoors the boxes are `solid | detail | interior`, outdoors `solid | small`
(the placer decides). Legs, handles, plates and clutter are `solid: false`; seats, tops, carcasses and backs collide.

## Room furnishers

Call these with a `DecorRoom` and the section's `DecorContext`. They place everything through `ctx.placer(room, ...)`,
so doors, stairs, doorways and loot are respected; they use `ctx.rng`; they cope with any room from about 2 x 2 m to
40 x 25 m (they build less in rooms that are too tight, and nothing in rooms under 1.9 or 2.4 m, see each). Rooms stay
walkable: runs sit against walls, free-standing pieces keep at least 0.6 m of margin on top of the 0.45 m walking gap
every piece reserves, so aisles are 1.0 m or more, and the pieces were checked in 36 awkward rooms (3 x 3 up to 30 x 22,
no cut-off floor). Tall things (fridge, larder, cooler, shelving, hood, wall cabinets, china cabinets) are never put in
front of a windowed exterior wall; the furnishers read `record.spec.facade` to find the windows. Each leaves the room
furnished; mark the building `furnished` yourself.

| Function | What it does | Good for |
| --- | --- | --- |
| `KitKitchen.furnishKitchen(_ room: DecorRoom, _ ctx: DecorContext)` | Full run on the best bare wall (fridge, cooker with hood, sink, dishwasher, wall cabinets, drawers; 8 cabinet finishes); with 3.6 m across a breakfast island with raised bar (stools from 4.3 m, sometimes a pot rack); a second run opposite when the room is 2.5 to 3.5 m or 4.9 m+ across; extra counters on other walls of big rooms; a dining table with chairs on free floor (rooms of 16 m2+, one per 40 m2); a bin. On a windowed wall the run is low (no fridge, hood or uppers) and the fridge goes on another wall. 1.9 m minimum | Apartment, house and condo kitchens (3 x 3 m to 14 x 9 m); big open-plan flats; staff kitchens |
| `KitKitchen.furnishKitchenette(_ room: DecorRoom, _ ctx: DecorContext)` | One short run (sink, fridge, cabinets, microwave and coffee machine on top, wall cabinets), a bin, and about one table with chairs per 12 m2 (falls back to a bistro four or pair); rooms of 36 m2+ get a second run and carts | Office break rooms, shop back rooms, school staff rooms, 2 x 2 m to 9 x 6 m |
| `KitKitchen.furnishDiningRoom(_ room: DecorRoom, _ ctx: DecorContext)` | Tables with chairs on a grid with 1.1 m aisles (4 seats up to 5 m wide, 6/8/10 in halls 9 m+), settings and centrepieces, a sideboard and china cabinets on the long walls of rooms 4 m+ across, an overturned table or two (cover) in halls of 60 m2+; tiny rooms get a bistro four, pair or a single table. 2 m minimum | Dining rooms, banquet halls, hotel and clubhouse restaurants, mansions in Tarrytown |
| `KitKitchen.furnishRestaurant(_ room: DecorRoom, _ ctx: DecorContext)` | Booths (1.0 m backs, groups of four with gaps) along the long walls, a diner counter with stools on a short wall of rooms 9 x 5 m+, and café tables (bistro fours or dining fours) on a grid in the middle | Restaurants, diners, cafés: 5 x 5 m to 25 x 14 m |
| `KitKitchen.furnishRestaurantKitchen(_ room: DecorRoom, _ ctx: DecorContext)` | Cook line with hood on the best bare wall, prep tables (shelves, some closed) along the opposite wall and an island table in wide rooms, walk-in cooler, dish pit, wire shelving, bins, an expo pass pair in rooms 10 x 8 m+. 2.4 m minimum | Restaurant and cafeteria back-of-house, hotel kitchens, 4 x 5 m to 20 x 12 m |
| `KitKitchen.furnishCafeteria(_ room: DecorRoom, _ ctx: DecorContext)` | A serving line (wells, sneeze guard, tray rail) on a wall 3 m+ long with 4.5 m+ across, bin and cart beside it, canteen tables with benches (2.4 m, 3.6 m in rooms 9 m+) on a grid with 1.2 m aisles, an overturned table now and then in rooms 70 m2+. 3 m minimum | Campus canteens, school lunchrooms, state office cafeterias |
| `KitKitchen.arrangePatioDining(_ ctx: DecorContext, x: Float, z: Float, width: Float, depth: Float, turn: Int = 0) -> Int` | Outdoor: bistro fours and pairs on a 3.4 m grid, starting at (x, z) as the back-centre of a `width` x `depth` patch facing `turn` (0 south, 1 west, 2 north, 3 east), through `ctx.outdoors` so roads, buildings and other sections' ground are refused; returns how many sets it built | Restaurant patios, courtyards, plazas |
| `KitKitchen.arrangeCafeRow(_ ctx: DecorContext, x: Float, z: Float, count: Int, turn: Int = 0) -> Int` | Outdoor: `count` bistro pairs side by side (2.0 m apart) along u from (x, z), through `ctx.outdoors`; returns how many fitted | Sidewalk cafés on Sixth Street and South Congress |

The two outdoor arrangements need the real map ground (they are not in the gallery rooms); the gallery shows the same
bistro sets in its `patioBistro` slot.

## Pieces

Heights are to the top of the highest solid part. Box counts are boxes (beams in brackets) for the default call.
**Cover**: none (can't be hit), low (under 0.6 m), medium (waist high, 0.75 to 0.95 m: crouching hides only the legs),
chest (1.0 to 1.3 m: worth crouching behind), tall (1.5 m+: stops lines of sight).

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitKitchen.counterRun(_ p: Placer, length: Float, segs: [Seg], style: Int = 0, upper: Bool = false, ceiling: Float = 2.6, clutter: Bool = true, fridgeColor: Int = 0, joinL: Bool = false, joinR: Bool = false)` | `length` (or the sum of fixed segments if none is `.fill`) × 0...0.75, worktop 0.91, fridge 1.82, larder 2.1, uppers 1.45 to 2.15, hood to `ceiling` | medium; fridge and larder tall | The kitchen builder: left-to-right modules. `Seg`: `.cab(w)`, `.drawers(w)`, `.fill` (stretches, doors in modules of at most 0.9 m, needs 0.3 m+), `.sink` 1.1 m, `.dishwasher` 0.6, `.range(hood:)` 0.76, `.fridge` 0.9, `.pantry` 0.9, `.open(w)`. Returns false if `length` is below the fixed widths + 0.3 per fill. 16 boxes/m (e.g. 76 boxes (3 beams) for 4.8 m with everything). `joinL`/`joinR`: another run meets here (a corner), so no side gap and the front gap stops 0.62 m short |
| `KitKitchen.wallCabinets(_ p: Placer, length: Float = 1.8, style: Int = 0)` | `length` × 0...0.36, 1.45 to 2.15 | tall (head height) | Wall cabinets alone, over a table or blank wall; not over a counter run (use `upper: true`). Keep off windows. 3 + 2 per 0.6 m |
| `KitKitchen.baseCabinet(_ p: Placer, width: Float = 0.6, style: Int = 0, drawers: Bool = false, flush: Bool = false)` | `width` × 0...0.66, 0.91 | medium | One cabinet with worktop; `flush` removes the side gap so several butt together. 6 boxes |
| `KitKitchen.sinkUnit(_ p: Placer, style: Int = 0, upper: Bool = false)` | 1.1 × 0...0.75, 0.91 (tap 1.2) | medium | Double basin with tap. 13 boxes (2 beams) |
| `KitKitchen.rangeStove(_ p: Placer, hood: Bool = true, ceiling: Float = 2.6, style: Int = 0)` | 0.76 × 0...0.75, 0.91 (back panel 1.12, hood 1.6 to 1.76, chimney to `ceiling`) | medium; chimney tall | Four burners, oven window, knobs. 18 boxes (1 beam) |
| `KitKitchen.fridge(_ p: Placer, color: Int = 0)` | 0.9 × 0...0.75 (handles reach 0.8), 1.82 | tall | 0 stainless, 1 white, 2 black; French doors and freezer drawer. 8 boxes. Keep off windows |
| `KitKitchen.pantry(_ p: Placer, style: Int = 0)` | 0.9 × 0...0.65, 2.1 | tall | Larder cabinet, four doors. 10 boxes. Keep off windows |
| `KitKitchen.dishwasher(_ p: Placer, style: Int = 0)` | 0.6 × 0...0.75, 0.91 | medium | Steel front, handle, control strip. 5 boxes |
| `KitKitchen.island(_ p: Placer, length: Float = 2.0, style: Int = 0, stools: Bool = true, bar: Bool = true)` | (length + 0.06) × 0...1.02, 1.5 with stools; 1.07 bar (0.91 without `bar`) | chest (bar), medium (worktop) | Free-standing. Cabinet doors face -v (the cook side, 2 cm behind v = 0); the raised bar, its solid end panels and the stools are on +v. Put it with its back toward a run, 1.8 m out: `wallPlacer.moved(0, 1.8)`. 7 boxes, +2 boxes (8 beams) per stool |
| `KitKitchen.barStool(_ p: Placer, height: Float = 0.75, cushion: Int = 4, frame: Skin = steelDark)` | 0.4 × 0...0.4 (seat centre at v = 0.2), `height` | low | 0.65 counter, 0.75 bar. 2 boxes (8 beams) |
| `KitKitchen.diningChair(_ p: Placer, wood: Int = 0, cushion: Int = -1)` | 0.46 × 0...0.48, seat 0.46, back 0.92 | low | Only the seat collides. `cushion` -1 for bare wood. 6 boxes |
| `KitKitchen.diningTable(_ p: Placer, length: Float = 1.6, width: Float = 0.9, wood: Int = 0, centerpiece: Bool = true)` | `length` × 0...`width`, 0.75 | medium (top) | Top collides, legs don't (shots pass under). 8 boxes |
| `KitKitchen.roundTable(_ p: Placer, diameter: Float = 1.2, wood: Int = 0)` | d × 0...d, 0.75 | medium | Pedestal; collides as its square. 4 boxes |
| `KitKitchen.bistroSet(_ p: Placer, seats: Int = 2, wood: Int = 2, cushion: Int = -1)` | seats 2: 0.72 × 0...1.5; seats 4: 1.6 × 0...1.6; 0.9 | low | Round table with dark metal chairs; the back chairs' backs are at v = 0. Works outdoors. 24 / 46 boxes |
| `KitKitchen.diningSet(_ p: Placer, seats: Int = 4, wood: Int = 0, chairWood: Int = 0, cushion: Int = -1, settings: Bool = true)` | 4: 1.9 × 0...1.7; 6: 2.9; 8: 3.7; 10: 4.5 (all 1.7 deep); 0.92 | low | Table with chairs (2 a side up to 6, 3 and 4 a side with a head at each end from 6 seats), plates and a centrepiece. 36 / 54 / 70 / 86 boxes |
| `KitKitchen.overturnedTable(_ p: Placer, length: Float = 1.8, wood: Int = 0)` | `length` × 0...0.85, 1.0 | chest | A table on its edge, legs toward the back. Solid slab: real cover. 1 box (4 beams) |
| `KitKitchen.cafeteriaTable(_ p: Placer, length: Float = 2.4, wood: Int = 4)` | `length` × 0...1.5, 0.75, benches 0.46 | low | Canteen table with two benches on steel trestles, 1.8 to 4.8 m. 7 boxes |
| `KitKitchen.booth(_ p: Placer, length: Float = 1.5, cushion: Int = 0, wood: Int = 0, flush: Bool = false)` | 2.0 × 0...`length`, backs 1.0, table 0.75 | chest (two long solid backs) | Diner booth, open at v = `length`, backs against the wall's sides; a row of booths butts together with `flush: true` at a 2.0 m pitch. 12 boxes |
| `KitKitchen.dinerCounter(_ p: Placer, length: Float = 3.6, cushion: Int = 0, style: Int = 1)` | `length` (2.6+) × 0...2.95, back run 0.91, counter 1.05, stools 0.74, menu board to 2.35 | medium to chest | Back counter against the wall with clutter and a menu board, a 0.9 m server lane, the stool counter with footrail and stools; the right-hand 1.0 m end is open to walk through. About 63 boxes (35 beams) at 4 m |
| `KitKitchen.sideboard(_ p: Placer, width: Float = 1.5, wood: Int = 1)` | `width` × 0...0.48, 0.84 (lamp 1.18) | medium | Dining buffet with doors, lamp and vase. 12 boxes |
| `KitKitchen.chinaCabinet(_ p: Placer, width: Float = 1.1, wood: Int = 1)` | `width` × 0...0.45, 1.97 | tall | Wooden base with doors, glazed top with plates. 20 boxes. Keep off windows |
| `KitKitchen.prepTable(_ p: Placer, length: Float = 1.8, closed: Bool = false, shelf: Bool = false, items: Bool = true)` | `length` × 0...0.78, 0.91 (shelf 1.44) | medium (closed: solid base); shelf: tall-ish | Stainless prep table: open legs with under-shelf, or closed with doors; `shelf` adds a wall shelf with stock. 14 to 30 boxes |
| `KitKitchen.cookLine(_ p: Placer, units: [LineUnit] = [...], hood: Bool = true, ceiling: Float = 3.0)` | sum of unit widths × 0...0.95 (hood overhangs to 1.15), 0.91, riser 1.16, shelf 1.42, hood 1.95 to 2.45, chimney to `ceiling` | medium; a riser and shelf behind | `LineUnit`: `.range` 0.9, `.griddle` 0.9, `.fryer` 0.45, `.grill` 0.9, `.prep` 0.6, `.gap` 0.3. Front gap 0.6 m. About 13 boxes per unit (80 for the default six) |
| `KitKitchen.expoPass(_ p: Placer, length: Float = 2.4)` | `length` × 0...0.75, 0.91, shelf 1.74 | medium; shelf blocks above 1.7 | Heat-lamp pass counter; use it as a divider. 15 boxes |
| `KitKitchen.walkInCooler(_ p: Placer, width: Float = 2.4, depth: Float = 1.9, height: Float = 2.35)` | `width` × 0...(`depth` + 0.1), `height` + 0.32 compressor | tall (a block) | Door at the right of the front. Keep off windows; needs the ceiling above `height` + 0.35. 15 boxes |
| `KitKitchen.dishStation(_ p: Placer)` | 3.6 × 0...0.85, 0.91 (dishwasher 1.65) | medium; dishwasher tall-ish | Dirty table, three-bowl sink with spray taps, hood-type dishwasher, clean table, shelf. 31 boxes (4 beams) |
| `KitKitchen.wireShelving(_ p: Placer, width: Float = 1.2, depth: Float = 0.5, stocked: Bool = true)` | `width` × 0...`depth`, 1.84 | partial (tall, with gaps between tiers) | Five tiers stocked with boxes, tubs and plates. 15 to 40 boxes. Keep off windows |
| `KitKitchen.potRack(_ p: Placer, length: Float = 1.2, ceiling: Float = 2.7, reserve: Bool = true)` | `length` × 0...0.5, bar 2.1, pans to 1.84 | none | Hanging pans, nothing solid. `reserve: false` hangs it without taking floor (over an island: `p.moved(0, 0.3)`). 4 boxes (11 beams) |
| `KitKitchen.kitchenCart(_ p: Placer, wood: Int = 2)` | 0.64 × 0...0.48, 0.85 (handle 1.0) | low | Rolling cart with a plate and a bowl. 12 boxes (3 beams) |
| `KitKitchen.buffetLine(_ p: Placer, length: Float = 3.6, style: Int = 1)` | `length` × 0...1.15, 0.91, sneeze guard 1.44 | medium (glass doesn't collide) | Serving line with food wells, sneeze guard and tray rail on the +v side; 2.4 to 6 m. 21 boxes |
| `KitKitchen.kitchenBin(_ p: Placer)` | 0.64 × 0...0.6, 0.9 | medium | The `metal_trash_can` model, solid. 1 prop |

### Variants and palettes

- Cabinet `style` (`styleCount` = 8): 0 maple, 1 white, 2 sage, 3 pale blue, 4 charcoal, 5 walnut, 6 terracotta, 7 butter
  yellow. Worktops are marble, cream stone or butcher block; steel is `KitKitchen.steel` (stainless look).
- Furniture `wood` (`KitKitchen.wood(i)`, 6 values): 0 pale oak, 1 walnut, 2 white, 3 sage, 4 pale blue, 5 red.
- `cushion` (`KitKitchen.cushion(i)`, 6 values): 0 diner red, 1 teal, 2 tan, 3 denim, 4 black, 5 mustard.
- `fridgeColor` / `fridge(color:)`: 0 stainless, 1 white, 2 black.

## Using the kit

- **Prefer the furnishers.** For a house kitchen: `KitKitchen.furnishKitchen(room, ctx)` with the room your section chose;
  for a diner: `furnishRestaurant`, plus `furnishRestaurantKitchen` for its back room. Pick rooms by size and purpose
  (`record.purpose`, `record.spec.tag`, `room.width`/`depth`).
- **Cost.** A kitchen is 180 boxes at 6.5 x 5.5 m, 660 at 14 x 9 m; a restaurant hall 100 to 500; a dining set 36 to 86.
  The section budget is 18 000 boxes: don't furnish every room of a block with the large kinds.
- **By hand**: the building blocks follow `Docs/decor/README.md`. Example, a counter run along a wall of a room:
  ```swift
  let p = ctx.placer(room, wall: .b0, at: 0.5)
  KitKitchen.counterRun(p, length: 4.0, segs: [.fridge, .fill, .range(hood: true), .fill, .sink], upper: true, ceiling: room.height - 0.1)
  KitKitchen.island(p.moved(0, 1.8), length: 2.2)
  ```
- **Windows**: `upper: true`, hoods, fridges, larders, coolers, shelving and china cabinets block windows above 1 m.
  Don't use them on a windowed exterior wall (the furnishers check; by hand, use `upper: false`, `hood: false`).
- **Cover in rooms**: runs, islands (bar 1.07 m), booths (backs 1.0 m), cook lines, prep tables, coolers and overturned
  tables are the cover; dining sets are only low. Rooms with cover still leave 1 m lanes.
- **Ceilings**: `ceiling` parameters (hood chimneys, pot rack chains) default to 2.6 to 3.0 m; pass `room.height - 0.05`.

## Pictures

`--decor-gallery kitchen <dir>` (set `SLIPSTREAM_ASSETS` in a worktree) writes one picture per slot, in this order:
`counterRun_oak`, `counterRun_sage_pantry`, `counterRun_charcoal`, `baseCabinet`, `wallCabinets`, `sinkUnit`,
`rangeStove`, `dishwasher`, `fridge` (three colours), `pantry`, `island`, `island_counter`, `barStool`, `diningChair`,
`diningTable`, `roundTable`, `bistroSet` (pair and four), `diningSet_4`, `diningSet_6`, `diningSet_8`, `diningSet_10`,
`overturnedTable`, `cafeteriaTable`, `cafeteriaTable_long`, `sideboard`, `chinaCabinet`, `booth`, `dinerCounter`,
`prepTable` (open with shelf, and closed), `cookLine`, `expoPass`, `walkInCooler`, `dishStation`, `wireShelving`,
`potRack`, `kitchenCart`, `buffetLine`, `kitchenBin`, `patioBistro`; then every furnisher in a `_small` and a `_large`
room (`furnishKitchen_small`, `furnishKitchen_large`, `furnishKitchenette_*`, `furnishDiningRoom_*`,
`furnishRestaurant_*`, `furnishRestaurantKitchen_*`, `furnishCafeteria_*`). A gallery room has the same door zone as a
real one (5 m wide, 3 m deep), so the small rooms are 5 m and up. The gallery camera looks along the floor and hides
rooms behind their back wall: `SLIPSTREAM_KDEBUG=1` (or `2` for awkward sizes from 3 x 3 to 30 x 22 m) also prints, for
each room, an ASCII plan, how many boxes it cost and whether any floor is cut off, and each piece's box count.
`SLIPSTREAM_KZOOM=1` shrinks the slots so the camera comes close to a piece, and `SLIPSTREAM_KNAME=<text>` prints
the plans of rooms with that text in their name.
