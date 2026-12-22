import Foundation
import simd

/// Kit: vehicles. Vehicles built from boxes: cars, pickups, vans, buses, box trucks, food trucks, a police car, a boat on a trailer, plus the covered car model.
/// Catalog page: `Docs/decor/kit-vehicles.md`.
///
/// Every vehicle has its REAR at v = 0, faces +v (the nose is at v = length) and is centred on u = 0, so a vehicle's
/// length runs along v. Turn the placer to point it anywhere. The size of every kind is in `Kind.length` and
/// `Kind.width`, so arrangements (and section code) can place a vehicle by its middle with `KitVehicles.put`.
enum KitVehicles: DecorKit {
    static let name = "vehicles"

    // MARK: paint and kinds

    /// A body colour: a material and a tint.
    struct Paint {
        let mat: CityMat
        let tint: UInt8
    }

    /// The paint jobs `color:` picks from (any integer, it wraps): 0 white, 1 silver, 2 graphite, 3 red, 4 blue, 5 green,
    /// 6 tan, 7 yellow, 8 orange, 9 maroon, 10 navy.
    static let paints: [Paint] = [
        Paint(mat: .linen, tint: 0),
        Paint(mat: .linen, tint: 51),
        Paint(mat: .linen, tint: 55),
        Paint(mat: .wagon, tint: 0),
        Paint(mat: .linen, tint: 48),
        Paint(mat: .linen, tint: 49),
        Paint(mat: .linen, tint: CityTint.wall(2)),
        Paint(mat: .linen, tint: CityTint.siding(1)),
        Paint(mat: .linen, tint: CityTint.burntOrange),
        Paint(mat: .wagon, tint: 6),
        Paint(mat: .linen, tint: CityTint.siding(7)),
    ]

    static func paint(_ i: Int) -> Paint { paints[((i % paints.count) + paints.count) % paints.count] }

    /// Every vehicle the kit builds, with its footprint.
    enum Kind: Int, CaseIterable {
        case sedan, taxi, hatchback, suv, pickup, van, ambulance, boxTruck, bus, schoolBus, foodTruck, policeCar
        case boat, coveredCar, motorcycle, trailer, golfCart

        /// Length along v (rear to nose), including bumpers, hitch and so on.
        var length: Float {
            switch self {
            case .sedan, .taxi: return 4.6
            case .hatchback: return 3.9
            case .suv: return 4.8
            case .pickup: return 5.4
            case .van, .ambulance: return 5.5
            case .boxTruck: return 7.6
            case .bus: return 12
            case .schoolBus: return 10.6
            case .foodTruck: return 6.4
            case .policeCar: return 5.0
            case .boat: return 8.0
            case .coveredCar: return 4.4
            case .motorcycle: return 2.1
            case .trailer: return 4.4
            case .golfCart: return 2.5
            }
        }

        /// Height above the ground, roof gear included.
        var height: Float {
            switch self {
            case .sedan, .hatchback: return 1.45
            case .taxi: return 1.6
            case .suv: return 1.85
            case .pickup: return 1.75
            case .van, .ambulance: return 2.3
            case .boxTruck: return 3.35
            case .bus: return 3.5
            case .schoolBus: return 3.12
            case .foodTruck: return 3.75
            case .policeCar: return 1.63
            case .boat: return 2.35
            case .coveredCar: return 1.5
            case .motorcycle: return 1.1
            case .trailer: return 2.2
            case .golfCart: return 1.8
            }
        }

        /// Width across u, tyres included (a food truck's service side adds 1.1 m on top).
        var width: Float {
            switch self {
            case .sedan, .taxi: return 1.8
            case .hatchback: return 1.7
            case .suv: return 1.95
            case .pickup, .van, .ambulance: return 2.0
            case .boxTruck: return 2.4
            case .bus: return 2.55
            case .schoolBus: return 2.45
            case .foodTruck: return 2.3
            case .policeCar: return 1.9
            case .boat: return 2.4
            case .coveredCar: return 1.8
            case .motorcycle: return 0.8
            case .trailer: return 2.0
            case .golfCart: return 1.2
            }
        }
    }

    /// Builds any kind by name (what the arrangements use).
    @discardableResult
    static func build(_ k: Kind, _ p: Placer, color: Int = 0, gap: Float = 0.45) -> Bool {
        switch k {
        case .sedan: return sedan(p, color: color, gap: gap)
        case .taxi: return taxi(p, gap: gap)
        case .hatchback: return hatchback(p, color: color, gap: gap)
        case .suv: return suv(p, color: color, gap: gap)
        case .pickup: return pickup(p, color: color, gap: gap)
        case .van: return van(p, color: color, gap: gap)
        case .ambulance: return ambulance(p, gap: gap)
        case .boxTruck: return boxTruck(p, color: color, gap: gap)
        case .bus: return bus(p, gap: gap)
        case .schoolBus: return schoolBus(p, gap: gap)
        case .foodTruck: return foodTruck(p, color: color, gap: gap)
        case .policeCar: return policeCar(p, gap: gap)
        case .boat: return boatOnTrailer(p, color: color, gap: gap)
        case .coveredCar: return coveredCar(p, gap: gap)
        case .motorcycle: return motorcycle(p, color: color, gap: gap)
        case .trailer: return utilityTrailer(p, color: color, gap: gap)
        case .golfCart: return golfCart(p, color: color, gap: gap)
        }
    }

    /// Builds a vehicle with its MIDDLE at a world point, facing `turn` (the placer comes from `site`).
    @discardableResult
    static func put(_ k: Kind, _ s: Site, x: Float, z: Float, turn: Int, color: Int = 0, gap: Float = 0.45) -> Bool {
        let f = forward(turn)
        guard let p = s.place(x - f.x * k.length * 0.5, z - f.y * k.length * 0.5, turn) else { return false }
        return build(k, p, color: color, gap: gap)
    }

    // MARK: scanned vehicles

    /// The scanned models for each kind, by role (`veh_sedan_a`, `veh_sedan_b`... as `Tools/blender/build_props.py` names
    /// them from the Sketchfab vehicle packs). A kind without any keeps its box build.
    static func roles(_ k: Kind) -> [String] {
        switch k {
        case .sedan: return ["veh_sedan", "veh_hatchback"]
        case .taxi: return ["veh_taxi"]
        case .hatchback: return ["veh_hatchback", "veh_sedan"]
        case .suv: return ["veh_suv"]
        case .policeCar: return ["veh_police"]
        case .pickup: return ["veh_pickup"]
        case .van: return ["veh_van"]
        case .ambulance: return ["veh_ambulance"]
        case .boxTruck: return ["veh_boxtruck", "veh_truck"]
        case .bus: return ["veh_bus"]
        case .schoolBus: return ["veh_schoolbus"]
        default: return []
        }
    }

    /// The kit's paint index as a `CityProp.paints` index + 1 (0 white, 1 silver, 2 graphite, 3 red... 10 sky blue).
    static func scannedPaint(_ k: Kind, _ color: Int) -> UInt8 {
        switch k {
        case .taxi: return 15
        case .policeCar, .ambulance, .bus: return 1
        case .schoolBus: return 15
        default:
            let map: [UInt8] = [1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12]
            return map[((color % map.count) + map.count) % map.count]
        }
    }

    /// A scanned vehicle of kind `k` in the kind's footprint (rear at v = 0), if there is one: nil when there is no
    /// model (build the boxes), else whether it fitted. It collides as its drawn shape.
    fileprivate static func scanned(_ k: Kind, _ p: Placer, color: Int, gap: Float) -> Bool? {
        var names: [String] = []
        for r in roles(k) where names.isEmpty { names = PropCatalog.variants(r) }
        guard !names.isEmpty else { return nil }
        let hw = k.width * 0.5, L = k.length
        guard p.reserve(-hw, hw, 0, L, gap: gap) else { return false }
        var name = names[(p.modelSeed / 3) % names.count]
        // Now and then a sports car in a sedan's place.
        if k == .sedan, p.modelSeed % 11 == 0, let sports = PropCatalog.variants("veh_sports").first { name = sports }
        let paint: UInt8 = PropCatalog.entries[name]?.paint == true ? scannedPaint(k, color) : 0
        // Fitted by length (a model a little shorter or lower than the box version is fine). Its mirrors may reach a
        // hand's width past the box version's sides, into the walking gap round it.
        if p.fitModel([(name, 0)], -hw - 0.12, hw + 0.12, 0, L, y: p.area is DecorSpace ? -0.04 : 0, height: k.height * 1.15,
                      grow: 1.1, minScale: 0.6, centred: true, solid: false, paint: paint) != nil {
            // No block of its own: it collides as the shape drawn (`PropCollider`), so the bonnet and boot are as low
            // to climb and shoot over as they look, and there is no wall in the air where the model is smaller.
            return true
        }
        return false
    }

    static func forward(_ turn: Int) -> float2 { [float2(0, 1), float2(-1, 0), float2(0, -1), float2(1, 0)][((turn % 4) + 4) % 4] }

    // MARK: sites (where arrangements build)

    /// Somewhere to build: a world rectangle and a way to get a placer at a point facing a quarter turn (nil if there is
    /// none). `ctx.outdoors`, room and roof placers all fit; the showcase uses the gallery slot.
    struct Site {
        var bounds: WRect
        var place: (Float, Float, Int) -> Placer?
    }

    static func outdoorSite(_ ctx: DecorContext, bounds: WRect) -> Site {
        Site(bounds: bounds, place: { x, z, t in ctx.outdoors(x, z, turn: t) })
    }

    static func roomSite(_ room: DecorRoom, _ ctx: DecorContext) -> Site {
        let r = room.rect, rec = room.record
        return Site(bounds: room.bounds, place: { x, z, t in
            let l = rec.local(float3(x, 0, z))
            return ctx.placer(room, u: (l.x - r.a0) / r.width, v: (l.y - r.b0) / r.depth, turn: t)
        })
    }

    static func roofSite(_ roof: DecorRoof, _ ctx: DecorContext) -> Site {
        let rec = roof.record
        let r = rec.inner.inset(0.7)
        return Site(bounds: roof.area.bounds, place: { x, z, t in
            let l = rec.local(float3(x, 0, z))
            return ctx.placer(roof, u: (l.x - r.a0) / r.width, v: (l.y - r.b0) / r.depth, turn: t)
        })
    }

    /// Which fleet a lot is full of.
    enum Fleet {
        /// Sedans, hatchbacks, SUVs, pickups, a van, a taxi, now and then a covered car or a motorcycle.
        case everyday
        /// Vans, ambulances, box trucks, food trucks, pickups, trailers, police cars.
        case service
        /// Buses, school buses, box trucks.
        case heavy
        /// Boats on trailers, trailers, pickups.
        case boats

        var stallDepth: Float {
            switch self {
            case .everyday: return 5.6
            case .service: return 8.0
            case .heavy: return 12.4
            case .boats: return 8.4
            }
        }
        var pitch: Float {
            switch self {
            case .everyday: return 2.7
            case .service: return 3.2
            case .heavy: return 3.6
            case .boats: return 3.4
            }
        }
        var aisle: Float {
            switch self {
            case .everyday: return 6.0
            case .service: return 7.0
            case .heavy: return 9.0
            case .boats: return 7.0
            }
        }

        func pick(_ rng: inout SplitMix) -> Kind {
            let r = rng.float()
            switch self {
            case .everyday:
                if r < 0.22 { return .sedan }
                if r < 0.36 { return .hatchback }
                if r < 0.58 { return .suv }
                if r < 0.76 { return .pickup }
                if r < 0.84 { return .van }
                if r < 0.89 { return .taxi }
                if r < 0.95 { return .coveredCar }
                if r < 0.97 { return .policeCar }
                return .motorcycle
            case .service:
                if r < 0.3 { return .van }
                if r < 0.4 { return .ambulance }
                if r < 0.6 { return .boxTruck }
                if r < 0.72 { return .foodTruck }
                if r < 0.84 { return .pickup }
                if r < 0.92 { return .policeCar }
                return .trailer
            case .heavy:
                if r < 0.45 { return .bus }
                if r < 0.75 { return .schoolBus }
                return .boxTruck
            case .boats:
                if r < 0.5 { return .boat }
                if r < 0.68 { return .trailer }
                if r < 0.86 { return .pickup }
                if r < 0.95 { return .suv }
                return .golfCart
            }
        }
    }

    // MARK: surfaces and helpers

    fileprivate struct Sf {
        let mat: CityMat
        let tint: UInt8
        init(_ m: CityMat, _ t: UInt8 = 0) { mat = m; tint = t }
        init(_ p: Paint) { mat = p.mat; tint = p.tint }
        static let glass = Sf(.linen, 52)
        static let glassLight = Sf(.linen, 54)
        static let tire = Sf(.forest, 0)
        static let black = Sf(.forest, 0)
        static let bumper = Sf(.linen, 55)
        static let hub = Sf(.linen, 51)
        static let lamp = Sf(.linen, 7)
        static let tail = Sf(.wagon, 0)
        static let chrome = Sf(.linen, 51)
        static let white = Sf(.linen, 0)
        static let blueLamp = Sf(.linen, 48)
        static let navy = Sf(.linen, 48)
        static let seat = Sf(.linen, 6)
        static let orange = Sf(.linen, CityTint.burntOrange)
        static let wood = Sf(.dressed, 0)
    }

    /// How far below the origin the wheels and underbody reach: outdoors they bury themselves in sloping ground, on a
    /// roof or a floor they stop at it.
    fileprivate static func sink(_ p: Placer) -> Float { p.area is DecorSpace ? -0.3 : 0 }

    /// Four-or-more wheels: a tyre box either side of each axle, with a hub.
    fileprivate static func wheels(_ p: Placer, hw: Float, axles: [Float], dia: Float, width: Float = 0.24, sink s0: Float) {
        let r = dia * 0.5
        for v in axles {
            // Two boxes crossed make an eight-sided tyre, round enough from a few metres off.
            p.sym(hw - width, hw, v - r * 0.72, v + r * 0.72, s0, dia, .tire)
            p.sym(hw - width, hw, v - r, v + r, r * 0.28, dia - r * 0.28, .tire)
            p.sym(hw, hw + 0.012, v - r * 0.42, v + r * 0.42, r * 0.58, r * 1.42, .hub, solid: false)
        }
    }

    // MARK: passenger cars

    fileprivate struct CarSpec {
        var length: Float, width: Float, belly: Float, bodyTop: Float, roofTop: Float
        var c0: Float, c1: Float, windshield: Float, rearGlass: Float
        var dia: Float, axleRear: Float, axleFront: Float
    }

    fileprivate static let sedanSpec = CarSpec(length: 4.6, width: 1.8, belly: 0.28, bodyTop: 0.82, roofTop: 1.45, c0: 1.25, c1: 3.0,
                                               windshield: 0.75, rearGlass: 0.6, dia: 0.64, axleRear: 0.95, axleFront: 3.65)
    fileprivate static let hatchSpec = CarSpec(length: 3.9, width: 1.7, belly: 0.28, bodyTop: 0.80, roofTop: 1.45, c0: 0.55, c1: 2.4,
                                               windshield: 0.7, rearGlass: 0.45, dia: 0.6, axleRear: 0.85, axleFront: 3.05)
    fileprivate static let suvSpec = CarSpec(length: 4.8, width: 1.95, belly: 0.4, bodyTop: 1.0, roofTop: 1.78, c0: 0.42, c1: 3.0,
                                             windshield: 0.8, rearGlass: 0.38, dia: 0.78, axleRear: 1.0, axleFront: 3.85)
    fileprivate static let policeSpec = CarSpec(length: 5.0, width: 1.9, belly: 0.3, bodyTop: 0.86, roofTop: 1.5, c0: 1.35, c1: 3.2,
                                                windshield: 0.8, rearGlass: 0.6, dia: 0.68, axleRear: 1.0, axleFront: 3.95)

    /// The body every car shares. Returns false (builds nothing) if the footprint is taken.
    fileprivate static func passengerCar(_ p: Placer, _ s: CarSpec, paint: Paint, gap: Float) -> Bool {
        let hw = s.width * 0.5, bw = hw - 0.1, L = s.length
        guard p.reserve(-hw, hw, 0, L, gap: gap) else { return false }
        let s0 = sink(p), body = Sf(paint)
        wheels(p, hw: hw, axles: [s.axleRear, s.axleFront], dia: s.dia, sink: s0)
        p.vb(-(bw - 0.12), bw - 0.12, 0.15, L - 0.15, s0, s.belly + 0.06, .black)
        // The body: full height under the cabin, the bonnet and the boot lid sloping down toward the ends.
        let shoulder = s.bodyTop - 0.14
        let capFront = Swift.min(s.c1 + s.windshield, L - 0.5), capRear = Swift.max(s.c0 - 0.1, 0.4)
        p.vb(-bw, bw, 0.06, L - 0.06, s.belly, shoulder, body)
        p.vb(-bw, bw, capRear, capFront, shoulder, s.bodyTop, body)
        p.vb(-bw, bw, capFront, L - 0.06, shoulder, s.bodyTop, body, shape: .wedgeNZ)
        p.vb(-bw, bw, 0.06, capRear, shoulder, s.bodyTop, body, shape: .wedgePZ)
        // Dark wheel arches behind the tyres, a sill between them, trim along the window line, the door seams,
        // mirrors and number plates: the details that make a box read as a car.
        let r = s.dia * 0.5
        for axle in [s.axleRear, s.axleFront] {
            p.sym(bw, bw + 0.012, axle - r - 0.07, axle + r + 0.07, r, Swift.min(s.dia + 0.07, shoulder - 0.04), .black, solid: false)
        }
        p.sym(bw - 0.02, bw + 0.01, s.axleRear + r + 0.07, s.axleFront - r - 0.07, s.belly - 0.02, s.belly + 0.09, .black, solid: false)
        p.sym(bw, bw + 0.01, capRear, capFront, s.bodyTop - 0.035, s.bodyTop + 0.01, .black, solid: false)
        for seam in [s.c1 + 0.02, (s.c0 + s.c1) * 0.5] {
            p.sym(bw, bw + 0.008, seam - 0.008, seam + 0.008, s.belly + 0.1, s.bodyTop - 0.04, .black, solid: false)
        }
        p.sym(bw, bw + 0.15, s.c1 + 0.04, s.c1 + 0.2, s.bodyTop + 0.03, s.bodyTop + 0.15, body, solid: false)
        p.vb(-0.26, 0.26, L, L + 0.012, s.belly + 0.04, s.belly + 0.17, .white, solid: false)
        p.vb(-0.26, 0.26, -0.012, 0, s.belly + 0.04, s.belly + 0.17, .white, solid: false)
        p.vb(-(bw + 0.02), bw + 0.02, 0, 0.16, s.belly - 0.02, s.belly + 0.26, .bumper)
        p.vb(-(bw + 0.02), bw + 0.02, L - 0.16, L, s.belly - 0.02, s.belly + 0.26, .bumper)
        // Glasshouse, roof, pillar, windscreen and rear window.
        let gw = bw - 0.1, rw = bw - 0.06
        p.vb(-gw, gw, s.c0, s.c1, s.bodyTop, s.roofTop - 0.06, .glass)
        p.vb(-rw, rw, s.c0 - 0.04, s.c1 + 0.04, s.roofTop - 0.07, s.roofTop, body)
        let mid = (s.c0 + s.c1) * 0.5
        p.sym(gw - 0.05, gw + 0.02, mid - 0.06, mid + 0.06, s.bodyTop, s.roofTop - 0.06, body)
        p.vb(-gw, gw, s.c1, s.c1 + s.windshield, s.bodyTop, s.roofTop - 0.06, .glass, shape: .wedgeNZ)
        if s.rearGlass > 0 { p.vb(-gw, gw, Swift.max(s.c0 - s.rearGlass, 0.06), s.c0, s.bodyTop, s.roofTop - 0.06, .glass, shape: .wedgePZ) }
        // Lamps and grille.
        let ly0 = s.bodyTop - 0.28, ly1 = s.bodyTop - 0.13
        p.sym(bw - 0.5, bw - 0.1, L - 0.07, L - 0.02, ly0, ly1, .lamp, solid: false)
        p.vb(-(bw - 0.55), bw - 0.55, L - 0.07, L - 0.02, ly0, ly1, .black, solid: false)
        p.sym(bw - 0.5, bw - 0.1, 0.045, 0.06, ly0, ly1, .tail, solid: false)
        return true
    }

    /// A four-door sedan, 4.6 x 1.8 x 1.45 m. Chest high with the glass above it: good cover for a crouched fighter.
    @discardableResult
    static func sedan(_ p: Placer, color: Int = 0, gap: Float = 0.45) -> Bool {
        if let done = scanned(.sedan, p, color: color, gap: gap) { return done }
        return passengerCar(p, sedanSpec, paint: paint(color), gap: gap)
    }

    /// A taxi: a yellow sedan with a roof sign and a checker stripe.
    @discardableResult
    static func taxi(_ p: Placer, gap: Float = 0.45) -> Bool {
        if let done = scanned(.taxi, p, color: 7, gap: gap) { return done }
        let s = sedanSpec
        guard passengerCar(p, s, paint: paint(7), gap: gap) else { return false }
        let mid = (s.c0 + s.c1) * 0.5
        p.vb(-0.24, 0.24, mid - 0.14, mid + 0.14, s.roofTop, s.roofTop + 0.15, .lamp)
        p.sym(0.8 - 0.0, 0.8 + 0.014, 1.0, 3.7, 0.5, 0.6, .black, solid: false)
        p.sym(0.8, 0.8 + 0.014, 1.0, 3.7, 0.6, 0.64, .white, solid: false)
        return true
    }

    /// A small hatchback, 3.9 x 1.7 x 1.45 m.
    @discardableResult
    static func hatchback(_ p: Placer, color: Int = 0, gap: Float = 0.45) -> Bool {
        if let done = scanned(.hatchback, p, color: color, gap: gap) { return done }
        return passengerCar(p, hatchSpec, paint: paint(color), gap: gap)
    }

    /// An SUV, 4.8 x 1.95 x 1.78 m with a roof rack: tall enough to hide a standing player's torso.
    @discardableResult
    static func suv(_ p: Placer, color: Int = 0, gap: Float = 0.45) -> Bool {
        if let done = scanned(.suv, p, color: color, gap: gap) { return done }
        let s = suvSpec
        guard passengerCar(p, s, paint: paint(color), gap: gap) else { return false }
        let bw = s.width * 0.5 - 0.1
        p.sym(bw - 0.16, bw - 0.1, 0.6, 2.9, s.roofTop, s.roofTop + 0.07, .chrome)
        p.vb(-(bw - 0.1), bw - 0.1, 1.0, 1.08, s.roofTop, s.roofTop + 0.07, .chrome)
        p.vb(-(bw - 0.1), bw - 0.1, 2.3, 2.38, s.roofTop, s.roofTop + 0.07, .chrome)
        return true
    }

    /// A police car: graphite with white doors and a red and blue roof light bar, 5.0 x 1.9 x 1.6 m.
    @discardableResult
    static func policeCar(_ p: Placer, gap: Float = 0.45) -> Bool {
        if let done = scanned(.policeCar, p, color: 0, gap: gap) { return done }
        let s = policeSpec
        guard passengerCar(p, s, paint: Paint(mat: .forest, tint: 0), gap: gap) else { return false }
        let bw = s.width * 0.5 - 0.1
        p.sym(bw, bw + 0.014, 1.5, 3.5, s.belly + 0.04, s.bodyTop - 0.03, .white, solid: false)
        let mid = (s.c0 + s.c1) * 0.5
        p.vb(-0.55, 0, mid - 0.14, mid + 0.14, s.roofTop, s.roofTop + 0.13, .tail)
        p.vb(0, 0.55, mid - 0.14, mid + 0.14, s.roofTop, s.roofTop + 0.13, .blueLamp)
        // Push bar.
        p.vb(-0.6, 0.6, s.length - 0.3, s.length - 0.22, s.belly, s.belly + 0.4, .black)
        return true
    }

    // MARK: pickup

    /// A pickup truck, 5.4 x 2.0 x 1.75 m, with an open bed (sides 1.12 m, a place to crouch in) and an optional load.
    @discardableResult
    static func pickup(_ p: Placer, color: Int = 0, load: Bool = false, gap: Float = 0.45) -> Bool {
        if let done = scanned(.pickup, p, color: color, gap: gap) { return done }
        let hw: Float = 1.0, bw: Float = 0.9, L: Float = 5.4
        guard p.reserve(-hw, hw, 0, L, gap: gap) else { return false }
        let s0 = sink(p), body = Sf(paint(color))
        wheels(p, hw: hw, axles: [1.15, 4.2], dia: 0.8, width: 0.28, sink: s0)
        p.vb(-0.7, 0.7, 0.15, L - 0.15, s0, 0.6, .black)
        // Bed: floor, two sides, tailgate (the cab's back wall closes the front).
        p.vb(-bw, bw, 0.06, 2.05, 0.5, 0.62, .black)
        p.sym(bw - 0.1, bw, 0.06, 2.05, 0.62, 1.12, body)
        p.vb(-bw, bw, 0.06, 0.14, 0.62, 1.12, body)
        // Cab and hood.
        p.vb(-bw, bw, 2.05, L - 0.06, 0.5, 1.08, body)
        p.vb(-(bw - 0.1), bw - 0.1, 2.15, 3.55, 1.08, 1.74, .glass)
        p.vb(-(bw - 0.06), bw - 0.06, 2.1, 3.6, 1.68, 1.75, body)
        p.sym(bw - 0.15, bw - 0.08, 2.8, 2.9, 1.08, 1.68, body)
        p.vb(-(bw - 0.1), bw - 0.1, 3.55, 4.2, 1.08, 1.68, .glass, shape: .wedgeNZ)
        p.vb(-(bw + 0.02), bw + 0.02, 0, 0.16, 0.38, 0.66, .bumper)
        p.vb(-(bw + 0.02), bw + 0.02, L - 0.2, L, 0.38, 0.75, .bumper)
        p.sym(bw - 0.5, bw - 0.1, L - 0.07, L - 0.02, 0.78, 0.92, .lamp, solid: false)
        p.vb(-(bw - 0.55), bw - 0.55, L - 0.07, L - 0.02, 0.78, 0.92, .black, solid: false)
        p.sym(bw - 0.4, bw - 0.1, 0.12, 0.145, 0.8, 1.0, .tail, solid: false)
        if load {
            p.vb(-0.55, 0.0, 0.3, 1.0, 0.62, 1.2, .wood)
            p.vb(0.1, 0.65, 0.5, 1.7, 0.62, 0.95, Sf(.linen, CityTint.siding(2)))
        }
        return true
    }

    // MARK: vans

    /// The cargo van every van-like piece shares: 5.5 x 2.0 x 2.15 m.
    fileprivate static func vanShell(_ p: Placer, paint: Paint, gap: Float) -> Bool {
        let hw: Float = 1.0, bw: Float = 0.9, L: Float = 5.5
        guard p.reserve(-hw, hw, 0, L, gap: gap) else { return false }
        let s0 = sink(p), body = Sf(paint)
        wheels(p, hw: hw, axles: [1.2, 4.25], dia: 0.74, width: 0.26, sink: s0)
        p.vb(-0.75, 0.75, 0.2, L - 0.2, s0, 0.55, .black)
        p.vb(-bw, bw, 0.06, 4.7, 0.38, 2.15, body)
        p.vb(-bw, bw, 4.7, L - 0.06, 0.38, 1.0, body)
        p.vb(-(bw - 0.03), bw - 0.03, 4.7, 5.4, 1.0, 2.05, .glass, shape: .wedgeNZ)
        p.vb(-(bw + 0.02), bw + 0.02, 0, 0.16, 0.3, 0.62, .bumper)
        p.vb(-(bw + 0.02), bw + 0.02, L - 0.18, L, 0.3, 0.62, .bumper)
        p.sym(bw, bw + 0.015, 3.45, 4.6, 1.2, 1.95, .glass, solid: false)
        p.sym(0.08, 0.8, 0.045, 0.06, 1.15, 1.85, .glass, solid: false)
        p.vb(-0.015, 0.015, 0.045, 0.06, 0.45, 2.1, .black, solid: false)
        p.sym(0.55, 0.85, L - 0.07, L - 0.02, 0.72, 0.88, .lamp, solid: false)
        p.sym(0.8, 0.9, 0.045, 0.06, 0.55, 1.0, .tail, solid: false)
        return true
    }

    /// A cargo van, 5.5 x 2.0 x 2.15 m. `rack` adds a roof ladder rack. A big block: full cover.
    @discardableResult
    static func van(_ p: Placer, color: Int = 0, rack: Bool = false, gap: Float = 0.45) -> Bool {
        if let done = scanned(.van, p, color: color, gap: gap) { return done }
        guard vanShell(p, paint: paint(color), gap: gap) else { return false }
        if rack {
            p.sym(0.8, 0.88, 0.5, 3.9, 2.15, 2.23, .chrome)
            p.vb(-0.88, 0.88, 0.5, 0.58, 2.15, 2.23, .chrome)
            p.vb(-0.88, 0.88, 2.2, 2.28, 2.15, 2.23, .chrome)
            p.vb(-0.88, 0.88, 3.82, 3.9, 2.15, 2.23, .chrome)
            p.sym(0.3, 0.38, 0.5, 4.2, 2.23, 2.3, .chrome, solid: false)
        }
        return true
    }

    /// An ambulance: a white van with a red stripe and a red and blue roof light bar.
    @discardableResult
    static func ambulance(_ p: Placer, gap: Float = 0.45) -> Bool {
        if let done = scanned(.ambulance, p, color: 0, gap: gap) { return done }
        guard vanShell(p, paint: paint(0), gap: gap) else { return false }
        p.sym(0.9, 0.915, 0.4, 3.3, 0.9, 1.2, .tail, solid: false)
        p.vb(-0.6, 0, 3.7, 4.1, 2.15, 2.29, .tail)
        p.vb(0, 0.6, 3.7, 4.1, 2.15, 2.29, .blueLamp)
        p.vb(-0.3, 0.3, 0.045, 0.06, 1.9, 2.05, .tail, solid: false)
        return true
    }

    // MARK: trucks

    /// The cab-over truck shell: cab and cargo box. `extra` widens the reserved footprint (u range) for an awning.
    fileprivate static func truckShell(_ p: Placer, paint: Paint, width: Float, length L: Float, cargoEnd: Float, cargoTop: Float,
                                       open: Bool, extra: (Float, Float)?, gap: Float) -> Bool {
        let hw = width * 0.5, bw = hw - 0.1
        guard p.reserve(extra?.0 ?? -hw, extra?.1 ?? hw, 0, L, gap: gap) else { return false }
        let s0 = sink(p), body = Sf(paint)
        var axles: [Float] = [1.35, L - 1.15]
        if cargoEnd > 6 { axles.insert(2.5, at: 1) }
        wheels(p, hw: hw, axles: axles, dia: 1.0, width: 0.32, sink: s0)
        p.vb(-(bw - 0.35), bw - 0.35, 0.2, L - 0.2, s0, 0.9, .black)
        if open {
            p.vb(-bw, bw, 0.06, cargoEnd, 0.9, 1.0, .black)
            p.sym(bw - 0.12, bw, 0.06, cargoEnd, 1.0, cargoTop, body)
            p.vb(-bw, bw, cargoEnd - 0.12, cargoEnd, 1.0, cargoTop, body)
            p.vb(-bw, bw, 0.06, cargoEnd, cargoTop - 0.1, cargoTop, body)
        } else {
            p.vb(-bw, bw, 0.06, cargoEnd, 0.9, cargoTop, body)
            p.vb(-(bw - 0.2), bw - 0.2, 0.045, 0.06, 1.0, cargoTop - 0.25, .chrome, solid: false)
        }
        // Cab.
        p.vb(-bw, bw, cargoEnd + 0.08, L - 0.06, 0.6, 2.55, body)
        p.vb(-(bw - 0.12), bw - 0.12, L - 0.06, L - 0.03, 1.4, 2.35, .glass, solid: false)
        p.sym(bw, bw + 0.015, L - 1.75, L - 0.5, 1.45, 2.3, .glass, solid: false)
        p.vb(-(bw + 0.03), bw + 0.03, L - 0.2, L, 0.45, 0.85, .bumper)
        p.vb(-(bw + 0.03), bw + 0.03, 0, 0.2, 0.55, 0.85, .bumper)
        p.sym(bw - 0.55, bw - 0.15, L - 0.07, L - 0.02, 0.98, 1.16, .lamp, solid: false)
        p.sym(bw - 0.35, bw - 0.1, 0.045, 0.06, 1.0, 1.25, .tail, solid: false)
        return true
    }

    /// A box truck, 7.6 x 2.4 x 3.35 m: a white cargo box, a tall block that hides several players. `open` leaves the rear
    /// of the cargo box open and hollow (2.2 m inside, a place to fight from).
    @discardableResult
    static func boxTruck(_ p: Placer, color: Int = 0, open: Bool = false, gap: Float = 0.45) -> Bool {
        if !open, let done = scanned(.boxTruck, p, color: color, gap: gap) { return done }
        guard truckShell(p, paint: paint(color), width: 2.4, length: 7.6, cargoEnd: 5.9, cargoTop: 3.35, open: open, extra: nil, gap: gap) else { return false }
        let bw: Float = 1.1
        p.sym(bw, bw + 0.012, 0.5, 5.4, 1.5, 2.0, .navy, solid: false)
        return true
    }

    /// A food truck, 6.4 x 2.3 x 3.0 m with a service window, a counter, a striped awning and a roof vent. The service
    /// side is `serviceSide` (+1 right of the nose, -1 left); the footprint grows 1.1 m on that side for the awning.
    @discardableResult
    static func foodTruck(_ p: Placer, color: Int = 3, serviceSide: Int = 1, gap: Float = 0.45) -> Bool {
        let sd: Float = serviceSide >= 0 ? 1 : -1
        let hw: Float = 1.15, bw: Float = 1.05
        let extra: (Float, Float) = sd > 0 ? (-hw, hw + 1.1) : (-hw - 1.1, hw)
        var built = false
        p.dressed(Dressing(sd > 0 ? "dr_food_truck_r" : "dr_food_truck_l", paint: p.pick(DressPaint.foodTrucks))) {
            guard truckShell(p, paint: paint(color), width: 2.3, length: 6.4, cargoEnd: 4.7, cargoTop: 3.0, open: false, extra: extra, gap: gap) else { return }
            func su(_ a: Float, _ b: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ s: Sf, solid: Bool = true) {
                p.vb(a * sd, b * sd, v0, v1, y0, y1, s, solid: solid)
            }
            su(bw, bw + 0.015, 1.1, 3.7, 1.3, 2.3, .glass, solid: false)
            su(bw - 0.05, bw + 0.42, 1.0, 3.8, 1.18, 1.25, .chrome)
            su(bw, bw + 0.4, 1.0, 1.07, 0.9, 1.25, .chrome, solid: false)
            // Striped awning on two posts.
            for i in 0..<5 {
                let v0 = 0.7 + Float(i) * 0.68
                su(bw, bw + 1.0, v0, v0 + 0.68, 2.6, 2.65, i % 2 == 0 ? .orange : Sf(.linen, 0), solid: false)
            }
            su(bw + 0.95, bw + 1.0, 0.7, 0.76, sink(p), 2.6, .chrome, solid: false)
            su(bw + 0.95, bw + 1.0, 4.04, 4.1, sink(p), 2.6, .chrome, solid: false)
            // Sign band, menu board, vent, chimney.
            su(bw, bw + 0.015, 0.7, 4.1, 2.68, 2.95, Sf(.linen, CityTint.siding(1)), solid: false)
            su(bw, bw + 0.015, 4.05, 4.6, 1.2, 2.2, .black, solid: false)
            p.vb(-0.45, 0.45, 1.3, 2.2, 3.0, 3.35, .chrome)
            p.vb(-0.14, 0.14, 3.0, 3.28, 3.0, 3.75, .black)
            p.vb(-0.6, 0.6, 0.3, 0.9, 3.0, 3.18, .hub)
            built = true
        }
        return built
    }

    // MARK: buses

    fileprivate static func busShell(_ p: Placer, paint: Paint, accent: Sf, width: Float, length L: Float, height H: Float, hood: Float,
                                     gap: Float) -> Bool {
        let hw = width * 0.5, bw = hw - 0.1
        guard p.reserve(-hw, hw, 0, L, gap: gap) else { return false }
        let s0 = sink(p), body = Sf(paint)
        let bodyEnd = L - hood
        wheels(p, hw: hw, axles: [2.4, hood > 0 ? L - 1.2 : L - 2.4], dia: 1.0, width: 0.32, sink: s0)
        p.vb(-(bw - 0.3), bw - 0.3, 0.3, L - 0.3, s0, 0.65, .black)
        let fe = hood > 0 ? bodyEnd : L - 0.06
        p.vb(-bw, bw, 0.06, fe, 0.5, H, body)
        if hood > 0 {
            p.vb(-(bw - 0.25), bw - 0.25, bodyEnd, L - 0.06, 0.55, 1.4, body)
            p.sym(bw - 0.25, bw - 0.05, bodyEnd, L - 0.4, 0.55, 1.15, body)
            p.vb(-(bw + 0.02), bw + 0.02, L - 0.2, L, 0.35, 0.7, .bumper)
            p.sym(bw - 0.65, bw - 0.4, L - 0.07, L - 0.02, 0.9, 1.1, .lamp, solid: false)
        } else {
            p.vb(-(bw + 0.02), bw + 0.02, L - 0.18, L, 0.35, 0.68, .bumper)
            p.sym(bw - 0.3, bw - 0.1, L - 0.075, L - 0.03, 0.8, 1.0, .lamp, solid: false)
        }
        p.vb(-(bw + 0.02), bw + 0.02, 0, 0.16, 0.35, 0.68, .bumper)
        // Windscreen and rear window.
        p.vb(-(bw - 0.12), bw - 0.12, fe, fe + 0.03, hood > 0 ? 1.45 : 1.2, H - 0.45, .glass, solid: false)
        p.vb(-(bw - 0.3), bw - 0.3, 0.045, 0.06, 1.3, H - 0.45, .glass, solid: false)
        p.sym(bw - 0.2, bw - 0.05, 0.045, 0.06, 0.75, 1.0, .tail, solid: false)
        // Side windows in panes, a door window on the right (+u) side.
        let doorV0 = bodyEnd - (hood > 0 ? 2.0 : 3.5), doorV1 = bodyEnd - (hood > 0 ? 0.9 : 2.2)
        let wy0: Float = hood > 0 ? 1.3 : 1.4, wy1 = H - (hood > 0 ? 0.65 : 0.55)
        func panes(_ side: Float, _ a: Float, _ b: Float) {
            guard b - a > 0.5 else { return }
            let n = Swift.max(1, Int(((b - a) / 1.35).rounded()))
            let step = (b - a) / Float(n)
            for i in 0..<n {
                let v0 = a + step * Float(i) + 0.07, v1 = a + step * Float(i + 1) - 0.07
                p.vb(side * bw, side * (bw + 0.015), v0, v1, wy0, wy1, .glass, solid: false)
            }
        }
        panes(-1, 0.7, bodyEnd - 0.5)
        panes(1, 0.7, doorV0 - 0.1)
        panes(1, doorV1 + 0.1, bodyEnd - 0.5)
        p.vb(bw, bw + 0.02, doorV0, doorV1, 0.6, H - 0.4, .glassLight, solid: false)
        // Accent stripe.
        p.sym(bw, bw + 0.012, 0.4, bodyEnd - 0.3, 0.62, 0.92, accent, solid: false)
        return true
    }

    /// A city bus, 12 x 2.55 x 3.2 m, white with an orange stripe, windows, a door on the right and a roof AC pod. The
    /// biggest block in the kit: cover for a whole squad.
    @discardableResult
    static func bus(_ p: Placer, gap: Float = 0.45) -> Bool {
        if let done = scanned(.bus, p, color: 0, gap: gap) { return done }
        guard busShell(p, paint: paint(0), accent: .orange, width: 2.55, length: 12, height: 3.2, hood: 0, gap: gap) else { return false }
        p.vb(-0.75, 0.75, 3.0, 8.5, 3.2, 3.5, .hub)
        p.vb(-0.6, 0.6, 11.94, 11.97, 2.85, 3.1, .orange, solid: false)
        return true
    }

    /// A yellow school bus with a hood and black stripes, 10.6 x 2.45 x 3.0 m.
    @discardableResult
    static func schoolBus(_ p: Placer, gap: Float = 0.45) -> Bool {
        if let done = scanned(.schoolBus, p, color: 7, gap: gap) { return done }
        guard busShell(p, paint: paint(7), accent: .black, width: 2.45, length: 10.6, height: 3.0, hood: 1.9, gap: gap) else { return false }
        let bodyEnd: Float = 8.7
        p.sym(0.85, 1.0, bodyEnd - 0.03, bodyEnd + 0.04, 2.5, 2.7, .tail, solid: false)
        p.sym(0.5, 0.65, bodyEnd - 0.03, bodyEnd + 0.04, 2.5, 2.7, Sf(.linen, CityTint.siding(6)), solid: false)
        p.vb(-0.4, 0.4, 3.0, 3.9, 3.0, 3.12, .hub)
        p.sym(1.1, 1.115, 0.6, bodyEnd - 0.3, 1.0, 1.08, .black, solid: false)
        return true
    }

    // MARK: boat

    /// A powerboat on a trailer, 8.0 x 2.4 x 2.35 m (the hitch end is at +v): a hull with a stripe, a windscreen and an
    /// outboard. Chest-high hull: cover from anywhere along it.
    @discardableResult
    static func boatOnTrailer(_ p: Placer, color: Int = 0, gap: Float = 0.45) -> Bool {
        let hw: Float = 1.2, L: Float = 8.0
        guard p.reserve(-hw, hw, 0, L, gap: gap) else { return false }
        let s0 = sink(p), hull = Sf(paint(color))
        let stripe = Sf.navy
        wheels(p, hw: hw, axles: [2.6], dia: 0.7, width: 0.26, sink: s0)
        // Trailer: frame, bunks, tongue and coupler.
        p.vb(-0.75, 0.75, 0.2, 6.2, 0.5, 0.66, Sf(.linen, 55))
        p.vb(-0.2, 0.2, 0.2, 6.2, s0, 0.5, .black)
        p.beam(float3(-0.55, 0.58, 6.2), float3(-0.08, 0.58, 7.8), radius: 0.05, .metal, tint: 6)
        p.beam(float3(0.55, 0.58, 6.2), float3(0.08, 0.58, 7.8), radius: 0.05, .metal, tint: 6)
        p.vb(-0.12, 0.12, 7.7, 8.0, 0.5, 0.72, .hub)
        // Hull: layers, narrowing to the bow at +v.
        p.vb(-0.8, 0.8, 0.4, 6.0, 0.7, 1.1, hull)
        p.vb(-1.05, 1.05, 0.3, 5.8, 1.1, 1.5, hull)
        p.vb(-1.15, 1.15, 0.3, 5.4, 1.5, 1.88, hull)
        p.vb(-0.8, 0.8, 6.0, 6.8, 0.75, 1.1, hull)
        p.vb(-0.8, 0.8, 5.8, 6.7, 1.1, 1.5, hull)
        p.vb(-0.95, 0.95, 5.4, 6.1, 1.5, 1.88, hull)
        p.vb(-0.5, 0.5, 6.1, 6.9, 1.5, 1.82, hull)
        p.vb(-0.2, 0.2, 6.9, 7.2, 1.45, 1.78, hull)
        p.sym(1.05, 1.065, 0.4, 5.6, 1.28, 1.38, stripe, solid: false)
        p.sym(1.15, 1.165, 0.4, 5.3, 1.7, 1.78, stripe, solid: false)
        // Deck: console with windscreen, seats, outboard.
        p.vb(-0.55, 0.55, 3.0, 3.45, 1.88, 2.2, .chrome)
        p.vb(-0.6, 0.6, 3.45, 3.53, 1.88, 2.35, .glass, solid: false)
        p.vb(-0.35, 0.35, 1.9, 2.5, 1.88, 2.2, .seat)
        p.vb(-0.35, 0.35, 0.5, 1.1, 1.88, 2.1, .seat)
        p.vb(-0.22, 0.22, 0.04, 0.34, 0.9, 1.95, .black)
        return true
    }

    // MARK: small things

    /// A covered car (the game's `covered_car` model under its tarp), 4.4 x 1.8 x 1.5 m, colliding as its shape.
    /// Props are drawn within 150 m only.
    @discardableResult
    static func coveredCar(_ p: Placer, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.92, 0.92, 0, 4.4, gap: gap) else { return false }
        p.prop("covered_car", 0, 2.2)
        return true
    }

    /// A motorcycle, 2.1 x 0.8 x 1.05 m. Knee-high cover, mostly decoration.
    @discardableResult
    static func motorcycle(_ p: Placer, color: Int = 3, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.4, 0.4, 0, 2.1, gap: gap) else { return false }
        let s0 = sink(p)
        p.vb(-0.1, 0.1, 0.1, 0.78, s0, 0.68, .tire)
        p.vb(-0.1, 0.1, 1.35, 2.03, s0, 0.68, .tire)
        p.vb(-0.15, 0.15, 0.75, 1.45, 0.25, 0.7, .black)
        p.vb(-0.12, 0.12, 0.55, 1.5, 0.45, 0.62, .hub)
        p.vb(-0.18, 0.18, 1.0, 1.5, 0.7, 0.98, Sf(paint(color)))
        p.vb(-0.17, 0.17, 0.35, 1.0, 0.7, 0.82, .black)
        p.vb(-0.06, 0.06, 1.5, 1.62, 0.35, 1.05, .hub)
        p.vb(-0.4, 0.4, 1.44, 1.54, 1.02, 1.1, .black)
        p.vb(-0.12, 0.12, 1.62, 1.72, 0.85, 1.02, .lamp, solid: false)
        p.vb(-0.12, 0.12, 0.2, 0.55, 0.7, 0.78, .bumper)
        return true
    }

    /// A trailer, 4.4 x 2.0 x 0.5 m open (with `loaded` crates and a tarp, 1.2 m) or 2.2 m enclosed (a white cargo box).
    @discardableResult
    static func utilityTrailer(_ p: Placer, color: Int = 0, loaded: Bool = true, enclosed: Bool = false, gap: Float = 0.45) -> Bool {
        let hw: Float = 1.0, bw: Float = 0.9
        guard p.reserve(-hw, hw, 0, 4.4, gap: gap) else { return false }
        let s0 = sink(p)
        wheels(p, hw: hw, axles: [1.6], dia: 0.62, width: 0.24, sink: s0)
        p.vb(-0.8, 0.8, 0.1, 3.6, s0, 0.5, .black)
        p.beam(float3(-0.4, 0.5, 3.6), float3(-0.06, 0.5, 4.3), radius: 0.04, .metal, tint: 6)
        p.beam(float3(0.4, 0.5, 3.6), float3(0.06, 0.5, 4.3), radius: 0.04, .metal, tint: 6)
        p.vb(-0.1, 0.1, 4.2, 4.4, 0.45, 0.65, .hub)
        if enclosed {
            p.vb(-bw, bw, 0.06, 3.6, 0.5, 2.2, Sf(paint(color)))
            p.vb(-0.4, 0.4, 0.045, 0.06, 0.6, 2.0, .chrome, solid: false)
        } else {
            let body = Sf(paint(color))
            p.vb(-bw, bw, 0.06, 3.6, 0.5, 0.6, .black)
            p.sym(bw - 0.07, bw, 0.06, 3.6, 0.6, 1.0, body)
            p.vb(-bw, bw, 0.06, 0.13, 0.6, 1.0, body)
            p.vb(-bw, bw, 3.53, 3.6, 0.6, 1.0, body)
            if loaded {
                p.vb(-0.7, -0.05, 0.4, 1.4, 0.6, 1.25, .wood)
                p.vb(0.05, 0.7, 0.4, 1.3, 0.6, 1.0, Sf(.dressed, 7))
                p.vb(-0.6, 0.6, 1.9, 3.3, 0.6, 1.1, Sf(.linen, CityTint.siding(2)))
            }
        }
        p.sym(bw - 0.3, bw - 0.05, 0.045, 0.06, 0.62, 0.78, .tail, solid: false)
        return true
    }

    /// A golf cart, 2.5 x 1.2 x 1.8 m, with a roof on four posts.
    @discardableResult
    static func golfCart(_ p: Placer, color: Int = 0, gap: Float = 0.45) -> Bool {
        guard p.reserve(-0.62, 0.62, 0, 2.5, gap: gap) else { return false }
        let s0 = sink(p), body = Sf(paint(color))
        wheels(p, hw: 0.62, axles: [0.55, 1.95], dia: 0.46, width: 0.16, sink: s0)
        p.vb(-0.5, 0.5, 0.08, 2.3, 0.2, 0.5, body)
        p.vb(-0.48, 0.48, 0.3, 0.5, 0.5, 1.0, .seat)
        p.vb(-0.48, 0.48, 0.5, 1.2, 0.5, 0.65, .seat)
        p.vb(-0.5, 0.5, 1.6, 1.95, 0.5, 0.95, body)
        p.vb(-0.52, 0.52, 1.95, 2.0, 0.95, 1.5, .glass, solid: false)
        p.vb(-0.5, 0.5, 2.0, 2.4, 0.2, 0.7, body)
        p.vb(-0.6, 0.6, 0.2, 2.2, 1.72, 1.8, .white)
        p.sym(0.5, 0.56, 0.25, 0.3, 0.5, 1.72, .black, solid: false)
        p.sym(0.5, 0.56, 2.1, 2.15, 0.7, 1.72, .black, solid: false)
        p.sym(0.2, 0.4, 2.395, 2.41, 0.4, 0.55, .lamp, solid: false)
        return true
    }

    // MARK: arrangements

    /// Rows of perpendicular stalls with aisles between, a gap every few cars to cut through. The lot runs along the
    /// longer side of `s.bounds`. Returns how many vehicles it placed.
    @discardableResult
    static func lot(_ s: Site, _ rng: inout SplitMix, fleet: Fleet, fill: Float, maxVehicles: Int, aisle: Float? = nil,
                   maxHeight: Float = 100) -> Int {
        let b = s.bounds.inset(0.8)
        guard b.x1 - b.x0 > 3, b.z1 - b.z0 > 3 else { return 0 }
        let alongX = b.x1 - b.x0 >= b.z1 - b.z0
        let a0 = alongX ? b.x0 : b.z0, a1 = alongX ? b.x1 : b.z1
        let c0 = alongX ? b.z0 : b.x0, c1 = alongX ? b.z1 : b.x1
        let depth = fleet.stallDepth, pitch = fleet.pitch, aisleW = aisle ?? fleet.aisle
        // Rows of stalls across the lot: (middle across, the side the nose points to: +1 or -1).
        var rows: [(Float, Float)] = []
        var c = c0
        while c + depth <= c1 + 0.01 {
            rows.append((c + depth * 0.5, 1))
            c += depth
            if c + aisleW + depth <= c1 + 0.01 {
                c += aisleW
                rows.append((c + depth * 0.5, -1))
                c += depth + 0.3
            } else {
                break
            }
        }
        var placed = 0
        for (cc, noseSide) in rows {
            var a = a0 + pitch * 0.5
            var untilGap = 4 + rng.int(4)
            while a <= a1 - pitch * 0.5 + 0.01 {
                if placed >= maxVehicles { return placed }
                untilGap -= 1
                if untilGap <= 0 {
                    untilGap = 4 + rng.int(4)
                    a += 2.2
                    continue
                }
                if rng.chance(fill) {
                    let kind = fleet.pick(&rng)
                    if kind.length <= depth - 0.2 && kind.height <= maxHeight {
                        let flip: Float = rng.chance(0.12) ? -1 : 1
                        let dir = noseSide * flip
                        let turn: Int
                        if alongX { turn = dir > 0 ? 0 : 2 } else { turn = dir > 0 ? 3 : 1 }
                        let ja = rng.range(-0.15, 0.15), jc = rng.range(-0.12, 0.12)
                        // Rear against the stall's back edge, nose toward the aisle (or the other way when backed in).
                        let mid = cc - dir * (depth * 0.5 - kind.length * 0.5 - 0.1) + jc
                        let x = alongX ? a + ja : mid, z = alongX ? mid : a + ja
                        if put(kind, s, x: x, z: z, turn: turn, color: rng.int(11), gap: 0.1) { placed += 1 }
                    }
                }
                a += pitch
            }
        }
        return placed
    }

    /// A parking lot on a rectangle of the section's ground: rows of stalls and aisles, about `fill` of them taken.
    /// Use it on plazas, lots and yards at least 12 x 8 m. `maxVehicles` caps the boxes (a car is about 25).
    @discardableResult
    static func parkingLot(_ ctx: DecorContext, area: WRect, fleet: Fleet = .everyday, fill: Float = 0.6, maxVehicles: Int = 60) -> Int {
        var r = ctx.rng
        defer { ctx.rng = r }
        return lot(outdoorSite(ctx, bounds: area), &r, fleet: fleet, fill: fill, maxVehicles: maxVehicles)
    }

    /// A depot of buses and box trucks (or school buses) in long stalls. Needs about 28 x 13 m.
    @discardableResult
    static func busDepot(_ ctx: DecorContext, area: WRect, fill: Float = 0.7) -> Int {
        parkingLot(ctx, area: area, fleet: .heavy, fill: fill, maxVehicles: 30)
    }

    /// A yard of vans, ambulances, box trucks, food trucks and trailers. Needs about 20 x 9 m.
    @discardableResult
    static func serviceYard(_ ctx: DecorContext, area: WRect, fill: Float = 0.6) -> Int {
        parkingLot(ctx, area: area, fleet: .service, fill: fill, maxVehicles: 40)
    }

    /// Boats on trailers, pickups and trailers: a boat yard or marina lot. Needs about 20 x 9 m.
    @discardableResult
    static func boatYard(_ ctx: DecorContext, area: WRect, fill: Float = 0.6) -> Int {
        parkingLot(ctx, area: area, fleet: .boats, fill: fill, maxVehicles: 30)
    }

    /// Parking on a roof (flat roofs with access): a lot over the roof's usable area, chest-high cover on open tops.
    @discardableResult
    static func roofParking(_ roof: DecorRoof, _ ctx: DecorContext, fill: Float = 0.5) -> Int {
        var r = ctx.rng
        defer { ctx.rng = r }
        return lot(roofSite(roof, ctx), &r, fleet: .everyday, fill: fill, maxVehicles: 24, aisle: 5.0)
    }

    /// Vehicles in a garage, warehouse or hangar room: rows of stalls with an aisle for cars, `fleet` for others.
    @discardableResult
    static func garage(_ room: DecorRoom, _ ctx: DecorContext, fleet: Fleet = .everyday, fill: Float = 0.6) -> Int {
        var r = ctx.rng
        defer { ctx.rng = r }
        return lot(roomSite(room, ctx), &r, fleet: fleet, fill: fill, maxVehicles: 20, aisle: 4.8, maxHeight: room.height - 0.25)
    }

    /// Makes a row along a segment of the section's ground, the longer axis of `from` to `to` (the other coordinate is
    /// `from`'s). Vehicles stand nose to tail facing along it (`reverse` flips them), with random gaps between
    /// `gapMin` and `gapMax`. `density` is the chance each slot is filled.
    @discardableResult
    static func line(_ s: Site, _ rng: inout SplitMix, from: float2, to: float2, kinds: [Kind], density: Float, gapMin: Float, gapMax: Float,
                     reverse: Bool = false, serviceSide: Int = 1) -> Int {
        let d = to - from
        let alongX = abs(d.x) >= abs(d.y)
        let sgn: Float = (alongX ? d.x : d.y) >= 0 ? 1 : -1
        let total = abs(alongX ? d.x : d.y)
        var turn = alongX ? (sgn > 0 ? 3 : 1) : (sgn > 0 ? 0 : 2)
        if reverse { turn += 2 }
        var t: Float = 0
        var placed = 0
        while t < total {
            let k = kinds[rng.int(kinds.count)]
            if t + k.length > total + 0.01 { t += 1.5; if total - t < 2.2 { break }; continue }
            let step = k.length + rng.range(gapMin, gapMax)
            if rng.chance(density) {
                let m = t + k.length * 0.5
                let x = from.x + (alongX ? sgn * m : 0), z = from.y + (alongX ? 0 : sgn * m)
                var ok: Bool
                if k == .foodTruck {
                    guard let p = s.place(x - forward(turn).x * k.length * 0.5, z - forward(turn).y * k.length * 0.5, turn) else { t += step; continue }
                    ok = foodTruck(p, color: 3 + rng.int(8), serviceSide: serviceSide, gap: 0.3)
                } else {
                    ok = put(k, s, x: x, z: z, turn: turn, color: rng.int(11), gap: 0.3)
                }
                if ok { placed += 1 } else { t += 1.0; continue }
            }
            t += step
        }
        return placed
    }

    /// Parallel parking along a curb: cars (mostly) nose to tail along the segment from `from` to `to`, which is the
    /// centre line of the parked row. Cars face the way the segment runs (`reverse` for the other way). Leaves gaps of
    /// 0.8 to 4 m so people can cross between them.
    @discardableResult
    static func curbParking(_ ctx: DecorContext, from: float2, to: float2, density: Float = 0.7, reverse: Bool = false) -> Int {
        var r = ctx.rng
        defer { ctx.rng = r }
        let b = WRect(Swift.min(from.x, to.x) - 4, Swift.max(from.x, to.x) + 4, Swift.min(from.y, to.y) - 4, Swift.max(from.y, to.y) + 4)
        return line(outdoorSite(ctx, bounds: b), &r, from: from, to: to,
                    kinds: [.sedan, .sedan, .hatchback, .suv, .suv, .pickup, .van, .taxi, .coveredCar], density: density, gapMin: 0.8, gapMax: 4,
                    reverse: reverse)
    }

    /// Food trucks parked in a row along a segment, their service sides toward `serviceSide` (+1 the right of the way
    /// the row runs, -1 the left) with 3.5 to 6 m between them for a crowd. Needs the 1.1 m of awning room on that side.
    @discardableResult
    static func foodTruckRow(_ ctx: DecorContext, from: float2, to: float2, serviceSide: Int = 1) -> Int {
        var r = ctx.rng
        defer { ctx.rng = r }
        let b = WRect(Swift.min(from.x, to.x) - 6, Swift.max(from.x, to.x) + 6, Swift.min(from.y, to.y) - 6, Swift.max(from.y, to.y) + 6)
        return line(outdoorSite(ctx, bounds: b), &r, from: from, to: to, kinds: [.foodTruck], density: 1, gapMin: 3.5, gapMax: 6, serviceSide: serviceSide)
    }

    /// A row of buses, school buses and box trucks nose to tail: a terminal or school lot edge. 1.5 to 3 m gaps.
    @discardableResult
    static func busLine(_ ctx: DecorContext, from: float2, to: float2) -> Int {
        var r = ctx.rng
        defer { ctx.rng = r }
        let b = WRect(Swift.min(from.x, to.x) - 6, Swift.max(from.x, to.x) + 6, Swift.min(from.y, to.y) - 6, Swift.max(from.y, to.y) + 6)
        return line(outdoorSite(ctx, bounds: b), &r, from: from, to: to, kinds: [.bus, .schoolBus, .boxTruck], density: 0.9, gapMin: 1.5, gapMax: 3)
    }

    /// Abandoned and crashed vehicles scattered in a disc round `at`, every turn, kept at least 0.9 m apart so there
    /// are lanes between them. A good fighting spot: chest-high cover everywhere, big vehicles to break sight lines.
    @discardableResult
    static func carCluster(_ ctx: DecorContext, at: float2, radius: Float, count: Int? = nil) -> Int {
        var r = ctx.rng
        defer { ctx.rng = r }
        let b = WRect(at.x - radius, at.x + radius, at.y - radius, at.y + radius)
        return cluster(outdoorSite(ctx, bounds: b), &r, at: at, radius: radius, count: count)
    }

    @discardableResult
    static func cluster(_ s: Site, _ rng: inout SplitMix, at: float2, radius: Float, count: Int?) -> Int {
        let target = count ?? Swift.max(2, Int(radius * radius / 26))
        var kinds: [Kind] = [.sedan, .hatchback, .suv, .pickup, .van, .taxi, .sedan, .suv, .boxTruck]
        if radius >= 12 { kinds.append(.bus) }
        var placed = 0
        var tries = 0
        while placed < target && tries < target * 6 {
            tries += 1
            let ang = rng.range(0, 2 * .pi), rad = radius * sqrtf(rng.float())
            let x = at.x + cosf(ang) * rad, z = at.y + sinf(ang) * rad
            if put(kinds[rng.int(kinds.count)], s, x: x, z: z, turn: rng.int(4), color: rng.int(11), gap: 0.9) { placed += 1 }
        }
        return placed
    }

    /// A police blockade across the line from `from` to `to` (the longer axis): police cars nose to tail with 1 m gaps,
    /// a 2.6 m opening in the middle, an ambulance and a van behind. Cars face along the line.
    @discardableResult
    static func policeBlockade(_ ctx: DecorContext, from: float2, to: float2) -> Int {
        var r = ctx.rng
        defer { ctx.rng = r }
        let b = WRect(Swift.min(from.x, to.x) - 8, Swift.max(from.x, to.x) + 8, Swift.min(from.y, to.y) - 8, Swift.max(from.y, to.y) + 8)
        return blockade(outdoorSite(ctx, bounds: b), &r, from: from, to: to)
    }

    @discardableResult
    static func blockade(_ s: Site, _ rng: inout SplitMix, from: float2, to: float2) -> Int {
        let d = to - from
        let alongX = abs(d.x) >= abs(d.y)
        let sgn: Float = (alongX ? d.x : d.y) >= 0 ? 1 : -1
        let total = abs(alongX ? d.x : d.y)
        let turn = alongX ? (sgn > 0 ? 3 : 1) : (sgn > 0 ? 0 : 2)
        // Across the line: the direction behind the blockade (to the right of travel).
        let side = alongX ? float2(0, sgn) : float2(-sgn, 0)
        var placed = 0
        var t: Float = 0
        var opened = false
        var index = 0
        while t < total - 2 {
            let k: Kind = index % 4 == 3 ? .suv : .policeCar
            index += 1
            if !opened && t > total * 0.5 - k.length * 0.5 {
                t += 2.6
                opened = true
                continue
            }
            if t + k.length > total { break }
            let m = t + k.length * 0.5
            let x = from.x + (alongX ? sgn * m : 0), z = from.y + (alongX ? 0 : sgn * m)
            if put(k, s, x: x, z: z, turn: turn, color: k == .suv ? 2 : 0, gap: 0.5) { placed += 1 }
            t += k.length + 1.0
        }
        // Support vehicles four metres behind the line.
        let mid = total * 0.5
        for (i, k) in [Kind.ambulance, Kind.van].enumerated() {
            let off = (i == 0 ? -1 : 1) * (k.length * 0.5 + 2.2)
            let m = mid + off
            let x = from.x + (alongX ? sgn * m : 0) + side.x * 5.5, z = from.y + (alongX ? 0 : sgn * m) + side.y * 5.5
            if put(k, s, x: x, z: z, turn: turn, color: 0, gap: 0.5) { placed += 1 }
        }
        return placed
    }

    /// One or two cars in a driveway: the first with its rear at `at` facing `turn`, the second 3 m to its right. For
    /// houses and small lots. Returns how many were placed.
    @discardableResult
    static func driveway(_ ctx: DecorContext, at: float2, turn: Int, cars: Int = 1) -> Int {
        var r = ctx.rng
        defer { ctx.rng = r }
        let b = WRect(at.x - 8, at.x + 8, at.y - 8, at.y + 8)
        let s = outdoorSite(ctx, bounds: b)
        var placed = 0
        let f = forward(turn)
        let right = float2(-f.y, f.x)
        let kinds: [Kind] = [.sedan, .suv, .pickup, .hatchback, .van]
        for i in 0..<Swift.max(1, cars) {
            let k = kinds[r.int(kinds.count)]
            let pos = at + right * (3.0 * Float(i))
            let mid = pos + f * (k.length * 0.5)
            if put(k, s, x: mid.x, z: mid.y, turn: turn, color: r.int(11), gap: 0.3) { placed += 1 }
        }
        return placed
    }

    // MARK: showcase

    static func showcase(_ g: DecorGallery) {
        func one(_ name: String, _ k: Kind, color: Int = 0, extraWidth: Float = 0, build: ((Placer) -> Void)? = nil) {
            let across = k.width + 4 + 2 * extraWidth, along = k.length + 4
            let q = g.slot(name, width: across, depth: along).moved(0, 2)
            if let b = build { b(q) } else { KitVehicles.build(k, q, color: color) }
        }
        one("sedan", .sedan, color: 3)
        one("taxi", .taxi)
        one("hatchback", .hatchback, color: 4)
        one("suv", .suv, color: 2)
        one("pickup", .pickup, color: 5)
        one("pickup_loaded", .pickup, color: 3) { pickup($0, color: 8, load: true) }
        one("van", .van, color: 0)
        one("van_rack", .van) { van($0, color: 6, rack: true) }
        one("ambulance", .ambulance)
        one("box_truck", .boxTruck, color: 0)
        one("box_truck_open", .boxTruck) { boxTruck($0, color: 1, open: true) }
        one("bus", .bus)
        one("school_bus", .schoolBus)
        one("food_truck", .foodTruck, color: 3, extraWidth: 1.1) { foodTruck($0, color: 3) }
        one("food_truck_left", .foodTruck, extraWidth: 1.1) { foodTruck($0, color: 4, serviceSide: -1) }
        one("police_car", .policeCar)
        one("boat_on_trailer", .boat)
        one("covered_car", .coveredCar)
        one("motorcycle", .motorcycle, color: 3)
        one("trailer_open", .trailer) { utilityTrailer($0, color: 2, loaded: true) }
        one("trailer_enclosed", .trailer) { utilityTrailer($0, color: 0, enclosed: true) }
        one("golf_cart", .golfCart, color: 5)

        // Every paint job on a sedan.
        let pw = Float(paints.count) * 2.9 + 1
        let pp = g.slot("paints", width: pw, depth: 8)
        for i in 0..<paints.count { sedan(pp.moved(-pw * 0.5 + 1.8 + Float(i) * 2.9, 1.5), color: i, gap: 0.2) }

        // Arrangements on an asphalt slot with a site made from the slot.
        func arrangement(_ name: String, width: Float, depth: Float, _ body: (Site, inout SplitMix) -> Int) {
            let p = g.slot(name, width: width, depth: depth)
            if let area = p.area as? RoomArea {
                let a = area.bounds
                g.b.box(a.x0, a.x1, a.z0, a.z1, p.origin.y, p.origin.y + 0.06, .asphalt, tint: CityTint.asphalt, flags: CityBox.small)
                let y = p.origin.y + 0.06
                let site = Site(bounds: a, place: { x, z, t in Placer(g.b, origin: float3(x, y, z), facing: t, area: area, interior: false, ctx: nil) })
                var rng = SplitMix(0xCA25 &+ UInt64(g.b.city.boxes.count))
                _ = body(site, &rng)
            }
        }
        arrangement("parking_lot", width: 34, depth: 24) { s, r in lot(s, &r, fleet: .everyday, fill: 0.75, maxVehicles: 60) }
        arrangement("roof_parking", width: 26, depth: 14) { s, r in lot(s, &r, fleet: .everyday, fill: 0.6, maxVehicles: 24, aisle: 5.0) }
        arrangement("curb_parking", width: 40, depth: 6) { s, r in
            let b = s.bounds
            return line(s, &r, from: float2(b.x0 + 1, (b.z0 + b.z1) * 0.5), to: float2(b.x1 - 1, (b.z0 + b.z1) * 0.5),
                     kinds: [.sedan, .sedan, .hatchback, .suv, .suv, .pickup, .van, .taxi, .coveredCar], density: 0.85, gapMin: 0.8, gapMax: 4)
        }
        arrangement("food_truck_row", width: 32, depth: 10) { s, r in
            let b = s.bounds
            return line(s, &r, from: float2(b.x0 + 1, b.z0 + 4), to: float2(b.x1 - 1, b.z0 + 4), kinds: [.foodTruck], density: 1, gapMin: 3.5, gapMax: 6, serviceSide: -1)
        }
        arrangement("bus_depot", width: 40, depth: 38) { s, r in lot(s, &r, fleet: .heavy, fill: 0.8, maxVehicles: 30) }
        arrangement("service_yard", width: 32, depth: 26) { s, r in lot(s, &r, fleet: .service, fill: 0.8, maxVehicles: 30) }
        arrangement("boat_yard", width: 32, depth: 26) { s, r in lot(s, &r, fleet: .boats, fill: 0.8, maxVehicles: 30) }
        arrangement("car_cluster", width: 30, depth: 30) { s, r in cluster(s, &r, at: s.bounds.center, radius: 13, count: nil) }
        arrangement("police_blockade", width: 32, depth: 18) { s, r in
            let b = s.bounds
            return blockade(s, &r, from: float2(b.x0 + 3, b.z0 + 5), to: float2(b.x1 - 3, b.z0 + 5))
        }
        arrangement("driveway", width: 14, depth: 10) { s, r in
            let b = s.bounds
            var n = 0
            for i in 0..<2 {
                let k: Kind = i == 0 ? .suv : .sedan
                if put(k, s, x: b.x0 + 4 + Float(i) * 3.5, z: b.z0 + 2 + k.length * 0.5, turn: 0, color: i == 0 ? 2 : 4, gap: 0.3) { n += 1 }
            }
            return n
        }
        // A garage: vehicles inside a room.
        let room = g.room("garage", width: 20, depth: 12)
        garage(room, g.context, fill: 0.8)
    }
}

// MARK: box helpers

fileprivate extension Placer {
    @discardableResult
    func vb(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ s: KitVehicles.Sf, solid: Bool = true,
            shape: CityShape = .box) -> Int {
        guard y1 > y0 + 0.001 else { return -1 }
        return box(u0, u1, v0, v1, y0, y1, s.mat, tint: s.tint, solid: solid, shape: shape)
    }

    /// The box and its mirror image across u = 0.
    func sym(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ s: KitVehicles.Sf, solid: Bool = true) {
        vb(u0, u1, v0, v1, y0, y1, s, solid: solid)
        vb(-u1, -u0, v0, v1, y0, y1, s, solid: solid)
    }
}
