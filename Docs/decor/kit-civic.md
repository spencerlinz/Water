# Kit: civic

Public buildings: the Capitol and its chamber, the campus (lecture halls, classrooms, libraries, locker halls), schools,
courthouses and museums, plus their stone forecourts. 41 pieces, 8 indoor room furnishers and 3 outdoor arrangements.
Everything is built from boxes (no new assets; the monument uses the `gothic_statue` prop). Use it for
`record.purpose == .civic` buildings, for stone institutions (`facade .stone`) and for any lobby, hall or school room.

Conventions used below: **u** across (centred on 0), **v** forward, the back of a piece at v = 0 and the piece facing +v.
"Footprint" is what the piece reserves (u × v, metres). Every piece reserves before it builds and returns `false` if
it doesn't fit. Heights are from the floor. Box counts are what a piece adds against the section budget.

How to read "cover": **tall** blocks sight lines (1.8 m or more), **chest** is chest-high or crouch-high (1.0 to 1.3 m),
**low** is waist-high (0.7 to 0.95 m, a crouched player is mostly hidden), **none** is flat or see-through.

## Room furnishers

All take `(_ room: DecorRoom, _ ctx: DecorContext)`, place only through `ctx.placer(...)` (so the stairs, doors,
doorways and loot are refused), use `ctx.rng`, and work for any room from about 3 × 3 m up to 40 × 25 m (the
effect gets richer as the room grows). Each first keeps every building door that opens into the room clear (a 4.4 m
square), whatever the area keeps, so it can never wall a door in. They choose their **front wall** as the one opposite
the entrance (or a short end when the room has no door). Tall pieces (over 1 m) go on inner walls or freestanding
1.3 m or more from outer walls, so windows stay clear; low pieces and flat wall hangings go anywhere. A room next to a
dividing wall is furnished on both sides correctly: call it for each of `record.allRooms`.

| Function | What it does | Good for |
| --- | --- | --- |
| `KitCivic.furnishLectureHall(_:_:)` | Stage (dais, lectern, screen) and flags at the front wall; rows of tiered seats on risers (each row 14 cm higher, three steps), 1 m side lanes, a 1.2 m centre aisle from 10 m wide; banners. Seat backs are chest-high cover. | Campus lecture halls, auditoriums. 8 × 6 m and up (a 4 × 4 m room gets a lectern, chalkboard and a row or two). |
| `KitCivic.furnishClassroom(_:_:)` | Chalkboard (and a screen when wide), teacher's desk, a bank of lockers on an inner rear wall, low shelves on side walls, notice board, flag, then rows of student desks (pairs, or singles when narrow) with 0.95 m aisles and 0.85 m lanes between rows; ~10% of desks are left out. | School and campus classrooms, 4 × 4 m up to about 14 × 10 m. Desks are low cover; lockers and shelves give the tall and chest cover. |
| `KitCivic.furnishLibrary(_:_:)` | Circulation desk at the front wall, low reference shelves on the side walls, study carrels on an inner rear wall, a row of reading tables (from 7 × 10 m), then ranks of double-sided stacks running away from the desk (2.1 m, a quarter of them 1.3 m) with 1.4 m aisles and a cross aisle when long; book cart. | Libraries. From 5 × 5 m (a few stacks); at 14 × 10 m and up it is a proper library with long tall sight lines and chest-high stacks to fight round. |
| `KitCivic.furnishLobby(_:_:)` | Reception desk at the front wall flanked by flags, a floor seal (or a monument when 11 m or more across, half the time) in the middle, two rings of columns (10 × 9 m and up), two security screening lanes with a guard desk near the entrance (13 m long and up), benches, tall display cases (inner walls), busts, table cases and stone benches spaced along the walls, banners. | Capitol rotunda and entrance halls, university and state-office lobbies, museum foyers. From 4 × 4 m (a desk, a bench and a flag). |
| `KitCivic.furnishHallway(_:_:)` | For narrow, long rooms (1.9 m wide and up): lockers (full and half height, in one or two colours) and trophy cases on the inner wall, notice boards in the gaps, hall benches, drinking fountains and notice boards on the outer wall (low only). A room 6.5 m or wider also gets an island of double-sided lockers down the middle. | School and campus corridors, long halls. One side only below 3.4 m wide. |
| `KitCivic.furnishMuseum(_:_:)` | Wall cases (tall on inner walls, 1.05 m table cases elsewhere), busts and stone benches along the walls with gaps, banners, a grid of table cases, busts and benches through the middle with 2.4 m lanes; with a monument and a rope line when 12 × 9 m or more. The glass cases are see-through but stop bullets. | Exhibit halls, galleries, the Capitol's history rooms. From 5 × 5 m. |
| `KitCivic.furnishChamber(_:_:)` | The presiding rostrum (or a lectern when narrow) with flags and banners at the front wall; rows of members' desks (pairs, in runs of three with 1 m breaks) with side lanes and a centre aisle; from 16 m deep a public gallery: a balustrade across with a gap, then two rows of pews. | The Capitol's House and Senate chambers, courtrooms, council rooms. From 6 × 5 m (lectern and desks). |
| `KitCivic.furnishWaitingRoom(_:_:)` | Reception counter at the front wall, two notice boards, banner, drinking fountain and flag, rows of backed benches facing the counter with a centre aisle from 9 m wide. | Courthouse, DMV and clinic waiting rooms, bus-station style halls. From 5 × 5 m. |

## Arrangements (outdoor)

All take `(_ ctx: DecorContext, x: Float, z: Float, turn: Int)`, place only through `ctx.outdoors`, so roads, buildings,
water, slopes, trees, loot and other sections' ground are refused piece by piece (any part that doesn't fit is left out).
`turn` faces the open front, where visitors arrive; (x, z) is the middle of the arrangement's back edge unless stated.

| Function | What it does | Footprint | Good for |
| --- | --- | --- | --- |
| `KitCivic.arrangeFlagPlaza(_:x:z:turn:)` | A monument with the statue on its steps (centred on x, z), three flagpoles (US + Texas, Texas, burnt orange) behind it, four granite benches facing it, two busts, a black granite memorial wall at the back. About 70 boxes. | u ±7, v -9.7...+3.9 relative to (x, z) | Capitol grounds, the campus quad, a civic square. Needs flat, open ground about 15 × 14 m. |
| `KitCivic.arrangePortico(_:x:z:turn:columns:height:)` | A columned portico (columns 3 to 12, default 6, 3.4 m apart, `height` default 7 m to the capital tops) on a low platform under an entablature, benches between the columns, a flagpole at each end, two busts in front. About 70 boxes for 6 columns. | (columns - 1) × 3.4 + 7 wide, v 0...5 | The front of the Capitol or a hall. The columns are tall cover with 2.9 m gaps between them. |
| `KitCivic.arrangeMemorial(_:x:z:turn:)` | A long black granite memorial wall (7 m, 1.3 m high) with a balustrade at each end, two granite benches facing it, two busts and a flagpole behind. About 50 boxes. | u ±6.8, v -2.7...+3.7 | A small plaza, a campus corner, a lawn. Chest-high cover along the wall. |

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint and
builds only if it fits, returning whether it did. Indoor pieces use the Placer defaults (solid | detail | interior);
pieces marked *in/out* also work outdoors (outdoor placers: solid | small, footings sunk 0.3 m so they sit on slopes).
Thin things (cloth, boards, screens, floor inlays, ropes) are not solid. Glass cases and shelving are drawn as
frames and collide as one hidden solid box.

### Lecture hall and classroom

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitCivic.lectureRow(_ p: Placer, seats: Int = 6, rise: Float = 0, gap: Float = 0.3, upholstery: UInt8 = siding(7))` | (seats × 0.55 + 0.12) × 1.2, seat backs 1.05 m | chest | ~22 boxes (6 seats). Tiered seats with a fixed desk and end panels, facing +v. `rise` lifts the row on a riser that also runs 0.3 m forward over the walking gap, so rows 1.5 m apart with rising `rise` form steps. `gap` is kept free round it. Up to 16 seats. |
| `KitCivic.dais(_ p: Placer, width: Float = 4, depth: Float = 1.8, height: Float = 0.3)` | width × (depth + 0.4 step), 0.1 to 0.45 m | none | 3 boxes. A low stage with a front step, facing +v. |
| `KitCivic.lectern(_ p: Placer)` | -0.45...0.45 × 0...1.5 (body at v 1.0...1.5), 1.1 m | low | 4 boxes. Speaker stands behind it (at v < 1.0, inside the footprint). Slanted top, a gold plaque and a microphone. Faces the audience at +v. |
| `KitCivic.lectureStage(_ p: Placer, width: Float = 5, depth: Float = 2.0, height: Float = 0.3, screen: Bool = true)` | width × (depth + 0.4), lectern 1.1 m, screen to 2.67 m | low | 10 boxes. A dais, a lectern on it and a projector screen on the wall behind. Put it against the front wall of a hall, facing +v. |
| `KitCivic.projectorScreen(_ p: Placer, width: Float = 3.2)` | width × 0.14, y ≤ 2.67 m | none | 3 boxes. Flat on a wall, not solid. Only checks the wall strip is free, claims nothing (see "wall hangings" below). |
| `KitCivic.chalkboard(_ p: Placer, width: Float = 3.6)` | width × 0.14, y 0.92...2.16 m | none | 8 boxes. Green board in a frame with a tray, flat on a wall, not solid. Wall hanging. |
| `KitCivic.classroomDesk(_ p: Placer, pair: Bool = false, seat: UInt8 = burntOrange, gap: Float = 0.2)` | 0.7 (1.4 for a pair) × 1.1, desk 0.76 m, chair back 0.88 m | low | 7 boxes (14 for a pair). A student chair and tablet-arm desk, facing +v: chair at the back, desk in front. |
| `KitCivic.teacherDesk(_ p: Placer)` | -0.85...0.85 × 0...1.4, 0.76 m (chair 1.0) | low | 10 boxes. Walnut desk with two drawer pedestals, monitor, papers and a rolling chair at the back; faces the class at +v. |

### Library

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitCivic.libraryStack(_ p: Placer, bays: Int = 3, height: Float = 2.1, seed: Int = 0)` | (bays × 0.9 + 0.1) × 0.6 (both long sides are fronts), 2.1 m | tall (chest at `height` 1.3) | 25 to 35 boxes (3 to 4 bays). Free-standing double-faced stack with colour-banded books. Use `height` 1.2 to 1.3 for chest-high reference stacks. Keep tall ones 1.3 m off outer walls. 1 to 8 bays. |
| `KitCivic.libraryLowShelf(_ p: Placer, bays: Int = 3, height: Float = 1.1, seed: Int = 0)` | (bays × 0.9 + 0.1) × 0.38, 1.1 m | chest | ~14 boxes (3 bays). Single-faced, for walls and under windows (height 0.7 to 1.5). |
| `KitCivic.readingTable(_ p: Placer, seats: Int = 4)` | (ceil(seats / 2) × 0.85 + 0.4) × 1.95, table 0.78 m | low | 19 boxes (4 seats). Table with chairs on both long sides and two green lamps. |
| `KitCivic.studyCarrel(_ p: Placer, desks: Int = 3)` | desks × 0.9 × 1.15, panels 1.15 m | chest | 20 boxes (3 desks). Desks with privacy panels and chairs; the student sits at +v looking at the back panel. |
| `KitCivic.bookCart(_ p: Placer, seed: Int = 0)` | 0.9 × 0.45, 0.95 m | low | 13 boxes. A loaded trolley with books, facing +v. |
| `KitCivic.circulationDesk(_ p: Placer, width: Float = 3.4)` | width × 2.15, counter 1.06 m | chest | 19 boxes. Teal and white library desk: credenza at the wall, staff aisle, counter with a book-return bin and scanner. The counter stops 0.9 m short of the right end (+u) so staff can walk in. Facing +v (patrons). |

### Desks and security

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitCivic.receptionDesk(_ p: Placer, width: Float = 3.4, top: UInt8 = granite, body: UInt8 = 0)` | width × 1.9, counter 1.06 m | chest | 17 boxes. Mahogany desk with a granite top, monitors and chairs on the staff side, 0.9 m staff gap at the right end (+u). Faces +v (visitors). |
| `KitCivic.securityDesk(_ p: Placer, width: Float = 2.2)` | width × 1.3, counter 1.1 m (monitors 1.45) | chest | 11 boxes. Guard's desk with a chair and a bank of three monitors, faces +v. |
| `KitCivic.metalDetector(_ p: Placer)` | -0.65...0.65 × 0...0.5, 2.3 m | the posts only | 6 boxes. Walk-through arch, 0.9 m passage, walk through along v. |
| `KitCivic.xrayConveyor(_ p: Placer)` | -0.5...0.5 × 0...2.1, 1.3 m (monitor 1.7) | chest | 9 boxes. Baggage scanner with belts either side, travelling along v. |
| `KitCivic.screeningLane(_ p: Placer)` | -0.65...1.0 × 0...2.1 | chest (scanner) | 15 boxes. A detector to walk through (left) beside an x-ray belt (right). Stack lanes 1.65 m apart for a checkpoint; leave a free side so it isn't a wall. |

### Lockers, benches and fixtures

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitCivic.lockerBank(_ p: Placer, units: Int = 6, tiers: Int = 1, both: Bool = false, tint: UInt8 = siding(7))` | (units × 0.305) × 0.42 (0.84 with `both`), 1.93 m | tall | 27 boxes (6 units, 1 tier); 51 (2 tiers or `both`). Painted doors with vents and handles in `tint`; `tiers: 2` half-height doors; `both` doors on both faces for a free-standing island. Abuts neighbours (0.05 m sides) and keeps 0.5 m clear in front. 1 to 16 units. |
| `KitCivic.waitingBench(_ p: Placer, length: Float = 1.8, seat: UInt8 = 53)` | length × 0.55, seat 0.45 m, back 0.9 m | low | 5 boxes. Backed bench with steel ends. |
| `KitCivic.hallBench(_ p: Placer, length: Float = 1.8)` | length × 0.4, 0.47 m | none | 4 boxes. Backless oak bench with a shoe shelf. |
| `KitCivic.stoneBench(_ p: Placer, length: Float = 1.8, back: Bool = true, tint: UInt8 = granite)` | length × 0.55 (0.45 without back), seat 0.47 m, back 0.85 m | low | 4 boxes. Granite bench, *in/out*. |
| `KitCivic.drinkingFountain(_ p: Placer)` | -0.25...0.25 × 0...0.4, 1.2 m | low | 6 boxes. Stainless fountain with a backsplash and a sign, faces +v. |
| `KitCivic.noticeBoard(_ p: Placer, width: Float = 1.6, seed: Int = 0)` | width × 0.1, y 1.0...1.94 m | none | ~10 boxes. Cork board with pinned papers, flat on a wall, not solid. Wall hanging. |
| `KitCivic.wallBanner(_ p: Placer, width: Float = 0.9, top: Float = 3.1, length: Float = 2.2, tint: UInt8 = burntOrange)` | width × 0.1 | none | 5 boxes. Hanging cloth banner with a pale stripe and a gold device. `top` is the rod height: pass `room.height - 0.4` under low ceilings. Wall hanging. |
| `KitCivic.sealMedallion(_ p: Placer, radius: Float = 1.6)` | 2R × 2R square (v 0...2R, centre at v = R), 0.04 m | none | 8 boxes. Floor seal: granite ring, brass ring, limestone field and compass cross. Walkable, not solid, radius 0.8 to 3 m. |

### Display and statuary

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitCivic.displayCase(_ p: Placer, width: Float = 1.4, depth: Float = 0.8, tall: Bool = false, seed: Int = 0)` | width × depth, 1.05 m (tall: 1.95 m) | chest (tall: tall) | 17 boxes (low), ~27 (tall). Walnut base, brass frame, artefacts inside; the glass is see-through (hidden solid volume stops bullets). `tall` is a wall cabinet with shelves. |
| `KitCivic.trophyCase(_ p: Placer, width: Float = 2.0, seed: Int = 0)` | width × 0.45, 2.0 m | tall | ~33 boxes (2.2 m). Wall cabinet of gold cups on glass shelves, see-through. Inner walls only. |
| `KitCivic.bust(_ p: Placer, tint: UInt8 = limestone)` | 0.6 × 0.6, 1.7 m | low | 6 boxes. Marble bust on a pedestal. *In/out*. |
| `KitCivic.monument(_ p: Placer, tint: UInt8 = limestone, statue: Bool = true)` | -1.8...1.8 × 0...3.6 (centre v 1.8), plinth 2.0 m + statue 1.7 m | chest to tall | 5 boxes + 1 prop. Stepped plinth with a bronze plaque and the `gothic_statue` prop. *In/out*. |

### Columns, flags, rails

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitCivic.column(_ p: Placer, height: Float = 3.4, round: Bool = true, tint: UInt8 = limestone)` | 0.9 × 0.9, `height` (2.0 up) | tall, 0.66 m wide | 5 boxes. Stone column on a base, round or square. Pass `room.height - 0.02` to reach the ceiling. *In/out*. |
| `KitCivic.colonnade(_ p: Placer, count: Int = 5, spacing: Float = 3.2, height: Float = 4.5, entablature: Bool = true, round: Bool = true, tint: UInt8 = limestone)` | ((count - 1) × spacing + 1.0) × 1.5, `height` + 0.7 with the entablature | tall (columns) | 1 + 5 × count + 2 boxes. A row of columns on a low platform under an entablature, columns centred on v 0.45, `spacing` 2.2 m or more. Indoors set `entablature: false` under low ceilings. *In/out*. |
| `KitCivic.flagStand(_ p: Placer, flag: Flag = .usa, side: Int = 1)` | u -0.3...1.25 (side -1: -1.25...0.3) × 0...0.5, 2.65 m | none (base only) | 5 to 10 boxes. Indoor flag on a weighted stand; flag flies to the right (+u), or left with `side: -1`. `Flag` is `.usa`, `.texas`, `.orange`, `.navy`. |
| `KitCivic.flagpole(_ p: Placer, height: Float = 9, flags: [Flag] = [.usa, .texas])` | u -0.5...2.8 × 0...1.0, `height` + 0.24 | thin tall (14 cm box that collides) | 15 boxes for 2 flags. Granite base, round pole, gold ball, one to three flags stacked from the top, flying toward +u. *Outdoor.* |
| `KitCivic.balustrade(_ p: Placer, length: Float = 3, height: Float = 1.0, tint: UInt8 = limestone)` | length × 0.35, 1.0 m (0.8 to 1.2) | chest | 15 boxes (3 m). Stone balustrade with turned balusters; collides as one solid. *In/out* (galleries, landings, terraces). |
| `KitCivic.stanchions(_ p: Placer, length: Float = 3)` | length × 0.4 (posts every 2.5 m or less), 1.0 m | none | 11 boxes (3 m). Brass posts and red velvet rope; not solid. *In/out*. |
| `KitCivic.memorialWall(_ p: Placer, length: Float = 4, height: Float = 1.2)` | length × 0.5, 1.2 m (1.0 to 1.5) | chest | 8 boxes. Black granite wall with a limestone cap and rows of engraved names. *In/out*. |

### The Capitol chamber

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitCivic.pew(_ p: Placer, length: Float = 2.4, gap: Float = 0.3)` | length × 0.66, back 1.06 m | chest | 6 boxes. Panelled bench with a tall back and end panels, facing +v. Rows 1.0 m apart (0.34 clear). |
| `KitCivic.chamberDesk(_ p: Placer, seats: Int = 2, gap: Float = 0.3)` | (seats × 0.95) × 1.1, desk 0.78 m (pigeonholes 1.0 m) | low | ~7 boxes (1 seat), 21 for 3 seats. Walnut desk with green leather inlay and a chair per seat; the member sits at the back, facing +v. Neighbours along u butt up (0.02 m); `gap` is kept clear in front and behind (1.9 m row pitch works). 1 to 4 seats. |
| `KitCivic.rostrum(_ p: Placer)` | -1.7...1.7 × 0...2.8, desk 1.56 m, seal to 3.15 m | chest | 15 boxes. Presiding officer's platform (0.4 m), step, granite-topped desk, high-backed chair and a gold seal on the wall behind. Faces +v. |

## Notes for section decorators

- **Calling a furnisher**: `for room in record.allRooms { KitCivic.furnishChamber(room, ctx) }` then `record.furnished = true`.
  Room areas are shared per call of `allRooms`: use the same `DecorRoom` values for everything you put in a room.
  Furnishers may be combined in one room (the second sees the first's footprints), but place the one that suits the room
  first.
- **Wall hangings** (`projectorScreen`, `chalkboard`, `noticeBoard`, `wallBanner`) only check that the wall strip is free
  and claim nothing, so floor pieces can still stand in front of them. Place them before pieces that stand against the
  same wall if you want them kept off tall cabinets; the furnishers do.
- **Windows**: tall pieces (lockers, tall stacks, trophy and tall display cases, columns) should be kept off outer
  walls; the furnishers do it by checking the wall is next to the dividing wall (`room.rect` against `record.inner`).
- **Doors**: the furnishers clamp their own 4.4 m clear square on every door of the building. A few buildings have doors
  the area's own keep-clear list misses, so call `ctx.placer(room, ...)` pieces through a furnisher first if you hand-place
  more.
- **Colours**: tints are the 64-colour palette: wood is `.wagon` (mahogany) and `.sandstone` (oak), cloth is `.linen`,
  `.plaster` is painted metal and wood, `.white` is stone and brass. Interiors render dark; pass bright `tint`s
  (burnt orange `10`, `CityTint.siding(7)` light blue, `CityTint.siding(3)` green, `53` teal) for lockers, seats and banners.
- **Cost**: the whole kit places about 140 boxes per furnished room on average (a library rank is ~30 boxes, a
  lecture row ~22, a classroom desk 7). A 20 × 12 m lecture hall is about 450 boxes. Stay within the 18 000 box budget by
  choosing the furnisher for the room rather than furnishing every room.
- Tested with `--decor-check` by furnishing all 5 604 buildings with each furnisher in turn: 0 blocked, 0.8 s for the
  whole city.

## Pictures

`--decor-gallery civic <dir>`: one slot per piece (indoor ones against a wall), then the furnishers each in a small and
a large room (plus a tall, narrow room to check the other orientation):
`lecture-rows`, `lecture-stage`, `lectern-dais`, `projector-screen`, `chalkboard`, `classroom-desk`, `teacher-desk`,
`library-stack`, `library-low-shelves`, `reading-table`, `study-carrel`, `book-cart`, `reception-desk`, `circulation-desk`,
`security-desk`, `detector-xray`, `screening-lane`, `lockers`, `locker-island`, `waiting-bench`, `hall-and-stone-bench`,
`display-case`, `trophy-case`, `bust`, `monument`, `columns`, `colonnade`, `flag-stands`, `banners-notice`,
`drinking-fountain`, `seal-medallion`, `balustrade`, `stanchions`, `pew`, `chamber-desks`, `rostrum`, `memorial-wall`,
`flagpole`, `plaza`, `portico`, `memorial` (outdoor arrangements), then `lecture-hall`, `classroom`, `library`, `lobby`,
`hallway`, `museum`, `chamber`, `waiting-room` each `small` and `large` (and `tall` for lecture hall, library, lobby and
hallway).
