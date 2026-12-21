import Foundation
import simd

// Downpour (`MapID.austinDownpour`, `GameKind.downpour`): two outfits fight over downtown Austin under one storm, on
// foot and in mechs, and every kill counts. It is Water's own: the storm over Austin will follow only one Rain home
// (BACKSTORY.md), so two districts' outfits fight under it until one of them is ground down.
//
// - Two sides, MIDLAND from the west and BRAZOS from the east, of people and bots (`Downpour.sides`). Each comes in on
//   foot at its own end of downtown and comes back there `respawnTime` after it falls, again and again.
// - The score is attrition: a hired gun down is 1, a pilot 4, a mech wrecked 8 (`gruntPoints` and on). The first side to
//   `goal`, or the one ahead when `timeLimit` is up, has the storm.
// - Hired guns: each side's own armed people (`Soldier.npc`, squad by side), a dozen a side, walking the east-west
//   streets toward the other end and shooting what they meet, rockets at mechs. Easy points; they come back too.
// - The cloudburst: everyone's own meter, filling by itself (faster as the match goes on), and with every kill and
//   every bit of damage to an enemy mech. Full, the Buy key calls their mech down out of the sky where they aim
//   (`downpourCall`): it falls like any mech dropped from the sky (`Mech.dropTime`), crushes whoever is under it but its
//   own side (`mechLanded`), and lands empty for them to climb in. The mech is the one they picked (the lobby's, and
//   while they wait to come back, the number keys, as in Mech Killstreak). While it stands, no new one fills.
// - On foot they are quick: faster on their feet, higher off them and one jump more in the air (`downpourLegs`), and
//   they come in with a rifle, a pistol and a rocket launcher. A mech can be fought for on foot: jump at its hull and
//   Use (`Commandeer.swift`), and the pilot must fight them off or lose it.
// - The river: when the fight is won, the side that lost it has `escapeTime` to get to Lady Bird Lake. Nobody comes
//   back any more. Whoever reaches the water, on foot or in a mech, is away downriver; the winners hunt the rest.
//
// The host runs it all. A client is told the score, the clock, each one's meter, wait and pick, and who made the river
// (`DownpourNet`); the hired guns it builds from the seed, as the royale's own people are.

enum Downpour {
    /// The first side to this many points has the storm.
    static let goal = 200
    /// Or the one ahead when the match has gone on this long.
    static let timeLimit: Float = 12 * 60
    static let gruntPoints = 1
    static let pilotPoints = 4
    static let mechPoints = 8
    /// Down, back in at their own end this long after.
    static let respawnTime: Float = 5
    /// A hired gun down comes back this long after, at its side's end.
    static let gruntRespawn: Float = 9
    static let gruntsPerSide = 12
    /// How fast the hired guns' line moves up the street, and how far into the enemy's half it goes.
    static let gruntPace: Float = 1.6
    static let gruntReach: Float = 0.55
    /// The ground fought over: downtown from Guadalupe to Red River, Sixth Street to the lake. Outside it, the storm's
    /// edge burns as the ring does.
    static let center = float2(0, -10)
    static let radius: Float = 340
    static let edgeDamage: Float = 8
    /// Each side's end: west (MIDLAND) and east (BRAZOS).
    static let bases: [float2] = [float2(-250, -40), float2(250, -40)]
    /// The east-west streets the hired guns walk (`AustinPlan.gridZ`): Cesar Chavez's block up to Seventh.
    static let lanes: [Float] = [125, 40, -45, -130, -215]
    static let sides = ["MIDLAND", "BRAZOS"]
    /// How many on a side, people and bots together (the lobby's choice).
    static let sideRange = 2...12
    static let defaultSide = 6

    // The cloudburst.
    /// Seconds to fill by itself at the start, and once the match has gone on `meterRampTime`.
    static let meterFillStart: Float = 210
    static let meterFillLate: Float = 100
    static let meterRampTime: Float = 9 * 60
    static let meterGrunt: Float = 0.035
    static let meterPilot: Float = 0.12
    /// For each 1000 of damage to an enemy mech.
    static let meterMechDamage: Float = 0.05
    /// How far ahead a mech can be called down.
    static let callRange: Float = 160
    /// What a mech coming down on another does to it.
    static let crushMech: Float = 3000
    /// The buy code that calls the mech down (the picks are Mech Killstreak's: `Killstreak.pickCode`).
    static let callCode = 250

    /// The river: the side that lost the fight has this long to make the lake.
    static let escapeTime: Float = 50

    // The legs (`Movement.swift`): a quarter faster, a jump 1.6 m high, a slide that throws them on, and one jump more
    // off nothing in the air (about a metre and a half more), the way the stick points.
    static let legSpeed: Float = 1.25
    static let jumpSpeed: Float = (2 * Body.gravity * 1.6).squareRoot()
    static let slideBoostSpeed: Float = 12
    static let airJumps = 1
    static let airJumpSpeed: Float = 7
    static let airJumpPush: Float = 7.5
    static let airJumpSteer: Float = 0.7
    /// A jump at an enemy mech's hull, this high off its feet, and Use takes hold of it to fight for it
    /// (`Commandeer.swift`).
    static let leapOn: Float = 1.0

    /// The nearest open water of Lady Bird Lake to make for from `p`, inside the storm's ground: off the bank south of
    /// Cesar Chavez, either side of the Congress bridge and short of South First's.
    static func lakePoint(from p: float3) -> float2 {
        let x = p.x < 0 ? Swift.min(Swift.max(p.x, -130), -45) : Swift.min(Swift.max(p.x, 45), 130)
        return float2(x, 305)
    }

    static func fillSeconds(at clock: Float) -> Float {
        meterFillStart + (meterFillLate - meterFillStart) * saturate(clock / meterRampTime)
    }

    static func side(_ s: Int) -> String { s >= 0 && s < sides.count ? sides[s] : "SIDE \(s + 1)" }
}

final class DownpourState {
    enum Phase: UInt8 { case fight, river, over }
    var phase = Phase.fight
    var score = [0, 0]
    /// Seconds of fighting so far (the time limit and the meter's pace go by it).
    var clock: Float = 0
    /// Each one's cloudburst, 0 to 1, by soldier id.
    var meter: [Int: Float] = [:]
    /// Seconds until someone is back in, by soldier id.
    var back: [Int: Float] = [:]
    /// Seconds until a hired gun is back, by soldier id. On the host.
    var gruntBack: [Int: Float] = [:]
    /// The kind each calls down, by soldier id; on a client, as the host has it.
    var picks: [Int: Mech.Kind] = [:]
    var pendingPick: Mech.Kind?
    var pendingSentAt: Float = -10
    /// The side that won the fight, once it is won; nil after a draw.
    var winner: Int?
    /// The river's seconds still to go.
    var riverLeft: Float = 0
    /// Those of the losing side who made the river, and those caught short of it.
    var escaped: Set<Int> = []
    var caught: Set<Int> = []
    /// Each hired gun's street, and where its side's line has got to along it (x), by soldier id. On the host.
    var lane: [Int: Float] = [:]
    var line: [Int: Float] = [:]
    /// Points by how they came, each side's: hired guns, pilots, mechs. For the end and the log.
    var tally = [[0, 0, 0], [0, 0, 0]]
    /// When each last called a mech down, by soldier id (the screen says it's coming).
    var calledAt: [Int: Float] = [:]
    var log: [String] = []

    func meter(of id: Int) -> Float { meter[id] ?? 0 }
    func pick(of s: Soldier, isPlayer: Bool) -> Mech.Kind { (isPlayer ? pendingPick : nil) ?? picks[s.id] ?? .standard }
    /// The side ahead now, nil on a tie.
    var leader: Int? { score[0] == score[1] ? nil : score[0] > score[1] ? 0 : 1 }
    var loser: Int? { winner.map { 1 - $0 } }
}

extension Game {
    var downpourMode: Bool { map.id == .austinDownpour }

    /// The quick legs everyone has in Downpour on their own feet (not the suit's, not the dead's, not the hired guns').
    @inline(__always) func downpourLegs(_ s: Soldier) -> Bool { map.id == .austinDownpour && !s.npc && s.zombie == nil && !s.kit.suit }

    // MARK: the start

    /// At the start, on every Mac: the storm's ground as the ring, no loot, no stations; the hired guns of both sides
    /// (the same on every Mac, from the seed); on the host, everyone on foot at their own end.
    func startDownpour(_ r: RoyaleState) {
        let d = DownpourState()
        r.downpour = d
        r.phase = .live
        r.shipT = 1
        r.stages = []
        r.stage = 0
        r.center = Downpour.center
        r.fromCenter = Downpour.center
        r.nextCenter = Downpour.center
        r.radius = Downpour.radius
        r.fromRadius = Downpour.radius
        r.nextRadius = Downpour.radius
        r.shrinking = false
        r.damage = Downpour.edgeDamage
        for s in soldiers where !s.npc {
            s.kit.aboard = false
            s.kit.dropTarget = nil
            d.picks[s.id] = isHuman(s) ? (s === player ? Killstreak.pick(settings.killstreakMech) : .standard) : botMechPick(s)
            d.meter[s.id] = 0
        }
        placeDownpourGrunts(r, d)
        guard role != .client else {
            // Where the host puts each of them (the same on every Mac), so nobody is left where the battle royale's
            // ship would have had them until the first snapshot.
            for s in soldiers where !s.npc {
                s.pos = downpourFirstSpot(s)
                s.vel = .zero
                let toward = Downpour.center - float2(s.pos.x, s.pos.z)
                s.yaw = atan2(-toward.x, -toward.y)
            }
            return
        }
        for s in soldiers where !s.npc { downpourSpawn(s, d, first: true) }
        d.log.append("downpour: \(soldiers.filter { !$0.npc }.count) pilots in 2 sides, \(soldiers.filter(\.npc).count) hired guns")
    }

    /// Each side's hired guns, at the end of the soldiers (after everyone playing), as the royale's own people are.
    private func placeDownpourGrunts(_ r: RoyaleState, _ d: DownpourState) {
        if let first = soldiers.firstIndex(where: { $0.npc }) {
            soldiers.removeSubrange(first...)
            if characterIDs.count > first { characterIDs.removeSubrange(first...) }
        }
        var rng = SeededRandom(seed: r.seed ^ 0xD0_99_00_7E)
        let looks = CharacterRoster.all
        let guns: [WeaponKind] = [.rifle, .smg, .carbine, .rifle, .smg]
        for side in 0..<2 {
            let mine = looks.filter { $0.team == (side == 0 ? Team.attackers : .defenders) }
            for k in 0..<Downpour.gruntsPerSide {
                let look = (mine.isEmpty ? looks : mine)[rng.int(Swift.max((mine.isEmpty ? looks : mine).count, 1))]
                let s = Soldier(id: soldiers.count, name: "Hired gun", team: look.team, isPlayer: false)
                s.npc = true
                s.squad = side
                s.skill = rng.range(0.2, 0.42)
                let gun = guns[rng.int(guns.count)]
                s.kit = RoyaleKit()
                s.kit.aboard = false
                s.kit.bag.endless = true
                s.equip(gun, mag: WeaponDef.def(gun).magazine, reserve: 9999)
                s.slot = 0
                d.lane[s.id] = Downpour.lanes[k % Downpour.lanes.count]
                gruntIn(s, d, spread: Float(k / Downpour.lanes.count))
                soldiers.append(s)
                characterIDs.append(look.id)
            }
        }
    }

    /// A hired gun at its side's end on its street, its line back there, alive. On every Mac at the start; on the host
    /// after.
    private func gruntIn(_ s: Soldier, _ d: DownpourState, spread: Float = 0) {
        let side = s.squad
        let base = Downpour.bases[side]
        let z = (d.lane[s.id] ?? Downpour.lanes[0]) + (Float(s.id % 3) - 1) * 3
        let x = base.x + (side == 0 ? -1 : 1) * spread * 4
        var p = float3(x, 0, z)
        p.y = world.groundHeight(at: float3(x, 60, z), radius: 0.2)
        s.alive = true
        s.health = Game.npcHealth
        s.armor = 0
        s.deadFor = 0
        s.pos = p
        s.vel = .zero
        s.onGround = true
        s.motion = Motion()
        s.yaw = side == 0 ? -.pi / 2 : .pi / 2
        s.pitch = 0
        s.npcMind = NPCMind()
        s.npcMind.home = p
        s.npcMind.idle = 1
        d.line[s.id] = x
        if let g = s.primary { s.mag[0] = WeaponDef.def(g).magazine }
    }

    /// Someone in at their own end, on foot, armed: a rifle, a pistol, a rocket launcher and a frag. On the host. The
    /// first time, spread along their end; after, at the place of it furthest from the enemy.
    func downpourSpawn(_ s: Soldier, _ d: DownpourState, first: Bool = false) {
        let side = Swift.min(Swift.max(s.squad, 0), 1)
        let base = Downpour.bases[side]
        let enemies = soldiers.filter { $0.alive && $0.squad != s.squad && !$0.npc }.map { float2($0.pos.x, $0.pos.z) }
            + mechs.filter { !$0.wrecked && $0.squad != s.squad }.map { float2($0.pos.x, $0.pos.z) }
        let spots = downpourSpots(side)
        let at: float3
        if first {
            at = downpourFirstSpot(s)
        } else {
            let a = spots.max { a, b in
                (enemies.map { length($0 - a) }.min() ?? 999) < (enemies.map { length($0 - b) }.min() ?? 999)
            } ?? base
            at = openFooting(near: float3(a.x, 0, a.y))
        }
        let wasDead = !s.alive
        s.alive = true
        s.health = 100
        s.armor = 0
        s.deadFor = 0
        s.streak = 0
        let money = s.money
        s.kit = RoyaleKit()
        s.kit.aboard = false
        s.money = money
        s.mechID = nil
        s.lockMech = nil
        s.lockT = 0
        s.scoped = false
        s.reloadT = 0
        s.cooldown = 0
        s.grenadeInHand = 0
        s.blind = 0
        s.deaf = 0
        s.hurtFlash = 0
        s.lastHitFrom = nil
        s.crouch = 0
        s.boardCool = 0
        s.motion = Motion()
        s.mods = [GunMods(), GunMods(), GunMods()]
        s.grenades = 0
        s.flashbangs = 0
        // Their guns, the rounds in the bag as a royale has them.
        s.primary = nil
        s.launcher = nil
        s.equip(.rocketLauncher, mag: 1, reserve: 0)
        s.sidearm = .pistol
        s.hasSidearm = true
        s.mag[1] = WeaponDef.def(.pistol).magazine
        s.equip(.rifle, mag: WeaponDef.def(.rifle).magazine, reserve: 0)
        s.slot = 0
        s.kit.bag.add(.heavyAmmo, 150)
        s.kit.bag.add(.lightAmmo, 48)
        s.kit.bag.add(.rockets, 3)
        s.kit.bag.add(.frag, 1)
        s.pos = at
        s.vel = .zero
        s.onGround = true
        let toward = Downpour.center - float2(at.x, at.z)
        s.yaw = atan2(-toward.x, -toward.y)
        s.pitch = 0
        s.anim.reset()
        s.brain?.reset()
        d.back[s.id] = nil
        if wasDead { onNetEvent?(.respawn(soldier: UInt8(clamping: s.id))) }
    }

    /// Where a side comes back in: three spots across each street, just behind its base.
    private func downpourSpots(_ side: Int) -> [float2] {
        let base = Downpour.bases[side]
        var spots: [float2] = []
        for z in Downpour.lanes {
            for dx: Float in [-12, 0, 12] { spots.append(float2(base.x + (side == 0 ? -1 : 1) * 10 + dx, z)) }
        }
        return spots
    }

    /// Where someone starts the match: spread over their side's spots by their place in the side. The same on every
    /// Mac, from the same soldiers.
    func downpourFirstSpot(_ s: Soldier) -> float3 {
        let spots = downpourSpots(Swift.min(Swift.max(s.squad, 0), 1))
        let mates = soldiers.filter { $0.squad == s.squad && !$0.npc }
        let k = mates.firstIndex { $0 === s } ?? 0
        let at2 = spots[(k * 4 + 1) % spots.count] + float2(Float(k % 3) - 1, Float(k / 3 % 3) - 1) * 1.5
        return openFooting(near: float3(at2.x, 0, at2.y))
    }

    /// Standing room on the ground near `p`: a spot with nothing in the way of a body, out of the water.
    private func openFooting(near p: float3) -> float3 {
        for k in 0..<60 {
            let a = Float(k) * 2.39996, r: Float = k == 0 ? 0 : 1 + Float(k) * 0.5
            let q = float2(p.x, p.z) + float2(cos(a), sin(a)) * r
            let y = world.groundHeight(at: float3(q.x, 60, q.y), radius: 0.2)
            if let w = world.waterLevel(q.x, q.y), w > y + 0.3 { continue }
            let box = AABB(min: float3(q.x - 0.35, y + 0.1, q.y - 0.35), max: float3(q.x + 0.35, y + 1.8, q.y + 0.35))
            if world.overlaps(box) { continue }
            return float3(q.x, y, q.y)
        }
        return float3(p.x, world.groundHeight(at: float3(p.x, 60, p.z)), p.z)
    }

    // MARK: the legs

    /// One more jump off nothing: up again, the speed turned the way the stick points. Deterministic, as a client
    /// predicts its own with it.
    func downpourAirJump(_ s: Soldier, horizontal: inout float3, wishDir: float3, wishLen: Float) {
        s.motion.jumpBuffer = 0
        s.motion.airJumps += 1
        s.vel.y = Swift.max(s.vel.y, Downpour.airJumpSpeed)
        if wishLen > 0.1 {
            let speed = length(horizontal)
            let want = wishDir * Swift.max(speed, Downpour.airJumpPush * wishLen)
            horizontal += (want - horizontal) * Downpour.airJumpSteer
        }
        s.motion.climbing = false
        s.motion.climbUsed = false
        s.motion.climbT = 0
        moveSound(s, .jump)
    }

    // MARK: the cloudburst

    /// Whether `s` has a mech of their own standing (so no new one fills).
    func downpourHasMech(_ s: Soldier) -> Bool { mechs.contains { $0.owner == s.id && !$0.wrecked } }

    /// Whether `s` can call their mech down now: full, alive and on foot, with none of their own standing.
    func downpourCanCall(_ s: Soldier) -> Bool {
        guard let d = royale?.downpour, d.phase == .fight, s.alive, !s.npc, s.mechID == nil, !s.kit.downed else { return false }
        return d.meter(of: s.id) >= 1 && !downpourHasMech(s)
    }

    /// Something toward the meter for `s`. On the host.
    private func fillMeter(_ s: Soldier?, _ amount: Float) {
        guard let s, !s.npc, let d = royale?.downpour, d.phase == .fight, role != .client, !downpourHasMech(s) else { return }
        d.meter[s.id] = Swift.min(1, d.meter(of: s.id) + amount)
    }

    /// Damage done to an enemy's mech: toward the meter. On the host.
    func downpourMechDamage(by s: Soldier, _ amount: Float) {
        fillMeter(s, amount / 1000 * Downpour.meterMechDamage)
    }

    /// The mech called down where `s` aims (bots: a little ahead of them): it falls out of the sky and lands empty, theirs.
    /// On the host (a client's comes as a buy code, `Downpour.callCode`).
    @discardableResult
    func downpourCall(_ s: Soldier, ahead: Bool = false) -> Mech? {
        guard let r = royale, let d = r.downpour, downpourCanCall(s) else { return nil }
        let kind = d.picks[s.id] ?? .standard
        var aim: float3
        if ahead {
            aim = s.pos + float3(-sin(s.yaw), 0, -cos(s.yaw)) * 14
        } else {
            let dir = viewForward(yaw: s.yaw, pitch: s.pitch)
            aim = world.raycast(origin: s.eye, dir: dir, maxT: Downpour.callRange)?.position ?? s.eye + dir * Downpour.callRange
            // Aimed at the sky or a wall far up: the ground below where the line ends.
            aim.y = mechGround(float3(aim.x, aim.y + 2, aim.z))
        }
        // Inside the storm's ground, with room for it.
        var flat = float2(aim.x, aim.z) - Downpour.center
        if length(flat) > Downpour.radius - 25 { flat = normalize(flat) * (Downpour.radius - 25) }
        let want = float3(Downpour.center.x + flat.x, 0, Downpour.center.y + flat.y)
        let centre = float3(want.x, mechGround(float3(want.x, aim.y + 4, want.z)), want.z)
        guard let at = killstreakSpot(near: centre, kind: kind) ?? killstreakSpot(near: float3(s.pos.x, mechGround(s.pos + float3(0, 3, 0)), s.pos.z), kind: kind)
        else { return nil }
        let toward = float2(s.pos.x - at.x, s.pos.z - at.z)
        let m = Mech(id: freshMechID(), owner: s.id, squad: s.squad, at: at, yaw: length(toward) > 1 ? atan2(-toward.x, -toward.y) : s.yaw, kind: kind)
        // No stations, no money: it comes down with everything its kind can have, at Mk I.
        m.features = Mech.startingFeatures(kind).union(Mech.trackFeatures(kind))
        m.health = m.maxHealth
        m.dashes = m.dashCharges
        if m.isPhasm {
            m.phasm.clusters = m.clusterCarry
            m.phasm.ammo = m.pistolRounds
        }
        mechs.append(m)
        d.meter[s.id] = 0
        d.calledAt[s.id] = r.time
        d.log.append(String(format: "%.0fs: %@ calls a %@ down", d.clock, s.name, kind.spec.name))
        if s === player { onSound?(.buy) }
        return m
    }

    // MARK: picking

    /// Whether `s` can change the mech they'll call down now: while they wait to come back.
    func downpourChoosing(_ s: Soldier) -> Bool {
        guard let d = royale?.downpour, d.phase == .fight, !matchOver else { return false }
        return !s.alive
    }

    /// The kind `s` will come in next in Mech Killstreak, or call down next in Downpour, as their own screen has it.
    func mechPick(of s: Soldier) -> Mech.Kind {
        if let d = royale?.downpour { return d.pick(of: s, isPlayer: s === player) }
        return royale?.killstreak?.pick(of: s, isPlayer: s === player) ?? .standard
    }

    /// The kind someone will call down next. On the host (a client's pick comes as a buy code, `Killstreak.pickCode`).
    @discardableResult
    func pickDownpourMech(_ s: Soldier, _ kind: Mech.Kind) -> Bool {
        guard let d = royale?.downpour, d.phase == .fight else { return false }
        d.picks[s.id] = kind
        return true
    }

    // MARK: kills

    /// Points to a side, while the fight is on, and the fight won at the goal. On the host.
    private func score(_ side: Int, _ points: Int, _ kind: Int) {
        guard let r = royale, let d = r.downpour, d.phase == .fight, side >= 0, side < 2 else { return }
        d.score[side] += points
        d.tally[side][kind] += points
        if d.score[side] >= Downpour.goal { endDownpourFight(r, d, winner: side) }
    }

    /// Someone has died, on every Mac: noted for who the dead watch; on the host, the points and when they come back.
    func downpourDeath(_ v: Soldier, by killer: Soldier?, _ r: RoyaleState, _ d: DownpourState) {
        if !v.npc { noteRoyaleKill(v, by: killer) }
        guard role != .client else { return }
        let enemy = killer.map { $0.squad != v.squad } ?? false
        if v.npc {
            if enemy, let k = killer {
                score(k.squad, Downpour.gruntPoints, 0)
                fillMeter(k, Downpour.meterGrunt)
            }
            if d.phase == .fight { d.gruntBack[v.id] = Downpour.gruntRespawn }
            return
        }
        if let m = mech(piloting: v) { leaveMech(v, m, ejected: true) }
        if enemy, let k = killer {
            score(k.squad, Downpour.pilotPoints, 1)
            fillMeter(k, Downpour.meterPilot)
        }
        switch d.phase {
        case .fight: d.back[v.id] = Downpour.respawnTime
        case .river:
            // Nobody comes back now; one of the losers down short of the water is caught.
            if v.squad == d.loser { d.caught.insert(v.id) }
            d.back[v.id] = nil
        case .over: break
        }
    }

    /// A mech wrecked: points to whoever did it, if it was the other side's. On the host.
    func downpourWrecked(_ m: Mech, by s: Soldier?) {
        guard role != .client, let s, s.squad != m.squad else { return }
        score(s.squad, Downpour.mechPoints, 2)
    }

    // MARK: each step

    /// Each step: the clock, the meters, the hired guns' line, everyone due back in; the river and the end. The clock
    /// runs on a client too, between snapshots.
    func updateDownpour(_ r: RoyaleState, _ d: DownpourState, dt: Float) {
        if d.phase == .fight { d.clock += dt }
        if d.phase == .river { d.riverLeft = Swift.max(0, d.riverLeft - dt) }
        guard role != .client else { return }
        switch d.phase {
        case .fight:
            let rate = dt / Downpour.fillSeconds(at: d.clock)
            for s in soldiers where !s.npc && s.alive && s.mechID == nil {
                fillMeter(s, rate)
            }
            // Those due back.
            for (id, t) in d.back {
                let left = t - dt
                d.back[id] = left
                if left <= 0, let s = soldier(id) {
                    if !s.alive { downpourSpawn(s, d) } else { d.back[id] = nil }
                }
            }
            for (id, t) in d.gruntBack {
                let left = t - dt
                d.gruntBack[id] = left
                if left <= 0, let s = soldier(id) {
                    d.gruntBack[id] = nil
                    if !s.alive {
                        gruntIn(s, d)
                        onNetEvent?(.respawn(soldier: UInt8(clamping: s.id)))
                    }
                }
            }
            moveGruntLines(d, dt: dt)
            if d.clock >= Downpour.timeLimit {
                if let lead = d.leader { endDownpourFight(r, d, winner: lead) } else { endDownpour(r, d) }
            }
        case .river:
            // Whoever of the losers is in the lake is away downriver.
            for s in soldiers where !s.npc && s.alive && s.squad == d.loser {
                let p = mech(piloting: s)?.pos ?? s.pos
                guard let w = world.waterLevel(p.x, p.z), p.y < w + 0.4 else { continue }
                d.escaped.insert(s.id)
                d.log.append(String(format: "%.0fs: %@ makes the river", r.time, s.name))
                if let m = mech(piloting: s) {
                    leaveMech(s, m, ejected: false)
                    mechs.removeAll { $0 === m }
                }
                s.alive = false
                s.deadFor = 0
            }
            let left = soldiers.contains { !$0.npc && $0.alive && $0.squad == d.loser }
            if d.riverLeft <= 0 || !left {
                for s in soldiers where !s.npc && s.alive && s.squad == d.loser { d.caught.insert(s.id) }
                endDownpour(r, d)
            }
        case .over:
            break
        }
    }

    /// The hired guns' line on each street moves up toward the other end while it holds, and each one makes for its
    /// place on it (`npcThink` walks them home).
    private func moveGruntLines(_ d: DownpourState, dt: Float) {
        for s in soldiers where s.npc && s.alive {
            guard let z = d.lane[s.id], let x = d.line[s.id] else { continue }
            let side = s.squad
            let dir: Float = side == 0 ? 1 : -1
            let far = Downpour.bases[1 - side].x * Downpour.gruntReach
            // Only on while they're near it: a fight holds the line where it is.
            let home = s.npcMind.home
            guard length(float2(s.pos.x - home.x, s.pos.z - home.z)) < 6, s.npcMind.target < 0, s.npcMind.mech < 0 else { continue }
            let nx = dir > 0 ? Swift.min(x + Downpour.gruntPace * dt, far) : Swift.max(x - Downpour.gruntPace * dt, far)
            d.line[s.id] = nx
            let lz = z + (Float(s.id % 3) - 1) * 3
            s.npcMind.home = float3(nx, world.groundHeight(at: float3(nx, s.pos.y + 3, lz), radius: 0.2), lz)
        }
    }

    // MARK: the end

    /// The fight won: the river begins for the other side, and nobody comes back any more. On the host.
    private func endDownpourFight(_ r: RoyaleState, _ d: DownpourState, winner: Int) {
        guard d.phase == .fight else { return }
        d.winner = winner
        d.phase = .river
        d.riverLeft = Downpour.escapeTime
        d.back.removeAll()
        d.gruntBack.removeAll()
        d.log.append(String(format: "%.0fs: %@ has the storm, %d to %d; %@ makes for the river", d.clock, Downpour.side(winner),
                            d.score[winner], d.score[1 - winner], Downpour.side(1 - winner)))
        downpourRiverBegins(d)
        if !soldiers.contains(where: { !$0.npc && $0.alive && $0.squad == 1 - winner }) { endDownpour(r, d) }
    }

    /// It's over: placed by side, the banner. On the host.
    private func endDownpour(_ r: RoyaleState, _ d: DownpourState) {
        d.phase = .over
        let w = d.winner ?? d.leader ?? 0
        for s in soldiers where !s.npc { s.kit.placement = s.squad == w ? 1 : 2 }
        r.winnerSquad = d.winner
        r.squadsLeft = 1
        r.phase = .ended
        r.endedAt = r.time
        matchOver = true
        phase = .ended
        d.log.append(String(format: "%.0fs: over, %d to %d; %d made the river, %d caught", d.clock, d.score[0], d.score[1], d.escaped.count, d.caught.count))
        showDownpourResult(d)
    }

    /// The river has begun: the player is told what to do, by their side (on a client, from the snapshot).
    func downpourRiverBegins(_ d: DownpourState) {
        guard let me = player, let w = d.winner else { return }
        if me.squad == w {
            royaleNotice = RoyaleNotice(title: "\(Downpour.side(w)) HAS THE STORM",
                                        sub: "They're running for the river. Stop them before they reach the water.")
        } else {
            royaleNotice = RoyaleNotice(title: "MAKE THE RIVER",
                                        sub: "The storm is lost. Get to Lady Bird Lake in \(Int(Downpour.escapeTime)) seconds. Nobody comes back now.")
        }
        onSound?(.roundStart)
    }

    /// The banner as the match ends, on the host and on a client alike.
    func showDownpourResult(_ d: DownpourState) {
        guard let me = player else { return }
        let lost = soldiers.filter { !$0.npc && $0.squad == d.loser }.count
        let made = d.escaped.count
        let river = d.winner == nil ? "" : "  -  \(made) of \(lost) made the river"
        let score = "\(Downpour.side(0)) \(d.score[0])  -  \(d.score[1]) \(Downpour.side(1))"
        if let w = d.winner {
            banner = me.squad == w ? "\(Downpour.side(w)) HAS THE STORM" : "THE STORM IS LOST"
            bannerColor = me.squad == w ? float4(1, 0.82, 0.3, 1) : float4(1, 0.45, 0.4, 1)
            bannerSub = me.squad == w ? score + river
                : (d.escaped.contains(me.id) ? "You made the river.  " : "") + score + river
        } else {
            banner = "A DRAW"
            bannerColor = float4(0.8, 0.85, 0.9, 1)
            bannerSub = score
        }
    }

    // MARK: online

    func downpourNet(_ d: DownpourState) -> DownpourNet {
        var n = DownpourNet()
        n.phase = d.phase.rawValue
        n.clock = d.clock
        n.riverLeft = d.riverLeft
        n.winner = Int8(clamping: d.winner ?? -1)
        n.score = d.score.map { UInt16(clamping: $0) }
        let people = soldiers.filter { !$0.npc }
        n.meter = people.map { UInt8(clamping: Int((d.meter(of: $0.id) * 255).rounded(.down))) }
        n.back = people.map { s in d.back[s.id].map { UInt8(clamping: Int(($0 * 10).rounded(.up)) + 1) } ?? 0 }
        n.picks = people.map { UInt8(Killstreak.index(of: d.picks[$0.id] ?? .standard)) }
        n.flags = people.map { s in (d.escaped.contains(s.id) ? 1 : 0) | (d.caught.contains(s.id) ? 2 : 0) }
        n.tally = d.tally.flatMap { $0 }.map { UInt16(clamping: $0) }
        return n
    }

    func applyDownpourNet(_ n: DownpourNet, _ d: DownpourState) {
        let wasPhase = d.phase
        d.phase = DownpourState.Phase(rawValue: n.phase) ?? .fight
        if abs(n.clock - d.clock) > 1 { d.clock = n.clock } else { d.clock += (n.clock - d.clock) * 0.2 }
        d.riverLeft = n.riverLeft
        d.winner = n.winner >= 0 ? Int(n.winner) : nil
        for (i, v) in n.score.enumerated() where i < 2 { d.score[i] = Int(v) }
        for (i, v) in n.tally.enumerated() where i < 6 { d.tally[i / 3][i % 3] = Int(v) }
        let people = soldiers.filter { !$0.npc }
        d.escaped.removeAll()
        d.caught.removeAll()
        for (i, s) in people.enumerated() {
            if i < n.meter.count { d.meter[s.id] = Float(n.meter[i]) / 255 }
            if i < n.back.count { d.back[s.id] = n.back[i] == 0 ? nil : Float(Int(n.back[i]) - 1) / 10 }
            if i < n.picks.count {
                let kind = Killstreak.pick(Int(n.picks[i]))
                d.picks[s.id] = kind
                if s === player && d.pendingPick == kind { d.pendingPick = nil }
            }
            if i < n.flags.count {
                if n.flags[i] & 1 != 0 { d.escaped.insert(s.id) }
                if n.flags[i] & 2 != 0 { d.caught.insert(s.id) }
            }
        }
        if wasPhase == .fight && d.phase != .fight { downpourRiverBegins(d) }
    }
}

/// Downpour as the host has it (`DownpourState`): the phase, the clock, the river's, who won the fight, the score and
/// how it came, and for each one playing (in roster order) their meter, their wait to come back, their pick, and
/// whether they made the river or were caught short of it.
struct DownpourNet: Equatable {
    var phase: UInt8 = 0
    var clock: Float = 0
    var riverLeft: Float = 0
    var winner: Int8 = -1
    var score: [UInt16] = [0, 0]
    var tally: [UInt16] = []
    var meter: [UInt8] = []
    var back: [UInt8] = []
    var picks: [UInt8] = []
    var flags: [UInt8] = []

    func encode(_ w: inout ByteWriter) {
        w.u8(phase)
        w.f32(clock)
        w.f32(riverLeft)
        w.i8(winner)
        w.u16(score.count > 0 ? score[0] : 0)
        w.u16(score.count > 1 ? score[1] : 0)
        w.u8(UInt8(clamping: tally.count))
        for v in tally.prefix(255) { w.u16(v) }
        w.u8(UInt8(clamping: meter.count))
        for i in 0..<Swift.min(meter.count, 255) {
            w.u8(meter[i])
            w.u8(i < back.count ? back[i] : 0)
            w.u8(i < picks.count ? picks[i] : 0)
            w.u8(i < flags.count ? flags[i] : 0)
        }
    }

    init() {}

    init(_ r: inout ByteReader) {
        phase = r.u8()
        clock = r.f32()
        riverLeft = r.f32()
        winner = r.i8()
        score = [r.u16(), r.u16()]
        for _ in 0..<Int(r.u8()) { tally.append(r.u16()) }
        for _ in 0..<Int(r.u8()) {
            meter.append(r.u8())
            back.append(r.u8())
            picks.append(r.u8())
            flags.append(r.u8())
        }
    }
}
