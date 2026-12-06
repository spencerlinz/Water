import Foundation
import simd

// Bots looking after themselves in a battle royale: healing first, and the bodies of the fallen looked over.
//
// Out of a fight, a hurt bot stops and heals to full before it chases anyone, follows its squad or loots: health first
// (a patch for a little, the medpack for a lot), then its shield if it wears a plate. It reloads first (a heal takes
// both hands, and stops a reload) and gets out of the sight of anyone it can see. In a fight, low on health with
// something to heal with, it breaks off and runs for cover rather than trading shots, and heals there. Hurt with
// nothing to heal it, heals are what it wants most and it looks further for them (`BotRoyale.lootValue`, `bestLoot`).
//
// Each bot keeps the deaths it knows of: its own kills, its squad's, and any it saw or was near enough to hear
// (`Game.noteBody`). Once nobody is in sight, it goes to a recent one near it, inside the ring, if what the
// fallen left there has something worth having to it, takes what it wants (heals, a better plate, rounds, a better
// gun, a launcher), and marks it looked over. The ring and a downed squadmate come first.

/// A death a bot knows of: whose, where and when, and whether it has looked the body over.
struct BodyNote {
    var id: Int
    var pos: float3
    var time: Float
    var done = false
}

extension BotBrain {
    /// How long a death stays worth going to, and how far off.
    static let bodyAge: Float = 150
    static let bodyReach: Float = 150
    /// What the fallen leave lies round them (`Game.dropKit`): this far from where they fell.
    static let bodyPile: Float = 3.5
    /// In a fight, at this health or lower with something to heal with, it runs for cover.
    static let coverHealth: Float = 45

    var healthHeals: Int { me.kit.consumables[Consumable.patch.rawValue] + me.kit.consumables[Consumable.medpack.rawValue] }
    var shieldHeals: Int { me.kit.consumables[Consumable.cell.rawValue] + me.kit.consumables[Consumable.battery.rawValue] }

    /// What it would heal with now, if anything: health first (the medpack for a lot, or for some with no patch; a patch
    /// otherwise), then the shield, if it wears a plate (the battery for a lot, or for some with no cell).
    func healToUse() -> Consumable? {
        let c = me.kit.consumables
        let patches = c[Consumable.patch.rawValue], medpacks = c[Consumable.medpack.rawValue]
        if medpacks > 0 && (me.health <= 50 || patches == 0 && me.health <= 75) { return .medpack }
        if patches > 0 && me.health < 98 { return .patch }
        guard me.kit.plate > 0 else { return nil }
        let missing = me.kit.maxShield - me.kit.shield
        let cells = c[Consumable.cell.rawValue], batteries = c[Consumable.battery.rawValue]
        if batteries > 0 && (missing >= 50 || cells == 0 && missing >= 20) { return .battery }
        if cells > 0 && missing >= 5 { return .cell }
        return nil
    }

    /// Out of a fight: healing, or getting ready to. The ring coming, only with time to spare (`slack`, seconds), and
    /// never stopping for it; a downed squadmate first unless it is low itself. Nil when there is nothing to heal or it
    /// shouldn't now. Otherwise where to go (out of the sight of whoever it can see) and whether to stop.
    func healFirst(_ g: Game, cmd: inout UserCmd, mateDown: Bool, slack: Float?, dt: Float) -> (float3?, float3?, Bool)? {
        if me.kit.using != nil {
            // Already at it. With the ring coming it keeps going (slowly) rather than stand.
            if slack != nil { return nil }
            note("healing", dt)
            return (nil, nil, true)
        }
        guard let c = healToUse() else { return nil }
        if let s = slack, s < c.useTime * 2.5 + 10 { return nil }
        if mateDown && me.health >= 50 { return nil }
        // Someone it can see: out of their sight first (with no cover near, it heals where it is).
        if let t = target, t.alive, hasLOS, !t.kit.downed, slack == nil, let spot = cover(g, from: t, dt: dt) {
            note("heal-cover", dt)
            return (spot, nil, false)
        }
        // A heal stops a reload, and needs a moment after a gun comes out: those first. A low magazine is filled first.
        if me.reloadT > 0 || me.drawT > 0 {
        } else if me.slot < 2 && me.mag[me.slot] < me.magazineSize / 2 && me.reserve[me.slot] > 0 {
            cmd.reload = true
        } else {
            cmd.heal = c.rawValue
        }
        if slack != nil { return nil }
        note("healing", dt)
        return (nil, nil, true)
    }

    /// In a fight, low on health with something to heal it and the one shooting not right on top of it: where to break
    /// their line of sight. Nil to fight on (nothing to heal with, the ring coming, or no cover near).
    func fightCover(_ g: Game, dt: Float) -> float3? {
        guard g.mode == .royale, let t = target, t.alive, !t.kit.downed, hasLOS, !me.kit.suit, me.mechID == nil,
              !royaleMind.ringUrgent, me.health <= BotBrain.coverHealth, healthHeals > 0,
              length(t.pos - me.pos) > 8 else {
            coverSpot = nil
            return nil
        }
        return cover(g, from: t, dt: dt)
    }

    /// The nearest place, a short run off, out of `t`'s sight, not toward them: looked for again now and then, or when
    /// the one it had is seen from where they are now.
    func cover(_ g: Game, from t: Soldier, dt: Float) -> float3? {
        coverT -= dt
        let w = g.world
        func hidden(_ q: float3) -> Bool {
            !w.canSee(t.eye, q + float3(0, Body.standEye, 0)) && !w.canSee(t.eye, q + float3(0, 1.0, 0))
        }
        // Looked a moment ago: the place it found while it still hides it, or none, until it is time to look again.
        if coverT > 0 {
            guard let c = coverSpot else { return nil }
            if hidden(c) { return c }
        }
        coverT = 0.7
        coverSpot = findCover(g, from: t, hidden: hidden)
        return coverSpot
    }

    private func findCover(_ g: Game, from t: Soldier, hidden: (float3) -> Bool) -> float3? {
        let w = g.world
        let r = g.royale
        let me2 = float2(me.pos.x, me.pos.z)
        let off = me2 - float2(t.pos.x, t.pos.z)
        let away = length(off) > 0.01 ? off / length(off) : float2(1, 0)
        let theirs = length(off)
        var best: float3?
        var bestScore = Float.greatestFiniteMagnitude
        for d in [Float(2.5), 4.5, 7, 10, 13] {
            for k in 0..<16 {
                let a = Float(k) / 16 * 2 * .pi
                let dir = float2(cos(a), sin(a))
                // Not past them, nor much nearer them.
                guard dot(dir, away) > -0.35 else { continue }
                let q0 = me2 + dir * d
                guard length(q0 - float2(t.pos.x, t.pos.z)) > theirs - 1.5 else { continue }
                let y = w.groundHeight(at: float3(q0.x, me.pos.y + 1.4, q0.y))
                guard abs(y - me.pos.y) < 1.0 else { continue }
                let q = float3(q0.x, y, q0.y)
                if let level = w.waterLevel(q.x, q.z), level > y { continue }
                if let r, !r.within(me.kit.hex, q) || r.outside(q) { continue }
                if let nav = r?.nav, !nav.passable(q) { continue }
                // A straight run to it, and out of their sight there.
                guard w.lineOfSight(me.pos + float3(0, 0.9, 0), q + float3(0, 0.9, 0)) else { continue }
                guard hidden(q) else { continue }
                let score = d - dot(dir, away) * 2
                if score < bestScore {
                    bestScore = score
                    best = q
                }
            }
            // The nearest ring with somewhere in it will do.
            if best != nil { break }
        }
        return best
    }

    // MARK: bodies

    /// A body to look over: the one it is going to, or the nearest recent one it knows of that it can get to, inside
    /// the ring and not where its edge gets to soon, that has something worth having to it lying round it. Bodies with
    /// nothing for it are marked done without the walk.
    /// Returns where to go and whether it is there (what to take is then set as its loot); nil with no body to go to.
    func bodyTrip(_ g: Game, _ r: RoyaleState, mind: inout RoyaleMind, dt: Float) -> float3? {
        guard !mind.bodies.isEmpty else { return nil }
        mind.bodyT -= dt
        if let i = mind.body, i < mind.bodies.count, !mind.bodies[i].done {
            let b = mind.bodies[i]
            // The fine map says there's no way there, or it has been at it too long.
            let blocked = mind.localUnreachable && mind.localFor.map { length($0 - b.pos) < 1 } == true
            if mind.bodyT <= 0 || blocked || bestAtBody(g, r, b.pos, skipping: mind.skipped) == nil {
                mind.bodies[i].done = true
                mind.body = nil
                return nil
            }
            return b.pos
        }
        mind.body = nil
        let me2 = float2(me.pos.x, me.pos.z)
        var pick: Int?
        var pickD = BotBrain.bodyReach
        for (i, b) in mind.bodies.enumerated() where !b.done {
            let d = length(float2(b.pos.x, b.pos.z) - me2)
            // Inside the ring, and not where its edge gets to soon.
            let inside = !r.outside(b.pos) && r.edgeArrival(float2(b.pos.x, b.pos.z)) > 45
            if r.time - b.time > BotBrain.bodyAge || d > BotBrain.bodyReach || !inside || !r.within(me.kit.hex, b.pos) || r.nav.map({ !$0.passable(b.pos) }) == true {
                mind.bodies[i].done = true
                continue
            }
            guard d < pickD else { continue }
            if bestAtBody(g, r, b.pos, skipping: mind.skipped) == nil {
                mind.bodies[i].done = true
                continue
            }
            pickD = d
            pick = i
        }
        guard let i = pick else {
            mind.bodies.removeAll { $0.done }
            return nil
        }
        mind.body = i
        mind.bodyT = 20 + pickD / 2.5
        return mind.bodies[i].pos
    }

    /// The thing most worth taking of what lies round a body, if anything is (not what it has given up on).
    func bestAtBody(_ g: Game, _ r: RoyaleState, _ at: float3, skipping: Set<Int>) -> Int? {
        var best: Int?
        var bestScore: Float = 0
        r.eachLoot(near: at, within: BotBrain.bodyPile) { i in
            let item = r.loot[i]
            guard !item.taken, abs(item.pos.y - at.y) < 2, !r.unreachable.contains(i), !skipping.contains(i) else { return }
            let v = lootValue(item, g)
            guard v > 0 else { return }
            let score = v / (1 + length(item.pos - me.pos) * 0.08)
            if score > bestScore {
                bestScore = score
                best = i
            }
        }
        return best
    }
}

extension Game {
    /// Someone has died at `v`'s place: each bot that knows of it notes the body, to look over once the fighting is
    /// done (`BotBrain.bodyTrip`). It knows of its own kills and its squad's, and of a death it saw or was near enough to
    /// hear, within reach of a walk.
    func noteBody(_ v: Soldier, by killer: Soldier?, _ r: RoyaleState) {
        let at = float3(v.pos.x, lootRest(v.pos), v.pos.z)
        for s in soldiers where s !== v && s.alive && !s.kit.downed && !s.npc && !s.kit.aboard {
            guard let b = s.brain else { continue }
            let d = length(at - s.pos)
            guard d < BotBrain.bodyReach else { continue }
            let theirs = killer.map { $0 === s || $0.squad == s.squad } ?? false
            let heard = d < BotBrain.hearing[b.strategy - 1]
            guard theirs || heard || world.canSee(s.eye, v.chest) else { continue }
            b.royaleMind.bodies.append(BodyNote(id: v.id, pos: at, time: r.time))
            if b.royaleMind.bodies.count > 8 {
                b.royaleMind.bodies.removeFirst()
                b.royaleMind.body = nil
            }
        }
    }
}
