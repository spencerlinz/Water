import Foundation
import simd

/// What a bot is up to in a royale match, beyond fighting: where it is going and why.
struct RoyaleMind {
    var lootTarget: Int?
    var lootGiveUp: Float = 0
    var lootScanT: Float = 0
    var wander: float3?
    var wanderT: Float = 0
    var usePulse = false
    var healT: Float = 0
    /// Recently blocked loot it should not go back for.
    var skipped: Set<Int> = []
    /// The long way round: a path from the navigation grid, and where it leads.
    var path: [float3] = []
    var pathIndex = 0
    var pathGoal: float3?
    var repathT: Float = 0
    /// The ring is coming: keep moving even while fighting.
    var ringUrgent = false
    /// Closest it has got to its loot, and when that last improved.
    var lootBest: Float = .greatestFiniteMagnitude
    var lootProgressT: Float = 0
    /// Asked the feelers to hop something low.
    var hop = false
}

extension BotBrain {
    // MARK: skydive

    /// Steering in free fall: glide toward the landing spot, dive once over it. Nil when on the ground.
    func royaleSkydive(_ g: Game, dt: Float) -> UserCmd? {
        guard g.royale != nil else { return nil }
        let ground = g.world.groundHeight(at: me.pos)
        let height = me.pos.y - ground
        guard !me.onGround && height > 12 && me.vel.y < -1 else { return nil }
        var cmd = UserCmd(yaw: me.yaw, pitch: me.pitch)
        // Follow the squad's leader down if there's no spot of its own.
        var target = me.kit.dropTarget
        if target == nil, let lead = g.soldiers.first(where: { $0.squad == me.squad && $0 !== me && $0.alive && ($0.isPlayer || $0.id < me.id) }) {
            target = lead.pos + float3(Float(me.id % 3) - 1, 0, 1) * 6
            if !lead.onGround && lead.vel.y < -1 { target = lead.pos + lead.vel * 3 }
        }
        guard let t = target else {
            cmd.forward = 1
            return cmd
        }
        let flat = float2(t.x - me.pos.x, t.z - me.pos.z)
        let dist = length(flat)
        let yaw = atan2(-flat.x, -flat.y)
        // Glide while the spot is far compared with the height left; dive when over it.
        let glideRatio: Float = 1.6
        let pitch: Float = dist > height * glideRatio ? -0.1 : dist > 40 ? -0.7 : -1.35
        turn(toYaw: yaw, toPitch: pitch, dt: dt, rate: 4)
        cmd.yaw = aimYaw
        cmd.pitch = aimPitch
        cmd.forward = dist > 8 ? 1 : 0
        return cmd
    }

    // MARK: objective

    func royaleObjective(_ g: Game, cmd: inout UserCmd, engaged: Bool, dt: Float) -> (float3?, float3?, Bool) {
        guard let r = g.royale else { return (nil, nil, true) }
        var mind = royaleMind
        defer { royaleMind = mind }
        mind.lootGiveUp -= dt
        mind.lootScanT -= dt
        mind.wanderT -= dt
        mind.healT -= dt
        mind.usePulse.toggle()

        // Heal up between fights.
        if !engaged && me.kit.using == nil && mind.healT <= 0 {
            mind.healT = 1
            let c = me.kit.consumables
            if me.health < 55 && c[Consumable.medpack.rawValue] > 0 { cmd.heal = Consumable.medpack.rawValue }
            else if me.health < 85 && c[Consumable.patch.rawValue] > 0 { cmd.heal = Consumable.patch.rawValue }
            else if me.kit.plate > 0 && me.kit.shield < me.kit.maxShield - 40 && c[Consumable.battery.rawValue] > 0 { cmd.heal = Consumable.battery.rawValue }
            else if me.kit.plate > 0 && me.kit.shield < me.kit.maxShield - 10 && c[Consumable.cell.rawValue] > 0 { cmd.heal = Consumable.cell.rawValue }
        }
        if me.kit.using != nil && !engaged { return (nil, nil, true) }

        // The ring comes first: get inside the next circle with room to spare.
        let me2 = float2(me.pos.x, me.pos.z)
        let safeCenter = r.nextCenter, safeR = r.nextRadius
        let outsideNext = length(me2 - safeCenter) > safeR * 0.85
        // Time it would take to run inside the next circle, against the time before it starts closing.
        let runTime = Swift.max(0, length(me2 - safeCenter) - safeR * 0.85) / 6.5
        let urgent = r.outside(me.pos) || (outsideNext && (r.shrinking || runTime + 20 > r.timeToNextEvent()))
        mind.ringUrgent = urgent
        if urgent {
            mind.lootTarget = nil
            let dir = normalize(safeCenter - me2 + float2(0.001, 0))
            let goal = safeCenter - dir * safeR * 0.5
            return (float3(goal.x, me.pos.y, goal.y), nil, false)
        }

        // Loot within reach that's worth having.
        if !engaged {
            if let t = mind.lootTarget, (t >= r.loot.count || r.loot[t].taken || mind.lootGiveUp <= 0) {
                if mind.lootGiveUp <= 0 {
                    mind.skipped.insert(t)
                    r.statsLootGiveUps += 1
                }
                mind.lootTarget = nil
            }
            if mind.lootTarget == nil && mind.lootScanT <= 0 {
                mind.lootScanT = randf(0.6, 1.2)
                mind.lootTarget = bestLoot(g, r, skipping: mind.skipped)
                if mind.lootTarget != nil { r.statsLootTrips += 1 }
                mind.lootGiveUp = 40
                mind.lootBest = .greatestFiniteMagnitude
                mind.lootProgressT = 0
            }
            if let t = mind.lootTarget {
                let item = r.loot[t]
                let d = length(float2(item.pos.x - me.pos.x, item.pos.z - me.pos.z))
                // No closer for four seconds: it can't be got at from here.
                if d < mind.lootBest - 0.7 {
                    mind.lootBest = d
                    mind.lootProgressT = 0
                } else {
                    mind.lootProgressT += dt
                    if mind.lootProgressT > 4 { mind.lootGiveUp = 0 }
                }
                let reach: Float = item.type.walkOver ? 0.5 : 1.0
                if d < reach && abs(item.pos.y - me.pos.y) < 1.5 {
                    if !item.type.walkOver { cmd.use = mind.usePulse }
                    return (nil, item.pos + float3(0, 0.2, 0), true)
                }
                if d < 3 { cmd.sprint = false }
                return (item.pos, nil, false)
            }
        }

        // Otherwise stay with the squad, and drift toward the middle of the next ring.
        if let lead = g.soldiers.first(where: { $0.squad == me.squad && $0.alive && $0 !== me && ($0.isPlayer || $0.id < me.id) }),
           length(lead.pos - me.pos) > 18 {
            return (lead.pos, nil, false)
        }
        if mind.wander == nil || mind.wanderT <= 0 || length(float2(mind.wander!.x, mind.wander!.z) - me2) < 4 {
            mind.wanderT = randf(20, 40)
            let a = randf(0, 2 * .pi)
            let c = safeCenter + float2(cos(a), sin(a)) * randf(0, safeR * 0.6)
            mind.wander = float3(c.x, 0, c.y)
            // Toward a nearby named place if there is one in the ring.
            if let poi = r.layout.pois.filter({ length(float2($0.center.x, $0.center.z) - safeCenter) < safeR * 0.8 }).randomElement(), randf(0, 1) < 0.5 {
                mind.wander = poi.center + float3(randf(-1, 1), 0, randf(-1, 1)) * poi.radius * 0.5
            }
        }
        return (mind.wander, nil, false)
    }

    private func bestLoot(_ g: Game, _ r: RoyaleState, skipping: Set<Int>) -> Int? {
        var best: Int?
        var bestScore: Float = 0
        let ground = g.world.terrain?.height(me.pos.x, me.pos.z) ?? 0
        r.eachLoot(near: me.pos, within: 45) { i in
            guard !skipping.contains(i) else { return }
            let item = r.loot[i]
            if let nav = r.nav, !nav.passable(item.pos) { return }
            // Bots don't climb stairs to upper floors: only loot near the ground or the floor they're on.
            let itemGround = g.world.terrain?.height(item.pos.x, item.pos.z) ?? 0
            guard abs(item.pos.y - itemGround) < 1.6 || abs(item.pos.y - me.pos.y) < 0.8 else { return }
            _ = ground
            var value: Float = 0
            switch item.type {
            case .gun:
                let def = WeaponDef.def(item.gun)
                if def.isHandgun { value = me.sidearm == .pistol && item.gun != .pistol ? 4 : 0 }
                else if me.primary == nil { value = 10 }
                else if let p = me.primary, gunRank(item.gun) > gunRank(p) { value = 5 }
            case .lightAmmo, .heavyAmmo, .marksmanAmmo:
                let a = item.type == .lightAmmo ? AmmoType.light : item.type == .heavyAmmo ? .heavy : .marksman
                let uses = [me.primary, me.hasSidearm ? me.sidearm : nil].contains { $0.map(AmmoType.of) == a }
                if uses && me.kit.ammo[a.rawValue] < a.carryMax / 2 { value = 6 } else if uses && me.kit.ammo[a.rawValue] < a.carryMax { value = 2 }
            case .plate1, .plate2, .plate3:
                let level = item.type == .plate1 ? 1 : item.type == .plate2 ? 2 : 3
                if level > me.kit.plate { value = 7 + Float(level) }
            case .patch, .medpack, .cell, .battery:
                let c = [LootType.patch: Consumable.patch, .medpack: .medpack, .cell: .cell, .battery: .battery][item.type]!
                if me.kit.consumables[c.rawValue] < c.carryMax { value = 3 }
            case .frag:
                if me.grenades < 2 { value = 1.5 }
            }
            guard value > 0 else { return }
            let d = length(item.pos - me.pos)
            let score = value / (1 + d * 0.08)
            if score > bestScore {
                bestScore = score
                best = i
            }
        }
        return best
    }

    private func gunRank(_ k: WeaponKind) -> Int {
        switch k {
        case .pistol: return 0
        case .heavyPistol: return 1
        case .smg: return 3
        case .marksman: return 3
        case .carbine, .rifle: return 4
        case .machineGun: return 5
        case .frag: return 0
        }
    }

    // MARK: getting about a city with no navigation grid

    /// Straight for the goal, feeling ahead for walls and turning along them; low things are jumped or climbed.
    func royaleSteer(to goal: float3, game g: Game, dt: Float) -> float2 {
        var target = goal
        if let nav = g.royale?.nav, length(float2(goal.x - me.pos.x, goal.z - me.pos.z)) > 6 {
            var m = royaleMind
            m.repathT -= dt
            let moved = m.pathGoal.map { length($0 - goal) > 8 } ?? true
            if (moved || m.repathT <= 0 || m.pathIndex >= m.path.count), let r = g.royale, r.searchesLeft > 0 {
                r.searchesLeft -= 1
                m.path = nav.findPath(from: me.pos, to: goal, budget: 30000) ?? []
                m.pathIndex = 0
                m.pathGoal = goal
                m.repathT = randf(4, 7)
            }
            while m.pathIndex < m.path.count - 1 && length(float2(m.path[m.pathIndex].x - me.pos.x, m.path[m.pathIndex].z - me.pos.z)) < 2.2 {
                m.pathIndex += 1
            }
            if m.pathIndex < m.path.count { target = m.path[m.pathIndex] }
            royaleMind = m
        }
        return royaleFeel(to: target, game: g)
    }

    /// Straight at a nearby point, feeling ahead for walls and turning along them.
    private func royaleFeel(to goal: float3, game g: Game) -> float2 {
        var d = float2(goal.x - me.pos.x, goal.z - me.pos.z)
        let l = length(d)
        if l < 0.4 { return .zero }
        d /= l
        let w = g.world
        func clear(_ dir: float2, _ reach: Float) -> Bool {
            let o = me.pos + float3(0, 1.1, 0)
            return w.raycast(origin: o, dir: float3(dir.x, 0, dir.y), maxT: reach) == nil
        }
        let reach = Swift.min(3.0, l)
        // Something knee-high ahead with room above it: jump, and the mantle takes it from there.
        let knee = me.pos + float3(0, 0.6, 0)
        royaleMind.hop = w.raycast(origin: knee, dir: float3(d.x, 0, d.y), maxT: 1.2) != nil && clear(d, 1.4)
        if !clear(d, reach) {
            // Turn toward whichever side opens up first, keeping that side for a while.
            let side: Float = me.id % 2 == 0 ? 1 : -1
            for a in [Float(0.5), -0.5, 1.0, -1.0, 1.5, -1.5, 2.2, -2.2] {
                let ang = a * side
                let r = float2(d.x * cos(ang) - d.y * sin(ang), d.x * sin(ang) + d.y * cos(ang))
                if clear(r, reach) { return r }
            }
            return float2(-d.y, d.x) * side
        }
        return d
    }
}
