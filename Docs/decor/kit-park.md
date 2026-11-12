# Kit: park

Parks and open civic ground: picnic tables and pavilions, playgrounds, barbecue pits, trail signs, fences, bleachers and
ball-field dugouts, food-truck patios, water fountains, small stages, ball courts. Everything here is **outdoor**
(`solid | small` boxes, no props, no loot), built from boxes and beams in `Slipstream/Game/Decor/Kits/KitPark.swift`.
It belongs on lawns and plazas: Zilker (9), Auditorium Shores and the trails (10), Mueller's park, the Campus quad and
stadium edge (4), Hyde Park and Travis Heights blocks, Mount Bonnell and the Greenbelt trailheads (8, 14), and the back
lots of any section that wants a rest stop. Pieces are 20 m readable: bright playground paint, white gazebos, dark roofs.

All arrangements place only through `ctx.outdoors`, so roads, buildings, water, trees, slopes over 0.9 m, loot,
other sections' ground and earlier decoration refuse them; a piece that does not fit is skipped. The outdoors area works
in whole square metres: a piece takes every metre cell it touches plus its walking gap, so two pieces end up at least
about a metre apart.

## Room furnishers (indoor kits) / arrangements (outdoor kits)

Every arrangement takes `ctx: DecorContext` and world x/z (`float2(x, z)`), uses `ctx.rng`, and returns the number of
pieces built (0 when nothing fitted). Footprints are measured from the arrangement's `at` point; `turn` is a Placer turn
(0 faces +z, 1 faces -x, 2 faces -z, 3 faces +x) and is the way the arrangement "faces".

| Function | What it does | Good for |
| --- | --- | --- |
| `KitPark.dressPark(_ ctx, rect: WRect, density: Float = 1, fence: KitPark.Fence? = nil)` | Dresses a whole park lawn in one call: two entrance gates (or a fenced edge with four gates when `fence` is given), then about one cluster per 900 m² x `density`, chosen by room: picnic groves, fenced playgrounds, fountain gardens, barbecue areas, food-truck patios, basketball courts, and in big cells one ball field and one concert lawn. Clusters avoid repeating a kind while others fit. Plenty of open grass is left between them | A section's park lawn, rect 12 x 12 m and up (Zilker, Mueller park, the quad). About 550 boxes for 56 x 56 m |
| `KitPark.picnicGrove(_ ctx, at: float2, radius: Float, tables: Int? = nil)` | Picnic tables (some 2.4 m long) on a ring facing the middle, an inner ring when there are many, a barbecue pit (radius 7+), litter bins, a drinking fountain (radius 9+) and, from radius 9 up, a pavilion in the middle (70 %). `radius` 5...16 | A shady spot, a trail rest area, a corner of a lawn. About 120 boxes at radius 12 |
| `KitPark.playground(_ ctx, at: float2, radius: Float, fenced: Bool = true)` | A play structure in the middle; a slide, swing set, seesaw, merry-go-round and sandbox on a ring round it; two picnic tables and a bin outside; a white picket fence (square, `radius + 0.6` out) with two 3.2 m gates. `radius` 7...14 (9 or 10 is right) | Parks, school yards, apartment courtyards. About 530 boxes at radius 12 with the fence; about 110 without (`fenced: false`) |
| `KitPark.barbecueArea(_ ctx, at: float2, turn: Int = 0)` | An 8 m pavilion with tables at the back, two brick barbecue pits and a Texas smoker in a row 7 m out, picnic tables beyond, bins at the sides. Footprint u ±10, v 0...12; the pavilion (u ±4, v 0...5.5) is the part that has to fit | Park shelters, Zilker, Auditorium Shores. About 135 boxes |
| `KitPark.foodTruckPatio(_ ctx, at: float2, turn: Int = 0, tables: Int = 5, bay: Bool = true, truck: ((Placer) -> Bool)? = nil)` | A truck bay (u ±3.4, v 0...2.8), a menu board, up to `tables` umbrella tables in two rows in front, picnic tables at the sides, a bin. The truck is the vehicles kit's: pass `truck: { KitVehicles.foodTruck($0) }` (or whichever piece it offers) and it is called first with a placer at the bay (the truck's back at u = -3.3, v = 1.4 of the patio, facing +u along the bay); if it returns false nothing is built. Without `truck` the bay is reserved empty. Footprint u ±8.5, v 0...9.5 | South Congress, parks, any plaza. About 125 boxes |
| `KitPark.courtYard(_ ctx, at: float2, width: Float = 12, depth: Float = 20, turn: Int = 0)` | A fenced basketball court: green surface with white lines (flush, not solid), a hoop at each end, a 2.8 m chain-link fence with two 3.2 m gates, a bleacher block and a bin outside. Court u ±width/2, v 0...depth; fence 0.6 m out; bleachers about 5 m to the right. Returns 0 unless the whole court plus fence is free and flat enough | School yards, parks, campus. About 130 boxes |
| `KitPark.ballfield(_ ctx, at: float2, turn: Int = 0)` | A ball field with home plate at `at`, the outfield forward: dirt infield with bases and mound (visual), a 4.2 m chain-link backstop with wings, two dugouts on the baselines, bleachers behind the backstop, a 1.9 m board outfield wall on a 27 m arc (segments that do not fit are skipped). Needs the 22 x 22 m infield (u ±11, v -2...20) free and flat; the rest is optional | Campus, Mueller, Zilker's ball fields. About 165 boxes |
| `KitPark.concertLawn(_ ctx, at: float2, width: Float = 10, turn: Int = 0)` | A small stage at `at` facing `turn`, a 12 m deep crowd lane kept open in front of it (claimed, nothing solid goes there), a food cart at each front corner, bleachers and picnic tables round the lawn edge, a sound tent at the back. About u ±16, v 0...32; the stage (width x 6.5) is the part that has to fit. Returns 0 if the stage does not fit | Auditorium Shores, Zilker's hillside, Mueller. About 145 boxes |
| `KitPark.fountainGarden(_ ctx, at: float2, radius: Float)` | A plaza fountain in the middle, a ring of chess tables, white picnic tables, a drinking fountain and bins, and a gazebo when radius is 9 or more. `radius` 6...14 | Plazas, the quad, Capitol grounds' edge. About 100 boxes |
| `KitPark.trailDress(_ ctx, path: [float2], spacing: Float = 45)` and `trailDress(_ ctx, from:, to:, spacing:)` | Along a polyline (any length, any bends): a map kiosk at the start, then a signpost, marker, signpost, marker... every `spacing` m (70 to 130 % jitter) on alternating sides about 2 m off the line (kiosk 2.8, rest stop 3.8), and a rest stop (picnic table, drinking fountain, bin) every fifth. Faces everything at the path | Lady Bird Lake trails, the Greenbelt, Mount Bonnell. About 8 boxes per sign, 30 per rest stop |
| `KitPark.fenceRun(_ ctx, from: float2, to: float2, style: KitPark.Fence = .splitRail, height: Float? = nil, gates: [Float] = [], gateWidth: Float = 3.2)` | A fence along a line (world x/z, any direction: axis-aligned runs are straight, diagonals step in 2 m pieces). `gates` are distances along the line where a gap is left. Segments that do not fit are skipped. Returns the segments built | Park edges, pasture lines, dog runs, lot lines. 4 to 30 boxes per 4 m depending on style (see below) |
| `KitPark.fenceEnclosure(_ ctx, _ rect: WRect, style: KitPark.Fence = .splitRail, height: Float? = nil, gates: Int = 2, gateWidth: Float = 3.2)` | Fences a rectangle: four runs, `gates` of 0 (none), 1 or 2 (opposite sides) or 4 (every side) gaps at random places | Playgrounds, courts, a park boundary |
| `KitPark.findSpot(_ ctx, in: WRect, u: ClosedRange<Float>, v: ClosedRange<Float>, turn: Int = 0, tries: Int = 150) -> float2?` | Not an arrangement: looks for a free flat spot for one that needs room and returns the point to pass as `at:` (nil if none). Reserves nothing. Ask for: `courtYard` u -7...7, v -0.8...20.8; `ballfield` u -11...11, v -2...20; `concertLawn` u -6...6, v 0...20; `barbecueArea` u -4.5...4.5, v 0...12; `foodTruckPatio` u -8.5...8.5, v 0...9.5 | Placing big arrangements on hilly ground: `if let at = KitPark.findSpot(ctx, in: rect, u: -7...7, v: -0.8...20.8) { KitPark.courtYard(ctx, at: at) }` |

Notes on the arrangements:

- **Hills.** `DecorSpace` refuses a footprint whose ground varies by 0.9 m or more, so the big ones (court, ball field,
  concert lawn, patio) fail on random spots (0 of 40 on random Zilker and Greenbelt grass in tests) and succeed with `findSpot`
  (10 of 10 in both; the Lady Bird Lake section has almost no flat land, so it returns nil there). Small pieces and groves work almost anywhere on grass.
- **Boxes.** A section's budget is 18 000 boxes. Picket and iron fences are the expensive part (picket about 4 boxes a
  metre, iron 7); use `.splitRail` or `.board` for long lines. `fenceRun` and `fenceEnclosure` plan every segment
  before claiming any, so corners and abutting segments always fit.
- **Walkways.** Everything leaves at least the 0.45 m gap (0.3 for small things). Playground, court and field fences
  have 3.2 m gates; `dressPark` fences get gates on all four sides. Nothing here blocks a door, a road or loot (the
  area refuses it).
- **Slopes.** Arrangements build each piece at the ground height of its own spot; big
  slabs (court, dirt, stage deck, bleachers) have footings 0.8 to 1 m deep so they sit on slopes.

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint and
builds only if it fits, returning whether it did. Back at v = 0, facing +v, centred on u = 0. Box counts are for the
defaults (beams included). Painted parts use the white material (wood and metal textures are dark), so the tint is the
colour you see. **Cover**: none, low (below 0.9 m, to crouch behind part of the body), chest (0.9 to 1.3 m, full
crouch cover), full (taller than a person, breaks lines of sight).

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitPark.picnicTable(_ p, length: Float = 1.8, tint: UInt8 = stain)` | ±length/2 × 0...1.9, 0.77 m | low (top 0.77, benches 0.45) | 9 boxes. Top and benches solid, legs beams. `tint: whitePaint` gives a white table. Length along u |
| `KitPark.pavilion(_ p, width: Float = 6.5, depth: Float = 4.5, tint: UInt8 = stain, roof: UInt8 = redwood, tables: Bool = true)` | ±width/2 × 0...depth (roof included), eaves 2.9 m, ridge to 4 m | chest (stone half wall 1.05 m at the back, gap in the middle for width ≥ 5.5), roof overhead | 21 boxes at the default (two 2.2 m tables); 69 at 11 x 8. Width ≥ 4.5, depth ≥ 3.6. Posts every 4.5 m. Rows of tables: 1 below depth 6.9, else 2 |
| `KitPark.gazebo(_ p, size: Float = 4, tint: UInt8 = whitePaint, roof: UInt8 = toyGreen)` | ±size/2 × 0...size, posts 2.55 m, roof 3.85 m, finial 4.3 m | chest (balustrade 0.94 m on back and sides, front open 1.4 m) | 43 boxes. 0.2 m step floor. A good sniper nest and photo spot |
| `KitPark.slide(_ p, tint: UInt8 = toyBlue, roof: UInt8 = toyOrange)` | ±0.95 × 0...3.6, deck 1.24 m, roof 2.8 m | low-chest (tower panels to 1.95 m, solid) | 17 boxes. Fort tower, ladder at the front left, wedge slide at the front right (the slide and ladder are not solid). People can climb the deck |
| `KitPark.playStructure(_ p, tint: UInt8 = toyGreen, panel: UInt8 = toyYellow, roof: UInt8 = toyOrange)` | ±2.2 × 0...3.9, decks 1.24 m, roofs 2.8 m | chest to full (two towers and a bridge wall, solid) | 39 boxes. Two fort towers, a bridge, a climbing wall, a ladder and a slide: a small fort in the open |
| `KitPark.swingSet(_ p, swings: Int = 3, tint: UInt8 = toyBlue)` | ±(swings × 0.375 + 0.45) × 0...2.6, beam 2.4 m | none | 20 boxes (swings 1 to 6). Nothing is solid: a landmark and a reason to cross the lawn |
| `KitPark.seesaw(_ p, tint: UInt8 = toyOrange)` | ±1.4 × 0...0.8, plank to 0.92 m | none (fulcrum 0.5 m is the only solid) | 8 boxes |
| `KitPark.sandbox(_ p, width: Float = 2.6, depth: Float = 2.6, tint: UInt8 = stain)` | ±width/2 × 0...depth, 0.3 m | none | 7 boxes, nothing solid (you step in) |
| `KitPark.merryGoRound(_ p, tint: UInt8 = toyBlue, accent: UInt8 = toyOrange)` | ±1.2 × 0...2.4, deck 0.4 m, rails 1.05 m | none (step-on deck) | 11 boxes |
| `KitPark.barbecuePit(_ p)` | ±1.3 × 0...1.1, block 0.78 m, windbreak 1.6 m, chimney 2.5 m | chest and full (windbreak and block, solid) | 18 boxes. Brick firebox, grate, firewood stack and a prep shelf. Put the back to a path |
| `KitPark.smoker(_ p)` | ±2.0 × 0...1.3, tank 1.45 m, stack 2.7 m | chest (tank solid) | 26 boxes. Black Texas offset smoker on wheels with a firewood pile. A flatbed wagon of a thing, good beside a pavilion |
| `KitPark.trailSign(_ p, arrows: Int = 2, tint: UInt8 = stain, board: UInt8 = toyGreen)` | ±0.7 × 0...0.3, 2.0 m | none (post only) | 8 boxes (arrows 1...3: 6 to 11). Boards alternate pointing right and left; face them at the path |
| `KitPark.trailMarker(_ p, band: UInt8 = toyOrange)` | ±0.2 × 0...0.2, 0.99 m | none | 3 boxes |
| `KitPark.trailMapKiosk(_ p, tint: UInt8 = stain)` | ±1.1 × 0...0.7, board 0.95 to 2.0 m, roof 2.7 m | chest (map board solid, 1.05 m up) | 9 boxes. Trailhead map under a gable roof |
| `KitPark.parkFence(_ p, length: Float, style: KitPark.Fence = .splitRail, tint: UInt8? = nil, height: Float? = nil, gap: Float = 0.1)` | ±length/2 × 0...0.18 (0.3 for `.iron`) | chest to full by style: `.splitRail` 0.85, `.picket` 0.95, `.chainLink` 2.0 (or `height`), `.iron` 1.3 on stone piers, `.board` 1.8 | Boxes per 4 m: splitRail 5, picket 18, chainLink 6, iron 31, board 6. Any length; posts every 2 to 3 m. All styles are solid except the pickets and bars (rails collide). For long lines use `fenceRun`: it avoids the one-metre ground cells clashing |
| `KitPark.parkEntrance(_ p, width: Float = 4, tint: UInt8 = CityTint.limestone, sign: UInt8 = stain)` | ±(width/2 + 2.2) × 0...0.8, piers 3.2 m, sign beam 3.0 to 3.5 m, wing walls 0.98 m | chest (wing walls) and full (piers) | 13 boxes. Stone gate piers with a sign beam over a 4 m way and a low wall each side; the opening is clear |
| `KitPark.bleachers(_ p, rows: Int = 4, width: Float = 6, tint: UInt8 = pale)` | ±width/2 × 0...rows × 0.8, height rows × 0.4 (+0.95 rail) | chest to full: the tiers are solid blocks (back rows are the cover) | 17 boxes at 5 rows. Rows 2...8, each step 0.4 m (walkable). Facing +v: the low row is at the front |
| `KitPark.dugout(_ p, width: Float = 4.5, tint: UInt8 = pale, roof: UInt8 = toyBlue)` | ±width/2 × 0...2.2, walls 1.5 m, roof 2.34 m | full (three walls and a roof; front open) | 12 boxes. Block walls, bench inside, rail across the front |
| `KitPark.umbrellaTable(_ p, umbrella: UInt8 = toyOrange, tint: UInt8 = whitePaint, chairs: Int = 4)` | ±1.25 × 0...2.2, table 0.75 m, chairs 0.9 m, canopy 2.65 m | low | 18 boxes. Round table, up to four chairs, striped umbrella (canopy and pole not solid) |
| `KitPark.foodCart(_ p, body: UInt8 = toyOrange, umbrella: UInt8 = toyYellow)` | ±1.2 × 0...1.5, counter 1.0 m, umbrella 2.55 m | chest (cabinet solid) | 17 boxes. Hot dog or taco cart with a stack and menu panel; the customer side is +v |
| `KitPark.menuBoard(_ p, header: UInt8 = toyOrange)` | ±0.9 × 0...0.4, 2.0 m | none (posts only solid) | 8 boxes. Slate board with chalk lines, 1.0 to 1.9 m up |
| `KitPark.vendorTent(_ p, size: Float = 3, canopy: UInt8 = whitePaint, trim: UInt8 = toyOrange)` | ±size/2 × 0...size, canopy 3.0 m | chest (table 0.86 m) | 12 boxes. Pop-up market stall: table, crates and a valance on the +v side |
| `KitPark.drinkingFountain(_ p, tint: UInt8 = pale)` | ±0.7 × 0...0.7, 0.96 m (spout 1.12 m) | low (pedestal solid) | 7 boxes. With a dog bowl |
| `KitPark.fountain(_ p, radius: Float = 2.5, tint: UInt8 = CityTint.limestone)` | ±radius × 0...2 × radius (radius 1.5...4), basin 0.6 m, jet 3.0 m | low (basin block 0.6 m solid, centre column solid) | 8 boxes. Round stone basin with water, a column, two bowls and a jet |
| `KitPark.smallStage(_ p, width: Float = 8, depth: Float = 6, wall: UInt8 = wall(0), canopy: UInt8 = redwood)` | ±width/2 × 0...depth (6...14 × 4.5...8), deck 0.9 m, wall 4.2 m, canopy 4.45 m | chest and full (deck face 0.9 m, back wall and wings, solid) | 27 boxes. Bandshell with stepped wings, speakers, monitors and a lighting bar; three steps (0.3 m each) at the right end of the front |
| `KitPark.basketballHoop(_ p, board: UInt8 = pale)` | ±0.95 × 0...2.0, rim 3.05 m, board to 3.95 m | none (pole only solid) | 7 boxes. Pole at the back, arm, backboard and net face +v |
| `KitPark.soccerGoal(_ p, width: Float = 5)` | ±(width/2 + 0.15) × 0...1.7, 2.14 m | none (front posts solid) | 26 boxes. Width 3...7.4 (net lines are beams); opens toward +v |
| `KitPark.volleyballNet(_ p, width: Float = 6)` | ±(width/2 + 0.2) × 0...0.4, 2.6 m | none (posts solid) | 21 boxes |
| `KitPark.pingPongTable(_ p, tint: UInt8 = pale)` | ±1.45 × 0...1.7, top 0.82 m, net 0.98 m | low | 5 boxes. Concrete table with a steel net |
| `KitPark.chessTable(_ p, tint: UInt8 = pale)` | ±0.7 × 0...2.3, table 0.785 m | low | 8 boxes. Concrete table with a tiled board and two stumps |
| `KitPark.litterBins(_ p, tint: UInt8 = stain)` | ±0.85 × 0...0.8, 1.18 m | chest (solid) | 8 boxes. Wooden enclosure with a roof and two bins |

Tints (static on `KitPark`): `stain` (tan wood), `redwood` (burnt orange, for roofs), `weathered`, `whitePaint`, `toyBlue`,
`toyGreen`, `toyOrange`, `toyYellow`. `KitPark.Fence` is `.splitRail`, `.picket`, `.chainLink`, `.iron`, `.board`.

Typical cost: 5 to 70 boxes per piece (median about 12); no props, no loot.

## Pictures

`--decor-gallery park <dir>`: one picture per slot, in this order:

1. Pieces: `picnic_table` (two lengths), `pavilion`, `pavilion_big`, `gazebo`, `slide`, `play_structure`, `swing_set`,
   `seesaw`, `sandbox`, `merry_go_round`, `barbecue_pit`, `smoker`, `trail_signs` (sign, marker, three-arrow sign),
   `trail_kiosk`, `fences` (the five styles), `park_entrance`, `bleachers` (5 rows), `dugout`, `umbrella_table`,
   `food_cart`, `menu_board`, `vendor_tent`, `drinking_fountain`, `fountain`, `small_stage`, `basketball_hoop`,
   `soccer_goal`, `volleyball_net`, `ping_pong_table`, `chess_table`, `litter_bins`.
2. Arrangements: `picnic_grove` (radius 12), `picnic_grove_small` (6.5), `playground`, `barbecue_area`,
   `food_truck_patio` (empty bay), `court_yard`, `ballfield`, `concert_lawn`, `fountain_garden`, `trail_dress`,
   `fence_run` (split rail with a gate, an iron diagonal, a picket enclosure), `dress_park` (56 x 56 m with entrances).

The gallery cameras are low and far for the big slots; the arrangements read best from the row pictures.
