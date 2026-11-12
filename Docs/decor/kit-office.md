# Kit: office

Offices: desks, chairs, cubicle partitions, filing cabinets, meeting tables, whiteboards, server racks, reception desks,
water coolers, copiers. It belongs in office towers and state offices (`record.purpose == .office`, civic buildings with
offices), shop back rooms, school and campus admin, and anywhere a room needs desks. Everything is indoor (the Placer's
default `solid | detail | interior` flags), built from `.linen` (painted metal, laminate, fabric, plastic: it is the only
light neutral material, tints do the colour), `.wood` (dark wood) and a few shapes. Nothing needs a prop or an asset.

All names are `KitOffice.<name>`. Options used below:

- `Finish`: `.oak .walnut .birch .white .graphite .steel .beige` (desk tops, tables, cabinet fronts).
- `Fabric`: `.slate .blue .teal .green .orange .charcoal .red` (chair cloth, partitions, screens).
- `Drawers`: `.none .left .right .both`. `ChairStyle`: `.task` (arms) `.simple` (cheap) `.executive` (tall, arms).

## Room furnishers

Each takes `(_ room: DecorRoom, _ ctx: DecorContext)` and fills the room from about 3 x 3 m up to 40 x 25 m. They use
`ctx.rng` and only `ctx.placer(room, ...)`. They work in the room's long axis whatever the building's orientation, never
build on the doors, stairs, divider doorways or loot (they also keep 0.8 m clear round each of those, and 2 m round a
real ground-floor door, because the map's door zone sits at the middle of the wall while the door may be moved along
it), leave walkways of 1.2 m or more between rows, keep tall things off windows (`windowFree`), and put flat wall pieces
only on blank wall (the divider wall, or between windows). They place whatever fits and quietly skip the rest, so a
cramped room just ends up emptier. Call one furnisher per room: a second one on the same room sees what the first took.

`--decor-gallery office` rooms; the gallery's "small" rooms (under 8 m) have no door zone, so they show the layout.
Verified on every one of the city's 5 604 buildings (each furnisher on its own sample, over the plain furniture they
already have): **0 new blocked targets** in `checkFloors` (doors, stairs, doorways, loot all reachable).

| Function | What it does | Good for | Boxes per 100 m2 |
| --- | --- | --- | --- |
| `KitOffice.furnishOpenOffice(_ room, _ ctx)` | Banks of desks with 1.1 m screens along one wall, rows of desk pods across the middle (3 pods across, 1.4 m cross aisles), copier, cooler, bins, filing and cabinets along the other wall, whiteboard and notice board, corner plants, ceiling lights. Floors 16 x 8 m and up also get a meeting area at one end (tables with chairs, focus booths). Under about 5 x 3.6 m it becomes a private office; narrow rooms get one desk bank and planters down the lane. | Office floors, any size; the all-round office | about 100 |
| `KitOffice.furnishCubicleFarm(_ room, _ ctx)` | Same plan with cubicle islands (1.45 m partitions, an L desk, monitor and chair in each) instead of pods: two cubicle rows back to back, aisles 1.3 m, lanes 1.3 m from the outer walls. | Insurance floors, call centres; the most cover per room | about 60 |
| `KitOffice.furnishMeetingRoom(_ room, _ ctx)` | A table sized to the room with chairs round it (round table in 3 to 4 m rooms), whiteboard and projector screen on blank wall, credenza and plants; 12 x 8.5 m and up becomes a hall with a grid of tables. | Boardrooms, training rooms, any enclosed room | about 70 |
| `KitOffice.furnishServerRoom(_ room, _ ctx)` | Racks in rows of up to 6 with 1.3 m cold aisles and 1.0 m hot aisles, 1.25 to 1.6 m lanes, cabinets on the end walls. A closet gets one row against a windowless wall. Tall racks give full cover and break sight lines. | Basements, back rooms, data closets | about 200 (dense: use sparingly) |
| `KitOffice.furnishReception(_ room, _ ctx)` | Lobby: reception desk facing the real door (a freestanding island with a logo wall in a room 11 m or deeper), waiting benches on the side walls, plants and bins by the door, short planter hedges and partitions scattered across a big hall. | Ground floors of towers, campus and government lobbies | about 35 |
| `KitOffice.furnishBreakroom(_ room, _ ctx)` | Service wall with coffee station, vending machines, cooler, bins; round tables with four chairs in a grid (a small room gets one table); notice board. | Staff rooms, small cafeterias | about 85 |
| `KitOffice.furnishPrivateOffice(_ room, _ ctx)` | One person's room: executive desk (chair against the wall, guest chairs in front, solid front panel) or a workstation, storage and filing opposite, credenza, plants, a small round table or an easel in a roomy one. Used by the open-office furnishers for very small rooms. | Corner offices, 3 x 3 to about 7 x 6 m | about 35 |
| `KitOffice.furnishFileRoom(_ room, _ ctx)` | Back-to-back banks of filing cabinets (1.32 m: cover) in rows with 1.3 m aisles, copier, a clerk's workstation and storage on the walls. | Records rooms, archives, back offices | about 215 (dense) |

Budget: a section has 18 000 boxes in total, so choose rooms: an open office floor of 400 m2 is about 400 boxes, a
file room of 100 m2 about 215. Every furnisher takes the room as it is, so a decorator can furnish a floor's two
halves differently (open office one half, meeting rooms and a server room the other).

Also public: `KitOffice.windowFree(_ room: DecorRoom, wall: DecorRoom.Wall, from: Float, to: Float) -> Bool`: true when
no window lies along `from...to` metres of the wall (measured from the room's a0 or b0 corner). Use it before hanging
a whiteboard or standing a tall cabinet against a wall. The divider wall and windowless facades always say true.

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint (the
Placer adds a 0.45 m walking gap, except where `gap:` is given) and builds only if it fits, returning whether it did.
Back at v = 0, facing +v, centred on u = 0, unless the notes say otherwise. Heights are metres above the floor; "boxes"
are for the default arguments.

| Function | Footprint u × v, height | Cover | Boxes | Notes |
| --- | --- | --- | --- | --- |
| `KitOffice.chair(_ p, fabric: .charcoal, style: .task)` | -0.28...0.28 × 0...0.58, 0.95 (executive 1.2) | none | 4 to 6 | swivel chair, back at v = 0, seat toward +v; `p.turned(2)` to face a desk |
| `KitOffice.visitorChair(_ p, fabric: .blue)` | -0.26...0.26 × 0...0.56, 0.92 | none | 6 | four legs; lobbies, guest side of a desk |
| `KitOffice.waitingBench(_ p, seats: 3, fabric: .teal)` | ±(seats × 0.26) × 0...0.58, 0.9 | low | 10 | linked seats on a frame, against a wall |
| `KitOffice.desk(_ p, width: 1.6, depth: 0.75, drawers: .right, finish: .oak)` | ±width/2 × 0...depth, 0.75 | low, see-through under | 7 | user sits at +v; modesty panel at the back |
| `KitOffice.workstation(_ p, width: 1.6, monitors: 1, finish: .oak, fabric: .blue)` | ±width/2 × 0...1.35, 0.75 (monitor 1.2) | low | 17 (2 monitors 23) | desk, monitor, keyboard, sometimes a lamp, task chair tucked in; against a wall |
| `KitOffice.deskRow(_ p, count: 3, width: 1.4, finish: .white, fabric: .blue, screenHeight: 1.1, gap: 0.45)` | ±(count × width/2) × 0...1.3, desks 0.75, screens 1.1 | chest-high screens between desks | 34 for 3 | bank of desks against a wall, a monitor and chair each; workers face the wall |
| `KitOffice.deskPod(_ p, seatsPerSide: 2, width: 1.4, finish: .white, fabric: .teal)` | ±(seats × 0.7) × 0...2.4, desks 0.75, spine screen 1.2 | chest-high spine | 42 (3 seats: 60) | freestanding island, two benches back to back; v = 0 is the near chair backs |
| `KitOffice.executiveDesk(_ p, width: 2.0, finish: .walnut, guests: true, fabric: .charcoal)` | ±1.1 (or width/2) × 0...2.6 (1.8 without guests), 0.75, chair back 1.2 | low, solid front panel | 36 (24 without guests) | chair against the wall, desk in front facing the room, two guest chairs; monitors face the executive |
| `KitOffice.cubicleRow(_ p, count: 3, width: 2.0, depth: 2.0, height: 1.45, fabric: .slate, finish: .birch, gap: 0.45)` | ±(count × width/2 + 0.03) × 0...depth, partitions 1.45 | **real cover**, walls to head height | 42 for 3 (16 for 1) | opens toward +v; L desk, monitor, chair per cell |
| `KitOffice.cubiclePod(_ p, count: 3, width: 2.0, depth: 2.0, height: 1.45, fabric: .slate, finish: .birch)` | ±(count × width/2 + 0.03) × 0...(2 × depth + 0.07) | **real cover** | 84 for 3 | island, two rows back to back sharing a spine: row A opens toward -v (at v = 0), row B toward +v (far end) |
| `KitOffice.partition(_ p, length: 1.6, height: 1.5, fabric: .slate, gap: 0.45)` | ±length/2 × 0...0.45, 1.5 | chest to head | 4 | freestanding screen on foot bars; panel at v 0.2...0.26 |
| `KitOffice.filingCabinet(_ p, drawers: 4, finish: .steel)` | ±0.23 × 0...0.65, 0.72 / 1.02 / 1.32 / 1.6 for 2 / 3 / 4 / 5 drawers | 4 drawers: chest-high | 5 (2 drawers: 3) | against a wall |
| `KitOffice.filingRow(_ p, count: 3, drawers: 4, finish: .steel, gap: 0.45)` | ±(count × 0.23) × 0...0.65, as above | 4 drawers: chest-high | 13 for 3 | cabinets side by side; `gap: 0` to put two rows back to back |
| `KitOffice.credenza(_ p, width: 1.6, finish: .walnut)` | ±width/2 × 0...0.5, 0.78 | low | 7 | sliding doors, slab top |
| `KitOffice.storageCabinet(_ p, width: 0.9, height: 1.9, finish: .steel)` | ±width/2 × 0...0.48, 1.9 | tall: full cover, breaks sight lines | 5 | two doors |
| `KitOffice.meetingTable(_ p, length: 3.0, width: 1.2, chairs: true, finish: .oak, fabric: .blue)` | ±(length/2 + 0.52) × 0...(width + 0.84) with chairs (±length/2 × 0...width without), top 0.75 | low | 47 for 3.6 × 1.3 (7 without chairs) | trestle ends, cable box, chairs both sides and at the heads |
| `KitOffice.roundTable(_ p, diameter: 1.1, chairs: 4, finish: .white, fabric: .orange)` | ±(diameter/2 + 0.42) × 0...(diameter + 0.84) with chairs (no margin with 0), top 0.75 | low | 19 (2 chairs: 11) | pedestal table, chairs at the compass points |
| `KitOffice.whiteboard(_ p, width: 2.0, height: 1.2, y: 0.95)` | ±width/2 × 0...0.08, y 0.95...2.15 | none (not solid) | 6 | wall mounted with tray and scribbles; check `windowFree` first; claims only its 8 cm strip (`gap: 0`) |
| `KitOffice.whiteboardEasel(_ p, width: 1.2)` | ±0.65 × 0...0.45, 1.9 | mid (board 0.8...1.85) | 9 | for rooms whose walls are all windows |
| `KitOffice.noticeBoard(_ p, width: 1.2, height: 0.9, y: 1.15)` | ±width/2 × 0...0.06 | none | 9 | cork board with papers; wall mounted, not solid |
| `KitOffice.projectorScreen(_ p, width: 2.4, height: 1.5, y: 0.95)` | ±width/2 × 0...0.1 | none | 3 | pull-down screen with its case; wall mounted, not solid |
| `KitOffice.serverRack(_ p)` | ±0.31 × 0...1.04, 2.0 | full | 12 | black 42U cabinet, lit chassis front or a mesh door |
| `KitOffice.serverRackRow(_ p, count: 4, gap: 0.45)` | ±(count × 0.3 + 0.01) × 0...1.04, 2.0 | full | 39 for 4 | racks side by side with a cable ladder on top; all face +v |
| `KitOffice.copier(_ p)` | ±0.4 × 0...0.78, 1.05 | chest-high | 12 | floor-standing multifunction copier |
| `KitOffice.waterCooler(_ p)` | ±0.22 × 0...0.4, 1.45 | thin | 8 | blue bottle on a cabinet |
| `KitOffice.coffeeStation(_ p, finish: .walnut)` | ±0.8 × 0...0.7, 0.94 (machines 1.3) | low | 14 | counter with coffee machine and microwave |
| `KitOffice.vendingMachine(_ p, tint: burntOrange)` | ±0.5 × 0...0.9, 1.85 | full | 16 | lit front; tint 48 blue, `CityTint.granite` red |
| `KitOffice.recycleBins(_ p)` | ±0.5 × 0...0.42, 0.8 | low | 9 | blue, green and grey |
| `KitOffice.receptionDesk(_ p, width: 3.4, backdrop: true, finish: .walnut, accent: burntOrange)` | ±(width/2 + 0.03) × 0...2.06, counter 1.12, backdrop 2.5 | chest-high counter, tall backdrop | 34 (29 without backdrop) | island: logo wall, staff worktop with two monitors and chairs, stone-topped counter facing +v, 1 m opening at the right end for staff; `backdrop: false` against a real wall |
| `KitOffice.plant(_ p, height: 1.6)` | ±0.38 × 0...0.7 | pot only (leaves are not solid) | 5 | ficus in a terracotta pot |
| `KitOffice.planterDivider(_ p, length: 2.0, gap: 0.45)` | ±length/2 × 0...0.5, 1.25 | chest-high, solid hedge | 4 for 2 m | planter box with a clipped hedge: a living divider |
| `KitOffice.focusBooth(_ p, fabric: .teal)` | ±0.8 × 0...1.5, 2.2 | full, enter through the 0.9 m opening | 13 | acoustic phone booth with a bench |
| `KitOffice.ceilingLight(_ p, height: Float, width: 1.2, depth: 0.6)` | ±width/2 × 0...depth, at the ceiling | none | 1 | flush panel, not solid; `height` is `room.height`; takes no floor space, only avoids stairs, doors, doorways |

Notes for decorators:

- Wall pieces (cabinets, copier, cooler, racks, desks with a back) put their back at v = 0 on a wall placer
  (`ctx.placer(room, wall: .b0, at: 0.3)`); freestanding ones (`deskPod`, `cubiclePod`, `receptionDesk` with backdrop,
  `meetingTable`, `roundTable`) go anywhere through `ctx.placer(room, u:v:turn:)`.
- Chairs are included in `workstation`, `deskRow`, `deskPod`, `cubicleRow`, `meetingTable`, `roundTable`; don't add more.
- For two things that must touch (back-to-back filing rows, a bank of cubicles) use the `gap:` option or the row pieces;
  separate pieces keep 0.45 m apart.
- A 0.45 m gap is not a walkway (people need 0.7 m): leave 1.0 m or more between pieces that matter.
- Tall solid things (filing 1.32 and up, racks, cabinets, vending machines, copiers) in front of windows block people
  shooting out: keep them to `windowFree` stretches, or use low things (desks, credenzas, bins, plants) there.

## Pictures

`--decor-gallery office <dir>` makes `NN_<slot>.png` for each slot (the first picture of the row, `row1.png`, is a long
view of everything). Slots, in order: `chairs` (task, simple, executive, visitor), `waitingBench` (3 and 2 seats), `desk`
(three finishes and drawer sides), `workstation` (one and two monitors), `deskRow`, `deskPod` (4 and 2 seats),
`executiveDesk`, `cubicleRow`, `cubiclePod`, `partition` (two heights), `filing` (4 drawers, 2 drawers, a row of 3),
`credenzaStorage`, `meetingTable`, `roundTables` (4 and 2 chairs), `whiteboards` (whiteboard, notice board, projector
screen, easel), `serverRack` (one, and a row of 3), `copier` (copier, water cooler, bins), `breakroom` (coffee station,
two vending machines), `receptionDesk`, `plants` (two plants, planter divider), `focusBooth`, `ceilingLight`; then the
rooms: `furnishOpenOffice-small` (9 x 6), `-large` (28 x 16), `-narrow` (6 x 14); `furnishCubicleFarm-small`
(10 x 7), `-large` (26 x 15); `furnishMeetingRoom-small` (3.6 x 3.2), `-mid` (7 x 5), `-large` (15 x 10);
`furnishServerRoom-small` (4.2 x 3.6), `-large` (14 x 10); `furnishReception-small` (6 x 5), `-large` (22 x 14);
`furnishBreakroom-small` (4 x 3.5), `-large` (12 x 7.5); `furnishPrivateOffice-small` (3.2 x 3), `-large` (7 x 5.5);
`furnishFileRoom-small` (5 x 4), `-large` (13 x 8.5). A gallery room's open front edge has no wall, so items "against"
that wall seem to float; the rest is as in a building.

Debug switches (gallery runs only): `SLIPSTREAM_OFFICE_ONLY=<part of a slot name>` builds just those slots, so `row1.png`
is one picture of them from above; `SLIPSTREAM_OFFICE_TEST=<step>` furnishes every step-th real building with each
furnisher in turn and runs the walkability check on it (prints `selftest ...` lines, 0 blocked expected).
