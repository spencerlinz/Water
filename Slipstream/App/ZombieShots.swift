import Foundation
import Metal
import simd

/// `--zombie-shots <dir> [--seed n]`: zombie mode at night, without a window. The match with the HUD (the breather at the
/// lodge, the first wave coming in, the fight, a later wave, the end), then the dead in rows in the lodge's yard, each
/// kind as differently gone and hurt as they come, at night and again in daylight to see them plainly, and frame
/// strips (`strip_*`, one picture a frame) of each kind walking past, a limp, a lost arm and a swipe. Each look is printed.
enum ZombieShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .timberfallNight)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.playerAutopilot = true
        let seed = RoyaleSim.arg("--seed").flatMap(UInt64.init) ?? 11
        game.setupRoyale(player: CharacterRoster.fallback, size: 8, players: 8, seed: seed, skill: 0.7)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let mapPicture = MapPicture.make(device: renderer.device, game: game)
        hud.mapPicture = { mapPicture }
        let frame = RenderFrame()
        guard let r = game.royale, let z = r.zombies, let p = game.player else {
            print("zombie-shots: no zombie match")
            return
        }
        var shot = 0
        func snap(_ name: String, hud showHUD: Bool = true, dt: Float = 1 / 60) {
            presenter.buildFrame(frame, dt: dt)
            renderer.ui.begin(size: UIAudit.ui(1600, 900))
            if showHUD { hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw) }
            if let cb = renderer.render(frame: frame, width: UIAudit.pixels(1600, 900).w, height: UIAudit.pixels(1600, 900).h) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            print("saved \(path)")
        }
        func run(_ seconds: Float, until: (() -> Bool)? = nil) {
            var t: Float = 0
            while t < seconds {
                game.update(dt: 1 / 60, playerCmd: nil)
                presenter.buildFrame(frame, dt: 1 / 60)
                t += 1 / 60
                if let u = until, u() { return }
            }
        }
        let pool = game.soldiers.filter { $0.zombie != nil }
        for s in pool {
            guard let k = s.zombie?.kind, let look = s.zombieLook else { continue }
            print("zombie \(s.id - pool[0].id) \(k.name), body \(look.body): \(look.summary)")
        }

        // The match (`--looks` skips it).
        let looksOnly = CommandLine.arguments.contains("--looks")
        if !looksOnly {
        run(3)
        snap("breather")
        run(60, until: { z.phase == .wave })
        run(9)
        snap("wave_coming")
        run(40, until: { pool.contains { $0.alive && length($0.pos - p.pos) < 14 } })
        snap("close")
        run(120, until: { z.wave >= 2 && z.phase == .breather })
        snap("between_waves")
        run(260, until: { z.wave >= 3 && z.phase == .wave })
        run(14)
        snap("wave_\(z.wave)")
        // The end: the squad falls.
        for s in game.soldiers where !s.npc && s.alive { game.fall(s, by: nil, weapon: "Claws", headshot: false) }
        run(1)
        for s in game.soldiers where !s.npc && s.alive { game.fall(s, by: nil, weapon: "Claws", headshot: false) }
        run(3)
        snap("night_over")
        }

        // The dead in rows, looked at: everything stops, the rest of the dead put away.
        presenter.showViewModel = false
        p.alive = true
        p.health = 100
        p.kit.downed = false
        p.hurtFlash = 0
        for s in game.soldiers where s !== p && !s.npc { s.pos.y -= 300 }
        let camp = z.camp
        let stage = openGround(game, near: camp + float3(6, 0, 4))
        func line(_ picked: [Soldier], distance: Float = 4.6, spacing: Float = 1.05, facing: Float = 0) {
            for s in pool where !picked.contains(where: { $0 === s }) {
                s.alive = false
                s.anim.deathT = 100
            }
            for (i, s) in picked.enumerated() {
                s.alive = true
                s.health = 100
                s.anim.reset()
                s.vel = .zero
                s.onGround = true
                s.zombieMind.swinging = false
                s.zombieMind.wasSwinging = false
                s.zombieMind.swipeShown = 1
                var at = stage + float3((Float(i) - Float(picked.count - 1) * 0.5) * spacing, 0, 0)
                at.y = game.world.groundHeight(at: at + float3(0, 2, 0))
                s.pos = at
                // Facing the camera (at +z), turned a little by `facing`.
                s.yaw = .pi + facing
            }
            var eye = stage + float3(0, 0, distance)
            eye.y = game.world.groundHeight(at: eye + float3(0, 2, 0))
            p.pos = eye
            p.yaw = 0
            p.pitch = -0.08
            for _ in 0..<40 { presenter.buildFrame(frame, dt: 1 / 60) }
        }
        func slot(_ k: Int) -> Soldier { pool[k] }
        let missing = pool.filter { $0.zombieLook?.missing != ZombieLook.Missing.none }
        let limping = pool.filter { ($0.zombieLook?.limp ?? 0) != 0 && $0.zombie?.kind == .rotter }
        let rows: [(String, [Soldier])] = [
            ("rotters", [slot(0), slot(1), slot(2), slot(3), slot(4)]),
            ("runners_brutes_lurker", [slot(26), slot(27), slot(38), slot(39), slot(42)]),
            ("lurkers_and_lost_limbs", [slot(43), slot(44)] + Array(missing.filter { $0.zombie?.kind == .rotter }.prefix(3))),
        ]
        for (name, picked) in rows {
            line(picked)
            snap("row_\(name)", hud: false)
        }
        // The same rows in daylight, to see them plainly.
        let night = game.map.environment
        let day = GameMap(id: .timberfall).environment
        game.map.environment = day
        renderer.apply(environment: day, area: map.playArea)
        for (name, picked) in rows {
            line(picked)
            snap("day_row_\(name)", hud: false)
        }
        // Close: the faces of the near-normal and the far gone, and a lost arm.
        let faces = [slot(42), slot(0), slot(38)]
        line(faces, distance: 1.9, spacing: 0.7)
        p.pitch = 0.12
        snap("day_faces", hud: false)
        if let m = missing.first {
            line([m], distance: 2.2)
            m.yaw = .pi + (m.zombieLook!.missing.side < 0 ? -0.9 : 0.9)
            for _ in 0..<10 { presenter.buildFrame(frame, dt: 1 / 60) }
            snap("day_lost_\(m.zombieLook!.missing.name.replacingOccurrences(of: " ", with: "_"))", hud: false)
        }

        // Strips: each kind walking past, side on, the camera keeping up, a frame each eighth of a stride.
        func strip(_ name: String, _ s: Soldier, front: Bool = false) {
            line([s])
            let speed = (s.zombie?.kind.speed ?? 1.7)
            let dir = float3(1, 0, 0)
            s.yaw = atan2(-dir.x, -dir.z)
            var at = stage - dir * 6
            var t: Float = 0
            var taken = 0
            var last = -1
            while taken < 8 && t < 8 {
                s.vel = dir * speed
                at += dir * speed / 120
                at.y = game.world.groundHeight(at: at + float3(0, 2, 0))
                s.pos = at
                s.onGround = true
                // From the side, or from ahead and to the side, keeping up.
                let off = front ? float3(1.6, 0, 3.4) : float3(0, 0, 4.2)
                var eye = at + off
                eye.y = at.y
                p.pos = eye
                let to = at + float3(0, 1.0 * (s.zombieLook?.scale ?? 1), 0) - (eye + float3(0, 1.6, 0))
                p.yaw = atan2(-to.x, -to.z)
                p.pitch = atan2(to.y, length(float2(to.x, to.z)))
                t += 1 / 120
                presenter.buildFrame(frame, dt: 1 / 120)
                let k = Int(floor(s.anim.phase * 8))
                if t > 1.2 && k != last {
                    last = k
                    taken += 1
                    snap("strip_\(name)_\(taken)", hud: false, dt: 0)
                }
            }
        }
        strip("rotter", slot(0))
        strip("rotter_front", slot(1), front: true)
        if let l = limping.first { strip("limp", l) }
        if let m = missing.first(where: { [.leftArm, .rightArm, .leftForearm, .rightForearm].contains($0.zombieLook!.missing) }) { strip("lost_arm", m, front: true) }
        strip("runner", slot(26))
        strip("brute", slot(38))
        strip("lurker", slot(42))
        // A swipe, from ahead and to the side: a frame each tenth of a second.
        for (name, s) in [("swipe_rotter", slot(2)), ("swipe_brute", slot(39))] {
            line([s], distance: 3.4, facing: 0.6)
            s.zombieMind.swinging = true
            for k in 0..<9 {
                if k == 6 { s.zombieMind.swinging = false }
                for _ in 0..<6 { presenter.buildFrame(frame, dt: 1 / 60) }
                snap("strip_\(name)_\(k + 1)", hud: false, dt: 0)
            }
        }
        // A climb, from the side: one of the dead leaping at a wall near the lodge (twice a soldier's height), clawing
        // up it and over the top, a frame each tenth of a second. Moved as its brain moves it at a wall (`ZombieBrain`).
        func climb(_ spot: (top: float3, foot: float3, rise: Float), shoot: Bool) -> Bool {
            let s = slot(3)
            s.alive = true
            s.health = 100
            s.pos = spot.foot + float3(0, 0.01, 0)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
            var into = spot.top - spot.foot
            into.y = 0
            into = normalize(into)
            s.yaw = atan2(-into.x, -into.z)
            let side = float3(-into.z, 0, into.x)
            let mid = spot.foot + float3(0, spot.rise * 0.55, 0) + into * 0.8
            // From the side and back a little, somewhere open with the wall in sight.
            let eye = [side * 6.5 - into * 2, -side * 6.5 - into * 2, -into * 7 + side * 2, -into * 7 - side * 2, side * 5, -side * 5].map { mid + $0 }.first {
                !game.world.overlaps(AABB(min: $0 - float3(0.3, 0.3, 0.3), max: $0 + float3(0.3, 0.3, 0.3))) && game.world.canSee($0, mid)
                    && game.world.canSee($0, spot.top + float3(0, 1, 0))
            } ?? mid + side * 6.5 - into * 2
            var frames = 0
            for f in 0..<240 where frames < 20 {
                var cmd = UserCmd(yaw: s.yaw, pitch: 0)
                cmd.forward = 1
                cmd.jump = f == 3
                if !s.onGround && s.motion.wallT < 0.15 { cmd.yaw = atan2(s.motion.wallNormal.x, s.motion.wallNormal.z) }
                game.time += 1 / 60
                game.simulate(s, cmd: &cmd, dt: 1 / 60)
                guard shoot else { continue }
                p.pos = eye - float3(0, 1.6, 0)
                let to = mid - eye
                p.yaw = atan2(-to.x, -to.z)
                p.pitch = atan2(to.y, length(float2(to.x, to.z)))
                presenter.buildFrame(frame, dt: 1 / 60)
                if f >= 2 && f % 6 == 2 {
                    frames += 1
                    snap("strip_climb_\(frames)", hud: false, dt: 0)
                }
            }
            return s.pos.y > spot.top.y - 0.3
        }
        // The first top near the lodge it gets onto, played out unseen first.
        if let spot = ZombieTest.climbSpots(game, near: z.camp, out: 1.0).first(where: { climb($0, shoot: false) }) {
            print(String(format: "climb strip: a %.1f m top", spot.rise))
            _ = climb(spot, shoot: true)
        } else {
            print("climb strip: no top it got onto")
        }
        // Up a cabin's wall like a spider and over onto its roof (`Movement.spiderSlice`), from the side a frame each
        // fifth of a second, then close in on the arms and legs a frame each tenth: from a place its brain would go up
        // from (`zombieClimbFeet`, square to a wall with no door), walked at the wall, a leap at it, and square into it
        // as its brain holds it, after someone on the roof.
        func roofClimb(_ spot: (name: String, top: float3, foot: float3, rise: Float), shoot: String?, close: Bool) -> Bool {
            // The one most square to its wall.
            let feet = game.zombieClimbFeet(to: spot.top)
            guard let up = feet.max(by: { Swift.max(abs($0.into.x), abs($0.into.z)) < Swift.max(abs($1.into.x), abs($1.into.z)) }) else { return false }
            let into = up.into
            let start = up.foot - into * 2
            let s = slot(4)
            s.alive = true
            s.health = 100
            s.pos = float3(start.x, game.world.groundHeight(at: start + float3(0, 1, 0)) + 0.01, start.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
            s.yaw = atan2(-into.x, -into.z)
            var mind = ZombieMind()
            mind.climbTo = spot.top.y
            s.zombieMind = mind
            let side = float3(-into.z, 0, into.x)
            let mid = up.foot + into * 0.5 + float3(0, spot.rise * 0.5, 0)
            // Well back and off to the side, the whole wall and the roof in sight.
            let wide = [side * 9 - into * 3, -side * 9 - into * 3, side * 11 - into * 6, -side * 11 - into * 6, -into * 10 + side * 4,
                        -into * 10 - side * 4, side * 7 - into * 2, -side * 7 - into * 2].map { mid + $0 }.first {
                !game.world.overlaps(AABB(min: $0 - float3(0.5, 0.5, 0.5), max: $0 + float3(0.5, 0.5, 0.5))) && game.world.canSee($0, mid)
                    && game.world.canSee($0, spot.top + float3(0, 0.5, 0)) && game.world.canSee($0, up.foot + float3(0, 0.5, 0))
            } ?? mid + side * 9 - into * 3
            var frames = 0, onTop = false, leapt = false, afterTop = 0, outMost: Float = 0
            for f in 0..<900 {
                var cmd = UserCmd(yaw: atan2(-into.x, -into.z), pitch: 0)
                cmd.forward = 1
                if s.motion.spider {
                    cmd.yaw = atan2(s.motion.spiderNormal.x, s.motion.spiderNormal.z)
                } else if s.motion.wallT < 0.15 && length_squared(s.motion.wallNormal) > 0.5 {
                    cmd.yaw = atan2(s.motion.wallNormal.x, s.motion.wallNormal.z)
                    if s.onGround && !leapt { cmd.jump = true; leapt = true }
                }
                game.time += 1 / 60
                game.simulate(s, cmd: &cmd, dt: 1 / 60)
                if s.onGround && s.pos.y > spot.top.y - 1.6 { onTop = true }
                guard let name = shoot else {
                    // Played out unseen: how long it took and how far out round the eave it went.
                    if s.motion.spider { outMost = Swift.max(outMost, s.motion.spiderOut) }
                    if onTop {
                        print(String(format: "roof climb %@: up %.1f m in %.1f s, out %.2f m round the eave", spot.name, s.pos.y - start.y, Float(f) / 60, outMost))
                        break
                    }
                    continue
                }
                let eye: float3
                let look: float3
                if close {
                    // Beside it and a little back from the wall, at its hips, keeping up as it goes.
                    let at = s.pos + float3(0, 0.9, 0)
                    eye = at + side * 1.9 + (s.motion.spider ? s.motion.spiderNormal : -into) * 1.3
                    look = at
                } else {
                    eye = wide
                    look = mid
                }
                p.pos = eye - float3(0, 1.6, 0)
                let to = look - eye
                p.yaw = atan2(-to.x, -to.z)
                p.pitch = atan2(to.y, length(float2(to.x, to.z)))
                presenter.buildFrame(frame, dt: 1 / 60)
                let every = close ? 6 : 12
                let climbing = s.motion.spider || s.motion.state == .mantle || !s.onGround
                if (close ? climbing : leapt) && f % every == 0 && frames < 24 {
                    frames += 1
                    snap("strip_\(name)_\(frames)", hud: false, dt: 0)
                }
                if onTop { afterTop += 1 }
                if afterTop > (close ? 20 : 45) || frames >= 24 { break }
            }
            return onTop
        }
        if let spot = ZombieTest.roofSpots(game).first(where: { roofClimb($0, shoot: nil, close: false) }) {
            print(String(format: "roof climb strips: the %@, a %.1f m roof", spot.name, spot.rise))
            _ = roofClimb(spot, shoot: "roof_climb", close: false)
            _ = roofClimb(spot, shoot: "roof_climb_close", close: true)
        } else {
            print("roof climb strips: no roof it got onto")
        }
        game.map.environment = night
        renderer.apply(environment: night, area: map.playArea)
    }

    /// Level, open ground near a spot, for the rows and the walks: nothing in a box fourteen metres across.
    static func openGround(_ game: Game, near: float3) -> float3 {
        let w = game.world
        let area = game.map.playArea
        for k in 0..<600 {
            let a = Float(k) * 2.39996, d = Float(k) * 0.8
            let x = near.x + cos(a) * d, zz = near.z + sin(a) * d
            // On the map's own ground, well inside it.
            guard x > area.min.x + 15, x < area.max.x - 15, zz > area.min.z + 15, zz < area.max.z - 15 else { continue }
            let y = w.groundHeight(at: float3(x, 400, zz))
            guard w.waterLevel(x, zz) == nil, let t = w.terrain?.height(x, zz), abs(t - y) < 0.3 else { continue }
            var level = true
            for o in [float2(-7, -2), float2(7, -2), float2(-7, 6), float2(7, 6), float2(0, 6), float2(0, -2)] {
                if abs(w.groundHeight(at: float3(x + o.x, y + 3, zz + o.y)) - y) > 0.7 { level = false; break }
            }
            guard level else { continue }
            if w.overlaps(AABB(min: float3(x - 7, y + 0.2, zz - 2), max: float3(x + 7, y + 2.2, zz + 6))) { continue }
            return float3(x, y, zz)
        }
        return near
    }
}
