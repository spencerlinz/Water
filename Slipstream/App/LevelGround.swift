import Foundation
import simd

/// Where the tests that measure things over open, level ground (a stride, a shot at someone 30 m ahead, a spear thrown
/// flat) find it, now that Austin's streets go up and down.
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

    /// How far someone standing at `p` sees along the ground that way, up to `reach`: chest height to chest height, up
    /// hill or down.
    static func view(_ world: World, _ p: float3, _ dir: float3, reach: Float) -> Float {
        guard let t = world.terrain else { return reach }
        // (From two metres out: a station's own cabinet stands at `p`.)
        let near = p + dir * 2, far = p + dir * reach
        let eye = float3(near.x, t.height(near.x, near.z) + 1.5, near.z)
        let to = float3(far.x, t.height(far.x, far.z) + 1.5, far.z)
        return world.raycast(origin: eye, dir: normalize(to - eye), maxT: length(to - eye)).map { $0.t + 2 } ?? reach
    }

    /// Whether the street in front of a station is open for `reach` metres.
    static func open(_ world: World, _ st: BuyStation, reach: Float = 40) -> Bool {
        view(world, st.pos, float3(sin(st.yaw), 0, cos(st.yaw)), reach: reach) >= reach
    }

    /// The station nearest a place. `--mech-test` stands at (-600, -80), west of downtown, and `--bot-mech-test` at
    /// (-600, -1640), up Lamar: level street, long views and room about them (found by running each at every station).
    static func station(_ r: RoyaleState, near x: Float, _ z: Float) -> BuyStation? {
        if let n = ProcessInfo.processInfo.environment["TEST_STATION"].flatMap(Int.init) { return r.stations[n] }
        func off(_ s: BuyStation) -> Float { length(float2(s.pos.x - x, s.pos.z - z)) }
        return r.stations.min { off($0) < off($1) }
    }

    /// The buy stations, best first for that: level round about, a long clear view in front, and open to the sides.
    static func stations(_ r: RoyaleState, _ world: World, reach: Float = 60) -> [BuyStation] {
        let scored = r.stations.enumerated().map { n, st -> (n: Int, st: BuyStation, cost: Float) in
            let front = view(world, st.pos, float3(sin(st.yaw), 0, cos(st.yaw)), reach: 90)
            let round = (0..<16).map { k in view(world, st.pos, float3(cos(Float(k) * .pi / 8), 0, sin(Float(k) * .pi / 8)), reach: 60) }
            let shut = Float(round.filter { $0 < 60 }.count)
            return (n, st, Swift.max(0, unevenness(world, st.pos, reach: reach) - 1) + (90 - front) / 15 + shut * 0.3)
        }
        if let n = ProcessInfo.processInfo.environment["TEST_STATION"].flatMap(Int.init) { return [r.stations[n]] }
        return scored.sorted { $0.cost != $1.cost ? $0.cost < $1.cost : $0.n < $1.n }.map(\.st)
    }
}
