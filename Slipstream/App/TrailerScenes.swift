import Foundation
import simd

// The trailer's scenes: each sets up a moment of a Big Austin royale and films it. Most are on Congress Avenue (x = 0,
// running north to the Capitol at -z), whose towers make the mechs' fifteen metres read. The sun is in the east-north-
// east, so a camera north of what it films, looking south, has it lit.
//
// A new scene: a `TrailerScene` with a name, added to `all`, and a cut naming it in `TrailerEdit`.

private func cam(_ eye: float3, _ target: float3, _ fov: Float = 50, roll: Float = 0) -> DirectedCamera {
    DirectedCamera(eye: eye, target: target, fov: fov, roll: roll)
}
private func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
private func easeOut(_ x: Float) -> Float { let c = saturate(x); return 1 - (1 - c) * (1 - c) }
private func easeIn(_ x: Float) -> Float { let c = saturate(x); return c * c }
private func mixf(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
private func mix3(_ a: float3, _ b: float3, _ t: Float) -> float3 { a + (b - a) * t }
/// Ahead and to the right on the ground, for a yaw.
private func ahead(_ yaw: Float) -> float3 { float3(-sin(yaw), 0, -cos(yaw)) }
private func rightOf(_ yaw: Float) -> float3 { float3(cos(yaw), 0, -sin(yaw)) }
private func yawToward(_ from: float3, _ to: float3) -> Float { atan2(-(to.x - from.x), -(to.z - from.z)) }
private let up = float3(0, 1, 0)

/// Slow motion from `a` to `b` (fractions of the shot) at `slow` speed, easing in and out of it over `edge`.
private func slowMo(_ u: Float, _ a: Float, _ b: Float, _ slow: Float, edge: Float = 0.06) -> Float {
    let into = ease((u - (a - edge)) / edge), outOf = ease((u - b) / edge)
    let k = into * (1 - outOf)
    return mixf(1, slow, k)
}

/// The mech's chest, its hull's middle, where the camera and the guns look.
private func chest(_ m: Mech) -> float3 { m.shownPos + float3(0, Mech.hipHeight + Mech.waist + 0.9 * Mech.size, 0) }

/// Smoke, fire and dust the game has no call for: a falling mech's trail, a landing's dust, a fireball.
enum TrailerFX {
    static func particle(_ st: TrailerStage, _ p: float3, vel: float3, life: Float, size: Float, growth: Float, color: float4,
                         gravity: Float = 0, drag: Float = 1) {
        st.game.effects.add(Effects.Particle(pos: p, vel: vel, life: life, maxLife: life, size: size, growth: growth, color: color,
                                             gravity: gravity, drag: drag))
    }

    /// Round a point, `n` puffs of dark smoke and a few of fire: what a mech burns as it falls, a step at a time.
    static func trail(_ st: TrailerStage, at p: float3, heat: Float = 1) {
        for _ in 0..<3 {
            let o = float3(randf(-2, 2), randf(-1, 2), randf(-2, 2))
            let g = randf(0.06, 0.12)
            particle(st, p + o, vel: float3(randf(-1, 1), randf(2, 5), randf(-1, 1)), life: randf(2.5, 4.5), size: randf(2.5, 4.5),
                     growth: 2.4, color: float4(g, g * 0.95, g * 0.9, 0.55), gravity: -0.2, drag: 0.6)
        }
        for _ in 0..<4 {
            let o = float3(randf(-2.5, 2.5), randf(-1, 1), randf(-2.5, 2.5))
            particle(st, p + o, vel: float3(randf(-3, 3), randf(4, 10), randf(-3, 3)), life: randf(0.2, 0.5), size: randf(1.5, 3.2),
                     growth: 2, color: float4(6, 2.8, 0.8, 0) * heat, gravity: 0, drag: 2)
        }
    }

    /// Thrown out along the ground from a point: dust and grit, and sparks.
    static func dustRing(_ st: TrailerStage, at p: float3, radius: Float, count: Int = 70, scale k: Float = 1) {
        for _ in 0..<count {
            let a = randf(0, 2 * .pi)
            let d = float3(cos(a), 0, sin(a))
            let g = randf(0.4, 0.52)
            particle(st, p + d * radius * randf(0.3, 0.7) + float3(0, randf(0.2, 1.0) * k, 0), vel: (d * randf(5, 15) + float3(0, randf(0.3, 2), 0)) * k,
                     life: randf(1.2, 2.6), size: randf(1.0, 2.2) * k, growth: 0.9 * k, color: float4(g, g * 0.9, g * 0.78, 1) * 0.38, gravity: -0.1, drag: 1.8)
        }
        for _ in 0..<Int(30 * k) {
            let a = randf(0, 2 * .pi)
            particle(st, p + float3(0, 0.5, 0) * k, vel: float3(cos(a), randf(0.4, 1.6), sin(a)) * randf(6, 18) * k, life: randf(0.3, 0.8), size: 0.06,
                     growth: -0.04, color: float4(3, 1.8, 0.6, 0), gravity: 12, drag: 0.5)
        }
    }

    /// A great ball of fire and black smoke, for a rocket's hit on a mech or a mech going up.
    static func fireball(_ st: TrailerStage, at p: float3, radius: Float) {
        st.game.effects.addLight(p, color: float3(40, 22, 8), radius: radius * 7, life: 0.45)
        for _ in 0..<Int(radius * 12) {
            let d = normalize(float3(randf(-1, 1), randf(-0.4, 1), randf(-1, 1)))
            particle(st, p + d * randf(0, radius * 0.5), vel: d * randf(2, 9) * radius * 0.5, life: randf(0.3, 0.8), size: randf(0.5, 1.0) * radius,
                     growth: radius * 0.9, color: float4(2.6, 1.05, 0.28, 0), gravity: -1, drag: 3)
        }
        for _ in 0..<Int(radius * 10) {
            let d = normalize(float3(randf(-1, 1), randf(0, 1.2), randf(-1, 1)))
            let g = randf(0.05, 0.1)
            particle(st, p + d * randf(0, radius * 0.6), vel: d * randf(1, 5) * radius * 0.4 + float3(0, 2, 0), life: randf(2, 4.5),
                     size: randf(0.7, 1.3) * radius, growth: radius * 0.5, color: float4(g, g * 0.92, g * 0.85, 0.6), gravity: -0.6, drag: 1.2)
        }
        for _ in 0..<50 {
            let d = normalize(float3(randf(-1, 1), randf(0, 1.4), randf(-1, 1)))
            particle(st, p, vel: d * randf(12, 34), life: randf(0.4, 1.2), size: 0.1, growth: -0.05, color: float4(5, 3, 1, 0), gravity: 10, drag: 0.6)
        }
    }

    /// Covers a mech going up: fire through the whole of its body, so it goes in the flash rather than vanishing.
    static func mechBlast(_ st: TrailerStage, _ m: Mech) {
        let c = m.pos + float3(0, 8, 0)
        fireball(st, at: c, radius: 6)
        for _ in 0..<36 {
            let o = float3(randf(-4, 4), randf(-7, 7), randf(-4, 4))
            particle(st, c + o, vel: normalize(o + float3(0, 2, 0)) * randf(3, 10), life: randf(0.4, 1.0), size: randf(2.5, 4.5), growth: 3,
                     color: float4(1.8, 0.75, 0.2, 0), gravity: -1, drag: 2)
        }
        for _ in 0..<40 {
            let o = float3(randf(-5, 5), randf(-6, 8), randf(-5, 5))
            let g = randf(0.04, 0.08)
            particle(st, c + o + float3(0, 4, 0), vel: normalize(o + float3(0, 3, 0)) * randf(2, 7), life: randf(2.5, 5), size: randf(3, 5), growth: 2,
                     color: float4(g, g * 0.92, g * 0.85, 0.45), gravity: -0.8, drag: 1.2)
        }
    }
}

extension TrailerStage {
    /// The drop ship's line for the trailer: from the south-west, over Congress Avenue near Sixth Street, to the north-east.
    func flyShip(at t: Float) {
        r.shipStart = float3(-1700, 420, 1300)
        r.shipEnd = float3(1500, 420, -1500)
        r.shipSpeed = 80
        r.shipT = t
    }
    /// The ship's frame: ahead, right, up.
    var shipAxes: (f: float3, r: float3) {
        let f = r.shipDir
        return (f, float3(-f.z, 0, f.x))
    }
    /// How far along its line the ship gets in a second.
    var shipRate: Float { r.shipSpeed / r.shipLength }

    /// Projectiles that went off since the last look: where.
    func blastsSince(_ before: [Projectile]) -> [float3] {
        before.compactMap { p in
            let next = p.pos + p.vel / 60
            return game.projectiles.contains { length($0.pos - next) < 2.5 || length($0.pos - p.pos) < 0.01 } ? nil : next
        }
    }

    /// The yaw and pitch that put the middle of a suit wearer's view, where its guns converge and its hook goes, on a
    /// point: its view turns about a pivot over the shoulder that moves with the yaw, so a few turns settle it.
    func suitAim(_ s: Soldier, at q: float3) -> (yaw: Float, pitch: Float) {
        let keep = (s.yaw, s.pitch)
        var yaw = s.yaw, pitch = s.pitch
        for _ in 0..<5 {
            s.yaw = yaw
            s.pitch = pitch
            let to = q - game.suitPivot(s)
            yaw = atan2(-to.x, -to.z)
            pitch = asin(simd_clamp(to.y / Swift.max(length(to), 1e-3), -1, 1))
        }
        (s.yaw, s.pitch) = keep
        return (yaw, pitch)
    }

    /// Someone in the anti-mech suit, on the ground at `p`.
    @discardableResult
    func suited(_ s: Soldier, at p: float3, yaw: Float) -> Soldier {
        onstage(s, at: p, yaw: yaw, gun: nil)
        game.wearSuit(s)
        return s
    }

    /// True for one step once `t` reaches `at`: a key pressed and let go.
    func press(_ key: String, _ t: Float, at: Float) -> Bool {
        guard t >= at, values[key] == nil else { return false }
        values[key] = t
        return true
    }

    /// A parked car a mech can walk straight onto, with the street clear before it and room for a camera off to one
    /// side, out of the trees (as `DestructionShots` finds one): the car, where the mech starts, which way it walks.
    func carPlan() -> (car: CarIndex.Car, from: float3, yaw: Float, d: float3)? {
        if let p = TrailerStage.cachedCar { return p }
        guard let city = map.city else { return nil }
        let cars = city.cars
        // Downtown, but off the avenue the rest is filmed on, where the other shots' mechs would have flattened it first.
        let hero = float3(0, 0, -60)
        let order = cars.cars.indices.filter {
            let c = cars.cars[$0].bounds.center
            return length(float2(c.x - hero.x, c.z - hero.z)) > 160 && world.damage.current.wrecks[cars.cars[$0].prop] == nil
        }.sorted { length(cars.cars[$0].bounds.center - hero) < length(cars.cars[$1].bounds.center - hero) }
        for i in order.prefix(800) {
            let c = cars.cars[i]
            let size = c.bounds.max - c.bounds.min
            guard size.y > 1.2, size.y < 1.9, c.solids.count > 0 else { continue }
            let mid = c.bounds.center
            for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] {
                let half = abs(d.x) > 0 ? size.x * 0.5 : size.z * 0.5
                let from = mid + d * (half + 11)
                let g0 = game.mechGround(float3(from.x, mid.y + 3, from.z))
                guard abs(g0 - c.bounds.min.y) < 0.4, !game.mechBlocked(float3(from.x, g0, from.z)) else { continue }
                var clear = true
                for k in 0...Int(half + 18) {
                    let q = mid + d * Float(k)
                    if Float(k) > half + 1, game.mechBlocked(float3(q.x, g0, q.z)) || abs(world.groundHeight(at: float3(q.x, mid.y + 2, q.z)) - g0) > 0.4 { clear = false; break }
                    cars.near(q, radius: 4.5) { o in if o.prop != c.prop { clear = false } }
                }
                let side = float3(d.z, 0, -d.x)
                let cam = mid + side * 14 + d * 6 + float3(0, 3, 0)
                let sees = { (a: float3, b: float3) in self.world.lineOfSight(a, b) && self.world.foliage.cover(a, b) < 0.05 }
                if clear && sees(cam, mid + float3(0, 1, 0)) && sees(cam, from + float3(0, 8, 0)) && sees(cam + float3(0, 2, 0), cam - float3(0, 2, 0)) {
                    let plan = (c, float3(from.x, g0, from.z), atan2(d.x, d.z), d)
                    TrailerStage.cachedCar = plan
                    return plan
                }
            }
        }
        return nil
    }
    static var cachedCar: (car: CarIndex.Car, from: float3, yaw: Float, d: float3)?

    /// A building's thin outer wall a rocket can hole, at the ground, with open sky outside, a room behind and cameras out
    /// of the trees (as `DestructionShots` finds one): the point struck, which way is out, how thick it is.
    func wallPlan() -> (at: float3, n: float3, thick: Float)? {
        if let p = TrailerStage.cachedWall { return p }
        guard let city = map.city else { return nil }
        let order = city.boxes.indices.filter { Game.isWallBox(city.boxes[$0]) && city.boxes[$0].flags & CityBox.interior == 0 }
            .sorted { length(city.boxes[$0].center - float3(0, 0, -60)) < length(city.boxes[$1].center - float3(0, 0, -60)) }
        for i in order.prefix(4000) {
            let b = city.boxes[i]
            let s = b.max - b.min
            for face in [FacadeFace.north, .south, .west, .east] {
                let alongX = face == .west || face == .east
                let t = alongX ? s.x : s.z, w = alongX ? s.z : s.x
                guard t > 0.2, t < 0.4, w > 4.5, s.y > 2.6 else { continue }
                let n = face.out
                var at = b.center
                at.y = b.min.y + 1.2
                if alongX { at.x = n.x > 0 ? b.max.x : b.min.x } else { at.z = n.z > 0 ? b.max.z : b.min.z }
                let g = world.groundHeight(at: float3((at + n * 1.5).x, b.min.y + 0.5, (at + n * 1.5).z), radius: 0.3)
                guard b.min.y - g < 0.35, b.min.y - g > -0.05 else { continue }
                guard let hit = world.shotCast(origin: at + n * 9, dir: -n, maxT: 10), abs(hit.t - 9) < 0.6, dot(hit.normal, n) > 0.7 else { continue }
                guard world.raycast(origin: at + n * 3 + float3(0, 1.5, 0), dir: float3(0, 1, 0), maxT: 80) == nil else { continue }
                guard world.raycast(origin: at - n * (t + 0.1) + float3(0, 1.5, 0), dir: float3(0, 1, 0), maxT: 8) != nil else { continue }
                let sees = { (a: float3, b: float3) in self.world.lineOfSight(a, b) && self.world.foliage.cover(a, b) < 0.4 }
                guard sees(at + n * 8 + float3(0, 0.6, 0), at + n * 0.3), sees(at + n * 3.2, at + n * 0.3),
                      sees(at + n * 24 + float3(0, 2, 0), at + n * 0.3),
                      world.raycast(origin: at + n * 9 + float3(0, 1.5, 0), dir: float3(0, 1, 0), maxT: 80) == nil else { continue }
                let rt = float3(n.z, 0, -n.x)
                var lo = float3(repeating: .greatestFiniteMagnitude), hi = -lo
                for p in [at - n * (t + 0.03) + rt * 0.8, at - n * (t + 3.4) - rt * 0.8] {
                    lo = simd_min(lo, p)
                    hi = simd_max(hi, p)
                }
                lo.y = b.min.y + 0.25
                hi.y = b.min.y + 2.1
                guard !world.overlaps(AABB(min: lo, max: hi)) else { continue }
                TrailerStage.cachedWall = (at, n, t)
                return (at, n, t)
            }
        }
        return nil
    }
    static var cachedWall: (at: float3, n: float3, thick: Float)?

    /// A rocket at the wall from out in the street; nil once there is a hole there already.
    func rocketAtWall(_ w: (at: float3, n: float3, thick: Float)) {
        let right = float3(w.n.z, 0, -w.n.x)
        let from = w.at + w.n * 22 + right * 3 + float3(0, 2.5, 0)
        projectileFrom(from, at: w.at)
    }
    func projectileFrom(_ from: float3, at: float3) {
        game.projectiles.append(Projectile(kind: .mechRocket, pos: from, vel: normalize(at - from) * Mech.rocketSpeed, shooter: cast(0).id, mech: -1, life: 3))
    }
    func holeNear(_ p: float3) -> WallHole? {
        world.damage.current.holes.last { length($0.center - p) < 3 }
    }

    /// The buy station nearest a point.
    func station(near p: float3) -> BuyStation {
        r.stations.min { length($0.pos - p) < length($1.pos - p) }!
    }

    /// The camera's shake from a foot coming down, by how near it is.
    func footfalls(_ m: Mech, key: String, from eye: float3, strength: Float = 0.5) {
        let p = game.pose(of: m)
        for i in 0..<2 {
            let g = game.mechGround(float3(p.ankle[i].x, m.pos.y, p.ankle[i].z))
            let h = p.ankle[i].y - Mech.ankle - g
            let k = "\(key)\(i)"
            let was = values[k] ?? 0
            values[k] = h
            if was > 0.25 && h <= 0.25 {
                let near = saturate(1 - length(p.ankle[i] - eye) / 45)
                kick(strength * near)
                cue("thud", 0.15 + 0.55 * near)
                if near > 0.3 { TrailerFX.dustRing(self, at: float3(p.ankle[i].x, g, p.ankle[i].z), radius: 2, count: 10, scale: 0.55) }
            }
        }
    }
}

enum TrailerScenes {
    /// Where the mech comes down on Congress Avenue, a block south of Sixth Street.
    static let hero = float2(0, -60)
    /// Where the ship's line crosses Congress.
    static let shipOverCongress: Float = 0.531

    static var all: [TrailerScene] {
        [shipReveal, shipFlank, rampJump, skydiveFollow, skydiveTop, land, gunfight, knock, cash, buyMenu, mechSky, mechLand, mechRise,
         mechPilot, mechRun, mechFeet, cannon, rockets, rocketImpact, sword, lockOn, launcher, homing, wreck, suitJump, suitMech, suitWall,
         carStomp, wallBlast, holeView, locals, mechDuel, stomp, wallHit,
         buyBack, revive, ring, botMechs, cannonClose, dashHero, sword2, salvoWide, charge, slowRocket, heroFinal, black]
    }

    // MARK: the drop

    /// Over the city at 420 metres: the ship passes a camera hanging in the air, its four props turning.
    static let shipReveal = TrailerScene(name: "ship_reveal", setup: { st in
        st.flyShip(at: shipOverCongress - st.shipRate * 9.5)
    }, camera: { st, time in
        let (f, r) = st.shipAxes
        let ship = st.r.shipPos
        let u = ease(time.u)
        let eye = ship - f * mixf(30, 52, u) - r * mixf(9, 22, u) + up * mixf(2, 13, u)
        return cam(eye, ship + f * mixf(30, 90, u) - up * mixf(4, 40, u), mixf(46, 54, u), roll: 0.05 * (1 - u))
    }, ambience: { st, _ in (0.2, st.r.shipPos) }, still: 0.5)

    /// Along its flank, nose to tail, to the open ramp.
    static let shipFlank = TrailerScene(name: "ship_flank", setup: { st in
        st.flyShip(at: shipOverCongress - st.shipRate * 4.6)
    }, camera: { st, time in
        let (f, r) = st.shipAxes
        let s = st.r.shipPos
        let u = ease(time.u)
        return cam(s + r * 15 + up * mixf(3, -1, u) + f * mixf(22, -16, u), s + f * mixf(6, -22, u) - up * 2, 52)
    }, ambience: { st, _ in (0.3, st.r.shipPos) })

    /// Under the tail as the squad goes off the ramp, one after another, and drops away toward the city.
    static let rampJump = TrailerScene(name: "ramp_jump", setup: { st in
        st.flyShip(at: shipOverCongress - st.shipRate * 3.4)
        for i in 0..<4 { st.offstage(st.cast(i)) }
    }, direct: { st, t in
        let (f, _) = st.shipAxes
        let yaw = atan2(-f.x, -f.z)
        for (i, at) in [Float(0.35), 0.8, 1.2, 1.65].enumerated() where t >= at {
            let s = st.cast(i)
            if s.kit.aboard { st.game.leaveShip(s, st.r) }
            var c = UserCmd(yaw: yaw + Float(i - 1) * 0.2, pitch: -1.05)
            c.forward = 1
            st.commands[s.id] = c
        }
    }, camera: { st, time in
        let (f, r) = st.shipAxes
        let s = st.r.shipPos
        return cam(s - f * 17 - up * 1.8 + r * 3, s - f * 62 - up * 26 + r * 2, 54, roll: 0.04 * sin(time.t * 2))
    }, ambience: { st, _ in (0.6, st.r.shipPos) }, still: 0.75)

    /// Diving with the squad, the city coming up under them.
    static let skydiveFollow = TrailerScene(name: "skydive_follow", setup: { st in
        let lead = st.at(-60, 140, up: 240)
        let yaw = yawToward(lead, st.at(hero.x, hero.y))
        let offsets: [float3] = [.zero, rightOf(yaw) * 7 - ahead(yaw) * 4 + up * 3, -rightOf(yaw) * 8 - ahead(yaw) * 6 - up * 2, rightOf(yaw) * 3 - ahead(yaw) * 12 + up * 5]
        for i in 0..<4 {
            let s = st.onstage(st.cast(i), at: lead, yaw: yaw)
            s.pos = lead + offsets[i]
            st.game.beginSkydive(s, velocity: ahead(yaw) * 14 + float3(0, -36, 0))
        }
        st.values["yaw"] = yaw
    }, direct: { st, t in
        let yaw = st.values["yaw"]!
        for i in 0..<4 {
            var c = UserCmd(yaw: yaw + 0.06 * sin(t * 1.3 + Float(i)), pitch: -1.1)
            c.forward = 1
            c.strafe = 0.4 * sin(t * 0.9 + Float(i) * 2)
            st.commands[st.cast(i).id] = c
        }
    }, camera: { st, time in
        let s = st.cast(0)
        let yaw = st.values["yaw"]!
        let p = s.pos + float3(0, 1, 0)
        return cam(p + up * 4.5 - ahead(yaw) * 5.5 + rightOf(yaw) * 1.6, p + ahead(yaw) * 14 - up * 32, 62, roll: 0.08 * sin(time.t * 1.7))
    }, ambience: { _, _ in (1, nil) }, preroll: 0.5)

    /// Straight down from above the squad as they spread out over the grid.
    static let skydiveTop = TrailerScene(name: "skydive_top", setup: { st in
        let c = st.at(-20, 30, up: 190)
        for i in 0..<4 {
            let a = Float(i) * .pi / 2 + 0.4
            let s = st.onstage(st.cast(i), at: c, yaw: a)
            s.pos = c + float3(cos(a), 0, sin(a)) * 3 + float3(0, Float(i % 2) * 2, 0)
            st.game.beginSkydive(s, velocity: float3(cos(a), 0, sin(a)) * 1.5 + float3(0, -16, 0))
            s.yaw = atan2(-cos(a), -sin(a))
        }
        st.marks["c"] = c
    }, direct: { st, t in
        for i in 0..<4 {
            let s = st.cast(i)
            var cmd = UserCmd(yaw: s.yaw, pitch: -0.2)
            cmd.forward = 0.12
            st.commands[s.id] = cmd
        }
    }, camera: { st, time in
        let pts = (0..<4).map { st.cast($0).pos }
        let c = pts.reduce(.zero, +) / 4
        let eye = c + up * (7 + 3 * time.u)
        return cam(eye, eye - up * 100 + float3(0.01, 0, 0), 64, roll: 0.5 + 0.35 * time.u)
    }, ambience: { _, _ in (1, nil) }, preroll: 0.2)

    /// Feet first onto the avenue, on the hit.
    static let land = TrailerScene(name: "land", setup: { st in
        let p = st.at(-5, -15)
        let s = st.onstage(st.cast(0), at: p, yaw: .pi * 0.85)
        s.pos = p + float3(0, 15.5, 0)
        st.game.beginSkydive(s, velocity: float3(1, -38, 0))
        st.marks["p"] = p
    }, direct: { st, t in
        let s = st.cast(0)
        if s.onGround && st.values["landed"] == nil {
            st.values["landed"] = 1
            st.kick(0.45)
            st.cue("thud", 0.6)
            TrailerFX.dustRing(st, at: s.pos, radius: 0.5, count: 10, scale: 0.22)
        }
        var c = UserCmd(yaw: .pi * 0.85, pitch: 0)
        if t > 0.25 { c.forward = 1; c.sprint = true }
        st.commands[s.id] = c
    }, camera: { st, time in
        let p = st.marks["p"]!
        let eye = p + float3(4.5, 0.35, -6.5)
        return cam(eye + float3(0, 0.25 * time.u, 0), p + float3(0, 1.4 + 1.2 * (1 - time.u), 0), 50)
    }, preroll: 0.4, still: 0.3)

    // MARK: the fight

    private static func fightSetup(_ st: TrailerStage, enemyHealth: Float) {
        let me = st.onstage(st.cast(0), at: st.at(9, -8), yaw: 0, gun: .rifle)
        let mate = st.onstage(st.cast(1), at: st.at(13, -12), yaw: 0, gun: .carbine)
        let a = st.onstage(st.cast(3), at: st.at(-6, -34), yaw: .pi, gun: .smg)
        let b = st.onstage(st.cast(4), at: st.at(-11, -40), yaw: .pi, gun: .rifle)
        a.health = enemyHealth
        a.kit.shield = 0
        _ = (me, mate, b)
    }
    private static func fightDirect(_ st: TrailerStage, _ t: Float) {
        let me = st.cast(0), mate = st.cast(1), a = st.cast(3), b = st.cast(4)
        let target = a.alive && !a.kit.downed ? a : b
        for (i, s) in [me, mate].enumerated() {
            var aim = st.aim(s, at: target.chest + float3(0, 0.1, 0))
            aim.yaw += 0.004 * sin(t * 9 + Float(i))
            var c = UserCmd(yaw: aim.yaw, pitch: aim.pitch)
            c.fire = fmod(t + Float(i) * 0.3, 1.1) < 0.8
            c.scopeToggle = false
            c.strafe = i == 1 ? 0.5 * sin(t * 2) : 0
            st.commands[s.id] = c
        }
        for (i, s) in [a, b].enumerated() where s.alive && !s.kit.downed {
            var aim = st.aim(s, at: me.chest + float3(1.6 + Float(i), 0.9, 0))
            aim.yaw += 0.03 * sin(t * 5 + Float(i))
            var c = UserCmd(yaw: aim.yaw, pitch: aim.pitch)
            c.fire = fmod(t + Float(i) * 0.5, 1.0) < 0.65
            c.strafe = (i == 0 ? 1 : -1) * 0.7
            st.commands[s.id] = c
        }
        if !a.alive || a.kit.downed {
            var c = UserCmd(yaw: a.yaw, pitch: 0)
            c.forward = 0.6
            st.commands[a.id] = c
        }
    }

    /// Across the avenue, over a shoulder: tracers both ways.
    static let gunfight = TrailerScene(name: "gunfight", setup: { st in
        fightSetup(st, enemyHealth: 100)
    }, direct: fightDirect, camera: { st, time in
        let me = st.cast(0)
        let f = ahead(me.yaw), r = rightOf(me.yaw)
        let eye = me.pos + float3(0, 1.62, 0) - f * 1.9 + r * 0.85
        return cam(eye + r * 0.3 * time.u, st.cast(3).chest, 21)
    }, preroll: 0.3)

    /// The one they hit goes down.
    static let knock = TrailerScene(name: "knock", setup: { st in
        fightSetup(st, enemyHealth: 22)
    }, direct: { st, t in
        fightDirect(st, t)
        let a = st.cast(3)
        if t > 0.5 && a.alive && !a.kit.downed { st.game.fall(a, by: st.cast(0), weapon: "AKM RIFLE", headshot: false) }
    }, camera: { st, time in
        let a = st.cast(3)
        let eye = st.at(-1, -28, up: 0.6)
        return cam(eye + float3(-1.2 * time.u, 0, 0), a.pos + float3(0, 0.9, 0), 40)
    }, preroll: 0.35, still: 0.6)

    /// Cash off one of the city's own people: the money comes up to ten thousand.
    static let cash = TrailerScene(name: "cash", setup: { st in
        let me = st.onstage(st.cast(0), at: st.at(7, -30), yaw: 0.3, gun: .rifle)
        me.money = 9650
        let at = me.pos + ahead(0.3) * 2.2
        st.r.addLoot(LootItem(type: .cash, count: 350, pos: float3(at.x, st.ground(at), at.z)))
        me.pitch = -0.62
    }, direct: { st, t in
        let me = st.cast(0)
        var c = UserCmd(yaw: 0.3 + 0.04 * t, pitch: -0.6 + 0.3 * ease((t - 0.7) / 0.6))
        c.forward = t < 0.95 ? 0.55 : 0
        st.commands[me.id] = c
    }, hud: true, still: 0.8, letterbox: false)

    /// At a buy station with the money: MECH, ten thousand.
    static let buyMenu = TrailerScene(name: "buy_menu", setup: { st in
        let s = st.station(near: st.at(hero.x, hero.y))
        let front = float3(sin(s.yaw), 0, cos(s.yaw))
        let me = st.onstage(st.cast(0), at: s.pos + front * 1.6, yaw: 0, gun: .rifle)
        let d = s.pos + float3(0, 1.1, 0) - me.eye
        me.yaw = atan2(-d.x, -d.z)
        me.pitch = asin(d.y / length(d))
        me.money = 10050
        st.hud.showBuy = true
        st.buyPointing = RoyaleShopItem.mech.rawValue
    }, direct: { st, t in
        let me = st.cast(0)
        st.commands[me.id] = UserCmd(yaw: me.yaw, pitch: me.pitch)
        if t > 0.85 && st.values["bought"] == nil {
            st.values["bought"] = 1
            st.buyClick = true
        }
    }, hud: true, still: 0.5, letterbox: false)

    // MARK: the mech comes down

    private static func dropMech(_ st: TrailerStage, landingAt tau: Float) -> Mech {
        let p = st.at(hero.x, hero.y)
        let m = st.mech(at: p, yaw: 0, squad: 0, owner: st.cast(0).id, dropping: true)
        m.dropT = st.shot.gameTime(at: tau)
        st.mechIDs["m"] = m.id
        return m
    }
    private static func burnWhileFalling(_ st: TrailerStage, _ t: Float) {
        guard let m = st.game.mech(st.mechIDs["m"]) else { return }
        let dt = t - (st.values["lastT"] ?? (t - 1 / 60))
        st.values["lastT"] = t
        if !m.landed {
            let height = m.shownPos.y - m.pos.y
            if randf(0, 1) < dt * 60 { TrailerFX.trail(st, at: m.shownPos + float3(0, 2, 0), heat: saturate(height / 40)) }
        } else if st.values["landed"] == nil {
            st.values["landed"] = 1
            st.kick(1.0, flash: 0.35)
            st.cue("thud", 1)
            TrailerFX.dustRing(st, at: m.pos, radius: 6, count: 70)
            TrailerFX.fireball(st, at: m.pos + float3(0, 1.5, 0), radius: 2.5)
        }
    }

    /// From the street: something burning in the sky, coming straight down between the towers.
    static let mechSky = TrailerScene(name: "mech_sky", setup: { st in
        _ = dropMech(st, landingAt: 2.6)
    }, direct: { st, t in burnWhileFalling(st, t) }, camera: { st, time in
        let eye = st.at(9, 55, up: 1.4)
        let m = st.game.mech(st.mechIDs["m"])!
        let aimAt = mix3(m.shownPos + float3(0, 6, 0), st.at(hero.x, hero.y, up: 120), 0.35)
        return cam(eye, aimAt, 44, roll: -0.03)
    }, preroll: 0.3, still: 0.55)

    /// Slow motion down the last few metres, then the hit: dust out across the avenue.
    static let mechLand = TrailerScene(name: "mech_land", setup: { st in
        _ = dropMech(st, landingAt: 1.555)
    }, direct: { st, t in burnWhileFalling(st, t) }, camera: { st, time in
        let p = st.at(hero.x, hero.y)
        let eye = p + float3(-10, 0.7, -28) + float3(1.5, 0.3, 3) * ease(time.u)
        return cam(eye, p + float3(0, 8, 0), 54)
    }, speed: { u in u < 0.5 ? 0.24 : mixf(0.24, 1, ease((u - 0.5) / 0.2)) }, still: 0.45)

    /// Looking up at it, standing in the dust: fifteen metres of it.
    static let mechRise = TrailerScene(name: "mech_rise", setup: { st in
        let p = st.at(hero.x, hero.y)
        let m = st.mech(at: p, yaw: 0.35, squad: 0, owner: st.cast(0).id)
        st.mechIDs["m"] = m.id
        st.pilot(st.cast(0), m)
        TrailerFX.dustRing(st, at: m.pos, radius: 6, count: 26)
    }, direct: { st, t in
        let m = st.game.mech(st.mechIDs["m"])!
        st.commands[st.cast(0).id] = UserCmd(yaw: 0.35 - 0.45 * ease(t / 1.2), pitch: -0.15 + 0.1 * ease(t / 1.2))
        _ = m
    }, camera: { st, time in
        let m = st.game.mech(st.mechIDs["m"])!
        let a = mixf(-0.55, -0.25, ease(time.u))
        let eye = m.pos + float3(sin(a), 0, -cos(a)) * 13 + float3(0, 0.6, 0)
        return cam(eye, chest(m) + float3(0, 1, 0), 58)
    }, preroll: 0.4)

    /// In the pilot's seat, the HUD up: away down the avenue at a run.
    static let mechPilot = TrailerScene(name: "mech_pilot", setup: { st in
        let p = st.at(4, -40)
        let m = st.mech(at: p, yaw: 0, squad: 0, owner: st.cast(0).id)
        st.onstage(st.cast(0), at: p, yaw: 0)
        st.pilot(st.cast(0), m)
        st.cast(0).money = 50
        st.mechIDs["m"] = m.id
    }, direct: { st, t in
        var c = UserCmd(yaw: 0.02 * sin(t * 1.5), pitch: -0.12)
        c.forward = 1
        c.sprint = t > 0.3
        st.commands[st.cast(0).id] = c
    }, hud: true, preroll: 0.2, letterbox: false)

    private static func runningMech(_ st: TrailerStage, x: Float, z: Float, yaw: Float) -> Mech {
        let p = st.at(x, z)
        let m = st.mech(at: p, yaw: yaw, squad: 0, owner: st.cast(0).id)
        st.pilot(st.cast(0), m)
        st.mechIDs["m"] = m.id
        return m
    }

    /// Beside it at a run, down at its feet, then the thrusters: a dash.
    static let mechRun = TrailerScene(name: "mech_run", setup: { st in
        _ = runningMech(st, x: 4, z: -20, yaw: 0)
    }, direct: { st, t in
        var c = UserCmd(yaw: 0, pitch: -0.05)
        c.forward = 1
        c.sprint = true
        c.jump = t > 0.95 && t < 1.0
        st.commands[st.cast(0).id] = c
        let m = st.game.mech(st.mechIDs["m"])!
        if t >= 0 { st.footfalls(m, key: "f", from: st.frame.eye, strength: 0.35) }
        if m.dashT > 0 { st.kick(0.25) }
    }, camera: { st, time in
        let m = st.game.mech(st.mechIDs["m"])!
        // Following, but not quite keeping up with the dash.
        let z0 = st.values["camz"] ?? (m.pos.z - 10)
        let want = m.pos.z - 9
        let z = z0 + (want - z0) * Swift.min(1, 6 / 60)
        st.values["camz"] = z
        let eye = float3(-9, st.ground(float3(-9, m.pos.y, z)) + 1.1, z)
        return cam(eye, m.pos + float3(1, 8, 2), 64)
    }, preroll: 1.0, still: 0.6)

    /// On the road in its path: it walks right over the camera.
    static let mechFeet = TrailerScene(name: "mech_feet", setup: { st in
        _ = runningMech(st, x: 0, z: -95, yaw: .pi)
        st.marks["eye"] = st.at(0.0, -72, up: 0.35)
    }, direct: { st, t in
        var c = UserCmd(yaw: .pi, pitch: -0.1)
        c.forward = 1
        st.commands[st.cast(0).id] = c
        st.footfalls(st.game.mech(st.mechIDs["m"])!, key: "f", from: st.marks["eye"]!, strength: 0.8)
    }, camera: { st, time in
        let m = st.game.mech(st.mechIDs["m"])!
        let eye = st.marks["eye"]!
        return cam(eye, m.pos + float3(0, 9, 0) + float3(0, 0, 3), 70)
    }, preroll: 0.6, still: 0.65)

    /// Two mechs up the avenue from each other: ours and theirs.
    private static func faceOff(_ st: TrailerStage, gap: Float, theirHealth: Float = Mech.maxHealth) -> (Mech, Mech) {
        let a = st.mech(at: st.at(hero.x, hero.y), yaw: 0, squad: 0, owner: st.cast(0).id)
        let b = st.mech(at: st.at(hero.x + 2, hero.y - gap), yaw: .pi, squad: 1, owner: st.cast(3).id)
        st.pilot(st.cast(0), a)
        st.pilot(st.cast(3), b)
        b.health = theirHealth
        st.mechIDs["a"] = a.id
        st.mechIDs["b"] = b.id
        return (a, b)
    }
    private static func aimMech(_ st: TrailerStage, _ s: Soldier, _ m: Mech, at target: float3, _ build: (inout UserCmd) -> Void = { _ in }) {
        let a = Mech.aim(at: target, from: m, yaw: m.yaw)
        var c = UserCmd(yaw: a.yaw, pitch: a.pitch)
        build(&c)
        st.commands[s.id] = c
    }

    /// Close on the rotary cannon: it spins up and lets go down the avenue.
    static let cannon = TrailerScene(name: "cannon", setup: { st in
        _ = faceOff(st, gap: 110)
    }, direct: { st, t in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        aimMech(st, st.cast(0), a, at: chest(b) + float3(2 * sin(t * 3), -2, 0)) { $0.fire = t > 0.2 }
        aimMech(st, st.cast(3), b, at: chest(a))
        if a.firing && a.spin >= 1 { st.kick(0.18) }
    }, camera: { st, time in
        let a = st.game.mech(st.mechIDs["a"])!
        let p = st.game.pose(of: a)
        let muzzle = a.gunMuzzle(p)
        let f = ahead(a.yaw), r = rightOf(a.yaw)
        let eye = muzzle - f * mixf(7, 5.5, time.u) + r * 4.6 + up * 0.9
        return cam(eye, muzzle + f * 10 - up * 1.0, 48)
    }, still: 0.7)

    /// From behind its left shoulder: four rockets off the pod, one after another.
    static let rockets = TrailerScene(name: "rockets", setup: { st in
        _ = faceOff(st, gap: 120)
    }, direct: { st, t in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        let take = st.take
        aimMech(st, st.cast(0), a, at: chest(b)) {
            $0.grenade = t > 0.55 && t < 0.6
            if take == 1 { $0.forward = 0.7; $0.fire = t > 0.95 }
        }
        aimMech(st, st.cast(3), b, at: chest(a))
        if t > 0.55 && a.salvoLeft > 0 { st.kick(0.2) }
        if take == 1 { st.footfalls(a, key: "f", from: st.frame.eye, strength: 0.3) }
    }, camera: { st, time in
        let a = st.game.mech(st.mechIDs["a"])!
        let f = ahead(a.yaw), r = rightOf(a.yaw)
        if st.take == 1 {
            let start = st.marks["start"] ?? a.pos
            st.marks["start"] = start
            let eye = start + f * 36 - r * 10 + up * 1.2
            return cam(eye + f * 4 * time.u, chest(a) - up * 1, 44)
        }
        let pod = a.rocketMuzzle(st.game.pose(of: a))
        let eye = a.pos + f * 15 - r * 13 + up * 2.5
        return cam(eye - r * 1.5 * time.u, mix3(pod, chest(a), 0.3) + f * 4, 50)
    }, still: 0.45)

    /// At the other end: the rockets come in and hit.
    static let rocketImpact = TrailerScene(name: "rocket_impact", setup: { st in
        let (a, _) = faceOff(st, gap: 100)
        st.values["fired"] = 0
        _ = a
    }, direct: { st, t in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        aimMech(st, st.cast(0), a, at: chest(b)) { $0.grenade = t > -1.3 && t < -1.25 }
        aimMech(st, st.cast(3), b, at: chest(a))
        let before = st.game.projectiles
        st.values["n"] = Float(before.count)
        _ = before
    }, camera: { st, time in
        let b = st.game.mech(st.mechIDs["b"])!
        let eye = b.pos + float3(-10, 2.5, 26) + float3(1.5, 0, 0) * time.u
        return cam(eye, chest(b) - float3(0, 2, 0), 50)
    }, preroll: 1.4, still: 0.3)

    /// The sword: out of the forearm and down through the other mech, slowly, then all at once.
    static let sword = TrailerScene(name: "sword", setup: { st in
        _ = faceOff(st, gap: 13)
    }, direct: { st, t in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        aimMech(st, st.cast(0), a, at: chest(b)) { $0.drop = t > 0.04 && t < 0.07 }
        aimMech(st, st.cast(3), b, at: chest(a))
        if a.swingT >= Mech.swingStrike && st.values["cut"] == nil {
            st.values["cut"] = 1
            st.kick(0.9, flash: 0.3)
            st.cue("thud", 1)
            TrailerFX.fireball(st, at: chest(b), radius: 2)
        }
    }, camera: { st, time in
        let a = st.game.mech(st.mechIDs["a"])!
        let mid = (a.pos + st.game.mech(st.mechIDs["b"])!.pos) / 2
        let a0: Float = -2.2, a1: Float = -1.95
        let ang = mixf(a0, a1, ease(time.u))
        let eye = mid + float3(cos(ang), 0, sin(ang)) * 26 + float3(0, 2, 0)
        return cam(eye, mid + float3(0, 9, 0), 48)
    }, speed: { u in u < 0.62 ? 0.28 : mixf(0.28, 1, ease((u - 0.62) / 0.1)) }, still: 0.45)

    // MARK: on foot against mechs

    /// Down the rocket launcher's sight, the HUD up: holding on their mech until it locks. (Stands in for the suit.)
    static let lockOn = TrailerScene(name: "lock_on", setup: { st in
        let me = st.onstage(st.cast(0), at: st.take == 0 ? st.at(12, -10) : st.at(-13, -150), yaw: 0, gun: .rocketLauncher)
        me.mag[0] = 1
        me.kit.ammo[AmmoType.rocket.rawValue] = 4
        let b = st.mech(at: st.take == 0 ? st.at(-3, -95) : st.at(4, -75), yaw: st.take == 0 ? .pi / 2 : -.pi / 2, squad: 1, owner: st.cast(3).id)
        st.pilot(st.cast(3), b)
        st.mechIDs["b"] = b.id
    }, direct: { st, t in
        let me = st.cast(0), b = st.game.mech(st.mechIDs["b"])!
        let aim = st.aim(me, at: chest(b))
        var c = UserCmd(yaw: aim.yaw, pitch: aim.pitch)
        me.scoped = true
        c.fire = t > 1.25 && t < 1.3
        st.commands[me.id] = c
        var w = UserCmd(yaw: st.take == 0 ? .pi / 2 : -.pi / 2, pitch: 0)
        w.forward = 1
        st.commands[st.cast(3).id] = w
    }, hud: true, preroll: 0.5, still: 0.6, letterbox: false)

    /// Over a shoulder: the rocket launcher up, locked on their mech, and away. (Stands in for the suit's rocket pistol.)
    static let launcher = TrailerScene(name: "launcher", setup: { st in
        let me = st.onstage(st.cast(0), at: st.at(-6, -28), yaw: 0, gun: .rocketLauncher)
        me.mag[0] = 1
        me.kit.ammo[AmmoType.rocket.rawValue] = 4
        let b = st.mech(at: st.at(4, -100), yaw: .pi * 0.75, squad: 1, owner: st.cast(3).id)
        st.pilot(st.cast(3), b)
        st.mechIDs["b"] = b.id
    }, direct: { st, t in
        let me = st.cast(0), b = st.game.mech(st.mechIDs["b"])!
        let aim = st.aim(me, at: chest(b))
        var c = UserCmd(yaw: aim.yaw, pitch: aim.pitch)
        me.scoped = true
        c.fire = t > 0.35 && t < 0.4
        st.commands[me.id] = c
        var w = UserCmd(yaw: .pi * 0.75, pitch: 0)
        w.forward = 1
        st.commands[st.cast(3).id] = w
    }, camera: { st, time in
        let me = st.cast(0), b = st.game.mech(st.mechIDs["b"])!
        let f = ahead(me.yaw), r = rightOf(me.yaw)
        let eye = me.pos + float3(0, 1.55, 0) - f * 1.7 + r * 0.75 - f * 0.6 * ease(time.u)
        return cam(eye, mix3(chest(b), me.eye + f * 20, 0.25), 36)
    }, preroll: 1.3, still: 0.35)

    /// Chasing a locked rocket as it bends after a dashing mech.
    static let homing = TrailerScene(name: "homing", setup: { st in
        let shooter = st.onstage(st.cast(0), at: st.at(0, -10), yaw: 0, gun: .rocketLauncher)
        let b = st.mech(at: st.at(-5, -100), yaw: 0, squad: 1, owner: st.cast(3).id)
        st.pilot(st.cast(3), b)
        st.mechIDs["b"] = b.id
        let from = shooter.eye + float3(0.3, -0.1, -0.8)
        let dir = normalize(chest(b) + float3(-8, 0, 0) - from)
        st.game.projectiles.append(Projectile(kind: .rocket, pos: from, vel: dir * Launchers.rocketSpeed, shooter: shooter.id, mech: -1,
                                              life: Projectile.Kind.rocket.life, target: b.id))
        st.marks["last"] = from
    }, direct: { st, t in
        var w = UserCmd(yaw: 0, pitch: 0)
        w.forward = 1
        w.sprint = true
        w.strafe = t > 0.5 ? 1 : 0
        w.jump = (t > 0.55 && t < 0.6) || (t > 1.0 && t < 1.05)
        st.commands[st.cast(3).id] = w
        if let r = st.game.projectiles.first {
            st.marks["last"] = r.pos
            st.marks["vel"] = r.vel
        }
    }, camera: { st, time in
        // Behind the rocket, swinging round after it as it turns; where it was once it has gone off.
        let p = st.marks["last"]!
        let v = normalize(st.marks["vel"] ?? float3(0, 0, -1))
        let back = st.marks["camBack"] ?? v
        let b2 = normalize(back + (v - back) * 0.1)
        st.marks["camBack"] = b2
        if !st.game.projectiles.isEmpty || st.marks["eye"] == nil { st.marks["eye"] = p - b2 * 7 + up * 1.8 + rightOf(atan2(-b2.x, -b2.z)) * 1.0 }
        return cam(st.marks["eye"]!, p + b2 * 22, 50)
    }, still: 0.5)

    /// It goes up: fire right through it, the pilot thrown clear.
    static let wreck = TrailerScene(name: "wreck", setup: { st in
        let (a, b) = faceOff(st, gap: 40, theirHealth: 300)
        _ = a
        b.yaw = .pi * 0.8
    }, direct: { st, t in
        let a = st.game.mech(st.mechIDs["a"]), b = st.game.mech(st.mechIDs["b"])
        if let a, let b { aimMech(st, st.cast(0), a, at: chest(b)) }
        if let b, t > 0.06 {
            TrailerFX.mechBlast(st, b)
            st.kick(1, flash: 0.9)
            st.cue("thud", 1)
            st.game.damageMech(b, 5000, by: st.cast(0), at: chest(b))
            // Blown apart on the music's hit, not collapsing first as a wreck does in the game (`MechStates.swift`):
            // the shot is over before the collapse would be.
            st.game.wreckMech(b, by: st.cast(0), now: true)
        }
    }, camera: { st, time in
        let c = st.at(hero.x + 2, hero.y - 40)
        if st.take == 1 {
            let eye = c + float3(9, 0.8, -26) + float3(-1, 0.2, -2) * time.u
            return cam(eye, c + float3(0, 8, 0), 60, roll: -0.05)
        }
        let eye = c + float3(-11, 1.2, 26) + float3(1.5, 0.4, 2) * time.u
        return cam(eye, c + float3(0, 8, 0), 58)
    }, speed: { u in mixf(0.22, 1, ease((u - 0.45) / 0.35)) }, still: 0.35)

    /// The city's own people: rocket launchers out of nowhere, at a mech.
    static let locals = TrailerScene(name: "locals", setup: { st in
        let b = st.mech(at: st.at(-4, -160), yaw: .pi, squad: 1, owner: st.cast(3).id)
        st.pilot(st.cast(3), b)
        st.mechIDs["b"] = b.id
        let spots: [float2] = [float2(8.5, -92), float2(5, -98), float2(11.5, -100), float2(2, -94)]
        for (i, q) in spots.enumerated() {
            let s = st.onstage(st.local(i), at: st.at(q.x, q.y), yaw: .pi * 0.2, gun: .smg)
            s.health = Game.npcHealth
            s.npcMind = NPCMind()
            s.npcMind.home = s.pos
            s.npcMind.idle = 5
        }
    }, direct: { st, t in
        var w = UserCmd(yaw: .pi, pitch: 0)
        w.forward = 0.5
        st.commands[st.cast(3).id] = w
        for i in 0..<4 {
            let s = st.local(i)
            // Quick on the trigger, one after another.
            let at: Float = 0.75 + Float(i) * 0.3
            if t > at - 0.05 && t < at && s.launcher == .rocketLauncher {
                s.npcMind.rocketT = 0
                s.npcMind.react = 0
            }
        }
    }, camera: { st, time in
        let l = st.local(0)
        let b = st.game.mech(st.mechIDs["b"])!
        let toward = normalize(float3(chest(b).x - l.pos.x, 0, chest(b).z - l.pos.z))
        let side = float3(-toward.z, 0, toward.x)
        let anchor = st.marks["anchor"] ?? l.pos
        st.marks["anchor"] = anchor + (l.pos - anchor) * 0.1
        let eye = anchor - toward * 2.6 + side * 0.9 + up * 1.55
        return cam(eye, chest(b) - up * 3, 42)
    }, still: 0.7)

    /// Ours and theirs across the intersection, cannons and rockets both ways.
    static let mechDuel = TrailerScene(name: "mech_duel", setup: { st in
        _ = faceOff(st, gap: 70)
    }, direct: { st, t in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        aimMech(st, st.cast(0), a, at: chest(b)) { $0.fire = true; $0.strafe = 0.6 }
        aimMech(st, st.cast(3), b, at: chest(a)) { $0.grenade = t > 0.1 && t < 0.15; $0.fire = t > 0.6; $0.strafe = -0.6 }
    }, camera: { st, time in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        let eye = a.pos + float3(-12, 12, 19) + float3(0, 0, -3) * time.u
        return cam(eye, chest(b) - up * 2, 52)
    }, preroll: 0.5)

    /// Low at the kerb as it stamps past. (Stands in for cars going up under its feet.)
    static let stomp = TrailerScene(name: "stomp", setup: { st in
        if st.take == 0 {
            _ = runningMech(st, x: 5, z: -110, yaw: .pi)
            st.marks["eye"] = st.at(14, -82, up: 0.5)
        } else {
            _ = runningMech(st, x: -4, z: -30, yaw: 0)
            st.marks["eye"] = st.at(-13, -62, up: 0.4)
        }
        st.values["yaw"] = st.take == 0 ? .pi : 0
    }, direct: { st, t in
        var c = UserCmd(yaw: st.values["yaw"]!, pitch: -0.1)
        c.forward = 1
        c.sprint = true
        st.commands[st.cast(0).id] = c
        st.footfalls(st.game.mech(st.mechIDs["m"])!, key: "f", from: st.marks["eye"]!, strength: 0.9)
    }, camera: { st, time in
        let m = st.game.mech(st.mechIDs["m"])!
        return cam(st.marks["eye"]!, m.pos + float3(0, 5, 0), 64)
    }, preroll: 0.4, still: 0.6)

    /// Rockets into the side of a tower. (Stands in for walls blown open.)
    static let wallHit = TrailerScene(name: "wall_hit", setup: { st in
        let m = runningMech(st, x: 0, z: -8, yaw: -.pi / 2)
        st.values["n"] = 0
        _ = m
    }, direct: { st, t in
        let m = st.game.mech(st.mechIDs["m"])!
        let wall = m.pos + float3(40, 16, -4)
        aimMech(st, st.cast(0), m, at: wall) { $0.grenade = t > -0.5 && t < -0.45; $0.fire = t > 0.5 }
    }, camera: { st, time in
        let m = st.game.mech(st.mechIDs["m"])!
        let eye = float3(-11, m.pos.y + 9, m.pos.z + 24)
        return cam(eye + float3(0.8, 0, -2) * time.u, float3(16, m.pos.y + 11, m.pos.z - 4), 56)
    }, preroll: 0.6, still: 0.5)

    // MARK: the anti-mech suit

    /// Flat out down the avenue at twice anyone's speed, a jump three times as high, the thrusters for a second one
    /// at the top of it, and both guns at the mech ahead on the way down.
    static let suitJump = TrailerScene(name: "suit_jump", setup: { st in
        let me = st.suited(st.cast(0), at: st.at(-6, 10), yaw: -0.03)
        let b = st.mech(at: st.at(4, -112), yaw: .pi, squad: 1, owner: st.cast(3).id)
        st.pilot(st.cast(3), b)
        st.mechIDs["b"] = b.id
        _ = me
    }, direct: { st, t in
        let me = st.cast(0), b = st.game.mech(st.mechIDs["b"])!
        let aim = st.suitAim(me, at: chest(b))
        var c = UserCmd(yaw: t < 0.25 ? -0.03 : aim.yaw, pitch: t < 0.25 ? 0 : aim.pitch)
        c.forward = 1
        c.sprint = true
        c.jump = st.press("jump", t, at: 0.2) || st.press("thrusters", t, at: 0.62)
        c.fire = t > 0.5
        c.scopeToggle = t > 0.78
        st.commands[me.id] = c
        var w = UserCmd(yaw: .pi, pitch: 0)
        w.forward = 0.4
        st.commands[st.cast(3).id] = w
    }, camera: { st, time in
        let me = st.cast(0)
        let z0 = st.values["camz"] ?? (me.pos.z - 2)
        let z = z0 + (me.pos.z - 3.5 - z0) * 0.12
        st.values["camz"] = z
        // Alongside, on the sunny side, rising after them more slowly than they rise.
        let groundY = st.ground(float3(me.pos.x + 4.6, me.pos.y, z))
        let y0 = st.values["camy"] ?? (groundY + 1.1)
        let y = y0 + (Swift.max(groundY + 1.1, me.pos.y + 0.4) - y0) * 0.1
        st.values["camy"] = y
        let eye = float3(me.pos.x + 4.6, y, z + 1.0)
        return cam(eye, me.pos + up * 2.0 + float3(-1.7, 0, -1.2), 52, roll: -0.04)
    }, preroll: 0.5, still: 0.6)

    /// The grapple into a mech's hull: hauled up onto it, and both guns at it from a metre away.
    static let suitMech = TrailerScene(name: "suit_mech", setup: { st in
        let me = st.suited(st.cast(0), at: st.at(-5, -66), yaw: 0)
        let b = st.mech(at: st.at(3, -98), yaw: .pi + 0.2, squad: 1, owner: st.cast(3).id)
        st.pilot(st.cast(3), b)
        st.mechIDs["b"] = b.id
        _ = me
    }, direct: { st, t in
        let me = st.cast(0), b = st.game.mech(st.mechIDs["b"])!
        let aim = st.suitAim(me, at: chest(b) + float3(0, 0.5, 0))
        var c = UserCmd(yaw: aim.yaw, pitch: aim.pitch)
        c.grapple = st.press("grapple", t, at: -0.12)
        let riding = me.motion.hook == .holding && me.motion.hookMech >= 0
        c.fire = riding || t > 1.1
        c.scopeToggle = riding && t > 0.7
        st.commands[me.id] = c
        var w = UserCmd(yaw: .pi + 0.2, pitch: 0)
        w.forward = 0.35
        st.commands[st.cast(3).id] = w
    }, camera: { st, time in
        let b = st.game.mech(st.mechIDs["b"])!
        let me = st.cast(0)
        let mid = mix3(me.pos, chest(b), 0.5)
        let eye = st.at(-12, -80, up: 2.0) + float3(0, 1.5, 2) * ease(time.u)
        return cam(eye, mix3(mid, chest(b), 0.25 + 0.3 * ease(time.u)), 60)
    }, preroll: 0.15, still: 0.55)

    /// The grapple into the side of a tower: up the face of it on the cable, off it on the thrusters, and rockets down
    /// at the mech in the street.
    static let suitWall = TrailerScene(name: "suit_wall", setup: { st in
        // Up the avenue for a tower whose face is as far off 6 m up as 14 m up, about twenty metres away: the hook goes
        // ten metres up it.
        var found: (spot: float3, bite: float3)?
        search: for z in stride(from: Float(-60), through: 60, by: 10) {
            for x in [Float(-4), 4] {
                let base = st.at(x, z)
                var best: (bite: float3, score: Float)?
                for j in 0..<24 {
                    let d = viewForward(yaw: Float(j) * .pi / 12, pitch: 0)
                    guard let low = st.world.raycast(origin: base + float3(0, 6, 0), dir: d, maxT: 32), low.t > 13,
                          let high = st.world.raycast(origin: base + float3(0, 13, 0), dir: d, maxT: 36), abs(high.t - low.t) < 1.5 else { continue }
                    let score = -abs(low.t - 20) - (d.x > 0 ? 2 : 0)
                    if best == nil || score > best!.score { best = (base + d * low.t + float3(0, 11.5, 0), score) }
                }
                if let b = best { found = (base, b.bite); break search }
            }
        }
        let spot = found?.spot ?? st.at(-2, 2)
        let bite = found?.bite ?? st.at(-19.5, -6, up: 17)
        if Trailer.debug { print("    suit_wall: from (\(spot.x), \(spot.z)) to (\(bite.x), \(bite.y), \(bite.z))\(found == nil ? ", none found" : "")") }
        let me = st.suited(st.cast(0), at: spot, yaw: 0)
        let b = st.mech(at: st.at(spot.x > 0 ? -4 : 4, spot.z - 40), yaw: .pi * 0.9, squad: 1, owner: st.cast(3).id)
        st.pilot(st.cast(3), b)
        st.mechIDs["b"] = b.id
        st.marks["bite"] = bite
        let toward = normalize(float3(bite.x - me.pos.x, 0, bite.z - me.pos.z))
        me.yaw = atan2(-toward.x, -toward.z)
        st.marks["toward"] = toward
    }, direct: { st, t in
        let me = st.cast(0), b = st.game.mech(st.mechIDs["b"])!
        let bite = st.marks["bite"]!
        var c: UserCmd
        if t < 0.78 {
            let a = st.suitAim(me, at: bite)
            c = UserCmd(yaw: a.yaw, pitch: a.pitch)
        } else {
            let a = st.suitAim(me, at: chest(b))
            let k = ease((t - 0.78) / 0.3)
            c = UserCmd(yaw: me.yaw + wrapAngle(a.yaw - me.yaw) * k, pitch: me.pitch + (a.pitch - me.pitch) * k)
            c.scopeToggle = t > 1.0
            c.fire = t > 1.05
        }
        c.grapple = st.press("grapple", t, at: -0.1) || st.press("letgo", t, at: 0.75)
        c.jump = st.press("thrusters", t, at: 0.8)
        st.commands[me.id] = c
        st.commands[st.cast(3).id] = UserCmd(yaw: .pi * 0.9, pitch: 0)
    }, camera: { st, time in
        let me = st.cast(0)
        let toward = st.marks["toward"]!
        let side = float3(-toward.z, 0, toward.x)
        let start = st.marks["start"] ?? me.pos
        st.marks["start"] = start
        // From the road, back and to one side, staying put and closing in on them as they go.
        let eye = start - toward * 5 + side * 7 + up * 1.3
        let look = me.pos + up * 1.0
        return cam(eye, mix3(look, st.marks["bite"]!, 0.08), mixf(58, 36, ease(time.u * 1.3)))
    }, preroll: 0.1, still: 0.5)

    // MARK: destruction

    /// A mech's foot comes down on a parked car: it goes up, and burns flattened where it stood.
    static let carStomp = TrailerScene(name: "car_stomp", setup: { st in
        guard let p = st.carPlan() else { print("    car_stomp: no car"); return }
        let m = st.mech(at: p.from, yaw: p.yaw, squad: 0, owner: st.cast(0).id)
        st.pilot(st.cast(0), m)
        st.mechIDs["m"] = m.id
        st.marks["mid"] = p.car.bounds.center
        st.marks["d"] = p.d
        st.values["prop"] = Float(p.car.prop)
    }, direct: { st, t in
        guard let m = st.game.mech(st.mechIDs["m"]), let d = st.marks["d"] else { return }
        var c = UserCmd(yaw: m.yaw, pitch: 0)
        c.forward = 1
        st.commands[st.cast(0).id] = c
        let prop = Int32(st.values["prop"]!)
        if st.world.damage.current.wrecks[prop] != nil && st.values["blown"] == nil {
            st.values["blown"] = t
            if Trailer.debug { print("    car_stomp: blown at \(t)") }
            // The game's own blast is the fireball: the wreck burning in it should show through as the smoke thins.
            st.kick(1, flash: 0.35)
            st.cue("thud", 1)
        }
        st.footfalls(m, key: "f", from: st.frame.eye, strength: 0.4)
        _ = d
    }, camera: { st, time in
        guard let mid = st.marks["mid"], let d = st.marks["d"] else { return cam(float3(0, 100, 0), float3(0, 99, -1)) }
        let side = float3(d.z, 0, -d.x)
        let eye = mid + side * (13 + 3 * ease(time.u)) + d * 6 + float3(0, 2.2 + 1.5 * ease(time.u), 0) - d * 4 * time.u
        let blown = st.values["blown"] != nil
        let target = blown ? mid + float3(0, 2.2, 0) : mid + d * 4 + float3(0, 4.5, 0)
        let was = st.marks["look"] ?? target
        let look = was + (target - was) * 0.15
        st.marks["look"] = look
        return cam(eye, look, 54)
    }, preroll: 0.35, still: 0.55)

    /// A rocket into a building's wall, from the street.
    static let wallBlast = TrailerScene(name: "wall_blast", setup: { st in
        guard let w = st.wallPlan() else { print("    wall_blast: no wall"); return }
        st.marks["at"] = w.at
        st.marks["n"] = w.n
    }, direct: { st, t in
        guard let at = st.marks["at"], let n = st.marks["n"] else { return }
        if st.press("rocket", t, at: 0.02) { st.rocketAtWall((at, n, 0)) }
    }, camera: { st, time in
        guard let at = st.marks["at"], let n = st.marks["n"] else { return cam(float3(0, 100, 0), float3(0, 99, -1)) }
        let right = float3(n.z, 0, -n.x)
        let eye = at + n * 9 - right * 2 + float3(0, 0.7, 0) + n * 1.2 * time.u
        return cam(eye, at + float3(0, 0.5, 0), 56)
    }, still: 0.6)

    /// Through the hole from inside, out to the street.
    static let holeView = TrailerScene(name: "hole_view", setup: { st in
        guard let w = st.wallPlan() else { print("    hole_view: no wall"); return }
        st.marks["at"] = w.at
        st.marks["n"] = w.n
        st.values["thick"] = w.thick
    }, direct: { st, t in
        guard let at = st.marks["at"], let n = st.marks["n"] else { return }
        if st.holeNear(at) == nil && st.press("rocket", t, at: -1.1) { st.rocketAtWall((at, n, 0)) }
    }, camera: { st, time in
        guard let at = st.marks["at"], let n = st.marks["n"] else { return cam(float3(0, 100, 0), float3(0, 99, -1)) }
        let c = st.holeNear(at)?.center ?? at
        let thick = st.values["thick"] ?? 0.3
        let right = float3(n.z, 0, -n.x)
        let eye = c - n * (thick + 3.4 - 0.8 * time.u) + right * 0.5 + float3(0, 0.2, 0)
        return cam(eye, c + n * 8 + float3(0, 0.6, 0), 60)
    }, preroll: 1.3, still: 0.5)

    // MARK: the squad

    /// Bought back: dropping from the sky over the buy station.
    static let buyBack = TrailerScene(name: "buy_back", setup: { st in
        let s = st.station(near: st.at(hero.x, hero.y))
        let front = float3(sin(s.yaw), 0, cos(s.yaw))
        let me = st.onstage(st.cast(0), at: s.pos + front * 2.5, yaw: 0, gun: .rifle)
        let mate = st.cast(1)
        mate.kit.aboard = false
        mate.alive = false
        st.game.buyBack(mate, over: s, by: me)
        mate.brain = nil
        st.marks["s"] = s.pos
        st.marks["front"] = front
        let landing = s.pos + front * 8 + float3(-front.z, 0, front.x) * 4
        st.marks["landing"] = landing
        var best = s.pos + front * 4 + up * 0.7
        for k in 0..<16 {
            let a = Float(k) * .pi / 8
            let eye = landing + float3(cos(a), 0, sin(a)) * 9 + up * 0.8
            if st.world.lineOfSight(eye, landing + up * 1.2) && st.world.lineOfSight(eye, landing + up * 40)
                && st.world.lineOfSight(eye, s.pos + up * 1.5) && abs(st.ground(eye) - landing.y) < 1.5 {
                best = float3(eye.x, st.ground(eye) + 0.8, eye.z)
                break
            }
        }
        st.marks["eye"] = best
        let d = mate.pos - me.eye
        me.yaw = atan2(-d.x, -d.z)
        me.pitch = asin(d.y / length(d))
    }, direct: { st, t in
        let mate = st.cast(1), me = st.cast(0)
        let s = st.marks["landing"]!
        let flat = float3(s.x - mate.pos.x, 0, s.z - mate.pos.z)
        var c = UserCmd(yaw: atan2(-flat.x, -flat.z), pitch: -1.2)
        c.forward = simd_clamp(length(flat) / 12, 0, 1)
        st.commands[mate.id] = c
        let aim = st.aim(me, at: mate.pos)
        st.commands[me.id] = UserCmd(yaw: aim.yaw, pitch: aim.pitch)
    }, camera: { st, time in
        // Falling with them, above and behind, the station coming up below.
        let s = st.marks["landing"]!
        let mate = st.cast(1)
        var away = float3(mate.pos.x - s.x, 0, mate.pos.z - s.z)
        away = length(away) > 0.5 ? normalize(away) : float3(0.6, 0, 0.8)
        let fixed = st.marks["away"] ?? away
        st.marks["away"] = fixed
        var eye = mate.pos + up * 4.5 + fixed * 5
        eye.y = Swift.max(eye.y, s.y + 5)
        let target = mix3(mate.pos, s, 0.55) - up * 2
        return cam(eye, target, 62, roll: 0.05 * sin(time.t * 1.3))
    }, ambience: { _, _ in (0.9, nil) }, preroll: 5.5, still: 0.4)

    /// Hands on a downed squadmate, rounds coming in, and up they get.
    static let revive = TrailerScene(name: "revive", setup: { st in
        let p = st.at(12, -50)
        let mate = st.onstage(st.cast(1), at: p, yaw: 1.2, gun: .carbine)
        let me = st.onstage(st.cast(0), at: p + float3(1.3, 0, 0.6), yaw: 0, gun: .rifle)
        mate.kit.downed = true
        mate.health = 0
        mate.kit.bleed = 70
        mate.kit.reviveT = 3.4
        mate.motion.crouchHeld = true
        let d = mate.pos - me.pos
        me.yaw = atan2(-d.x, -d.z)
        st.onstage(st.cast(3), at: st.at(-10, -95), yaw: .pi, gun: .rifle)
    }, direct: { st, t in
        let me = st.cast(0), mate = st.cast(1)
        var c = UserCmd(yaw: me.yaw, pitch: -0.3)
        c.use = true
        st.commands[me.id] = c
        if mate.kit.downed { st.commands[mate.id] = UserCmd(yaw: mate.yaw, pitch: 0) } else {
            st.commands[mate.id] = UserCmd(yaw: mate.yaw, pitch: 0)
        }
        let e = st.cast(3)
        var a = st.aim(e, at: me.chest + float3(2.5, 1.2, 1))
        a.yaw += 0.02 * sin(t * 7)
        var f = UserCmd(yaw: a.yaw, pitch: a.pitch)
        f.fire = fmod(t, 0.9) < 0.6
        st.commands[e.id] = f
    }, camera: { st, time in
        let mate = st.cast(1)
        let c = mate.pos + float3(0.6, 0.5, 0)
        let eye = c + float3(-2.6, 0.35, -2.4) + float3(0.4, 0.2, 0) * time.u
        return cam(eye, c + float3(0, 0.3, 0), 50)
    }, preroll: 0.2, still: 0.3)

    /// The ring's wall coming up the avenue behind them, and them running.
    static let ring = TrailerScene(name: "ring", setup: { st in
        st.r.center = float2(0, -900)
        st.r.radius = 900 - 55
        st.presenter.ringGlow = 3.5
        for i in 0..<3 {
            st.onstage(st.cast(i), at: st.at(Float(i) * 3 - 3, -72 - Float(i) * 2.5), yaw: 0, gun: .rifle)
        }
    }, direct: { st, t in
        st.r.radius = 900 - 55 - 9 * t
        for i in 0..<3 {
            var c = UserCmd(yaw: 0.05 * sin(t + Float(i)), pitch: 0)
            c.forward = 1
            c.sprint = true
            st.commands[st.cast(i).id] = c
        }
    }, camera: { st, time in
        let lead = st.cast(0).pos
        let eye = float3(-6, lead.y + 1.9, lead.z - 9)
        return cam(eye, float3(1, lead.y + 2.5, lead.z + 22), 50)
    }, preroll: 0.4)

    /// Bots at the controls: two of them fighting it out, their own way.
    static let botMechs = TrailerScene(name: "bot_mechs", setup: { st in
        let a = st.mech(at: st.at(hero.x, hero.y), yaw: 0, squad: 0, owner: st.cast(1).id)
        let b = st.mech(at: st.at(hero.x + 2, hero.y - 80), yaw: .pi, squad: 1, owner: st.cast(4).id)
        for (s, m, key) in [(st.cast(1), a, "a"), (st.cast(4), b, "b")] {
            st.pilot(s, m)
            s.brain = BotBrain(soldier: s)
            st.mechIDs[key] = m.id
        }
    }, direct: { st, _ in
        st.commands.removeAll()
    }, camera: { st, time in
        let a = st.game.mech(st.mechIDs["a"]), b = st.game.mech(st.mechIDs["b"])
        let c = ((a?.pos ?? .zero) + (b?.pos ?? .zero)) / 2
        let eye = float3(-7 + 3 * time.u, c.y + 13, c.z + 40)
        return cam(eye, c + up * 7, 50)
    }, preroll: 2.0)

    // MARK: the climax

    /// Right in on the barrels, spinning.
    static let cannonClose = TrailerScene(name: "cannon_close", setup: { st in
        _ = faceOff(st, gap: 90)
    }, direct: { st, t in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        aimMech(st, st.cast(0), a, at: chest(b)) { $0.fire = true }
        if a.firing && a.spin >= 1 { st.kick(0.3) }
    }, camera: { st, time in
        let a = st.game.mech(st.mechIDs["a"])!
        let p = st.game.pose(of: a)
        let muzzle = a.gunMuzzle(p)
        let f = ahead(a.yaw), r = rightOf(a.yaw)
        return cam(muzzle + r * 4.5 - f * 1.5 + up * 0.6, muzzle - f * 2.5, 40)
    }, preroll: 0.5)

    /// Straight at the camera, and the thrusters fire: past it in a blink.
    static let dashHero = TrailerScene(name: "dash_hero", setup: { st in
        _ = runningMech(st, x: 3, z: -120, yaw: .pi)
        st.marks["eye"] = st.at(-7, -84, up: 1.0)
    }, direct: { st, t in
        var c = UserCmd(yaw: .pi - 0.05, pitch: -0.05)
        c.forward = 1
        c.sprint = true
        c.jump = (t > 0.3 && t < 0.35) || (t > 0.75 && t < 0.8)
        st.commands[st.cast(0).id] = c
        let m = st.game.mech(st.mechIDs["m"])!
        if m.dashT > 0 { st.kick(0.4) }
        st.footfalls(m, key: "f", from: st.marks["eye"]!, strength: 0.5)
    }, camera: { st, time in
        let m = st.game.mech(st.mechIDs["m"])!
        if st.take == 1 {
            let eye = m.pos + float3(6, 3, -16)
            let follow = st.marks["follow"].map { $0 + (eye - $0) * 0.08 } ?? eye
            st.marks["follow"] = follow
            return cam(follow, m.pos + float3(0, 8, 0) + float3(0, 0, 20), 64)
        }
        return cam(st.marks["eye"]!, m.pos + float3(0, 8, 0), 58)
    }, preroll: 0.6, still: 0.45)

    /// The sword again, full speed, low and in front.
    static let sword2 = TrailerScene(name: "sword2", setup: { st in
        let (a, b) = faceOff(st, gap: 13)
        a.yaw = 0
        _ = b
    }, direct: { st, t in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        aimMech(st, st.cast(0), a, at: chest(b)) { $0.drop = t > 0.15 && t < 0.18 }
        if a.swingT >= Mech.swingStrike && st.values["cut"] == nil {
            st.values["cut"] = 1
            st.kick(1, flash: 0.35)
            st.cue("thud", 1)
            TrailerFX.fireball(st, at: chest(b) - float3(0, 2, 0), radius: 2.4)
        }
    }, camera: { st, time in
        let a = st.game.mech(st.mechIDs["a"])!
        let eye = a.pos + float3(-12, 1, 14)
        return cam(eye, a.pos + float3(0, 9.5, -6), 64, roll: 0.06)
    }, still: 0.55)

    /// High behind it: the whole avenue lit up, cannon and rockets.
    static let salvoWide = TrailerScene(name: "salvo_wide", setup: { st in
        _ = faceOff(st, gap: 130)
    }, direct: { st, t in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        aimMech(st, st.cast(0), a, at: chest(b)) { $0.fire = true; $0.grenade = t > 0.2 && t < 0.25 }
        aimMech(st, st.cast(3), b, at: chest(a)) { $0.fire = t > 0.4 }
    }, camera: { st, time in
        let a = st.game.mech(st.mechIDs["a"])!
        let eye = a.pos + float3(-9, 26, 30) + float3(0, -4, -6) * ease(time.u)
        return cam(eye, a.pos + float3(0, 4, -70), 46)
    }, preroll: 0.5)

    /// Two of them charging each other down the avenue.
    static let charge = TrailerScene(name: "charge", setup: { st in
        _ = faceOff(st, gap: 90)
    }, direct: { st, t in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        aimMech(st, st.cast(0), a, at: chest(b)) { $0.forward = 1; $0.sprint = true; $0.fire = t > 0.3; $0.jump = t > 0.9 && t < 0.95 }
        aimMech(st, st.cast(3), b, at: chest(a)) { $0.forward = 1; $0.sprint = true; $0.jump = t > 0.6 && t < 0.65 }
    }, camera: { st, time in
        let a = st.game.mech(st.mechIDs["a"])!, b = st.game.mech(st.mechIDs["b"])!
        let mid = (a.pos + b.pos) / 2
        let eye = float3(-12, mid.y + 1.6, mid.z + 4)
        return cam(eye, float3(3, mid.y + 8, mid.z), 74)
    }, preroll: 0.3)

    /// The breath before the end: a rocket going by in slow motion.
    static let slowRocket = TrailerScene(name: "slow_rocket", setup: { st in
        let shooter = st.onstage(st.cast(0), at: st.at(0, -10), yaw: 0, gun: .rocketLauncher)
        let b = st.mech(at: st.at(2, -80), yaw: .pi, squad: 1, owner: st.cast(3).id)
        st.pilot(st.cast(3), b)
        st.mechIDs["b"] = b.id
        let from = shooter.eye + float3(0.3, -0.1, -2)
        let dir = normalize(chest(b) - from)
        st.game.projectiles.append(Projectile(kind: .rocket, pos: from, vel: dir * Launchers.rocketSpeed, shooter: shooter.id, mech: -1,
                                              life: Projectile.Kind.rocket.life, target: b.id))
        st.marks["from"] = from
    }, direct: { st, _ in
        st.commands[st.cast(3).id] = UserCmd(yaw: .pi, pitch: 0)
        if let r = st.game.projectiles.first { st.marks["last"] = r.pos }
    }, camera: { st, time in
        let p = st.marks["last"] ?? st.marks["from"]!
        let from = st.marks["from"]!
        let b = st.game.mech(st.mechIDs["b"])!
        let dir = normalize(chest(b) - from)
        let eye = from + dir * 15 + rightOf(atan2(-dir.x, -dir.z)) * 2.4 + up * 0.5
        return cam(eye, p, 42)
    }, speed: { u in u < 0.8 ? 0.06 : 1 }, sound: 0.4, preroll: 0.15, still: 0.5)

    /// Last look: low under it, the blade out, against the sky.
    static let heroFinal = TrailerScene(name: "hero_final", setup: { st in
        let m = st.mech(at: st.at(hero.x, hero.y - 20), yaw: .pi - 0.35, squad: 0, owner: st.cast(0).id)
        st.mechIDs["m"] = m.id
        st.pilot(st.cast(0), m)
        // The cut lands as the title does.
        m.swingT = Mech.swingStrike - st.shot.gameTime(at: 0.91)
        TrailerFX.dustRing(st, at: m.pos, radius: 5, count: 30)
    }, direct: { st, t in
        let m = st.game.mech(st.mechIDs["m"])!
        st.commands[st.cast(0).id] = UserCmd(yaw: .pi - 0.35, pitch: -0.25)
        if m.swingT >= Mech.swingStrike && st.values["cut"] == nil {
            st.values["cut"] = 1
            st.kick(1, flash: 0.6)
        }
    }, camera: { st, time in
        let m = st.game.mech(st.mechIDs["m"])!
        let ang = mixf(1.08, 1.3, time.t / 6)
        var eye = m.pos + float3(cos(ang), 0, sin(ang)) * 27 + float3(0, 0.9, 0)
        eye.x = Swift.min(eye.x, 12)
        return cam(eye, chest(m) + float3(0, 1.5, 0), 50)
    }, speed: { u in u < 0.15 ? 0.3 : mixf(0.3, 1, ease((u - 0.15) / 0.06)) }, still: 0.1)

    /// Nothing: black, for a title card on its own.
    static let black = TrailerScene(name: "black", setup: { _ in }, camera: { _, _ in
        cam(float3(6000, -300, 6000), float3(6000, -310, 6001))
    })
}
