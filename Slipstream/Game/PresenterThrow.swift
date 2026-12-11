import Foundation
import simd

extension Presenter {
    /// The path of the throw being aimed (`Game.throwPath`): a string of lights along it, running out from the hand, and
    /// a ring lying on what it will hit: amber, red on an enemy mech. Where a cluster splits a brighter one, and the
    /// ring as wide as its bomblets go.
    func addThrowPath(_ f: RenderFrame) {
        guard let path = game.throwPath(), path.points.count > 1 else { return }
        let right = float3(view: f.yaw, axis: 0, pitch: f.pitch), up = float3(view: f.yaw, axis: 1, pitch: f.pitch)
        let onMech = path.end?.mech == true
        let tint = onMech ? float3(4.2, 0.5, 0.25) : float3(4.2, 2.2, 0.5)
        func dot(_ p: float3, _ scale: Float, _ bright: Float) {
            let far = length(p - f.eye)
            // As big on screen far off as near, or it could not be seen.
            let size = Swift.max(0.025, far * 0.0055) * scale
            addFlash(to: &f.particles, at: p, size: size, right: right, up: up, color: float4(tint * bright, 0.55 * Swift.min(bright, 1)))
        }
        // Evenly spaced along it, closer together near the hand, creeping outward.
        var gone: Float = 0, next: Float = 1.0 + 0.5 * fmod(f.time * 2.4, 1)
        for i in 1..<path.points.count {
            let a = path.points[i - 1], b = path.points[i], l = length(b - a)
            while next <= gone + l && l > 1e-4 {
                let p = a + (b - a) * ((next - gone) / l)
                dot(p, 1, path.splits.map { i > $0 } == true ? 0.45 : 0.9)
                next += Swift.max(0.5, length(p - f.eye) * 0.03)
            }
            gone += l
        }
        if let s = path.splits, s < path.points.count { dot(path.points[s], 3.2, 1.2) }
        guard let end = path.end else {
            if let last = path.points.last { dot(last, 3, 1) }
            return
        }
        let n = end.normal
        let u = normalize(cross(n, abs(n.y) > 0.9 ? float3(1, 0, 0) : float3(0, 1, 0)))
        let w = cross(n, u)
        let count = path.ring > 2 ? 56 : 28
        for k in 0..<count {
            let a = (Float(k) + fmod(f.time * 1.5, 1)) / Float(count) * 2 * .pi
            dot(end.at + n * 0.12 + (u * cos(a) + w * sin(a)) * path.ring, 1.1, 1)
        }
        dot(end.at + n * 0.12, 2, 1.2)
    }
}
