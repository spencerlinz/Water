import Foundation
import Metal
import simd

/// `--leak-report`: every place on every map where a player could walk through something drawn. It goes over all the
/// static geometry that is drawn (boxes, beams, props, facade pieces and trim), and samples each piece's volume where it
/// stands between 0.2 m and 1.9 m above the ground under it, the height of a standing body. A sample is a leak when no
/// collision (box, prop prism or hill) is within `LeakReport.reach` of it: the body could stand in the drawn shape.
/// Leaks are gathered into spots two metres across, named by the nearest place, and listed worst first.
///
/// What is walk-through on purpose (`WalkThrough`) is sampled too and listed apart, so a reason can't hide a mistake
/// for long, but doesn't fail the check. `--leak-check` fails when anything else leaks.
///
/// Options: `--map <id>` for one map; `--leak-out <file>` writes every spot; `--leak-all` prints every spot.
enum LeakReport {
    /// A sample with collision this close to it (this far across and this far up or down) is covered: the body can sink
    /// this far into a drawn shape that stands proud of what it collides with, never further.
    static let reach: Float = 0.15
    /// Beyond this from any collision the whole half-width of a body fits inside the drawn shape: it is walked through.
    static let deep: Float = Body.halfWidth
    static let step: Float = 0.15
    static let rise: Float = 0.2
    static let band: (lo: Float, hi: Float) = (0.2, 1.9)

    /// One drawn thing, as a volume to sample.
    struct Piece {
        var what: String
        var bounds: AABB
        var inside: (float3) -> Bool
        /// Why it may be walked through, when it may.
        var exempt: String?
    }

    struct Sample {
        var at: float3
        var what: String
        var deep: Bool
        var exempt: String?
    }

    struct Spot {
        var map: MapID
        var place: String
        var center: float3
        var lo: float3
        var hi: float3
        var samples: Int
        var deepSamples: Int
        var kinds: [(String, Int)]
        var exempt: String?

        var line: String {
            let k = kinds.prefix(3).map { "\($0.0) x\($0.1)" }.joined(separator: ", ")
            return String(format: "%-26@ (%7.1f, %6.1f, %7.1f)  %4.1f x %4.1f m  %5d samples (%4d deep)  %@",
                          place as NSString, center.x, center.y, center.z, hi.x - lo.x, hi.z - lo.z, samples, deepSamples, k as NSString)
        }
    }

    struct MapResult {
        var map: MapID
        var spots: [Spot]
        var seconds: Double
        var pieces: Int
        var leaks: [Spot] { spots.filter { $0.exempt == nil } }
        var onPurpose: [Spot] { spots.filter { $0.exempt != nil } }
    }

    /// Runs over the maps asked for. True when nothing leaks but what is walk-through on purpose.
    @discardableResult
    static func run(maps: [MapID]? = nil, quiet: Bool = false) -> Bool {
        guard let device = MTLCreateSystemDefaultDevice() else { return false }
        let textures = TextureLibrary(device: device)
        textures.geometryOnly = true
        let models = ModelLibrary(device: device, textures: textures)
        let kit = FacadeKit(device: device, queue: device.makeCommandQueue()!, library: nil)
        let args = CommandLine.arguments
        var ids = maps ?? MapID.allCases
        if maps == nil, let i = args.firstIndex(of: "--map"), i + 1 < args.count, let id = MapID(rawValue: args[i + 1]) { ids = [id] }
        var results: [MapResult] = []
        for id in ids {
            let t0 = Date()
            let map = GameMap(id: id)
            MapBuilder.addPropColliders(map: map, models: models)
            let pieces = drawnPieces(map, models: models, kit: kit)
            let samples = leaks(pieces, world: map.world)
            let spots = gather(samples, map: map)
            let r = MapResult(map: id, spots: spots, seconds: Date().timeIntervalSince(t0), pieces: pieces.count)
            results.append(r)
            if !quiet {
                print(String(format: "%@: %d drawn pieces checked in %.1f s: %d leak spots (%d deep), %d walk-through on purpose",
                             id.title, r.pieces, r.seconds, r.leaks.count, r.leaks.filter { $0.deepSamples > 0 }.count, r.onPurpose.count))
            }
        }
        let all = args.contains("--leak-all")
        var out = ""
        for r in results {
            var text = "\n== \(r.map.title): \(r.leaks.count) leak spots ==\n"
            // By place, the places with the most first.
            let byPlace = Dictionary(grouping: r.leaks, by: \.place).sorted { a, b in
                a.value.reduce(0) { $0 + $1.samples } > b.value.reduce(0) { $0 + $1.samples }
            }
            for (place, spots) in byPlace {
                text += String(format: "  %@: %d spots, %d samples\n", place as NSString, spots.count, spots.reduce(0) { $0 + $1.samples })
            }
            text += "  worst first:\n"
            for (n, s) in r.leaks.enumerated() where all || n < 25 { text += "    " + s.line + "\n" }
            if !all && r.leaks.count > 25 { text += "    ... \(r.leaks.count - 25) more (--leak-all)\n" }
            let reasons = Dictionary(grouping: r.onPurpose, by: { $0.exempt! })
            if !reasons.isEmpty {
                text += "  walk-through on purpose: " + reasons.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.count)" }.joined(separator: ", ") + "\n"
            }
            if !quiet { print(text, terminator: "") }
            var full = "\n== \(r.map.title) ==\n"
            for s in r.spots { full += (s.exempt.map { "[\($0)] " } ?? "") + s.line + "\n" }
            out += full
        }
        if let i = args.firstIndex(of: "--leak-out"), i + 1 < args.count {
            try? out.write(toFile: args[i + 1], atomically: true, encoding: .utf8)
        }
        let total = results.reduce(0) { $0 + $1.leaks.count }
        print("\nleak spots: " + results.map { "\($0.map.rawValue) \($0.leaks.count)" }.joined(separator: ", ") + "; total \(total)")
        return total == 0
    }

    // MARK: what is drawn

    static func drawnPieces(_ map: GameMap, models: ModelLibrary, kit: FacadeKit?) -> [Piece] {
        var out: [Piece] = []
        func prisms(_ list: [Prism]) -> (AABB, (float3) -> Bool)? {
            guard let first = list.first else { return nil }
            var b = first.bounds
            for p in list { b = AABB(min: simd_min(b.min, p.bounds.min), max: simd_max(b.max, p.bounds.max)) }
            return (b, { q in list.contains { $0.y0 <= q.y && $0.y1 >= q.y && PropCollider.distance(float2(q.x, q.z), to: $0.points) == 0 } })
        }
        if let city = map.city {
            // What is drawn close up: not the collision-only boxes, nor a building's outside as drawn from far off (close
            // up its walls, floors and insides are drawn instead).
            for b in city.boxes where b.flags & (CityBox.hidden | CityBox.shell) == 0 && !CityModel.collides(b) {
                let box = b
                var tags = ""
                if b.flags & CityBox.detail != 0 { tags += "d" }
                if b.flags & CityBox.small != 0 { tags += "s" }
                if b.flags & CityBox.interior != 0 { tags += "i" }
                if b.shape != .box { tags += "\(b.shape)" }
                out.append(Piece(what: "box \(b.mat)" + (tags.isEmpty ? "" : " [\(tags)]"), bounds: b.aabb, inside: { inside(box, $0) },
                                 exempt: CityModel.walkThrough(b)?.reason))
            }
            for beam in city.beams {
                let lo = simd_min(beam.a, beam.b) - beam.radius, hi = simd_max(beam.a, beam.b) + beam.radius
                let a = beam.a, ab = beam.b - beam.a, r = beam.radius
                out.append(Piece(what: "beam \(beam.mat)", bounds: AABB(min: lo, max: hi), inside: { p in
                    let t = simd_clamp(dot(p - a, ab) / Swift.max(dot(ab, ab), 1e-9), 0, 1)
                    return length(p - (a + ab * t)) <= r
                }))
            }
            for p in city.props {
                let name = city.propModels[Int(p.model)]
                let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: p.stretch * p.scale)
                guard let (b, f) = prisms(PropCollider.placed(models.model(name), at: m)) else { continue }
                out.append(Piece(what: "prop \(name)", bounds: b, inside: f))
            }
            if let set = city.facades, let kit {
                var local: [FacadeModule: [Prism]] = [:]
                for module in FacadeModule.allCases {
                    let mod = kit[module]
                    var tris: [(float3, float3, float3)] = []
                    for part in mod.lods[0] + (mod.glass.map { [$0] } ?? []) {
                        for k in stride(from: 0, to: part.indices.count - 2, by: 3) {
                            tris.append((part.positions[Int(part.indices[k])], part.positions[Int(part.indices[k + 1])], part.positions[Int(part.indices[k + 2])]))
                        }
                    }
                    local[module] = PropCollider.fit(key: "facade:" + module.node, triangles: tris)
                }
                for piece in set.pieces {
                    let placed = (local[piece.module] ?? []).map { pr in
                        Prism(points: pr.points.map { let w = piece.world(float3($0.x, 0, $0.y)); return float2(w.x, w.z) },
                              y0: piece.world(float3(0, pr.y0, 0)).y, y1: piece.world(float3(0, Swift.min(pr.y1, piece.clipTop), 0)).y)
                    }.filter { $0.y1 > $0.y0 }
                    guard let (b, f) = prisms(placed) else { continue }
                    out.append(Piece(what: "facade \(piece.module.node)", bounds: b, inside: f, exempt: facadeOpening(piece.module)?.reason))
                }
                for fb in set.boxes {
                    out.append(Piece(what: "facade trim \(fb.mat)", bounds: AABB(min: fb.min, max: fb.max), inside: { _ in true }))
                }
                for pane in set.panes {
                    let a = pane.origin + pane.face.right * (-pane.width * 0.5) - pane.face.out * pane.depth
                    let c = pane.origin + pane.face.right * (pane.width * 0.5) + float3(0, pane.height, 0) - pane.face.out * (pane.depth - 0.01)
                    out.append(Piece(what: "facade glass", bounds: AABB(min: simd_min(a, c), max: simd_max(a, c)), inside: { _ in true },
                                     exempt: WalkThrough.window.reason))
                }
            }
        } else {
            for mb in map.boxes where !mb.solid {
                out.append(Piece(what: "box \(mb.mat)", bounds: mb.box, inside: { _ in true }, exempt: mb.walk?.reason))
            }
            for p in map.props where !p.solid {
                let m = float4x4(translation: p.position) * float4x4(rotationY: p.yaw) * float4x4(scale: float3(repeating: p.scale))
                guard let (b, f) = prisms(PropCollider.placed(models.model(p.name), at: m)) else { continue }
                out.append(Piece(what: "prop \(p.name)", bounds: b, inside: f, exempt: p.walk?.reason))
            }
        }
        return out
    }

    /// The facade kit's windows and doors are drawn in the openings the builder cut through the walls: a door in a doorway
    /// walked through, a window in a window climbed through. Where the wall behind is solid they're covered anyway.
    static func facadeOpening(_ m: FacadeModule) -> WalkThrough? {
        switch m {
        case .winSash, .winSashPair, .winPlain, .winPlainPair, .winSteel, .winSteelWide, .rsWindowCurtain: return .window
        case .doorClassic, .doorSteel, .rsDoorCurtain: return .doorway
        default: return nil
        }
    }

    /// Whether a point is inside the shape a city box is drawn as.
    static func inside(_ b: CityBox, _ p: float3) -> Bool {
        let s = simd_max(b.max - b.min, float3(repeating: 1e-6))
        let u = (p - b.min) / s
        let x = u.x * 2 - 1, z = u.z * 2 - 1
        switch b.shape {
        case .box: return true
        case .cylinder: return x * x + z * z <= 1
        case .dome: return x * x + u.y * u.y + z * z <= 1
        case .cone: return (x * x + z * z).squareRoot() <= 1 - u.y
        case .pyramid: return Swift.max(abs(x), abs(z)) <= 1 - u.y
        case .gableX: return u.y <= 1 - abs(z)
        case .gableZ: return u.y <= 1 - abs(x)
        case .wedgePX: return u.y <= 0.12 + 0.88 * u.x
        case .wedgeNX: return u.y <= 0.12 + 0.88 * (1 - u.x)
        case .wedgePZ: return u.y <= 0.12 + 0.88 * u.z
        case .wedgeNZ: return u.y <= 0.12 + 0.88 * (1 - u.z)
        }
    }

    // MARK: sampling

    /// The samples of every piece that no collision covers.
    static func leaks(_ pieces: [Piece], world: World) -> [Sample] {
        _ = world.overlaps(AABB(min: .zero, max: .zero))  // builds the grid before the threads share it
        let chunk = 256
        let n = (pieces.count + chunk - 1) / chunk
        var parts = [[Sample]](repeating: [], count: n)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: n) { c in
            var found: [Sample] = []
            for i in (c * chunk)..<Swift.min(pieces.count, (c + 1) * chunk) { sample(pieces[i], world: world, into: &found) }
            lock.lock()
            parts[c] = found
            lock.unlock()
        }
        return parts.flatMap { $0 }
    }

    /// Positions across a span: the middle of each of as many equal parts as `step` asks for.
    @inline(__always) static func across(_ lo: Float, _ hi: Float, _ step: Float) -> [Float] {
        let n = Swift.max(1, Int(((hi - lo) / step).rounded(.up)))
        return (0..<n).map { lo + (hi - lo) * (Float($0) + 0.5) / Float(n) }
    }

    static func sample(_ piece: Piece, world: World, into found: inout [Sample]) {
        var b = piece.bounds
        // Only what a soldier can reach: inside the map's edge, or the battle royale's square.
        let edge = world.keepIn ?? world.bounds
        b.min.x = Swift.max(b.min.x, edge.min.x)
        b.max.x = Swift.min(b.max.x, edge.max.x)
        b.min.z = Swift.max(b.min.z, edge.min.z)
        b.max.z = Swift.min(b.max.z, edge.max.z)
        guard b.max.x > b.min.x, b.max.z > b.min.z else { return }
        // Above any standing height on the hills there can be: nothing to do.
        let r = deep + 0.05
        var boxes: [AABB] = []
        world.eachSolidIndex(x0: b.min.x - r, x1: b.max.x + r, z0: b.min.z - r, z1: b.max.z + r) { boxes.append(world.solids[$0]) }
        var near: [Prism] = []
        let wide = AABB(min: b.min - float3(r, 50, r), max: b.max + float3(r, 50, r))
        world.eachPrism(where: { $0.overlaps(wide) }) { near.append(world.prisms[$0]) }
        let terrain = world.terrain

        /// The ground under a point, at or below `y`.
        func ground(_ x: Float, _ z: Float, below y: Float) -> Float {
            var g = terrain?.height(x, z) ?? 0
            for s in boxes where x > s.min.x && x < s.max.x && z > s.min.z && z < s.max.z && s.max.y <= y && s.max.y > g { g = s.max.y }
            for p in near where p.y1 <= y && p.y1 > g && PropCollider.distance(float2(x, z), to: p.points) == 0 { g = p.y1 }
            return g
        }
        /// Whether collision comes within `d` of a point.
        func covered(_ q: float3, _ d: Float) -> Bool {
            if let t = terrain, q.y < t.height(q.x, q.z) { return true }
            for s in boxes {
                let dx = Swift.max(s.min.x - q.x, q.x - s.max.x, 0), dz = Swift.max(s.min.z - q.z, q.z - s.max.z, 0)
                let dy = Swift.max(s.min.y - q.y, q.y - s.max.y, 0)
                if dy <= d && dx * dx + dz * dz <= d * d { return true }
            }
            for p in near where q.y >= p.y0 - d && q.y <= p.y1 + d {
                if PropCollider.distance(float2(q.x, q.z), to: p.points) <= d { return true }
            }
            return false
        }
        let xs = across(b.min.x, b.max.x, step), zs = across(b.min.z, b.max.z, step)
        for x in xs {
            for z in zs {
                let g = ground(x, z, below: b.min.y + 0.05)
                let lo = Swift.max(b.min.y, g + band.lo), hi = Swift.min(b.max.y, g + band.hi)
                guard hi > lo else { continue }
                for y in across(lo, hi, rise) {
                    let q = float3(x, y, z)
                    guard piece.inside(q), !covered(q, reach) else { continue }
                    found.append(Sample(at: q, what: piece.what, deep: !covered(q, deep), exempt: piece.exempt))
                }
            }
        }
    }

    // MARK: spots

    /// Samples in neighbouring two-metre squares (and of the same exemption) make one spot.
    static func gather(_ samples: [Sample], map: GameMap) -> [Spot] {
        let cell: Float = 2
        struct Key: Hashable { var x: Int32; var z: Int32; var exempt: String? }
        var cells: [Key: [Int]] = [:]
        for (i, s) in samples.enumerated() {
            cells[Key(x: Int32((s.at.x / cell).rounded(.down)), z: Int32((s.at.z / cell).rounded(.down)), exempt: s.exempt), default: []].append(i)
        }
        var seen = Set<Key>()
        var spots: [Spot] = []
        let places = namedPlaces(map)
        for start in cells.keys where !seen.contains(start) {
            var stack = [start], members: [Int] = []
            seen.insert(start)
            while let k = stack.popLast() {
                members += cells[k]!
                for dx in Int32(-1)...1 {
                    for dz in Int32(-1)...1 {
                        let n = Key(x: k.x + dx, z: k.z + dz, exempt: k.exempt)
                        if cells[n] != nil && seen.insert(n).inserted { stack.append(n) }
                    }
                }
            }
            var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo, sum = float3.zero
            var kinds: [String: Int] = [:]
            var deepCount = 0
            for i in members {
                let s = samples[i]
                lo = simd_min(lo, s.at)
                hi = simd_max(hi, s.at)
                sum += s.at
                kinds[s.what, default: 0] += 1
                if s.deep { deepCount += 1 }
            }
            let c = sum / Float(members.count)
            spots.append(Spot(map: map.id, place: place(c, places), center: c, lo: lo, hi: hi, samples: members.count, deepSamples: deepCount,
                              kinds: kinds.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }, exempt: start.exempt))
        }
        return spots.sorted { ($0.deepSamples, $0.samples) > ($1.deepSamples, $1.samples) }
    }

    static func namedPlaces(_ map: GameMap) -> [(String, AABB)] {
        var out: [(String, AABB)] = []
        if let r = map.royale {
            for p in r.pois { out.append((p.name, AABB(min: p.center - float3(p.radius, 0, p.radius), max: p.center + float3(p.radius, 0, p.radius)))) }
        }
        for a in map.areas { out.append((a.name, a.box)) }
        if map.siteA.size.x > 0 { out.append(("A site", map.siteA)) }
        if map.siteB.size.x > 0 { out.append(("B site", map.siteB)) }
        if map.royale == nil && map.areas.isEmpty {
            if map.attackerBuy.size.x > 0 { out.append(("attacker spawn", map.attackerBuy)) }
            if map.defenderBuy.size.x > 0 { out.append(("defender spawn", map.defenderBuy)) }
        }
        for v in map.vantages { out.append((v.name, AABB(min: v.at - float3(3, 0, 3), max: v.at + float3(3, 0, 3)))) }
        return out
    }

    /// The place a point is in (the smallest that holds it), or the nearest, with how far.
    static func place(_ p: float3, _ places: [(String, AABB)]) -> String {
        func gap(_ b: AABB) -> Float {
            let dx = Swift.max(b.min.x - p.x, p.x - b.max.x, 0), dz = Swift.max(b.min.z - p.z, p.z - b.max.z, 0)
            return (dx * dx + dz * dz).squareRoot()
        }
        if let inside = places.filter({ gap($0.1) == 0 }).min(by: { $0.1.size.x * $0.1.size.z < $1.1.size.x * $1.1.size.z }) { return inside.0 }
        guard let nearest = places.min(by: { gap($0.1) < gap($1.1) }) else { return "open ground" }
        return String(format: "%@ +%.0fm", nearest.0, gap(nearest.1))
    }
}
