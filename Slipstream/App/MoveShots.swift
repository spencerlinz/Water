import Foundation
import Metal
import ImageIO
import CoreGraphics
import simd

/// `--move-shots <dir>`: frame strips of every move on the Proving Ground, rendered offscreen. First person for the
/// player's view of each move, and a third-person strip of a soldier's body for the poses. Each frame is saved, and
/// each move's frames are stitched into one strip image (`<move>_strip.png`).
enum MoveShots {
    static func run(directory: String) -> Bool {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return false }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .proving)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        let frame = RenderFrame()
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        game.startMatch()
        game.phase = .live
        game.playerAutopilot = false
        let p = game.player!
        p.give(WeaponDef.teamRifle(p.team))
        p.drawT = 0
        guard let model = game.soldiers.first(where: { !$0.isPlayer }) else { return false }
        model.give(WeaponDef.teamRifle(model.team))
        model.drawT = 0
        for s in game.soldiers {
            s.brain = nil
            if s !== p { s.pos = float3(0, -60, 0) }
        }
        let dt: Float = 1 / 60
        let W = 960, H = 540
        var ok = true

        func command(_ yaw: Float, pitch: Float = 0, forward: Float = 0, sprint: Bool = false, crouch: Bool = false, jump: Bool = false, use: Bool = false) -> UserCmd {
            MoveTest.command(yaw: yaw, pitch: pitch, forward: forward, sprint: sprint, crouch: crouch, jump: jump, use: use)
        }
        func place(_ s: Soldier, _ at: float3, yaw: Float, air: Bool = false) {
            s.pos = at
            if !air { s.pos.y = game.world.groundHeight(at: at + float3(0, 0.5, 0)) }
            s.vel = .zero
            s.yaw = yaw
            s.pitch = 0
            s.crouch = 0
            s.motion = Motion()
            s.motion.state = air ? .air : .ground
            s.onGround = !air
        }
        func render(_ path: String) {
            renderer.ui.begin(size: float2(1600, 900))
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: path)
            }
        }

        /// Runs a script on a soldier: `cmd` gives the command at each time, `event` marks the moment the capture
        /// times are measured from (found in a dry run first: the movement is the same every time). `shoot` renders.
        func film(_ s: Soldier, setup: () -> Void, seconds: Float, event: (() -> Bool)? = nil, captures: [Float],
                  cmd: (Float) -> UserCmd, shoot: (Int, Float) -> Void) {
            var origin: Float = 0
            if let event {
                setup()
                var t: Float = 0
                while t < seconds {
                    let c = cmd(t)
                    s.yaw = c.yaw
                    s.pitch = c.pitch
                    game.move(s, cmd: c, dt: dt)
                    t += dt
                    if event() { origin = t; break }
                }
            }
            setup()
            presenter.buildFrame(frame, dt: dt)
            var t: Float = 0
            var next = 0
            let times = captures.map { $0 + origin }
            while t < seconds + 1e-4 && next < times.count {
                let c = cmd(t)
                s.yaw = c.yaw
                s.pitch = c.pitch
                game.move(s, cmd: c, dt: dt)
                t += dt
                game.time += dt
                presenter.buildFrame(frame, dt: dt)
                while next < times.count && t >= times[next] - dt * 0.5 {
                    shoot(next, t)
                    next += 1
                }
            }
        }

        /// The player's own view.
        func firstPerson(_ name: String, setup: () -> Void, seconds: Float, event: (() -> Bool)? = nil, captures: [Float], cmd: (Float) -> UserCmd) {
            var files: [String] = []
            var notes: [String] = []
            film(p, setup: setup, seconds: seconds, event: event, captures: captures, cmd: cmd) { i, t in
                let path = "\(directory)/\(name)_\(i).png"
                render(path)
                files.append(path)
                notes.append(String(format: "%.2fs %@ %.1fm/s y%.2f", t, "\(p.moveState)", length(float2(p.vel.x, p.vel.z)), p.pos.y))
            }
            stitch(files, columns: 4, to: "\(directory)/\(name)_strip.png")
            print("\(name): " + notes.joined(separator: " | "))
            if files.count != captures.count { ok = false; print("  missing frames: \(files.count) of \(captures.count)") }
        }

        let north: Float = 0, west: Float = .pi / 2
        let g = ProvingGround.self

        firstPerson("sprint", setup: { place(p, float3(0, 0, 60), yaw: north) }, seconds: 2,
                    captures: [0.1, 0.3, 0.5, 0.7, 0.9, 1.1, 1.3, 1.5]) { _ in command(north, pitch: -0.05, forward: 1, sprint: true) }
        firstPerson("slide_flat", setup: { place(p, float3(0, 0, 60), yaw: north) }, seconds: 3,
                    captures: [0.9, 1.05, 1.2, 1.4, 1.6, 1.8, 2.0, 2.3]) { t in
            command(north, pitch: -0.05, forward: 1, sprint: t < 1, crouch: t >= 1)
        }
        var started: Float = -1
        firstPerson("slide_downhill", setup: { place(p, float3(96, 0, -21), yaw: west); started = -1 }, seconds: 7,
                    event: { p.pos.x < 80 }, captures: [-0.2, 0.3, 0.8, 1.4, 2.0, 2.6, 3.2, 3.8]) { t in
            if started < 0 && p.pos.x < 80 { started = t }
            return command(west, pitch: -0.12, forward: 1, sprint: started < 0, crouch: started >= 0)
        }
        firstPerson("slide_jump", setup: { place(p, float3(0, 0, 60), yaw: north) }, seconds: 3,
                    captures: [0.95, 1.15, 1.3, 1.45, 1.6, 1.75, 1.9, 2.1]) { t in
            command(north, pitch: -0.05, forward: 1, sprint: t < 1, crouch: t >= 1 && t < 1.2, jump: t >= 1.2 && t < 1.25)
        }
        // The wall kick: run at the corridor's east wall, jump, and jump again on touching it.
        let kickYaw: Float = -.pi / 5
        var kicked: Float = -1
        firstPerson("wall_kick", setup: { place(p, float3(g.corridor.x1 - 2.2, 0, -18), yaw: kickYaw); kicked = -1 }, seconds: 3,
                    event: { p.motion.wallKicks > 0 }, captures: [-0.35, -0.15, -0.03, 0.05, 0.15, 0.3, 0.45, 0.65]) { t in
            let touching = !p.onGround && p.motion.wallT < dt && t > 0.4
            if touching && kicked < 0 { kicked = t }
            // After the kick the view turns to where it throws them.
            return command(kickYaw + (kicked >= 0 ? Swift.min(t - kicked, 0.35) * 4 : 0), forward: kicked < 0 ? 1 : 0,
                           sprint: t < 0.33, jump: (t >= 1 / 3 && t < 1 / 3 + dt) || (kicked >= 0 && t - kicked < dt * 1.5))
        }
        firstPerson("mantle_1_6", setup: { place(p, float3(g.wallX(1), 0, g.wallFace + 1.6), yaw: north) }, seconds: 2.5,
                    captures: [0.05, 0.2, 0.35, 0.45, 0.55, 0.65, 0.8, 1.0]) { t in
            command(north, pitch: 0.1, forward: 1, jump: t > 0.15 && t < 0.17)
        }
        firstPerson("climb_3_2", setup: { place(p, float3(g.wallX(4), 0, g.wallFace + 7), yaw: north) }, seconds: 3,
                    event: { p.pos.z - Body.halfWidth - g.wallFace < 1.5 }, captures: [-0.2, 0.1, 0.3, 0.5, 0.7, 0.85, 1.0, 1.2]) { t in
            let near = p.pos.z - Body.halfWidth - g.wallFace < 1.5
            return command(north, pitch: 0.15, forward: 1, sprint: true, jump: near && !p.motion.jumped && p.onGround)
        }
        firstPerson("zipline", setup: { place(p, float3(g.zipline.a.x, 0, 48), yaw: .pi) }, seconds: 6,
                    captures: [0.15, 0.4, 0.8, 1.5, 2.5, 3.5, 4.3, 4.6]) { t in
            command(.pi, pitch: t < 0.4 ? 0.25 : 0, jump: t < dt * 1.5 || (t > 0.32 && t < 0.35) || (t > 4.2 && t < 4.23))
        }
        firstPerson("tower_skydive", setup: { place(p, g.tower.base, yaw: north) }, seconds: 16,
                    captures: [0.3, 1.5, 3.0, 4.5, 6.0, 8.0, 10.0, 12.0]) { t in
            command(north, pitch: t < 4 ? 0.2 : t < 9 ? -0.15 : -1.1, forward: t > 4 ? 1 : 0, use: t < dt * 1.5)
        }

        // Third person: the body of a soldier doing each move, from the side.
        func thirdPerson(_ name: String, setup: () -> Void, seconds: Float, event: (() -> Bool)? = nil, captures: [Float], side: Float,
                         height: Float = 0.9, distance: Float = 4.2, cmd: (Float) -> UserCmd) {
            var files: [String] = []
            var lowest: Float = .greatestFiniteMagnitude
            var notes: [String] = []
            film(model, setup: setup, seconds: seconds, event: event, captures: captures, cmd: cmd) { i, t in
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                let target = model.pos + float3(0, height, 0)
                let dir = float3(sin(model.yaw + side), 0.18, cos(model.yaw + side))
                let eye = target + normalize(dir) * distance
                let d = normalize(target - eye)
                frame.eye = eye
                frame.yaw = atan2(-d.x, -d.z)
                frame.pitch = asin(d.y)
                frame.roll = 0
                frame.fovY = 0.8
                let path = "\(directory)/body_\(name)_\(i).png"
                render(path)
                files.append(path)
                // How far the lowest joint is above whatever is under it: below zero is through the floor.
                let g = model.anim.globals
                let root = float4x4(translation: model.pos) * float4x4(rotationY: model.yaw + .pi / 2)
                var low = Float.greatestFiniteMagnitude
                var lowJoint = 0
                for j in g.indices {
                    let w = root.transformPoint(g[j].translation)
                    let ground = game.world.groundHeight(at: w + float3(0, 0.3, 0))
                    if w.y - ground < low { low = w.y - ground; lowJoint = j }
                }
                if low < -0.04 { notes.append("(\(renderer.rig.names[lowJoint]))") }
                lowest = Swift.min(lowest, low)
                notes.append(String(format: "%@ low %.2f", "\(model.moveState)", low))
            }
            stitch(files, columns: captures.count <= 6 ? 3 : 4, to: "\(directory)/body_\(name)_strip.png")
            print("body \(name): " + notes.joined(separator: " | "))
            if lowest < -0.04 { ok = false; print(String(format: "  a joint goes %.2f m through the floor", -lowest)) }
        }
        thirdPerson("slide", setup: { place(model, float3(0, 0, 60), yaw: north) }, seconds: 3,
                    captures: [0.9, 1.05, 1.2, 1.4, 1.65, 1.9], side: -.pi / 2) { t in
            command(north, forward: 1, sprint: t < 1, crouch: t >= 1)
        }
        thirdPerson("mantle", setup: { place(model, float3(g.wallX(1), 0, g.wallFace + 1.6), yaw: north) }, seconds: 2,
                    captures: [0.2, 0.3, 0.4, 0.5, 0.6, 0.75], side: -.pi / 2 + 0.45, height: 1.3, distance: 4.4) { t in
            command(north, forward: 1, jump: t > 0.15 && t < 0.17)
        }
        thirdPerson("zipline", setup: { place(model, float3(g.zipline.a.x, 0, 48), yaw: .pi) }, seconds: 3,
                    captures: [0.5, 1.0, 1.6], side: -.pi / 2 - 0.3, height: 1.5, distance: 4.6) { t in
            command(.pi, use: t < dt * 1.5)
        }
        thirdPerson("skydive", setup: { place(model, float3(0, 300, 0), yaw: north, air: true); game.beginSkydive(model, velocity: float3(0, 0, -15)) },
                    seconds: 8, captures: [1.0, 3.0, 6.0], side: -.pi / 2 - 0.4, height: 0.9, distance: 4.4) { t in
            command(north, pitch: t < 4.5 ? -0.1 : -1.1, forward: 1)
        }
        thirdPerson("swim", setup: { place(model, float3(-20, 1.2, 72), yaw: west, air: true) }, seconds: 3,
                    captures: [1.0, 2.0], side: -.pi / 2 - 0.4, height: 1.2, distance: 4.4) { t in
            command(west, forward: t > 0.5 ? 1 : 0)
        }
        // Royale knockdowns: the death clip (to choose the moment the downed pose is held at), then down and crawling.
        if ProcessInfo.processInfo.environment["DEATH_STRIP"] != nil {
            thirdPerson("death", setup: { place(model, float3(0, 0, 60), yaw: north); model.anim.reset(); model.alive = false },
                        seconds: 2.2, captures: [0.3, 0.5, 0.65, 0.8, 0.95, 1.1, 1.3, 1.6], side: -.pi / 2, height: 0.7) { _ in command(north) }
            model.alive = true
        }
        thirdPerson("downed", setup: { place(model, float3(0, 0, 60), yaw: north); model.kit.downed = true },
                    seconds: 3, captures: [0.2, 0.6, 1.2, 1.6, 2.0, 2.4], side: -.pi / 2 - 0.5, height: 0.6) { t in
            command(north, forward: t > 1 ? 0.5 : 0, crouch: true)
        }
        thirdPerson("downed_front", setup: { place(model, float3(0, 0, 60), yaw: north); model.kit.downed = true },
                    seconds: 2, captures: [1.0, 1.5], side: 0.3, height: 0.6) { t in
            command(north, forward: t > 1 ? 0.5 : 0, crouch: true)
        }
        model.kit.downed = false
        print(ok ? "move shots: done" : "move shots: PROBLEMS")
        return ok
    }

    /// Lays PNGs out in rows into one image.
    static func stitch(_ files: [String], columns: Int, to path: String) {
        let images = files.compactMap { f -> CGImage? in
            guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: f) as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(src, 0, nil)
        }
        guard let first = images.first else { return }
        let w = first.width / 2, h = first.height / 2
        let rows = (images.count + columns - 1) / columns
        guard let ctx = CGContext(data: nil, width: w * columns, height: h * rows, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        ctx.interpolationQuality = .high
        for (i, img) in images.enumerated() {
            let c = i % columns, r = i / columns
            ctx.draw(img, in: CGRect(x: c * w, y: (rows - 1 - r) * h, width: w, height: h))
        }
        guard let out = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, out, nil)
        CGImageDestinationFinalize(dest)
    }
}
