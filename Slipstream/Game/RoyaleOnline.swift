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
                    seed: UInt64.random(in: 1...(UInt64.max >> 1)), skill: skill)
        var assignment: [Int: Int] = [:]
        let squadsOf = Game.placeInSquads(choices: humans.map(\.squad), room: Game.squadRoom(players: soldiers.count, size: size))
        // The host plays the first soldier: in another squad, they trade places with one of its bots.
        var taken: Set<Int> = player.map { [$0.id] } ?? []
        if let k = humans.firstIndex(where: { $0.isLocal }), let p = player, squadsOf[k] != p.squad,
           let bot = soldiers.first(where: { $0.squad == squadsOf[k] && !$0.isPlayer }) {
            (bot.squad, p.squad) = (p.squad, bot.squad)
        }
        for (k, h) in humans.enumerated() where !h.isLocal {
            guard let s = soldiers.first(where: { $0.squad == squadsOf[k] && !taken.contains($0.id) && !$0.isPlayer })
                    ?? soldiers.first(where: { !taken.contains($0.id) && !$0.isPlayer }) else { break }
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
        return n
    }

    /// On a client: the same match the host set up from this seed, loot and all. Who everyone is comes with the
    /// roster that follows.
    func buildClientRoyale(_ n: RoyaleNet) {
        guard map.royale != nil, n.squads > 0, n.size > 0 else { return }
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
        if r.phase == .ended && !wasEnded, let winner = r.winnerSquad, let me = player {
            showRoyaleResult(r, winner: winner, me: me, placement: Swift.max(me.kit.placement, 2))
        }
    }
}
