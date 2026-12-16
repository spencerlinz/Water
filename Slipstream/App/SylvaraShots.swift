import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// `--sylvara-shots <dir>`: SYLVARA (`MechSylvara.swift`) on Big Austin, rendered with no window: the station's rows;
/// landed; beside the first mech for scale; from the front, three quarters, behind and close; the pilot's view, and
/// through the scope; walking (a strip over a stride); lifting off and flying, wings spread, from the side and below;
/// charging, the laser on someone with its ring round them, from the side, from the cockpit and through the eyes of the
/// one it's on; and the shot landing.
enum SylvaraShots {
    struct Camera {
        var eye: float3
        var at: float3
        var fov: Float = 55
    }

    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let stripDir = "\(directory)/strip"
        try? FileManager.default.createDirectory(atPath: stripDir, withIntermediateDirectories: true)
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, players: 30, seed: 5)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let center = BuyCenter(game: game, hud: hud, presenter: presenter, renderer: renderer)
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
        let W = 1600, H = 900
        var shot = 0
        var camera: Camera?
        var showShop = false
        func render() {
            presenter.directedCamera = camera.map { DirectedCamera(eye: $0.eye, target: $0.at, fov: $0.fov) }
            presenter.buildFrame(frame, dt: 1 / 60)
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            if camera == nil {
                hud.showBuy = showShop
                hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw)
                if showShop {
                    center.sync(open: true, dt: 1 / 60)
                    center.draw(renderer.ui)
                }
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
        func play(_ seconds: Float, cmd: UserCmd? = nil, follow: (() -> Camera)? = nil) {
            var t: Float = 0
            while t < seconds {
                game.update(dt: 1 / 60, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
                if let f = follow { camera = f() }
                render()
                t += 1 / 60
            }
        }
        @discardableResult
        func snap(_ name: String, into folder: String? = nil) -> String {
            render()
            let path: String
            if let folder {
                path = "\(folder)/\(name).png"
            } else {
                shot += 1
                path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            }
            renderer.savePNG(to: path)
            print("saved \(path)")
            return path
        }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
        }
        func sees(_ a: float3, _ b: float3) -> Bool { world.lineOfSight(a, b) && world.foliage.cover(a, b) < 0.08 }
        func strip(_ paths: [String], columns: Int, name: String) {
            let tw = W / 4, th = H / 4, gap = 4
            let rows = (paths.count + columns - 1) / columns
            let cw = columns * tw + (columns + 1) * gap, ch = rows * th + (rows + 1) * gap
            guard let ctx = CGContext(data: nil, width: cw, height: ch, bitsPerComponent: 8, bytesPerRow: cw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            ctx.setFillColor(CGColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: cw, height: ch))
            ctx.interpolationQuality = .high
            for (k, p) in paths.enumerated() {
                guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { continue }
                let col = k % columns, row = k / columns
                ctx.draw(img, in: CGRect(x: gap + col * (tw + gap), y: ch - (row + 1) * (th + gap), width: tw, height: th))
            }
            shot += 1
            let out = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            guard let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
            print("saved \(out)")
        }

        // MARK: the station, and buying one

        let station = r.stations.max { a, b in
            func room(_ st: BuyStation) -> Float {
                let d = float3(sin(st.yaw), 0, cos(st.yaw))
                return [Float(2), 10].map { h in world.raycast(origin: st.pos + float3(0, h, 0) + d * 2, dir: d, maxT: 70)?.t ?? 70 }.min()!
            }
            return room(a) < room(b)
        }!
        let face = float3(sin(station.yaw), 0, cos(station.yaw))
        put(me, station.pos + face * 1.5)
        me.yaw = atan2(face.x, face.z)
        me.pitch = -0.05
        me.money = 60000
        camera = nil
        showShop = true
        settle()
        snap("shop")
        showShop = false
        center.sync(open: false, dt: 1 / 60)
        guard game.royaleBuy(RoyaleShopItem.sylvara.rawValue, me), let m = game.mechs.first(where: { $0.isSylvara }) else { print("no SYLVARA"); return }
        let ways = (0..<16).map { Float($0) * .pi / 8 }
        func room(_ from: float3, _ yaw: Float) -> Float {
            let d = viewForward(yaw: yaw, pitch: 0)
            return [Float(3), 8, 14].map { h in world.raycast(origin: from + float3(0, h, 0), dir: d, maxT: 140)?.t ?? 140 }.min()!
        }
        let open = ways.max { room(m.pos, $0) < room(m.pos, $1) }!
        let dir = viewForward(yaw: open, pitch: 0)
        let across = float3(cos(open), 0, -sin(open))
        print(String(format: "the street: %.0f m clear", room(m.pos, open)))
        let streetStart = m.pos
        put(me, station.pos + face * 1.5 - normalize(float3(m.pos.x - station.pos.x, 0, m.pos.z - station.pos.z)) * 14)
        play(Mech.dropTime + 0.6)
        camera = nil
        put(me, station.pos + face * 1.5)
        me.yaw = atan2(face.x, face.z)
        showShop = true
        settle()
        snap("shop_with_sylvara_standing")
        showShop = false
        center.sync(open: false, dt: 1 / 60)

        // MARK: standing, beside the first mech

        func stand(_ q: float3, _ mech: Mech) {
            mech.pos = float3(q.x, game.mechGround(q + float3(0, 3, 0)), q.z)
            mech.vel = .zero
            mech.yaw = open
            mech.legYaw = open
            mech.stride = 0
        }
        let lineup = streetStart + dir * 30
        stand(lineup, m)
        var besideAt = lineup + across * 16
        for k in 0..<10 {
            let side: Float = k % 2 == 0 ? 1 : -1
            let q = lineup + across * side * (15 + Float(k / 2) * 2)
            let g = game.mechGround(q + float3(0, 3, 0))
            if abs(g - m.pos.y) < 1.5 && !game.mechBlocked(float3(q.x, g, q.z)) { besideAt = float3(q.x, g, q.z); break }
        }
        let first = Mech(id: 99, owner: me.id, squad: me.squad, at: besideAt, yaw: open)
        first.dropT = 0
        first.features = .all
        game.mechs.append(first)
        game.effects.clear()
        let mid = (m.pos + first.pos) * 0.5
        put(me, streetStart - dir * 20)
        func view(of target: float3, _ angles: [Float], distance: Float, height: Float, fov: Float = 55, look: Float = 5.2, whole: [float3]? = nil) -> Camera {
            let marks = (whole ?? [target]).flatMap { [$0 + float3(0, 1.5, 0), $0 + float3(0, 5, 0), $0 + float3(0, 9.5, 0)] }
            for k in [Float(1), 0.8, 1.2, 0.65] {
                for a in angles {
                    let d = dir * cos(a) + across * sin(a)
                    let eye = target + d * distance * k + float3(0, height, 0)
                    let free = !world.overlaps(AABB(min: eye - float3(0.6, 0.6, 0.6), max: eye + float3(0.6, 0.6, 0.6)))
                    if free && marks.allSatisfy({ sees(eye, $0) }) { return Camera(eye: eye, at: target + float3(0, look, 0), fov: fov) }
                }
            }
            let a = angles[0]
            return Camera(eye: target + (dir * cos(a) + across * sin(a)) * distance + float3(0, height, 0), at: target + float3(0, look, 0), fov: fov)
        }
        camera = view(of: mid, [0, 0.12, -0.12, 0.25, -0.25], distance: 50, height: 6, look: 7, whole: [m.pos, first.pos])
        settle()
        snap("beside_the_first_mech")
        game.mechs.removeAll { $0 === first }
        camera = view(of: m.pos, [0, 0.15, -0.15], distance: 19, height: 5, fov: 50)
        settle()
        snap("front")
        camera = view(of: m.pos, [0.6, -0.6, 0.45, -0.45, 0.75, -0.75], distance: 20, height: 8, fov: 50)
        settle()
        snap("three_quarter")
        camera = view(of: m.pos, [-0.7, 0.7, -0.5, 0.5], distance: 16, height: 3, fov: 50)
        settle()
        snap("three_quarter_other_side")
        camera = view(of: m.pos, [.pi * 0.8, -.pi * 0.8, .pi], distance: 19, height: 7, fov: 50)
        settle()
        snap("back")
        camera = Camera(eye: m.pos + (dir * 0.85 + across * 0.5) * 8 + float3(0, 9, 0), at: m.pos + float3(0, 8.2, 0), fov: 45)
        settle()
        snap("upper_body_close")
        camera = Camera(eye: m.pos + (dir * 0.7 - across * 0.7) * 5.5 + float3(0, 10.2, 0), at: m.pos + float3(0, 9.8, 0), fov: 40)
        settle()
        snap("head_close")

        // MARK: the pilot

        camera = nil
        put(me, m.pos + across * (m.spec.radius + 1.5))
        game.boardMech(me, m)
        m.embarkT = 1
        stand(streetStart, m)
        play(0.6, cmd: UserCmd(yaw: open, pitch: -0.05))
        snap("pilot_view")
        var scope = UserCmd(yaw: open, pitch: -0.05)
        scope.scopeToggle = true
        play(1 / 60, cmd: scope)
        play(0.5, cmd: UserCmd(yaw: open, pitch: -0.05))
        snap("pilot_view_scoped")
        // Its special rounds through the scope (`SylvaraRounds.swift`): an enemy mech down the street, its weak spot ringed,
        // the shot square on it; then the mend and surge rounds loaded; then her own armour with a mend shield over it.
        if let enemy = game.soldiers.first(where: { $0 !== me && $0.squad != me.squad && !$0.npc }) {
            let them = Mech(id: 71, owner: enemy.id, squad: enemy.squad, at: m.pos + dir * 90, yaw: open + .pi)
            them.dropT = 0
            them.pos.y = game.mechGround(them.pos + float3(0, 3, 0))
            game.mechs.append(them)
            m.features.insert(.ultra)
            m.marks.set(.ultra, 3)
            let head = Mech.aim(at: them.cockpit(game.pose(of: them)), from: m, yaw: open)
            let onIt = UserCmd(yaw: head.yaw, pitch: head.pitch)
            play(0.8, cmd: onIt)
            snap("scope_weak_spot")
            m.round = .mend
            play(0.2, cmd: onIt)
            snap("scope_mend_round")
            m.round = .surge
            play(0.2, cmd: onIt)
            snap("scope_surge_round")
            m.round = .standard
            // The rounds' icons, unscoped: the mend loaded, the MK-Ultra a third back, the surge two thirds.
            play(1 / 60, cmd: scope)
            m.round = .mend
            m.ultraCool = m.ultraRest * 0.66
            m.surgeCool = m.surgeRest * 0.33
            play(0.3, cmd: onIt)
            snap("round_icons")
            m.round = .standard
            m.ultraCool = 0
            m.surgeCool = 0
            play(1 / 60, cmd: scope)
            play(0.3, cmd: onIt)
            game.surge(them, by: me)
            camera = Camera(eye: them.pos - dir * 22 + across * 10 + float3(0, 6, 0), at: them.pos + float3(0, 6, 0), fov: 50)
            play(1.1, cmd: onIt)
            snap("surge_arcs")
            camera = nil
            them.surgeT = 0
            game.mechs.removeAll { $0 === them }
            m.health = m.maxHealth * 1.6
            play(0.2, cmd: UserCmd(yaw: open, pitch: -0.05))
            snap("pilot_view_scoped_shield")
            m.health = m.maxHealth
            m.features.remove(.ultra)
            m.marks = Mech.Marks()
            play(0.2, cmd: UserCmd(yaw: open, pitch: -0.05))
        }
        // Under fire through the scope: hit from the left, then from behind, with a rocket locking on from the right; then
        // the same out of it.
        if let shooter = game.soldiers.first(where: { $0 !== me && $0.squad != me.squad && !$0.npc }) {
            let fwd = viewForward(yaw: open, pitch: 0), right = normalize(cross(fwd, float3(0, 1, 0)))
            let was = (shooter.alive, shooter.pos)
            shooter.alive = true
            func hit(from: float3) {
                shooter.pos = from
                let toward = normalize(float3(from.x - m.pos.x, 0, from.z - m.pos.z))
                game.damageMech(m, 35, by: shooter, at: m.pos + float3(0, m.spec.hipHeight, 0) + toward * m.spec.radius)
            }
            func underFire(_ name: String, aim: UserCmd) {
                hit(from: m.pos - right * 60)
                play(0.6, cmd: aim)
                hit(from: m.pos - fwd * 70)
                play(0.1, cmd: aim)
                shooter.pos = m.pos + right * 80
                shooter.lockMech = m.id
                shooter.lockT = Launchers.lockTime * 0.6
                snap(name)
                shooter.lockMech = nil
                shooter.lockT = 0
            }
            underFire("pilot_view_scoped_under_fire", aim: UserCmd(yaw: open, pitch: -0.05))
            play(1 / 60, cmd: scope)
            play(0.4, cmd: UserCmd(yaw: open, pitch: -0.05))
            play(3, cmd: UserCmd(yaw: open, pitch: -0.05))
            underFire("pilot_view_under_fire", aim: UserCmd(yaw: open, pitch: -0.05))
            m.health = m.maxHealth
            (shooter.alive, shooter.pos) = was
            play(1 / 60, cmd: scope)
        }
        play(1 / 60, cmd: scope)
        play(0.3, cmd: UserCmd(yaw: open, pitch: -0.05))

        // Walking, a stride from the side.
        func side() -> float3 { float3(cos(m.legYaw), 0, -sin(m.legYaw)) }
        let sideView = { () -> Camera in Camera(eye: m.pos + side() * 24 + float3(0, 8, 0), at: m.pos + float3(0, 5, 0), fov: 38) }
        var walk = UserCmd(yaw: open, pitch: 0)
        walk.forward = 1
        play(1.6, cmd: walk, follow: sideView)
        let s0 = m.stride
        var paths: [String] = []
        var t: Float = 0
        while paths.count < 8 && t < 4 {
            if m.stride - s0 >= Float(paths.count) * 2 * .pi / 8 {
                camera = sideView()
                paths.append(snap(String(format: "walk_%02d", paths.count), into: stripDir))
            }
            game.update(dt: 1 / 60, playerCmd: walk)
            t += 1 / 60
        }
        strip(paths, columns: 4, name: "walk_strip")
        play(1, cmd: UserCmd(yaw: open, pitch: 0), follow: sideView)
        stand(streetStart + dir * 10, m)

        // MARK: flight

        var climb = UserCmd(yaw: open, pitch: 0)
        climb.jump = true
        let liftCam = Camera(eye: m.pos + across * 26 + dir * 6 + float3(0, 5, 0), at: m.pos + float3(0, 8, 0), fov: 50)
        play(0.5, cmd: climb, follow: { liftCam })
        snap("lift_off")
        play(1.5, cmd: climb, follow: { Camera(eye: m.pos + across * 26 + dir * 8 + float3(0, -1, 0), at: m.pos + float3(0, 5.5, 0), fov: 50) })
        snap("flying_side")
        play(0.6, cmd: UserCmd(yaw: open, pitch: 0), follow: { Camera(eye: m.pos - dir * 22 + across * 10 + float3(0, -10, 0), at: m.pos + float3(0, 6, 0), fov: 50) })
        snap("flying_from_below_behind")
        play(0.5, cmd: UserCmd(yaw: open, pitch: 0), follow: { Camera(eye: m.pos + dir * 22 + across * 8 + float3(0, 3, 0), at: m.pos + float3(0, 6, 0), fov: 50) })
        snap("flying_front")
        play(0.4, cmd: UserCmd(yaw: open, pitch: 0), follow: { Camera(eye: m.pos + dir * 12 - across * 13 + float3(0, 1, 0), at: m.pos + float3(0, 6, 0), fov: 50) })
        snap("flying_close")
        // A barrel roll to the right, half way round; then hovering.
        var roll = UserCmd(yaw: open, pitch: 0)
        roll.roll = 1
        let rollCam = { Camera(eye: m.pos + dir * 20 - across * 6 + float3(0, 3, 0), at: m.pos + float3(0, 6, 0), fov: 50) }
        play(1 / 60, cmd: roll, follow: rollCam)
        play(Mech.rollTime * 0.45, cmd: UserCmd(yaw: open, pitch: 0), follow: rollCam)
        snap("rolling")
        play(Mech.rollTime, cmd: UserCmd(yaw: open, pitch: 0), follow: rollCam)
        var tap = UserCmd(yaw: open, pitch: 0)
        tap.jump = true
        play(0.05, cmd: tap, follow: rollCam)
        play(0.1, cmd: UserCmd(yaw: open, pitch: 0), follow: rollCam)
        play(0.05, cmd: tap, follow: rollCam)
        play(1.2, cmd: UserCmd(yaw: open, pitch: 0), follow: { Camera(eye: m.pos + dir * 16 + across * 9 + float3(0, 2, 0), at: m.pos + float3(0, 6, 0), fov: 50) })
        snap("hovering")
        m.fuel = 1
        camera = nil
        play(0.3, cmd: UserCmd(yaw: open, pitch: -0.3))
        snap("pilot_view_flying")
        // Diving down onto the street, from the side: a strip from just before it touches down until it stands again
        // (its feet reaching down, its knees giving, the hips dropping and coming back up), and the dust, close.
        var dive = UserCmd(yaw: open, pitch: 0)
        dive.crouch = true
        let landCam = { () -> Camera in
            let g = game.mechGround(m.pos)
            return Camera(eye: float3(m.pos.x, g, m.pos.z) + across * 26 + float3(0, 5, 0), at: float3(m.pos.x, g + 5, m.pos.z), fov: 42)
        }
        var landPaths: [String] = []
        var dusted = false, frames = 0, tl: Float = 0
        while tl < 8 && landPaths.count < 16 {
            game.update(dt: 1 / 60, playerCmd: dive)
            tl += 1 / 60
            frames += 1
            if m.pos.y - game.mechGround(m.pos) < 3 && frames % 4 == 0 {
                camera = landCam()
                landPaths.append(snap(String(format: "land_%02d", landPaths.count), into: stripDir))
            }
            if !dusted && m.landT >= 0.3 && m.landT < 1 {
                dusted = true
                let g = game.mechGround(m.pos)
                camera = Camera(eye: float3(m.pos.x, g, m.pos.z) + across * 16 - dir * 7 + float3(0, 2.5, 0), at: float3(m.pos.x, g + 3, m.pos.z), fov: 55)
                snap("landing_dust")
            }
        }
        strip(landPaths, columns: 4, name: "landing_strip")
        play(1, cmd: UserCmd(yaw: open, pitch: 0))
        stand(streetStart, m)
        m.fuel = 1

        // MARK: the rifle

        // Someone 45 m down the street.
        guard let foe = game.soldiers.first(where: { $0 !== me && $0.squad != me.squad && !$0.npc }) else { return }
        let target = streetStart + dir * 45 + across * 2
        put(foe, target)
        foe.alive = true
        foe.health = 100
        foe.yaw = atan2(dir.x, dir.z)
        func aim(_ p: float3) -> UserCmd {
            let a = Mech.aim(at: p, from: m, yaw: m.yaw)
            return UserCmd(yaw: a.yaw, pitch: a.pitch)
        }
        play(0.5, cmd: aim(foe.pos + float3(0, 0.3, 0)))
        var fire = aim(foe.pos + float3(0, 0.3, 0))
        fire.fire = true
        play(1 / 60, cmd: fire)
        play(0.8, cmd: aim(foe.pos + float3(0, 0.3, 0)))
        snap("charging_pilot_view")
        let laserSide = Camera(eye: (m.pos + foe.pos) * 0.5 + across * 30 + float3(0, 8, 0), at: (m.pos + foe.pos) * 0.5 + float3(0, 6, 0), fov: 60)
        camera = laserSide
        snap("charging_from_the_side")
        camera = Camera(eye: foe.pos + across * 8 + dir * 6 + float3(0, 4, 0), at: foe.pos, fov: 55)
        snap("laser_ring_close")
        // The moment it lands.
        camera = laserSide
        var fired = false
        var k = 0
        while !fired && k < 120 {
            game.update(dt: 1 / 60, playerCmd: aim(foe.pos + float3(0, 0.3, 0)))
            fired = m.chargeT <= 0
            k += 1
        }
        snap("shot_lands")
        play(0.08, cmd: aim(foe.pos + float3(0, 0.3, 0)))
        snap("shot_lands_after")
        play(2.5)

        // Through the eyes of the one it's on: someone else in the cockpit, the player on foot down the street.
        game.leaveMech(me, m, ejected: false)
        guard let pilot = game.soldiers.first(where: { $0 !== me && $0 !== foe && $0.squad != me.squad && !$0.npc }) else { return }
        pilot.alive = true
        put(pilot, m.pos + across * (m.spec.radius + 1.5))
        game.boardMech(pilot, m)
        m.embarkT = 1
        m.rocketCool = 0
        foe.alive = false
        put(me, target)
        me.yaw = atan2(dir.x, dir.z)
        me.pitch = 0.18
        camera = nil
        var charging = false
        game.directedCommand = { s in
            guard s === pilot else { return nil }
            let a = Mech.aim(at: me.pos + float3(0, 0.3, 0), from: m, yaw: m.yaw)
            var c = UserCmd(yaw: a.yaw, pitch: a.pitch)
            c.fire = !charging
            return c
        }
        play(0.2)
        charging = true
        play(1.0)
        snap("targeted_first_person")
        game.directedCommand = nil
        print("done")
    }
}
