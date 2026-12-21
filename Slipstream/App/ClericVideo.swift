import AVFoundation
import CoreVideo
import Foundation
import Metal
import simd

/// `--cleric-video <dir>`: a film of GABRIEL, the cleric (`MechCleric.swift`), on Big Austin, rendered with no window and
/// written to `<dir>/cleric.mp4` (H.264, 1280x720, 30 frames a second, the game at its own speed), with stills of its
/// best moments as PNGs beside it: standing, walking, running, its shield raised (and seen from in front), the spear
/// thrown through a building and called back, the jab, and its bubble up over its squad with an enemy in it, and the
/// pilot's own view with its HUD. A caption names each part.
enum ClericVideo {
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
        func sees(_ a: float3, _ b: float3) -> Bool { world.lineOfSight(a, b) && world.foliage.cover(a, b) < 0.08 }
        func clearest(_ from: float3, _ offsets: [float3], marks: [float3]) -> float3 {
            offsets.first { o in marks.allSatisfy { sees(from + o, $0) } } ?? offsets[0]
        }

        // MARK: the film

        let url = URL(fileURLWithPath: "\(directory)/cleric.mp4")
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

        // A GABRIEL from the station with the most open street in front of it, and in we climb.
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
        guard game.royaleBuy(RoyaleShopItem.cleric.rawValue, me), let m = game.mechs.first(where: { $0.isCleric }) else { print("no GABRIEL"); return }
        for _ in 0..<Int((game.dropWait + 0.6) / dt) { game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: 0)) }
        me.money = Game.maxMoney
        if !game.royaleBuy(RoyaleShopItem.clericBubble.rawValue, me) { print("the bubble wasn't sold") }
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
        func level(_ t: Float) -> UserCmd { UserCmd(yaw: open, pitch: 0) }
        camera = Camera(eye: start + dir * 40 + float3(0, 10, 0), at: start + float3(0, H2, 0))
        settle()

        // Standing: once round it.
        film("GABRIEL  -  THE CLERIC", 6, snap: (0.2, "front"), cmd: level) { t in
            let a = open + t / 6 * 2 * .pi
            let d = float3(-sin(a), 0, -cos(a))
            return Camera(eye: m.pos + d * 38 + float3(0, 9, 0), at: m.pos + float3(0, H2, 0), fov: 50)
        }
        film("", 0.1, snap: (0, "back"), cmd: level) { _ in Camera(eye: m.pos - dir * 36 + across * 8 + float3(0, 10, 0), at: m.pos + float3(0, H2, 0), fov: 50) }
        // Walking and running, from the side: the slowest of them all.
        let path = (0...4).map { m.pos + dir * Float($0) * 12 }
        let sides = [across * 42 + dir * 6 + float3(0, 8, 0), -across * 42 + dir * 6 + float3(0, 8, 0), across * 42 + float3(0, 20, 0),
                     -across * 42 + float3(0, 20, 0)]
        let sideOffset = sides.first { o in path.allSatisfy { q in sees(q + o, q + float3(0, H2, 0)) } } ?? sides[0]
        let side = { () -> Camera in Camera(eye: m.pos + sideOffset, at: m.pos + float3(0, H2, 0), fov: 50) }
        film("WALK", 3, snap: (1.5, "walk"), cmd: { _ in var c = level(0); c.forward = 1; return c }, cam: { _ in side() })
        film("RUN (SHIFT)  -  THE SLOWEST OF ALL", 3, cmd: { _ in var c = level(0); c.forward = 1; c.sprint = true; return c }, cam: { _ in side() })
        film("", 1, cmd: level, cam: { _ in side() })

        // The shield: raised and lowered from the side, then seen from in front, where it covers all of it.
        let guardSide = { () -> Camera in Camera(eye: m.pos + across * 34 + dir * 16 + float3(0, 7, 0), at: m.pos + float3(0, H2 * 0.8, 0), fov: 52) }
        film("SHIELD  (HOLD RIGHT CLICK)", 2.5, snap: (2.0, "shield_side"), cmd: { t in var c = level(0); c.katanaGuard = t > 0.3; return c }, cam: { _ in guardSide() })
        film("SHIELD  -  FROM IN FRONT, IT COVERS ALL OF IT", 2.5, snap: (1.5, "shield_front"), cmd: { _ in var c = level(0); c.katanaGuard = true; return c }) { _ in
            Camera(eye: m.pos + dir * 70 + float3(0, H2 * 0.8, 0), at: m.pos + float3(0, H2 * 0.8, 0), fov: 34)
        }
        film("", 0.6, cmd: level, cam: { _ in guardSide() })

        // The throw: at a building down the street (or the far end of it), through it, and back.
        let o = m.pos + float3(0, m.spec.hipHeight + 3 * Mech.size, 0)
        var throwYaw = open
        var wallAt: Float = 90
        for i in 0..<48 {
            let a = open + Float(i) / 48 * 2 * .pi
            let d = viewForward(yaw: a, pitch: 0)
            if let h = world.shotCast(origin: o, dir: d, maxT: 120), !h.fence, h.t > 35, world.terrain?.raycast(origin: o, dir: d, maxT: 220) == nil {
                throwYaw = a
                wallAt = h.t
                break
            }
        }
        let tdir = viewForward(yaw: throwYaw, pitch: 0), tacross = float3(cos(throwYaw), 0, -sin(throwYaw))
        let target = o + tdir * (wallAt + 50)
        func aim(_ p: float3) -> UserCmd {
            let a = Mech.aim(at: p, from: m, yaw: m.yaw)
            return UserCmd(yaw: a.yaw, pitch: a.pitch)
        }
        film("", 1.2, cmd: { _ in aim(target) }, cam: { _ in Camera(eye: m.pos - tdir * 30 + tacross * 18 + float3(0, 14, 0), at: m.pos + tdir * 20 + float3(0, H2, 0), fov: 55) })
        let throwCam = clearest(m.pos + tdir * wallAt * 0.5, [tacross * 60 + float3(0, 25, 0), -tacross * 60 + float3(0, 25, 0), tacross * 40 + float3(0, 60, 0),
                                                              -tdir * 40 + float3(0, 50, 0)],
                                marks: [m.pos + float3(0, H2, 0), o + tdir * wallAt])
        let mid = m.pos + tdir * wallAt * 0.5
        film("THROW THE SPEAR  (LEFT CLICK)  -  THROUGH THE BUILDING", 2.4, snap: (0.95, "spear_flying"), cmd: { t in var c = aim(target); c.fire = t < dt * 0.5; return c }) { _ in
            Camera(eye: mid + throwCam, at: mid + float3(0, 8, 0), fov: 62)
        }
        film("", 0.8, cmd: { _ in aim(target) }) { _ in Camera(eye: mid + throwCam, at: mid + float3(0, 8, 0), fov: 62) }
        film("CALL IT BACK  (LEFT CLICK AGAIN)", 2.6, snap: (0.5, "spear_returning"), cmd: { t in var c = aim(target); c.fire = t < dt * 0.5; return c }) { _ in
            Camera(eye: mid + throwCam, at: mid + float3(0, 8, 0), fov: 62)
        }
        film("", 0.1, snap: (0, "spear_holes"), cmd: level) { _ in
            Camera(eye: o + tdir * (wallAt - 25) + tacross * 12 + float3(0, -3, 0), at: o + tdir * wallAt, fov: 50)
        }
        // The jab.
        film("JAB  (V)", 1.6, snap: (0.3, "jab"), cmd: { t in var c = level(0); c.melee = t < dt * 0.5 || (t > 0.8 && t < 0.8 + dt * 0.5); return c }) { _ in
            Camera(eye: m.pos + across * 32 + dir * 18 + float3(0, 8, 0), at: m.pos + dir * 8 + float3(0, H2 * 0.8, 0), fov: 55)
        }

        // The bubble: over its squad (a squadmate's mech, people on foot), an enemy in it.
        let mates = game.soldiers.filter { $0.squad == me.squad && $0 !== me && !$0.npc }
        let enemies = game.soldiers.filter { $0.squad != me.squad && !$0.npc }
        var friend: Mech?
        if let mate = mates.first {
            let f = Mech(id: 77, owner: mate.id, squad: me.squad, at: m.pos + across * 12 - dir * 4, yaw: open, kind: .standard)
            f.dropT = 0
            f.pos.y = game.mechGround(f.pos + float3(0, 3, 0))
            f.health = 4000
            game.mechs.append(f)
            friend = f
        }
        for (i, s) in mates.dropFirst().prefix(2).enumerated() {
            s.alive = true; s.health = 35; s.kit = RoyaleKit()
            put(s, m.pos - across * (6 + Float(i) * 4) + dir * 9)
            s.yaw = open
        }
        if let foe = enemies.first {
            foe.alive = true; foe.health = 100; foe.kit = RoyaleKit()
            put(foe, m.pos + dir * 30)
            foe.yaw = open + .pi
        }
        _ = friend
        let orbit = { (t: Float, len: Float) -> Camera in
            let a = open + 0.6 + t / len * 1.2
            let d = float3(-sin(a), 0, -cos(a))
            return Camera(eye: m.pos + d * 70 + float3(0, 32, 0), at: m.pos + float3(0, 8, 0), fov: 55)
        }
        film("BUBBLE  (G)  -  THE SHIELD BREAKS INTO TWELVE", 2.2, snap: (0.5, "bubble_forming"), cmd: { t in var c = level(0); c.grenade = t < dt * 0.5; return c }) { t in orbit(t, 9) }
        film("200 A SECOND TO ENEMIES IN IT  -  HEALS YOUR SQUAD 200 A SECOND", 6.8, snap: (2.5, "bubble"), cmd: level) { t in orbit(t + 2.2, 9) }
        film("", 2.5, snap: (1.0, "bubble_low"), cmd: level) { _ in
            Camera(eye: m.pos + dir * 36 + across * 14 + float3(0, 4, 0), at: m.pos + float3(0, 12, 0), fov: 64)
        }
        // Fired at: each shot stops on its face and rings there, as on a hex wall; rockets go off on it.
        if let foe = enemies.first {
            let gun = Mech(id: 78, owner: foe.id, squad: foe.squad, at: m.pos + dir * 90 + across * 40, yaw: open)
            var last: Float = -1
            func volley(_ t: Float) {
                guard t - last > 0.13 else { return }
                last = t
                let from = m.pos + dir * 75 + across * 30 + float3(0, 14, 0)
                let spot = m.pos + across * (14 * sin(t * 5.3)) + float3(0, 12 + 7 * sin(t * 7.9), 0)
                game.traceMechShot(foe, gun, from: from, dir: normalize(spot - from), soldierDamage: 10, mechDamage: 20, weapon: "Mech cannon")
                if Int(t / 0.13) % 8 == 5 {
                    game.projectiles.append(Projectile(pos: from, vel: normalize(spot - from) * Mech.rocketSpeed, shooter: foe.id, mech: 78))
                }
            }
            film("WHAT HITS IT STOPS THERE AND RINGS", 3.2, snap: (1.4, "bubble_struck"), cmd: level) { t in
                volley(t)
                return Camera(eye: m.pos + dir * 70 - across * 16 + float3(0, 16, 0), at: m.pos + float3(0, 13, 0), fov: 58)
            }
            film("", 2.4, snap: (1.3, "bubble_struck_inside"), cmd: level) { t in
                volley(t + 5)
                return nil
            }
            game.projectiles.removeAll()
        }
        // The same bubble as an enemy sees it: red.
        if let foe = enemies.first { presenter.bubbleSide = foe.squad }
        film("AN ENEMY SEES IT RED  -  YOUR SQUAD SEES IT BLUE", 2.5, snap: (1.2, "bubble_enemy"), cmd: level) { t in
            Camera(eye: m.pos + dir * 62 - across * 20 + float3(0, 14, 0), at: m.pos + float3(0, 12, 0), fov: 60)
        }
        presenter.bubbleSide = nil
        // From the pilot's seat, with the HUD.
        film("", 2, snap: (1.0, "cockpit_hud"), cmd: level) { _ in nil }

        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        print(writer.status == .completed ? "saved \(url.path), \(frames) frames" : "failed: \(writer.error.map { "\($0)" } ?? "?")")
    }
}
