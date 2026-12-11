import Foundation
import simd

// The scenes of the Mech Killstreak film (`KillstreakFilm`): what each sets up and films, on downtown Austin, whole at the
// start and coming down as it goes. Most are on Congress Avenue (x = 0, running north to the Capitol at -z). Nothing
// is put back between scenes: what one brings down stays down, so they are filmed in the film's order. The two views
// of the whole city come back again and again from the very same place: over the lake (`cityCam`) and down the avenue
// (`streetCam`).

private func cam(_ eye: float3, _ target: float3, _ fov: Float = 50, roll: Float = 0) -> DirectedCamera {
    DirectedCamera(eye: eye, target: target, fov: fov, roll: roll)
}
private func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
private func easeOut(_ x: Float) -> Float { let c = saturate(x); return 1 - (1 - c) * (1 - c) }
private func mixf(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
private func mix3(_ a: float3, _ b: float3, _ t: Float) -> float3 { a + (b - a) * t }
private func ahead(_ yaw: Float) -> float3 { float3(-sin(yaw), 0, -cos(yaw)) }
private func rightOf(_ yaw: Float) -> float3 { float3(cos(yaw), 0, -sin(yaw)) }
private let up = float3(0, 1, 0)
/// The middle of a mech's hull, where the camera looks and the guns are aimed.
private func chest(_ m: Mech) -> float3 { m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist + 0.4 * Mech.size, 0) }

extension TrailerStage {
    var structure: CityStructure { map.city!.structure! }

    /// The building (a tower, or not) nearest a point.
    func building(near x: Float, _ z: Float, tower: Bool = true) -> Int32 {
        let s = structure
        let d = { (b: Int) -> Float in length(float2(s.buildings[b].center.x - x, s.buildings[b].center.z - z)) }
        return Int32(s.buildings.indices.filter { s.buildings[$0].tower == tower && !s.buildings[$0].piece && !s.buildings[$0].bridge }.min { d($0) < d($1) } ?? 0)
    }

    /// Takes the feet out from under a building, as enough rockets do: it groans, and all of it above comes down.
    func topple(_ b: Int32) {
        let s = structure, bd = s.buildings[Int(b)], down = world.damage.current.down
        let foot = bd.parts.filter { id in
            let i = s.info(id)
            return i.storey == 0 && (bd.tower ? i.kind == .block : i.kind == .pier) && !down.contains(id) && s.bounds(id).min.x <= s.bounds(id).max.x
        }
        guard !foot.isEmpty else { return }
        game.bringDown(b, bd.tower ? Array(foot.prefix(Int(Float(foot.count) * (1 - SupportGraph.towerHold)) + 1)) : foot, by: -1)
    }

    /// Rockets into the foot of a building, on the side that faces `from`.
    func rocketFoot(_ b: Int32, from: float3, count: Int = 4) {
        let bd = structure.buildings[Int(b)]
        for i in 0..<count {
            let k = Float(i) / Float(Swift.max(count - 1, 1))
            let near = float3(simd_clamp(from.x, bd.x0, bd.x1), bd.base + 2 + 5 * k, simd_clamp(from.z, bd.z0, bd.z1))
            let alongX = abs(near.x - from.x) < abs(near.z - from.z)
            let at = near + (alongX ? float3((k - 0.5) * (bd.x1 - bd.x0) * 0.7, 0, 0) : float3(0, 0, (k - 0.5) * (bd.z1 - bd.z0) * 0.7))
            let start = at + normalize(from + float3(0, 8, 0) - at) * (24 + 14 * k)
            projectileFrom(start, at: at)
        }
    }

    /// Plays on unseen and unheard, for what is falling to land.
    func settle(_ seconds: Float) {
        let keep = (game.onSound, listening, boostBlasts)
        game.onSound = nil
        listening = false
        boostBlasts = false
        var t: Float = 0
        while t < seconds {
            step(1 / 30)
            t += 1 / 30
        }
        (game.onSound, listening, boostBlasts) = keep
    }

    /// What a long fight leaves of a stretch of city, unseen: rockets all over the fronts of its buildings (which hole
    /// them, and bring some down), and its cars blown up.
    func bombard(x: ClosedRange<Float>, z: ClosedRange<Float>, rockets: Int, cars: Int) {
        let s = structure
        let area = AABB(min: float3(x.lowerBound, -50, z.lowerBound), max: float3(x.upperBound, 300, z.upperBound))
        let list = s.buildings(near: area).filter { !s.buildings[Int($0)].piece && !s.buildings[Int($0)].bridge }
        var rng = SplitMix(UInt64(rockets) &* 977 &+ 13)
        if !list.isEmpty {
            let keep = (game.onSound, listening, boostBlasts)
            (game.onSound, listening, boostBlasts) = (nil, false, false)
            for i in 0..<rockets {
                let bd = s.buildings[Int(list[rng.int(list.count)])]
                let face = rng.int(4), k = rng.range(0.1, 0.9)
                let y = bd.base + rng.range(1, Swift.min(Swift.max(bd.roofTop - bd.base, 4), 14))
                let (p, n): (float3, float3) = face == 0 ? (float3(bd.x0, y, mixf(bd.z0, bd.z1, k)), float3(-1, 0, 0))
                    : face == 1 ? (float3(bd.x1, y, mixf(bd.z0, bd.z1, k)), float3(1, 0, 0))
                    : face == 2 ? (float3(mixf(bd.x0, bd.x1, k), y, bd.z0), float3(0, 0, -1)) : (float3(mixf(bd.x0, bd.x1, k), y, bd.z1), float3(0, 0, 1))
                game.projectiles.append(Projectile(kind: .mechRocket, pos: p + n * 7, vel: -n * Mech.rocketSpeed, shooter: cast(0).id, mech: -1, life: 1))
                if i % 4 == 3 { step(1 / 30) }
            }
            settle(1)
            (game.onSound, listening, boostBlasts) = keep
        }
        if let field = map.city?.cars {
            var left = cars
            for c in field.cars where left > 0 && world.damage.current.wrecks[c.prop] == nil {
                let p = c.bounds.center
                guard x.contains(p.x), z.contains(p.z), rng.chance(0.7) else { continue }
                game.blowCar(c.prop, by: nil)
                left -= 1
            }
        }
    }

    /// Smoke going up from where something came down, a step at a time.
    func plume(_ p: float3, _ scale: Float) {
        guard randf(0, 1) < 0.22 else { return }
        let g = randf(0.03, 0.09)
        let o = float3(randf(-1, 1), 0, randf(-1, 1)) * 7 * scale
        TrailerFX.particle(self, p + o, vel: float3(randf(1.5, 4), randf(6, 11), randf(-2, 1)) * scale, life: randf(9, 14), size: randf(5, 9) * scale,
                           growth: 1.5 * scale, color: float4(g * 1.05, g, g * 0.97, 0.26), gravity: -0.06, drag: 0.1)
        if randf(0, 1) < 0.35 {
            TrailerFX.particle(self, p + o * 0.4, vel: float3(0, randf(3, 7), 0), life: randf(0.5, 1.1), size: randf(2, 4) * scale, growth: 2,
                               color: float4(2.2, 0.85, 0.2, 0), drag: 1)
        }
    }

    /// The dust of something huge coming down, rolling out along the ground from round it, a step at a time.
    func rollingDust(_ p: float3, round r: Float, count: Int = 7, speed: Float = 16) {
        for _ in 0..<count {
            // (Its colour times how thick it is, as the particles have it.)
            let a = randf(0, 2 * .pi), d = float3(cos(a), 0, sin(a)), g = randf(0.28, 0.4) * 0.34
            TrailerFX.particle(self, p + d * r * randf(0.5, 1) + float3(0, randf(0.5, 5), 0), vel: d * randf(0.4, 1) * speed + float3(0, randf(1, 6), 0),
                               life: randf(4, 7.5), size: randf(4, 8), growth: randf(1.2, 2.2), color: float4(g, g * 0.92, g * 0.82, 0.34), gravity: -0.04, drag: 0.42)
        }
    }

    /// A fighter: the `i`th of the cast in a mech of `kind` with every upgrade at `mark`, standing at (x, z).
    @discardableResult
    func fighter(_ key: String, _ i: Int, _ kind: Mech.Kind, _ x: Float, _ z: Float, yaw: Float, mark: Int = 1, tide: Bool = false) -> Mech {
        let s = cast(i)
        let m = mech(at: at(x, z), yaw: yaw, squad: s.squad, owner: s.id, kind: kind)
        m.pos.y = game.mechGround(float3(x, (world.terrain?.height(x, z) ?? 0) + 22, z))
        let l = Mech.Loadout.every(kind, at: mark)
        m.features = l.features
        m.marks = l.marks
        m.tide = tide
        m.health = m.maxHealth
        m.dashes = m.dashCharges
        if m.isPhasm { m.phasm.clusters = m.clusterCarry }
        pilot(s, m)
        mechIDs[key] = m.id
        return m
    }
    func m(_ key: String) -> Mech? { game.mech(mechIDs[key]) }

    /// The `i`th of the cast turns their mech on a point, and whatever else the command says.
    func turn(_ i: Int, _ key: String, on target: float3, _ build: (inout UserCmd) -> Void = { _ in }) {
        guard let m = m(key) else { return }
        let a = Mech.aim(at: target, from: m, yaw: m.yaw)
        var c = UserCmd(yaw: a.yaw, pitch: a.pitch)
        build(&c)
        commands[cast(i).id] = c
    }
    /// Or simply faces this way.
    func face(_ i: Int, _ yaw: Float, _ pitch: Float = -0.05, _ build: (inout UserCmd) -> Void = { _ in }) {
        var c = UserCmd(yaw: yaw, pitch: pitch)
        build(&c)
        commands[cast(i).id] = c
    }
    /// The nearest place along the street to `z` for a mech to be filmed, from `reach` metres off at this bearing (0
    /// north, turning east), and from as much as `swing` either side of it: in the sun from its knees to its head, no car
    /// under it, no tree or street light in the way.
    func stand(near z: Float, bearing: Float, swing: Float = 0, reach: Float, x xs: [Float] = [0, -4, 4, -8, 8], within: Float = 120, sunny: Bool = true,
               room: Float = 10) -> float3 {
        let sun = normalize(map.environment.sunDirection)
        let trees = (map.city?.trees ?? []).filter { abs($0.position.x) < 90 && abs($0.position.z - z) < within + 60 }
        let down = world.damage.current.down
        let lights = structure.lights.all.filter { abs($0.foot.x) < 90 && abs($0.foot.z - z) < within + 60 && !down.contains($0.part) }
        let cars = (map.city?.cars.cars ?? []).filter { world.damage.current.wrecks[$0.prop] == nil }.map(\.bounds.center)
        func clear(_ x: Float, _ z: Float, _ sunny: Bool) -> Bool {
            for b in swing > 0 ? [bearing - swing, bearing, bearing + swing] : [bearing] where !seen(x, z, float2(sin(b), -cos(b))) { return false }
            return !sunny || ([3, 8, 13] as [Float]).allSatisfy { world.raycast(origin: at(x, z, up: $0), dir: sun, maxT: 420) == nil }
        }
        func seen(_ x: Float, _ z: Float, _ way: float2) -> Bool {
            let p = float2(x, z)
            func off(_ q: float3) -> Float {
                let d = float2(q.x, q.z) - p
                return length(d - way * simd_clamp(dot(d, way), 0, reach))
            }
            if cars.contains(where: { length(float2($0.x, $0.z) - p) < room }) { return false }
            if trees.contains(where: { off($0.position) < CityModel.treeRadius($0) + 1.5 }) { return false }
            if lights.contains(where: { off($0.foot) < ($0.height > 5.5 ? 12 : 5) }) { return false }
            let eye = at(x, z, up: 3) + float3(way.x, 0, way.y) * reach
            for h: Float in [3, 12] {
                let to = at(x, z, up: h) - eye
                if let hit = world.raycast(origin: eye, dir: normalize(to), maxT: length(to)), hit.t < length(to) - 1 { return false }
            }
            return true
        }
        for lit in sunny ? [true, false] : [false] {
            for d in stride(from: Float(0), through: within, by: 2) {
                for side in d == 0 ? [Float(1)] : [1, -1] {
                    for x in xs where clear(x, z + side * d, lit) {
                        if Trailer.debug { print("    \(shot.name): stood at (\(x), \(z + side * d))\(lit ? ", in the sun" : "")") }
                        return at(x, z + side * d)
                    }
                }
            }
        }
        if Trailer.debug { print("    \(shot.name): nowhere to stand") }
        return at(xs[0], z)
    }
    /// The way a mech faces for a camera at this bearing from it (0 north, turning east) to see it from `round` its front.
    func yaw(seenFrom bearing: Float, round: Float) -> Float { -(bearing - round) }

    /// A mech blown apart.
    func blow(_ key: String, by i: Int) {
        guard let m = m(key), m.states.wreckT < 0 || !m.wrecked else { return }
        TrailerFX.mechBlast(self, m)
        kick(1, flash: 0.6)
        cue("thud", 1)
        game.wreckMech(m, by: cast(i), now: true)
    }
    /// Whether the clock has passed `at` for the first time.
    func once(_ key: String, _ t: Float, at: Float) -> Bool { press(key, t, at: at) }
    /// The game time at which the shot has been on screen for `tau` seconds.
    func when(_ tau: Float) -> Float { shot.gameTime(at: tau) }
}

enum KillstreakScenes {
    static var all: [TrailerScene] {
        [city, cityFall, cityCascade, cityWipe, street, streetRuin, streetWipe, lookUp, overpassWhole, arrive, march] + roster
            + [volley, sword, wreck, towerFall, rampage, snipeCharge, snipeShot, sneak, overpassFall, shop] + upgrades
            + [domeOut, domeIn, buyBack, wiped, tide, towerBig, ruinRun, hudFight, last, hero]
    }

    // MARK: the two views of it all

    /// Over the lake, all of downtown before it: `u` from 0 to 1, a slow way in.
    static func cityCam(_ u: Float) -> DirectedCamera {
        cam(mix3(float3(-78, 190, 620), float3(-52, 170, 560), u), mix3(float3(-12, 68, -60), float3(-12, 64, -60), u), 40)
    }
    /// Down the avenue to the Capitol.
    static func streetCam(_ st: TrailerStage, _ u: Float) -> DirectedCamera {
        let y = (st.world.terrain?.height(0, 40) ?? 0) + 12
        return cam(mix3(float3(2, y, 46), float3(1, y - 1, 28), u), float3(0, y + 12, -300), 54)
    }

    /// Where the towers that come down in the city's shots stood: what smokes after.
    static func smoulder(_ st: TrailerStage) -> [(float3, Float)] {
        let down = st.world.damage.current.down
        return st.structure.buildings.filter { bd in
            bd.tower && bd.parts.contains { down.contains($0) } && bd.center.z > -320
        }.map { bd in (float3(bd.center.x, bd.base + 4, bd.center.z), Swift.min(2.2, 0.8 + (bd.roofTop - bd.base) / 120)) }
    }
    private static var smoke: [(float3, Float)] = []

    static let city = TrailerScene(name: "city", setup: { _ in }, camera: { _, time in cityCam(time.u * 0.8) }, sound: 0.5, ambience: { _, _ in (0.3, nil) }, still: 0.4)

    /// The same, the glass tower on the shore coming down.
    static let cityFall = TrailerScene(name: "city_fall", setup: { st in
        smoke = smoulder(st)
        st.topple(st.building(near: -130, 164))
    }, direct: { st, t in
        for (p, k) in smoke { st.plume(p, k) }
        if t > 0 { st.rollingDust(st.at(-130, 160), round: 26, count: 6, speed: 24) }
    }, camera: { _, time in cityCam(0.2 + time.u * 0.3) }, speed: { _ in 2.4 }, preroll: 1.9, still: 0.8, carriesOn: true)

    /// The same: one tower after another.
    static let cityCascade = TrailerScene(name: "city_cascade", setup: { st in
        smoke = smoulder(st)
        st.topple(st.building(near: 45, 165))
    }, direct: { st, t in
        let order: [(Float, Float, Float)] = [(-0.7, -46, 82), (0.1, 122, 85), (0.9, -60, 181), (1.5, 125, 165), (2.3, -120, 80), (3.0, 212, -14), (3.6, -298, -6)]
        for (i, o) in order.enumerated() {
            if st.once("t\(i)", t, at: o.0) { st.topple(st.building(near: o.1, o.2)) }
            if t > o.0 + 2.2, t < o.0 + 4.2 { st.rollingDust(st.at(o.1, o.2), round: 24, count: 3, speed: 24) }
        }
        for (p, k) in smoke { st.plume(p, k) }
        st.kick(0.2)
    }, camera: { _, time in cityCam(0.1 + time.u * 0.5) }, speed: { _ in 2.2 }, preroll: 1.2, still: 0.75)

    /// And as it ends, beside how it began.
    static let cityWipe = TrailerScene(name: "city_wipe", setup: { st in
        let s = st.structure
        for b in s.buildings.indices where s.buildings[b].tower && s.buildings[b].roofTop - s.buildings[b].base > 44 {
            let c = s.buildings[b].center
            // All but a few, left standing over the rest.
            if c.x > -440, c.x < 340, c.z > -270, b % 7 != 3 { st.topple(Int32(b)) }
        }
        st.settle(12)
        st.bombard(x: -260...260, z: 20...200, rockets: 60, cars: 24)
        st.settle(14)
        smoke = smoulder(st)
        print("    \(smoke.count) towers down or broken, \(st.world.damage.current.down.count) parts")
        smoke = smoke.enumerated().filter { $0.offset % 4 == 1 }.map(\.element)
    }, direct: { st, t in
        for (p, k) in smoke { st.plume(p, k) }
    }, camera: { _, time in cityCam(time.u) }, preroll: 11, still: 0.95, wipe: ("city", { time in wipeEdge(time) }))

    /// Where the wipe has got to: all of it as it was, then across.
    static func wipeEdge(_ time: ShotTime) -> Float { 1 - ease((time.tau - time.length * 0.2) / (time.length * 0.5)) }

    static let street = TrailerScene(name: "street", setup: { _ in }, camera: { st, time in streetCam(st, time.u) }, sound: 0.5, ambience: { _, _ in (0.2, nil) }, still: 0.4)

    /// The avenue half way through: one side of it down.
    static let streetRuin = TrailerScene(name: "street_ruin", setup: { st in
        st.topple(st.building(near: -42, -83))
        st.settle(9)
        st.bombard(x: -45...45, z: -260...(-40), rockets: 70, cars: 30)
        st.settle(3)
        smoke = [(st.at(36, -80), 0.5), (st.at(-34, -80), 0.5), (st.at(6, -170), 0.3)]
        st.fighter("a", 0, .anvil, 5, -40, yaw: 0, mark: 2)
        st.fighter("b", 3, .standard, -2, -150, yaw: .pi, mark: 1)
    }, direct: { st, t in
        for (p, k) in smoke { st.plume(p, k) }
        if let b = st.m("b") { st.turn(0, "a", on: chest(b)) { $0.fire = true; $0.grenade = t > 0.1 && t < 0.2 } }
        if let a = st.m("a") { st.turn(3, "b", on: chest(a)) { $0.fire = true; $0.strafe = sin(t * 2) } }
    }, camera: { st, time in streetCam(st, 0.2 + time.u * 0.5) }, preroll: 5, still: 0.5)

    static let streetWipe = TrailerScene(name: "street_wipe", setup: { st in
        for z in [-188, -242, -326] as [Float] { st.topple(st.building(near: -60, z)) }
        st.settle(8)
        st.bombard(x: -60...75, z: -420...30, rockets: 160, cars: 40)
        st.settle(6)
        smoke = [(st.at(36, -80), 0.6), (st.at(-34, -80), 0.6), (st.at(-50, -210), 0.7), (st.at(20, -280), 0.5), (st.at(60, -30), 0.5)]
        for p in [st.at(9, 10), st.at(-8, -20), st.at(11, -120)] { st.game.effects.addFire(at: p, size: 2, life: 30) }
    }, direct: { st, t in
        for (p, k) in smoke { st.plume(p, k) }
    }, camera: { st, time in streetCam(st, time.u) }, preroll: 8, still: 0.95, wipe: ("street", { time in wipeEdge(time) }))

    /// Looking up between the towers.
    static let lookUp = TrailerScene(name: "look_up", setup: { _ in }, camera: { st, time in
        let eye = st.at(-6, -8, up: 1.6)
        let a = mixf(0.15, 0.5, time.u)
        return cam(eye, eye + float3(sin(a) * 60, 78, -cos(a) * 75), 72, roll: mixf(-0.06, 0.04, time.u))
    }, sound: 0.5, ambience: { _, _ in (0.25, nil) })

    /// The highway on its columns.
    static let overpassWhole = TrailerScene(name: "overpass", setup: { _ in }, camera: { st, time in
        let eye = float3(648, 47, -196) + float3(-6, -1, 6) * time.u
        return cam(eye, float3(552, 25, -78), 50)
    }, sound: 0.5, ambience: { _, _ in (0.3, nil) })

    // MARK: they come down

    /// One after another, on the music's hits, onto the avenue.
    static let arrive = TrailerScene(name: "arrive", setup: { st in
        for (key, kind, x, z, tau) in [("a", Mech.Kind.standard, Float(0), Float(-62), Float(0.03)), ("b", .anvil, -9, -44, 0.955), ("c", .cleric, 10, -34, 1.9)] {
            st.game.mechSerial += 1
            let m = Mech(id: st.game.mechSerial, owner: st.cast(0).id, squad: 0, at: st.at(x, z), yaw: 0, kind: kind)
            m.features = Mech.startingFeatures(kind)
            m.pos.y = st.game.mechGround(st.at(x, z, up: 1))
            m.dropT = st.when(tau) + 0.6
            st.game.mechs.append(m)
            st.mechIDs[key] = m.id
        }
    }, direct: { st, t in
        for key in ["a", "b", "c"] {
            guard let m = st.m(key) else { continue }
            if !m.landed {
                if m.dropT < 1.2 { TrailerFX.trail(st, at: m.shownPos + float3(0, 2, 0), heat: 0.8) }
            } else if st.once("landed\(key)", t, at: -10) {
                st.kick(1.0, flash: key == "a" ? 0.5 : 0.25)
                st.cue("thud", 1)
                TrailerFX.dustRing(st, at: m.pos, radius: 6, count: 70)
                TrailerFX.fireball(st, at: m.pos + float3(0, 1.5, 0), radius: 2.2)
            }
        }
    }, camera: { st, time in
        let eye = st.at(-6, -104, up: 1.0) + float3(0, 0.4, 5) * ease(time.u)
        return cam(eye, st.at(1, -56, up: 10), 58)
    }, preroll: 0.6, still: 0.55)

    /// Up the avenue at a run, the street lights going down before them.
    static let march = TrailerScene(name: "march", setup: { st in
        let lights = st.structure.lights.all.filter { abs($0.foot.x) < 18 && $0.foot.z < -84 && $0.foot.z > -140 && !st.world.damage.current.down.contains($0.part) }
        for l in st.structure.lights.all where abs(l.foot.x) < 20 && l.foot.z < 60 && l.foot.z > -220 { if Trailer.debug { print("    light \(l.kind) (\(l.foot.x), \(l.foot.z)) \(l.height) m") } }
        let first = lights.max { $0.foot.z < $1.foot.z }
        let lx = first?.foot.x ?? -14
        st.marks["lights"] = float3(lx, 0, first?.foot.z ?? -100)
        st.fighter("a", 0, .anvil, 14.2, -90, yaw: 0)
        st.fighter("b", 1, .standard, 1, -82, yaw: 0)
        st.fighter("c", 2, .cleric, -12, -84, yaw: 0)
        _ = lx
    }, direct: { st, t in
        for i in 0..<3 { st.face(i, 0, -0.02) { $0.forward = 1; $0.sprint = i != 2 || true } }
        for key in ["a", "b"] { if let m = st.m(key) { st.footfalls(m, key: key, from: st.frame.eye, strength: 0.45) } }
    }, camera: { st, time in
        let eye = st.at(1, -152, up: 1.8) + float3(0, 0.3, -3) * time.u
        return cam(eye, float3(4.5, eye.y + 6.2, -112), 56)
    }, preroll: 0.5, still: 0.5)

    // MARK: the five

    /// Where the sun is, east of north: what is filmed from here is lit.
    static let sunSide: Float = 0.45
    private static func rosterScene(_ kind: Mech.Kind, _ name: String, round: Float = 0.5, sunny: Bool = true, preroll: Float = 0.4, speed: @escaping (Float) -> Float = { _ in 1 },
                                    still: Float = 0.55, at p: (x: Float, z: Float) = (-2, 100), setup: ((TrailerStage, Mech) -> Void)? = nil,
                                    act: @escaping (TrailerStage, Float, Mech) -> Void,
                                    camera: @escaping (TrailerStage, ShotTime, Mech) -> DirectedCamera) -> TrailerScene {
        TrailerScene(name: name, setup: { st in
            let m = st.fighter("m", 0, kind, p.x, p.z, yaw: st.yaw(seenFrom: sunSide, round: round), mark: 1)
            if sunny {
                m.pos = st.stand(near: p.z, bearing: sunSide, swing: 0.16, reach: 36)
                m.pos.y = st.game.mechGround(m.pos + up * 14)
            }
            st.marks["from"] = m.pos
            setup?(st, m)
        }, direct: { st, t in
            if let m = st.m("m") { act(st, t, m) }
        }, camera: { st, time in
            guard let m = st.m("m") else { return cam(st.at(0, -60, up: 5), st.at(0, -20, up: 8)) }
            return camera(st, time, m)
        }, speed: speed, preroll: preroll, still: still)
    }

    static let roster: [TrailerScene] = [
        rosterScene(.standard, "who_mech", round: 0.55, act: { st, t, m in
            st.face(0, st.yaw(seenFrom: sunSide, round: 0.55) - 0.1 * t, 0.03) { $0.fire = t > 0.25; $0.grenade = t > 1.95 && t < 2.05 }
            if m.firing { st.kick(0.16) }
        }, camera: { _, time, m in
            let a = sunSide + mixf(0.16, -0.12, ease(time.u))
            return cam(m.pos + float3(sin(a), 0, -cos(a)) * 27 + up * 2.2, chest(m) - up * 1.6, 46)
        }),
        rosterScene(.anvil, "who_anvil", round: -0.5, act: { st, t, m in
            st.face(0, st.yaw(seenFrom: sunSide, round: -0.5), 0.0) { $0.fire = t > 0.1; $0.grenade = t > 0.5 && t < 0.6 }
            if m.firing { st.kick(0.14) }
        }, camera: { _, time, m in
            let a = sunSide + mixf(-0.14, 0.1, time.u)
            return cam(m.pos + float3(sin(a), 0, -cos(a)) * 25 + up * 1.6, chest(m) - up * 1.4, 48)
        }),
        rosterScene(.sylvara, "who_sylvara", sunny: false, preroll: 1.5, at: (0, 40), act: { st, t, m in
            m.fuel = 1
            st.face(0, 0.05, 0) {
                $0.forward = 1
                $0.jump = t < -0.4 || (t > 0.1 && t < 0.7)
                if t > 0.75 && t < 0.79 { $0.roll = 1 }
            }
        }, camera: { st, time, m in
            let want = m.pos + float3(9, -3.5, -15)
            let eye = st.marks["eye"].map { $0 + (want - $0) * 0.25 } ?? want
            st.marks["eye"] = eye
            return cam(eye, m.pos + up * 5.5, 56, roll: 0.07)
        }),
        rosterScene(.cleric, "who_gabriel", round: 0.2, preroll: 1.0, act: { st, t, m in
            st.face(0, st.yaw(seenFrom: sunSide, round: 0.2), 0.04) { $0.katanaGuard = t < 0.8; $0.fire = t > 1.0 && t < 1.05 }
            if st.once("throw", t, at: 1.05) { st.kick(0.5) }
        }, camera: { _, time, m in
            let a = sunSide + mixf(0.12, -0.12, ease(time.u))
            return cam(m.pos + float3(sin(a), 0, -cos(a)) * 34 + up * 1.8, chest(m) - up * 1.6, 50)
        }),
        rosterScene(.phasm, "who_phasm", round: -0.3, preroll: 0.6, still: 0.7, at: (-3, 100), act: { st, t, m in
            // Out of nothing.
            m.phasm.cloak = t < 0.35 ? 1 : Swift.max(0, 1 - (t - 0.35) / 0.45)
            m.phasm.cloakWait = 10
            st.face(0, st.yaw(seenFrom: sunSide, round: -0.3), 0.03) { $0.fire = t > 1.25 && t < 1.3 }
        }, camera: { st, time, m in
            let a = sunSide + mixf(0.1, -0.1, time.u)
            return cam(m.pos + float3(sin(a), 0, -cos(a)) * 23 + up * 2.0, m.shownPos + up * 7.2, 46)
        }),
    ]

    // MARK: the fight

    /// Everything they have, up the avenue.
    static let volley = TrailerScene(name: "volley", setup: { st in
        st.fighter("a", 0, .standard, -7, 92, yaw: 0)
        st.fighter("b", 1, .anvil, 7, 96, yaw: 0)
        st.fighter("d", 3, .standard, 4, -20, yaw: .pi)
        st.fighter("e", 6, .anvil, -7, -34, yaw: .pi)
    }, direct: { st, t in
        if let d = st.m("d"), let e = st.m("e") {
            st.turn(0, "a", on: chest(e) + float3(4 * sin(t * 4), 2 * cos(t * 5), 0)) { $0.fire = true; $0.forward = 0.7; $0.grenade = t > 0.05 && t < 0.12 }
            st.turn(1, "b", on: chest(d)) { $0.fire = true; $0.forward = 0.5; $0.grenade = t > 0.3 && t < 0.4 }
        }
        if let a = st.m("a"), let b = st.m("b") {
            st.turn(3, "d", on: chest(b)) { $0.fire = true; $0.grenade = t > 0.5 && t < 0.6; $0.strafe = 0.6 }
            st.turn(6, "e", on: chest(a)) { $0.fire = true; $0.grenade = t > 0.2 && t < 0.3 }
        }
        st.kick(0.14)
    }, camera: { st, time in
        let y = st.ground(st.at(0, 110))
        let eye = float3(mixf(-1.5, 1, time.u), y + mixf(9, 6.5, ease(time.u)), mixf(120, 112, ease(time.u)))
        return cam(eye, float3(0, y + 13, -10), 60)
    }, preroll: 0.8)

    /// The blade, down through one of theirs.
    static let sword = TrailerScene(name: "sword_first", setup: { st in
        let p = st.stand(near: 45, bearing: 1.15, reach: 36, x: [0, -6, 6], within: 180, room: 18)
        st.marks["p"] = p
        let a = st.fighter("a", 0, .standard, p.x, p.z + 6, yaw: 0, mark: 1)
        st.fighter("b", 3, .standard, p.x + 1, p.z - 7, yaw: .pi, mark: 1)
        a.swingT = Swift.max(1e-3, Mech.swingStrike - st.when(0.5))
    }, direct: { st, t in
        guard let a = st.m("a"), let b = st.m("b") else { return }
        st.turn(0, "a", on: chest(b))
        st.turn(3, "b", on: chest(a)) { $0.fire = true }
        if a.swingT >= Mech.swingStrike && st.once("cut", t, at: -10) {
            st.kick(0.9, flash: 0.35)
            st.cue("thud", 1)
            TrailerFX.fireball(st, at: chest(b), radius: 2)
        }
    }, camera: { st, time in
        let mid = st.marks["p"] ?? st.at(0, -60)
        let a = mixf(1.25, 1.1, time.u)
        return cam(mid + float3(sin(a), 0, -cos(a)) * mixf(34, 31, time.u) + up * 2.2, mid + up * 8.5, 48)
    }, speed: { u in u < 0.5 ? 0.45 : 0.8 }, still: 0.5)

    static let wreck = TrailerScene(name: "wreck_first", setup: { st in
        st.fighter("b", 3, .anvil, 2, -84, yaw: 2.6, mark: 1)
    }, direct: { st, t in
        st.face(3, 2.6, 0.1)
        if t > 0.04 && st.once("boom", t, at: 0.04) { st.blow("b", by: 0) }
    }, camera: { st, time in
        let c = st.at(2, -84)
        return cam(c + float3(-10, 1.2, 25) + float3(1.5, 0.4, 2) * time.u, c + up * 8, 58)
    }, speed: { u in mixf(0.25, 1, ease((u - 0.4) / 0.4)) }, still: 0.35)

    /// A tower coming down behind one that doesn't look back.
    static let towerFall = TrailerScene(name: "tower_fall", setup: { st in
        st.fighter("a", 0, .standard, -5, -52, yaw: .pi, mark: 1)
        st.marks["foot"] = st.at(-6, -70, up: 4)
    }, direct: { st, t in
        let b = st.building(near: 46, -88)
        if st.once("rockets", t, at: -2.9) { st.rocketFoot(b, from: st.marks["foot"]!, count: 6) }
        if st.once("fall", t, at: -2.6) { st.topple(b) }
        if t > -1.2 { st.rollingDust(st.at(40, -84, up: 0), round: 20, count: 5, speed: 20) }
        st.face(0, .pi, -0.05) { $0.forward = t > -0.6 ? 0.7 : 0 }
        if let m = st.m("a") { st.footfalls(m, key: "a", from: st.frame.eye, strength: 0.4) }
        st.kick(t > -0.4 ? 0.32 : 0.1)
    }, camera: { st, time in
        let eye = st.at(-9, 6, up: 1.3)
        return cam(eye, mix3(float3(22, eye.y + 46, -88), float3(16, eye.y + 30, -84), ease(time.u)), 72)
    }, speed: { _ in 1.2 }, preroll: 3.1, still: 0.5)

    /// Flat out along the side of the street: cars, street lights, shopfronts.
    static let rampage = TrailerScene(name: "rampage", setup: { st in
        let lights = st.structure.lights.all.filter { $0.foot.x > 4 && $0.foot.x < 18 && $0.foot.z < -130 && !st.world.damage.current.down.contains($0.part) }
        let first = lights.max { $0.foot.z < $1.foot.z }
        let x = Swift.min(first?.foot.x ?? 12, 13.5)
        st.fighter("a", 0, .anvil, x, (first?.foot.z ?? -150) + 30, yaw: 0, mark: 2)
        st.values["x"] = x
    }, direct: { st, t in
        guard let m = st.m("a") else { return }
        let wall = m.pos + float3(34, 8, -40)
        _ = wall
        st.face(0, -0.16, 0.02) {
            $0.forward = 1
            $0.strafe = -0.16
            $0.sprint = true
            $0.fire = t > 0.2
            $0.grenade = t > 0.5 && t < 0.6
            $0.jump = t > 1.5 && t < 1.55
        }
        if st.once("shop", t, at: 0.9) {
            let w = st.building(near: 45, m.pos.z - 45, tower: false)
            st.rocketFoot(w, from: m.pos + up * 10, count: 4)
            st.values["w"] = Float(w)
        }
        if st.once("shopdown", t, at: 1.05), let w = st.values["w"] { st.topple(Int32(w)) }
        if m.dashT > 0 { st.kick(0.4) }
        st.footfalls(m, key: "a", from: st.frame.eye, strength: 0.4)
    }, camera: { st, time in
        guard let m = st.m("a") else { return cam(st.at(0, -100, up: 5), st.at(0, -150, up: 5)) }
        let want = m.pos + float3(-15, 4.5, -13)
        let eye = st.marks["eye"].map { $0 + (want - $0) * 0.16 } ?? want
        st.marks["eye"] = eye
        return cam(eye, m.pos + float3(3, 7, -6), 62)
    }, preroll: 0.5, still: 0.5)

    private static func sniper(_ st: TrailerStage) {
        let m = st.fighter("a", 0, .sylvara, -4, 20, yaw: 0, mark: 2)
        m.pos.y += 30
        m.aloft = true
        m.hover = true
        m.fuel = 1
        st.fighter("b", 3, .standard, 3, -120, yaw: .pi, mark: 1)
    }
    private static func snipe(_ st: TrailerStage, _ t: Float, fire at: Float) {
        guard let m = st.m("a") else { return }
        m.fuel = 1
        m.aloft = true
        m.hover = true
        if let b = st.m("b") {
            st.turn(0, "a", on: chest(b) - up * 1.5) { $0.fire = t > at && t < at + 0.05 }
            st.face(3, .pi, 0.1) { $0.forward = 0.3 }
        }
        if !st.game.effects.beams.isEmpty, st.m("b") != nil, st.once("hit", t, at: -10) {
            st.kick(0.7, flash: 0.3)
            st.values["boom"] = t + 0.05
        }
        if let boom = st.values["boom"], t >= boom, st.once("boomed", t, at: -10) { st.blow("b", by: 0) }
    }

    /// Over the street on its wings: the laser.
    static let snipeCharge = TrailerScene(name: "snipe_charge", setup: { st in sniper(st) }, direct: { st, t in
        snipe(st, t, fire: 0.0)
    }, camera: { st, time in
        guard let m = st.m("a") else { return cam(st.at(0, 0, up: 30), st.at(0, -100)) }
        let eye = m.pos + float3(mixf(11.5, 10, time.u), 6.5, mixf(-20, -17, time.u))
        return cam(eye, m.pos + float3(-1.5, 8, 0), 52)
    }, preroll: 0.8, still: 0.7)

    /// And where it lands.
    static let snipeShot = TrailerScene(name: "snipe_shot", setup: { st in sniper(st) }, direct: { st, t in
        snipe(st, t, fire: -1.55)
    }, camera: { st, time in
        let c = st.at(3, -120)
        return cam(c + float3(-9, 2.0, -24) + float3(0, 0.3, -1) * time.u, c + float3(-1, 10, 6), 62)
    }, speed: { u in u < 0.5 ? 0.4 : 1 }, preroll: 1.75, still: 0.3)

    /// Out of nowhere: PHASM, behind one of theirs.
    static let sneak = TrailerScene(name: "sneak", setup: { st in
        let m = st.fighter("a", 0, .phasm, 5, -78, yaw: 0, mark: 2)
        m.phasm.cloak = 1
        st.fighter("b", 3, .anvil, 0, -97, yaw: 0, mark: 1)
    }, direct: { st, t in
        if let b = st.m("b") {
            st.turn(0, "a", on: chest(b)) { $0.fire = t > 0.75 && t < 0.8 }
            st.face(3, 0, 0)
        }
        if let m = st.m("a"), t < 0.7 { m.phasm.cloak = 1; m.phasm.cloakWait = 10 }
        if st.once("boom", t, at: 0.86) { st.blow("b", by: 0) }
    }, camera: { st, time in
        let m = st.m("a")
        let p = m?.pos ?? st.at(5, -78)
        return cam(p + float3(8, 3.4, 9) + float3(-1.5, 0, -1) * time.u, p + float3(-3.5, 6.2, -10), 56)
    }, preroll: 0.5, still: 0.55)

    /// The highway's decks coming down, one onto the other.
    static let overpassFall = TrailerScene(name: "overpass_fall", setup: { st in
        st.fighter("b", 3, .standard, 548, -70, yaw: .pi / 2, mark: 1)
    }, direct: { st, t in
        let s = st.structure
        guard let bi = s.buildings.indices.first(where: { s.buildings[$0].bridge }) else { return }
        let down = st.world.damage.current.down
        let columns = s.buildings[bi].parts.filter { id in
            let r = s.bounds(id)
            return s.info(id).kind == .column && !down.contains(id) && r.min.x <= r.max.x && (r.min.z + r.max.z) * 0.5 < -20 && (r.min.z + r.max.z) * 0.5 > -130
        }
        if st.once("rockets", t, at: -0.45) {
            for id in columns.prefix(4) {
                let r = s.bounds(id)
                let at = float3(r.min.x, r.min.y + 6, (r.min.z + r.max.z) * 0.5)
                st.projectileFrom(at + float3(-26, 4, 30), at: at)
            }
        }
        if st.once("down", t, at: -0.15) { st.game.bringDown(Int32(bi), Array(columns), by: -1) }
        st.face(3, .pi / 2, 0.2) { $0.forward = 0.6 }
        if t > 0.5 { st.kick(0.3) }
    }, camera: { st, time in
        let eye = float3(640, 45, -188) + float3(-8, -2, 8) * time.u
        return cam(eye, float3(554, 22, -78), 50)
    }, preroll: 0.7, still: 0.6)

    // MARK: what it buys

    static let shop = TrailerScene(name: "shop", setup: { st in
        let s = st.station(near: st.at(0, -60))
        let m = st.fighter("m", 0, .standard, s.pos.x + 9, s.pos.z, yaw: 0, mark: 1)
        _ = m
        let me = st.cast(0)
        me.money = 22_500
        st.hud.showBuy = true
        st.buyArea = "mech row \(Mech.Features.cannon.rawValue)"
    }, direct: { st, t in
        let me = st.cast(0)
        st.commands[me.id] = UserCmd(yaw: me.yaw, pitch: me.pitch)
        if st.once("buy", t, at: 0.78) { st.buyClick = true; st.cue("thud", 0.5) }
    }, hud: true, still: 0.8, letterbox: false)

    /// One of the five, stood up and fitted: as it comes, Mk I, II and III, a beat apart.
    private static func upgrade(_ kind: Mech.Kind, _ name: String, round: Float) -> TrailerScene {
        func mark(_ tau: Float, _ length: Float) -> Int { Swift.min(3, Int(tau / length * 4)) }
        return TrailerScene(name: name, setup: { st in
            let p = st.stand(near: -10, bearing: sunSide, swing: 0.2, reach: kind == .cleric ? 42 : 34)
            let m = st.fighter("m", 0, kind, p.x, p.z, yaw: st.yaw(seenFrom: sunSide, round: round), mark: 0)
            m.health = m.maxHealth
            st.values["mk"] = 0
            if kind == .sylvara {
                m.pos.y += 5
                m.aloft = true
                m.hover = true
                m.wings = 1
            }
        }, direct: { st, t in
            guard let m = st.m("m") else { return }
            if kind == .sylvara { m.fuel = 1; m.aloft = true; m.hover = true }
            if kind == .phasm { m.phasm.cloak = 0; m.phasm.cloakWait = 10 }
            st.face(0, st.yaw(seenFrom: sunSide, round: round), 0.02)
        }, camera: { st, time in
            guard let m = st.m("m") else { return cam(st.at(0, -10, up: 5), st.at(0, 24, up: 8)) }
            let k = mark(time.tau, time.length)
            if Int(st.values["mk"] ?? 0) != k {
                st.values["mk"] = Float(k)
                let l = Mech.Loadout.every(kind, at: k)
                m.features = l.features
                m.marks = l.marks
                m.health = m.maxHealth
                st.kick(0.42, flash: 0.1)
                st.cue("thud", 0.8)
                st.cue("whoosh", 0.5)
                let h = m.spec.height
                st.game.effects.addLight(m.pos + float3(6, h * 0.6, -8), color: float3(30, 22, 12), radius: 40, life: 0.3)
                for _ in 0..<70 {
                    let d = normalize(float3(randf(-1, 1), randf(-0.3, 1), randf(-1, 1)))
                    TrailerFX.particle(st, m.pos + float3(0, h * randf(0.3, 0.85), 0) + d * h * 0.18, vel: d * randf(5, 16), life: randf(0.25, 0.7), size: 0.08,
                                       growth: -0.05, color: float4(5, 3.2, 1.2, 0), gravity: 9, drag: 0.8)
                }
            }
            let h = m.spec.height
            let a = sunSide + mixf(0.12, -0.2, time.u)
            let back = (kind == .anvil ? 1.18 : kind == .cleric ? 1.3 : 1) * mixf(1.8, 1.6, time.u)
            return cam(m.shownPos + float3(sin(a), 0, -cos(a)) * h * back + up * h * 0.22, m.shownPos + up * h * 0.53, 44)
        }, preroll: 0.4, still: 0.95)
    }
    static let upgrades: [TrailerScene] = [upgrade(.standard, "mk_mech", round: 0.7), upgrade(.anvil, "mk_anvil", round: -0.6), upgrade(.sylvara, "mk_sylvara", round: 2.3),
                                           upgrade(.cleric, "mk_gabriel", round: 0.5), upgrade(.phasm, "mk_phasm", round: -2.2)]

    private static func dome(_ st: TrailerStage) {
        let m = st.fighter("a", 0, .cleric, 0, 10, yaw: 0, mark: 3)
        st.fighter("b", 1, .standard, -11, 4, yaw: 0, mark: 3)
        st.fighter("c", 2, .anvil, 11, 5, yaw: 0, mark: 3)
        st.fighter("x", 3, .standard, -6, -190, yaw: .pi, mark: 1)
        st.fighter("y", 4, .anvil, 7, -200, yaw: .pi, mark: 1)
        st.game.raiseBubble(m)
    }
    private static func shell(_ st: TrailerStage, _ t: Float) {
        guard let m = st.m("a"), let x = st.m("x"), let y = st.m("y") else { return }
        st.face(0, 0, 0.02)
        st.turn(1, "b", on: chest(x)) { $0.fire = true; $0.grenade = t > 0.4 && t < 0.5 }
        st.turn(2, "c", on: chest(y)) { $0.fire = true; $0.grenade = t > 0.2 && t < 0.3 }
        // From all over: each shot stops on its face and rings there.
        let n = Int((t + 2) * 14)
        guard Int(st.values["n"] ?? -1) != n else { return }
        st.values["n"] = Float(n)
        let from = st.at(n % 2 == 0 ? -9 : 9, -78, up: 10 + Float(n % 5))
        let spot = m.pos + float3(17 * sin(Float(n) * 2.4), 11 + 11 * abs(sin(Float(n) * 1.7)), 0)
        st.game.traceMechShot(st.cast(3), x, from: from, dir: normalize(spot - from), soldierDamage: 5, mechDamage: 10, weapon: "Mech cannon")
        if n % 5 == 2 { st.projectileFrom(from + up * 4, at: spot) }
    }
    static let domeOut = TrailerScene(name: "dome_out", setup: { st in dome(st) }, direct: { st, t in shell(st, t) }, camera: { st, time in
        let eye = st.at(-9, -62, up: 5) + float3(1, 1.5, 4) * time.u
        return cam(eye, st.at(0, 10, up: 16), 62)
    }, preroll: 1.2, still: 0.6)
    static let domeIn = TrailerScene(name: "dome_in", setup: { st in dome(st) }, direct: { st, t in shell(st, t) }, camera: { st, time in
        let eye = st.at(-3, 36, up: 4) + float3(0, 0.5, -3) * time.u
        return cam(eye, st.at(0, -10, up: 14), 70)
    }, preroll: 1.2, still: 0.6)

    /// At a station: a squadmate bought back, and there they stand.
    static let buyBack = TrailerScene(name: "buy_back_mech", setup: { st in
        let s = st.station(near: st.at(0, -60))
        st.fighter("m", 0, .anvil, s.pos.x - 5, s.pos.z - 8, yaw: .pi, mark: 3)
        let me = st.cast(0), mate = st.cast(1)
        st.fighter("c", 2, .cleric, s.pos.x + 4, s.pos.z + 14, yaw: .pi, mark: 2)
        me.money = 2_600
        if let k = st.r.killstreak { for (i, v) in [13, 6, 9, 3, 8, 2, 5, 4].enumerated() where i < k.streak.count { k.streak[i] = v; k.best[i] = Swift.max(k.best[i], v) } }
        mate.kit.aboard = false
        mate.alive = false
        mate.mechID = nil
        st.r.killstreak?.picks[mate.id] = .standard
        st.hud.showBuy = true
        st.buyPointing = Royale.buyBackCode + 1
    }, direct: { st, t in
        let me = st.cast(0), mate = st.cast(1)
        st.commands[me.id] = UserCmd(yaw: me.yaw, pitch: -0.05)
        st.commands[mate.id] = UserCmd(yaw: mate.yaw, pitch: 0)
        st.commands[st.cast(2).id] = UserCmd(yaw: st.cast(2).yaw, pitch: 0)
        if st.once("buy", t, at: 1.0) {
            if let row = st.game.royaleShop(for: me).first(where: { $0.item == .buyBack }) { st.buyPointing = row.code }
            st.buyClick = true
            st.cue("thud", 0.6)
        }
        if st.once("shut", t, at: 1.35) {
            st.hud.showBuy = false
            st.buyCenter.sync(open: false, dt: 0)
            // However the click went.
            if !mate.alive, let row = st.game.royaleShop(for: me).first(where: { $0.item == .buyBack }) { _ = st.game.royaleBuy(row.code, me) }
            mate.brain = nil
            if let m = st.game.mech(piloting: mate), let mine = st.m("m") {
                let l = Mech.Loadout.every(m.kind, at: 2)
                m.features = l.features
                m.marks = l.marks
                let d = ahead(me.yaw), r = rightOf(me.yaw)
                m.pos = mine.pos + d * 21 + r * 8
                m.pos.y = st.game.mechGround(m.pos + up * 3)
                st.game.effects.addLight(m.pos + up * 8, color: float3(10, 20, 34), radius: 60, life: 0.8)
                TrailerFX.dustRing(st, at: m.pos, radius: 4, count: 30)
            }
            st.kick(0.3, flash: 0.2)
        }
    }, hud: true, still: 0.75, letterbox: false)

    // MARK: the tide

    /// Fifteen: and then they get you.
    static let wiped = TrailerScene(name: "wiped", setup: { st in
        st.fighter("a", 0, .standard, 0, -48, yaw: 0.4, mark: 3)
        st.fighter("x", 3, .anvil, -8, -110, yaw: .pi, mark: 2)
    }, direct: { st, t in
        if let a = st.m("a") { st.turn(3, "x", on: chest(a)) { $0.fire = true } }
        st.face(0, 0.4 + 0.2 * sin(t * 5), 0.1) { $0.fire = t < 0.5 }
        if st.once("r", t, at: 0.3), let a = st.m("a") { for k in 0..<4 { st.projectileFrom(st.at(-14 + Float(k) * 8, -100, up: 12), at: chest(a) + up * Float(k)) } }
        if st.once("boom", t, at: st.when(0.97)) { st.blow("a", by: 3) }
    }, camera: { st, time in
        let c = st.at(0, -48)
        return cam(c + float3(12, 1.5, -24) + float3(-1, 0.4, -1) * time.u, c + up * 8, 56, roll: 0.05)
    }, speed: { u in u < 0.5 ? 0.8 : 0.5 }, still: 0.6)

    /// Back, on the tide: every upgrade higher.
    static let tide = TrailerScene(name: "tide", setup: { st in
        st.fighter("a", 0, .standard, 0, -30, yaw: 0, mark: 3, tide: true)
        st.fighter("b", 1, .anvil, -11, -22, yaw: 0, mark: 3, tide: true)
        st.fighter("c", 2, .cleric, 11, -20, yaw: 0, mark: 3, tide: true)
        for _ in 0..<120 {
            let p = st.at(randf(-18, 18), randf(-26, 6), up: randf(0, 10))
            let g = randf(0.16, 0.3)
            TrailerFX.particle(st, p, vel: float3(randf(-1, 1), randf(0.3, 1.5), randf(-2, 0)), life: randf(5, 8), size: randf(4, 7), growth: 0.8,
                               color: float4(g * 0.75, g * 0.95, g * 1.1, 0.4), gravity: -0.05, drag: 0.6)
        }
    }, direct: { st, t in
        for i in 0..<3 {
            st.face(i, 0, -0.04) {
                $0.forward = 0.9
                $0.sprint = t > st.when(2.0)
                $0.jump = i < 2 && t > st.when(2.02) && t < st.when(2.02) + 0.05
            }
        }
        for key in ["a", "b", "c"] {
            guard let m = st.m(key) else { continue }
            st.footfalls(m, key: key, from: st.frame.eye, strength: 0.5)
            if randf(0, 1) < 0.5 {
                let a = randf(0, 2 * .pi)
                TrailerFX.particle(st, m.pos + float3(cos(a) * 3, randf(0, 12), sin(a) * 3), vel: float3(0, randf(2, 6), 0), life: randf(0.4, 0.9), size: 0.12, growth: -0.06,
                                   color: float4(0.6, 2.6, 4, 0), drag: 0.6)
            }
            if t > 0, Int(t * 20) != Int((t - 1 / 60) * 20) {
                st.game.effects.addLight(m.pos + float3(0, 4, -5), color: float3(1, 7, 12), radius: 26, life: 0.16)
            }
        }
    }, camera: { st, time in
        let eye = st.at(-4, -84, up: 1.4) + float3(1, 0, 2) * time.u
        return cam(eye, st.at(0, -34, up: 10), 54)
    }, preroll: 0.5, still: 0.5)

    // MARK: nothing left standing

    /// The tallest there is.
    static let towerBig = TrailerScene(name: "tower_big", setup: { st in
        st.settle(6)
    }, direct: { st, t in
        let b = st.building(near: -213, 83)
        if st.once("rockets", t, at: -2.3) { st.rocketFoot(b, from: st.at(-250, 160, up: 10), count: 6) }
        if st.once("fall", t, at: -2.0) { st.topple(b) }
        if t > -0.4 { st.rollingDust(st.at(-213, 83), round: 26, count: 7, speed: 26) }
        st.kick(t > 0.2 ? 0.28 : 0.1)
    }, camera: { st, time in
        let eye = float3(mixf(-112, -116, time.u), mixf(112, 106, time.u), mixf(212, 206, time.u))
        return cam(eye, mix3(float3(-210, 104, 86), float3(-210, 66, 86), ease(time.u)), 60)
    }, speed: { u in mixf(1.2, 2.2, ease(u / 0.5)) }, preroll: 2.4, still: 0.55)

    /// Through what is left of the avenue.
    static let ruinRun = TrailerScene(name: "ruin_run", setup: { st in
        st.settle(8)
        let m = st.fighter("a", 0, .standard, 1, -66, yaw: 0, mark: 3, tide: true)
        smoke = [(st.at(36, -80), 0.35), (st.at(-36, -76), 0.35), (st.at(0, 60), 0.4)]
        st.marks["eye"] = float3(-5, st.game.mechGround(float3(-5, m.pos.y + 20, -118)) + 1.8, -118)
        for p in [st.at(9, -110), st.at(-11, -96)] { st.game.effects.addFire(at: p, size: 2.4, life: 20) }
    }, direct: { st, t in
        for (p, k) in smoke { st.plume(p, k) }
        st.face(0, 0, -0.05) { $0.forward = 1; $0.sprint = true; $0.fire = t > 0.2; $0.jump = t > 0.75 && t < 0.8 }
        if let m = st.m("a") {
            st.footfalls(m, key: "a", from: st.frame.eye, strength: 0.6)
            if m.dashT > 0 { st.kick(0.4) }
        }
    }, camera: { st, time in
        let m = st.m("a")
        return cam(st.marks["eye"]!, (m?.pos ?? st.at(0, -80)) + up * 8, 58)
    }, preroll: 1.2, still: 0.4)

    /// The pilot's own view: one more.
    static let hudFight = TrailerScene(name: "hud_fight", setup: { st in
        st.fighter("a", 0, .standard, 0, -8, yaw: 0, mark: 3, tide: true)
        let b = st.fighter("b", 3, .anvil, 2, -84, yaw: .pi, mark: 2)
        if Trailer.debug { for s in st.r.stations { print("    station \(s.pos)") } }
        b.health = 2000
        st.fighter("c", 1, .anvil, -12, -20, yaw: 0, mark: 3, tide: true)
        st.cast(0).money = 4_800
        st.r.killstreak?.riding = [0]
        if let k = st.r.killstreak { for (i, v) in [17, 6, 11, 3, 8, 2, 9, 4].enumerated() where i < k.streak.count { k.streak[i] = v; k.best[i] = Swift.max(k.best[i], v) } }
    }, direct: { st, t in
        if let b = st.m("b") {
            st.turn(0, "a", on: chest(b)) { $0.fire = true; $0.grenade = t > 0.02 && t < 0.08; $0.forward = 0.5 }
            st.turn(1, "c", on: chest(b)) { $0.fire = true }
            if let a = st.m("a") { st.turn(3, "b", on: chest(a)) { $0.fire = true; $0.strafe = 0.7 } }
        } else {
            st.face(0, 0.1 * sin(t * 2), -0.02) { $0.forward = 1; $0.sprint = true }
        }
        if st.once("boom", t, at: st.when(0.72)) { st.blow("b", by: 0) }
    }, hud: true, preroll: 0.6, still: 0.5, letterbox: false)

    /// The twentieth.
    static let last = TrailerScene(name: "last", setup: { st in
        let p = st.stand(near: -129, bearing: 1.1, reach: 38, x: [0, -6, 6], within: 180, room: 18)
        st.marks["p"] = p
        st.fighter("a", 0, .standard, p.x, p.z + 7, yaw: 0, mark: 3, tide: true)
        st.fighter("b", 3, .anvil, p.x + 1, p.z - 8, yaw: .pi, mark: 3)
        smoke = [(p + float3(-60, 0, 0), 0.4)]
    }, direct: { st, t in
        for (p, k) in smoke { st.plume(p, k) }
        guard let a = st.m("a") else { return }
        if let b = st.m("b") {
            st.turn(0, "a", on: chest(b))
            st.turn(3, "b", on: chest(a))
        }
        // Its strike, on the music.
        if st.once("swing", t, at: st.when(1.655) - Mech.swingStrike) { a.swingT = 1e-3 }
        if a.swingT >= Mech.swingStrike && st.once("cut", t, at: -10) {
            st.kick(0.8, flash: 0.5)
            st.cue("thud", 1)
            st.values["cut"] = t
        }
        if let cut = st.values["cut"], t > cut + 0.05, st.once("boom", t, at: -10) { st.blow("b", by: 0) }
    }, camera: { st, time in
        let mid = st.marks["p"] ?? st.at(0, -108)
        let a = mixf(1.25, 1.0, ease(time.u))
        var eye = mid + float3(sin(a), 0, -cos(a)) * 36
        eye.y = Swift.max(mid.y, st.game.mechGround(float3(eye.x, mid.y + 12, eye.z))) + 2.2
        return cam(eye, mid + up * 9.5, 48)
    }, speed: { u in u < 0.47 ? 0.22 : u < 0.56 ? 0.8 : mixf(0.3, 0.7, ease((u - 0.56) / 0.3)) }, preroll: 1.0, still: 0.65)

    /// What is left: them, on top of it.
    static let hero = TrailerScene(name: "hero", setup: { st in
        st.settle(2)
        let p = st.stand(near: -70, bearing: 0.2, reach: 32, x: [2, -3, 6], within: 40)
        st.fighter("a", 0, .standard, p.x, p.z, yaw: st.yaw(seenFrom: sunSide, round: -0.4), mark: 3, tide: true)
        smoke = [(st.at(50, 10), 0.5), (st.at(-50, 0), 0.5), (st.at(-10, 110), 0.6)]
    }, direct: { st, t in
        for (p, k) in smoke { st.plume(p, k) }
        st.face(0, st.yaw(seenFrom: sunSide, round: -0.4) + 0.1 * sin(t), 0.02)
    }, camera: { st, time in
        guard let m = st.m("a") else { return cam(st.at(0, -30, up: 5), st.at(0, -80, up: 8)) }
        let a = mixf(0.1, 0.22, time.u)
        var eye = m.pos + float3(sin(a) * 31, 0, -cos(a) * 31)
        eye.y = Swift.max(st.game.mechGround(float3(eye.x, m.pos.y + 14, eye.z)) + 1.6, m.pos.y - 2)
        return cam(eye, chest(m) + up * 1.5, 52)
    }, preroll: 4, still: 0.1)
}
