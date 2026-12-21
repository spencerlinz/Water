import Foundation
import Metal
import simd

/// `--anvil-cockpit-shots <dir>`: climbing into the ANVIL (`MechBoardingAnvil.swift`), rendered with no window, as
/// `--cockpit-shots` does the first mech. The same boarding twice: once through the pilot's eyes (walking up, gripped by
/// the grab off its right fist, lifted to the dome as its canopy swings up and back, stepping in, the canopy coming down,
/// looking out), once from outside, in front of it and to its right. Then the seat's view, left and right and up, and
/// every mark of its upgrades shut and open, close on the cab. Prints how near the grab comes to where it is meant to be.
enum AnvilCockpitShots {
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
        guard let r = game.royale, let me = game.player, let ws = renderer.worldStream else { return }
        let world = map.world
        let waitStart = Date()
        while world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        for s in game.soldiers where s.npc { s.alive = false }
        me.brain = nil
        let args = ProcessInfo.processInfo.arguments
        let only = args.contains("--marks-only"), noEye = args.contains("--out-only"), noMarks = args.contains("--no-marks"), numbers = args.contains("--numbers")
        let W = 1600, H = 900
        var shot = 0
        func render() {
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            if presenter.directedCamera == nil { hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw) }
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
        func snap(_ name: String) {
            render()
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        // On open ground by a station: the ANVIL kneeling empty, the player in front of it, looking at it.
        let at = r.stations.first.map { $0.pos + float3(30, 0, 0) } ?? me.pos
        let m = Mech(id: 97, owner: me.id, squad: me.squad, at: at, yaw: 0, kind: .anvil)
        m.dropT = 0
        m.features = .all
        m.health = m.spec.maxHealth
        m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        game.mechs.append(m)
        let k = Mech.size
        var u0: Float = 0
        func board(_ outside: Bool, near: Bool = false, stops: [Float]) {
            me.mechID = nil
            m.pilot = nil
            m.embarkT = 0
            m.yaw = 0
            m.legYaw = 0
            m.states.kneel = 1
            let start = m.pos + float3(4, 0, -14)
            me.pos = float3(start.x, world.groundHeight(at: start + float3(0, 40, 0), radius: 0.2), start.z)
            me.vel = .zero
            me.onGround = true
            let look = m.pos + float3(0, 7, 0) - me.viewEye
            me.yaw = atan2(-look.x, -look.z)
            me.pitch = asin(normalize(look).y)
            presenter.lastFootEye = me.viewEye
            presenter.boardFrom = nil
            var t = 0
            while t < 40 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch)); render(); t += 1 }
            settle()
            game.boardMech(me, m)
            var next = 0
            while m.embarkT < 1 || next < stops.count {
                // Looking at the hull as it comes, then up at the dome, then out ahead.
                let u = m.embarkT
                let p = game.pose(of: m)
                let cab = p.torso.transformPoint(float3(0, 1.3, -0.4) * k)
                let eye = frame.eye
                var level = p.torso.translation - eye
                level.y = 0
                let toward = u < 0.28 ? p.fore[0].transformPoint(float3(0, 0, -0.9) * k)
                    : u < 0.58 ? eye + normalize(level) + float3(0, 0.25, 0)
                    : u < 0.6 ? cab : eye + float3(-sin(m.yaw), -0.05, -cos(m.yaw))
                let d = normalize(toward - eye)
                let yaw = atan2(-d.x, -d.z), pitch = asin(simd_clamp(d.y, -1, 1))
                if outside {
                    // In front of it and out to its left, away from the arm that lifts: the pilot, the grab and the
                    // dome all in view, side on, the whole way.
                    var fwd = p.torso.transformDir(float3(0, 0, -1))
                    fwd.y = 0
                    fwd = normalize(fwd)
                    let right = float3(-fwd.z, 0, fwd.x)
                    presenter.directedCamera = DirectedCamera(eye: m.pos + fwd * 25 - right * 13 + float3(0, 6, 0),
                                                              target: m.pos + fwd * 5 + right * 1.5 + float3(0, 5, 0), fov: 50)
                    // Or close, from in front and to its left, on the one it holds.
                    if near {
                        let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
                        let on = (b.feet ?? p.torso.transformPoint(m.spec.cockpit)) + float3(0, 1, 0)
                        let c = DirectedCamera(eye: cab + fwd * 10 - right * 6 + float3(0, 0.5, 0), target: on, fov: 45)
                        presenter.directedCamera = c
                        // Where its feet, chest and the grab's wrist should be in the picture (to check the drawn body against).
                        if next < stops.count, m.embarkT + 0.0045 >= stops[next], let feet = b.feet, let hand = b.hand {
                            let d = normalize(c.target - c.eye), r = normalize(cross(d, float3(0, 1, 0))), v = cross(r, d)
                            let t = tan(c.fov * .pi / 360)
                            func px(_ q: float3) -> String {
                                let w = q - c.eye
                                return String(format: "(%.0f, %.0f)", Float(W) / 2 + dot(w, r) / dot(w, d) / t * Float(H) / 2, Float(H) / 2 - dot(w, v) / dot(w, d) / t * Float(H) / 2)
                            }
                            print("near u \(stops[next]): feet \(px(feet)), chest \(px(feet + float3(0, Mech.chestHeight, 0))), head \(px(feet + float3(0, 1.75, 0))), wrist \(px(hand.translation)), soldier at \(px(me.pos))")
                        }
                    }
                }
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch))
                if next < stops.count, m.embarkT >= stops[next] || (m.embarkT >= 1 && u0 >= 1) {
                    snap((near ? "near_" : outside ? "out_" : "eye_") + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
                u0 = m.embarkT
                if m.embarkT >= 1 && next < stops.count && stops[next] >= 1 { u0 = 1 }
            }
            presenter.directedCamera = nil
        }
        // Climbing out from the seat (Use there): the way in played backward, through their eyes or from outside, as it
        // runs down past `stops`; then once more where it left them, looking back at it.
        func leave(_ outside: Bool, stops: [Float]) {
            game.startLeaving(me, m)
            var next = 0
            while m.pilot == me.id {
                let u = m.embarkT
                let p = game.pose(of: m)
                let eye = frame.eye
                var level = p.torso.translation - eye
                level.y = 0
                let toward = u > 0.6 ? eye + float3(-sin(m.yaw), -0.15, -cos(m.yaw))
                    : u > 0.28 ? eye + normalize(level) + float3(0, 0.1, 0) : p.torso.transformPoint(float3(0, 0.6, 0) * k)
                let d = normalize(toward - eye)
                let yaw = atan2(-d.x, -d.z), pitch = asin(simd_clamp(d.y, -1, 1))
                if outside {
                    var fwd = p.torso.transformDir(float3(0, 0, -1))
                    fwd.y = 0
                    fwd = normalize(fwd)
                    let right = float3(-fwd.z, 0, fwd.x)
                    presenter.directedCamera = DirectedCamera(eye: m.pos + fwd * 25 - right * 13 + float3(0, 6, 0),
                                                              target: m.pos + fwd * 5 + right * 1.5 + float3(0, 5, 0), fov: 50)
                }
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch))
                if next < stops.count, m.embarkT <= stops[next] {
                    snap((outside ? "leave_out_" : "leave_eye_") + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
            }
            let look = m.pos + float3(0, 7, 0) - me.viewEye
            me.yaw = atan2(-look.x, -look.z)
            me.pitch = asin(normalize(look).y)
            for _ in 0..<30 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch)); render() }
            snap(outside ? "leave_out_done" : "leave_eye_done")
            presenter.directedCamera = nil
            print(String(format: "out: standing %.1f m from it, %.1f m ahead of it", length(float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z)),
                         dot(float2(me.pos.x - m.pos.x, me.pos.z - m.pos.z), float2(-sin(m.yaw), -cos(m.yaw)))))
        }
        let leaveStops: [Float] = [0.9, 0.8, 0.72, 0.66, 0.62, 0.58, 0.5, 0.4, 0.28, 0.2, 0.14, 0.06]
        if args.contains("--leave-only") {
            board(false, stops: [1.0])
            play(me, game, render, seconds: 0.5)
            leave(false, stops: leaveStops)
            board(true, stops: [1.0])
            play(me, game, render, seconds: 0.5)
            leave(true, stops: leaveStops)
            return
        }
        // Where the grab comes down and goes up, against where it's meant to be.
        m.pilot = me.id
        m.states.kneel = 1
        for u: Float in [0.2, 0.25, 0.4, 0.56, 0.6] {
            m.embarkT = u
            let p = game.pose(of: m)
            let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
            let shoulder = p.torso.transformPoint(m.spec.shoulder)
            let ground = world.groundHeight(at: (b.feet ?? m.pos) + float3(0, 4, 0), radius: 0.3)
            let held = p.torso.transformPoint(Mech.anvilHeld * k)
            let pin = p.fore[0].transformPoint(Mech.anvilGrabPin * k)
            print(String(format: "u %.2f: shoulder %.2f m up, feet %.2f m off the ground, feet %.2f m from where they're set down, link %.2f m, sill %.2f m up, canopy %.0f°",
                         u, shoulder.y - m.pos.y, (b.feet?.y ?? 0) - ground, length((b.feet ?? .zero) - held),
                         length(pin - (b.hand?.translation ?? .zero)), p.torso.transformPoint(float3(0, 1.12, -0.81) * k).y - m.pos.y,
                         Game.anvilCanopyAngle(m) * 180 / .pi))
        }
        // The pilot's body (feet to head, in the fist's and the hull's frames, in parts' units) through the lift, against
        // the fist's block (a hexagon 0.4 across its corners, from 0.6 to 1.22 along) and the forearm (0.25 round).
        for i in 0...34 {
            let u = 0.12 + Float(i) * 0.02
            m.embarkT = u
            let p = game.pose(of: m)
            let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
            let feet = b.feet ?? (b.eye ?? p.torso.transformPoint(m.spec.cockpit)) - float3(0, 1.6, 0)
            var worst: Float = 9, at: Float = 0
            for h in stride(from: Float(0.1), through: 1.8, by: 0.1) {
                let q = p.fore[0].inverse.transformPoint(feet + float3(0, h, 0)) / k
                let r = (q.x * q.x + q.y * q.y).squareRoot()
                let depth: Float = q.z < -0.6 && q.z > -1.25 ? r - 0.4 : (q.z <= -0.1 && q.z >= -0.6 ? r - 0.25 : 9)
                if depth < worst { worst = depth; at = h }
            }
            let tf = p.torso.inverse.transformPoint(feet) / k, te = p.torso.inverse.transformPoint(feet + float3(0, 1.6, 0)) / k
            print(String(format: "u %.2f: body to fist %.2f (at %.1f m up), feet in hull (%.2f %.2f %.2f), eye (%.2f %.2f %.2f)",
                         u, worst * k, at, tf.x, tf.y, tf.z, te.x, te.y, te.z))
        }
        m.pilot = nil
        m.embarkT = 0
        if numbers { return }
        let stops: [Float] = [0.02, 0.12, 0.21, 0.26, 0.34, 0.42, 0.5, 0.56, 0.62, 0.68, 0.74, 0.8, 0.9, 1.0]
        if !only && !noEye && !args.contains("--near-only") {
            board(false, stops: stops)
            play(me, game, render, seconds: 1)
            snap("eye_seated")
            // Left, right and up from the seat, and down at the dash.
            for (name, dy, dp): (String, Float, Float) in [("left", 1.2, 0), ("right", -1.2, 0), ("up", 0, 0.9), ("down", 0, -0.6)] {
                let yaw0 = me.yaw, pitch0 = me.pitch
                me.yaw = yaw0 + dy
                me.pitch = pitch0 + dp
                for _ in 0..<20 { game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch)); render() }
                snap("eye_seated_\(name)")
                me.yaw = yaw0
                me.pitch = pitch0
            }
        }
        let nearOnly = args.contains("--near-only")
        if !only {
            if !nearOnly { board(true, stops: stops) }
            board(true, near: true, stops: [0.2, 0.3, 0.4, 0.48, 0.56, 0.6, 0.64, 0.68, 0.72])
        }
        if noMarks || nearOnly { return }
        // Every mark of its upgrades (the last on the tide), close on the cab: shut, from in front and to its left (away
        // from the arm that lifts); the canopy up with its pilot held at the sill, from there, from its right (the arm,
        // the grab and the canopy's swing side on) and from its left; and from its right as it lifts them. For
        // anything an upgrade hangs on it running into the canopy, its hinge, the grab or the pilot.
        for mark in 0...4 {
            let l = Mech.Loadout.every(.anvil, at: Swift.min(mark, Mech.topMark))
            m.features = l.features
            m.marks = l.marks
            m.tide = mark == 4
            m.states.kneel = 1
            for (name, u): (String, Float) in [("shut", 1), ("open", 0.58), ("right", 0.58), ("left", 0.58), ("lifting", 0.44)] {
                if u < 1 { m.pilot = me.id; me.mechID = m.id } else { m.pilot = nil; me.mechID = nil; me.pos = m.pos + float3(60, 0, 60) }
                m.embarkT = u
                // Their body where the boarding has it (it is drawn from there, and culled by where they are).
                if u < 1, let feet = game.boardingState(m, game.pose(of: m, boarding: false)).boarding.feet { me.pos = feet }
                let p = game.pose(of: m)
                var fwd = p.torso.transformDir(float3(0, 0, -1))
                fwd.y = 0
                fwd = normalize(fwd)
                let right = float3(-fwd.z, 0, fwd.x)
                let cab = p.torso.transformPoint(float3(0, 1.3, -0.3) * k)
                let up = float3(0, 1, 0)
                let eye: float3
                switch name {
                case "right", "lifting": eye = cab + right * 13 + fwd * 4 + up * 1.5
                case "left": eye = cab - right * 8 + fwd * 5 + up * 1
                case "open": eye = cab + fwd * 9 - right * 3 + up * 0.5
                default: eye = cab + fwd * 13 - right * 8 + up * 2.5
                }
                presenter.directedCamera = DirectedCamera(eye: eye, target: name == "lifting" ? cab + fwd * 3 - up * 1.5 : cab + fwd * 1, fov: 50)
                settle()
                snap("mk\(mark)_\(name)")
            }
            // From the seat, ahead and looking up: nothing it has on covers the view.
            m.pilot = me.id
            me.mechID = m.id
            m.embarkT = 1
            presenter.directedCamera = nil
            for (name, pitch): (String, Float) in [("seat", 0), ("seat_up", 0.55)] {
                me.yaw = m.yaw
                me.pitch = pitch
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                settle()
                snap("mk\(mark)_\(name)")
            }
        }
        presenter.directedCamera = nil
    }

    private static func play(_ me: Soldier, _ game: Game, _ render: () -> Void, seconds: Float) {
        var t: Float = 0
        while t < seconds {
            game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
            render()
            t += 1 / 60
        }
    }
}
