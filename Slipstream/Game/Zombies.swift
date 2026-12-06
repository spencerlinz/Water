import Foundation
import simd

// Zombie mode: one squad of up to 15 (people, and bots for the rest) holds out at night on Timberfall against waves of
// the dead. It runs as a battle royale with one squad (`RoyaleState.zombies`): the royale's kit, loot, buy station,
// knockdowns and revives, with no ship, no ring and no other squads. The squad starts in the lodge's yard with only a
// pistol each, and no guns lie about: they come from the dead, better from the tougher ones (`Zombies.drops`). The
// first wave comes after a breather to loot and buy. Each wave is bigger than the last, and its dead faster,
// tougher, harder-hitting and cleverer: the first shamble straight at whoever is nearest; later ones go round the
// cabins on the grid the bots use, come at the squad from the sides, and pick off whoever is alone, hurt or down. Runners,
// brutes and lurkers join the rotters as the waves go on. A wave ends when its last one is down: a breather follows,
// and the squad's fallen come back at the lodge. The night ends when nobody in the squad is left standing or down.
//
// The dead are soldiers too, `npc`, each in a squad of its own: a pool of them is made at the start, the same on every
// Mac from the match's seed (so a client knows each one's kind), and kept dead until the host sends one in. The host
// runs the waves and the dead (`ZombieBrain.swift`); a client sees them in the snapshots like anyone else, and the
// wave's state in `ZombieNet`.

/// What one of the dead can leave when it goes down (`Zombies.drops`).
enum ZombieDrop: Hashable {
    case gun(WeaponKind), rounds, patch, medpack, cell, battery, frag
}

enum ZombieKind: Int, CaseIterable {
    /// Slow and many: they shamble.
    case rotter
    /// Lean and quick: they run flat out from the third wave.
    case runner
    /// Big and slow, hard to put down, and a swipe that knocks you back: from the fourth.
    case brute
    /// Quick and clever from the start: comes round the side for whoever is alone or down. From the fifth.
    case lurker

    var name: String {
        switch self {
        case .rotter: return "Rotter"
        case .runner: return "Runner"
        case .brute: return "Brute"
        case .lurker: return "Lurker"
        }
    }

    /// At the first wave; later waves take more (`Zombies.healthScale`).
    var health: Float {
        switch self {
        case .rotter: return 70
        case .runner: return 50
        case .brute: return 420
        case .lurker: return 90
        }
    }

    /// Metres a second on open ground, at the first wave (`Zombies.speedScale`).
    var speed: Float {
        switch self {
        case .rotter: return 1.7
        case .runner: return 5.4
        case .brute: return 2.5
        case .lurker: return 4.1
        }
    }

    /// What one swipe takes off, at the first wave (`Zombies.clawScale`).
    var claw: Float {
        switch self {
        case .rotter: return 12
        case .runner: return 9
        case .brute: return 34
        case .lurker: return 16
        }
    }

    /// How far its swipe reaches, from where it stands to where its target stands.
    var reach: Float { self == .brute ? 2.0 : 1.45 }
    /// Seconds between swipes.
    var swingEvery: Float {
        switch self {
        case .rotter: return 1.25
        case .runner: return 0.9
        case .brute: return 1.8
        case .lurker: return 1.0
        }
    }

    /// What putting one down pays.
    var bounty: Int {
        switch self {
        case .rotter: return 50
        case .runner: return 75
        case .brute: return 300
        case .lurker: return 125
        }
    }

    /// How big it is drawn: a brute stands a head taller and broader.
    var scale: Float {
        switch self {
        case .rotter: return 1
        case .runner: return 0.96
        case .brute: return 1.24
        case .lurker: return 1.02
        }
    }

    /// The first wave it comes in.
    var firstWave: Int {
        switch self {
        case .rotter: return 1
        case .runner: return 3
        case .brute: return 4
        case .lurker: return 5
        }
    }
}

/// What one of the dead is, and how this one moves and hits, set as the host sends it in.
struct ZombieTraits {
    let kind: ZombieKind
    var speed: Float
    var claw: Float
    /// 0 a shambler, straight at whoever is nearest; 1 goes round, flanks and picks the weakest.
    var smarts: Float = 0

    init(kind: ZombieKind) {
        self.kind = kind
        speed = kind.speed
        claw = kind.claw
    }
}

/// One of the dead's mind, on the host (`ZombieBrain.swift`). `swinging` is sent, and so known on a client too.
struct ZombieMind {
    var target = -1
    var retargetT: Float = 0
    var path: [float3] = []
    var pathIndex = 0
    var pathFor = float3.zero
    var pathT: Float = 0
    /// Seeing its target straight ahead with nothing between, checked a few times a second.
    var direct = false
    var losT: Float = 0
    /// Until its next swipe; and until the swipe under way lands (0 none).
    var swingT: Float = 0
    var hitT: Float = 0
    /// A swipe under way, for its pose: on the host while `hitT` runs and a moment after, on a client from the snapshot.
    var swinging = false
    /// Which way it comes round (-1 left, 1 right, 0 straight in), and how far out.
    var flank: Float = 0
    /// Time since it last got closer to its target, for giving up on one stuck behind something.
    var bestDistance: Float = .greatestFiniteMagnitude
    var stuckT: Float = 0
    var hopT: Float = 0
    /// Climbing (`ZombieBrain`): seconds left of a leap at a wall, held square to it; and how long it has been pushing
    /// into something on the ground without getting anywhere.
    var climbT: Float = 0
    var pushT: Float = 0
    /// How high whoever it is after is, when they are above it with no way up to them (a roof, a rock): high enough, at
    /// a wall it goes up it like a spider (`Movement.spiderSlice`). Out of mind otherwise.
    var climbTo: Float = -.greatestFiniteMagnitude
    /// Whoever it is after up on something (a roof, a rock): the foot of it it goes up from, the nearest of the places
    /// to (`zombieClimbFeet`), and the way into the wall there; until it looks again.
    var climbFoot: float3?
    var climbInto = float3.zero
    var climbFootT: Float = 0
    /// How far into its climbing pose it is shown, 0 to 1 (`PresenterZombies`): hands up the wall, then on the ledge.
    var climbShown: Float = 0
    /// Since it went down, for using its place in the pool again.
    var deadT: Float = 0
    /// A little sway in its walk, its own.
    var phase: Float = 0
    /// The drawing's own (`PresenterZombies.swift`), on every Mac: how far through the swipe it shows (1 for none),
    /// with which arm, and the jerk it is in the middle of and when the next comes.
    var swipeShown: Float = 1
    var swipeSide: Float = 1
    var wasSwinging = false
    var jerk = float3.zero
    var jerkT: Float = 0
    /// Its sounds' own (`ZombieNoise.swift`), on every Mac: until its next cry (below 0 not yet set), whether it was up
    /// and swinging when last heard, when a swipe under way lands, how far it has walked since its last footfall and
    /// which foot, where it was, and how many times it has cried out.
    var noiseT: Float = -1
    var heardUp = false
    var heardSwing = false
    var clawDue: Float = 0
    var stride: Float = 0
    var foot = 0
    var heardAt: float3?
    var cries = 0
}

enum ZombiePhase: UInt8 {
    /// Between waves (and before the first): loot, buy, heal.
    case breather
    case wave
    /// The squad is gone.
    case over
}

/// The night so far: on the host its whole state, on a client what `ZombieNet` says.
final class ZombieState {
    var wave = 0
    var phase = ZombiePhase.breather
    /// The phase last heard (`ZombieNoise.swift`): a wave coming or put down sounds once.
    var heardPhase: ZombiePhase?
    /// Seconds left of the breather.
    var timer: Float = Zombies.firstBreather
    /// This wave's dead still to come, and all of them.
    var toSpawn = 0
    var waveTotal = 0
    /// This wave's still to put down: those to come and those about. A client has it from the host.
    var left = 0
    var waveKilled = 0
    var killed = 0
    var spawnT: Float = 0
    /// How many the squad was made for.
    let squadSize: Int
    let camp: float3
    /// Where the dead may come from: open ground all round the forest (on the host).
    var spawnPoints: [float3] = []
    /// The host's own dice, so the dead don't move anyone else's.
    var rng: SeededRandom
    /// Path searches left this step.
    var pathsLeft = 0
    /// Each of the squad up on top of something, the places to go up to them from (`zombieClimbFeet`), found for
    /// where they stood, shared by all the dead after them.
    var climbFeet: [Int: (at: float3, feet: [(foot: float3, into: float3)])] = [:]
    var waveStart: Float = 0
    var endedAt: Float = 0
    /// What the player has been told: the wave and phase it was about.
    var toldWave = -1
    var toldPhase = ZombiePhase.over
    // For the headless report.
    var log: [String] = []
    var waveTimes: [(wave: Int, total: Int, seconds: Float, standing: Int)] = []
    var statsFlanked = 0
    var statsPaths = 0
    var statsSwipes = 0
    var statsClaws = 0
    var statsGunDrops = 0
    /// Everything the dead left, with how good each was.
    var statsDrops: [(grade: Float, drop: ZombieDrop)] = []
    var statsClimbs = 0
    var statsUnstuck = 0
    var statsBotKills = 0
    var statsPeopleKills = 0
    /// The fastest, toughest and cleverest sent in each wave, by wave.
    var statsWave: [Int: (speed: Float, health: Float, claw: Float, smarts: Float, kinds: Set<Int>)] = [:]

    init(squadSize: Int, camp: float3, seed: UInt64) {
        self.squadSize = squadSize
        self.camp = camp
        rng = SeededRandom(seed: seed ^ 0xDEAD_0B0D_1E5)
    }
}

/// Zombie mode's numbers.
enum Zombies {
    /// The dead kept in a match: never more about at once. Slots by kind: rotters first, then runners, brutes, lurkers.
    static let pool = 48
    static let slots: [ZombieKind: Range<Int>] = [.rotter: 0..<26, .runner: 26..<38, .brute: 38..<42, .lurker: 42..<48]
    static func kind(ofSlot k: Int) -> ZombieKind { slots.first { $0.value.contains(k) }?.key ?? .rotter }

    static let firstBreather: Float = 30
    static let breather: Float = 20
    /// Seconds one of the dead lies before its place in the pool is used again.
    static let corpseTime: Float = 7
    static let wavePay = 400
    /// How good one of the dead is, 0 to 2, for what it leaves when it goes down: 0 the first rotters and runners, 1 the
    /// tough (brutes as they come, lurkers a wave or so on, everyone further into the night), 2 the elite (brutes from
    /// about the seventh wave are most of the way there; the rest only very late). Each wave adds a tenth.
    static func grade(_ kind: ZombieKind, wave w: Int) -> Float {
        let base: Float
        switch kind {
        case .rotter: base = 0
        case .runner: base = 0.15
        case .lurker: base = 0.55
        case .brute: base = 1.0
        }
        return Swift.min(2, base + 0.1 * Float(Swift.max(0, w - 1)))
    }

    /// How often one of the dead leaves something: two times in five at the bottom, always at the top.
    static func dropChance(grade g: Float) -> Float { Swift.min(1, 0.4 + 0.3 * g) }

    /// What the dead leave, in parts of a hundred, at grade 0, 1 and 2 (in between, between the two). Anything can come
    /// from any of them, but the first leave mostly Desert Eagles, shield cells, patch kits and rounds; the tough, AKs and
    /// M4s; the elite, machine guns, FALs and marksman rifles, with shield packs and med packs. A gun comes with a box of
    /// its rounds. Each column adds up to 100.
    static let drops: [(drop: ZombieDrop, common: Float, tough: Float, elite: Float)] = [
        (.gun(.heavyPistol), 20, 6, 1),
        (.cell, 18, 7, 3),
        (.patch, 18, 5, 1),
        (.rounds, 23.5, 12, 6),
        (.medpack, 3, 3, 7),
        (.battery, 2, 3, 7),
        (.frag, 3, 2, 6),
        (.gun(.smg), 4, 6, 1),
        (.gun(.rifle), 2.5, 19.5, 8),
        (.gun(.carbine), 2.5, 19.5, 8),
        (.gun(.marksman), 1, 5, 6),
        (.gun(.fal), 1, 7, 10),
        (.gun(.machineGun), 1, 4, 22),
        (.gun(.fifty), 0.5, 1, 14),
    ]

    /// Each drop's chance at grade `g`, out of 100.
    static func dropWeights(grade g: Float) -> [(drop: ZombieDrop, weight: Float)] {
        let g = Swift.max(0, Swift.min(2, g))
        return drops.map { d in
            (d.drop, g <= 1 ? d.common + (d.tough - d.common) * g : d.tough + (d.elite - d.tough) * (g - 1))
        }
    }

    /// The drop a roll of 0..<1 lands on at grade `g`.
    static func drop(grade g: Float, roll: Float) -> ZombieDrop {
        let w = dropWeights(grade: g)
        var left = roll * w.reduce(0) { $0 + $1.weight }
        for d in w {
            left -= d.weight
            if left < 0 { return d.drop }
        }
        return w.last!.drop
    }

    /// How many come in wave `w` for a squad of `n`.
    static func total(wave w: Int, squad n: Int) -> Int {
        Int(((4 + 3 * Float(w)) * (0.7 + 0.12 * Float(n))).rounded())
    }

    /// The most about at once.
    static func cap(wave w: Int, squad n: Int) -> Int { Swift.min(pool, 6 + 2 * w + 3 * n) }

    static func speedScale(wave w: Int) -> Float { Swift.min(1.55, 1 + 0.055 * Float(w - 1)) }
    static func healthScale(wave w: Int) -> Float { 1 + 0.14 * Float(w - 1) }
    static func clawScale(wave w: Int) -> Float { Swift.min(2.2, 1 + 0.08 * Float(w - 1)) }
    static func smarts(wave w: Int) -> Float { Swift.min(1, Float(w - 1) / 8) }

    /// Each kind's share of a wave.
    static func mix(wave w: Int) -> [(ZombieKind, Float)] {
        let runner: Float = w >= 3 ? Swift.min(0.35, 0.08 * Float(w - 2)) : 0
        let brute: Float = w >= 4 ? Swift.min(0.12, 0.03 * Float(w - 3)) : 0
        let lurker: Float = w >= 5 ? Swift.min(0.2, 0.05 * Float(w - 4)) : 0
        return [(.rotter, 1 - runner - brute - lurker), (.runner, runner), (.brute, brute), (.lurker, lurker)]
    }
}

extension Game {
    /// Zombie mode is the map's (`MapID.timberfallNight`).
    var zombieMode: Bool { map.id.kind == .zombies }

    /// The dead's pool, made at the start of a match in place of the map's people: the same on every Mac.
    func placeZombies(_ r: RoyaleState) {
        if let first = soldiers.firstIndex(where: { $0.npc }) {
            soldiers.removeSubrange(first...)
            if characterIDs.count > first { characterIDs.removeSubrange(first...) }
        }
        let camp3 = float3(GameMap.zombieCamp.x, world.groundHeight(at: float3(GameMap.zombieCamp.x, 60, GameMap.zombieCamp.y)), GameMap.zombieCamp.y)
        let z = ZombieState(squadSize: r.players, camp: camp3, seed: r.seed)
        r.zombies = z
        for k in 0..<Zombies.pool {
            let kind = Zombies.kind(ofSlot: k)
            let look = Zombies.look(slot: k, seed: r.seed)
            let s = Soldier(id: soldiers.count, name: kind.name, team: k % 2 == 0 ? .attackers : .defenders, isPlayer: false)
            s.npc = true
            s.squad = s.id
            s.zombie = ZombieTraits(kind: kind)
            s.zombieMind = ZombieMind()
            s.zombieMind.deadT = Zombies.corpseTime
            s.zombieLook = look
            s.alive = false
            s.health = 0
            s.money = 0
            s.kit = RoyaleKit()
            s.kit.aboard = false
            s.primary = nil
            s.hasSidearm = false
            s.mag = [0, 0, 0]
            s.reserve = [0, 0, 0]
            // Out of sight under the ground until sent in.
            s.pos = float3(camp3.x, camp3.y - 400, camp3.z)
            soldiers.append(s)
            characterIDs.append(Zombies.bodies[look.body])
        }
        if role != .client { findZombieSpawns(z, r) }
        r.log.append("zombies: a squad of \(r.players), \(Zombies.pool) of the dead in the pool, \(z.spawnPoints.count) places to come from")
    }

    /// Open ground round the forest for the dead to come out of: on the grid, dry, out of the buildings.
    private func findZombieSpawns(_ z: ZombieState, _ r: RoyaleState) {
        let a = map.playArea
        var x = a.min.x + 6
        while x < a.max.x - 6 {
            var zz = a.min.z + 6
            while zz < a.max.z - 6 {
                defer { zz += 7 }
                let jx = x + z.rng.range(-2, 2), jz = zz + z.rng.range(-2, 2)
                let g = world.groundHeight(at: float3(jx, 60, jz))
                let p = float3(jx, g, jz)
                guard r.nav?.passable(p) != false, world.waterLevel(jx, jz) == nil else { continue }
                guard !world.overlaps(AABB(min: p + float3(-0.4, 0.15, -0.4), max: p + float3(0.4, 1.8, 0.4))) else { continue }
                // Not out of the lodge's own yard.
                guard length(float2(p.x - z.camp.x, p.z - z.camp.z)) > 28 else { continue }
                z.spawnPoints.append(p)
            }
            x += 7
        }
    }

    /// The squad at the start: in the lodge's yard round the fire, each with only a pistol. Guns are found, bought, or
    /// taken from the dead (`zombieDown`).
    func startZombies(_ r: RoyaleState) {
        guard let z = r.zombies else { return }
        r.phase = .live
        r.shipT = 1
        // No ring: the whole forest is safe from it.
        r.stages = []
        r.radius = 100_000
        r.fromRadius = r.radius
        r.nextRadius = r.radius
        r.damage = 0
        let squad = soldiers.filter { !$0.npc }
        for (k, s) in squad.enumerated() {
            s.kit.aboard = false
            s.kit.dropTarget = nil
            placeAtCamp(s, z, index: k)
            arm(s)
        }
        z.phase = .breather
        z.timer = Zombies.firstBreather
        z.log.append("the night begins: \(squad.count) in the squad")
    }

    /// A place round the camp's fire, the `index`th, facing out.
    private func placeAtCamp(_ s: Soldier, _ z: ZombieState, index k: Int) {
        let a = Float(k) * 2.39996, d: Float = 3 + Float(k % 4) * 1.2
        var p = z.camp + float3(cos(a) * d, 0, sin(a) * d)
        p.y = world.groundHeight(at: p + float3(0, 2, 0))
        if world.overlaps(AABB(min: p + float3(-0.35, 0.1, -0.35), max: p + float3(0.35, 1.7, 0.35))) { p = z.camp }
        s.pos = p
        s.vel = .zero
        s.yaw = atan2(-(p.x - z.camp.x), -(p.z - z.camp.z)) + .pi
        s.pitch = 0
        s.onGround = true
        s.motion = Motion()
    }

    /// The pistol in hand, with three magazines' worth to carry.
    private func arm(_ s: Soldier) {
        s.primary = nil
        s.kit.ammo[AmmoType.light.rawValue] = Swift.min(AmmoType.light.carryMax, s.kit.ammo[AmmoType.light.rawValue] + WeaponDef.pistol.magazine * 3)
        s.equip(.pistol, mag: WeaponDef.pistol.magazine, reserve: s.kit.ammo[AmmoType.light.rawValue])
        s.slot = 1
        s.drawT = 0
    }

    // MARK: each frame

    /// The waves, on the host; on both, what the player is told.
    func updateZombies(_ r: RoyaleState, _ z: ZombieState, dt: Float) {
        guard role != .client else {
            zombieTell(z)
            return
        }
        z.pathsLeft = 4
        let dead = soldiers.lazy.filter { $0.zombie != nil }
        var about = 0
        for s in dead {
            if s.alive { about += 1 } else { s.zombieMind.deadT += dt }
        }
        switch z.phase {
        case .breather:
            z.timer -= dt
            if z.timer <= 0 { startWave(z, r) }
        case .wave:
            z.spawnT -= dt
            let cap = Zombies.cap(wave: z.wave, squad: z.squadSize)
            if z.toSpawn > 0 && about < cap && z.spawnT <= 0 {
                if sendInZombie(z, r) {
                    z.toSpawn -= 1
                    about += 1
                }
                // Faster as the waves go on, and at once while there are few about.
                z.spawnT = about < 4 ? 0.25 : Swift.max(0.35, 1.3 - 0.07 * Float(z.wave))
            }
            if z.toSpawn == 0 && about == 0 { endWave(z, r) }
        case .over:
            break
        }
        z.left = z.toSpawn + about
        zombieTell(z)
    }

    private func startWave(_ z: ZombieState, _ r: RoyaleState) {
        z.wave += 1
        z.waveTotal = Zombies.total(wave: z.wave, squad: z.squadSize)
        z.toSpawn = z.waveTotal
        z.waveKilled = 0
        z.phase = .wave
        z.spawnT = 0
        z.waveStart = r.time
        z.log.append(String(format: "%.0fs: wave %d, %d of the dead (at most %d at once)", r.time, z.wave, z.waveTotal, Zombies.cap(wave: z.wave, squad: z.squadSize)))
    }

    private func endWave(_ z: ZombieState, _ r: RoyaleState) {
        let squad = soldiers.filter { !$0.npc }
        let standing = squad.filter { $0.alive && !$0.kit.downed }
        z.waveTimes.append((z.wave, z.waveTotal, r.time - z.waveStart, standing.count))
        z.log.append(String(format: "%.0fs: wave %d over in %.0f s, %d of %d standing", r.time, z.wave, r.time - z.waveStart, standing.count, squad.count))
        z.phase = .breather
        z.timer = Zombies.breather
        for s in squad {
            if s.alive {
                // Those down get up, and everyone still in is paid and topped up with rounds for what they carry.
                if s.kit.downed {
                    s.kit.downed = false
                    s.kit.bleed = 0
                    s.kit.reviveT = 0
                    s.kit.reviver = -1
                    s.kit.knockedBy = -1
                    s.health = Royale.revivedHealth
                    onNetEvent?(.revive(reviver: UInt8(clamping: s.id), victim: UInt8(clamping: s.id)))
                }
                pay(s, Zombies.wavePay, .waveSurvived)
                // (The .50 gets none: `FiftyCal.swift`.)
                for gun in [s.primary, s.hasSidearm ? s.sidearm : nil].compactMap({ $0 }) where !gun.ownRounds {
                    let a = AmmoType.of(gun)
                    s.kit.ammo[a.rawValue] = Swift.min(a.carryMax, s.kit.ammo[a.rawValue] + a.perBox)
                }
            } else {
                comeBack(s, z, r)
            }
        }
    }

    /// One of the squad who fell comes back at the camp, with a pistol and a little to buy with.
    private func comeBack(_ s: Soldier, _ z: ZombieState, _ r: RoyaleState) {
        let index = soldiers.filter { !$0.npc }.firstIndex { $0 === s } ?? s.id
        s.alive = true
        s.health = 100
        s.armor = 0
        s.deadFor = 0
        s.streak = 0
        s.primary = nil
        s.launcher = nil
        s.sidearm = .pistol
        s.hasSidearm = true
        s.slot = 1
        s.mag = [0, WeaponDef.pistol.magazine, 0]
        s.reserve = [0, 0, 0]
        s.mods = [GunMods(), GunMods(), GunMods()]
        s.grenades = 0
        s.flashbangs = 0
        s.kit = RoyaleKit()
        s.kit.aboard = false
        s.kit.ammo[AmmoType.light.rawValue] = WeaponDef.pistol.magazine * 3
        s.scoped = false
        s.reloadT = 0
        s.cooldown = 0
        s.grenadeInHand = 0
        s.blind = 0
        s.deaf = 0
        s.hurtFlash = 0
        s.lastHitFrom = nil
        s.crouch = 0
        s.money = Swift.max(s.money, 600)
        placeAtCamp(s, z, index: index)
        s.anim.reset()
        s.brain?.reset()
        onNetEvent?(.respawn(soldier: UInt8(clamping: s.id)))
    }

    /// Sends one of the dead in: a kind this wave has, from a place out of the squad's sight. False if there was no
    /// free place in the pool, or nowhere to come from.
    func sendInZombie(_ z: ZombieState, _ r: RoyaleState) -> Bool {
        let squad = soldiers.filter { !$0.npc && $0.alive }
        guard !squad.isEmpty, !z.spawnPoints.isEmpty else { return false }
        // The kind: by this wave's mix, a brute every fifth wave to begin it, and a rotter when none of a kind is free.
        let free = { (k: ZombieKind) -> Soldier? in
            self.soldiers.first { $0.zombie?.kind == k && !$0.alive && $0.zombieMind.deadT >= Zombies.corpseTime }
        }
        var kind = ZombieKind.rotter
        if z.wave % 5 == 0 && z.toSpawn == z.waveTotal {
            kind = .brute
        } else {
            var roll = z.rng.float()
            for (k, share) in Zombies.mix(wave: z.wave) where share > 0 {
                if roll < share {
                    kind = k
                    break
                }
                roll -= share
            }
        }
        guard let s = free(kind) ?? free(.rotter) ?? ZombieKind.allCases.lazy.compactMap(free).first else { return false }
        let k = s.zombie!.kind
        // Where from: out of the squad's sight if it can be, not too near and not too far from the nearest of them.
        let near: Float = z.wave < 4 ? 45 : 32, far: Float = 100
        var best: float3?
        var bestScore = -Float.greatestFiniteMagnitude
        for _ in 0..<14 {
            let p = z.spawnPoints[z.rng.int(z.spawnPoints.count)]
            let d = squad.map { length($0.pos - p) }.min() ?? 0
            guard d > near * 0.7 && d < far * 1.3 else { continue }
            var score = -abs(d - (near + far) * 0.5) * 0.3 + z.rng.float() * 8
            if d < near || d > far { score -= 30 }
            let seen = squad.contains { length($0.pos - p) < 90 && world.canSee($0.eye, p + float3(0, 1.4, 0)) }
            if seen { score -= 40 }
            if score > bestScore {
                bestScore = score
                best = p
            }
        }
        guard let at = best else { return false }
        var t = ZombieTraits(kind: k)
        let jitter = 0.9 + z.rng.float() * 0.2
        t.speed = k.speed * Zombies.speedScale(wave: z.wave) * jitter
        t.claw = k.claw * Zombies.clawScale(wave: z.wave)
        t.smarts = Swift.min(1, Zombies.smarts(wave: z.wave) + (k == .lurker ? 0.5 : 0) + z.rng.range(-0.1, 0.1))
        t.smarts = Swift.max(0, t.smarts)
        s.zombie = t
        var m = ZombieMind()
        m.phase = z.rng.range(0, 2 * .pi)
        m.retargetT = 0
        // The cleverer it is, the likelier it comes round the side.
        if z.rng.float() < t.smarts * 0.8 {
            m.flank = (z.rng.float() < 0.5 ? -1 : 1) * z.rng.range(0.6, 1)
            z.statsFlanked += 1
        }
        s.zombieMind = m
        s.alive = true
        s.health = k.health * Zombies.healthScale(wave: z.wave)
        s.armor = 0
        s.money = 0
        s.kit = RoyaleKit()
        s.kit.aboard = false
        s.pos = at
        s.vel = .zero
        let toward = z.camp - at
        s.yaw = atan2(-toward.x, -toward.z)
        s.pitch = 0
        s.onGround = true
        s.motion = Motion()
        s.crouch = 0
        s.hurtFlash = 0
        s.lastHitFrom = nil
        s.melee = MeleeState()
        s.anim.reset()
        var st = z.statsWave[z.wave] ?? (0, 0, 0, 0, [])
        st.speed = Swift.max(st.speed, t.speed)
        st.health = Swift.max(st.health, s.health)
        st.claw = Swift.max(st.claw, t.claw)
        st.smarts = Swift.max(st.smarts, t.smarts)
        st.kinds.insert(k.rawValue)
        z.statsWave[z.wave] = st
        return true
    }

    /// One of the dead put down (from `kill`): paid for, counted, and now and then something left where it fell.
    func zombieDown(_ v: Soldier, by s: Soldier?) {
        guard let r = royale, let z = r.zombies, let kind = v.zombie?.kind else { return }
        v.money = 0
        v.zombieMind.deadT = 0
        v.zombieMind.swinging = false
        guard role != .client else { return }
        z.killed += 1
        z.waveKilled += 1
        if let s, !s.npc {
            s.kills += 1
            s.creditKill()
            pay(s, kind.bounty, .zombie)
            if isHuman(s) { z.statsPeopleKills += 1 } else { z.statsBotKills += 1 }
        }
        // What it carried when it died, by how good it was (`Zombies.grade`): more often, and better, the tougher it was.
        let g = Zombies.grade(kind, wave: z.wave)
        guard z.rng.float() < Zombies.dropChance(grade: g) else { return }
        let drop = Zombies.drop(grade: g, roll: z.rng.float())
        let at = float3(v.pos.x, lootRest(v.pos) + 0.05, v.pos.z)
        switch drop {
        case .gun(let gun):
            // As it comes; with a box of its rounds, but for the .50, whose rounds are its own (`WeaponKind.ownRounds`).
            r.addLoot(LootItem(type: .gun, gun: gun, pos: at))
            z.statsGunDrops += 1
            if !gun.ownRounds {
                let ammo = AmmoType.of(gun)
                let box = float3(v.pos.x + 0.45, 0, v.pos.z + 0.2)
                r.addLoot(LootItem(type: ammo.loot, count: ammo.perBox, pos: float3(box.x, lootRest(box) + 0.05, box.z)))
            }
        case .rounds:
            // Light rounds for the pistols mostly at first, the rifles' heavy rounds and marksman rounds later.
            let roll = z.rng.float()
            let t: AmmoType = roll < 0.1 * g ? .marksman : roll < 0.25 + 0.3 * g ? .heavy : .light
            r.addLoot(LootItem(type: t.loot, count: t.perBox, pos: at))
        case .patch: r.addLoot(LootItem(type: Consumable.patch.loot, count: 1, pos: at))
        case .medpack: r.addLoot(LootItem(type: Consumable.medpack.loot, count: 1, pos: at))
        case .cell: r.addLoot(LootItem(type: Consumable.cell.loot, count: 1, pos: at))
        case .battery: r.addLoot(LootItem(type: Consumable.battery.loot, count: 1, pos: at))
        case .frag: r.addLoot(LootItem(type: .frag, count: 1 + z.rng.int(2), pos: at))
        }
        z.statsDrops.append((g, drop))
    }

    /// One of the squad out (from `royaleDeath`, once their kit is down): with nobody left standing, the downed are
    /// out too, and with nobody left at all, the night is over.
    func zombieSquadDeath(_ v: Soldier, _ r: RoyaleState, _ z: ZombieState) {
        guard role != .client, z.phase != .over else { return }
        let squad = soldiers.filter { !$0.npc }
        let downed = squad.filter { $0.alive && $0.kit.downed }
        if !downed.isEmpty && !squad.contains(where: { $0.alive && !$0.kit.downed }) {
            for m in downed { kill(m, by: soldier(m.kit.knockedBy), weapon: "Overrun", headshot: false) }
            return
        }
        guard !squad.contains(where: { $0.alive }) else { return }
        z.phase = .over
        z.endedAt = r.time
        let reached = z.wave
        z.log.append(String(format: "%.0fs: the squad is gone in wave %d, %d of the dead put down", r.time, reached, z.killed))
        for s in squad { s.kit.placement = Swift.max(1, reached) }
        r.winnerSquad = nil
        r.squadsLeft = 0
        r.phase = .ended
        r.endedAt = r.time
        matchOver = true
        phase = .ended
        showZombieResult(z)
    }

    /// The banner as the night ends, on the host and on a client alike.
    func showZombieResult(_ z: ZombieState) {
        let lived = Swift.max(0, z.wave - 1)
        banner = "THE DEAD TOOK THE NIGHT"
        bannerSub = lived == 0 ? "Your squad fell in the first wave  -  \(z.killed) of the dead put down"
            : "Your squad lived through \(lived) wave\(lived == 1 ? "" : "s")  -  \(z.killed) of the dead put down"
        bannerColor = float4(0.75, 0.95, 0.6, 1)
    }

    /// What the player is told as the night goes on, on the notice and over the radio (the announcer's zombie lines,
    /// with the wave's horn or after its cleared tone): the start, each wave and who is new in it, each wave lived
    /// through. The last one standing, the fallen back and the night lost are `AnnouncerWatch`'s.
    func zombieTell(_ z: ZombieState) {
        guard z.wave != z.toldWave || z.phase != z.toldPhase else { return }
        defer {
            z.toldWave = z.wave
            z.toldPhase = z.phase
        }
        var line: AnnouncerLine?
        switch z.phase {
        case .breather where z.wave == 0:
            royaleNotice = RoyaleNotice(title: "ZOMBIES", sub: "Hold the lodge. The dead come out of the trees at full dark: grab what you can first.")
            line = .nightFalls
        case .breather:
            royaleNotice = RoyaleNotice(title: "WAVE \(z.wave) SURVIVED",
                                        sub: "+$\(Zombies.wavePay). The fallen are back at the lodge. \(Int(Zombies.breather)) seconds to restock.")
            line = .waveCleared
        case .wave:
            let kinds = ZombieKind.allCases.filter { $0.firstWave == z.wave && $0 != .rotter }
            let leads = z.wave >= 5 && z.wave % 5 == 0
            let sub = kinds.isEmpty ? (leads ? "A brute leads them in." : "Faster, tougher and cleverer than the last.")
                : "\(kinds.map { $0.name + "s" }.joined(separator: " and ")) among them now."
            royaleNotice = RoyaleNotice(title: "WAVE \(z.wave)", sub: sub)
            switch kinds.first {
            case .runner: line = .runners
            case .brute: line = .brutes
            case .lurker: line = .lurkers
            default: line = leads ? .bruteLeads : .waveComing
            }
        case .over:
            break
        }
        if let line, player != nil { onSound?(.announce(line)) }
    }

    // MARK: the network

    func zombieNet(_ z: ZombieState) -> ZombieNet {
        var n = ZombieNet()
        n.wave = UInt16(clamping: z.wave)
        n.phase = z.phase.rawValue
        n.timer = z.timer
        n.left = UInt16(clamping: z.left)
        n.total = UInt16(clamping: z.waveTotal)
        n.killed = UInt16(clamping: z.killed)
        return n
    }

    func applyZombieNet(_ n: ZombieNet, _ z: ZombieState) {
        z.wave = Int(n.wave)
        z.phase = ZombiePhase(rawValue: n.phase) ?? .breather
        z.timer = n.timer
        z.left = Int(n.left)
        z.waveTotal = Int(n.total)
        z.killed = Int(n.killed)
    }
}
