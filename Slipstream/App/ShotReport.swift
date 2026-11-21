import Foundation
import Metal
import simd

/// `--shot-report`: how far what bullets strike (the collision) strays from what is drawn (`ShotScene`), on every map,
/// and what tracing the drawn shapes costs. From standing spots all over a map it fires rays the way soldiers aim and
/// compares where each stops:
/// - an invisible wall: the collision stops it more than `gap` before anything drawn would;
/// - a shot through something drawn: something drawn is more than `gap` nearer than the collision.
///
/// Options: `--map <id>` for one map, `--shot-rays <n>` rays a map (20000), `--shot-out <file>` every disagreement.
enum ShotReport {
    static let gap: Float = 0.15

    struct Result {
        var map: MapID
        var build: Double
        var scene: ShotScene
        var rays: Int
        var agree: Int
        var walls: [(at: float3, by: Float, what: String)]
        var through: [(at: float3, by: Float)]
        var collisionMicros: Double
        var drawnMicros: Double
    }

    static func run() {
        let args = CommandLine.arguments
        var ids = MapID.allCases
        if let i = args.firstIndex(of: "--map"), i + 1 < args.count, let id = MapID(rawValue: args[i + 1]) { ids = [id] }
        var count = 20000
        if let i = args.firstIndex(of: "--shot-rays"), i + 1 < args.count, let n = Int(args[i + 1]) { count = n }
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let textures = TextureLibrary(device: device)
        textures.geometryOnly = true
        let models = ModelLibrary(device: device, textures: textures)
        var out = ""
        for id in ids {
            let t0 = Date()
            let map = GameMap(id: id)
            MapBuilder.addPropColliders(map: map, models: models)
            let loaded = Date().timeIntervalSince(t0)
            let t1 = Date()
            let scene = ShotScene.build(map)
            let build = Date().timeIntervalSince(t1)
            let r = compare(map, scene, count: count, build: build)
            print(String(format: "%@: map %.1f s, drawn shapes built in %.2f s: %d things, %d model triangles in %d models, %d placed triangles, %.0f MB",
                         id.title, loaded, build, scene.primitiveCount, scene.meshTriangleCount, scene.meshes.count, scene.tris.count,
                         Double(scene.bytes) / 1e6))
            print(String(format: "  %d rays: %.1f%% agree, %d invisible walls (%.2f%%), %d through something drawn (%.2f%%); a ray %.1f us on collision, %.1f us drawn",
                         r.rays, 100 * Double(r.agree) / Double(max(r.rays, 1)), r.walls.count, 100 * Double(r.walls.count) / Double(max(r.rays, 1)),
                         r.through.count, 100 * Double(r.through.count) / Double(max(r.rays, 1)), r.collisionMicros, r.drawnMicros))
            let kinds = Dictionary(grouping: r.walls, by: \.what).map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
            print("  invisible walls by what stopped them: " + kinds.prefix(12).map { "\($0.0) \($0.1)" }.joined(separator: ", "))
            if args.contains("--shot-why"), let city = map.city {
                for w in r.walls.sorted(by: { $0.by > $1.by }).prefix(8) {
                    let probe = AABB(min: w.at - 0.03, max: w.at + 0.03)
                    var lines: [String] = []
                    for b in city.boxes where b.aabb.overlaps(probe) {
                        lines.append(String(format: "box %@ flags %d shape %@ walk %@ size (%.2f %.2f %.2f)", "\(b.mat)", b.flags, "\(b.shape)", "\(b.walk.map { "\($0)" } ?? "-")",
                                            b.max.x - b.min.x, b.max.y - b.min.y, b.max.z - b.min.z))
                    }
                    if let set = city.facades {
                        for pc in set.pieces where length(pc.origin - w.at) < 4 { lines.append("facade \(pc.module.node) at \(length(pc.origin - w.at))") }
                        for fb in set.boxes where AABB(min: fb.min, max: fb.max).overlaps(probe) { lines.append("trim \(fb.mat)") }
                    }
                    print(String(format: "  wall at (%.1f, %.1f, %.1f) %.1f m: ", w.at.x, w.at.y, w.at.z, w.by) + (lines.isEmpty ? "no city box" : lines.joined(separator: "; ")))
                }
            }
            out += "== \(id.title) ==\n"
            for w in r.walls.sorted(by: { $0.by > $1.by }) { out += String(format: "wall %@ (%.2f, %.2f, %.2f) %.2f m early\n", w.what, w.at.x, w.at.y, w.at.z, w.by) }
            for w in r.through.sorted(by: { $0.by > $1.by }) { out += String(format: "through (%.2f, %.2f, %.2f) %.2f m\n", w.at.x, w.at.y, w.at.z, w.by) }
        }
        if let i = args.firstIndex(of: "--shot-out"), i + 1 < args.count { try? out.write(toFile: args[i + 1], atomically: true, encoding: .utf8) }
    }

    /// Fires `count` rays from standing spots and compares the two.
    static func compare(_ map: GameMap, _ scene: ShotScene, count: Int, build: Double) -> Result {
        let world = map.world
        var rng = SplitMix(77)
        let area = world.keepIn ?? map.royale.map { _ in world.bounds } ?? map.playArea
        // Standing spots: a random column, then each floor down it a body fits on.
        var eyes: [float3] = []
        var tries = 0
        while eyes.count < count / 8 && tries < count * 40 {
            tries += 1
            let x = rng.range(area.min.x + 1, area.max.x - 1), z = rng.range(area.min.z + 1, area.max.z - 1)
            var y: Float = 200
            for _ in 0..<6 {
                let g = world.groundHeight(at: float3(x, y, z), radius: 0.2)
                let body = AABB(min: float3(x - 0.3, g + 0.05, z - 0.3), max: float3(x + 0.3, g + 1.75, z + 0.3))
                if !world.overlaps(body), world.waterLevel(x, z).map({ $0 < g + 0.5 }) ?? true { eyes.append(float3(x, g + 1.6, z)) }
                y = g - 1.8
                if y < world.bounds.min.y { break }
            }
        }
        // Collision boxes the city never draws, to say what an invisible wall was.
        var hidden = Set<SIMD4<Int32>>()
        if let city = map.city {
            for b in city.boxes where b.flags & CityBox.hidden != 0 { hidden.insert(key(b.aabb)) }
        }
        var rays: [(float3, float3)] = []
        for e in eyes {
            for _ in 0..<8 {
                let yaw = rng.range(-.pi, .pi), pitch = rng.range(-0.35, 0.25)
                rays.append((e, viewForward(yaw: yaw, pitch: pitch)))
            }
        }
        let maxT: Float = 80
        var collision = [RayHit?](repeating: nil, count: rays.count), drawn = [RayHit?](repeating: nil, count: rays.count)
        let c0 = Date()
        for (k, r) in rays.enumerated() { collision[k] = world.raycast(origin: r.0, dir: r.1, maxT: maxT) }
        let cTime = Date().timeIntervalSince(c0)
        let saved = world.shots
        world.shots = scene
        let d0 = Date()
        for (k, r) in rays.enumerated() { drawn[k] = world.shotCast(origin: r.0, dir: r.1, maxT: maxT) }
        let dTime = Date().timeIntervalSince(d0)
        world.shots = saved
        var agree = 0
        var walls: [(float3, Float, String)] = [], through: [(float3, Float)] = []
        for k in rays.indices {
            let tc = collision[k]?.t ?? maxT, td = drawn[k]?.t ?? maxT
            if abs(tc - td) <= gap { agree += 1; continue }
            let at = rays[k].0 + rays[k].1 * Swift.min(tc, td)
            if tc < td {
                walls.append((at, td - tc, what(world, at, hidden: hidden, city: map.city)))
            } else {
                through.append((at, tc - td))
            }
        }
        return Result(map: map.id, build: build, scene: scene, rays: rays.count, agree: agree, walls: walls, through: through,
                      collisionMicros: cTime / Double(max(rays.count, 1)) * 1e6, drawnMicros: dTime / Double(max(rays.count, 1)) * 1e6)
    }

    static func key(_ b: AABB) -> SIMD4<Int32> {
        func q(_ v: Float) -> Int32 { Int32((v * 100).rounded()) }
        return SIMD4(q(b.min.x) &+ q(b.max.y) &* 7, q(b.min.z) &+ q(b.max.x) &* 3, q(b.max.z), q(b.min.y))
    }

    /// What collision a point at the end of a ray is on: a box (and whether the city ever draws it) or a prop's prism.
    static func what(_ world: World, _ p: float3, hidden: Set<SIMD4<Int32>>, city: CityModel?) -> String {
        let probe = AABB(min: p - 0.02, max: p + 0.02)
        var found: String?
        world.eachSolid(x0: probe.min.x, x1: probe.max.x, z0: probe.min.z, z1: probe.max.z) { s in
            guard found == nil, s.overlaps(probe) else { return }
            found = hidden.contains(key(s)) ? "hidden box" : "box"
        }
        if let f = found { return f }
        var prop = false
        world.eachPrism(where: { $0.overlaps(probe) }) { i in if world.prisms[i].overlaps(probe) { prop = true } }
        if prop { return "prop prism" }
        if let t = world.terrain, abs(t.height(p.x, p.z) - p.y) < 0.1 { return "ground" }
        return "other"
    }
}
