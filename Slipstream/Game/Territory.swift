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

/// What a soldier carries in a territory match. Nobody buys anything: they pick one of these, any of the four at any
/// time, and for the rifleman and the sniper which of their guns they take it with.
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

    /// The guns the class can be taken with. Choosing the class is choosing one of them.
    var guns: [WeaponKind] {
        switch self {
        case .rifleman: return [.rifle, .carbine]
        case .submachineGunner: return [.smg]
        case .machineGunner: return [.machineGun]
        case .sniper: return [.fal, .marksman, .fifty]
        }
    }

    /// Every class with each of its guns, as the loadout lists them: choice 1 is the first here.
    static let choices: [WeaponKind] = allCases.flatMap { $0.guns }

    /// Where a class gun is among the choices, which is also where the gunsmith's work on it is kept.
    static func choice(of gun: WeaponKind) -> Int? { choices.firstIndex(of: gun) }

    /// The class a gun is taken with. Each class gun belongs to one class.
    init?(gun: WeaponKind) {
        guard let c = SoldierClass.allCases.first(where: { $0.guns.contains(gun) }) else { return nil }
        self = c
    }

    /// What each upgrade adds, in the order they come. Every class starts with its gun and a pistol and nothing else.
    static let upgrades = ["KEVLAR", "A FRAG GRENADE", "THE DESERT EAGLE", "A SECOND GRENADE"]

    /// The loadout's name for a class taken with a gun: the gun is named where there is a choice of two.
    static func title(for gun: WeaponKind) -> String {
        guard let c = SoldierClass(gun: gun) else { return WeaponDef.def(gun).name }
        guard c.guns.count > 1 else { return c.title }
        let short: String
        switch gun {
        case .rifle: short = "AKM"
        case .carbine: short = "M4"
        case .fal: short = "FAL"
        case .marksman: short = "M62"
        case .fifty: short = ".50"
        default: short = WeaponDef.def(gun).name
        }
        return c.title + " - " + short
    }

    static func note(for gun: WeaponKind) -> String {
        switch gun {
        case .rifle: return "AKM rifle: hits hard, kicks hard, and a headshot kills."
        case .carbine: return "M4 carbine: accurate, with light recoil."
        case .smg: return "MP5: fast, and it stays on target."
        case .machineGun:
            return "M249, light to start: a \(WeaponDef.machineGun.magazine)-round belt. Upgrades bring it to the full \(Game.fullBelt), and \(Int(Game.fullMachineGunDamage)) a hit."
        case .fal: return "FN FAL: semi-automatic 7.62, two body shots. Takes the 6x scope at the gunsmith."
        case .marksman: return "M62 bolt-action, scoped: one body shot kills."
        case .fifty: return "AM-50 .50 cal: one hit kills, anywhere. Twelve rounds, two back a kill, loaded one at a time."
        default: return WeaponDef.def(gun).name
        }
    }
}

extension Soldier {
    /// Territory: the gun they will come back with, which says their class. Until they choose, the rifleman with their
    /// team's own rifle.
    var classGun: WeaponKind { wantedGun.flatMap { SoldierClass(gun: $0) == nil ? nil : $0 } ?? WeaponDef.teamRifle(team) }
    var wantedClass: SoldierClass { SoldierClass(gun: classGun) ?? .rifleman }
}

extension Game {
    var mode: GameMode { royale != nil ? .royale : map.areas.isEmpty ? .charge : .territory }

    /// Each team starts a territory match with a hundred points for every point the lobby's POINTS TO WIN is set to:
    /// 500 at 5, 1000 at 10.
    static let ticketsPerPoint = 100
    var startTickets: Float { Float(settings.pointsToWin * Game.ticketsPerPoint) }
    /// A team loses points only while the other side holds every area, `overrunDrain` of them every `ticketInterval`
    /// seconds; short of that, ground is worth what it is to fight from (where the dead come back). There is no clock: the
    /// match lasts until one side has none left.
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
        let gun = s.classGun
        let c = s.wantedClass
        s.soldierClass = c
        s.primary = nil
        let level = s.classLevel[c.rawValue]
        s.give(level >= 3 ? .heavyPistol : .pistol, draw: false)
        s.give(gun)
        s.drawT = 0
        s.armor = level >= 1 ? 100 : 0
        s.grenades = (level >= 2 ? 1 : 0) + (level >= 4 ? 1 : 0)
        // The work the gunsmith has done on the gun.
        s.mods[0] = SoldierClass.choice(of: gun).map { s.classGunMods[$0] } ?? GunMods()
        // And more rounds in the magazine for each upgrade, with as many magazines to follow as the gun always has.
        fitMagazine(s)
        s.mag[0] = s.magazineSize(of: 0)
        s.reserve[0] = Game.reserve(of: gun, level: level)
    }

    /// The M249 is light everywhere: a 50-round belt and 27 a hit. A machine gunner's upgrades make it the full gun:
    /// each of the four adds a quarter of the way to this belt, and the first brings it to this much a hit.
    static let fullBelt = 100
    static let fullMachineGunDamage: Float = 30

    /// The rounds a class gun's magazine holds at its class's level. Each upgrade adds a tenth of what the gun comes
    /// with; for the submachine gun it adds a third, so a fully upgraded one holds seventy.
    static func magazine(of gun: WeaponKind, level: Int) -> Int {
        let size = WeaponDef.def(gun).magazine
        // The .50's twelve rounds stay twelve.
        if gun.ownRounds { return size }
        if gun == .machineGun { return size + (fullBelt - size) * Swift.min(level, SoldierClass.upgrades.count) / SoldierClass.upgrades.count }
        guard level > 0 else { return size }
        return size + Swift.max(1, gun == .smg ? size * level / 3 : size * level / 10)
    }

    /// The rounds carried besides: the same number of magazines whatever size they have grown to.
    static func reserve(of gun: WeaponKind, level: Int) -> Int {
        let d = WeaponDef.def(gun)
        return d.reserve * magazine(of: gun, level: level) / d.magazine
    }

    /// What a class gun's hits are worth at its class's level, as a share of the gun's own: more only for the M249
    /// once the machine gunner has an upgrade.
    static func classDamage(of gun: WeaponKind, level: Int) -> Float {
        gun == .machineGun && level > 0 ? fullMachineGunDamage / WeaponDef.machineGun.damage : 1
    }

    /// The share of a gun's damage a soldier's hits do: in a territory match, what their class's level allows.
    func classDamage(_ s: Soldier, firing w: WeaponDef) -> Float {
        guard mode == .territory, let c = SoldierClass(gun: w.kind) else { return 1 }
        return Game.classDamage(of: w.kind, level: s.classLevel[c.rawValue])
    }

    /// The class a soldier's main gun belongs to.
    private func classOfPrimary(_ s: Soldier) -> SoldierClass? { s.primary.flatMap { SoldierClass(gun: $0) } }

    /// Sets the size of a soldier's magazine from their class's upgrades. A client works this out for itself from
    /// what the host tells it of their progress.
    func fitMagazine(_ s: Soldier) {
        guard mode == .territory, let gun = s.primary, let c = SoldierClass(gun: gun) else {
            s.bigMagazine = 0
            return
        }
        let size = Game.magazine(of: gun, level: s.classLevel[c.rawValue])
        s.bigMagazine = size == WeaponDef.def(gun).magazine ? 0 : size
    }

    /// A kill hands the killer another magazine for their main gun, up to twice what they set out with; the .50, whose
    /// every hit is a kill, two rounds, up to the seven it comes with to load.
    func resupply(_ s: Soldier) {
        guard s.alive, let gun = s.primary, let c = classOfPrimary(s) else { return }
        if gun.ownRounds {
            s.refillFifty(slot: 0)
            return
        }
        let most = 2 * Game.reserve(of: gun, level: s.classLevel[c.rawValue])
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
        onNetEvent?(.progress(soldier: UInt8(s.id), xp: UInt16(clamping: s.xp), taken: UInt8(clamping: s.advancesTaken),
                              levels: s.classLevel.map { UInt8($0) }, mods: s.classGunMods.map { $0.packed }))
    }

    /// The loadout's choices: 1 up to the number of class guns (`SoldierClass.choices`) a class and the gun it is taken
    /// with, then the next upgrade for the class they are set to be.
    static var upgradeChoice: Int { SoldierClass.choices.count + 1 }

    func canUpgrade(_ s: Soldier) -> Bool {
        s.classLevel[s.wantedClass.rawValue] < SoldierClass.upgrades.count && canAdvance(s)
    }

    /// A bot spends what it earns as it comes back: mostly on its own class; now and then it takes up another, with a
    /// gun of its choosing, and puts the advance into that instead.
    private func botAdvance(_ s: Soldier) {
        while canAdvance(s) {
            if !canUpgrade(s) || Int.random(in: 0..<4) == 0 {
                let others = SoldierClass.allCases.filter { $0 != s.wantedClass && s.classLevel[$0.rawValue] < SoldierClass.upgrades.count }
                guard let c = others.randomElement() else { break }
                s.wantedGun = Game.botGun(for: c)
            }
            guard canUpgrade(s) else { break }
            spendAdvance(s)
            s.classLevel[s.wantedClass.rawValue] += 1
        }
    }

    /// A choice: 1 to 7 a class and its gun (`SoldierClass.choices`), any of them at any time; 8 the next upgrade for
    /// the class they are set to be; 11 and up the area to come back in (11 the first), 10 wherever is nearest the fighting.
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
        if (1...SoldierClass.choices.count).contains(item) {
            p.wantedGun = SoldierClass.choices[item - 1]
        } else if item == Game.upgradeChoice {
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
        if p.alive && phase == .freeze && item <= Game.upgradeChoice { equip(p) }
        if p === player { onSound?(.buy) }
        sendProgress(p)
        if p.remoteControlled { onNetEvent?(.classChosen(soldier: UInt8(p.id), gun: UInt8(p.classGun.rawValue), spawn: Int8(p.spawnChoice))) }
        return true
    }

    /// What a bot starts as: a class, and which of its guns.
    func botChoice() -> WeaponKind {
        let c: SoldierClass
        switch Int.random(in: 0..<20) {
        case 0..<9: c = .rifleman
        case 9..<14: c = .submachineGunner
        case 14..<17: c = .sniper
        default: c = .machineGunner
        }
        return Game.botGun(for: c)
    }

    /// Which of a class's guns a bot takes it with: any, but a sniper only one time in five the .50.
    static func botGun(for c: SoldierClass) -> WeaponKind {
        if c == .sniper { return Int.random(in: 0..<5) == 0 ? .fifty : [.fal, .marksman].randomElement()! }
        return c.guns.randomElement()!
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

    /// What a team with no ground left loses each tick: 800 points are gone in eighty seconds of it.
    static let overrunDrain: Float = 100

    /// How long the dead of a team are out at the least, before a wave takes them back: longer the more ground the other
    /// side holds over theirs (four seconds an area, to twenty), which is what ground is for, and what lets a side driven
    /// to its last area be driven off it. With none left it is short again: they come back at their own end to break out.
    func outFor(_ team: Team) -> Float {
        let mine = areaOwner.filter { $0 == team.rawValue }.count, theirs = areaOwner.filter { $0 == team.other.rawValue }.count
        guard mine > 0, theirs - mine >= 2 else { return Game.deathWatch }
        return Swift.min(20, Float(theirs - mine) * 4)
    }

    /// How long until someone of a team, dead this long, is back.
    func backIn(_ team: Team, deadFor: Float) -> Float {
        var t = Swift.max(waveTimer, 0)
        while deadFor + t < outFor(team) { t += Game.waveTime }
        return t
    }

    /// The team that holds every area, if one does: the other's points are draining.
    var overrunning: Team? {
        guard let first = areaOwner.first, let team = Team(rawValue: first), areaOwner.allSatisfy({ $0 == first }) else { return nil }
        return team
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
        // With no ground left, at their own end, to take some back.
        let area = chosenSpawn(for: s)
        let places = area.map { areaPlaces[$0] } ?? (s.team == .attackers ? map.attackerSpawns : map.defenderSpawns)
        guard !places.isEmpty else { return }
        let enemies = soldiers.filter { $0.alive && $0.team != s.team }
        let taken = soldiers.filter { $0.alive && $0.team == s.team }
        // As far from the enemy as the area allows, and not on top of a friend.
        func score(_ p: float3) -> Float {
            let e = enemies.map { length($0.pos - p) }.min() ?? 100
            let f = taken.map { length($0.pos - p) }.min() ?? 100
            return Swift.min(e, 60) + (f < 1.2 ? -100 : 0) + randf(0, 6)
        }
        let place = places.max { score($0) < score($1) }!
        let toward = (nextArea(for: s.team) ?? area).map { map.areas[$0].box.center - place } ?? .zero
        let facing = length(float2(toward.x, toward.z)) > 1 ? atan2(-toward.x, -toward.z) : (s.team == .attackers ? map.attackerFacing : map.defenderFacing)
        if !s.isPlayer && !s.remoteControlled {
            botAdvance(s)
            botGunsmith(s, slot: 0, keep: 0)
        }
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
                if s.deadFor >= outFor(s.team) { bringBack(s) } else if s.deadFor < Game.deathWatch && outFor(s.team) <= Game.deathWatch { s.missedWave = true }
            }
        }
        // Points drain only from a side with no ground at all.
        if let team = overrunning?.other {
            tickets[team.rawValue] = Swift.max(0, tickets[team.rawValue] - dt / Game.ticketInterval * Game.overrunDrain)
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
        // All of it theirs: spread over it, the most of them where the other side will come back to.
        guard !targets.isEmpty else {
            let ends = team == .attackers ? map.defenderSpawns : map.attackerSpawns
            guard let end = ends.first else { return spawnArea(for: team) }
            let near = map.areas.indices.sorted { length(map.areas[$0].box.center - end) < length(map.areas[$1].box.center - end) }
            return near[[0, 1, 0, 2, 1, 3, 0, 2][s.id % 8] % near.count]
        }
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
