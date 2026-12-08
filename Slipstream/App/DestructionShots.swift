import Foundation
import Metal
import QuartzCore
import simd

/// `--destruction-shots <dir>`: cars and walls giving way on Big Austin, rendered with no window: a mech's foot coming
/// down on a car and the car going up, the burning wreck after; a wall before a rocket, as it goes off, and after; the
/// hole from outside, from inside, along the wall and from afar; a frag's smaller hole. Then what the holes cost to draw.
enum DestructionShots {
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
        guard let r = game.royale, let me = game.player, let city = map.city, let ws = renderer.worldStream else { return }
        let waitStart = Date()
        while map.world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.alive = false; s.pos = float3(5000, 0, 5000) }
        me.brain = nil
        let world = map.world
        let W = 1600, H = 900
        var shot = 0
        var camera = (eye: float3.zero, at: float3(0, 0, -1))
        var fov: Float?
        func render() -> MTLCommandBuffer? {
            presenter.buildFrame(frame, dt: 1 / 60)
            // A free camera: no first-person gun.
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            frame.vmParticles.removeAll()
            frame.eye = camera.eye
            (frame.yaw, frame.pitch) = FrameBench.look(from: camera.eye, at: camera.at)
            frame.roll = 0
            if let f = fov { frame.fovY = f }
            // The effects, turned to face this camera rather than the player's.
            frame.particles.removeAll()
            frame.lights.removeAll()
            frame.debris = game.collapseDebrisVertices()
            let view = float4x4.lookAt(eye: camera.eye, target: camera.eye + viewForward(yaw: frame.yaw, pitch: frame.pitch), up: float3(0, 1, 0))
            game.effects.build(into: frame, eye: camera.eye, right: float3(view.columns.0.x, view.columns.1.x, view.columns.2.x),
                               up: float3(view.columns.0.y, view.columns.1.y, view.columns.2.y))
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            guard let cb = renderer.render(frame: frame, width: W, height: H) else { return nil }
            cb.commit()
            cb.waitUntilCompleted()
            return cb
        }
        /// Frames, the game standing still, until the city round the camera has streamed in.
        func settle() {
            var calm = 0
            for _ in 0..<900 {
                _ = render()
                if ws.isSettled && ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
                if calm >= 4 { return }
                Thread.sleep(forTimeInterval: 0.002)
            }
        }
        func look(_ eye: float3, _ at: float3) {
            camera = (eye, at)
            settle()
        }
        func play(_ seconds: Float, cmd: UserCmd? = nil, follow: (() -> (float3, float3))? = nil) {
            var t: Float = 0
            while t < seconds {
                game.update(dt: 1 / 60, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
                if let f = follow { camera = f() }
                _ = render()
                t += 1 / 60
            }
        }
        func snap(_ name: String) {
            _ = render()
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }

        // MARK: a car under a mech's foot

        let cars = city.cars
        var plan: (car: CarIndex.Car, from: float3, yaw: Float, d: float3)?
        for c in cars.cars where plan == nil {
            let size = c.bounds.max - c.bounds.min
            guard size.y > 1.2, size.y < 1.9, c.solids.count > 0 else { continue }
            let mid = c.bounds.center
            for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] where plan == nil {
                let half = abs(d.x) > 0 ? size.x * 0.5 : size.z * 0.5
                let from = mid + d * (half + 9)
                let g0 = game.mechGround(float3(from.x, mid.y + 3, from.z))
                guard abs(g0 - c.bounds.min.y) < 0.4, !game.mechBlocked(float3(from.x, g0, from.z)) else { continue }
                var clear = true
                for k in 0...Int(half + 16) {
                    let q = mid + d * Float(k)
                    if Float(k) > half + 1, game.mechBlocked(float3(q.x, g0, q.z)) || abs(world.groundHeight(at: float3(q.x, mid.y + 2, q.z)) - g0) > 0.4 { clear = false; break }
                    cars.near(q, radius: 4.5) { o in if o.prop != c.prop { clear = false } }
                }
                // Room for the camera off to the side, too, out of the trees.
                let side = float3(d.z, 0, -d.x)
                let cam = mid + side * 14 + d * 6 + float3(0, 3, 0)
                let close = mid + side * 4.5 - d * 3 + float3(0, 1.8, 0)
                let sees = { (a: float3, b: float3) in world.lineOfSight(a, b) && world.foliage.cover(a, b) < 0.05 }
                if clear && sees(cam, mid + float3(0, 1, 0)) && sees(cam, from + float3(0, 8, 0)) && sees(close, mid + float3(0, 0.5, 0))
                    && sees(cam + float3(0, 2, 0), cam - float3(0, 2, 0)) && sees(close + float3(0, 1, 0), close - float3(0, 1, 0)) {
                    plan = (c, float3(from.x, g0, from.z), atan2(d.x, d.z), d)
                }
            }
        }
        if let p = plan {
            let mid = p.car.bounds.center
            let mech = Mech(id: 1, owner: me.id, squad: me.squad, at: p.from, yaw: p.yaw)
            mech.dropT = 0
            game.mechs.append(mech)
            me.pos = p.from
            game.boardMech(me, mech)
            play(Mech.embarkTime + 0.1, cmd: UserCmd(yaw: p.yaw, pitch: 0))
            let side = float3(p.d.z, 0, -p.d.x)
            let cam = mid + side * 14 + p.d * 6 + float3(0, 3, 0)
            look(cam, mid + p.d * 4 + float3(0, 4, 0))
            snap("car_before")
            var walk = UserCmd(yaw: p.yaw, pitch: 0)
            walk.forward = 1
            var t: Float = 0
            while world.damage.current.wrecks[p.car.prop] == nil && t < 5 {
                play(1 / 60, cmd: walk)
                t += 1 / 60
            }
            camera.at = mid + float3(0, 2.5, 0)
            play(0.1, cmd: UserCmd(yaw: p.yaw, pitch: 0))
            snap("car_stomped_exploding")
            play(0.35, cmd: UserCmd(yaw: p.yaw, pitch: 0))
            snap("car_fireball")
            // The mech walks on over it.
            play(1.4, cmd: walk)
            play(2.5, cmd: UserCmd(yaw: p.yaw, pitch: 0))
            snap("car_wreck_burning")
            game.leaveMech(me, mech, ejected: false)
            game.mechs.removeAll()
            me.pos = float3(5000, 0, 5000)
            let close = mid + side * 4.5 - p.d * 3 + float3(0, 1.8, 0)
            look(close, mid)
            play(6)
            snap("car_wreck_close")
            // A shot at the wreck meets it as drawn.
            let o = mid + side * 4.5 + float3(0, 0.45, 0)
            if let h = world.shotCast(origin: o, dir: normalize(mid - o), maxT: 8) {
                print(String(format: "  a shot at the wreck meets it %.2f m up, %.2f m from its middle", h.position.y - city.props[Int(p.car.prop)].position.y, length(float2(h.position.x - mid.x, h.position.z - mid.z))))
            }
        } else {
            print("no car found for the shots")
        }

        // MARK: a rocket against a wall

        var wallPlan: (box: CityBox, n: float3, at: float3)?
        var rejected = [Int](repeating: 0, count: 8)
        for b in city.boxes where wallPlan == nil && Game.isWallBox(b) && b.flags & CityBox.interior == 0 {
            let s = b.max - b.min
            for face in [FacadeFace.north, .south, .west, .east] where wallPlan == nil {
                let alongX = face == .west || face == .east
                let t = alongX ? s.x : s.z, w = alongX ? s.z : s.x
                guard t > 0.2, t < 0.4, w > 4.5, s.y > 2.6 else { continue }
                let n = face.out
                var at = b.center
                at.y = b.min.y + 1.2
                if alongX { at.x = n.x > 0 ? b.max.x : b.min.x } else { at.z = n.z > 0 ? b.max.z : b.min.z }
                let g = world.groundHeight(at: float3((at + n * 1.5).x, b.min.y + 0.5, (at + n * 1.5).z), radius: 0.3)
                guard b.min.y - g < 0.35, b.min.y - g > -0.05 else { rejected[0] += 1; continue }
                guard let hit = world.shotCast(origin: at + n * 9, dir: -n, maxT: 10), abs(hit.t - 9) < 0.6, dot(hit.normal, n) > 0.7 else { rejected[1] += 1; continue }
                // The open sky outside, a room behind.
                guard world.raycast(origin: at + n * 3 + float3(0, 1.5, 0), dir: float3(0, 1, 0), maxT: 80) == nil else { rejected[2] += 1; continue }
                guard world.raycast(origin: at - n * (t + 0.1) + float3(0, 1.5, 0), dir: float3(0, 1, 0), maxT: 8) != nil else { rejected[3] += 1; continue }
                // The cameras outside out of the trees.
                let sees = { (a: float3, b: float3) in world.lineOfSight(a, b) && world.foliage.cover(a, b) < 0.4 }
                guard sees(at + n * 8 + float3(0, 0.6, 0), at + n * 0.3), sees(at + n * 3.2, at + n * 0.3) else { rejected[4] += 1; continue }
                // No stairs or furniture against it inside.
                let rt = float3(n.z, 0, -n.x)
                var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
                for p in [at - n * (t + 0.03) + rt * 0.8, at - n * (t + 2.5) - rt * 0.8] {
                    lo = simd_min(lo, p)
                    hi = simd_max(hi, p)
                }
                lo.y = b.min.y + 0.25
                hi.y = b.min.y + 2.1
                guard !world.overlaps(AABB(min: lo, max: hi)) else { rejected[5] += 1; continue }
                wallPlan = (b, n, at)
            }
        }
        if wallPlan == nil { print("walls passed over: \(rejected)") }
        guard let wp = wallPlan else {
            print("no wall found for the shots")
            return
        }
        let n = wp.n
        let right = float3(n.z, 0, -n.x)
        let thick = abs(n.x) > 0 ? wp.box.max.x - wp.box.min.x : wp.box.max.z - wp.box.min.z
        let front = wp.at + n * 8 + right * 1.5 + float3(0, 0.6, 0)
        look(front, wp.at)
        snap("wall_before")
        game.projectiles.append(Projectile(kind: .mechRocket, pos: wp.at + n * 8.5, vel: -n * Mech.rocketSpeed, shooter: me.id, mech: -1, life: 3))
        var t: Float = 0
        let count = world.damage.current.holes.count
        while world.damage.current.holes.count == count && t < 1 {
            play(1 / 60)
            t += 1 / 60
        }
        play(0.08)
        snap("wall_rocket_blast")
        play(0.6)
        snap("wall_dust")
        play(4.5)
        snap("wall_after")
        guard let hole = world.damage.current.holes.last else {
            print("no hole")
            return
        }
        let c = hole.center
        look(c + n * 3.2 + float3(0, 0.25, 0), c - n * 4)
        snap("hole_from_outside")
        look(c + n * 2.5 + right * 2.6 + float3(0, 0.4, 0), c)
        snap("hole_rim_oblique")
        look(c - n * (thick + 3.2) + right * 0.6 + float3(0, 0.3, 0), c + n * 6)
        snap("hole_from_inside")
        look(c - n * (thick + 1.8) - right * 2.2 + float3(0, -0.2, 0), c + right * 0.4)
        snap("hole_rim_inside")
        look(c + n * 60 + right * 15 + float3(0, 12, 0), c)
        snap("hole_60m")
        // From afar the building is drawn as its outside alone: the hole is a blackened patch on it. Through a long lens.
        fov = 7 * .pi / 180
        look(c + n * 320 + right * 60 + float3(0, 50, 0), c)
        snap("hole_320m_shell")
        fov = nil

        // MARK: a frag's smaller hole, beside the rocket's

        let fragAt = c + right * (dot(wp.box.center - c, right) >= 0 ? 1 : -1) * 0 + n * 0.2
        _ = fragAt
        var fragDone = false
        for b in city.boxes where !fragDone && Game.isWallBox(b) && b.flags & CityBox.interior == 0 {
            let s = b.max - b.min
            guard s.y > 2.4, s.x > 3.5 || s.z > 3.5, length(b.center - wp.box.center) > 40 else { continue }
            let nn: float3 = s.x < s.z ? float3(1, 0, 0) : float3(0, 0, 1)
            var at = b.center
            if s.x < s.z { at.x = b.max.x } else { at.z = b.max.z }
            at.y = b.min.y
            let spot = at + nn * 0.2
            let g = world.groundHeight(at: float3(spot.x, b.min.y + 0.4, spot.z), radius: 0.05)
            guard abs(g - b.min.y) < 0.4, let h = world.shotCast(origin: spot + float3(0, 0.3, 0) + nn * 0.5, dir: -nn, maxT: 1.2), abs(h.t - 0.7) < 0.15,
                  world.lineOfSight(at + nn * 6 + float3(0, 1.5, 0), at + nn * 0.3 + float3(0, 0.6, 0)),
                  world.foliage.cover(at + nn * 4 + float3(0, 1.2, 0), at + nn * 0.3 + float3(0, 0.6, 0)) < 0.05,
                  world.raycast(origin: at + nn * 3 + float3(0, 1.5, 0), dir: float3(0, 1, 0), maxT: 80) == nil else { continue }
            let before = world.damage.current.holes.count
            game.thrownGrenades.append(ThrownGrenade(id: 990, owner: me.id, pos: float3(spot.x, g + 0.05, spot.z), vel: .zero, fuse: 0.02, resting: true))
            game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
            guard world.damage.current.holes.count == before + 1, let fh = world.damage.current.holes.last else { continue }
            fragDone = true
            let hn = (FacadeFace(rawValue: fh.face) ?? .north).out
            let fr = float3(hn.z, 0, -hn.x)
            look(fh.center + hn * 4 + fr * 1.5 + float3(0, 0.6, 0), fh.center)
            play(4)
            snap("frag_hole")
        }

        // MARK: what it costs to draw

        // The rocket's hole in view from outside, with every hole and wreck so far, then with none.
        camera = (c + n * 7 + right * 1.5 + float3(0, 0.5, 0), c)
        settle()
        func timeFrames(_ k: Int) -> (gpu: Double, prepare: Double) {
            var g: Double = 0, p: Double = 0
            for _ in 0..<k {
                guard let cb = render() else { continue }
                g += (cb.gpuEndTime - cb.gpuStartTime) * 1000
                p += ws.stats.prepareMs
            }
            return (g / Double(k), p / Double(k))
        }
        // Without the fires and dust, which come and go: only the holes and wrecks themselves.
        game.effects.clear()
        _ = timeFrames(20)
        let st = world.damage.current
        let withHoles = timeFrames(120)
        let bytes = ws.damageBytes
        game.resetDestruction()
        game.effects.clear()
        _ = timeFrames(20)
        let without = timeFrames(120)
        print(String(format: "  drawing with %d holes and %d wrecks: GPU %.2f ms a frame (%.2f without), prepare %.3f ms (%.3f without); %d KB of hole meshes and shapes on the GPU",
                     st.holes.count, st.wrecks.count, withHoles.gpu, without.gpu, withHoles.prepare, without.prepare, bytes / 1024))
    }
}
