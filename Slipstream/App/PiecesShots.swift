import Foundation
import Metal
import QuartzCore
import simd

/// `--pieces-shots <dir>`: things out in the open breaking, on Big Austin, rendered with no window, and heard. A ring of
/// cover in the open before (`NN_ring_before.png`); a clip with the game's own sound (`pieces.mp4`): a rocket into a
/// stack of crates, two into a container, then a mech walking through what is left, with a still every fifth of a
/// second as each goes (`NN_strip_*.png`, for a strip of frames); the ring after, and close up. Then a container
/// standing open with its loot, and the boxcars on the East Austin siding: from beside them, in at a door, and inside.
enum PiecesShots {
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
        let W = 1280, H = 720, fps = 30
        var shot = 0
        var camera = (eye: float3.zero, at: float3(0, 0, -1))
        func render() -> MTLCommandBuffer? {
            presenter.buildFrame(frame, dt: 1 / 60)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            frame.vmParticles.removeAll()
            frame.eye = camera.eye
            (frame.yaw, frame.pitch) = FrameBench.look(from: camera.eye, at: camera.at)
            frame.roll = 0
            frame.debris = game.collapseDebrisVertices()
            let view = float4x4.lookAt(eye: camera.eye, target: camera.eye + viewForward(yaw: frame.yaw, pitch: frame.pitch), up: float3(0, 1, 0))
            frame.particles.removeAll()
            frame.lights.removeAll()
            game.effects.build(into: frame, eye: camera.eye, right: float3(view.columns.0.x, view.columns.1.x, view.columns.2.x),
                               up: float3(view.columns.0.y, view.columns.1.y, view.columns.2.y))
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            guard let cb = renderer.render(frame: frame, width: W, height: H) else { return nil }
            cb.commit()
            cb.waitUntilCompleted()
            return cb
        }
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
        func tick(_ cmd: UserCmd? = nil) {
            r.damage = 0
            game.update(dt: 1 / 60, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
        }
        func play(_ seconds: Float) {
            var t: Float = 0
            while t < seconds {
                tick()
                _ = render()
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
            _ = render()
            save(name)
        }
        let sees = { (a: float3, b: float3) in world.lineOfSight(a, b) && world.foliage.cover(a, b) < 0.1 }
        func pid(_ b: Int32) -> UInt32 { s.buildings[Int(b)].foundation + 1 }
        func bounds(_ b: Int32) -> AABB { s.bounds(pid(b)) }
        func size(_ q: AABB) -> float3 { q.max - q.min }
        func mid(_ q: AABB) -> float3 { (q.min + q.max) * 0.5 }
        func ground(_ p: float3) -> Float { city.heightAt(p.x, p.z) }
        func isDown(_ b: Int32) -> Bool { world.damage.current.down.contains(pid(b)) }
        let pieces = s.buildings.indices.filter { s.buildings[$0].piece }.map { Int32($0) }

        let out = URL(fileURLWithPath: directory)
        let audio = AudioSystem(offline: true)
        var left: [Float] = [], rightCh: [Float] = []
        let samples = Int((AudioSystem.sampleRate / Double(fps)).rounded())
        func record(_ m: TrailerMovie, _ k: Int) {
            _ = render()
            m.append(renderer, frame: k)
            audio.setListener(position: camera.eye, forward: viewForward(yaw: frame.yaw, pitch: frame.pitch), dt: 1 / Float(fps))
            let sound = audio.renderStereo(seconds: 1 / Double(fps))
            left += Array((sound.left + [Float](repeating: 0, count: samples)).prefix(samples))
            rightCh += Array((sound.right + [Float](repeating: 0, count: samples)).prefix(samples))
        }
        func finishClip(_ m: TrailerMovie, _ url: URL, _ name: String, frames: Int, began: Double) {
            m.finish()
            let sfx = out.appendingPathComponent("sound.wav")
            AudioSystemWAV.write(left: left, right: rightCh, rate: AudioSystem.sampleRate, float: true, to: sfx)
            let clip = out.appendingPathComponent("\(name).mp4")
            if TrailerMovie.mux(video: url, audio: sfx, to: clip) {
                try? FileManager.default.removeItem(at: url)
                print(String(format: "saved %@ (%d frames in %.0f s)", clip.path, frames, CACurrentMediaTime() - began))
            } else {
                print("couldn't put the sound with the clip: the video is \(url.path)")
            }
            left.removeAll()
            rightCh.removeAll()
        }

        // MARK: a ring of cover, and where to see it from

        // A stack of crates and a container within a few metres of each other on open ground (East Austin's yards
        // first), seen from a little way off and a little up, with open ground the other side for a mech to walk.
        func isCrates(_ b: Int32) -> Bool {
            let z = size(bounds(b))
            return s.material(pid(b)) == .wood && z.x < 4 && z.z < 4 && z.y > 0.8 && z.y < 2.5 && city.partSolids[pid(b)] != nil
        }
        func isHold(_ b: Int32) -> Bool {
            let z = size(bounds(b))
            let long = Swift.max(z.x, z.z), short = Swift.min(z.x, z.z)
            return long > 11.9 && long < 13.4 && short > 2.3 && short < 3.0 && z.y > 2.8 && z.y < 3.7
        }
        var pick: (crates: Int32, hold: Int32, ring: [Int32], eye: float3, at: float3, walk: float3)?
        // (Those in a field, with no building within 25 m, first, and with a container standing open by them before
        // those without: a ring of cover out in the open, not a yard.)
        let holds = pieces.filter(isHold).map { mid(bounds($0)) }
        let crateList = pieces.filter(isCrates).map { c -> (Int32, Int) in
            let cc = mid(bounds(c))
            let field = s.buildings(near: AABB(min: cc - float3(25, 5, 25), max: cc + float3(25, 15, 25))).allSatisfy { s.buildings[Int($0)].piece }
            let hold = holds.contains { simd_distance(float2($0.x, $0.z), float2(cc.x, cc.z)) < 16 }
            return (c, (field ? 2 : 0) + (hold ? 1 : 0))
        }.sorted { $0.1 > $1.1 }.map(\.0)
        var why: [String: Int] = [:]
        for c in crateList where pick == nil {
            let cc = mid(bounds(c))
            // The other: a container standing open near it, or failing that the biggest thing near it standing a metre up.
            let others = pieces.filter { $0 != c && simd_distance(mid(bounds($0)) * float3(1, 0, 1), cc * float3(1, 0, 1)) < 16 }
            guard let h = others.first(where: isHold) ?? others.filter({ size(bounds($0)).y > 0.8 }).max(by: {
                let a = size(bounds($0)), b = size(bounds($1))
                return a.x * a.y * a.z < b.x * b.y * b.z
            }) else { why["nothing else near the crates", default: 0] += 1; continue }
            let hc = mid(bounds(h))
            let centre = (cc + hc) * 0.5
            let ring = pieces.filter { simd_distance(mid(bounds($0)) * float3(1, 0, 1), centre * float3(1, 0, 1)) < 16 }
            for ang in stride(from: Float(0), to: 2 * .pi, by: .pi / 8) where pick == nil {
                let dir = float3(cos(ang), 0, sin(ang))
                let foot = centre + dir * 20
                let eye = float3(foot.x, ground(foot) + 4.5, foot.z)
                guard abs(ground(foot) - ground(centre)) < 2.5 else { why["the ground falls away", default: 0] += 1; continue }
                guard !world.overlaps(AABB(min: eye - 0.5, max: eye + 0.5)) else { why["the camera is in something", default: 0] += 1; continue }
                guard sees(eye, cc + float3(0, 0.6, 0)), sees(eye, hc + float3(0, 0.8, 0)) else { why["hidden", default: 0] += 1; continue }
                // The mech walks across the view, through the crates, from open ground.
                let across = float3(-dir.z, 0, dir.x)
                let from = cc - across * 24
                guard abs(ground(from) - ground(cc)) < 2.5, s.buildings(near: AABB(min: simd_min(from, cc) - 5, max: simd_max(from, cc) + 5)).allSatisfy({ s.buildings[Int($0)].piece })
                else { why["no open ground for the mech", default: 0] += 1; continue }
                pick = (c, h, ring, eye, float3(centre.x, ground(centre) + 1.2, centre.z), across)
            }
        }
        guard let p = pick else {
            print("no ring of cover in clear view, of \(crateList.count) stacks of crates: \(why.sorted { $0.key < $1.key })")
            return
        }
        print(String(format: "ring: %d pieces round (%.0f, %.0f); seen from (%.0f, %.0f, %.0f)", p.ring.count, p.at.x, p.at.z, p.eye.x, p.eye.y, p.eye.z))
        me.pos = p.eye + float3(0, -4, 0)
        look(p.eye, p.at)
        snap("ring_before")

        // MARK: the clip

        let videoURL = out.appendingPathComponent("video.mov")
        guard let movie = TrailerMovie(url: videoURL, width: W, height: H, fps: fps) else { return }
        game.onSound = { e in if let e = Trailer.heard(e, hud: false) { audio.handle(e) } }
        func rocket(at b: Int32, from side: float3) {
            let q = bounds(b), c = mid(q)
            let at = float3(c.x, Swift.min(c.y, q.min.y + 1.3), c.z)
            let from = at + side * 10 + float3(0, 0.4, 0)
            game.projectiles.append(Projectile(kind: .rocket, pos: from, vel: simd_normalize(at - from) * Launchers.rocketSpeed, shooter: me.id, mech: -1, life: 3))
        }
        let toEye = simd_normalize((p.eye - p.at) * float3(1, 0, 1))
        var stills: [Int: String] = [:]
        // Strips: the crates (from 0.5 s), the container (from 3.5 s), the mech (from 7 s).
        for k in 0..<10 { stills[Int(0.55 * Float(fps)) + k * fps / 5] = String(format: "strip_crates_%02d", k) }
        for k in 0..<10 { stills[Int(3.55 * Float(fps)) + k * fps / 5] = String(format: "strip_container_%02d", k) }
        for k in 0..<20 { stills[Int(7.5 * Float(fps)) + k * fps / 4] = String(format: "strip_mech_%02d", k) }
        let length = 14 * fps
        let began = CACurrentMediaTime()
        var walker: Mech?
        var walk = UserCmd(yaw: 0, pitch: 0)
        for k in 0..<length {
            let t = Float(k) / Float(fps)
            if k == Int(0.5 * Float(fps)) { rocket(at: p.crates, from: toEye) }
            if k == Int(3.5 * Float(fps)) || k == Int(4.3 * Float(fps)) { rocket(at: p.hold, from: toEye) }
            if k == Int(6.5 * Float(fps)) {
                let cc = mid(bounds(p.crates))
                let from = cc - p.walk * 24
                let yaw = atan2(-p.walk.x, -p.walk.z)
                game.mechSerial += 1
                let start = float3(from.x, game.mechGround(float3(from.x, ground(from) + 3, from.z)), from.z)
                let m = Mech(id: game.mechSerial, owner: me.id, squad: me.squad, at: start, yaw: yaw, kind: .anvil)
                m.features = .all
                m.dropT = 0
                m.health = m.spec.maxHealth
                game.mechs.append(m)
                me.pos = start
                me.alive = true
                game.boardMech(me, m)
                for _ in 0..<Int((m.spec.embarkTime + 0.2) * 60) { tick() }
                m.pos = start
                m.vel = .zero
                m.yaw = yaw
                m.legYaw = yaw
                walk = UserCmd(yaw: yaw, pitch: 0)
                walk.forward = 1
                walker = m
            }
            record(movie, k)
            if let name = stills[k] { save(name) }
            for _ in 0..<(60 / fps) { tick(walker == nil ? nil : walk) }
            _ = t
        }
        finishClip(movie, videoURL, "pieces", frames: length, began: began)
        game.onSound = nil
        let broken = p.ring.filter(isDown)
        print("  \(broken.count) of the ring's \(p.ring.count) pieces broken; \(game.collapse.debris.count) bits of them about")
        if let m = walker { game.leaveMech(me, m, ejected: false) }
        me.pos = p.eye + float3(0, -4, 0)
        look(p.eye, p.at)
        snap("ring_after")
        let cc = mid(bounds(p.crates))
        look(float3(cc.x, ground(cc) + 1.8, cc.z) + toEye * 6, float3(cc.x, ground(cc) + 0.2, cc.z))
        snap("crates_after_close")

        // MARK: a container standing open, with its loot

        game.resetDestruction()
        play(0.2)
        var shownHold = false
        for h in pieces.filter(isHold) where !shownHold {
            let q = bounds(h), c = mid(q)
            let alongX = size(q).x > size(q).z
            for end: Float in [1, -1] where !shownHold {
                let axis = alongX ? float3(end, 0, 0) : float3(0, 0, end)
                let foot = c + axis * (alongX ? size(q).x : size(q).z) * 0.5 + axis * 4.5
                let eye = float3(foot.x, ground(foot) + 1.7, foot.z)
                let inside = float3(c.x, ground(c) + 0.6, c.z)
                guard !world.overlaps(AABB(min: eye - 0.4, max: eye + 0.4)), sees(eye, inside) else { continue }
                shownHold = true
                me.pos = eye + axis * 30
                look(eye, inside)
                snap("container_open")
                look(eye + axis * 6 + float3(-axis.z, 0, axis.x) * 6 + float3(0, 2.5, 0), c + float3(0, 1, 0))
                snap("container_open_outside")
            }
        }

        // MARK: the boxcars

        let cars = pieces.filter { b in
            let q = bounds(b), z = size(q)
            return z.z > 16 && z.z < 17.6 && z.x > 3.1 && z.x < 5 && z.y > 4.4 && z.y < 5.4 && q.min.z > -680 && q.max.z < -120
        }.sorted { bounds($0).min.z < bounds($1).min.z }
        if cars.count > 4 {
            let q = bounds(cars[cars.count / 2]), c = mid(q)
            let g = ground(c)
            for side: Float in [1, -1] {
                let eye = float3(c.x + side * 11, g + 3.2, c.z - 22)
                guard !world.overlaps(AABB(min: eye - 0.4, max: eye + 0.4)), sees(eye, float3(c.x + side * 1.7, g + 2.5, c.z)) else { continue }
                me.pos = eye + float3(side * 30, 0, 0)
                look(eye, float3(c.x, g + 2.2, c.z + 8))
                snap("boxcars")
                look(float3(c.x + side * 5.5, g + 1.7, c.z + 1.5), float3(c.x, g + 2.0, c.z))
                snap("boxcar_door")
                look(float3(c.x + side * 0.6, g + 1.25 + 1.6, c.z + 1.8), float3(c.x - side * 0.2, g + 1.4, c.z - 5))
                snap("boxcar_inside")
                break
            }
            // One of them under rockets.
            game.onSound = nil
            let car = cars[cars.count / 2]
            for k in 0..<4 {
                rocket(at: car, from: float3(1, 0, 0))
                play(0.5)
                if isDown(car) {
                    print("  the boxcar broke at the \(k + 1)th rocket")
                    break
                }
            }
            play(1.2)
            look(float3(c.x + 13, g + 4, c.z - 16), float3(c.x, g + 1, c.z))
            snap("boxcar_broken")
        } else {
            print("only \(cars.count) boxcars found")
        }
    }
}
