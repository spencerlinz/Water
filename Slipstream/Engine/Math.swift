import Foundation
import simd

typealias float2 = SIMD2<Float>
typealias float3 = SIMD3<Float>
typealias float4 = SIMD4<Float>

extension float4x4 {
    static let identity = matrix_identity_float4x4

    init(translation t: float3) {
        self = matrix_identity_float4x4
        columns.3 = float4(t.x, t.y, t.z, 1)
    }

    init(scale s: float3) {
        self = float4x4(diagonal: float4(s.x, s.y, s.z, 1))
    }

    init(rotationY a: Float) {
        let c = cos(a), s = sin(a)
        self = float4x4(columns: (float4(c, 0, -s, 0), float4(0, 1, 0, 0), float4(s, 0, c, 0), float4(0, 0, 0, 1)))
    }

    init(rotationX a: Float) {
        let c = cos(a), s = sin(a)
        self = float4x4(columns: (float4(1, 0, 0, 0), float4(0, c, s, 0), float4(0, -s, c, 0), float4(0, 0, 0, 1)))
    }

    init(rotationZ a: Float) {
        let c = cos(a), s = sin(a)
        self = float4x4(columns: (float4(c, s, 0, 0), float4(-s, c, 0, 0), float4(0, 0, 1, 0), float4(0, 0, 0, 1)))
    }

    /// Rigid transform from a quaternion and translation.
    init(q: simd_quatf, t: float3) {
        self = float4x4(q)
        columns.3 = float4(t.x, t.y, t.z, 1)
    }

    /// Reversed-Z infinite perspective. `near` maps to depth 1, infinity to 0.
    static func perspective(fovY: Float, aspect: Float, near: Float) -> float4x4 {
        let f = 1 / tan(fovY * 0.5)
        return float4x4(columns: (
            float4(f / aspect, 0, 0, 0),
            float4(0, f, 0, 0),
            float4(0, 0, 0, -1),
            float4(0, 0, near, 0)
        ))
    }

    static func ortho(left: Float, right: Float, bottom: Float, top: Float, near: Float, far: Float) -> float4x4 {
        let rl = right - left, tb = top - bottom, fn = far - near
        return float4x4(columns: (
            float4(2 / rl, 0, 0, 0),
            float4(0, 2 / tb, 0, 0),
            float4(0, 0, -1 / fn, 0),
            float4(-(right + left) / rl, -(top + bottom) / tb, -near / fn, 1)
        ))
    }

    static func lookAt(eye: float3, target: float3, up: float3) -> float4x4 {
        let f = normalize(target - eye)
        let s = normalize(cross(f, up))
        let u = cross(s, f)
        return float4x4(columns: (
            float4(s.x, u.x, -f.x, 0),
            float4(s.y, u.y, -f.y, 0),
            float4(s.z, u.z, -f.z, 0),
            float4(-dot(s, eye), -dot(u, eye), dot(f, eye), 1)
        ))
    }

    var translation: float3 { float3(columns.3.x, columns.3.y, columns.3.z) }

    func transformPoint(_ p: float3) -> float3 {
        let v = self * float4(p.x, p.y, p.z, 1)
        return float3(v.x, v.y, v.z)
    }

    func transformDir(_ p: float3) -> float3 {
        let v = self * float4(p.x, p.y, p.z, 0)
        return float3(v.x, v.y, v.z)
    }

    /// Inverse for matrices composed only of rotation and translation.
    var rigidInverse: float4x4 {
        let r = float3x3(float3(columns.0.x, columns.0.y, columns.0.z),
                         float3(columns.1.x, columns.1.y, columns.1.z),
                         float3(columns.2.x, columns.2.y, columns.2.z)).transpose
        let t = -(r * translation)
        return float4x4(columns: (
            float4(r.columns.0, 0), float4(r.columns.1, 0), float4(r.columns.2, 0), float4(t.x, t.y, t.z, 1)
        ))
    }
}

/// The world forward vector for a yaw / pitch pair. Yaw 0 looks down -Z; positive yaw turns left.
@inline(__always)
func viewForward(yaw: Float, pitch: Float) -> float3 {
    let cp = cos(pitch)
    return float3(-sin(yaw) * cp, sin(pitch), -cos(yaw) * cp)
}

@inline(__always) func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) func saturate(_ x: Float) -> Float { min(max(x, 0), 1) }
@inline(__always) func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = saturate((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}

func wrapAngle(_ a: Float) -> Float {
    var x = a.truncatingRemainder(dividingBy: 2 * .pi)
    if x > .pi { x -= 2 * .pi }
    if x < -.pi { x += 2 * .pi }
    return x
}

/// Frame-rate independent exponential approach.
@inline(__always) func damp(_ a: Float, _ b: Float, _ rate: Float, _ dt: Float) -> Float {
    lerp(a, b, 1 - exp(-rate * dt))
}

/// Where `randf` gets its numbers: the system's, unless a headless tool seeds it so a run can be repeated.
struct SimRandom: RandomNumberGenerator {
    var state: UInt64?
    mutating func next() -> UInt64 {
        guard var z = state else {
            var sys = SystemRandomNumberGenerator()
            return sys.next()
        }
        z &+= 0x9E37_79B9_7F4A_7C15
        state = z
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
var simRandom = SimRandom()

func randf(_ a: Float, _ b: Float) -> Float { Float.random(in: a...b, using: &simRandom) }

struct AABB {
    var min: float3
    var max: float3

    var center: float3 { (min + max) * 0.5 }
    var size: float3 { max - min }

    func contains(_ p: float3) -> Bool {
        p.x >= min.x && p.x <= max.x && p.y >= min.y && p.y <= max.y && p.z >= min.z && p.z <= max.z
    }

    func overlaps(_ o: AABB) -> Bool {
        min.x < o.max.x && max.x > o.min.x && min.y < o.max.y && max.y > o.min.y && min.z < o.max.z && max.z > o.min.z
    }

    /// Slab test. Returns the entry distance when the ray hits within `maxT`.
    @inline(__always)
    func raycast(origin: float3, invDir: float3, maxT: Float) -> Float? {
        let t0 = (min - origin) * invDir
        let t1 = (max - origin) * invDir
        let tmin = simd_reduce_max(simd_min(t0, t1))
        let tmax = simd_reduce_min(simd_max(t0, t1))
        if tmax < 0 || tmin > tmax || tmin > maxT { return nil }
        return Swift.max(tmin, 0)
    }
}

/// Ray vs capsule (segment a-b, radius r). Returns distance along the normalized ray.
func rayCapsule(origin: float3, dir: float3, a: float3, b: float3, r: Float) -> Float? {
    let ab = b - a
    let ao = origin - a
    let abab = dot(ab, ab)
    let abd = dot(ab, dir)
    let abo = dot(ab, ao)
    let A = abab - abd * abd
    let B = abab * dot(dir, ao) - abd * abo
    let C = abab * dot(ao, ao) - abo * abo - r * r * abab
    if abs(A) > 1e-6 {
        let h = B * B - A * C
        if h >= 0 {
            let t = (-B - sqrt(h)) / A
            let y = abo + t * abd
            if y > 0 && y < abab && t >= 0 { return t }
        }
    }
    let t1 = raySphere(origin: origin, dir: dir, center: a, r: r)
    let t2 = raySphere(origin: origin, dir: dir, center: b, r: r)
    switch (t1, t2) {
    case let (x?, y?): return Swift.min(x, y)
    case let (x?, nil): return x
    case let (nil, y?): return y
    default: return nil
    }
}

func raySphere(origin: float3, dir: float3, center: float3, r: Float) -> Float? {
    let oc = origin - center
    let b = dot(oc, dir)
    let c = dot(oc, oc) - r * r
    let h = b * b - c
    if h < 0 { return nil }
    let t = -b - sqrt(h)
    return t >= 0 ? t : nil
}
