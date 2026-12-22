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
    /// Recently blocked loot it should not go back for.
    var skipped: Set<Int> = []
    /// A fallen squadmate's dog tag it is going for (its loot index, -1 none), how long it has been at it, and tags it
    /// has given up on (out of reach: on a roof, in the water).
    var tagIndex = -1
    var tagT: Float = 0
    var tagSkip: Set<Int> = []
    /// The long way round: a path from the navigation grid, and where it leads.
    var path: [float3] = []
    var pathIndex = 0
    var pathGoal: float3?
    var repathT: Float = 0
    /// Since its last search for a way, and how long it has wanted one and waited for its turn.
    var searchAge: Float = 99
    var searchWait: Float = 0
    /// The ring is coming: keep moving even while fighting.
    var ringUrgent = false
    /// Closest it has got to its loot, and when that last improved.
    var lootBest: Float = .greatestFiniteMagnitude
    var lootProgressT: Float = 0
    /// Asked the feelers to hop something low.
    var hop = false
    /// The fine path for the next stretch (LocalNav), where it leads, and whether it gets right there.
    var local: [LocalStep] = []
    var localIndex = 0
    var localGoal: float3?
    var localFor: float3?
    var localT: Float = 0
    var localAge: Float = 99
    var localReached = false
    /// The last fine path was to the goal itself and doesn't get there.
    var localUnreachable = false
    /// Seconds since last hit counted down from 3.
    var hurt: Float = 0
    var mode = ""
    var following = false
    var why = ""
    /// When it touched down, first had a long gun, and first had a plate (match time), for `--royale-sim`.
    var landedAt: Float?
    /// The gun it's coming down by (-1: none found), and the middle of where its squad is landing.
    var dropGun: Int?
    var dropArea: float3?
    /// Its spot is its own choice (nobody planned one or leads it down), so it looks further round for a gun.
    var ownDrop = false
    var armedAt: Float?
    var platedAt: Float?
    /// The goal is a thing at a height (loot, a soldier), not just a place on the map.
    var exactGoal = true
    /// A trip to a buy station (`BotMech.swift`): how long it has been going, and how long before trying another.
    var shopT: Float = 0
    var shopPause: Float = 0
    /// Stuck at the same spot again and again (`noteJam`): where, how many times running, and the points of the fine
    /// path it couldn't get to from there (a gap the fine map leaves open that a body doesn't fit, a little under its
    /// width between a shelf and a crate), with when, kept out of for a while.
    var stuckAt: float3?
    var stuckRun = 0
    var jammed: [(pos: float3, at: Float)] = []
    /// Deaths it knows of, to look the bodies over (`BotCare.swift`): the one it is going to (an index), and how long
    /// it has left to get there.
    var bodies: [BodyNote] = []
    var body: Int?
    var bodyT: Float = 0
}

extension BotBrain {
    static let debugLoot = ProcessInfo.processInfo.environment["BOT_DEBUG_LOOT"] != nil
    static let traceID = ProcessInfo.processInfo.environment["BOT_TRACE"].flatMap(Int.init) ?? -1
    /// Seconds bots spent on each kind of thing, for `--royale-sim`.
    static var modeTime: [String: Float] = [:]
    static var lootChecks = [0, 0, 0, 0]
    static var debugNow: Float = 0
    func note(_ mode: String, _ dt: Float) {
        royaleMind.mode = mode
        if BotBrain.debugLoot {
            BotBrain.modeTime[mode, default: 0] += dt
            if me.primary == nil, let l = royaleMind.landedAt, let t = Optional(BotBrain.debugNow), t - l < 60 { BotBrain.modeTime["early " + mode, default: 0] += dt }
        }
    }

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
        // Nobody to follow and no spot planned: it chooses one itself (`chooseOwnDrop`).
        if target == nil, royaleMind.dropGun == nil, let r = g.royale { chooseOwnDrop(r, ground: ground) }
        // Off the ship: pick where exactly to come down. The squad's leader looks round the planned spot for the
        // place with the most guns lying about; the rest each take a gun of their own near it. Each lands on open
        // ground beside its gun (or right on it, out in the open), not on a roof it may not get down from.
        if me.kit.dropTarget != nil, royaleMind.dropGun == nil, let r = g.royale {
            let lead = g.soldiers.first { $0.squad == me.squad && $0.alive && ($0.isPlayer || $0.id <= me.id) } ?? me
            let leadMind = lead.brain?.royaleMind
            if (lead === me || leadMind?.dropGun != nil) && r.localLeft >= 2 {
                r.localLeft = 0
                let centre = lead === me ? me.kit.dropTarget! : (leadMind?.dropArea ?? lead.kit.dropTarget ?? me.pos)
                // Close round the planned spot: the plan has already spread the squads out over the ring.
                let radius: Float = royaleMind.ownDrop ? 160 : (lead === me ? 80 : 45)
                if let pick = pickLanding(g, r, around: centre, radius: radius) {
                    royaleMind.dropGun = pick.gun
                    royaleMind.dropArea = lead === me ? r.loot[pick.gun].pos : leadMind?.dropArea
                    me.kit.dropTarget = pick.spot
                    royaleMind.lootTarget = pick.gun
                    royaleMind.lootGiveUp = 60
                    royaleMind.lootBest = .greatestFiniteMagnitude
                    royaleMind.lootProgressT = -30
                    r.statsLootTrips += 1
                } else {
                    royaleMind.dropGun = -1
                    royaleMind.dropArea = lead === me ? me.kit.dropTarget : leadMind?.dropArea
                }
            }
        }
        guard let t = me.kit.dropTarget ?? target else {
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

    /// A bot standing in for a person (the host's own player on autopilot) leads a squad nobody plans a drop for, as
    /// people choose their own, and the squad follows it down. Rather than glide on wherever it happens to point, it
    /// chooses as a squad's leader does: the best gun round where it is coming down, inside the next circle.
    /// (Kept out of `royaleSkydive`: inlined there, these few lines made the Release build take three times as long.)
    @inline(never)
    private func chooseOwnDrop(_ r: RoyaleState, ground: Float) {
        let here = float2(me.pos.x, me.pos.z)
        var ring: GroundCircle = r.safeCircle(here)
        if ring.r <= 1 { ring = GroundCircle(c: r.center, r: r.radius) }
        let out: float2 = here - ring.c
        let limit: Float = ring.r * 0.8
        let c: float2 = length(out) > limit ? ring.c + normalize(out) * limit : here
        me.kit.dropTarget = float3(c.x, ground, c.y)
        royaleMind.ownDrop = true
    }

    /// A long gun near `centre` worth landing by (the most guns and plates round it, the fewest other squads heading
    /// there), not one a squadmate has taken, and the open ground to land on beside it.
    private func pickLanding(_ g: Game, _ r: RoyaleState, around centre: float3, radius: Float) -> (gun: Int, spot: float3)? {
        let w = g.world
        let others = g.soldiers.filter { $0.squad != me.squad && $0.alive }.compactMap { $0.kit.dropTarget }
        let taken = Set(g.soldiers.filter { $0 !== me && $0.squad == me.squad }.compactMap { $0.brain?.royaleMind.dropGun })
        var cands: [(i: Int, score: Float)] = []
        let c0 = float3(centre.x, w.terrain?.height(centre.x, centre.z) ?? centre.y, centre.z)
        r.eachLoot(near: c0, within: radius + 20) { i in
            let it = r.loot[i]
            guard it.type == .gun, !WeaponDef.def(it.gun).isHandgun, !taken.contains(i), !r.unreachable.contains(i), r.within(me.kit.hex, it.pos) else { return }
            let d = length(float2(it.pos.x - centre.x, it.pos.z - centre.z))
            guard d < radius else { return }
            let ground = w.terrain?.height(it.pos.x, it.pos.z) ?? 0
            guard it.pos.y - ground < 1.6 else { return }
            var near: Float = 0
            r.eachLoot(near: it.pos, within: 35) { j in
                let o = r.loot[j]
                if o.type == .gun && !WeaponDef.def(o.gun).isHandgun { near += 1 } else if o.type == .plate1 || o.type == .plate2 || o.type == .plate3 { near += 0.6 }
            }
            let crowd = Float(others.filter { length(float2($0.x - it.pos.x, $0.z - it.pos.z)) < 100 }.count)
            cands.append((i, near - crowd * 2.5 - d / 40))
        }
        for c in cands.sorted(by: { $0.score > $1.score }).prefix(6) {
            let p = r.loot[c.i].pos
            if w.raycast(origin: p + float3(0, 0.5, 0), dir: float3(0, 1, 0), maxT: 150) == nil { return (c.i, p) }
            // Open ground beside it: not a roof, nothing overhead.
            for dist in [Float(4), 7, 10, 14] {
                for k in 0..<12 {
                    let a = Float(k) / 12 * 2 * .pi
                    let q = p + float3(cos(a), 0, sin(a)) * dist
                    let terrain = w.terrain?.height(q.x, q.z) ?? 0
                    let top = w.groundHeight(at: float3(q.x, terrain + 150, q.z))
                    guard top - terrain < 0.6, w.waterLevel(q.x, q.z) == nil else { continue }
                    if w.raycast(origin: float3(q.x, top + 0.5, q.z), dir: float3(0, 1, 0), maxT: 150) == nil { return (c.i, float3(q.x, top, q.z)) }
                }
            }
        }
        return nil
    }

    /// How far off this bot takes on someone with the gun it has out (or would switch to).
    func royaleFightRange() -> Float {
        // The suit's rocket pistol, at a mech, from far off.
        if me.kit.suit && target?.mechID != nil { return 200 }
        if me.knifeInHand { return Knife.botRushRange }
        // Someone in a mech, and a launcher with something to fire: as far as that reaches (`BotLaunchers.swift`).
        if target?.mechID != nil, let reach = launcherReach { return reach }
        switch (me.primary != nil && me.royaleRounds(slot: 0) > 0 ? me.primary! : me.weapon.kind) {
        case .fifty: return 140
        case .marksman: return 110
        case .fal: return me.mods[0].sight.isScope ? 95 : 80
        case .rifle, .carbine, .machineGun: return 55
        case .smg: return 32
        default: return 22
        }
    }

    // MARK: objective

    func royaleObjective(_ g: Game, cmd: inout UserCmd, engaged: Bool, dt: Float) -> (float3?, float3?, Bool) {
        guard let r = g.royale else { return (nil, nil, true) }
        var mind = royaleMind
        let lootBefore = mind.lootTarget
        defer {
            if me.id == BotBrain.traceID && mind.lootTarget != lootBefore {
                print(String(format: "loot t=%.2f %d -> %d mode %@ why %@", r.time, lootBefore ?? -1, mind.lootTarget ?? -1, royaleMind.mode, mind.why))
            }
            mind.mode = royaleMind.mode
            royaleMind = mind
        }
        mind.lootGiveUp -= dt
        mind.lootScanT -= dt
        mind.wanderT -= dt
        mind.hurt -= dt
        BotBrain.debugNow = r.time
        mind.exactGoal = true
        mind.usePulse.toggle()

        if me.kit.aboard || !me.onGround && me.pos.y - g.world.groundHeight(at: me.pos) > 12 { return (nil, nil, true) }
        // And the river comes before everything for those who lost the fight.
        if let river = g.downpourRiver(for: me, from: me.pos) {
            cmd.sprint = true
            note("river", dt)
            mind.exactGoal = false
            return (river, nil, false)
        }
        if mind.landedAt == nil && me.onGround { mind.landedAt = r.time }
        if mind.armedAt == nil && me.primary != nil { mind.armedAt = r.time }
        if mind.platedAt == nil && me.kit.plate > 0 { mind.platedAt = r.time }
        if engaged { note("engaged", dt) }

        // The ring comes first: get inside the next circle with room to spare.
        let me2 = float2(me.pos.x, me.pos.z)
        // In Mech Royale, its own hex's next circle, or in the move the way into the next hex.
        let safe = r.safeCircle(me2)
        let safeCenter = safe.c, safeR = safe.r
        // Time it would take to run well inside the next circle, against the time before the edge gets here.
        let runTime = Swift.max(0, length(me2 - safeCenter) - safeR * 0.9) / 5.0
        let arrival = r.edgeArrival(me2)
        // Once on the move it keeps going until well inside, rather than turning back for loot at the margin.
        let urgent = runTime > 0 && (arrival < 1 || runTime + 18 > arrival || (mind.ringUrgent && runTime + 30 > arrival))
        mind.ringUrgent = urgent
        // Healing first, out of a fight (`BotCare.swift`): to full, health and then the shield, before anything but a
        // downed squadmate. With the ring coming, only with time in hand, and on the move.
        let mateDown = !engaged && downedMateToRevive(g) != nil
        if !engaged, let plan = healFirst(g, cmd: &cmd, mateDown: mateDown, slack: urgent ? arrival - runTime : nil, dt: dt) {
            mind.lootTarget = nil
            return plan
        }
        if urgent {
            mind.lootTarget = nil
            let dir = normalize(safeCenter - me2 + float2(0.001, 0))
            let goal = safeCenter - dir * safeR * 0.5
            note("ring", dt)
            mind.exactGoal = false
            return (float3(goal.x, me.pos.y, goal.y), nil, false)
        }

        // A squadmate down: get them up, unless someone else already is.
        if !engaged, let mate = downedMateToRevive(g) {
            mind.lootTarget = nil
            let d = length(float2(mate.pos.x - me.pos.x, mate.pos.z - me.pos.z))
            if d < Royale.reviveReach * 0.7 && abs(mate.pos.y - me.pos.y) < 1.2 {
                cmd.use = true
                note("revive", dt)
                return (nil, mate.pos + float3(0, 0.3, 0), true)
            }
            if d < 6 { cmd.sprint = false }
            note("revive-walk", dt)
            return (mate.pos, nil, false)
        }

        // A squadmate to buy back, a mech to buy, or its own mech to climb back into.
        if !engaged, let plan = shopOrBoard(g, mind: &mind, cmd: &cmd, dt: dt) {
            mind.lootTarget = nil
            return plan
        }

        // Armed: close on an enemy in sight but out of range, or on the one a squadmate is fighting.
        // (Not in zombie mode: the squad holds and lets the dead come, `BotZombies.swift`.)
        if !engaged && r.zombies == nil && (me.kit.suit || me.primary != nil && me.royaleRounds(slot: 0) > 0) {
            let range = royaleFightRange()
            var foe: Soldier?
            if let t = target, t.alive, hasLOS, length(t.pos - me.pos) < range * 1.8 { foe = t }
            if foe == nil {
                for m in g.soldiers where m.squad == me.squad && m !== me && m.alive && length(m.pos - me.pos) < 110 {
                    if let b = m.brain, let t = b.target, t.alive, b.hasLOS, length(t.pos - me.pos) < 130 {
                        foe = t
                        break
                    }
                }
            }
            if let f = foe {
                mind.lootTarget = nil
                note("assist", dt)
                return (f.pos, nil, false)
            }
        }

        // Nobody in sight: a body it knows of, to look over (`BotCare.swift`). There, what it wants of what lies round
        // it is taken as loot, one thing after another, until nothing there is worth having.
        if !engaged && !(target.map { $0.alive && hasLOS } ?? false) && lastSeenAge > 2, let at = bodyTrip(g, r, mind: &mind, dt: dt) {
            let near = length(float2(at.x - me.pos.x, at.z - me.pos.z)) < 6 && abs(at.y - me.pos.y) < 2
            if near, let i = bestAtBody(g, r, at, skipping: mind.skipped) {
                if mind.lootTarget != i {
                    mind.lootTarget = i
                    mind.lootGiveUp = 15
                    mind.why = "body"
                    mind.lootBest = .greatestFiniteMagnitude
                    mind.lootProgressT = 0
                }
            } else if !near {
                // Already going for something in the pile on the way: that's the way there.
                if let t = mind.lootTarget, t < r.loot.count, length(r.loot[t].pos - at) < BotBrain.bodyPile {
                } else {
                    mind.lootTarget = nil
                    note("body-walk", dt)
                    return (at, nil, false)
                }
            }
        }

        // Loot within reach that's worth having.
        if !engaged {
            if let t = mind.lootTarget, (t >= r.loot.count || r.loot[t].taken || mind.lootGiveUp <= 0) {
                if mind.lootGiveUp <= 0 {
                    mind.skipped.insert(t)
                    r.statsLootGiveUps += 1
                    if BotBrain.debugLoot, t < r.loot.count {
                        let it = r.loot[t]
                        let tg = g.world.terrain?.height(it.pos.x, it.pos.z) ?? 0
                        print(String(format: "giveup %@ %d t=%.0f bot (%.1f %.1f %.1f) item %@ (%.1f %.1f %.1f) above-terrain %.2f best %.1f dy %.2f navItem %d navBot %d path %d/%d",
                                     mind.why, me.id, r.time, me.pos.x, me.pos.y, me.pos.z, it.type.name, it.pos.x, it.pos.y, it.pos.z, it.pos.y - tg, mind.lootBest, it.pos.y - me.pos.y,
                                     r.nav?.passable(it.pos) == true ? 1 : 0, r.nav?.passable(me.pos) == true ? 1 : 0, mind.pathIndex, mind.path.count))
                    }
                }
                mind.lootTarget = nil
            }
            let airborne = !me.onGround && me.pos.y - g.world.groundHeight(at: me.pos) > 1.2
            if mind.lootTarget == nil && mind.lootScanT <= 0 && r.localLeft > 0 && !airborne {
                mind.lootScanT = randf(0.6, 1.2)
                mind.lootTarget = bestLoot(g, r, skipping: &mind.skipped)
                if let z = r.zombies, let t = mind.lootTarget, !zombieMayLoot(g, z, r.loot[t]) { mind.lootTarget = nil }
                if mind.lootTarget != nil { r.statsLootTrips += 1 }
                mind.lootGiveUp = 40
                mind.why = "timeout"
                mind.lootBest = .greatestFiniteMagnitude
                mind.lootProgressT = 0
            }
            if let t = mind.lootTarget {
                let item = r.loot[t]
                let d = length(float2(item.pos.x - me.pos.x, item.pos.z - me.pos.z))
                // No closer for a while (the way round to a door can lead away first): it can't be got at from here.
                if d < mind.lootBest - 0.7 {
                    mind.lootBest = d
                    mind.lootProgressT = 0
                } else {
                    mind.lootProgressT += dt
                    if mind.lootProgressT > 7 { mind.lootGiveUp = 0; mind.why = "progress" }
                }
                // The fine map says there's no way to it from here.
                if mind.localUnreachable, let lg = mind.localFor, length(lg - item.pos) < 0.5 {
                    mind.lootGiveUp = 0
                    mind.why = "unreachable"
                    // From the ground there's no way to it for anyone (on a roof with no stairs, say).
                    if me.onGround && me.pos.y - (g.world.terrain?.height(me.pos.x, me.pos.z) ?? 0) < 1 { r.unreachable.insert(t) }
                }
                let use = needsUse(item)
                let reach: Float = use ? 1.3 : 0.5
                if d < reach && abs(item.pos.y - me.pos.y) < 1.5 {
                    if use { cmd.use = mind.usePulse }
                    note("loot-pick", dt)
                    if me.id == BotBrain.traceID, Int(r.time * 60) % 30 == 0 {
                        let ut = g.royaleUseTarget(me)
                        print(String(format: "pick t=%.1f item %d %@ %@ useTarget %d yaw %.2f aimYaw %.2f pitch %.2f primary %@ d %.2f", r.time, t, item.type.name, item.type == .gun ? WeaponDef.def(item.gun).name : "", ut ?? -1, me.yaw, aimYaw, me.pitch, me.primary.map { WeaponDef.def($0).name } ?? "-", d))
                    }
                    return (nil, item.pos + float3(0, 0.2, 0), true)
                }
                if d < 3 { cmd.sprint = false }
                note(me.primary == nil ? "loot-walk-unarmed" : "loot-walk", dt)
                return (item.pos, nil, false)
            }
        }

        // Zombie mode: its place round the squad's anchor.
        if let z = r.zombies { return zombieHold(g, z, mind: &mind, dt: dt) }
        // Downpour: up toward the other side (`BotDownpour.swift`).
        if r.downpour != nil, let goal = g.downpourQuarry(for: me, from: me.pos) {
            note("downpour-push", dt)
            mind.exactGoal = false
            return (goal, nil, false)
        }
        // Otherwise stay with the squad, and drift toward the middle of the next ring.
        if let lead = g.soldiers.first(where: { $0.squad == me.squad && $0.alive && $0 !== me && ($0.isPlayer || $0.id < me.id) }),
           length(lead.pos - me.pos) > (mind.following ? 9 : 20) {
            mind.following = true
            note(me.primary == nil ? "follow-unarmed" : "follow", dt)
            return (lead.pos, nil, false)
        }
        mind.following = false
        // Up on a roof with the person leading: about it, near them, not off across the city.
        if let lead = leadOnRoof(g) {
            if mind.wanderT <= 0 || mind.wander.map({ length($0 - lead.pos) > 14 }) ?? true {
                mind.wanderT = randf(5, 11)
                mind.wander = roofSpot(g, near: lead) ?? me.pos
            }
            note(me.primary == nil ? "roof-unarmed" : "roof", dt)
            return (mind.wander, nil, false)
        }
        if mind.wander == nil || mind.wanderT <= 0 || length(float2(mind.wander!.x, mind.wander!.z) - me2) < 4 {
            mind.wanderT = randf(20, 40)
            let a = randf(0, 2 * .pi)
            let c = safeCenter + float2(cos(a), sin(a)) * randf(0, safeR * 0.6)
            mind.wander = float3(c.x, 0, c.y)
            // Toward a nearby named place if there is one in the ring.
            if let poi = r.layout.pois.filter({ length(float2($0.center.x, $0.center.z) - safeCenter) < safeR * 0.8 }).randomElement(using: &simRandom), randf(0, 1) < 0.5 {
                mind.wander = poi.center + float3(randf(-1, 1), 0, randf(-1, 1)) * poi.radius * 0.5
            }
        }
        note(me.primary == nil ? "wander-unarmed" : "wander", dt)
        mind.exactGoal = false
        return (mind.wander, nil, false)
    }

    /// The person this bot follows, if both are up on one roof, well above the street.
    private func leadOnRoof(_ g: Game) -> Soldier? {
        guard let lead = g.soldiers.first(where: { $0.squad == me.squad && $0.alive && $0 !== me && $0.isPlayer }),
              abs(lead.pos.y - me.pos.y) < 9, length(lead.pos - me.pos) < 60,
              // (On a ledge or the next step of the same roof, not in the street under it.)
              me.pos.y - (g.world.terrain?.height(me.pos.x, me.pos.z) ?? me.pos.y) > 6,
              lead.pos.y - (g.world.terrain?.height(lead.pos.x, lead.pos.z) ?? lead.pos.y) > 8 else { return nil }
        return lead
    }

    /// Somewhere on the roof near the person leading, with the roof under it all the way there from here: the top of a tower
    /// is small, and a few strides any way go over its edge.
    private func roofSpot(_ g: Game, near lead: Soldier) -> float3? {
        for _ in 0..<12 {
            let a = randf(0, 2 * .pi)
            let to = float3(lead.pos.x, me.pos.y, lead.pos.z) + float3(cos(a), 0, sin(a)) * randf(2, 11)
            let way = float2(to.x - me.pos.x, to.z - me.pos.z), n = Swift.max(1, Int((length(way) / 0.6).rounded(.up)))
            var y = me.pos.y, good = true
            // (And a stride past it, not to stop with its toes over the edge.)
            for k in 1...(n + 2) {
                let p = float2(me.pos.x, me.pos.z) + way * (Float(k) / Float(n))
                let h = g.world.groundHeight(at: float3(p.x, y + 0.7, p.y), radius: 0.2)
                if abs(h - y) > 0.4 { good = false; break }
                y = h
            }
            if good { return float3(to.x, y, to.z) }
        }
        return nil
    }

    /// The nearest downed squadmate within reach of a run that nobody else is reviving.
    func downedMateToRevive(_ g: Game) -> Soldier? {
        var best: Soldier?
        var bestD: Float = 150
        for m in g.soldiers where m !== me && m.alive && m.kit.downed && m.squad == me.squad {
            if m.kit.reviver >= 0 && m.kit.reviver != me.id { continue }
            // Another standing squadmate nearer to them goes instead.
            let d = length(m.pos - me.pos)
            if g.soldiers.contains(where: { closerHelper($0, for: m, than: d, g) }) { continue }
            if d < bestD {
                bestD = d
                best = m
            }
        }
        return best
    }

    /// Another bot of this squad, on its feet and not fighting, that is nearer the downed one.
    private func closerHelper(_ o: Soldier, for m: Soldier, than d: Float, _ g: Game) -> Bool {
        if o === me || o === m || !o.alive || o.kit.downed || o.squad != me.squad || g.isHuman(o) || o.mechID != nil { return false }
        let busy = o.brain?.target != nil && o.brain?.hasLOS == true
        return !busy && length(m.pos - o.pos) < d - 2
    }

    /// Down: crawl to the nearest squadmate still standing (toward help, and away from whoever did it), looking
    /// at them. Nothing else can be done.
    func downedThink(_ g: Game, dt: Float) -> UserCmd {
        var cmd = UserCmd(yaw: aimYaw, pitch: aimPitch)
        note("downed", dt)
        let mates = g.soldiers.filter { $0 !== me && $0.alive && !$0.kit.downed && $0.squad == me.squad }
        guard let help = mates.min(by: { length($0.pos - me.pos) < length($1.pos - me.pos) }) else { return cmd }
        if me.kit.reviver >= 0 { return cmd }
        if length(float2(help.pos.x - me.pos.x, help.pos.z - me.pos.z)) > 2.5 {
            let move = followPath(to: help.pos, game: g, dt: dt)
            if length_squared(move) > 1e-4 {
                let dir = normalize(float3(move.x, 0, move.y))
                turn(toYaw: atan2(-dir.x, -dir.z), toPitch: 0, dt: dt, rate: 5)
                let f = float3(-sin(aimYaw), 0, -cos(aimYaw)), r = float3(cos(aimYaw), 0, -sin(aimYaw))
                cmd.forward = dot(dir, f)
                cmd.strafe = dot(dir, r)
            }
        }
        cmd.crouch = true
        cmd.yaw = aimYaw
        cmd.pitch = aimPitch
        return cmd
    }

    /// The item most worth the walk: value against distance on foot. The nearest few are checked on the fine map round
    /// the bot, and any that can't be got at from here are passed over for good.
    private func bestLoot(_ g: Game, _ r: RoyaleState, skipping: inout Set<Int>) -> Int? {
        var cands: [(i: Int, value: Float, d: Float)] = []
        // Armed, and up on a roof with the person leading: nothing down in the street is worth leaving them for, for
        // there may be no way back up.
        let up = me.primary != nil && leadOnRoof(g) != nil
        r.eachLoot(near: me.pos, within: 45) { i in
            // (Not what it put down itself for something better, a moment ago.)
            guard !skipping.contains(i) && !r.unreachable.contains(i) && !me.kit.dropped.contains(i) else { return }
            let item = r.loot[i]
            guard r.within(me.kit.hex, item.pos) else { return }
            // Up to three floors up the stairs, or on the floor it's on.
            let itemGround = g.world.terrain?.height(item.pos.x, item.pos.z) ?? 0
            guard item.pos.y - itemGround < 11.5 || abs(item.pos.y - me.pos.y) < 0.8 else { return }
            let value = lootValue(item, g)
            guard value > 0 else { return }
            cands.append((i, value, length(item.pos - me.pos)))
        }
        // Hurt with nothing to heal it (or the shield down with nothing to fill it), and no heal near: heals further off.
        let wantHeals = healthHeals == 0 && me.health < 75
        let wantCells = me.kit.plate > 0 && shieldHeals == 0 && me.kit.shield < me.kit.maxShield * 0.5
        if (wantHeals || wantCells) && !cands.contains(where: { [LootType.patch, .medpack, .cell, .battery].contains(r.loot[$0.i].type) }) {
            r.eachLoot(near: me.pos, within: 110) { i in
                guard !skipping.contains(i) && !r.unreachable.contains(i) else { return }
                let item = r.loot[i]
                guard wantHeals && (item.type == .patch || item.type == .medpack) || wantCells && (item.type == .cell || item.type == .battery) else { return }
                guard length(item.pos - me.pos) >= 45, r.within(me.kit.hex, item.pos) else { return }
                let itemGround = g.world.terrain?.height(item.pos.x, item.pos.z) ?? 0
                guard item.pos.y - itemGround < 11.5 else { return }
                let value = lootValue(item, g)
                guard value > 0 else { return }
                cands.append((i, value, length(item.pos - me.pos)))
            }
        }
        // Nothing near and no gun or plate yet: look further for one.
        if cands.isEmpty && (me.primary == nil || me.kit.plate == 0) {
            r.eachLoot(near: me.pos, within: 130) { i in
                guard !skipping.contains(i) && !r.unreachable.contains(i) else { return }
                let item = r.loot[i]
                guard r.within(me.kit.hex, item.pos) else { return }
                // (Not a launcher: that is only worth a short way round.)
                guard item.type == .gun && !item.gun.isLauncher || item.type == .plate1 || item.type == .plate2 || item.type == .plate3 else { return }
                let itemGround = g.world.terrain?.height(item.pos.x, item.pos.z) ?? 0
                guard item.pos.y - itemGround < 11.5 else { return }
                let value = lootValue(item, g)
                guard value > 0 else { return }
                cands.append((i, value, length(item.pos - me.pos)))
            }
        }
        if up { cands.removeAll { abs(r.loot[$0.i].pos.y - me.pos.y) > 1.5 || $0.d > 30 } }
        guard !cands.isEmpty else { return nil }
        cands.sort { $0.value / (1 + $0.d * 0.08) > $1.value / (1 + $1.d * 0.08) }
        let local = r.local
        var checked = false
        if r.localLeft > 0 {
            r.localLeft -= 1
            local.build(world: g.world, centre: float2(me.pos.x, me.pos.z), low: me.pos.y - 2, high: me.pos.y + 12, from: me.pos.y)
            checked = local.spread(from: me.pos)
            if !checked { BotBrain.lootChecks[2] += 1 }
        }
        var best: Int?
        var bestScore: Float = 0
        for c in cands.prefix(8) {
            let item = r.loot[c.i]
            var walk = c.d * 1.3
            if checked && local.contains(item.pos, margin: 0.6) {
                BotBrain.lootChecks[0] += 1
                guard let w = local.walkDistance(to: item.pos) else {
                    BotBrain.lootChecks[1] += 1
                    skipping.insert(c.i)
                    continue
                }
                walk = w
            } else if up {
                // (Maybe on the next roof over.)
                continue
            } else if let nav = r.nav, !nav.passable(item.pos) {
                continue
            }
            let score = c.value / (1 + walk * 0.08)
            if score > bestScore {
                bestScore = score
                best = c.i
            }
        }
        return best
    }

    /// What a thing is worth to it, weighed against the room it has: one for the spaces that doesn't fit is worth only
    /// what it is over the stack it would swap out for it (`Game.swapPlan`), and nothing if nothing would make room.
    func lootValue(_ item: LootItem, _ g: Game) -> Float {
        let v = plainLootValue(item, g)
        guard v > 0, let b = BagItem(item.type), me.kit.bag.room(for: b) == 0 else { return v }
        guard let k = g.swapPlan(for: b, me) else { return 0 }
        let st = me.kit.bag.stacks[k]
        let worth = g.keepWorth(st, me, stacksOfIt: me.kit.bag.stacks.filter { $0.item == st.item }.count)
        return v > worth + 1.5 ? v - worth : 0
    }

    /// Whether it takes something it walks over: anything while it has room to spare; with four spaces or fewer free,
    /// only what tops up a stack it carries or is worth something to it. (So rounds for a gun it doesn't carry don't fill
    /// its last spaces.)
    func takesWalkingOver(_ item: LootItem, _ g: Game) -> Bool {
        guard let b = BagItem(item.type) else { return true }
        let bag = me.kit.bag
        if bag.free > 4 || bag.stacks.contains(where: { $0.item == b && $0.count < b.perSpace }) { return true }
        return plainLootValue(item, g) > 0
    }

    /// Whether it needs Use for a thing (a gun, a plate, or something for the spaces it has no room for: a swap).
    func needsUse(_ item: LootItem) -> Bool {
        if !item.type.walkOver { return true }
        guard let b = BagItem(item.type) else { return false }
        return me.kit.bag.room(for: b) == 0
    }

    private func plainLootValue(_ item: LootItem, _ g: Game) -> Float {
        switch item.type {
        case .gun:
            // A launcher, on a map with mechs, once it has a long gun: a short way round, after plates and a first gun.
            // The rocket launcher is the one a mech fears most, and is worth swapping a grenade launcher for.
            if item.gun.isLauncher {
                guard g.royaleRules.mechs, me.primary != nil else { return 0 }
                if me.launcher == nil { return item.gun == .rocketLauncher ? 4.5 : 3.5 }
                return me.launcher == .grenadeLauncher && item.gun == .rocketLauncher ? 2 : 0
            }
            let def = WeaponDef.def(item.gun)
            // With only the knife, any gun is the first thing they want.
            if def.isHandgun { return !me.hasSidearm ? (me.primary == nil ? 9 : 4) : me.sidearm == .pistol && item.gun != .pistol ? 4 : 0 }
            // A .50 with nothing left in it is no gun at all (`FiftyCal.swift`).
            if item.gun.ownRounds && FiftyCal.rounds(fromLoot: item.count).mag + FiftyCal.rounds(fromLoot: item.count).reserve == 0 { return 0 }
            if me.primary == nil { return 10 }
            if let p = me.primary, lootRank(item) > heldRank(p) { return 5 }
            // A FAL with its scope on is worth a rifle without one.
            if let p = me.primary, item.gun == .fal, item.mods.sight.isScope, gunRank(item.gun) == gunRank(p), !me.mods[0].sight.isScope { return 4 }
            return 0
        case .lightAmmo, .heavyAmmo, .marksmanAmmo, .shells:
            let a = item.type == .lightAmmo ? AmmoType.light : item.type == .heavyAmmo ? .heavy : item.type == .shells ? .shells : .marksman
            // (The .50 takes none: its rounds are its own. `FiftyCal.swift`.)
            let uses = [me.primary, me.hasSidearm ? me.sidearm : nil].contains { $0.map { !$0.ownRounds && AmmoType.of($0) == a } ?? false }
            // For the sidearm alone it's hardly worth a detour: a long gun comes first. Two spaces of its rounds it wants,
            // a third will do.
            let have = me.kit.bag.count(a.item), space = a.item.perSpace
            if me.primary == nil { return uses && have < 48 ? 1 : 0 }
            if uses && have < space * 2 { return 6 }
            if uses && have < space * 3 { return 2 }
            return 0
        case .plate1, .plate2, .plate3:
            let level = item.type == .plate1 ? 1 : item.type == .plate2 ? 2 : 3
            return level > me.kit.plate ? 7 + Float(level) : 0
        case .patch, .medpack, .cell, .battery:
            let c = [LootType.patch: Consumable.patch, .medpack: .medpack, .cell: .cell, .battery: .battery][item.type]!
            // Shield cells are no use without a plate.
            if (c == .cell || c == .battery) && me.kit.plate == 0 && me.kit.consumables[c.rawValue] >= 2 { return 0 }
            // A space of each it wants, no more.
            guard me.kit.consumables[c.rawValue] < c.item.perSpace else { return 0 }
            // Hurt with nothing to heal it, or the shield down with nothing to fill it: what it wants most, the more
            // the worse it is (`BotCare.swift`).
            if c.heals > 0 && healthHeals == 0 && me.health < 98 { return 4 + (100 - me.health) / 100 * 7 }
            if c.shields > 0 && me.kit.plate > 0 && shieldHeals == 0 && me.kit.shield < me.kit.maxShield - 10 {
                return 3.5 + (me.kit.maxShield - me.kit.shield) / me.kit.maxShield * 4
            }
            return me.primary == nil ? 1.5 : 3
        case .frag:
            // With a grenade launcher every frag is another round for it.
            if me.usesRounds(.frag) { return me.grenades < 3 ? 4 : me.grenades < 6 ? 2 : 0 }
            return me.grenades < 3 ? 1.5 : 0
        case .flash, .smoke:
            // One to throw, while there's room to spare.
            return me.kit.bag.count(BagItem(item.type)!) == 0 && me.kit.bag.free > 3 ? 1 : 0
        case .station, .box:
            return 0
        case .rockets:
            // Only for a rocket launcher it carries: worth the way round when it is down to its last, a little after.
            guard me.launcher == .rocketLauncher else { return 0 }
            let have = me.kit.bag.count(.rockets) + me.mag[2]
            return have < 2 ? 5 : have < 6 ? 1.5 : 0
        case .tag:
            // Fetched on purpose, by the nearest of the squad (`tagToFetch`).
            return 0
        case .cash:
            // Money buys plates, heals and a mech: worth a short way round, more the more there is.
            return 2 + Swift.min(Float(item.count) / 150, 4)
        }
    }

    /// A main gun in hand: an empty .50 is worth less than anything (it gets no more rounds).
    private func heldRank(_ k: WeaponKind) -> Int {
        k.ownRounds && me.roundsLeft(slot: 0) == 0 ? -1 : gunRank(k)
    }

    /// A gun lying there: a .50 with only a few rounds left is worth less than one with plenty.
    private func lootRank(_ item: LootItem) -> Int {
        guard item.gun.ownRounds else { return gunRank(item.gun) }
        let r = FiftyCal.rounds(fromLoot: item.count)
        return r.mag + r.reserve >= 4 ? gunRank(item.gun) : 2
    }

    private func gunRank(_ k: WeaponKind) -> Int {
        switch k {
        case .pistol: return 0
        case .heavyPistol: return 1
        case .smg: return 3
        case .marksman: return 3
        case .fifty: return 4
        case .carbine, .rifle, .fal: return 4
        case .machineGun: return 5
        // Up close nothing beats them; the pump and the AUTO-12 sit with the rifles, the HOWDAH over the handguns.
        case .pistolShotgun: return 2
        case .pumpShotgun, .autoShotgun: return 4
        case .frag, .rocketLauncher, .grenadeLauncher: return 0
        }
    }

    /// A trip to a station for its FAL's scope: when it carries one without a scope (the sniper or the digital), has the
    /// money and some to spare, and a station is not far off. `keep` is what it must keep for buying back a squadmate.
    func scopeTrip(_ g: Game, keep: Int) -> (station: BuyStation, code: Int)? {
        guard me.primary == .fal, !me.mods[0].sight.isScope,
              me.money >= Sight.sniper.price(on: WeaponDef.fal) + keep + 300, let r = g.royale else { return nil }
        let st = r.stations.filter { length(float2($0.pos.x - me.pos.x, $0.pos.z - me.pos.z)) < 320 && (!g.downpourMode || g.stationSide($0) == me.squad) }
            .min { length($0.pos - me.pos) < length($1.pos - me.pos) }
        return st.map { ($0, RoyaleShopItem.falScope.rawValue) }
    }

    // MARK: getting about the city

    /// How long a point it couldn't get to stays closed to it.
    static let jamMemory: Float = 90

    /// Stuck again (`checkStuck`): the third time running at the same spot, the next point of its fine path that it
    /// can't get to is closed to it, so the next fine path goes another way, or finds there is none and it gives the
    /// goal up. Sidestepping and jumping get it past most things; this is for the gap the fine map says it fits.
    func noteJam(_ g: Game) {
        guard let r = g.royale else { return }
        if let last = royaleMind.stuckAt, length(last - me.pos) < 0.6 { royaleMind.stuckRun += 1 } else { royaleMind.stuckRun = 1 }
        royaleMind.stuckAt = me.pos
        guard royaleMind.stuckRun >= 3 else { return }
        let m = royaleMind
        let me2 = float2(me.pos.x, me.pos.z)
        guard m.localIndex < m.local.count,
              let next = m.local[m.localIndex...].first(where: { length(float2($0.pos.x, $0.pos.z) - me2) >= 0.3 }),
              length(float2(next.pos.x, next.pos.z) - me2) < 1.5 else { return }
        royaleMind.jammed.removeAll { r.time - $0.at > BotBrain.jamMemory }
        royaleMind.jammed.append((next.pos, r.time))
        if royaleMind.jammed.count > 8 { royaleMind.jammed.removeFirst() }
        royaleMind.stuckRun = 0
    }

    /// The way to a goal: the coarse grid's path across the city, and the fine map round the bot for the next stretch
    /// of it (doorways, steps, furniture). Feelers only when there's no fine path.
    func royaleSteer(to goal: float3, game g: Game, dt: Float) -> float2 {
        guard let r = g.royale else { return royaleFeel(to: goal, game: g) }
        var m = royaleMind
        m.repathT -= dt
        m.searchAge += dt
        m.localT -= dt
        m.localAge += dt
        let me2 = float2(me.pos.x, me.pos.z)
        // The fine map takes in both ends when they're up to ~45 m apart (it's laid round the middle): goals nearer
        // than this go to it straight, and once going there it holds on a little further, so it doesn't flip between.
        let reach: Float = 36
        let holding = m.localGoal.map { length($0 - goal) < 2 } ?? false
        var target = goal
        if length(float2(goal.x, goal.z) - me2) > (holding ? 42 : reach), let nav = r.nav {
            let moved = m.pathGoal.map { length($0 - goal) > 8 } ?? true
            // There is one search a frame for every bot. One that found no way to its goal tries again only when its
            // time comes round, and a goal on the move is searched for at most a couple of times a second: otherwise
            // a bot that can't get somewhere takes the search every frame and every other bot keeps to its old way (in
            // a Mech Royale move, a squad walked away from the way through for 24 s while one did).
            if (moved && m.searchAge > 0.4) || m.repathT <= 0 {
                if r.searchesLeft > 0 {
                    r.searchesLeft -= 1
                    // A long search leaves less of the frame for the fine map.
                    r.localLeft = Swift.min(r.localLeft, 1)
                    m.path = nav.findPath(from: me.pos, to: goal, budget: 20000) ?? []
                    m.pathIndex = 0
                    m.pathGoal = goal
                    m.repathT = m.path.isEmpty ? randf(1.5, 2.5) : randf(5, 8)
                    m.searchAge = 0
                    m.searchWait = 0
                } else {
                    m.searchWait += dt
                    r.statsSearchWait = Swift.max(r.statsSearchWait, m.searchWait)
                }
            } else {
                m.searchWait = 0
            }
            while m.pathIndex < m.path.count - 1 && length(float2(m.path[m.pathIndex].x, m.path[m.pathIndex].z) - me2) < 3 {
                m.pathIndex += 1
            }
            // It has run out, and the goal is still far off (up on a ledge the city's map knows no way down from, it ends where
            // it starts): straight for it, by whatever the fine map finds, rather than stand here having got there.
            if let end = m.path.last, m.pathIndex >= m.path.count - 1, length(float2(end.x, end.z) - me2) < 3, length(end - goal) > 12 {
                m.path = []
                m.pathIndex = 0
            }
            // The furthest point along the coarse path that the fine map round the bot still takes in.
            if m.pathIndex < m.path.count {
                var k = m.pathIndex
                while k + 1 < m.path.count && length(float2(m.path[k + 1].x, m.path[k + 1].z) - me2) < reach { k += 1 }
                target = m.path[k]
                let t2 = float2(target.x, target.z) - me2
                if length(t2) > reach { target = me.pos + float3(t2.x, 0, t2.y) / length(t2) * reach }
            } else {
                let t2 = float2(goal.x, goal.z) - me2
                target = me.pos + float3(t2.x, 0, t2.y) / length(t2) * reach
            }
        }
        let final = length(target - goal) < 0.01
        let forGoal = m.localFor.map { length($0 - goal) < (final ? 2 : 6) } ?? false
        let atEnd = m.localIndex >= m.local.count - 1 && !m.localReached &&
            (m.local.last.map { length(float2($0.pos.x, $0.pos.z) - me2) < 4 } ?? true)
        let off = m.localIndex < m.local.count && length(float2(m.local[m.localIndex].pos.x, m.local[m.localIndex].pos.z) - me2) > 6
        let jumped = m.localFor.map { length($0 - goal) > 10 } ?? true
        let want = m.localT <= 0 || (m.localAge > 0.7 && (!forGoal || m.local.isEmpty || atEnd || off)) || (jumped && m.localAge > 0.15)
        if want, r.localLeft > 0 {
            m.localAge = 0
            r.localLeft -= 1
            let t2 = float2(target.x, target.z)
            let exact = final && m.exactGoal
            let ty = exact ? target.y : me.pos.y
            m.jammed.removeAll { r.time - $0.at > BotBrain.jamMemory }
            r.local.build(world: g.world, centre: (me2 + t2) * 0.5, low: Swift.min(me.pos.y, ty) - 2, high: Swift.max(me.pos.y, ty) + 2,
                          from: me.pos.y, closed: m.jammed.map(\.pos))
            let found = r.local.findPath(from: me.pos, to: target, anyLevel: !exact)
            m.local = found?.steps ?? []
            m.localReached = found?.reached ?? false
            m.localUnreachable = final && found != nil && found?.reached != true
            m.localIndex = 0
            m.localGoal = target
            m.localFor = goal
            m.localT = randf(2.5, 3.5)
        }
        if me.id == BotBrain.traceID || (BotBrain.debugLoot && (r.outside(me.pos) || m.lootProgressT > 4)), Int(r.time * 60) % 60 == 0 {
            let rt = r.time
            print(String(format: "trace t=%.1f pos (%.2f %.2f %.2f) ground %d mode %@ goal (%.1f %.1f %.1f) target (%.1f %.1f %.1f) idx %d steps %@", rt, me.pos.x, me.pos.y, me.pos.z,
                         me.onGround ? 1 : 0, m.mode, goal.x, goal.y, goal.z, target.x, target.y, target.z, m.localIndex,
                         m.local.map { String(format: "(%.1f %.1f %.1f%@)", $0.pos.x, $0.pos.y, $0.pos.z, $0.climb ? "^" : "") }.joined(separator: " ")))
        }
        // Along the fine path: on to the next point once at this one (and up on it, after a climb), or past it if
        // already at one further on.
        @inline(__always) func at(_ s: LocalStep) -> Bool {
            length(float2(s.pos.x, s.pos.z) - me2) < (s.climb ? 0.45 : s.tight ? 0.3 : 0.55) && abs(me.pos.y - s.pos.y) < (s.climb ? 0.3 : 1.2)
        }
        var j = Swift.min(m.local.count - 2, m.localIndex + 3)
        while j >= m.localIndex {
            if at(m.local[j]) {
                m.localIndex = j + 1
                break
            }
            j -= 1
        }
        if m.localIndex < m.local.count {
            let s = m.local[m.localIndex]
            var d = float2(s.pos.x, s.pos.z) - me2
            var l = length(d)
            // Knocked off the path (off a stair, say): the next point is overhead with no climb to it. Plan again.
            if !s.climb && s.pos.y > me.pos.y + 1.0 && l < 2 && me.onGround { m.localT = Swift.min(m.localT, 0.3) }
            // A drop to it: walk out over it (a stair hole may be only a little wider than a body), and if the floor's
            // edge still holds the body there, a little further on.
            if s.pos.y < me.pos.y - 0.6 && l < 0.2 {
                // The way the path comes into it, else where it goes on from it.
                let prev = m.localIndex > 0 ? m.local[m.localIndex - 1].pos : me.pos
                var w = float2(s.pos.x - prev.x, s.pos.z - prev.z)
                if length(w) < 0.05, m.localIndex + 1 < m.local.count {
                    let ahead = m.local[m.localIndex + 1].pos
                    w = float2(ahead.x - s.pos.x, ahead.z - s.pos.z)
                }
                if length(w) > 0.05 {
                    d = float2(s.pos.x, s.pos.z) + normalize(w) * 0.45 - me2
                    l = Swift.max(length(d), 0.3)
                }
            }
            if s.climb && l < 1.3 && me.pos.y < s.pos.y - 0.3 && me.onGround { m.hop = true }
            royaleMind = m
            if l < 0.12 { return .zero }
            return normalize(d)
        }
        royaleMind = m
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
