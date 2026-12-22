import Foundation
import simd

// Bots and mechs, in a battle royale. A bot that has saved up goes to the nearest buy station and buys a mech (keeping
// enough back to buy a squadmate in if one is out), walks to where it lands and climbs in, and from then on buys it a
// feature at a time as the money comes: the cannon, its armour, rockets, the thrusters, the sword. Piloting, it goes
// where a mech can (its own map, `RoyaleNav(forMechs:)`). With guns it fights from range, the cannon in bursts that keep
// it from overheating, rockets into enemy mechs (and now and then into people); without, it closes in to cut people
// down with the sword or walk over them, and keeps clear of mechs it can't hurt. It dashes out of trouble, keeps to the
// ring, and stays near the person playing in its squad. If a squadmate is down with nobody else to get them up, it
// climbs out and does it, then goes back to its mech.
//
// Some bots (a third of them) would rather have the ANVIL (`MechAnvil.swift`), and save up the more for it. In one, a bot
// fights closer: the plasma cannons in bursts it lets cool (venting them when they get too hot and nobody is in
// sight), aimed ahead of whoever it fights by as far as they will move while a bolt flies, the shoulder rockets as the
// first mech's, and its ground smash for anyone who comes close.
//
// A sixth would rather have SYLVARA (`MechSylvara.swift`). In one, a bot keeps its distance, puts the rifle's laser on
// whoever it fights (at their feet: the blast takes them anyway, and the ground stops the shot where a body might have
// stepped out of it) and holds it there through the charge, and takes off when it's being hurt or is stuck.
//
// A sixth would rather have GABRIEL, the cleric (`MechCleric.swift`, `BotMechCleric.swift`), and saves the most for
// it. In one, a bot keeps with its squad, raises the shield toward whoever is hurting it, throws the spear through
// enemy mechs and calls it back through them again, jabs whoever comes close, and buys the bubble and puts it up when
// enemies come in or squadmates near it are hurt.
//
// Bots also buy squadmates back: the richest of a squad goes to a station once one is out. With enemy mechs about and
// $15,000, a bot buys the anti-mech suit instead of a mech, and fights in it (`Bot.swift`): its own gun at people, the
// rocket pistol and the grapple at mechs.

/// What a bot piloting a mech is up to.
struct MechMind {
    var path: [float3] = []
    var pathIndex = 0
    var pathGoal: float3?
    var repathT: Float = 0
    var stuckT: Float = 0
    var stuckFrom = float3.zero
    var unstickT: Float = 0
    var unstickDir = float2.zero
    var wander: float3?
    var wanderT: Float = 0
    var strafe: Float = 1
    var strafeT: Float = 0
    var burstOn = false
    var burstT: Float = 0
    var rocketT: Float = 0
    var dashT: Float = 0
    var usePulse = false
    var swordT: Float = 0
    var shopPause: Float = 0
    /// SYLVARA: how long to hold Jump yet (climbing), and until it may take off again.
    var flyT: Float = 0
    var flyPause: Float = 0
    /// SYLVARA: the aim it had when its charge began, held through the charge; and until it may roll out of the way again.
    var chargeAim: float2?
    var dodgeT: Float = 0
    /// The yaw and pitch that were on whoever it's fighting last step (`trackedID`), to swing its aim with them.
    var tracked: float2?
    var trackedID = -1
    /// The cleric: how far off whoever it threw its spear at was, and how long its spear has stood stuck.
    var throwDist: Float = 0
    var spearStuckT: Float = 0
    /// PHASM, the ambusher (`BotPhasm.swift`).
    var phasm = PhasmMind()
}

extension BotBrain {
    // MARK: piloting

    func mechThink(_ g: Game, _ m: Mech, dt: Float) -> UserCmd {
        var cmd = UserCmd(yaw: aimYaw, pitch: aimPitch)
        var mind = mechMind
        defer { mechMind = mind }
        note("mech", dt)
        mind.repathT -= dt
        mind.wanderT -= dt
        mind.strafeT -= dt
        mind.rocketT -= dt
        mind.dashT -= dt
        mind.burstT -= dt
        mind.swordT -= dt
        mind.shopPause -= dt
        mind.flyT -= dt
        mind.flyPause -= dt
        mind.dodgeT -= dt
        royaleMind.hurt -= dt
        let raijin = m.isRaijin
        let guns = (m.has(.cannon) || m.has(.rockets)) && !raijin
        let sword = m.has(.sword)
        let anvil = m.isAnvil
        let sylvara = m.isSylvara
        let cleric = m.isCleric
        let seeker = m.isSeeker
        // How far it can strike in front with the sword (the cleric's jab), or all round (the ANVIL's smash).
        let melee: Float = anvil ? Mech.smashRadius * 0.8 : cleric ? Mech.jabReach : seeker ? Mech.punchReach : raijin ? Mech.raijinMoves[0].reach : Mech.swordReach
        let meleeArc: Float = anvil ? 10 : cleric ? Mech.jabArc : Mech.swordArc
        let me2 = float2(m.pos.x, m.pos.z)
        // SYLVARA keeps who it is charging at even if it loses sight of them for a moment (it aims where it last saw them).
        let foe: Soldier? = (hasLOS || (sylvara && m.chargeT > 0)) && target?.alive == true ? target : nil
        if foe == nil { mind.tracked = nil }
        func flat(_ p: float3) -> Float { length(float2(p.x, p.z) - me2) }

        // Where to go: inside the ring first; over a squadmate who is down; into range of whoever it's fighting, and
        // not too close; after someone seen or heard; near the person playing; otherwise about the ring.
        var goal: float3?
        if let r = g.royale {
            // In Mech Royale, its hex's next circle, or in the move the way into the next hex.
            let safe = r.safeCircle(me2)
            let runTime = Swift.max(0, length(me2 - safe.c) - safe.r * 0.85) / m.spec.walkSpeed
            let arrival = r.edgeArrival(me2)
            if runTime > 0 && (arrival < 1 || runTime + 15 > arrival) {
                let dir = normalize(safe.c - me2 + float2(0.001, 0))
                let c = safe.c - dir * safe.r * 0.4
                goal = float3(c.x, m.pos.y, c.y)
            }
        }
        if goal == nil, foe == nil, let mate = downedMate(g) {
            goal = mate.pos
            // Nobody else to get them up: out, and do it on foot.
            if flat(mate.pos) < 10 && !someoneElseCanRevive(mate, g) && m.embarkT >= 1 {
                mind.usePulse.toggle()
                cmd.use = mind.usePulse
            }
        }
        // THE SEEKER with nothing to throw: to debris lying near, or in on them to punch (`BotMechSeeker.swift`).
        if goal == nil, seeker, let t = foe, let q = seekerAmmoGoal(g, m, foe: t), flat(q) > Mech.punchReach * 0.6 { goal = q }
        if goal == nil, let t = foe {
            let d = flat(t.pos)
            let theirMech = t.mechID != nil
            if theirMech && !guns && !sword {
                // A mech it can't hurt: away from it.
                let away = float2(m.pos.x - t.pos.x, m.pos.z - t.pos.z)
                let dir = length(away) > 0.1 ? normalize(away) : float2(1, 0)
                goal = m.pos + float3(dir.x, 0, dir.y) * 60
            } else if !guns {
                // The sword or its feet: right up to them.
                if d > 5 { goal = t.pos }
            } else if seeker && d < 45 && d > Mech.punchReach * 0.6 {
                // THE SEEKER, near enough: in on them, for the fist.
                goal = t.pos
            } else if d > (anvil ? 70 : sylvara ? 240 : cleric ? 120 : seeker ? 90 : 110) {
                // In range: the ANVIL, a brawler, wants to be closer; SYLVARA, a sniper, stays well back.
                goal = t.pos
            } else if !seeker && d < (anvil ? 16 : sylvara ? 45 : cleric ? 10 : 26) && !(sword && d < melee) {
                let away = float2(m.pos.x - t.pos.x, m.pos.z - t.pos.z)
                let dir = length(away) > 0.1 ? normalize(away) : float2(1, 0)
                goal = m.pos + float3(dir.x, 0, dir.y) * 30
            }
        }
        // Money for the next feature, and a station near: go and buy it.
        if goal == nil, foe == nil, mind.shopPause <= 0, let trip = mechShopping(g, m) {
            goal = trip.station.pos
            if g.buyStation(near: me) != nil {
                if !g.buy(trip.code, for: me) { mind.shopPause = 20 }
                goal = nil
            }
        }
        if goal == nil, foe == nil {
            if let last = lastSeenPos, lastSeenAge < 6, target?.alive == true { goal = last }
            else if heardAge < 4, let h = heardPos { goal = h }
        }
        // The cleric keeps with its squad: by whoever of them is hurt, or the nearest.
        if goal == nil, foe == nil, cleric, let mate = clericMate(g, m), flat(mate) > 22 { goal = mate }
        if goal == nil, foe == nil, let lead = g.soldiers.first(where: { $0.squad == me.squad && $0 !== me && $0.alive && g.isHuman($0) }),
           flat(lead.pos) > 60 {
            goal = lead.pos
        }
        // Mech Killstreak: after the nearest enemy mech, wherever it is (`MechKillstreak.swift`).
        if goal == nil, foe == nil, let quarry = g.killstreakQuarry(for: me, from: m.pos) { goal = quarry }
        // Downpour: after the other side, wherever it is (`BotDownpour.swift`).
        if goal == nil, foe == nil, let quarry = g.downpourQuarry(for: me, from: m.pos) { goal = quarry }
        if goal == nil, foe == nil, let r = g.royale {
            if mind.wander == nil || mind.wanderT <= 0 || flat(mind.wander!) < 12 {
                mind.wanderT = randf(25, 45)
                let a = randf(0, 2 * .pi)
                let safe = r.safeCircle(me2)
                let c = safe.c + float2(cos(a), sin(a)) * randf(0, safe.r * 0.6)
                mind.wander = float3(c.x, 0, c.y)
                if let poi = r.layout.pois.filter({ length(float2($0.center.x, $0.center.z) - safe.c) < safe.r * 0.8 && r.within(me.kit.hex, $0.center) })
                    .randomElement(using: &simRandom) {
                    mind.wander = poi.center
                }
            }
            goal = mind.wander
        }

        // Downpour's river: the losers make for the lake whatever is in the way.
        if let river = g.downpourRiver(for: me, from: m.pos) { goal = river }
        var move = goal.map { mechSteer(g, m, to: $0, mind: &mind) } ?? .zero
        // Stuck on something: off another way for a moment, then a new path.
        if length_squared(move) > 0.01 && mind.unstickT <= 0 {
            mind.stuckT += dt
            if mind.stuckT > 1.5 {
                if length(m.pos - mind.stuckFrom) < 3 {
                    let a = randf(0, 2 * .pi)
                    mind.unstickDir = float2(cos(a), sin(a))
                    mind.unstickT = 1.2
                    mind.repathT = 0
                }
                mind.stuckT = 0
                mind.stuckFrom = m.pos
            }
        } else if mind.unstickT <= 0 {
            mind.stuckT = 0
            mind.stuckFrom = m.pos
        }
        if mind.unstickT > 0 {
            mind.unstickT -= dt
            move = mind.unstickDir
        }

        let right = float2(cos(aimYaw), -sin(aimYaw))
        if let t = foe {
            // On a mech, its hull; on someone on foot, their chest.
            let theirs = g.mech(piloting: t)
            var point = theirs.map { $0.isPhasm ? BotBrain.hullPoint($0, g) : $0.shownPos + float3(0, $0.spec.hipHeight + $0.spec.waist + 0.9 * Mech.size, 0) } ?? t.chest
            // SYLVARA's blast takes in whoever it lands by: at the feet of someone on foot.
            // Through a charge it has lost sight of them in, at where it last saw them.
            if sylvara && theirs == nil { point = (hasLOS ? t.pos : lastSeenPos ?? t.pos) + float3(0, 0.3, 0) }
            let d = length(point - m.pos)
            // The ANVIL's plasma bolts take time to fly: ahead of where they're going, by how far they'll go while one
            // flies there (twice, the second time to where they'll be).
            if anvil && m.has(.cannon) {
                let v = theirs?.vel ?? t.vel
                let from = m.gunMuzzle(g.pose(of: m))
                var lead = point
                for _ in 0..<2 { lead = point + float3(v.x, v.y * 0.3, v.z) * (length(lead - from) / Mech.plasmaSpeed) }
                point = lead
            }
            // As steady as it is on foot at range in a royale: the cockpit is a steady seat, and the cannon scatters
            // its own shells.
            aimErrT -= dt
            if aimErrT <= 0 {
                aimErrT = randf(0.15, 0.35)
                let amt = Swift.max(aim.drift * 0.5, aim.missAtTarget / Swift.max(d, 5))
                aimErr = aimErr * 0.5 + float2(randf(-amt, amt), randf(-amt, amt) * 0.6)
            }
            // SYLVARA holds its aim through a charge, whatever it sees meanwhile: as it was when the charge began,
            // settling to half as far off by the end.
            if sylvara {
                if m.chargeT <= 0 {
                    mind.chargeAim = nil
                } else {
                    let held = mind.chargeAim ?? aimErr
                    mind.chargeAim = held
                    aimErr = held * (1 - 0.5 * saturate(m.chargeT / m.chargeTime))
                }
                // At someone on foot, short rather than long. From well back its laser comes down onto their feet so
                // shallow that a little high carries it metres past them, onto a wall behind or the ground beyond, its
                // blast nowhere near them; a little low puts it down in front of them, where its blast still takes
                // them in.
                if theirs == nil { aimErr.y = -abs(aimErr.y) }
            }
            let want = Mech.aim(at: point, from: m, yaw: aimYaw)
            // Tracking: as the mech strafes and they move, the line to them swings, and its aim swings with it the way a
            // hand on the mouse would; the turn only has what's left to close.
            if let last = mind.tracked, mind.trackedID == t.id {
                aimYaw = wrapAngle(aimYaw + wrapAngle(want.yaw - last.x))
                aimPitch = simd_clamp(aimPitch + want.pitch - last.y, -1.4, 1.4)
            }
            mind.tracked = float2(want.yaw, want.pitch)
            mind.trackedID = t.id
            let wantYaw = want.yaw + aimErr.x, wantPitch = want.pitch + aimErr.y
            turn(toYaw: wantYaw, toPitch: wantPitch, dt: dt, rate: aim.turnRate * 0.6)
            // On a mech's hull anywhere will do; someone on foot is a lot smaller.
            let across: Float = t.mechID != nil ? 2.5 : 1.2
            let tolerance: Float = Swift.max(0.015, across / Swift.max(d, 1))
            let onTarget = reaction <= 0 && abs(wrapAngle(wantYaw - aimYaw)) < tolerance && abs(wantPitch - aimPitch) < tolerance
            // The cannon in long bursts, resting a moment between: it takes six seconds of fire to overheat, and every
            // time the trigger is let go it has to spin up again.
            if mind.burstT <= 0 {
                mind.burstOn.toggle()
                mind.burstT = mind.burstOn ? randf(2.0, 3.5) : randf(0.4, 0.8)
            }
            if seeker {
                seekerFight(g, m, foe: t, mech: theirs, d: d, onTarget: onTarget, cmd: &cmd, mind: &mind)
            } else if raijin {
                raijinFight(g, m, foe: t, mech: theirs, d: d, onTarget: onTarget, cmd: &cmd, mind: &mind)
            } else if cleric {
                clericFight(g, m, foe: t, mech: theirs, d: d, onTarget: onTarget, cmd: &cmd, mind: &mind)
            } else if sylvara {
                // A charge whenever the rifle is ready and the laser is on them; it holds the aim through it.
                cmd.fire = onTarget && d < 450 && m.chargeT <= 0 && m.rocketCool <= 0
                // On the ground with nobody shooting at it: the MK-Ultra round into a mech (`MindControl.swift`), loaded
                // and fired; otherwise a surge round for a mech when it's ready (`SylvaraRounds.swift`).
                if m.has(.ultra), m.ultraCool <= 0, m.chargeT <= 0, m.rocketCool <= 0, !m.aloft, theirs != nil, onTarget, d < Mech.ultraRange * 0.7,
                   royaleMind.hurt < 0.5, m.trance <= 0, mind.flyT <= 0 {
                    m.round = .ultra
                    cmd.fire = true
                } else if m.chargeT <= 0 {
                    m.round = theirs != nil && g.roundReady(m, .surge) ? .surge : .standard
                }
            } else if anvil {
                // The plasma cannons in bursts, resting before they're too hot to fire.
                cmd.fire = onTarget && d < 200 && mind.burstOn && m.venting <= 0 && m.heat < 0.9 && m.has(.cannon)
                if m.heat >= 0.9 { mind.burstOn = false; mind.burstT = randf(0.6, 1.0) }
            } else if !m.isPhasm {
                cmd.fire = onTarget && d < 260 && mind.burstOn && !m.overheated && m.heat < 0.85 && m.has(.cannon)
            }
            // (PHASM's revolver is its own: `phasmAmbush` pulls its trigger, only in its reach.)
            // Rockets: into a mech whenever they're loaded, into people now and then.
            if onTarget && !raijin && m.has(.rockets) && m.rocketCool <= 0 && m.salvoLeft == 0 && mind.rocketT <= 0 && d > 18 && d < 220 {
                mind.rocketT = randf(1.5, 3)
                if t.mechID != nil || Int.random(in: 0..<3, using: &simRandom) == 0 { cmd.grenade = true }
            }
            // Side to side while it fights, and a dash out of it when it is being hurt.
            if mind.strafeT <= 0 {
                mind.strafeT = randf(1.5, 3)
                mind.strafe = -mind.strafe
            }
            // In reach of the sword, and in front: cut. (Or of the smash, any way round.)
            let flatD = flat(t.pos)
            if sword && !cleric && !seeker && !raijin && mind.swordT <= 0 && m.swingT <= 0 && m.swingCool <= 0 && flatD < melee * 0.85
                && abs(wrapAngle(atan2(-(t.pos.x - m.pos.x), -(t.pos.z - m.pos.z)) - m.yaw)) < meleeArc * 0.6 {
                cmd.drop = true
                mind.swordT = 0.3
            }
            if guns && !seeker {
                move = goal == nil ? right * mind.strafe : normalize(move + right * mind.strafe * 0.4)
            }
            // SYLVARA stands its ground through a charge, to hold the laser on them.
            if sylvara && (m.chargeT > 0 || m.ultraT > 0) { move = .zero }
            if sylvara {
                // Being hurt: up and away for a while.
                if royaleMind.hurt > 2.5 && !m.aloft && m.fuel > 0.6 && mind.flyPause <= 0 {
                    mind.flyT = randf(1.2, 2.2)
                    mind.flyPause = randf(8, 14)
                }
                // Being hurt up there: a roll out of the way, now and then, but not through a charge.
                if royaleMind.hurt > 1.5 && m.aloft && m.chargeT <= 0 && m.fuel > 0.3 && mind.dodgeT <= 0 {
                    cmd.roll = randf(0, 1) < 0.5 ? -1 : 1
                    mind.dodgeT = randf(2.5, 4.5)
                }
            } else if royaleMind.hurt > 2.5 && m.has(.boost) && m.dashes >= 1 && mind.dashT <= 0 {
                mind.dashT = randf(2.5, 5)
                cmd.jump = true
                move = right * mind.strafe
            }
        } else if let s = g.entranced(near: m, against: me) {
            // A SYLVARA left kneeling, her mind away in someone's mech: shot while she can't do a thing about it.
            let at = s.shownPos + float3(0, s.spec.hipHeight * 0.8, 0)
            let want = Mech.aim(at: at, from: m, yaw: aimYaw)
            turn(toYaw: want.yaw, toPitch: want.pitch, dt: dt, rate: aim.turnRate * 0.6)
            cmd.fire = abs(wrapAngle(want.yaw - aimYaw)) < 0.04 && abs(want.pitch - aimPitch) < 0.05 && !m.overheated
        } else if length_squared(move) > 0.01 {
            // Looking where it's going, running when it's far, and dashing now and then on a long way.
            turn(toYaw: atan2(-move.x, -move.y), toPitch: -0.05, dt: dt, rate: 3)
            let far = goal.map(flat) ?? 0
            cmd.sprint = far > 30
            if far > 120 && m.has(.boost) && m.dashes >= 2 && mind.dashT <= 0 && mind.unstickT <= 0 {
                mind.dashT = randf(4, 8)
                cmd.jump = true
            }
        } else if heardAge < 4, let h = heardPos {
            turn(toYaw: Mech.aim(at: h, from: m, yaw: aimYaw).yaw, toPitch: -0.05, dt: dt, rate: 3)
        }
        // SYLVARA stuck on something: over it.
        if sylvara && mind.unstickT > 0 && !m.aloft && m.ultraT <= 0 && m.fuel > 0.5 && mind.flyPause <= 0 {
            mind.flyT = 1.4
            mind.flyPause = 6
        }
        if sylvara && mind.flyT > 0 && m.fuel > 0.05 { cmd.jump = true }
        // Done climbing: down again (she holds her height with nothing pressed), but not through a charge.
        if sylvara && m.aloft && mind.flyT <= 0 && m.chargeT <= 0 && m.ultraT <= 0 { cmd.crouch = true }
        if seeker && foe == nil && seekerWantsGrasp(g, m) { cmd.grenade = true }
        if cleric {
            clericSpearBack(m, foe: foe, cmd: &cmd, mind: &mind, dt: dt)
            if clericWantsBubble(g, m, foe: foe) { cmd.grenade = true }
        }
        // Nobody in sight and the ANVIL's cannons hot: vent them now, rather than in the next fight.
        if anvil && foe == nil && m.heat > 0.45 && m.venting <= 0 && m.has(.cannon) { cmd.reload = true }
        if length_squared(move) > 1e-4 {
            let f = float2(-sin(aimYaw), -cos(aimYaw))
            cmd.forward = dot(move, f)
            cmd.strafe = dot(move, right)
        }
        cmd.yaw = aimYaw
        cmd.pitch = aimPitch
        // `BOT_TRACE=<id>`: what that bot is up to in its mech, twice a second.
        if me.id == BotBrain.traceID, Int(g.time * 60) % 30 == 0 {
            let who: String = target.map { "\($0.id)" } ?? "nobody"
            let range: Int = target.map { Int(length($0.pos - m.pos)) } ?? 0
            let toGoal: String = goal.map { "\(Int(flat($0))) m off" } ?? "none"
            print("mech bot \(me.id): target \(who) at \(range) m, seen \(hasLOS), firing \(cmd.fire), goal \(toGoal), facing \(m.yaw)")
        }
        // PHASM's ambushes over all that (`BotPhasm.swift`).
        if m.isPhasm {
            mechMind = mind
            phasmAmbush(g, m, &cmd, foe: foe, dt: dt)
            mind = mechMind
        }
        return cmd
    }

    /// The next feature its mech should have, if it has the money (and still enough to buy a squadmate back if one is
    /// out) and a station is near: the station, and the code to buy it with.
    private func mechShopping(_ g: Game, _ m: Mech) -> (station: BuyStation, code: Int)? {
        guard m.owner == me.id else { return nil }
        guard let st = g.royale?.stations.min(by: { length_squared($0.pos - m.pos) < length_squared($1.pos - m.pos) }) else { return nil }
        let off = length(float2(st.pos.x - m.pos.x, st.pos.z - m.pos.z))
        guard off < 400 else { return nil }
        // Mech Killstreak: a squadmate who is out, back in before anything else.
        let out = g.buyBackChoices(for: me)
        if g.killstreakMode, let mate = out.first, me.money >= Killstreak.buyBackPrice { return (st, mate.code) }
        let keep = g.killstreakMode ? (out.isEmpty ? 0 : Killstreak.buyBackPrice) : g.buyBackOpen && !out.isEmpty ? Royale.buyBackPrice : 0
        // What it hasn't got yet, then the next marks of what it has (`MechMarks.swift`), the lowest first. Those it
        // doesn't go far for.
        let order: [Mech.Features] = m.isCleric ? [.bubble, .armor, .cannon] : m.isSeeker ? [.grasp, .armor, .sword, .cannon] : m.isRaijin ? [.combo, .armor, .sword, .cannon] : m.isPhasm ? [.cloak, .cluster, .cannon, .armor, .boost]
            : m.isSylvara ? [.ultra, .cannon, .armor, .boost] : [.cannon, .armor, .rockets, .boost, .sword]
        let tracks = Mech.tracks(m.kind)
        var next: (feature: Mech.Features, mark: Int, price: Int)?
        for f in order {
            guard let t = tracks.first(where: { $0.feature == f }), let o = g.markOffer(m, t), o.mark < (next?.mark ?? 99) else { continue }
            next = (f, o.mark, o.price)
        }
        guard let next, me.money >= next.price + keep, next.mark == 1 || off < 150 else { return nil }
        return (st, RoyaleShopItem.item(for: next.feature, kind: m.kind).rawValue)
    }

    /// Which way to walk a mech toward a goal: along a path over the mechs' own map, or straight at it.
    private func mechSteer(_ g: Game, _ m: Mech, to goal: float3, mind: inout MechMind) -> float2 {
        let me2 = float2(m.pos.x, m.pos.z)
        let to = float2(goal.x, goal.z) - me2
        let dist = length(to)
        guard dist > 4 else { return .zero }
        if let r = g.royale, let nav = r.mechNav {
            let moved = mind.pathGoal.map { length($0 - goal) > 12 } ?? true
            // One that found no way waits its turn to try again, rather than taking every bot's search every frame
            // (`BotBrain.royaleSteer`).
            if (mind.repathT <= 0 || (moved && mind.repathT < 3.5)), r.searchesLeft > 0 {
                r.searchesLeft -= 1
                mind.path = nav.findPath(from: m.pos, to: goal, budget: 30000) ?? []
                mind.pathIndex = 0
                mind.pathGoal = goal
                mind.repathT = mind.path.isEmpty ? randf(1.5, 2.5) : randf(4, 6)
            }
            while mind.pathIndex < mind.path.count - 1 && length(float2(mind.path[mind.pathIndex].x, mind.path[mind.pathIndex].z) - me2) < 5 {
                mind.pathIndex += 1
            }
            if mind.pathIndex < mind.path.count {
                let w = mind.path[mind.pathIndex]
                let d = float2(w.x, w.z) - me2
                if length(d) > 0.5 { return aroundMechs(g, m, normalize(d), to: goal) }
            }
        }
        return aroundMechs(g, m, to / dist, to: goal)
    }

    /// The way it would go, turned aside for a mech standing in it (they are solid): round by its nearer side, or to
    /// its own right of one dead ahead, so two meeting head on pass each other. Not for the one it is going to.
    private func aroundMechs(_ g: Game, _ m: Mech, _ dir: float2, to goal: float3) -> float2 {
        let me2 = float2(m.pos.x, m.pos.z)
        for o in g.mechs where o !== m && o.landed && !o.wrecked && abs(o.pos.y - m.pos.y) < 10 {
            let off = float2(o.pos.x, o.pos.z) - me2, l = length(off)
            let reach = m.spec.radius + o.spec.radius
            guard l > 0.1, l < reach + 5, dot(off / l, dir) > 0.4, length(float2(goal.x - o.pos.x, goal.z - o.pos.z)) > o.spec.radius + 10 else { continue }
            // (Its right, as seen from above with x to the right and z toward the viewer, is its way turned clockwise.)
            var aside = float2(-off.y, off.x) / l
            let side = dot(aside, dir)
            if side < -0.08 { aside = -aside }
            return normalize(aside + dir * 0.35 - off / l * saturate((reach + 1.5 - l) / 2) * 0.5)
        }
        return dir
    }

    /// The nearest squadmate who is down, near enough to go to.
    private func downedMate(_ g: Game) -> Soldier? {
        g.soldiers.filter { $0 !== me && $0.alive && $0.kit.downed && $0.squad == me.squad && length($0.pos - me.pos) < 200 }
            .min { length($0.pos - me.pos) < length($1.pos - me.pos) }
    }

    /// Another of the squad on their feet and on foot, near enough to get a downed squadmate up.
    private func someoneElseCanRevive(_ mate: Soldier, _ g: Game) -> Bool {
        g.soldiers.contains { $0 !== me && $0 !== mate && $0.alive && !$0.kit.downed && !$0.kit.aboard && $0.squad == me.squad && $0.mechID == nil
            && length($0.pos - mate.pos) < 120 }
    }

    // MARK: on foot: shopping, and back to the mech

    /// A fallen squadmate's dog tag lying within reach, while they could still be bought back and nobody in the squad
    /// carries it, that this bot is the nearest of its squad to: its index in the loot. Without a gun yet, only one
    /// close by: a gun comes first.
    func tagToFetch(_ g: Game, skipping: Set<Int> = []) -> Int? {
        guard let r = g.royale, r.phase == .live, g.buyBackOpen, !r.solo else { return nil }
        let mates = g.soldiers.filter { $0.squad == me.squad && $0.alive && !$0.kit.downed && !$0.npc }
        for i in r.tagLoot where i < r.loot.count && !r.loot[i].taken && !skipping.contains(i) {
            let item = r.loot[i]
            guard let owner = g.soldier(item.count), owner.squad == me.squad, !owner.alive, r.hexes?.lost.contains(owner.id) != true,
                  !mates.contains(where: { g.holdsTag($0, of: owner) }), r.within(me.kit.hex, item.pos) else { continue }
            let d = length(item.pos - me.pos)
            guard d < (me.primary == nil && !me.kit.suit ? 40 : 400), !mates.contains(where: { $0 !== me && !g.isHuman($0) && length(item.pos - $0.pos) < d }) else { continue }
            return i
        }
        return nil
    }

    /// A trip to a buy station worth making now: the station, and the shop code to buy there. First a squadmate who is
    /// out (the richest bot of the squad goes), then a mech of its own.
    func shoppingTrip(_ g: Game, _ mind: RoyaleMind) -> (station: BuyStation, code: Int)? {
        guard let r = g.royale, r.phase == .live, mind.shopPause <= 0 else { return nil }
        // A squadmate whose tag it carries.
        let out = g.buyBackChoices(for: me).filter { g.holdsTag(me, of: $0.mate) }
        if g.buyBackOpen, let first = out.first, me.money >= Royale.buyBackPrice, let st = nearestStation(g, within: 700) {
            return (st, first.code)
        }
        let keep = out.isEmpty || !g.buyBackOpen ? 0 : Royale.buyBackPrice
        // Downpour: a main gun first (it came in with only a pistol), then a plate; its garage holds the mech it saves
        // for (`DownpourShop.swift`).
        if let d = r.downpour {
            if d.picks[me.id] != mechChoice { g.pickDownpourMech(me, mechChoice) }
            let gun = downpourGun
            if me.primary == nil, !me.kit.suit, me.money >= WeaponDef.def(gun).price, let st = nearestStation(g, within: 400) {
                return (st, Downpour.gunCode + gun.rawValue)
            }
            if me.kit.plate < 2, me.money >= RoyaleShopItem.platePrices[me.kit.plate + 1] + 1000, let st = nearestStation(g, within: 120) {
                return (st, RoyaleShopItem.betterPlate.rawValue)
            }
            // Hired guns from a station of theirs not paying any yet (half of them, once armed); and, rich, a shield over
            // one near (`DownpourStations.swift`).
            if me.primary != nil || me.kit.suit, me.id % 2 == 0, me.money >= Downpour.spawnerPrice + 500,
               let st = g.stationToUpgrade(me, .gruntSpawner, within: 250) {
                return (st, RoyaleShopItem.gruntSpawner.rawValue)
            }
            if me.id % 3 == 1, me.money >= Downpour.shieldPrice + 9000, let st = g.stationToUpgrade(me, .stationShield, within: 150) {
                return (st, RoyaleShopItem.stationShield.rawValue)
            }
        }
        // In the suit with its battery low: charged again, with the money for it.
        if me.kit.suit, me.suitGuns.battery < 0.25, me.money >= g.suitChargePrice(me) + keep, let st = nearestStation(g, within: 700) {
            return (st, RoyaleShopItem.suitCharge.rawValue)
        }
        // The suit when there are enemy mechs about to fight and the money for it; otherwise a mech of its own.
        // (In Mech Royale, where there are always enemy mechs, one in five would rather have the suit and the rest a mech.)
        let enemyMechs = g.mechs.contains { $0.squad != me.squad } && (!g.mechRoyale || me.id % 5 == 3)
        if g.royaleRules.mechs, enemyMechs, g.canBuySuit(me), g.ownMech(me) == nil, me.money >= Suit.price + keep,
           let st = nearestStation(g, within: 700) {
            return (st, RoyaleShopItem.antiMechSuit.rawValue)
        }
        // A mech of its own: the ANVIL or SYLVARA for those who'd rather have one (saving the more for it), otherwise the
        // first.
        let kind = mechChoice
        if g.royaleRules.mechs, !me.kit.suit, g.canBuyMech(me), g.ownMech(me) == nil, me.mechID == nil, me.money >= kind.spec.price + keep, let st = nearestStation(g, within: 700) {
            let item: RoyaleShopItem = kind == .anvil ? .anvil : kind == .sylvara ? .sylvara : kind == .cleric ? .cleric : kind == .phasm ? .phasm : kind == .seeker ? .seeker : kind == .raijin ? .raijin : .mech
            // Downpour: the one in its garage, called down.
            return (st, r.downpour != nil ? RoyaleShopItem.callMech.rawValue : item.rawValue)
        }
        // A launcher or rockets for it, with an enemy mech near (`BotLaunchers.swift`); or a scope for its FAL
        // (`BotRoyale.swift`).
        return launcherTrip(g, keep: keep) ?? scopeTrip(g, keep: keep)
    }

    /// The main gun it buys in Downpour, by its number.
    var downpourGun: WeaponKind { [.rifle, .carbine, .smg, .autoShotgun, .fal, .pumpShotgun, .machineGun][me.id % 7] }

    /// Whether this bot would rather have the ANVIL than the first mech: a third of them, by their number.
    var wantsAnvil: Bool { me.id % 3 == 1 }
    /// Which mech it saves for: the ANVIL (a third), SYLVARA (a sixth), the cleric (a sixth), PHASM (a twelfth), or the first.
    var mechChoice: Mech.Kind { wantsAnvil ? .anvil : me.id % 6 == 2 ? .sylvara : me.id % 6 == 5 ? .cleric : me.id % 12 == 9 ? .phasm : me.id % 12 == 0 ? .seeker : me.id % 12 == 3 ? .raijin : .standard }

    /// An enemy's mech standing empty within a run of it, on the ground it stands on, that nobody of its squad is
    /// already taking.
    func emptyMechToTake(_ g: Game) -> Mech? {
        guard me.mechID == nil, me.boardCool <= 0, g.royale?.killstreak == nil else { return nil }
        return g.mechs.filter { m in
            g.boardable(m) && m.pilot == nil && m.squad != me.squad && abs(m.pos.y - me.pos.y) < 4
                && length(float2(m.pos.x - me.pos.x, m.pos.z - me.pos.z)) < 90
                && (m.contestBy == nil || m.contestBy == me.id || m.contestRival == me.id || m.contestRival == nil && g.soldier(m.contestBy!)?.squad != me.squad)
        }.min { length($0.pos - me.pos) < length($1.pos - me.pos) }
    }

    private func nearestStation(_ g: Game, within reach: Float) -> BuyStation? {
        // (Downpour: only its own side's.)
        g.royale?.stations.filter { length(float2($0.pos.x - me.pos.x, $0.pos.z - me.pos.z)) < reach && (!g.downpourMode || g.stationSide($0) == me.squad) }
            .min { length($0.pos - me.pos) < length($1.pos - me.pos) }
    }

    /// Off to a station and buying there, or to its own mech and climbing in: what to do about it now, if anything.
    /// Its answer is the royale objective's (where to go, where to look, whether to stand still).
    func shopOrBoard(_ g: Game, mind: inout RoyaleMind, cmd: inout UserCmd, dt: Float) -> (float3?, float3?, Bool)? {
        mind.shopPause -= dt
        // Its own mech standing empty: back in.
        if let m = g.ownMech(me), m.landed, m.pilot == nil, length(m.pos - me.pos) < 250 {
            let d = length(float2(m.pos.x - me.pos.x, m.pos.z - me.pos.z))
            if d < m.spec.reach * 0.7 {
                cmd.use = mind.usePulse
                note("mech-board", dt)
                return (nil, m.pos + float3(0, m.spec.hipHeight, 0), true)
            }
            note("mech-walk", dt)
            mind.exactGoal = false
            return (m.pos, nil, false)
        }
        // A mech of its own on its way down: wait for it by the station.
        if let m = g.ownMech(me), !m.landed {
            note("mech-wait", dt)
            return (nil, m.shownPos, true)
        }
        // An enemy's mech left standing empty near: it goes and takes it (`Commandeer.swift`), or fights whoever is.
        if let m = emptyMechToTake(g) {
            if g.hatchToFight(me) === m || me.boarding == m.id {
                cmd.use = mind.usePulse
                note("mech-take", dt)
                return (nil, m.pos + float3(0, m.spec.hipHeight, 0), true)
            }
            note("mech-take-walk", dt)
            mind.exactGoal = false
            return (m.pos, nil, false)
        }
        // A squadmate out with their tag lying where they fell: the nearest of the squad goes and picks it up, giving up
        // after half a minute if it can't get to it.
        if let i = tagToFetch(g, skipping: mind.tagSkip) {
            if mind.tagIndex != i {
                mind.tagIndex = i
                mind.tagT = 0
            }
            mind.tagT += dt
            if mind.tagT > 30 {
                mind.tagSkip.insert(i)
                mind.tagIndex = -1
            } else {
                note("tag", dt)
                mind.exactGoal = true
                return (g.royale!.loot[i].pos, nil, false)
            }
        }
        guard let trip = shoppingTrip(g, mind) else {
            mind.shopT = 0
            return nil
        }
        mind.shopT += dt
        // A long way and not getting there: some other time.
        if mind.shopT > 150 {
            mind.shopT = 0
            mind.shopPause = 60
            return nil
        }
        if g.buyStation(near: me) != nil {
            if !g.buy(trip.code, for: me) { mind.shopPause = 20 }
            // While it is there, a smoke for cover, with money to spare.
            if me.smokes == 0 && me.money >= 1200 { g.buy(RoyaleShopItem.smoke.rawValue, for: me) }
            mind.shopT = 0
            note("buy", dt)
            return (nil, nil, true)
        }
        note("to-station", dt)
        let st = trip.station
        return (st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * 1.6, nil, false)
    }
}
