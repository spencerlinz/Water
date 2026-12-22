import Foundation
import simd

// Downpour: where each one comes in. Everyone playing picks one of their side's buy stations on the map, as the match
// starts and every time they are down (`HUD.drawDownpourPicker`); the pick holds from life to life until they change it.
// "Nearest the fight" leaves it to the host: the station nearest the enemy that none of them is near
// (`downpourSpawnStation`). At the start nobody playing is in until they pick (or `startWait` has gone by); down, they come
// back when their wait is over, at what they have picked by then. Bots come in at their end and then nearest the fight.
//
// A client asks with a shop code (`Game.buy`, `pickCode`) and the snapshot says what the host has (`DownpourNet.spawnAt`).

extension Downpour {
    /// Shop codes: `pickCode` for nearest the fight, `pickCode + 1 + k` for station `k` of the royale's list.
    static let pickCode = 180
    static let pickStations = 19
    /// The longest anyone playing waits at the start for their own pick before coming in nearest the fight.
    static let startWait: Float = 15
}

extension Game {
    /// The station `s` comes in at: the one they picked, while it is still their side's; else the one nearest the fight.
    func downpourStation(for s: Soldier, _ d: DownpourState) -> BuyStation? {
        if let k = d.spawnAt[s.id], let r = royale, k >= 0, k < r.stations.count, stationSide(r.stations[k]) == s.squad { return r.stations[k] }
        return downpourSpawnStation(for: s)
    }

    /// What `s` has picked: a station's place in the royale's list, or -1 for nearest the fight. The player's own on a
    /// client is the one asked for until the host has it.
    func downpourPicked(_ s: Soldier) -> Int {
        guard let d = royale?.downpour else { return -1 }
        return (s === player ? d.pendingSpawn : nil) ?? d.spawnAt[s.id] ?? -1
    }

    /// The places in the royale's list of `side`'s stations, in order: the keys 1 to 9 pick them.
    func downpourPickable(side: Int) -> [Int] {
        guard let r = royale else { return [] }
        return r.stations.indices.filter { stationSide(r.stations[$0]) == side }
    }

    /// Whether `s` is waiting to come in: down in the fight, or not in yet at the start.
    func downpourWaiting(_ s: Soldier) -> Bool {
        guard let d = royale?.downpour, d.phase == .fight, !matchOver, !s.alive, !s.npc else { return false }
        return d.back[s.id] != nil && !d.escaped.contains(s.id)
    }

    /// `s` picks where they come in (-1, nearest the fight). Not in yet at the start, they come in at once. On the host.
    @discardableResult
    func pickDownpourStation(_ s: Soldier, _ k: Int) -> Bool {
        guard let r = royale, let d = r.downpour, d.phase == .fight, !s.npc else { return false }
        if k >= 0 {
            guard k < r.stations.count, k < Downpour.pickStations, stationSide(r.stations[k]) == s.squad else { return false }
            d.spawnAt[s.id] = k
        } else {
            d.spawnAt[s.id] = nil
        }
        if d.starting.contains(s.id), d.back[s.id] != nil { d.back[s.id] = 0 }
        return true
    }

    /// The shop code for a pick (`Game.buy`).
    static func downpourPickCode(_ k: Int) -> Int { Downpour.pickCode + 1 + k }

    /// A station's name for the picker, by where it stands from its side's point of view (at its end, or forward to the
    /// north, south or middle; planted if someone bought it), and how far the nearest enemy is if one is closer than
    /// `spawnClear`.
    func downpourStationNote(_ k: Int, side: Int) -> (place: String, near: Float?) {
        guard let r = royale, k >= 0, k < r.stations.count else { return ("", nil) }
        let st = r.stations[k]
        let at = float2(st.pos.x, st.pos.z)
        let across = at.y < -90 ? "NORTH" : at.y > 0 ? "SOUTH" : "MIDDLE"
        let place = (k >= Downpour.stationSpots.count ? "PLANTED, " : "") + (abs(at.x) >= 180 ? "YOUR END" : "FORWARD " + across)
        let enemies = soldiers.filter { $0.alive && $0.squad != side && !$0.npc }.map { float2($0.pos.x, $0.pos.z) }
            + mechs.filter { !$0.wrecked && $0.squad != side && $0.landed }.map { float2($0.pos.x, $0.pos.z) }
        let near = enemies.map { length($0 - at) }.min()
        return (place, near.flatMap { $0 < Downpour.spawnClear ? $0 : nil })
    }
}
