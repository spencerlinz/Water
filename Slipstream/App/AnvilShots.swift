import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// `--anvil-shots <dir>`: the ANVIL (`MechAnvil.swift`) on Big Austin, rendered with no window: the station's rows with
/// no mech; falling from the sky and landed; the rows with an ANVIL standing; standing in the street beside the first
/// mech for scale, from the front and three quarters, and close from the front, three quarters and behind; the pilot's
/// view; walking and running, each with a strip of frames over a whole stride from the side and from in front; its
/// plasma cannons firing with bolts in flight and bursting, overheated and venting, and a wall scorched and melted
/// through; a salvo leaving both shoulder boxes; its punch from the side and from the cockpit; and dashing.
enum AnvilShots {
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
        guard let r = game.royale, let me = game.player, let ws = renderer.worldStream, let city = map.city else { return }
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
        /// A free camera (nil: the player's own view, with the HUD).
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
        /// Frames, the game standing still, until the city round the camera has streamed in.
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
        /// Whether a camera at `a` sees `b`: nothing solid between, and hardly a leaf.
        func sees(_ a: float3, _ b: float3) -> Bool { world.lineOfSight(a, b) && world.foliage.cover(a, b) < 0.08 }
        /// Frames laid side by side, `columns` to a row, each a quarter of the size, with a thin gap: a strip to read a
        /// stride from.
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

        // MARK: the station, and the drop

        // A station in the open, with the most room in front of it.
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
        snap("shop_no_mech")
        showShop = false
        center.sync(open: false, dt: 1 / 60)

        // The ANVIL called down, watched from a little way off.
        guard game.royaleBuy(RoyaleShopItem.anvil.rawValue, me), let m = game.mechs.first(where: { $0.isAnvil }) else { print("no ANVIL"); return }
        put(me, station.pos + face * 1.5 - normalize(float3(m.pos.x - station.pos.x, 0, m.pos.z - station.pos.z)) * 14)
        // The street it lands in: down the way with the most room.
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
        /// Looking up at it as it comes down.
        func watch(_ seconds: Float) {
            var t: Float = 0
            while t < seconds {
                let to = m.shownPos + float3(0, 6, 0) - me.eye
                me.yaw = atan2(-to.x, -to.z)
                me.pitch = asin(to.y / length(to))
                game.update(dt: 1 / 60, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                render()
                t += 1 / 60
            }
        }
        // From down the street, and from where its caller stands.
        let dropCam = { () -> Camera in Camera(eye: streetStart + dir * 70 + float3(0, 3, 0), at: m.shownPos + float3(0, 6, 0), fov: 55) }
        play(1.0, follow: dropCam)
        snap("drop_falling")
        play(0.5, follow: dropCam)
        snap("drop_falling_2")
        camera = nil
        watch(Mech.dropTime - 1.5 + 0.05)
        snap("drop_landed")
        play(0.7)
        snap("drop_dust")
        put(me, station.pos + face * 1.5)
        showShop = true
        me.yaw = atan2(face.x, face.z)
        me.pitch = -0.05
        settle()
        snap("shop_anvil_features")
        showShop = false
        center.sync(open: false, dt: 1 / 60)
        m.features = .all
        m.health = m.spec.maxHealth

        // MARK: standing, beside the first mech

        // Down the street, both facing down it.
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
        /// The first of some cameras round `target` (at `distance`, `height` up, `angles` off the way the mechs face)
        /// that sees it whole.
        func view(of target: float3, _ angles: [Float], distance: Float, height: Float, fov: Float = 55, whole: [float3]? = nil) -> Camera {
            let facing = dir
            let marks = (whole ?? [target]).flatMap { [$0 + float3(0, 1.5, 0), $0 + float3(0, 7, 0), $0 + float3(0, 13, 0)] }
            for k in [Float(1), 0.8, 1.2, 0.65] {
                for a in angles {
                    let d = facing * cos(a) + across * sin(a)
                    let eye = target + d * distance * k + float3(0, height, 0)
                    let free = !world.overlaps(AABB(min: eye - float3(0.6, 0.6, 0.6), max: eye + float3(0.6, 0.6, 0.6)))
                    if free && marks.allSatisfy({ sees(eye, $0) }) { return Camera(eye: eye, at: target + float3(0, 7.5, 0), fov: fov) }
                }
            }
            let a = angles[0]
            return Camera(eye: target + (facing * cos(a) + across * sin(a)) * distance + float3(0, height, 0), at: target + float3(0, 7.5, 0), fov: fov)
        }
        camera = view(of: mid, [0, 0.12, -0.12, 0.25, -0.25], distance: 50, height: 6, whole: [m.pos, first.pos])
        settle()
        snap("beside_the_first_mech_front")
        // From over the trees that line the street.
        camera = view(of: mid, [0.6, -0.6, 0.75, -0.75, 0.45, -0.45], distance: 46, height: 20, whole: [m.pos, first.pos])
        settle()
        snap("beside_the_first_mech_three_quarter")
        game.mechs.removeAll { $0 === first }
        camera = view(of: m.pos, [0, 0.15, -0.15], distance: 24, height: 7, fov: 50)
        settle()
        snap("anvil_front")
        camera = view(of: m.pos, [0.6, -0.6, 0.45, -0.45, 0.75, -0.75], distance: 28, height: 14, fov: 50)
        settle()
        snap("anvil_three_quarter")
        camera = view(of: m.pos, [.pi * 0.8, -.pi * 0.8, .pi], distance: 26, height: 10, fov: 50)
        settle()
        snap("anvil_back")
        camera = Camera(eye: m.pos + (dir * 0.85 + across * 0.5) * 12 + float3(0, 12, 0), at: m.pos + float3(0, 11.5, 0), fov: 45)
        settle()
        snap("anvil_hull_close")

        // MARK: the pilot, walking and running

        camera = nil
        put(me, m.pos + across * (m.spec.radius + 1.5))
        game.boardMech(me, m)
        m.embarkT = 1
        stand(streetStart, m)
        m.yaw = open
        m.legYaw = open
        play(0.6, cmd: UserCmd(yaw: open, pitch: -0.05))
        snap("pilot_view")
        func side() -> float3 { float3(cos(m.legYaw), 0, -sin(m.legYaw)) }
        func ahead() -> float3 { float3(-sin(m.legYaw), 0, -cos(m.legYaw)) }
        // The side with the clearer view of the street it walks down.
        let sideSign: Float = {
            func score(_ s: Float) -> Int {
                (0..<9).filter { k in
                    let q = streetStart + dir * Float(k * 5)
                    let eye = q + across * s * 32 + float3(0, 14, 0)
                    return sees(eye, q + float3(0, 2, 0)) && sees(eye, q + float3(0, 9, 0))
                }.count
            }
            return score(1) >= score(-1) ? 1 : -1
        }()
        let sideView = { () -> Camera in Camera(eye: m.pos + side() * sideSign * 32 + float3(0, 14, 0), at: m.pos + float3(0, 6.5, 0), fov: 36) }
        let frontView = { () -> Camera in Camera(eye: m.pos + ahead() * 40 + float3(0, 7, 0), at: m.pos + float3(0, 7, 0), fov: 34) }
        /// A whole stride, `frames` evenly through it, from a camera that goes with it.
        func stride(_ name: String, cmd: UserCmd, frames: Int, view: @escaping () -> Camera) -> [String] {
            play(1.6, cmd: cmd, follow: view)
            let s0 = m.stride
            var paths: [String] = []
            var t: Float = 0
            while paths.count < frames && t < 4 {
                if m.stride - s0 >= Float(paths.count) * 2 * .pi / Float(frames) {
                    camera = view()
                    paths.append(snap(String(format: "%@_%02d", name, paths.count), into: stripDir))
                }
                game.update(dt: 1 / 240, playerCmd: cmd)
                t += 1 / 240
            }
            return paths
        }
        func backToStart() {
            stand(streetStart, m)
            m.yaw = open
            m.legYaw = open
            play(0.3, cmd: UserCmd(yaw: open, pitch: -0.05))
        }
        var walk = UserCmd(yaw: open, pitch: -0.05)
        walk.forward = 1
        var run = walk
        run.sprint = true
        backToStart()
        let walkSide = stride("walk_side", cmd: walk, frames: 16, view: sideView)
        camera = Camera(eye: m.pos + side() * sideSign * 26 + ahead() * 10 + float3(0, 13, 0), at: m.pos + float3(0, 7, 0), fov: 50)
        snap("walking")
        strip(walkSide, columns: 8, name: "walk_strip_side")
        backToStart()
        strip(stride("walk_front", cmd: walk, frames: 16, view: frontView), columns: 8, name: "walk_strip_front")
        backToStart()
        let runSide = stride("run_side", cmd: run, frames: 16, view: sideView)
        camera = Camera(eye: m.pos + side() * sideSign * 26 + ahead() * 12 + float3(0, 13, 0), at: m.pos + float3(0, 7, 0), fov: 50)
        snap("running")
        strip(runSide, columns: 8, name: "run_strip_side")
        backToStart()
        strip(stride("run_front", cmd: run, frames: 16, view: frontView), columns: 8, name: "run_strip_front")
        backToStart()
        var dash = walk
        dash.jump = true
        play(0.6, cmd: walk, follow: sideView)
        game.update(dt: 1 / 60, playerCmd: dash)
        play(0.15, cmd: walk, follow: { Camera(eye: m.pos + side() * sideSign * 28 - ahead() * 8 + float3(0, 7, 0), at: m.pos + float3(0, 8, 0), fov: 50) })
        snap("dashing")
        backToStart()

        // MARK: the plasma cannons

        // Someone down the street.
        let target = game.soldiers.first { !$0.npc && $0.squad != me.squad }!
        target.alive = true
        target.health = 100
        target.kit = RoyaleKit()
        put(target, m.pos + dir * 50)
        let aim = Mech.aim(at: target.chest, from: m, yaw: open)
        var fire = UserCmd(yaw: aim.yaw, pitch: aim.pitch)
        fire.fire = true
        camera = nil
        play(0.5, cmd: fire)
        snap("plasma_pilot_view")
        let flank = { () -> Camera in
            Camera(eye: m.pos + side() * sideSign * 22 - ahead() * 4 + float3(0, 9, 0), at: m.pos + ahead() * 24 + float3(0, 6, 0), fov: 55)
        }
        play(0.1, cmd: fire, follow: flank)
        snap("plasma_bolts_in_flight")
        play(0.2, cmd: fire, follow: flank)
        snap("plasma_bolts_in_flight_2")
        camera = Camera(eye: target.pos + side() * sideSign * 10 - ahead() * 9 + float3(0, 3.5, 0), at: target.pos + float3(0, 1, 0), fov: 55)
        play(0.25, cmd: fire)
        snap("plasma_bursting")
        // Held on, past too hot: it vents.
        camera = nil
        var t: Float = 0
        while m.venting <= 0 && t < 6 {
            play(1 / 60, cmd: fire)
            t += 1 / 60
        }
        play(0.5, cmd: fire)
        snap("plasma_overheated_pilot")
        camera = Camera(eye: m.pos - ahead() * 20 + side() * sideSign * 16 + float3(0, 17, 0), at: m.pos + float3(0, 11, 0), fov: 50)
        play(0.4, cmd: fire)
        snap("plasma_venting")
        camera = nil
        play(Mech.ventTime, cmd: UserCmd(yaw: aim.yaw, pitch: aim.pitch))
        target.alive = false

        // At a building's wall: scorched where they burst, and a few to one spot melt through it.
        do {
            var plan: (at: float3, n: float3, from: float3)?
            var tried = [0, 0, 0, 0, 0]
            for b in city.boxes where plan == nil && Game.isWallBox(b) && b.flags & CityBox.interior == 0 {
                let sz = b.max - b.min
                guard sz.y > 2.4, sz.x > 4 || sz.z > 4, length(b.center - m.pos) < 2500 else { continue }
                tried[0] += 1
                for (n, off) in (sz.x < sz.z ? [float3(1, 0, 0), float3(-1, 0, 0)] : [float3(0, 0, 1), float3(0, 0, -1)]).flatMap({ n in [Float(24), 30, 36].map { (n, $0) } })
                    where plan == nil {
                    var at = b.center
                    if n.x > 0 { at.x = b.max.x } else if n.x < 0 { at.x = b.min.x } else if n.z > 0 { at.z = b.max.z } else { at.z = b.min.z }
                    at.y = b.min.y + 1.6
                    let from = at + n * off
                    let g = game.mechGround(from + float3(0, 3, 0))
                    guard abs(g - b.min.y) < 2.5 else { continue }
                    tried[1] += 1
                    guard !game.mechBlocked(float3(from.x, g, from.z), .anvil) else { continue }
                    tried[2] += 1
                    guard let h = world.shotCast(origin: at + n * 4, dir: -n, maxT: 5), abs(h.t - 4) < 0.25 else { continue }
                    tried[3] += 1
                    guard game.planHole(at: h.position, normal: h.normal, kind: Projectile.Kind.plasma.rawValue) != nil else { continue }
                    tried[4] += 1
                    guard world.lineOfSight(float3(from.x, g + 9, from.z), at + n * 0.3), sees(at + n * 14 + float3(0, 3, 0), at) else { continue }
                    plan = (at, n, float3(from.x, g, from.z))
                }
            }
            if let p = plan {
                stand(p.from, m)
                let face = atan2(p.n.x, p.n.z)
                m.yaw = face
                m.legYaw = face
                let at = Mech.aim(at: p.at, from: m, yaw: face)
                play(0.6, cmd: UserCmd(yaw: at.yaw, pitch: at.pitch))
                var shoot = UserCmd(yaw: at.yaw, pitch: at.pitch)
                shoot.fire = true
                let holes = world.damage.current.holes.count
                var hits: [String] = []
                let was = game.onNetEvent
                game.onNetEvent = { e in
                    if case let .plasmaHit(q, _) = e { hits.append(String(format: "%.1f", length(q - p.at))) }
                    was?(e)
                }
                play(1.6, cmd: shoot)
                game.onNetEvent = was
                print("plasma at the wall: \(world.damage.current.holes.count - holes) holes melted; bolts burst \(hits.joined(separator: ", ")) m from where it aimed")
                let sideways = float3(p.n.z, 0, -p.n.x)
                camera = Camera(eye: p.at + p.n * 13 + sideways * 5 + float3(0, 2, 0), at: p.at + float3(0, 0.5, 0), fov: 55)
                play(0.5, cmd: UserCmd(yaw: at.yaw, pitch: at.pitch))
                snap("plasma_wall_scorched_and_melted")
                // Once the dust has settled: the hole, and the room through it.
                play(3, cmd: UserCmd(yaw: at.yaw, pitch: at.pitch))
                camera = Camera(eye: p.at + p.n * 7 + sideways * 2 + float3(0, 0.5, 0), at: p.at - p.n * 2, fov: 55)
                settle()
                snap("plasma_wall_melted_through")
                camera = nil
                play(Mech.ventTime, cmd: UserCmd(yaw: at.yaw, pitch: at.pitch))
            } else {
                print("no wall for the plasma to melt: \(tried)")
            }
        }
        backToStart()

        // MARK: the shoulder rockets

        var salvo = UserCmd(yaw: open, pitch: 0.05)
        salvo.grenade = true
        let boxes = { () -> Camera in Camera(eye: m.pos + side() * sideSign * 16 + ahead() * 14 + float3(0, 17, 0), at: m.pos + ahead() * 3 + float3(0, 13, 0), fov: 55) }
        play(0.4, cmd: UserCmd(yaw: open, pitch: 0.05), follow: boxes)
        game.update(dt: 1 / 60, playerCmd: salvo)
        play(0.05, cmd: UserCmd(yaw: open, pitch: 0.05), follow: boxes)
        snap("salvo_leaving_both_boxes")
        play(0.15, cmd: UserCmd(yaw: open, pitch: 0.05), follow: boxes)
        snap("salvo_leaving_both_boxes_2")
        let rear = { () -> Camera in Camera(eye: m.pos - ahead() * 22 + side() * sideSign * 10 + float3(0, 17, 0), at: m.pos + ahead() * 40 + float3(0, 12, 0), fov: 55) }
        play(0.3, cmd: UserCmd(yaw: open, pitch: 0.05), follow: rear)
        snap("salvo_in_flight")
        camera = nil
        play(1.5, cmd: UserCmd(yaw: open, pitch: 0.05))

        // MARK: the ground smash

        let smashView = { () -> Camera in Camera(eye: m.pos + side() * sideSign * 26 + ahead() * 6 + float3(0, 7, 0), at: m.pos + ahead() * 5 + float3(0, 8, 0), fov: 50) }
        play(0.4, cmd: UserCmd(yaw: open, pitch: 0), follow: smashView)
        var smash = UserCmd(yaw: open, pitch: 0)
        smash.drop = true
        game.update(dt: 1 / 60, playerCmd: smash)
        for (name, at) in [("smash_wound_up", Float(0.38)), ("smash_coming_down", 0.46), ("smash_landed", 0.52), ("smash_held", 0.66)] {
            m.swingT = Mech.smashTime * at
            snap(name)
        }
        play(Mech.smashTime + Mech.smashRest, cmd: UserCmd(yaw: open, pitch: 0))
        camera = nil
        game.update(dt: 1 / 60, playerCmd: smash)
        m.swingT = Mech.smashTime * 0.56
        snap("smash_pilot_view")
    }
}
