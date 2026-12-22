import Foundation
import simd

// Street lights, lamp posts and signals: what the city builders put up that a mech bends over and breaks by walking into
// it (`GameStreetLights.swift` says how). Each is a piece out in the open of its own (`StructurePieces.swift`), whatever
// it stands beside or touches, so no part of one ever stops a mech or is stepped up onto (`SolidTag.piece`), it breaks
// for whatever else breaks a piece, and the news of it reaches the others as a piece's does (`NetEvent.buildingDown`).
//
// One bent or lying down is not built again: it stays in its chunk's mesh where it was put up, each of its vertices
// carrying which of the chunk's lights it is (`CityMesher`), and the shaders bend it from there (`StreetLightGPU`). So a
// light can bend the same frame a mech touches it, and thousands of them cost nothing while they stand.

/// A street light, as built.
struct StreetLight {
    enum Kind: UInt8 {
        /// A pole with one arm over the road, or two; an old lamp post; a traffic signal on its mast arm; a crossing's
        /// signal for walkers; a moonlight tower.
        case lamp, post, signal, walker, tower
    }
    var kind: Kind
    /// The middle of its pole, where it stands on the ground.
    var foot: float3
    /// How far up it gives: the top of the base its pole is bolted to, which stays standing.
    var hinge: Float
    var height: Float
    /// The longest of its arms, out from its pole (across: x and z); zero for none.
    var arm = float2.zero
    /// Its place in `CityStructure.buildings`, and its part's id there; -1 and 0 until it has them.
    var building: Int32 = -1
    var part: UInt32 = 0

    /// How much of it bends over.
    var length: Float { height - hinge }
    /// Where it gives.
    var joint: float3 { foot + float3(0, hinge, 0) }
    /// Half as wide as it is, lying down: how far over the ground its middle lies.
    var girth: Float {
        switch kind {
        case .lamp: return 0.17
        case .post: return 0.19
        case .signal: return 0.2
        case .walker: return 0.17
        case .tower: return 0.75
        }
    }
    /// How far out from its middle its foot's edge is: a tower goes over the edge of its footing, a pole bends where it is.
    var edge: Float { kind == .tower ? 1.1 : 0 }
    /// The length of pole that crumples when it folds.
    var crumple: Float {
        switch kind {
        case .lamp, .signal: return 0.8
        case .post, .walker: return 0.5
        case .tower: return 0.05
        }
    }
    /// How far from its pole a mech can be and still touch some of it.
    static let touch: Float = 5
}

extension PartID {
    /// Set while the city is being put up on what a street light is built of, with the light's place in
    /// `StructureRecorder.lights`: its part is made, and takes that place, with the pieces' (`addPieces`).
    static let light: UInt32 = 0x4000_0000
    @inline(__always) static func isLight(_ v: UInt32) -> Bool { v & light != 0 }
    @inline(__always) static func lightIndex(_ v: UInt32) -> Int { Int(v & 0x3FFF_FFFF) }
}

extension Placer {
    /// What `body` puts up is a street light, its pole `v` forward of here, that gives `hinge` up it. `arm` is its longest
    /// arm in local terms (u, v).
    func streetLight(_ kind: StreetLight.Kind, v: Float, hinge: Float, height: Float, arm: float2 = .zero, _ body: () -> Void) {
        // (Indoors, or on part of a building: it is the building's.)
        guard !interior, b.structure.current == 0 else {
            body()
            return
        }
        b.structure.lights.append(StreetLight(kind: kind, foot: world(0, v), hinge: hinge, height: height, arm: right * arm.x + forward * arm.y))
        b.structure.current = PartID.light | UInt32(b.structure.lights.count - 1)
        body()
        b.structure.current = 0
    }
}

// MARK: - as pieces

extension StructureRecorder {
    /// What each street light is built of: its pole and base, and all else (arms, lamps, signs).
    struct LightParts {
        var pole: [Int] = []
        var rest: [Int] = []
        var rods: [Int] = []
        var bounds = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))
    }

    /// Finds what each light is built of. One that stands in a building, or on something that can come down under it,
    /// goes back to being any other thing the builders put up.
    func findLights(_ city: CityModel, inside: (AABB) -> Bool) -> [LightParts] {
        var out = [LightParts](repeating: LightParts(), count: lights.count)
        guard !lights.isEmpty else { return out }
        for (i, b) in city.boxes.enumerated() where PartID.isLight(b.part) {
            let k = PartID.lightIndex(b.part)
            let c = b.center, f = lights[k].foot
            // (A tower's footings are round its middle, not at it.)
            if Swift.max(abs(c.x - f.x), abs(c.z - f.z)) < 0.2 || (lights[k].kind == .tower && b.max.y < f.y + lights[k].hinge + 0.01) {
                out[k].pole.append(i)
                out[k].bounds.min = simd_min(out[k].bounds.min, b.min)
                out[k].bounds.max = simd_max(out[k].bounds.max, b.max)
            } else {
                out[k].rest.append(i)
            }
        }
        for (i, bm) in city.beams.enumerated() where PartID.isLight(bm.part) { out[PartID.lightIndex(bm.part)].rods.append(i) }
        // What else is up off the ground that one might stand on: only a deck too big to be a piece stays put.
        let raised = lights.indices.filter { lights[$0].foot.y > city.heightAt(lights[$0].foot.x, lights[$0].foot.z) + 0.3 }
        var firm = Set<Int>()
        if !raised.isEmpty {
            for b in city.boxes where b.part == 0 && Swift.max(b.max.x - b.min.x, b.max.z - b.min.z) > StructureRecorder.pieceSpan {
                for k in raised where !firm.contains(k) {
                    let f = lights[k].foot
                    if f.x > b.min.x, f.x < b.max.x, f.z > b.min.z, f.z < b.max.z, abs(b.max.y - f.y) < 0.2 { firm.insert(k) }
                }
            }
        }
        for k in lights.indices {
            if out[k].pole.isEmpty || inside(out[k].bounds) || (raised.contains(k) && !firm.contains(k)) {
                for i in out[k].pole + out[k].rest { city.boxes[i].part = 0 }
                for i in out[k].rods { city.beams[i].part = 0 }
                out[k].pole = []
            }
        }
        return out
    }

    /// Makes each light found (`findLights`) a piece of its own: round its pole, its arms and lamps going with it.
    mutating func addLights(_ city: CityModel, _ found: [LightParts]) {
        for k in found.indices where !found[k].pole.isEmpty {
            let q = found[k], r = q.bounds
            let bi = beginBuilding(x0: r.min.x, x1: r.max.x, z0: r.min.z, z1: r.max.z, base: lights[k].foot.y, fh: Swift.max(1, r.max.y - r.min.y), storeys: 1,
                                   alongX: true, wallMat: .steel, piece: true)
            _ = add(PartInfo(building: bi, kind: .foundation, storey: 0, side: 255))
            let id = add(PartInfo(building: bi, kind: .piece, storey: 0, side: 255))
            for i in q.pole { city.boxes[i].part = id }
            for i in q.rest { city.boxes[i].part = id | PartID.rider }
            for i in q.rods { city.beams[i].part = id | PartID.rider }
            endBuilding(roofTop: r.max.y)
            lights[k].building = bi
            lights[k].part = id
        }
    }
}

// MARK: - found and drawn

/// The city's street lights, as built: found by where they are, and how each chunk's mesh tells its own apart.
final class StreetLightField {
    let all: [StreetLight]
    /// The first part that is a light's: theirs are the last in the city.
    let firstPart: UInt32
    private let ofBuilding: [Int32: Int32]
    private let ofPart: [UInt32: Int32]
    private let grid: [SIMD2<Int32>: [Int32]]
    private static let cell: Float = 8
    /// Each chunk's lights, in the order its mesh numbers them (from 1; 0 is no light's), and where each chunk's begin
    /// among all of them.
    private var chunkLights: [Int: [Int32]] = [:]
    private var chunkStart: [Int: Int] = [:]
    /// The chunks each light is drawn in (a signal's arm may reach over into the next).
    private var chunksOf: [[Int]]
    /// How many places all the chunks' lights take up.
    private(set) var places = 0

    init(_ lights: [StreetLight], city: CityModel) {
        all = lights.filter { $0.building >= 0 }
        var ofBuilding: [Int32: Int32] = [:], ofPart: [UInt32: Int32] = [:], grid: [SIMD2<Int32>: [Int32]] = [:]
        for (k, l) in all.enumerated() {
            ofBuilding[l.building] = Int32(k)
            ofPart[l.part] = Int32(k)
            let a = float2(l.foot.x, l.foot.z), b = a + (l.kind == .signal ? l.arm : .zero)
            let lo = simd_min(a, b) - StreetLight.touch, hi = simd_max(a, b) + StreetLight.touch
            let c = StreetLightField.cell
            for z in Int32((lo.y / c).rounded(.down))...Int32((hi.y / c).rounded(.down)) {
                for x in Int32((lo.x / c).rounded(.down))...Int32((hi.x / c).rounded(.down)) { grid[SIMD2(x, z), default: []].append(Int32(k)) }
            }
        }
        self.ofBuilding = ofBuilding
        self.ofPart = ofPart
        self.grid = grid
        firstPart = all.map(\.part).min() ?? .max
        chunksOf = [[Int]](repeating: [], count: all.count)
        guard !all.isEmpty else { return }
        for (c, chunk) in city.chunks.enumerated() {
            var mine: [Int32] = []
            for p in city.boxes[chunk.boxes].map(\.part) + city.beams[chunk.beams].map(\.part) where p != 0 {
                if let k = ofPart[PartID.id(p)], !mine.contains(k) { mine.append(k) }
            }
            // (A vertex has a byte for it. No chunk has a quarter so many.)
            mine = Array(mine.prefix(255))
            guard !mine.isEmpty else { continue }
            chunkLights[c] = mine
            chunkStart[c] = places
            places += mine.count
            for k in mine { chunksOf[Int(k)].append(c) }
        }
    }

    /// The light that is this building, if it is one.
    @inline(__always) func light(ofBuilding b: Int32) -> Int32? { ofBuilding[b] }
    @inline(__always) func light(ofPart id: UInt32) -> Int32? { id < firstPart ? nil : ofPart[id] }

    /// The lights a mech standing here might touch.
    @inline(__always) func near(_ x: Float, _ z: Float) -> [Int32] {
        grid[SIMD2(Int32((x / StreetLightField.cell).rounded(.down)), Int32((z / StreetLightField.cell).rounded(.down)))] ?? []
    }

    /// A chunk's lights, as its mesh numbers them from 1.
    func inChunk(_ c: Int) -> [Int32] { chunkLights[c] ?? [] }
    /// Where a chunk's lights begin among all the chunks'.
    func start(ofChunk c: Int) -> Int? { chunkStart[c] }

    // How the lights that aren't standing as built are drawn, put here by the game and taken from here by the renderer.
    private let lock = NSLock()
    private var poses: [Int32: StreetLightGPU] = [:]
    private var revision = 0

    /// How light `k` is drawn from now on; nil as it was built.
    func show(_ k: Int32, _ pose: StreetLightGPU?) {
        lock.lock()
        poses[k] = pose
        revision += 1
        lock.unlock()
    }

    /// Every light as it was built.
    func showAllStanding() {
        lock.lock()
        if !poses.isEmpty {
            poses.removeAll()
            revision += 1
        }
        lock.unlock()
    }

    /// Every light that isn't as built, by itself, if any has changed since `seen` (the night's lights, which go out and
    /// lean with them).
    func poses(since seen: Int) -> (revision: Int, poses: [Int32: StreetLightGPU])? {
        lock.lock()
        defer { lock.unlock() }
        return revision == seen ? nil : (revision, poses)
    }

    /// What has changed since `seen`: the places among all the chunks' lights of those not as built, and the chunks they
    /// are in. Nil if nothing has.
    func changes(since seen: Int) -> (revision: Int, lights: [(place: Int, pose: StreetLightGPU)], chunks: Set<Int>)? {
        lock.lock()
        defer { lock.unlock() }
        guard revision != seen else { return nil }
        var out: [(Int, StreetLightGPU)] = []
        var chunks = Set<Int>()
        for (k, pose) in poses {
            for c in chunksOf[Int(k)] {
                guard let n = chunkLights[c]?.firstIndex(of: k), let s = chunkStart[c] else { continue }
                out.append((s + n, pose))
                chunks.insert(c)
            }
        }
        return (revision, out, chunks)
    }
}
