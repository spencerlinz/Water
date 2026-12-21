import Foundation
import simd

// SYLVARA's special rounds, bought at a station as one track (`Mech.Features.ultra`), each mark a new kind of round:
// MK-ULTRA, then MEND, then SURGE (on the tide, all of them back in half the time). Her rifle fires its standard round
// (the blast, `MechSylvara.swift`) unless one of these is loaded: the grenade's input loads the next one that is ready,
// in turn (MK-ULTRA, MEND, SURGE, and round again to the standard), and her next shot fires it, charged behind the laser as ever. Once one is fired the
// chamber goes back to the standard round, and that kind waits a while before it can be loaded again.
//  - MK-ULTRA (`MindControl.swift`): on the ground she kneels and fires her mind into an enemy mech.
//  - MEND: whatever mech it strikes, friend or foe, gets `mendHeal` armour back. Past its full armour the rest is a
//    shield over it (`Mech.overshield`), up to as much again, which goes first. A soldier on foot it strikes is healed
//    whole. GABRIEL's bubble and a mech's sealing only ever mend its armour, never the shield.
//  - SURGE: electricity through whatever enemy it strikes: half of all its armour (`maxHealth`), whoever it is, a tenth
//    a second for five seconds. It is inside, so nothing shields it: not GABRIEL's shield, not a bubble.

extension Mech {
    enum Round: UInt8, CaseIterable {
        case standard = 0, ultra, mend, surge

        var name: String {
            switch self {
            case .standard: return "STANDARD"
            case .ultra: return "MK-ULTRA"
            case .mend: return "MEND"
            case .surge: return "SURGE"
            }
        }

        /// Its colour in the HUD.
        var color: float4 {
            switch self {
            case .standard: return float4(0.45, 0.8, 1, 1)
            case .ultra: return float4(0.8, 0.45, 1, 1)
            case .mend: return float4(0.4, 1, 0.55, 1)
            case .surge: return float4(0.75, 0.9, 1, 1)
            }
        }

        /// Its beam: the glow round it and its core (`Effects.Beam`).
        var beam: (glow: float4, core: float4) {
            switch self {
            case .mend: return (float4(1, 6, 2, 0), float4(9, 15, 10, 0))
            default: return (float4(3, 4.5, 9, 0), float4(13, 14, 16, 0))
            }
        }
    }

    /// The mend round: armour back, and how long till it can be loaded again.
    static let mendHeal: Float = 10000
    static let mendRest: Float = 25
    /// The surge round: what share of all its armour it takes, over how long, in how many ticks; and the wait.
    static let surgeShare: Float = 0.5
    static let surgeTime: Float = 5
    static let surgeCount = 5
    static let surgeRest: Float = 35
    /// What it takes of a soldier on foot (their health is a hundred).
    static let surgeOnFoot: Float = 50
    /// How near a mech a round has to pass to strike it.
    static let roundNear: Float = 1.6
    static let mendName = "SYLVARA MEND"
    static let surgeName = "SYLVARA SURGE"
    /// A weak spot struck by her standard round (`Game.hitZone`): this much more to that mech.
    static let sniperWeak: Float = 1.5

    /// The most its armour and its shield together can come to.
    var shieldedTop: Float { maxHealth * 2 }
}

/// A soldier on foot with a surge round's electricity in them: whose round it was, the ticks left, the time to the
/// next, and the seconds it is seen for.
struct SurgeOnFoot {
    var by: Int
    var ticks: Int
    var tick: Float
    var shown: Float
}

extension Game {
    // MARK: loading

    /// Whether a round can be loaded now.
    func roundReady(_ m: Mech, _ r: Mech.Round) -> Bool {
        switch r {
        case .standard: return true
        case .ultra: return m.has(.ultra) && m.ultraCool <= 0
        case .mend: return m.mark(.ultra) >= 2 && m.mendCool <= 0
        case .surge: return m.mark(.ultra) >= 3 && m.surgeCool <= 0
        }
    }

    /// The grenade's input, pressed: the next ready round in turn goes in. Not while it charges, nor while a controller's
    /// bumper is rolling it in the air. On the host.
    func sylvaraLoad(_ s: Soldier, _ m: Mech, cmd: UserCmd, ready: Bool) {
        let press = cmd.grenade && !m.loadHeld
        m.loadHeld = cmd.grenade
        // The weapon's input (on the ground: up there it rolls her) takes a loaded round back out, still ready, and the
        // standard round goes back in. Not through a charge.
        if cmd.selectSlot != nil, ready, m.round != .standard, !m.aloft, m.chargeT <= 0, m.ultraT <= 0, m.trance <= 0 {
            m.round = .standard
            onSound?(.reload(own: s === player))
            return
        }
        guard press, ready, m.chargeT <= 0, m.ultraT <= 0, m.trance <= 0, !(m.aloft && cmd.roll != 0) else { return }
        let order = Mech.Round.allCases
        var k = order.firstIndex(of: m.round) ?? 0
        for _ in 0..<order.count {
            k = (k + 1) % order.count
            if roundReady(m, order[k]) { break }
        }
        guard order[k] != m.round else { return }
        m.round = order[k]
        onSound?(.reload(own: s === player))
    }

    // MARK: firing

    /// Where a mend or surge round fired now would go: from the muzzle where its pilot aims, to the first wall, mech or
    /// soldier on foot in the way (the mend's friend or foe, the surge's foes only), or an enemy cleric's bubble.
    func roundTrace(_ m: Mech, _ p: Mech.Pose, _ r: Mech.Round) -> (point: float3, dir: float3, mech: Mech?, soldier: Soldier?) {
        let muzzle = m.gunMuzzle(p)
        let shooter = m.pilot.flatMap(soldier)
        let dir = normalize(mechAim(m) - muzzle + float3(0, 1e-4, 0))
        let anyone = r == .mend
        var best = world.shotCast(origin: muzzle, dir: dir, maxT: Mech.sniperRange)?.t ?? Mech.sniperRange
        if let b = bubbleWall(muzzle, dir, maxT: best, squad: m.squad) { best = b.t }
        var mech: Mech?, man: Soldier?
        for o in mechs where o !== m && o.landed && !o.wrecked && !o.inRift && (anyone || o.squad != m.squad) {
            if let d = mechHit(o, origin: muzzle, dir: dir, maxT: best) {
                best = d
                mech = o
            }
        }
        for t in soldiers where t.alive && t.mechID == nil && !t.kit.aboard && t !== shooter && (anyone || (shooter.map { isEnemy(t, $0) } ?? true)) {
            if let (d, _) = hitTest(t, origin: muzzle, dir: dir, maxT: best) {
                best = d
                mech = nil
                man = t
            }
        }
        if mech == nil && man == nil {
            // Or a mech it all but touches.
            for o in mechs where o !== m && o.landed && !o.wrecked && !o.inRift && (anyone || o.squad != m.squad) {
                let c = o.shownPos + float3(0, o.spec.hipHeight, 0)
                let along = dot(c - muzzle, dir)
                guard along > 4, along < best + 3 else { continue }
                let q = muzzle + dir * Swift.min(along, best)
                guard blastDistance(o, q) < Mech.roundNear, world.lineOfSight(muzzle, c) else { continue }
                best = Swift.min(along, best)
                mech = o
                break
            }
        }
        return (muzzle + dir * best, dir, mech, man)
    }

    /// A mend or surge round, fired when the charge is full. On the host.
    func fireRound(_ s: Soldier, _ m: Mech, _ p: Mech.Pose, _ r: Mech.Round) {
        let t = roundTrace(m, p, r)
        let muzzle = m.gunMuzzle(p)
        m.round = .standard
        if r == .mend { m.mendCool = m.mendRest } else { m.surgeCool = m.surgeRest }
        presentRound(r, from: muzzle, to: t.point, mech: m, own: s === player)
        onNetEvent?(.sylvaraRound(mech: UInt8(truncatingIfNeeded: m.id), round: r.rawValue, from: muzzle, to: t.point,
                                  target: t.mech.map { UInt8(truncatingIfNeeded: $0.id) } ?? 255,
                                  soldier: t.soldier.map { UInt8(clamping: $0.id) } ?? 255))
        noiseEvents.append((muzzle, s.team, 0))
        if let o = t.mech {
            if r == .mend { mend(o) } else { surge(o, by: s) }
        }
        if let v = t.soldier {
            if r == .mend {
                v.health = Swift.max(v.health, 100)
            } else {
                surged[v.id] = SurgeOnFoot(by: s.id, ticks: Mech.surgeCount, tick: Mech.surgeTime / Float(Mech.surgeCount), shown: Mech.surgeTime)
            }
        }
    }

    /// The mend round on a mech: its armour back, and past full, a shield over it.
    func mend(_ o: Mech) {
        o.health = Swift.max(o.health, Swift.min(o.health + Mech.mendHeal, o.shieldedTop))
    }

    /// The surge round in a mech: half its armour, a tenth at a time.
    func surge(_ o: Mech, by s: Soldier) {
        o.surgeT = Mech.surgeTime
        o.surgeTicks = Mech.surgeCount
        o.surgeTick = Mech.surgeTime / Float(Mech.surgeCount)
        o.surgeHurt = o.maxHealth * Mech.surgeShare / Float(Mech.surgeCount)
        o.surgeBy = s.id
    }

    /// Each step, on the host: the surges' ticks, on mechs and on soldiers on foot.
    func updateSurges(dt: Float) {
        let every = Mech.surgeTime / Float(Mech.surgeCount)
        for o in mechs where o.surgeTicks > 0 {
            o.surgeTick -= dt
            guard o.surgeTick <= 0 else { continue }
            o.surgeTick += every
            o.surgeTicks -= 1
            if !o.wrecked && o.health > 0 {
                damageMech(o, o.surgeHurt, by: o.surgeBy.flatMap(soldier), at: o.shownPos + float3(0, o.spec.hipHeight, 0), field: true)
            }
        }
        for (id, var e) in surged {
            e.shown -= dt
            if e.ticks > 0 {
                e.tick -= dt
                if e.tick <= 0 {
                    e.tick += every
                    e.ticks -= 1
                    if let v = soldier(id), v.alive, v.mechID == nil, let by = soldier(e.by) {
                        var dmg = Mech.surgeOnFoot / Float(Mech.surgeCount)
                        hurtByMech(v, &dmg, by: by, weapon: Mech.surgeName, headshot: false, field: true)
                    }
                }
            }
            if e.shown <= 0 || soldier(id)?.alive != true { surged[id] = nil } else { surged[id] = e }
        }
    }

    // MARK: seen and heard

    /// Everything you see and hear of a mend or surge round, on every Mac: the flash at the muzzle, the beam in its
    /// colour, and where it strikes, a burst of green light or a crack of lightning.
    func presentRound(_ r: Mech.Round, from a: float3, to b: float3, mech m: Mech?, own: Bool) {
        effects.addBeam(from: a, to: b, tint: r.beam)
        effects.addSylvaraFlash(at: a)
        if r == .surge {
            effects.addBolt(from: a, to: b)
            effects.addLight(b, color: float3(8, 11, 18), radius: 22, life: 0.5)
            effects.addSurgeBurst(at: b)
            onSound?(.explosion(b))
        } else {
            effects.addLight(b, color: float3(3, 14, 5), radius: 22, life: 0.6)
            effects.addMendBurst(at: b)
            onSound?(.vent(b))
        }
        onSound?(.sniperShot(a, own: own))
        if let m { m.chargeT = 0; m.laserEnd = nil }
        if own { shake = Swift.max(shake, 0.3) }
    }

    /// On a client: a round the host fired.
    func clientRound(mech id: Int, round: UInt8, from a: float3, to b: float3, target: Int, soldier who: Int, you: Int) {
        let m = mechs.first { $0.id & 255 == id }
        let r = Mech.Round(rawValue: round) ?? .mend
        presentRound(r, from: a, to: b, mech: m, own: m?.pilot == you)
        if let m { m.rocketCool = Mech.sniperReload }
        if r == .surge {
            if target != 255, let o = mechs.first(where: { $0.id & 255 == target }) { o.surgeT = Mech.surgeTime }
            if who != 255 { surged[who] = SurgeOnFoot(by: -1, ticks: 0, tick: 0, shown: Mech.surgeTime) }
        }
    }

    /// Each frame, on every Mac: the electricity crawling over a mech with a surge in it, and over soldiers on foot.
    func surgeEffects(_ m: Mech, dt: Float) {
        guard m.surgeT > 0 else { return }
        m.surgeT = Swift.max(0, m.surgeT - dt)
        let shapes = m.shapes(pose(of: m))
        guard !shapes.isEmpty else { return }
        func somewhere() -> float3 {
            let c = shapes[Int.random(in: 0..<shapes.count)]
            let p = c.a + (c.b - c.a) * randf(0, 1)
            return p + normalize(float3(randf(-1, 1), randf(-1, 1), randf(-1, 1)) + float3(0, 1e-3, 0)) * c.r
        }
        // Two or three arcs a frame at sixty frames a second, fewer as it fades.
        let fade = saturate(m.surgeT / 1)
        var n = Float(150) * dt * (0.4 + 0.6 * fade)
        while n > 0 {
            if n >= 1 || randf(0, 1) < n { effects.addArc(from: somewhere(), to: somewhere()) }
            n -= 1
        }
        if randf(0, 1) < dt * 14 {
            effects.addLight(m.shownPos + float3(0, m.spec.height * 0.55, 0), color: float3(5, 7, 12) * fade, radius: 16, life: 0.07)
        }
    }

    /// On every Mac: the arcs on soldiers on foot with a surge in them (and on a client, the time they're seen for).
    func surgeOnFootEffects(dt: Float) {
        for (id, var e) in surged {
            if role == .client {
                e.shown -= dt
                if e.shown <= 0 { surged[id] = nil; continue }
                surged[id] = e
            }
            guard let v = soldier(id), v.alive else { continue }
            if randf(0, 1) < dt * 40 {
                let a = v.pos + float3(randf(-0.3, 0.3), randf(0.1, 1.7), randf(-0.3, 0.3))
                effects.addArc(from: a, to: a + float3(randf(-0.5, 0.5), randf(-0.5, 0.5), randf(-0.5, 0.5)), scale: 0.4)
            }
        }
    }
}

extension Effects {
    /// Electricity: a jagged line of hot white-blue light between two points, gone in a blink.
    func addArc(from a: float3, to b: float3, scale: Float = 1) {
        let d = b - a, l = length(d)
        guard l > 0.05 else { return }
        let dir = d / l
        let u = normalize(cross(dir, abs(dir.y) > 0.9 ? float3(1, 0, 0) : float3(0, 1, 0))), w = cross(dir, u)
        let kinks = 5
        var last = a
        for k in 1...kinks {
            let f = Float(k) / Float(kinks)
            let jag = k == kinks ? float3.zero : (u * randf(-1, 1) + w * randf(-1, 1)) * l * 0.15
            let next = a + d * f + jag
            let seg = next - last
            let dots = Swift.max(2, Int(length(seg) / (0.12 * scale + 0.04)))
            for j in 0..<dots {
                let p = last + seg * (Float(j) / Float(dots))
                add(Particle(pos: p, vel: .zero, life: randf(0.05, 0.09), maxLife: 0.09, size: 0.09 * scale + 0.03,
                                          growth: 0, color: float4(4, 6, 12, 0), gravity: 0, drag: 0))
            }
            last = next
        }
    }

    /// The surge round's bolt down its beam: a long jagged line of lightning.
    func addBolt(from a: float3, to b: float3) {
        let d = b - a, l = length(d)
        guard l > 1 else { return }
        let pieces = Int(Swift.min(40, l / 8)) + 1
        var last = a
        for k in 1...pieces {
            let f = Float(k) / Float(pieces)
            let next = k == pieces ? b : a + d * f + float3(randf(-1, 1), randf(-1, 1), randf(-1, 1)) * Swift.min(2.5, l * 0.02)
            addArc(from: last, to: next, scale: 1.6)
            last = next
        }
    }

    /// Where a surge round strikes: sparks thrown out, white-blue.
    func addSurgeBurst(at p: float3) {
        for _ in 0..<70 {
            let v = normalize(float3(randf(-1, 1), randf(-1, 1), randf(-1, 1)) + float3(0, 1e-3, 0))
            add(Particle(pos: p + v * randf(0, 0.6), vel: v * randf(4, 16), life: randf(0.2, 0.6), maxLife: 0.6,
                                      size: randf(0.05, 0.14), growth: 0, color: float4(5, 7, 13, 0) * randf(0.5, 1), gravity: 4, drag: 1.5))
        }
        for _ in 0..<6 {
            addArc(from: p, to: p + float3(randf(-3, 3), randf(-2, 3), randf(-3, 3)), scale: 1.2)
        }
    }

    /// Where a mend round strikes: soft green motes rising.
    func addMendBurst(at p: float3) {
        for _ in 0..<80 {
            let v = normalize(float3(randf(-1, 1), randf(-0.2, 1), randf(-1, 1)) + float3(0, 1e-3, 0))
            add(Particle(pos: p + v * randf(0, 1.5), vel: v * randf(1, 5) + float3(0, 2, 0), life: randf(0.6, 1.4), maxLife: 1.4,
                                      size: randf(0.1, 0.26), growth: 0.2, color: float4(1.2, 6, 2, 0) * randf(0.4, 1), gravity: -1.5, drag: 1.2))
        }
    }
}

extension HUD {
    /// The mend shield's colour: mint, as the mend round's light.
    static let shieldMint = float4(0.5, 1, 0.7, 1)

    /// A mech's mend shield over its armour bar (`Mech.overshield`): a bright strip along the top of the bar, as long
    /// against the bar as the shield is against its full armour (which is the most it can be).
    func drawOvershield(_ ui: UIBatch, _ m: Mech, x: Float, y: Float, w: Float, h: Float, alpha a: Float = 1) {
        let s = m.overshield
        guard s > 0 else { return }
        let f = saturate(s / Swift.max(m.maxHealth, 1))
        let band = Swift.max(2, (h * 0.45).rounded())
        ui.rect(x, y, w * f, band, HUD.shieldMint * float4(1, 1, 1, 0.95 * a))
        ui.rect(x + w * f - 1, y, 1, h, HUD.shieldMint * float4(1, 1, 1, 0.8 * a))
    }

    /// What's loaded, for the mech panel's top line: the round in, and how to take it out; nil with the standard round.
    func roundStatus(_ m: Mech) -> String? {
        if m.ultraT > 0 { return "MK-ULTRA..." }
        guard m.round != .standard else { return nil }
        if m.round == .ultra && m.aloft { return "MK-ULTRA LOADED  -  LAND TO FIRE" }
        return "\(m.round.name) LOADED  -  \(inputName(.swap)) UNLOAD"
    }

    /// The special rounds' slot: the grenade's key, then an icon for each round, dim while it recharges and filling with
    /// its colour from the bottom as it does; full and bright when it is ready; ringed in white when it is loaded. One
    /// not bought yet is a faint outline.
    func drawRoundSlot(_ ui: UIBatch, _ m: Mech, x sx: Float, y: Float, w: Float, key ink: float4 = float4(1, 1, 1, 0.8)) {
        let key = inputName(.grenade)
        let side: Float = 30, gap: Float = 6
        let keyW = Swift.max(0, w - 3 * side - 2 * gap - 4)
        let ks = Swift.min(13, 13 * keyW / Swift.max(ui.measure(key, size: 13), 1))
        ui.text(key, sx, y + 46 + (side - ks) * 0.5, size: ks, color: ink)
        let ix0 = sx + w - 3 * side - 2 * gap
        for (k, kind) in [Mech.Round.ultra, .mend, .surge].enumerated() {
            let ix = ix0 + Float(k) * (side + gap), iy = y + 46
            let owned = m.mark(.ultra) >= (kind == .ultra ? 1 : kind == .mend ? 2 : 3)
            let fill: Float
            switch kind {
            case .ultra: fill = m.ultraT > 0 ? m.ultraT / Mech.ultraCharge : 1 - m.ultraCool / Swift.max(m.ultraRest, 1)
            case .mend: fill = 1 - m.mendCool / m.mendRest
            default: fill = 1 - m.surgeCool / m.surgeRest
            }
            drawRoundIcon(ui, kind, ix, iy, side, fill: owned ? saturate(fill) : 0, owned: owned, loaded: m.round == kind)
        }
    }

    /// One round's icon in a square: the picture `round_<kind>` (`Assets/icons`), or, till there is one, the shape drawn.
    func drawRoundIcon(_ ui: UIBatch, _ kind: Mech.Round, _ x: Float, _ y: Float, _ side: Float, fill: Float, owned: Bool, loaded: Bool) {
        let c = kind.color
        let ready = owned && fill >= 1
        if loaded { ui.frame(x - 3, y - 3, side + 6, side + 6, 2, float4(1, 1, 1, 0.95)) }
        ui.rect(x, y, side, side, float4(0, 0, 0, 0.55))
        if !owned {
            ui.frame(x, y, side, side, 1, float4(1, 1, 1, 0.12))
            drawRoundShape(ui, kind, x, y, side, float4(1, 1, 1, 0.12))
            return
        }
        let name = "round_\(kind == .ultra ? "ultra" : kind == .mend ? "mend" : "surge")"
        if let ic = Icons.shared?.icon(name) {
            var iw = side, ih = side / ic.aspect
            if ih > side { ih = side; iw = side * ic.aspect }
            let ox = x + (side - iw) * 0.5, oy = y + (side - ih) * 0.5
            let lit = ic.tinted ? c : float4(1, 1, 1, 1)
            if ready {
                ui.icon(ic.texture, ox, oy, iw, ih, tint: lit)
            } else {
                // All of it dim, then the part recharged (from the bottom) in full.
                ui.icon(ic.texture, ox, oy, iw, ih, tint: ic.tinted ? float4(c.x, c.y, c.z, 0.22) : float4(0.3, 0.3, 0.3, 0.55))
                let top = oy + ih * (1 - fill), v0 = 1 - fill
                ui.image(ic.texture, triangles: [
                    (float2(ox, top), float2(0, v0)), (float2(ox + iw, top), float2(1, v0)), (float2(ox + iw, oy + ih), float2(1, 1)),
                    (float2(ox, top), float2(0, v0)), (float2(ox + iw, oy + ih), float2(1, 1)), (float2(ox, oy + ih), float2(0, 1)),
                ], tint: lit * float4(1, 1, 1, 0.85), displayColours: true)
            }
        } else {
            // The colour rises behind the shape as it recharges.
            ui.rect(x, y + side * (1 - fill), side, side * fill, c * float4(1, 1, 1, ready ? 0.3 : 0.22))
            drawRoundShape(ui, kind, x, y, side, ready ? c : float4(1, 1, 1, 0.35))
        }
        ui.frame(x, y, side, side, 1, ready ? c * float4(1, 1, 1, 0.9) : float4(1, 1, 1, 0.15))
    }

    /// The stand-in shapes: an eye with a spiral iris (MK-Ultra), a cross (mend), a lightning bolt (surge).
    private func drawRoundShape(_ ui: UIBatch, _ kind: Mech.Round, _ x: Float, _ y: Float, _ s: Float, _ col: float4) {
        let cx = x + s * 0.5, cy = y + s * 0.5
        switch kind {
        case .ultra:
            let n = 14
            for i in 0..<n {
                let a0 = Float(i) / Float(n) * .pi, a1 = Float(i + 1) / Float(n) * .pi
                func lid(_ a: Float, _ up: Float) -> float2 { float2(cx - cos(a) * s * 0.38, cy - up * sin(a) * s * 0.22) }
                ui.line(lid(a0, 1), lid(a1, 1), 2, col)
                ui.line(lid(a0, -1), lid(a1, -1), 2, col)
            }
            ui.disc(float2(cx, cy), s * 0.12, col)
            ui.disc(float2(cx, cy), s * 0.05, float4(0, 0, 0, 0.8))
        case .mend:
            ui.rect(cx - s * 0.09, cy - s * 0.3, s * 0.18, s * 0.6, col)
            ui.rect(cx - s * 0.3, cy - s * 0.09, s * 0.6, s * 0.18, col)
        default:
            let pts: [float2] = [float2(0.58, 0.12), float2(0.32, 0.52), float2(0.52, 0.52), float2(0.4, 0.88), float2(0.7, 0.42), float2(0.5, 0.42), float2(0.62, 0.12)]
            for i in 0..<(pts.count - 1) {
                ui.line(float2(x, y) + pts[i] * s, float2(x, y) + pts[i + 1] * s, 2.5, col)
            }
        }
    }

    /// Through SYLVARA's scope: the weak spots of the enemy mechs in view (`Game.hitZone`): its cockpit, and its back
    /// when it is seen from behind, ringed in orange. Struck with her standard round, a weak spot takes half as much again.
    func drawWeakSpots(_ ui: UIBatch, _ m: Mech, view: CommsView) {
        let orange = float4(1, 0.6, 0.2, 0.85 + 0.15 * sin(pulse * 6))
        let right = normalize(cross(view.forward, float3(0, 1, 0)) + float3(1e-4, 0, 0))
        func ring(_ p: float3, _ radius: Float) {
            let c = view.project(p), e = view.project(p + right * radius)
            guard c.front, c.pos.x > -40, c.pos.x < ui.size.x + 40, c.pos.y > -40, c.pos.y < ui.size.y + 40 else { return }
            let r = Swift.min(Swift.max(length(e.pos - c.pos), 5), 90)
            for i in 0..<20 {
                let a0 = Float(i) / 20 * 2 * .pi, a1 = Float(i + 1) / 20 * 2 * .pi
                if i % 5 == 4 { continue }
                ui.line(c.pos + float2(cos(a0), sin(a0)) * r, c.pos + float2(cos(a1), sin(a1)) * r, 1.5, orange)
            }
            ui.disc(c.pos, 1.5, orange)
            if r > 10 { ui.text("x\(String(format: "%.1f", Mech.sniperWeak))", c.pos.x + r + 3, c.pos.y - 6, size: 10, color: orange) }
        }
        for o in game.mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad && !o.inRift {
            let at = o.shownPos + float3(0, o.spec.height * 0.5, 0)
            guard length(at - view.eye) < Mech.sniperRange, game.world.lineOfSight(view.eye, at) || game.world.lineOfSight(view.eye, o.cockpit(game.pose(of: o))) else { continue }
            let p = game.pose(of: o)
            ring(o.weakSpot(p), Mech.Zone.cockpitReach * Mech.size * 0.8)
            // Its back, from behind it: above its hips, on the side facing away.
            let fwd = float3(-sin(o.yaw), 0, -cos(o.yaw))
            var to = view.eye - o.shownPos
            to.y = 0
            if dot(to, fwd) < 0 {
                let back = o.shownPos + float3(0, o.spec.hipHeight + o.spec.waist + 0.45 * Mech.size, 0) - fwd * o.spec.radius * 0.85
                ring(back, o.spec.radius * 0.5)
            }
        }
    }
}

extension Game {
    /// Whether SYLVARA's standard round, as traced, strikes the mech it hits on a weak spot: where it lands is one
    /// (`hitZone`), or its line runs on through the cockpit the scope rings, a gun or an arm in front of it or not
    /// (the round goes through plate, `sylvaraThrough`).
    func sylvaraWeak(_ o: Mech, point: float3, dir: float3, from muzzle: float3) -> Bool {
        if hitZone(o, at: point, from: muzzle) == .weak { return true }
        let c = o.weakSpot(pose(of: o))
        let along = dot(c - muzzle, dir)
        guard along > 0, along < length(point - muzzle) + 3 * Mech.size else { return false }
        return length(muzzle + dir * along - c) < Mech.Zone.cockpitReach * Mech.size
    }
}
