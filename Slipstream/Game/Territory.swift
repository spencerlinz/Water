import Foundation
import simd

/// What a match is about. A map with capture areas is fought over as territory; one without is the charge game.
enum GameMode {
    case charge, territory, royale
}

/// A piece of ground a team takes by standing in it with no enemy there, and can then come back to life in.
struct CaptureArea {
    var name: String
    var box: AABB
    /// The team that holds it when a round starts. The middle ones belong to nobody.
    var home: Team?
}

/// What a soldier carries in a territory match. Nobody buys anything: they pick one of these.
enum SoldierClass: Int, CaseIterable {
    case rifleman, submachineGunner, machineGunner, sniper

    var title: String {
        switch self {
        case .rifleman: return "RIFLEMAN"
        case .submachineGunner: return "SUBMACHINE GUNNER"
        case .machineGunner: return "MACHINE GUNNER"
        case .sniper: return "SNIPER"
        }
    }

    func primary(for team: Team) -> WeaponKind {
        switch self {
        case .rifleman: return WeaponDef.teamRifle(team)
        case .submachineGunner: return .smg
        case .machineGunner: return .machineGun
        case .sniper: return .marksman
        }
    }

    /// What each upgrade adds, in the order they come. Every class starts with its gun and a pistol and nothing else.
    static let upgrades = ["KEVLAR", "A FRAG GRENADE", "THE DESERT EAGLE", "A SECOND GRENADE"]

    func note(for team: Team) -> String {
        switch self {
        case .rifleman: return WeaponDef.def(primary(for: team)).name
        case .submachineGunner: return "MP5: fast, and it stays on target"
        case .machineGunner: return "M249 with a 100-round belt. Needs one upgrade first."
        case .sniper: return "Scoped rifle"
        }
    }
}

extension Game {
    var mode: GameMode { royale != nil ? .royale : map.areas.isEmpty ? .charge : .territory }

    /// Each team starts a territory match with a hundred points for every point the lobby's POINTS TO WIN is set to:
    /// 500 at 5, 1000 at 10.
    static let ticketsPerPoint = 100
    var startTickets: Float { Float(settings.pointsToWin * Game.ticketsPerPoint) }
    /// A team loses points every `ticketInterval` seconds for the areas the other team holds. There is no clock: the
    /// match lasts until one side has none left, or holds nothing.
    static let ticketInterval: Float = 10
    static let territoryRoundTime: Float = 0
    /// Seconds for one soldier alone to take an area. Each one more with them speeds it up, to three times as fast.
    static let captureTime: Float = 12
    /// The dead come back together, this often.
    static let waveTime: Float = 10
    /// A territory match is a few long rounds, not many short ones.
    static let territoryRoundsToWin = 1

    func team(owning area: Int) -> Team? { areaOwner.indices.contains(area) ? Team(rawValue: areaOwner[area]) : nil }

    /// Standing places in each area, and the areas as they are at the start of a round.
    func resetAreas() {
        areaOwner = map.areas.map { $0.home?.rawValue ?? -1 }
        areaProgress = map.areas.map { _ in 0 }
        areaCapturer = map.areas.map { _ in -1 }
        waveTimer = Game.waveTime
        tickets = [startTickets, startTickets]
    }

    func buildAreaPlaces() {
        guard let first = map.attackerSpawns.first else { return }
        let reachable = nav.reachable(from: first)
        var rng = SeededGenerator(seed: 91)
        areaPlaces = map.areas.map { nav.positions(in: $0.box, spacing: 1.9, allowed: reachable).shuffled(using: &rng) }
    }

    /// Gives a soldier what their class carries, new and full.
    func equip(_ s: Soldier) {
        let c = s.wantedClass
        s.soldierClass = c
        s.primary = nil
        let level = s.classLevel[c.rawValue]
        s.give(level >= 3 ? .heavyPistol : .pistol, draw: false)
        s.give(c.primary(for: s.team))
        s.drawT = 0
        s.armor = level >= 1 ? 100 : 0
        s.grenades = (level >= 2 ? 1 : 0) + (level >= 4 ? 1 : 0)
        // The work the gunsmith has done on the class's gun.
        s.mods[0] = s.classMods[c.rawValue]
        // And more rounds in the magazine for each upgrade, with as many magazines to follow as the gun always has.
        fitMagazine(s)
        s.mag[0] = s.magazineSize(of: 0)
        s.reserve[0] = Game.reserve(of: c, team: s.team, level: level)
    }

    /// The rounds a class's magazine holds at a level. Each upgrade adds a tenth of what the gun comes with; for the
    /// submachine gun it adds a third, so a fully upgraded one holds seventy.
    static func magazine(of c: SoldierClass, team: Team, level: Int) -> Int {
        let size = WeaponDef.def(c.primary(for: team)).magazine
        guard level > 0 else { return size }
        return size + Swift.max(1, c == .submachineGunner ? size * level / 3 : size * level / 10)
    }

    /// The rounds carried besides: the same number of magazines whatever size they have grown to.
    static func reserve(of c: SoldierClass, team: Team, level: Int) -> Int {
        let d = WeaponDef.def(c.primary(for: team))
        return d.reserve * magazine(of: c, team: team, level: level) / d.magazine
    }

    /// The class a soldier's main gun belongs to.
    private func classOfPrimary(_ s: Soldier) -> SoldierClass? {
        guard let gun = s.primary else { return nil }
        return SoldierClass.allCases.first { $0.primary(for: s.team) == gun }
    }

    /// Sets the size of a soldier's magazine from their class's upgrades. A client works this out for itself from
    /// what the host tells it of their progress.
    func fitMagazine(_ s: Soldier) {
        guard mode == .territory, let c = classOfPrimary(s) else {
            s.bigMagazine = 0
            return
        }
        let size = Game.magazine(of: c, team: s.team, level: s.classLevel[c.rawValue])
        s.bigMagazine = size == WeaponDef.def(c.primary(for: s.team)).magazine ? 0 : size
    }

    /// A kill hands the killer another magazine for their main gun, up to twice what they set out with.
    func resupply(_ s: Soldier) {
        guard s.alive, let c = classOfPrimary(s) else { return }
        let most = 2 * Game.reserve(of: c, team: s.team, level: s.classLevel[c.rawValue])
        s.reserve[0] = Swift.min(s.reserve[0] + s.magazineSize(of: 0), Swift.max(most, s.reserve[0]))
    }

    /// How long the dead watch themselves fall before anything else happens to them.
    static let deathWatch: Float = 2

    static let killPoints = 1
    /// Territory pays for the gunsmith too, if less a kill than a round-based match does.
    static let territoryKillPay = 150
    static let territoryCapturePay = 300
    static let capturePoints = 3
    /// What the next advance costs someone who has taken `taken` already: each one more than the last.
    static func advanceCost(taken: Int) -> Int { 3 + 2 * taken }

    func canAdvance(_ s: Soldier) -> Bool { s.xp >= Game.advanceCost(taken: s.advancesTaken) }

    func earn(_ s: Soldier, _ points: Int) {
        s.xp += points
        sendProgress(s)
    }

    private func spendAdvance(_ s: Soldier) {
        s.xp -= Game.advanceCost(taken: s.advancesTaken)
        s.advancesTaken += 1
    }

    func sendProgress(_ s: Soldier) {
        guard s.remoteControlled else { return }
        onNetEvent?(.progress(soldier: UInt8(s.id), xp: UInt16(clamping: s.xp), taken: UInt8(clamping: s.advancesTaken), unlocked: s.classUnlocked,
                              levels: s.classLevel.map { UInt8($0) }, mods: s.classMods.map { $0.packed }))
    }

    func hasClass(_ s: Soldier, _ c: SoldierClass) -> Bool { s.classUnlocked & (1 << UInt8(c.rawValue)) != 0 }

    /// Can they open this class now? The first is free, but not the machine gun, which also wants one upgrade made.
    func canUnlock(_ s: Soldier, _ c: SoldierClass) -> Bool {
        if hasClass(s, c) { return false }
        if c == .machineGunner && !s.classLevel.contains(where: { $0 > 0 }) { return false }
        return s.classUnlocked == 0 || canAdvance(s)
    }

    func canUpgrade(_ s: Soldier) -> Bool {
        hasClass(s, s.wantedClass) && s.classLevel[s.wantedClass.rawValue] < SoldierClass.upgrades.count && canAdvance(s)
    }

    /// A bot spends what it earns as it comes back: mostly on its own class, now and then on another.
    private func botAdvance(_ s: Soldier) {
        while canAdvance(s) {
            let other = SoldierClass.allCases.filter { canUnlock(s, $0) }.randomElement()
            if canUpgrade(s) && (other == nil || Int.random(in: 0..<3) > 0) {
                spendAdvance(s)
                s.classLevel[s.wantedClass.rawValue] += 1
            } else if let c = other {
                spendAdvance(s)
                s.classUnlocked |= 1 << UInt8(c.rawValue)
                s.wantedClass = c
            } else {
                break
            }
        }
    }

    /// A choice: 1 to 4 a class (taking it if they have it, opening it if they can); 5 the next upgrade for the class
    /// they are set to be; 11 and up the area to come back in (11 the first), 10 wherever is nearest the fighting.
    func chooseInTerritory(_ item: Int, for p: Soldier) -> Bool {
        if role == .client {
            // The host decides, and says what came of it.
            pendingBuy = item
            return true
        }
        if Game.decodeMod(item) != nil {
            guard buyMod(p, code: item) else { return false }
            if p === player { onSound?(.buy) }
            return true
        }
        if (1...SoldierClass.allCases.count).contains(item) {
            let c = SoldierClass(rawValue: item - 1)!
            if !hasClass(p, c) {
                guard canUnlock(p, c) else { return false }
                if p.classUnlocked != 0 { spendAdvance(p) }
                p.classUnlocked |= 1 << UInt8(c.rawValue)
            }
            p.wantedClass = c
        } else if item == 5 {
            guard canUpgrade(p) else { return false }
            spendAdvance(p)
            p.classLevel[p.wantedClass.rawValue] += 1
        } else if item >= 10 && item <= 10 + map.areas.count {
            // Only ground their team holds can be asked for.
            guard item == 10 || areaOwner[item - 11] == p.team.rawValue else { return false }
            p.spawnChoice = item - 11
        } else {
            return false
        }
        // Still standing where they started: they can change there and then. Otherwise it's for next time.
        if p.alive && phase == .freeze && item <= 5 { equip(p) }
        if p === player { onSound?(.buy) }
        sendProgress(p)
        if p.remoteControlled { onNetEvent?(.classChosen(soldier: UInt8(p.id), wanted: UInt8(p.wantedClass.rawValue), spawn: Int8(p.spawnChoice))) }
        return true
    }

    /// What a bot starts as. Nobody starts with the machine gun.
    func botClass() -> SoldierClass {
        switch Int.random(in: 0..<20) {
        case 0..<11: return .rifleman
        case 11..<17: return .submachineGunner
        default: return .sniper
        }
    }

    func enemiesInside(_ area: Int, of team: Team) -> Int {
        soldiers.filter { $0.alive && $0.team != team && map.areas[area].box.contains($0.pos) }.count
    }

    /// Where a soldier will come back: the area they picked on the map if their team still holds it, or else the one
    /// nearest the fighting.
    func chosenSpawn(for s: Soldier) -> Int? {
        if areaOwner.indices.contains(s.spawnChoice), areaOwner[s.spawnChoice] == s.team.rawValue { return s.spawnChoice }
        return spawnArea(for: s.team)
    }

    /// Points a team loses each tick for the number of areas the other side holds: one each up to three, then it
    /// gets steep, so that being overrun ends things quickly.
    static func drain(held: Int) -> Float {
        held >= 5 ? 50 : held == 4 ? 8 : Float(Swift.max(held, 0))
    }

    private func flat(_ i: Int, _ j: Int) -> Float {
        let d = map.areas[i].box.center - map.areas[j].box.center
        return length(float2(d.x, d.z))
    }

    /// The area a team's dead come back in: of theirs that the enemy isn't standing in, the one nearest ground still
    /// to take. Or their own end, if they asked and still hold it.
    func spawnArea(for team: Team, atBase: Bool = false) -> Int? {
        let mine = map.areas.indices.filter { areaOwner[$0] == team.rawValue }
        guard !mine.isEmpty else { return nil }
        if atBase, let home = mine.first(where: { map.areas[$0].home == team }) { return home }
        let targets = map.areas.indices.filter { areaOwner[$0] != team.rawValue }
        let safe = mine.filter { enemiesInside($0, of: team) == 0 }
        let pool = safe.isEmpty ? mine : safe
        guard !targets.isEmpty else { return pool.first }
        return pool.min { i, j in targets.map { flat(i, $0) }.min()! < targets.map { flat(j, $0) }.min()! }
    }

    /// The area a team would take next: the nearest to what it holds that it doesn't.
    func nextArea(for team: Team) -> Int? {
        let mine = map.areas.indices.filter { areaOwner[$0] == team.rawValue }
        let targets = map.areas.indices.filter { areaOwner[$0] != team.rawValue }
        guard !mine.isEmpty else { return targets.first }
        return targets.min { i, j in mine.map { flat(i, $0) }.min()! < mine.map { flat(j, $0) }.min()! }
    }

    private func bringBack(_ s: Soldier) {
        guard let area = chosenSpawn(for: s), !areaPlaces[area].isEmpty else { return }
        let enemies = soldiers.filter { $0.alive && $0.team != s.team }
        let taken = soldiers.filter { $0.alive && $0.team == s.team }
        // As far from the enemy as the area allows, and not on top of a friend.
        func score(_ p: float3) -> Float {
            let e = enemies.map { length($0.pos - p) }.min() ?? 100
            let f = taken.map { length($0.pos - p) }.min() ?? 100
            return Swift.min(e, 60) + (f < 1.2 ? -100 : 0) + randf(0, 6)
        }
        let place = areaPlaces[area].max { score($0) < score($1) }!
        let toward = map.areas[nextArea(for: s.team) ?? area].box.center - place
        let facing = length(float2(toward.x, toward.z)) > 1 ? atan2(-toward.x, -toward.z) : (s.team == .attackers ? map.attackerFacing : map.defenderFacing)
        if !s.isPlayer && !s.remoteControlled {
            botAdvance(s)
            botGunsmith(s, slot: 0, keep: 0)
        }
        // Someone who never chose comes back as a rifleman rather than as nothing.
        if s.classUnlocked == 0 { s.classUnlocked = 1; s.wantedClass = .rifleman }
        if !hasClass(s, s.wantedClass) { s.wantedClass = SoldierClass.allCases.first { hasClass(s, $0) } ?? .rifleman }
        s.resetForRound(at: place, facing: facing)
        equip(s)
        s.brain?.reset()
        onNetEvent?(.respawn(soldier: UInt8(s.id)))
    }

    func updateTerritory(dt: Float) {
        // Who is standing where.
        for (i, area) in map.areas.enumerated() {
            var inside = [0, 0]
            for s in soldiers where s.alive && area.box.contains(s.pos) { inside[s.team.rawValue] += 1 }
            let owner = areaOwner[i]
            let taker = inside[0] > 0 && inside[1] == 0 ? 0 : inside[1] > 0 && inside[0] == 0 ? 1 : -1
            if taker >= 0 && taker != owner {
                if areaCapturer[i] != taker {
                    areaCapturer[i] = taker
                    areaProgress[i] = 0
                }
                areaProgress[i] += dt / Game.captureTime * Float(Swift.min(inside[taker], 3))
                if areaProgress[i] >= 1 {
                    areaOwner[i] = taker
                    areaProgress[i] = 0
                    areaCapturer[i] = -1
                    statsAreasTaken += 1
                    for s in soldiers where s.alive && s.team.rawValue == taker && area.box.contains(s.pos) {
                        earn(s, Game.capturePoints)
                        pay(s, Game.territoryCapturePay, .areaTaken)
                        award(s, .capture)
                    }
                    let team = Team(rawValue: taker)!
                    killFeed.append(KillEntry(killer: team.name, killerTeam: team, victim: area.name, victimTeam: team, weapon: "took", headshot: false))
                    if killFeed.count > 6 { killFeed.removeFirst() }
                    onSound?(team == player.team ? .plantComplete : .bombBeep(player.pos))
                    onNetEvent?(.areaTaken(area: UInt8(i), team: UInt8(taker)))
                }
            } else if inside[0] > 0 && inside[1] > 0 {
                // Both there: nothing moves until one side is gone.
            } else if areaProgress[i] > 0 {
                areaProgress[i] = Swift.max(0, areaProgress[i] - dt / Game.captureTime * 1.5)
                if areaProgress[i] == 0 { areaCapturer[i] = -1 }
            }
        }
        // Someone killed in the last moments before a wave sees their fall out first, and follows it.
        for s in soldiers where !s.alive {
            s.deadFor += dt
            if s.missedWave && s.deadFor >= Game.deathWatch { bringBack(s) }
        }
        waveTimer -= dt
        if waveTimer <= 0 {
            waveTimer = Game.waveTime
            for s in soldiers where !s.alive {
                if s.deadFor >= Game.deathWatch { bringBack(s) } else { s.missedWave = true }
            }
        }
        for team in [Team.attackers, .defenders] where !areaOwner.isEmpty && areaOwner.allSatisfy({ $0 == team.rawValue }) {
            endRound(.captured(team))
            return
        }
        // Points drain for every area the other side holds.
        for team in [Team.attackers, .defenders] {
            let against = areaOwner.filter { $0 == team.other.rawValue }.count
            tickets[team.rawValue] = Swift.max(0, tickets[team.rawValue] - dt / Game.ticketInterval * Game.drain(held: against))
        }
        if tickets[0] <= 0 || tickets[1] <= 0 {
            endRound(.bledOut(tickets[0] > tickets[1] ? .attackers : .defenders))
        }
    }

    /// What the area a soldier is standing in is doing, for the screen: its index, and how far along its capture is.
    func areaAround(_ s: Soldier) -> Int? {
        guard s.alive else { return nil }
        return map.areas.firstIndex { $0.box.contains(s.pos) }
    }

    /// Where a bot should be: most press on to the next area, the rest hold the last one taken, and anyone near an
    /// area of theirs that the enemy is taking goes back for it.
    func areaGoal(for s: Soldier) -> Int? {
        let team = s.team
        var threatened: Int?
        var best = Float.greatestFiniteMagnitude
        for i in map.areas.indices where areaOwner[i] == team.rawValue && areaCapturer[i] == team.other.rawValue {
            let d = length(map.areas[i].box.center - s.pos)
            if d < 60 && d < best {
                best = d
                threatened = i
            }
        }
        if let t = threatened, s.id % 2 == 0 || best < 25 { return t }
        // One in five stays on the ground nearest the fight; the rest go for what isn't theirs, most for the nearest
        // and some for the next nearest, so that a team works on two places at once.
        if s.id % 5 == 4, let held = spawnArea(for: team) { return held }
        let targets = map.areas.indices.filter { areaOwner[$0] != team.rawValue }
            .sorted { length(map.areas[$0].box.center - s.pos) < length(map.areas[$1].box.center - s.pos) }
        guard !targets.isEmpty else { return spawnArea(for: team) }
        return targets[s.id % 3 == 0 && targets.count > 1 ? 1 : 0]
    }
}

/// The same shuffle every time, so that bots sharing out the places in an area agree on their order.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
