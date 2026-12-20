import Foundation
import Metal
import simd

/// `--phasm-cockpit-shots <dir>`: climbing into PHASM (`MechBoardingPhasm.swift`), rendered with no window, as
/// `--cockpit-shots` does the first mech's: the same boarding through the pilot's eyes and from outside; the view from
/// the cab ahead, down its sights, cloaked and low on its limbs; and every mark of its upgrades, the hatch shut and
/// open, from outside and from the cab; and climbing out again (Use in the seat), from outside and through their eyes.
/// Prints how near its claw comes to its pilot's chest, and its rams' lengths.
enum PhasmCockpitShots {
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
        // On open ground by a station, no car near (it would be stepped on and burn): PHASM kneeling empty, the player in
        // front of it.
        let station = r.stations.first?.pos ?? me.pos
        var at = station + float3(30, 0, 0)
        search: for dx: Float in [30, 40, 22, 50, 60] {
            for dz: Float in [0, 15, -15, 30, -30] {
                let p = station + float3(dx, 0, dz)
                var cars = 0
                map.city?.cars.near(p, radius: 18) { _ in cars += 1 }
                if cars == 0 { at = p; break search }
            }
        }
        print("PHASM set down \(at - station) from the station")
        let m = Mech(id: 97, owner: me.id, squad: me.squad, at: at, yaw: 0, kind: .phasm)
        m.dropT = 0
        // (All but its cloak: kneeling still, it would fade out of the pictures.)
        m.features = Mech.Features.all.subtracting(.cloak)
        m.health = m.spec.maxHealth
        m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        game.mechs.append(m)
        let k = Mech.size

        // The claw against the pilot's chest, its arm's reach, the hatch's rams.
        m.pilot = me.id
        m.states.kneel = 1
        for u: Float in [0.12, 0.2, 0.25, 0.35, 0.45, 0.52, 0.58, 0.62] {
            m.embarkT = u
            let p = game.pose(of: m)
            let b = game.boardingState(m, game.pose(of: m, boarding: false)).boarding
            guard let ph = p.phasm else { continue }
            let grip = ph.fore[1].transformPoint(Mech.phasmClawGrip * k)
            let chest = (b.eye ?? .zero) - float3(0, Body.standEye - Mech.chestHeight, 0)
            let ground = world.groundHeight(at: (b.feet ?? m.pos) + float3(0, 4, 0), radius: 0.3)
            let arm = length(ph.wrist[1] - ph.shoulder[1]) / (Mech.phasmUpperArm + Mech.phasmForearm)
            let gun = length(ph.gun.transformPoint(m.phasmOnGun(Mech.phasmMuzzle)) - chest)
            print(String(format: "u %.2f: claw grip %.2f m from the chest, arm %.0f%% out, feet %.2f m off the ground, muzzle %.1f m from them, hatch %.0f°",
                         u, length(grip - chest), arm * 100, (b.feet?.y ?? ground) - ground, gun, b.canopy * 180 / .pi))
        }
        if let look = presenter.phasmLook, let base = look.parts["torso"]?.points["ramR"], let horn = look.parts["hatch"]?.points["hornR"] {
            for a: Float in [0, Mech.phasmHatchOpen] {
                let h = float4x4(translation: Mech.phasmHatchHinge) * float4x4(rotationX: -a)
                print(String(format: "hatch %.0f°: its ram %.3f parts long (sleeve 0.085 and rod 0.105 together)", a * 180 / .pi,
                             length(h.transformPoint(horn) - base)))
            }
        }
        m.pilot = nil
        m.embarkT = 0

        var u0: Float = 0
        func board(_ outside: Bool, stops: [Float]) {
            me.mechID = nil
            m.pilot = nil
            m.embarkT = 0
            m.yaw = 0
            m.legYaw = 0
            m.states.kneel = 1
            let start = m.pos + float3(4, 0, -12)
            me.pos = float3(start.x, world.groundHeight(at: start + float3(0, 40, 0), radius: 0.2), start.z)
            me.vel = .zero
            me.onGround = true
            let look = m.pos + float3(0, 5, 0) - me.viewEye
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
                // Looking at it as it reaches for them, up at the claw, then out ahead.
                let u = m.embarkT
                let p = game.pose(of: m)
                let eye = frame.eye
                let toward = u < 0.2 ? p.torso.transformPoint(float3(0, 0.6, -0.3) * k)
                    : u < 0.5 ? (p.phasm?.fore[1].transformPoint(float3(0, -0.4, 0) * k) ?? eye) : eye + float3(-sin(m.yaw), -0.08, -cos(m.yaw))
                let d = normalize(toward - eye)
                let yaw = atan2(-d.x, -d.z), pitch = asin(simd_clamp(d.y, -1, 1))
                if outside {
                    // In front of it and out to its right: the claw, the pilot and the hatch all in view.
                    let f = float3(-sin(m.legYaw), 0, -cos(m.legYaw)), rt = float3(cos(m.legYaw), 0, -sin(m.legYaw))
                    let chest = p.torso.transformPoint(float3(0, 0.45, -0.1) * k)
                    presenter.directedCamera = DirectedCamera(eye: chest + f * 8.5 + rt * 6 + float3(0, 0.3, 0),
                                                              target: chest + f * 1.5 - float3(0, 1.6, 0), fov: 58)
                }
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: yaw, pitch: pitch))
                if next < stops.count, m.embarkT >= stops[next] || (m.embarkT >= 1 && u0 >= 1) {
                    snap((outside ? "out_" : "eye_") + String(format: "%03d", Int(stops[next] * 100)))
                    // And close on its chest from its left, the hatch and the claw side on.
                    if outside, [0.26, 0.34, 0.42, 0.5, 0.56, 0.6, 0.65, 0.8].contains(stops[next]) {
                        let keep = presenter.directedCamera
                        let f = float3(-sin(m.legYaw), 0, -cos(m.legYaw)), rt = float3(cos(m.legYaw), 0, -sin(m.legYaw))
                        let chest = p.torso.transformPoint(float3(0, 0.5, -0.1) * k)
                        presenter.directedCamera = DirectedCamera(eye: chest + f * 5 - rt * 7 + float3(0, 1, 0), target: chest + f * 1.2, fov: 50)
                        snap("side_" + String(format: "%03d", Int(stops[next] * 100)))
                        presenter.directedCamera = keep
                    }
                    next += 1
                } else {
                    render()
                }
                u0 = m.embarkT
                if m.embarkT >= 1 && next < stops.count && stops[next] >= 1 { u0 = 1 }
            }
            presenter.directedCamera = nil
        }
        /// Climbing out from the seat (Use): the way in played backward, through the pilot's eyes or from outside, a
        /// frame at each of `stops` as `embarkT` comes down past it; then standing out in front of it.
        func leave(_ outside: Bool, stops: [Float]) {
            if m.pilot != me.id || m.embarkT < 1 { board(false, stops: [1.0]) }
            play(me, game, render, seconds: 0.5)
            var use = UserCmd(yaw: me.yaw, pitch: me.pitch)
            use.use = true
            game.update(dt: 1 / 60, playerCmd: use)
            var next = 0, frames = 0
            while (m.leaving || me.mechID != nil) && frames < 900 {
                frames += 1
                let p = game.pose(of: m)
                if outside {
                    // In front of it and out to its left (the way they walk off), its hull's way, not its legs'.
                    var f = p.torso.transformDir(float3(0, 0, -1))
                    f.y = 0
                    f = normalize(f)
                    let lt = normalize(cross(float3(0, 1, 0), f))
                    let chest = p.torso.transformPoint(float3(0, 0.45, -0.1) * k)
                    presenter.directedCamera = DirectedCamera(eye: chest + f * 8 + lt * 6 + float3(0, 0.5, 0),
                                                              target: chest + f * 2 - float3(0, 2.2, 0), fov: 55)
                }
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                if next < stops.count, m.embarkT <= stops[next] {
                    snap((outside ? "leave_out_" : "leave_eye_") + String(format: "%03d", Int(stops[next] * 100)))
                    next += 1
                } else {
                    render()
                }
            }
            play(me, game, render, seconds: 0.6)
            snap(outside ? "leave_out_done" : "leave_eye_done")
            presenter.directedCamera = nil
        }
        // (`PHASM_SHOTS`: only some of them: eye, views, out, leave, marks.)
        let only = ProcessInfo.processInfo.environment["PHASM_SHOTS"].map { Set($0.split(separator: ",").map(String.init)) }
        func wanted(_ s: String) -> Bool { only?.contains(s) ?? true }
        let stops: [Float] = [0.02, 0.14, 0.21, 0.26, 0.34, 0.42, 0.5, 0.56, 0.6, 0.65, 0.72, 0.8, 0.9, 1.0]
        // Down the sights; cloaked; low on its limbs (its head's eyes).
        func hold(_ name: String, _ set: () -> Void) {
            for _ in 0..<30 { set(); game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch)); set(); render() }
            set()
            snap(name)
        }
        if wanted("eye") || wanted("views") {
            board(false, stops: wanted("eye") ? stops : [1.0])
            play(me, game, render, seconds: 1)
            snap("eye_seated")
        }
        if wanted("views") {
            // Looking down at the desk and the consoles, and up at the release handle, as far as the game lets them.
            let level = me.pitch
            hold("eye_down") { me.pitch = -0.95 }
            hold("eye_up") { me.pitch = 0.75 }
            me.pitch = level
            hold("eye_sights") { m.phasm.ads = 1; m.phasm.aiming = true }
            m.phasm.ads = 0
            m.phasm.aiming = false
            m.features.insert(.cloak)
            hold("eye_cloaked") { m.phasm.cloak = 1 }
            m.phasm.cloak = 0
            m.features.remove(.cloak)
            hold("eye_low") { m.phasm.low = 1 }
            m.phasm.low = 0
            play(me, game, render, seconds: 0.5)
        }
        if wanted("out") { board(true, stops: stops) }
        if wanted("leave") {
            let back: [Float] = [0.9, 0.7, 0.6, 0.5, 0.4, 0.3, 0.22, 0.16, 0.1, 0.04]
            leave(true, stops: back)
            leave(false, stops: back)
        }
        // Every mark of its upgrades (the last on the tide): shut, and the hatch open with the claw lifting, from out in
        // front; and from the cab, looking ahead. For anything an upgrade hangs on it running into the hatch, its rams or
        // the claw, or into the view.
        for mark in 0...4 where wanted("marks") {
            let l = Mech.Loadout.every(.phasm, at: Swift.min(mark, Mech.topMark))
            m.features = l.features
            m.marks = l.marks
            m.tide = mark == 4
            m.states.kneel = 1
            m.phasm.cloak = 0
            m.phasm.stillT = 0
            m.yaw = 0
            m.legYaw = 0
            for (name, u): (String, Float) in [("shut", 1), ("open", 0.47)] {
                if u < 1 { m.pilot = me.id; me.mechID = m.id } else { m.pilot = nil; me.mechID = nil }
                m.embarkT = u
                // From in front and a little to its left, a little above its chest (the gun is on its right).
                let pose = game.pose(of: m)
                let chest = pose.torso.transformPoint(float3(0, 0.55, -0.1) * k)
                var f = pose.torso.transformDir(float3(0, 0, -1))
                f.y = 0
                f = normalize(f)
                let lt = normalize(cross(float3(0, 1, 0), f))
                presenter.directedCamera = DirectedCamera(eye: chest + f * 9 + lt * 3 + float3(0, 1.2, 0), target: chest, fov: 42)
                settle()
                snap("mk\(mark)_\(name)")
            }
            presenter.directedCamera = nil
            m.pilot = me.id
            me.mechID = m.id
            m.embarkT = 1
            me.yaw = m.yaw
            me.pitch = -0.05
            settle()
            snap("mk\(mark)_cab")
        }
        m.pilot = nil
        me.mechID = nil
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
