# Kit: vehicles

Cars, pickups, vans, buses, box trucks, food trucks, a police car, a boat on a trailer and a few small ones (motorcycle,
trailer, golf cart, the game's covered car), all built from boxes, plus arrangements that fill a whole parking lot,
a curb, a roof, a garage or a blockade. Vehicles are the city's big solid cover: a car is chest high, a van or truck
hides a squad. They belong outdoors on roads' edges, lots, driveways, yards, plazas and boat yards, on flat roofs
(parking decks) and in garages, warehouses and hangars. Source: `Slipstream/Game/Decor/Kits/KitVehicles.swift`.

**Orientation (every vehicle):** the REAR of the vehicle is at v = 0, it faces +v (the nose is at v = length) and it is
centred on u = 0, so its length runs along v. Turn the placer to point it anywhere (`ctx.outdoors(x, z, turn:)`). To
place one by its *middle*, use `KitVehicles.put` (below). Vehicles sit on the ground: outdoors the wheels and underbody
reach 0.3 m below the origin so they never float on a slope; on roofs and floors they stop at the surface.

## Arrangements

All return how many vehicles they placed (`@discardableResult`) and cope with any size or shape: every vehicle is placed
through `ctx` placers and reserved first, so roads, buildings, trees, loot, other sections' ground, doors, stairs and
doorways are never built over. They use `ctx.rng`. Budget: a vehicle is 23 to 40 boxes (a car about 25).

| Function | What it does | Good for |
| --- | --- | --- |
| `KitVehicles.parkingLot(_ ctx: DecorContext, area: WRect, fleet: Fleet = .everyday, fill: Float = 0.6, maxVehicles: Int = 60) -> Int` | Rows of perpendicular stalls (2.7 m pitch) with aisles between, rows nose to nose across a 6 m aisle, a 2.2 m cut-through gap every 4 to 7 stalls, a few backed in. Runs along the longer side of `area`. One row needs 7.2 m of depth, two rows with an aisle 18.8 m. | Plazas, lots, shop forecourts, campus lots, stadium edges, 12 x 8 m and up |
| `KitVehicles.busDepot(_ ctx, area: WRect, fill: Float = 0.7) -> Int` | `parkingLot` with `.heavy`: buses, school buses and box trucks in 3.6 m x 12.4 m stalls, 9 m aisle. One row needs 14 m of depth, two rows 35.4 m. | Transit yards, school lots, airfield aprons |
| `KitVehicles.serviceYard(_ ctx, area: WRect, fill: Float = 0.6) -> Int` | `.service` fleet: vans, ambulances, box trucks, food trucks, pickups, trailers, police cars in 3.2 m x 8 m stalls. One row needs 9.6 m of depth, two rows 25 m. | Depots, loading areas, back lots, fire/police stations |
| `KitVehicles.boatYard(_ ctx, area: WRect, fill: Float = 0.6) -> Int` | `.boats` fleet: boats on trailers, trailers, pickups, SUVs, a golf cart. One row needs 10 m of depth, two rows 25.4 m. | Marina lots, boat launches, lake shores (flat parts only) |
| `KitVehicles.roofParking(_ roof: DecorRoof, _ ctx: DecorContext, fill: Float = 0.5) -> Int` | Parked cars over the roof's usable area (5 m aisle, 24 vehicles at most). Open-top cover on a flat roof people can reach. | Flat roofs of garages, malls, hospitals, big offices (`record.hasFlatRoofAccess`) |
| `KitVehicles.garage(_ room: DecorRoom, _ ctx: DecorContext, fleet: Fleet = .everyday, fill: Float = 0.6) -> Int` | Vehicles standing in a room (4.8 m aisle, 20 vehicles at most), skipping any taller than the ceiling (room height minus 0.25 m). Keeps off the doors, stairs and loot like any furniture; leaves 0.9 m lanes between cars. Use `.service` or `.boats` in warehouses and hangars, `.heavy` only under 4 m ceilings. | Garages, warehouses, hangars, workshops, car dealerships (rooms 7.5 m deep and up) |
| `KitVehicles.curbParking(_ ctx, from: float2, to: float2, density: Float = 0.7, reverse: Bool = false) -> Int` | Parallel parking along the segment: cars nose to tail on its centre line, 0.8 to 4 m between them. The longer axis of `from`/`to` is the run (the other coordinate is `from`'s). Cars face along it (`reverse` flips). Mixes sedans, hatchbacks, SUVs, pickups, vans, taxis, covered cars. | The kerb side of any street or sidewalk edge: put `from`/`to` on the parking lane |
| `KitVehicles.foodTruckRow(_ ctx, from: float2, to: float2, serviceSide: Int = 1) -> Int` | Food trucks in a row with 3.5 to 6 m between them, awnings toward `serviceSide` (+1 right of the way the row runs, -1 left). Needs 1.1 m of room on that side. | Park or plaza edges, festival grounds, the South Congress strip |
| `KitVehicles.busLine(_ ctx, from: float2, to: float2) -> Int` | Buses, school buses and box trucks nose to tail with 1.5 to 3 m gaps. | A terminal edge, a school's pick-up line, a loading street |
| `KitVehicles.carCluster(_ ctx, at: float2, radius: Float, count: Int? = nil) -> Int` | Abandoned vehicles scattered in a disc, every facing, always at least 0.9 m apart so there are lanes between them. About one per 26 m^2 by default; adds a bus when `radius >= 12`. | Intersections, crash sites, jammed roads, fighting spots in the open |
| `KitVehicles.policeBlockade(_ ctx, from: float2, to: float2) -> Int` | A line of police cars (and an SUV) nose to tail across the segment with 1 m gaps and a 2.6 m opening in the middle, an ambulance and a van 5.5 m behind it. Same axis rule as `curbParking`. | Bridges, plaza entrances, the Capitol, any choke point |
| `KitVehicles.driveway(_ ctx, at: float2, turn: Int, cars: Int = 1) -> Int` | One or more cars with the rear of the first at `at`, facing `turn`; extra cars 3 m to the right. | House driveways, small lots (needs 2.4 m x 6 m per car) |

`Fleet` is `.everyday` (sedan, hatchback, SUV, pickup, van, taxi, covered car, police car, motorcycle), `.service`, `.heavy`
or `.boats`. The generators behind them are public too: `KitVehicles.lot(_ site: Site, _ rng: inout SplitMix, fleet:, fill:,
maxVehicles:, aisle:, maxHeight:)`, `line(...)`, `cluster(...)`, `blockade(...)`, with `Site` made by `outdoorSite(ctx, bounds:)`,
`roomSite(room, ctx)` or `roofSite(roof, ctx)`: use them to build your own variations on any placer.

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint (with a
0.45 m walking gap, `gap:` changes it) and builds only if it fits, returning whether it did. Footprint is u × v with the
rear at v = 0. `color:` is an index into `KitVehicles.paints` (any integer, it wraps): 0 white, 1 silver, 2 graphite, 3 red,
4 blue, 5 green, 6 tan, 7 yellow, 8 orange, 9 maroon, 10 sky blue. Heights are to the top of the roof (gear on top included).
Boxes are what the piece costs against the section budget.

| Function | Footprint u × v, height | Boxes | Cover | Notes |
| --- | --- | --- | --- | --- |
| `KitVehicles.sedan(_ p: Placer, color: Int = 0, gap: Float = 0.45)` | -0.9...0.9 × 0...4.6, 1.45 m | 23 | high: crouch or stand behind it | glass cabin, roof, pillar, lamps, tyres with hubs |
| `KitVehicles.taxi(_ p: Placer, gap: Float = 0.45)` | -0.9...0.9 × 0...4.6, 1.6 m | 28 | high | yellow sedan, roof sign, checker stripe |
| `KitVehicles.hatchback(_ p: Placer, color: Int = 0, gap: Float = 0.45)` | -0.85...0.85 × 0...3.9, 1.45 m | 23 | high | short car for tight spots |
| `KitVehicles.suv(_ p: Placer, color: Int = 0, gap: Float = 0.45)` | -0.975...0.975 × 0...4.8, 1.85 m | 27 | high, hides a standing torso | roof rails |
| `KitVehicles.pickup(_ p: Placer, color: Int = 0, load: Bool = false, gap: Float = 0.45)` | -1...1 × 0...5.4, 1.75 m | 26 (28 loaded) | high; the open bed (sides 1.12 m) is a crouch spot, it can be climbed into | `load: true` puts a crate and a tarp bundle in the bed |
| `KitVehicles.van(_ p: Placer, color: Int = 0, rack: Bool = false, gap: Float = 0.45)` | -1...1 × 0...5.5, 2.15 m (2.3 racked) | 23 (30 racked) | full: hides a standing player | `rack: true` adds a ladder rack on the roof |
| `KitVehicles.ambulance(_ p: Placer, gap: Float = 0.45)` | -1...1 × 0...5.5, 2.3 m | 28 | full | white van, red stripe, red and blue roof lights |
| `KitVehicles.boxTruck(_ p: Placer, color: Int = 0, open: Bool = false, gap: Float = 0.45)` | -1.2...1.2 × 0...7.6, 3.35 m | 23 (26 open) | full, tall: breaks sight lines | `open: true` leaves the cargo box open at the rear and hollow (2.2 m high inside): a place to fight from |
| `KitVehicles.bus(_ p: Placer, gap: Float = 0.45)` | -1.275...1.275 × 0...12, 3.5 m | 38 | full for a whole squad | white city bus, orange stripe, door on the right (+u) side, roof AC pod |
| `KitVehicles.schoolBus(_ p: Placer, gap: Float = 0.45)` | -1.225...1.225 × 0...10.6, 3.12 m | 41 | full for a squad | yellow with hood and black stripes |
| `KitVehicles.foodTruck(_ p: Placer, color: Int = 3, serviceSide: Int = 1, gap: Float = 0.45)` | -1.15...2.25 × 0...6.4, 3.75 m (service side +1; -2.25...1.15 for -1) | 36 | full (body); awning and counter are non-blocking thin | service window, counter, striped awning on two posts, sign band, vent, chimney. The footprint includes the 1.1 m awning |
| `KitVehicles.policeCar(_ p: Placer, gap: Float = 0.45)` | -0.95...0.95 × 0...5.0, 1.63 m | 28 | high | black, white doors, red and blue light bar, push bar |
| `KitVehicles.boatOnTrailer(_ p: Placer, color: Int = 0, gap: Float = 0.45)` | -1.2...1.2 × 0...8.0, 2.35 m | 24 + 2 beams | high; hull top is 1.88 m, windscreen above | hitch end at +v; outboard at the stern. `color` paints the hull |
| `KitVehicles.coveredCar(_ p: Placer, gap: Float = 0.45)` | -0.92...0.92 × 0...4.4, 1.5 m | 1 (hidden collision) + 1 prop | high | the game's `covered_car` model; props are only drawn within 150 m |
| `KitVehicles.motorcycle(_ p: Placer, color: Int = 3, gap: Float = 0.45)` | -0.4...0.4 × 0...2.1, 1.1 m | 10 | low (knee to hip), mostly decoration | |
| `KitVehicles.utilityTrailer(_ p: Placer, color: Int = 0, loaded: Bool = true, enclosed: Bool = false, gap: Float = 0.45)` | -1...1 × 0...4.4, 1.25 m open / 2.2 m enclosed | 16 open, 10 enclosed (+2 beams) | open: waist-high rails with crates; enclosed: full | tongue at +v |
| `KitVehicles.golfCart(_ p: Placer, color: Int = 0, gap: Float = 0.45)` | -0.62...0.62 × 0...2.5, 1.8 m | 21 | low body, roof on posts | |

Common helpers: `KitVehicles.Kind` (every kind with `length`, `width`, `height`), `KitVehicles.build(_ kind: Kind, _ p: Placer,
color: Int = 0, gap: Float = 0.45) -> Bool` to build any kind by name, `KitVehicles.put(_ kind: Kind, _ site: Site, x:, z:, turn:,
color:, gap:) -> Bool` to build one with its *middle* at a world point (use `KitVehicles.outdoorSite(ctx, bounds:)` for a `Site`),
and `KitVehicles.forward(_ turn: Int) -> float2`.

## Things to know

- **Cover:** everything is solid. A car's roof is 1.45 m (a crouched player, 1.22 m, is fully hidden); vans and trucks above 2 m hide a
  standing player. Vehicles can be mantled onto (up to ~3 m) and climbed; the bus and food truck roof gear reaches 3.5 m and 3.75 m.
- **Lanes:** parked vehicles leave 0.9 m or more between each other in lots, 2.2 m cut-through gaps every few stalls, and
  aisles of 4.8 to 9 m. Never put a full row of vehicles across a street or doorway; use `policeBlockade` (it leaves a 2.6 m opening).
- **Quarter turns only**, so vehicles are always axis-aligned (like the rest of the city). Park along streets with `curbParking` or
  by turning the placer.
- **Slopes:** outdoors the area refuses ground that varies by more than 0.9 m under a footprint, and the wheels reach 0.3 m below
  the origin, so a vehicle on a 5 degree slope looks planted. Very long vehicles on slopes are simply refused.
- **Indoors / roofs:** the Placer's defaults apply (indoors `solid | detail | interior`, roofs `solid | small`), and the wheels stop
  at the floor. Mind ceiling heights: only `.everyday` fits a 3 m room (garage skips anything too tall by itself).
- Paint: bodies are `linen` or `wagon` (red) boxes with tints, the glass is dark navy `linen`, tyres are black `forest`.

## Pictures

`--decor-gallery vehicles <dir>`. Slots: `sedan`, `taxi`, `hatchback`, `suv`, `pickup`, `pickup_loaded`, `van`, `van_rack`,
`ambulance`, `box_truck`, `box_truck_open`, `bus`, `school_bus`, `food_truck`, `food_truck_left`, `police_car`, `boat_on_trailer`,
`covered_car`, `motorcycle`, `trailer_open`, `trailer_enclosed`, `golf_cart`, `paints` (one sedan in each of the 11 paints), then the
arrangements on asphalt: `parking_lot`, `roof_parking`, `curb_parking`, `food_truck_row`, `bus_depot`, `service_yard`,
`boat_yard`, `car_cluster`, `police_blockade`, `driveway`, and `garage` (a room).
