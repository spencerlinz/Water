import AVFoundation
import CoreVideo
import Foundation
import Metal
import simd

/// `--hex-video <dir>`: a film of Mech Royale (`HexRoyale.swift`) on Big Austin, rendered with no window and written to
/// `<dir>/mech_royale.mp4` (H.264, 1280x720, 30 frames a second): the board from the air, a hex wall from the ground and
/// a shot lighting it up, the walls coming down for the move and the run through, then from the next hex the bombers
/// coming over the one left behind and bringing it down (at twice the speed), that hex charred from the air, and the map. A
/// caption names each part. The game's own sound plays along, rendered offline where the camera is (`AudioSystem(offline:)`),
/// the announcer's lines with it; `<dir>/sfx.wav` is kept.
enum HexVideo {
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
        while map.world.shots == nil { usleep(20_000) }
        let game = Game(map: map)
        simRandom.state = 5
        game.royaleHexes = true
        game.setupRoyale(player: CharacterRoster.fallback, players: HexRules.players, seed: 21)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let picture = MapPicture.make(device: device, game: game), ruins = MapPicture.makeRuined(device: device, game: game)
        hud.mapPicture = { picture }
        hud.ruinedMapPicture = { ruins }
        let frame = RenderFrame()
        hud.comms.camera = frame
        guard let r = game.royale, let hx = r.hexes, let me = game.player else { return }
        let b = hx.board, world = map.world
        for s in game.soldiers where s !== me { s.brain = nil; s.alive = false }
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
                renderer.ui.rect(24, 24, 4, 40, float4(0.2, 1, 0.8, 1))
                renderer.ui.text(caption, 42, 32, size: 22, color: float4(1, 1, 1, 0.95))
            }
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        func ground(_ q: float2) -> float3 { float3(q.x, world.groundHeight(at: float3(q.x, 400, q.y)), q.y) }
        /// Open ground in hex `h` about `inward` metres in from its side toward `other`: not under a roof, not in water.
        func spot(_ h: Int, toward other: Int, inward: Float) -> float3 {
            let n = HexBoard.normal(b.side(between: h, other)!), along = float2(-n.y, n.x)
            for k in [0, 1, -1, 2, -2, 3, -3, 4, -4, 5, -5, 6, -6] {
                let q = b.centers[h] + n * (b.inradius - inward) + along * Float(k) * 20
                let p = ground(q)
                guard world.waterLevel(q.x, q.y) == nil, p.y - (world.terrain?.height(q.x, q.y) ?? 0) < 0.5,
                      world.raycast(origin: p + float3(0, 1, 0), dir: float3(0, 1, 0), maxT: 100) == nil else { continue }
                return p
            }
            return ground(b.centers[h] + n * (b.inradius - inward))
        }
        func face(_ q: float3) -> UserCmd {
            let to = q - me.eye
            return UserCmd(yaw: atan2(-to.x, -to.z), pitch: asin(simd_clamp(to.y / length(to), -1, 1)))
        }

        // MARK: the film

        let final = URL(fileURLWithPath: "\(directory)/mech_royale.mp4")
        let url = URL(fileURLWithPath: "\(directory)/picture.mp4"), sfx = URL(fileURLWithPath: "\(directory)/sfx.wav")
        try? FileManager.default.removeItem(at: url)
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { print("no writer"); return }
        // The sound: what the game plays, heard where the camera is, as it would be in the game (only the hex the
        // camera is in and the ones touching it). The camera is nobody's, so none of it is the listener's own
        // (`GameSound.outside`): the player's mech is heard from outside like the rest.
        let audio = AudioSystem(offline: true)
        game.onSound = { s in if game.hearable(s, from: audio.listener) { audio.handle(s.outside) } }
        var left: [Float] = [], right: [Float] = []
        let perFrame = Int(AudioSystem.sampleRate / 30)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000],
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
        /// A frame's worth of sound, heard from the camera; `wind` high up.
        func listen(wind: Float) {
            audio.setListener(position: frame.eye, forward: viewForward(yaw: frame.yaw, pitch: frame.pitch), dt: 1 / 30)
            audio.setMovementLoops(wind: wind, zip: 0, slide: 0, dt: 1 / 30)
            // The mechs' held loops (SYLVARAs' jets holding them up), as in the game, heard from outside.
            audio.setMechAmbience(game.mechAmbience(dt: 1 / 30).outside, dt: 1 / 30)
            let s = audio.renderStereo(seconds: 1 / 30)
            left += (s.left + [Float](repeating: 0, count: perFrame)).prefix(perFrame)
            right += (s.right + [Float](repeating: 0, count: perFrame)).prefix(perFrame)
        }
        /// Plays the game on for so long of film, `speed` times as fast, a frame filmed every so many steps.
        func film(_ title: String, _ seconds: Float, speed: Int = 1, wind: Float = 0, cmd: (Float) -> UserCmd, cam: (Float) -> Camera?) {
            caption = title
            var t: Float = 0
            var step = 0
            let every = 2 * speed
            while t < seconds * Float(speed) {
                game.update(dt: dt, playerCmd: cmd(t))
                camera = cam(t)
                if step % every == 0 {
                    render()
                    record()
                    listen(wind: wind)
                } else {
                    presenter.buildFrame(frame, dt: dt)
                }
                t += dt
                step += 1
            }
            print(String(format: "%@: %.1f s", title, seconds))
        }

        let home = hx.members(0)[0], onward = hx.next[home]
        let n2 = HexBoard.normal(b.side(between: home, onward)!), n3 = float3(n2.x, 0, n2.y)
        let start = spot(home, toward: onward, inward: 26)
        me.pos = start
        me.kit.hex = home
        let wallAhead = start + n3 * (b.inradius - dot(float2(start.x, start.z) - b.centers[home], n2)) + float3(0, 2, 0)
        let mid = float3(b.centers[0].x, 0, b.centers[0].y)
        // Let the city stream in round each place before filming it.
        film("", 0.6, cmd: { _ in face(wallAhead) }, cam: { _ in nil })

        film("MECH ROYALE  -  19 WALLED HEXES", 6, wind: 0.4, cmd: { _ in face(wallAhead) }, cam: { t in
            let a = 0.9 + t * 0.08
            return Camera(eye: mid + float3(cos(a) * 1700, 1500, sin(a) * 1700), at: mid, fov: 60)
        })
        film("THE WALLS  -  NOTHING CROSSES, NOTHING SHOOTS THROUGH", 4, cmd: { t in
            var c = face(wallAhead + float3(0, 2 + t * 0.4, 0))
            if t > 1.2 && Int(t * 60) % 9 == 0 {
                game.onSound?(.shot(.rifle, me.eye, own: true))
                game.spawnBullet(me, WeaponDef.def(.rifle), origin: me.eye, dir: normalize(wallAhead + float3(Float(Int(t * 60) % 5) - 2, 2 + t * 0.4, 0) - me.eye),
                                 muzzle: me.eye, visual: false)
            }
            c.forward = 0
            return c
        }, cam: { _ in nil })
        // The last ring done: the walls along the way through drop.
        hx.ring = 2
        hx.closing = true
        hx.t = hx.closeTime(2) - 0.05
        film("WALLS DOWN  -  GET INTO THE NEXT HEX", 7, cmd: { _ in
            var c = face(wallAhead + n3 * 60)
            c.forward = 1
            c.sprint = true
            return c
        }, cam: { _ in nil })
        // The walls back up, and the bombers come over the hex left behind, seen from inside the next one.
        hx.t = hx.window - 0.05
        let watch = spot(onward, toward: home, inward: 45)
        me.pos = watch
        me.vel = .zero
        me.kit.hex = -1
        let across = float3(b.centers[home].x, watch.y + 30, b.centers[home].y)
        film("WALLS UP  -  THE BOMBERS COME FOR THE HEX LEFT BEHIND", 26, speed: 2, wind: 0.15, cmd: { _ in face(across) }, cam: { t in
            Camera(eye: watch + float3(0, 28, 0) + n3 * Swift.min(t, 20) * 1.5, at: across + float3(0, -20, 0), fov: 68)
        })
        film("BOMBED FLAT", 5, wind: 0.3, cmd: { _ in face(across) }, cam: { t in
            let a = Float(t) * 0.06
            let over = across + float3(0, 300, 0) - n3 * 380
            return Camera(eye: over + float3(cos(a), 0, sin(a)) * 40, at: across - float3(0, 30, 0), fov: 60)
        })
        hud.showScoreboard = true
        film("ON THE MAP  -  WHAT WAS BOMBED IS GONE", 4, cmd: { _ in face(across) }, cam: { _ in nil })
        hud.showScoreboard = false

        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else { print("failed: \(writer.error.map { "\($0)" } ?? "?")"); return }
        // Kept from clipping, and put with the picture.
        let peak = zip(left, right).reduce(Float(0)) { Swift.max($0, abs($1.0), abs($1.1)) }
        if peak > 0.95 {
            let k = 0.95 / peak
            left = left.map { $0 * k }
            right = right.map { $0 * k }
        }
        print(String(format: "sound: %.1f s, peak %.2f", Double(left.count) / AudioSystem.sampleRate, peak))
        AudioSystemWAV.write(left: left, right: right, rate: AudioSystem.sampleRate, float: true, to: sfx)
        if TrailerMovie.mux(video: url, audio: sfx, to: final) {
            try? FileManager.default.removeItem(at: url)
            print("saved \(final.path), \(frames) frames")
        } else {
            print("couldn't put the sound with the picture: \(url.path)")
        }
    }
}
