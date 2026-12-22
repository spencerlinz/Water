import Foundation
import Metal
import QuartzCore
import simd

/// `--collapse-shots <dir> [--weather night]`: buildings coming down on Big Austin, rendered with no window, and heard. A clip with the
/// game's own sound (`collapse.mp4`: rockets into the ground floor of a building, a moment of groaning, then all of it
/// above coming down in a roar of dust, and the heap it leaves), stills from it (`NN_name.png`), the heap close up and
/// from afar; then a stretch of wall on another building brought down alone, the rest of it left standing; then a
/// tower downtown (`tower.mp4`): its windows close up, rockets into its foot, and all of it coming down into a heap
/// that spreads across the streets round it, seen close and from afar.
///
/// With `overpass` (`--overpass-shots <dir>`) instead: a stretch of I-35's overpass (`overpass.mp4`), rockets into the
/// columns under its upper deck, the deck coming down onto the lower one and both to the ground, with a still every
/// fifth of a second as it goes (`NN_overpass_strip_*.png`, for a strip of frames), and its rubble from beside it, from
/// under the deck still standing, from above and from afar.
enum CollapseShots {
    static func run(directory: String, overpass only: Bool = false) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        if let key = GfxShots.value("--weather") { map.setWeather(Weather(key: key)) }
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

        let out = URL(fileURLWithPath: directory)
        let audio = AudioSystem(offline: true)
        var left: [Float] = [], rightCh: [Float] = []
        let samples = Int((AudioSystem.sampleRate / Double(fps)).rounded())
        /// One frame of a clip, and the sound that goes with it; then the game moves on by a frame.
        func record(_ m: TrailerMovie, _ k: Int) {
            _ = render()
            m.append(renderer, frame: k)
            audio.setListener(position: camera.eye, forward: viewForward(yaw: frame.yaw, pitch: frame.pitch), dt: 1 / Float(fps))
            let sound = audio.renderStereo(seconds: 1 / Double(fps))
            left += Array((sound.left + [Float](repeating: 0, count: samples)).prefix(samples))
            rightCh += Array((sound.right + [Float](repeating: 0, count: samples)).prefix(samples))
        }
        /// The clip's frames and sound, as `name`.mp4.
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

        // MARK: the overpass

        func overpass() {
            guard let bi = s.buildings.indices.first(where: { s.buildings[$0].bridge }).map({ Int32($0) }) else {
                print("no overpass")
                return
            }
            let ob = s.buildings[Int(bi)]
            func mid(_ id: UInt32) -> float3 {
                let q = s.bounds(id)
                return (q.min + q.max) * 0.5
            }
            var byZ: [Int: [UInt32]] = [:]
            for c in ob.parts where s.info(c).kind == .column && s.info(c).storey == 1 && s.bounds(c).min.x <= s.bounds(c).max.x {
                byZ[Int(mid(c).z.rounded()), default: []].append(c)
            }
            func carsBy(_ z: Float) -> Int {
                ob.parts.filter { s.info($0).kind == .deck && abs(mid($0).z - z) < 45 }.reduce(0) { n, sp in
                    n + (s.riderProps[sp] ?? []).filter { q in
                        let name = city.propModels[Int(city.props[Int(q)].model)]
                        return name == "covered_car" || CarIndex.isCar(name)
                    }.count
                }
            }
            // A row of the upper deck's columns over the lower deck, seen whole from off its east side: the one with the
            // most cars parked by it.
            // (From the east side or the west, whichever is clear; seen from a little up, on the ground or a roof.)
            var pick: (z: Float, cols: [UInt32], eye: float3, side: Float)?
            let rows = byZ.keys.filter { $0 < -150 && $0 > -800 && byZ[$0]!.count == 2 }.sorted { (carsBy(Float($0)), $0) > (carsBy(Float($1)), $1) }
            var blocked: [String: Int] = [:]
            for z in rows where pick == nil {
                let zf = Float(z), low = city.heightAt(560, zf)
                for side in [1, -1] as [Float] where pick == nil {
                    let edge = 560 + side * 23.5
                    for (dx, dz) in [(75, 45), (75, -45), (95, 60), (60, 35), (110, 30), (110, -30), (50, 50), (50, -50)] as [(Float, Float)] {
                        let foot = float3(560 + side * dx, 0, zf + dz)
                        let eye = float3(foot.x, world.groundHeight(at: float3(foot.x, 120, foot.z), radius: 0.3) + 6, foot.z)
                        guard !world.overlaps(AABB(min: eye - 0.5, max: eye + 0.5)) else { blocked["eye in something", default: 0] += 1; continue }
                        let marks = [float3(edge, 30, zf), float3(edge, 23, zf + 18), float3(edge, 33, zf - 18), float3(edge, low + 3, zf + 8)]
                        guard let miss = marks.firstIndex(where: { !sees(eye, $0) }) else {
                            pick = (zf, byZ[z]!, eye, side)
                            break
                        }
                        blocked["mark \(miss) hidden", default: 0] += 1
                    }
                }
            }
            guard let o = pick else {
                print("no stretch of the overpass in clear view: \(blocked.sorted { $0.key < $1.key })")
                return
            }
            let ground = city.heightAt(560, o.z)
            let at = float3(560 + o.side * 6, ground + (32.5 - ground) * 0.55, o.z)
            print(String(format: "overpass: the row of columns at z %.0f, %d cars parked by it, ground %.1f m; seen from (%.0f, %.0f, %.0f)", o.z, carsBy(o.z),
                         ground, o.eye.x, o.eye.y, o.eye.z))
            me.pos = o.eye + float3(40 * o.side, 0, 0)
            look(o.eye, at)
            snap("overpass_before")
            look(float3(560 + o.side * 14, ground + 1.7, o.z + 30), float3(560, ground + 14, o.z - 6))
            snap("overpass_before_under")
            look(o.eye, at)
            guard let om = TrailerMovie(url: out.appendingPathComponent("overpass_video.mov"), width: W, height: H, fps: fps) else { return }
            game.onSound = { e in if let e = Trailer.heard(e, hud: false) { audio.handle(e) } }
            var stills: [Int: String] = [Int(0.8 * Float(fps)): "overpass_rockets_hit", Int(9 * Float(fps)): "overpass_settling"]
            // The strip: a still every fifth of a second from the rockets to the dust.
            for k in 0..<22 { stills[Int(0.6 * Float(fps)) + k * fps / 5] = String(format: "overpass_strip_%02d", k) }
            let length = 11 * fps
            let began = CACurrentMediaTime()
            var fired = false, broken = false
            for k in 0..<length {
                let t = Float(k) / Float(fps)
                if !fired && t >= 0.5 {
                    fired = true
                    for c in o.cols {
                        let q = s.bounds(c)
                        let side: Float = mid(c).x > 560 ? 1 : -1
                        let hit = float3(side > 0 ? q.max.x + 0.2 : q.min.x - 0.2, q.min.y + (q.max.y - q.min.y) * 0.45, mid(c).z)
                        game.projectiles.append(Projectile(kind: .mechRocket, pos: hit + float3(9 * side, 0, 0), vel: float3(-side * Mech.rocketSpeed, 0, 0),
                                                           shooter: me.id, mech: -1, life: 3))
                    }
                }
                if fired && !broken && t >= 0.65 {
                    // What the rockets leave of the columns gives way.
                    broken = true
                    game.bringDown(bi, o.cols, by: -1)
                }
                record(om, k)
                if let name = stills[k] { save(name) }
                for _ in 0..<(60 / fps) {
                    r.damage = 0
                    game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                }
            }
            finishClip(om, out.appendingPathComponent("overpass_video.mov"), "overpass", frames: length, began: began)
            game.onSound = nil
            let st = world.damage.current
            let gone = st.fallen[bi]?.parts ?? []
            let cars = gone.flatMap { s.riderProps[$0] ?? [] }.filter { st.wrecks[$0] != nil }.count
            print("  \(gone.filter { s.info($0).kind == .deck }.count) spans and \(gone.filter { s.info($0).kind == .column }.count) columns down, "
                  + "\(cars) cars on them lying on the rubble, \(st.wrecks.count) wrecks in all; \(game.collapse.debris.count) pieces still about")
            play(3)
            snap("overpass_after")
            look(float3(560 + o.side * 6, ground + 1.7, o.z + 52), float3(560, ground + 2, o.z))
            snap("overpass_heap_under_the_deck")
            look(float3(548, ground + 2.2, o.z + 12), float3(570, ground + 0.5, o.z - 10))
            snap("overpass_heap_close")
            look(float3(560 + o.side * 50, ground + 55, o.z + 75), float3(560, ground, o.z))
            snap("overpass_heap_above")
            look(float3(560 + o.side * 160, ground + 70, o.z + 260), float3(560, ground + 15, o.z))
            snap("overpass_far")
        }
        if only {
            overpass()
            return
        }

        // MARK: a building to bring down, and where to see it from

        // The tallest first, seen from open ground off one side, a little to one end: its whole face and its roof.
        let tall = s.buildings.indices.filter { !s.buildings[$0].tower && s.buildings[$0].storeys >= 2 && s.buildings[$0].bounds.min.x <= s.buildings[$0].bounds.max.x }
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

        let videoURL = out.appendingPathComponent("video.mov")
        guard let movie = TrailerMovie(url: videoURL, width: W, height: H, fps: fps) else {
            print("couldn't start the clip")
            return
        }
        game.onSound = { e in if let e = Trailer.heard(e, hud: false) { audio.handle(e) } }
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
            record(movie, k)
            if let name = stills[k] { save(name) }
            for _ in 0..<(60 / fps) {
                r.damage = 0
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
            }
        }
        finishClip(movie, videoURL, "collapse", frames: length, began: began)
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

        // MARK: a tower

        // The tallest seen whole from somewhere up off the street a little way off, its foot in view or near it.
        let towers = s.buildings.indices.filter { s.buildings[$0].tower && s.buildings[$0].bounds.min.x <= s.buildings[$0].bounds.max.x }
            .sorted { s.buildings[$0].roofTop - s.buildings[$0].base > s.buildings[$1].roofTop - s.buildings[$1].base }.map { Int32($0) }
        var tv: (b: Int32, eye: float3, out: float3)?
        search: for b in towers.prefix(12) {
            let tb = s.buildings[Int(b)]
            let tc = center(tb), h = tb.roofTop - tb.base
            for side in UInt8(0)..<4 {
                guard let face = FacadeFace(rawValue: side) else { continue }
                let o = face.out, right = float3(o.z, 0, -o.x)
                let half = abs(o.x) > 0.5 ? (tb.x1 - tb.x0) * 0.5 : (tb.z1 - tb.z0) * 0.5
                for d in [h * 0.9, h * 1.15, h * 1.4] {
                    let foot = tc + o * (half + d) + right * d * 0.35
                    let eye = float3(foot.x, world.groundHeight(at: float3(foot.x, tb.roofTop + 50, foot.z), radius: 0.3) + 30, foot.z)
                    let face0 = tc + o * (half + 0.5)
                    guard !world.overlaps(AABB(min: eye - 0.5, max: eye + 0.5)), sees(eye, face0 + float3(0, h * 0.95, 0)), sees(eye, face0 + float3(0, h * 0.5, 0)),
                          sees(eye, face0 + float3(0, h * 0.2, 0)) else { continue }
                    tv = (b, eye, o)
                    break search
                }
            }
        }
        guard let t = tv else {
            print("no tower with a clear view for the shots")
            return
        }
        let tb = s.buildings[Int(t.b)]
        let tc = center(tb), th = tb.roofTop - tb.base
        let foot = tb.parts.filter { s.info($0).kind == .block && s.info($0).storey == 0 && s.bounds($0).min.x <= s.bounds($0).max.x }
        let sections = tb.parts.filter { s.info($0).kind == .block }.count
        print(String(format: "tower %d: %.0f m tall, %.0f x %.0f m, %d sections (%d at its foot), at (%.0f, %.0f)", t.b, th, tb.x1 - tb.x0, tb.z1 - tb.z0,
                     sections, foot.count, tc.x, tc.z))
        let tAt = tc + float3(0, th * 0.42, 0)
        me.pos = t.eye + t.out * 30
        // Its windows close up, from the street, and from part way up: no seam where one section meets the next.
        let tRight = float3(t.out.z, 0, -t.out.x)
        let tHalf = abs(t.out.x) > 0.5 ? (tb.x1 - tb.x0) * 0.5 : (tb.z1 - tb.z0) * 0.5
        look(tc + t.out * (tHalf + 26) + tRight * 9 + float3(0, 1.7, 0), tc + t.out * tHalf + float3(0, 14, 0))
        snap("tower_windows_street")
        look(tc + t.out * (tHalf + 30) + tRight * 12 + float3(0, th * 0.5, 0), tc + t.out * tHalf + float3(0, th * 0.5 - 4, 0))
        snap("tower_windows_up")
        look(t.eye, tAt)
        snap("tower_before")
        guard let tmovie = TrailerMovie(url: out.appendingPathComponent("video.mov"), width: W, height: H, fps: fps) else { return }
        game.onSound = { e in if let e = Trailer.heard(e, hud: false) { audio.handle(e) } }
        let take = Int((Float(foot.count) * (1 - SupportGraph.towerHold)).rounded(.down)) + 1
        // Its foot on the side in view first.
        let aimed = foot.sorted { a, b in
            let fa = FacadeFace(rawValue: s.info(a).side).map { dot($0.out, t.out) } ?? -2, fb = FacadeFace(rawValue: s.info(b).side).map { dot($0.out, t.out) } ?? -2
            return fa != fb ? fa > fb : a < b
        }.prefix(take)
        let fallFor = (2 * th / 9.8).squareRoot()
        let tStills: [Int: String] = [Int(0.8 * Float(fps)): "tower_rockets_hit", Int(1.35 * Float(fps)): "tower_groaning",
                                      Int((1.4 + fallFor * 0.3) * Float(fps)): "tower_coming_down", Int((1.4 + fallFor * 0.7) * Float(fps)): "tower_falling",
                                      Int((1.6 + fallFor) * Float(fps)): "tower_dust", Int((3.5 + fallFor) * Float(fps)): "tower_dust_spreading",
                                      Int((7 + fallFor) * Float(fps)): "tower_settling"]
        let tLength = Int((9 + fallFor) * Float(fps))
        let tBegan = CACurrentMediaTime()
        var tFired = false, tBroken = false
        for k in 0..<tLength {
            let tt = Float(k) / Float(fps)
            if !tFired && tt >= 0.5 {
                tFired = true
                for id in aimed {
                    guard let f = FacadeFace(rawValue: s.info(id).side) else { continue }
                    let q = s.bounds(id)
                    let across: Float = abs(f.out.x) > 0.5 ? q.max.x - q.min.x : q.max.z - q.min.z
                    let mid = float3((q.min.x + q.max.x) * 0.5, q.min.y + 2, (q.min.z + q.max.z) * 0.5)
                    let at = mid + f.out * (across * 0.5 + 0.2)
                    game.projectiles.append(Projectile(kind: .mechRocket, pos: at + f.out * 9, vel: -f.out * Mech.rocketSpeed, shooter: me.id, mech: -1, life: 3))
                }
            }
            if tFired && !tBroken && tt >= 0.65 {
                tBroken = true
                game.bringDown(t.b, Array(aimed), by: -1)
            }
            record(tmovie, k)
            if let name = tStills[k] { save(name) }
            for _ in 0..<(60 / fps) {
                r.damage = 0
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
            }
        }
        finishClip(tmovie, out.appendingPathComponent("video.mov"), "tower", frames: tLength, began: tBegan)
        game.onSound = nil
        let tst = world.damage.current
        print("  \(tst.fallen[t.b]?.parts.count ?? 0) of the tower's \(tb.parts.count) parts down; \(game.collapse.debris.count) pieces still about")
        play(4)
        snap("tower_after")
        let reach = CollapseHeap.margin(tb)
        look(tc + t.out * (tHalf + reach * 0.8) + tRight * 10 + float3(0, 3, 0), tc + float3(0, 2, 0))
        snap("tower_heap_street")
        look(tc + t.out * (tHalf + reach + 30) + tRight * 40 + float3(0, 40, 0), tc + float3(0, 3, 0))
        snap("tower_heap_above")
        look(tc + t.out * 420 + tRight * 160 + float3(0, 120, 0), tc + float3(0, th * 0.3, 0))
        snap("tower_far")
    }
}
