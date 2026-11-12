# Kit: yard

Yards: fences and gates, sheds, porches and decks, patio sets, grills and smokers, trampolines, swing sets, pools and hot tubs,
garden beds, carports, mailboxes and the odds and ends of a backyard (fire pit, clothesline, flamingos). It is for the ground round
houses and apartments (Hyde Park, Tarrytown, Travis Heights, West Lake Hills, East Side, Mueller, South Congress), for pool courts
behind apartment blocks, and, piece by piece, for roofs and terraces (patio sets, grills, pergolas, hot tubs, hammocks, garden
beds work on any placer).

Everything is outdoors: boxes are `solid | small` (drawn close and at middle distance), thin or see-through parts are not solid, and
nothing needs an interior. All pieces are in `enum KitYard`; the options `KitYard.FenceStyle` (`.picket .privacy .vinyl .chainLink
.ranch`) and `KitYard.Theme` (`.cookout .kids .garden .pool .relax .workshop`) are nested in it.

Things to know before using it:

- **Use the arrangements for ground.** They take a `DecorContext`, place only through `ctx.outdoors`, use `ctx.rng`, keep 2.6 m round
  every door in the city (the area itself does not know about doors) and only build on lawn, dirt, gravel and similar ground (never on a
  sidewalk, plaza or road). They return how many pieces they placed.
- **Cells.** The outdoor area works in whole-metre cells. A fence panel takes a cell-wide strip, so `fenceLine` snaps to whole metres
  (lines to the middle of a cell, panels on whole metres) and runs of panels butt together. Placing a fence yourself, put panels on whole
  metres too, and fence panels reserve with no walking gap so they can touch.
- **Fences are not walls.** People mantle or jump 1.1 to 1.9 m fences; a gate leaves a gap of 1.7 m (open leaf swung back into the yard).
  `fenceYard` always puts the gate on the sides you list.
- **Budget.** A whole house yard at density 1 is about 90 boxes on average (measured over 300 houses of the real map; 18 000 boxes is
  about 190 of them). Use `density: 0.4` for a district with hundreds of houses; fences are the biggest cost (a picket panel is 10
  boxes, a chain-link panel 6 boxes and 2 beams, privacy and vinyl 4, ranch 5).
- Pieces use `Placer` defaults, so they also work from `ctx.placer(roof, ...)`: on a flat roof use them for the terrace set (patioSet,
  loungeSet, pergola, grill, kettleGrill, smoker, outdoorKitchen, hammock, gardenBed, firePit, hotTub, binRow, clothesline).
- Beams (`Placer.beam`) do not collide: swing chains, net lines, chain-link diagonals, ladder rails. Every part that matters to movement is
  a box. Pools (the in-ground one) are flush with the ground and walkable; the above-ground pool is a solid drum.

## Room furnishers (indoor kits) / arrangements (outdoor kits)

All take a `DecorContext`; `density` (default 1) thins out (below 1) or fills (above 1) the optional pieces.

| Function | What it does | Good for |
| --- | --- | --- |
| `KitYard.dressHouseYard(_ ctx: DecorContext, house: BuildingRecord, density: Float = 1) -> Int` | A whole house yard: a fence round the back and sides in 60% of cases (random style, gate on the back side), a porch, deck or pergola patio on the back wall, sometimes a carport on a side wall, a themed backyard in the rest of the back ground, and the front yard. The front stays open | Every `BuildingPurpose.house`, and apartments or condos with grass round them |
| `KitYard.frontYard(_ ctx: DecorContext, house: BuildingRecord, density: Float = 1) -> Int` | The front of a house (the side its first door is on): garden beds either side of the walk (3.4 m or more from the door), a mailbox out by the street, a row of bins and a basketball hoop at the corners, flamingos. Nothing within 2.6 m of the door | Front lawns; call it alone when you want a bare back |
| `KitYard.backyard(_ ctx: DecorContext, rect: WRect, theme: Theme? = nil, density: Float = 1) -> Int` | Fills a rectangle of open ground with themed pieces: one theme per 90 m2 (up to five; `theme` is used first), pieces tried at random spots and facings, 0.9 m or more between pieces, with a privacy screen or two as cover. Fits any size or shape (a 6 x 5 m patch gets one or two pieces) | Back lots, courtyards, grass behind a row of shops, school and campus lawns |
| `KitYard.cluster(_ ctx: DecorContext, at: float2, radius: Float, theme: Theme? = nil) -> Int` | One themed vignette within `radius` of a point (random theme if none): a cookout (patio set, grill or smoker, bins), kids' yard (trampoline, swing set, slide, hoop), garden (shed, beds, rack), pool party, lounge (sofa set, fire pit, hammock) or workshop | Spots in a park or between buildings that want something to fight around; radius 5 to 9 m |
| `KitYard.fenceLine(_ ctx: DecorContext, from: float2, to: float2, style: FenceStyle = .picket, gates: Int = 1, facing: Int? = nil) -> Int` | A fence along a line (snapped to the dominant axis and to whole metres), panels of up to 3 m, `gates` open 2 m gates spread along it (only on lines of 5 m or more). Panels that hit something or a door are left out, so the run just has a gap. Returns panels and gates built. `facing` is the quarter turn of the front face (default south for lines along x, west for lines along z) | Lot lines, property edges, pens, a fence along a road verge |
| `KitYard.fenceYard(_ ctx: DecorContext, rect: WRect, style: FenceStyle = .picket, open: Set<Side> = [], gates: Set<Side> = [.south]) -> Int` | A fence round a rectangle (whole-metre cells), front faces outward, corners joined, no fence on the `open` sides, one gate on each side in `gates` | Backyards, pool courts, compounds, school yards (use `.chainLink`) |
| `KitYard.poolCourt(_ ctx: DecorContext, rect: WRect) -> Int` | A fenced pool court: chain-link fence with a gate on two sides, an in-ground pool in the middle (up to 9 x 4.6 m), sun loungers down both long sides, parasol tables at the ends, a hot tub in a corner, flower beds and a screen. Works from about 11 x 9 m; smaller courts get the fence and a few pieces | Apartment and condo courtyards, hotels, club grounds |
| `KitYard.curbside(_ ctx: DecorContext, from: float2, to: float2, facing: Int? = nil, spacing: Float = 14) -> Int` | Mailboxes (a quarter of them brick) and sometimes a row of bins every `spacing` m (jittered) along a line, facing `facing` (the street side; default south for lines along x, west for lines along z) | The grass edge of a residential street |

Typical use for a neighbourhood section:

```swift
for r in ctx.buildings where r.purpose == .house {
    KitYard.dressHouseYard(ctx, house: r, density: 0.5)   // the building itself still needs a furnisher from the other kits
}
```

The lower level, for a decorator who wants to compose by hand, is `KitYard.Site` (a way to get a placer) with the same functions taking a
`Site` first: `put(site, cx, cz, turn:, w:, d:) { piece($0) }` builds a piece centred at (cx, cz) unless a door or bad ground is in the
way, `scatter(site, rect:, items:)` tries a list of pieces, `items(theme, site)` is a theme's piece list. `Site(ctx)` is the real one.

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint and builds only if it
fits, returning whether it did. Back at v = 0, facing +v, centred on u = 0 (except where noted). Box counts are for the default options
(beams counted apart). Cover: **tall** blocks sight and bullets; **chest** is 1.0 to 1.3 m to crouch behind; **low** is under 0.9 m;
**see-through** blocks people but not bullets or sight.

### Fences and gates (reserve with gap 0: panels sit end to end)

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitYard.privacyFence(_ p: Placer, length: Float = 3, height: Float = 1.8, tint: UInt8 = CityTint.lightConcrete, mat: CityMat = .wood)` | ±length/2 × 0...0.11, 1.92 m | tall | Boards, two posts, a cap: 4 boxes. `mat: .linen` is a white vinyl one; `tint` varies the stain. Also fine freestanding as a screen |
| `KitYard.picketFence(_ p: Placer, length: Float = 3, tint: UInt8 = 0)` | ±length/2 × 0...0.11, 1.2 m | see-through | White. Posts and rails (0.18, 0.8 m) are solid, the pickets are not. 10 boxes per 3 m |
| `KitYard.chainLinkFence(_ p: Placer, length: Float = 3, height: Float = 1.8)` | ±length/2 × 0...0.11, 1.85 m | see-through | Posts, four thin rails that stop people, diagonals for the mesh: 6 boxes + 2 beams |
| `KitYard.ranchFence(_ p: Placer, length: Float = 3)` | ±length/2 × 0...0.14, 1.25 m | none (rails) | Cedar posts, three rails: 5 boxes |
| `KitYard.gate(_ p: Placer, width: Float = 1.4, style: FenceStyle = .picket, open: Bool = true)` | ±width/2 × 0...0.11 (open: 0...width - 0.2), 1.3 to 2.05 by style | open: none; closed: as its fence | `width` includes the posts (opening = width - 0.24, so `fenceLine` uses 2). Open: the leaf swung back into the yard along +v, hinged at u < 0: people walk through. 8 to 12 boxes |
| `KitYard.estateGate(_ p: Placer, width: Float = 4.6, tint: UInt8 = 0)` | ±width/2 × 0...2.0, 2.62 m | tall (pillars) | Brick pillars with stone caps, two open iron leaves: 14 boxes + 14 beams. Reserves with a 0.2 m gap. For a big house drive, a school entrance, a campus lane |
| `KitYard.mailbox(_ p: Placer, brick: Bool = false, tint: UInt8 = CityTint.siding(2))` | ±0.25 × 0...0.6, 1.24 m | none | Post (or brick pedestal) box with a flag; opening faces +v (the street). 6 boxes |

### Buildings and covers

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitYard.shed(_ p: Placer, width: Float = 2.4, depth: Float = 2.0, tint: UInt8 = CityTint.lightConcrete, roofTint: UInt8 = CityTint.tar)` | ±(width/2 + 0.15) × 0...depth + 0.3, 2.75 m | tall (full block) | Wood siding, gable roof, white-trimmed double door, window, slab. 9 boxes. Door side is +v |
| `KitYard.metalShed(_ p: Placer, width: Float = 1.8, depth: Float = 1.2, tint: UInt8 = CityTint.lightConcrete)` | ±(width/2 + 0.05) × 0...depth + 0.15, 1.95 m | tall (full block) | 5 boxes |
| `KitYard.porch(_ p: Placer, width: Float = 4.0, depth: Float = 2.2, tint: UInt8 = 0, swing: Bool = true)` | ±(width/2 + 0.1) × 0...depth + 0.4, roof 3.05 m | chest (railing 1.34 m) | Back against a house wall. Deck 0.42 m (one step up at the front middle), posts, railings (solid rails, balusters not), sloping roof, porch swing. 31 boxes + 4 beams. **Do not put it over a door** |
| `KitYard.deck(_ p: Placer, width: Float = 4.5, depth: Float = 3.5, tint: UInt8 = CityTint.wall(2))` | ±width/2 × 0...depth + 0.4, 1.37 m | chest (railing) | Raised backyard deck 0.45 m, step, railing on three sides, a bench along the back. 37 boxes |
| `KitYard.pergola(_ p: Placer, width: Float = 3.6, depth: Float = 3.2, tint: UInt8 = 0)` | ±width/2 × 0...depth + 0.15, 2.78 m | none (posts) | Four posts, beams and slats at 2.5 m, a vine on two corners. 15 boxes |
| `KitYard.pergolaPatio(_ p: Placer, tint: UInt8 = 0)` | ±2.0 × 0...3.75, 2.78 m | low (table, chairs) | A pergola with a patio table and four chairs under it. 31 boxes |
| `KitYard.carport(_ p: Placer, width: Float = 3.4, depth: Float = 5.5, locker: Bool = true)` | ±(width/2 + 0.2) × 0...depth + 0.35, 2.85 m | tall (the locker) | Four posts, sloping metal roof at 2.5 m, concrete pad, a locker. Back at the house wall. Width 5.6 for two cars. 8 boxes |

### Patio, grills

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitYard.patioSet(_ p: Placer, canopy: UInt8? = CityTint.burntOrange, cushion: UInt8 = CityTint.siding(2))` | ±1.6 × 0...3.2, table 0.75, parasol 2.55 m | low | Round table, four white chairs, parasol (not solid; `canopy: nil` for none). 17 boxes |
| `KitYard.loungeSet(_ p: Placer, cushion: UInt8 = CityTint.siding(3))` | ±2.2 × 0...3.1, 0.85 m | low to waist | Wicker sofa against the back, two armchairs, glass coffee table, rug. 19 boxes |
| `KitYard.sunLounger(_ p: Placer, towel: UInt8 = CityTint.siding(2))` | ±0.45 × 0...2.0, 0.68 m | low | Head end at the back. 5 boxes. Reserves with a 0.3 m gap |
| `KitYard.grill(_ p: Placer)` | ±1.2 × 0...0.7, hood 1.2 m | chest (crouch behind it) | Gas grill on a cart, side shelves, propane tank. 9 boxes |
| `KitYard.kettleGrill(_ p: Placer)` | u -0.4...1.1 × 0...0.7, 1.27 m | low | Charcoal kettle on three legs, side shelf. 5 boxes + 3 beams |
| `KitYard.smoker(_ p: Placer)` | u -1.1...1.8 × 0...0.9, chimney 2.26 m | chest (1.3 m block) | Texas offset smoker with firebox, chimney and a woodpile. 9 boxes + 2 beams (one hidden collision box). Footprint is lopsided: centre it with `moved(-0.35, 0)` |
| `KitYard.outdoorKitchen(_ p: Placer, width: Float = 3.0)` | ±(width/2 + 0.05) × 0...1.5, counter 0.95, hood 1.32 m | chest | Stone-clad island with built-in grill and hood, sink, back splash, two stools. 13 boxes + 2 beams |

### Play

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitYard.trampoline(_ p: Placer, diameter: Float = 3.0, net: Bool = true)` | ±diameter/2 × 0...diameter, 0.86 m (net 2.4 m) | low (a block people jump on) | Collision is a 0.86 m block (hidden box); the net poles and net are not solid. 15 boxes + 18 beams (9 boxes with `net: false`) |
| `KitYard.swingSet(_ p: Placer, width: Float = 3.6, frame: UInt8 = CityTint.burntOrange)` | ±(width/2 + 0.1) × 0...2.2, 2.4 m | none | A-frames, top bar, two seats on chains; the legs and chains are beams (no collision), the feet and bar are solid. 7 boxes + 8 beams |
| `KitYard.slide(_ p: Placer, tint: UInt8 = CityTint.siding(2))` | ±0.8 × 0...2.7, 2.1 m | low (the slide is a 1.14 m block) | Tower with a roof, ladder, slide. 21 boxes |
| `KitYard.basketballHoop(_ p: Placer, tint: UInt8 = CityTint.burntOrange)` | ±1.0 × 0...1.4, 3.95 m | none (a base block) | Weighted base, pole, backboard (not solid) at 3.9 m, rim at 3.05 m. 4 boxes + 13 beams. The rim end faces +v |
| `KitYard.dogHouse(_ p: Placer, tint: UInt8 = CityTint.siding(4))` | ±0.5 × 0...1.2, 1.0 m | low | 4 boxes |

### Water

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitYard.pool(_ p: Placer, width: Float = 6, depth: Float = 3.4)` | ±width/2 × 0...depth, 0.12 m | none | In-ground pool: paved deck round bright water (flush, not solid, walkable), a ladder, and a diving board (solid) when 5 x 3.2 m or more. 9 boxes + 4 beams. Reserves with a 0.3 m gap |
| `KitYard.aboveGroundPool(_ p: Placer, diameter: Float = 4.5)` | ±diameter/2 × 0...diameter + 0.8, 1.2 m | chest and more (solid drum) | Wall 1.2 m with water on top, step ladder on +v. People can mantle onto the rim. 3 boxes + 2 beams |
| `KitYard.hotTub(_ p: Placer, round: Bool = false)` | ±1.1 × 0...2.9, 1.12 m | waist | Wood cabinet, white shell, water, half cover, step on +v. 5 boxes |

### Garden and extras

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitYard.gardenBed(_ p: Placer, length: Float = 2.4, depth: Float = 1.0, variant: Int = 0)` | ±length/2 × 0...depth, walls 0.4 m (cages to 1.0 m) | low | Raised bed; `variant` 0 vegetables with tomato cages, 1 flowers, 2 shrubs. Plants are not solid. About 11 boxes. Gap 0.35 |
| `KitYard.birdbath(_ p: Placer)` | ±0.3 × 0...0.6, 0.76 m | low | 4 boxes |
| `KitYard.flamingos(_ p: Placer, count: Int = 2)` | ±0.3 × count × 0...0.4, 1.0 m | none | Pink plastic flamingos on stakes (1 to 3). 4 boxes each, not solid |
| `KitYard.wheelbarrow(_ p: Placer, tint: UInt8 = CityTint.siding(3))` | ±0.4 × 0...1.5, 0.72 m | low | Handles at the back. 8 boxes |
| `KitYard.clothesline(_ p: Placer, length: Float = 4)` | ±length/2 × 0...1.0, 1.9 m | none | Two posts with sheets and shirts (cloth is not solid). 9 boxes + 3 beams |
| `KitYard.firePit(_ p: Placer, fire: Bool = true)` | ±1.6 × 0...3.2, ring 0.4, flame 0.8 m | low (the ring) | Stone ring, logs, a flame, four stump seats. 10 boxes + 2 beams |
| `KitYard.firewoodRack(_ p: Placer, width: Float = 2.0)` | ±width/2 × 0...0.7, 1.62 m | tall-ish (a 1.2 m solid stack) | Stacked logs under a lean-to roof. 7 boxes |
| `KitYard.binRow(_ p: Placer, count: Int = 3)` | ±0.34 × count × 0...0.8, 1.07 m | chest | 1 to 4 wheelie bins, 0.68 m apiece. 3 boxes per bin |
| `KitYard.hammock(_ p: Placer, tint: UInt8 = CityTint.siding(2))` | ±1.7 × 0...1.0, 0.95 m | none | On a steel stand; the frame is beams, the hammock is not solid. 6 boxes + 5 beams |

## Pictures

`--decor-gallery yard <dir>` makes one picture per slot (`01_privacy_fence.png`, ...) and `row1.png` to `row3.png`.
Slots, in order:

- **Fences and gates:** `privacy_fence`, `vinyl_fence`, `picket_fence`, `chain_link_fence`, `ranch_fence` (two panels each), `gate_picket_open`,
  `gate_privacy_closed`, `gate_chain_open`, `gate_ranch_closed` (a gate between two panels), `estate_gate`, `mailboxes` (post and brick).
- **Buildings and covers:** `shed`, `metal_shed`, `porch`, `deck`, `pergola`, `pergola_patio`, `carport` (those that hang off a house stand
  before a stretch of wall).
- **Patio and grills:** `patio_set`, `lounge_set`, `sun_loungers`, `grills` (gas and kettle), `smoker`, `outdoor_kitchen`.
- **Play:** `trampoline`, `swing_set`, `slide`, `basketball_hoop`, `dog_house`.
- **Water:** `pool`, `above_ground_pool`, `hot_tubs` (square and round).
- **Garden and extras:** `garden_beds` (the three variants), `garden_bits` (birdbath, flamingos, wheelbarrow, a bin), `clothesline`, `fire_pit`,
  `firewood_rack`, `bin_row`, `hammock`.
- **Arrangements:** `fence_lines` (the five styles with a gate each), `backyard_cookout`, `backyard_kids`, `backyard_garden`,
  `backyard_pool`, `backyard_relax`, `backyard_workshop` (each fenced with a privacy fence and a gate on the south side),
  `house_yard` (a mock house with its door on the south wall: the front yard is nearest the camera) and `house_yard_back` (door on the north
  wall: the back yard is nearest), `pool_court`, `curbside`, `cluster_kids`, `cluster_cookout`. The arrangement slots are placed with the
  gallery's fixed seed, so they show one random draw each.

For a close aerial picture of one arrangement set `YARD_ONLY=<slot name>` (then `row1.png` is that slot from the air); `YARD_ONLY=pieces` or
`YARD_ONLY=arr` narrows the gallery; `YARD_ONLY=real` dresses the first 300 houses of the real map and prints boxes, pieces and how many
solid boxes ended up within 1.5 m of a door (0); `YARD_COUNT=1` prints box and beam counts per slot.
