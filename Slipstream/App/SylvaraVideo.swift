import AVFoundation
import CoreVideo
import Foundation
import Metal
import simd

/// `--sylvara-video <dir>`: a film of SYLVARA (`MechSylvara.swift`) doing everything it does, on Big Austin, rendered
/// with no window and written to `<dir>/sylvara.mp4` (H.264, 1280x720, 30 frames a second, the game at its own speed):
/// standing, walking, running, lifting off, flying, a barrel roll each way, hovering, then through its scope (the sights
/// key) onto someone down the street, the laser on them, the shot and the blast; a shot seen from the side, and the
/// dive back down to land. A caption names each part.
enum SylvaraVideo {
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
        // What the HUD places in the world (the scope's brackets) it places from this camera.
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
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
        }
        func sees(_ a: float3, _ b: float3) -> Bool { world.lineOfSight(a, b) && world.foliage.cover(a, b) < 0.08 }
        /// Of offsets from a point, the first from which every one of the marks can be seen (else the first).
        func clearest(_ from: float3, _ offsets: [float3], marks: [float3]) -> float3 {
            offsets.first { o in marks.allSatisfy { sees(from + o, $0) } } ?? offsets[0]
        }

        // MARK: the film

        let url = URL(fileURLWithPath: "\(directory)/sylvara.mp4")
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
        /// Plays the game on for so long, a frame filmed every second step: the command and the camera at each moment.
        func film(_ title: String, _ seconds: Float, cmd: (Float) -> UserCmd, cam: (Float) -> Camera?) {
            caption = title
            var t: Float = 0
            var step = 0
            while t < seconds {
                game.update(dt: dt, playerCmd: cmd(t))
                camera = cam(t)
                if step % 2 == 0 {
                    render()
                    record()
                } else {
                    presenter.buildFrame(frame, dt: dt)
                }
                t += dt
                step += 1
            }
            print(String(format: "%@: %.1f s", title, seconds))
        }

        // A SYLVARA from the station with the most open street in front of it, and in we climb.
        let station = r.stations.max { a, b in
            func room(_ st: BuyStation) -> Float {
                let d = float3(sin(st.yaw), 0, cos(st.yaw))
                return [Float(2), 10].map { h in world.raycast(origin: st.pos + float3(0, h, 0) + d * 2, dir: d, maxT: 70)?.t ?? 70 }.min()!
            }
            return room(a) < room(b)
        }!
        let face = float3(sin(station.yaw), 0, cos(station.yaw))
        put(me, station.pos + face * 1.5)
        me.money = 60000
        guard game.royaleBuy(RoyaleShopItem.sylvara.rawValue, me), let m = game.mechs.first(where: { $0.isSylvara }) else { print("no SYLVARA"); return }
        for _ in 0..<Int((game.dropWait + 0.6) / dt) { game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: 0)) }
        let ways = (0..<16).map { Float($0) * .pi / 8 }
        func room(_ from: float3, _ yaw: Float) -> Float {
            let d = viewForward(yaw: yaw, pitch: 0)
            return [Float(3), 8, 14].map { h in world.raycast(origin: from + float3(0, h, 0), dir: d, maxT: 220)?.t ?? 220 }.min()!
        }
        let open = ways.max { room(m.pos, $0) < room(m.pos, $1) }!
        let dir = viewForward(yaw: open, pitch: 0)
        let across = float3(cos(open), 0, -sin(open))
        print(String(format: "the street: %.0f m clear", room(m.pos, open)))
        put(me, m.pos + across * (m.spec.radius + 1.5))
        game.boardMech(me, m)
        m.embarkT = 1
        m.pos = float3(m.pos.x, game.mechGround(m.pos + float3(0, 3, 0)), m.pos.z)
        m.yaw = open
        m.legYaw = open
        let start = m.pos
        func still(_ t: Float) -> UserCmd { UserCmd(yaw: open, pitch: 0) }
        camera = Camera(eye: start + dir * 22 + float3(0, 6, 0), at: start + float3(0, 5, 0))
        settle()

        // Standing: once round it.
        film("SYLVARA  -  STANDING", 4, cmd: still) { t in
            let a = open + t / 4 * 2 * .pi
            let d = float3(-sin(a), 0, -cos(a))
            return Camera(eye: m.pos + d * 20 + float3(0, 6, 0), at: m.pos + float3(0, 5, 0), fov: 50)
        }
        // Walking and running, from the side, keeping pace: from whichever side sees it all the way down the street.
        let path = (0...6).map { m.pos + dir * Float($0) * 18 }
        let sides = [across * 22 + dir * 3 + float3(0, 5, 0), -across * 22 + dir * 3 + float3(0, 5, 0), across * 22 + float3(0, 12, 0),
                     -across * 22 + float3(0, 12, 0), across * 30 + float3(0, 20, 0)]
        let sideOffset = sides.first { o in path.allSatisfy { q in sees(q + o, q + float3(0, 5, 0)) } } ?? sides[0]
        let side = { () -> Camera in Camera(eye: m.pos + sideOffset, at: m.pos + float3(0, 4.5, 0), fov: 48) }
        film("WALK", 3, cmd: { _ in var c = still(0); c.forward = 1; return c }, cam: { _ in side() })
        film("RUN", 3, cmd: { _ in var c = still(0); c.forward = 1; c.sprint = true; return c }, cam: { _ in side() })
        film("STOP", 1, cmd: still, cam: { _ in side() })
        // Lifting off and flying on, the wings spreading.
        film("TAKE OFF  (SPACE)", 2, cmd: { _ in var c = still(0); c.jump = true; return c }) { _ in
            Camera(eye: m.pos + across * 24 + dir * 10 + float3(0, 2, 0), at: m.pos + float3(0, 5, 0), fov: 52)
        }
        film("FLY", 3.5, cmd: { t in var c = still(0); c.forward = 1; c.jump = t < 1; return c }) { _ in
            Camera(eye: m.pos + dir * 16 - across * 13 + float3(0, 1, 0), at: m.pos + float3(0, 6, 0), fov: 50)
        }
        // A barrel roll each way.
        m.fuel = 1
        let behind = { () -> Camera in Camera(eye: m.pos - dir * 24 + float3(0, 7, 0), at: m.pos + float3(0, 6, 0), fov: 52) }
        film("BARREL ROLL  (Q / E)", 2.6, cmd: { t in
            var c = still(0)
            if abs(t - 0.2) < dt * 0.5 { c.roll = 1 }
            if abs(t - 1.4) < dt * 0.5 { c.roll = -1 }
            return c
        }, cam: { _ in behind() })
        // Hover: Jump twice quickly.
        m.fuel = 1
        film("HOVER  (SPACE TWICE)", 3, cmd: { t in
            var c = still(0)
            c.jump = (t > 0.1 && t < 0.15) || (t > 0.3 && t < 0.35)
            return c
        }) { _ in Camera(eye: m.pos + dir * 18 + across * 9 + float3(0, 2, 0), at: m.pos + float3(0, 6, 0), fov: 50) }
        film("LAND", 2.5, cmd: { _ in var c = still(0); c.crouch = true; return c }, cam: { _ in side() })
        m.fuel = 1

        // Through the scope, onto someone down the street: the reticle goes red on them, the laser, and the shot.
        guard let foe = game.soldiers.first(where: { $0 !== me && $0.squad != me.squad && !$0.npc }) else { return }
        let target = m.pos + dir * 70 + across * 3
        put(foe, target)
        foe.alive = true
        foe.health = 100
        foe.kit = RoyaleKit()
        foe.yaw = atan2(dir.x, dir.z)
        func aim(_ p: float3) -> UserCmd {
            let a = Mech.aim(at: p, from: m, yaw: m.yaw)
            return UserCmd(yaw: a.yaw, pitch: a.pitch)
        }
        var scopeOn = aim(foe.pos)
        scopeOn.scopeToggle = true
        film("SCOPE  (F)", 0.4, cmd: { t in t < dt * 0.5 ? scopeOn : aim(foe.pos + float3(0, 0.3, 0)) }, cam: { _ in nil })
        film("SCOPE  -  ON TARGET", 1.2, cmd: { _ in aim(foe.pos + float3(0, 0.3, 0)) }, cam: { _ in nil })
        film("CHARGE  (LEFT CLICK)  -  THE LASER", 2.6, cmd: { t in
            var c = aim(foe.pos + float3(0, 0.3, 0))
            c.fire = t < dt * 0.5
            return c
        }, cam: { _ in nil })
        film("THE SHOT", 1.4, cmd: { _ in aim(foe.pos + float3(0, 0.3, 0)) }, cam: { _ in nil })
        var scopeOff = aim(foe.pos)
        scopeOff.scopeToggle = true
        film("", 0.1, cmd: { t in t < dt * 0.5 ? scopeOff : aim(foe.pos) }, cam: { _ in nil })

        // A shot seen from the side: the charge, the laser and its ring, the bolt and the blast.
        put(foe, m.pos + dir * 55 - across * 2)
        foe.alive = true
        foe.health = 100
        foe.kit = RoyaleKit()
        let mid0 = (m.pos + foe.pos) * 0.5
        let midOffset = clearest(mid0, [across * 34 + float3(0, 9, 0), -across * 34 + float3(0, 9, 0), across * 34 + float3(0, 20, 0),
                                        -across * 34 + float3(0, 20, 0), across * 20 + float3(0, 30, 0), -dir * 30 + float3(0, 25, 0)],
                                 marks: [m.pos + float3(0, 6, 0), foe.pos + float3(0, 1, 0)])
        let midway = { () -> Camera in
            let mid = (m.pos + foe.pos) * 0.5
            return Camera(eye: mid + midOffset, at: mid + float3(0, 4, 0), fov: 60)
        }
        film("", 1, cmd: { _ in aim(foe.pos + float3(0, 0.3, 0)) }, cam: { _ in midway() })
        film("CHARGE AND FIRE  -  FROM THE SIDE", 3.6, cmd: { t in
            var c = aim(foe.pos + float3(0, 0.3, 0))
            c.fire = t < dt * 0.5
            return c
        }, cam: { _ in midway() })

        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        print(writer.status == .completed ? "saved \(url.path), \(frames) frames" : "failed: \(writer.error.map { "\($0)" } ?? "?")")
    }
}
