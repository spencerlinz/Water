import Metal
import simd

/// `--view-shots <dir>`: the anti-mech suit and every mech seen through their own eyes and from over the shoulder
/// (`ControlSettings.mechThirdPerson`, `suitThirdPerson`), with a picture of each, and checks that from behind the
/// middle of the picture is still where the shot goes.
enum ViewShots {
    static func run(directory: String) -> Bool {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return false }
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
        guard let r = game.royale, let me = game.player else { return false }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000); if s.npc { s.alive = false } }
        me.brain = nil
        let dt: Float = 1 / 60
        var cmd = UserCmd()
        var failed = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            if !ok { failed += 1 }
            print("\(ok ? "PASS" : "FAIL") \(name)\(detail.isEmpty ? "" : "  (\(detail))")")
        }
        func draw() {
            presenter.buildFrame(frame, dt: dt)
            renderer.ui.begin(size: UIAudit.ui(1600, 900))
            hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw)
            if let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        func settle(_ seconds: Float) {
            var t: Float = 0
            while t < seconds - 1e-4 {
                game.update(dt: dt, playerCmd: cmd)
                cmd.scopeToggle = false
                draw()
                t += dt
            }
        }
        func snap(_ name: String) {
            draw()
            renderer.savePNG(to: "\(directory)/\(name).png")
            print("saved \(name).png")
        }
        /// How far a point is from the line through the middle of the picture, and how far behind `from` the camera is.
        func offCentre(_ p: float3) -> Float {
            let d = viewForward(yaw: frame.yaw, pitch: frame.pitch)
            let to = p - frame.eye
            return length(to - d * dot(to, d)) / Swift.max(length(to), 1)
        }
        func behind(_ from: float3) -> Float { dot(from - frame.eye, viewForward(yaw: frame.yaw, pitch: frame.pitch)) }

        // Open ground with a street in front.
        func room(_ p: float3, _ yaw: Float) -> Float {
            map.world.raycast(origin: p + float3(0, 1.5, 0), dir: viewForward(yaw: yaw, pitch: 0), maxT: 80)?.t ?? 80
        }
        var best: (spot: float3, yaw: Float, score: Float)?
        for st in r.stations.prefix(30) {
            for k in 0..<12 {
                let a = Float(k) * .pi / 6
                let at = st.pos + float3(cos(a), 0, sin(a)) * 14
                let spot = float3(at.x, map.world.groundHeight(at: at + float3(0, 3, 0), radius: 0.3), at.z)
                guard abs(spot.y - st.pos.y) < 0.5, !map.world.overlaps(AABB(min: spot + float3(-6, 0.4, -6), max: spot + float3(6, 14, 6))) else { continue }
                for j in 0..<16 {
                    let yaw = Float(j) * .pi / 8
                    let score = room(spot, yaw) + Swift.min(room(spot, yaw + .pi), 30)
                    if best == nil || score > best!.score { best = (spot, yaw, score) }
                }
            }
        }
        guard let stage = best else { print("no open spot"); return false }
        func put() {
            me.pos = stage.spot
            me.vel = .zero
            me.onGround = true
            me.motion = Motion()
            me.alive = true
        }

        // The anti-mech suit, with each thing it holds.
        put()
        me.kit.suit = true
        cmd = UserCmd(yaw: stage.yaw, pitch: -0.05)
        for (name, kind) in [("rifle", WeaponKind.rifle), ("pistol", .heavyPistol)] {
            me.give(kind)
            for third in [false, true] {
                presenter.suitThirdPerson = third
                settle(1.2)
                snap("suit_\(name)_\(third ? "third" : "first")")
                let back = behind(me.viewEye)
                check("suit, \(name), \(third ? "over the shoulder" : "own eyes"): the camera \(third ? "is behind them" : "is at their eyes")",
                      third ? back > 1 : abs(back) < 0.8, String(format: "%.2f m back", back))
                if third {
                    let aim = presenter.suitAimPoint(me, dt: 0)
                    check("suit, \(name): the middle of the picture is what they aim at", offCentre(aim) < 0.01, String(format: "%.4f", offCentre(aim)))
                }
            }
        }
        presenter.suitThirdPerson = true
        var sights = cmd
        sights.scopeToggle = true
        me.give(.rifle)
        settle(1.2)
        game.update(dt: dt, playerCmd: sights)
        settle(0.7)
        snap("suit_rifle_sights")
        check("suit: down the sights it is their own eyes", abs(behind(me.viewEye)) < 0.8, String(format: "%.2f m back", behind(me.viewEye)))
        game.update(dt: dt, playerCmd: sights)
        settle(0.5)
        me.kit.suit = false
        me.give(.rifle)

        // Every mech.
        for kind in Mech.Kind.allCases {
            put()
            cmd = UserCmd(yaw: stage.yaw, pitch: -0.08)
            let m = Mech(id: 100 + Int(kind.rawValue), owner: me.id, squad: me.squad, at: stage.spot, yaw: stage.yaw, kind: kind)
            m.dropT = 0
            game.mechs.append(m)
            game.boardMech(me, m)
            var waited: Float = 0
            while Game.boarding(m) && waited < 20 { settle(0.5); waited += 0.5 }
            for third in [false, true] {
                presenter.mechThirdPerson = third
                cmd.shoulderView = third
                settle(1.5)
                snap("mech_\(kind)_\(third ? "third" : "first")")
                let v = Mech.view(of: m, yaw: m.yaw, pitch: m.pitch)
                let back = behind(v.pivot)
                check("\(kind), \(third ? "over the shoulder" : "from the seat"): the camera \(third ? "is behind it" : "is in the seat")",
                      third ? back > 4 : abs(back) < 4, String(format: "%.2f m back", back))
                // (The seat's own view is as it was: its eye sits a little off the line its guns aim down.)
                let aim = game.mechAim(m)
                if third {
                    // Out from over the middle of the picture: looking past its shoulder, not through its back.
                    let d = viewForward(yaw: frame.yaw, pitch: 0)
                    let to = Mech.viewRoot(of: m) - frame.eye
                    let aside = dot(to, float3(-d.z, 0, d.x))
                    check("\(kind): it stands left of the crosshair", m.isAnvil || aside < -1.5, String(format: "%.1f m", aside))
                }
                if third { check("\(kind), \(third ? "over the shoulder" : "from the seat"): the middle of the picture is where its guns aim",
                      offCentre(aim) < 0.02, String(format: "%.4f, %.0f m off", offCentre(aim), length(aim - v.pivot))) }
            }
            // Out, and it out of the way of the next.
            me.mechID = nil
            me.kit.aboard = false
            m.pilot = nil
            game.mechs.removeAll { $0 === m }
            settle(0.5)
        }
        print(failed == 0 ? "view shots: all passed" : "view shots: \(failed) failed")
        return failed == 0
    }
}
