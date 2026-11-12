# Kit: shop

Everything a shop needs: shelving and aisles, checkouts and service counters, glass cases, drinks coolers and freezers,
clothes racks and fitting rooms, mannequins and window stages, vending machines, carts and baskets, and the signs that
go with them (wall, hanging, blade, A-frame, roadside pylon). Use it for the ground floors of buildings with the
`.shop` purpose (South Congress, Sixth Street's daytime shops, the Drag, East Side corner shops, Hyde Park's grocer),
for any retail floor in a mixed building, and for the pavement in front of them. All in `KitShop`
(`Slipstream/Game/Decor/Kits/KitShop.swift`).

How it behaves, so a section can use it without surprises:

- **Colours.** Goods are `.linen` tinted in shop colours; frames are pale `.linen`/`.iron`. `brand: Int` (0...5, any int
  wraps) picks the accent for header bands, signs, end panels and counter fronts: 0 navy, 1 red brick, 2 orange, 3 green,
  4 yellow on charcoal, 5 teal. The furnishers choose a brand per room with `ctx.rng`, so two shops on one street differ.
- **Footprints.** Every piece reserves its own footprint (`p.reserve`) with a walking gap of `gap` (default 0.45 m) and
  returns `false` if it didn't fit, so just try it. Back at v = 0, facing +v, centred on u = 0, except where the table
  says otherwise. Wall-flush things (signs, pegboard) and ceiling-hung signs reserve nothing and never fail.
- **Collision.** Chest-high and taller pieces carry a hidden solid box (glass cases and coolers stop bullets but you can
  see through the drawn parts); thin decoration is not solid. Soft goods (hung garments, window mannequins) don't block.
- **Windows.** The furnishers keep everything above about 1 m off walls that may have windows (see `exteriorWalls`).
  `windowDisplay` and `garmentWall` are safe in front of windows; nothing else tall is.
- **Cost.** About 7 to 37 boxes a piece; the furnishers come to roughly 3 to 4 boxes per square metre of a filled shop.
  A section should furnish the shops that matter, not every room.

## Room furnishers

All take a room from a building (`record.allRooms`, `record.room(floor:part:)`) and `ctx`, place only through
`ctx.placer(room, ...)`, use `ctx.rng` for every choice, return the number of pieces built, and never block a door, the
stairs, a doorway or loot (the room's area refuses those footprints; furnishers also keep a 1 m walkway round everything,
checked with the section tools: **0 blocked** across 206 rooms of South Congress's mixed buildings, ground and upper
floors, split and whole). They work from about 3 x 3 m (a till and a shelf) to 40 x 25 m (tested), either orientation.
`lowWalls: [DecorRoom.Wall]?` names walls where only knee-to-hip-high units may stand (nil: the outside walls of a real
building, which may have windows).

| Function | What it does | Good for |
| --- | --- | --- |
| `KitShop.furnishGeneralStore(_ room: DecorRoom, _ ctx: DecorContext, lowWalls: [DecorRoom.Wall]? = nil) -> Int` | Drinks coolers on one tall long wall, shelving on the others (0.95 m along windows), a till bay (shelf + checkout) a few metres from the door, a vending machine, parallel aisles of gondolas down the long axis (chest-high or tall by chance, 1.5 m aisles, cross aisles every 4.8 m, hanging aisle signs), then pallet displays, spinner racks, freezers, a produce stand and baskets, and carts by the door | Corner shops, convenience stores, groceries, pharmacies, hardware. 3 x 3 m and up |
| `KitShop.furnishBoutique(_ room: DecorRoom, _ ctx: DecorContext, lowWalls: [DecorRoom.Wall]? = nil) -> Int` | Till bay by the door, fitting rooms on a tall wall (one run of 2 to 4), garment rails and shelving on tall walls, window stages with mannequins along outside walls, and a middle of clothes racks, round racks, display tables, sale bins, mannequins, tiered displays and mirrors | Clothes, shoe, vintage and thrift shops. 4 x 4 m and up |
| `KitShop.furnishGiftShop(_ room: DecorRoom, _ ctx: DecorContext, lowWalls: [DecorRoom.Wall]? = nil) -> Int` | Till bay, tall glass cabinets and shelving on tall walls, glass-topped cases and low shelves along outside walls, a service counter in rooms from about 60 m2, and scattered counter cases, display tables, spinner racks, tiered displays and mirrors | Gift, jewellery, electronics, book, record and souvenir shops. 4 x 4 m and up |
| `KitShop.furnishMarket(_ room: DecorRoom, _ ctx: DecorContext, lowWalls: [DecorRoom.Wall]? = nil) -> Int` | Two or three till bays, coolers on both long walls, a deli counter on a tall wall, a produce zone at one end (produce stands, pallets, freezers, baskets, sale bins) and chest-high gondola aisles in the rest, carts by the door | Supermarkets, wholesale stores, food halls, market halls. 8 x 6 m and up, best from 14 x 9 m |
| `KitShop.arrangeStorefront(_ p: Placer, width: Float = 6, style: Int = 0, brand: Int = 0) -> Int` | Outdoors: a wall sign and a blade sign on the facade, and pavement goods along `width`. Style 0 greengrocer (produce stands, baskets, A-frame), 1 clothier (two clothes racks, sale bin, A-frame), 2 general (vending machine, spinner rack, cart row, A-frame). Stand on the pavement against the facade facing out (`ctx.outdoors(x, z, turn:)`) | Shop fronts on sidewalks. Wants about 3 m of clear pavement in front |
| `KitShop.exteriorWalls(_ room: DecorRoom) -> [DecorRoom.Wall]` | Helper: the walls of the room that lie on the building's outside (none for the gallery's rooms) | Deciding what to put against windows |

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint and
builds only if it fits, returning whether it did. Footprints are u (across, centred) x v (forward from the back).
`gap` is the walking gap claimed round it (0 to butt units end to end). Boxes are for the default size.

**Shelving, coolers, counters**

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitShop.wallShelving(_ p: Placer, length: Float = 2.4, height: Float = 2.0, brand: Int = 0, gap: Float = 0.45)` | length × 0.45, height (2.0) | tall wall of shelves; at 0.95 hip cover; solid | against a wall; uprights every 1.2 m, brand header on top; 18 boxes at 2.4 x 2.0 (9 at 1.2 x 0.95) |
| `KitShop.gondola(_ p: Placer, length: Float = 2.4, height: Float = 1.3, brand: Int = 0, gap: Float = 0.45)` | length × 0.9, 1.3 (1.7 tall) | 1.3 is chest-high cover, 1.7 breaks sight lines; solid | free-standing double-sided aisle shelf, end panels in brand colour; 22 boxes at 2.4 m |
| `KitShop.drinkCooler(_ p: Placer, length: Float = 2.4, height: Float = 2.1, brand: Int = 0, gap: Float = 0.45)` | length × 0.8, 2.1 | tall glass wall: blocks bullets, see-through; solid | against a wall; glass doors, bottles on 4 shelves, lit header; 37 boxes at 2.4 m |
| `KitShop.chestFreezer(_ p: Placer, length: Float = 1.8, brand: Int = 0, gap: Float = 0.45)` | length × 0.9, 0.9 | low (hip) | island freezer with goods in the open top; 11 boxes |
| `KitShop.tieredDisplay(_ p: Placer, width: Float = 1.6, brand: Int = 0, gap: Float = 0.45)` | width × 0.9, 0.9 steps, board to 1.9 | low steps | against a wall; three steps of shoes or boxes under a brand board; 18 boxes |
| `KitShop.checkoutCounter(_ p: Placer, length: Float = 2.0, staffSpace: Float = 0, brand: Int = 0, tint: UInt8 = CityTint.wall(6), gap: Float = 0.45)` | length × 0.98, 0.92 (register to 1.4, lane sign to 2.3) | low (hip); only the 0.92 m counter is solid | customers on +v, cashier at v < 0; `staffSpace` (m) reserves that room too; belt, register, card reader; 13 boxes |
| `KitShop.serviceCounter(_ p: Placer, length: Float = 3.0, brand: Int = 0, tint: UInt8 = CityTint.wall(6), gap: Float = 0.45)` | length × 0.88, 1.0 (glass case 1.49) | chest-high glass case; solid | deli, bakery, pharmacy; goods in the case; 22 boxes at 3.6 m |
| `KitShop.displayCase(_ p: Placer, length: Float = 1.4, brand: Int = 0, tint: UInt8 = CityTint.wall(6), gap: Float = 0.45)` | length × 0.6, 1.01 | low (waist); glass blocks bullets | glass-topped counter case, goods on two levels; 16 boxes at 1.4 m |
| `KitShop.tallVitrine(_ p: Placer, width: Float = 0.9, height: Float = 1.95, brand: Int = 0, gap: Float = 0.45)` | width × 0.45, 1.95 | tall glass cabinet, see-through; solid | against a wall; wider than 0.9 m it is a run of cabinets with mullions; 14 boxes at 0.9 m, 28 at 2.7 |
| `KitShop.vendingMachine(_ p: Placer, brand: Int = 1, gap: Float = 0.45)` | 0.9 × 0.8, 1.85 | tall (full cover) | window with five rows of products, keypad, slot; 27 boxes |

**Clothes**

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitShop.clothesRack(_ p: Placer, width: Float = 1.2, gap: Float = 0.45)` | width × 0.6, 1.55 | garments block 0.45 to 1.5 m; solid | free-standing rail on two posts; 9 boxes |
| `KitShop.roundRack(_ p: Placer, gap: Float = 0.45)` | 1.0 × 1.0, 1.7 | garments block 0.55 to 1.45 m; solid | pole, drum of garments in two colours, price card; 7 boxes |
| `KitShop.garmentWall(_ p: Placer, length: Float = 2.4, brand: Int = 0, gap: Float = 0.45)` | length × 0.6, 2.3 | none (soft, not solid) | against a wall; two rails of hung garments and a shelf of folded stacks; safe in front of windows; 24 boxes at 2.4 m |
| `KitShop.fittingRooms(_ p: Placer, count: Int = 3, brand: Int = 0, gap: Float = 0.45)` | count × 1.1 × 1.2, 2.1 | full-height partitions; curtains are not solid | against a wall; each booth enterable through its curtain gap, with mirror and stool; 36 boxes for 4 |
| `KitShop.mannequin(_ p: Placer, outfit: UInt8 = 0, solid: Bool = true, gap: Float = 0.45)` | 0.5 × 0.5, 1.78 | thin full-height blocker; solid unless `solid: false` | on a round base; `outfit` is a tint (0 picks one); 13 boxes |
| `KitShop.displayTable(_ p: Placer, width: Float = 1.6, depth: Float = 0.9, brand: Int = 0, gap: Float = 0.45)` | width × depth, 0.85 (stacks to 1.15) | low (waist); the slab is solid, legs and stacks are not | folded stacks on top, boxes on a lower shelf; 14 boxes |
| `KitShop.saleBin(_ p: Placer, width: Float = 1.4, brand: Int = 1, gap: Float = 0.45)` | width × 0.7, 0.8 (card to 1.35) | low (hip) | heaped trough with a SALE card; 16 boxes |
| `KitShop.standingMirror(_ p: Placer, gap: Float = 0.45)` | 0.7 × 0.35, 1.8 | thin | framed mirror on feet; 7 boxes |
| `KitShop.windowDisplay(_ p: Placer, width: Float = 2.4, mannequins: Int = 2, backdrop: Bool = false, brand: Int = 0, gap: Float = 0.45)` | width × 1.0, 0.24 stage | none; the stage is steppable, mannequins and bags are not solid | its front (+v) is what the street sees: place it 1 m inside the glass facing the glass, `wallPlacer.moved(0, 1).turned(2)`; `backdrop` adds a lettered panel (not solid); 30 boxes with 2 mannequins |

**Produce, stock and carts**

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitShop.produceStand(_ p: Placer, length: Float = 1.8, brand: Int = 3, gap: Float = 0.45)` | length × 0.9, 0.8 (board to 1.45) | low (hip) | three stepped crates of fruit and vegetables, price board; 29 boxes |
| `KitShop.palletDisplay(_ p: Placer, layers: Int = 3, brand: Int = 2, gap: Float = 0.45)` | 1.2 × 1.0, 0.14 + 0.3 per layer (1.1 at 3) | chest-high at 3 layers; solid | pallet of cartons, brand carton on top, header card; 14 boxes |
| `KitShop.spinnerRack(_ p: Placer, brand: Int = 2, gap: Float = 0.45)` | 0.7 × 0.7, 1.76 | thin (pole and base) | four drums of cards or sunglasses; 7 boxes |
| `KitShop.shoppingCart(_ p: Placer, loaded: Bool = false, gap: Float = 0.45)` | 0.64 × 1.0, 0.99 (handle at v = 0) | low (hip) | wire basket, tray, wheels; 24 boxes (25 loaded) |
| `KitShop.cartRow(_ p: Placer, count: Int = 5, gap: Float = 0.45)` | 0.64 × (1.0 + 0.22 per extra cart), 1.0 | low (hip) | nested carts end to end along +v, back against a wall; 34 boxes for 5 |
| `KitShop.basketStand(_ p: Placer, gap: Float = 0.45)` | 0.5 × 0.4, 1.1 | thin | pole with nested baskets; 8 boxes |
| `KitShop.pegboard(_ p: Placer, length: Float = 2.4, brand: Int = 4)` | length × 0.1, y 0.9 to 2.2 | none, flat on a wall, reserves nothing | hardware and toy shops: packs on hooks; 17 boxes at 2.4 m |

**Signs** (reserve nothing; they cannot fail)

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitShop.wallSign(_ p: Placer, width: Float = 2.4, height: Float = 0.6, y: Float = 2.3, brand: Int = 0, style: Int = 0)` | width × 0.1, from `y` to `y + height` | none, not solid | flat on a wall (indoors, or outdoors with the placer on the facade); style 1 adds a light stripe; 11 boxes |
| `KitShop.hangingSign(_ p: Placer, width: Float = 1.2, height: Float = 0.45, y: Float = 2.1, ceiling: Float = 2.9, brand: Int = 0)` | width × 0.1, bottom at `y` | none, not solid | double-sided, on two cables up to `ceiling` (pass `room.height`); hang over aisles; 12 boxes |
| `KitShop.bladeSign(_ p: Placer, y: Float = 2.6, brand: Int = 0)` | 0.06 × 0.95 out from the facade, panel 0.5 tall from `y` | none, not solid | placer on the facade facing out; iron bracket and lettered panel; 12 boxes |
| `KitShop.aFrameSign(_ p: Placer, gap: Float = 0.45)` | 0.6 × 0.5, 0.95 | low | pavement sandwich board with chalk lettering; reserves ground; 6 boxes |
| `KitShop.signTotem(_ p: Placer, height: Float = 4.0, brand: Int = 0, gap: Float = 0.45)` | 1.6 × 0.5, 4.0 | only the base and post are solid | roadside pylon for a shop or strip, outdoors; brand cabinet and price board; 31 boxes |

## Using it

```swift
// A shop: furnish every room of the ground floor.
for room in record.allRooms { KitShop.furnishGeneralStore(room, ctx) }
record.furnished = true

// Something specific: a checkout in a corner of a room.
let p = ctx.placer(room, wall: .a0, at: 0.3)
KitShop.wallShelving(p, length: 2.4, gap: 0)                 // shelf on the wall
KitShop.checkoutCounter(p.moved(0, 1.45), brand: 2)           // counter with a staff pocket behind

// The pavement outside it.
KitShop.arrangeStorefront(ctx.outdoors(x, z, turn: 2), width: 6, style: 1, brand: 1)
```

- To fill a wall with units, call a wall piece with `gap: 0` end to end (the furnishers do this, with a 0.5 m strip
  reserved in front), or pass a longer `length` to one call.
- Window stages: `KitShop.windowDisplay(wall.moved(0, 1.0).turned(2), width: 2.4)` where `wall` is
  `ctx.placer(room, wall: w, at: t)`.
- Add hanging signs over aisles with `KitShop.hangingSign(p, y: room.height - 0.8, ceiling: room.height)`.

## Pictures

`--decor-gallery shop <dir>`: row1 to row3 show the whole kit from above; then one picture per slot:

- 01 wallShelving, 02 wallShelving low (0.95 m, for window walls), 03 gondola, 04 gondola tall, 05 drinkCooler,
  06 chestFreezer, 07 tieredDisplay, 08 checkoutCounter, 09 serviceCounter, 10 displayCase, 11 displayCase long,
  12 tallVitrine, 13 tallVitrine run
- 14 clothesRack, 15 roundRack, 16 garmentWall, 17 fittingRooms (4), 18 mannequin, 19 displayTable, 20 saleBin,
  21 produceStand, 22 palletDisplay, 23 spinnerRack, 24 vendingMachine, 25 shoppingCart (loaded), 26 cartRow,
  27 basketStand, 28 standingMirror, 29 windowDisplay, 30 windowDisplay backdrop, 31 pegboard
- 32 wallSign, 33 wallSign stripe, 34 hangingSign, 35 bladeSign, 36 aFrameSign, 37 signTotem
- 38 to 40 storefront greengrocer, clothier, general (`arrangeStorefront` styles 0 to 2)
- Rooms (the two open sides are `lowWalls` so the camera sees in; the gallery's door keeps 5 x 6 m clear): 41 to 44
  generalStore tiny (3.4 x 3.4, door area cleared), small 6.5 x 5.5, medium 11 x 8.5, large 18 x 12; 45 to 47
  boutique tiny, small 7 x 6, large 16 x 12; 48 to 50 giftShop tiny, small, large 15 x 11; 51 to 53 market small
  8 x 6.5, medium 14 x 9.5, large 30 x 18; 54 to 56 generalStore, boutique and giftShop in narrow rooms (5.5 x 14,
  6 x 13, 6 x 12: the other orientation); 57 market huge 40 x 25.
