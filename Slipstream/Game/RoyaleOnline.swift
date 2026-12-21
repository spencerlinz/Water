import Foundation
import simd

// A battle royale over the network. The host runs the match as it would alone, with the people who joined in place
// of some of the bots: the first squad first, so friends play together. A client builds the same loot from the
// host's seed, then follows the host's snapshots (the ship, the ring, everyone's kit) and loot events.

extension Game {
    /// How many play in a royale match, people and bots together.
    static let royalePlayers = 100

    /// On the host: `players` in squads of `size` (1 for solo), the people here taking the first places (the host first),
    /// so friends share the first squad. Returns each remote player's soldier id.
    /// How many each squad holds, for `players` in squads of `size`: the last few one short, as `setupRoyale` makes them.
    static func squadRoom(players: Int, size: Int) -> [Int] {
        let size = Swift.max(size, 1)
        let squads = (players + size - 1) / size
        let short = squads * size - players
        return (0..<squads).map { $0 >= squads - short ? size - 1 : size }
    }

    /// Which squad each person goes in: the one they asked for (`choices`, from 1) while it has room, in the order they
    /// are listed; everyone else, and anyone whose squad was full, in the first places left, so friends who don't mind
    /// end up together. The same on the host, which places them, and in every lobby, which shows it.
    static func placeInSquads(choices: [Int], room: [Int]) -> [Int] {
        var used = [Int](repeating: 0, count: room.count)
        var placed = [Int?](repeating: nil, count: choices.count)
        for (k, c) in choices.enumerated() where c >= 1 && c <= room.count && used[c - 1] < room[c - 1] {
            placed[k] = c - 1
            used[c - 1] += 1
        }
        var next = 0
        for k in choices.indices where placed[k] == nil {
            while next < room.count && used[next] >= room[next] { next += 1 }
            guard next < room.count else { break }
            placed[k] = next
            used[next] += 1
        }
        return placed.map { $0 ?? 0 }
    }

    func setupRoyaleOnline(humans: [NetHuman], players: Int = Game.royalePlayers, size: Int = 3, skill: Float = 0.6) -> [Int: Int] {
        let local = humans.first { $0.isLocal }
        let look = CharacterRoster.character(id: local?.characterId) ?? CharacterRoster.fallback
        setupRoyale(player: look, name: local?.name ?? "Host", size: size, players: players,
                    seed: royaleHexes ? freshHexSeed(UInt64.random(in: 1...(UInt64.max >> 2))) : UInt64.random(in: 1...(UInt64.max >> 1)), skill: skill)
        var assignment: [Int: Int] = [:]
        let squadsOf = Game.placeInSquads(choices: humans.map(\.squad), room: Game.squadRoom(players: soldiers.filter { !$0.npc }.count, size: size))
        // The host plays the first soldier: in another squad, they trade places with one of its bots.
        var taken: Set<Int> = player.map { [$0.id] } ?? []
        if let k = humans.firstIndex(where: { $0.isLocal }), let p = player, squadsOf[k] != p.squad,
           let bot = soldiers.first(where: { $0.squad == squadsOf[k] && !$0.isPlayer }) {
            (bot.squad, p.squad) = (p.squad, bot.squad)
        }
        for (k, h) in humans.enumerated() where !h.isLocal {
            guard let s = soldiers.first(where: { $0.squad == squadsOf[k] && !taken.contains($0.id) && !$0.isPlayer && !$0.npc })
                    ?? soldiers.first(where: { !taken.contains($0.id) && !$0.isPlayer && !$0.npc }) else { break }
            taken.insert(s.id)
            s.remoteControlled = true
            s.isPlayer = false
            s.name = h.name
            s.weaponSkins = Game.cleanSkins(h.skins)
            s.stars = h.stars
            s.bandanas = h.bandanas
            if CharacterRoster.character(id: h.characterId) != nil { characterIDs[s.id] = h.characterId }
            if let peer = h.peer { assignment[peer] = s.id }
        }
        // Mech Killstreak: everyone in their mech again, now that the squads are as asked (`MechKillstreak.swift`).
        if let r = royale, let k = r.killstreak { placeKillstreakSquads(r, k) }
        // Downpour: everyone playing held out to pick where they come in, now that they are known (`DownpourPick.swift`).
        if let d = royale?.downpour { holdDownpourStart(d) }
        role = .host
        return assignment
    }

    /// On the host: the royale's state for this snapshot.
    func royaleNet() -> RoyaleNet? {
        guard let r = royale else { return nil }
        var n = RoyaleNet()
        n.seed = r.seed
        n.squads = UInt8(clamping: r.squadCount)
        n.size = UInt8(clamping: r.squadSize)
        n.players = UInt8(clamping: r.players)
        n.phase = r.phase == .dropship ? 0 : r.phase == .live ? 1 : 2
        n.time = r.time
        n.shipT = r.shipT
        n.shipStart = r.shipStart
        n.shipEnd = r.shipEnd
        n.stage = UInt8(clamping: r.stage)
        n.stageT = r.stageT
        n.shrinking = r.shrinking
        n.stageShrink = r.stage < r.stages.count ? r.stages[r.stage].shrink : 0
        n.center = r.center
        n.radius = r.radius
        n.fromCenter = r.fromCenter
        n.fromRadius = r.fromRadius
        n.nextCenter = r.nextCenter
        n.nextRadius = r.nextRadius
        n.damage = r.damage
        n.squadsLeft = UInt8(clamping: r.squadsLeft)
        n.winner = Int8(clamping: r.winnerSquad ?? -1)
        if let hx = r.hexes { n.hex = hexNet(hx) }
        if let z = r.zombies { n.zombies = zombieNet(z) }
        if let k = r.killstreak { n.killstreak = killstreakNet(k) }
        if let d = r.downpour { n.downpour = downpourNet(d) }
        n.mechs = mechs.map { m in
            var x = MechNet()
            x.id = UInt8(truncatingIfNeeded: m.id)
            x.owner = UInt8(clamping: m.owner)
            x.squad = UInt8(clamping: m.squad)
            x.pilot = m.pilot.map { UInt8(clamping: $0) } ?? 255
            x.pos = m.pos
            x.vel = m.vel
            x.yaw = m.yaw
            x.pitch = m.pitch
            x.legYaw = m.legYaw
            x.health = UInt16(clamping: Int((m.health / 2).rounded(.up)))
            x.dropT = m.dropT
            // Bought and coming down out of the sky: how high it hangs, and its bubble (`SkyDrop.swift`).
            if m.skyH > 0 && !m.landed {
                x.skyH = UInt16(clamping: Int(m.skyH.rounded()))
                x.skyShield = UInt16(clamping: Int((m.skyShield / 2).rounded(.up)))
            }
            x.stride = m.stride
            x.flags = (m.firing ? 1 : 0) | (m.overheated ? 2 : 0) | (m.leaving ? 4 : 0) | (m.aloft ? 8 : 0) | (m.thrust ? 16 : 0)
                | (m.rollT > 0 ? 32 : 0) | (m.rollDir > 0 ? 64 : 0) | (m.hover ? 128 : 0)
            x.kind = m.kind.rawValue
            // SYLVARA's charge and fuel go where the ANVIL's vent and heat do.
            x.vent = UInt8(clamping: Int(((m.isSylvara ? m.chargeT : m.venting) * 50).rounded(.up)))
            x.dashes = UInt8(clamping: Int(m.dashes * 50))
            x.heat = UInt8(clamping: Int((m.isSylvara ? m.fuel : m.heat) * 255))
            x.embark = UInt8(clamping: Int(m.embarkT * 255))
            x.rocketCool = UInt8(clamping: Int(m.rocketCool * 20))
            x.features = m.features.rawValue
            x.marks = m.marks.raw
            x.tide = m.tide
            x.swing = UInt8(clamping: Int(m.swingT / m.swingLength * 255))
            x.dashT = UInt8(clamping: Int((m.dashT * 200).rounded(.up)))
            x.dashDir = UInt8(truncatingIfNeeded: Int((atan2(m.dashDir.y, m.dashDir.x) / (2 * .pi) * 256).rounded()))
            x.rollT = UInt8(clamping: Int((m.rollT * 200).rounded(.up)))
            x.rollWait = UInt8(clamping: Int(m.isAnvil ? (m.swingCool * 25).rounded(.up) : (m.rollWait * 200).rounded(.up)))
            x.jumpTap = UInt8(clamping: Int((m.jumpTapT * 100).rounded()))
            x.states = statesByte(m)
            x.bound = (m.captive ?? m.away).map { UInt8(clamping: $0) } ?? 255
            x.trance = UInt8(clamping: Int((m.trance * 5).rounded(.up)))
            x.contestBy = m.contestBy.map { UInt8(clamping: $0) } ?? 255
            x.contestRival = m.contestRival.map { UInt8(clamping: $0) } ?? 255
            x.contest = UInt8(clamping: Int(saturate(m.contest) * 255))
            x.ultra = UInt8(clamping: Int((m.ultraT * 100).rounded(.up)))
            x.ultraCool = UInt8(clamping: Int((m.ultraCool * 4).rounded(.up)))
            x.round = m.round.rawValue
            x.mendCool = UInt8(clamping: Int((m.mendCool * 4).rounded(.up)))
            x.surgeCool = UInt8(clamping: Int((m.surgeCool * 4).rounded(.up)))
            x.surge = UInt8(clamping: Int((m.surgeT * 20).rounded(.up)))
            if m.isCleric { x.cleric = clericNet(m) }
            if m.isPhasm { x.phasm = m.phasm }
            if m.isSeeker { x.seeker = seekerNet(m) }
            if m.isRaijin { x.raijin = raijinNet(m) }
            return x
        }
        n.suits = emptySuits.map { e in
            var x = SuitNet()
            x.id = UInt16(truncatingIfNeeded: e.id)
            x.pos = e.pos
            x.yaw = e.yaw
            x.battery = UInt8(clamping: Int((e.guns.battery * 255).rounded(.up)))
            x.shield = UInt8(clamping: Int(e.guns.shield.rounded(.up)))
            x.uziMag = UInt8(clamping: e.guns.uziMag)
            x.rockets = UInt8(clamping: e.guns.rockets)
            return x
        }
        n.planted = r.stations.filter(\.planted).map { st in
            var x = PlantedNet()
            x.pos = st.pos
            x.yaw = st.yaw
            x.owner = UInt8(clamping: st.owner)
            return x
        }
        return n
    }

    /// On a client: the suits standing empty as the host has them.
    func applySuitNet(_ list: [SuitNet]) {
        emptySuits = list.map { x in
            var g = SuitGuns()
            g.battery = Float(x.battery) / 255
            g.shield = Float(x.shield)
            g.uziMag = Int(x.uziMag)
            g.rockets = Int(x.rockets)
            return EmptySuit(id: Int(x.id), pos: x.pos, yaw: x.yaw, guns: g)
        }
    }

    /// On a client: the mechs as the host has them, eased toward between snapshots (`clientStepMechs`).
    /// `whole` false: the list is only some of the host's mechs (`RoyaleNet.roster`), and the others stay.
    func applyMechNet(_ list: [MechNet], whole: Bool = true) {
        if whole {
            let ids = Set(list.map { Int($0.id) })
            mechs.removeAll { !ids.contains($0.id & 255) }
        }
        for n in list {
            let m: Mech
            var seen = false
            if let known = mechs.first(where: { $0.id & 255 == Int(n.id) }) {
                m = known
                seen = true
            } else {
                m = Mech(id: Int(n.id), owner: Int(n.owner), squad: Int(n.squad), at: n.pos, yaw: n.yaw, kind: Mech.Kind(rawValue: n.kind) ?? .standard)
                m.legYaw = n.legYaw
                m.stride = n.stride
                mechs.append(m)
            }
            m.netPos = n.pos
            m.pilot = n.pilot == 255 ? nil : Int(n.pilot)
            m.owner = Int(n.owner)
            m.squad = Int(n.squad)
            let bound = n.bound == 255 ? nil : Int(n.bound)
            m.captive = m.pilot != nil ? bound : nil
            m.away = m.pilot == nil ? bound : nil
            m.trance = Float(n.trance) / 5
            m.contestBy = n.contestBy == 255 ? nil : Int(n.contestBy)
            m.contestRival = n.contestRival == 255 ? nil : Int(n.contestRival)
            let contest = Float(n.contest) / 255
            // Its pilot fighting them off: it bucks.
            if m.contestBy != nil && m.pilot != nil && contest < m.contest - 0.005 { m.noteHit(900) }
            m.contest = contest
            // On foot, fighting for it: they hold on to it here as the host has them do; and let go when it is over.
            if let p = player, p.motion.hook == .none {
                let mine = m.contestBy == p.id || m.contestRival == p.id
                if mine && p.boarding == nil { holdOn(p, m) } else if !mine && p.boarding == m.id { p.boarding = nil }
            }
            if m.isSylvara {
                let ultra = Float(n.ultra) / 100
                if n.ultra == 0 { m.ultraT = 0 } else if m.ultraT == 0 || abs(m.ultraT - ultra) > 0.15 {
                    if m.ultraT == 0 { clientSylvaraCharge(m, you: player?.id ?? -1) }
                    m.ultraT = ultra
                }
                m.ultraCool = Float(n.ultraCool) / 4
                m.round = Mech.Round(rawValue: n.round) ?? .standard
                m.mendCool = Float(n.mendCool) / 4
                m.surgeCool = Float(n.surgeCool) / 4
            }
            // A surge round in it: the host's word on how long is left, once it has said it began (`clientRound`).
            if n.surge == 0 { m.surgeT = 0 } else if m.surgeT > 0 { m.surgeT = Float(n.surge) / 20 }
            m.dropT = n.dropT
            // (Kept once it is down: the crash it makes as it lands goes by it, `skyCrashEffects`.)
            if n.skyH > 0 {
                m.skyH = Float(n.skyH)
                m.skyShield = Float(n.skyShield) * 2
            }
            takeStates(m, n.states)
            // The player's own turns and moves here as they steer it, and is put where the host has it only with the
            // input since played on again (`NetGameClient.reconcileMech`). Everyone else's is the host's word.
            let own = predictsMech(m)
            if !own {
                if length(m.pos - n.pos) > 6 { m.pos = n.pos }
                m.vel = n.vel
                m.yaw = n.yaw
                m.pitch = n.pitch
                m.legYaw = n.legYaw
                // Its stride eased toward the host's, the feet it keeps down going along (`carryFeet`).
                m.netStride = n.stride
                let strideWas = m.stride
                if abs(n.stride - m.stride) > 1.5 { m.stride = n.stride } else { m.stride += (n.stride - m.stride) * 0.3 }
                carryFeet(m, strideFrom: strideWas)
                m.dashes = Float(n.dashes) / 50
                m.embarkT = Float(n.embark) / 255
                // A dash plays on here as the host's does (its lean and glide, `Mech.surge`).
                let dash = Float(n.dashT) / 200
                if dash == 0 || abs(dash - m.dashT) > 0.05 { m.dashT = dash }
                let turn = Float(n.dashDir) / 256 * 2 * .pi
                m.dashDir = float2(cos(turn), sin(turn))
            }
            // Hit since the host last said: its glint and jolt as hard as the blow, and its pilot's view shaken.
            let health = Float(n.health) * 2
            if seen && health < m.health - 0.5 {
                m.noteHit(m.health - health)
                if let me = player, m.pilot == me.id { shake = Swift.max(shake, Mech.hitShake(m.health - health)) }
            }
            m.health = health
            m.firing = n.flags & 1 != 0
            m.overheated = n.flags & 2 != 0
            m.leaving = n.flags & 4 != 0
            if m.isSylvara {
                if !own {
                    m.aloft = n.flags & 8 != 0
                    m.thrust = n.flags & 16 != 0
                    m.hover = n.flags & 128 != 0
                    // A roll the host has begun plays through here (`clientStepMechs`), once, as the host's begins.
                    let rolling = n.flags & 32 != 0
                    if rolling && !m.rollHeard {
                        m.rollT = 1e-4
                        m.rollDir = n.flags & 64 != 0 ? 1 : -1
                    }
                    m.rollHeard = rolling
                    m.fuel = Float(n.heat) / 255
                }
                // The charge runs on here from where the host has it; a new one is heard starting.
                let charge = Float(n.vent) / 50
                if n.vent == 0 {
                    m.chargeT = 0
                } else if m.chargeT == 0 || abs(m.chargeT - charge) > 0.15 {
                    if m.chargeT == 0 && charge < m.chargeTime * 0.5 { clientSylvaraCharge(m, you: player?.id ?? -1) }
                    m.chargeT = charge
                }
            } else {
                m.venting = Float(n.vent) / 50
                m.heat = Float(n.heat) / 255
            }
            // Counted down here between the host's word (`clientStepMechs`), so the guns' kick plays smoothly.
            let cool = Float(n.rocketCool) / 20
            if cool == 0 || abs(cool - m.rocketCool) > 0.1 { m.rocketCool = cool }
            m.features = Mech.Features(rawValue: n.features)
            m.marks.raw = n.marks
            m.tide = n.tide
            if m.isAnvil { m.swingCool = Float(n.rollWait) / 25 }
            if m.isCleric, let c = n.cleric { takeClericNet(m, c, own: own) }
            // A stroke plays on here from where the host has it.
            let swing = Float(n.swing) / 255 * m.swingLength
            if n.swing == 0 { m.swingT = 0 } else if m.swingT == 0 || abs(m.swingT - swing) > 0.15 { m.swingT = swing }
            if m.isPhasm, let ph = n.phasm { takePhasm(m, ph, own: own) }
            if m.isSeeker, let sk = n.seeker { takeSeekerNet(m, sk) }
            if m.isRaijin, let rj = n.raijin { takeRaijinNet(m, rj) }
        }
        for s in soldiers {
            s.captive = mechs.contains { $0.captive == s.id }
            s.mechID = mechs.first { $0.pilot == s.id || $0.captive == s.id }?.id
        }
    }

    /// On a client, for the player's own mech: everything about how it moves, exactly as the host has it, for their
    /// input since to be played on again from (`NetGameClient.reconcileMech`).
    func takeHostMovement(_ m: Mech, _ n: MechNet) {
        m.pos = n.pos
        m.vel = n.vel
        m.legYaw = n.legYaw
        m.stride = n.stride
        m.dashes = Float(n.dashes) / 50
        m.embarkT = Float(n.embark) / 255
        m.dashT = Float(n.dashT) / 200
        let turn = Float(n.dashDir) / 256 * 2 * .pi
        m.dashDir = float2(cos(turn), sin(turn))
        m.jumpTapT = Float(n.jumpTap) / 100
        if m.isPhasm, let ph = n.phasm { takePhasmMovement(m, ph) }
        guard m.isSylvara else { return }
        m.aloft = n.flags & 8 != 0
        m.thrust = n.flags & 16 != 0
        m.hover = n.flags & 128 != 0
        m.rollT = Float(n.rollT) / 200
        m.rollDir = n.flags & 64 != 0 ? 1 : -1
        m.rollWait = Float(n.rollWait) / 200
        m.rollHeard = m.rollT > 0
        m.fuel = Float(n.heat) / 255
    }

    /// On a client: whether this is the player's own mech, which moves here as they steer it (`mechPredict`).
    func predictsMech(_ m: Mech) -> Bool {
        guard role == .client, m.landed, !m.hopping, let me = player, me.alive, !me.kit.downed else { return false }
        return m.pilot == me.id
    }

    /// On a client, each frame: mechs move on at the speed they were going, eased onto where the host has them (all
    /// but the player's own, which moves as they steer it); their guns spin; rockets fly on until they meet something.
    func clientStepMechs(dt: Float) {
        surgeOnFootEffects(dt: dt)
        noteSkyArrivals()
        for m in mechs {
            skyStep(m, dt: dt)
            if m.dropT > 0 { m.dropT = Swift.max(0, m.dropT - dt) }
            m.trance = Swift.max(0, m.trance - dt)
            let own = predictsMech(m)
            m.visualOffset = own ? m.visualOffset * exp(-dt * 12) : .zero
            if !own {
                m.pos += m.vel * dt
                if let target = m.netPos {
                    // Eased onto where the host has it, the feet it keeps down going along (`carryFeet`).
                    let pull = (target + m.vel * 0.05 - m.pos) * Swift.min(1, dt * 10)
                    m.pos += pull
                    carryFeet(m, shift: pull)
                }
                // Its stride runs on here as on the host (`Mech.strideOn`), its legs as the host has them; how fast it
                // speeds up from how its speed changes between the host's word, smoothed.
                let v = m.speed
                if let was = m.seenSpeed, dt > 0 { m.seenAccel += ((v - was) / dt - m.seenAccel) * Swift.min(1, dt * 10) }
                m.seenSpeed = v
                if m.speed <= 0.6, let hs = m.netStride, abs(hs - (hs / .pi).rounded() * .pi) <= 0.02 {
                    // Standing with both feet down on the host: settled onto the host's stride, not stepped round here
                    // from a little off it (which, its legs turned from its hull, never came to rest, so it never knelt).
                    let was = m.stride
                    m.stride += (hs - m.stride) * Swift.min(1, dt * 12)
                    carryFeet(m, strideFrom: was)
                } else {
                    m.strideOn(dt, accel: m.seenAccel)
                }
                if m.dashT > 0 { m.dashT = Swift.max(0, m.dashT - dt) }
            }
            fitView(m, dt: dt)
            noteLanding(m, dt: dt)
            turnFeet(m, dt: dt)
            mechStates(m, dt: dt)
            m.rocketCool = Swift.max(0, m.rocketCool - dt)
            m.spin = m.firing ? Swift.min(1, m.spin + dt / Mech.spinUp) : Swift.max(0, m.spin - dt / (Mech.spinUp * 2))
            m.barrels += m.spin * dt * 40
            m.hurtFlash = Swift.max(0, m.hurtFlash - dt * 3)
            surgeEffects(m, dt: dt)
            if m.swingT > 0 { m.swingT = Swift.min(m.swingT + dt, m.swingLength - 0.001) }
            if m.isAnvil {
                m.venting = Swift.max(0, m.venting - dt)
                anvilEffects(m, dt: dt)
            }
            if m.isSylvara {
                if m.chargeT > 0 { m.chargeT = Swift.min(m.chargeT + dt, m.chargeTime - 0.001) }
                if m.ultraT > 0 { m.ultraT = Swift.min(m.ultraT + dt, Mech.ultraCharge - 0.001) }
                m.ultraCool = Swift.max(0, m.ultraCool - dt)
                m.mendCool = Swift.max(0, m.mendCool - dt)
                m.surgeCool = Swift.max(0, m.surgeCool - dt)
                if m.rollT > 0 && !own { m.rollT = m.rollT + dt < Mech.rollTime ? m.rollT + dt : 0 }
                sylvaraEffects(m, dt: dt)
            }
            if m.isCleric { clericClientStep(m, dt: dt, own: own) }
            if m.isPhasm { phasmClientStep(m, own: own, dt: dt) }
            if m.isSeeker { seekerClientStep(m, dt: dt) }
            if m.isRaijin { raijinClientStep(m, own: own, dt: dt) }
            mechFootfalls(m, strideBefore: m.heard.stride)
            mechClientSounds(m, own: own)
        }
        // What is in the air here is only to be seen: the host decides where it goes off.
        projectiles = projectiles.compactMap { r in
            var r = r
            r.life -= dt
            steer(&r, dt: dt)
            let step = r.vel * dt
            if r.life <= 0 || world.shotCast(origin: r.pos, dir: normalize(step), maxT: length(step)) != nil { return nil }
            // A SEEKER's boulder, falling: down on the ground (which `shotCast` doesn't meet), not on through it.
            if r.kind.isBoulder, let t = world.terrain, r.pos.y + step.y <= t.height(r.pos.x + step.x, r.pos.z + step.z) { return nil }
            r.pos += step
            return r
        }
    }

    /// On a client: the same match the host set up from this seed, loot and all. Who everyone is comes with the
    /// roster that follows.
    func buildClientRoyale(_ n: RoyaleNet) {
        guard map.royale != nil, n.squads > 0, n.size > 0 else { return }
        royaleHexes = n.hex != nil
        // Mech Killstreak puts everyone in their mechs as it starts, which only the host does (`startKillstreak`): this
        // is a client before then, the first time too.
        if n.killstreak != nil || n.downpour != nil { role = .client }
        setupRoyale(player: CharacterRoster.fallback, name: "", squads: Int(n.squads), size: Int(n.size),
                    players: n.players > 0 ? Int(n.players) : nil, seed: n.seed)
        role = .client
        banner = ""
    }

    /// On a client: the ship, the ring and the standings, as the host has them.
    func applyRoyaleNet(_ n: RoyaleNet) {
        guard let r = royale else { return }
        let wasEnded = r.phase == .ended
        r.phase = n.phase == 0 ? .dropship : n.phase == 1 ? .live : .ended
        r.shipStart = n.shipStart
        r.shipEnd = n.shipEnd
        // The ship flies on by itself here (`clientStep`): eased toward where the host has it, or put there at once if
        // it's far out (the start, or a long stall).
        let off = (n.shipT - r.shipT) * r.shipLength
        if abs(off) > 40 { r.shipT = n.shipT } else { r.shipT += (n.shipT - r.shipT) * 0.15 }
        if abs(n.time - r.time) > 1 { r.time = n.time } else { r.time += (n.time - r.time) * 0.15 }
        r.stage = Int(n.stage)
        r.stageT = n.stageT
        r.shrinking = n.shrinking
        if r.stage < r.stages.count { r.stages[r.stage].shrink = n.stageShrink }
        r.center = n.center
        r.radius = n.radius
        r.fromCenter = n.fromCenter
        r.fromRadius = n.fromRadius
        r.nextCenter = n.nextCenter
        r.nextRadius = n.nextRadius
        r.damage = n.damage
        r.squadsLeft = Int(n.squadsLeft)
        r.winnerSquad = n.winner >= 0 ? Int(n.winner) : nil
        if n.mechsHere {
            if let roster = n.roster {
                let ids = Set(roster.map { Int($0) })
                mechs.removeAll { !ids.contains($0.id & 255) }
                applyMechNet(n.mechs, whole: false)
            } else {
                applyMechNet(n.mechs)
            }
            applySuitNet(n.suits)
            applyPlantedNet(n.planted)
        }
        if let h = n.hex, let hx = r.hexes { applyHexNet(h, r, hx) }
        if let zn = n.zombies, let z = r.zombies {
            applyZombieNet(zn, z)
            updateZombies(r, z, dt: 0)
            if r.phase == .ended && !wasEnded { showZombieResult(z) }
        }
        if let kn = n.killstreak, let k = r.killstreak {
            applyKillstreakNet(kn, k)
            if r.phase == .ended && !wasEnded { showKillstreakResult(k) }
        }
        if let dn = n.downpour, let d = r.downpour {
            applyDownpourNet(dn, d)
            if r.phase == .ended && !wasEnded { showDownpourResult(d) }
        }
        if r.phase == .ended && !wasEnded, r.zombies == nil, r.killstreak == nil, r.downpour == nil, let winner = r.winnerSquad, let me = player {
            showRoyaleResult(r, winner: winner, me: me, placement: Swift.max(me.kit.placement, 2))
        }
    }
}
