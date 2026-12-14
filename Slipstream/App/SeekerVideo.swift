import AVFoundation
import CoreVideo
import Foundation
import Metal
import simd

/// `--seeker-video <dir>`: a film of THE SEEKER (`MechSeeker.swift`) on Big Austin, rendered with no window and written
/// to `<dir>/seeker.mp4` (H.264, 1280x720, 30 frames a second), with stills beside it: standing, walking with its vines
/// left behind it, its fist breaking into a building and the debris it leaves, a piece picked up and thrown, the shove,
/// its grasp holding enemies, a bot in another SEEKER fighting it, and the pilot's own view with its HUD.
enum SeekerVideo {
    struct Camera {
        var eye: float3
        var at: float3
        var fov: Float = 55
    }

    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 5)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        hud.comms.camera = frame
        guard let r = game.royale, let me = game.player, let ws = renderer.worldStream else { return }
        let world = map.world
        let waitStart = Date()
        while world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        for s in game.soldiers where s.npc { s.alive = false }
        me.brain = nil
        let W = 1280, H = 720
        var camera: Camera?
        var caption = ""
        let dt: Float = 1 / 60
        var stills = 0

        func render() {
            presenter.directedCamera = camera.map { DirectedCamera(eye: $0.eye, target: $0.at, fov: $0.fov) }
            presenter.buildFrame(frame, dt: dt)
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            if camera == nil { hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw) }
            if !caption.isEmpty {
                let w = renderer.ui.measure(caption, size: 22) + 36
                renderer.ui.rect(24, 24, w, 40, float4(0, 0, 0, 0.55))
                renderer.ui.rect(24, 24, 4, 40, float4(0.35, 0.85, 1, 1))
                renderer.ui.text(caption, 42, 32, size: 22, color: float4(1, 1, 1, 0.95))
            }
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
            }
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
        func still(_ name: String) {
            stills += 1
            let path = "\(directory)/\(String(format: "%02d", stills))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
        }
        // (A camera inside a building sees out through its walls: never there.)
        func sees(_ a: float3, _ b: float3) -> Bool {
            game.structureAlong(a - float3(0, 3, 0), a + float3(0, 3, 0), within: 3) == nil && world.lineOfSight(a, b) && world.lineOfSight(b, a)
                && world.foliage.cover(a, b) < 0.08
        }
        func clearest(_ from: float3, _ offsets: [float3], marks: [float3]) -> float3 {
            offsets.first { o in marks.allSatisfy { sees(from + o, $0) } } ?? offsets[0]
        }

        // MARK: the film

        let url = URL(fileURLWithPath: "\(directory)/seeker.mp4")
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { print("no writer"); return }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 14_000_000],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H,
        ])
        writer.add(input)
        guard writer.startWriting() else { print("can't write: \(writer.error.map { "\($0)" } ?? "?")"); return }
        writer.startSession(atSourceTime: .zero)
        var frames = 0
        func record() {
            while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
            guard let pool = adaptor.pixelBufferPool, let tex = renderer.final else { return }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let pb = buffer else { return }
            CVPixelBufferLockBaseAddress(pb, [])
            if let base = CVPixelBufferGetBaseAddress(pb) {
                tex.getBytes(base, bytesPerRow: CVPixelBufferGetBytesPerRow(pb), from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(frames), timescale: 30))
            frames += 1
        }
        /// Plays the game on for so long, a frame filmed every second step; a still at `snapAt` seconds in, if given.
        func film(_ title: String, _ seconds: Float, snap: (at: Float, name: String)? = nil, cmd: (Float) -> UserCmd, cam: (Float) -> Camera?) {
            caption = title
            var t: Float = 0
            var step = 0
            var snapped = false
            while t < seconds {
                game.update(dt: dt, playerCmd: cmd(t))
                camera = cam(t)
                if step % 2 == 0 {
                    render()
                    record()
                    if let s = snap, !snapped, t >= s.at {
                        snapped = true
                        still(s.name)
                    }
                } else {
                    presenter.buildFrame(frame, dt: dt)
                }
                t += dt
                step += 1
            }
            print(String(format: "%@: %.1f s", title, seconds))
        }

        // A SEEKER from the station with the most open street in front of it, and in we climb.
        let station = r.stations.max { a, b in
            func room(_ st: BuyStation) -> Float {
                let d = float3(sin(st.yaw), 0, cos(st.yaw))
                return [Float(2), 10].map { h in world.raycast(origin: st.pos + float3(0, h, 0) + d * 2, dir: d, maxT: 70)?.t ?? 70 }.min()!
            }
            return room(a) < room(b)
        }!
        let face = float3(sin(station.yaw), 0, cos(station.yaw))
        put(me, station.pos + face * 1.5)
        me.money = Game.maxMoney
        guard game.royaleBuy(RoyaleShopItem.seeker.rawValue, me), let m = game.mechs.first(where: { $0.isSeeker }) else { print("no SEEKER"); return }
        for _ in 0..<Int((Mech.dropTime + 0.6) / dt) { game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: 0)) }
        me.money = Game.maxMoney
        if !game.royaleBuy(RoyaleShopItem.seekerGrasp.rawValue, me) { print("the grasp wasn't sold") }
        let ways = (0..<16).map { Float($0) * .pi / 8 }
        func room(_ from: float3, _ yaw: Float) -> Float {
            let d = viewForward(yaw: yaw, pitch: 0)
            return [Float(3), 10, 18].map { h in world.raycast(origin: from + float3(0, h, 0), dir: d, maxT: 220)?.t ?? 220 }.min()!
        }
        let open = ways.max { room(m.pos, $0) < room(m.pos, $1) }!
        let dir = viewForward(yaw: open, pitch: 0)
        let across = float3(cos(open), 0, -sin(open))
        put(me, m.pos + across * (m.spec.radius + 1.5))
        game.boardMech(me, m)
        m.embarkT = 1
        m.pos = float3(m.pos.x, game.mechGround(m.pos + float3(0, 3, 0)), m.pos.z)
        m.yaw = open
        m.legYaw = open
        let start = m.pos
        let H2 = m.spec.height * 0.5
        func level(_ t: Float) -> UserCmd { UserCmd(yaw: m.yaw, pitch: 0) }
        func tap(_ t: Float, _ at: Float = 0) -> Bool { t >= at && t < at + dt * 0.5 }
        camera = Camera(eye: start + dir * 40 + float3(0, 10, 0), at: start + float3(0, H2, 0))
        settle()

        // Standing: once round it.
        film("THE SEEKER", 6, snap: (0.2, "front"), cmd: level) { t in
            let a = open + t / 6 * 2 * .pi
            let d = float3(-sin(a), 0, -cos(a))
            return Camera(eye: m.pos + d * 38 + float3(0, 9, 0), at: m.pos + float3(0, H2, 0), fov: 50)
        }
        film("", 0.1, snap: (0, "back"), cmd: level) { _ in Camera(eye: m.pos - dir * 36 + across * 8 + float3(0, 10, 0), at: m.pos + float3(0, H2, 0), fov: 50) }
        // Close on the vines that hang off it, from the side and from in front.
        film("ITS VINES HANG CLOSE", 0.1, snap: (0, "vines_side"), cmd: level) { _ in
            Camera(eye: m.pos + across * 17 + dir * 4 + float3(0, H2 * 1.3, 0), at: m.pos + float3(0, H2 * 1.15, 0), fov: 50)
        }
        film("ITS VINES HANG CLOSE", 0.1, snap: (0, "vines_front"), cmd: level) { _ in
            Camera(eye: m.pos + dir * 16 + across * 5 + float3(0, H2 * 1.4, 0), at: m.pos + float3(0, H2 * 1.2, 0), fov: 50)
        }
        // Walking: the vines it leaves behind it.
        let path = (0...4).map { m.pos + dir * Float($0) * 8 }
        let sides = [across * 40 + dir * 6 + float3(0, 9, 0), -across * 40 + dir * 6 + float3(0, 9, 0), across * 40 + float3(0, 22, 0),
                     -across * 40 + float3(0, 22, 0)]
        let sideOffset = sides.first { o in path.allSatisfy { q in sees(q + o, q + float3(0, H2, 0)) } } ?? sides[0]
        let side = { () -> Camera in Camera(eye: m.pos + sideOffset, at: m.pos + float3(0, H2, 0), fov: 50) }
        film("WALK  -  SLOW, AND IT LEAVES ITS VINES BEHIND IT", 5, snap: (2.5, "walk"), cmd: { _ in var c = level(0); c.forward = 1; return c }, cam: { _ in side() })
        film("THE VINES POISON ENEMIES WHO STAND IN THEM", 2.5, snap: (1.2, "trail"), cmd: level) { _ in
            Camera(eye: m.pos - dir * 34 + across * 16 + float3(0, 14, 0), at: m.pos - dir * 12, fov: 55)
        }

        // The fist: up to a building's wall, punched in, and the debris it leaves.
        let o = m.pos + float3(0, 3, 0)
        var wallYaw: Float?
        var wallAt: Float = 0
        for i in 0..<64 where wallYaw == nil {
            let a = open + Float(i) / 64 * 2 * .pi
            let d = viewForward(yaw: a, pitch: 0)
            if let h = world.shotCast(origin: o, dir: d, maxT: 90), !h.fence, h.t > 20, game.structureAlong(h.position - d * 1, h.position + d * 0.5, within: 0.6) != nil,
               let hi = world.shotCast(origin: o + float3(0, 10, 0), dir: d, maxT: 90), abs(hi.t - h.t) < 2.5 {
                let stand = m.pos + d * (h.t - 12)
                let g = game.mechGround(stand + float3(0, 3, 0))
                if !game.mechBlocked(float3(stand.x, g, stand.z), .seeker) {
                    wallYaw = a
                    wallAt = h.t
                }
            }
        }
        if let wy = wallYaw {
            let wd = viewForward(yaw: wy, pitch: 0), wx = float3(cos(wy), 0, -sin(wy))
            var p = m.pos + wd * (wallAt - 12)
            p.y = game.mechGround(p + float3(0, 3, 0))
            m.pos = p
            m.yaw = wy
            m.legYaw = wy
            let wall = p + wd * 12
            let punchCam = clearest(p, [wx * 34 + wd * 2 + float3(0, 9, 0), -wx * 34 + wd * 2 + float3(0, 9, 0), wx * 24 - wd * 24 + float3(0, 18, 0),
                                        -wd * 30 + float3(0, 22, 0)], marks: [p + float3(0, H2, 0), wall + float3(0, 4, 0)])
            let cam = { () -> Camera in Camera(eye: p + punchCam, at: (p + wall) * 0.5 + float3(0, 7, 0), fov: 56) }
            film("", 0.6, cmd: level, cam: { _ in cam() })
            film("FIST  (V)  -  BREAKS BUILDINGS IN", 3.2, snap: (0.55, "punch"), cmd: { t in var c = level(0); c.melee = tap(t) || tap(t, 1.3) || tap(t, 2.4); return c }, cam: { _ in cam() })
            film("EVERY PUNCH LEAVES DEBRIS", 2.2, snap: (1.2, "debris"), cmd: { t in var c = level(0); c.melee = tap(t, 0.2) || tap(t, 1.3); return c }) { _ in
                Camera(eye: p + wd * 2 + wx * 14 + float3(0, 7, 0), at: wall - wd * 2, fov: 58)
            }
            film("PICK IT UP  (LEFT CLICK)", 1.8, snap: (0.7, "pick_up"), cmd: { t in var c = level(0); c.fire = tap(t, 0.2); return c }, cam: { _ in cam() })
            // Turned round, and thrown back down the street.
            let back = wy + .pi
            film("", 1.2, cmd: { _ in UserCmd(yaw: back, pitch: 0.05) }, cam: { _ in cam() })
            let bd = viewForward(yaw: back, pitch: 0)
            // Thrown straight down the street: the camera behind its shoulder, then riding beside the chunk as it tumbles,
            // stills as it goes; then where it came down.
            caption = "THROW IT  (LEFT CLICK AGAIN)  -  STRAIGHT, LIKE A BULLET"
            var tt: Float = 0
            var n = 0, shots = 0
            var next: Float = 0.5
            var last: float3?
            var flewOut = false
            let shoulder = m.pos - bd * 22 + wx * 9 + float3(0, H2 * 1.6, 0)
            while tt < 2.6 && !(flewOut && game.projectiles.isEmpty && tt > next + 0.4) {
                var c = UserCmd(yaw: back, pitch: -0.02)
                c.fire = tap(tt)
                game.update(dt: dt, playerCmd: c)
                if let r = game.projectiles.first(where: { $0.kind.isBoulder }) {
                    flewOut = true
                    last = r.pos
                    let d = normalize(r.vel), side = normalize(cross(d, float3(0, 1, 0)))
                    camera = Camera(eye: r.pos - d * 7 + side * 4 + float3(0, 2, 0), at: r.pos + d * 3, fov: 55)
                } else if !flewOut {
                    camera = Camera(eye: shoulder, at: m.pos + bd * 60 + float3(0, H2, 0), fov: 58)
                }
                if n % 2 == 0 {
                    render()
                    record()
                    if tt >= next && shots < 6 {
                        still("throw_\(shots)")
                        shots += 1
                        next += flewOut ? 0.03 : 0.12
                    }
                } else {
                    presenter.buildFrame(frame, dt: dt)
                }
                tt += dt
                n += 1
            }
            if let landing = last {
                let landCam = clearest(landing, [wx * 26 + float3(0, 10, 0), -wx * 26 + float3(0, 10, 0), -bd * 26 + float3(0, 14, 0), float3(0, 40, 0) - bd * 10],
                                       marks: [landing + float3(0, 1, 0)])
                film("", 0.5, snap: (0.1, "landing"), cmd: { _ in UserCmd(yaw: back, pitch: 0) }) { _ in
                    Camera(eye: landing + landCam, at: landing, fov: 55)
                }
            }
            // The shove, into the wall it punched.
            m.yaw = wy
            m.legYaw = wy
            film("SHOVE  (RIGHT CLICK)  -  SMALL BUILDINGS GO OVER WHOLE", 3.5, snap: (1.0, "shove"), cmd: { t in var c = level(0); c.scopeToggle = tap(t, 0.2); return c }) { _ in
                Camera(eye: p + punchCam * 1.4, at: wall + float3(0, 8, 0), fov: 62)
            }
            film("", 1.5, snap: (0.8, "after_shove"), cmd: level) { _ in Camera(eye: p + punchCam * 1.4, at: wall + float3(0, 8, 0), fov: 62) }
            m.pos = start
            m.yaw = open
            m.legYaw = open
        } else {
            print("no wall to punch")
        }

        // The grasp: enemies about it held in vines.
        let enemies = game.soldiers.filter { $0.squad != me.squad && !$0.npc }
        for (i, s) in enemies.prefix(4).enumerated() {
            s.alive = true; s.health = 100; s.kit = RoyaleKit()
            let a = open + Float(i) * 1.4 + 0.3
            put(s, m.pos + float3(-sin(a), 0, -cos(a)) * (12 + Float(i) * 4))
            s.yaw = a + .pi
        }
        // Round it from the open side, as far as stays clear of buildings.
        let graspFrom = ways.map { open + $0 }.first { a in
            (0...4).allSatisfy { i in
                let b = a + Float(i) * 0.25
                return sees(m.pos + float3(-sin(b), 0, -cos(b)) * 48 + float3(0, 18, 0), m.pos + float3(0, 5, 0))
            }
        } ?? open
        let orbit = { (t: Float, len: Float) -> Camera in
            let a = graspFrom + t / len * 1.0
            let d = float3(-sin(a), 0, -cos(a))
            return Camera(eye: m.pos + d * 48 + float3(0, 18, 0), at: m.pos + float3(0, 5, 0), fov: 58)
        }
        film("GRASP  (G)  -  VINES HOLD EVERY ENEMY NEAR IT, AND POISON THEM", 5, snap: (1.4, "grasp"), cmd: { t in var c = level(0); c.grenade = tap(t, 0.2); return c }) { t in orbit(t, 8) }
        film("", 0.1, snap: (0, "grasp_close"), cmd: level) { _ in
            let s = enemies.first.map { $0.pos } ?? m.pos
            return Camera(eye: s + across * 7 + float3(0, 3, 0), at: s + float3(0, 1, 0), fov: 55)
        }
        film("", 3, cmd: level) { t in orbit(t + 5, 8) }
        for s in enemies.prefix(4) { s.pos = float3(5000, 0, 5000) }

        // A bot in another SEEKER, fighting it: its punches, what it throws.
        if let foe = enemies.first {
            foe.alive = true; foe.health = 100; foe.kit = RoyaleKit()
            let them = m.pos + dir * 45
            let other = Mech(id: 88, owner: foe.id, squad: foe.squad, at: them, yaw: open + .pi, kind: .seeker)
            other.dropT = 0
            other.pos.y = game.mechGround(them + float3(0, 3, 0))
            game.mechs.append(other)
            put(foe, other.pos)
            game.boardMech(foe, other)
            other.embarkT = 1
            foe.brain = BotBrain(soldier: foe)
            // Debris lying about between them, as a fight leaves it.
            for i in 0..<5 { game.dropLump(at: m.pos + dir * (15 + Float(i) * 6) + across * Float(i % 2 == 0 ? 6 : -6), brick: i % 2 == 0) }
            let mid0 = (m.pos + other.pos) * 0.5
            let fightFrom = ([1.3, -1.3, 0.6, -0.6, 2.2, -2.2] as [Float]).map { open + $0 }.first { a in
                [Float(0), 0.35].allSatisfy { da in
                    let d = float3(-sin(a + da), 0, -cos(a + da))
                    return sees(mid0 + d * 62 + float3(0, 22, 0), m.pos + float3(0, H2, 0)) && sees(mid0 + d * 62 + float3(0, 22, 0), other.pos + float3(0, H2, 0))
                }
            } ?? open + 1.3
            let fightCam = { (t: Float) -> Camera in
                let mid = (m.pos + other.pos) * 0.5
                let a = fightFrom + t * 0.025
                let d = float3(-sin(a), 0, -cos(a))
                return Camera(eye: mid + d * 62 + float3(0, 22, 0), at: mid + float3(0, 7, 0), fov: 58)
            }
            film("A BOT IN ANOTHER SEEKER", 14, snap: (6, "bot_fight"), cmd: { t in
                let a = Mech.aim(at: other.pos + float3(0, other.spec.hipHeight, 0), from: m, yaw: m.yaw)
                var c = UserCmd(yaw: a.yaw, pitch: a.pitch)
                c.melee = Int(t * 2) % 3 == 0 && length(other.pos - m.pos) < 20
                return c
            }) { t in fightCam(t) }
            print(String(format: "bot SEEKER: health %.0f; yours %.0f", other.health, m.health))
        }
        // From the pilot's seat, with the HUD.
        film("", 2, snap: (1.0, "cockpit_hud"), cmd: level) { _ in nil }

        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        print(writer.status == .completed ? "saved \(url.path), \(frames) frames" : "failed: \(writer.error.map { "\($0)" } ?? "?")")
    }
}
