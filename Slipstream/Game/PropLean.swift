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
    /// Leans every car standing on open ground to the ground under its wheels. (Its collision stays upright: at the grades
    /// there are streets on, that is within a hand's breadth of it.)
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
}
