import Foundation
import simd

// Lag compensation, or favouring the shooter. Someone who joined sees everyone else a little in the past: the host's
// snapshots take time to arrive, and are shown a little further behind still so that there are always two to blend
// between (`PlaybackClock`). That is about 70 ms on a home network and 100 to 250 over the internet, and someone running
// is most of a metre or more from where they are drawn by then. So a shot the joiner put through someone's chest went
// behind them on the host, which tested it against where they are now (`NetLagTest`: with nothing done about it, not one
// of forty shots at someone running across hit, even at home).
//
// Each command says what moment of the host's clock its player was looking at (`NetCommand.view`). The host keeps where
// everyone was at each snapshot it sent, for the last second, and tests a joiner's bullet against everyone where they
// were at that moment, blended between the snapshots either side just as the joiner's screen blended them; as it flies
// on, against where they were as much later. What it costs, as in every shooter that does this: on a slow connection
// someone can be hit just after they reach cover, where the shooter still saw them out of it. How far back that goes is
// held to `RewindFrame.most`.

/// Everyone, as the host had them at one snapshot.
struct RewindFrame {
    /// The host's clock (ms): the stamp the snapshot carried.
    var ms: Double
    var pos: [float3]
    var yaw: [Float]
    var crouch: [Float]
    /// Who each was: a place in the list can be someone else's by now (the dead brought back as others).
    var who: [ObjectIdentifier]

    /// How far back a shot is taken at the most, ms. A connection slower than this is not made up for in full.
    static let most: Double = 400
    /// How long the record goes back, ms.
    static let kept: Double = 1000
}

extension Game {
    /// On the host, at each snapshot: where everyone is, under the stamp the snapshot carries.
    func noteForRewind(ms: Double) {
        // A clock that went back is a new host, or a new match on it.
        if let last = rewindHistory.last, ms < last.ms { rewindHistory.removeAll() }
        rewindHistory.append(RewindFrame(ms: ms, pos: soldiers.map(\.pos), yaw: soldiers.map(\.yaw), crouch: soldiers.map(\.crouch),
                                         who: soldiers.map { ObjectIdentifier($0) }))
        while let first = rewindHistory.first, ms - first.ms > RewindFrame.kept { rewindHistory.removeFirst() }
    }

    /// Where soldier `id` was at `ms` on the host's clock, blended between the snapshots either side as a joiner's
    /// screen blends them (`NetGameClient.interpolateOthers`), or nil when that is now or later, or not on record.
    func rewound(_ id: Int, at ms: Double) -> (pos: float3, yaw: Float, crouch: Float)? {
        guard let newest = rewindHistory.last, ms < newest.ms, id < soldiers.count else { return nil }
        let at = Swift.max(ms, newest.ms - RewindFrame.most)
        let who = ObjectIdentifier(soldiers[id])
        guard let j = rewindHistory.firstIndex(where: { $0.ms > at }), id < rewindHistory[j].pos.count, rewindHistory[j].who[id] == who else { return nil }
        let b = rewindHistory[j]
        guard j > 0, id < rewindHistory[j - 1].pos.count, rewindHistory[j - 1].who[id] == who else { return (b.pos[id], b.yaw[id], b.crouch[id]) }
        let a = rewindHistory[j - 1]
        let p = a.pos[id], q = b.pos[id]
        // A big jump is a respawn: they are shown where they went, not sliding there.
        if length(q - p) > 6 { return (q, b.yaw[id], b.crouch[id]) }
        let t = Float((at - a.ms) / (b.ms - a.ms))
        return (p + (q - p) * t, wrapAngle(a.yaw[id] + wrapAngle(b.yaw[id] - a.yaw[id]) * t), a.crouch[id] + (b.crouch[id] - a.crouch[id]) * t)
    }

    /// `hitTest`, with them where the shooter saw them at `ms` on the host's clock; at 0, where they are.
    func hitTest(_ t: Soldier, seenAt ms: Double, origin: float3, dir: float3, maxT: Float, pad: Float) -> (Float, Int)? {
        guard ms > 0, let past = rewound(t.id, at: ms) else { return hitTest(t, origin: origin, dir: dir, maxT: maxT, pad: pad) }
        let now = (pos: t.pos, yaw: t.yaw, crouch: t.crouch)
        t.pos = past.pos
        t.yaw = past.yaw
        t.crouch = past.crouch
        defer {
            t.pos = now.pos
            t.yaw = now.yaw
            t.crouch = now.crouch
        }
        return hitTest(t, origin: origin, dir: dir, maxT: maxT, pad: pad)
    }
}

/// How unevenly a remote player's input reaches the host, so that enough of it is kept in hand to play them smoothly
/// (`Game.playRemoteInput`). Their commands each cover a stretch of their own time; added up, that is their clock, and
/// each packet's arrival measured against it shows how late it ran against the fastest lately, as `PlaybackClock` does
/// for snapshots. On a steady connection the host keeps `Game.inputSlack` in hand, as before. On an uneven one (busy
/// Wi-Fi, a long way) their packets come late often enough that with that little they stood still and then jumped
/// ahead on everyone else's screen: a frame in ten (`NetLagTest`). Then it keeps enough to cover all but the latest
/// twentieth, up to `most`: they are shown that much later, and move evenly.
struct InputArrival {
    /// The most kept in hand, s.
    static let most: Float = 0.12
    /// How long arrivals are remembered for, s.
    static let memory: Double = 3

    /// Their time so far, by their commands.
    private var made: Double = 0
    /// When each packet arrived, and their time less that: the largest is the fastest trip.
    private var heard: [(at: Double, ahead: Double)] = []
    /// What to keep in hand, s.
    private(set) var slack = Game.inputSlack

    /// A packet arrived at `now` with `made` seconds of input not had before.
    mutating func hear(made more: Double, at now: Double) {
        made += more
        let ahead = made - now
        // A jump is a new player in this soldier, or a pause in their input: start again.
        if let last = heard.last, abs(ahead - last.ahead) > 0.3 { heard.removeAll() }
        heard.append((now, ahead))
        heard.removeAll { now - $0.at > InputArrival.memory }
        guard heard.count >= 20, let best = heard.map(\.ahead).max() else { return }
        let late = heard.map { best - $0.ahead }.sorted()
        let worst = late[Swift.min(late.count - 1, late.count * 19 / 20)]
        slack = Swift.min(Swift.max(Float(worst) * 1.2 + 0.008, Game.inputSlack), InputArrival.most)
    }
}
