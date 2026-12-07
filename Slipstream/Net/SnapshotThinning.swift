import Foundation
import simd

/// Who goes in each player's snapshot. Every soldier is at least 110 bytes, and the host sent all of them to every
/// joiner 30 times a second: in a royale of a hundred, some 3 Mbit/s of the host's upload for each friend, so three or
/// four of them filled a home connection and everyone lagged. Now a soldier goes to a player as often as that player can
/// tell: anyone near them or their squad, their squad itself, and anyone near their crosshair, every snapshot; further
/// off, ten times a second, and across the map three; the dead, and others in the dropship, twice. Each on a beat of
/// their own, so that it isn't everyone at once every so often. Anyone who dies, goes down, or boards or leaves the
/// dropship goes at once, and every three seconds everyone goes, whole (`full`). Between, the joiner's Mac carries the
/// ones it hasn't heard from on at the speed they were going (`NetGameClient`), so they don't stutter. With the royale's
/// state in only the first part of each snapshot, a royale of a hundred and fifty went from 5.4 Mbit/s of the host's
/// upload for each joiner to 0.86 (`--net-royale`, which checks it stays under 1.3).
enum SnapshotThinning {
    /// Off (`--no-thin` with an online test): everyone in every snapshot, as before, to compare.
    static var on = !CommandLine.arguments.contains("--no-thin")
    /// Within this of the player or their squad, every snapshot; within `mid`, every `midEvery`; past it, `farEvery`.
    static let near: Float = 120
    static let mid: Float = 300
    static let midEvery = 3
    static let farEvery = 10
    static let deadEvery = 15
    /// Every so many snapshots everyone goes, with their names.
    static let fullEvery: UInt32 = 90
    /// Near the crosshair, out to this far, every snapshot: what a scope shows moves as smoothly as what is close.
    static let sightRange: Float = 800
    static let sightCone: Float = cos(20 * .pi / 180)

    /// What, if it changes, sends a soldier at once: alive, down, aboard.
    static func life(_ st: SoldierState) -> UInt8 {
        (st.flags & SoldierState.flagAlive) | (st.moveBits & (SoldierState.moveAboard | SoldierState.moveDowned))
    }

    /// How often, in snapshots, soldier `s` goes to the player whose soldier is `me`.
    static func every(_ s: Soldier, to me: Soldier, eyes: [float3], look: float3?, game: Game) -> Int {
        if s === me { return 1 }
        if !s.alive { return deadEvery }
        // Their own side, whose health and doings their screen shows.
        if !game.isEnemy(s, me) { return 1 }
        // Inside the dropship nobody sees them; they go at once when they jump.
        if s.kit.aboard { return deadEvery }
        // With nobody of theirs left to watch from, they may be watching anyone.
        guard !eyes.isEmpty else { return 1 }
        var d = Float.greatestFiniteMagnitude
        for e in eyes { d = Swift.min(d, length(s.pos - e)) }
        if d < near { return 1 }
        if let look, d < sightRange {
            let to = s.pos + float3(0, 1, 0) - me.eye
            if dot(normalize(to), look) > sightCone { return 1 }
        }
        return d < mid ? midEvery : farEvery
    }

    /// Whether soldier `j`, sent every `every` snapshots, goes in snapshot `tick`: each on a beat of their own.
    static func due(_ j: Int, every: Int, tick: UInt32) -> Bool {
        every <= 1 || (Int(tick % 65536) + j * 7) % every == 0
    }

    /// Where `me` sees from: themselves when alive, or whomever they watch when not: in a royale the squad the host and
    /// their Mac agree on (`royaleWatchable`: their own, then down the line of who wiped out whom), elsewhere their
    /// side's living.
    static func eyes(of me: Soldier, game: Game) -> [float3] {
        if me.alive { return [me.pos] }
        if game.royale != nil { return game.royaleWatchable(for: me.squad, near: me.pos).map(\.pos) }
        return game.soldiers.filter { $0 !== me && $0.alive && !game.isEnemy($0, me) }.map(\.pos)
    }
}
