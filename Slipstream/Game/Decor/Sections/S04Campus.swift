import Foundation
import simd

/// Section 4: Campus. The University of Texas: the Tower, the quad, halls, and the stadium.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
///
/// The plan: the Main Building and the South Mall are the hot drop (full interiors on every floor, a portico, flag
/// plazas, statues, hedge cover on the lawns); the halls round them are libraries, lecture halls, labs, dorms and the
/// student union (ground floors always, upper floors by how close to the Tower); the stadium has a dressed field, a
/// stage, camera decks, light towers and a tailgate lot at its open end; the Drag (Guadalupe) is bars, restaurants and
/// record shops with roof lounges; east of the stadium are student houses, an office park and the facilities yard.
struct S04Campus: DecorSectionPlan {
    let name = "Campus"

    func decorate(_ ctx: DecorContext) {
        CampusPlan(ctx).run()
    }
}

// MARK: helpers

/// A flat patch the framework's outdoor grid refuses (the stadium bowl counts as built): plain bookkeeping inside a rectangle.
private final class OpenPatch: DecorArea {
    let bounds: WRect
    var taken: [WRect] = []
    init(_ bounds: WRect) { self.bounds = bounds }
    func isClear(_ r: WRect, y: Float) -> Bool {
        r.x0 >= bounds.x0 && r.x1 <= bounds.x1 && r.z0 >= bounds.z0 && r.z1 <= bounds.z1 && !taken.contains { $0.overlaps(r) }
    }
    func claim(_ r: WRect, y: Float) { taken.append(r) }
}

private enum Role { case main, library, union, museum, lecture, classrooms, dorm, lab, admin }

private let fwdOf: [float2] = [float2(0, 1), float2(-1, 0), float2(0, -1), float2(1, 0)]
private let rightOf: [float2] = [float2(1, 0), float2(0, 1), float2(-1, 0), float2(0, -1)]

private final class CampusPlan {
    let ctx: DecorContext
    let heart = float2(0, -1200)
    var byId: [Int: BuildingRecord] = [:]

    init(_ ctx: DecorContext) {
        self.ctx = ctx
        for r in ctx.buildings { byId[r.id] = r }
    }

    func run() {
        stadium()
        mall()
        hallDoors()
        dragShops()
        officesAndYards()
        houses()
        streets()
        lots()
        scenes()
        civicBuildings()
        showcases()
        for r in ctx.buildings { r.furnished = true }
    }

    // MARK: small utilities

    /// The way a door faces: a quarter turn (0 south, 1 west, 2 north, 3 east).
    func outward(_ r: BuildingRecord, _ d: float3) -> Int {
        let s = r.spec
        let ds = [abs(d.z - s.z1), abs(d.x - s.x0), abs(d.z - s.z0), abs(d.x - s.x1)]
        var best = 0
        for i in 1..<4 where ds[i] < ds[best] { best = i }
        return best
    }

    func at(_ base: float2, _ turn: Int, out: Float, side: Float) -> float2 {
        base + fwdOf[turn] * out + rightOf[turn] * side
    }

    /// Whether a point is open lawn or paving in this section.
    func isOpen(_ x: Float, _ z: Float) -> Bool {
        guard ctx.inSection(x, z), ctx.space.at(x, z) == 0 else { return false }
        switch ctx.space.cover(x, z) {
        case .grass, .dryGrass, .plaza, .flagstone, .dirt, .gravel: return true
        default: return false
        }
    }

    func eye(_ x: Float, _ z: Float, _ h: Float = 1.7) -> float3 { float3(x, ctx.ground(x, z) + h, z) }

    /// A room ready to furnish. The dividing wall of many halls stops short of one end (the stairs' end), leaving a wide
    /// opening the bots and players cross by: the furnishers treat the divider as a wall along the whole room, so
    /// keep that opening clear in both halves.
    func makeRoom(_ r: BuildingRecord, _ f: Int, _ p: Int) -> DecorRoom? {
        guard let room = r.room(floor: f, part: p) else { return nil }
        if let d = room.floor.divider {
            var gaps: [DRect] = []
            if d.start > r.inner.a0 + 0.3 { gaps.append(DRect(r.inner.a0, d.start + 0.6, d.b - 3.4, d.b + 3.4)) }
            if d.end < r.inner.a1 - 0.3 { gaps.append(DRect(d.end - 0.6, r.inner.a1, d.b - 3.4, d.b + 3.4)) }
            for g in gaps { room.area.keep.append(r.worldRect(g)) }
        }
        return room
    }

    /// A loot spot on free ground (outdoors), keeping its square clear.
    func lootAt(_ x: Float, _ z: Float, tier: Int) {
        guard ctx.lootAdded < ctx.lootBudget else { return }
        let p = ctx.outdoors(x, z, turn: 0)
        if p.reserve(-0.7, 0.7, -0.7, 0.7, gap: 0.3) { p.loot(0, 0, tier: tier) }
    }

    /// The legacy plain blocks of one floor (what an unfurnished floor of a furnished building keeps).
    func plainFloor(_ r: BuildingRecord, _ f: DecorFloor) {
        let flags = CityBox.solid | CityBox.detail | CityBox.interior
        for l in f.legacy {
            let w = r.worldRect(l.rect)
            ctx.b.box(w.x0, w.x1, w.z0, w.z1, f.y, f.y + l.height, l.metal ? .metal : .wood, tint: l.metal ? CityTint.lightConcrete : 0, flags: flags)
        }
    }

    /// Which room of a floor holds the building's ground-floor door (0 or 1), so the main use goes there.
    func doorPart(_ r: BuildingRecord) -> Int {
        guard let d = r.doors.first, let div = r.floors.first?.divider else { return 0 }
        let l = r.local(d)
        return l.y < div.b ? 0 : 1
    }

    /// Furnish a building floor by floor: `body(room, floor, part, parts)` fills each room; floors from `upTo` on stay plain.
    func furnish(_ r: BuildingRecord, floors upTo: Int, _ body: (DecorRoom, Int, Int, Int) -> Void) {
        for f in 0..<r.floors.count {
            if f >= upTo { plainFloor(r, r.floors[f]); continue }
            let n = r.rooms(r.floors[f]).count
            for p in 0..<n {
                guard let room = makeRoom(r, f, p) else { continue }
                body(room, f, p, n)
            }
        }
        r.furnished = true
    }

    // MARK: the stadium

    func stadium() {
        let gy = ctx.ground(320, -1180)
        let patch = OpenPatch(WRect(289, 351, -1241.5, -1118))
        func put(_ x: Float, _ z: Float, _ turn: Int) -> Placer {
            Placer(ctx.b, origin: float3(x, gy, z), facing: turn, area: patch, interior: false, ctx: ctx)
        }
        let orange = CityTint.burntOrange

        // End zones in burnt orange with block letters, a ring at midfield with a T.
        func flat(_ p: Placer, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ tint: UInt8, mat: CityMat = .white, shape: CityShape = .box, y: Float = 0.05) {
            p.box(u0, u1, v0, v1, -0.04, y, mat, tint: tint, solid: false, flags: CityBox.small | CityBox.noBottom, shape: shape)
        }
        let glyphs: [Character: [String]] = [
            "T": ["#####", "..#..", "..#..", "..#..", "..#..", "..#..", "..#.."],
            "E": ["####.", "#....", "#....", "###..", "#....", "#....", "####."],
            "X": ["#...#", "#...#", ".#.#.", "..#..", ".#.#.", "#...#", "#...#"],
            "A": [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"],
            "S": [".####", "#....", "#....", ".###.", "....#", "....#", "####."],
        ]
        func word(_ s: String, center cx: Float, z cz: Float, south: Bool) {
            let cell: Float = 0.85
            let letterW = 5 * cell, gap: Float = 1.1
            let total = Float(s.count) * letterW + Float(s.count - 1) * gap
            var x0 = cx - total / 2
            for ch in s {
                if let g = glyphs[ch] {
                    for (ri, row) in g.enumerated() {
                        // Read from the stands on the field side: row 0 is the far edge of the zone from the goal line.
                        let rz = cz + (south ? -1 : 1) * (Float(ri) - 3) * cell
                        var ci = 0
                        let cols = Array(row)
                        while ci < 5 {
                            if cols[ci] == "#" {
                                var cj = ci
                                while cj + 1 < 5 && cols[cj + 1] == "#" { cj += 1 }
                                let ux0 = south ? (cx + (cx - (x0 + Float(cj + 1) * cell))) : x0 + Float(ci) * cell
                                let ux1 = south ? (cx + (cx - (x0 + Float(ci) * cell))) : x0 + Float(cj + 1) * cell
                                ctx.boxesAdded += 1
                                ctx.b.box(min(ux0, ux1), max(ux0, ux1), rz - cell / 2, rz + cell / 2, gy - 0.02, gy + 0.075, .white, tint: 0,
                                          flags: CityBox.small | CityBox.noBottom)
                                ci = cj + 1
                            } else { ci += 1 }
                        }
                    }
                }
                x0 += letterW + gap
            }
        }
        // End zones.
        flat(put(320, -1230, 0), -25, 25, -5, 5, orange)
        flat(put(320, -1130, 0), -25, 25, -5, 5, orange)
        word("TEXAS", center: 320, z: -1230, south: false)
        word("TEXAS", center: 320, z: -1130, south: true)
        // Midfield.
        let mid = put(320, -1180, 0)
        flat(mid, -8, 8, -8, 8, orange, shape: .cylinder, y: 0.06)
        flat(mid, -6.6, 6.6, -6.6, 6.6, CityTint.lightConcrete, shape: .cylinder, y: 0.08)
        flat(mid, -3.4, 3.4, 2.2, 3.8, orange, y: 0.1)
        flat(mid, -0.9, 0.9, -3.6, 2.2, orange, y: 0.1)

        // Goalposts at the back of each end zone.
        func goalPost(_ p: Placer) {
            p.box(-0.18, 0.18, -0.18, 0.18, 0, 3.0, .steel, tint: 12)
            p.box(-0.1, 0.1, -0.1, 0.1, 3.0, 3.35, .steel, tint: 12)
            p.box(-2.9, 2.9, -0.08, 0.08, 3.3, 3.5, .steel, tint: 12)
            p.box(-2.95, -2.75, -0.07, 0.07, 3.5, 9.2, .steel, tint: 12)
            p.box(2.75, 2.95, -0.07, 0.07, 3.5, 9.2, .steel, tint: 12)
        }
        goalPost(put(320, -1239.6, 0).moved(0, 0.5))
        goalPost(put(320, -1119.8, 2).moved(0, 0.5))

        // Sideline tents with benches, a cooler cart and a rack of helmets.
        func tent(_ p: Placer, length: Float) {
            guard p.reserve(-length / 2, length / 2, 0, 3.4, gap: 0.3) else { return }
            p.box(-length / 2, length / 2, 0.15, 0.7, 0, 0.5, .wood, tint: 0)
            p.box(-length / 2, length / 2, 0.0, 0.15, 0, 1.0, .linen, tint: CityTint.lightConcrete, solid: false)
            for u in [-length / 2 + 0.1, 0, length / 2 - 0.1] {
                p.box(u - 0.08, u + 0.08, 3.1, 3.25, 0, 2.7, .steel, tint: CityTint.lightConcrete)
            }
            p.box(-length / 2 - 0.2, length / 2 + 0.2, 0.0, 3.4, 2.7, 2.85, .linen, tint: CityTint.lightConcrete, solid: false)
            p.box(-length / 2 - 0.2, length / 2 + 0.2, 3.25, 3.4, 2.4, 2.85, .linen, tint: orange, solid: false)
            p.box(length / 2 - 2.2, length / 2 - 0.9, 1.4, 2.2, 0, 1.05, .metal, tint: orange)
        }
        tent(put(292.0, -1202, 3), length: 8)
        tent(put(292.0, -1158, 3), length: 8)
        tent(put(348.0, -1202, 1), length: 8)
        tent(put(348.0, -1158, 1), length: 8)

        // Cover pockets on the field: road cases, barriers and crates round the 20 and 40 yard lines, a camera deck each side.
        func pocket(_ cx: Float, _ cz: Float, towardX: Float, size: Int) {
            let t = towardX > cx ? 3 : 1
            let n = size
            for i in 0..<n {
                let dz = (Float(i) - Float(n - 1) / 2) * 3.2
                let pc = put(cx, cz + dz, t)
                let pieces: [KitCover.Piece] = [.jerseyTall, .cratesBig, .jersey, .crates, .barricade, .blocks]
                let piece = pieces[(i + Int(abs(cx + cz)) / 7) % 6]
                _ = KitCover.build(piece, pc, variant: i + Int(abs(cz)), gap: 0.5)
            }
        }
        pocket(303, -1215, towardX: 340, size: 2)
        pocket(337, -1215, towardX: 300, size: 2)
        pocket(310, -1190, towardX: 340, size: 3)
        pocket(330, -1170, towardX: 300, size: 3)
        pocket(303, -1145, towardX: 340, size: 2)
        pocket(337, -1145, towardX: 300, size: 2)
        pocket(320, -1200, towardX: 345, size: 1)
        pocket(320, -1160, towardX: 295, size: 1)
        // Broadcast flight cases and stacked kit: tall cover with open ends, not rooms to get trapped in.
        for (x, z, t, v) in [(310.0, -1172.0, 0, 1), (330.0, -1188.0, 2, 2), (318.0, -1218.0, 0, 3), (322.0, -1142.0, 2, 4)] as [(Float, Float, Int, Int)] {
            _ = KitCover.build(.blocksTall, put(x, z, t), variant: v, gap: 0.8)
        }
        _ = KitCover.build(.scaffold, put(297, -1180, 3), variant: 1, gap: 0.5)
        _ = KitCover.build(.scaffold, put(343, -1190, 1), variant: 2, gap: 0.5)

        // The stage at the north end zone.
        _ = KitPark.smallStage(put(337, -1241.3, 0), width: 14, depth: 6, wall: CityTint.limestone, canopy: orange)
        // Broadcast trucks flanking the tunnel at the south end.
        for (x, k, t) in [(299.0, KitVehicles.Kind.boxTruck, 2), (306.5, .van, 2), (341.0, .boxTruck, 2), (333.5, .van, 2)] as [(Float, KitVehicles.Kind, Int)] {
            _ = KitVehicles.build(k, put(x, -1118.8, t), color: 2, gap: 0.3)
        }
        // Light towers at the north corners, tall thin cover.
        func lightTower(_ p: Placer) {
            guard p.reserve(-0.4, 0.4, -0.4, 0.4, gap: 0.3) else { return }
            p.box(-0.35, 0.35, -0.35, 0.35, 0, 24, .steel, tint: CityTint.darkConcrete)
            p.box(-3.2, 3.2, -0.5, 0.5, 24, 27, .linen, tint: CityTint.lightConcrete, solid: false)
            p.box(-3.2, 3.2, -0.5, 0.5, 27, 27.3, .steel, tint: CityTint.darkConcrete, solid: false)
            p.beam(float3(-2.5, 24, 0), float3(0, 20, 0), radius: 0.05, .steel, tint: CityTint.darkConcrete)
            p.beam(float3(2.5, 24, 0), float3(0, 20, 0), radius: 0.05, .steel, tint: CityTint.darkConcrete)
        }
        lightTower(put(291, -1239, 0))
        lightTower(put(349, -1239, 0))

        // Loot: sidelines, the stage, the tunnel mouth.
        for (x, z) in [(296.0, -1180.0), (344.0, -1180.0), (312.0, -1232.0), (328.0, -1232.0), (320, -1148), (310, -1127), (330, -1127)] as [(Float, Float)] {
            put(x, z, 0).loot(0, 0, tier: 2)
        }

        // The open end: gate piers, a plaza with ticket kiosks, queue barriers and banners.
        let gate = ctx.outdoors(320, -1108, turn: 2)
        _ = KitPark.parkEntrance(gate, width: 36, tint: CityTint.limestone, sign: orange)
        _ = KitStreet.plaza(ctx, rect: WRect(292, 348, -1106, -1076))
        KitCivic.arrangeFlagPlaza(ctx, x: 320, z: -1050, turn: 2)
        for k in 0..<2 {
            let sx: Float = k == 0 ? 296 : 344
            _ = KitStreet.kiosk(ctx.outdoors(sx, -1098, turn: 2), width: 2.8, depth: 2.2, tint: orange, door: 1)
            for j in 0..<4 {
                _ = KitStreet.crowdBarrier(ctx.outdoors(sx + (k == 0 ? 6.5 : -6.5), -1094 + Float(j) * 3.4, turn: k == 0 ? 3 : 1), length: 2.3)
            }
        }
    }

    // MARK: the Main Building, the South Mall and the Tower

    func mall() {
        guard let main = byId[284] else { return }
        let s = main.spec
        let southDoor = main.doors.first { outward(main, $0) == 0 } ?? float3(0, 0, s.z1)
        let cx = southDoor.x
        // A columned portico across the south front, leaving a gap on the door, with flagpoles at either end.
        let porch = ctx.outdoors(cx, s.z1 + 0.4, turn: 0)
        _ = KitCivic.colonnade(porch, count: 6, spacing: 3.6, height: 6.0)
        _ = KitCivic.flagpole(ctx.outdoors(cx - 16, s.z1 + 3, turn: 0), height: 12, flags: [.usa, .texas])
        _ = KitCivic.flagpole(ctx.outdoors(cx + 14, s.z1 + 3, turn: 0), height: 12, flags: [.orange])

        // Lamps, benches and bins down the central walk.
        for k in 0..<6 {
            let z = -1170 + Float(k) * 22
            for side: Float in [-1, 1] {
                let p = ctx.outdoors(side * 5.6, z, turn: side < 0 ? 3 : 1)
                _ = KitStreet.lampPost(p, height: 4.2, branches: 3)
                let b = ctx.outdoors(side * 6.4, z + 11, turn: side < 0 ? 3 : 1)
                _ = KitCivic.stoneBench(b, length: 2.2)
                if k % 2 == 0 { _ = KitStreet.trashBin(ctx.outdoors(side * 6.2, z + 15, turn: side < 0 ? 3 : 1)) }
            }
        }
        // Statues, memorials and hedge pockets to fight round on the lawns.
        for side: Float in [-1, 1] {
            let face = side < 0 ? 3 : 1
            _ = KitCivic.monument(ctx.outdoors(side * 22, -1157, turn: face))
            _ = KitCivic.monument(ctx.outdoors(side * 22, -1098, turn: face))
            KitCivic.arrangeMemorial(ctx, x: side * 24, z: -1128, turn: face)
            for (hx, hz) in [(14.0, -1175.0), (13.0, -1139.0), (15.0, -1115.0), (13.0, -1083.0), (28.0, -1068.0), (27.0, -1175.0)] as [(Float, Float)] {
                let jx = ctx.rng.range(-1.5, 1.5)
                _ = KitStreet.hedgePlanter(ctx.outdoors(side * (hx + jx), hz, turn: face), length: 3.0)
                _ = KitStreet.hedgePlanter(ctx.outdoors(side * (hx + jx), hz + 4, turn: face), length: 2.4)
                _ = KitStreet.planterBox(ctx.outdoors(side * (hx + jx) + side * 2.5, hz + 2, turn: face), length: 2.0)
            }
            // The foot of the Mall: benches round the fountain, bike racks.
            _ = KitCivic.stoneBench(ctx.outdoors(side * 13.5, -1039, turn: face), length: 2.2)
            _ = KitStreet.bikeRack(ctx.outdoors(side * 20, -1028, turn: 2), loops: 6, bikes: 3)
            _ = KitStreet.bikeRack(ctx.outdoors(side * 30, -1060, turn: face), loops: 6, bikes: 3)
            _ = KitCivic.stoneBench(ctx.outdoors(side * 6, -1027, turn: 2), length: 2.2)
        }
        // A welcome-week fair on both lawns: vendor tents and food carts facing the walk, with loot on the ground between.
        for side: Float in [-1, 1] {
            let face = side < 0 ? 3 : 1
            for k in 0..<9 {
                let z = -1172 + Float(k) * 12 + ctx.rng.range(-1.5, 1.5)
                let x = side * (11 + Float(k % 2) * 4.5 + ctx.rng.range(-0.8, 0.8))
                if k % 3 == 2 { _ = KitPark.foodCart(ctx.outdoors(x, z, turn: face)) }
                else { _ = KitPark.vendorTent(ctx.outdoors(x, z, turn: face), size: 3, canopy: k % 2 == 0 ? CityTint.burntOrange : KitPark.whitePaint, trim: KitPark.toyOrange) }
                if k % 2 == 1 { lootAt(x - side * 3.4, z + 4, tier: 1) }
            }
        }
        // Fight pockets on the lawns at the foot of the Mall and beside the fountain.
        for (x, z) in [(-20.0, -1082.0), (20.0, -1082.0), (-27.0, -1052.0), (27.0, -1052.0), (-20, -1146), (20, -1146)] as [(Float, Float)] {
            _ = KitCover.cluster(ctx, at: float2(x, z), radius: 6, density: 0.8, style: .urban)
        }
        // Behind the Main Building, the Tower's plaza.
        KitCivic.arrangeFlagPlaza(ctx, x: 0, z: -1254, turn: 0)
        for side: Float in [-1, 1] {
            _ = KitCivic.stoneBench(ctx.outdoors(side * 12, -1240, turn: 2), length: 2.2)
            _ = KitStreet.hedgePlanter(ctx.outdoors(side * 22, -1236, turn: 2), length: 3.2)
            _ = KitStreet.lampPost(ctx.outdoors(side * 18, -1244, turn: 2), height: 4.2, branches: 3)
            _ = KitCivic.balustrade(ctx.outdoors(side * 30, -1226, turn: 2), length: 3.2)
        }
        for (x, z) in [(-14.0, -1262.0), (14.0, -1262.0), (0, -1272), (-26, -1245), (26, -1245), (0, -1190)] as [(Float, Float)] { lootAt(x, z, tier: 2) }
    }

    // MARK: halls

    func hot(_ r: BuildingRecord) -> Bool {
        length(r.center - heart) < 150 || [284, 285, 286, 287, 288].contains(r.id)
    }

    func roleOf(_ r: BuildingRecord) -> Role {
        switch r.id {
        case 284: return .main
        case 285: return .library
        case 286: return .lecture
        case 287: return .union
        case 288: return .museum
        default: break
        }
        let fl = r.floors.count
        let outer = abs(r.center.x - heart.x) > 105
        if fl >= 4 { return outer ? .dorm : .lab }
        if fl == 3 { return [Role.lecture, .classrooms, .admin][r.id % 3] }
        return [Role.lecture, .classrooms, .admin, .library][r.id % 4]
    }

    /// One room of a hall, by what the hall is for.
    func hallRoom(_ role: Role, _ room: DecorRoom, floor f: Int, front: Bool) {
        switch role {
        case .main:
            switch f {
            case 0: if front { KitCivic.furnishLobby(room, ctx); KitCivic.furnishMuseum(room, ctx) } else { KitCivic.furnishMuseum(room, ctx) }
            case 1: front ? KitOffice.furnishOpenOffice(room, ctx) : KitOffice.furnishMeetingRoom(room, ctx)
            case 2: front ? KitCivic.furnishLibrary(room, ctx) : KitCivic.furnishChamber(room, ctx)
            default: front ? KitCivic.furnishLectureHall(room, ctx) : KitCivic.furnishClassroom(room, ctx)
            }
        case .library:
            if f == 0 { front ? KitCivic.furnishLobby(room, ctx) : KitCivic.furnishLibrary(room, ctx) }
            else if f == 2 && !front { KitOffice.furnishMeetingRoom(room, ctx) }
            else { KitCivic.furnishLibrary(room, ctx) }
        case .union:
            switch f {
            case 0: front ? KitHome.furnishLounge(room, ctx, lean: true) : KitKitchen.furnishCafeteria(room, ctx)
            case 1: front ? KitNightlife.furnishPoolHall(room, ctx) : KitKitchen.furnishRestaurant(room, ctx)
            default: front ? KitKitchen.furnishDiningRoom(room, ctx) : KitOffice.furnishMeetingRoom(room, ctx)
            }
        case .museum:
            if f == 0 { KitCivic.furnishMuseum(room, ctx) }
            else { front ? KitCivic.furnishLectureHall(room, ctx) : KitCivic.furnishMuseum(room, ctx) }
        case .lecture:
            if f == 0 { KitCivic.furnishLectureHall(room, ctx) }
            else if f == 1 { front ? KitCivic.furnishLectureHall(room, ctx) : KitCivic.furnishClassroom(room, ctx) }
            else { front ? KitCivic.furnishClassroom(room, ctx) : KitCivic.furnishHallway(room, ctx) }
        case .classrooms:
            if f == 0 { front ? KitCivic.furnishClassroom(room, ctx) : KitCivic.furnishWaitingRoom(room, ctx) }
            else { front ? KitCivic.furnishClassroom(room, ctx) : KitCivic.furnishLectureHall(room, ctx) }
        case .dorm:
            switch f {
            case 0: front ? KitHome.furnishLounge(room, ctx, lean: true) : KitKitchen.furnishCafeteria(room, ctx)
            default: front ? KitHome.furnishDormitory(room, ctx, lean: true) : KitHome.furnishHome(room, ctx, lean: true)
            }
        case .lab:
            switch f {
            case 0: front ? KitIndustrial.furnishWorkshop(room, ctx) : KitOffice.furnishOpenOffice(room, ctx)
            case 1: front ? KitOffice.furnishCubicleFarm(room, ctx) : KitOffice.furnishMeetingRoom(room, ctx)
            default: front ? KitIndustrial.furnishWorkshop(room, ctx) : KitOffice.furnishOpenOffice(room, ctx)
            }
        case .admin:
            switch f {
            case 0: front ? KitCivic.furnishWaitingRoom(room, ctx) : KitOffice.furnishOpenOffice(room, ctx)
            case 1: KitOffice.furnishOpenOffice(room, ctx)
            default: front ? KitOffice.furnishMeetingRoom(room, ctx) : KitOffice.furnishBreakroom(room, ctx)
            }
        }
    }

    /// The legacy blocks of the half of a floor that is not furnished.
    func plainPart(_ r: BuildingRecord, floor f: DecorFloor, part: Int, of n: Int) {
        guard n > 1, let div = f.divider else { plainFloor(r, f); return }
        let flags = CityBox.solid | CityBox.detail | CityBox.interior
        for l in f.legacy {
            let mid = (l.rect.b0 + l.rect.b1) / 2
            guard (mid < div.b ? 0 : 1) == part else { continue }
            let w = r.worldRect(l.rect)
            ctx.b.box(w.x0, w.x1, w.z0, w.z1, f.y, f.y + l.height, l.metal ? .metal : .wood, tint: l.metal ? CityTint.lightConcrete : 0, flags: flags)
        }
    }

    /// The halls, furnished in passes of priority until the section's budget runs out: the Main Building and the Mall
    /// buildings first, then every hall's front ground room, then the ground rooms nearest the Tower, then upper floors.
    /// Whatever the budget doesn't reach keeps its plain blocks.
    func civicBuildings() {
        let halls = ctx.buildings.filter { $0.purpose == .civic }.sorted { $0.id < $1.id }
        let specialIds = [284, 285, 286, 287, 288]
        let special = halls.filter { specialIds.contains($0.id) }
        let others = halls.filter { !specialIds.contains($0.id) }.sorted { length($0.center - heart) < length($1.center - heart) }
        let near = others.filter { length($0.center - heart) < 190 }
        let far = others.filter { length($0.center - heart) >= 190 }
        let cap = 91_500
        var done = Set<String>()
        func run(_ r: BuildingRecord, _ f: Int, back: Bool) {
            guard f < r.floors.count else { return }
            let n = r.rooms(r.floors[f]).count
            let p = back ? 0 : n - 1
            guard !(back && n == 1) else { return }
            let key = "\(r.id).\(f).\(p)"
            guard !done.contains(key), ctx.boxesAdded < cap, let room = makeRoom(r, f, p) else { return }
            done.insert(key)
            hallRoom(roleOf(r), room, floor: f, front: p == n - 1)
        }
        // 1. The Main Building in full; the Mall halls' ground and first floors.
        for r in special {
            for f in 0..<(r.id == 284 ? r.floors.count : min(2, r.floors.count)) { run(r, f, back: false); run(r, f, back: true) }
        }
        // 2. Every other hall's front room on the ground floor, nearest the Tower first.
        for r in others { run(r, 0, back: false) }
        // 3. The back rooms and first floors near the Tower.
        for r in near { run(r, 0, back: true) }
        for r in near { run(r, 1, back: false) }
        // 4. The Mall halls' upper floors.
        for r in special { for f in 2..<max(2, r.floors.count) { run(r, f, back: false); run(r, f, back: true) } }
        for r in far { run(r, 1, back: false) }
        for r in near { run(r, 1, back: true) }
        for r in others { run(r, 0, back: true) }
        for r in near { run(r, 2, back: false); run(r, 2, back: true) }
        for r in others { run(r, 1, back: true) }
        // Plain blocks wherever nothing was built, and the doors' bikes, benches and lamps.
        for r in halls {
            for f in r.floors.indices {
                let n = r.rooms(r.floors[f]).count
                for p in 0..<n where !done.contains("\(r.id).\(f).\(p)") { plainPart(r, floor: r.floors[f], part: p, of: n) }
            }
            r.furnished = true
        }
    }

    func hallDoors() {
        for r in ctx.buildings where r.purpose == .civic {
            for d in r.doors {
                let t = outward(r, d)
                let base = float2(d.x, d.z)
                let a = at(base, t, out: 3.2, side: 5.5), b = at(base, t, out: 3.2, side: -5.5), c = at(base, t, out: 3.0, side: -9.5)
                _ = KitStreet.bikeRack(KitStreet.sidewalkSpot(ctx, a.x, a.y, turn: t), loops: 4, bikes: 1)
                if r.id % 2 == 0 { _ = KitStreet.bench(KitStreet.sidewalkSpot(ctx, b.x, b.y, turn: t), length: 1.8, tint: CityTint.burntOrange) }
                if r.id % 3 == 0 { _ = KitStreet.streetLamp(KitStreet.sidewalkSpot(ctx, c.x, c.y, turn: t), height: 6.0, arm: 1.2, double: false, banner: CityTint.burntOrange) }
            }
        }
    }

    // MARK: the Drag

    func shopRoom(_ kind: Int, main: Bool, _ room: DecorRoom) {
        switch kind {
        case 0: if main { KitNightlife.furnishMusicVenue(room, ctx) } else { KitNightlife.furnishBar(room, ctx) }
        case 1, 5: if main { KitKitchen.furnishRestaurant(room, ctx) } else { KitKitchen.furnishRestaurantKitchen(room, ctx) }
        case 2, 6:
            if main { _ = KitShop.furnishGiftShop(room, ctx) } else if kind == 2 { KitOffice.furnishBreakroom(room, ctx) } else { KitNightlife.furnishBackroom(room, ctx) }
        case 3: if main { _ = KitShop.furnishBoutique(room, ctx) } else { KitIndustrial.furnishStockroom(room, ctx) }
        case 4: if main { _ = KitShop.furnishGeneralStore(room, ctx) } else { KitIndustrial.furnishStockroom(room, ctx) }
        case 7: if main { KitNightlife.furnishBar(room, ctx) } else { KitNightlife.furnishPoolHall(room, ctx) }
        default: if main { KitNightlife.furnishTaproom(room, ctx) } else { KitNightlife.furnishBackroom(room, ctx) }
        }
    }

    func dragShops() {
        let shops = ctx.buildings.filter { $0.purpose == .shop }.sorted { $0.spec.z0 > $1.spec.z0 }
        for (i, r) in shops.enumerated() {
            let kind = i % 9
            let dp = doorPart(r)
            furnish(r, floors: 2) { room, f, p, n in
                let main = (n == 1) || p == dp
                if f == 0 { shopRoom(kind, main: main, room) } else {
                    // Flats over the shops: one half furnished, the other left plain.
                    if p == 0 && i < 4 { KitHome.furnishHome(room, ctx, lean: true) }
                    else { plainPart(r, floor: room.floor, part: p, of: n) }
                }
            }
            // Pavement in front: tables, a storefront, a queue.
            let z0 = r.spec.z0 + 3, z1 = r.spec.z1 - 3
            let facade = r.spec.x1
            if [0, 1, 5, 7, 8].contains(kind) {
                _ = KitStreet.cafeTerrace(ctx, from: float2(facade + 3.2, z0), to: float2(facade + 3.2, z1), rows: 1)
            } else {
                let mid = (r.spec.z0 + r.spec.z1) / 2
                _ = KitShop.arrangeStorefront(KitStreet.sidewalkSpot(ctx, facade + 0.8, mid, turn: 3), width: min(6, r.spec.z1 - r.spec.z0 - 4), style: [1, 2, 0][i % 3], brand: i)
            }
            KitRooftop.dressFacade(r, ctx, amount: 0.8)
            if let roof = DecorRoof(record: r) {
                KitRooftop.dressRoof(roof, ctx, flavor: [0, 7, 8].contains(kind) ? .lounge : .auto, amount: 1.1)
            }
            // A dumpster out back.
            let back = float2(r.spec.x0 - 3.5, (r.spec.z0 + r.spec.z1) / 2 + (i % 2 == 0 ? 4 : -4))
            _ = KitCover.place(.dumpster, ctx, back.x, back.y, turn: 3, variant: i)
        }
        for k in 0..<6 { lootAt(-266 + ctx.rng.range(-1, 1), -1190 - Float(k) * 38, tier: 1) }
        // A beer garden behind the northmost bar.
        if let bar = shops.first(where: { $0.spec.z0 > -1260 && $0.spec.z0 < -1210 }) {
            _ = KitNightlife.furnishBeerGarden(ctx, x: bar.spec.x0 - 14, z: (bar.spec.z0 + bar.spec.z1) / 2, turn: 3, width: 16, depth: 10)
        }
    }

    // MARK: offices, warehouses and the facilities yard

    func officesAndYards() {
        let offices = ctx.buildings.filter { $0.purpose == .office }.sorted { $0.id < $1.id }
        for (i, r) in offices.enumerated() {
            let up = min(r.floors.count, 2)
            furnish(r, floors: up) { room, f, p, n in
                let front = p == n - 1
                if f == 0 { front ? KitOffice.furnishReception(room, ctx) : KitOffice.furnishOpenOffice(room, ctx) }
                else { (i + p) % 2 == 0 ? KitOffice.furnishCubicleFarm(room, ctx) : KitOffice.furnishOpenOffice(room, ctx) }
            }
            if let roof = DecorRoof(record: r) { KitRooftop.dressRoof(roof, ctx, flavor: .auto, amount: 0.7) }
            KitRooftop.dressFacade(r, ctx, amount: 0.5)
        }
        let sheds = ctx.buildings.filter { $0.purpose == .warehouse }.sorted { $0.id < $1.id }
        for (i, r) in sheds.enumerated() {
            let dp = doorPart(r)
            furnish(r, floors: 1) { room, f, p, n in
                if n == 1 || p == dp { i % 2 == 0 ? KitIndustrial.furnishLoadingBay(room, ctx) : KitIndustrial.furnishWarehouse(room, ctx) }
                else { plainPart(r, floor: room.floor, part: p, of: n) }
            }
            if let roof = DecorRoof(record: r) { KitRooftop.dressRoof(roof, ctx, flavor: .auto, amount: 0.6) }
            KitRooftop.dressFacade(r, ctx, amount: 0.5)
        }
    }

    // MARK: student houses

    func houses() {
        let list = ctx.buildings.filter { $0.purpose == .house }.sorted { $0.id < $1.id }
        for (i, r) in list.enumerated() {
            let dp = doorPart(r)
            furnish(r, floors: 1) { room, f, p, n in
                if n == 1 || p == dp { KitHome.furnishHome(room, ctx, lean: true) } else { plainPart(r, floor: room.floor, part: p, of: n) }
            }
            // A car in the drive for about half of them.
            if let d = r.doors.first, i % 4 == 0 {
                let t = outward(r, d)
                let base = float2(d.x, d.z)
                let at0 = at(base, t, out: 2.5, side: 4.5 + (i % 3 == 0 ? 2 : 0))
                _ = KitVehicles.driveway(ctx, at: at0, turn: t, cars: 1)
            }
            if i % 3 == 0 { _ = KitYard.dressHouseYard(ctx, house: r, density: 0.35) }
        }
    }

    // MARK: streets

    func streets() {
        // Guadalupe, both sidewalks, and the bus stops.
        KitStreet.dressSidewalk(ctx, from: float2(-244.5, -1010), to: float2(-244.5, -1480), density: 0.8)
        KitStreet.dressSidewalk(ctx, from: float2(-265.5, -1040), to: float2(-265.5, -1480), density: 0.6)
        for z: Float in [-1175, -1330, -1430] {
            _ = KitStreet.busStop(ctx, at: float2(-244.5, z), toward: float2(-1, 0))
        }
        // Cars at the kerb and food trucks along the campus side.
        let roadWas = ctx.space.allowRoad
        ctx.space.allowRoad = true
        _ = KitVehicles.curbParking(ctx, from: float2(-262.5, -1470), to: float2(-262.5, -1045), density: 0.5)
        _ = KitVehicles.foodTruckRow(ctx, from: float2(-248, -1160), to: float2(-248, -1260), serviceSide: 1)
        ctx.space.allowRoad = roadWas
        // MLK along the south edge.
        KitStreet.dressSidewalk(ctx, from: float2(90, -1012.5), to: float2(520, -1012.5), density: 0.7)
        KitStreet.dressSidewalk(ctx, from: float2(90, -987.5), to: float2(520, -987.5), density: 0.5)
        _ = KitStreet.streetCorner(ctx, at: float2(165, -1013), toward: float2(1, 1))
        _ = KitStreet.streetCorner(ctx, at: float2(175, -1013), toward: float2(-1, 1))
        _ = KitStreet.busStop(ctx, at: float2(120, -1012.5), toward: float2(0, 1))
        _ = KitStreet.busStop(ctx, at: float2(440, -1012.5), toward: float2(0, 1))
    }

    // MARK: lots: tailgating, parking and the shuttle depot

    func lots() {
        // Tailgate lots either side of the stadium gate, with tents, grills and food trucks on the lawn between.
        _ = KitVehicles.parkingLot(ctx, area: WRect(235, 288, -1108, -1022), fleet: .everyday, fill: 0.7, maxVehicles: 60)
        _ = KitVehicles.parkingLot(ctx, area: WRect(352, 440, -1108, -1022), fleet: .everyday, fill: 0.7, maxVehicles: 80)
        _ = KitVehicles.foodTruckRow(ctx, from: float2(296, -1030), to: float2(344, -1030), serviceSide: -1)
        for k in 0..<7 {
            let x = 294 + Float(k) * 9 + ctx.rng.range(-1.5, 1.5), z = -1068 + ctx.rng.range(-4, 4)
            _ = KitPark.vendorTent(ctx.outdoors(x, z, turn: k % 4), size: 3, canopy: k % 2 == 0 ? KitPark.whitePaint : CityTint.burntOrange, trim: KitPark.toyOrange)
            if k % 2 == 0 { _ = KitYard.kettleGrill(ctx.outdoors(x + 3.5, z + 1.5, turn: 2)) }
        }
        for k in 0..<6 { lootAt(298 + Float(k) * 9, -1060 + ctx.rng.range(-5, 5), tier: 1) }
        _ = KitPark.barbecueArea(ctx, at: float2(230, -1040), turn: 0)
        _ = KitPark.barbecueArea(ctx, at: float2(396, -1050), turn: 0)
        // Intramural fields east of the stadium: a ball field and a park lawn.
        if let at = KitPark.findSpot(ctx, in: WRect(390, 510, -1280, -1130), u: -11...11, v: -2...20) {
            _ = KitPark.ballfield(ctx, at: at)
        }
        _ = KitPark.dressPark(ctx, rect: WRect(390, 510, -1280, -1130), density: 0.6)
        if let at = KitPark.findSpot(ctx, in: WRect(-150, 150, -1470, -1420), u: -7...7, v: -0.8...20.8) {
            _ = KitPark.courtYard(ctx, at: at)
        }
        // The office park's lots and the facilities yard with the campus shuttles.
        _ = KitVehicles.parkingLot(ctx, area: WRect(200, 520, -984, -975), fleet: .everyday, fill: 0.55, maxVehicles: 60)
        _ = KitVehicles.busDepot(ctx, area: WRect(630, 770, -900, -848), fill: 0.7)
    }

    // MARK: campus scenes on the lawns

    func scenes() {
        let region = WRect(-250, 275, -1480, -1030)
        var z = region.z0
        while z < region.z1 {
            var x = region.x0
            while x < region.x1 {
                let px = x + ctx.rng.range(-8, 8), pz = z + ctx.rng.range(-8, 8)
                x += 26
                guard isOpen(px, pz), ctx.rng.chance(0.45) else { continue }
                let roll = ctx.rng.float()
                let c = float2(px, pz)
                if ctx.rng.chance(0.35) { lootAt(px, pz, tier: 1) }
                if roll < 0.2 { _ = KitPark.picnicGrove(ctx, at: c, radius: 6) }
                else if roll < 0.34 { _ = KitPark.fountainGarden(ctx, at: c, radius: 7) }
                else if roll < 0.52 { _ = KitCover.cluster(ctx, at: c, radius: 7, density: 0.7, style: .urban) }
                else if roll < 0.74 { _ = KitStreet.cluster(ctx, at: c, radius: 8) }
                else if roll < 0.88 { _ = KitYard.cluster(ctx, at: c, radius: 6) }
                else { KitCivic.arrangeMemorial(ctx, x: px, z: pz, turn: ctx.rng.int(4)) }
            }
            z += 26
        }
        // The student neighbourhood east of I-35: a few pockets of cover and rest stops on the open lots.
        z = -1700
        while z < -1020 {
            var x: Float = 612
            while x < 880 {
                let px = x + ctx.rng.range(-8, 8), pz = z + ctx.rng.range(-8, 8)
                x += 34
                guard isOpen(px, pz), ctx.rng.chance(0.16) else { continue }
                let c = float2(px, pz)
                switch ctx.rng.int(3) {
                case 0: _ = KitCover.cluster(ctx, at: c, radius: 7, density: 0.7, style: .urban)
                case 1: _ = KitStreet.cluster(ctx, at: c, radius: 8)
                default: _ = KitYard.cluster(ctx, at: c, radius: 6)
                }
            }
            z += 34
        }
    }

    // MARK: pictures

    func showcases() {
        ctx.showcase(float3(0, ctx.ground(0, -1050) + 2.2, -1050), looking: float3(0, ctx.ground(0, -1200) + 25, -1225), "mall to the tower")
        if let main = byId[284], let room = main.room(floor: 0, part: 1) {
            let rr = room.rect
            ctx.showcase(main.world(rr.a0 + 8, rr.b0 + 1.2, room.y + 1.65), looking: main.world(rr.a1 - 8, rr.b1 - 1, room.y + 1.0), "main building lobby")
        }
        if let lib = byId[285], let room = lib.room(floor: 1, part: 0) {
            let rr = room.rect
            ctx.showcase(lib.world(rr.a0 + 1.2, rr.b0 + 1.2, room.y + 1.65), looking: lib.world(rr.a1 - 3, rr.b1 - 1, room.y + 1.0), "library stacks")
        }
        ctx.showcase(float3(311, ctx.ground(311, -1108) + 1.7, -1108), looking: float3(320, ctx.ground(320, -1210) + 2, -1210), "stadium from the gate")
        ctx.showcase(float3(320, ctx.ground(320, -1050) + 90, -1000), looking: float3(320, ctx.ground(320, -1180), -1180), "stadium from the air")
        ctx.showcase(float3(0, ctx.ground(0, -1000) + 110, -1000), looking: float3(0, ctx.ground(0, -1200), -1200), "campus from the air")
        if let shop = byId[335] {
            let rf = shop.roofY + 1.7
            ctx.showcase(float3(shop.spec.x0 + 4, rf, shop.spec.z0 + 4), looking: float3(shop.spec.x1 - 5, shop.roofY + 0.8, shop.spec.z1 - 5), "drag roof")
        }
        if let house = ctx.buildings.filter({ $0.purpose == .house }).sorted(by: { $0.id < $1.id }).dropFirst(3).first, let room = house.room(floor: 0, part: doorPart(house)) {
            let rr = room.rect
            ctx.showcase(house.world(rr.a0 + 0.8, rr.b0 + 0.8, room.y + 1.65), looking: house.world(rr.a1 - 1, rr.b1 - 1, room.y + 0.9), "student house")
        }
        ctx.showcase(float3(300, ctx.ground(300, -1160) + 14, -1160), looking: float3(330, ctx.ground(330, -1200), -1210), "stadium from the stands")
        ctx.showcase(float3(320, ctx.ground(320, -1000) + 2, -1000), looking: float3(320, ctx.ground(320, -1070) + 1, -1070), "tailgate lawn")
        ctx.showcase(float3(-244, ctx.ground(-244, -1150) + 1.7, -1150), looking: float3(-268, ctx.ground(-268, -1230) + 2, -1230), "the drag")
        if let u = byId[287], let room = u.room(floor: 0, part: 1) {
            let rr = room.rect
            ctx.showcase(u.world(rr.a0 + 1.2, rr.b0 + 1.2, room.y + 1.65), looking: u.world(rr.a1 - 4, rr.b1 - 1, room.y + 1.0), "union lounge")
        }
    }
}
