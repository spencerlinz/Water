import Foundation
import simd

/// What a floor is fitted out as: its finishes and its lamps (Shaders/Gfx/Interiors.msl, `InteriorDressing.swift`).
enum RoomKind: UInt32, CaseIterable {
    case office = 0, lobby, shop, bar, home, hall, warehouse, civic, rustic, kitchen

    /// Metres between its lamps, about.
    var lampPitch: float2 {
        switch self {
        case .office: return float2(2.4, 2.4)
        case .lobby: return float2(3.0, 3.0)
        case .shop: return float2(3.6, 2.7)
        case .bar: return float2(3.0, 3.0)
        case .home: return float2(4.4, 4.4)
        case .hall: return float2(3.6, 3.6)
        case .warehouse: return float2(6, 6)
        case .civic: return float2(3.6, 3.6)
        case .rustic: return float2(4.8, 4.8)
        case .kitchen: return float2(2.4, 2.4)
        }
    }

    /// The share of its rooms lit by day, and by night.
    var litByDay: Float {
        switch self {
        case .office, .kitchen: return 0.6
        case .lobby, .civic, .shop: return 0.75
        case .bar: return 0.8
        case .home: return 0.25
        case .hall: return 0.6
        case .warehouse, .rustic: return 0.5
        }
    }
    var litByNight: Float {
        switch self {
        case .office: return 0.62
        case .lobby, .hall, .bar: return 0.88
        case .shop, .civic, .kitchen: return 0.7
        case .home: return 0.68
        case .warehouse, .rustic: return 0.6
        }
    }
}

/// A building's insides, for drawing: where its rooms, windows, doors and stairs are and how each floor is fitted out.
/// Nothing here is part of the map (its boxes, its loot, its hash): it only says how what is there is lit and finished.
struct InteriorBuilding {
    /// The floor inside the outer walls, in the world.
    let x0: Float, z0: Float, x1: Float, z1: Float
    let base: Float, fh: Float
    let storeys: Int
    let alongX: Bool
    let style: FacadeStyle
    /// Windows either side of the middle one, in the north and south walls and in the west and east (-1: none).
    let rows: SIMD2<Int32>
    let windowFloors: Int
    let divider: DecorDivider?
    let stairs: DRect?
    let flightStart: Float, tread: Float, rise: Float
    let steps: Int, flights: Int
    let stairAtB1: Bool
    let doors: float4
    let seed: UInt32
    let wallMat: CityMat

    struct Floor {
        var kind: RoomKind
        var lampsA: Int, lampsB: Int
        /// On in each half of the floor (the first is b under the dividing wall's).
        var day: (Bool, Bool), night: (Bool, Bool)
    }
    var floors: [Floor] = []

    var length: Float { alongX ? x1 - x0 : z1 - z0 }
    var depth: Float { alongX ? z1 - z0 : x1 - x0 }
    var a0: Float { alongX ? x0 : z0 }
    var b0: Float { alongX ? z0 : x0 }
    func floorY(_ f: Int) -> Float { base + Float(f) * fh + (f == 0 ? 0.02 : 0) }
    func ceilingY(_ f: Int) -> Float { base + Float(f + 1) * fh - 0.3 }
    /// Local (a, b) to the world.
    func world(_ a: Float, _ b: Float, _ y: Float) -> float3 { alongX ? float3(a, y, b) : float3(b, y, a) }

    /// Where lamp (i, j) of a floor hangs, local.
    func lamp(_ f: Floor, _ i: Int, _ j: Int) -> float2 {
        float2(a0 + (Float(i) + 0.5) * length / Float(f.lampsA), b0 + (Float(j) + 0.5) * depth / Float(f.lampsB))
    }
    /// Some lamps are dead (the same rule in `roomLampDead`, Interiors.msl).
    func lampDead(_ i: Int, _ j: Int) -> Bool { InteriorBuilding.hash(seed &+ UInt32(i) &* 73 &+ UInt32(j) &* 179) % 14 == 0 }

    static func hash(_ v: UInt32) -> UInt32 {
        var h = v
        h ^= h >> 16
        h = h &* 0x7feb352d
        h ^= h >> 15
        h = h &* 0x846ca68b
        h ^= h >> 16
        return h
    }
    static func dice(_ v: UInt32) -> Float { Float(hash(v) & 0xFFFF) / 65536 }

    init(_ r: BuildingRecord) {
        let s = r.spec, t = CityBuilder.wall
        x0 = s.x0 + t
        x1 = s.x1 - t
        z0 = s.z0 + t
        z1 = s.z1 - t
        base = r.base
        fh = r.fh
        storeys = r.floors.count
        alongX = r.alongX
        let st = s.facade.style, tall = Float(s.floors) * st.fh + 1
        style = st
        func row(_ half: Float) -> Int32 { Int32((st.windowCentres(halfWidth: half).count + 1) / 2) - 1 }
        rows = SIMD2(row((s.x1 - s.x0) * 0.5), row((s.z1 - s.z0) * 0.5))
        windowFloors = (0..<s.floors).reduce(0) { $0 + (st.ww > 0 && st.floorHasWindows($1, height: tall) ? 1 : 0) }
        divider = r.floors.first?.divider
        stairs = r.stairZone
        // As `CityBuilder.building` lays them.
        rise = r.fh / (r.fh / 0.2).rounded()
        steps = Int((r.fh / rise).rounded())
        tread = 0.28
        flightStart = (r.stairZone?.a0 ?? 0) + 1.2
        flights = r.stairZone == nil ? 0 : (s.roof == .flat && s.roofAccess ? s.floors : s.floors - 1)
        stairAtB1 = r.stairZone.map { $0.b1 > r.inner.b1 - 0.1 } ?? false
        var at = float4(repeating: -1e6)
        for d in r.doors {
            if abs(d.z - s.z0) < 0.01 { at[0] = d.x } else if abs(d.z - s.z1) < 0.01 { at[1] = d.x }
            else if abs(d.x - s.x0) < 0.01 { at[2] = d.z } else { at[3] = d.z }
        }
        doors = at
        seed = InteriorBuilding.hash(UInt32(truncatingIfNeeded: Int(s.x0 * 4)) &* 7919 &+ UInt32(truncatingIfNeeded: Int(s.z0 * 4)) &* 104_729 &+ 17)
        wallMat = s.wallMat
        for f in 0..<storeys {
            let kind = InteriorBuilding.kind(r, floor: f, seed: seed)
            let pitch = kind.lampPitch
            var na = Swift.max(1, Int((length / pitch.x).rounded())), nb = Swift.max(1, Int((depth / pitch.y).rounded()))
            if divider != nil { nb = Swift.max(2, (nb + 1) / 2 * 2) }
            na = Swift.min(na, 255)
            nb = Swift.min(nb, 255)
            func on(_ share: Float, _ salt: UInt32) -> (Bool, Bool) {
                let k = seed &+ UInt32(f) &* 977 &+ salt
                let a = InteriorBuilding.dice(k) < share
                return (a, divider == nil ? a : InteriorBuilding.dice(k &+ 5) < share)
            }
            floors.append(Floor(kind: kind, lampsA: na, lampsB: nb, day: on(kind.litByDay, 101), night: on(kind.litByNight, 211)))
        }
    }

    /// By what it was furnished as, else by what the building is.
    static func kind(_ r: BuildingRecord, floor f: Int, seed: UInt32) -> RoomKind {
        let tag = r.spec.tag
        let rustic = ["barn", "mill", "shed", "winery", "bunk", "cabin", "skinning", "dance hall", "lodge"].contains { tag.contains($0) }
        if let k = r.uses[f] { return rustic && (k == .warehouse || k == .home) ? .rustic : k }
        if rustic { return .rustic }
        let d = dice(seed &+ 31)
        switch r.purpose {
        case .office: return f == 0 ? .lobby : .office
        case .apartment: return f == 0 && d < 0.5 ? .hall : .home
        case .house: return .home
        case .warehouse: return .warehouse
        case .civic: return f == 0 ? .civic : (d < 0.5 ? .office : .civic)
        case .shop: return f == 0 ? (d < 0.3 ? .bar : .shop) : (d < 0.55 ? .office : .home)
        }
    }
}

/// Every building's insides, and which of them are over each chunk of the map.
final class Interiors {
    let buildings: [InteriorBuilding]
    private var byChunk: [Int: [Int32]] = [:]
    /// The plain blocks a floor may have for furniture (`DecorPass.plain`), by where each stands: what to draw them as.
    private(set) var blocks: [SIMD3<Int32>: RoomKind] = [:]

    /// The boxes that are rows of goods (1) or books (2), by where each stands: drawn as the packets and spines they stand for.
    private(set) var goods: [SIMD3<Int32>: UInt8] = [:]

    init(records: [BuildingRecord], goods rows: [Int: UInt8], city: CityModel) {
        buildings = records.map { InteriorBuilding($0) }
        let n = city.chunksPerSide
        for (k, b) in buildings.enumerated() {
            let cx0 = Int((b.x0 + city.half) / CityModel.chunkSize), cx1 = Int((b.x1 + city.half) / CityModel.chunkSize)
            let cz0 = Int((b.z0 + city.half) / CityModel.chunkSize), cz1 = Int((b.z1 + city.half) / CityModel.chunkSize)
            guard cx0 >= 0, cz0 >= 0, cx1 < n, cz1 < n, cx0 <= cx1, cz0 <= cz1 else { continue }
            for cz in cz0...cz1 {
                for cx in cx0...cx1 { byChunk[cz * n + cx, default: []].append(Int32(k)) }
            }
            let r = records[k]
            for f in r.floors {
                for l in f.legacy {
                    let w = r.worldRect(l.rect)
                    blocks[Interiors.key(float3(w.x0, f.y, w.z0))] = b.floors[f.index].kind
                }
            }
        }
        goods.reserveCapacity(rows.count)
        for (i, k) in rows where i >= 0 { goods[Interiors.key(city.boxes[i].min)] = k }
    }

    func inChunk(_ c: Int) -> [Int32] { byChunk[c] ?? [] }

    static func key(_ p: float3) -> SIMD3<Int32> {
        SIMD3(Int32((p.x * 50).rounded()), Int32((p.y * 50).rounded()), Int32((p.z * 50).rounded()))
    }
}

extension InteriorBuilding {
    /// For the tools' pictures: a free corner of a floor of the nth building with such a room there, at eye height, and a
    /// point six metres across the room from it.
    static func corner(of kind: RoomKind, _ n: Int, floor f: Int, in city: CityModel?) -> (float3, float3)? {
        guard let city, let rooms = city.interiors else { return nil }
        let list = rooms.buildings.filter { $0.floors.count > f && $0.floors[f].kind == kind && $0.depth > 6 && $0.length > 8 }
        guard !list.isEmpty else { return nil }
        let b = list[n * 37 % list.count]
        let y = b.floorY(f) + 1.65, half = b.divider == nil ? b.depth : b.depth * 0.5
        let far = b.stairAtB1 ? (b.b0 + 1.1, b.b0 + half * 0.75) : (b.b0 + b.depth - 1.1, b.b0 + b.depth - half * 0.75)
        for back in stride(from: Float(1.1), to: b.length * 0.5, by: 0.7) {
            let eye = b.world(b.a0 + b.length - back, far.0, y)
            if city.boxes.contains(where: { $0.flags & (CityBox.shell | CityBox.hidden) == 0 && all($0.min - 0.35 .< eye) && all($0.max + 0.35 .> eye) }) { continue }
            let to = b.world(b.a0 + b.length * 0.25, far.1, y - 0.35)
            print("\(kind) \(n), floor \(f): \(b.length) x \(b.depth) m, eye \(eye)")
            return (eye, eye + simd_normalize(to - eye) * 6)
        }
        return nil
    }
}
