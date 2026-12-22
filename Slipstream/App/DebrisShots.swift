import Foundation
import Metal
import simd

/// `--debris-shots <dir> [only]`: what things look like broken, close up, on Big Austin with no window: the small things a mech
/// walks over (a bench, a bin, a bag, a planter, a crate), each before and as it breaks, with a SEEKER in the match; cover
/// blown apart (crates, a barrier, a container, a brick wall); a house and a brick building brought down, from the street
/// and at the heap's edge; a hole blown in a wall and what lies under it. Prints what each frame costs the GPU, at the top
/// step and at step 1. `only`: just the scenes whose names contain it.
enum DebrisShots {
    static func run(directory: String, only: String? = nil) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 8
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 8)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let frame = RenderFrame()
        guard let r = game.royale, let me = game.player, let city = map.city, let s = city.structure, let ws = renderer.worldStream else { return }
        let waitStart = Date()
        while map.world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        for v in game.soldiers where v.kit.aboard { game.leaveShip(v, r) }
        r.phase = .live
        for v in game.soldiers where v !== me { v.brain = nil; v.alive = false; v.pos = float3(5000, 0, 5000) }
        me.brain = nil
        let world = map.world
        let W = 1600, H = 900
        var camera = (eye: float3.zero, at: float3(0, 0, -1))
        func render() -> Double {
            presenter.buildFrame(frame, dt: 1 / 60)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            frame.vmParticles.removeAll()
            frame.eye = camera.eye
            (frame.yaw, frame.pitch) = FrameBench.look(from: camera.eye, at: camera.at)
            frame.roll = 0
            frame.fovY = 60 * .pi / 180
            frame.particles.removeAll()
            frame.lights.removeAll()
            let view = float4x4.lookAt(eye: camera.eye, target: camera.eye + viewForward(yaw: frame.yaw, pitch: frame.pitch), up: float3(0, 1, 0))
            game.effects.build(into: frame, eye: camera.eye, right: float3(view.columns.0.x, view.columns.1.x, view.columns.2.x),
                               up: float3(view.columns.0.y, view.columns.1.y, view.columns.2.y))
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            guard let cb = renderer.render(frame: frame, width: W, height: H) else { return 0 }
            cb.commit()
            cb.waitUntilCompleted()
            return (cb.gpuEndTime - cb.gpuStartTime) * 1000
        }
        func look(_ eye: float3, _ at: float3) {
            camera = (eye, at)
            var calm = 0
            for _ in 0..<900 {
                _ = render()
                if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                if calm >= 4 { return }
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
        func play(_ seconds: Float) {
            for _ in 0..<Int((seconds * 60).rounded()) {
                r.damage = 0
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                _ = render()
            }
        }
        func snap(_ name: String) {
            _ = render()
            renderer.savePNG(to: "\(directory)/\(name).png")
            print("saved \(name): \(game.collapse.debris.count) bits, \(game.collapse.lumps.count) lumps")
        }
        /// The least the frame takes the GPU of many (what other work on the machine does not add to), and the median.
        func cost(_ name: String) {
            // (Turn about, the GPU kept busy all the while: left idle between frames it slows down, and a frame takes twice
            // as long for no reason of its own.)
            var ms: [Int: [Double]] = [:]
            for round in 0..<5 {
                for q in [4, 2, 1] {
                    renderer.quality = .preset(q)
                    for _ in 0..<(round == 0 ? 60 : 15) { _ = render() }
                    ms[q, default: []] += (0..<50).map { _ in render() }
                }
            }
            let t0 = Date()
            for _ in 0..<20 { _ = game.collapseDebrisVertices() }
            let made = Date().timeIntervalSince(t0) * 50
            for q in [4, 2, 1] {
                let o = ms[q]!.sorted()
                print(String(format: "cost %@ step %d: GPU %.2f ms least, %.2f tenth, %.2f quarter, %.2f median; %d bits, %d corners, made in %.2f ms", name, q,
                             o[0], o[o.count / 10], o[o.count / 4], o[o.count / 2], game.collapse.debris.count, frame.debris.count, made))
            }
            renderer.quality = .preset(4)
            for _ in 0..<4 { _ = render() }
        }
        func wanted(_ name: String) -> Bool { only.map { name.contains($0) } ?? true }
        let sees = { (a: float3, b: float3) in world.lineOfSight(a, b) && world.foliage.cover(a, b) < 0.05 }
        func pid(_ b: Int32) -> UInt32 { s.buildings[Int(b)].foundation + 1 }
        func mid(_ q: AABB) -> float3 { (q.min + q.max) * 0.5 }
        func ground(_ p: float3) -> Float { city.heightAt(p.x, p.z) }
        /// Where to see a thing from: `far` off, `up` over the ground, nothing between.
        func eye(for q: AABB, far: Float, up: Float) -> float3? {
            let c = mid(q)
            for k in 0..<12 {
                let a = Float(k) / 12 * 2 * .pi + 0.6
                let foot = c + float3(cos(a), 0, sin(a)) * far
                let e = float3(foot.x, ground(foot) + up, foot.z)
                guard abs(ground(foot) - ground(c)) < 1, !world.overlaps(AABB(min: e - 0.4, max: e + 0.4)), sees(e, float3(c.x, q.max.y + 0.1, c.z)),
                      s.buildings(near: AABB(min: simd_min(e, c) - 2, max: simd_max(e, c) + 2)).count < 4 else { continue }
                return e
            }
            return nil
        }
        // A SEEKER in the match, a long way off.
        game.mechSerial += 1
        let seeker = Mech(id: game.mechSerial, owner: me.id, squad: me.squad, at: float3(0, 300, 0), yaw: 0, kind: .seeker)
        seeker.dropT = 0
        seeker.health = seeker.spec.maxHealth
        game.mechs.append(seeker)
        func away(_ e: float3, _ c: float3) {
            let d = simd_normalize(float3(e.x - c.x, 0, e.z - c.z))
            me.pos = e + d * 40
            let p = e + d * 60
            seeker.pos = float3(p.x, ground(p), p.z)
        }

        let pieces = s.buildings.indices.filter { s.buildings[$0].piece }.map { Int32($0) }
        func propName(_ b: Int32) -> String? {
            guard s.buildings[Int(b)].parts.count == 2, city.partSolids[pid(b)] == nil, let p = s.riderProps[pid(b)]?.first else { return nil }
            return city.propModels[Int(city.props[Int(p)].model)]
        }

        // MARK: the small things

        var kinds: [String: [Int32]] = [:]
        for b in pieces { if let n = propName(b) { kinds[n, default: []].append(b) } }
        print("props on their own: " + kinds.sorted { $0.value.count > $1.value.count }.map { "\($0.value.count) \($0.key)" }.joined(separator: ", "))
        for want in ["bench", "trash", "bag", "planter", "crate", "chair", "cone", "mailbox", "table"] where wanted("small_" + want) {
            var done = false
            for n in kinds.keys.sorted() where n.contains(want) && !done {
                for b in kinds[n]!.prefix(60) where !done {
                    let q = s.bounds(pid(b)), c = mid(q)
                    let size = length(q.max - q.min)
                    guard let e = eye(for: q, far: 2.2 + size * 1.1, up: 1.7) else { continue }
                    done = true
                    print("small_\(want): \(n), \(s.material(pid(b)))")
                    away(e, c)
                    look(e, float3(c.x, ground(c) + 0.25, c.z))
                    snap("small_\(want)_0")
                    game.bringDown(b, [pid(b)], by: -1)
                    play(0.12)
                    snap("small_\(want)_1")
                    play(0.4)
                    snap("small_\(want)_2")
                    play(3)
                    snap("small_\(want)_3")
                }
            }
            if !done { print("small_\(want): none in clear view") }
        }

        // MARK: cover

        func isPiece(_ kind: String, _ b: Int32) -> Bool {
            guard city.partSolids[pid(b)] != nil else { return false }
            let q = s.bounds(pid(b)), z = q.max - q.min, m = s.material(pid(b))
            let long = Swift.max(z.x, z.z), short = Swift.min(z.x, z.z)
            switch kind {
            case "crates": return m == .wood && long < 4 && z.y > 0.8 && z.y < 2.5
            case "barrier": return m == .concrete && long > 2.5 && long < 4.2 && short < 0.9 && z.y > 0.6 && z.y < 1.4
            case "container": return long > 11.9 && long < 13.4 && short > 2.3 && short < 3 && z.y > 2.8 && z.y < 3.7
            case "brickwall": return m == .brick && z.y > 0.7 && long < 9
            default: return false
            }
        }
        for kind in ["crates", "barrier", "container", "brickwall"] where wanted("cover_" + kind) {
            var done = false
            for b in pieces where !done && isPiece(kind, b) {
                let q = s.bounds(pid(b)), c = mid(q)
                let size = length(q.max - q.min)
                guard let e = eye(for: q, far: 3 + size * 0.8, up: 2.2) else { continue }
                done = true
                away(e, c)
                look(e, float3(c.x, ground(c) + 0.4, c.z))
                snap("cover_\(kind)_0")
                game.bringDown(b, [pid(b)], by: -1)
                play(0.35)
                snap("cover_\(kind)_1")
                play(3)
                snap("cover_\(kind)_2")
                cost("cover_\(kind)")
                let d = simd_normalize(float3(e.x - c.x, 0, e.z - c.z))
                look(float3(c.x, ground(c) + 1.2, c.z) + d * 3.2, float3(c.x, ground(c), c.z))
                snap("cover_\(kind)_3_close")
            }
            if !done { print("cover_\(kind): none in clear view") }
        }

        // MARK: buildings

        func buildings(_ kind: String) -> [Int32] {
            s.buildings.indices.filter { i in
                let b = s.buildings[i]
                guard !b.piece, !b.tower, !b.bridge, b.bounds.min.x <= b.bounds.max.x else { return false }
                let w = b.x1 - b.x0, d = b.z1 - b.z0
                switch kind {
                case "house": return b.storeys <= 2 && b.parts.contains { s.info($0).kind == .roof } && b.wallMat != .brick && w < 20 && d < 20
                case "brick": return b.storeys >= 2 && b.storeys <= 4 && b.wallMat == .brick && w < 30 && d < 30
                default: return b.storeys >= 3 && b.storeys <= 5 && (b.wallMat == .concrete || b.wallMat == .plaster) && w < 40 && d < 40
                }
            }.map { Int32($0) }
        }
        for kind in ["house", "brick", "concrete"] where wanted("building_" + kind) {
            var done = false
            for b in buildings(kind) where !done {
                let bd = s.buildings[Int(b)]
                let c = float3((bd.x0 + bd.x1) * 0.5, bd.base, (bd.z0 + bd.z1) * 0.5)
                for side in UInt8(0)..<4 where !done {
                    guard let o = FacadeFace(rawValue: side)?.out else { continue }
                    let half = abs(o.x) > 0.5 ? (bd.x1 - bd.x0) * 0.5 : (bd.z1 - bd.z0) * 0.5
                    let right = float3(o.z, 0, -o.x)
                    let far = c + o * (half + 16) + right * 5
                    let e = float3(far.x, ground(far) + 2.2, far.z)
                    let near = c + o * (half + 5) + right * 1.5
                    let e2 = float3(near.x, ground(near) + 1.8, near.z)
                    let face = c + o * (half + 0.4)
                    guard abs(ground(far) - bd.base) < 1.5, abs(ground(near) - bd.base) < 1.5, !world.overlaps(AABB(min: e - 0.4, max: e + 0.4)),
                          !world.overlaps(AABB(min: e2 - 0.4, max: e2 + 0.4)), sees(e, face + float3(0, 1.5, 0)), sees(e, face + right * 4 + float3(0, 1, 0)),
                          sees(e, face - right * 4 + float3(0, 2, 0)), sees(e2, face + float3(0, 0.5, 0)) else { continue }
                    done = true
                    print("building_\(kind): \(bd.wallMat), \(bd.storeys) storeys, at (\(c.x), \(c.z))")
                    away(e, c)
                    look(e, face + float3(0, 2, 0))
                    snap("building_\(kind)_0")
                    let walls = bd.parts.filter { s.info($0).kind.isWall && s.info($0).storey == 0 && s.bounds($0).min.x <= s.bounds($0).max.x }
                    game.bringDown(b, walls, by: -1)
                    play(0.5)
                    snap("building_\(kind)_1")
                    play(1.0)
                    snap("building_\(kind)_2")
                    cost("building_\(kind)_falling")
                    play(12)
                    snap("building_\(kind)_3")
                    cost("building_\(kind)_heap")
                    look(e2, float3(c.x, bd.base + 0.6, c.z))
                    snap("building_\(kind)_4_close")
                    cost("building_\(kind)_close")
                    look(e2 + o * 1.5 - float3(0, 0.6, 0), face + float3(0, 0.1, 0) + o)
                    snap("building_\(kind)_5_edge")
                }
            }
            if !done { print("building_\(kind): none in clear view") }
        }

        // MARK: a hole in a wall

        for kind in ["brick", "house"] where wanted("hole_" + kind) {
            game.resetDestruction()
            var done = false
            for b in buildings(kind).reversed() where !done {
                let bd = s.buildings[Int(b)]
                for id in bd.parts where !done && s.info(id).kind == .pier && s.info(id).storey == 0 {
                    guard let o = FacadeFace(rawValue: s.info(id).side)?.out else { continue }
                    let q = s.bounds(id)
                    guard q.min.x <= q.max.x else { continue }
                    let at = float3((q.min.x + q.max.x) * 0.5, bd.base + 1.2, (q.min.z + q.max.z) * 0.5)
                    let foot = at + o * 5 + float3(o.z, 0, -o.x) * 1.5
                    let e = float3(foot.x, ground(foot) + 1.7, foot.z)
                    guard abs(ground(foot) - bd.base) < 1, !world.overlaps(AABB(min: e - 0.4, max: e + 0.4)), sees(e, at + o * 0.4),
                          let hit = world.shotCast(origin: at + o * 3, dir: -o, maxT: 4), abs(hit.normal.y) < 0.1 else { continue }
                    guard game.blastWall(at: hit.position, hit: hit, kind: Projectile.Kind.rocket.rawValue) != nil else { continue }
                    done = true
                    away(e, at)
                    camera = (e, at - float3(0, 0.6, 0))
                    play(0.25)
                    snap("hole_\(kind)_1")
                    play(6)
                    look(e, at - float3(0, 0.6, 0))
                    snap("hole_\(kind)_2")
                }
            }
            if !done { print("hole_\(kind): none in clear view") }
        }
    }
}
