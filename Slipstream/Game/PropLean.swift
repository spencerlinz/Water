import Foundation
import simd

// Cars stand on the slope they are parked on, not level in the air over it.
extension CityProp {
    /// How it is turned: its yaw, and for a car on a hill the pitch and roll of the street under it.
    var turn: float4x4 {
        let y = float4x4(rotationY: yaw)
        return tilt == .zero ? y : y * float4x4(rotationX: tilt.x) * float4x4(rotationZ: tilt.y)
    }
}

extension CityModel {
    /// Leans every car standing on open ground to the ground under its wheels.
    func leanCars() {
        for i in props.indices where props[i].flags & CityProp.interior == 0 {
            let name = propModels[Int(props[i].model)], p = props[i]
            guard CarIndex.isCar(name) || name == "covered_car", abs(p.position.y - groundAt(p.position.x, p.position.z)) < 0.35 else { continue }
            let m = float4x4(rotationY: p.yaw)
            let ahead = m.transformPoint(float3(0, 0, 1.4)), side = m.transformPoint(float3(0.8, 0, 0))
            func under(_ o: float3) -> Float { groundAt(p.position.x + o.x, p.position.z + o.z) }
            let f = under(ahead), b = under(-ahead), r = under(side), l = under(-side)
            props[i].tilt = SIMD2(simd_clamp(-atan((f - b) / 2.8), -0.4, 0.4), simd_clamp(atan((r - l) / 1.6), -0.4, 0.4))
            props[i].position.y += (f + b + r + l) * 0.25 - groundAt(p.position.x, p.position.z)
        }
    }

    /// What a leaning car collides as: its upright prisms cut across into lengths, each lifted or lowered to where the
    /// lean puts it, so they climb the hill with it in steps no higher than a dozen centimetres.
    func leaningProp(_ p: CityProp, _ local: [Prism]) -> [Prism] {
        let scale = p.stretch * p.scale
        let m = float4x4(translation: p.position) * p.turn * float4x4(scale: scale)
        var out: [Prism] = []
        for pr in local where pr.points.count > 2 {
            let lo = pr.points.reduce(pr.points[0]) { simd_min($0, $1) }, hi = pr.points.reduce(pr.points[0]) { simd_max($0, $1) }
            let nz = Swift.max(1, Int(((hi.y - lo.y) * scale.z * abs(tan(p.tilt.x)) / 0.12).rounded(.up)))
            let nx = Swift.max(1, Int(((hi.x - lo.x) * scale.x * abs(tan(p.tilt.y)) / 0.12).rounded(.up)))
            let mid = (pr.y0 + pr.y1) * 0.5
            for k in 0..<nz {
                let z0 = lo.y + (hi.y - lo.y) * Float(k) / Float(nz), z1 = lo.y + (hi.y - lo.y) * Float(k + 1) / Float(nz)
                let row = CityModel.clip(CityModel.clip(pr.points, axis: 1, at: z0, above: true), axis: 1, at: z1, above: false)
                for i in 0..<nx {
                    let x0 = lo.x + (hi.x - lo.x) * Float(i) / Float(nx), x1 = lo.x + (hi.x - lo.x) * Float(i + 1) / Float(nx)
                    let cell = nx == 1 ? row : CityModel.clip(CityModel.clip(row, axis: 0, at: x0, above: true), axis: 0, at: x1, above: false)
                    guard cell.count > 2 else { continue }
                    let c = cell.reduce(.zero, +) / Float(cell.count)
                    out.append(Prism(points: cell.map { let w = m.transformPoint(float3($0.x, mid, $0.y)); return float2(w.x, w.z) },
                                     y0: m.transformPoint(float3(c.x, pr.y0, c.y)).y, y1: m.transformPoint(float3(c.x, pr.y1, c.y)).y))
                }
            }
        }
        return out
    }

    /// The part of an outline on one side of a line across it.
    private static func clip(_ p: [float2], axis: Int, at v: Float, above: Bool) -> [float2] {
        guard p.count > 2 else { return [] }
        let s: Float = above ? 1 : -1
        var out: [float2] = []
        for i in p.indices {
            let a = p[i], b = p[(i + 1) % p.count], da = (a[axis] - v) * s, db = (b[axis] - v) * s
            if da >= 0 { out.append(a) }
            if (da > 0 && db < 0) || (da < 0 && db > 0) { out.append(a + (b - a) * (da / (da - db))) }
        }
        return out
    }
}

extension Placer {
    /// The same placer on the ground where it stands now: a street climbs a good way under a long `moved`.
    func grounded() -> Placer {
        var p = self
        p.origin.y = b.terrain.height(origin.x, origin.z)
        return p
    }
}

extension Placer {
    /// Whether the ground under a long box standing here stays under its floor and over the bottom of its sides.
    func level(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float) -> Bool {
        for u in [u0, (u0 + u1) * 0.5, u1] {
            for v in [v0, v1] {
                let q = world(u, v, 0), d = b.ground(q.x, q.z) - q.y
                if d > 0.14 || d < -0.42 { return false }
            }
        }
        return true
    }
}
