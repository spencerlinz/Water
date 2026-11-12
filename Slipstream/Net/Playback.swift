import Foundation
import simd

/// The host's clock as a client reads it off the snapshots, and how far behind it the client shows everyone else.
///
/// Snapshots leave the host evenly and arrive unevenly. Showing them by when they arrived made the others speed up
/// and slow down with every late packet, and stop dead when one was later than the fixed 70 ms the client kept in
/// hand. Each snapshot now carries the host's own time. The client takes the one that got here fastest lately as
/// its measure of the host's clock, measures how late the rest run against it, and plays that much further behind:
/// little on a steady connection, more on an uneven one.
struct PlaybackClock {
    /// How long a snapshot is remembered for measuring the connection.
    static let memory: Double = 3
    /// The least and the most the others are shown behind the host.
    static let range: ClosedRange<Double> = 0.05...0.25
    /// How far past the newest snapshot a soldier is carried on at the speed they were going, when the next is late.
    static let coast: Double = 0.12

    /// How often the host sends.
    var interval: Double = 1.0 / 30
    /// Seconds behind the host's clock that the others are shown. It moves toward what the connection needs: up
    /// quickly, down slowly, and never fast enough to see.
    private(set) var delay: Double = 0.07
    /// When each recent snapshot arrived and the host's time less that: the largest is the fastest trip.
    private var heard: [(at: Double, ahead: Double)] = []

    /// A snapshot stamped `hostTime` arrived at `now` on this machine's clock.
    mutating func hear(hostTime: Double, at now: Double) {
        // A host clock that has jumped back is a different host, or one that started again.
        if let last = heard.last, hostTime - now < last.ahead - 5 { heard.removeAll() }
        heard.append((now, hostTime - now))
        heard.removeAll { now - $0.at > PlaybackClock.memory }
    }

    /// The host's time less this machine's, by the snapshot that travelled fastest lately.
    var ahead: Double? { heard.map(\.ahead).max() }

    /// How late snapshots have been running against the fastest: all but the worst twentieth are within this.
    var lateness: Double {
        guard let best = ahead, heard.count >= 4 else { return 0 }
        let late = heard.map { best - $0.ahead }.sorted()
        return late[Swift.min(late.count - 1, late.count * 19 / 20)]
    }

    /// What the delay should be for the connection as it has been: half a send in hand, and room for the lateness.
    var wanted: Double {
        let need = interval * 1.5 + lateness * 1.3 + 0.005
        return Swift.min(Swift.max(need, PlaybackClock.range.lowerBound), PlaybackClock.range.upperBound)
    }

    /// Moves the delay toward what is wanted. Changing it stretches or squeezes what is being shown, so it changes by
    /// at most a tenth of the time that passes when growing and a fiftieth when shrinking.
    mutating func advance(dt: Double) {
        delay += Swift.min(Swift.max(wanted - delay, -0.02 * dt), 0.10 * dt)
    }

    /// The moment on the host's clock to show at `now`, once anything has been heard.
    func playhead(at now: Double) -> Double? {
        ahead.map { now + $0 - delay }
    }

    /// Where the playhead falls among snapshots taken at `times` (in order): between which two and how far from the
    /// first to the second, or how long past the newest, which is coasted through up to `coast`.
    static func place(_ playhead: Double, among times: [Double]) -> (from: Int, to: Int, part: Float, past: Float)? {
        guard let first = times.first, let last = times.last else { return nil }
        if playhead >= last { return (times.count - 1, times.count - 1, 0, Float(Swift.min(playhead - last, coast))) }
        if playhead <= first { return (0, 0, 0, 0) }
        for i in 0..<(times.count - 1) where times[i] <= playhead && times[i + 1] > playhead {
            return (i, i + 1, Float((playhead - times[i]) / (times[i + 1] - times[i])), 0)
        }
        return (times.count - 1, times.count - 1, 0, 0)
    }
}
