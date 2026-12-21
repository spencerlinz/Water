import Foundation
import simd

// Mech Killstreak (`MapID.austinKillstreak`, `GameKind.mechKillstreak`): squads of mechs on big Austin, whole and open.
// No ring, no hexes, nothing on the ground to pick up and nobody on foot. Everyone picks one of the five mechs
// (`Killstreak.kinds`) and is always in one: a wreck kills its pilot, and nobody climbs out.
//
// A squad's streak is the enemy mechs it has wrecked since it was last wiped out. The first squad to `Killstreak.goal`
// wins. Someone who falls stays out, watching, for as long as a squadmate still stands, and the streak goes on. When
// the last of the squad goes down, the streak goes back to 0 and they all come back together `wipeRespawnTime`
// later, somewhere away from everyone else.
//
// The pick is changed with 1 to 6 (or the weapon key) at the start, while everyone stands still for
// `openingTime`, and while waiting to come back. A wreck pays its wrecker as ever (`wreckMech`); what they then
// buy for their mech at a station (a buy station's shop opens from the cockpit) comes back with them in that kind, a
// mark at a time (`MechMarks.swift`). Out, they can buy for the mech they'll come back in from where they watch
// (`killstreakGarage`), and a squadmate at a station can buy them back in there and then.
//
// The tidemark: a squad whose streak reaches `Killstreak.tidemark` is owed something for it even if it never gets to
// the goal. Wiped out after that, it comes back on the tide (`Mech.tide`): for that whole life every mech of theirs
// has every upgrade of its kind a mark higher than was bought, Mk IV included. Reaching the tidemark again on the
// tide, it has it again the life after.
//
// The host runs it all. A client is told the streaks, the opening's clock, who is waiting to come back and for how
// long, and what each has picked (`KillstreakNet`).

enum Killstreak {
    static let goal = 20
    /// A streak this long and the squad comes back from its next wipe-out on the tide.
    static let tidemark = 15
    /// What buying a squadmate back at a station costs.
    static let buyBackPrice = 2500
    /// The last of a squad down: all of them back together this long after, the streak at 0. (Until then the fallen
    /// wait, with no clock.)
    static let wipeRespawnTime: Float = 10
    /// At the start everyone stands still in their mech this long, to pick another.
    static let openingTime: Float = 10
    /// The picks, in the order of the keys 1 to 7 (`GameView.killstreakPickKeys`).
    static let kinds: [Mech.Kind] = [.standard, .anvil, .sylvara, .cleric, .phasm, .seeker, .raijin]
    /// The buy code (`Game.buy`) that picks a kind: this plus its place in `kinds`. How a client tells the host.
    static let pickCode = 240
    /// How many squads a match may have (the lobby's choice).
    static let squadsRange = 2...16
    static let defaultSquads = 6
    /// A squad brought back after a wipe comes in at least this far from any enemy mech, if there is such a place.
    static let clearance: Float = 160
    /// The places to come in at: one every so many metres over the map, open and on mech ground.
    static let spawnSpacing: Float = 45
    /// At the start the squads come in no further than this from the middle of the city, so the first fight is half a
    /// minute's walk away even for a GABRIEL: about 640 m with six squads.
    static func startReach(squads: Int) -> Float { 100 + 90 * Float(squads) }
    /// What an enemy mech wrecked pays everyone in the squad that wrecked it, waiting to come back or not.
    static let squadPay = 1000
    /// And the one who wrecked it on top: this, and `streakStep` more for each they've wrecked since they last died.
    static let wreckPay = 1000
    static let streakStep = 100
    /// The wrecker's own pay for their `n`th wreck since they last died (counting this one).
    static func wreckerPay(streak n: Int) -> Int { wreckPay + streakStep * Swift.max(n - 1, 0) }

    static func pick(_ i: Int) -> Mech.Kind { kinds[Swift.min(Swift.max(i, 0), kinds.count - 1)] }
    static func index(of k: Mech.Kind) -> Int { kinds.firstIndex(of: k) ?? 0 }
}

final class KillstreakState {
    /// Each squad's streak now, by squad.
    var streak: [Int]
    /// The longest each squad has had.
    var best: [Int]
    /// How often each squad has been wiped out.
    var wipes: [Int]
    /// Seconds until someone comes back, by soldier id: only once their whole squad is down. (The fallen of a squad
    /// that still stands wait with none.)
    var back: [Int: Float] = [:]
    /// The squads that were wiped out and are waiting to come back together.
    var regrouping: Set<Int> = []
    /// The kind each will come in next, by soldier id: on a client, as the host has it.
    var picks: [Int: Mech.Kind] = [:]
    /// On a client: the kind this player has picked that the host hasn't confirmed yet, and when it was last sent.
    var pendingPick: Mech.Kind?
    var pendingSentAt: Float = -10
    /// The upgrades each has bought for each kind, by soldier id, to come back with. (On a client, only what those who
    /// are out have for the kind they've picked, to show in the shop.)
    var bought: [Int: [Mech.Kind: Mech.Loadout]] = [:]
    /// The mech each was last in, as it was, by soldier id: what stands on show at the end (`RoyaleShowcase`). Kept on
    /// every Mac from what is on the map.
    var last: [Int: LastMech] = [:]

    struct LastMech {
        var kind: Mech.Kind
        var loadout: Mech.Loadout
        var tide: Bool
    }

    /// The mech each who is out will come back in, as the shop shows it (`Game.killstreakGarage`): not on the map.
    var garage: [Int: Mech] = [:]
    /// The squads whose streak has reached the tidemark since they were last wiped out, and those on the tide now.
    var marked: Set<Int> = []
    var riding: Set<Int> = []
    /// When each squad was last seen all together again after a wipe-out (a client is told of that and of their coming
    /// back in no fixed order).
    var regroupedAt: [Int: Float] = [:]
    /// The opening's seconds still to go: everyone stands still until it is over.
    var opening: Float = Killstreak.openingTime
    var winner: Int?
    /// On the host: open places on the map to come in at (`findKillstreakSpawns`).
    var spawns: [float3] = []
    var log: [String] = []

    init(squads: Int) {
        streak = Array(repeating: 0, count: squads)
        best = Array(repeating: 0, count: squads)
        wipes = Array(repeating: 0, count: squads)
    }

    /// Whether a squad's mechs come in on the tide the next time they come in: known for sure once it is wiped out, and
    /// till then as things stand.
    func tideNext(_ squad: Int) -> Bool { regrouping.contains(squad) ? riding.contains(squad) : marked.contains(squad) }

    func streak(of squad: Int) -> Int { squad >= 0 && squad < streak.count ? streak[squad] : 0 }

    /// What `s` will come in next, as their own screen shows it (their own pick at once, before the host has it).
    func pick(of s: Soldier, isPlayer: Bool) -> Mech.Kind { (isPlayer ? pendingPick : nil) ?? picks[s.id] ?? .standard }

    /// The squad with the longest streak now (the lowest number on a tie), and that streak.
    var leader: (squad: Int, streak: Int)? {
        guard let i = streak.indices.max(by: { streak[$0] < streak[$1] || (streak[$0] == streak[$1] && $0 > $1) }) else { return nil }
        return (i, streak[i])
    }
}

extension Game {
    var killstreakMode: Bool { map.id.kind == .mechKillstreak }

    /// The match is on and everyone is held still for the opening.
    var killstreakOpening: Bool { (royale?.killstreak?.opening ?? 0) > 0 }

    /// Whether `s` can change their pick now: in the opening, or while they're out, until the match is won.
    func killstreakChoosing(_ s: Soldier) -> Bool {
        guard let k = royale?.killstreak, k.winner == nil, !matchOver else { return false }
        return k.opening > 0 || !s.alive
    }

    // MARK: the start

    /// At the start, on every Mac: no ring, no loot; on the host, everyone in their mech, squads spread over the map.
    func startKillstreak(_ r: RoyaleState) {
        let k = KillstreakState(squads: r.squadCount)
        r.killstreak = k
        r.phase = .live
        r.shipT = 1
        // No ring: the whole city is safe.
        r.stages = []
        r.radius = 100_000
        r.fromRadius = r.radius
        r.nextRadius = r.radius
        r.damage = 0
        for s in soldiers {
            s.kit.aboard = false
            s.kit.dropTarget = nil
            // Bots pick by what they like; people as they did last time (the player's from their settings, the
            // others' when it arrives).
            k.picks[s.id] = isHuman(s) ? (s === player ? Killstreak.pick(settings.killstreakMech) : .standard) : botMechPick(s)
        }
        guard role != .client else { return }
        findKillstreakSpawns(r, k)
        placeKillstreakSquads(r, k)
    }

    /// Everyone in their mech, each squad in turn as far as can be from those already placed. On the host, at the
    /// start; online again once everyone is in the squad they asked for (`setupRoyaleOnline`), the first mechs gone.
    func placeKillstreakSquads(_ r: RoyaleState, _ k: KillstreakState) {
        mechs.removeAll()
        for s in soldiers {
            s.mechID = nil
            if s.remoteControlled { k.picks[s.id] = .standard }
        }
        // Not out at the corners of the city (minutes apart at a GABRIEL's walk): within reach of the middle, further
        // out the more squads there are.
        let mid = (r.layout.playable.min + r.layout.playable.max) * 0.5
        let half = Swift.min(r.layout.playable.max.x - r.layout.playable.min.x, r.layout.playable.max.z - r.layout.playable.min.z) * 0.5
        let reach = Swift.min(Swift.max(Killstreak.startReach(squads: r.squadCount), 350), half)
        let near = k.spawns.filter { length(float2($0.x - mid.x, $0.z - mid.z)) <= reach }
        var placed: [float2] = []
        for squad in 0..<r.squadCount {
            let members = soldiers.filter { $0.squad == squad && !$0.npc }
            guard !members.isEmpty else { continue }
            let centre = farthestSpawn(k, from: placed, r, among: near.count >= r.squadCount * 4 ? near : nil)
            placed.append(float2(centre.x, centre.z))
            for s in members { deployMech(s, near: centre, k) }
        }
        k.log.append("the streak begins: \(r.squadCount) squads of \(r.squadSize), \(k.spawns.count) places to come in at")
    }

    /// A kind a bot likes: mostly the all-rounders, now and then one of the others.
    /// The kind `s` will come in next, as their own screen has it.
    func mechPick(of s: Soldier) -> Mech.Kind { royale?.killstreak?.pick(of: s, isPlayer: s === player) ?? .standard }

    func botMechPick(_ s: Soldier) -> Mech.Kind {
        let roll = Float(UInt(bitPattern: (s.id + 7) &* 2654435761) % 1000) / 1000
        return roll < 0.24 ? .standard : roll < 0.4 ? .anvil : roll < 0.53 ? .cleric : roll < 0.65 ? .seeker : roll < 0.76 ? .raijin : roll < 0.88 ? .phasm : .sylvara
    }

    /// Open mech ground over the map, on a grid, away from water and out of the buildings.
    private func findKillstreakSpawns(_ r: RoyaleState, _ k: KillstreakState) {
        let a = r.layout.playable
        let sp = Mech.Kind.cleric.spec
        var x = a.min.x + 30
        while x < a.max.x - 30 {
            var z = a.min.z + 30
            while z < a.max.z - 30 {
                defer { z += Killstreak.spawnSpacing }
                let y = mechGround(float3(x, 200, z))
                let p = float3(x, y, z)
                guard world.waterLevel(x, z).map({ $0 < y + 0.5 }) ?? true else { continue }
                guard r.mechNav?.passable(p) != false, !mechBlocked(p, sp) else { continue }
                if world.raycast(origin: p + float3(0, sp.height + 0.2, 0), dir: float3(0, 1, 0), maxT: 60) != nil { continue }
                k.spawns.append(p)
            }
            x += Killstreak.spawnSpacing
        }
    }

    /// Of the places to come in at, the one furthest from all of `from`; the middle of the map if there are none.
    private func farthestSpawn(_ k: KillstreakState, from: [float2], _ r: RoyaleState, among: [float3]? = nil) -> float3 {
        let spawns = among ?? k.spawns
        guard !spawns.isEmpty else {
            let c = (r.layout.playable.min + r.layout.playable.max) * 0.5
            return float3(c.x, mechGround(float3(c.x, 200, c.z)), c.z)
        }
        guard !from.isEmpty else { return spawns[r.rng.int(spawns.count)] }
        var bestAt = spawns[0], bestD: Float = -1
        // A little of the draw in it, so a squad isn't always sent to the same corner.
        for p in spawns {
            let d = from.map { length(float2(p.x, p.z) - $0) }.min() ?? 0
            let score = d * (0.85 + 0.15 * r.rng.float())
            if score > bestD { bestD = score; bestAt = p }
        }
        return bestAt
    }

    /// Where a squad wiped out comes back: a place at least `clearance` from every enemy mech, as far as can be had
    /// from them with a little of the draw; failing that, the furthest from them there is.
    private func regroupSpawn(_ squad: Int, _ k: KillstreakState, _ r: RoyaleState) -> float3 {
        let enemies = mechs.filter { !$0.wrecked && $0.squad != squad }.map { float2($0.pos.x, $0.pos.z) }
        guard !enemies.isEmpty, !k.spawns.isEmpty else { return farthestSpawn(k, from: enemies, r) }
        let clear = k.spawns.filter { p in enemies.allSatisfy { length(float2(p.x, p.z) - $0) >= Killstreak.clearance } }
        if !clear.isEmpty {
            // Not right out at the edge either: among those clear, nearer the middle of the fighting.
            let mid = enemies.reduce(float2.zero, +) / Float(enemies.count)
            let near = clear.sorted { length(float2($0.x, $0.z) - mid) < length(float2($1.x, $1.z) - mid) }
            return near[r.rng.int(Swift.min(near.count, 6))]
        }
        return farthestSpawn(k, from: enemies, r)
    }

    /// Somewhere open for a mech of `kind` near `centre`: on its ground, not in water, under open sky and not onto
    /// another mech. Nil if there is nowhere for some way round.
    func killstreakSpot(near centre: float3, kind: Mech.Kind) -> float3? {
        let sp = kind.spec
        for k in 0..<200 {
            let a = Float(k) * 2.39996, d: Float = k == 0 ? 0 : 8 + Float(k) * 0.6
            let q = float2(centre.x, centre.z) + float2(cos(a), sin(a)) * d
            let y = mechGround(float3(q.x, centre.y + 4, q.y))
            guard abs(y - centre.y) < 6, world.waterLevel(q.x, q.y).map({ $0 < y + 0.5 }) ?? true else { continue }
            let p = float3(q.x, y, q.y)
            guard !mechBlocked(p, sp) else { continue }
            if world.raycast(origin: p + float3(0, sp.height + 0.2, 0), dir: float3(0, 1, 0), maxT: 60) != nil { continue }
            if mechs.contains(where: { !$0.wrecked && length(float2($0.pos.x - p.x, $0.pos.z - p.z)) < $0.spec.radius + sp.radius + 2 }) { continue }
            return p
        }
        return nil
    }

    /// A new mech's number, one that no mech still about shares on the wire (where it goes in a byte).
    func freshMechID() -> Int {
        repeat { mechSerial += 1 } while mechs.contains { $0.id & 255 == mechSerial & 255 }
        return mechSerial
    }

    /// Puts someone in a mech of the kind they picked near `centre`, whole and with what they bought for that kind
    /// before, and alive if they weren't (with their squad, or bought back by a squadmate at a station). On the host.
    @discardableResult
    func deployMech(_ s: Soldier, near centre: float3, _ k: KillstreakState) -> Mech? {
        let kind = k.picks[s.id] ?? .standard
        // Up on something with no room round it (a squadmate on a roof): the nearest open place to come in at instead.
        let fallback = k.spawns.min { length_squared($0 - centre) < length_squared($1 - centre) }
        let at = killstreakSpot(near: centre, kind: kind) ?? fallback.flatMap { killstreakSpot(near: $0, kind: kind) } ?? fallback ?? centre
        let wasDead = !s.alive
        s.alive = true
        s.health = 100
        s.armor = 0
        s.deadFor = 0
        s.primary = nil
        s.launcher = nil
        s.hasSidearm = false
        s.mag = [0, 0, 0]
        s.reserve = [0, 0, 0]
        s.grenades = 0
        s.flashbangs = 0
        let money = s.money
        s.kit = RoyaleKit()
        s.kit.aboard = false
        s.money = money
        s.scoped = false
        s.reloadT = 0
        s.cooldown = 0
        s.grenadeInHand = 0
        s.blind = 0
        s.deaf = 0
        s.hurtFlash = 0
        s.lastHitFrom = nil
        s.crouch = 0
        s.lockMech = nil
        s.lockT = 0
        s.motion = Motion()
        s.pos = at
        s.vel = .zero
        s.onGround = true
        // Facing the middle of the map, where the fighting is.
        let mid = (royale?.layout.playable.min ?? .zero) * 0.5 + (royale?.layout.playable.max ?? .zero) * 0.5
        let yaw = atan2(-(mid.x - at.x), -(mid.z - at.z))
        s.yaw = yaw
        s.pitch = 0
        let m = Mech(id: freshMechID(), owner: s.id, squad: s.squad, at: at, yaw: yaw, kind: kind)
        m.dropT = 0
        if let l = k.bought[s.id]?[kind] {
            m.features.formUnion(l.features)
            m.marks = l.marks
        }
        // Bought back, they come in as their squad is; with the squad, as it comes back.
        m.tide = k.riding.contains(s.squad)
        m.health = m.maxHealth
        m.dashes = m.dashCharges
        if m.isPhasm {
            m.phasm.clusters = m.clusterCarry
            m.phasm.ammo = m.pistolRounds
        }
        mechs.append(m)
        boardMech(s, m)
        // Ready at once: the opening holds everyone still anyway.
        m.embarkT = 1
        s.anim.reset()
        s.brain?.reset()
        k.back[s.id] = nil
        k.garage[s.id] = nil
        if wasDead {
            onNetEvent?(.respawn(soldier: UInt8(clamping: s.id)))
            killstreakBackIn(s)
        }
        return m
    }

    /// For a bot in Mech Killstreak with nobody in sight: where the nearest enemy mech is, to go after it.
    func killstreakQuarry(for s: Soldier, from p: float3) -> float3? {
        guard royale?.killstreak != nil else { return nil }
        return mechs.filter { !$0.wrecked && $0.squad != s.squad && $0.pilot != nil }.min { length_squared($0.pos - p) < length_squared($1.pos - p) }?.pos
    }

    // MARK: picking

    /// Someone picks the kind they'll come in next; in the opening, the mech they stand in is swapped for one at
    /// once. On the host (a client's pick comes as a buy code, `Killstreak.pickCode`).
    @discardableResult
    func pickKillstreakMech(_ s: Soldier, _ kind: Mech.Kind) -> Bool {
        guard let r = royale, let k = r.killstreak, k.winner == nil else { return false }
        k.picks[s.id] = kind
        guard role != .client, k.opening > 0, s.alive, let m = mech(piloting: s), m.kind != kind else { return true }
        // (A client drops the old one as it goes from the snapshot's mechs, `applyMechNet`.)
        let at = m.pos
        leaveMech(s, m, ejected: false)
        mechs.removeAll { $0 === m }
        deployMech(s, near: at, k)
        return true
    }

    /// An enemy mech wrecked by `s`, its pilot already dead (so `s.streak` counts this one): $1000 to each of their
    /// squad, and to them their own on top, growing with each wreck since they last died. On the host.
    func payKillstreakWreck(_ s: Soldier) {
        for mate in soldiers where mate.squad == s.squad && !mate.npc { pay(mate, Killstreak.squadPay, .squadKill) }
        pay(s, Killstreak.wreckerPay(streak: s.streak), .streakKill)
    }

    /// A feature (or its next mark) bought for their mech: kept, to come back with in that kind. On the host.
    func noteKillstreakUpgrade(_ s: Soldier, _ m: Mech) {
        guard let k = royale?.killstreak, m.owner == s.id else { return }
        k.bought[s.id, default: [:]][m.kind] = Mech.Loadout(features: m.features, marks: m.marks)
    }

    // MARK: buying while out

    /// The mech someone who is out will come back in, as things stand: the kind they've picked, with what they've bought
    /// for it, on the tide if their squad comes back on it. Nil for anyone still in, or with the match not on. It
    /// stands nowhere: it's for the shop to show and sell upgrades for.
    func killstreakGarage(_ s: Soldier) -> Mech? {
        guard let k = royale?.killstreak, k.winner == nil, !matchOver, k.opening <= 0, !s.alive, !s.npc else { return nil }
        let kind = k.pick(of: s, isPlayer: s === player)
        let m: Mech
        if let g = k.garage[s.id], g.kind == kind {
            m = g
        } else {
            m = Mech(id: -1, owner: s.id, squad: s.squad, at: .zero, yaw: 0, kind: kind)
            m.dropT = 0
            k.garage[s.id] = m
        }
        let l = k.bought[s.id]?[kind]
        m.features = Mech.startingFeatures(kind).union(l?.features ?? [])
        m.marks = l?.marks ?? Mech.Marks()
        m.tide = k.tideNext(s.squad)
        m.health = m.maxHealth
        return m
    }

    /// The mech the shop sells someone upgrades for: the one they pilot or own, or out in Mech Killstreak the one
    /// they'll come back in.
    /// In Downpour, always the one in their garage (`DownpourShop.swift`).
    func shopMech(_ s: Soldier) -> Mech? { downpourMode ? downpourGarage(s) : killstreakGarage(s) ?? upgradeMech(s) }

    /// A bot out in Mech Killstreak spends what it has before it comes back, as a person can: a mark or two, the
    /// cheapest first. On the host.
    private func killstreakBotShops(_ s: Soldier) {
        for _ in 0..<2 {
            guard let row = royaleShop(for: s).filter({ $0.item.mechFeature != nil && $0.price <= s.money }).min(by: { $0.price < $1.price }),
                  royaleBuy(row.code, s) else { return }
        }
    }

    // MARK: kills and deaths

    /// An enemy mech wrecked by someone of `squad`: the squad's streak goes up, and at the goal they have won. On the
    /// host.
    func creditKillstreak(_ squad: Int) {
        guard let r = royale, let k = r.killstreak, k.winner == nil, squad >= 0, squad < k.streak.count else { return }
        k.streak[squad] += 1
        k.best[squad] = Swift.max(k.best[squad], k.streak[squad])
        if k.streak[squad] == Killstreak.tidemark && k.marked.insert(squad).inserted {
            k.log.append(String(format: "%.0fs: squad %d reaches the tidemark", r.time, squad))
            killstreakTidemark(squad)
        }
        if k.streak[squad] >= Killstreak.goal { endKillstreak(winner: squad, r, k) }
    }

    /// Someone has died (in a wreck), on every Mac: noted for who the dead watch; on the host, when they come back.
    func killstreakDeath(_ v: Soldier, by killer: Soldier?, _ r: RoyaleState, _ k: KillstreakState) {
        noteRoyaleKill(v, by: killer)
        guard role != .client, k.winner == nil else { return }
        if let m = mech(piloting: v) {
            leaveMech(v, m, ejected: true)
            if !m.wrecked { wreckMech(m, by: killer) }
        }
        let squad = v.squad
        // A squadmate still stands: out until they're all down, with no clock.
        if soldiers.contains(where: { $0.squad == squad && $0.alive && !$0.npc }) {
            k.back[v.id] = nil
            return
        }
        // The last of the squad down: the streak is gone, and they all come back together.
        if k.streak(of: squad) > 0 {
            k.log.append(String(format: "%.0fs: squad %d wiped out at a streak of %d", r.time, squad, k.streak(of: squad)))
        }
        if squad >= 0 && squad < k.streak.count {
            k.streak[squad] = 0
            k.wipes[squad] += 1
            // Wiped out having reached the tidemark: they come back on the tide.
            if k.marked.remove(squad) != nil {
                k.riding.insert(squad)
                k.log.append(String(format: "%.0fs: squad %d comes back on the tide", r.time, squad))
            } else {
                k.riding.remove(squad)
            }
        }
        k.regrouping.insert(squad)
        for s in soldiers where s.squad == squad && !s.npc { k.back[s.id] = Killstreak.wipeRespawnTime }
    }

    /// Each step: the opening's clock and, on the host, everyone whose wait is over back in.
    func updateKillstreak(_ r: RoyaleState, _ k: KillstreakState, dt: Float) {
        k.opening = Swift.max(0, k.opening - dt)
        for m in mechs {
            guard let p = m.pilot, m.trance <= 0 else { continue }
            k.last[p] = KillstreakState.LastMech(kind: m.kind, loadout: Mech.Loadout(features: m.features, marks: m.marks), tide: m.tide)
        }
        guard role != .client, k.winner == nil else { return }
        var due: [Soldier] = []
        for (id, t) in k.back {
            let left = t - dt
            k.back[id] = left
            if left <= 0, let s = soldier(id), !s.alive { due.append(s) } else if left <= 0 { k.back[id] = nil }
        }
        guard !due.isEmpty else { return }
        due.sort { $0.id < $1.id }
        // Only a squad wiped out comes back, all of it at one place.
        var centres: [Int: float3] = [:]
        for s in due {
            if !isHuman(s) { killstreakBotShops(s) }
            let c = centres[s.squad] ?? regroupSpawn(s.squad, k, r)
            centres[s.squad] = c
            deployMech(s, near: c, k)
        }
        for squad in centres.keys where !soldiers.contains(where: { $0.squad == squad && !$0.alive && !$0.npc }) { k.regrouping.remove(squad) }
    }

    /// The match won: placed by streak now, then best streak. On the host.
    private func endKillstreak(winner: Int, _ r: RoyaleState, _ k: KillstreakState) {
        k.winner = winner
        r.winnerSquad = winner
        let order = (0..<r.squadCount).sorted { a, b in
            (k.streak(of: a), k.best[a], -a) > (k.streak(of: b), k.best[b], -b)
        }
        for (i, squad) in order.enumerated() {
            for s in soldiers where s.squad == squad { s.kit.placement = i + 1 }
        }
        k.back.removeAll()
        r.squadsLeft = 1
        r.phase = .ended
        r.endedAt = r.time
        matchOver = true
        phase = .ended
        k.log.append(String(format: "%.0fs: squad %d reaches a streak of %d and wins", r.time, winner, Killstreak.goal))
        showKillstreakResult(k)
    }

    /// The banner as the match ends, on the host and on a client alike.
    func showKillstreakResult(_ k: KillstreakState) {
        guard let w = k.winner, let me = player else { return }
        let names = soldiers.filter { $0.squad == w && !$0.npc }.map(\.name)
        if w == me.squad {
            banner = royale?.solo == true ? "YOU WIN" : "YOUR SQUAD WINS"
            bannerColor = float4(1, 0.82, 0.3, 1)
        } else {
            banner = royale?.solo == true ? "\(names.first?.uppercased() ?? "SOMEONE") WINS" : "SQUAD \(w + 1) WINS"
            bannerColor = float4(1, 0.45, 0.4, 1)
        }
        bannerSub = "A streak of \(Killstreak.goal) mechs" + (royale?.solo == true || names.isEmpty ? "" : ": " + names.joined(separator: ", "))
    }

    /// Someone is back in, on every Mac (a client from the `respawn` event): they and their squad are told.
    func killstreakBackIn(_ v: Soldier) {
        guard let me = player, v.squad == me.squad, let k = royale?.killstreak else { return }
        // With the squad wiped out, or bought back by a squadmate while it still stood.
        let wiped = k.regrouping.contains(v.squad) || time - (k.regroupedAt[v.squad] ?? -100) < 2 || royale?.solo == true
        if !wiped {
            royaleNotice = v === me
                ? RoyaleNotice(title: "BOUGHT BACK", sub: "A squadmate paid to bring you back. The streak goes on.")
                : RoyaleNotice(title: "\(v.name.uppercased()) IS BACK", sub: "Bought back at a station. The streak goes on.")
            if v === me { onSound?(.roundStart) }
            return
        }
        if v === me {
            // Only a squad wiped out comes back, so the streak is at 0.
            let fresh = royale?.solo == true ? "The streak starts again from 0. First to \(Killstreak.goal) in a row wins."
                : "Your squad is back together. The streak starts again from 0."
            royaleNotice = k.riding.contains(me.squad)
                ? RoyaleNotice(title: "BACK IN ON THE TIDE", sub: "Every upgrade a mark higher this life, Mk IV included. \(fresh)")
                : RoyaleNotice(title: "BACK IN", sub: fresh)
            onSound?(.roundStart)
        }
    }

    /// A squad's streak has reached the tidemark: the player is told, if it is theirs (on a client, from the snapshot).
    func killstreakTidemark(_ squad: Int) {
        guard let me = player, squad == me.squad, royale?.killstreak?.winner == nil else { return }
        royaleNotice = RoyaleNotice(title: "TIDEMARK",
                                    sub: "A streak of \(Killstreak.tidemark): if you're \(royale?.solo == true ? "wrecked" : "wiped out") before \(Killstreak.goal), you come back on the tide, every upgrade a mark higher.")
        onSound?(.roundStart)
    }

    // MARK: online

    func killstreakNet(_ k: KillstreakState) -> KillstreakNet {
        var n = KillstreakNet()
        n.opening = k.opening
        n.streak = k.streak.map { UInt8(clamping: $0) }
        n.best = k.best.map { UInt8(clamping: $0) }
        n.winner = Int8(clamping: k.winner ?? -1)
        let people = soldiers.filter { !$0.npc }
        n.picks = people.map { UInt8(Killstreak.index(of: k.picks[$0.id] ?? .standard)) }
        // Tenths of a second, to 25 s; 0 for nobody waiting.
        n.back = people.map { s in k.back[s.id].map { UInt8(clamping: Int(($0 * 10).rounded(.up)) + 1) } ?? 0 }
        // Damage done this match, in tens (the host alone counts it: `damageMech`, `hurtByMech`).
        n.damage = people.map { UInt16(clamping: Int(($0.matchDamage / 10).rounded())) }
        func bits(_ s: Set<Int>) -> UInt32 { s.reduce(0) { $1 < 32 ? $0 | (1 << UInt32($1)) : $0 } }
        n.regrouping = bits(k.regrouping)
        n.marked = bits(k.marked)
        n.riding = bits(k.riding)
        // What each who is out has for the kind they've picked, for their shop.
        for (i, s) in people.enumerated() where !s.alive && i < 255 {
            let kind = k.picks[s.id] ?? .standard
            guard let l = k.bought[s.id]?[kind] else { continue }
            n.kits.append(KillstreakNet.Kit(person: UInt8(i), kind: kind.rawValue, features: l.features.rawValue, marks: l.marks.raw))
        }
        return n
    }

    func applyKillstreakNet(_ n: KillstreakNet, _ k: KillstreakState) {
        k.opening = n.opening
        for (i, v) in n.streak.enumerated() where i < k.streak.count { k.streak[i] = Int(v) }
        for (i, v) in n.best.enumerated() where i < k.best.count { k.best[i] = Int(v) }
        k.winner = n.winner >= 0 ? Int(n.winner) : nil
        let people = soldiers.filter { !$0.npc }
        for (i, s) in people.enumerated() {
            if i < n.picks.count {
                let kind = Killstreak.pick(Int(n.picks[i]))
                k.picks[s.id] = kind
                if s === player && k.pendingPick == kind { k.pendingPick = nil }
            }
            if i < n.back.count { k.back[s.id] = n.back[i] == 0 ? nil : Float(Int(n.back[i]) - 1) / 10 }
            if i < n.damage.count { s.matchDamage = Float(n.damage[i]) * 10 }
        }
        func squads(_ b: UInt32) -> Set<Int> { Set((0..<32).filter { b & (1 << UInt32($0)) != 0 }) }
        let regrouping = squads(n.regrouping), marked = squads(n.marked)
        for squad in k.regrouping.subtracting(regrouping) { k.regroupedAt[squad] = time }
        k.regrouping = regrouping
        let reached = marked.subtracting(k.marked)
        k.marked = marked
        k.riding = squads(n.riding)
        for squad in reached { killstreakTidemark(squad) }
        for kit in n.kits where Int(kit.person) < people.count {
            guard let kind = Mech.Kind(rawValue: kit.kind) else { continue }
            k.bought[people[Int(kit.person)].id, default: [:]][kind] = Mech.Loadout(features: Mech.Features(rawValue: kit.features), marks: Mech.Marks(raw: kit.marks))
        }
    }
}

/// Mech Killstreak as the host has it (`KillstreakState`): the opening's clock, each squad's streak and best, the
/// winner, and for each soldier in the match (in roster order) their pick, how long until they're back and the damage
/// they've done.
struct KillstreakNet: Equatable {
    var opening: Float = 0
    var streak: [UInt8] = []
    var best: [UInt8] = []
    var winner: Int8 = -1
    var picks: [UInt8] = []
    var back: [UInt8] = []
    /// Each one's damage done this match, in tens.
    var damage: [UInt16] = []
    var regrouping: UInt32 = 0
    /// The squads whose streak has reached the tidemark, and those on the tide, a bit each.
    var marked: UInt32 = 0
    var riding: UInt32 = 0
    /// What someone who is out (by their place in roster order) has bought for the kind they've picked.
    struct Kit: Equatable {
        var person: UInt8
        var kind: UInt8
        var features: UInt8
        var marks: UInt16
    }
    var kits: [Kit] = []

    func encode(_ w: inout ByteWriter) {
        w.f32(opening)
        w.i8(winner)
        w.u32(regrouping)
        w.u8(UInt8(clamping: streak.count))
        for (i, v) in streak.prefix(255).enumerated() { w.u8(v); w.u8(i < best.count ? best[i] : 0) }
        w.u8(UInt8(clamping: picks.count))
        for (i, v) in picks.prefix(255).enumerated() { w.u8(v); w.u8(i < back.count ? back[i] : 0); w.u16(i < damage.count ? damage[i] : 0) }
        w.u32(marked)
        w.u32(riding)
        w.u8(UInt8(clamping: kits.count))
        for k in kits.prefix(255) { w.u8(k.person); w.u8(k.kind); w.u8(k.features); w.u16(k.marks) }
    }

    init() {}

    init(_ r: inout ByteReader) {
        opening = r.f32()
        winner = r.i8()
        regrouping = r.u32()
        for _ in 0..<Int(r.u8()) { streak.append(r.u8()); best.append(r.u8()) }
        for _ in 0..<Int(r.u8()) { picks.append(r.u8()); back.append(r.u8()); damage.append(r.u16()) }
        marked = r.u32()
        riding = r.u32()
        for _ in 0..<Int(r.u8()) { kits.append(Kit(person: r.u8(), kind: r.u8(), features: r.u8(), marks: r.u16())) }
    }
}
