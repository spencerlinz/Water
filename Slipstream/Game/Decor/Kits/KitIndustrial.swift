import Foundation
import simd

/// Kit: industrial. Warehouses and workshops: pallet racks, pallets with loads, forklifts, workbenches, tool walls, drums, machinery, hangar gear.
/// Catalog page: `Docs/decor/kit-industrial.md`.
///
/// Conventions: every piece reserves its own footprint, builds only if it fits and returns whether it did. Back of the piece at
/// v = 0, facing +v, centred on u = 0 unless documented otherwise. Indoor defaults (solid | detail | interior) come from the Placer.
/// Variation inside a piece (which loads sit on a rack, which tools hang on a wall) comes from a hash of its position, so the same
/// seed gives the same city and nothing needs an rng parameter.
enum KitIndustrial: DecorKit {
    static let name = "industrial"

    static func showcase(_ g: DecorGallery) {
        /// One slot, with the box count printed for the catalog.
        func one(_ name: String, _ w: Float, _ d: Float, indoor: Bool = true, _ body: (Placer) -> Void) {
            let p = g.slot(name, width: w, depth: d, indoor: indoor)
            let n0 = boxCount(p)
            body(p)
            print("industrial \(name): \(boxCount(p) - n0) boxes")
        }
        // Racking and pallets.
        one("palletRack", 9.5, 3.2) { p in palletRack(p.moved(0, 0.3), bays: 3, levels: 3) }
        one("palletRackDouble", 8.0, 5.4) { p in palletRack(p.moved(0, 2.8), bays: 2, levels: 4, doubleSided: true, frame: .orange, beams: .blue) }
        one("palletRackEmpty", 6.5, 3.0) { p in palletRack(p.moved(-1.4, 0.3), bays: 1, levels: 2, loaded: false); palletRack(p.moved(2.2, 0.3), bays: 1, levels: 4) }
        one("cantileverRack", 8.5, 3.0) { p in cantileverRack(p.moved(-2.2, 0.3), bays: 1); cantileverRack(p.moved(2.2, 0.3), bays: 1, lumber: true) }
        one("palletLoads", 15.5, 2.0) { p in
            for (i, k) in Load.allCases.enumerated() { palletLoad(p.moved(-6.3 + Float(i) * 1.8, 0.3), kind: k, height: k == .steel ? 0.6 : 1.0) }
        }
        one("palletStack", 5.0, 2.0) { p in palletStack(p.moved(-1.0, 0.3), count: 9); palletStack(p.moved(1.2, 0.3), count: 4) }
        // Vehicles and movers.
        one("forklift", 7.5, 5.0) { p in
            forklift(p.moved(-1.9, 0.5), paint: .yellow, loaded: true)
            forklift(p.moved(1.9, 0.5), paint: .orange, fork: 1.0)
        }
        one("forkliftColours", 7.5, 4.5) { p in forklift(p.moved(-1.9, 0.5), paint: .blue); forklift(p.moved(1.9, 0.5), paint: .red) }
        one("palletJack", 4.5, 3.0) { p in palletJack(p.moved(-1.0, 0.3)); palletJack(p.moved(1.2, 0.3), paint: .blue, loaded: true) }
        one("scissorLift", 4.0, 3.5) { p in scissorLift(p.moved(0, 0.4)) }
        one("accessStand", 4.0, 3.8) { p in accessStand(p.moved(0, 0.4)) }
        one("carLift", 5.0, 5.4) { p in carLift(p.moved(0, 0.3)) }
        one("lightPlane", 12.5, 9.0) { p in lightPlane(p.moved(0, 0.4)) }
        // Benches, walls, cabinets.
        one("workbench", 9.0, 3.2) { p in
            workbench(p.moved(-3.0, 0.3), width: 2.0)
            workbench(p.moved(0.5, 0.3), width: 1.2, vise: false, pegboard: false)
            workbench(p.moved(3.4, 0.3), width: 2.6)
        }
        one("workbenchIsland", 4.0, 3.0) { p in workbench(p.moved(0, 1.5), width: 2.4, island: true) }
        one("toolWall", 5.0, 1.5) { p in toolWall(p.moved(0, 0), width: 3.6) }
        one("toolChest", 6.0, 2.0) { p in toolChest(p.moved(-1.5, 0.3)); toolChest(p.moved(0, 0.3), paint: .navy); toolChest(p.moved(1.5, 0.3), paint: .orange) }
        one("flammableCabinet", 3.5, 2.0) { p in flammableCabinet(p.moved(0, 0.2)) }
        one("binShelf", 7.5, 2.0) { p in binShelf(p.moved(-2.2, 0.2), width: 1.8); binShelf(p.moved(0.6, 0.2), width: 1.2, levels: 4); binShelf(p.moved(2.8, 0.2), width: 1.8, stocked: false) }
        one("partsCage", 5.0, 3.0) { p in partsCage(p.moved(0, 0.3), width: 3.2) }
        one("hopperBin", 3.5, 2.5) { p in hopperBin(p.moved(0, 0.3)) }
        one("cableReel", 3.0, 2.5) { p in cableReel(p.moved(0, 0.3)) }
        // Drums, gas, tyres.
        one("drums", 8.5, 3.5) { p in
            drum(p.moved(-3.4, 0.3), paint: .blue); drum(p.moved(-2.4, 0.3), paint: .red); drum(p.moved(-1.4, 0.3), paint: .green)
            drumGroup(p.moved(1.6, 0.3), cols: 3, rows: 2)
        }
        one("gasCylinders", 5.0, 2.0) { p in gasCylinders(p.moved(-1.4, 0.2), count: 3); gasCylinders(p.moved(1.4, 0.2), count: 4) }
        one("tireStack", 5.0, 2.0) { p in tireStack(p.moved(-1.4, 0.3), height: 4, stacks: 2); tireStack(p.moved(1.4, 0.3), height: 6, stacks: 1) }
        // Machines.
        one("lathe", 3.5, 2.5) { p in lathe(p.moved(0, 0.3)) }
        one("cncMachine", 4.5, 3.0) { p in cncMachine(p.moved(0, 0.3)) }
        one("drillPress", 3.0, 2.0) { p in drillPress(p.moved(-0.6, 0.3)); drillPress(p.moved(0.8, 0.3), paint: .green) }
        one("shopPress", 3.5, 2.0) { p in shopPress(p.moved(0, 0.3)) }
        one("compressor", 3.0, 2.0) { p in compressor(p.moved(0, 0.3)) }
        one("scanned extras", 4.0, 2.0) { p in toolCart(p.moved(-1.2, 0.3)); handTruck(p.moved(0.4, 0.3)); portableGenerator(p.moved(1.4, 0.3)) }
        one("weldingStation", 5.0, 3.0) { p in weldingStation(p.moved(0, 0.3)) }
        one("conveyor", 7.0, 2.5) { p in conveyor(p.moved(0, 0.3), length: 5.0) }
        one("engineStand", 3.5, 2.5) { p in engineStand(p.moved(-0.8, 0.3)); groundPowerUnit(p.moved(1.0, 0.3)) }
        // Floor and wall.
        one("guardRailMarking", 7.0, 4.5) { p in
            guardRail(p.moved(0, 3.2), length: 5.0)
            floorMarking(p.moved(-2.2, 0.2), width: 2.4, depth: 2.0)
            floorMarking(p.moved(1.5, 0.2), width: 2.4, depth: 2.0, hazard: true)
        }
        one("rollerDoor", 6.5, 2.5) { p in rollerDoor(p.moved(0, 0), width: 3.6) }
        one("safetyStation", 3.0, 1.5) { p in safetyStation(p.moved(0, 0)) }
        one("overhead", 9.0, 3.5) { p in
            hangingLamp(p.moved(-3, 1.5), ceiling: 3.2); hangingLamp(p.moved(0, 1.5), ceiling: 3.2); hangingLamp(p.moved(3, 1.5), ceiling: 3.2)
            ductRun(p.moved(0, 0), length: 7.0, y: 2.7)
        }
        // Room furnishers at two sizes.
        let ctx = g.context
        func roomShot(_ name: String, _ w: Float, _ d: Float, _ h: Float, _ f: (DecorRoom, DecorContext) -> Void) {
            let r = g.room(name, width: w, depth: d, height: h)
            let n0 = ctx.boxesAdded, p0 = ctx.propsAdded
            f(r, ctx)
            print("industrial \(name): \(ctx.boxesAdded - n0) boxes, \(ctx.propsAdded - p0) props")
        }
        roomShot("stockroomSmall", 3.5, 3.5, 3.2, furnishStockroom)
        roomShot("stockroomLarge", 9.0, 6.0, 3.6, furnishStockroom)
        roomShot("warehouseSmall", 9.0, 6.0, 5.0, furnishWarehouse)
        roomShot("warehouseLarge", 38.0, 24.0, 6.5, furnishWarehouse)
        roomShot("workshopSmall", 6.5, 5.0, 3.6, furnishWorkshop)
        roomShot("workshopLarge", 24.0, 14.0, 5.0, furnishWorkshop)
        roomShot("workshopPortrait", 7.0, 13.0, 4.0, furnishWorkshop)
        roomShot("loadingBaySmall", 10.0, 7.5, 4.5, furnishLoadingBay)
        roomShot("loadingBayLarge", 32.0, 18.0, 6.0, furnishLoadingBay)
        roomShot("hangarSmall", 14.0, 9.0, 5.5, furnishHangar)
        roomShot("hangarLarge", 34.0, 24.0, 8.0, furnishHangar)
        roomShot("garageSmall", 7.0, 5.5, 3.6, furnishGarage)
        roomShot("garageLarge", 18.0, 11.0, 4.5, furnishGarage)
    }

    // MARK: surfaces

    /// A material and a tint.
    struct Surf {
        let mat: CityMat
        let tint: UInt8
        init(_ mat: CityMat, _ tint: UInt8 = 0) { self.mat = mat; self.tint = tint }
    }

    /// Paint colours for machines, frames, cabinets and vehicles.
    enum Paint: CaseIterable {
        case yellow, orange, blue, navy, red, green, grey, black, white, steel

        var surf: Surf {
            switch self {
            case .yellow: return Surf(.linen, CityTint.siding(1))
            case .orange: return Surf(.linen, CityTint.burntOrange)
            case .blue: return Surf(.linen, 54)
            case .navy: return Surf(.linen, 48)
            case .red: return Surf(.wagon, 0)
            case .green: return Surf(.linen, 49)
            case .grey: return Surf(.linen, CityTint.wall(6))
            case .black: return Surf(.linen, CityTint.tar)
            case .white: return Surf(.linen, CityTint.lightConcrete)
            case .steel: return Surf(.steel, 0)
            }
        }
    }

    /// What sits on a pallet.
    enum Load: CaseIterable { case cartons, wrapped, sacks, bricks, crates, drums, steel, lumber }

    fileprivate static let wood = Surf(.wood, 0)
    fileprivate static let darkWood = Surf(.wood, CityTint.darkConcrete)
    fileprivate static let rubber = Surf(.linen, CityTint.tar)
    fileprivate static let steel = Surf(.steel, 0)
    fileprivate static let plate = Surf(.metal, 0)
    fileprivate static let glass = Surf(.linen, 52)
    fileprivate static let cardboardTints: [UInt8] = [CityTint.wall(1), CityTint.wall(2), CityTint.wall(7), CityTint.siding(6)]
    fileprivate static var cardboard: Surf { Surf(.linen, CityTint.wall(2)) }
    fileprivate static let drumPaints: [Paint] = [.blue, .red, .green, .black, .grey, .navy, .orange]

    // MARK: helpers

    /// A deterministic rng from where a piece stands.
    fileprivate static func seed(_ p: Placer, _ salt: UInt64 = 0) -> SplitMix {
        let w = p.world(0, 0)
        let a = UInt64(bitPattern: Int64((w.x * 8).rounded())), b = UInt64(bitPattern: Int64((w.z * 8).rounded()))
        let h1 = a &* 0x9E37_79B9_7F4A_7C15
        let h2 = (b &+ salt) &* 0xC2B2_AE3D_27D4_EB4F
        return SplitMix(h1 ^ h2 ^ 0x1D)
    }

    /// Whether a footprint is inside the room or roof the placer stands in (for things that don't reserve: paint, ceiling gear).
    fileprivate static func inside(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float) -> Bool {
        guard let a = p.area as? RoomArea else { return true }
        let r = p.rect(u0, u1, v0, v1), b = a.bounds
        return r.x0 >= b.x0 - 0.001 && r.x1 <= b.x1 + 0.001 && r.z0 >= b.z0 - 0.001 && r.z1 <= b.z1 + 0.001
    }

    /// Boxes in the city so far, to count a piece in the showcase.
    fileprivate static func boxCount(_ p: Placer) -> Int { p.b.city.boxes.count }

    // MARK: pallets and loads

    /// A pallet 1.2 (u) x 1.0 (v), top at `y + 0.14`, centred on (cu, cv).
    fileprivate static func pallet(_ p: Placer, _ cu: Float, _ cv: Float, y: Float = 0) {
        let u0 = cu - 0.6, u1 = cu + 0.6, v0 = cv - 0.5
        p.dressed(Dressing("dr_pallet", cu, cv, y: y)) {
            p.k(u0, u1, v0, v0 + 1.0, y + 0.1, y + 0.14, wood)
            p.k(u0, u1, v0, v0 + 0.09, y, y + 0.1, darkWood)
            p.k(u0, u1, v0 + 0.455, v0 + 0.545, y, y + 0.1, darkWood)
            p.k(u0, u1, v0 + 0.91, v0 + 1.0, y, y + 0.1, darkWood)
        }
    }

    /// A load of `kind` on a pallet whose top is at `y`, centred on (cu, cv), `h` high. Footprint 1.1 x 0.9.
    fileprivate static func loadOn(_ p: Placer, _ kind: Load, cu: Float, cv: Float, y: Float, h: Float, rng: inout SplitMix) {
        let u0 = cu - 0.55, u1 = cu + 0.55, v0 = cv - 0.45, v1 = cv + 0.45
        switch kind {
        case .cartons:
            let t1 = cardboardTints[rng.int(4)], t2 = cardboardTints[rng.int(4)]
            let h1 = h * 0.62
            p.dressed(Dressing("dr_cartons", cu, cv, y: y, turn: p.moved(cu, cv, y: y).look() < 0.5 ? 2 : 0, scale: float3(1, h1, 1))) {
                p.k(u0, u1, v0, v1, y, y + h1, Surf(.linen, t1))
            }
            if h - h1 > 0.15 && rng.chance(0.6) {
                let ins = rng.range(0.0, 0.12)
                let w = (u1 - u0 - ins * 1.5) / 1.1
                p.dressed(Dressing("dr_cartons", cu + ins * 0.25, cv - 0.01, y: y + h1, scale: float3(w, h - h1, 0.91))) {
                    p.k(u0 + ins, u1 - ins * 0.5, v0 + 0.03, v1 - 0.05, y + h1, y + h, Surf(.linen, t2))
                }
            }
        case .wrapped:
            p.k(u0, u1, v0, v1, y, y + h, Surf(.linen, CityTint.lightConcrete))
            if rng.chance(0.6) {
                let band = [Paint.blue, .red, .green, .orange][rng.int(4)].surf
                p.k(u0 - 0.01, u1 + 0.01, v0 - 0.01, v1 + 0.01, y + h * 0.45, y + h * 0.45 + 0.1, band)
            }
        case .sacks:
            let layers = max(2, min(7, Int(h / 0.17)))
            for i in 0..<layers {
                let sh: Float = i % 2 == 0 ? 0 : 0.05
                p.dressed(Dressing("dr_bags", cu, cv, y: y + Float(i) * 0.17, turn: i % 2 * 2, scale: float3(0.97 - sh, 0.94, 1.38 - sh * 2))) {
                    p.k(u0 + sh, u1 - sh, v0 + sh, v1 - sh, y + Float(i) * 0.17, y + Float(i + 1) * 0.17 - 0.01, Surf(.linen, i % 3 == 0 ? CityTint.sand : CityTint.lightConcrete))
                }
            }
        case .bricks:
            p.k(u0 + 0.05, u1 - 0.05, v0 + 0.05, v1 - 0.05, y, y + min(h, 1.0), Surf(.brick, 0))
            p.k(u0 + 0.04, u1 - 0.04, v0 + 0.04, v1 - 0.04, y + 0.25, y + 0.27, Surf(.linen, CityTint.tar))
        case .crates:
            let hh = min(h, 1.0)
            p.dressed([Dressing("dr_crate_c", (u0 + cu - 0.02) * 0.5, cv, y: y, turn: 2, scale: float3(0.53, hh * 0.9, 0.9)),
                       Dressing("dr_crate_a", (cu + 0.02 + u1) * 0.5, cv, y: y, scale: float3(0.53, hh, 0.9))]) {
                p.k(u0, cu - 0.02, v0, v1, y, y + hh * 0.9, wood)
                p.k(cu + 0.02, u1, v0, v1, y, y + hh, Surf(.wood, CityTint.lightConcrete))
                p.k(u0 + 0.03, cu - 0.05, v0 + 0.03, v1 - 0.03, y + hh * 0.9, y + hh * 0.9 + 0.04, darkWood)
            }
        case .drums:
            for (i, off) in [(-0.29, -0.23), (0.29, -0.23), (-0.29, 0.23), (0.29, 0.23)].enumerated() {
                let paint = drumPaints[(i + rng.int(7)) % 7].surf
                p.dressed(Dressing(i % 3 == 0 ? "Barrel_01" : "barrel_03", cu + Float(off.0), cv + Float(off.1), y: y,
                                   scale: i % 3 == 0 ? float3(1, 1, 1) : float3(0.89, 0.95, 0.89), yaw: Float(i) * 1.9)) {
                    p.k(cu + Float(off.0) - 0.285, cu + Float(off.0) + 0.285, cv + Float(off.1) - 0.285, cv + Float(off.1) + 0.285, y, y + 0.88, paint, shape: .cylinder)
                    p.k(cu + Float(off.0) - 0.295, cu + Float(off.0) + 0.295, cv + Float(off.1) - 0.295, cv + Float(off.1) + 0.295, y + 0.83, y + 0.88, steel, shape: .cylinder)
                }
            }
        case .steel:
            p.k(u0, u1, v0 + 0.1, v1 - 0.1, y, y + min(h, 0.8), Surf(.iron, 0))
            p.k(u0 - 0.01, u0 + 0.03, v0 + 0.09, v1 - 0.09, y + 0.2, y + min(h, 0.8) - 0.1, Paint.yellow.surf)
        case .lumber:
            let tall = min(h, 0.9) / 0.98
            p.dressed(Dressing("dr_lumber", cu, cv, y: y - 0.16 * tall, scale: float3(0.52, tall, 0.97))) {
                p.k(u0 - 0.05, u1 + 0.05, v0, v1, y, y + min(h, 0.9), Surf(.wood, CityTint.lightConcrete))
                p.k(u0 - 0.06, u1 + 0.06, v0 + 0.2, v0 + 0.25, y, y + min(h, 0.9), Surf(.linen, CityTint.tar))
            }
        }
    }

    // MARK: racking

    /// A pallet rack: bays of 2.7 m between blue uprights and orange beams, `levels` levels of pallet positions (the lowest on the
    /// floor), each bay with two pallets of cartons, wrap and sacks. Back at v = 0 (against a wall), 1.1 m deep. With `doubleSided`
    /// it is an island with its back at v = 0 and a rack facing each way: footprint v -1.1...1.1.
    @discardableResult
    static func palletRack(_ p: Placer, bays: Int = 2, levels: Int = 3, loaded: Bool = true, doubleSided: Bool = false,
                           frame: Paint = .blue, beams: Paint = .orange) -> Bool {
        let nb = max(1, min(bays, 6)), nl = max(1, min(levels, 4))
        let hw = Float(nb) * 2.7 * 0.5
        guard p.reserve(-hw, hw, doubleSided ? -1.1 : 0, 1.1) else { return false }
        rackSide(p, nb, nl, loaded, frame, beams, 0)
        if doubleSided { rackSide(p.turned(2), nb, nl, loaded, frame, beams, 1) }
        return true
    }

    private static func rackSide(_ p: Placer, _ nb: Int, _ nl: Int, _ loaded: Bool, _ frame: Paint, _ beam: Paint, _ salt: UInt64) {
        var rng = seed(p, salt)
        let fs = frame.surf, bs = beam.surf
        let bw: Float = 2.7, d: Float = 1.1, pitch: Float = 1.45
        let hw = Float(nb) * bw * 0.5
        let top = Float(nl) * pitch + 0.1
        func fu(_ i: Int) -> Float { min(max(-hw + Float(i) * bw, -hw + 0.05), hw - 0.05) }
        for i in 0...nb {
            let u = fu(i)
            p.k(u - 0.05, u + 0.05, 0.05, 0.14, 0, top, fs)
            p.k(u - 0.05, u + 0.05, d - 0.14, d - 0.05, 0, top, fs)
        }
        for k in 0..<nl {
            let base = k == 0 ? 0 : Float(k) * pitch
            for i in 0..<nb {
                let u0 = fu(i) + 0.05, u1 = fu(i + 1) - 0.05
                if k > 0 {
                    p.k(u0, u1, 0.06, 0.12, base - 0.14, base, bs)
                    p.k(u0, u1, d - 0.12, d - 0.06, base - 0.14, base, bs)
                }
                guard loaded, !rng.chance(0.12) else { continue }
                let mid = (u0 + u1) * 0.5
                p.k(u0 + 0.06, u1 - 0.06, 0.1, d - 0.1, base, base + 0.14, wood)
                let h = rng.range(0.55, 1.08)
                let kinds: [Load] = [.cartons, .cartons, .wrapped, .sacks, .crates]
                loadOn(p, kinds[rng.int(5)], cu: (u0 + mid) * 0.5 - 0.02, cv: d * 0.5, y: base + 0.14, h: h, rng: &rng)
                if rng.chance(0.8) {
                    loadOn(p, kinds[rng.int(5)], cu: (mid + u1) * 0.5 + 0.02, cv: d * 0.5, y: base + 0.14, h: rng.range(0.55, 1.08), rng: &rng)
                }
            }
        }
    }

    /// A cantilever rack for long stock: upright columns at the back (3 m apart), three levels of arms reaching 1.2 m, `load` of
    /// pipes or lumber. Back at v = 0, 1.3 m deep, 2.6 m high, `bays` of 3 m.
    @discardableResult
    static func cantileverRack(_ p: Placer, bays: Int = 2, lumber: Bool = false) -> Bool {
        let nb = max(1, min(bays, 4)), hw = Float(nb) * 1.5
        guard p.reserve(-hw, hw, 0, 1.3) else { return false }
        var rng = seed(p)
        let col = Paint.orange.surf
        func cu(_ i: Int) -> Float { min(max(-hw + Float(i) * 3.0, -hw + 0.07), hw - 0.07) }
        for i in 0...nb {
            let u = cu(i)
            p.k(u - 0.07, u + 0.07, 0.0, 0.14, 0, 2.6, col)
            p.k(u - 0.06, u + 0.06, 0.14, 1.3, 0, 0.09, col)
            for y: Float in [0.45, 1.15, 1.85] { p.k(u - 0.04, u + 0.04, 0.14, 1.25, y, y + 0.08, col) }
        }
        for i in 0..<nb {
            let u0 = cu(i) + 0.1, u1 = cu(i + 1) - 0.1
            for (n, y) in ([0.53, 1.23, 1.93] as [Float]).enumerated() where !rng.chance(0.1) {
                if lumber {
                    p.k(u0, u1, 0.2, 1.2, y, y + 0.3 + rng.range(0, 0.1), Surf(.wood, n % 2 == 0 ? CityTint.lightConcrete : 0))
                } else {
                    let c = [Paint.steel, .grey, .blue, .red][rng.int(4)].surf
                    p.k(u0, u1, 0.2, 1.2, y, y + 0.22 + rng.range(0, 0.12), c)
                    p.k(u0 + 0.3, u0 + 0.36, 0.19, 1.21, y, y + 0.2, Paint.yellow.surf)
                }
            }
        }
        return true
    }

    /// A pallet with a load. Footprint 1.2 x 1.0 (v 0...1.0), `height` of the load 0.4...1.6 above the pallet.
    @discardableResult
    static func palletLoad(_ p: Placer, kind: Load = .cartons, height: Float = 1.1) -> Bool {
        guard p.reserve(-0.6, 0.6, 0, 1.0) else { return false }
        var rng = seed(p)
        pallet(p, 0, 0.5)
        loadOn(p, kind, cu: 0, cv: 0.5, y: 0.14, h: max(0.4, min(height, 1.6)), rng: &rng)
        return true
    }

    /// A stack of empty pallets, `count` high (about 14 cm each). Footprint 1.2 x 1.0.
    @discardableResult
    static func palletStack(_ p: Placer, count: Int = 8) -> Bool {
        guard p.reserve(-0.6, 0.6, 0, 1.0) else { return false }
        var rng = seed(p)
        let n = max(2, min(count, 14))
        for i in 0..<n {
            let y = Float(i) * 0.14, sh = rng.range(-0.025, 0.025), sv = rng.range(-0.02, 0.02)
            p.k(-0.6 + sh, 0.6 + sh, 0 + sv, 1.0 + sv, y + 0.1, y + 0.14, wood)
            p.k(-0.6 + sh, 0.6 + sh, 0.0 + sv, 1.0 + sv, y + 0.02, y + 0.1, darkWood)
        }
        return true
    }

    // MARK: vehicles

    /// A counterbalance forklift, nose (forks) toward +v, counterweight at v = 0. 1.2 m wide, 3.6 m long with forks, 2.15 m to the
    /// overhead guard, mast 2.2 m. `fork` is the height of the forks; `loaded` puts a pallet load on them.
    @discardableResult
    static func forklift(_ p: Placer, paint: Paint = .yellow, fork: Float = 0.08, loaded: Bool = false) -> Bool {
        guard p.reserve(-0.66, 0.66, 0, 3.6) else { return false }
        // The scanned forklift (forks toward +v); a loaded one keeps the boxes, which carry the load.
        if !loaded, p.model("forklift", -0.66, 0.66, 0, 3.6, height: 2.3, grow: 1.05, centred: true, collideTop: 2.1) { return true }
        let c = paint.surf, dk = rubber, st = steel
        let lift = max(0.04, min(fork, 1.5))
        for sgn: Float in [-1, 1] {
            let a: Float = sgn < 0 ? -0.6 : 0.34, b: Float = sgn < 0 ? -0.34 : 0.6
            p.k(a, b, 1.6, 2.25, 0, 0.62, dk)
            p.k(sgn * 0.32 - 0.1 + (sgn > 0 ? 0.02 : -0.02), sgn * 0.32 + 0.1 + (sgn > 0 ? 0.02 : -0.02), 0.18, 0.66, 0, 0.46, dk)
        }
        p.k(-0.52, 0.52, 0.15, 2.3, 0.28, 0.66, c)
        p.k(-0.58, 0.58, 0, 0.85, 0.22, 1.0, c)
        p.k(-0.3, 0.3, -0.0, 0.03, 0.55, 0.7, Paint.red.surf, solid: false)
        p.k(-0.42, 0.42, 0.85, 1.4, 0.66, 0.82, c)
        p.k(-0.28, 0.28, 0.9, 1.32, 0.82, 0.92, dk)
        p.k(-0.27, 0.27, 0.88, 0.96, 0.92, 1.42, dk)
        p.k(-0.42, 0.42, 1.9, 2.3, 0.66, 1.05, c)
        p.k(-0.03, 0.03, 1.6, 1.7, 0.66, 1.22, dk)
        p.k(-0.17, 0.17, 1.5, 1.75, 1.2, 1.24, dk)
        for u: Float in [-0.5, 0.5] {
            p.k(u - 0.025, u + 0.025, 0.82, 0.88, 0.8, 2.1, dk)
            p.k(u - 0.025, u + 0.025, 1.95, 2.0, 1.05, 2.1, dk)
        }
        p.k(-0.58, 0.58, 0.8, 2.08, 2.1, 2.15, dk)
        p.k(-0.05, 0.05, 1.4, 1.5, 2.15, 2.27, Paint.orange.surf)
        for u: Float in [-0.36, 0.24] { p.k(u, u + 0.12, 2.3, 2.42, 0.1, 2.2, st) }
        p.k(-0.36, 0.36, 2.3, 2.42, 1.0, 1.06, st)
        p.k(-0.36, 0.36, 2.3, 2.42, 2.1, 2.16, st)
        p.k(-0.5, 0.5, 2.42, 2.48, lift + 0.02, lift + 0.95, st)
        for u: Float in [-0.38, 0.24] { p.k(u, u + 0.14, 2.48, 3.55, lift, lift + 0.05, st) }
        if loaded { var rng = seed(p); pallet(p, 0, 3.0, y: lift + 0.05); loadOn(p, .cartons, cu: 0, cv: 3.0, y: lift + 0.19, h: 1.0, rng: &rng) }
        return true
    }

    /// A hand pallet truck, forks toward +v, handle at the back. 0.55 wide, 1.7 long, handle 1.2 m.
    @discardableResult
    static func palletJack(_ p: Placer, paint: Paint = .red, loaded: Bool = false) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 1.7) else { return false }
        let c = paint.surf
        for u: Float in [-0.275, 0.115] { p.k(u, u + 0.16, 0.5, 1.7, 0, 0.085, steel) }
        p.k(-0.25, 0.25, 0.3, 0.6, 0.06, 0.3, c)
        p.k(-0.025, 0.025, 0.2, 0.26, 0.3, 1.1, rubber)
        p.k(-0.16, 0.16, 0.15, 0.3, 1.08, 1.14, rubber)
        p.k(-0.22, 0.22, 0.45, 0.55, 0, 0.1, rubber)
        if loaded { var rng = seed(p); pallet(p, 0, 1.0, y: 0.09); loadOn(p, .cartons, cu: 0, cv: 1.0, y: 0.23, h: 0.8, rng: &rng) }
        return true
    }

    /// A mobile scissor lift with its platform at `raised` (0.8...2.6 m, default 2.2). Chassis 1.2 x 2.4, rails 1.1 m above the deck.
    /// The deck can be mantled onto from the ground.
    @discardableResult
    static func scissorLift(_ p: Placer, paint: Paint = .orange, raised: Float = 2.2) -> Bool {
        guard p.reserve(-0.66, 0.66, 0, 2.5) else { return false }
        let c = paint.surf, dk = rubber
        let r = max(0.8, min(raised, 2.6))
        for u: Float in [-0.6, 0.5] { for v: Float in [0.2, 1.75] { p.k(u, u + 0.12, v, v + 0.5, 0, 0.36, dk) } }
        p.k(-0.55, 0.55, 0.1, 2.35, 0.2, 0.62, c)
        p.k(-0.2, 0.2, 0.12, 0.4, 0.62, 0.95, Paint.grey.surf)
        let y0: Float = 0.62, mid = (y0 + r) * 0.5
        for u: Float in [-0.45, 0.45] {
            for (a, b) in [(y0, mid), (mid, r)] {
                p.beam(float3(u, a, 0.5), float3(u, b, 2.0), radius: 0.035, .steel)
                p.beam(float3(u, a, 2.0), float3(u, b, 0.5), radius: 0.035, .steel)
            }
        }
        p.k(-0.62, 0.62, 0, 2.5, r, r + 0.1, plate)
        let h = r + 0.1
        for u: Float in [-0.6, 0.6] {
            for v: Float in [0.03, 1.25, 2.47] { p.k(u - 0.025, u + 0.025, v - 0.025, v + 0.025, h, h + 1.1, c) }
            p.k(u - 0.02, u + 0.02, 0.0, 2.5, h + 1.04, h + 1.1, c)
            p.k(u - 0.02, u + 0.02, 0.0, 2.5, h + 0.5, h + 0.55, c)
            p.k(u - 0.03, u + 0.03, 0.0, 2.5, h, h + 0.15, c)
        }
        p.k(-0.62, 0.62, 2.45, 2.5, h + 1.04, h + 1.1, c)
        p.k(-0.62, 0.62, 2.45, 2.5, h + 0.5, h + 0.55, c)
        return true
    }

    /// A rolling access stand for aircraft and machines: a 1.1 m platform 1.62 m up at the back (v 0...1.1), rails round it, and
    /// five solid steps down the front (v 1.1...2.9) that can be walked up. 1.1 wide, 2.9 long.
    @discardableResult
    static func accessStand(_ p: Placer, paint: Paint = .yellow) -> Bool {
        guard p.reserve(-0.62, 0.62, 0, 2.9) else { return false }
        let c = paint.surf
        for u: Float in [-0.5, 0.5] { for v: Float in [0.08, 1.02] { p.k(u - 0.04, u + 0.04, v - 0.04, v + 0.04, 0.1, 1.55, c) } }
        p.k(-0.55, 0.55, 0, 1.1, 1.55, 1.62, plate)
        for i in 0..<5 {
            let top = 1.62 - 0.27 * Float(i + 1)
            p.k(-0.5, 0.5, 1.1 + 0.32 * Float(i), 1.1 + 0.32 * Float(i + 1), 0, top, plate)
        }
        for u: Float in [-0.52, 0.52] {
            p.k(u - 0.02, u + 0.02, 0.03, 1.1, 2.62, 2.7, c)
            p.k(u - 0.02, u + 0.02, 0.03, 1.1, 2.12, 2.17, c)
            for v: Float in [0.05, 1.07] { p.k(u - 0.025, u + 0.025, v - 0.025, v + 0.025, 1.62, 2.7, c) }
            p.beam(float3(u, 2.7, 1.07), float3(u, 1.55, 2.7), radius: 0.025, CityMat.steel)
        }
        p.k(-0.52, 0.52, 0.03, 0.08, 2.62, 2.7, c)
        p.k(-0.52, 0.52, 0.03, 0.08, 2.12, 2.17, c)
        for u: Float in [-0.55, 0.45] { for v: Float in [0.1, 1.0] { p.k(u, u + 0.1, v - 0.05, v + 0.05, 0, 0.12, rubber) } }
        return true
    }

    /// A two-post car lift with its service bay: posts 3.2 m apart (u = ±1.6), arms at 15 cm, floor plates, a yellow bay outline
    /// and a clear 3.2 x 4.4 m bay for a car (put one there with the vehicles kit). Footprint u ±1.9, v 0...4.8, posts 2.8 m high.
    @discardableResult
    static func carLift(_ p: Placer, paint: Paint = .grey) -> Bool {
        guard p.reserve(-1.9, 1.9, 0, 4.8) else { return false }
        let c = paint.surf
        for u: Float in [-1, 1] {
            let uc = u * 1.6
            p.k(uc - 0.2, uc + 0.2, 1.9, 2.3, 0, 2.8, c)
            p.k(uc - 0.22, uc + 0.22, 1.88, 2.32, 0.0, 0.05, steel)
            p.k(uc - 0.18, uc + 0.18, 2.3, 2.4, 1.0, 1.7, rubber)
            let a: Float = u < 0 ? uc + 0.2 : uc - 1.3
            p.k(a, a + 1.1, 1.97, 2.07, 0.12, 0.2, steel)
            p.k(a, a + 1.1, 2.13, 2.23, 0.12, 0.2, steel)
            p.k(uc - 0.08 + (u < 0 ? 0.9 : -0.9), uc + 0.08 + (u < 0 ? 0.9 : -0.9), 2.0, 2.2, 0.2, 0.28, rubber)
        }
        p.k(-1.1, 1.1, 2.1, 2.15, 0.022, 0.03, steel, solid: false)
        p.k(-1.9, -1.85, 0.0, 4.8, 0.022, 0.03, Paint.yellow.surf, solid: false)
        p.k(1.85, 1.9, 0.0, 4.8, 0.022, 0.03, Paint.yellow.surf, solid: false)
        return true
    }

    /// A small high-wing aeroplane: tail at v = 0, nose at v = 7.6, wings 10.4 m across at 2.05 m, tail fin 3 m. The fuselage is
    /// tall cover, the wing a roof to fight under. Footprint u ±5.3, v 0...8.2.
    @discardableResult
    static func lightPlane(_ p: Placer, stripe: Paint = .red) -> Bool {
        guard p.reserve(-5.3, 5.3, 0, 8.2) else { return false }
        let w = Paint.white.surf, s = stripe.surf, dk = rubber
        p.k(-0.55, 0.55, 2.4, 5.4, 0.85, 2.0, w)
        for u: Float in [-0.56, 0.55] { p.k(u, u + 0.01, 3.0, 4.9, 1.35, 1.85, glass) }
        p.k(-0.56, 0.56, 2.4, 5.4, 1.1, 1.22, s)
        p.k(-0.3, 0.3, 0.3, 2.4, 1.25, 1.85, w)
        p.k(-0.4, 0.4, 5.4, 6.5, 0.9, 1.75, w)
        p.k(-0.41, 0.41, 5.4, 6.5, 1.1, 1.22, s)
        p.k(-0.3, 0.3, 6.5, 6.56, 1.0, 1.55, dk)
        p.k(-0.12, 0.12, 6.56, 6.78, 1.2, 1.4, steel)
        p.k(-0.06, 0.06, 6.78, 6.85, 0.45, 2.05, dk, solid: false)
        p.k(-5.2, 5.2, 3.0, 4.5, 2.05, 2.16, w)
        p.k(-5.2, -4.6, 3.0, 4.5, 2.05, 2.16, s)
        p.k(4.6, 5.2, 3.0, 4.5, 2.05, 2.16, s)
        p.k(-0.05, 0.05, 0.1, 1.2, 1.8, 3.05, w)
        p.k(-0.06, 0.06, 0.1, 0.5, 2.4, 3.05, s)
        p.k(-1.7, 1.7, 0.2, 1.2, 1.45, 1.52, w)
        for u: Float in [-1, 1] {
            p.beam(float3(u * 0.5, 0.95, 3.75), float3(u * 2.9, 2.05, 3.75), radius: 0.035, .steel)
            p.k(u * 1.0 - 0.1, u * 1.0 + 0.1, 3.6, 4.3, 0, 0.5, dk)
            p.beam(float3(u * 0.45, 0.9, 3.95), float3(u * 1.0, 0.4, 3.95), radius: 0.04, .steel)
        }
        p.k(-0.07, 0.07, 6.0, 6.4, 0, 0.4, dk)
        p.beam(float3(0, 0.9, 6.2), float3(0, 0.35, 6.2), radius: 0.04, .steel)
        return true
    }

    // MARK: benches, walls, cabinets

    /// A pegboard of hanging tools, 0.9 m up to 2.1 m, flat on the wall (v 0...0.05). Not solid, does not reserve; `width` along u.
    @discardableResult
    static func toolWall(_ p: Placer, width: Float = 2.4) -> Bool {
        let hw = max(0.6, min(width, 6)) * 0.5
        guard inside(p, -hw, hw, 0, 0.06) else { return false }
        pegboard(p, hw, y0: 1.0, y1: 2.1)
        return true
    }

    fileprivate static func pegboard(_ p: Placer, _ hw: Float, y0: Float, y1: Float) {
        var rng = seed(p, 7)
        p.k(-hw, hw, 0, 0.03, y0, y1, Surf(.linen, CityTint.wall(5)), solid: false)
        let n = max(2, Int(hw * 2 / 0.3))
        let step = hw * 2 / Float(n)
        let rows: [Float] = [y1 - 0.4, y0 + 0.08]
        for (ri, ry) in rows.enumerated() {
            for i in 0..<n where !rng.chance(0.12) {
                let u = -hw + (Float(i) + 0.5) * step
                switch rng.int(5) {
                case 0:
                    p.k(u - 0.015, u + 0.015, 0.03, 0.05, ry, ry + 0.32, steel, solid: false)
                    p.k(u - 0.04, u + 0.04, 0.03, 0.05, ry + 0.28, ry + 0.34, steel, solid: false)
                case 1:
                    p.k(u - 0.015, u + 0.015, 0.03, 0.05, ry, ry + 0.3, wood, solid: false)
                    p.k(u - 0.07, u + 0.07, 0.03, 0.06, ry + 0.26, ry + 0.32, steel, solid: false)
                case 2:
                    p.k(u - 0.03, u + 0.03, 0.03, 0.05, ry, ry + 0.16, Paint.red.surf, solid: false)
                    p.k(u - 0.015, u + 0.015, 0.03, 0.05, ry + 0.16, ry + 0.34, steel, solid: false)
                case 3:
                    p.k(u - 0.1, u + 0.1, 0.03, 0.055, ry + 0.02, ry + 0.3, steel, solid: false)
                    p.k(u - 0.1, u + 0.1, 0.03, 0.06, ry, ry + 0.07, Paint.yellow.surf, solid: false)
                default:
                    p.k(u - 0.08, u + 0.08, 0.03, 0.06, ry + 0.1, ry + 0.26, ri == 0 ? Paint.orange.surf : Paint.black.surf, solid: false)
                }
            }
        }
    }

    /// A heavy workbench: wooden top at 0.9 m on steel legs, a lower shelf, a drawer pedestal, a vise, tools on top and optionally a
    /// pegboard above (needs a wall at v = 0). `width` 1.2...3 m along u, 0.75 deep. With `island` it is 1.2 deep and centred on
    /// v = 0 (footprint v -0.6...0.6), with no pegboard.
    @discardableResult
    static func workbench(_ p: Placer, width: Float = 2.0, vise: Bool = true, pegboard peg: Bool = true, island: Bool = false) -> Bool {
        let hw = max(0.6, min(width, 3)) * 0.5
        let v0: Float = island ? -0.6 : 0, v1: Float = island ? 0.6 : 0.75
        guard p.reserve(-hw, hw, v0, v1) else { return false }
        var rng = seed(p)
        let fr = Paint.navy.surf
        let pedLeft = rng.chance(0.5)
        for u: Float in [-hw + 0.05, hw - 0.05] { for v: Float in [v0 + 0.06, v1 - 0.06] { p.k(u - 0.035, u + 0.035, v - 0.035, v + 0.035, 0, 0.86, fr) } }
        p.k(-hw, hw, v0, v1, 0.86, 0.9, wood)
        p.k(-hw + 0.08, hw - 0.08, v0 + 0.06, v1 - 0.06, 0.18, 0.21, darkWood)
        let pu0 = pedLeft ? -hw + 0.1 : hw - 0.6, pu1 = pedLeft ? -hw + 0.6 : hw - 0.1
        p.k(pu0, pu1, v0 + 0.04, v1 - 0.04, 0.12, 0.86, Paint.grey.surf)
        for y: Float in [0.3, 0.52, 0.74] { p.k((pu0 + pu1) * 0.5 - 0.1, (pu0 + pu1) * 0.5 + 0.1, v1 - 0.04, v1 - 0.025, y, y + 0.03, steel) }
        if island { for y: Float in [0.3, 0.52, 0.74] { p.k((pu0 + pu1) * 0.5 - 0.1, (pu0 + pu1) * 0.5 + 0.1, v0 + 0.025, v0 + 0.04, y, y + 0.03, steel) } }
        if vise {
            let vu = pedLeft ? hw - 0.35 : -hw + 0.35
            let vf = island ? v1 : 0.75
            p.k(vu - 0.08, vu + 0.08, vf - 0.2, vf + 0.06, 0.9, 1.02, Paint.blue.surf)
            p.k(vu - 0.1, vu + 0.1, vf + 0.06, vf + 0.1, 0.9, 1.04, steel)
            p.k(vu - 0.12, vu + 0.12, vf + 0.1, vf + 0.13, 0.99, 1.01, steel)
        }
        let n = 2 + rng.int(3)
        for _ in 0..<n {
            let u = rng.range(-hw + 0.7, hw - 0.7)
            let w = rng.range(0.15, 0.45), d = rng.range(0.1, 0.3), h = rng.range(0.04, 0.2)
            let v = rng.range(v0 + 0.1, v1 - 0.4)
            let c = [Paint.red, .yellow, .steel, .green, .black][rng.int(5)].surf
            p.k(u - w * 0.5, u + w * 0.5, v, v + d, 0.9, 0.9 + h, c)
        }
        if rng.chance(0.6) { p.k(-0.1, 0.25, v0 + 0.15, v0 + 0.4, 0.2, 0.34, Paint.red.surf) }
        if peg && !island { pegboard(p, hw, y0: 1.2, y1: 2.1) }
        return true
    }

    /// A roll-away tool chest: 0.75 wide, 0.5 deep, 1.0 m high, with drawer pulls and a top box. Chest-high cover.
    @discardableResult
    static func toolChest(_ p: Placer, paint: Paint = .red) -> Bool {
        guard p.reserve(-0.4, 0.4, 0, 0.55) else { return false }
        let c = paint.surf
        p.k(-0.375, 0.375, 0.04, 0.52, 0.1, 0.95, c)
        p.k(-0.39, 0.39, 0.03, 0.54, 0.95, 1.0, steel)
        for y: Float in [0.2, 0.38, 0.56, 0.74] {
            p.k(-0.376, 0.376, 0.52, 0.525, y + 0.15, y + 0.165, rubber)
            p.k(-0.18, 0.18, 0.525, 0.545, y + 0.05, y + 0.08, steel)
        }
        for u: Float in [-0.32, 0.32] { p.k(u - 0.03, u + 0.03, 0.08, 0.14, 0, 0.1, rubber) }
        // A scanned steel tool chest on top of the roll cabinet.
        p.model("metal_tool_chest", -0.39, 0.39, 0.03, 0.54, y: 1.0, minScale: 0.6, solid: false)
        return true
    }

    /// A scanned steel tool cart on castors, 1.28 x 0.75 m, 0.96 m high. Only where the model is there (else false).
    @discardableResult
    static func toolCart(_ p: Placer) -> Bool {
        guard PropCatalog.has("tool_cart"), p.reserve(-0.65, 0.65, 0, 0.78) else { return false }
        return p.model("tool_cart", -0.65, 0.65, 0, 0.78, grow: 1.0)
    }

    /// A scanned hand truck standing on its toe plate, 0.6 x 0.7 m, 1.4 m high. Only where the model is there.
    @discardableResult
    static func handTruck(_ p: Placer) -> Bool {
        guard PropCatalog.has("hand_truck"), p.reserve(-0.32, 0.32, 0, 0.72) else { return false }
        return p.model("hand_truck", -0.32, 0.32, 0, 0.72, grow: 1.0)
    }

    /// A scanned portable generator, 0.82 x 0.56 m, 0.58 m high: knee-high cover. Only where the model is there.
    @discardableResult
    static func portableGenerator(_ p: Placer) -> Bool {
        guard PropCatalog.has("portable_generator"), p.reserve(-0.42, 0.42, 0, 0.6) else { return false }
        return p.model("portable_generator", -0.42, 0.42, 0, 0.6, grow: 1.0)
    }

    /// A yellow flammable-liquids cabinet, 1.1 wide, 0.45 deep, 1.65 m high. Tall cover.
    @discardableResult
    static func flammableCabinet(_ p: Placer) -> Bool {
        guard p.reserve(-0.56, 0.56, 0, 0.47) else { return false }
        p.k(-0.55, 0.55, 0, 0.45, 0, 1.65, Paint.yellow.surf)
        p.k(-0.005, 0.005, 0.45, 0.455, 0.05, 1.6, rubber)
        for u: Float in [-0.06, 0.06] { p.k(u - 0.01, u + 0.01, 0.45, 0.48, 0.8, 1.0, steel) }
        p.k(-0.18, 0.18, 0.45, 0.455, 1.2, 1.45, Paint.red.surf)
        p.k(-0.12, 0.12, 0.455, 0.46, 1.27, 1.38, Paint.white.surf)
        for u: Float in [-0.35, 0.35] { p.k(u - 0.06, u + 0.06, 0.45, 0.455, 0.08, 0.14, rubber) }
        return true
    }

    /// Boltless steel shelving: blue uprights, grey shelves every 0.45 m, plastic bins and boxes on them. 0.5 deep, up to 2.35 m high (5 levels),
    /// `width` 0.9...3 m along u. Tall cover with gaps.
    @discardableResult
    static func binShelf(_ p: Placer, width: Float = 1.8, levels: Int = 5, stocked: Bool = true) -> Bool {
        let hw = max(0.9, min(width, 3)) * 0.5
        guard p.reserve(-hw, hw, 0, 0.5) else { return false }
        var rng = seed(p)
        let nl = max(2, min(levels, 5))
        let top = 0.15 + Float(nl - 1) * 0.45 + 0.4
        let fr = Paint.blue.surf, sh = Surf(.concrete, CityTint.darkConcrete)
        for u: Float in [-hw + 0.03, hw - 0.03] { for v: Float in [0.03, 0.47] { p.k(u - 0.03, u + 0.03, v - 0.03, v + 0.03, 0, top, fr) } }
        let bins: [Surf] = [Paint.blue.surf, Paint.red.surf, Paint.yellow.surf, Paint.green.surf, Paint.grey.surf]
        for k in 0..<nl {
            let y = 0.15 + Float(k) * 0.45
            p.k(-hw, hw, 0, 0.5, y, y + 0.03, sh)
            guard stocked else { continue }
            var u = -hw + 0.08
            while u < hw - 0.25 {
                let w = min(rng.range(0.22, 0.5), hw - 0.06 - u)
                if w < 0.15 { break }
                if rng.chance(0.2) { u += w + 0.1; continue }
                let h = rng.range(0.15, 0.34)
                if rng.chance(0.55) {
                    p.k(u, u + w, 0.06, 0.44, y + 0.03, y + 0.03 + h, bins[rng.int(5)])
                } else {
                    p.k(u, u + w, 0.06, 0.44, y + 0.03, y + 0.03 + h, Surf(.linen, cardboardTints[rng.int(4)]))
                }
                u += w + rng.range(0.02, 0.12)
            }
        }
        p.k(-hw + 0.03, hw - 0.03, 0.01, 0.03, top - 0.05, top, fr)
        return true
    }

    // MARK: drums and gas

    /// A 200 litre steel drum: 0.58 across, 0.88 m high. Footprint 0.6 x 0.6 (v 0...0.6).
    @discardableResult
    static func drum(_ p: Placer, paint: Paint = .blue) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.6) else { return false }
        drumBody(p, 0, 0.3, 0, paint)
        return true
    }

    fileprivate static func drumBody(_ p: Placer, _ cu: Float, _ cv: Float, _ y: Float, _ paint: Paint) {
        p.k(cu - 0.285, cu + 0.285, cv - 0.285, cv + 0.285, y, y + 0.88, paint.surf, shape: .cylinder)
        p.k(cu - 0.295, cu + 0.295, cv - 0.295, cv + 0.295, y + 0.83, y + 0.88, steel, shape: .cylinder)
        p.k(cu - 0.292, cu + 0.292, cv - 0.292, cv + 0.292, y + 0.4, y + 0.43, steel, shape: .cylinder)
    }

    /// `cols` x `rows` drums standing together, mixed colours, on a yellow spill-containment base if `spill` (0.2 m high).
    /// Footprint (cols x 0.62 + 0.1) wide, (rows x 0.62 + 0.1) deep. 1.1 m high with the base.
    @discardableResult
    static func drumGroup(_ p: Placer, cols: Int = 2, rows: Int = 2, spill: Bool = true) -> Bool {
        let nc = max(1, min(cols, 6)), nr = max(1, min(rows, 4))
        let hw = Float(nc) * 0.31 + 0.05, d = Float(nr) * 0.62 + 0.1
        guard p.reserve(-hw, hw, 0, d) else { return false }
        var rng = seed(p)
        let y: Float = spill ? 0.2 : 0
        if spill {
            p.k(-hw, hw, 0, d, 0, 0.2, Paint.yellow.surf)
            p.k(-hw + 0.04, hw - 0.04, 0.04, d - 0.04, 0.2, 0.21, Surf(.steel, CityTint.darkConcrete), solid: false)
        }
        for r in 0..<nr {
            for c in 0..<nc {
                if rng.chance(0.08) { continue }
                drumBody(p, -hw + 0.05 + 0.31 + Float(c) * 0.62, 0.05 + 0.31 + Float(r) * 0.62, y, drumPaints[rng.int(7)])
            }
        }
        return true
    }

    /// Compressed-gas cylinders chained to a rail against the wall: `count` bottles 0.23 across and 1.5 m high in mixed colours.
    @discardableResult
    static func gasCylinders(_ p: Placer, count: Int = 3) -> Bool {
        let n = max(1, min(count, 8)), hw = Float(n) * 0.14 + 0.06
        guard p.reserve(-hw, hw, 0, 0.3) else { return false }
        var rng = seed(p)
        for i in 0..<n {
            let u = -hw + 0.06 + 0.14 + Float(i) * 0.28
            let c = [Paint.green, .blue, .red, .grey, .black][rng.int(5)]
            p.k(u - 0.115, u + 0.115, 0.035, 0.265, 0, 1.28, c.surf, shape: .cylinder)
            p.k(u - 0.07, u + 0.07, 0.08, 0.22, 1.28, 1.4, Paint.grey.surf, shape: .cylinder)
            p.k(u - 0.03, u + 0.03, 0.12, 0.18, 1.4, 1.5, steel)
        }
        p.k(-hw + 0.01, hw - 0.01, 0.268, 0.285, 0.9, 0.93, steel, solid: false)
        for u: Float in [-hw + 0.02, hw - 0.02] { p.k(u - 0.02, u + 0.02, 0, 0.04, 0.0, 1.05, steel, solid: false) }
        return true
    }

    // MARK: machinery

    /// A machine-shop lathe, 1.9 m long (along u), 0.8 deep, 1.3 m high: cabinet legs, bed, headstock with chuck, carriage and
    /// tailstock. Chest-high cover.
    @discardableResult
    static func lathe(_ p: Placer, paint: Paint = .green) -> Bool {
        guard p.reserve(-0.96, 0.96, 0, 0.8) else { return false }
        let c = paint.surf, gy = Paint.grey.surf
        p.k(-0.92, -0.45, 0.06, 0.74, 0, 0.8, gy)
        p.k(0.45, 0.92, 0.06, 0.74, 0, 0.8, gy)
        p.k(-0.45, 0.45, 0.1, 0.7, 0.45, 0.55, steel)
        p.k(-0.95, 0.95, 0.1, 0.65, 0.8, 0.96, steel)
        p.k(-0.95, -0.35, 0.05, 0.7, 0.96, 1.35, c)
        p.k(-0.38, -0.3, 0.26, 0.5, 1.0, 1.26, rubber)
        p.k(-0.9, -0.55, 0.65, 0.72, 1.12, 1.3, Paint.grey.surf)
        p.k(0.55, 0.85, 0.22, 0.5, 0.96, 1.26, c)
        p.k(0.42, 0.55, 0.32, 0.4, 1.12, 1.16, steel)
        p.k(-0.1, 0.3, 0.12, 0.55, 0.96, 1.1, c)
        p.k(-0.04, 0.1, 0.3, 0.45, 1.1, 1.2, steel)
        p.k(-0.1, 0.3, 0.55, 0.72, 0.96, 1.05, steel)
        p.k(-0.3, 0.55, 0.2, 0.26, 1.15, 1.18, steel)
        return true
    }

    /// A CNC machining centre: a grey enclosure 2.4 m wide, 1.7 deep and 2.0 m high with a dark window, a pendant control panel
    /// and a signal beacon on top. Tall cover.
    @discardableResult
    static func cncMachine(_ p: Placer, paint: Paint = .grey) -> Bool {
        guard p.reserve(-1.25, 1.25, 0, 1.9) else { return false }
        let c = paint.surf
        p.k(-1.2, 1.2, 0.0, 1.7, 0.12, 2.0, c)
        p.k(-1.15, 1.15, 0.1, 1.6, 0, 0.12, steel)
        p.k(-0.9, 0.35, 1.7, 1.715, 0.7, 1.75, glass)
        p.k(-0.92, -0.9, 1.7, 1.72, 0.68, 1.77, steel)
        p.k(0.35, 0.37, 1.7, 1.72, 0.68, 1.77, steel)
        p.k(0.55, 1.1, 1.7, 1.725, 0.7, 1.5, Paint.white.surf)
        p.k(0.65, 1.0, 1.725, 1.74, 1.1, 1.4, glass)
        p.k(1.1, 1.3, 1.5, 1.9, 1.15, 1.45, Paint.black.surf)
        p.k(1.18, 1.22, 1.3, 1.5, 1.1, 1.2, steel)
        p.k(-1.1, -0.4, 1.7, 1.78, 0.05, 0.3, steel)
        for (i, bc) in [Paint.green, .yellow, .red].enumerated() { p.k(-1.0, -0.88, 0.1, 0.22, 2.0 + Float(i) * 0.08, 2.0 + Float(i + 1) * 0.08, bc.surf) }
        return true
    }

    /// A floor drill press: cast base, tall column, table, head and motor. 0.5 wide, 0.7 deep, 1.9 m high. Thin cover.
    @discardableResult
    static func drillPress(_ p: Placer, paint: Paint = .blue) -> Bool {
        guard p.reserve(-0.3, 0.3, 0, 0.7) else { return false }
        if p.model("old_drill_press", -0.3, 0.3, 0, 0.7, height: 1.9, grow: 1.6, centred: true) { return true }
        let c = paint.surf
        p.k(-0.26, 0.26, 0.05, 0.62, 0, 0.07, steel)
        p.k(-0.05, 0.05, 0.1, 0.2, 0.07, 1.65, steel)
        p.k(-0.18, 0.18, 0.15, 0.52, 0.86, 0.9, steel)
        p.k(-0.13, 0.13, 0.06, 0.42, 1.48, 1.76, c)
        p.k(-0.1, 0.1, 0.04, 0.22, 1.76, 1.92, c)
        p.k(-0.02, 0.02, 0.36, 0.4, 1.2, 1.48, steel)
        p.k(-0.04, 0.04, 0.34, 0.42, 1.14, 1.2, steel)
        p.k(0.13, 0.3, 0.2, 0.24, 1.55, 1.58, steel)
        return true
    }

    /// A 20 tonne hydraulic shop press: two blue uprights, crosshead, cylinder, bed plate. 1.4 wide, 0.7 deep, 2.1 m high.
    @discardableResult
    static func shopPress(_ p: Placer, paint: Paint = .blue) -> Bool {
        guard p.reserve(-0.72, 0.72, 0, 0.7) else { return false }
        let c = paint.surf
        for u: Float in [-0.65, 0.5] {
            p.k(u, u + 0.15, 0.12, 0.55, 0, 2.0, c)
            p.k(u - 0.04, u + 0.19, 0.04, 0.63, 0, 0.06, c)
        }
        p.k(-0.65, 0.65, 0.12, 0.55, 1.78, 2.05, c)
        p.k(-0.5, 0.5, 0.18, 0.5, 0.78, 0.84, steel)
        p.k(-0.1, 0.1, 0.25, 0.43, 1.2, 1.78, Paint.red.surf, shape: .cylinder)
        p.k(-0.03, 0.03, 0.32, 0.38, 0.84, 1.2, steel)
        p.k(0.22, 0.34, 0.55, 0.6, 1.5, 1.62, Paint.white.surf)
        return true
    }

    /// An upright air compressor: red 80 gallon tank on feet with a pump and motor on top and a pressure gauge. 0.75 wide, 0.7
    /// deep, 1.75 m high.
    @discardableResult
    static func compressor(_ p: Placer, paint: Paint = .red) -> Bool {
        guard p.reserve(-0.4, 0.4, 0, 0.75) else { return false }
        let c = paint.surf
        p.k(-0.32, 0.32, 0.06, 0.69, 0, 0.12, rubber)
        p.k(-0.3, 0.3, 0.07, 0.68, 0.12, 1.3, c, shape: .cylinder)
        p.k(-0.28, 0.28, 0.1, 0.65, 1.3, 1.36, c, shape: .cylinder)
        p.k(-0.22, 0.22, 0.15, 0.6, 1.36, 1.72, Paint.grey.surf)
        p.k(-0.3, -0.2, 0.18, 0.55, 1.4, 1.68, steel)
        p.k(0.05, 0.12, 0.64, 0.7, 0.9, 0.97, Paint.white.surf)
        p.k(-0.04, 0.0, 0.66, 0.72, 0.3, 0.6, steel)
        return true
    }

    /// A welding station: a steel table with a back-rail (1.2 x 0.8, 0.88 m), an orange curtain screen at its left, a red welder
    /// on a cart with a green gas bottle at the right. 2.8 wide, 1.6 deep.
    @discardableResult
    static func weldingStation(_ p: Placer) -> Bool {
        guard p.reserve(-1.4, 1.4, 0, 1.6) else { return false }
        for u: Float in [-0.57, 0.57] { for v: Float in [0.43, 1.17] { p.k(u - 0.03, u + 0.03, v - 0.03, v + 0.03, 0, 0.82, steel) } }
        p.k(-0.65, 0.65, 0.35, 1.25, 0.82, 0.9, Surf(.iron, 0))
        p.k(-0.55, 0.55, 0.4, 1.2, 0.25, 0.28, steel)
        for u: Float in [-0.35, -0.05, 0.25] { p.k(u, u + 0.04, 0.37, 1.23, 0.9, 0.92, rubber, solid: false) }
        p.k(-0.4, -0.1, 0.5, 0.75, 0.9, 1.0, rubber)
        p.k(0.15, 0.4, 0.55, 0.75, 0.9, 0.96, Paint.red.surf)
        // The welder and its gas bottle: the scanned welding cart, or boxes.
        if !p.model("portable_welding_cart", 0.75, 1.38, 0.3, 1.25, turn: 3, height: 1.6, grow: 1.05, minScale: 0.6, collideTop: 1.25) {
            p.k(0.8, 1.3, 0.3, 0.9, 0.12, 0.2, steel)
            p.k(0.85, 1.25, 0.35, 0.85, 0.2, 0.7, Paint.red.surf)
            p.k(0.95, 1.1, 0.85, 0.9, 0.5, 0.6, Paint.black.surf)
            p.k(0.82, 0.86, 0.3, 0.34, 0.0, 0.12, rubber)
            p.k(1.02, 1.28, 0.95, 1.2, 0, 1.25, Paint.green.surf, shape: .cylinder)
            p.k(1.12, 1.18, 1.03, 1.12, 1.25, 1.35, steel)
        }
        for v: Float in [0.15, 1.5] { p.k(-1.35, -1.3, v - 0.03, v + 0.03, 0, 1.95, steel) }
        p.k(-1.34, -1.31, 0.15, 1.5, 0.2, 1.9, Paint.orange.surf, solid: false)
        return true
    }

    /// A belt conveyor 0.7 wide, running along u: black belt at 0.8 m between steel rails on legs, with a few cartons. `length`
    /// 1.5...8 m. Footprint v 0...0.7. Low cover.
    @discardableResult
    static func conveyor(_ p: Placer, length: Float = 3.0, cartons: Bool = true) -> Bool {
        let len = max(1.5, min(length, 8)), hw = len * 0.5
        guard p.reserve(-hw, hw, 0, 0.7) else { return false }
        var rng = seed(p)
        let n = Int((len / 1.6).rounded(.up)) + 1
        for i in 0..<n {
            let u = -hw + 0.08 + Float(i) * (len - 0.16) / Float(n - 1)
            for v: Float in [0.07, 0.63] { p.k(u - 0.03, u + 0.03, v - 0.03, v + 0.03, 0, 0.65, steel) }
            if i % 2 == 0 { p.k(u - 0.015, u + 0.015, 0.08, 0.62, 0.3, 0.33, steel) }
        }
        for v: Float in [0.03, 0.62] { p.k(-hw, hw, v, v + 0.05, 0.64, 0.8, Paint.blue.surf) }
        p.k(-hw + 0.02, hw - 0.02, 0.08, 0.62, 0.72, 0.78, rubber)
        for e: Float in [-hw, hw - 0.1] { p.k(e, e + 0.1, 0.07, 0.63, 0.7, 0.79, steel) }
        if cartons {
            var u = -hw + 0.4
            while u < hw - 0.7 {
                let w = rng.range(0.3, 0.55)
                p.k(u, u + w, 0.12, 0.58, 0.78, 0.78 + rng.range(0.15, 0.35), Surf(.linen, cardboardTints[rng.int(4)]))
                u += w + rng.range(0.4, 1.1)
            }
        }
        return true
    }

    /// An open scrap or parts hopper on fork pockets: 1.2 wide, 1.1 deep, 0.95 m high, steel walls and a heap of scrap.
    @discardableResult
    static func hopperBin(_ p: Placer, paint: Paint = .green) -> Bool {
        guard p.reserve(-0.62, 0.62, 0, 1.1) else { return false }
        let c = paint.surf
        p.k(-0.6, -0.4, 0.05, 1.05, 0, 0.12, steel)
        p.k(0.4, 0.6, 0.05, 1.05, 0, 0.12, steel)
        p.k(-0.6, 0.6, 0.05, 1.05, 0.12, 0.2, c)
        p.k(-0.6, 0.6, 0.05, 0.1, 0.2, 0.95, c)
        p.k(-0.6, 0.6, 1.0, 1.05, 0.2, 0.78, c)
        p.k(-0.6, -0.55, 0.1, 1.0, 0.2, 0.95, c)
        p.k(0.55, 0.6, 0.1, 1.0, 0.2, 0.95, c)
        p.k(-0.5, 0.5, 0.15, 0.95, 0.2, 0.72, Surf(.iron, 0))
        p.k(-0.3, 0.2, 0.3, 0.7, 0.72, 0.9, Surf(.iron, CityTint.darkConcrete))
        return true
    }

    /// A big wooden cable reel lying flat: 1.2 across, 0.8 m high, wound with black cable. Footprint 1.2 x 1.2 (v 0...1.2).
    @discardableResult
    static func cableReel(_ p: Placer) -> Bool {
        guard p.reserve(-0.6, 0.6, 0, 1.2) else { return false }
        p.k(-0.6, 0.6, 0, 1.2, 0, 0.05, wood, shape: .cylinder)
        p.k(-0.6, 0.6, 0, 1.2, 0.75, 0.8, wood, shape: .cylinder)
        p.k(-0.46, 0.46, 0.14, 1.06, 0.05, 0.75, rubber, shape: .cylinder)
        p.k(-0.15, 0.15, 0.45, 0.75, 0.8, 0.82, steel, shape: .cylinder)
        return true
    }

    /// A wire-mesh parts cage: posts and four rails per side (gaps of 0.65 m: see-through cover people cannot walk through), a 1 m
    /// door in the middle of the front, shelving and boxes inside. `width` 1.8...4 m, 1.6 deep, 2.1 m high.
    @discardableResult
    static func partsCage(_ p: Placer, width: Float = 2.4) -> Bool {
        let hw = max(1.8, min(width, 4)) * 0.5, d: Float = 1.6
        guard p.reserve(-hw, hw, 0, d) else { return false }
        var rng = seed(p)
        let st = Surf(.steel, CityTint.lightConcrete)
        let rails: [Float] = [0.1, 0.75, 1.4, 2.04]
        let posts: [Float] = [-hw + 0.03, -0.5, 0.5, hw - 0.03]
        for u in posts { p.k(u - 0.03, u + 0.03, d - 0.06, d, 0, 2.1, st) }
        for u: Float in [-hw + 0.03, hw - 0.03] { p.k(u - 0.03, u + 0.03, 0, 0.06, 0, 2.1, st) }
        for y in rails {
            p.k(-hw, -0.5, d - 0.04, d - 0.01, y, y + 0.04, st)
            p.k(0.5, hw, d - 0.04, d - 0.01, y, y + 0.04, st)
            for u: Float in [-hw + 0.03, hw - 0.03] { p.k(u - 0.015, u + 0.015, 0.06, d - 0.06, y, y + 0.04, st) }
        }
        p.k(-hw, hw, d - 0.04, d - 0.01, 2.06, 2.1, st)
        p.k(-hw + 0.08, hw - 0.08, 0.05, 0.45, 0.0, 1.8, Surf(.concrete, CityTint.darkConcrete))
        var u = -hw + 0.15
        while u < hw - 0.5 {
            let w = rng.range(0.35, 0.7)
            p.k(u, u + w, 0.5, 1.0, 0, rng.range(0.3, 0.7), Surf(.linen, cardboardTints[rng.int(4)]))
            u += w + rng.range(0.1, 0.5)
        }
        return true
    }

    /// A rolling engine stand with an engine block, head and manifold on it: 1.1 wide, 1.0 deep, 1.25 m high. Hangar and garage gear.
    @discardableResult
    static func engineStand(_ p: Placer, paint: Paint = .blue) -> Bool {
        guard p.reserve(-0.58, 0.58, 0, 1.0) else { return false }
        let c = paint.surf
        for v: Float in [0.1, 0.84] { p.k(-0.55, 0.55, v, v + 0.06, 0.12, 0.2, c) }
        for u: Float in [-0.5, 0.5] { p.k(u - 0.03, u + 0.03, 0.1, 0.9, 0.12, 0.2, c); p.k(u - 0.03, u + 0.03, 0.12, 0.18, 0.2, 0.95, c); p.k(u - 0.03, u + 0.03, 0.82, 0.88, 0.2, 0.95, c) }
        for u: Float in [-0.5, 0.5] { for v: Float in [0.12, 0.88] { p.k(u - 0.05, u + 0.05, v - 0.05, v + 0.05, 0, 0.12, rubber) } }
        p.k(-0.32, 0.32, 0.25, 0.75, 0.45, 0.95, Surf(.steel, CityTint.darkConcrete))
        p.k(-0.25, 0.25, 0.3, 0.7, 0.3, 0.45, steel)
        p.k(-0.33, 0.33, 0.27, 0.73, 0.95, 1.12, Paint.grey.surf)
        p.k(-0.25, 0.25, 0.32, 0.68, 1.12, 1.22, steel)
        p.k(-0.38, -0.32, 0.3, 0.7, 0.55, 0.9, steel)
        p.k(0.32, 0.4, 0.4, 0.6, 0.6, 1.0, Paint.black.surf)
        return true
    }

    /// An aircraft ground power unit: a yellow trolley with louvred cowl, cable coil, control panel and a tow bar. 1.0 wide, 1.9
    /// long (tow bar toward +v), 1.2 m high.
    @discardableResult
    static func groundPowerUnit(_ p: Placer, paint: Paint = .yellow) -> Bool {
        guard p.reserve(-0.55, 0.55, 0, 1.95) else { return false }
        let c = paint.surf
        p.k(-0.45, 0.45, 0.15, 1.65, 0.25, 0.4, steel)
        p.k(-0.45, 0.45, 0.2, 1.3, 0.4, 1.15, c)
        for y: Float in [0.55, 0.7, 0.85] { p.k(-0.3, 0.3, 1.3, 1.315, y, y + 0.06, rubber) }
        for u: Float in [-0.55, 0.45] { p.k(u, u + 0.1, 0.45, 0.95, 0, 0.5, rubber) }
        p.k(-0.03, 0.03, 1.65, 1.95, 0.3, 0.34, steel)
        p.k(-0.15, 0.15, 1.9, 1.95, 0.3, 0.34, steel)
        p.k(-0.18, 0.18, 0.4, 0.8, 1.15, 1.3, Paint.black.surf)
        p.k(0.1, 0.4, 0.2, 0.26, 0.6, 1.0, Paint.black.surf)
        p.k(0.2, 0.3, 0.26, 0.28, 0.85, 0.95, Paint.green.surf)
        p.k(-0.4, -0.1, 0.0, 0.2, 0.3, 0.9, c)
        return true
    }

    /// Four-to-six stacked tyres on the floor, `height` tyres high, `stacks` side by side (0.7 m each, 0.7 deep). Tyres 0.65 across
    /// and 0.2 thick.
    @discardableResult
    static func tireStack(_ p: Placer, height: Int = 4, stacks: Int = 2) -> Bool {
        let ns = max(1, min(stacks, 5)), hw = Float(ns) * 0.35
        guard p.reserve(-hw, hw, 0, 0.7) else { return false }
        var rng = seed(p)
        let tire = Surf(.cinder, 0)
        for s in 0..<ns {
            let u = -hw + 0.35 + Float(s) * 0.7
            let n = max(1, min(height + rng.int(2) - 1, 8))
            for i in 0..<n { p.k(u - 0.32, u + 0.32, 0.03, 0.67, Float(i) * 0.2, Float(i + 1) * 0.2 - 0.005, tire, shape: .cylinder) }
            p.k(u - 0.2, u + 0.2, 0.15, 0.55, Float(n) * 0.2 - 0.004, Float(n) * 0.2 + 0.002, rubber, solid: false, shape: .cylinder)
        }
        return true
    }

    // MARK: floor and wall

    /// Machine guard rail: yellow posts every 1.5 m, a top rail at 1.0 m, a mid rail and a toe plate. `length` 1...12 m along u.
    /// Footprint v 0...0.1. See-through low cover.
    @discardableResult
    static func guardRail(_ p: Placer, length: Float = 3.0, paint: Paint = .yellow) -> Bool {
        let len = max(1, min(length, 12)), hw = len * 0.5
        guard p.reserve(-hw, hw, 0, 0.1, gap: 0.3) else { return false }
        let c = paint.surf
        let n = max(2, Int((len / 1.5).rounded(.up)) + 1)
        for i in 0..<n {
            let u = -hw + 0.04 + Float(i) * (len - 0.08) / Float(n - 1)
            p.k(u - 0.04, u + 0.04, 0.01, 0.09, 0, 1.05, c)
        }
        p.k(-hw, hw, 0.03, 0.07, 0.95, 1.02, c)
        p.k(-hw, hw, 0.03, 0.07, 0.5, 0.55, c)
        p.k(-hw, hw, 0.02, 0.08, 0, 0.12, c)
        return true
    }

    /// Painted floor markings (a yellow outline, or yellow-and-black hazard blocks if `hazard`), `width` along u and `depth` along
    /// v. Not solid, does NOT reserve: it is paint, so lay it before or after furnishing. Only needs to be inside the room.
    @discardableResult
    static func floorMarking(_ p: Placer, width: Float = 2.0, depth: Float = 1.5, hazard: Bool = false, line: Float = 0.1) -> Bool {
        let hw = width * 0.5
        guard inside(p, -hw, hw, 0, depth) else { return false }
        let yl = Paint.yellow.surf
        if !hazard {
            p.k(-hw, hw, 0, line, 0.022, 0.03, yl, solid: false)
            p.k(-hw, hw, depth - line, depth, 0.022, 0.03, yl, solid: false)
            p.k(-hw, -hw + line, line, depth - line, 0.022, 0.03, yl, solid: false)
            p.k(hw - line, hw, line, depth - line, 0.022, 0.03, yl, solid: false)
        } else {
            let seg: Float = 0.3
            var u = -hw, i = 0
            while u < hw - 0.01 {
                let e = min(u + seg, hw), s = i % 2 == 0 ? yl : Paint.black.surf
                p.k(u, e, 0, line * 1.4, 0.022, 0.03, s, solid: false)
                p.k(u, e, depth - line * 1.4, depth, 0.022, 0.03, s, solid: false)
                u += seg; i += 1
            }
            var v: Float = line * 1.4
            i = 0
            while v < depth - line * 1.4 - 0.01 {
                let e = min(v + seg, depth - line * 1.4), s = i % 2 == 0 ? Paint.black.surf : yl
                p.k(-hw, -hw + line * 1.4, v, e, 0.022, 0.03, s, solid: false)
                p.k(hw - line * 1.4, hw, v, e, 0.022, 0.03, s, solid: false)
                v += seg; i += 1
            }
        }
        return true
    }

    /// A roller shutter door painted on the wall (a steel hood, guides and slatted door, hazard stripes at the foot) with two yellow
    /// bollards in front. `width` 2.4...6 m, `height` 3.0...4.5 m. Footprint v 0...0.9 (door itself not solid, bollards are).
    @discardableResult
    static func rollerDoor(_ p: Placer, width: Float = 3.6, height: Float = 3.4, bollards: Bool = true) -> Bool {
        let hw = max(1.2, min(width, 6)) * 0.5, h = max(3.0, min(height, 4.5))
        let fw = hw + 0.18
        guard bollards ? p.reserve(-fw - 0.2, fw + 0.2, 0, 0.9) : p.fits(-fw, fw, 0, 0.2) else { return false }
        if !bollards { p.reserve(-fw, fw, 0, 0.2) }
        p.k(-fw, -hw, 0, 0.14, 0, h + 0.4, Paint.grey.surf, solid: false)
        p.k(hw, fw, 0, 0.14, 0, h + 0.4, Paint.grey.surf, solid: false)
        p.k(-fw, fw, 0, 0.3, h, h + 0.4, steel, solid: false)
        p.k(-hw, hw, 0.02, 0.07, 0, h, Surf(.linen, CityTint.wall(6)), solid: false)
        var y: Float = 0.45
        while y < h - 0.1 { p.k(-hw, hw, 0.07, 0.085, y, y + 0.035, rubber, solid: false); y += 0.45 }
        p.k(-hw, hw, 0.07, 0.09, 0, 0.18, Paint.yellow.surf, solid: false)
        var u = -hw
        var i = 0
        while u < hw - 0.01 { if i % 2 == 1 { p.k(u, min(u + 0.3, hw), 0.07, 0.095, 0, 0.18, rubber, solid: false) }; u += 0.3; i += 1 }
        p.k(-0.45, 0.45, 0.07, 0.09, h - 0.55, h - 0.25, Paint.red.surf, solid: false)
        if bollards {
            for s: Float in [-1, 1] { let u = s * (fw + 0.1); p.k(u - 0.09, u + 0.09, 0.62, 0.8, 0, 1.0, Paint.yellow.surf, shape: .cylinder) }
        }
        return true
    }

    /// A wall safety station: red fire extinguisher, a green first-aid box and a sign, flat on the wall. Not solid, 0.9 wide.
    @discardableResult
    static func safetyStation(_ p: Placer) -> Bool {
        guard inside(p, -0.45, 0.45, 0, 0.15) else { return false }
        p.k(-0.45, 0.45, 0, 0.02, 0.4, 1.9, Paint.white.surf, solid: false)
        p.k(-0.38, -0.2, 0.02, 0.2, 0.5, 1.05, Paint.red.surf, solid: false, shape: .cylinder)
        p.k(-0.33, -0.25, 0.08, 0.14, 1.05, 1.15, rubber, solid: false)
        p.k(-0.4, -0.18, 0.02, 0.06, 1.4, 1.8, Paint.red.surf, solid: false)
        p.k(-0.34, -0.24, 0.06, 0.07, 1.55, 1.65, Paint.white.surf, solid: false)
        p.k(0.05, 0.4, 0.02, 0.12, 1.0, 1.35, Paint.green.surf, solid: false)
        p.k(0.2, 0.25, 0.12, 0.125, 1.08, 1.27, Paint.white.surf, solid: false)
        p.k(0.12, 0.33, 0.12, 0.125, 1.15, 1.2, Paint.white.surf, solid: false)
        return true
    }

    // MARK: overhead

    /// A hanging industrial lamp (the game's model) from a ceiling `ceiling` metres above the floor, scaled down in low rooms so
    /// its bottom stays above head height. Not solid, does not reserve.
    @discardableResult
    static func hangingLamp(_ p: Placer, ceiling: Float = 6.0) -> Bool {
        guard ceiling >= 3.0, inside(p, -0.3, 0.3, -0.3, 0.3) else { return false }
        let s = max(0.45, min(1.0, (ceiling - 2.4) / 1.34))
        p.prop("hanging_industrial_lamp", 0, 0, y: ceiling - 0.02, scale: s)
        return true
    }

    /// A run of overhead ductwork along u: a grey rectangular duct with hangers and a pair of pipes, `y` m above the floor (its
    /// top at `y` + 0.45). Not solid, does not reserve. Footprint v 0...0.7.
    @discardableResult
    static func ductRun(_ p: Placer, length: Float = 6.0, y: Float = 3.2) -> Bool {
        let len = max(1.5, min(length, 20)), hw = len * 0.5
        guard y >= 2.6, inside(p, -hw, hw, 0, 0.7) else { return false }
        if PropCatalog.has("duct_rect_straight") {
            // Scanned galvanised duct, 1.8 m lengths end to end.
            let n = Swift.max(1, Int((len / 1.8).rounded()))
            let sl = len / Float(n)
            for i in 0..<n {
                let a = -hw + Float(i) * sl
                p.model("duct_rect_straight", a, a + sl, 0.12, 0.58, y: y + 0.02, turn: 1, height: 0.36, stretch: true, solid: false)
            }
        } else {
            p.k(-hw, hw, 0.15, 0.55, y + 0.05, y + 0.35, Paint.grey.surf, solid: false)
        }
        p.k(-hw, hw, 0.04, 0.12, y + 0.1, y + 0.18, Paint.steel.surf, solid: false)
        p.k(-hw, hw, 0.6, 0.66, y + 0.2, y + 0.26, Paint.red.surf, solid: false)
        var u = -hw + 0.4
        while u < hw - 0.2 {
            p.k(u - 0.015, u + 0.015, 0.2, 0.22, y + 0.4, y + 0.9, steel, solid: false)
            p.k(u - 0.015, u + 0.015, 0.48, 0.5, y + 0.4, y + 0.9, steel, solid: false)
            p.k(u - 0.02, u + 0.02, 0.1, 0.6, y + 0.4, y + 0.43, steel, solid: false)
            u += 2.0
        }
        for i in 0..<Int(len / 2.5) { let ju = -hw + 1.2 + Float(i) * 2.5; p.k(ju - 0.03, ju + 0.03, 0.14, 0.56, y + 0.04, y + 0.36, Paint.white.surf, solid: false) }
        return true
    }
}

// MARK: - placer shorthand

fileprivate extension Placer {
    /// A box in a `KitIndustrial.Surf`.
    @discardableResult
    func k(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ y0: Float, _ y1: Float, _ s: KitIndustrial.Surf, solid: Bool = true,
           shape: CityShape = .box) -> Int {
        box(u0, u1, v0, v1, y0, y1, s.mat, tint: s.tint, solid: solid, shape: shape)
    }
}

// MARK: - room layout helpers

/// A room seen along its long axis: l runs the long way, s across. Positions are in metres from the room's corner.
fileprivate struct IFrame {
    struct Item {
        let w: Float
        let build: (Placer) -> Bool
    }

    enum Face { case lp, lm, sp, sm }

    let room: DecorRoom
    let ctx: DecorContext
    let longA: Bool

    init(_ room: DecorRoom, _ ctx: DecorContext) {
        self.room = room
        self.ctx = ctx
        longA = room.width >= room.depth
    }

    var L: Float { longA ? room.width : room.depth }
    var S: Float { longA ? room.depth : room.width }

    /// A placer at (l, s) facing along +l, -l, +s or -s.
    func at(_ l: Float, _ s: Float, _ face: Face) -> Placer {
        let a = longA ? l : s, b = longA ? s : l
        let dir: float2
        switch face {
        case .lp: dir = longA ? float2(1, 0) : float2(0, 1)
        case .lm: dir = longA ? float2(-1, 0) : float2(0, -1)
        case .sp: dir = longA ? float2(0, 1) : float2(1, 0)
        case .sm: dir = longA ? float2(0, -1) : float2(-1, 0)
        }
        let world = room.record.alongX ? dir : float2(dir.y, dir.x)
        return ctx.placer(room, u: a / room.width, v: b / room.depth, turn: Placer.turn(facing: world))
    }

    /// Fills a line (along l at `fixed` s, or along s at `fixed` l) with randomly chosen items, skipping what doesn't fit.
    func run(alongL: Bool, fixed: Float, face: Face, from t0: Float, to t1: Float, gap: Float = 0.5, skip: Float = 0.1,
             avoid: [ClosedRange<Float>] = [], items: [Item]) {
        guard let narrow = items.min(by: { $0.w < $1.w }) else { return }
        var t = t0, tries = 0
        while t < t1 - 0.4 && tries < 150 {
            tries += 1
            var it = items[ctx.rng.int(items.count)]
            if t + it.w > t1 { it = narrow; if t + it.w > t1 { break } }
            if let r = avoid.first(where: { $0.lowerBound < t + it.w && $0.upperBound > t }) { t = r.upperBound + 0.05; continue }
            let c = t + it.w * 0.5
            if it.build(alongL ? at(c, fixed, face) : at(fixed, c, face)) {
                t += it.w + gap
                if ctx.rng.chance(skip) { t += ctx.rng.range(0.5, 1.6) }
            } else {
                t += 0.6
            }
        }
    }

    func row(_ s: Float, _ face: Face, from l0: Float, to l1: Float, gap: Float = 0.5, skip: Float = 0.1, avoid: [ClosedRange<Float>] = [], _ items: [Item]) {
        run(alongL: true, fixed: s, face: face, from: l0, to: l1, gap: gap, skip: skip, avoid: avoid, items: items)
    }

    func col(_ l: Float, _ face: Face, from s0: Float, to s1: Float, gap: Float = 0.5, skip: Float = 0.1, _ items: [Item]) {
        run(alongL: false, fixed: l, face: face, from: s0, to: s1, gap: gap, skip: skip, items: items)
    }

    /// Tries `attempts` random spots in the middle of the room for one of `items`, with a random facing.
    func scatter(_ attempts: Int, margin: Float = 1.5, _ items: [Item]) {
        guard !items.isEmpty, L > margin * 2, S > margin * 2 else { return }
        let faces: [Face] = [.lp, .lm, .sp, .sm]
        for _ in 0..<attempts {
            let it = items[ctx.rng.int(items.count)]
            let l = ctx.rng.range(margin, L - margin), s = ctx.rng.range(margin, S - margin)
            _ = it.build(at(l, s, faces[ctx.rng.int(4)]))
        }
    }
}

fileprivate typealias Item = IFrame.Item

// MARK: - room furnishers

extension KitIndustrial {
    private static func item(_ w: Float, _ b: @escaping (Placer) -> Bool) -> Item { Item(w: w, build: b) }

    private static func shuffled(_ items: [Item], _ ctx: DecorContext) -> [Item] {
        var g = IndRngGen(owner: ctx)
        return items.shuffled(using: &g)
    }

    /// Loads that sit around a warehouse floor.
    private static func loadItems() -> [Item] {
        [item(1.2) { palletLoad($0, kind: .cartons, height: 1.2) }, item(1.2) { palletLoad($0, kind: .wrapped, height: 1.3) },
         item(1.2) { palletLoad($0, kind: .sacks, height: 1.0) }, item(1.2) { palletLoad($0, kind: .crates, height: 1.0) },
         item(1.2) { palletLoad($0, kind: .cartons, height: 0.8) }, item(1.2) { palletLoad($0, kind: .bricks, height: 0.9) },
         item(1.2) { palletLoad($0, kind: .steel, height: 0.6) }, item(1.2) { palletLoad($0, kind: .lumber, height: 0.9) },
         item(1.2) { palletStack($0, count: 6 + Int(abs($0.origin.x * 3).truncatingRemainder(dividingBy: 6))) },
         item(1.34) { drumGroup($0, cols: 2, rows: 1) }]
    }

    /// If a room came out sparse (doors and stairs refused most of the walls), scatters a few more things on the floor.
    private static func topUp(_ f: IFrame, _ start: Int, perM2: Float, _ items: [Item]) {
        let want = Int(f.L * f.S * perM2)
        guard f.ctx.boxesAdded - start < want else { return }
        f.scatter(min(40, Int(f.L * f.S / 10) + 3), margin: 1.2, items)
    }

    private static func lamps(_ f: IFrame, _ h: Float, rows: [Float]? = nil, spacing: Float = 6) {
        guard h >= 3.2 else { return }
        let ss: [Float]
        if let r = rows { ss = r } else {
            let n = max(1, Int(f.S / spacing))
            ss = (0..<n).map { f.S * (Float($0) + 0.5) / Float(n) }
        }
        let nl = max(1, Int(f.L / spacing))
        for s in ss { for i in 0..<nl { hangingLamp(f.at(f.L * (Float(i) + 0.5) / Float(nl), s, .sp), ceiling: h) } }
    }

    private static func ducts(_ f: IFrame, _ h: Float, rows: [Float]) {
        guard h >= 3.6, f.L >= 5 else { return }
        for s in rows {
            var l: Float = 0.6
            while l + 3 < f.L - 0.5 {
                let seg = min(8, f.L - 0.6 - l)
                ductRun(f.at(l + seg * 0.5, s, .sp), length: seg, y: h - 0.95)
                l += seg + 0.5
            }
        }
    }

    /// A storeroom or supply closet for rooms from 3 x 3 m: boltless shelving along the walls, a pallet of stock, drums, a stack of
    /// pallets, a hopper. Keeps the middle open.
    static func furnishStockroom(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .warehouse)
        let f = IFrame(room, ctx), L = f.L, S = f.S
        let start = ctx.boxesAdded
        let wall: [Item] = [item(1.8) { binShelf($0, width: 1.8) }, item(1.2) { binShelf($0, width: 1.2) }, item(1.8) { binShelf($0, width: 1.8) },
                            item(0.72) { drumGroup($0, cols: 1, rows: 1) }, item(0.8) { toolChest($0) }, item(1.1) { flammableCabinet($0) }]
        let floor: [Item] = [item(1.2) { palletLoad($0, kind: .cartons, height: 1.1) }, item(1.2) { palletLoad($0, kind: .wrapped, height: 1.0) },
                             item(1.2) { palletStack($0, count: 7) }, item(1.34) { drumGroup($0, cols: 2, rows: 1) }, item(1.24) { hopperBin($0) },
                             item(1.2) { palletLoad($0, kind: .sacks, height: 0.9) }]
        f.row(0, .sp, from: 0.4, to: L - 0.4, gap: 0.5, skip: 0.05, wall)
        if S >= 3.4 { f.row(S, .sm, from: 0.4, to: L - 0.4, gap: 0.6, skip: 0.1, floor) }
        if S >= 3.4, L >= 4.5 { f.col(L, .lm, from: 1.2, to: S - 1.2, gap: 0.5, skip: 0.1, [item(1.2) { binShelf($0, width: 1.2) }, item(0.72) { drumGroup($0, cols: 1, rows: 1) }]) }
        if S >= 6 {
            f.row(S * 0.5 - 0.5, .sp, from: 1.5, to: L - 1.5, gap: 1.2, skip: 0.35, floor)
        }
        topUp(f, start, perM2: 1.0, floor)
        if room.height >= 3.2 { lamps(f, room.height, rows: [S * 0.5], spacing: 5) }
    }

    /// A warehouse floor for rooms from 5 m across and any length: rows of pallet racks in aisles (double-sided islands in the
    /// middle, single racks on the walls, kept to two levels under the windows), cross aisles every 8 m, a forklift working an
    /// aisle, loose pallet loads staged in the open lanes, and in big rooms (22 m and longer) a floor-marked staging yard at one
    /// end with a grid of loads and a second forklift. Hanging lamps along the aisles. Narrower rooms get a stockroom.
    static func furnishWarehouse(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .warehouse)
        let f = IFrame(room, ctx), L = f.L, S = f.S, h = room.height
        let start = ctx.boxesAdded
        if S < 5 { furnishStockroom(room, ctx); return }
        let maxLv = max(1, min(4, Int((h - 0.45) / 1.45)))
        let wallLv = min(maxLv, 2)
        let staging = L >= 22 && S >= 9
        let racksEnd = staging ? L - 8.5 : L - 1.2
        var lanes: [(Float, Float)] = []

        func rackLine(_ s: Float, _ face: IFrame.Face, double: Bool, levels: Int) {
            var l: Float = 1.2
            var placedAny = 0
            while l + 2.7 <= racksEnd {
                let bays = min(3, Int((racksEnd - l) / 2.7))
                let w = Float(bays) * 2.7
                if placedAny >= 2 && ctx.rng.chance(0.08) { l += w * 0.5 + 1.5; continue }
                let lv = double ? min(maxLv, 2 + ctx.rng.int(2)) : levels
                if palletRack(f.at(l + w * 0.5, s, face), bays: bays, levels: lv, doubleSided: double) { l += w + 2.4; placedAny += 1 } else { l += 1.4 }
            }
        }

        let aisle: Float = 3.0
        rackLine(0, .sp, double: false, levels: wallLv)
        var cursor: Float = 1.3
        while S >= 9.5 {
            let c = cursor + aisle + 1.15
            if c + 1.15 + aisle + 1.3 > S { break }
            lanes.append((cursor, c - 1.15))
            rackLine(c, .sp, double: true, levels: maxLv)
            cursor = c + 1.2
        }
        var laneEnd = S
        if S - cursor >= aisle + 1.3 { rackLine(S, .sm, double: false, levels: wallLv); laneEnd = S - 1.3 }
        lanes.append((cursor, laneEnd))
        // Medium rooms: the far wall is a workshop-side run of shelves and cabinets instead of racking.
        if S < 9.5 {
            let far: [Item] = [item(1.8) { binShelf($0, width: 1.8) }, item(2.0) { workbench($0, width: 2.0) }, item(1.1) { flammableCabinet($0) },
                               item(1.34) { drumGroup($0, cols: 2, rows: 1) }, item(0.8) { toolChest($0) }, item(1.2) { palletStack($0, count: 8) }]
            lanes.removeAll()
            f.row(S, .sm, from: 0.8, to: L - 0.8, gap: 0.5, skip: 0.1, far)
            lanes.append((1.3 + 0.5, S - 1.4))
        }
        // Loose stock and a forklift in the lanes.
        var forklifts = 0
        for (a, b) in lanes {
            let w = b - a
            if w >= 4.8 {
                f.row((a + b) * 0.5 - 0.5, .sp, from: 1.5, to: L - 1.5, gap: 1.0, skip: 0.3, loadItems())
            }
            if w >= 2.8 && forklifts < max(1, Int(L / 18)) && L >= 8 {
                let l = ctx.rng.range(2.5, max(2.6, L - 7.5))
                if forklift(f.at(l, (a + b) * 0.5, .lp), paint: ctx.rng.chance(0.5) ? .yellow : .orange, loaded: ctx.rng.chance(0.5)) { forklifts += 1 }
            }
        }
        if staging {
            let l0 = racksEnd + 0.9
            floorMarking(f.at((l0 + L - 0.4) * 0.5, 0.4, .sp), width: L - 0.4 - l0, depth: S - 0.8)
            var s: Float = 1.6
            while s + 1.0 <= S - 1.2 {
                f.row(s, .sp, from: l0 + 0.7, to: L - 0.8, gap: 0.9, skip: 0.3, loadItems())
                s += 3.0
            }
            for _ in 0..<2 {
                _ = forklift(f.at(ctx.rng.range(l0 + 1, L - 5), ctx.rng.range(2, S - 2), .lp), paint: .orange, loaded: ctx.rng.chance(0.4))
            }
            palletJack(f.at(L - 1.5, S * 0.5, .lm))
        }
        if S >= 9.5 {
            safetyStation(f.at(L * 0.5, 0, .sp))
            safetyStation(f.at(L * 0.3, S, .sm))
        }
        if h >= 3.2 {
            var rows: [Float] = lanes.filter { $0.1 - $0.0 >= 2.5 }.map { ($0.0 + $0.1) * 0.5 }
            if rows.isEmpty { rows = [S * 0.5] }
            lamps(f, h, rows: rows, spacing: 6)
        }
        topUp(f, start, perM2: 1.0, loadItems())
    }

    /// A machine shop from 4.5 m across: workbenches with pegboards and tool chests along one wall, machine tools (lathes, drill
    /// presses, a press, a CNC centre, a welding bay) along the other, an island of benches in the middle of wide shops, a parts
    /// cage at one end, gas bottles and a compressor at the other, drums and cabinets in between. Ducts and lamps overhead.
    static func furnishWorkshop(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .warehouse)
        let f = IFrame(room, ctx), L = f.L, S = f.S, h = room.height
        let start = ctx.boxesAdded
        let bench: [Item] = [item(2.0) { workbench($0, width: 2.0) }, item(2.0) { workbench($0, width: 2.0) }, item(1.6) { workbench($0, width: 1.6) },
                             item(0.8) { toolChest($0) }, item(1.8) { binShelf($0, width: 1.8) }, item(1.1) { flammableCabinet($0) },
                             item(2.6) { workbench($0, width: 2.6) }]
        // Scanned extras where their models are there: a tool cart, a hand truck, a portable generator.
        let extras: [Item] = [item(1.3) { toolCart($0) }, item(0.64) { handTruck($0) }, item(0.84) { portableGenerator($0) }]
        var machines: [Item] = [item(1.92) { lathe($0) }, item(1.92) { lathe($0, paint: .blue) }, item(0.6) { drillPress($0) }, item(1.44) { shopPress($0) },
                                item(0.8) { toolChest($0, paint: .navy) }, item(0.8) { compressor($0) }, item(1.8) { binShelf($0, width: 1.8) }]
        if PropCatalog.has("tool_cart") { machines += extras }
        if S >= 7.5 { machines.append(item(2.8) { weldingStation($0) }) }
        if S >= 8.5 { machines.append(item(2.5) { cncMachine($0) }); machines.append(item(2.5) { cncMachine($0, paint: .blue) }) }
        if L >= 12 && S >= 5.5 {
            f.col(0, .lp, from: 0.8, to: S - 0.8, gap: 0.5, skip: 0.05, [item(2.4) { partsCage($0, width: 2.4) }])
            f.col(L, .lm, from: 0.8, to: S - 0.8, gap: 0.5, skip: 0.1,
                  [item(0.96) { gasCylinders($0, count: 3) }, item(0.8) { compressor($0) }, item(1.1) { flammableCabinet($0) }, item(0.96) { gasCylinders($0, count: 3) }])
        }
        f.row(0, .sp, from: 0.5, to: L - 0.5, gap: 0.5, skip: 0.08, bench)
        if S >= 5.5 { f.row(S, .sm, from: 0.5, to: L - 0.5, gap: 0.5, skip: 0.1, S >= 6.5 ? machines : Array(machines.suffix(4))) }
        if S >= 9.5 {
            let mid = S * 0.5
            f.row(mid, .sp, from: 2.0, to: L - 2.0, gap: 1.4, skip: 0.2,
                  [item(2.4) { workbench($0, width: 2.4, vise: true, pegboard: false, island: true) }, item(2.0) { workbench($0, width: 2.0, vise: true, pegboard: false, island: true) },
                   item(1.34) { drumGroup($0, cols: 2, rows: 1) }, item(1.2) { palletLoad($0, kind: .steel, height: 0.6) }])
        }
        if S >= 12 { f.scatter(Int(L * S / 90), margin: 2.0, [item(1.24) { hopperBin($0) }, item(1.2) { cableReel($0) }, item(1.2) { palletLoad($0, kind: .crates, height: 1.0) }]) }
        if h >= 3.2 {
            lamps(f, h, spacing: 5)
            ducts(f, h, rows: [S * 0.3, S * 0.7])
        }
        topUp(f, start, perM2: 1.2, [item(1.24) { hopperBin($0) }, item(1.2) { cableReel($0) }, item(1.2) { palletLoad($0, kind: .crates, height: 1.0) }, item(1.34) { drumGroup($0, cols: 2, rows: 1) }])
    }

    /// A loading dock and goods-in area from 7 m across: roller shutter doors with bollards and hazard-marked aprons along one
    /// wall, rows of staged pallet loads (with lanes kept open in front of every door), conveyors, a parts cage, hoppers and shelves
    /// along the far wall, forklifts and pallet jacks working the floor, a safety station. Ducts and lamps overhead.
    static func furnishLoadingBay(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .warehouse)
        let f = IFrame(room, ctx), L = f.L, S = f.S, h = room.height
        let start = ctx.boxesAdded
        if S < 6 { furnishStockroom(room, ctx); return }
        var doorSpans: [ClosedRange<Float>] = []
        if S >= 7 {
            var l: Float = 2.6
            while l + 2.6 <= L {
                if rollerDoor(f.at(l, 0, .sp), width: 3.6, height: min(3.4, h - 0.3)) {
                    doorSpans.append((l - 2.1)...(l + 2.1))
                    floorMarking(f.at(l, 1.2, .sp), width: 3.8, depth: min(S - 2, 3.4))
                }
                l += 5.4
            }
        }
        let far: [Item] = [item(4.0) { conveyor($0, length: 4.0) }, item(3.0) { conveyor($0, length: 3.0) }, item(2.4) { partsCage($0, width: 2.4) },
                           item(1.8) { binShelf($0, width: 1.8) }, item(1.24) { hopperBin($0) }, item(1.2) { cableReel($0) }, item(1.8) { binShelf($0, width: 1.8) }]
        f.row(S, .sm, from: 0.8, to: L - 0.8, gap: 0.8, skip: 0.1, far)
        let first: Float = doorSpans.isEmpty ? 1.4 : 5.0
        var s = first
        while s + 1.0 <= S - 2.6 {
            f.row(s, .sp, from: 1.0, to: L - 1.0, gap: 0.9, skip: 0.3, avoid: s < first + 1 ? doorSpans : [], loadItems())
            s += 3.0
        }
        let nf = max(1, min(3, Int(L * S / 120)))
        var placed = 0
        for _ in 0..<14 where placed < nf {
            let l = ctx.rng.range(2, max(2.5, L - 5)), ss = ctx.rng.range(2.5, max(2.6, S - 3))
            let faces: [IFrame.Face] = [.lp, .lm, .sp, .sm]
            if forklift(f.at(l, ss, faces[ctx.rng.int(4)]), paint: placed % 2 == 0 ? .yellow : .orange, loaded: ctx.rng.chance(0.5)) { placed += 1 }
        }
        for _ in 0..<5 {
            palletJack(f.at(ctx.rng.range(1.5, max(1.6, L - 1.5)), ctx.rng.range(2, max(2.1, S - 2)), .sp), paint: ctx.rng.chance(0.5) ? .red : .blue, loaded: ctx.rng.chance(0.4))
        }
        safetyStation(f.at(L * 0.45, S, .sm))
        if h >= 3.2 {
            lamps(f, h, spacing: 6)
            ducts(f, h, rows: [S * 0.35, S * 0.75])
        }
        topUp(f, start, perM2: 0.8, loadItems())
    }

    /// An aircraft hangar from 8 m across: in rooms 15 x 12.5 m and bigger a small plane in the middle with a marked bay around it
    /// and a clear apron either side; engine stands, ground power units, scissor lifts, access stands, tool chests, benches and gas
    /// bottles along the walls and scattered in the open; shelving and racks on the end walls. Lamps and ducts overhead.
    static func furnishHangar(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .warehouse)
        let f = IFrame(room, ctx), L = f.L, S = f.S, h = room.height
        let start = ctx.boxesAdded
        var plane = false
        if L >= 15 && S >= 12.5 {
            let toward: IFrame.Face = ctx.rng.chance(0.5) ? .lp : .lm
            let l0 = toward == .lp ? L * 0.5 - 4.1 : L * 0.5 + 4.1
            plane = lightPlane(f.at(l0, S * 0.5, toward), stripe: ctx.rng.chance(0.5) ? .red : .navy)
            if plane { floorMarking(f.at(L * 0.5, S * 0.5 - 5.9, .sp), width: 9.6, depth: 11.8, hazard: true, line: 0.12) }
        }
        let wall: [Item] = [item(2.0) { workbench($0, width: 2.0) }, item(0.8) { toolChest($0) }, item(0.8) { toolChest($0, paint: .navy) },
                            item(1.16) { engineStand($0) }, item(1.1) { groundPowerUnit($0) }, item(1.8) { binShelf($0, width: 1.8) },
                            item(0.96) { gasCylinders($0, count: 3) }, item(1.1) { flammableCabinet($0) }, item(1.3) { accessStand($0) },
                            item(0.8) { compressor($0) }, item(1.4) { drumGroup($0, cols: 2, rows: 1) }]
        f.row(0, .sp, from: 0.6, to: L - 0.6, gap: 0.6, skip: 0.15, wall)
        if S >= 8 { f.row(S, .sm, from: 0.6, to: L - 0.6, gap: 0.6, skip: 0.15, shuffled(wall, ctx)) }
        if L >= 16 {
            f.col(0, .lp, from: 1.0, to: S - 1.0, gap: 0.8, skip: 0.1,
                  [item(2.7) { palletRack($0, bays: 1, levels: 2) }, item(3.0) { cantileverRack($0, bays: 1) }, item(2.7) { palletRack($0, bays: 1, levels: 2) }])
            f.col(L, .lm, from: 1.0, to: S - 1.0, gap: 0.8, skip: 0.1, [item(1.8) { binShelf($0, width: 1.8) }, item(2.4) { partsCage($0, width: 2.4) }, item(1.8) { binShelf($0, width: 1.8) }])
        }
        let open: [Item] = [item(1.3) { scissorLift($0) }, item(1.3) { accessStand($0) }, item(1.16) { engineStand($0) }, item(1.1) { groundPowerUnit($0) },
                            item(2.0) { workbench($0, width: 2.0, vise: true, pegboard: false, island: true) }, item(0.8) { toolChest($0, paint: .orange) }]
        f.scatter(max(2, Int(L * S / (plane ? 50 : 35))), margin: 2.0, open)
        if h >= 3.2 {
            lamps(f, h, spacing: plane ? 7 : 6)
            ducts(f, h, rows: [S * 0.12, S * 0.88])
        }
        topUp(f, start, perM2: 0.5, open)
    }

    /// An auto repair garage from 5 m across: a bench with pegboard, tool chests, tyre stacks, a compressor, oil drums and shelves
    /// along the walls and, in garages 8 m across and wider, two-post car lifts in clear 4.8 m bays down the middle (park cars from
    /// the vehicles kit in them). Engine stands and hoppers fill the gaps.
    static func furnishGarage(_ room: DecorRoom, _ ctx: DecorContext) {
        room.record.use(room, .warehouse)
        let f = IFrame(room, ctx), L = f.L, S = f.S, h = room.height
        let start = ctx.boxesAdded
        let wall: [Item] = [item(2.0) { workbench($0, width: 2.0) }, item(0.8) { toolChest($0) }, item(0.8) { toolChest($0, paint: .blue) },
                            item(1.4) { tireStack($0, height: 4, stacks: 2) }, item(0.8) { compressor($0) }, item(1.34) { drumGroup($0, cols: 2, rows: 1) },
                            item(1.8) { binShelf($0, width: 1.8) }, item(1.16) { engineStand($0) }, item(1.1) { flammableCabinet($0) },
                            item(0.72) { tireStack($0, height: 5, stacks: 1) }]
        f.row(0, .sp, from: 0.5, to: L - 0.5, gap: 0.5, skip: 0.08, wall)
        if S >= 5.5 { f.row(S, .sm, from: 0.5, to: L - 0.5, gap: 0.5, skip: 0.12, shuffled(wall, ctx)) }
        var lifts = 0
        if S >= 8 && L >= 6.5 {
            var l: Float = 1.2
            while l + 4.8 <= L - 0.8 {
                if carLift(f.at(l, S * 0.5, .lp)) { lifts += 1; l += 4.8 + 1.4 } else { l += 1.0 }
            }
        }
        if lifts == 0 && S >= 6.5 && L >= 8 { f.scatter(3, margin: 2.0, [item(1.16) { engineStand($0) }, item(1.24) { hopperBin($0) }, item(1.3) { accessStand($0) }]) }
        if h >= 3.2 {
            lamps(f, h, spacing: 5)
            ducts(f, h, rows: [S * 0.25, S * 0.75])
        }
        topUp(f, start, perM2: 0.8, [item(1.4) { tireStack($0, height: 4, stacks: 2) }, item(1.34) { drumGroup($0, cols: 2, rows: 1) }, item(1.16) { engineStand($0) }, item(1.24) { hopperBin($0) }])
    }
}

/// Lets `shuffled(using:)` draw from a context's `SplitMix`.
fileprivate struct IndRngGen: RandomNumberGenerator {
    let owner: DecorContext
    mutating func next() -> UInt64 { owner.rng.next() }
}
