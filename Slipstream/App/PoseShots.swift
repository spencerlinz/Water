import Foundation
import Metal
import QuartzCore
import simd

/// `--pose-shots <dir> [--only text]`: how people stand, move and hold their guns, as strips. Twelve soldiers in a row
/// are twelve moments of one movement, each strip drawn from the front, the front quarter, the side and behind
/// (`<movement>_<view>.png`). It prints how the body measures up as it moves, and what posing thirty people costs.
enum PoseShots {
    struct Strip {
        var name: String
        var gun: WeaponKind = .carbine
        /// Metres a second, ahead and to the right.
        var ahead: Float = 0, right: Float = 0
        /// Moments of a cycle, or (over this many seconds) of something that happens once.
        var seconds: Float = 0
        var each: (Soldier, Float) -> Void = { _, _ in }
        /// On the hill (it climbs 20 degrees to the right of the picture) instead of the flat.
        var hill = false
    }

    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let arguments = CommandLine.arguments
        func value(_ flag: String) -> String? { arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } }
        let only = value("--only")?.split(separator: ",").map(String.init)
        let map = GameMap(id: .proving)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        let frame = RenderFrame()
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        game.startMatch()
        game.phase = .live
        game.playerAutopilot = false
        let rig = renderer.rig, kit = presenter.bodyKit
        let looks = CharacterRoster.all.map(\.id)
        let looked = value("--as")
        for s in game.soldiers { s.brain = nil; s.pos = float3(0, -60, 0) }
        var cast: [Soldier] = []
        for k in 0..<12 {
            let s = Soldier(id: game.soldiers.count, name: "", team: .attackers, isPlayer: false)
            game.soldiers.append(s)
            game.characterIDs.append(looked ?? looks[k % looks.count])
            cast.append(s)
        }
        // The player, whose eyes the frame is laid out from, stands well back out of the picture.
        let flat = float3(0, 0, 62), slope = float3(52, 0, -21)
        var middle = flat
        game.player.pos = middle + float3(0, 0, 12)
        let dt: Float = 1 / 60
        // (Cut on the spot here: nobody is playing.)
        for k in [WeaponKind.carbine, .rifle, .smg, .machineGun] {
            let w = WeaponDef.def(k)
            _ = presenter.magazineParts(presenter.weaponModels[k.rawValue], w)
        }

        func aimed(_ s: Soldier) { s.scoped = true; s.adsT = 1 }
        func firing(_ s: Soldier) { s.anim.body.calm = 0 }
        var strips: [Strip] = [
            Strip(name: "stand_ready", each: { s, _ in firing(s) }), Strip(name: "stand_low"), Strip(name: "stand_aimed", each: { s, _ in aimed(s) }),
            Strip(name: "stand_easy", each: { s, _ in s.npc = true }),
            Strip(name: "walk", ahead: 1.4), Strip(name: "walk_npc", ahead: 1.5, each: { s, _ in s.npc = true }), Strip(name: "walk_aimed", ahead: 2.6, each: { s, _ in aimed(s) }),
            Strip(name: "jog", ahead: 4.6), Strip(name: "jog_ready", ahead: 4.6, each: { s, _ in firing(s) }), Strip(name: "sprint", ahead: 7.2),
            Strip(name: "back", ahead: -3.4, each: { s, _ in firing(s) }), Strip(name: "strafe_right", right: 4.2, each: { s, _ in firing(s) }),
            Strip(name: "strafe_left", right: -4.2, each: { s, _ in firing(s) }), Strip(name: "diagonal", ahead: 3.2, right: 3.2, each: { s, _ in firing(s) }),
            Strip(name: "kneel", each: { s, _ in s.crouch = 1; firing(s) }), Strip(name: "kneel_aimed", each: { s, _ in s.crouch = 1; aimed(s) }),
            Strip(name: "crouch_walk", ahead: 2.2, each: { s, _ in s.crouch = 1; firing(s) }),
            Strip(name: "pistol_ready", gun: .pistol, each: { s, _ in firing(s) }), Strip(name: "pistol_low", gun: .pistol),
            Strip(name: "pistol_aimed", gun: .pistol, each: { s, _ in aimed(s) }), Strip(name: "pistol_jog", gun: .pistol, ahead: 4.6), Strip(name: "pistol_sprint", gun: .pistol, ahead: 7.2),
            Strip(name: "ak_aimed", gun: .rifle, each: { s, _ in aimed(s) }), Strip(name: "smg_ready", gun: .smg, each: { s, _ in firing(s) }),
            Strip(name: "marksman_aimed", gun: .marksman, each: { s, _ in aimed(s) }), Strip(name: "saw_ready", gun: .machineGun, each: { s, _ in firing(s) }),
            Strip(name: "fifty_aimed", gun: .fifty, each: { s, _ in aimed(s) }), Strip(name: "rocket_ready", gun: .rocketLauncher, each: { s, _ in firing(s) }),
            Strip(name: "pump_ready", gun: .pumpShotgun, each: { s, _ in firing(s) }), Strip(name: "fal_ready", gun: .fal, each: { s, _ in firing(s) }),
            Strip(name: "knife", each: { s, _ in s.holdingKnife = true }), Strip(name: "knife_sprint", ahead: 7.2, each: { s, _ in s.holdingKnife = true }),
            Strip(name: "hill_stand", each: { s, _ in firing(s) }, hill: true), Strip(name: "hill_walk", ahead: 2.4, hill: true), Strip(name: "hill_jog", ahead: 4.6, hill: true),
            Strip(name: "hill_kneel", each: { s, _ in s.crouch = 1; aimed(s) }, hill: true),
            Strip(name: "look_up", each: { s, t in firing(s); s.pitch = t * 1.2 }), Strip(name: "look_down", each: { s, t in firing(s); s.pitch = -t * 1.2 }),
        ]
        strips += [
            Strip(name: "t_reload", seconds: 2.4, each: { s, t in s.reloadT = Swift.max(0, s.reloadTime * (1 - t)) }),
            Strip(name: "t_reload_ak", gun: .rifle, seconds: 2.5, each: { s, t in s.reloadT = Swift.max(0, s.reloadTime * (1 - t)) }),
            Strip(name: "t_reload_pistol", gun: .pistol, seconds: 2.2, each: { s, t in s.reloadT = Swift.max(0, s.reloadTime * (1 - t)) }),
            Strip(name: "t_throw", seconds: 0.9, each: { s, t in
                let at = t * 0.9
                s.grenadeInHand = 0
                s.throwT = at < 0.2 ? 0 : Swift.max(0, Game.throwTime - (at - 0.2))
                if at < 0.2 { s.grenadeInHand = 1 }
            }),
            Strip(name: "t_stop", seconds: 1.2, each: { s, t in s.vel = t < 0.35 ? viewForward(yaw: s.yaw, pitch: 0) * 4.6 : .zero }),
            Strip(name: "t_start", seconds: 0.9, each: { s, t in s.vel = t > 0.2 ? viewForward(yaw: s.yaw, pitch: 0) * Swift.min(4.6, (t - 0.2) * 0.9 * 40) : .zero }),
            Strip(name: "t_kneel", seconds: 1.0, each: { s, t in s.crouch = saturate((t - 0.1) * 6); firing(s) }),
            Strip(name: "t_jump", seconds: 1.1, each: { s, t in
                let at = t * 1.1 - 0.1, flight = 2 * Body.jumpSpeed / Body.gravity
                s.onGround = at < 0 || at > flight
                s.pos.y = s.onGround ? middle.y : middle.y + Body.jumpSpeed * at - 0.5 * Body.gravity * at * at
                s.vel = viewForward(yaw: s.yaw, pitch: 0) * 4.6
                s.vel.y = s.onGround ? 0 : Body.jumpSpeed - Body.gravity * at
            }),
            Strip(name: "t_hit", seconds: 0.6, each: { s, t in firing(s); s.lastHitFrom = s.pos + viewForward(yaw: s.yaw, pitch: 0) * 10; s.health = t > 0.1 ? 60 : 100 }),
            Strip(name: "t_turn", seconds: 2.0, each: { s, t in firing(s) }),
        ]
        let views: [(String, Float)] = [("front", .pi), ("quarter", .pi + 0.75), ("side", -.pi / 2), ("back", 0.25)]
        let wantViews = value("--view")?.split(separator: ",").map(String.init)
        // Closer, on two of them: the one named and the next.
        let close = value("--close").flatMap(Float.init)

        func ready(_ s: Soldier, _ strip: Strip, _ k: Int, yaw: Float) {
            s.anim = SoldierAnim()
            s.anim.idleT = Float(k) * 0.7
            s.npc = false
            s.holdingKnife = false
            s.health = 100
            s.crouch = 0
            s.scoped = false
            s.adsT = 0
            s.reloadT = 0
            s.throwT = 0
            s.grenadeInHand = 0
            s.pitch = 0
            s.onGround = true
            s.motion = Motion()
            s.give(strip.gun)
            s.slot = Soldier.slot(for: strip.gun)
            s.drawT = 0
            s.pos = middle + float3((Float(k) - 5.5) * 1.12, 0, 0)
            s.pos.y = game.world.groundHeight(at: s.pos + float3(0, 20, 0))
            s.yaw = yaw
            s.vel = viewForward(yaw: yaw, pitch: 0) * strip.ahead + float3(cos(yaw), 0, -sin(yaw)) * strip.right
        }
        for strip in strips where only == nil || only!.contains(where: { strip.name.contains($0) }) {
            middle = strip.hill ? slope : flat
            middle.y = game.world.groundHeight(at: middle + float3(0, 20, 0))
            // (Ground is only felt for near the eye the last frame was seen from.)
            game.player.pos = middle + float3(0, 0, 12)
            presenter.buildFrame(frame, dt: 1e-5)
            for (view, yaw) in views where wantViews == nil || wantViews!.contains(view) {
                for (k, s) in cast.enumerated() {
                    ready(s, strip, k, yaw: yaw)
                    let home = s.pos
                    if strip.seconds == 0 {
                        let u = Float(k) / 12
                        for _ in 0..<90 { strip.each(s, u); presenter.updatePose(s, dt: dt) }
                        if length(s.vel) > 0.1 {
                            s.anim.phase = u
                            presenter.updatePose(s, dt: 1e-5)
                        }
                    } else {
                        strip.each(s, 0)
                        for _ in 0..<60 { presenter.updatePose(s, dt: dt) }
                        let until = strip.seconds * Float(k) / 11
                        var t: Float = 0
                        while t < until {
                            strip.each(s, t / strip.seconds)
                            if strip.name == "t_turn" { s.yaw = yaw - smoothstep(0.15, 0.6, t / strip.seconds) * 1.9 }
                            s.pos += float3(s.vel.x, 0, s.vel.z) * dt
                            presenter.updatePose(s, dt: dt)
                            t += dt
                        }
                        let gone = float3(s.pos.x - home.x, 0, s.pos.z - home.z)
                        s.pos -= gone
                        s.anim.body.left.at -= gone; s.anim.body.left.from -= gone
                        s.anim.body.right.at -= gone; s.anim.body.right.from -= gone
                    }
                }
                presenter.buildFrame(frame, dt: 1e-5)
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                frame.eye = middle + float3(0, 2.2, 17)
                let to = normalize(middle + float3(0, 0.98, 0) - frame.eye)
                frame.yaw = atan2(-to.x, -to.z)
                frame.pitch = asin(to.y)
                frame.roll = 0
                frame.fovY = 2 * atan(1.22 / 17)
                if let close {
                    frame.eye.x = middle.x + (close - 5) * 1.12
                    frame.yaw = 0
                }
                if strip.hill {
                    frame.eye = middle + float3(0, 2.2, 17)
                    frame.fovY = 2 * atan(3.3 / 17)
                }
                renderer.ui.begin(size: float2(1600, 900))
                if let cb = renderer.render(frame: frame, width: close == nil ? 3000 : 1100, height: strip.hill ? 1500 : close == nil ? 560 : 1060) {
                    cb.commit()
                    cb.waitUntilCompleted()
                    renderer.savePNG(to: "\(directory)/\(strip.name)_\(view).png")
                }
            }
            measure(strip.name, cast[0], strip, presenter: presenter, ready: { ready($0, strip, 0, yaw: 0) }, rig: rig, kit: kit)
        }
        // What it costs: thirty people, ten standing, ten jogging, ten aiming, all near.
        var people: [Soldier] = []
        for k in 0..<30 {
            let s = cast[k % 12]
            if k < 12 {
                ready(s, Strip(name: "", ahead: k % 3 == 1 ? 4.6 : 0), k, yaw: 0)
                if k % 3 == 2 { aimed(s) }
            }
            people.append(s)
        }
        for _ in 0..<60 { for s in people { presenter.updatePose(s, dt: dt) } }
        let from = CACurrentMediaTime()
        for _ in 0..<400 { for s in people { presenter.updatePose(s, dt: dt) } }
        print(String(format: "posing thirty people: %.3f ms a frame", (CACurrentMediaTime() - from) / 400 * 1000))
    }

    /// Two seconds of it: how the head, shoulders, hips, knees, wrists and feet go.
    private static func measure(_ name: String, _ s: Soldier, _ strip: Strip, presenter: Presenter, ready: (Soldier) -> Void, rig: HumanRig, kit: BodyKit) {
        guard strip.seconds == 0 else { return }
        let dt: Float = 1 / 120
        ready(s)
        for _ in 0..<180 { strip.each(s, 0); presenter.updatePose(s, dt: dt) }
        var head: [float3] = [], turn: [Float] = [], hips: [float3] = [], knees: [Float] = [], skate: [Float] = [], low: Float = 9
        var last: [float3] = [], miss: Float = 0
        func bend(_ hand: Int, _ fore: Int, _ g: [float4x4]) -> Float {
            let rest = normalize(rig.bindGlobal[hand].translation - rig.bindGlobal[fore].translation)
            let straight = (simd_quatf(g[hand]) * simd_quatf(rig.bindGlobal[hand]).inverse).act(rest)
            return acos(simd_clamp(dot(straight, normalize(g[hand].translation - g[fore].translation)), -1, 1)) * 180 / .pi
        }
        var left: Float = 0, right: Float = 0
        for _ in 0..<240 {
            strip.each(s, 0)
            presenter.updatePose(s, dt: dt)
            let g = s.anim.globals
            head.append((g[rig.head] * rig.invBind[rig.head]).transformPoint(Presenter.skullCentre))
            let line = g[rig.rArm].translation - g[rig.lArm].translation
            turn.append(atan2(line.x, line.z) * 180 / .pi)
            hips.append(g[rig.hips].translation)
            for (up, leg, foot) in [(rig.lUp, rig.lLeg, rig.lFoot), (rig.rUp, rig.rLeg, rig.rFoot)] {
                let a = normalize(g[up].translation - g[leg].translation), b = normalize(g[foot].translation - g[leg].translation)
                knees.append(acos(simd_clamp(dot(a, b), -1, 1)) * 180 / .pi)
            }
            miss = Swift.max(miss, s.anim.supportMiss)
            left = Swift.max(left, bend(rig.lHand, rig.lFore, g))
            right = Swift.max(right, bend(rig.rHand, rig.rFore, g))
            // The ball of each foot: where it is on the ground it shouldn't move over it.
            let balls = [rig.lToe, rig.rToe].map { g[$0].translation }
            let drift = float3(strip.ahead, 0, strip.right)
            if !last.isEmpty {
                for k in 0..<2 where balls[k].y < 0.034 && last[k].y < 0.034 {
                    let v = (balls[k] - last[k]) / dt + drift
                    skate.append(length(float2(v.x, v.z)))
                }
            }
            for b in balls { low = Swift.min(low, b.y) }
            last = balls
        }
        func range(_ v: [Float]) -> Float { (v.max() ?? 0) - (v.min() ?? 0) }
        let fixed = float3(0, s.height - 0.14, 0)
        let mean = head.reduce(float3.zero, +) / Float(head.count)
        print(String(format: "%@: head %+.0f cm up, %+.0f ahead, %+.0f right of the fixed figure's, sways %.1f across %.1f up; shoulders turn %.0f°; hips bob %.1f cm; knees %.0f–%.0f°; wrists bent %.0f° left, %.0f° right; off hand short %.1f cm; foot slides %.2f m/s; ball lowest %.1f cm",
                     name, (mean.y - fixed.y) * 100, mean.x * 100, mean.z * 100, range(head.map(\.z)) * 100, range(head.map(\.y)) * 100, range(turn), range(hips.map(\.y)) * 100,
                     knees.min() ?? 0, knees.max() ?? 0, left, right, miss * 100, skate.isEmpty ? 0 : skate.reduce(0, +) / Float(skate.count), low * 100))
    }
}
