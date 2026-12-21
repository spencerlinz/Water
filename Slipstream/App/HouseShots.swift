import Foundation
import Metal
import QuartzCore
import simd

/// `--house-shots <dir>`: a house with a pitched roof on Big Austin coming down, rendered with no window. First the
/// whole house (its ground floor walls giving way, everything over it groaning and then coming down), a still every fifth
/// of a second from the street (`NN_house_strip_*.png`) and from up at the height of its eaves (`NN_house_eaves_*.png`),
/// and what is left; then another house whose roof alone is brought down onto its top
/// floor, the walls left standing (`NN_roof_strip_*.png`). Each run prints how far any falling piece of the roof ever
/// stood above where the roof was, or above lying flat on the top floor (0.6 m over the eaves), whichever is higher
/// (`above roofline`): the pieces keep to the slope or under it.
enum HouseShots {
    static func run(directory: String) {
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
        let W = 1280, H = 720
        var shot = 0
        var camera = (eye: float3.zero, at: float3(0, 0, -1))
        func render() {
            presenter.buildFrame(frame, dt: 1 / 60)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            frame.vmParticles.removeAll()
            frame.eye = camera.eye
            (frame.yaw, frame.pitch) = FrameBench.look(from: camera.eye, at: camera.at)
            frame.roll = 0
            frame.lights.removeAll()
            frame.debris = game.collapseDebrisVertices()
            let view = float4x4.lookAt(eye: camera.eye, target: camera.eye + viewForward(yaw: frame.yaw, pitch: frame.pitch), up: float3(0, 1, 0))
            frame.particles.removeAll()
            game.effects.build(into: frame, eye: camera.eye, right: float3(view.columns.0.x, view.columns.1.x, view.columns.2.x),
                               up: float3(view.columns.0.y, view.columns.1.y, view.columns.2.y))
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            guard let cb = renderer.render(frame: frame, width: W, height: H) else { return }
            cb.commit()
            cb.waitUntilCompleted()
        }
        func settle() {
            var calm = 0
            for _ in 0..<900 {
                render()
                if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                if calm >= 4 { return }
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
        func look(_ eye: float3, _ at: float3) {
            camera = (eye, at)
            settle()
        }
        func step(_ seconds: Float, watch: (() -> Void)? = nil) {
            var t: Float = 0
            while t < seconds {
                r.damage = 0
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                watch?()
                t += 1 / 60
            }
        }
        func save(_ name: String) {
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        func snap(_ name: String) {
            render()
            save(name)
        }
        let sees = { (a: float3, b: float3) in world.lineOfSight(a, b) && world.foliage.cover(a, b) < 0.1 }
        func center(_ bd: StructureBuilding) -> float3 { float3((bd.x0 + bd.x1) * 0.5, bd.base, (bd.z0 + bd.z1) * 0.5) }

        // Houses: a building with a pitched roof, one or two storeys, no bigger than a house.
        let houses = s.buildings.indices.filter { i in
            let b = s.buildings[i]
            guard !b.tower, !b.piece, !b.bridge, b.storeys <= 2, b.x1 - b.x0 < 18, b.z1 - b.z0 < 18, b.bounds.min.x <= b.bounds.max.x else { return false }
            return b.parts.contains { s.info($0).kind == .roof }
        }.map { Int32($0) }
        print("\(houses.count) houses with pitched roofs")

        /// Where the roof of house `b` was over a point (its slope), or nil off it.
        func roofline(_ b: Int32, _ p: float2) -> Float? {
            var best: Float?
            for id in s.buildings[Int(b)].parts where s.info(id).kind == .roof {
                let q = s.bounds(id)
                guard p.x >= q.min.x - 0.05, p.x <= q.max.x + 0.05, p.y >= q.min.z - 0.05, p.y <= q.max.z + 0.05 else { continue }
                let bd = s.buildings[Int(b)]
                let across = bd.alongX ? (p.y - (q.min.z + q.max.z) * 0.5) / ((q.max.z - q.min.z) * 0.5)
                    : (p.x - (q.min.x + q.max.x) * 0.5) / ((q.max.x - q.min.x) * 0.5)
                let h = q.min.y + (q.max.y - q.min.y) * Swift.max(0, 1 - abs(across))
                best = Swift.max(best ?? -.greatestFiniteMagnitude, h)
            }
            return best
        }
        /// How far the highest corner of any piece falling stands over the roof as it was, or over lying flat on the top floor.
        func worstAbove(_ b: Int32) -> Float {
            let bd = s.buildings[Int(b)]
            let eaves = bd.base + Float(bd.storeys) * bd.fh
            var worst: Float = -.greatestFiniteMagnitude
            for c in game.collapse.debris {
                let h = c.half * c.scale
                for k in 0..<8 {
                    let l = float3(k & 1 == 0 ? -h.x : h.x, k & 2 == 0 ? -h.y : h.y, k & 4 == 0 ? -h.z : h.z)
                    let p = c.pos + c.rot.act(l)
                    let line = Swift.max(roofline(b, float2(p.x, p.z)) ?? eaves, eaves + 0.6)
                    worst = Swift.max(worst, p.y - line)
                }
            }
            return worst
        }
        func viewpoint(_ b: Int32, distance: Float, lift: Float) -> (eye: float3, at: float3, out: float3)? {
            let bd = s.buildings[Int(b)]
            let c = center(bd), top = bd.bounds.max.y
            for side in UInt8(0)..<4 {
                guard let face = FacadeFace(rawValue: side) else { continue }
                let o = face.out
                let right = float3(o.z, 0, -o.x)
                let half = abs(o.x) > 0.5 ? (bd.x1 - bd.x0) * 0.5 : (bd.z1 - bd.z0) * 0.5
                let width = abs(o.x) > 0.5 ? (bd.z1 - bd.z0) : (bd.x1 - bd.x0)
                let foot = c + o * (half + distance) + right * distance * 0.35
                let g = world.groundHeight(at: float3(foot.x, top + 5, foot.z), radius: 0.3)
                guard abs(g - bd.base) < 1.5 else { continue }
                let eye = float3(foot.x, g + lift, foot.z)
                let at = float3(c.x, bd.base + (top - bd.base) * 0.5, c.z)
                let off = c + o * (half + 0.4)
                guard !world.overlaps(AABB(min: eye - 0.3, max: eye + 0.3)),
                      sees(eye, float3(off.x, top - 0.3, off.z)), sees(eye, float3(off.x, bd.base + 1, off.z)),
                      sees(eye, off + float3(0, 1.5, 0) + right * width * 0.4), sees(eye, off + float3(0, 1.5, 0) - right * width * 0.4),
                      sees(eye, float3(c.x, top + 0.3, c.z))
                else { continue }
                return (eye, at, o)
            }
            return nil
        }
        var picks: [(b: Int32, eye: float3, at: float3, out: float3)] = []
        for b in houses where picks.count < 2 {
            guard picks.allSatisfy({ simd_length(center(s.buildings[Int($0.b)]) - center(s.buildings[Int(b)])) > 60 }) else { continue }
            for d: Float in [16, 20, 13, 24] {
                if let v = viewpoint(b, distance: d, lift: 3.2), viewpoint(b, distance: d, lift: s.buildings[Int(b)].roofTop - s.buildings[Int(b)].base + 1.5) != nil {
                    picks.append((b, v.eye, v.at, v.out))
                    break
                }
            }
        }
        guard picks.count == 2 else {
            print("no two houses with a clear view for the shots (\(picks.count))")
            return
        }

        // MARK: the whole house

        let p = picks[0]
        let bd = s.buildings[Int(p.b)]
        let roofs = bd.parts.filter { s.info($0).kind == .roof }
        print(String(format: "house %d: %d storeys, %.0f x %.0f m, %d roof sections, eaves %.1f m, ridge %.1f m, at (%.0f, %.0f)", p.b, bd.storeys,
                     bd.x1 - bd.x0, bd.z1 - bd.z0, roofs.count, bd.roofTop - bd.base, bd.bounds.max.y - bd.base, center(bd).x, center(bd).z))
        me.pos = p.eye + p.out * 30
        let eavesLift = bd.bounds.max.y - bd.base + 1.0
        let high = viewpoint(p.b, distance: simd_length(float2(p.eye.x, p.eye.z) - float2(center(bd).x, center(bd).z)) * 0.8, lift: eavesLift)
            ?? (p.eye + float3(0, eavesLift - 3.2, 0), p.at, p.out)
        look(p.eye, p.at)
        snap("house_before")
        look(high.eye, high.at)
        snap("house_before_eaves")
        let walls = bd.parts.filter { s.info($0).kind.isWall && s.info($0).storey == 0 && s.bounds($0).min.x <= s.bounds($0).max.x }

        // The house coming down, a still every fifth of a second from the street and from up at its eaves.
        var worstHouse: Float = -.greatestFiniteMagnitude
        game.bringDown(p.b, walls, by: -1)
        for k in 0..<22 {
            look(p.eye, p.at)
            snap(String(format: "house_strip_%02d", k))
            look(high.eye, high.at)
            snap(String(format: "house_eaves_%02d", k))
            step(0.2) { worstHouse = Swift.max(worstHouse, worstAbove(p.b)) }
        }
        step(3) { worstHouse = Swift.max(worstHouse, worstAbove(p.b)) }
        look(p.eye, p.at)
        snap("house_after")
        look(high.eye, high.at)
        snap("house_after_eaves")
        print(String(format: "whole house: %d of %d parts down; above roofline at most %.2f m", world.damage.current.fallen[p.b]?.parts.count ?? 0,
                     bd.parts.count, worstHouse))
        let c = center(bd)
        let right = float3(p.out.z, 0, -p.out.x)
        let half = abs(p.out.x) > 0.5 ? (bd.x1 - bd.x0) * 0.5 : (bd.z1 - bd.z0) * 0.5
        look(c + p.out * (half + 5) + right * 3 + float3(0, 2.0, 0), c + float3(0, 0.8, 0))
        snap("house_heap_close")
        look(c + p.out * (half + 14) + right * 8 + float3(0, 12, 0), c + float3(0, 1, 0))
        snap("house_heap_above")

        // MARK: a roof alone

        let q = picks[1]
        let qb = s.buildings[Int(q.b)]
        let qroofs = qb.parts.filter { s.info($0).kind == .roof }
        print(String(format: "house %d: %d storeys, %.0f x %.0f m, %d roof sections, at (%.0f, %.0f)", q.b, qb.storeys, qb.x1 - qb.x0, qb.z1 - qb.z0,
                     qroofs.count, center(qb).x, center(qb).z))
        me.pos = q.eye + q.out * 30
        let qhigh = viewpoint(q.b, distance: simd_length(float2(q.eye.x, q.eye.z) - float2(center(qb).x, center(qb).z)), lift: qb.bounds.max.y - qb.base + 1.5)
            ?? (q.eye, q.at, q.out)
        look(qhigh.eye, qhigh.at)
        snap("roof_before")
        var worst: Float = -.greatestFiniteMagnitude
        game.bringDown(q.b, qroofs, by: -1)
        for k in 0..<16 {
            snap(String(format: "roof_strip_%02d", k))
            step(0.2) { worst = Swift.max(worst, worstAbove(q.b)) }
        }
        step(3) { worst = Swift.max(worst, worstAbove(q.b)) }
        snap("roof_after")
        look(q.eye, q.at)
        snap("roof_after_street")
        print(String(format: "roof alone: %d of %d parts down; above roofline at most %.2f m", world.damage.current.fallen[q.b]?.parts.count ?? 0,
                     qb.parts.count, worst))
    }
}
