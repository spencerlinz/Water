import Foundation
import simd

/// Where the tests that measure things over level ground (a stride, a shot at someone 30 m ahead, a spear thrown flat)
/// find it, now that Austin's streets go up and down.
enum LevelGround {
    /// The most the ground rises or falls from its height at `p` within `reach` metres.
    static func unevenness(_ world: World, _ p: float3, reach: Float) -> Float {
        guard let t = world.terrain else { return 0 }
        let y = t.height(p.x, p.z)
        var most: Float = 0
        for k in 0..<16 {
            let a = Float(k) * .pi / 8
            for d in stride(from: Float(10), through: reach, by: 10) { most = Swift.max(most, abs(t.height(p.x + cos(a) * d, p.z + sin(a) * d) - y)) }
        }
        return most
    }

    /// The buy stations, those standing on level ground first, in their own order; then the rest, the levellest first.
    static func stations(_ r: RoyaleState, _ world: World, reach: Float = 60) -> [BuyStation] {
        let all = r.stations.enumerated().map { (n: $0.offset, st: $0.element, off: unevenness(world, $0.element.pos, reach: reach)) }
        return all.sorted { a, b in
            let la = a.off < 1.5, lb = b.off < 1.5
            return la != lb ? la : la || a.off == b.off ? a.n < b.n : a.off < b.off
        }.map(\.st)
    }
}
