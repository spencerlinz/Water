import Foundation
import simd

// Bullets that travel, the way Apex Legends has them (its weapons are all projectiles: a launch speed for each gun, a
// little drag, gravity that only starts past a zeroing distance, and a bullet that grows a little as it goes, so a long
// shot isn't a pixel hunt; the server decides what each hits, the shooter's own machine drawing it at once).
//
// Here: each gun's bullet leaves the muzzle at its own speed (`WeaponDef.muzzleVelocity`: a pistol's 450 m/s, the AK's
// 650, the M4's 700, the FAL's 760, the marksman rifle's 820), loses a little of it to drag, and drops at 12 m/s² once it
// has gone 25 m: nothing in a fight across a room or a street, about a metre at 300 m, which takes it most of half a
// second to cross. It is 6 cm wider at 100 m against people (not walls). Each step the host sweeps the stretch it covered
// against what is drawn (`World.shotCast`), the soldiers, mechs and barrels, and the first thing it meets takes it as a
// hitscan shot did. Its first step is taken as it is fired, so anything within 11 m is hit at once. A client draws its
// own bullets the moment it fires; everyone's are drawn on every machine from the `shot` event. Launchers, the anti-mech
// suit's guns and the mechs' cannons are their own.

/// A bullet in flight: whose, from what gun (and its barrel work), where it is and how fast it goes, how far it has come.
/// A drawn one (`visual`) is only seen: a client's, which hits nothing.
struct Bullet {
    var shooter: Int
    var weapon: WeaponKind
    var mods: GunMods
    var pos: float3
    var vel: float3
    var travelled: Float = 0
    var age: Float = 0
    var visual: Bool
    /// The tracer's start for its first step: the muzzle, not the eye it is fired from.
    var muzzle: float3?
    /// Whose squad it is from, for one only drawn (`showBullet`): a cleric's bubble stops those of other squads.
    var squad: Int?
    /// A bot's target as it fired, for the shot statistics.
    var target: Int = -1
    /// A remote player's: the moment on the host's clock (ms) they saw everyone at as they fired. It is tested against
    /// everyone where they were then, and as it flies on, where they were that much later (`LagCompensation.swift`).
    var seenAt: Double = 0
    /// Which of a shotgun's pellets it is (`Shotguns.swift`): 0 for any other gun's bullet.
    var pellet = 0
    /// How much of its harm it keeps: less once it has gone through a door (`GameDoors.swift`).
    var keeps: Float = 1
}

extension WeaponDef {
    /// How fast its bullet leaves the muzzle, m/s. Zero for what isn't a gun's bullet.
    var muzzleVelocity: Float {
        switch kind {
        case .pistol: return 450
        case .heavyPistol: return 420
        case .smg: return 430
        case .rifle: return 650
        case .carbine: return 700
        case .machineGun: return 640
        case .fal: return 760
        case .marksman: return 820
        case .fifty: return 880
        // 00 buckshot leaves the muzzle at about 400 m/s, and slows quickly (`Shotguns.range`).
        case .pistolShotgun, .pumpShotgun, .autoShotgun: return 400
        case .frag, .rocketLauncher, .grenadeLauncher: return 0
        }
    }
}

extension WeaponDef {
    /// The round it fires: its width (mm) and weight (g). How hard a hit shoves or tips a barrel goes by its momentum,
    /// how deep it dents one by its energy, and its hole by its width.
    var round: (mm: Float, grams: Float) {
        switch kind {
        case .pistol, .smg: return (9.0, 8.0)          // 9 mm
        case .heavyPistol: return (12.7, 19.4)         // .50 AE
        case .rifle: return (7.9, 7.9)                 // 7.62x39
        case .carbine, .machineGun: return (5.7, 4.0)  // 5.56 NATO
        case .fal: return (7.8, 9.5)                   // 7.62 NATO
        case .marksman: return (7.9, 9.6)              // 7.62x54R
        case .fifty: return (12.7, 42)                 // .50 BMG
        case .pistolShotgun, .pumpShotgun, .autoShotgun: return Shotguns.pellet   // 00 buck, a pellet
        case .frag, .rocketLauncher, .grenadeLauncher: return (0, 0)
        }
    }

    /// Its round's momentum at `speed`, against an AK round leaving the muzzle: how hard it shoves.
    func roundPush(at speed: Float) -> Float { round.grams * speed / (7.9 * 650) }
    /// Its round's energy at `speed`, against an AK round leaving the muzzle: how much it dents.
    func roundEnergy(at speed: Float) -> Float { round.grams * speed * speed / (7.9 * 650 * 650) }
    /// Half across the hole it leaves (m): an AK round's 5.5 cm, by the round's width.
    var holeSize: Float { round.mm > 0 ? 0.055 * round.mm / 7.9 : 0.055 }
}

extension Game {
    /// The drop, from this far on (m); its pull (m/s²); the speed lost each second to the air, a share of it; how long a
    /// bullet lasts and how far it goes at most.
    static let bulletZero: Float = 25
    static let bulletGravity: Float = 12
    static let bulletDrag: Float = 0.06
    static let bulletLife: Float = 1.6
    static let bulletRange: Float = 700
    /// The step a bullet is first taken as it is fired: a frame's worth.
    static let bulletFirstStep: Float = 1 / 60

    /// How much wider than a point a bullet is against people, having come this far: up to 6 cm at 100 m.
    static func bulletPad(_ travelled: Float) -> Float { Swift.min(0.06, travelled * 0.0006) }

    /// How far below its line a bullet at `speed` has dropped by `distance`: what to hold over by.
    static func bulletDrop(over distance: Float, speed: Float) -> Float {
        guard speed > 0 else { return 0 }
        let t = distance / speed, t0 = bulletZero / speed
        let falling = Swift.max(0, t - t0)
        return 0.5 * bulletGravity * falling * falling
    }

    /// A shot leaves `origin` along `dir`. It is taken its first step at once.
    func spawnBullet(_ s: Soldier, _ w: WeaponDef, origin: float3, dir: float3, muzzle: float3, visual: Bool, seenAt: Double = 0, pellet: Int = 0) {
        let speed = w.muzzleVelocity
        guard speed > 0 else { return }
        var b = Bullet(shooter: s.id, weapon: w.kind, mods: visual ? GunMods() : mods(of: s, firing: w), pos: origin, vel: dir * speed,
                       visual: visual, muzzle: muzzle)
        b.target = s.brain?.target?.id ?? -1
        b.seenAt = seenAt
        b.pellet = pellet
        if stepBullet(&b, dt: Game.bulletFirstStep) { bullets.append(b) }
    }

    /// On a client: someone else's shot, from the host's word of it, drawn on its way.
    func showBullet(_ kind: WeaponKind, muzzle: float3, toward end: float3, squad: Int? = nil) {
        let d = end - muzzle
        guard length(d) > 0.01 else { return }
        let speed = WeaponDef.def(kind).muzzleVelocity
        guard speed > 0 else {
            effects.addTracer(from: muzzle, to: end)
            return
        }
        // A shotgun's shot is told once: its pellets are drawn here, round it (`Shotguns.swift`).
        let w = WeaponDef.def(kind)
        for k in 0..<w.pellets {
            var b = Bullet(shooter: -1, weapon: kind, mods: GunMods(), pos: muzzle, vel: w.pelletDirection(normalize(d), index: k, jitter: randf) * speed, visual: true)
            b.squad = squad
            b.pellet = k
            if stepBullet(&b, dt: Game.bulletFirstStep) { bullets.append(b) }
        }
    }

    /// Each step: every bullet on its way.
    func updateBullets(dt: Float) {
        guard !bullets.isEmpty else { return }
        var i = 0
        while i < bullets.count {
            if stepBullet(&bullets[i], dt: dt) { i += 1 } else { bullets.remove(at: i) }
        }
    }

    /// One bullet one step on: the stretch it covers swept for what it meets. Returns whether it flies on.
    private func stepBullet(_ b: inout Bullet, dt: Float) -> Bool {
        var v = b.vel
        if b.travelled > Game.bulletZero { v.y -= Game.bulletGravity * dt }
        v *= Swift.max(0, 1 - Game.bulletDrag * dt)
        let step = (b.vel + v) * 0.5 * dt
        b.vel = v
        let len = length(step)
        guard len > 1e-5 else { return false }
        let dir = step / len
        let from = b.pos
        let drawFrom = b.muzzle ?? from
        b.muzzle = nil
        b.age += dt

        // What is drawn, not the collision: a shot over a car's bonnet or between a chair's legs goes where it looks to.
        let wall = world.shotCast(origin: from, dir: dir, maxT: len)
        var best = wall?.t ?? len
        var victim: Soldier?, zone = 0
        var struckMech: Mech?
        let shooter = soldier(b.shooter)
        if !b.visual, let s = shooter {
            let pad = Game.bulletPad(b.travelled)
            // The moment this stretch of its flight was, as its shooter saw everyone.
            let seen = b.seenAt > 0 ? b.seenAt + Double(Swift.max(0, b.age - dt)) * 1000 : 0
            for t in soldiers where t.alive && isEnemy(t, s) && !t.kit.aboard && t.mechID == nil {
                if let (d, z) = hitTest(t, seenAt: seen, origin: from, dir: dir, maxT: best, pad: pad) {
                    best = d
                    victim = t
                    zone = z
                }
            }
            // A mech in the way takes it, its pilot safe inside.
            for m in mechs where m.landed && m.squad != s.squad {
                if let d = mechHit(m, origin: from, dir: dir, maxT: best) {
                    best = d
                    struckMech = m
                    victim = nil
                }
            }
        }
        if !b.visual { glassStruck(from: from, dir: dir, len: best) }
        // An enemy cleric's bubble, met first: it stops on its face, which rings and takes it as a mech would.
        if let squad = shooter?.squad ?? b.squad, let hit = bubbleWall(from, dir, maxT: best, squad: squad) {
            let at = from + dir * hit.t
            effects.addTracer(from: drawFrom, to: at)
            if !b.visual && role != .client {
                let w = WeaponDef.def(b.weapon)
                let base = w.kind == .fifty ? FiftyCal.vsMech : (mode == .royale ? w.royale.damage : w.damage) * Mech.smallArms
                strikeBubble(hit.cleric, base * GunMods.damageScales[b.mods.barrel], at: at)
            }
            return false
        }
        // Someone on guard with the katana may turn it aside (`katanaGlance`): it stops on the blade.
        if let v = victim, let glance = katanaGlance(v, hit: from + dir * best, dir: dir) {
            effects.addTracer(from: drawFrom, to: glance)
            return false
        }
        let end = from + dir * best
        effects.addTracer(from: drawFrom, to: end)
        let struck = victim != nil || struckMech != nil || wall != nil
        guard struck else {
            b.pos = end
            b.travelled += len
            return b.age < Game.bulletLife && b.travelled < (WeaponDef.def(b.weapon).pellets > 1 ? Shotguns.range : Game.bulletRange)
        }
        // Through a timber door, the weaker for it, or into a leaf that has had enough (`GameDoors.swift`).
        if victim == nil, struckMech == nil, let h = wall, h.door >= 0, bulletMeetsDoor(&b, h, dir: dir) {
            b.travelled += h.t
            // The rest of this step on the far side.
            let rest = dt * (1 - h.t / len)
            b.age -= rest
            return rest > 1e-4 ? stepBullet(&b, dt: rest) : b.age < Game.bulletLife
        }
        guard !b.visual, let s = shooter else { return false }
        let w = WeaponDef.def(b.weapon)
        let distance = b.travelled + best
        statsShotDist += distance
        if victim != nil { statsHits += 1 }
        if BotBrain.debugLoot, b.target >= 0, let t = soldier(b.target) {
            let d = length(t.pos - s.pos)
            let key = String(format: "%@ %3d-%3dm", w.name, Int(d / 15) * 15, Int(d / 15) * 15 + 15)
            statsShotTable[key, default: .zero] &+= SIMD2(1, victim === t ? 1 : 0)
        }
        if let m = struckMech {
            let royaleStats = mode == .royale ? w.royale : nil
            // (The .50's own number: it is made for this. `FiftyCal.swift`.)
            let base = w.kind == .fifty ? FiftyCal.vsMech : (royaleStats?.damage ?? w.damage) * Mech.smallArms
            damageMech(m, base * GunMods.damageScales[b.mods.barrel] * b.keeps, by: s, at: end, from: end - dir * 2, zoned: true, parry: true)
            onSound?(.impact(end, metal: true))
        } else if let v = victim {
            applyDamage(v, from: s, weapon: w, zone: zone, distance: distance, dir: dir, barrel: b.mods.barrel, keeps: b.keeps)
            effects.addHitSmoke(at: end, dir: -dir, headshot: zone == 0)
            onSound?(.hit(end))
            onNetEvent?(.hitSmoke(pos: end, dir: -dir, headshot: zone == 0))
        } else if let h = wall, h.fence {
            // A hex wall: it lights up where it was struck, with a ping (`HexGame.swift`).
            hexWallStruck(at: from + dir * h.t)
        } else if let h = wall {
            let at = from + dir * h.t
            effects.addImpact(at: at, normal: h.normal, metal: h.isMetal, size: w.holeSize)
            onSound?(.impact(at, metal: h.isMetal))
            // A .50's round chips away at the wall it strikes (`GameCollapse.swift`).
            if w.kind == .fifty { strikeStructure(at: at - dir * 0.05, damage: Game.fiftyVsStructure, by: s) }
            if b.pellet % Shotguns.impactsEvery == 0 {
                onNetEvent?(.impact(pos: at, normal: h.normal, metal: h.isMetal, size: UInt8(clamping: Int((w.holeSize * 1000).rounded()))))
            }
            // A barrel takes it (`Barrels.swift`): dented, shoved and tipped by how heavy and fast the round is.
            if !barrels.isEmpty { shootBarrel(at: at, dir: dir, normal: h.normal, weapon: b.weapon, speed: length(b.vel), by: s) }
        }
        return false
    }
}
