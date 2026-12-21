import Foundation
import simd

// Downpour (`MapID.austinDownpour`, `GameKind.downpour`): two outfits fight over downtown Austin under one storm, on
// foot and in mechs, until one of them has no lives left. It is Water's own: the storm over Austin will follow only one
// Rain home (BACKSTORY.md), so two districts' outfits fight under it until one of them is ground down.
//
// - Two sides, MIDLAND from the west and BRAZOS from the east, of people and bots (`Downpour.sides`). Each comes in on
//   foot at its own end of downtown, with the sidearm they chose in the lobby (the P9 or the HOWDAH; bots by lot), and
//   comes back `respawnTime` after it falls at one of its side's own buy stations, again and again, while its side has
//   lives. Everyone playing picks the station on the map, at the start and whenever they are down (`DownpourPick.swift`);
//   left to the host (and for bots), it is the one nearest the fight that no enemy is within `spawnClear` of
//   (`downpourSpawnStation`).
// - Each side has one count of lives for all of it (`DownpourState.lives`), `livesPerPlayer` for each one on it, for a
//   match of about `timeLimit`. Every one of theirs who goes down costs one; the hired guns cost none. The side out of
//   lives has lost the storm; at `timeLimit`, the side with fewer left has.
// - Money, as in the rest of Water: everyone starts with `startMoney` and keeps what they have from life to life. A
//   pilot down pays `pilotPay`, an enemy hired gun `gruntPay`, a mech wrecked `mechPay`, going down pays the fallen
//   `deathPay` toward what got them, and the storm pays everyone standing `trickle` every `trickleEvery` seconds. It is spent at the side's own buy stations (`DownpourShop.swift`):
//   three in its half to start (`stationSpots`) and mobile ones bought there, each costing twice the one before. The other
//   side's sell them nothing. What is bought is kept (`DownpourKit`): they come back with their guns, the gunsmith's
//   work on them, plate, grenades and the suit.
// - The garage: each one picks a mech kind and buys its marks while it stands in no street, then pays its price to
//   call it down. It hangs over the tallest tower in a bubble no one sees till they shoot it, then falls at 200 mph and
//   lands in smoke on what is under it (`SkyDrop.swift`), called out to everyone as it comes.
// - Hired guns: each side's own armed people (`Soldier.npc`, squad by side), up to a dozen a side, sent out only from
//   stations their side has paid (`DownpourStations.swift`), walking the east-west streets toward the other end and
//   shooting what they meet, rockets at mechs. Easy money; they come back too. A station can also be bought a shield
//   that never comes down: a safe place, nothing harming across it and no enemy getting in.
// - On foot they are quick: faster on their feet, higher off them and one jump more in the air (`downpourLegs`). A
//   mech can be fought for on foot: jump at its hull and Use (`Commandeer.swift`), and the pilot must fight them off
//   or lose it.
// - The river: when the storm is lost, the side that lost it has `escapeTime` to get to Lady Bird Lake. Nobody comes
//   back any more. Whoever reaches the water, on foot or in a mech, is away downriver; the winners hunt the rest.
//
// The host runs it all. A client is told the lives, the clock, each one's wait to come back, garages and stations bought, and who made
// the river (`DownpourNet`); the hired guns and the stations it builds from the seed and the map, as the royale's own are.

enum Downpour {
    /// Each side's lives: this many for each one on it, and never fewer than `minLives`.
    static let livesPerPlayer = 20
    static let minLives = 40
    /// Or the side with more left when the match has gone on this long.
    static let timeLimit: Float = 15 * 60
    /// Money: what everyone starts with, what a kill and a wreck pay, and the storm's pay to everyone standing.
    static let startMoney = 5000
    static let pilotPay = 2000
    static let gruntPay = 300
    static let mechPay = 3000
    static let trickle = 100
    /// What a pilot is paid for going down: enough, with what they have, to buy back at what keeps killing them.
    static let deathPay = 1000
    static let trickleEvery: Float = 5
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
    /// The buy stations each side starts with, three in its half (MIDLAND's west of Congress, BRAZOS's east): one at
    /// its end, two further up across the streets either side of the middle one. Each stands on the nearest open ground.
    /// They are where the side comes in (`downpourSpawn`), and the other side can't use them; more are bought.
    static let stationSpots: [float2] = [-1, 1].flatMap { (k: Float) in
        [float2(225 * k, -45), float2(110 * k, 40), float2(110 * k, -130)]
    }
    /// How far from the nearest enemy (a pilot, a mech) a station has to be to come back in at.
    static let spawnClear: Float = 50
    static let sides = ["MIDLAND", "BRAZOS"]
    /// How many on a side, people and bots together (the lobby's choice).
    static let sideRange = 2...12
    static let defaultSide = 6
    /// What a mech coming down on another does to it.
    static let crushMech: Float = 3000
    /// Lives left at which a side is told it is running out.
    static let livesLow = 5

    /// The river: the side that lost the storm has this long to make the lake.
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

    /// A side's lives at the start, for so many on it.
    static func lives(forSide n: Int) -> Int { Swift.max(minLives, n * livesPerPlayer) }

    static func side(_ s: Int) -> String { s >= 0 && s < sides.count ? sides[s] : "SIDE \(s + 1)" }
}

final class DownpourState {
    enum Phase: UInt8 { case fight, river, over }
    var phase = Phase.fight
    /// Each side's lives left, and what it started with.
    var lives = [0, 0]
    var livesStart = [0, 0]
    /// Seconds of fighting so far (the time limit goes by it).
    var clock: Float = 0
    /// Seconds until someone is back in, by soldier id.
    var back: [Int: Float] = [:]
    /// Seconds until a hired gun is back, by soldier id. On the host.
    var gruntBack: [Int: Float] = [:]
    /// The stations shielded and the stations hiring, by their place in the royale's list (`DownpourStations.swift`).
    var shields: Set<Int> = []
    var spawners: Set<Int> = []
    /// The station each hired gun out comes from, by soldier id, and each hiring station's wait to send the next. On the
    /// host.
    var gruntHome: [Int: Int] = [:]
    var spawnerT: [Int: Float] = [:]
    /// Blows the shields have stopped, to light them where they were struck.
    var shieldPings: [(station: Int, dir: float3, born: Float)] = []
    /// The side that won the storm, once it is won; nil after a draw.
    var winner: Int?
    /// The river's seconds still to go.
    var riverLeft: Float = 0
    /// Those of the losing side who made the river, and those caught short of it.
    var escaped: Set<Int> = []
    var caught: Set<Int> = []
    /// Each hired gun's street, and where its side's line has got to along it (x), by soldier id. On the host.
    var lane: [Int: Float] = [:]
    var line: [Int: Float] = [:]
    /// What each side has done to the other: hired guns down, pilots down, mechs wrecked. For the end and the log.
    var tally = [[0, 0, 0], [0, 0, 0]]
    /// Toward the storm's next pay. On the host.
    var payT: Float = 0
    /// What each has bought, to come back in with (`DownpourKit`), and the sidearm each starts with, by soldier id. On
    /// the host.
    var kits: [Int: DownpourKit] = [:]
    var startSidearm: [Int: WeaponKind] = [:]
    /// The kind each has in their garage, by soldier id (on a client, as the host has it), and the one this player has
    /// picked that the host hasn't confirmed yet.
    var picks: [Int: Mech.Kind] = [:]
    var pendingPick: Mech.Kind?
    /// What each has bought for each kind in the garage, by soldier id (on a client, the player's own, from the
    /// snapshot), and the garage's mech as the shop shows it (`Game.downpourGarage`).
    var bought: [Int: [Mech.Kind: Mech.Loadout]] = [:]
    var garage: [Int: Mech] = [:]
    /// The station each playing has picked to come in at, by soldier id (none: nearest the fight); the player's own pick
    /// on a client that the host hasn't confirmed yet (-1, nearest the fight), and when it was last asked for
    /// (`DownpourPick.swift`).
    var spawnAt: [Int: Int] = [:]
    var pendingSpawn: Int?
    var pendingSpawnSentAt: Float = -10
    /// Those playing not yet in since the match began: they come in when they pick, or after `Downpour.startWait`.
    var starting: Set<Int> = []
    /// How many mobile buy stations each has bought: the next costs twice the last.
    var stationsBought: [Int: Int] = [:]
    /// When each side last lost a life, as the match's clock had it (the screen flashes its count).
    var lostAt: [Float] = [-10, -10]
    var log: [String] = []

    /// The side ahead now (more lives left), nil on a tie.
    var leader: Int? { lives[0] == lives[1] ? nil : lives[0] > lives[1] ? 0 : 1 }
    var loser: Int? { winner.map { 1 - $0 } }
}

extension Game {
    var downpourMode: Bool { map.id == .austinDownpour }

    /// The quick legs everyone has in Downpour on their own feet (not the suit's, not the dead's, not the hired guns').
    @inline(__always) func downpourLegs(_ s: Soldier) -> Bool { map.id == .austinDownpour && !s.npc && s.zombie == nil && !s.kit.suit }

    // MARK: the start

    /// At the start, on every Mac: the storm's ground as the ring, no loot; the lives and the money; the hired guns of both sides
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
            s.money = Downpour.startMoney
        }
        for side in 0..<2 {
            let n = soldiers.filter { !$0.npc && $0.squad == side }.count
            d.lives[side] = Downpour.lives(forSide: n)
            d.livesStart[side] = d.lives[side]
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
        // The bots start with the P9 or the HOWDAH, half each; people with what they chose in the lobby, as it comes
        // (`Game.buy`, `Downpour.sidearmCode`).
        for s in soldiers where !s.npc && s.brain != nil { d.startSidearm[s.id] = Downpour.sidearms[s.id % 2] }
        for s in soldiers where !s.npc { downpourSpawn(s, d, first: true) }
        holdDownpourStart(d)
        d.log.append("downpour: \(soldiers.filter { !$0.npc }.count) pilots in 2 sides, \(soldiers.filter(\.npc).count) hired guns")
    }

    /// Whether `s` is someone playing (here or online), who picks where they come in, rather than a bot.
    func downpourPerson(_ s: Soldier) -> Bool { !s.npc && (s.remoteControlled || (s === player && !playerAutopilot)) }

    /// At the start, on the host: everyone playing held out until they pick where they come in (or `startWait` has
    /// gone by), and the bots at their own end (again, if a side was swapped for someone online).
    func holdDownpourStart(_ d: DownpourState) {
        guard role != .client else { return }
        for s in soldiers where !s.npc {
            if downpourPerson(s) {
                guard !d.starting.contains(s.id) else { continue }
                d.starting.insert(s.id)
                s.alive = false
                s.health = 0
                s.deadFor = 0
                s.pos = downpourFirstSpot(s)
                s.vel = .zero
                d.back[s.id] = Downpour.startWait
            } else if s.alive {
                s.pos = downpourFirstSpot(s)
                s.vel = .zero
            }
        }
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
                // Off the map till a station of theirs is paying them (`DownpourStations.swift`).
                benchGrunt(s)
                soldiers.append(s)
                characterIDs.append(look.id)
            }
        }
    }

    /// A hired gun in front of the station that sends it out (`DownpourStations.swift`), on the street nearest it, its
    /// line there, alive (without one, at its side's end on its own street). On the host.
    func downpourGruntIn(_ s: Soldier, _ d: DownpourState, spread: Float = 0) {
        let side = s.squad
        let base = Downpour.bases[side]
        var z = (d.lane[s.id] ?? Downpour.lanes[0]) + (Float(s.id % 3) - 1) * 3
        var x = base.x + (side == 0 ? -1 : 1) * spread * 4
        if let i = d.gruntHome[s.id], let r = royale, i < r.stations.count {
            let st = r.stations[i]
            let lane = Downpour.lanes.min { abs($0 - st.pos.z) < abs($1 - st.pos.z) } ?? st.pos.z
            d.lane[s.id] = lane
            let front = st.pos + float3(sin(st.yaw), 0, cos(st.yaw)) * 4
            let k = Float(s.id % 4)
            x = front.x + (side == 0 ? 1 : -1) * (1 + k)
            z = front.z + (k - 1.5) * 1.6
        }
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

    /// Someone in on foot, armed with all they have bought (`DownpourKit`): a bot the first time spread along their end;
    /// after, and everyone playing, at the station they picked or the one nearest the fighting but `spawnClear` from any
    /// enemy. On the host.
    func downpourSpawn(_ s: Soldier, _ d: DownpourState, first: Bool = false) {
        let at: float3
        var face = Downpour.center
        if first {
            at = downpourFirstSpot(s)
        } else if let st = downpourStation(for: s, d) {
            let front = float2(sin(st.yaw), cos(st.yaw))
            let side = float2(front.y, -front.x) * (Float(s.id % 5) - 2) * 1.4
            let p = float2(st.pos.x, st.pos.z) + front * 3.5 + side
            at = openFooting(near: float3(p.x, st.pos.y, p.y))
            face = float2(st.pos.x, st.pos.z) + front * 20
        } else {
            at = downpourFirstSpot(s)
        }
        let wasDead = !s.alive
        s.alive = true
        s.health = 100
        s.armor = 0
        s.deadFor = 0
        s.streak = 0
        let money = s.money
        let carrying = s.kit.mobileStation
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
        s.grenades = 0
        s.flashbangs = 0
        armFromDownpourKit(s, d)
        // A buy station they carried and never planted is still theirs.
        if carrying { s.kit.bag.add(.station, 1) }
        s.pos = at
        s.vel = .zero
        s.onGround = true
        let toward = face - float2(at.x, at.z)
        s.yaw = atan2(-toward.x, -toward.y)
        s.pitch = 0
        s.anim.reset()
        s.brain?.reset()
        d.back[s.id] = nil
        d.starting.remove(s.id)
        if wasDead { onNetEvent?(.respawn(soldier: UInt8(clamping: s.id))) }
    }

    /// Where the fighting is for `side`: the enemy pilots and mechs nearest its stations.
    private func downpourEnemies(of side: Int) -> [float2] {
        soldiers.filter { $0.alive && $0.squad != side && !$0.npc }.map { float2($0.pos.x, $0.pos.z) }
            + mechs.filter { !$0.wrecked && $0.squad != side && $0.landed }.map { float2($0.pos.x, $0.pos.z) }
    }

    /// The station of their own side's they come back in at: of those `spawnClear` from every enemy, the nearest to
    /// one (where the fighting is); with none clear, the furthest from them all.
    func downpourSpawnStation(for s: Soldier) -> BuyStation? {
        let side = Swift.min(Swift.max(s.squad, 0), 1)
        let mine = sideStations(side)
        guard !mine.isEmpty else { return nil }
        let enemies = downpourEnemies(of: side)
        func nearest(_ st: BuyStation) -> Float { enemies.map { length($0 - float2(st.pos.x, st.pos.z)) }.min() ?? 9999 }
        guard !enemies.isEmpty else {
            // Nobody about: the one nearest the middle.
            return mine.min { length(float2($0.pos.x, $0.pos.z) - Downpour.center) < length(float2($1.pos.x, $1.pos.z) - Downpour.center) }
        }
        // (A shielded one is always clear: nobody of theirs gets in, nor harms across it.)
        let clear = mine.filter { nearest($0) >= Downpour.spawnClear || stationShield(at: $0.pos + float3(0, 1, 0)) != nil }
        if let best = clear.min(by: { nearest($0) < nearest($1) }) { return best }
        return mine.max { nearest($0) < nearest($1) }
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

    // MARK: stations

    /// Downpour's buy stations (`Downpour.stationSpots`), each on the nearest open ground to its spot, facing up the
    /// middle. Made from the map alone, so every Mac in a match puts them in the same places.
    func placeDownpourStations(_ r: RoyaleState) {
        if let placed = world.buyStations {
            r.stations = placed
            return
        }
        r.stations.removeAll()
        for c in Downpour.stationSpots {
            for k in 0..<160 {
                let a = Float(k) * 2.39996, dd = k == 0 ? 0 : 3 + Float(k) * 1.6
                let q = c + float2(cos(a), sin(a)) * dd
                guard let p = openGround(q) else { continue }
                let face = Downpour.center - q
                r.stations.append(BuyStation(pos: p, yaw: length(face) > 1 ? atan2(face.x, face.y) : 0))
                break
            }
        }
        world.buyStations = r.stations
        for st in r.stations { world.addShotProp(BuyStation.shape(at: st)) }
    }

    /// The cheapest mech a station sells.
    var cheapestMech: Int { Mech.Kind.allCases.map(\.spec.price).min() ?? Mech.price }

    // MARK: kills

    /// Someone has died, on every Mac: noted for who the dead watch; on the host, the side's life, the tally and when they
    /// come back. (The kill itself is paid as any is: `Game.kill`.)
    func downpourDeath(_ v: Soldier, by killer: Soldier?, _ r: RoyaleState, _ d: DownpourState) {
        if !v.npc { noteRoyaleKill(v, by: killer) }
        guard role != .client else { return }
        let enemy = killer.map { $0.squad != v.squad } ?? false
        if v.npc {
            if enemy, let k = killer, d.phase == .fight, k.squad >= 0, k.squad < 2 { d.tally[k.squad][0] += 1 }
            if d.phase == .fight { d.gruntBack[v.id] = Downpour.gruntRespawn }
            return
        }
        if let m = mech(piloting: v) { leaveMech(v, m, ejected: true) }
        keepDownpourKit(v, d)
        if d.phase == .fight { pay(v, Downpour.deathPay, .fallen) }
        if enemy, let k = killer, d.phase == .fight, k.squad >= 0, k.squad < 2 { d.tally[k.squad][1] += 1 }
        switch d.phase {
        case .fight:
            // A life gone from their side; the last, and the storm is lost.
            let side = Swift.min(Swift.max(v.squad, 0), 1)
            d.lives[side] = Swift.max(0, d.lives[side] - 1)
            d.lostAt[side] = d.clock
            if d.lives[side] == 0 {
                endDownpourFight(r, d, winner: 1 - side)
            } else {
                d.back[v.id] = Downpour.respawnTime
            }
        case .river:
            // Nobody comes back now; one of the losers down short of the water is caught.
            if v.squad == d.loser { d.caught.insert(v.id) }
            d.back[v.id] = nil
        case .over: break
        }
    }

    /// A mech wrecked: paid, and counted, if it was the other side's. On the host.
    func downpourWrecked(_ m: Mech, by s: Soldier?) {
        guard role != .client, let s, s.squad != m.squad, let d = royale?.downpour, d.phase == .fight else { return }
        if s.squad >= 0 && s.squad < 2 { d.tally[s.squad][2] += 1 }
        pay(s, Downpour.mechPay, .kill)
    }

    // MARK: each step

    /// Each step: the clock, the storm's pay, the hired guns' line, everyone due back in; the river and the end. The clock
    /// runs on a client too, between snapshots.
    func updateDownpour(_ r: RoyaleState, _ d: DownpourState, dt: Float) {
        if d.phase == .fight { d.clock += dt }
        if d.phase == .river { d.riverLeft = Swift.max(0, d.riverLeft - dt) }
        d.shieldPings.removeAll { time - $0.born > Mech.bubblePingTime }
        if d.phase != .over { keepOutOfShields(r, d) }
        guard role != .client else { return }
        switch d.phase {
        case .fight:
            // The storm's pay, to everyone standing.
            d.payT += dt
            if d.payT >= Downpour.trickleEvery {
                d.payT -= Downpour.trickleEvery
                for s in soldiers where !s.npc && s.alive { pay(s, Downpour.trickle, .cash) }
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
                        downpourGruntIn(s, d)
                        onNetEvent?(.respawn(soldier: UInt8(clamping: s.id)))
                    }
                }
            }
            fillSpawners(r, d, dt: dt)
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

    /// The storm won (the other side out of lives, or behind at the time limit): the river begins for the other side, and nobody comes back any more. On the host.
    private func endDownpourFight(_ r: RoyaleState, _ d: DownpourState, winner: Int) {
        guard d.phase == .fight else { return }
        d.winner = winner
        d.phase = .river
        d.riverLeft = Downpour.escapeTime
        d.back.removeAll()
        d.gruntBack.removeAll()
        d.log.append(String(format: "%.0fs: %@ has the storm, %d lives to %d; %@ makes for the river", d.clock, Downpour.side(winner),
                            d.lives[winner], d.lives[1 - winner], Downpour.side(1 - winner)))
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
        d.log.append(String(format: "%.0fs: over, %d lives to %d; %d made the river, %d caught", d.clock, d.lives[0], d.lives[1], d.escaped.count, d.caught.count))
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
        let score = "\(Downpour.side(0)) \(d.lives[0])  -  \(d.lives[1]) \(Downpour.side(1))  LIVES LEFT"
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
        n.lives = d.lives.map { UInt16(clamping: $0) }
        n.livesStart = d.livesStart.map { UInt16(clamping: $0) }
        let people = soldiers.filter { !$0.npc }
        n.back = people.map { s in d.back[s.id].map { UInt8(clamping: Int(($0 * 10).rounded(.up)) + 1) } ?? 0 }
        n.flags = people.map { s in (d.escaped.contains(s.id) ? 1 : 0) | (d.caught.contains(s.id) ? 2 : 0) | (d.starting.contains(s.id) ? 4 : 0) }
        n.spawnAt = people.map { s in d.spawnAt[s.id].map { UInt8(clamping: $0) } ?? 255 }
        n.tally = d.tally.flatMap { $0 }.map { UInt16(clamping: $0) }
        // Each one's garage: the kind picked and what is bought for it; and how many stations they have bought.
        n.garage = people.map { s in
            let kind = d.picks[s.id] ?? .standard
            let l = d.bought[s.id]?[kind]
            return DownpourNet.Garage(kind: UInt8(Killstreak.index(of: kind)), features: UInt8(truncatingIfNeeded: l?.features.rawValue ?? 0),
                                      marks: l?.marks.raw ?? 0, stations: UInt8(clamping: d.stationsBought[s.id] ?? 0))
        }
        n.shields = d.shields.sorted().map { UInt8(clamping: $0) }
        n.spawners = d.spawners.sorted().map { UInt8(clamping: $0) }
        return n
    }

    func applyDownpourNet(_ n: DownpourNet, _ d: DownpourState) {
        let wasPhase = d.phase
        d.phase = DownpourState.Phase(rawValue: n.phase) ?? .fight
        if abs(n.clock - d.clock) > 1 { d.clock = n.clock } else { d.clock += (n.clock - d.clock) * 0.2 }
        d.riverLeft = n.riverLeft
        d.winner = n.winner >= 0 ? Int(n.winner) : nil
        for (i, v) in n.lives.enumerated() where i < 2 {
            // A life lost: the count flashes.
            if Int(v) < d.lives[i] { d.lostAt[i] = d.clock }
            d.lives[i] = Int(v)
        }
        for (i, v) in n.livesStart.enumerated() where i < 2 { d.livesStart[i] = Int(v) }
        for (i, v) in n.tally.enumerated() where i < 6 { d.tally[i / 3][i % 3] = Int(v) }
        let people = soldiers.filter { !$0.npc }
        d.escaped.removeAll()
        d.caught.removeAll()
        d.starting.removeAll()
        for (i, s) in people.enumerated() {
            if i < n.back.count { d.back[s.id] = n.back[i] == 0 ? nil : Float(Int(n.back[i]) - 1) / 10 }
            if i < n.flags.count {
                if n.flags[i] & 1 != 0 { d.escaped.insert(s.id) }
                if n.flags[i] & 2 != 0 { d.caught.insert(s.id) }
                if n.flags[i] & 4 != 0 { d.starting.insert(s.id) }
            }
            if i < n.spawnAt.count {
                let k = n.spawnAt[i] == 255 ? -1 : Int(n.spawnAt[i])
                d.spawnAt[s.id] = k >= 0 ? k : nil
                if s === player && d.pendingSpawn == k { d.pendingSpawn = nil }
            }
            if i < n.garage.count {
                let g = n.garage[i], kind = Killstreak.pick(Int(g.kind))
                d.picks[s.id] = kind
                d.bought[s.id, default: [:]][kind] = Mech.Loadout(features: Mech.Features(rawValue: Mech.Features.RawValue(g.features)), marks: Mech.Marks(raw: g.marks))
                d.stationsBought[s.id] = Int(g.stations)
                if s === player && d.pendingPick == kind { d.pendingPick = nil }
            }
        }
        // The stations shielded and hiring: a shield new here goes up with its light.
        let shields = Set(n.shields.map(Int.init))
        if let r = royale {
            for i in shields.subtracting(d.shields) where i < r.stations.count {
                effects.addLight(r.stations[i].pos + float3(0, 3, 0), color: HUD.downpourSide(stationSide(r.stations[i])).rgb3 * 8,
                                 radius: Downpour.shieldRadius * 3, life: 0.8)
            }
        }
        d.shields = shields
        d.spawners = Set(n.spawners.map(Int.init))
        if wasPhase == .fight && d.phase != .fight { downpourRiverBegins(d) }
    }
}

/// Downpour as the host has it (`DownpourState`): the phase, the clock, the river's, who won the storm, each side's lives
/// (and what it started with) and what it has done to the other, and for each one playing (in roster order) their wait
/// to come back, whether they made the river or were caught short of it or are not in yet at the start, and the station
/// they picked to come in at.
struct DownpourNet: Equatable {
    var phase: UInt8 = 0
    var clock: Float = 0
    var riverLeft: Float = 0
    var winner: Int8 = -1
    var lives: [UInt16] = [0, 0]
    var livesStart: [UInt16] = [0, 0]
    var tally: [UInt16] = []
    var back: [UInt8] = []
    var flags: [UInt8] = []
    /// Each one's station picked (255: nearest the fight), in roster order.
    var spawnAt: [UInt8] = []
    /// Each one's garage (in roster order): the kind picked (`Killstreak.kinds`), what is bought for it, and how many
    /// mobile stations they have bought.
    struct Garage: Equatable {
        var kind: UInt8
        var features: UInt8
        var marks: UInt16
        var stations: UInt8
    }
    var garage: [Garage] = []
    /// The stations shielded and hiring, by their place in the royale's list.
    var shields: [UInt8] = []
    var spawners: [UInt8] = []

    func encode(_ w: inout ByteWriter) {
        w.u8(phase)
        w.f32(clock)
        w.f32(riverLeft)
        w.i8(winner)
        for i in 0..<2 { w.u16(i < lives.count ? lives[i] : 0) }
        for i in 0..<2 { w.u16(i < livesStart.count ? livesStart[i] : 0) }
        w.u8(UInt8(clamping: tally.count))
        for v in tally.prefix(255) { w.u16(v) }
        w.u8(UInt8(clamping: back.count))
        for i in 0..<Swift.min(back.count, 255) {
            w.u8(back[i])
            w.u8(i < flags.count ? flags[i] : 0)
            w.u8(i < spawnAt.count ? spawnAt[i] : 255)
        }
        w.u8(UInt8(clamping: garage.count))
        for g in garage.prefix(255) { w.u8(g.kind); w.u8(g.features); w.u16(g.marks); w.u8(g.stations) }
        w.u8(UInt8(clamping: shields.count))
        for v in shields.prefix(255) { w.u8(v) }
        w.u8(UInt8(clamping: spawners.count))
        for v in spawners.prefix(255) { w.u8(v) }
    }

    init() {}

    init(_ r: inout ByteReader) {
        phase = r.u8()
        clock = r.f32()
        riverLeft = r.f32()
        winner = r.i8()
        lives = [r.u16(), r.u16()]
        livesStart = [r.u16(), r.u16()]
        for _ in 0..<Int(r.u8()) { tally.append(r.u16()) }
        for _ in 0..<Int(r.u8()) {
            back.append(r.u8())
            flags.append(r.u8())
            spawnAt.append(r.u8())
        }
        for _ in 0..<Int(r.u8()) { garage.append(Garage(kind: r.u8(), features: r.u8(), marks: r.u16(), stations: r.u8())) }
        for _ in 0..<Int(r.u8()) { shields.append(r.u8()) }
        for _ in 0..<Int(r.u8()) { spawners.append(r.u8()) }
    }
}
