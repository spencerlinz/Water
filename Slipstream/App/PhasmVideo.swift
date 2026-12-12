import AVFoundation
import CoreVideo
import Foundation
import Metal
import simd

/// `--phasm-video <dir>`: a film of PHASM (`MechPhasm.swift`) doing what it does, on Big Austin, rendered with no window
/// and written to `<dir>/phasm.mp4` (H.264, 1280x720, 30 frames a second, the game at its own speed), with stills of
/// the moments that matter beside it (`<dir>/NN_name.png`) and a sheet of them all (`<dir>/strip.png`): standing, running
/// down a street at a building, the slide, low on its limbs onto the building's wall, up it and over the edge onto the
/// roof, still there until it cloaks (as someone else sees it, a shimmer; as its own side sees it, a ghost), crawling
/// along the roof cloaked (crouched, it stays cloaked), a blink off
/// the roof out over the street, the pistol at a mech down the street (down the sights and from the hip through its
/// pilot's eyes, with where each of those shots' pellets lands on the screen against the middle of the reticle printed),
/// a sneak attack from the cloak through its pilot's eyes, a cluster grenade's 24 bomblets blanketing the ground round
/// it, and its pellets stopping on the edge of a cleric's bubble round it. A caption names each part.
enum PhasmVideo {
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

        func render() {
            presenter.directedCamera = camera.map { DirectedCamera(eye: $0.eye, target: $0.at, fov: $0.fov) }
            presenter.buildFrame(frame, dt: dt)
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            if camera == nil { hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw) }
            if !caption.isEmpty {
                let w = renderer.ui.measure(caption, size: 22) + 36
                renderer.ui.rect(24, 24, w, 40, float4(0, 0, 0, 0.55))
                renderer.ui.rect(24, 24, 4, 40, float4(0.55, 0.45, 1, 1))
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
        func clearest(_ from: float3, _ offsets: [float3], marks: [float3]) -> float3 {
            offsets.first { o in marks.allSatisfy { sees(from + o, $0) } } ?? offsets[0]
        }

        // MARK: the film

        let url = URL(fileURLWithPath: "\(directory)/phasm.mp4")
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
        var stills: [String] = []
        /// Plays the game on for so long, a frame filmed every second step: the command and the camera at each moment;
        /// a still saved at each of `snaps`' moments.
        func film(_ title: String, _ seconds: Float, snaps: [(Float, String)] = [], until done: () -> Bool = { false },
                  cmd: (Float) -> UserCmd, cam: (Float) -> Camera?) {
            caption = title
            var t: Float = 0
            var step = 0
            while t < seconds {
                game.update(dt: dt, playerCmd: cmd(t))
                camera = cam(t)
                let snap = snaps.first { abs($0.0 - t) < dt * 0.5 }
                if step % 2 == 0 || snap != nil {
                    render()
                    if step % 2 == 0 { record() }
                    if let (_, name) = snap {
                        let path = "\(directory)/\(String(format: "%02d", stills.count + 1))_\(name).png"
                        renderer.savePNG(to: path)
                        stills.append(path)
                    }
                } else {
                    presenter.buildFrame(frame, dt: dt)
                }
                t += dt
                step += 1
                if done() { break }
            }
            print(String(format: "%@: %.1f s", title, t))
        }

        // A tall building with an open street running up to its wall, a long way.
        let site = PhasmTest.wallSite(game, near: r.stations.map(\.pos), out: 60, clear: 64, tall: 16...36)
        guard let s = site else { print("no building to climb"); return }
        print(String(format: "the building: %.0f m tall", s.roof - s.stand.y))
        let n = s.n
        let across = float3(-n.z, 0, n.x)
        let toWall = atan2(n.x, n.z)
        let fromWall = toWall + .pi

        // A PHASM bought at a station, and in we climb, out on the street.
        let station = r.stations[0]
        put(me, station.pos + float3(sin(station.yaw), 0, cos(station.yaw)) * 1.5)
        me.money = 60000
        guard game.royaleBuy(RoyaleShopItem.phasm.rawValue, me), let m = game.mechs.first(where: { $0.isPhasm }) else { print("no PHASM"); return }
        m.features.formUnion([.cloak, .cluster])
        for _ in 0..<Int((Mech.dropTime + 0.6) / dt) { game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: 0)) }
        m.pos = s.stand
        m.yaw = toWall
        m.legYaw = toWall
        put(me, m.pos + across * (m.spec.radius + 1.5))
        game.boardMech(me, m)
        m.embarkT = 1
        m.pos = float3(m.pos.x, game.mechGround(m.pos + float3(0, 3, 0)), m.pos.z)
        func still(_ yaw: Float, _ pitch: Float = 0) -> UserCmd { UserCmd(yaw: yaw, pitch: pitch) }
        camera = Camera(eye: m.pos - n * 14 + float3(0, 6, 0), at: m.pos + float3(0, 5, 0))
        settle()
        let mid = Float(m.spec.hipHeight + m.spec.waist)

        // Standing: once round it.
        film("PHASM  -  STANDING", 4.5, snaps: [(1.0, "standing"), (2.6, "standing_side")], cmd: { _ in still(toWall) }) { t in
            let a = fromWall + 0.5 + t / 4.5 * 2 * .pi
            let d = float3(-sin(a), 0, -cos(a))
            return Camera(eye: m.pos + d * 13 + float3(0, 5, 0), at: m.pos + float3(0, mid, 0), fov: 50)
        }
        // Running at the building, from the side; then the slide: from whichever side sees it all the way.
        let path = (0...6).map { s.stand - n * Float($0) * 9 + float3(0, 3, 0) }
        let sideOffset = [across * 18 - n * 4 + float3(0, 4, 0), -across * 18 - n * 4 + float3(0, 4, 0), across * 12 + float3(0, 9, 0),
                          -across * 12 + float3(0, 9, 0), n * 16 + across * 6 + float3(0, 7, 0), n * 20 + float3(0, 12, 0)]
            .first { o in path.allSatisfy { sees($0 + o, $0) } } ?? n * 20 + float3(0, 12, 0)
        let side = { () -> Camera in Camera(eye: m.pos + sideOffset, at: m.pos + float3(0, mid * 0.8, 0), fov: 50) }
        film("RUN  (SHIFT)  -  THE FASTEST MECH", 1.3, snaps: [(0.9, "run")], cmd: { _ in
            var c = still(toWall); c.forward = 1; c.sprint = true; return c
        }, cam: { _ in side() })
        film("SLIDE  (CROUCH WHILE SPRINTING)", 0.9, snaps: [(0.3, "slide")], cmd: { _ in
            var c = still(toWall); c.forward = 1; c.sprint = true; c.crouch = true; return c
        }, cam: { _ in side() })
        // Low on its limbs, into the wall and up it, the camera out from the wall, rising with it.
        let climbCam = clearest(s.wall, [n * 26 + across * 16, n * 26 - across * 16, n * 32, n * 20 + across * 24],
                                marks: [s.wall + float3(0, 4, 0), s.wall + float3(0, s.roof - s.stand.y, 0)])
        film("CLIMB  (CROUCH, WALK INTO A WALL)", 12, snaps: [(1.6, "onto_the_wall"), (3.6, "climbing")],
             until: { m.phasm.attached && m.phasm.normal.y > 0.9 && m.pos.y > s.roof - 0.6 },
             cmd: { _ in var c = still(toWall); c.forward = 1; c.crouch = true; return c }) { _ in
            let h = Swift.min(m.pos.y, s.roof - 2)
            return Camera(eye: float3(s.wall.x, h + 6, s.wall.z) + climbCam, at: float3(m.pos.x, h, m.pos.z) + n * 1.5, fov: 48)
        }
        let edgeCam = clearest(s.wall, [n * 16 + across * 14 + float3(0, s.roof - s.stand.y + 9, 0), n * 16 - across * 14 + float3(0, s.roof - s.stand.y + 9, 0),
                                        n * 22 + float3(0, s.roof - s.stand.y + 12, 0)],
                               marks: [float3(s.wall.x, s.roof + 2, s.wall.z)])
        let roofCam = { () -> Camera in Camera(eye: s.wall + edgeCam, at: m.pos + float3(0, 2, 0), fov: 46) }
        film("OVER THE EDGE", 1.4, snaps: [(0.4, "over_the_edge")], cmd: { _ in
            var c = still(toWall); c.forward = 1; c.crouch = true; return c
        }, cam: { _ in roofCam() })
        // On the roof, up, turned to the street, and still: it cloaks. As someone else sees it, first.
        presenter.phasmSeenAsFoe = true
        film("STAND STILL 3 S  -  IT CLOAKS", 5.2, snaps: [(1.0, "still_on_the_roof"), (3.4, "cloaking"), (4.9, "cloaked")], cmd: { t in
            t < 0.8 ? still(t < 0.3 ? toWall : fromWall, -0.25) : still(fromWall, -0.25)
        }, cam: { _ in roofCam() })
        presenter.phasmSeenAsFoe = false
        film("CLOAKED  -  AS ITS OWN SIDE SEES IT", 2.2, snaps: [(1.2, "cloaked_ghost")], cmd: { _ in still(fromWall, -0.25) }) { _ in
            Camera(eye: s.wall + edgeCam * 0.6 + float3(0, 2, 0), at: m.pos + float3(0, 2.5, 0), fov: 40)
        }
        presenter.phasmSeenAsFoe = true
        film("CLOAKED  -  AS AN ENEMY SEES IT", 2.2, snaps: [(1.2, "cloaked_shimmer")], cmd: { _ in still(fromWall, -0.25) }) { _ in
            Camera(eye: s.wall + edgeCam * 0.6 + float3(0, 2, 0), at: m.pos + float3(0, 2.5, 0), fov: 40)
        }
        presenter.phasmSeenAsFoe = false
        film("CLOAKED  -  THROUGH ITS PILOT'S EYES", 1.6, snaps: [(1.0, "pilot_view")], cmd: { _ in still(fromWall, -0.25) }, cam: { _ in nil })
        // Crouched, along the roof and back: it stays cloaked. As its own side sees it, then as an enemy does.
        let crawlCam = { () -> Camera in Camera(eye: s.wall + edgeCam * 0.7 + float3(0, 2, 0), at: m.pos + float3(0, 1.5, 0), fov: 46) }
        film("CROUCH AND CRAWL  -  IT STAYS CLOAKED", 2.6, snaps: [(0.3, "crouched_cloaked"), (1.3, "crawling_cloaked")], cmd: { t in
            var c = still(fromWall, -0.25); c.crouch = true; c.strafe = t < 0.3 || t > 1.4 ? 0 : 1; return c
        }, cam: { _ in crawlCam() })
        presenter.phasmSeenAsFoe = true
        film("CRAWLING, CLOAKED  -  AS AN ENEMY SEES IT", 2.4, snaps: [(0.7, "crawling_shimmer")], cmd: { t in
            var c = still(fromWall, -0.25); c.crouch = true; c.strafe = t > 1.1 ? 0 : -1; return c
        }, cam: { _ in crawlCam() })
        presenter.phasmSeenAsFoe = false
        film("CRAWLING, CLOAKED  -  THROUGH ITS PILOT'S EYES", 1.8, snaps: [(0.9, "crawling_pilot_view")], cmd: { t in
            var c = still(fromWall, -0.25); c.crouch = t < 1.5; c.strafe = t > 0.2 && t < 1.2 ? 1 : 0; return c
        }, cam: { _ in nil })
        print(String(format: "after the crawl: cloak %.2f, still %.1f s", m.phasm.cloak, m.phasm.stillT))
        // A blink off the roof, out over the street, and the drop.
        let blinkFrom = m.pos
        let blinkMid = blinkFrom + n * 12 + float3(0, -3, 0)
        let blinkEye = blinkMid + clearest(blinkMid, [across * 34, -across * 34, across * 30 + n * 14, -across * 30 + n * 14, n * 34 + float3(0, 4, 0),
                                                      across * 24 + float3(0, 10, 0), -across * 24 + float3(0, 10, 0)],
                                           marks: [blinkFrom + float3(0, 3, 0), blinkFrom + n * 25 + float3(0, 3, 0), blinkFrom + n * 25 + float3(0, s.stand.y - blinkFrom.y + 1, 0)])
        let blinkCam = Camera(eye: blinkEye, at: blinkMid, fov: 60)
        film("BLINK  (SPACE)  -  25 M", 2.6, snaps: [(0.06, "blink_rift"), (0.4, "blinked")], cmd: { t in
            var c = still(fromWall, 0.05); c.jump = t < dt * 0.5; return c
        }, cam: { _ in blinkCam })
        film("", 1.5, cmd: { _ in still(fromWall) }, cam: { _ in
            Camera(eye: m.pos + across * 20 - n * 6 + float3(0, 5, 0), at: m.pos + float3(0, mid, 0), fov: 52)
        })
        // The pistol at a mech down the street, and a cluster grenade over it.
        let dummyAt = [Float(30), 26, 22, 34].map { m.pos + n * $0 + across * 3 }.first { !game.mechBlocked(float3($0.x, game.mechGround($0 + float3(0, 3, 0)), $0.z)) } ?? m.pos + n * 30
        let dummy = Mech(id: 77, owner: -1, squad: 99, at: dummyAt, yaw: toWall, kind: .standard)
        dummy.dropT = 0
        dummy.health = 1_000_000
        dummy.pos.y = game.mechGround(dummy.pos + float3(0, 3, 0))
        game.mechs.append(dummy)
        let hull = { dummy.pos + float3(0, dummy.spec.hipHeight + dummy.spec.waist + 0.4 * Mech.size, 0) }
        func aim(_ p: float3) -> UserCmd {
            let a = Mech.aim(at: p, from: m, yaw: m.yaw)
            return UserCmd(yaw: a.yaw, pitch: a.pitch)
        }
        let fight = [m.pos + float3(0, mid, 0), hull(), dummy.pos + float3(0, 1, 0)]
        let gunEye = clearest(m.pos, [-across * 9 - n * 7 + float3(0, 9, 0), across * 9 - n * 7 + float3(0, 9, 0), -across * 14 + float3(0, 7, 0),
                                      across * 14 + float3(0, 7, 0), -n * 14 + float3(0, 12, 0)], marks: fight)
        let gunCam = { () -> Camera in Camera(eye: m.pos + gunEye, at: (m.pos + dummy.pos) * 0.5 + float3(0, mid * 0.8, 0), fov: 55) }
        let fightMid = (m.pos + dummy.pos) * 0.5
        let fightAt = m.pos
        let sideEye = clearest(fightMid, [across * 30 + float3(0, 14, 0), -across * 30 + float3(0, 14, 0), across * 24 + float3(0, 22, 0),
                                          -across * 24 + float3(0, 22, 0), -n * 30 + float3(0, 20, 0), across * 16 - n * 20 + float3(0, 16, 0)],
                               marks: fight + [dummy.pos + n * 3 + float3(0, 1, 0)])
        film("", 0.8, cmd: { _ in aim(hull()) }, cam: { _ in gunCam() })
        film("THE REVOLVER  -  IN BOTH HANDS", 1.2, snaps: [(0.6, "two_hands")], cmd: { _ in aim(hull()) }) { _ in
            let p = game.pose(of: m)
            let gun = p.phasm?.gun.translation ?? m.pos + float3(0, mid, 0)
            let d = viewForward(yaw: m.yaw, pitch: 0), r = float3(cos(m.yaw), 0, -sin(m.yaw))
            return Camera(eye: gun + d * 5 - r * 6 + float3(0, 1.5, 0), at: gun, fov: 50)
        }
        // Where each pellet through its pilot's eyes lands on the screen they saw as it went, from the middle of its
        // reticle (the six rounds), and how far out the rounds were.
        var landed: [(hip: Bool, off: Float, ring: Float)] = []
        game.onNetEvent = { e in
            guard case .shot(_, _, _, let end) = e, camera == nil else { return }
            let size = float2(Float(W), Float(H))
            let view = CommsView(eye: frame.eye, yaw: frame.yaw, pitch: frame.pitch, roll: frame.roll, fovY: frame.fovY, size: size)
            let off = length(view.project(end).pos - size * 0.5)
            let ring = HUD.phasmRing(fovY: frame.fovY, height: size.y)
            landed.append((!m.phasm.aiming, off, ring))
        }
        // Down the sights, through its pilot's eyes: its pellets in a tighter spread.
        film("AIM DOWN SIGHTS  (\(InputCode.label(ControlSettings().keyboardCode(.scope))))", 0.9, snaps: [(0.85, "sights")], cmd: { t in
            var c = aim(hull()); c.scopeToggle = t < dt * 0.5; return c
        }, cam: { _ in nil })
        film("AIMED  -  A TIGHTER SPREAD", 1.8, snaps: [(0.03, "aimed_shot")], cmd: { t in
            var c = aim(hull()); c.fire = t < dt * 0.5 || abs(t - 0.9) < dt * 0.5; return c
        }, cam: { _ in nil })
        film("", 0.5, cmd: { t in var c = aim(hull()); c.scopeToggle = t < dt * 0.5; return c }, cam: { _ in nil })
        // From the hip, through its pilot's eyes: the six rounds are the reticle, its pellets land inside them, and the
        // cylinder empties; out of rounds it reloads itself, the chambers filling again. Out in the street (a cut): the
        // two aimed shots shoved it back against the building behind.
        m.pos = fightAt + n * 6
        m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        m.vel = .zero
        m.phasm.shove = .zero
        film("FROM THE HIP  -  THROUGH ITS PILOT'S EYES", 1.6, snaps: [(0.2, "hip_reticle"), (0.34, "hip_shot"), (1.4, "hip_two_left")], cmd: { t in
            var c = aim(hull()); c.fire = abs(t - 0.3) < dt * 0.5 || abs(t - 0.8) < dt * 0.5; return c
        }, cam: { _ in nil })
        film("THE LAST TWO  -  IT RELOADS ITSELF", 2.4, snaps: [(0.5, "reload_starts"), (1.9, "reloading")], cmd: { t in
            var c = aim(hull()); c.fire = abs(t - 0.05) < dt * 0.5 || abs(t - 0.35) < dt * 0.5; return c
        }, cam: { _ in nil })
        game.onNetEvent = nil
        m.pos = fightAt
        m.vel = .zero
        m.phasm.shove = .zero
        let hip = landed.filter(\.hip), aimedShots = landed.filter { !$0.hip }
        print(String(format: "reticle: %d aimed pellets land at most %.2f px from the middle of the view; %d of %d from the hip land inside the chambers (%.1f px out at most, the chambers %.1f px out)",
                     aimedShots.count, aimedShots.map(\.off).max() ?? -1, hip.filter { $0.off < $0.ring - HUD.phasmChamber }.count, hip.count,
                     hip.map(\.off).max() ?? -1, hip.map(\.ring).min() ?? -1))
        // From the hip, from the side: each shot shoves it back.
        (m.phasm.ammo, m.phasm.reloadT) = (Mech.pistolShots, 0)
        film("FROM THE HIP  -  EACH SHOT SHOVES IT BACK", 2.2, snaps: [(0.02, "pistol"), (0.4, "kick")], cmd: { _ in
            var c = aim(hull()); c.fire = true; return c
        }) { _ in Camera(eye: fightMid + sideEye, at: fightMid + float3(0, mid * 0.7, 0), fov: 55) }
        // Six shots shoved it most of 10 m back: in again to where it stood (a cut), for the reload and the grenade.
        m.pos = fightAt
        m.vel = .zero
        m.phasm.shove = .zero
        film("RELOAD  -  2.8 S", 1.2, cmd: { _ in aim(hull()) }, cam: { _ in gunCam() })
        // Still until it cloaks, through its pilot's eyes, then its first shot out of the cloak: a sneak attack.
        (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (Mech.pistolShots, 0, 0)
        let beforeSneak = dummy.health
        var cloakedAtShot = false
        film("SNEAK ATTACK  -  ITS FIRST SHOT FROM THE CLOAK DOES 4X", 4.7, snaps: [(4.05, "sneak_ready"), (4.3, "sneak_shot")], cmd: { t in
            var c = aim(hull())
            c.fire = abs(t - 4.2) < dt * 0.5
            if c.fire { cloakedAtShot = m.cloaked }
            if abs(t - 4.0) < dt * 0.5 {
                // Where its pilot's eye is, and what is behind it.
                let v = Mech.view(of: m, yaw: me.yaw, pitch: me.pitch)
                let root = Mech.viewRoot(of: m)
                let drawn = world.shotCast(origin: v.pivot, dir: -v.forward, maxT: 60)?.t ?? -1
                let solid = world.raycast(origin: v.pivot, dir: -v.forward, maxT: 60)?.t ?? -1
                let back = game.mechEyeBack(pivot: v.pivot, forward: v.forward, back: length(v.eye - v.pivot))
                print(String(format: "sneak view: shoulder %.0f%% out; behind it, drawn %.1f m, collision %.1f m; eye %.1f m back of %.1f; shoulder in sight of the hull %@ (collision %@)",
                             m.viewRoom * 100, drawn, solid, back, length(v.eye - v.pivot), world.lineOfSight(root, v.pivot) ? "yes" : "no",
                             world.collisionClear(root, v.pivot) ? "yes" : "no"))
            }
            return c
        }, cam: { _ in nil })
        print(String(format: "sneak attack: cloaked when it fired %@; the dummy mech lost %.0f (a shot from the cloak, 30 m off)",
                     cloakedAtShot ? "yes" : "no", beforeSneak - dummy.health))
        // Onto the open grass beside the dummy, so the whole circle its bomblets blanket is seen from overhead.
        let grass = dummy.pos - across * 12
        let feet = float3(grass.x, game.mechGround(grass + float3(0, 3, 0)), grass.z)
        // Wound up 0.5 s, the canister splits as it comes down, the bomblets go off 0.6 to 1 s after they land.
        let before = dummy.health
        film("CLUSTER GRENADE  (G)  -  24 BOMBLETS, EACH BIGGER THAN A MECH ROCKET", 6,
             snaps: [(1.2, "cluster_thrown")] + (0..<11).map { (2.2 + Float($0) * 0.3, "from_above_\($0 + 1)") }, cmd: { t in
            var c = aim(feet); c.grenade = t < dt * 0.5; return c
        }) { t in
            // From the side as it goes; from overhead as its bomblets come down over the circle and go off.
            t < 2.0 ? Camera(eye: fightMid + sideEye, at: fightMid - across * 6 + float3(0, 3, 0), fov: 55)
                : Camera(eye: feet + float3(0, 36, 0) - n * 12, at: feet, fov: 60)
        }
        print(String(format: "cluster: the dummy mech %.0f -> %.0f", before, dummy.health))
        // The other one, seen from the ground 35 m off.
        let groundEye = clearest(feet, [-across * 35 + float3(0, 2.5, 0), -n * 35 + float3(0, 2.5, 0), n * 35 + float3(0, 2.5, 0),
                                        across * 35 + float3(0, 2.5, 0), -across * 30 + float3(0, 8, 0), -n * 30 + float3(0, 8, 0)],
                                 marks: [feet + float3(0, 1, 0), feet + float3(0, 6, 0)])
        m.phasm.throwCool = 0
        film("CLUSTER GRENADE  (G)  -  FROM THE GROUND", 7,
             snaps: (0..<10).map { (2.6 + Float($0) * 0.3, "from_ground_\($0 + 1)") } + [(6.5, "from_ground_after")], cmd: { t in
            var c = aim(feet); c.grenade = t < dt * 0.5; return c
        }) { _ in Camera(eye: feet + groundEye, at: feet + float3(0, 6, 0), fov: 60) }
        // A cleric of the dummy's squad behind it, its bubble up round the dummy and PHASM well outside it (from inside,
        // a gun shoots what is in it): every pellet stops on its edge.
        let flat = { (p: float3) in float2(p.x, p.z) }
        let spots = [Float(14), 16, 18, 20, 22, 12].flatMap { d in [Float(0), -5, 5].map { dummy.pos + n * d + across * $0 } }
        let clericAt = spots.first { p in
            length(flat(p) - flat(m.pos)) > Mech.bubbleRadius + 8 && length(flat(p) - flat(dummy.pos)) < Mech.bubbleRadius - 10
                && !game.mechBlocked(float3(p.x, game.mechGround(p + float3(0, 3, 0)), p.z))
        } ?? dummy.pos + n * 14
        let cleric = Mech(id: 78, owner: -1, squad: dummy.squad, at: clericAt, yaw: toWall, kind: .cleric)
        cleric.dropT = 0
        cleric.pos.y = game.mechGround(cleric.pos + float3(0, 3, 0))
        cleric.bubbleT = Mech.bubbleTime - Mech.bubbleForm - 0.2
        cleric.bubbleHP = Mech.bubbleHealth
        game.mechs.append(cleric)
        (m.phasm.ammo, m.phasm.reloadT, m.phasm.fireCool) = (Mech.pistolShots, 0, 0)
        var stopped: [Float] = []
        game.onNetEvent = { e in if case .shot(_, _, _, let end) = e { stopped.append(length(end - cleric.pos)) } }
        let untouched = dummy.health
        film("A CLERIC'S BUBBLE  -  NOTHING GETS IN", 2, snaps: [(0.36, "bubble_stops"), (0.86, "bubble_stops_2")], cmd: { t in
            var c = aim(hull()); c.fire = abs(t - 0.3) < dt * 0.5 || abs(t - 0.8) < dt * 0.5; return c
        }) { _ in Camera(eye: fightMid + sideEye * 1.3 + float3(0, 6, 0), at: fightMid + n * 6 + float3(0, mid * 0.6, 0), fov: 60) }
        game.onNetEvent = nil
        print(String(format: "bubble: %d pellets, all %.1f-%.1f m from the cleric (its edge %.0f m); the dummy %.0f -> %.0f, PHASM %.0f m from the cleric",
                     stopped.count, stopped.min() ?? -1, stopped.max() ?? -1, Mech.bubbleRadius, untouched, dummy.health, length(m.pos - cleric.pos)))
        game.mechs.removeAll { $0 === cleric }

        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        print(writer.status == .completed ? "saved \(url.path), \(frames) frames" : "failed: \(writer.error.map { "\($0)" } ?? "?")")

        // A sheet of the stills, four across.
        let tw = W / 4, th = H / 4, gap = 4, columns = 4
        let rows = (stills.count + columns - 1) / columns
        let cw = columns * tw + (columns + 1) * gap, ch = rows * th + (rows + 1) * gap
        guard rows > 0, let ctx = CGContext(data: nil, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: cw * 4,
                                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
        ctx.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: cw, height: ch))
        for (i, p) in stills.enumerated() {
            guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
            let col = i % columns, row = i / columns
            ctx.interpolationQuality = .high
            ctx.draw(img, in: CGRect(x: gap + col * (tw + gap), y: ch - (row + 1) * (th + gap), width: tw, height: th))
        }
        let out = "\(directory)/strip.png"
        guard let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, img, nil)
        CGImageDestinationFinalize(dest)
        print("saved \(out)")
    }
}
