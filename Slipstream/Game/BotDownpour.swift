import Foundation
import simd

// How bots play Downpour (`Downpour.swift`), on foot (`BotRoyale.royaleObjective`) and in a mech (`BotMech`): up toward
// the other side when nobody is in sight (their mechs bought at the stations as anywhere, `BotMech.shoppingTrip`), and at
// the river the losers running for the lake while the winners hunt them.

extension Game {
    /// Where a bot of Downpour goes with nobody in sight: the nearest of the other side it can find (in the river, the
    /// nearest of those running), else the other side's line on the street it is near. Nil outside Downpour.
    func downpourQuarry(for s: Soldier, from p: float3) -> float3? {
        guard let d = royale?.downpour, d.phase != .over else { return nil }
        let side = Swift.min(Swift.max(s.squad, 0), 1)
        let flat = { (q: float3) in length_squared(float2(q.x - p.x, q.z - p.z)) }
        if d.phase == .river {
            guard side == d.winner else { return nil }
            return soldiers.filter { !$0.npc && $0.alive && $0.squad == d.loser }.map { mech(piloting: $0)?.pos ?? $0.pos }.min { flat($0) < flat($1) }
        }
        // Someone of theirs not too far: a pilot or a mech first, else one of their hired guns.
        let pilots = soldiers.filter { !$0.npc && $0.alive && $0.squad != s.squad }.map { mech(piloting: $0)?.pos ?? $0.pos }
            + mechs.filter { !$0.wrecked && $0.squad != s.squad && $0.pilot == nil }.map(\.pos)
        if let near = pilots.min(by: { flat($0) < flat($1) }), flat(near) < 160 * 160 { return near }
        if let grunt = soldiers.filter({ $0.npc && $0.alive && $0.squad != s.squad }).map(\.pos).min(by: { flat($0) < flat($1) }), flat(grunt) < 200 * 200 {
            return grunt
        }
        // Up their street, toward the far end.
        let z = Downpour.lanes.min { abs($0 - p.z) < abs($1 - p.z) } ?? Downpour.center.y
        let x = Downpour.bases[1 - side].x * 0.6
        return float3(x, p.y, z)
    }

    /// For one of the side that lost the fight, in the river: the nearest of the lake, to run for. Nil otherwise.
    func downpourRiver(for s: Soldier, from p: float3) -> float3? {
        guard let d = royale?.downpour, d.phase == .river, s.squad == d.loser, !s.npc else { return nil }
        let q = Downpour.lakePoint(from: p)
        return float3(q.x, p.y, q.y)
    }
}
