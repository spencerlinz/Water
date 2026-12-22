import Foundation
import simd

/// How well a bot aims at each difficulty. Hard's numbers are the yardstick, tuned against `--duel-report`.
struct BotAim: Equatable {
    /// Seconds before the first shot at someone newly seen: `reaction`, up to `reactionSpread` more, and a little per metre.
    var reaction: Float
    var reactionSpread: Float
    var reactionPerMetre: Float
    /// The same when shot by someone it hadn't noticed.
    var whenShot: ClosedRange<Float>
    var sightingError: Float
    /// Aim error in radians, which matters at range: it's tiny on someone a few metres away.
    var drift: Float
    /// Aim error in metres at the target, which is what makes a bot miss up close.
    var missAtTarget: Float
    /// How much of the gun's climb it pulls down: the bullets go to 1.6 times the recoil.
    var recoilControl: Float
    var turnRate: Float
    /// Aims for the head one stretch in this many; never at 0.
    var headshotEvery: Int
    /// Fraction of full speed it sidesteps at while firing. Faster is less accurate, as it is for a player.
    var moveWhileFiring: Float
    var closeBurst: ClosedRange<Float>
    var closePause: ClosedRange<Float>

    static let easy = BotAim(reaction: 0.45, reactionSpread: 0.25, reactionPerMetre: 0.002, whenShot: 0.35...0.6,
                             sightingError: 0.17, drift: 0.048, missAtTarget: 0.6, recoilControl: 0.6, turnRate: 7,
                             headshotEvery: 0, moveWhileFiring: 0.8, closeBurst: 0.3...0.55, closePause: 0.15...0.3)
    static let normal = BotAim(reaction: 0.30, reactionSpread: 0.15, reactionPerMetre: 0.0015, whenShot: 0.18...0.32,
                               sightingError: 0.122, drift: 0.0288, missAtTarget: 0.36, recoilControl: 1.0, turnRate: 11,
                               headshotEvery: 12, moveWhileFiring: 0.6, closeBurst: 0.45...0.8, closePause: 0.1...0.22)
    static let hard = BotAim(reaction: 0.135, reactionSpread: 0.115, reactionPerMetre: 0.00115, whenShot: 0.069...0.173,
                             sightingError: 0.08, drift: 0.012, missAtTarget: 0, recoilControl: 1.5, turnRate: 18,
                             headshotEvery: 4, moveWhileFiring: 0.45, closeBurst: 0.6...1.2, closePause: 0.05...0.15)

    static func forSkill(_ skill: Float) -> BotAim {
        if skill >= BotDifficulty.hard.skill { return hard }
        return skill >= BotDifficulty.normal.skill ? normal : easy
    }

    /// A bot's aim at its aim skill (`BotSkills.aim`, 1 to 3).
    static func forLevel(_ level: Int) -> BotAim { level >= 3 ? hard : level == 2 ? normal : easy }
}

/// Per-soldier AI. It produces a UserCmd, so bots obey exactly the same movement and weapon rules
/// as the human player.
final class BotBrain {
    unowned let me: Soldier

    var lane = 1
    var holdSpot: GameMap.HoldSpot?
    var holdSite = 0

    var path: [float3] = []
    var pathIndex = 0
    var goal: float3?
    var repathT: Float = 0
    var searchWait: Float = 0

    /// This bot's place in the line: within its lane for attackers, at its site for defenders.
    var queueIndex = 0
    var teamIndex = 0
    var teamSize = 1
    /// Seconds into the round before it sets off.
    var departDelay: Float = 0
    var aim: BotAim { BotAim.forLevel(me.botSkills.aim) }
    /// Its other two skills (`BotSkills`), 1 to 3: how it moves, and how it plays.
    var movement: Int { me.botSkills.movement }
    var strategy: Int { me.botSkills.strategy }
    /// Shot just now, a quick mover hops out of the line of fire (once).
    private var dodge = false

    var target: Soldier?
    var reaction: Float = 0
    var lastSeenPos: float3?
    var lastSeenAge: Float = 0
    private var visionT = randf(0, 0.1)
    var hasLOS = false

    var aimYaw: Float = 0
    var aimPitch: Float = 0
    var aimErr = float2.zero
    var aimErrT: Float = 0
    private var yawVel: Float = 0
    private var pitchVel: Float = 0

    private var strafe: Float = 0
    private var strafeT: Float = 0
    private var grenadeT = randf(1, 5)
    /// Until it thinks of a smoke again (`BotSmoke.swift`).
    var smokeT: Float = 0
    /// In the suit: until the next rocket from the pistol, and the next grapple.
    var suitRocketT: Float = 0
    var suitGrappleT: Float = 0
    private var burstT: Float = 0
    /// In the suit, until the next cut with the katana.
    private var katanaT: Float = 0
    private var burstOn = true
    /// Seconds the rocket launcher's sights have been held on a mech without a lock (`BotLaunchers.swift`).
    var launcherAim: Float = 0
    /// The underbarrel launcher (`Attachments.swift`): how long it has been lifting the gun to lob one, and how long
    /// until it would try again at someone on foot.
    var underbarrelLob: Float = 0
    var underbarrelWait: Float = 0
    /// Low in a fight, or healing in sight of someone: where it is getting out of their sight, and until it looks again
    /// (`BotCare.swift`).
    var coverSpot: float3?
    var coverT: Float = 0

    var stuckT: Float = 0
    private var stuckCheck = float3.zero
    var unstickT: Float = 0
    var unstickDir = float2.zero

    private var waypointStage = 0
    private var lookAround: Float = 0
    var heardPos: float3?
    var heardAge: Float = 99
    private var wantsScope = false
    private var previousSlotRequest: Int?
    private var settleTimer: Float = 0
    private var wanderOffset = float3.zero

    /// Royale-only plans (BotRoyale.swift), and piloting a mech (BotMech.swift).
    var royaleMind = RoyaleMind()
    var mechMind = MechMind()

    init(soldier: Soldier) {
        me = soldier
    }

    func reset() {
        path = []
        pathIndex = 0
        goal = nil
        searchWait = 0
        target = nil
        reaction = 0
        lastSeenPos = nil
        lastSeenAge = 0
        aimYaw = me.yaw
        aimPitch = 0
        yawVel = 0
        pitchVel = 0
        waypointStage = 0
        heardPos = nil
        heardAge = 99
        stuckT = 0
        unstickT = 0
        stuckCheck = me.pos
        settleTimer = 0
        areaGoal = nil
        wanderOffset = float3(randf(-2.5, 2.5), 0, randf(-2.5, 2.5))
        royaleMind = RoyaleMind()
        mechMind = MechMind()
        launcherAim = 0
        coverSpot = nil
        coverT = 0
    }

    func notifyHit(by s: Soldier) {
        // Getting shot draws attention immediately, but still takes a moment to react.
        if target == nil || target?.alive == false {
            target = s
            let delay = aim.whenShot
            reaction = randf(delay.lowerBound, delay.upperBound)
        }
        heardPos = s.pos
        heardAge = 0
        royaleMind.hurt = 3
        if movement >= 3 && me.onGround { dodge = true }
    }

    // MARK: think

    func think(game: Game, dt: Float) -> UserCmd {
        var cmd = UserCmd(yaw: aimYaw, pitch: aimPitch)
        guard me.alive else { return cmd }
        // Nobody fights on behind the cards shown between rounds.
        if game.phase == .ended && (game.matchOver || game.highlightAge != nil) {
            cmd.yaw = me.yaw
            cmd.pitch = me.pitch
            return cmd
        }

        perceive(game, dt: dt)
        if game.mode == .royale && me.kit.downed { return downedThink(game, dt: dt) }
        if game.mode == .royale, let m = game.mech(piloting: me) { return mechThink(game, m, dt: dt) }
        var engaged = target != nil && hasLOS
        // Royale: someone seen too far off for the gun in hand is watched, not fought, unless they're shooting at this
        // bot and it has a gun that can answer.
        if game.mode == .royale && engaged, let t = target {
            let d = length(t.pos - me.pos)
            let range = royaleFightRange()
            if d > range && !(royaleMind.hurt > 0 && me.primary != nil && d < range * 1.6) { engaged = false }
            // In the water nobody hits anything: get out first.
            if me.motion.state == .swim { engaged = false }
        }
        // With only the knife, someone further off than a short dash isn't worth running at across open ground, unless
        // they have only a knife too.
        if engaged, me.knifeInHand, let t = target, length(t.pos - me.pos) > Knife.botRushRange, !t.knifeOnly { engaged = false }

        var moveGoal: float3? = nil
        var lookPoint: float3? = nil
        var shouldStop = false

        if game.mode == .royale {
            if let sky = royaleSkydive(game, dt: dt) { return sky }
            (moveGoal, lookPoint, shouldStop) = royaleObjective(game, cmd: &cmd, engaged: engaged, dt: dt)
            // A flat anti-mech suit is dead weight, half speed and no guns (`Suit.swift`): with the ring or a hex's move
            // to outrun, it steps out of it and runs on its own feet.
            if me.kit.suit && me.suitGuns.battery <= 0 && royaleMind.ringUrgent && me.onGround { cmd.drop = true }
        } else if game.phase != .freeze {
            (moveGoal, lookPoint, shouldStop) = objective(game, cmd: &cmd, engaged: engaged, dt: dt)
        }
        // Caught with only a sidearm, or only the knife: a gun lying nearby is worth the walk.
        if game.phase != .freeze, game.mode == .charge, !me.hasPrimary, !engaged, !me.hasBomb,
           let gun = game.nearestLongGun(to: me.pos, within: 14, orHandgun: me.knifeOnly) {
            moveGoal = gun.pos
            shouldStop = false
        }
        // A human squadmate's "Going here", and loot worth their calling out (`BotComms.swift`).
        if let goal = commsThink(game, engaged: engaged, dt: dt) {
            moveGoal = goal
            lookPoint = nil
            shouldStop = false
        }
        if let t = target, !hasLOS, let last = lastSeenPos, lastSeenAge < 3.5 {
            // Lost sight: keep the angle covered and push the last known spot a little.
            lookPoint = last + float3(0, 1.4, 0)
            if game.mode == .royale || me.team == .defenders || game.phase == .live || lastSeenAge > 1 {
                if t.alive && lastSeenAge < 2.5 { moveGoal = last }
            }
        } else if !engaged, heardAge < 2.5, let h = heardPos, game.mode != .royale || lookPoint == nil {
            lookPoint = h + float3(0, 1.4, 0)
        }

        var desiredMove = float2.zero
        // Low on health in a fight, with something to heal it: off out of their sight rather than trade shots, to heal
        // there (`BotCare.swift`).
        if engaged, let spot = fightCover(game, dt: dt) {
            royaleMind.mode = "cover"
            desiredMove = followPath(to: spot, game: game, dt: dt)
            if length_squared(desiredMove) > 0.01 {
                let dir = normalize(float3(desiredMove.x, 0, desiredMove.y))
                turn(toYaw: atan2(-dir.x, -dir.z), toPitch: 0, dt: dt, rate: 9)
            }
            if me.scoped { cmd.scopeToggle = true }
            cmd.sprint = true
        } else if engaged {
            combat(game, cmd: &cmd, dt: dt, desiredMove: &desiredMove)
            // The dead close in: back off while shooting (`BotZombies.swift`).
            if let z = game.royale?.zombies { zombieKite(game, z, desiredMove: &desiredMove) }
            // In a royale match the ring outranks the fight: run for safety and shoot on the way.
            if game.mode == .royale && royaleMind.ringUrgent, let g = moveGoal {
                desiredMove = followPath(to: g, game: game, dt: dt)
            }
            // Attackers can't win a long-range standoff on the clock: keep closing while shooting.
            if me.team == .attackers && game.mode != .royale, let t = target, length(t.pos - me.pos) > 26, let g = moveGoal, !shouldStop {
                desiredMove = followPath(to: g, game: game, dt: dt)
            }
        } else {
            me.scoped = me.scoped && lastSeenAge < 2
            if let g = moveGoal, !shouldStop {
                desiredMove = followPath(to: g, game: game, dt: dt)
                // Far to go and nobody in sight: run flat out (a newb only on a long way, a quick mover sooner).
                cmd.sprint = length(float2(g.x - me.pos.x, g.z - me.pos.z)) > BotBrain.sprintFrom[movement - 1]
            }
            if let l = lookPoint {
                lookAt(l, dt: dt, rate: 7)
            } else if length_squared(desiredMove) > 0.01 {
                // Look where we're walking, with a little head movement.
                let dir = normalize(float3(desiredMove.x, 0, desiredMove.y))
                let y = atan2(-dir.x, -dir.z) + sin(game.time * 0.9 + Float(me.id)) * 0.25
                turn(toYaw: y, toPitch: 0, dt: dt, rate: 6)
            } else {
                let y = aimYaw + sin(game.time * 0.5 + Float(me.id) * 1.7) * dt * 0.7
                turn(toYaw: y, toPitch: 0, dt: dt, rate: 3)
            }
            // Top up the magazine in quiet moments; the launcher loaded and put away (`BotLaunchers.swift`), or the
            // sidearm put away for the main gun. Not in the middle of a heal, or starting one: either would stop it.
            // (Not with the charge in hand or on its way there: it is being planted.)
            if me.kit.using == nil && cmd.heal == nil && cmd.selectSlot == nil && !me.chargeInHand {
                if me.mag[me.slot] < me.magazineSize / 2 && me.reserve[me.slot] > 0 { cmd.reload = true }
                if !launcherQuiet(game, cmd: &cmd), me.slot == 1 && me.primary != nil && me.mag[0] + me.reserve[0] > 0 { cmd.selectSlot = 0 }
            }
        }

        // A smoke to cover a revive or a way out (`BotSmoke.swift`).
        smokeCover(game, cmd: &cmd, engaged: engaged, dt: dt)
        // Nothing matters more than getting away from a grenade it can see, or out from under a building coming down.
        if let away = grenadeEscape(game) { desiredMove = away } else if let away = collapseEscape(game) { desiredMove = away }

        // Whatever else it's doing, a bot doesn't stand on a teammate.
        let apart = stepApart(game)
        if length_squared(apart) > 0 {
            desiredMove = normalize(desiredMove + apart * 1.5) * Swift.max(length(desiredMove), 0.6)
        }

        // Convert the desired world-space velocity direction into forward/strafe input.
        if unstickT > 0 {
            unstickT -= dt
            desiredMove = unstickDir
            if unstickT > 0.4 { cmd.jump = true }
        } else if dodge {
            dodge = false
            cmd.jump = true
            checkStuck(desiredMove: desiredMove, game: game, dt: dt)
        } else if game.mode == .royale && royaleMind.hop {
            royaleMind.hop = false
            cmd.jump = true
            checkStuck(desiredMove: desiredMove, game: game, dt: dt)
        } else {
            checkStuck(desiredMove: desiredMove, game: game, dt: dt)
        }
        if length_squared(desiredMove) > 1e-4 {
            let f = float3(-sin(aimYaw), 0, -cos(aimYaw))
            let r = float3(cos(aimYaw), 0, -sin(aimYaw))
            let d = float3(desiredMove.x, 0, desiredMove.y)
            cmd.forward = dot(d, f)
            cmd.strafe = dot(d, r)
        }
        cmd.yaw = aimYaw
        cmd.pitch = aimPitch
        return cmd
    }

    // MARK: perception

    private func perceive(_ game: Game, dt: Float) {
        heardAge += dt
        if target == nil || !hasLOS { lastSeenAge += dt }
        visionT -= dt
        if let t = target, !t.alive {
            target = nil
            hasLOS = false
            lastSeenPos = nil
        }
        // Hearing
        for n in game.noiseEvents where n.age < 0.1 && (game.mode == .royale ? !game.soldiers.contains { $0.squad == me.squad && length($0.pos - n.pos) < 2.5 } : n.team != me.team) {
            // A newb doesn't turn for what it hears; a sharp one hears further off.
            let d = length(n.pos - me.pos)
            // Behind a hex wall it is no business of this one's.
            if let r = game.royale, r.hexes != nil, !r.within(me.kit.hex, n.pos) { continue }
            if d < BotBrain.hearing[strategy - 1] && heardAge > 0.4 {
                heardPos = n.pos
                heardAge = 0
            }
        }
        if reaction > 0 && hasLOS { reaction -= dt }
        guard visionT <= 0 else { return }
        visionT = 0.09

        let eye = me.eye
        let fwd = viewForward(yaw: aimYaw, pitch: 0)
        var best: Soldier?
        var bestScore = Float.greatestFiniteMagnitude
        // Blinded by a flashbang, it sees nobody until the worst of it has passed.
        // From a mech's cockpit, high over the street, further.
        // At night in zombie mode, not so far.
        let sightRange: Float = game.mode == .royale ? (me.mechID != nil ? 220 : game.royale?.zombies != nil ? 85 : 150) : 52
        // In the void (a RAIJIN's, `MechRaijin.swift`), it sees no one.
        let inVoid = me.mechID.flatMap(game.mech)?.inRift == true
        for e in game.soldiers where e.alive && game.isEnemy(e, me) && !e.kit.aboard && me.blind < 0.6 && !inVoid {
            // In a cloaked PHASM (`MechPhasm.swift`), or gone into a rift or the void: not there to be seen.
            if let id = e.mechID, let em = game.mech(id), em.cloaked || em.inRift { continue }
            let to = e.chest - eye
            let dist = length(to)
            if dist > sightRange { continue }
            let facing = dot(to / dist, fwd)
            let isCurrent = e === target
            // Fairly wide vision cone; awareness beyond it only at very short range. From a cockpit, with its screens,
            // nearly all the way round.
            // In the suit, a mech is what it's for, and one fifteen metres tall is seen wherever it is.
            let mechForSuit = me.kit.suit && e.mechID != nil
            // With a launcher that has something to fire, so is a mech in its reach rather than someone else further off.
            let mechForLauncher = !me.kit.suit && e.mechID != nil && game.mode == .royale && launcherReach.map { dist < $0 } == true
            if !isCurrent && facing < (me.mechID != nil ? -0.6 : 0.28) && dist > 3.5 && !mechForSuit && !mechForLauncher { continue }
            // Someone in a mech is seen by its hull as much as by their place up in its cockpit, which an awning or a
            // roof's edge can hide while the rest of a machine fifteen metres tall stands in plain view.
            let hull = e.mechID.flatMap { game.mech($0) }.map { BotBrain.hullPoint($0, game) }
            if world(game).canSee(eye, e.headCenter) || world(game).canSee(eye, e.chest) || hull.map({ world(game).canSee(eye, $0) }) == true {
                // Someone still on their feet is the danger; a downed enemy is finished off when nobody else is about.
                // A newb keeps to whoever it first went for; a sharp one goes for whoever is weakest.
                var score = dist - (isCurrent ? (strategy == 1 ? 30 : 12) : 0) - facing * 6 + (e.kit.downed ? 40 : 0) - (mechForSuit ? 120 : 0) - (mechForLauncher ? 40 : 0)
                if strategy >= 3 { score -= (100 - Swift.min(e.health, 100)) * 0.12 }
                if score < bestScore {
                    bestScore = score
                    best = e
                }
            }
        }
        if let b = best {
            if b !== target || !hasLOS {
                // Fresh sighting: reaction time scales with skill and distance.
                let aim = self.aim
                let dist = length(b.pos - me.pos)
                reaction = aim.reaction + randf(0, aim.reactionSpread) + dist * aim.reactionPerMetre
                // Surprised from the side takes longer to turn too.
                aimErr = float2(randf(-1, 1), randf(-0.5, 0.5)) * aim.sightingError
                // And it tells its side (`Comms.swift`).
                game.botSpotted(me, b)
            }
            target = b
            hasLOS = true
            lastSeenPos = b.pos
            lastSeenAge = 0
        } else {
            hasLOS = false
            if lastSeenAge > BotBrain.memory[strategy - 1] { target = nil }
        }
    }

    private func world(_ g: Game) -> World { g.world }

    /// By strategy skill (1 to 3): how far off it turns for a shot or a step it hears (a newb not at all), and how
    /// long it keeps after someone it lost sight of.
    static let hearing: [Float] = [0, 35, 55]
    static let memory: [Float] = [2, 5, 8]
    /// By movement skill: how far it has to go before it runs.
    static let sprintFrom: [Float] = [25, 10, 6]

    /// The middle of a mech's hull: where a bot looks for it and aims at it.
    static func hullPoint(_ m: Mech, _ g: Game) -> float3 {
        // PHASM down low (crouched, crawling, on a wall): the middle of its body where it is posed, not where its hull
        // would be standing (the shots went over its back).
        if m.isPhasm && (m.phasm.low > 0.05 || m.phasm.attached) {
            let p = g.pose(of: m)
            return (p.pelvis.translation + p.torso.transformPoint(Mech.phasmNeck * Mech.size)) * 0.5
        }
        return m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist + 0.6 * Mech.size, 0)
    }

    // MARK: objective logic

    private var areaGoal: Int?
    private var areaGoalT: Float = 0

    /// Territory: get to the area the team needs this bot in, find a place of its own there and watch the way the
    /// enemy comes from.
    private func territoryObjective(_ g: Game, dt: Float) -> (float3?, float3?, Bool) {
        areaGoalT -= dt
        if areaGoalT <= 0 || areaGoal == nil {
            areaGoal = g.areaGoal(for: me)
            areaGoalT = randf(2.5, 5)
        }
        guard let area = areaGoal, g.areaPlaces.indices.contains(area) else { return (nil, nil, true) }
        let places = g.areaPlaces[area]
        let centre = g.map.areas[area].box.center
        let dest = places.isEmpty ? float3(centre.x, 0, centre.z) : places[(teamIndex * 7 + me.id) % places.count]
        let close = length(float2(me.pos.x - dest.x, me.pos.z - dest.z)) < 1.3
        var look: float3?
        if close, let front = g.nextArea(for: me.team) ?? g.spawnArea(for: me.team.other) {
            let c = g.map.areas[front].box.center
            look = front == area ? me.eye + viewForward(yaw: aimYaw + sin(g.time * 0.4 + Float(me.id)) * 1.2, pitch: 0) * 8 : float3(c.x, 1.4, c.z)
        }
        return (dest, look, close)
    }

    private func objective(_ g: Game, cmd: inout UserCmd, engaged: Bool, dt: Float) -> (float3?, float3?, Bool) {
        if g.mode == .territory { return territoryObjective(g, dt: dt) }
        if !g.bombPlanted && Game.roundTime - g.timeLeft < departDelay { return (nil, nil, true) }
        if me.team == .attackers {
            if g.bombPlanted {
                // Guard the charge from a spread-out ring.
                let hold = g.sharedPlace(g.placesAroundBomb(), index: teamIndex, of: teamSize) ?? g.bombPos + wanderOffset * 1.8
                let close = length(me.pos - hold) < 1.5
                return (hold, close ? g.bombPos + float3(wanderOffset.x * -4, 1.4, wanderOffset.z * -4) : nil, close)
            }
            if g.bombDropped {
                if let carrierCandidate = nearestToDropped(g), carrierCandidate === me {
                    return (g.bombPos, nil, false)
                }
                // The rest of the team with them, spread out round it, looking outward.
                if g.chargeCalled {
                    let place = g.sharedPlace(g.placesAroundBomb(), index: teamIndex, of: teamSize) ?? g.bombPos + wanderOffset * 1.8
                    let close = length(float2(me.pos.x - place.x, me.pos.z - place.z)) < 1.5
                    let out = float3(place.x - g.bombPos.x, 0, place.z - g.bombPos.z)
                    return (place, close && length(out) > 0.5 ? me.eye + normalize(out) * 8 : nil, close)
                }
            }
            let siteBox = g.attackSiteIndex == 0 ? g.map.siteA : g.map.siteB
            let plantPoint = float3(siteBox.center.x, 0, siteBox.center.z)
            // Early round: walk a lane before heading for the site.
            let laneWay = g.map.lanes.isEmpty ? [] : g.map.lanes[lane % g.map.lanes.count]
            if !g.chargeCalled && waypointStage < laneWay.count {
                let w = laneWay[waypointStage]
                if length(float2(me.pos.x - w.x, me.pos.z - w.z)) < 4 {
                    waypointStage += 1
                }
                // Each bot aims a little to one side, or the whole lane walks the same line.
                return (w + wanderOffset, nil, false)
            }
            // Hold at the end of the lane until the team commits, unless a teammate is already fighting.
            if !g.chargeCalled && Game.roundTime - g.timeLeft < g.attackPushTime && lastSeenAge > 4 {
                let places = g.laneEndPlaces.indices.contains(lane) ? g.laneEndPlaces[lane] : []
                guard !places.isEmpty else { return (nil, nil, true) }
                let place = places[queueIndex % places.count]
                return (place, nil, length(float2(me.pos.x - place.x, me.pos.z - place.z)) < 1.2)
            }
            if me.hasBomb {
                if g.map.isInSite(me.pos) == (g.attackSiteIndex == 0 ? 0 : 1) && !engaged {
                    // Far enough in: stop, take the charge in hand and plant it (`ChargeInHand.swift`).
                    if me.chargeInHand { cmd.use = true } else { cmd.selectSlot = 7 }
                    return (nil, me.eye + viewForward(yaw: aimYaw, pitch: 0) * 8, true)
                }
                return (plantPoint, nil, false)
            }
            let sitePlaces = g.sitePlaces.indices.contains(g.attackSiteIndex) ? g.sitePlaces[g.attackSiteIndex] : []
            let dest = g.sharedPlace(sitePlaces, index: teamIndex, of: teamSize) ?? plantPoint + wanderOffset * 2
            let close = length(float2(me.pos.x - dest.x, me.pos.z - dest.z)) < 1.5
            return (dest, nil, close)
        }

        // Defenders
        if g.bombPlanted {
            let nearest = g.soldiers.filter { $0.team == .defenders && $0.alive }
                .min { length($0.pos - g.bombPos) < length($1.pos - g.bombPos) }
            let dist = length(me.pos - g.bombPos)
            if nearest === me || dist < 2.2 {
                if dist < 1.3 && !engaged {
                    cmd.use = true
                    return (nil, g.bombPos, true)
                }
                return (g.bombPos, nil, false)
            }
            // Everyone else closes in from their own direction instead of stopping in a bunch at the first spot in range.
            let retake = g.sharedPlace(g.placesAroundBomb(), index: teamIndex, of: teamSize) ?? g.bombPos + wanderOffset * 2
            return (retake, nil, length(float2(me.pos.x - retake.x, me.pos.z - retake.z)) < 1.5)
        }
        if let h = holdSpot {
            let close = length(float2(me.pos.x - h.position.x, me.pos.z - h.position.z)) < 1.2
            return (h.position, close ? h.look : nil, close)
        }
        return (nil, nil, true)
    }

    private func nearestToDropped(_ g: Game) -> Soldier? {
        g.soldiers.filter { $0.team == .attackers && $0.alive && (!$0.isPlayer || g.playerAutopilot) }
            .min { length($0.pos - g.bombPos) < length($1.pos - g.bombPos) }
    }

    // MARK: combat

    private func combat(_ g: Game, cmd: inout UserCmd, dt: Float, desiredMove: inout float2) {
        guard let t = target else { return }
        // A fight with the charge in hand: the gun out again first.
        if me.chargeInHand {
            cmd.selectSlot = me.hasPrimary ? 0 : me.hasSidearm ? 1 : 4
            return
        }
        // Only the knife: run at them and cut (`Knife.swift`).
        if me.knifeInHand {
            knifeRush(g, t, cmd: &cmd, desiredMove: &desiredMove, dt: dt)
            return
        }
        let dist = length(t.pos - me.pos)
        let w = me.weapon
        let skillAim = aim

        // In the suit at a mech, the pair, for its rocket pistol; at people, whatever gun they would use out of it.
        let pairWanted = me.kit.suit && t.mechID != nil
        if pairWanted && me.slot != 1 && !me.katanaOut && me.grenadeInHand == 0 { cmd.selectSlot = 1 }
        if !pairWanted && me.slot == 1 && me.primary != nil && me.mag[0] > 0 && dist > 4 && me.reloadT <= 0 && !me.katanaOut {
            cmd.selectSlot = 0
        }
        if me.mag[me.slot] == 0 && me.reserve[me.slot] == 0 && me.slot == 0 { cmd.selectSlot = 1 }

        // Now and then, a grenade at someone it can see from a safe distance.
        // A newb never throws one; a sharp one more often.
        grenadeT -= dt
        if strategy >= 2 && grenadeT <= 0 && (me.grenades > 0 || me.flashbangs > 0) && me.throwT <= 0 && me.reloadT <= 0 && dist > 9 && dist < 22 {
            grenadeT = strategy >= 3 ? randf(2, 4.5) : randf(3, 7)
            let landing = t.pos + float3(randf(-1.5, 1.5), 0, randf(-1.5, 1.5))
            if Int.random(in: 0..<(strategy >= 3 ? 2 : 3), using: &simRandom) == 0 && g.canLob(me, at: landing) {
                me.grenadeTarget = landing
                cmd.grenade = true
            }
        }

        // Aim drift shrinks while tracking; on hard skill it almost disappears.
        aimErrT -= dt
        if aimErrT <= 0 {
            aimErrT = randf(0.08, 0.25)
            var amt = Swift.max(skillAim.drift * Swift.min(1 + dist / 25, 2), skillAim.missAtTarget / Swift.max(dist, 1.5))
            // Royale fights run long: at range a bot plants its feet and takes its time, so its aim settles.
            if g.mode == .royale && dist > 25 { amt = Swift.max(skillAim.drift * 0.4, skillAim.missAtTarget / dist) }
            aimErr = aimErr * 0.5 + float2(randf(-amt, amt), randf(-amt, amt) * 0.6)
        }

        // Someone in a mech is out of reach inside it: the mech's hull is what to hit.
        let theirMech = t.mechID.flatMap { g.mech($0) }
        // With a launcher that has something to fire and the mech in its reach, that rather than the gun
        // (`BotLaunchers.swift`); with the launcher in hand and it not the thing for this, back to the gun.
        if let m = theirMech, launcherFight(g, t, m, cmd: &cmd, dt: dt, desiredMove: &desiredMove) { return }
        // A frag lobbed from the gun's underbarrel launcher, at a mech or now and then at someone further off.
        if underbarrelFight(g, t, theirMech, dt: dt, cmd: &cmd) { return }
        if me.slot == 2 && !me.kit.suit && me.grenadeInHand == 0 && me.has(slot: gunToGoBackTo) { cmd.selectSlot = gunToGoBackTo }

        // Aim for the upper chest; better bots favour the head sometimes.
        let head = skillAim.headshotEvery > 0 && (me.id + Int(g.time * 0.5)) % skillAim.headshotEvery == 0
        let aimPoint = theirMech.map { BotBrain.hullPoint($0, g) } ?? (head ? t.headCenter : t.chest)
        // A bullet takes time to get there and drops past its zero (`Bullets.swift`): a moving target is led, a far one
        // held over, the better bots nearer right.
        var aimAt = aimPoint
        let speed = w.muzzleVelocity
        if theirMech == nil && speed > 0 {
            let far = length(aimPoint - me.eye)
            let lead = simd_clamp(0.7 + 0.2 * skillAim.recoilControl, 0, 1)
            aimAt += float3(t.vel.x, 0, t.vel.z) * (far / speed) * lead
            aimAt.y += Game.bulletDrop(over: far, speed: speed)
        }
        // In the suit, from where its view is.
        let to = aimAt - (me.kit.suit ? g.suitPivot(me) : me.eye)
        let d = length(to)
        let wantYaw = atan2(-to.x, -to.z) + aimErr.x
        // The control is reckoned for the hip, where the bullets go 1.6 times the recoil; down the sights they go 1 times it.
        let control = skillAim.recoilControl * Game.recoilFollow(adsT: me.adsT) / 1.6
        let wantPitch = asin(to.y / d) + aimErr.y - me.recoil.y * control
        let turnRate = skillAim.turnRate
        turn(toYaw: wantYaw, toPitch: wantPitch, dt: dt, rate: turnRate)

        // The marksman scopes in for anything past arm's length; other guns come up to the eye for a fight at range,
        // and go back to the hip when it's close.
        // A 6x scope is no help up close: the FAL wearing one comes up to the eye only for a fight further off.
        let aimRange: Float = w.hasScope ? 6 : me.sight.isScope ? 24 : w.isHandgun ? 14 : 18
        let wantAim = reaction < 0.15 && dist > aimRange && me.grenadeInHand == 0
        // The suit's pair has no sights (that key fires the rocket pistol: see below).
        if !me.suitHeld && !pairWanted && wantAim != me.scoped && (wantAim || dist < aimRange * 0.6) { wantsScope = wantAim; cmd.scopeToggle = true }

        // Fire control: wait for reaction, be on target, keep bursts controlled at range.
        let yawDelta = abs(wrapAngle(wantYaw - aimYaw))
        let pitchDelta = abs(wantPitch - aimPitch)
        // A mech's hull is many metres across: anywhere on it will do.
        let tolerance = g.mode == .royale ? Swift.max(0.01, (theirMech != nil ? 3 : 0.6) / Swift.max(d, 1)) : Swift.max(0.03, 0.75 / Swift.max(d, 1))
        if reaction <= 0 && yawDelta < tolerance && pitchDelta < tolerance {
            burstT -= dt
            if burstT <= 0 {
                burstOn.toggle()
                if burstOn {
                    burstT = dist < 12 ? randf(skillAim.closeBurst.lowerBound, skillAim.closeBurst.upperBound) : randf(0.2, 0.45)
                    // Royale, at range: short bursts, so the gun stays on target.
                    if g.mode == .royale && dist > 25 { burstT = randf(0.1, 0.22) }
                } else {
                    burstT = dist < 12 ? randf(skillAim.closePause.lowerBound, skillAim.closePause.upperBound) : randf(0.2, 0.4)
                    if g.mode == .royale && dist > 25 { burstT = randf(0.3, 0.55) }
                }
            }
            var suitBusy = false
            if me.kit.suit {
                // Close in, the katana: drawn within reach of someone or a mech's legs, a cut every so often (the
                // combo runs on), and put away again once they are out of reach (`Katana.swift`).
                // (To a mech, how far its hull is, not its pilot's own place.)
                let reach = theirMech.map { length(float2($0.pos.x - me.pos.x, $0.pos.z - me.pos.z)) } ?? dist
                let close = reach < (theirMech != nil ? 7 : 4.5)
                katanaT -= dt
                if close != me.katana.drawn && me.katana.strike == nil && me.katana.drawT <= 0 && (close || reach > 9) {
                    cmd.katana = true
                }
                if me.katana.drawn {
                    cmd.fire = close && katanaT <= 0
                    if cmd.fire { katanaT = randf(0.3, 0.55) }
                    suitBusy = true
                } else if t.mechID != nil {
                    // At a mech, the rocket pistol, a rocket a press.
                    suitBusy = true
                    cmd.fire = false
                    suitRocketT -= dt
                    if me.suitPair && suitRocketT <= 0 && dist < Suit.rocketRange {
                        suitRocketT = randf(0.45, 0.7)
                        cmd.scopeToggle = true
                    }
                    // And now and then the grapple, straight onto its hull.
                    suitGrappleT -= dt
                    if suitGrappleT <= 0 && dist > 14 && dist < Suit.grappleRange - 3 && me.motion.grappleCool <= 0 && me.motion.hook == .none {
                        suitGrappleT = randf(5, 9)
                        cmd.grapple = true
                    }
                }
            }
            if suitBusy {
                // (The suit's own way, above.)
            } else if !w.automatic {
                cmd.fire = burstOn && me.cooldown <= 0 && !me.triggerHeld
                // The FAL at range: a shot, then wait for the muzzle to settle, rather than spraying its heat wide.
                if w.kind == .fal && dist > 18 && me.heat > 0.006 { cmd.fire = false }
                // The .50's rounds are few and never more: past arm's length, only through the scope once it is up.
                if w.kind == .fifty && dist > 8 && !(me.scoped && me.adsT >= 1) { cmd.fire = false }
            } else {
                cmd.fire = burstOn
            }
            cmd.firePressed = cmd.fire
        }

        // Footwork: stutter-strafe at close range, plant feet for long shots.
        // A newb stands and shoots; a quick mover never stands still, and changes way more often.
        strafeT -= dt
        if strafeT <= 0 {
            switch movement {
            case 1:
                strafeT = 1
                strafe = 0
            case 2:
                strafeT = randf(0.25, 0.7)
                strafe = [-1, 0, 1].randomElement(using: &simRandom)! as Float
            default:
                strafeT = randf(0.14, 0.42)
                strafe = strafe > 0 ? -1 : 1
            }
        }
        let right = float2(cos(aimYaw), -sin(aimYaw))
        let boltGun = w.kind == .marksman || w.kind == .fifty
        if boltGun || dist > 28 {
            if me.health < 40 && Int(g.time) % 3 == 0 { desiredMove = right * strafe * 0.8 }
            if dist > 28 && !boltGun { cmd.crouch = Int(g.time * 0.7 + Float(me.id)) % 2 == 0 }
        } else {
            desiredMove = right * strafe * (burstOn ? skillAim.moveWhileFiring : 1)
        }
        // Royale: no spraying at what a gun can't hit. Out of its range, close in instead.
        if g.mode == .royale {
            // Nor from the air, where the spread is wide.
            if !me.onGround {
                cmd.fire = false
                cmd.firePressed = false
            }
            let range: Float
            switch pairWanted ? WeaponKind.marksman : w.kind {
            case .marksman: range = 160
            case .fifty: range = 220
            case .fal: range = me.sight.isScope ? 140 : 110
            case .rifle, .carbine, .machineGun: range = 75
            case .smg: range = 38
            case .pistolShotgun: range = 16
            case .pumpShotgun, .autoShotgun: range = 24
            default: range = 30
            }
            if dist > range {
                cmd.fire = false
                cmd.firePressed = false
                cmd.crouch = false
                desiredMove = followPath(to: t.pos, game: g, dt: dt)
            }
        }
        // A shotgun's pellets do next to nothing past a few tens of metres: held until they are closer.
        if g.mode != .royale && w.kind.isShotgun && dist > 32 {
            cmd.fire = false
            cmd.firePressed = false
        }
        // Up close, the knife, when it is the better choice (`Knife.swift`).
        _ = knifeChoice(g, t, cmd: &cmd, desiredMove: &desiredMove)
    }

    /// Which way to run from the nearest grenade close enough to matter, once it has had a moment to notice it.
    private func grenadeEscape(_ game: Game) -> float2? {
        for g in game.thrownGrenades where g.kind != .smoke && g.fuse < Game.grenadeFuse - 0.4 {
            let from = me.pos - g.pos
            let flat = float2(from.x, from.z)
            let d = length(flat)
            guard d < 7, game.world.lineOfSight(g.pos + float3(0, 0.15, 0), me.chest) else { continue }
            return d > 0.01 ? flat / d : float2(1, 0)
        }
        return nil
    }

    /// Which way to run from under parts of a building that groan, about to come down (`GameCollapse.swift`): out
    /// from under them the shortest way, and clear of a wall going over. Once it has had a moment to hear it.
    private func collapseEscape(_ game: Game) -> float2? {
        let p = me.pos
        for g in game.collapse.groans where g.t < Game.groanTime - 0.15 {
            let z = g.zone
            let m: Float = 1.5
            guard p.x > z.min.x - m, p.x < z.max.x + m, p.z > z.min.z - m, p.z < z.max.z + m, p.y > z.min.y - 1, p.y < z.max.y + 0.5 else { continue }
            let ways: [(Float, float2)] = [(p.x - (z.min.x - m), float2(-1, 0)), ((z.max.x + m) - p.x, float2(1, 0)),
                                           (p.z - (z.min.z - m), float2(0, -1)), ((z.max.z + m) - p.z, float2(0, 1))]
            return ways.min { $0.0 < $1.0 }?.1
        }
        return nil
    }

    // MARK: motion helpers

    func lookAt(_ p: float3, dt: Float, rate: Float) {
        let to = p - me.eye
        let d = length(to)
        guard d > 0.01 else { return }
        turn(toYaw: atan2(-to.x, -to.z), toPitch: asin(saturate((to.y / d + 1) * 0.5) * 2 - 1), dt: dt, rate: rate)
    }

    func turn(toYaw y: Float, toPitch p: Float, dt: Float, rate: Float) {
        let dy = wrapAngle(y - aimYaw)
        let k = 1 - exp(-rate * dt)
        aimYaw = wrapAngle(aimYaw + dy * k)
        aimPitch = simd_clamp(aimPitch + (p - aimPitch) * k, -1.4, 1.4)
    }

    /// Which way to step to get clear of teammates standing right on top of this one.
    private func stepApart(_ game: Game) -> float2 {
        let radius: Float = 1.1
        var push = float2.zero
        for o in game.soldiers where o !== me && o.alive && !o.kit.downed && !game.isEnemy(o, me) && !o.kit.aboard {
            let off = float2(me.pos.x - o.pos.x, me.pos.z - o.pos.z)
            let dist = length(off)
            guard dist < radius else { continue }
            // Exactly on top of each other: each bot picks its own way out.
            let away = dist > 0.01 ? off / dist : float2(cos(Float(me.id)), sin(Float(me.id)))
            push += away * (radius - dist)
        }
        return length_squared(push) > 1e-6 ? normalize(push) : .zero
    }

    func followPath(to g: float3, game: Game, dt: Float) -> float2 {
        if game.mode == .royale { return royaleSteer(to: g, game: game, dt: dt) }
        repathT -= dt
        searchWait -= dt
        let goalMoved = goal == nil || length(goal! - g) > 1.5
        // However much it wants a new path, a bot waits its turn and doesn't ask again straight away. Until it gets one
        // it carries on along the old path. Without this, a goal that kept moving or had no route searched every frame.
        if goalMoved || repathT <= 0 || pathIndex >= path.count, searchWait <= 0, game.takePathSearch() {
            let found = game.nav.findPath(from: me.pos, to: g)
            path = found ?? []
            pathIndex = 0
            goal = g
            repathT = randf(1.5, 3)
            searchWait = found == nil ? randf(0.8, 1.2) : randf(0.25, 0.4)
        }
        guard pathIndex < path.count else { return .zero }
        var wp = path[pathIndex]
        while pathIndex < path.count - 1 && length(float2(wp.x - me.pos.x, wp.z - me.pos.z)) < 0.7 {
            pathIndex += 1
            wp = path[pathIndex]
        }
        var d = float2(wp.x - me.pos.x, wp.z - me.pos.z)
        let l = length(d)
        if l < 0.35 && pathIndex == path.count - 1 { return .zero }
        d /= Swift.max(l, 0.001)
        // Keep some distance from teammates so they don't bunch up in doorways.
        var push = float2.zero
        var inTheWay: Float = 0
        for o in game.soldiers where o !== me && o.alive {
            let off = float2(me.pos.x - o.pos.x, me.pos.z - o.pos.z)
            let dist = length(off)
            if dist < 1.6 && dist > 0.01 {
                push += off / dist * (1.6 - dist)
                if dot(off, d) < 0 { inTheWay += 1.6 - dist }
            }
        }
        // Someone ahead: go round them, each bot keeping to its own side, rather than walking up their back.
        let side: Float = me.id % 2 == 0 ? 1 : -1
        let out = d + push * 0.9 + float2(-d.y, d.x) * side * inTheWay * 0.9
        return length(out) > 0.01 ? normalize(out) : d
    }

    private func checkStuck(desiredMove: float2, game: Game, dt: Float) {
        guard length_squared(desiredMove) > 0.1 else {
            stuckT = 0
            stuckCheck = me.pos
            return
        }
        stuckT += dt
        if stuckT > 0.8 {
            if length(me.pos - stuckCheck) < 0.5 {
                game.statsStuckEvents += 1
                game.statsStuckPlaces[SIMD2(Int32((me.pos.x / 2).rounded()) * 2, Int32((me.pos.z / 2).rounded()) * 2), default: 0] += 1
                if hasLOS { game.statsStuckFighting += 1 }
                if BotBrain.debugLoot && game.mode == .royale {
                    let m = royaleMind
                    let nxt = m.localIndex < m.local.count ? m.local[m.localIndex] : nil
                    print(String(format: "stuck %d t=%.0f at (%.1f %.2f %.1f) goal %@ local %d/%d next %@ climb %d reached %d ground %d move (%.2f %.2f) engaged %d",
                                 me.id, game.royale?.time ?? 0, me.pos.x, me.pos.y, me.pos.z,
                                 m.localFor.map { String(format: "(%.1f %.1f %.1f)", $0.x, $0.y, $0.z) } ?? "-", m.localIndex, m.local.count,
                                 nxt.map { String(format: "(%.1f %.2f %.1f)", $0.pos.x, $0.pos.y, $0.pos.z) } ?? "-", nxt?.climb == true ? 1 : 0,
                                 m.localReached ? 1 : 0, me.onGround ? 1 : 0, desiredMove.x, desiredMove.y, hasLOS ? 1 : 0)
                          + String(format: " nearest %.1f", game.soldiers.filter { $0 !== me && $0.alive && !$0.kit.aboard }.map { length($0.pos - me.pos) }.min() ?? 99))
                }
                // Over and over at one spot: close the way it can't take (`noteJam`).
                if game.mode == .royale { noteJam(game) }
                // Sidestep and jump, then re-plan.
                let a = randf(0, 2 * .pi)
                unstickDir = float2(cos(a), sin(a))
                unstickT = 0.7
                repathT = 0
                royaleMind.repathT = 0
                royaleMind.localT = 0
            }
            stuckT = 0
            stuckCheck = me.pos
        }
    }
}
