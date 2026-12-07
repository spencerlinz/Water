import Foundation
import Metal
import simd

/// `--smoke-shots <dir>`: smoke grenades' clouds (`Shaders/Smoke.msl`) without a window, on Timberfall at night (zombie
/// mode, among the lodge's lamps, the squad carrying torches) and on Timberfall by day (a 5v5 match, the same ground and
/// cabins in the sun). A cloud pops across the lodge's yard with people standing in it and behind it (the dead at night,
/// the other team by day) and a squadmate at its edge, and each view is taken down the iron sights, the holographic and
/// the digital sight, the last of which should still pick them out; then from the side, the cloud growing from the pop to
/// its full size, holding, and thinning away; from its edge and from inside it; and by day the canister lying in it, one
/// against a wall, and a smoke grenade in hand. For each picture it prints how many pixels are the digital sight's foe
/// orange and friend teal.
enum SmokeShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let W = 1600, H = 900
        var shot = 0
        // The view, found on the night map round the lodge's camp; the day map is the same ground.
        var view: (eye: float3, yaw: Float, camp: float3)?

        for night in [true, false] {
            let when = night ? "night" : "day"
            let map = GameMap(id: night ? .timberfallNight : .timberfall)
            let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
            let game = Game(map: map)
            game.playerAutopilot = false
            if night {
                game.setupRoyale(player: CharacterRoster.fallback, size: 4, players: 4, seed: 11, skill: 0.7)
            } else {
                game.setupTeams(player: CharacterRoster.fallback, name: "You")
                game.startMatch()
                game.phase = .live
                game.timeLeft = 999
                for s in game.soldiers { s.hasBomb = false }
            }
            let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
            let hud = HUD(game: game)
            hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
            let frame = RenderFrame()
            guard let me = game.player, !night || game.royale != nil else {
                print("smoke-shots: no match on \(when)'s Timberfall")
                return
            }
            func settle(_ frames: Int = 40) {
                for _ in 0..<frames { presenter.buildFrame(frame, dt: 1 / 60) }
            }
            func snap(_ name: String, hud withHUD: Bool = true) {
                renderer.ui.begin(size: float2(Float(W), Float(H)))
                if withHUD { hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw) }
                var gpu = 0.0
                if let cb = renderer.render(frame: frame, width: W, height: H) {
                    cb.commit()
                    cb.waitUntilCompleted()
                    gpu = (cb.gpuEndTime - cb.gpuStartTime) * 1000
                }
                shot += 1
                let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
                renderer.savePNG(to: path)
                var orange = 0, teal = 0
                if let px = renderer.finalPixels() {
                    for i in stride(from: 0, to: px.count, by: 4) {
                        if SmokeTest.sightOrange(px, i) { orange += 1 }
                        if SmokeTest.sightTeal(px, i) { teal += 1 }
                    }
                }
                print("saved \(path)  orange \(orange) px, teal \(teal) px, \(String(format: "%.1f", gpu)) ms on the GPU")
            }

            // Everyone stands still where they are put, out of the way until then.
            for s in game.soldiers {
                s.brain = nil
                s.vel = .zero
                if s !== me { s.pos = float3(s.pos.x, s.pos.y - 300, s.pos.z) }
            }
            let dead = game.soldiers.filter { $0.zombie != nil }
            for s in dead {
                s.alive = false
                s.anim.deathT = 100
            }
            let mate = game.soldiers.first { $0 !== me && (night ? !$0.npc && $0.squad == me.squad : $0.team == me.team) }
            let foes = night ? dead : game.soldiers.filter { $0.team != me.team }

            let w = game.world
            // The ground at a point already near it: not the top of whatever stands over it.
            func ground(_ p: float3) -> float3 { float3(p.x, w.groundHeight(at: p + float3(0, 2, 0)), p.z) }
            if view == nil, let z = game.royale?.zombies {
                // A spot near the lodge, among its lamps, with a clear view 30 m out.
                var best: (eye: float3, yaw: Float, score: Float) = (z.camp, 0, -1)
                for k in 0..<40 {
                    let a = Float(k) * 2.39996, d = 6 + Float(k) * 1.2
                    var at = z.camp + float3(cos(a) * d, 0, sin(a) * d)
                    at.y = w.groundHeight(at: at + float3(0, 40, 0))
                    let eye = at + float3(0, Body.standEye, 0)
                    guard !w.overlaps(AABB(min: at + float3(-0.4, 0.2, -0.4), max: at + float3(0.4, 1.8, 0.4))) else { continue }
                    for j in 0..<36 {
                        let yaw = Float(j) / 36 * 2 * .pi
                        let dir = float3(-sin(yaw), 0, -cos(yaw))
                        var clear = true
                        for dist in stride(from: Float(6), through: 30, by: 3) {
                            let p = at + dir * dist
                            let g = w.groundHeight(at: p + float3(0, 40, 0))
                            if abs(g - at.y) > 2.5 || !w.lineOfSight(eye, float3(p.x, g + 1.4, p.z)) || w.foliage.cover(eye, float3(p.x, g + 1.4, p.z)) > 0.1 { clear = false; break }
                        }
                        guard clear else { continue }
                        // Lamps near the middle of it make the night shots.
                        let mid = at + dir * 16
                        let light = game.map.lamps.reduce(Float(0)) { $0 + saturate(1 - length($1.position - mid) / $1.radius) }
                        if light > best.score { best = (at, yaw, light) }
                    }
                }
                print("the view: from \(best.eye) yaw \(String(format: "%.2f", best.yaw)), lamp light \(String(format: "%.2f", best.score)) on it")
                view = (best.eye, best.yaw, z.camp)
            }
            guard let v = view else {
                print("smoke-shots: no view found")
                return
            }
            let ahead = float3(-sin(v.yaw), 0, -cos(v.yaw))
            let across = float3(-ahead.z, 0, ahead.x)
            func stand(_ s: Soldier, _ p: float3, facing to: float3) {
                s.alive = true
                s.health = 100
                s.kit.downed = false
                s.anim.reset()
                s.vel = .zero
                s.onGround = true
                s.motion = Motion()
                s.zombieMind.swinging = false
                s.pos = ground(p)
                let d = to - s.pos
                s.yaw = atan2(-d.x, -d.z)
            }
            stand(me, v.eye, facing: v.eye + ahead)
            me.equip(.rifle, mag: 30, reserve: 90)
            me.slot = 0
            me.drawT = 0
            me.reloadT = 0
            // The cloud 14 m out; one of them in the middle of it, a squadmate at its edge, another of them behind it.
            let smokeAt = ground(v.eye + ahead * 14)
            func pop(_ id: UInt16, at p: float3, age: Float) {
                game.clearSmokes()
                game.presentSmoke(id: id, owner: me.id, at: p + float3(0, Game.grenadeRadius, 0), spin: 0.8)
                var t: Float = 0
                while t < age {
                    game.updateSmokes(dt: 1 / 30)
                    t += 1 / 30
                }
            }
            var people: [Soldier] = []
            if foes.count >= 2 {
                let other = foes[night ? 26 % foes.count : foes.count - 1]
                stand(foes[0], smokeAt + across * 0.4, facing: v.eye)
                stand(other, smokeAt + ahead * 5 - across * 1.2, facing: v.eye)
                for s in [foes[0], other] where s.zombie == nil {
                    s.equip(.rifle, mag: 30, reserve: 90)
                    s.slot = 0
                }
                people = [foes[0], other]
            }
            if let m = mate {
                stand(m, smokeAt - across * 1.6 + ahead * 0.5, facing: v.eye + ahead * 30)
                m.equip(.carbine, mag: 30, reserve: 90)
                m.slot = 0
            }
            func aim(at p: float3) {
                let d = p - me.eye
                me.yaw = atan2(-d.x, -d.z)
                me.pitch = asin(d.y / length(d))
            }
            func down(_ sight: Sight, _ name: String) {
                var m = GunMods()
                m.sight = sight
                me.mods[0] = m
                me.scoped = true
                me.adsT = 1
                aim(at: smokeAt + float3(0, 1.3, 0))
                settle()
                snap(name)
            }
            func thirdPerson(_ name: String, eye: float3, at point: float3, fov: Float = 0.9) {
                presenter.showViewModel = false
                settle(4)
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                frame.vmParticles.removeAll()
                frame.sightOn = 0
                let d = normalize(point - eye)
                frame.eye = eye
                frame.yaw = atan2(-d.x, -d.z)
                frame.pitch = asin(d.y)
                frame.fovY = fov
                snap(name, hud: false)
                presenter.showViewModel = true
            }

            // Down the sights, at the cloud with them in it: then the same with nobody there, for the digital sight's count.
            pop(60, at: smokeAt, age: 4)
            for sight in [Sight.iron, .holo, .digital] { down(sight, "\(when)_\(sight)") }
            let saved = people.map(\.pos) + [mate?.pos ?? .zero]
            for s in people { s.pos.y -= 300 }
            mate?.pos.y -= 300
            down(.digital, "\(when)_digital_nobody")
            for (s, q) in zip(people, saved) { s.pos = q }
            if let m = mate { m.pos = saved.last! }
            me.scoped = false
            me.adsT = 0

            // From the side, 11 m off, where nothing stands between: the nearest way round to straight across the view.
            var sideEye = smokeAt - across * 11 + float3(0, 1.7, 0)
            let middle = smokeAt + float3(0, 1.2, 0), foot = smokeAt + float3(0, 0.3, 0)
            for k in 0..<36 {
                let turn = Float((k + 1) / 2) * (k % 2 == 0 ? 1 : -1) * 0.17
                let dir = -across * cos(turn) + ahead * sin(turn)
                let at = ground(smokeAt + dir * 11)
                let eye = at + float3(0, 1.7, 0)
                guard abs(at.y - smokeAt.y) < 2, w.lineOfSight(eye, middle), w.lineOfSight(eye, foot),
                      w.foliage.cover(eye, middle) < 0.1, w.shotCast(origin: eye, dir: float3(0, 1, 0), maxT: 30) == nil,
                      !w.overlaps(AABB(min: at + float3(-0.4, 0.2, -0.4), max: at + float3(0.4, 1.8, 0.4))) else { continue }
                sideEye = eye
                print(String(format: "the side view: %.0f° round from straight across", turn * 180 / .pi))
                break
            }
            for age: Float in [0.35, 1, 2, 5, 14, 17.5] {
                pop(61, at: smokeAt, age: age)
                thirdPerson("\(when)_side_\(String(format: "%04.1f", age))s", eye: sideEye, at: smokeAt + float3(0, 1.4, 0))
            }
            // Walking into it: from its edge, and from the middle.
            pop(62, at: smokeAt, age: 5)
            thirdPerson("\(when)_edge", eye: smokeAt - ahead * 3.2 + float3(0, 1.6, 0), at: smokeAt + ahead * 4 + float3(0, 1.5, 0), fov: 1.25)
            thirdPerson("\(when)_inside", eye: smokeAt + float3(0, 1.6, 0), at: smokeAt + ahead * 4 + float3(0, 1.5, 0), fov: 1.25)
            guard !night else { continue }

            // The canister lying in it, close.
            pop(63, at: smokeAt, age: 0.2)
            thirdPerson("day_canister", eye: smokeAt - ahead * 3 + float3(0, 0.9, 0), at: smokeAt + float3(0, 0.35, 0), fov: 0.7)
            // Against a wall: the nearest the camp has round it that can be seen from off to one side.
            var wallSpot: (foot: float3, look: float3)?
            for k in 0..<72 where wallSpot == nil {
                let a = Float(k) / 72 * 2 * .pi
                let dir = float3(cos(a), 0, sin(a))
                if let hit = w.shotCast(origin: v.camp + float3(0, 1.2, 0), dir: dir, maxT: 40), hit.t > 4, abs(hit.normal.y) < 0.3 {
                    let foot = ground(hit.position - dir * 1.0)
                    let side = normalize(cross(-dir, float3(0, 1, 0)))
                    let eye = foot - dir * 9 + side * 6 + float3(0, 2.2, 0)
                    if w.lineOfSight(eye, foot + float3(0, 1, 0)) { wallSpot = (foot, -dir) }
                }
            }
            if let ws = wallSpot {
                pop(64, at: ws.foot, age: 5)
                let side = normalize(cross(ws.look, float3(0, 1, 0)))
                thirdPerson("day_wall", eye: ws.foot + ws.look * 9 + side * 6 + float3(0, 2.2, 0), at: ws.foot + float3(0, 1.3, 0))
            }
            // A smoke in hand.
            game.clearSmokes()
            me.smokes = 2
            me.grenadeInHand = GrenadeKind.smoke.rawValue
            me.drawT = 0
            aim(at: v.eye + ahead * 10 + float3(0, -0.5, 0))
            settle()
            snap("day_in_hand")
            me.grenadeInHand = 0
        }
    }
}
