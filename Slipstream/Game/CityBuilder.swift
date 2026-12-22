import Foundation
import simd

/// Which wall of a building: north is -Z.
enum Side: CaseIterable {
    case north, south, west, east
}

enum RoofKind {
    /// Flat, with a parapet; stairs come up through it if the building has roof access.
    case flat
    /// Pitched, ridge along the long side.
    case gable
}

/// A building that can be walked into: floors, stairs, windows and doors.
struct BuildingSpec {
    var x0: Float, x1: Float, z0: Float, z1: Float
    var floors = 1
    var facade: Facade = .apartment
    var wallMat: CityMat = .plaster
    var wallTint: UInt8 = 16
    var floorMat: CityMat = .floor
    var roof: RoofKind = .flat
    var roofMat: CityMat = .cinder
    var roofTint: UInt8 = CityTint.tar
    var roofAccess = true
    var doors: [Side] = [.south]
    var lootTier = 1
    var lootPerFloor: ClosedRange<Int> = 1...3
    var glass: UInt8 = 0
    var furnish = true
    /// What it is, when the map knows better than the facade does ("bar", "school", "garage"...). Decorators read it.
    var tag = ""
}

/// Puts a city together: boxes, buildings, trees and loot, checked against the ground and each other.
final class CityBuilder {
    let city: CityModel
    let terrain: Terrain
    var rng: SplitMix
    var loot: [LootSpot] = []
    /// How many buildings have been put up: each one's loot spots carry its number.
    var buildingCount: Int32 = 0
    /// Every building with insides, as built: what the decorating pass (`Decor/`) furnishes.
    var records: [BuildingRecord] = []
    /// Boxes that stand for a row of things on a shelf (`Interiors.goods`), by index: 1 for goods, 2 for books.
    var goods: [Int: UInt8] = [:]
    /// What each building is made of, part by part (`Structure.swift`): every box it puts up carries its part.
    var structure = StructureRecorder()
    /// What each square metre of the city is taken by: 0 free, 1 road, 2 building, 3 kept open (park, water, plaza).
    var occ: [UInt8]
    let occSize: Int

    static let wall: Float = 0.3

    init(city: CityModel, terrain: Terrain, seed: UInt64) {
        self.city = city
        self.terrain = terrain
        rng = SplitMix(seed)
        occSize = Int(city.half * 2)
        occ = [UInt8](repeating: 0, count: occSize * occSize)
    }

    @inline(__always) func ground(_ x: Float, _ z: Float) -> Float { terrain.height(x, z) }

    // MARK: occupancy

    private func occRange(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) -> (Int, Int, Int, Int)? {
        let i0 = Swift.max(0, Int((x0 + city.half).rounded(.down))), i1 = Swift.min(occSize - 1, Int((x1 + city.half).rounded(.up)) - 1)
        let j0 = Swift.max(0, Int((z0 + city.half).rounded(.down))), j1 = Swift.min(occSize - 1, Int((z1 + city.half).rounded(.up)) - 1)
        guard i0 <= i1, j0 <= j1 else { return nil }
        return (i0, i1, j0, j1)
    }

    /// Whether nothing has taken any of the rectangle.
    func isFree(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) -> Bool {
        guard x0 > -city.half + 2, x1 < city.half - 2, z0 > -city.half + 2, z1 < city.half - 2 else { return false }
        guard let (i0, i1, j0, j1) = occRange(x0, x1, z0, z1) else { return false }
        for j in j0...j1 {
            for i in i0...i1 where occ[j * occSize + i] != 0 { return false }
        }
        return true
    }

    func take(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ v: UInt8) {
        guard let (i0, i1, j0, j1) = occRange(x0, x1, z0, z1) else { return }
        for j in j0...j1 {
            for i in i0...i1 { occ[j * occSize + i] = Swift.max(occ[j * occSize + i], v) }
        }
    }

    func occupancy(_ x: Float, _ z: Float) -> UInt8 {
        let i = Int((x + city.half).rounded(.down)), j = Int((z + city.half).rounded(.down))
        guard i >= 0, j >= 0, i < occSize, j < occSize else { return 3 }
        return occ[j * occSize + i]
    }

    /// Lowest and highest ground under a rectangle.
    func groundRange(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float) -> (lo: Float, hi: Float) {
        var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
        let nx = Swift.max(2, Int((x1 - x0) / 3) + 2), nz = Swift.max(2, Int((z1 - z0) / 3) + 2)
        for j in 0..<nz {
            for i in 0..<nx {
                let h = ground(x0 + (x1 - x0) * Float(i) / Float(nx - 1), z0 + (z1 - z0) * Float(j) / Float(nz - 1))
                lo = Swift.min(lo, h)
                hi = Swift.max(hi, h)
            }
        }
        return (lo, hi)
    }

    // MARK: boxes

    @discardableResult
    func box(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, tint: UInt8 = 0,
             flags: UInt8 = CityBox.solid, facade: UInt8 = 0, shape: CityShape = .box, facadeTop: Float = 0, walk: WalkThrough? = nil) -> Int {
        guard x1 > x0 + 0.001, z1 > z0 + 0.001, y1 > y0 + 0.001 else { return -1 }
        city.boxes.append(CityBox(min: float3(x0, y0, z0), max: float3(x1, y1, z1), mat: mat, tint: tint, facade: facade, flags: flags,
                                  shape: shape, facadeTop: facadeTop, walk: walk, part: structure.current))
        return city.boxes.count - 1
    }

    /// What `body` puts up is one of the map's fixtures (a zipline's pole, platform and steps, a jump tower): left whole,
    /// never a piece that breaks (`StructurePieces.swift`).
    func fixture(_ body: () -> Void) {
        let n = city.boxes.count
        body()
        for b in city.boxes[n...] { structure.keep.append(b.aabb) }
    }

    func beam(_ a: float3, _ b: float3, radius: Float, _ mat: CityMat, tint: UInt8 = 0, walk: WalkThrough? = nil) {
        // (A street light's go with it: `StreetLights.swift`. Any other's part is found once the city is built.)
        city.beams.append(CityBeam(a: a, b: b, radius: radius, mat: mat, tint: tint, walk: walk, part: PartID.isLight(structure.current) ? structure.current : 0))
    }

    func tree(_ x: Float, _ z: Float, kind: UInt8, scale: Float) {
        city.trees.append(CityTree(position: float3(x, treeFoot(x, z, kind: kind, scale: scale), z), kind: kind, scale: scale, yaw: rng.range(0, 2 * .pi)))
    }

    /// Whether a tree has room for its trunk's foot: nothing built or put there already, and no other such tree.
    func roomForTree(_ x: Float, _ z: Float, kind: TreeSpecies, scale: Float) -> Bool {
        let r = kind.room * scale
        guard r > 0 else { return true }
        for k in 0..<16 {
            let a = Float(k) * .pi / 8, q = r * (k % 2 == 0 ? 1 : 0.55)
            if occupancy(x + cos(a) * q, z + sin(a) * q) != 0 { return false }
        }
        for p in city.props where abs(p.position.x - x) < r + 2 && abs(p.position.z - z) < r + 2 { return false }
        for t in city.trees where t.kind == kind.rawValue && length(float2(t.position.x - x, t.position.z - z)) < (r + kind.room * t.scale) * 0.8 && t.position.x != x { return false }
        return true
    }

    /// Where a tree's trunk stands: a little under the lowest ground round its foot, so on a slope the downhill side of
    /// the trunk and its roots go into the hill too.
    func treeFoot(_ x: Float, _ z: Float, kind: UInt8, scale: Float) -> Float {
        if RockSeat.off { return ground(x, z) - 0.15 }
        let r = (TreeSpecies(rawValue: kind) ?? .liveOak).footRadius * scale
        var lo = ground(x, z)
        for k in 0..<8 {
            let a = Float(k) * .pi / 4
            lo = Swift.min(lo, ground(x + cos(a) * r, z + sin(a) * r))
        }
        return lo - 0.12
    }

    /// Whether a rock model can sit at a place with enough of it above ground (`RockSeat`).
    func rockFits(_ name: String, _ x: Float, _ z: Float, yaw: Float, scale: Float) -> Bool {
        RockSeat.fits(name, x, z, yaw: yaw, scale: scale) { self.ground($0, $1) }
    }

    /// A model. It collides as the shape it is drawn (`CityModel.addCollision`), unless `walk` says it can be walked
    /// through; `solidSize` adds a box of collision as well, there while the city is laid out.
    func prop(_ name: String, _ x: Float, _ z: Float, y: Float? = nil, yaw: Float = 0, scale: Float = 1, solidSize: float3? = nil, walk: WalkThrough? = nil) {
        // A barrel is the barrels' own (`Barrels.swift`): shot, shoved and blown up, so it is none of the city's props,
        // which are drawn and walked into as part of it and never move (nor its box of collision).
        if walk == nil && Game.isBarrel(name) {
            city.barrelProps.append(PropPlacement(name: name, position: float3(x, y ?? ground(x, z), z), yaw: yaw, scale: scale, walk: nil))
            return
        }
        var index = city.propModels.firstIndex(of: name)
        if index == nil {
            city.propModels.append(name)
            index = city.propModels.count - 1
        }
        var py = y ?? ground(x, z)
        var solidSize = solidSize
        // Rocks are let down into the ground until it meets them all round, whatever height they were asked for; their
        // collision goes from there to most of their height.
        if let seat = RockSeat.seat(name, x, z, yaw: yaw, scale: scale, ground: { self.ground($0, $1) }) {
            py = seat.y
            if var s = solidSize {
                s.y = seat.height * 0.85 / scale
                if let m = RockSeat.models[name], name.hasPrefix("ls_ledge") { s.x = m.half.x * 1.6; s.z = m.half.y * 1.6 }
                solidSize = s
            }
        }
        city.props.append(CityProp(model: UInt16(index!), position: float3(x, py, z), yaw: yaw, scale: scale, walk: walk))
        if let s = solidSize {
            // Turned a quarter turn, the footprint swaps.
            let quarter = Int((yaw / (.pi / 2)).rounded()) & 1 == 1
            let hx = (quarter ? s.z : s.x) * 0.5 * scale, hz = (quarter ? s.x : s.z) * 0.5 * scale
            box(x - hx, x + hx, z - hz, z + hz, py, py + s.y * scale, .concrete, flags: CityBox.solid | CityBox.hidden)
        }
    }

    func addLoot(_ p: float3, tier: Int, building: Int32 = -1, floor: Int16 = 0) {
        loot.append(LootSpot(position: p, tier: tier, building: building, floor: floor))
    }

    // MARK: walls with holes

    /// A wall along x (at z from `w0` to `w1`) or along z (at x from `w0` to `w1`), running from `lo` to `hi` along its
    /// length and from `y0` to `y1`, with rectangular openings (along-start, along-end, bottom, top).
    /// With `part`, a building's wall is put up as parts that can each be brought down (`Structure.swift`): every stretch
    /// between openings its own pier (more than one where it is long), and what is over and under each opening one
    /// spandrel. The boxes are the same, only cut where a long pier is.
    func wall(alongX: Bool, w0: Float, w1: Float, lo: Float, hi: Float, y0: Float, y1: Float, openings: [(Float, Float, Float, Float)],
              _ mat: CityMat, tint: UInt8, flags: UInt8, part: PartInfo? = nil) {
        func piece(_ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float) {
            guard a1 > a0 + 0.01, b1 > b0 + 0.01 else { return }
            if alongX { box(a0, a1, w0, w1, b0, b1, mat, tint: tint, flags: flags) } else { box(w0, w1, a0, a1, b0, b1, mat, tint: tint, flags: flags) }
        }
        func pier(_ a0: Float, _ a1: Float) {
            guard let part else { return piece(a0, a1, y0, y1) }
            guard a1 > a0 + 0.01, y1 > y0 + 0.01 else { return }
            let n = Swift.max(1, Int(((a1 - a0) / StructureRecorder.longestPier).rounded(.up)))
            for k in 0..<n {
                structure.current = structure.add(part)
                piece(a0 + (a1 - a0) * Float(k) / Float(n), k == n - 1 ? a1 : a0 + (a1 - a0) * Float(k + 1) / Float(n), y0, y1)
            }
        }
        var cursor = lo
        for o in openings.sorted(by: { $0.0 < $1.0 }) {
            let u0 = Swift.max(o.0, lo), u1 = Swift.min(o.1, hi)
            guard u1 > u0 else { continue }
            pier(cursor, u0)
            if var p = part, u1 > u0 + 0.01, Swift.max(y0, o.2) > y0 + 0.01 || y1 > Swift.min(y1, o.3) + 0.01 {
                if p.kind == .pier { p.kind = .spandrel }
                structure.current = structure.add(p)
            }
            piece(u0, u1, y0, Swift.max(y0, o.2))
            piece(u0, u1, Swift.min(y1, o.3), y1)
            cursor = u1
        }
        pier(cursor, hi)
    }

    // MARK: buildings that can be entered

    /// Builds a building with insides. Returns the height of its ground floor, or nil if the ground is too uneven.
    @discardableResult
    func building(_ s: BuildingSpec) -> Float? {
        let buildingID = buildingCount
        buildingCount += 1
        let t = CityBuilder.wall
        let style = s.facade.style
        let fh = style.fh
        let (glo, ghi) = groundRange(s.x0 - 1, s.x1 + 1, s.z0 - 1, s.z1 + 1)
        guard ghi - glo < 3.5 else { return nil }
        let base = ghi + 0.25
        let n = s.floors
        let alongX = s.x1 - s.x0 >= s.z1 - s.z0
        // Its parts, from the ground up (`Structure.swift`): the foundation first, which never comes down.
        let structureIndex = structure.beginBuilding(x0: s.x0, x1: s.x1, z0: s.z0, z1: s.z1, base: base, fh: style.fh, storeys: n, alongX: alongX,
                                                     wallMat: s.wallMat)
        func part(_ kind: PartKind, storey: Int, side: UInt8 = 255) -> PartInfo {
            PartInfo(building: structureIndex, kind: kind, storey: UInt8(clamping: storey), side: side)
        }
        let foundationPart = structure.add(part(.foundation, storey: 0))
        structure.current = foundationPart
        let parapet: Float = s.roof == .flat ? 1.0 : 0
        let wallTop = base + Float(n) * fh + parapet
        let interior = CityBox.detail | CityBox.interior
        let solidDetail = CityBox.solid | CityBox.detail

        // Local frame: a along the long side, b across it.
        let A0 = alongX ? s.x0 : s.z0, A1 = alongX ? s.x1 : s.z1
        let B0 = alongX ? s.z0 : s.x0, B1 = alongX ? s.z1 : s.x1
        func lbox(_ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, tint: UInt8 = 0, flags: UInt8) {
            if alongX { box(a0, a1, b0, b1, y0, y1, mat, tint: tint, flags: flags) } else { box(b0, b1, a0, a1, y0, y1, mat, tint: tint, flags: flags) }
        }

        // Foundation, whose top is the ground floor, and the finish laid on it.
        box(s.x0, s.x1, s.z0, s.z1, glo - 0.6, base, .concrete, tint: CityTint.darkConcrete, flags: CityBox.solid | CityBox.noBottom)
        box(s.x0 + t, s.x1 - t, s.z0 + t, s.z1 - t, base, base + 0.02, s.floorMat, flags: interior | CityBox.noBottom)

        // Stairs: two lanes against the far long wall at the A0 end, switching back each floor.
        let rise: Float = fh / (fh / 0.2).rounded()
        let steps = Int((fh / rise).rounded())
        let tread: Float = 0.28
        let run = Float(steps) * tread
        let laneW: Float = 1.2
        let hasStairs = n >= 2 || (s.roof == .flat && s.roofAccess)
        let aS = A0 + t + 1.2, aE = aS + run
        // The stairs go against the long wall away from the main door.
        let firstDoorB1: Bool
        switch s.doors.first ?? .north {
        case .north, .west: firstDoorB1 = false
        case .south: firstDoorB1 = alongX
        case .east: firstDoorB1 = !alongX
        }
        let stairAtB1 = !firstDoorB1
        let laneA = stairAtB1 ? (B1 - t - laneW, B1 - t) : (B0 + t, B0 + t + laneW)
        let laneB = stairAtB1 ? (B1 - t - 2 * laneW, B1 - t - laneW) : (B0 + t + laneW, B0 + t + 2 * laneW)
        let stairZone = stairAtB1 ? (a0: A0 + t, a1: aE + 1.2, b0: laneB.0, b1: B1 - t) : (a0: A0 + t, a1: aE + 1.2, b0: B0 + t, b1: laneB.1)
        let railB = stairAtB1 ? (laneA.0 - 0.06, laneA.0) : (laneA.1, laneA.1 + 0.06)
        let stairCount = s.roof == .flat && s.roofAccess ? n : n - 1
        if hasStairs {
            for j in 0..<stairCount {
                let y = base + Float(j) * fh
                let lane = j % 2 == 0 ? laneA : laneB
                // (Which way it climbs along the building: its foot and its head, `SupportGraph`.)
                structure.current = structure.add(part(.stair, storey: j, side: j % 2 == 0 ? 5 : 6))
                for k in 0..<steps {
                    let top = y + Float(k + 1) * rise
                    let (a0, a1) = j % 2 == 0 ? (aS + Float(k) * tread, aS + Float(k + 1) * tread) : (aE - Float(k + 1) * tread, aE - Float(k) * tread)
                    lbox(a0, a1, lane.0, lane.1, top - 0.25, top, .concrete, tint: CityTint.lightConcrete, flags: solidDetail | CityBox.interior)
                }
                // A rail on the open side of the lower lane.
                if j % 2 == 0 {
                    lbox(aS + 0.6, aE, railB.0, railB.1, y + 1.0 + Float(steps) * rise * 0.05, y + 1.0 + Float(steps) * rise * 0.05 + 0.08, .steel,
                         flags: CityBox.detail)
                }
            }
        }

        // Floors above the ground, the roof, each with the stairwell lane cut out of it, and each in bays a few metres
        // long that come down one at a time (`Structure.swift`).
        for j in 0..<n {
            let top = base + Float(j + 1) * fh
            let isRoof = j == n - 1
            let mat = isRoof ? s.roofMat : s.floorMat
            let tint = isRoof ? s.roofTint : 0
            let flags: UInt8 = isRoof ? (CityBox.solid | CityBox.detail) : (solidDetail | CityBox.interior)
            let ia0 = A0 + t, ia1 = A1 - t, ib0 = B0 + t, ib1 = B1 - t
            let bays = Swift.max(1, Int(((ia1 - ia0) / StructureRecorder.bay).rounded()))
            let bayParts = (0..<bays).map { _ in structure.add(part(.slab, storey: j)) }
            func edge(_ k: Int) -> Float { k == bays ? ia1 : ia0 + (ia1 - ia0) * Float(k) / Float(bays) }
            func strip(_ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float) {
                for k in 0..<bays {
                    let lo = Swift.max(a0, edge(k)), hi = Swift.min(a1, edge(k + 1))
                    guard hi > lo + 0.001 else { continue }
                    structure.current = bayParts[k]
                    lbox(lo, hi, b0, b1, top - 0.3, top, mat, tint: tint, flags: flags)
                }
            }
            if hasStairs && j < stairCount {
                let lane = j % 2 == 0 ? laneA : laneB
                // Around the hole: the long strip beside it, the ends, and the strip on the other side.
                if lane.0 > ib0 + 0.01 { strip(ia0, ia1, ib0, lane.0) }
                strip(ia0, aS, lane.0, lane.1)
                strip(aE, ia1, lane.0, lane.1)
                if lane.1 < ib1 - 0.01 { strip(ia0, ia1, lane.1, ib1) }
            } else {
                strip(ia0, ia1, ib0, ib1)
            }
        }

        // Outer walls, a floor at a time, with the windows of the facade and the doors cut out.
        var doorPoints: [(Side, Float)] = []
        let windowTop = Float(n) * fh + 1.0
        for side in Side.allCases {
            let xWall = side == .north || side == .south
            let lo = xWall ? s.x0 : s.z0 + t, hi = xWall ? s.x1 : s.z1 - t
            let mid = xWall ? (s.x0 + s.x1) * 0.5 : (s.z0 + s.z1) * 0.5
            let hw = xWall ? (s.x1 - s.x0) * 0.5 : (s.z1 - s.z0) * 0.5
            let (w0, w1): (Float, Float)
            switch side {
            case .north: (w0, w1) = (s.z0, s.z0 + t)
            case .south: (w0, w1) = (s.z1 - t, s.z1)
            case .west: (w0, w1) = (s.x0, s.x0 + t)
            case .east: (w0, w1) = (s.x1 - t, s.x1)
            }
            let centres = style.windowCentres(halfWidth: hw)
            // The door goes where the middle window would, unless the stairs are there: then the nearest window past them.
            var doorAt: Float?
            defer { if let d = doorAt { doorPoints.append((side, mid + d)) } }
            if s.doors.contains(side) {
                var candidates = centres.isEmpty ? [Float(0)] : centres.sorted { abs($0) < abs($1) }
                if !candidates.contains(0) { candidates.insert(0, at: 0) }
                for c in candidates {
                    let at = mid + c
                    // In local coordinates, is the inside of this door in the stairwell?
                    let inA: Float, inB: Float
                    switch side {
                    case .north: (inA, inB) = alongX ? (at, s.z0 + 1.0) : (s.z0 + 1.0, at)
                    case .south: (inA, inB) = alongX ? (at, s.z1 - 1.0) : (s.z1 - 1.0, at)
                    case .west: (inA, inB) = alongX ? (s.x0 + 1.0, at) : (at, s.x0 + 1.0)
                    case .east: (inA, inB) = alongX ? (s.x1 - 1.0, at) : (at, s.x1 - 1.0)
                    }
                    let blocked = hasStairs && inA > stairZone.a0 - 1.0 && inA < stairZone.a1 + 1.0 && inB > stairZone.b0 - 1.4 && inB < stairZone.b1 + 1.0
                    if !blocked && abs(c) + 0.8 + 0.5 < hw {
                        doorAt = c
                        break
                    }
                }
            }
            for f in 0..<n {
                let y0 = base + Float(f) * fh
                let y1 = f == n - 1 ? wallTop : y0 + fh
                var openings: [(Float, Float, Float, Float)] = []
                if style.floorHasWindows(f, height: windowTop) {
                    for c in centres {
                        if f == 0, let d = doorAt, abs(c - d) < style.sp * 0.5 { continue }
                        openings.append((mid + c - style.ww * 0.5, mid + c + style.ww * 0.5, y0 + style.sill, y0 + style.head))
                    }
                }
                if f == 0, let d = doorAt {
                    openings.append((mid + d - 0.8, mid + d + 0.8, y0 - 0.01, y0 + Swift.min(2.5, fh - 0.4)))
                    // Steps up to it from the ground outside.
                    let out: Float = side == .north || side == .west ? -1 : 1
                    let gx = xWall ? mid + d : (side == .west ? s.x0 - 0.8 : s.x1 + 0.8)
                    let gz = xWall ? (side == .north ? s.z0 - 0.8 : s.z1 + 0.8) : mid + d
                    let drop = base - ground(gx, gz)
                    structure.current = foundationPart
                    if drop > 0.28 {
                        let count = Int((drop / 0.24).rounded(.up))
                        for k in 0..<count {
                            let h = base - Float(k + 1) * drop / Float(count + 1)
                            let d0 = Float(k) * 0.32, d1 = Float(k + 1) * 0.32
                            if xWall {
                                let z = side == .north ? s.z0 : s.z1
                                box(mid + d - 1.0, mid + d + 1.0, out < 0 ? z - d1 : z + d0, out < 0 ? z - d0 : z + d1, glo - 0.4, h, .concrete,
                                    tint: CityTint.lightConcrete, flags: CityBox.solid | CityBox.small | CityBox.noBottom)
                            } else {
                                let x = side == .west ? s.x0 : s.x1
                                box(out < 0 ? x - d1 : x + d0, out < 0 ? x - d0 : x + d1, mid + d - 1.0, mid + d + 1.0, glo - 0.4, h, .concrete,
                                    tint: CityTint.lightConcrete, flags: CityBox.solid | CityBox.small | CityBox.noBottom)
                            }
                        }
                    }
                }
                wall(alongX: xWall, w0: w0, w1: w1, lo: lo, hi: hi, y0: y0, y1: y1, openings: openings, s.wallMat, tint: s.wallTint, flags: solidDetail,
                     part: part(.pier, storey: f, side: UInt8(Side.allCases.firstIndex(of: side)!)))
            }
        }
        // The outside as seen from further off: one box with the windows drawn on. It goes with the foundation: once any
        // part of the building is down it is drawn as what still stands instead (`CityMesher`).
        structure.current = foundationPart
        let shellTop = s.roof == .flat ? wallTop : base + Float(n) * fh
        box(s.x0, s.x1, s.z0, s.z1, base, shellTop, s.wallMat, tint: s.wallTint, flags: CityBox.shell | CityBox.noBottom,
            facade: s.facade.rawValue | (s.glass << 4), facadeTop: windowTop)

        // Roof
        var roofLoot: [float3] = []
        var roofUnits: [WRect] = []
        defer {
            records.last?.roofLoot = roofLoot
            records.last?.roofObstacles = roofUnits
        }
        if s.roof == .gable {
            let over: Float = 0.5
            let span = alongX ? s.z1 - s.z0 : s.x1 - s.x0
            // A third of the span makes a house's roof; over a hall thirty or forty metres deep it would stand taller than
            // the walls under it. A big building's roof is pitched lower, no taller than half its walls (a house's, with
            // a span under 11 m, is as it was).
            let ridge = Swift.min(span * 0.32, Swift.max(3.6, Float(n) * fh * 0.5))
            let ey = base + Float(n) * fh
            // Stood on as drawn: the slope collides as the boxes that fill it (`World.settle`), within a few centimetres of
            // it. (It used to stand on three hidden steps as well, whose edges stood up to a metre out of the slope:
            // invisible ledges on every pitched roof, that hid people behind them from bots.)
            // In sections along the ridge, each its own part, which come down one at a time.
            let (r0, r1) = alongX ? (s.x0 - over, s.x1 + over) : (s.z0 - over, s.z1 + over)
            let sections = Swift.max(1, Int(((r1 - r0) / StructureRecorder.roofSection).rounded()))
            for k in 0..<sections {
                let a = r0 + (r1 - r0) * Float(k) / Float(sections), e = k == sections - 1 ? r1 : r0 + (r1 - r0) * Float(k + 1) / Float(sections)
                structure.current = structure.add(part(.roof, storey: n))
                if alongX {
                    box(a, e, s.z0 - over, s.z1 + over, ey, ey + ridge, s.roofMat, tint: s.roofTint, flags: 0, shape: .gableX)
                } else {
                    box(s.x0 - over, s.x1 + over, a, e, ey, ey + ridge, s.roofMat, tint: s.roofTint, flags: 0, shape: .gableZ)
                }
            }
        } else {
            // Something on the roof: units and a hatch housing.
            let roofY = base + Float(n) * fh
            let count = 1 + rng.int(3)
            for _ in 0..<count {
                let w = rng.range(1.2, 2.6), d = rng.range(1.0, 2.0)
                let cx = rng.range(s.x0 + t + 1.5 + w, s.x1 - t - 1.5 - w), cz = rng.range(s.z0 + t + 1.5 + d, s.z1 - t - 1.5 - d)
                // Not over the stair hole.
                let (la, lb) = alongX ? (cx, cz) : (cz, cx)
                if hasStairs && la > stairZone.a0 - w - 1 && la < stairZone.a1 + w + 1 && lb > stairZone.b0 - d - 1 && lb < stairZone.b1 + d + 1 { continue }
                structure.current = structure.add(part(.roofUnit, storey: n))
                box(cx - w * 0.5, cx + w * 0.5, cz - d * 0.5, cz + d * 0.5, roofY, roofY + rng.range(0.9, 1.6), .metal, tint: CityTint.lightConcrete,
                    flags: CityBox.solid | CityBox.small)
                roofUnits.append(WRect(cx - w * 0.5, cx + w * 0.5, cz - d * 0.5, cz + d * 0.5))
            }
            if s.roofAccess {
                // Loot up there, clear of the units and the hole.
                for _ in 0..<(1 + rng.int(2)) {
                    if let p = freeSpot(alongX: alongX, A0: A0 + t + 0.8, A1: A1 - t - 0.8, B0: B0 + t + 0.8, B1: B1 - t - 0.8, y: roofY,
                                        avoid: hasStairs ? [(stairZone.a0, stairZone.a1, stairZone.b0, stairZone.b1)] : []) {
                        addLoot(p, tier: s.lootTier + 1, building: buildingID, floor: Int16(n))
                        roofLoot.append(p)
                    }
                }
            }
        }

        // Inside: a dividing wall with doorways, furniture to hide behind, and loot on the floors.
        let depth = B1 - B0
        let roofY = base + Float(n) * fh
        var roofKeep: [DRect] = []
        if hasStairs && s.roof == .flat && s.roofAccess { roofKeep.append(DRect(stairZone.a0 - 0.6, stairZone.a1 + 0.6, stairZone.b0 - 0.8, stairZone.b1 + 0.8)) }
        let record = BuildingRecord(id: records.count, spec: s, base: base, fh: fh, alongX: alongX,
                                    inner: DRect(A0 + t, A1 - t, B0 + t, B1 - t), roofY: roofY, roofKeepClear: roofKeep,
                                    stairZone: hasStairs ? DRect(stairZone.a0, stairZone.a1, stairZone.b0, stairZone.b1) : nil,
                                    doors: doorPoints.map { side, at in
                                        switch side {
                                        case .north: return float3(at, base, s.z0)
                                        case .south: return float3(at, base, s.z1)
                                        case .west: return float3(s.x0, base, at)
                                        case .east: return float3(s.x1, base, at)
                                        }
                                    })
        records.append(record)
        for f in 0..<n {
            let y = base + Float(f) * fh + (f == 0 ? 0.02 : 0)
            var avoid: [(Float, Float, Float, Float)] = []
            var floor = DecorFloor(index: f, y: y, ceiling: base + Float(f + 1) * fh - 0.3)
            if hasStairs { avoid.append((stairZone.a0 - 0.6, stairZone.a1 + 0.6, stairZone.b0 - 0.8, stairZone.b1 + 0.8)) }
            // In front of the doors.
            for side in s.doors {
                let c: float2
                switch side {
                case .north: c = float2((s.x0 + s.x1) * 0.5, s.z0)
                case .south: c = float2((s.x0 + s.x1) * 0.5, s.z1)
                case .west: c = float2(s.x0, (s.z0 + s.z1) * 0.5)
                case .east: c = float2(s.x1, (s.z0 + s.z1) * 0.5)
                }
                let (a, b) = alongX ? (c.x, c.y) : (c.y, c.x)
                avoid.append((a - 2.5, a + 2.5, b - 3, b + 3))
            }
            if depth >= 10.5 && A1 - A0 >= 12 {
                let bm = (B0 + B1) * 0.5
                // Clear of a door in either end wall: the dividing wall runs down the middle, which is where an end
                // wall's door is, and meeting it would split the doorway into two gaps too narrow to get through.
                let doorAtA0 = s.doors.contains(alongX ? .west : .north), doorAtA1 = s.doors.contains(alongX ? .east : .south)
                let start = hasStairs ? stairZone.a1 + 1.2 : A0 + t + (doorAtA0 ? 1.4 : 0)
                let end = A1 - t - (doorAtA1 ? 1.4 : 0)
                if end - start > 5 {
                    let d1 = start + (end - start) * 0.25, d2 = start + (end - start) * 0.72
                    let ops: [(Float, Float, Float, Float)] = [(d1 - 0.75, d1 + 0.75, y - 0.01, y + 2.2), (d2 - 0.75, d2 + 0.75, y - 0.01, y + 2.2)]
                    let top = base + Float(f + 1) * fh - 0.3
                    wall(alongX: alongX, w0: bm - 0.08, w1: bm + 0.08, lo: start, hi: end, y0: y, y1: top, openings: ops, .plaster, tint: CityTint.wall(1),
                         flags: solidDetail | CityBox.interior, part: part(.divider, storey: f, side: 4))
                    avoid.append((start, end, bm - 0.8, bm + 0.8))
                    avoid.append((d1 - 1.2, d1 + 1.2, bm - 2, bm + 2))
                    avoid.append((d2 - 1.2, d2 + 1.2, bm - 2, bm + 2))
                    floor.divider = DecorDivider(b: bm, start: start, end: end, doorways: [d1, d2])
                }
            }
            floor.keepClear = avoid.map { DRect($0.0, $0.1, $0.2, $0.3) }
            if s.furnish {
                let count = 2 + rng.int(3) + Int((A1 - A0) * depth / 120)
                for _ in 0..<count {
                    let w = rng.range(1.0, 2.6), d = rng.range(0.6, 1.2), h = rng.range(0.8, 1.5)
                    let ca = rng.range(A0 + t + 0.6 + w * 0.5, A1 - t - 0.6 - w * 0.5), cb = rng.range(B0 + t + 0.6 + d * 0.5, B1 - t - 0.6 - d * 0.5)
                    let r = (ca - w * 0.5, ca + w * 0.5, cb - d * 0.5, cb + d * 0.5)
                    if avoid.contains(where: { r.0 < $0.1 + 0.6 && r.1 > $0.0 - 0.6 && r.2 < $0.3 + 0.6 && r.3 > $0.2 - 0.6 }) { continue }
                    let metal = rng.chance(0.5)
                    // Furnishing waits for the decorating pass, which falls back to just this. The dice are thrown
                    // here either way, so the rest of the city comes out the same.
                    floor.legacy.append(DecorLegacy(rect: DRect(r.0, r.1, r.2, r.3), height: h, metal: metal))
                    avoid.append(r)
                }
            }
            let spots = s.lootPerFloor.lowerBound + rng.int(s.lootPerFloor.count)
            for _ in 0..<spots {
                if let p = freeSpot(alongX: alongX, A0: A0 + t + 0.7, A1: A1 - t - 0.7, B0: B0 + t + 0.7, B1: B1 - t - 0.7, y: y, avoid: avoid) {
                    addLoot(p, tier: s.lootTier, building: buildingID, floor: Int16(f))
                    floor.loot.append(p)
                    avoid.append(((alongX ? p.x : p.z) - 0.5, (alongX ? p.x : p.z) + 0.5, (alongX ? p.z : p.x) - 0.5, (alongX ? p.z : p.x) + 0.5))
                }
            }
            record.floors.append(floor)
        }
        // The doors' own lanes, where they really are (a door can sit off the middle of its wall, past the stairs),
        // for the decorators to keep clear. Added after the loot so the city comes out the same.
        if !record.floors.isEmpty {
            for d in record.doors {
                let l = record.local(d)
                let lane: DRect
                if abs(l.y - B0) < 0.5 { lane = DRect(l.x - 1.2, l.x + 1.2, B0, B0 + 3) }
                else if abs(l.y - B1) < 0.5 { lane = DRect(l.x - 1.2, l.x + 1.2, B1 - 3, B1) }
                else if abs(l.x - A0) < 0.5 { lane = DRect(A0, A0 + 3, l.y - 1.2, l.y + 1.2) }
                else { lane = DRect(A1 - 3, A1, l.y - 1.2, l.y + 1.2) }
                record.floors[0].keepClear.append(lane)
            }
        }
        structure.endBuilding(roofTop: shellTop)
        take(s.x0 - 1, s.x1 + 1, s.z0 - 1, s.z1 + 1, 2)
        city.shadeRect(s.x0, s.x1, s.z0, s.z1, to: 0.55, feather: 3)
        return base
    }

    /// A point in a rectangle (local coordinates) outside the given rectangles, or nil after a few tries.
    private func freeSpot(alongX: Bool, A0: Float, A1: Float, B0: Float, B1: Float, y: Float, avoid: [(Float, Float, Float, Float)]) -> float3? {
        guard A1 > A0, B1 > B0 else { return nil }
        for _ in 0..<12 {
            let a = rng.range(A0, A1), b = rng.range(B0, B1)
            if avoid.contains(where: { a > $0.0 - 0.5 && a < $0.1 + 0.5 && b > $0.2 - 0.5 && b < $0.3 + 0.5 }) { continue }
            return alongX ? float3(a, y + 0.05, b) : float3(b, y + 0.05, a)
        }
        return nil
    }

    // MARK: buildings seen only from outside

    enum Crown {
        case flat, stepped, spire, slanted(Side), pyramid, dome, jenga, crownRing
    }

    /// A tower: solid, its windows drawn on. Returns its roof height.
    @discardableResult
    func tower(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, height: Float, facade: Facade, mat: CityMat = .steel, tint: UInt8 = 6,
               glass: UInt8 = 0, crown: Crown = .flat, roofLoot: Int = 0) -> Float {
        let (glo, ghi) = groundRange(x0, x1, z0, z1)
        let base = ghi + 0.1
        let fac = facade.rawValue | (glass << 4)
        // Its parts (`Structure.swift`): the plinth, which never comes down, then the tower in sections ten metres or so
        // across and three storeys high, each standing on the one under it, and its crown's.
        let levelHeight = facade.style.fh * 3
        let si = structure.beginBuilding(x0: x0, x1: x1, z0: z0, z1: z1, base: base, fh: levelHeight, storeys: 0, alongX: x1 - x0 >= z1 - z0,
                                         wallMat: mat, tower: true)
        structure.current = structure.add(PartInfo(building: si, kind: .foundation, storey: 0, side: 255))
        box(x0, x1, z0, z1, glo - 0.6, base, .concrete, tint: CityTint.darkConcrete, flags: CityBox.solid | CityBox.noBottom)
        var level = 0
        /// A box of the tower cut into sections (one, if `whole`), its windows drawn as if it were still the one box;
        /// with `roof`, the top ones' share of the parapet and the roof put on them (riding on them).
        func sections(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ y0: Float, _ y1: Float, _ mat: CityMat, tint: UInt8, flags: UInt8,
                      facade: UInt8 = 0, shape: CityShape = .box, whole: Bool = false, roof: Bool = false) {
            guard x1 > x0 + 0.001, z1 > z0 + 0.001, y1 > y0 + 0.001 else { return }
            let frame = Int32(structure.frames.count)
            structure.frames.append(AABB(min: float3(x0, y0, z0), max: float3(x1, y1, z1)))
            let nx = whole ? 1 : Swift.max(1, Int(((x1 - x0) / 10).rounded()))
            let nz = whole ? 1 : Swift.max(1, Int(((z1 - z0) / 10).rounded()))
            let ny = whole ? 1 : Swift.max(1, Int(((y1 - y0) / levelHeight).rounded()))
            func cut(_ a: Float, _ b: Float, _ k: Int, _ n: Int) -> Float { k == n ? b : a + (b - a) * Float(k) / Float(n) }
            for l in 0..<ny {
                let ya = cut(y0, y1, l, ny), yb = cut(y0, y1, l + 1, ny)
                for k in 0..<nz {
                    let za = cut(z0, z1, k, nz), zb = cut(z0, z1, k + 1, nz)
                    for i in 0..<nx {
                        let xa = cut(x0, x1, i, nx), xb = cut(x0, x1, i + 1, nx)
                        // Which outside face it is on (`Side` order), for which way it leans as it goes.
                        let side: UInt8 = nx * nz == 1 ? 255 : k == 0 ? 0 : k == nz - 1 ? 1 : i == 0 ? 2 : i == nx - 1 ? 3 : 255
                        let id = structure.add(PartInfo(building: si, kind: .block, storey: UInt8(clamping: level + l), side: side))
                        structure.partFrame[id] = frame
                        structure.current = id
                        // Only the lowest has no underside to draw: the others' show once what is under them has gone.
                        let f = whole || ya <= base + 0.01 ? flags : flags & ~CityBox.noBottom
                        box(xa, xb, za, zb, ya, yb, mat, tint: tint, flags: f, facade: facade, shape: shape)
                        guard roof && l == ny - 1 else { continue }
                        structure.current = 0
                        let rim: UInt8 = CityBox.solid | CityBox.small
                        let ra = k == 0 ? za + 0.4 : za, rb = k == nz - 1 ? zb - 0.4 : zb
                        if k == 0 { box(xa, xb, za, za + 0.4, yb, yb + 1.0, .concrete, tint: CityTint.wall(6), flags: rim) }
                        if k == nz - 1 { box(xa, xb, zb - 0.4, zb, yb, yb + 1.0, .concrete, tint: CityTint.wall(6), flags: rim) }
                        if i == 0 { box(xa, xa + 0.4, ra, rb, yb, yb + 1.0, .concrete, tint: CityTint.wall(6), flags: rim) }
                        if i == nx - 1 { box(xb - 0.4, xb, ra, rb, yb, yb + 1.0, .concrete, tint: CityTint.wall(6), flags: rim) }
                        box(i == 0 ? xa + 0.4 : xa, i == nx - 1 ? xb - 0.4 : xb, ra, rb, yb, yb + 0.03, .cinder, tint: CityTint.tar,
                            flags: CityBox.small | CityBox.noBottom)
                    }
                }
            }
            level += ny
            structure.current = 0
        }
        var top = base + height
        let w = x1 - x0, d = z1 - z0
        var cx = (x0 + x1) * 0.5, cz = (z0 + z1) * 0.5
        var (x0, x1, z0, z1) = (x0, x1, z0, z1)
        switch crown {
        case .jenga:
            // Floors stacked in blocks that step out and back.
            var y = base
            var k = 0
            var blocks: [(Float, Float, Float, Float, Float, Float)] = []
            while y < base + height - 1 {
                let h = Swift.min(facade.style.fh * Float(4 + rng.int(4)), base + height - y)
                let ox = (k % 3 == 1 ? 1 : k % 3 == 2 ? -1 : 0) * w * 0.12, oz = (k % 2 == 1 ? 1 : -1) * d * 0.08
                blocks.append((x0 + ox, x1 + ox, z0 + oz, z1 + oz, y, y + h))
                y += h
                k += 1
                if y >= base + height - 1 {
                    x0 += ox; x1 += ox; z0 += oz; z1 += oz
                    cx += ox; cz += oz
                }
            }
            for (n, bl) in blocks.enumerated() {
                sections(bl.0, bl.1, bl.2, bl.3, bl.4, bl.5, mat, tint: tint, flags: CityBox.solid | CityBox.noBottom, facade: fac, roof: n == blocks.count - 1)
            }
            top = y
        default:
            sections(x0, x1, z0, z1, base, top, mat, tint: tint, flags: CityBox.solid | CityBox.noBottom, facade: fac, roof: true)
        }
        let bodyTop = top
        switch crown {
        case .flat:
            if w > 14 && d > 14 {
                box(cx - w * 0.2, cx + w * 0.2, cz - d * 0.15, cz + d * 0.15, top, top + 4.5, .concrete, tint: CityTint.wall(6), flags: CityBox.solid | CityBox.small)
            }
        case .stepped:
            var y = top, sw = w, sd = d
            for _ in 0..<3 {
                sw *= 0.72
                sd *= 0.72
                let h = facade.style.fh * Float(3 + rng.int(3))
                sections(cx - sw / 2, cx + sw / 2, cz - sd / 2, cz + sd / 2, y, y + h, mat, tint: tint, flags: CityBox.solid | CityBox.noBottom, facade: fac)
                y += h
            }
            top = y
            box(cx - 0.4, cx + 0.4, cz - 0.4, cz + 0.4, y, y + 14, .steel, tint: CityTint.lightConcrete, flags: CityBox.small, shape: .cylinder)
        case .spire:
            sections(cx - w * 0.3, cx + w * 0.3, cz - d * 0.3, cz + d * 0.3, top, top + 8, mat, tint: tint, flags: CityBox.solid | CityBox.noBottom, facade: fac)
            sections(cx - 1.2, cx + 1.2, cz - 1.2, cz + 1.2, top + 8, top + 48, .steel, tint: CityTint.lightConcrete, flags: 0, shape: .cone, whole: true)
        case .slanted(let side):
            let shape: CityShape = side == .east ? .wedgePX : side == .west ? .wedgeNX : side == .south ? .wedgePZ : .wedgeNZ
            sections(x0, x1, z0, z1, top, top + Swift.max(w, d) * 0.7, mat, tint: tint, flags: CityBox.noBottom, facade: fac, shape: shape, whole: true)
        case .pyramid:
            // Faceted crown: a short drum, then the point.
            sections(x0 + 1, x1 - 1, z0 + 1, z1 - 1, top, top + 6, mat, tint: tint, flags: CityBox.solid | CityBox.noBottom, facade: fac)
            sections(x0 + 1, x1 - 1, z0 + 1, z1 - 1, top + 6, top + 6 + Swift.max(w, d) * 0.9, .steel, tint: 6, flags: CityBox.noBottom, shape: .pyramid, whole: true)
            box(cx - 0.3, cx + 0.3, cz - 0.3, cz + 0.3, top + 6 + Swift.max(w, d) * 0.9 - 1, top + 6 + Swift.max(w, d) * 0.9 + 12, .steel, flags: CityBox.small,
                shape: .cylinder)
        case .dome:
            sections(x0 + 2, x1 - 2, z0 + 2, z1 - 2, top, top + Swift.min(w, d) * 0.4, .metal, tint: CityTint.lightConcrete, flags: CityBox.noBottom, shape: .dome,
                     whole: true)
        case .jenga:
            break
        case .crownRing:
            // A lit band of fins round the top.
            for k in 0..<12 {
                let a = Float(k) / 12
                let px = x0 + (x1 - x0) * a, pz = z0 + (z1 - z0) * a
                box(px - 0.2, px + 0.2, z0 - 0.4, z0, top, top + 10, .steel, tint: 7, flags: CityBox.small)
                box(px - 0.2, px + 0.2, z1, z1 + 0.4, top, top + 10, .steel, tint: 7, flags: CityBox.small)
                box(x0 - 0.4, x0, pz - 0.2, pz + 0.2, top, top + 10, .steel, tint: 7, flags: CityBox.small)
                box(x1, x1 + 0.4, pz - 0.2, pz + 0.2, top, top + 10, .steel, tint: 7, flags: CityBox.small)
            }
        }
        structure.endBuilding(roofTop: bodyTop, storeys: level)
        var flatRoof = false
        switch crown {
        case .flat, .crownRing, .jenga: flatRoof = true
        default: break
        }
        if roofLoot > 0 && flatRoof {
            let roofY: Float
            if case .jenga = crown { roofY = top } else { roofY = base + height }
            for k in 0..<roofLoot {
                let a = Float(k) / Float(roofLoot) * 2 * .pi
                // On the roof, inside the parapet, off the plant room.
                let r = float2(cos(a) * (w * 0.5 - 2.0), sin(a) * (d * 0.5 - 2.0))
                let px = cx + (abs(r.x) < w * 0.22 ? (r.x < 0 ? -1 : 1) * w * 0.32 : r.x)
                let pz = cz + r.y
                addLoot(float3(px, roofY + 0.08, pz), tier: 3)
            }
        }
        take(x0 - 1, x1 + 1, z0 - 1, z1 + 1, 2)
        city.shadeRect(x0, x1, z0, z1, to: 0.5, feather: 5)
        return base + height
    }
}
