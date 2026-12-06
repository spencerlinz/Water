import Foundation
import simd

// A bot's part in squad comms (`Comms.swift`). It pings an enemy it has just seen (`Game.botSpotted`, from its
// perception), heads for a human squadmate's "Going here" when it isn't fighting, and now and then pings loot it is
// passing over that a human squadmate could use: a better long gun than theirs, or a better plate.

extension BotBrain {
    /// Each think: where a human squadmate's "Going here" sends this bot, if anywhere. The ring closing in, a squadmate
    /// to get up, a heal under way and a charge being set or defused all come first, and so does a fight.
    func commsThink(_ g: Game, engaged: Bool, dt: Float) -> float3? {
        guard g.role != .client else { return nil }
        if g.mode == .royale && !engaged { calloutLoot(g) }
        guard !engaged else { return nil }
        if g.mode == .royale && (royaleMind.ringUrgent || royaleMind.mode.hasPrefix("revive")) { return nil }
        if me.kit.using != nil || me.plantT > 0 || me.defuseT > 0 { return nil }
        return g.pingGoal(for: me)
    }

    /// A look round every few seconds for loot to call out to a human squadmate close by: at most one call every half
    /// minute from each bot, and every twelve seconds from the squad, and never the same item twice.
    private func calloutLoot(_ g: Game) {
        guard let r = g.royale else { return }
        let c = g.comms
        let now = c.clock
        if let scanned = c.botLootScan[me.id], now - scanned < 3 { return }
        c.botLootScan[me.id] = now
        if let last = c.botLootAt[me.id], now - last < 30 { return }
        let side = g.commsSide(me)
        if let last = c.sideLootAt[side], now - last < 12 { return }
        let human = g.soldiers.first { s in
            s !== me && s.alive && !s.kit.downed && !s.kit.aboard && g.isHuman(s) && g.sharesComms(s, me) && length(s.pos - me.pos) < 60
        }
        guard let mate = human else { return }
        var best: (i: Int, d: Float)?
        r.eachLoot(near: me.pos, within: 18) { i in
            guard !c.lootCalled.contains(i) else { return }
            let item = r.loot[i]
            guard BotBrain.worthCalling(item, for: mate, passedBy: me) else { return }
            let d = length(item.pos - me.pos)
            if best.map({ d < $0.d }) ?? true { best = (i, d) }
        }
        guard let b = best else { return }
        let item = r.loot[b.i]
        let at = item.pos + float3(0, 0.2, 0)
        guard g.world.lineOfSight(me.eye, at) else { return }
        c.lootCalled.insert(b.i)
        if g.requestPing(PingRequest(kind: .loot, pos: at, target: Int32(b.i), label: Game.lootName(item)), by: me) != nil {
            c.botLootAt[me.id] = now
            c.sideLootAt[side] = now
        }
    }

    /// Loot a bot passes over for a human squadmate: a long gun better than theirs that is no better than its own, or a
    /// plate better than theirs that is no better than its own.
    static func worthCalling(_ item: LootItem, for human: Soldier, passedBy bot: Soldier) -> Bool {
        switch item.type {
        case .gun:
            let k = item.gun
            guard !k.isLauncher, !WeaponDef.def(k).isHandgun, !bot.kit.suit else { return false }
            let theirs: Int = human.primary.map(BotBrain.commsGunRank) ?? -1
            let mine: Int = bot.primary.map(BotBrain.commsGunRank) ?? -1
            let rank = BotBrain.commsGunRank(k)
            return rank > theirs && rank <= mine
        case .plate1, .plate2, .plate3:
            return item.plateLevel > human.kit.plate && item.plateLevel <= bot.kit.plate
        default:
            return false
        }
    }

    /// How good a long gun is, for the call above.
    static func commsGunRank(_ k: WeaponKind) -> Int {
        switch k {
        case .machineGun: return 5
        case .rifle, .carbine: return 4
        case .smg, .marksman: return 3
        case .fifty: return 4
        case .heavyPistol: return 1
        default: return 0
        }
    }
}
