import Foundation
import Metal
import QuartzCore
import simd

/// `--collapse-shots <dir>`: buildings coming down on Big Austin, rendered with no window, and heard. A clip with the
/// game's own sound (`collapse.mp4`: rockets into the ground floor of a building, a moment of groaning, then all of it
/// above coming down in a roar of dust, and the heap it leaves), stills from it (`NN_name.png`), the heap close up and
/// from afar; then a stretch of wall on another building brought down alone, the rest of it left standing.
enum CollapseShots {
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
        func play(_ seconds: Float) {
            var t: Float = 0
            while t < seconds {
                r.damage = 0
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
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
        func center(_ bd: StructureBuilding) -> float3 { float3((bd.x0 + bd.x1) * 0.5, bd.base, (bd.z0 + bd.z1) * 0.5) }

        // MARK: a building to bring down, and where to see it from

        // The tallest first, seen from open ground off one side, a little to one end: its whole face and its roof.
        let tall = s.buildings.indices.filter { s.buildings[$0].storeys >= 2 && s.buildings[$0].bounds.min.x <= s.buildings[$0].bounds.max.x }
            .sorted { (s.buildings[$0].storeys, s.buildings[$0].x1 - s.buildings[$0].x0 + s.buildings[$0].z1 - s.buildings[$0].z0)
                > (s.buildings[$1].storeys, s.buildings[$1].x1 - s.buildings[$1].x0 + s.buildings[$1].z1 - s.buildings[$1].z0) }
            .map { Int32($0) }
        func viewpoint(_ b: Int32, distance: Float) -> (eye: float3, at: float3, out: float3)? {
            let bd = s.buildings[Int(b)]
            let c = center(bd), top = bd.bounds.max.y
            for side in UInt8(0)..<4 {
                guard let face = FacadeFace(rawValue: side) else { continue }
                let o = face.out
                let right = float3(o.z, 0, -o.x)
                let half = abs(o.x) > 0.5 ? (bd.x1 - bd.x0) * 0.5 : (bd.z1 - bd.z0) * 0.5
                let foot = c + o * (half + distance) + right * distance * 0.3
                let g = world.groundHeight(at: float3(foot.x, top + 5, foot.z), radius: 0.3)
                guard abs(g - bd.base) < 2.5 else { continue }
                let eye = float3(foot.x, g + 4.5, foot.z)
                let at = float3(c.x, bd.base + (top - bd.base) * 0.4, c.z)
                // (What it sees: points just off the face, since the building's own walls are in the way of anything in it.)
                let off = c + o * (half + 0.4)
                guard !world.overlaps(AABB(min: eye - 0.3, max: eye + 0.3)),
                      sees(eye, float3(off.x, at.y, off.z)), sees(eye, float3(off.x, top - 0.5, off.z)),
                      sees(eye, c + o * (half + 0.5) + float3(0, 1, 0) + right * (abs(o.x) > 0.5 ? (bd.z1 - bd.z0) : (bd.x1 - bd.x0)) * 0.35),
                      sees(eye, c + o * (half + 0.5) + float3(0, 1, 0) - right * (abs(o.x) > 0.5 ? (bd.z1 - bd.z0) : (bd.x1 - bd.x0)) * 0.35)
                else { continue }
                return (eye, at, o)
            }
            return nil
        }
        var pick: (b: Int32, eye: float3, at: float3, out: float3)?
        for b in tall.prefix(200) where pick == nil {
            for d: Float in [34, 28, 42] where pick == nil {
                if let v = viewpoint(b, distance: d) { pick = (b, v.eye, v.at, v.out) }
            }
        }
        guard let p = pick else {
            print("no building with a clear view for the shots")
            return
        }
        let bd = s.buildings[Int(p.b)]
        print(String(format: "building %d: %d storeys, %.0f x %.0f m, at (%.0f, %.0f)", p.b, bd.storeys, bd.x1 - bd.x0, bd.z1 - bd.z0, center(bd).x, center(bd).z))
        me.pos = p.eye + p.out * 30
        look(p.eye, p.at)
        snap("before")

        // MARK: the clip

        let out = URL(fileURLWithPath: directory)
        let videoURL = out.appendingPathComponent("video.mov")
        guard let movie = TrailerMovie(url: videoURL, width: W, height: H, fps: fps) else {
            print("couldn't start the clip")
            return
        }
        let audio = AudioSystem(offline: true)
        game.onSound = { e in if let e = Trailer.heard(e, hud: false) { audio.handle(e) } }
        var left: [Float] = [], rightCh: [Float] = []
        let samples = Int((AudioSystem.sampleRate / Double(fps)).rounded())
        let walls = bd.parts.filter { s.info($0).kind.isWall && s.info($0).storey == 0 && s.bounds($0).min.x <= s.bounds($0).max.x }
        // Rockets from in front of the camera at the ground floor's piers along its face.
        let facing = bd.parts.filter { id in
            guard s.info(id).kind == .pier, s.info(id).storey == 0, let f = FacadeFace(rawValue: s.info(id).side) else { return false }
            return dot(f.out, p.out) > 0.9
        }
        let stills: [Int: String] = [Int(0.75 * Float(fps)): "rockets_hit", Int(1.3 * Float(fps)): "groaning", Int(1.75 * Float(fps)): "coming_down",
                                     Int(2.2 * Float(fps)): "falling", Int(2.9 * Float(fps)): "dust", Int(6.5 * Float(fps)): "settling"]
        var fired = false, broken = false
        let length = 9 * fps
        let began = CACurrentMediaTime()
        for k in 0..<length {
            let t = Float(k) / Float(fps)
            if !fired && t >= 0.5 {
                fired = true
                for (i, id) in facing.enumerated() where i % 2 == 0 {
                    let q = s.bounds(id)
                    let at = float3((q.min.x + q.max.x) * 0.5, q.min.y + 1.3, (q.min.z + q.max.z) * 0.5) + p.out * 0.2
                    game.projectiles.append(Projectile(kind: .mechRocket, pos: at + p.out * 9, vel: -p.out * Mech.rocketSpeed, shooter: me.id, mech: -1, life: 3))
                }
            }
            if fired && !broken && t >= 0.62 {
                // What the rockets leave of the ground floor gives way.
                broken = true
                game.bringDown(p.b, walls, by: -1)
            }
            _ = render()
            movie.append(renderer, frame: k)
            if let name = stills[k] { save(name) }
            audio.setListener(position: camera.eye, forward: viewForward(yaw: frame.yaw, pitch: frame.pitch), dt: 1 / Float(fps))
            let sound = audio.renderStereo(seconds: 1 / Double(fps))
            left += Array((sound.left + [Float](repeating: 0, count: samples)).prefix(samples))
            rightCh += Array((sound.right + [Float](repeating: 0, count: samples)).prefix(samples))
            for _ in 0..<(60 / fps) {
                r.damage = 0
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
            }
        }
        movie.finish()
        game.onSound = nil
        let sfx = out.appendingPathComponent("sound.wav")
        AudioSystemWAV.write(left: left, right: rightCh, rate: AudioSystem.sampleRate, float: true, to: sfx)
        let clip = out.appendingPathComponent("collapse.mp4")
        if TrailerMovie.mux(video: videoURL, audio: sfx, to: clip) {
            try? FileManager.default.removeItem(at: videoURL)
            print(String(format: "saved %@ (%d frames in %.0f s)", clip.path, length, CACurrentMediaTime() - began))
        } else {
            print("couldn't put the sound with the clip: the video is \(videoURL.path)")
        }
        let st = world.damage.current
        print("  \(st.fallen[p.b]?.parts.count ?? 0) of the building's \(bd.parts.count) parts down; \(game.collapse.debris.count) pieces still about")

        // MARK: the heap

        play(4)
        snap("after")
        let c = center(bd)
        let right = float3(p.out.z, 0, -p.out.x)
        let half = abs(p.out.x) > 0.5 ? (bd.x1 - bd.x0) * 0.5 : (bd.z1 - bd.z0) * 0.5
        look(c + p.out * (half + 6) + right * 4 + float3(0, 2.2, 0), c + float3(0, 0.8, 0))
        snap("heap_close")
        look(c + p.out * (half + 2) - right * (half * 0.6) + float3(0, 1.4, 0), c - right * 2 + float3(0, 0.6, 0))
        snap("heap_low")
        look(c + p.out * 140 + right * 50 + float3(0, 45, 0), c + float3(0, 4, 0))
        snap("far")

        // MARK: a stretch of wall, alone

        var stretch: (b: Int32, broken: [UInt32], view: (eye: float3, at: float3, out: float3))?
        for b in tall where b != p.b && stretch == nil {
            let bx = s.buildings[Int(b)]
            found: do {
                guard simd_length(center(bx) - c) > 80, let v = viewpoint(b, distance: 22) else { break found }
                let g = s.graph(b)
                // The piers on the side in view, away from the corners: the first run of two or three that brings down
                // the wall over it and nothing more than wall.
                let alongX = abs(v.out.z) > 0.5
                let piers = bx.parts.filter { id in
                    guard s.info(id).kind == .pier, s.info(id).storey == 0, let f = FacadeFace(rawValue: s.info(id).side) else { return false }
                    return dot(f.out, v.out) > 0.9
                }.sorted { alongX ? s.bounds($0).min.x < s.bounds($1).min.x : s.bounds($0).min.z < s.bounds($1).min.z }
                for k in 2...3 where piers.count - k > 1 {
                    for i in 1..<(piers.count - k) where stretch == nil {
                        let run = Array(piers[i..<(i + k)])
                        let set = Set(run)
                        let loose = g.unsupported(down: { set.contains($0) })
                        if loose.count >= 2 && loose.allSatisfy({ s.info($0).kind.isWall }) { stretch = (b, run, v) }
                    }
                }
            }
        }
        if let sx = stretch {
            look(sx.view.eye, sx.view.at)
            snap("wall_before")
            game.bringDown(sx.b, sx.broken, by: -1)
            play(Game.groanTime + 0.35)
            snap("wall_coming_down")
            play(5)
            snap("wall_after")
        } else {
            print("no stretch of wall found for the shots")
        }
    }
}
