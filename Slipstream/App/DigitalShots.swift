import Foundation
import Metal
import simd

/// `--digital-shots <dir> [--seed n]`: the digital sight (`Sight.digital`) beside the holographic, without a window, in zombie
/// mode on Timberfall at night and again by day. The dead stand out across the clearing at 12, 25, 45, 80 and 120 m with a
/// squadmate among them, and each view is taken down the holographic and then down the digital sight, aimed into the
/// middle of them and at the far ones; then one of the dead hidden behind cover (nothing should light up), the
/// digital sight at the hip and close on the gun, and a squadmate carrying it in third person. For each picture it
/// prints how many pixels are the sight's foe orange and its friend teal, so a holographic picture (none) and a
/// digital one can be set side by side in numbers too.
///
/// With `--pistol`, the same down a P9 with the handgun's smaller digital sight, beside its small red dot; then by day the
/// hands round the grip from either side, at the hip and aimed, for the P9 and the heavy pistol, with how far each wrist
/// bends and where the support hand is (`Headless.reportHands`).
///
/// With `--scope`, the digital scope (`Sight.digitalScope`): down the FAL beside its sniper scope and down the marksman
/// rifle beside its own scope, at night and by day, at the group and the far ones; one of the dead hidden behind cover;
/// each gun from the hip with the digital scope on it; and a squadmate carrying each in third person.
enum DigitalShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let map = GameMap(id: .timberfallNight)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.playerAutopilot = false
        let seed = RoyaleSim.arg("--seed").flatMap(UInt64.init) ?? 11
        game.setupRoyale(player: CharacterRoster.fallback, size: 4, players: 4, seed: seed, skill: 0.7)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        guard let r = game.royale, let z = r.zombies, let me = game.player else {
            print("digital-shots: no zombie match")
            return
        }
        let W = 1600, H = 900
        // The gun, and the sight the digital one is set beside: the holographic on a rifle, the small red dot on a handgun.
        let pistol = CommandLine.arguments.contains("--pistol")
        let scopes = CommandLine.arguments.contains("--scope")
        let gun: WeaponKind = pistol ? .pistol : scopes ? .fal : .rifle
        let slot = Soldier.slot(for: gun)
        let other: Sight = pistol ? .redDot : .holo
        var shot = 0
        func settle(_ frames: Int = 40) {
            for _ in 0..<frames { presenter.buildFrame(frame, dt: 1 / 60) }
        }
        /// The frame as it stands, and how many of its pixels are the sight's orange (foes, and the glow round them) and its
        /// teal (friends).
        func snap(_ name: String, hud withHUD: Bool = true) {
            renderer.ui.begin(size: float2(Float(W), Float(H)))
            if withHUD { hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw) }
            if let cb = renderer.render(frame: frame, width: W, height: H) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            shot += 1
            let path = "\(directory)/\(String(format: "%02d", shot))_\(name).png"
            renderer.savePNG(to: path)
            var orange = 0, teal = 0
            if let px = renderer.finalPixels() {
                for i in stride(from: 0, to: px.count, by: 4) {
                    let b = Int(px[i]), g = Int(px[i + 1]), rr = Int(px[i + 2])
                    if rr > 200 && g > 70 && g < 190 && b < 90 { orange += 1 }
                    if g > 150 && b > 130 && rr < 110 && abs(g - b) < 60 { teal += 1 }
                }
            }
            print("saved \(path)  orange \(orange) px, teal \(teal) px, screen on \(frame.sightOn > 0 ? "yes" : "no")")
        }

        // Everyone stands still where they are put: no brains, the pool of the dead put away until called for.
        for s in game.soldiers {
            s.brain = nil
            s.vel = .zero
            if s !== me { s.pos = float3(s.pos.x, s.pos.y - 300, s.pos.z) }
        }
        let pool = game.soldiers.filter { $0.zombie != nil }
        for s in pool {
            s.alive = false
            s.anim.deathT = 100
        }
        let mate = game.soldiers.first { !$0.npc && $0 !== me && $0.squad == me.squad }

        // A spot by the lodge with the longest clear view: the most of 12 to 120 m out seen from the eye, past trunks and
        // leaves, and level enough to stand on.
        let w = game.world
        let distances: [Float] = [12, 25, 45, 80, 120]
        var best: (eye: float3, yaw: Float, score: Int) = (z.camp, 0, -1)
        for k in 0..<40 {
            let a = Float(k) * 2.39996, d = 4 + Float(k) * 1.6
            var at = z.camp + float3(cos(a) * d, 0, sin(a) * d)
            at.y = w.groundHeight(at: at + float3(0, 40, 0))
            let eye = at + float3(0, Body.standEye, 0)
            guard !w.overlaps(AABB(min: at + float3(-0.4, 0.2, -0.4), max: at + float3(0.4, 1.8, 0.4))) else { continue }
            for j in 0..<48 {
                let yaw = Float(j) / 48 * 2 * .pi
                let dir = float3(-sin(yaw), 0, -cos(yaw))
                var score = 0
                for dist in distances {
                    let p = at + dir * dist
                    let g = w.groundHeight(at: p + float3(0, 40, 0))
                    let chest = float3(p.x, g + 1.3, p.z), head = float3(p.x, g + 1.65, p.z)
                    if abs(g - at.y) < 6, w.lineOfSight(eye, chest), w.lineOfSight(eye, head), w.foliage.cover(eye, chest) < 0.12 { score += 1 } else { break }
                }
                if score > best.score { best = (at, yaw, score) }
            }
            if best.score == distances.count { break }
        }
        print("the view: from \(best.eye) yaw \(String(format: "%.2f", best.yaw)), \(best.score) of \(distances.count) distances clear")
        let ahead = float3(-sin(best.yaw), 0, -cos(best.yaw))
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
            s.pos = float3(p.x, w.groundHeight(at: p + float3(0, 40, 0)), p.z)
            let d = to - s.pos
            s.yaw = atan2(-d.x, -d.z)
        }
        // Me, with the gun.
        stand(me, best.eye, facing: best.eye + ahead)
        me.equip(gun, mag: WeaponDef.def(gun).magazine, reserve: 90)
        me.slot = slot
        me.drawT = 0
        me.reloadT = 0
        // The dead out across the clearing, a little to either side so they are spread over the sight's window (about
        // three degrees either way of the middle), and a squadmate among them. Metres out, and metres to the right.
        let laid: [(Float, Float)] = [(12, -0.7), (25, 0.9), (45, 0), (80, 1.6), (120, -1.2)]
        let mateAt: (Float, Float) = (35, -0.75)
        var targets: [Soldier] = []
        for (i, (dist, side)) in laid.enumerated() where i < pool.count {
            let s = pool[[0, 26, 38, 1, 42][i]]
            stand(s, best.eye + ahead * dist + across * side, facing: best.eye)
            targets.append(s)
        }
        if let m = mate {
            stand(m, best.eye + ahead * mateAt.0 + across * mateAt.1, facing: best.eye + ahead * 60)
            m.equip(.carbine, mag: 30, reserve: 90)
            m.slot = 0
        }
        func aim(at p: float3) {
            let d = p - me.eye
            me.yaw = atan2(-d.x, -d.z)
            me.pitch = asin(d.y / length(d))
        }
        func chest(_ s: Soldier) -> float3 { s.pos + float3(0, 1.25 * (s.zombieLook?.scale ?? 1), 0) }
        func fit(_ sight: Sight) {
            var m = GunMods()
            m.sight = sight
            me.mods[slot] = m
        }
        func down(_ sight: Sight, _ name: String, at p: float3) {
            fit(sight)
            me.scoped = true
            me.adsT = 1
            aim(at: p)
            settle()
            snap(name)
        }
        func views(_ when: String) {
            for sight in [other, .digital] {
                down(sight, "\(when)_\(sight)_group", at: chest(targets[min(2, targets.count - 1)]))
            }
            if targets.count >= 5 {
                for sight in [other, .digital] {
                    down(sight, "\(when)_\(sight)_far", at: (chest(targets[3]) + chest(targets[4])) * 0.5)
                }
            }
        }

        // One of the dead behind cover (a trunk, a building), out of sight: nothing in the screen should light up. Found by
        // looking along the line ahead for a place where none of a grid of points over the whole body can be seen.
        func hiddenShot(_ sight: Sight, _ name: String) {
            if let hidden = pool.dropFirst(5).first {
                var spot: float3? = nil
                for k in 0..<400 where spot == nil {
                    let a = best.yaw + (Float(k % 40) - 20) * 0.03, dist = 8 + Float(k / 40) * 4
                    let p = best.eye + float3(-sin(a), 0, -cos(a)) * dist
                    let g = w.groundHeight(at: p + float3(0, 40, 0))
                    let c = float3(p.x, g + 1.3, p.z)
                    guard abs(g - best.eye.y) < 4, !w.overlaps(AABB(min: c - float3(0.4, 1.1, 0.4), max: c + float3(0.4, 0.5, 0.4))) else { continue }
                    let side = normalize(float3(-(c - me.eye).z, 0, (c - me.eye).x))
                    var seen = false
                    for dy in stride(from: Float(-1.15), through: 0.45, by: 0.2) {
                        for dx in stride(from: Float(-0.5), through: 0.5, by: 0.125) where !seen {
                            if w.lineOfSight(me.eye, c + float3(0, dy, 0) + side * dx) { seen = true }
                        }
                    }
                    if !seen { spot = p }
                }
                if let p = spot {
                    for s in targets { s.pos.y -= 300 }
                    mate?.pos.y -= 300
                    stand(hidden, p, facing: best.eye)
                    print("one of the dead hidden \(String(format: "%.1f", length(p - best.eye))) m out")
                    down(sight, name, at: chest(hidden))
                    hidden.pos.y -= 300
                    hidden.alive = false
                    for (i, (dist, side)) in laid.enumerated() where i < targets.count { stand(targets[i], best.eye + ahead * dist + across * side, facing: best.eye) }
                    if let m = mate { stand(m, best.eye + ahead * mateAt.0 + across * mateAt.1, facing: best.eye + ahead * 60) }
                } else {
                    print("no hidden spot found")
                }
            }
        }

        let night = game.map.environment
        let day = GameMap(id: .timberfall).environment
        if scopes {
            func light(day isDay: Bool) {
                let e = isDay ? day : night
                game.map.environment = e
                renderer.apply(environment: e, area: map.playArea)
            }
            func label(_ s: Sight) -> String { s == .iron ? "own" : "\(s)" }
            for kind in [WeaponKind.fal, .marksman] {
                let name = kind == .fal ? "fal" : "marksman"
                me.equip(kind, mag: WeaponDef.def(kind).magazine, reserve: 30)
                me.slot = 0
                me.drawT = 0
                // The scope each gun comes to the gunsmith with: the FAL's sniper scope, the marksman rifle's own.
                let plain: Sight = kind == .fal ? .sniper : .iron
                for isDay in [false, true] {
                    light(day: isDay)
                    let when = isDay ? "day" : "night"
                    for sight in [plain, .digitalScope] {
                        down(sight, "\(when)_\(name)_\(label(sight))_group", at: chest(targets[min(2, targets.count - 1)]))
                    }
                    if targets.count >= 5 {
                        for sight in [plain, .digitalScope] {
                            down(sight, "\(when)_\(name)_\(label(sight))_far", at: (chest(targets[3]) + chest(targets[4])) * 0.5)
                        }
                    }
                    if !isDay && kind == .fal { hiddenShot(.digitalScope, "night_fal_digitalScope_hidden") }
                    fit(.digitalScope)
                    me.scoped = false
                    me.adsT = 0
                    aim(at: chest(targets[min(1, targets.count - 1)]))
                    settle()
                    snap("\(when)_\(name)_digitalScope_hip")
                    guard isDay else { continue }
                    if kind == .fal {
                        // Coming up to the eye, before the scope's picture takes over: the eyepiece should be in the
                        // middle of the view, each scope.
                        for sight in [plain, .digitalScope] {
                            fit(sight)
                            me.scoped = true
                            me.adsT = Soldier.scopeShownAt - 0.05
                            settle()
                            snap("day_fal_\(label(sight))_rising", hud: false)
                        }
                        me.scoped = false
                        me.adsT = 0
                    } else {
                        // Loading: the bolt drawn back and a round going in, under the digital scope's rail.
                        fit(.digitalScope)
                        me.reloadT = me.reloadTime * 0.4
                        settle(2)
                        let fov = frame.vmFovY
                        frame.vmFovY = fov * 0.6
                        snap("day_marksman_digitalScope_loading", hud: false)
                        me.reloadT = 0
                        settle()
                    }
                }
            }
            // Third person, by day: a squadmate carrying each gun with the digital scope, from its side and close on it.
            if let m = mate {
                light(day: true)
                presenter.showViewModel = false
                for kind in [WeaponKind.fal, .marksman] {
                    var mods = GunMods()
                    mods.sight = .digitalScope
                    stand(m, best.eye + ahead * 3, facing: best.eye + ahead * 3 + across)
                    m.equip(kind, mag: WeaponDef.def(kind).magazine, reserve: 30, mods: mods)
                    m.slot = 0
                    m.drawT = 0
                    let c = m.pos + float3(0, 1.3, 0)
                    let fwd = viewForward(yaw: m.yaw, pitch: 0), right = float3(cos(m.yaw), 0, -sin(m.yaw))
                    for (view, eye, at, fov) in [("carry", c + right * 1.4 + fwd * 0.6 + float3(0, 0.15, 0), c + fwd * 0.2, Float(0.55)),
                                                 ("close", c - right * 0.9 + fwd * 0.45 + float3(0, 0.2, 0), c + fwd * 0.35 + float3(0, 0.05, 0), Float(0.3))] {
                        me.pos = at + float3(0, -4.5, 0)
                        settle(45)
                        frame.vmItems.removeAll()
                        frame.vmSkins.removeAll()
                        frame.vmParticles.removeAll()
                        frame.sightOn = 0
                        frame.sightFullView = false
                        let d = normalize(at - eye)
                        frame.eye = eye
                        frame.yaw = atan2(-d.x, -d.z)
                        frame.pitch = asin(d.y)
                        frame.fovY = fov
                        snap("day_tp_\(kind == .fal ? "fal" : "marksman")_\(view)", hud: false)
                    }
                }
                presenter.showViewModel = true
            }
            return
        }

        views("night")
        hiddenShot(.digital, "night_digital_hidden")

        // At the hip, the screen still on; and close on the gun, each sight.
        fit(.digital)
        me.scoped = false
        me.adsT = 0
        aim(at: chest(targets[min(1, targets.count - 1)]))
        settle()
        snap("night_digital_hip")
        let fov = Presenter.viewModelFov
        for sight in [other, .digital] {
            fit(sight)
            me.scoped = true
            me.adsT = 1
            aim(at: chest(targets[min(1, targets.count - 1)]))
            settle()
            frame.vmFovY = fov * 0.35 * .pi / 180
            snap("night_\(sight)_close", hud: false)
        }

        // By day.
        game.map.environment = day
        renderer.apply(environment: day, area: map.playArea)
        views("day")
        fit(.digital)
        me.scoped = false
        me.adsT = 0
        aim(at: chest(targets[min(1, targets.count - 1)]))
        settle()
        snap("day_digital_hip")
        fit(.digital)
        me.scoped = true
        me.adsT = 1
        settle()
        frame.vmFovY = fov * 0.35 * .pi / 180
        snap("day_digital_close", hud: false)
        fit(other)
        settle()
        frame.vmFovY = fov * 0.35 * .pi / 180
        snap("day_\(other)_close", hud: false)

        if pistol {
            // The grip with the sight on, by day: the hands from either side, at the hip and aimed, for each handgun, and
            // how far each wrist bends (straight is right) and whether the support hand is under the fist.
            for (kind, label) in [(WeaponKind.pistol, "pistol"), (.heavyPistol, "heavy")] {
                var mods = GunMods()
                mods.sight = .digital
                me.equip(kind, mag: WeaponDef.def(kind).magazine, reserve: 30, mods: mods)
                me.drawT = 0
                for aimed in [false, true] {
                    me.scoped = aimed
                    me.adsT = aimed ? 1 : 0
                    aim(at: chest(targets[min(2, targets.count - 1)]))
                    settle()
                    let state = "\(label)_\(aimed ? "aimed" : "hip")"
                    Headless.reportHands(state, presenter: presenter, rig: renderer.rig)
                    if kind == .heavyPistol { snap("day_\(state)_digital") }
                    guard let vm = presenter.viewModelHands else { continue }
                    let saved = (frame.eye, frame.yaw, frame.pitch, frame.vmFovY)
                    for (view, offset) in [("left", float3(0, 0.03, -0.42)), ("right", float3(0, 0.03, 0.42))] {
                        // The middle of the gun and its sight, so the sight is seen standing on the slide over the hands.
                        let focus = float3(0.03, 0.0, 0)
                        let eye = vm.gun.transformPoint(focus + offset), target = vm.gun.transformPoint(focus)
                        let d = normalize(target - eye)
                        frame.eye = eye
                        frame.yaw = atan2(-d.x, -d.z)
                        frame.pitch = simd_clamp(asin(d.y), -1.45, 1.45)
                        frame.vmFovY = 0.62
                        snap("day_grip_\(state)_\(view)", hud: false)
                    }
                    (frame.eye, frame.yaw, frame.pitch, frame.vmFovY) = saved
                }
            }
            me.equip(gun, mag: WeaponDef.def(gun).magazine, reserve: 90)
            me.slot = slot
        }

        // Third person: the squadmate carrying the gun with the digital sight, and aiming it, close by.
        if let m = mate {
            var mods = GunMods()
            mods.sight = .digital
            stand(m, best.eye + ahead * 3, facing: best.eye + ahead * 3 + across)
            m.equip(gun, mag: WeaponDef.def(gun).magazine, reserve: 90, mods: mods)
            m.slot = slot
            m.drawT = 0
            presenter.showViewModel = false
            func thirdPerson(_ name: String, eye: float3, at point: float3, fov: Float = 0.55) {
                me.pos = point + float3(0, -4.5, 0)
                settle(45)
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
            }
            let c = m.pos + float3(0, 1.3, 0)
            let fwd = viewForward(yaw: m.yaw, pitch: 0), right = float3(cos(m.yaw), 0, -sin(m.yaw))
            thirdPerson("day_tp_carry", eye: c + right * 1.4 + fwd * 0.6 + float3(0, 0.15, 0), at: c + fwd * 0.2)
            m.scoped = true
            m.adsT = 1
            m.anim.aimShown = 1
            thirdPerson("day_tp_aim", eye: c - right * 1.2 + fwd * 0.5 + float3(0, 0.3, 0), at: c + fwd * 0.3 + float3(0, 0.25, 0))
            game.map.environment = night
            renderer.apply(environment: night, area: map.playArea)
            thirdPerson("night_tp_aim", eye: c - right * 1.2 + fwd * 0.5 + float3(0, 0.3, 0), at: c + fwd * 0.3 + float3(0, 0.25, 0))
            presenter.showViewModel = true
        }
    }
}
