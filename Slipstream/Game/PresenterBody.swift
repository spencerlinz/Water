import Foundation
import Metal
import simd

// How everyone alive and on their own two feet stands, walks, runs, crouches, jumps and holds a gun, seen from outside.
// Nothing here is a recorded clip: the whole body is worked out each frame from how people move. The feet come first
// (planted in the world while they stand, stepping round as they turn; heel, flat, toe while they walk), then the hips
// over them, the back, neck and head, then the gun where a trained shooter carries it, and the arms onto the gun.
//
// Model space throughout: metres, x ahead, y up, z to the right. A turn about y is to the left when positive, about z
// tips up (back), about x leans to the right.

/// One soldier's body from frame to frame.
struct BodyAnim {
    /// A foot on the ground: where its ankle is (in the world, at the ground's height) and which way the toes point.
    struct Foot {
        var at = float3.zero
        var yaw: Float = 0
        /// The slope under it: how much the ground rises a metre ahead of the toes.
        var rise: Float = 0
        /// Stepping to a new place: from where, and how far through the step (1 is planted).
        var from = float3.zero
        var fromYaw: Float = 0
        var step: Float = 1
        var time: Float = 0.3
    }
    var left = Foot(), right = Foot()
    var placed = false
    /// How long both feet have been planted.
    var settled: Float = 0
    /// Eased shares: moving, down on one knee, the gun up and ready, carried at a sprint, standing easy, and the hands
    /// busy with a magazine or a grenade.
    var move: Float = 0
    var kneel: Float = 0
    var ready: Float = 0
    var sprint: Float = 0
    var easy: Float = 0
    var reload: Float = 0
    var throwing: Float = 0
    var draw: Float = 0
    /// Since they last fired, aimed or were hurt.
    var calm: Float = 10
    /// Which way they faced when they knelt.
    var kneelYaw: Float = 0
    /// Going backward: the stride played in reverse.
    var back = false
    /// Out of breath, 0 to 1.
    var exert: Float = 0
    /// How far below the body's feet the lower foot's ground is, eased.
    var low: Float = 0
    /// Where someone standing easy is looking (turn, tilt), where they are about to look, and when.
    var glance = float2.zero
    var glanceTo = float2.zero
    var glanceT: Float = 0
    var glanceN: Float = 0
    /// The gun in hand as last posed: weapon space to the body's own.
    var gun: float4x4?
    /// Its magazine while it's being changed, moved from its place in the gun; nil while it is where it belongs.
    var magazine: float4x4?
}

/// For working on the poses: numbers read from the file named by GFX_TUNE, a name and its value on each line.
enum Tune {
    static let table: [String: Float] = {
        guard let path = ProcessInfo.processInfo.environment["GFX_TUNE"], let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [:] }
        var t: [String: Float] = [:]
        for line in text.split(separator: "\n") {
            let p = line.split(separator: " ")
            if p.count >= 2, let v = Float(p[1]) { t[String(p[0])] = v }
        }
        return t
    }()
}
func T(_ k: String, _ d: Float) -> Float { Tune.table.isEmpty ? d : Tune.table[k] ?? d }

/// How one speed is walked or run.
struct Gait {
    var speed: Float
    /// Metres a full cycle (two steps), and the share of it each foot is down.
    var stride: Float, duty: Float
    /// How much of the ground a foot covers while down is ahead of the hips.
    var front: Float
    /// The foot's angle as it lands and as it leaves (radians, toes up), and how high the ankle is picked up between.
    var land: Float, leave: Float, lift: Float
    /// Each foot's distance from the middle.
    var width: Float
    /// The hips: how much lower than standing straight, how much they rise and fall (up over the planted leg when
    /// walking, down on it when running), move and lean over it, and turn with the stride.
    var drop: Float, bob: Float, sway: Float, list: Float, turn: Float
    /// The chest's turn against the hips, and the whole body's lean into it.
    var twist: Float, lean: Float

    static let upright = tuned("u", [
        Gait(speed: 0.0, stride: 0.80, duty: 0.70, front: 0.48, land: 0.12, leave: -0.45, lift: 0.03, width: 0.095, drop: 0.030, bob: 0.004, sway: 0.022, list: 0.03, turn: 0.05, twist: 0.05, lean: 0.03),
        Gait(speed: 1.4, stride: 1.40, duty: 0.62, front: 0.46, land: 0.30, leave: -0.75, lift: 0.035, width: 0.085, drop: 0.042, bob: 0.014, sway: 0.020, list: 0.06, turn: 0.10, twist: 0.09, lean: 0.05),
        Gait(speed: 2.4, stride: 1.85, duty: 0.54, front: 0.44, land: 0.26, leave: -0.88, lift: 0.07, width: 0.080, drop: 0.062, bob: 0.010, sway: 0.016, list: 0.06, turn: 0.12, twist: 0.10, lean: 0.09),
        Gait(speed: 3.4, stride: 2.30, duty: 0.44, front: 0.41, land: 0.14, leave: -0.95, lift: 0.14, width: 0.072, drop: 0.074, bob: -0.018, sway: 0.012, list: 0.055, turn: 0.13, twist: 0.11, lean: 0.13),
        Gait(speed: 4.6, stride: 2.85, duty: 0.35, front: 0.37, land: 0.07, leave: -1.02, lift: 0.21, width: 0.066, drop: 0.080, bob: -0.026, sway: 0.010, list: 0.05, turn: 0.14, twist: 0.13, lean: 0.17),
        Gait(speed: 7.2, stride: 3.90, duty: 0.26, front: 0.35, land: 0.02, leave: -1.12, lift: 0.33, width: 0.055, drop: 0.085, bob: -0.030, sway: 0.008, list: 0.05, turn: 0.18, twist: 0.20, lean: 0.27),
        Gait(speed: 11, stride: 5.20, duty: 0.20, front: 0.35, land: 0.0, leave: -1.15, lift: 0.40, width: 0.050, drop: 0.085, bob: -0.032, sway: 0.006, list: 0.05, turn: 0.20, twist: 0.22, lean: 0.32),
        Gait(speed: 18, stride: 7.60, duty: 0.14, front: 0.35, land: 0.0, leave: -1.15, lift: 0.42, width: 0.050, drop: 0.085, bob: -0.032, sway: 0.006, list: 0.05, turn: 0.20, twist: 0.22, lean: 0.36),
    ])
    static let crouched = tuned("c", [
        Gait(speed: 0.0, stride: 0.70, duty: 0.70, front: 0.52, land: 0.08, leave: -0.45, lift: 0.03, width: 0.120, drop: 0.45, bob: 0.0, sway: 0.020, list: 0.02, turn: 0.05, twist: 0.04, lean: 0.50),
        Gait(speed: 2.2, stride: 1.35, duty: 0.58, front: 0.52, land: 0.16, leave: -0.70, lift: 0.06, width: 0.110, drop: 0.45, bob: 0.006, sway: 0.020, list: 0.03, turn: 0.10, twist: 0.06, lean: 0.54),
        Gait(speed: 5.0, stride: 2.20, duty: 0.40, front: 0.46, land: 0.08, leave: -0.85, lift: 0.14, width: 0.090, drop: 0.36, bob: -0.012, sway: 0.012, list: 0.03, turn: 0.13, twist: 0.08, lean: 0.56),
    ])

    static func tuned(_ name: String, _ table: [Gait]) -> [Gait] {
        let fields: [(String, WritableKeyPath<Gait, Float>)] = [("stride", \.stride), ("duty", \.duty), ("front", \.front), ("land", \.land), ("leave", \.leave), ("lift", \.lift), ("width", \.width),
                                                               ("drop", \.drop), ("bob", \.bob), ("sway", \.sway), ("list", \.list), ("turn", \.turn), ("twist", \.twist), ("lean", \.lean)]
        var out = table
        for i in out.indices { for f in fields { out[i][keyPath: f.1] = T("\(name)\(i).\(f.0)", out[i][keyPath: f.1]) } }
        return out
    }

    static func mix(_ a: Gait, _ b: Gait, _ t: Float) -> Gait {
        Gait(speed: lerp(a.speed, b.speed, t), stride: lerp(a.stride, b.stride, t), duty: lerp(a.duty, b.duty, t), front: lerp(a.front, b.front, t),
             land: lerp(a.land, b.land, t), leave: lerp(a.leave, b.leave, t), lift: lerp(a.lift, b.lift, t), width: lerp(a.width, b.width, t),
             drop: lerp(a.drop, b.drop, t), bob: lerp(a.bob, b.bob, t), sway: lerp(a.sway, b.sway, t), list: lerp(a.list, b.list, t),
             turn: lerp(a.turn, b.turn, t), twist: lerp(a.twist, b.twist, t), lean: lerp(a.lean, b.lean, t))
    }

    static func at(_ speed: Float, _ table: [Gait]) -> Gait {
        guard let above = table.firstIndex(where: { $0.speed >= speed }) else { return table[table.count - 1] }
        guard above > 0 else { return table[0] }
        let a = table[above - 1], b = table[above]
        return mix(a, b, (speed - a.speed) / (b.speed - a.speed))
    }

    /// A foot at `p` of its cycle, 0 as it lands: how far along the way they are going the foot is (from under the hips,
    /// as if flat), how high it is picked up, its angle (toes up), its toes' angle, and how much weight it takes.
    func foot(_ p: Float) -> (along: Float, up: Float, pitch: Float, toes: Float, weight: Float) {
        let down = stride * duty
        let ahead = down * front, behind = ahead - down
        if p < duty {
            // Down: carried back under them just as fast as they go on. The heel lands, the foot comes flat, and the
            // heel leaves the ground well before the toes do.
            let k = p / duty
            let heelUp = lerp(0.5, 0.3, saturate((speed - 2) / 3))
            let rolling = k > heelUp ? (k - heelUp) / (1 - heelUp) : 0
            let pitch = land * (1 - smoothstep(0, 0.16, k)) + leave * rolling * rolling * (1.6 - 0.6 * rolling)
            let weight = smoothstep(0, 0.12, k) * (1 - smoothstep(0.86, 1, k))
            return (lerp(ahead, behind, k), 0, pitch, Swift.max(pitch, 0), weight)
        }
        let q = (p - duty) / (1 - duty)
        // Up: on a little further behind as it leaves, then swung through and reaching ahead, drawn back as it lands.
        let slope = -stride * (1 - duty)
        let off = slope * lerp(0.9, 0.35, saturate((speed - 1.5) / 3)), on = slope * lerp(0.8, 0.45, saturate((speed - 1.5) / 3))
        let q2 = q * q, q3 = q2 * q
        let along = (2 * q3 - 3 * q2 + 1) * behind + (q3 - 2 * q2 + q) * off + (-2 * q3 + 3 * q2) * ahead + (q3 - q2) * on
        let up = lift * sin(.pi * pow(q, 0.72))
        // The toes trail as it leaves, further the faster, and come up level before it lands.
        let trail = leave * lerp(1, 1.12, saturate((speed - 3) / 3))
        let mid: Float = lerp(-0.12, -0.3, saturate((speed - 2) / 4))
        let pitch: Float
        if q < 0.22 { pitch = lerp(leave, trail, smoothstep(0, 0.22, q)) }
        else if q < 0.62 { pitch = lerp(trail, mid, smoothstep(0.22, 0.62, q)) }
        else { pitch = lerp(mid, land, smoothstep(0.62, 0.95, q)) }
        return (along, up, pitch, pitch * smoothstep(0, 0.3, q), 0)
    }
}

/// What the poses are worked out in and from: each joint's turn and place in the body's own space, and what the
/// skeleton and the guns are like.
final class BodyKit {
    let rig: HumanRig
    let q: UnsafeMutablePointer<simd_quatf>
    let p: UnsafeMutablePointer<float3>
    /// Each joint as it was bound: its turn in the body's space, and its place from its parent's.
    let bind: [simd_quatf]
    let offset: [float3]
    let thigh, shin, upperArm, foreArm: Float
    let ankle: Float
    /// From the ankle to the ball of the foot, and to the bottom of the heel.
    let ball: float3, heel: float3
    /// A gun's holds, in its own space.
    struct Hold {
        var rightWrist: float3, leftWrist: float3
        var rightHand: simd_quatf, leftHand: simd_quatf
        var fingers: [(joint: Int, q: simd_quatf)]
    }
    var holds: [Int: Hold] = [:]
    var butts: [WeaponKind: float3] = [:]
    /// The guns being cut for their magazines (`cutMagazine`).
    var cutting: Set<ObjectIdentifier> = []
    /// Hands with nothing in them: hanging loose, and half closed as they run.
    var looseLeft: [(joint: Int, q: simd_quatf)] = []
    var looseRight: [(joint: Int, q: simd_quatf)] = []

    init(_ rig: HumanRig) {
        self.rig = rig
        q = .allocate(capacity: rig.jointCount)
        p = .allocate(capacity: rig.jointCount)
        q.initialize(repeating: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), count: rig.jointCount)
        p.initialize(repeating: .zero, count: rig.jointCount)
        bind = rig.bindGlobal.map { simd_normalize(simd_quatf($0)) }
        offset = rig.restPose.t
        func apart(_ a: Int, _ b: Int) -> Float { length(rig.bindGlobal[a].translation - rig.bindGlobal[b].translation) }
        thigh = apart(rig.lUp, rig.lLeg)
        shin = apart(rig.lLeg, rig.lFoot)
        upperArm = apart(rig.lArm, rig.lFore)
        foreArm = apart(rig.lFore, rig.lHand)
        ankle = (rig.bindGlobal[rig.lFoot].translation.y + rig.bindGlobal[rig.rFoot].translation.y) * 0.5
        let toe = rig.bindGlobal[rig.lToe].translation - rig.bindGlobal[rig.lFoot].translation
        ball = float3(toe.x, -ankle, 0)
        heel = float3(-0.055, -ankle, 0)
        for o in rig.outfits.joined() { BodyKit.easeHems(o, rig) }
    }

    /// The straight trousers' hems were tied to the feet, and splayed into bells each time a heel came up. They hang from
    /// the shins, giving a little with the foot.
    private static func easeHems(_ o: Outfit, _ rig: HumanRig) {
        let count = o.skinBuffer.length / MemoryLayout<SkinVertex>.stride
        guard o.parts.contains(where: { $0.name.contains("worksuit") }), o.vertexBuffer.length / MemoryLayout<Vertex>.stride == count else { return }
        let skin = o.skinBuffer.contents().bindMemory(to: SkinVertex.self, capacity: count)
        let index = o.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: o.indexBuffer.length / 4)
        let feet: [Float: Float] = [Float(rig.lFoot): Float(rig.lLeg), Float(rig.lToe): Float(rig.lLeg), Float(rig.rFoot): Float(rig.rLeg), Float(rig.rToe): Float(rig.rLeg)]
        var done = Set<UInt32>()
        for part in o.parts where part.name.contains("worksuit") {
            for i in part.start..<part.start + part.count where done.insert(index[i]).inserted {
                let v = skin[Int(index[i])]
                let joints = [v.j0, v.j1, v.j2, v.j3], weights = [v.w0, v.w1, v.w2, v.w3]
                var kept: [Float: Float] = [:]
                for (j, w) in zip(joints, weights) where w > 0 {
                    if let shin = feet[j] {
                        kept[j, default: 0] += w * T("hem", 0.3)
                        kept[shin, default: 0] += w * (1 - T("hem", 0.3))
                    } else {
                        kept[j, default: 0] += w
                    }
                }
                // (The four that count most; the first is never nothing.)
                let most = kept.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.prefix(4), all = most.reduce(0) { $0 + $1.value }
                func at(_ k: Int) -> (Float, Float) { k < most.count ? (most[most.startIndex + k].key, most[most.startIndex + k].value / all) : (0, 0) }
                let (a, b, c, d) = (at(0), at(1), at(2), at(3))
                skin[Int(index[i])] = SkinVertex(j0: a.0, j1: b.0, j2: c.0, j3: d.0, w0: a.1, w1: b.1, w2: c.1, w3: d.1)
            }
        }
    }

    deinit {
        q.deallocate()
        p.deallocate()
    }

    /// Puts a joint where its parent carries it, turned to `world` in the body's space.
    @inline(__always) func set(_ j: Int, _ world: simd_quatf, shift: float3 = .zero) {
        let parent = rig.parents[j]
        q[j] = world
        p[j] = p[parent] + q[parent].act(offset[j]) + shift
    }

    /// The same, as a turn away from how it was bound.
    @inline(__always) func turn(_ j: Int, _ r: simd_quatf, shift: float3 = .zero) { set(j, simd_normalize(r * bind[j]), shift: shift) }

    /// A point fixed to a joint, given where it is in the bind pose.
    func carried(_ j: Int, _ point: float3) -> float3 { p[j] + (q[j] * bind[j].inverse).act(point - rig.bindGlobal[j].translation) }

    /// The turn that takes a bone lying along `d0`, bending about `n0`, to one along `d1` bending about `n1`.
    static func aim(_ d0: float3, _ n0: float3, _ d1: float3, _ n1: float3) -> simd_quatf {
        func basis(_ d: float3, _ n: float3) -> float3x3 {
            let z = normalize(n - d * dot(n, d))
            return float3x3(d, cross(z, d), z)
        }
        return simd_quatf(basis(d1, n1) * basis(d0, n0).transpose)
    }

    /// Where the middle joint of a leg or arm goes: the two bones' lengths, from `a` to `c`, bending toward `pole`.
    /// Also the side it bends to, and where the end can really get to.
    static func bend(from a: float3, to c: float3, _ l1: Float, _ l2: Float, pole: float3, reach: Float = 0.998) -> (middle: float3, side: float3, dir: float3, end: float3) {
        var d = c - a
        var dist = length(d)
        d = dist > 1e-5 ? d / dist : float3(0, -1, 0)
        dist = simd_clamp(dist, abs(l1 - l2) + 0.01, (l1 + l2) * reach)
        let along = simd_clamp((l1 * l1 + dist * dist - l2 * l2) / (2 * dist), -l1, l1)
        let out = Swift.max(0, l1 * l1 - along * along).squareRoot()
        var side = pole - d * dot(pole, d)
        if length_squared(side) < 1e-6 { side = float3(1, 0, 0) - d * d.x }
        side = normalize(side)
        return (a + d * along + side * out, side, d, a + d * dist)
    }

    /// A leg onto its foot: the thigh and shin turned about the knee's own hinge, the foot and toes as given.
    func leg(left: Bool, ankle target: float3, knee: float3, foot: simd_quatf, toes: simd_quatf) {
        let (up, low, end, toe) = left ? (rig.lUp, rig.lLeg, rig.lFoot, rig.lToe) : (rig.rUp, rig.rLeg, rig.rFoot, rig.rToe)
        let hip = p[rig.hips] + q[rig.hips].act(offset[up])
        let b = BodyKit.bend(from: hip, to: target, thigh, shin, pole: knee)
        let h0 = rig.bindGlobal[up].translation, k0 = rig.bindGlobal[low].translation, f0 = rig.bindGlobal[end].translation
        // The knee's hinge runs across the body, as bound; the leg bends toward `side`.
        let ahead = float3(1, 0, 0)
        turn(up, BodyKit.aim(normalize(k0 - h0), ahead, normalize(b.middle - hip), b.side))
        turn(low, BodyKit.aim(normalize(f0 - k0), ahead, normalize(b.end - b.middle), b.side))
        turn(end, foot)
        turn(toe, toes)
    }

    /// An arm onto its hand: the wrist at `wrist`, the hand turned to `hand` (its whole turn, not from bound), the
    /// elbow toward `pole`. The forearm rolls with the hand, as a forearm does. Returns how far short it fell.
    @discardableResult
    func arm(left: Bool, wrist: float3, hand: simd_quatf, pole: float3) -> Float {
        let (up, low, end) = left ? (rig.lArm, rig.lFore, rig.lHand) : (rig.rArm, rig.rFore, rig.rHand)
        let chest = q[rig.spine2] * bind[rig.spine2].inverse
        let shoulder = p[rig.parents[up]] + q[rig.parents[up]].act(offset[up])
        let b = BodyKit.bend(from: shoulder, to: wrist, upperArm, foreArm, pole: pole, reach: 0.995)
        let s0 = rig.bindGlobal[up].translation, e0 = rig.bindGlobal[low].translation, w0 = rig.bindGlobal[end].translation
        let u0 = normalize(e0 - s0), f0 = normalize(w0 - e0), n0 = normalize(cross(u0, f0))
        let u1 = normalize(b.middle - shoulder), f1 = normalize(b.end - b.middle), n1 = normalize(cross(b.side, b.dir))
        // The upper arm rolls most of the way to the elbow's own hinge; all of it would wring the shoulder.
        let least = simd_quatf(from: chest.act(u0), to: u1) * chest
        turn(up, simd_slerp(least, BodyKit.aim(u0, n0, u1, n1), T("arm.roll", 0.7)))
        // The forearm on its hinge, then rolled so that the wrist only bends.
        let fore = simd_normalize(BodyKit.aim(f0, n0, f1, n1) * bind[low])
        let bone = normalize(offset[end])
        let bent = fore.inverse * hand * (bind[low].inverse * bind[end]).inverse
        set(low, simd_normalize(fore * simd_quatf(angle: 2 * atan2(dot(bent.imag, bone), bent.real), axis: bone)))
        set(end, hand)
        return length(b.end - wrist)
    }

    /// The fingers (each its own turn from its parent's), after the hands.
    func fingers(_ list: [(joint: Int, q: simd_quatf)]) {
        for f in list { set(f.joint, q[rig.parents[f.joint]] * f.q) }
    }
}

@inline(__always) private func about(_ yaw: Float, _ pitch: Float = 0, _ roll: Float = 0) -> simd_quatf {
    simd_quatf(angle: yaw, axis: float3(0, 1, 0)) * simd_quatf(angle: pitch, axis: float3(0, 0, 1)) * simd_quatf(angle: roll, axis: float3(1, 0, 0))
}
@inline(__always) private func mix(_ a: float3, _ b: float3, _ t: Float) -> float3 { a + (b - a) * t }
/// A smooth wander between -1 and 1, never quite repeating.
@inline(__always) private func wander(_ t: Float, _ seed: Float) -> Float {
    (sin(t + seed * 6.1) + 0.6 * sin(t * 1.73 + seed * 2.3) + 0.4 * sin(t * 0.47 + seed * 9.7)) / 2
}

extension Presenter {
    /// How someone stands when nothing is happening to them: which way their weight is and where their feet are.
    struct Ease {
        /// The leg that takes the weight: -1 left, 1 right.
        var leg: Float
        /// Each foot: ahead, out from the middle, and the toes turned out.
        var left: float3, right: float3
        /// The chest turned, and how the gun is carried (`EasyCarry`).
        var chest: Float
        var carry: Int
    }
    static let eases: [Ease] = [
        Ease(leg: 1, left: float3(0.07, 0.125, 0.30), right: float3(-0.035, 0.085, 0.22), chest: -0.14, carry: 0),
        Ease(leg: -1, left: float3(-0.02, 0.085, 0.16), right: float3(0.055, 0.135, 0.42), chest: 0.05, carry: 1),
        Ease(leg: 1, left: float3(0.02, 0.14, 0.36), right: float3(-0.02, 0.09, 0.20), chest: -0.08, carry: 2),
        Ease(leg: -1, left: float3(0.0, 0.095, 0.20), right: float3(-0.05, 0.12, 0.40), chest: -0.2, carry: 0),
    ]

    /// The body of anyone alive who isn't one of the dead: `updatePose` hands over to this.
    func poseBody(_ s: Soldier, dt: Float) {
        let a = rig, k = bodyKit
        let up = float3(0, 1, 0)
        var b = s.anim.body
        defer { s.anim.body = b }
        let root = rootMatrix(s)
        let base = root.columns.3.y
        let bodyYaw = atan2(-root.columns.0.x, -root.columns.0.z)
        let seed = Float((s.id &* 7919) % 997) / 997
        let t = s.anim.idleT
        let w = s.heldWeapon
        let suited = s.kit.suit
        let knifeOnly = s.knifeInHand
        let long = !w.isHandgun
        let staged = s.id >= Presenter.lineUpIDBase && s.id < Presenter.emptySuitIDBase

        // MARK: what they are doing

        let horizontal = float3(s.vel.x, 0, s.vel.z)
        let speedNow = length(horizontal)
        let speed = s.anim.speed
        let fwd = float3(-sin(s.yaw), 0, -cos(s.yaw)), rgt = float3(cos(s.yaw), 0, -sin(s.yaw))
        // Which way they go against which way they face. Backing up plays the cycle in reverse, so the legs only ever
        // walk somewhere in the front half.
        var direction: Float = 1
        if speedNow > 0.35 {
            var angle = atan2(dot(horizontal, rgt), dot(horizontal, fwd))
            b.back = abs(angle) > .pi * (b.back ? 0.47 : 0.58)
            if b.back { angle = wrapAngle(angle + .pi) }
            s.anim.travel = b.move < 0.05 ? angle : damp(s.anim.travel, angle, 11, dt)
        }
        if b.back { direction = -1 }
        let travel = s.anim.travel
        let grounded = s.onGround
        let state = s.moveState
        s.anim.slideW = damp(s.anim.slideW, state == .slide ? 1 : 0, 12, dt)
        s.anim.mantleW = damp(s.anim.mantleW, state == .mantle ? 1 : 0, 16, dt)
        s.anim.zipW = damp(s.anim.zipW, state == .zipline ? 1 : 0, 14, dt)
        s.anim.skyW = damp(s.anim.skyW, state == .skydive && !s.motion.launching ? 1 : 0, 3, dt)
        s.anim.swimW = damp(s.anim.swimW, state == .swim ? 1 : 0, 6, dt)
        let slideW = s.anim.slideW, mantleW = s.anim.mantleW, zipW = s.anim.zipW, skyW = s.anim.skyW, swimW = s.anim.swimW
        let special = Swift.max(Swift.max(slideW, mantleW), Swift.max(zipW, Swift.max(skyW, swimW)))
        let crouch = saturate(s.crouch) * (1 - special)
        let walking = speedNow > 0.35 && grounded
        if walking && b.move < 0.04 {
            // Off with the foot that's behind: the stride picks up from about where the feet are.
            s.anim.phase = direction > 0 ? 0.12 : 0.62
        }
        b.move = damp(b.move, walking ? 1 : 0, walking ? 12 : 9, dt)
        let moveW = b.move
        b.kneel = damp(b.kneel, crouch * (walking ? 0 : 1) * (suited ? 0.999 : 1), walking ? 11 : 8, dt)
        let kneelW = b.kneel * (1 - special)

        // Aimed down the sights; busy with a magazine, a grenade or getting a gun out.
        let throwing = s.throwT > 0 || s.throwAim
        let busy = s.reloadT > 0 || s.drawT > 0 || s.grenadeInHand != 0 || s.throwT > 0
        let aiming = s.scoped && !busy
        s.anim.aimW = damp(s.anim.aimW, aiming ? 1 : 0, 14, dt)
        s.anim.aimShown = s.anim.aimW * (1 - Swift.max(mantleW, zipW, skyW, swimW))
        let aimW = s.anim.aimShown
        b.reload = damp(b.reload, s.reloadT > 0 ? 1 : 0, s.reloadT > 0 ? 10 : 8, dt)
        b.throwing = damp(b.throwing, throwing ? 1 : 0, 16, dt)
        b.draw = s.drawT > 0 ? saturate(s.drawT / Swift.max(s.weapon.drawTime, 0.1)) : 0
        // The gun is up while there's anything to point it at, and for a while after; then it comes down.
        b.calm += dt
        let foe = s.brain?.target != nil || s.npcMind.target >= 0 || s.npcMind.mech >= 0
        if s.scoped || s.anim.fireKick > 0.3 || s.anim.hitT < 0.1 || s.triggerHeld || foe { b.calm = 0 }
        let up2: Bool = b.calm < 2.5
        b.ready = damp(b.ready, up2 && !staged ? 1 : 0, up2 ? 16 : 3, dt)
        let sprinting = suited ? 0 : smoothstep(5.0, 6.4, speed) * (b.calm > 0.35 && !busy && !s.melee.active ? 1 : 0) * (abs(travel) < 1.2 && direction > 0 ? 1 : 0)
        b.sprint = damp(b.sprint, grounded ? sprinting : b.sprint, 9, dt)
        let easing = staged || (s.npc && b.calm > 4)
        b.easy = damp(b.easy, easing ? 1 : 0, easing ? 2.5 : 12, dt)
        if staged && b.easy < 0.5 && !b.placed { b.easy = 1 }
        let easyW = b.easy * (1 - moveW) * (1 - kneelW) * (1 - special)
        let ready = b.ready
        b.exert = simd_clamp(b.exert + dt * (speed > 5.5 ? 0.25 : -0.12), 0, 1)
        let ease = Presenter.eases[(staged ? s.id : Int(seed * 97)) % Presenter.eases.count]

        // The knife's slash and the katana (`PresenterKnife.swift`, `PresenterKatana.swift`).
        s.anim.knifeDraw = knifeOnly ? Swift.min(1, s.anim.knifeDraw + dt / Knife.drawShown) : 0
        s.anim.katanaGuard = damp(s.anim.katanaGuard, s.katana.guarding ? 1 : 0, 16, dt)
        let cut = knifeOnly ? KnifeSlash.frame(s.melee, ready: true, draw: s.anim.knifeDraw) : s.knifeOut && !suited ? KnifeSlash.frame(s.melee) : SlashFrame()

        // MARK: in the air and coming down

        if !grounded && s.anim.wasOnGround {
            s.anim.airT = 0
            s.anim.jumped = s.vel.y > 2.5
        }
        if !grounded {
            s.anim.airT += dt
            s.anim.fallSpeed = Swift.max(0, -s.vel.y)
        }
        let airborne = !grounded && state != .swim && state != .zipline && state != .skydive && state != .mantle
        s.anim.airW = damp(s.anim.airW, airborne ? 1 : 0, airborne ? 13 : 20, dt)
        let airW = s.anim.airW
        if grounded && !s.anim.wasOnGround && s.anim.fallSpeed > 1.5 {
            s.anim.landT = 0
            s.anim.landDepth = Swift.min(0.30, 0.05 + (s.anim.fallSpeed - 1.5) * 0.024)
            // The feet are down where they landed.
            b.left.step = 1
            b.right.step = 1
        }
        s.anim.wasOnGround = grounded
        s.anim.landT += dt
        // The knees take a landing: down in a tenth of a second, back up slower.
        let lt = s.anim.landT / 0.11
        let landing = lt < 8 ? s.anim.landDepth * lt * exp(1 - lt) : 0

        // Leaning into speeding up, slowing down and turning.
        let accel = (horizontal - s.anim.lastVel) / Swift.max(dt, 1e-3)
        s.anim.lastVel = horizontal
        s.anim.accel += (simd_clamp(accel, float3(repeating: -40), float3(repeating: 40)) - s.anim.accel) * (1 - exp(-6 * dt))
        let leanOn = simd_clamp(dot(s.anim.accel, fwd) * 0.006, -0.09, 0.11), leanSide = simd_clamp(dot(s.anim.accel, rgt) * 0.006, -0.1, 0.1) * (1 - skyW)

        // MARK: the stride

        var g = Gait.at(speed, Gait.upright)
        if crouch > 0.001 { g = Gait.mix(g, Gait.at(speed, Gait.crouched), crouch) }
        // The anti-mech suit bounds along.
        if suited {
            g.stride *= lerp(1, 1.3, saturate((speed - 2.5) / 3))
            g.width += 0.05
        }
        // Sideways and backward steps are shorter.
        let sideways = abs(sin(travel))
        g.stride *= 1 - 0.22 * sideways
        if direction < 0 { g.stride *= 0.86; g.lift *= 0.7; g.lean *= -0.2 }
        g.width += 0.03 * sideways
        g.lean *= 1 - 0.55 * sideways
        let cycles = Swift.min(speed / g.stride, 5)
        s.anim.phase += cycles * dt * direction * (1 - airW)
        s.anim.phase -= floor(s.anim.phase)
        let phase = s.anim.phase
        let beat = phase * 2 * .pi
        // 1 with the left foot landing, -1 with the right; and 1 over the planted left leg.
        let swing = cos(beat) * moveW * (1 - airW), over = cos(beat - .pi * g.duty) * moveW * (1 - airW)
        let step2 = cos(2 * beat - 2 * .pi * g.duty) * moveW * (1 - airW)

        // MARK: which way the body faces

        // The chest: turned from square with a long gun, the left shoulder forward; square behind a handgun.
        // (A gun with its handguard far ahead turns the body further, to reach it.)
        let far = long && !suited && !knifeOnly ? saturate((w.support.x - butt(w).x - T("far.from", 0.56)) / 0.16) : 0
        let blade: Float = suited ? 0 : knifeOnly ? KnifeSlash.knifeBlade : long ? lerp(T("blade", -0.42), T("blade.far", -0.72), far) : -0.06
        // The hips go part of the way toward where they are going, and the feet the rest.
        let hipTurn = -travel * (travel > 0 ? 0.62 : 0.52)
        let feetYaw = b.placed ? (wrapAngle(b.left.yaw - bodyYaw) + wrapAngle(b.right.yaw - bodyYaw)) * 0.5 : 0
        let standYaw = simd_clamp(feetYaw * 0.75, -0.7, 0.7)
        var chestYaw = lerp(blade, ease.chest, easyW) * (1 - 0.65 * b.sprint) + cut.twist
        if travel < 0 { chestYaw = lerp(chestYaw, chestYaw * T("left.blade", 0.62), moveW * saturate(-travel)) }
        var hipsYaw = lerp(standYaw, hipTurn, moveW) - g.turn * swing
        hipsYaw = lerp(hipsYaw, blade * 0.8, kneelW)
        chestYaw += g.twist * swing * (long && b.sprint < 0.5 ? 0.6 : 1)
        chestYaw -= s.anim.fireKick * 0.03 * (long ? 1 : 0)

        // MARK: the feet

        // Where they would stand: a rifle stance, square behind a handgun, on guard with a knife, or easy.
        var standL: float3, standR: float3
        if suited {
            standL = float3(0.06, 0.19, 0.12); standR = float3(-0.06, 0.19, 0.25)
        } else if knifeOnly {
            standL = float3(0.14, 0.13, 0.05); standR = float3(-0.13, 0.15, 0.6)
        } else if long {
            standL = float3(T("stand.lx", 0.13), T("stand.lz", 0.12), T("stand.ly", 0.02)); standR = float3(T("stand.rx", -0.14), T("stand.rz", 0.125), T("stand.ry", 0.62))
        } else {
            standL = float3(0.06, 0.145, 0.12); standR = float3(-0.07, 0.145, 0.32)
        }
        standL = mix(standL, ease.left, b.easy)
        standR = mix(standR, ease.right, b.easy)
        let inverse = root.inverse
        let near = grounded && !posingForPicture && length_squared(s.pos - shownEye) < 34 * 34
        /// The ground's height under a point of the body's space, against the body's own feet, and its rise ahead.
        func ground(_ at: float3, _ yaw: Float) -> (y: Float, rise: Float) {
            guard near else { return (0, 0) }
            let c = root.transformPoint(at)
            func height(_ p: float3) -> Float { simd_clamp(game.world.groundHeight(at: float3(p.x, base + 0.45, p.z)) - base, -0.42, 0.45) }
            let toe = root.transformPoint(at + float3(cos(yaw), 0, -sin(yaw)) * 0.17)
            let y0 = height(c), y1 = height(toe)
            // A step's edge under the foot isn't a slope: it stands on the higher.
            if abs(y1 - y0) > 0.14 { return (Swift.max(y0, y1), 0) }
            return (y0, (y1 - y0) / 0.17)
        }
        /// A foot's stance place, in the body's space.
        func home(_ left: Bool) -> (at: float3, yaw: Float) {
            let f = left ? standL : standR
            return (float3(f.x, 0, left ? -f.y : f.y), left ? f.z : -f.z)
        }
        func toWorld(_ at: float3, _ yaw: Float, _ height: Float) -> (float3, Float) {
            var p = root.transformPoint(at)
            p.y = base + height
            return (p, bodyYaw + yaw)
        }
        let standing = moveW < 0.5 && !airborne && special < 0.3
        if !b.placed || length_squared(b.left.at - float3(root.columns.3.x, root.columns.3.y, root.columns.3.z)) > 1.3 * 1.3 {
            for left in [true, false] {
                let h = home(left), g = ground(h.at, h.yaw)
                let (p, y) = toWorld(h.at, h.yaw, g.y)
                let f = BodyAnim.Foot(at: p, yaw: y, rise: g.rise)
                if left { b.left = f } else { b.right = f }
            }
            b.placed = true
        } else if standing {
            stepFeet(&b, bodyYaw: bodyYaw, dt: dt, home: { left in
                let h = home(left)
                return toWorld(h.at, h.yaw, 0)
            }, ground: { p, yaw in
                ground(inverse.transformPoint(p), yaw - bodyYaw)
            }, base: base)
        }

        /// One foot this frame, in the body's space: the ankle, the toes' way, the foot's angle and its toes', the slope, and
        /// the weight on it.
        /// (`floor` is its ground's height.)
        struct Placed { var at: float3; var yaw: Float; var pitch: Float; var toes: Float; var rise: Float; var weight: Float; var floor: Float = 0 }
        let pelvisX: Float = lerp(0.0, -0.02, moveW)
        let way = float3(cos(travel), 0, sin(travel))
        func placed(_ left: Bool) -> Placed {
            let side: Float = left ? -1 : 1
            let f = left ? b.left : b.right
            // Standing.
            var out: Placed
            do {
                var at = inverse.transformPoint(f.at)
                var yaw = wrapAngle(f.yaw - bodyYaw)
                var pitch: Float = 0
                if f.step < 1 {
                    let e = smoothstep(0, 1, f.step)
                    at = mix(inverse.transformPoint(f.from), at, e)
                    yaw = wrapAngle(f.fromYaw - bodyYaw) + wrapAngle(f.yaw - f.fromYaw) * e
                    at.y += sin(.pi * f.step) * Swift.min(0.09, 0.035 + length(f.at - f.from) * 0.16)
                    pitch = -0.45 * sin(.pi * Swift.min(1, f.step * 1.25)) * Swift.min(1, length(f.at - f.from) * 4 + 0.3)
                }
                out = Placed(at: at, yaw: yaw, pitch: pitch, toes: pitch * 0.4, rise: f.rise, weight: f.step < 1 ? 0 : 1, floor: f.at.y - base)
            }
            if moveW > 0.001 {
                var p = phase + (left ? 0 : 0.5)
                p -= floor(p)
                let f = g.foot(p)
                let yaw = -travel * 0.86 - side * 0.09
                let hipSide = float3(sin(hipTurn), 0, cos(hipTurn))
                var at = float3(pelvisX, 0, 0) + way * f.along + hipSide * (side * g.width)
                let gr = ground(at, yaw)
                // The foot rolls over its heel as it lands and over its ball as it leaves, so that spot stays put.
                let pivot = f.pitch > 0 ? k.heel : k.ball
                let turned = about(0, f.pitch).act(-pivot) + pivot
                let footWay = float3(cos(yaw), 0, -sin(yaw))
                at += footWay * turned.x + up * (turned.y + f.up + gr.y)
                let e = moveW
                out.at = mix(out.at, at, e)
                out.yaw = lerp(out.yaw, yaw, e)
                out.pitch = lerp(out.pitch, f.pitch, e)
                out.toes = lerp(out.toes, f.toes, e)
                out.rise = lerp(out.rise, f.up > 0.02 ? gr.rise * 0.5 : gr.rise, e)
                out.weight = lerp(out.weight, f.weight, e)
                out.floor = lerp(out.floor, gr.y, e)
                if standing == false || walking {
                    // Where it would be planted if they stopped now.
                    var ground = float3(at.x - footWay.x * turned.x, 0, at.z - footWay.z * turned.x)
                    ground = root.transformPoint(ground)
                    ground.y = base + gr.y
                    let planted = BodyAnim.Foot(at: ground, yaw: bodyYaw + yaw, rise: gr.rise)
                    if left { b.left = planted } else { b.right = planted }
                }
            }
            return out
        }
        var footL = placed(true), footR = placed(false)

        // Down on the right knee, the left foot flat ahead.
        if kneelW > 0.001 {
            if b.kneel < 0.1 { b.kneelYaw = bodyYaw }
            let off = wrapAngle(bodyYaw - b.kneelYaw)
            if abs(off) > 0.45 { b.kneelYaw = wrapAngle(b.kneelYaw + (off - (off > 0 ? 0.45 : -0.45)) * Swift.min(1, dt * 9)) }
            let turnBack = wrapAngle(b.kneelYaw - bodyYaw)
            let r = simd_quatf(angle: turnBack, axis: up)
            var l = r.act(float3(T("kneel.lx", 0.30), 0, T("kneel.lz", -0.17))), rr = r.act(float3(T("kneel.rx", -0.36), 0, T("kneel.rz", 0.19)))
            let gl = ground(l, turnBack), gr = ground(rr, turnBack)
            l.y = gl.y; rr.y = gr.y + T("kneel.toe", 0.085)
            let e = smoothstep(0, 1, kneelW)
            footL = Placed(at: mix(footL.at, l, e), yaw: lerp(footL.yaw, turnBack + 0.02, e), pitch: footL.pitch * (1 - e), toes: footL.toes * (1 - e),
                           rise: lerp(footL.rise, gl.rise, e), weight: footL.weight, floor: lerp(footL.floor, gl.y, e))
            footR = Placed(at: mix(footR.at, rr, e), yaw: lerp(footR.yaw, turnBack - 0.22, e), pitch: lerp(footR.pitch, -1.15, e), toes: lerp(footR.toes, -0.05, e),
                           rise: footR.rise * (1 - e), weight: footR.weight, floor: lerp(footR.floor, gr.y, e))
        }

        // In the air: a knee drives up and the other leg trails as they rise; both reach down as they fall.
        if airW > 0.001 {
            let fall = smoothstep(2.5, -4.5, s.vel.y)
            let fast = saturate(speed / 5) * (s.anim.jumped ? 1 : 0.6)
            let riseL = float3(0.16 + 0.12 * fast, 0.36, -0.10), riseR = float3(-0.16 - 0.16 * fast, 0.20, 0.10)
            let fallL = float3(0.15 + 0.06 * fast, 0.08, -0.11), fallR = float3(-0.06, 0.13, 0.13)
            let l = mix(riseL, fallL, fall), r = mix(riseR, fallR, fall)
            let turned = simd_quatf(angle: -travel * 0.6 * saturate(speed / 2), axis: up)
            footL = Placed(at: mix(footL.at, turned.act(l), airW), yaw: lerp(footL.yaw, -travel * 0.4, airW), pitch: lerp(footL.pitch, lerp(-0.35, -0.15, fall), airW),
                           toes: lerp(footL.toes, -0.2, airW), rise: footL.rise * (1 - airW), weight: footL.weight * (1 - airW))
            footR = Placed(at: mix(footR.at, turned.act(r), airW), yaw: lerp(footR.yaw, -travel * 0.4 - 0.1, airW), pitch: lerp(footR.pitch, lerp(-0.95, -0.4, fall), airW),
                           toes: lerp(footR.toes, -0.4, airW), rise: footR.rise * (1 - airW), weight: footR.weight * (1 - airW))
            if !grounded {
                // Where they'd stand if they came down now.
                for (left, f) in [(true, footL), (false, footR)] {
                    var p = root.transformPoint(float3(f.at.x, 0, f.at.z))
                    p.y = base
                    let planted = BodyAnim.Foot(at: p, yaw: bodyYaw + f.yaw)
                    if left { b.left = planted } else { b.right = planted }
                }
            }
        }

        // Sliding: the left leg out straight ahead, the right folded under with its knee up, sitting low.
        let walkRight = float3(-sin(travel), 0, cos(travel))
        if slideW > 0.01 {
            footL.at = mix(footL.at, way * 0.80 - walkRight * 0.08 + up * 0.01, slideW)
            footR.at = mix(footR.at, way * 0.24 + walkRight * 0.18, slideW)
            footL.pitch = lerp(footL.pitch, 0.55, slideW)
            footR.pitch = lerp(footR.pitch, -0.1, slideW)
            footL.yaw = lerp(footL.yaw, -travel, slideW)
            footR.yaw = lerp(footR.yaw, -travel - 0.35, slideW)
        }
        // Mantling: a knee up against the wall, then a foot onto the top while the other trails.
        let mantleU = s.motion.mantleTime > 0 ? saturate(s.motion.mantleT / s.motion.mantleTime) : 1
        if mantleW > 0.01 {
            let over = smoothstep(0.5, 0.9, mantleU)
            footR.at = mix(footR.at, mix(float3(0.16, 0.48, 0.13), float3(0.33, 0, 0.12), over), mantleW)
            footL.at = mix(footL.at, mix(float3(0.02, 0.05, -0.12), float3(-0.15, 0.22, -0.12), over), mantleW)
            footR.pitch = lerp(footR.pitch, lerp(-0.4, 0, over), mantleW)
            footL.pitch = lerp(footL.pitch, -0.8, mantleW)
        }
        // Hanging from a zipline: feet together a little ahead, knees a little bent.
        if zipW > 0.01 {
            footL.at = mix(footL.at, float3(0.12, 0.05, -0.09), zipW)
            footR.at = mix(footR.at, float3(0.02, 0.14, 0.09), zipW)
            footL.pitch = lerp(footL.pitch, -0.5, zipW)
            footR.pitch = lerp(footR.pitch, -0.8, zipW)
        }
        // Treading water, or kicking along through it.
        if swimW > 0.01 {
            let kick = sin(t * 5.5) * lerp(0.10, 0.17, saturate(speed / 2.5))
            let back = lerp(-0.05, -0.55, saturate(speed / 2.5)), lift = lerp(0.12, 0.42, saturate(speed / 2.5))
            footL.at = mix(footL.at, float3(back, lift + kick, -0.11), swimW)
            footR.at = mix(footR.at, float3(back, lift - kick, 0.11), swimW)
            footL.pitch = lerp(footL.pitch, -0.9, swimW)
            footR.pitch = lerp(footR.pitch, -0.9, swimW)
        }

        // MARK: the hips

        // Breathing, and small shifts of weight from foot to foot.
        let breath = sin(t * lerp(1.65, 3.6, b.exert)) * lerp(1, 2.6, b.exert)
        let still = (1 - moveW) * (1 - airW) * (1 - special)
        let shift = wander(t * 0.42, seed) * still * lerp(0.35, 1, 1 - ready)
        var drop = lerp(lerp(T("stand.drop", 0.026), 0.016, b.easy), g.drop, moveW)
        if suited { drop += 0.02 }
        if knifeOnly { drop += 0.03 * (1 - moveW) }
        drop += 0.012 * aimW * (long ? 1 : 0)
        drop -= g.bob * step2
        drop = lerp(drop, T("kneel.drop", 0.505), kneelW)
        drop += landing * (1 - kneelW) + cut.dip
        drop += slideW * Swift.max(0, T("slide.drop", 0.73) - drop)
        drop += swimW * 0.02 - skyW * 0.05
        // The lower foot brings the hips down to it.
        var lowest: Float = 0
        for f in [footL, footR] where f.weight > 0.3 && airW < 0.5 { lowest = Swift.min(lowest, f.floor) }
        b.low = damp(b.low, lowest, 14, dt)
        let hipsBind = a.bindGlobal[a.hips].translation
        // Over the feet: between them, further onto the leg that takes the weight when standing easy.
        let middle = (footL.at + footR.at) * 0.5
        var hx = lerp(middle.x + T("hips.fwd", 0.015), pelvisX, moveW), hz = lerp(middle.z, 0, moveW)
        let onto = ease.leg < 0 ? footL.at : footR.at
        hx = lerp(hx, lerp(middle.x, onto.x, 0.45), easyW)
        hz = lerp(hz, lerp(middle.z, onto.z, 0.55) + shift * 0.016, easyW)
        hz += -g.sway * over + shift * 0.012 * (1 - easyW)
        hx = lerp(hx, T("kneel.hx", -0.075), kneelW)
        hz = lerp(hz, 0.01, kneelW)
        if airW > 0 { hx = lerp(hx, -0.02, airW); hz = lerp(hz, 0, airW) }
        let lean = lerp(lerp(T("stand.lean", 0.065), 0.0, b.easy), g.lean, moveW)
        var leanAll = lerp(lean, T("kneel.lean", 0.28), kneelW) + leanOn + landing * 1.1 + cut.lean + airW * 0.10 + 0.05 * aimW * (long ? 1 : 0) * (1 - crouch)
        // Leaning back into a slide, in over a ledge, flat out face down in a skydive, forward to swim.
        leanAll = leanAll * (1 - skyW) * (1 - slideW) - slideW * T("slide.lean", 0.42) + mantleW * (0.25 + 0.3 * smoothstep(0.4, 0.8, mantleU))
            + skyW * 1.35 + swimW * lerp(0.35, 0.95, saturate(speed / 2.5))
        // Bent forward, the hips go back so that the weight stays over the feet.
        hx -= sin(Swift.min(leanAll, 1.0)) * lerp(0.12, T("crouch.back", 0.30), crouch) * (1 - skyW) * (1 - swimW) * (1 - slideW) * (1 - kneelW)
        let hipsPitch = -leanAll * lerp(0.45, 0.62, crouch * moveW) * (1 - 0.5 * kneelW)
        let hipsLean = lerp(hipsPitch, -leanAll, Swift.max(skyW, swimW))
        let list = g.list * over + ease.leg * -0.075 * easyW + shift * 0.02 + leanSide * 0.5
        var hipY = hipsBind.y - drop + b.low

        // Not so high that a leg with weight on it can't reach its foot with a little bend left in the knee.
        let hipTurnQ = about(hipsYaw, hipsLean, list)
        func highest(_ left: Bool, _ f: Placed) -> Float {
            let joint = hipTurnQ.act(k.bind[a.hips].act(k.offset[left ? a.lUp : a.rUp]))
            let ankleAt = f.at + up * k.ankle
            let dx = ankleAt.x - hx - joint.x, dz = ankleAt.z - hz - joint.z
            let reach = (k.thigh + k.shin) * lerp(0.985, 0.992, easyW), flat = dx * dx + dz * dz
            guard flat < reach * reach else { return hipY }
            return ankleAt.y + (reach * reach - flat).squareRoot() - joint.y
        }
        if special < 0.5 {
            for (left, f) in [(true, footL), (false, footR)] where f.weight > 0 {
                let most = highest(left, f)
                if hipY > most { hipY = lerp(hipY, most, Swift.min(1, f.weight * 2)) }
            }
        }

        k.q[a.hips] = simd_normalize(hipTurnQ * k.bind[a.hips])
        k.p[a.hips] = float3(hx, hipY, hz)

        // MARK: the legs

        let sky = skyW > 0.01 ? about(0, -leanAll) : about(0)
        for left in [true, false] {
            let f = left ? footL : footR
            let side: Float = left ? -1 : 1
            var ankleAt = f.at + up * k.ankle
            // The knee over the toes, a little out.
            let kneeYaw = lerp(hipsYaw, f.yaw, 0.62) - side * lerp(0.05, 0.12, easyW)
            var knee = float3(cos(kneeYaw), 0, -sin(kneeYaw))
            if kneelW > 0.01 && !left { knee = mix(knee, float3(1, -0.4, 0.14), kneelW) }
            if slideW > 0.01 { knee = mix(knee, left ? way * 0.2 + up : way * 0.4 + up + walkRight * 0.35, slideW) }
            // The foot on the slope, then rolled on it.
            let slope = atan(simd_clamp(f.rise, -0.8, 0.8)) * (1 - saturate(abs(f.pitch) * 1.5))
            var foot = about(f.yaw, slope + f.pitch), toes = about(f.yaw, slope + f.toes)
            if skyW > 0.01 {
                // Face down, legs apart with the knees a little bent toward the ground, feet lifted behind.
                let along = sky.act(float3(0, -1, 0)), under = sky.act(float3(1, 0, 0)), across = float3(0, 0, side)
                let hip = k.p[a.hips] + k.q[a.hips].act(k.offset[left ? a.lUp : a.rUp])
                ankleAt = mix(ankleAt, hip + along * 0.72 + across * 0.22 - under * 0.28, skyW)
                knee = mix(knee, under + along * 0.3, skyW)
                foot = simd_slerp(foot, sky * about(0, -0.9), skyW)
                toes = simd_slerp(toes, sky * about(0, -0.9), skyW)
            }
            k.leg(left: left, ankle: ankleAt, knee: knee, foot: foot, toes: toes)
        }

        // MARK: the back, neck and head

        // Shot: thrown back from where it came, for a moment.
        var knock = float3.zero
        if s.anim.hitT < 0.45 {
            let u = s.anim.hitT / 0.45
            let k = smoothstep(0, 0.12, u) * (1 - smoothstep(0.2, 1, u))
            var from = float3(1, 0, 0)
            if let at = s.lastHitFrom { from = inverse.transformDir(at - s.pos); from.y = 0; from = length_squared(from) > 1e-4 ? normalize(from) : float3(1, 0, 0) }
            knock = float3(from.x, seed > 0.5 ? 1 : -1, from.z) * k
        }
        let pitch = s.pitch + s.anim.fireKick * 0.02
        let aimDown = simd_clamp(pitch, -1.2, 1.2)
        // Standing easy, they look about; everyone else looks where they aim.
        glanceAbout(&b, s, staged: staged, seed: seed, easy: easyW, dt: dt)
        let runNod = 0.02 * step2 * saturate(speed / 4)
        var chestPitch = -leanAll + aimDown * lerp(0.36, 0.45, aimW) * (1 - skyW) + breath * 0.007 + 0.12 * knock.x - runNod
        chestPitch -= 0.07 * b.reload
        // The chest over the hips, not leaning as far as they do side to side.
        let chestRoll = -g.list * 0.45 * over + ease.leg * 0.045 * easyW - leanSide * 0.2 + leanSide * 1.0 - knock.z * 0.10 + shift * -0.012
        // Winding up a throw, the chest turns with the arm.
        let throwU = s.throwT > 0 ? 1 - saturate(s.throwT / Game.throwTime) : (s.throwAim ? 0.6 : 0)
        let wind = b.throwing * smoothstep(0, 0.55, throwU) * (1 - smoothstep(0.66, 0.95, throwU)), fling = b.throwing * smoothstep(0.66, 1, throwU)
        chestYaw = lerp(chestYaw, 0, b.throwing) - wind * 0.62 + fling * 0.45
        chestPitch += wind * 0.14 - fling * 0.25
        chestYaw += knock.y * 0.10
        chestPitch = simd_clamp(chestPitch, -1.7, 0.6)
        func torso(_ u: Float) -> simd_quatf { about(lerp(hipsYaw, chestYaw, u), lerp(hipsLean, chestPitch, u), lerp(list, chestRoll, u)) }
        k.turn(a.spine, torso(0.30))
        k.turn(a.spine1, torso(0.62))
        let chest = torso(1)
        k.turn(a.spine2, chest)
        // The head level and looking where they aim, the neck between it and the chest. Down on a long gun's stock it
        // goes forward and down, leaning onto it; busy with a magazine, it looks to it.
        let cheek = aimW * (long ? 1 : 0)
        let onGun = ready * (long ? 1 : 0) * (1 - aimW) * (1 - b.sprint)
        var headYaw = b.glance.x * easyW - 0.10 * b.reload
        var headPitch = aimDown * 0.88 + b.glance.y * easyW - T("cheek.nod", 0.13) * cheek - 0.05 * onGun - 0.30 * b.reload + runNod * 0.5 + 0.22 * knock.x - landing * 0.5
        var headRoll = T("cheek.roll", 0.16) * cheek + 0.05 * onGun - 0.12 * knock.z
        headPitch = lerp(headPitch, lerp(-0.85, -0.2, saturate(pitch + 1)), skyW)
        headPitch = lerp(headPitch, 0.1, swimW)
        if staged { headPitch += T("easy.chin", 0.02) }
        headYaw = simd_clamp(headYaw, -1.1, 1.1)
        headRoll = simd_clamp(headRoll, -0.5, 0.5)
        let neck = about(lerp(chestYaw, headYaw, 0.5), lerp(chestPitch, headPitch, 0.42) - T("cheek.neck", 0.20) * cheek - 0.06 * onGun, lerp(chestRoll, headRoll, 0.5))
        k.turn(a.neck, neck, shift: chest.act(float3(T("cheek.x", 0.022) * cheek + 0.008 * onGun, -T("cheek.y", 0.030) * cheek - 0.010 * onGun, T("cheek.z", 0.012) * cheek)))
        k.turn(a.head, about(headYaw, headPitch, headRoll))

        // MARK: the shoulders

        // Up and forward to a gun held in them, down and loose otherwise. (`x` forward, `y` up, in radians.)
        let gunUp = Swift.max(ready, aimW) * (1 - b.sprint) * (long ? 1 : 0.7)
        let raise = breath * 0.006 + b.exert * 0.02
        var leftOn = float2(lerp(0.10, 0.26, gunUp), lerp(-0.05, 0.03, gunUp) + raise), rightOn = float2(lerp(0.06, 0.05, gunUp), lerp(-0.05, 0.02, gunUp) + T("cheek.shrug", 0.10) * cheek + raise)
        if !long { rightOn.x = lerp(0.12, 0.26, gunUp) }
        leftOn = simd_mix(leftOn, float2(0.04, -0.09), float2(repeating: easyW))
        rightOn = simd_mix(rightOn, float2(0.02, -0.08), float2(repeating: easyW))
        leftOn.x += 0.14 * far * gunUp
        rightOn += float2(-0.25 * wind + 0.3 * fling, 0.35 * wind + 0.25 * fling)
        k.turn(a.lShoulder, chest * simd_quatf(angle: -leftOn.x, axis: up) * simd_quatf(angle: leftOn.y, axis: float3(1, 0, 0)))
        k.turn(a.rShoulder, chest * simd_quatf(angle: rightOn.x, axis: up) * simd_quatf(angle: -rightOn.y, axis: float3(1, 0, 0)))
        // (The arms' own places, for the gun to go by.)
        k.p[a.lArm] = k.p[a.lShoulder] + k.q[a.lShoulder].act(k.offset[a.lArm])
        k.p[a.rArm] = k.p[a.rShoulder] + k.q[a.rShoulder].act(k.offset[a.rArm])

        // MARK: the gun and the arms

        s.anim.knife = nil
        s.anim.katana = nil
        b.gun = nil
        b.magazine = nil
        let handsFree = skyW >= 0.5
        // Everything the hands need to know, then the gun where it is carried and the hands on it.
        if handsFree {
            // Skydiving: the gun is put away and the arms spread, elbows bent, hands up by the head.
            for left in [true, false] {
                let side: Float = left ? -1 : 1
                let head = sky.act(up), under = sky.act(float3(1, 0, 0)), across = float3(0, 0, side)
                let shoulder = k.p[left ? a.lArm : a.rArm]
                let fingers = normalize(head * 0.75 + across * 0.55)
                let wrist = shoulder + across * 0.40 + head * 0.17 - under * 0.06
                k.arm(left: left, wrist: wrist, hand: handTurn(left: left, fingers: fingers, thumb: -across), pole: across - head * 0.6 - under * 0.3)
            }
            k.fingers(looseHand(left: true))
            k.fingers(looseHand(left: false))
        } else if suited || knifeOnly {
            // Both arms are posed below by their own code; hanging loose until then.
            // (Running flat out with a knife, they pump: see below.)
            for left in [true, false] { looseArm(left: left, swing: left ? -swing : swing, run: b.sprint, chest: chest) }
            k.fingers(looseHand(left: true))
            k.fingers(looseHand(left: false))
        } else {
            poseGun(s, w, &b, chest: chest, ease: ease, easyW: easyW, cheek: cheek, swing: swing, over: over, step2: step2, breath: breath,
                    throwU: throwU, landing: landing, seed: seed, dt: dt)
        }

        // Up on the ledge while mantling, or on the cable on a zipline: the off hand lets go of the gun.
        if mantleW > 0.3 {
            let ledge = s.motion.mantleTo.y - s.pos.y
            let target = float3(0.42 - 0.3 * smoothstep(0.6, 1, mantleU), Swift.max(ledge + 0.05, 0.75), -0.22)
            k.arm(left: true, wrist: target, hand: handTurn(left: true, fingers: float3(1, 0.1, 0.1), thumb: float3(0, 0, 1)), pole: float3(-0.4, -0.6, -1))
            k.fingers(looseHand(left: true))
        }
        if zipW > 0.3 {
            k.arm(left: true, wrist: float3(0.02, Zipline.hang - 0.02, -0.06), hand: handTurn(left: true, fingers: float3(0.3, 1, 0), thumb: float3(0, 0, 1)), pole: float3(0.2, 0, -1))
            k.fingers(closedHand("Left", shape: .cupping))
        }

        // MARK: into the skeleton

        if s.anim.pose == nil { s.anim.pose = a.restPose }
        var pose = s.anim.pose!
        s.anim.pose = nil
        for j in 0..<a.jointCount {
            let parent = a.parents[j]
            if parent < 0 {
                pose.q[j] = k.q[j]
                pose.t[j] = k.p[j]
            } else {
                let back = k.q[parent].inverse
                pose.q[j] = simd_normalize(back * k.q[j])
                pose.t[j] = j == a.neck ? back.act(k.p[j] - k.p[parent]) : k.offset[j]
            }
            s.anim.globals[j] = float4x4(q: k.q[j], t: k.p[j])
        }
        if suited && !handsFree {
            if (s.katana.drawn || s.katana.drawT > 0) && s.anim.downW < 0.5 {
                s.anim.katana = holdKatana(s, guardW: s.anim.katanaGuard, pose: &pose, globals: &s.anim.globals)
            } else {
                let guns = holdSuitGuns(pitch: s.pitch, kick: (left: s.anim.fireKick, right: s.anim.rocketKick), pose: &pose, globals: &s.anim.globals)
                s.anim.suitGunL = guns.left
                s.anim.suitGunR = guns.right
            }
        } else if knifeOnly && !handsFree {
            // No gun: the right hand up on guard, the knife ready in the left.
            let aim = knifeAim(s)
            let running = b.sprint
            let joints = [a.lArm, a.lFore, a.lHand, a.rArm, a.rFore, a.rHand]
            let pumping = running > 0.01 ? joints.map { pose.q[$0] } : []
            guardArm(wrist: KnifeSlash.guardFist, pole: KnifeSlash.guardPole, aim: aim, pose: &pose, globals: &s.anim.globals)
            s.anim.knife = knifeArm(cut, aim: aim, firstPerson: false, pose: &pose, globals: &s.anim.globals)
            if running > 0.01, let knife = s.anim.knife {
                // Off guard to run: the arms swing, the knife in its fist.
                let inFist = s.anim.globals[a.lHand].inverse * knife
                for (j, q) in zip(joints, pumping) { pose.q[j] = simd_slerp(pose.q[j], q, running) }
                a.globals(from: pose, into: &s.anim.globals)
                s.anim.knife = s.anim.globals[a.lHand] * inFist
            }
        } else if cut.weight > 0 && !handsFree {
            s.anim.knife = knifeArm(cut, aim: knifeAim(s), firstPerson: false, pose: &pose, globals: &s.anim.globals)
        }
        // The off hand gone to a ledge or the cable has let go of any knife.
        if mantleW > 0.3 || zipW > 0.3 { s.anim.knife = nil }

        // Knocked down: on both knees, slumped forward (`downedPose`).
        s.anim.downW = damp(s.anim.downW, s.kit.downed ? 1 : 0, 7, dt)
        if s.anim.downW > 0.01 {
            var down = pose
            downedPose(s, into: &down)
            pose.blend(with: down, weight: s.anim.downW > 0.97 ? 1 : s.anim.downW)
            a.globals(from: pose, into: &s.anim.globals)
        }
        a.palette(from: s.anim.globals, into: &s.anim.palette)
        s.anim.pose = pose
        let shapes = hitShapes(s.anim.globals)
        s.anim.hitShapes = shapes
        s.anim.headPoint = shapes[0].a
        s.anim.chestPoint = shapes[1].a + (shapes[1].b - shapes[1].a) * 0.75
        s.anim.posedAt = game.time
    }

    /// Standing: the feet stay where they are in the world while the body turns over them, until one is so far from
    /// where it should be that they take a step, one foot at a time; and they shuffle back into a proper stance once
    /// they've stopped.
    private func stepFeet(_ b: inout BodyAnim, bodyYaw: Float, dt: Float, home: (Bool) -> (float3, Float), ground: (float3, Float) -> (y: Float, rise: Float), base: Float) {
        let l = home(true), r = home(false)
        func off(_ f: BodyAnim.Foot, _ h: (float3, Float)) -> Float {
            let d = h.0 - f.at
            return Swift.max(length(float2(d.x, d.z)) / 0.17, abs(wrapAngle(h.1 - f.yaw)) / 0.62)
        }
        let stepping = b.left.step < 1 || b.right.step < 1
        for left in [true, false] {
            var f = left ? b.left : b.right
            guard f.step < 1 else { continue }
            f.step = Swift.min(1, f.step + dt / f.time)
            // It comes down where it should be by then.
            let h = left ? l : r
            f.yaw = wrapAngle(f.yaw + wrapAngle(h.1 - f.yaw) * Swift.min(1, dt * 12) * (1 - f.step))
            f.at += (float3(h.0.x, f.at.y, h.0.z) - f.at) * Swift.min(1, dt * 12) * (1 - f.step)
            if left { b.left = f } else { b.right = f }
        }
        b.settled = stepping ? 0 : b.settled + dt
        let offL = off(b.left, l), offR = off(b.right, r), worst = Swift.max(offL, offR)
        // Too far round to stand on: the feet are dragged after.
        for left in [true, false] {
            var f = left ? b.left : b.right
            let h = left ? l : r
            let over = wrapAngle(h.1 - f.yaw)
            if abs(over) > 1.35 { f.yaw = wrapAngle(h.1 - (over > 0 ? 1.35 : -1.35)); if left { b.left = f } else { b.right = f } }
        }
        let other = (b.left.step < 1 ? b.left.step : b.right.step < 1 ? b.right.step : 1)
        guard other > 0.72 || worst > 2.2 && other > 0.4 else { return }
        guard worst > 1 || (b.settled > 0.35 && worst > 0.16) || (stepping && worst > 0.5) else { return }
        let left = offL >= offR ? b.left.step >= 1 : b.right.step < 1
        guard (left ? b.left.step : b.right.step) >= 1, (left ? offL : offR) > 0.16 else { return }
        var f = left ? b.left : b.right
        let h = left ? l : r
        let g = ground(h.0, h.1)
        f.from = f.at
        f.fromYaw = f.yaw
        f.at = float3(h.0.x, base + g.y, h.0.z)
        f.yaw = h.1
        f.rise = g.rise
        f.step = 0
        f.time = worst > 1.8 ? 0.20 : worst > 0.8 ? 0.28 : 0.36
        if left { b.left = f } else { b.right = f }
    }

    /// Someone standing easy looks about: at something for a few seconds, then at something else, the head quick and the
    /// eyes' way ahead of the rest of them.
    private func glanceAbout(_ b: inout BodyAnim, _ s: Soldier, staged: Bool, seed: Float, easy: Float, dt: Float) {
        b.glanceT -= dt
        if b.glanceT <= 0 {
            b.glanceN += 1
            func pick(_ salt: Float) -> Float {
                let x = sin(b.glanceN * 12.9898 + seed * 311.7 + salt * 78.233) * 43758.5453
                return x - floor(x)
            }
            b.glanceT = 1.6 + 3.8 * pick(1)
            let far = staged ? 0.22 : 0.85
            // Back to straight ahead every other time.
            b.glanceTo = pick(2) < 0.45 ? .zero : float2((pick(3) * 2 - 1) * Float(far), (pick(4) - 0.55) * 0.16)
            if s.id == Presenter.creatorID { b.glanceTo = .zero }
        }
        let rate: Float = 5.5
        b.glance += (b.glanceTo - b.glance) * (1 - exp(-rate * dt))
    }

    /// The turn of a hand whose fingers point along `fingers` with the thumb's side toward `thumb`.
    func handTurn(left: Bool, fingers: float3, thumb: float3) -> simd_quatf {
        let a = rig, k = bodyKit
        let (hand, middle, index, pinky) = left ? (a.lHand, a.lMiddle, a.lIndex, a.lPinky) : (a.rHand, a.rMiddle, a.rIndex, a.rPinky)
        return simd_normalize(a.handTurn(hand: hand, middle: middle, index: index, pinky: pinky, fingers: normalize(fingers), thumbSide: normalize(thumb)) * k.bind[hand])
    }

    static let wrapShape = WeaponDef.HandShape(index: float3(30, 42, 24), fingers: float3(34, 46, 26),
                                               thumb: (float3(0.60, 0.50, 0.45), float3(0.85, 0.35, 0.30), float3(0.95, 0.20, 0.20)), reach: 0.098, depth: 0.03)
    static let looseShape = WeaponDef.HandShape(index: float3(14, 22, 14), fingers: float3(22, 32, 20),
                                                thumb: (float3(0.55, 0.55, 0.5), float3(0.75, 0.35, 0.5), float3(0.85, 0.2, 0.4)), reach: 0.09, depth: 0.03)

    func looseHand(left: Bool) -> [(joint: Int, q: simd_quatf)] {
        let k = bodyKit
        if k.looseLeft.isEmpty {
            k.looseLeft = closedHand("Left", shape: Presenter.looseShape)
            k.looseRight = closedHand("Right", shape: Presenter.looseShape)
        }
        return left ? k.looseLeft : k.looseRight
    }

    /// An arm with nothing to hold: hanging, swinging against the legs (`swing` -1 back to 1 forward), the elbow bent up
    /// as they run.
    private func looseArm(left: Bool, swing: Float, run: Float, chest: simd_quatf) {
        let k = bodyKit, side: Float = left ? -1 : 1
        let shoulder = k.p[left ? rig.lArm : rig.rArm]
        let ahead = lerp(0.02, -0.12, run) + swing * lerp(0.36, T("arm.swing", 0.56), run)
        let flex = lerp(0.24, T("arm.flex", 1.45), run) + lerp(0.14, T("arm.flexon", 0.12), run) * Swift.max(0, swing)
        let out = lerp(0.13, 0.20, run), inward = lerp(0.05, 0.42, run)
        let upper = float3(sin(ahead) * cos(out), -cos(ahead) * cos(out), side * sin(out))
        let bend = ahead + flex
        let fore = normalize(float3(sin(bend), -cos(bend), -side * inward * sin(Swift.min(flex, 1.57))))
        let elbow = shoulder + upper * k.upperArm, wrist = elbow + fore * k.foreArm
        let thumb = normalize(float3(cos(bend), sin(bend), -side * lerp(0.35, 0.15, run)))
        k.arm(left: left, wrist: wrist, hand: handTurn(left: left, fingers: fore, thumb: thumb), pole: elbow - (shoulder + wrist) * 0.5)
    }

    /// The gun's holds in its own space: worked out once from the holds first person uses, fitted to its handguard.
    private func hold(_ w: WeaponDef, _ mods: GunMods) -> BodyKit.Hold {
        let k = bodyKit, a = rig
        let key = w.kind.rawValue * 2 + (mods.hasLauncher(on: w) ? 1 : 0)
        if let made = k.holds[key] { return made }
        var pose = a.restPose
        var g = a.bindGlobal
        let gun = float4x4(translation: float3(0.40 - w.support.x, 1.30 - w.support.y, w.isHandgun ? 0.02 : 0.03))
        holdWeapon(w, gun: gun, leftPole: float3(-0.3, -1, -0.8), rightPole: float3(-0.3, -1, 0.8), grasp: true,
                   leftOverride: supportOverride(w, mods, forend: 0), pose: &pose, globals: &g)
        let back = gun.inverse
        func place(_ j: Int) -> (float3, simd_quatf) { let m = back * g[j]; return (m.translation, simd_normalize(simd_quatf(m))) }
        var r = place(a.rHand)
        var l = place(a.lHand)
        // In first person the grip hand lies as the grip leans, behind an elbow out of sight. Seen from outside, with the
        // elbow down below the gun, that would bend the wrist square: the hand is turned up on the grip, about the fist.
        let raised = simd_quatf(angle: w.isHandgun ? T("hand.pistol", 0.45) : w.kind == .marksman ? T("hand.stock", 0.5) : T("hand.up", 0.75), axis: float3(0, 0, 1))
        let fist = r.0 + r.1.act(normalize(k.offset[a.rMiddle])) * 0.075
        r = (fist + raised.act(r.0 - fist), simd_normalize(raised * r.1))
        var closed = pose
        if w.isHandgun && w.kind != .frag {
            // The off hand on a handgun: seen from outside it wraps the front of the other fist from the left, thumb
            // forward along the frame, where first person has it cupped below.
            let around = WeaponDef.Hold(center: float3(T("wrap.x", 0.03), T("wrap.y", -0.02), T("wrap.z", 0.0)),
                                        fingers: float3(cos(T("wrap.yaw", 0.48)), T("wrap.up", -0.10), sin(T("wrap.yaw", 0.48))), thumb: float3(0.30, 0.95, 0.0), shape: Presenter.wrapShape)
            l = (around.wrist(leftHand: true), handTurn(left: true, fingers: around.fingers, thumb: around.thumb))
            for f in closedHand("Left", shape: Presenter.wrapShape) { closed.q[f.joint] = f.q }
        }
        let joints = a.names.indices.filter { a.names[$0].contains("Hand") && a.names[$0] != "LeftHand" && a.names[$0] != "RightHand" }
        let made = BodyKit.Hold(rightWrist: r.0, leftWrist: l.0, rightHand: r.1, leftHand: l.1, fingers: joints.map { ($0, closed.q[$0]) })
        k.holds[key] = made
        return made
    }

    /// The middle of a gun's butt, in its own space.
    private func butt(_ w: WeaponDef) -> float3 {
        if let made = bodyKit.butts[w.kind] { return made }
        let points = Presenter.weaponTriangles(w, models: renderer.models)
        let back = points.map(\.x).min() ?? -0.3
        var lo = float2(repeating: .greatestFiniteMagnitude), hi = -lo
        for p in points where p.x < back + 0.03 { lo = simd_min(lo, float2(p.y, p.z)); hi = simd_max(hi, float2(p.y, p.z)) }
        let made = float3(back, (lo.x + hi.x) * 0.5, 0)
        bodyKit.butts[w.kind] = made
        return made
    }

    /// Where the gun is, and the arms onto it.
    private func poseGun(_ s: Soldier, _ w: WeaponDef, _ b: inout BodyAnim, chest: simd_quatf, ease: Ease, easyW: Float, cheek: Float, swing: Float, over: Float,
                         step2: Float, breath: Float, throwU: Float, landing: Float, seed: Float, dt: Float) {
        let a = rig, k = bodyKit
        let long = !w.isHandgun
        let up = float3(0, 1, 0)
        let mods = game.mods(of: s, firing: w)
        let h = hold(w, mods)
        let aimW = s.anim.aimShown, ready = b.ready
        let level = about(0, s.pitch + s.anim.fireKick * 0.05)
        let shoulders = (k.p[a.lArm] + k.p[a.rArm]) * 0.5
        let end = butt(w)
        let onShoulder = w.kind == .rocketLauncher || w.kind == .grenadeLauncher
        // The pocket of the right shoulder, where a stock goes.
        let pocket = k.p[a.rArm] + chest.act(float3(T("pocket.x", 0.075), T("pocket.y", 0.005), T("pocket.z", -0.050)))

        var at: float3, turn: simd_quatf
        func toward(_ p: float3, _ q: simd_quatf, _ t: Float) {
            guard t > 0.0005 else { return }
            at = mix(at, p, t)
            turn = simd_slerp(turn, q, t)
        }
        /// A long gun with its butt in the shoulder (`drop` lower, `out` ahead), turned so.
        func shouldered(_ q: simd_quatf, drop: Float = 0, out: Float = 0) -> float3 { pocket - up * drop + q.act(float3(out, 0, 0)) - q.act(end) }

        // Down but in the hands: a long gun's butt still in the shoulder and its muzzle to the ground ahead; a handgun
        // held in to the chest, muzzle down.
        let bobbing = 1 - 0.75 * aimW
        if long && !onShoulder {
            let q = about(T("low.yaw", 0.16), T("low.pitch", -0.62) + s.pitch * 0.5, T("low.roll", 0.0))
            turn = q
            at = shouldered(q, drop: T("low.drop", 0.045))
        } else if onShoulder {
            turn = about(0.05, -0.12 + s.pitch * 0.6)
            at = shoulders + float3(0.24, -0.02, 0.13)
        } else {
            let q = about(0.10, T("plow.pitch", -0.72) + s.pitch * 0.5)
            turn = q
            at = shoulders + chest.act(float3(T("plow.x", 0.30), T("plow.y", -0.27), T("plow.z", 0.02)))
        }
        // Up and ready: over the sights, at whatever it is.
        if ready > 0.001 || aimW > 0.001 {
            if long && !onShoulder {
                toward(shouldered(level, drop: T("ready.drop", 0.0)), level, Swift.max(ready, aimW))
            } else if onShoulder {
                toward(shoulders + level.act(float3(0.25, 0.0, 0.12)), level, Swift.max(ready, aimW))
            } else {
                toward(shoulders + level.act(float3(T("pready.x", 0.50), T("pready.y", -0.01), T("pready.z", 0.02))), level, Swift.max(ready, aimW))
            }
        }
        // Carried easy (`Ease.carry`): across the body, muzzle down to the left; muzzle down in the right hand by the leg with
        // the left on the handguard; or stock on the hip, muzzle up.
        var leftFree: Float = 0
        if b.easy > 0.001 {
            let e = b.easy * (1 - ready)
            if long && !onShoulder {
                switch ease.carry {
                case 1:
                    let q = chest * about(T("easy1.yaw", 0.62), T("easy1.pitch", -0.42), T("easy1.roll", 0.15))
                    toward(shoulders + chest.act(float3(T("easy1.x", 0.19), T("easy1.y", -0.27), T("easy1.z", 0.13))), q, e)
                case 2:
                    let q = chest * about(T("easy2.yaw", 0.25), T("easy2.pitch", 1.12), T("easy2.roll", 0.1))
                    toward(shoulders + chest.act(float3(T("easy2.x", 0.20), T("easy2.y", -0.36), T("easy2.z", 0.21))), q, e * (1 - 0.8 * b.move))
                    leftFree = e * (1 - b.move)
                default:
                    let q = chest * about(T("easy0.yaw", 0.72), T("easy0.pitch", -0.72), T("easy0.roll", 0.1))
                    toward(shoulders + chest.act(float3(T("easy0.x", 0.17), T("easy0.y", -0.25), T("easy0.z", 0.13))), q, e)
                }
            } else if !onShoulder {
                // A handgun, held low in front in both hands.
                let q = chest * about(0.35, -1.0)
                toward(shoulders + chest.act(float3(0.22, -0.40, 0.04)), q, e)
            }
        }
        // At a sprint: a long gun across the chest, muzzle up to the left, swinging with the arms; a handgun in the right
        // hand, both arms pumping.
        let sprint = b.sprint * (1 - aimW)
        var rightFree: Float = 0
        if sprint > 0.001 {
            if long {
                let q = chest * about(T("port.yaw", 0.82) + swing * 0.10, T("port.pitch", 0.62) + 0.05 * step2, T("port.roll", 0.25) + 0.08 * swing)
                toward(shoulders + chest.act(float3(T("port.x", 0.20) + 0.012 * step2, T("port.y", -0.215) + 0.018 * step2, T("port.z", 0.09) - 0.035 * swing)), q, sprint)
            } else {
                leftFree = Swift.max(leftFree, sprint)
                rightFree = sprint
            }
        }
        // Aimed: the gun's line of sight runs through the right eye; a long gun slides along it until its butt is in the
        // shoulder, a handgun is held out at arm's length.
        if aimW > 0.001 {
            let eye = k.carried(a.head, Presenter.rightEye)
            let ahead = level.act(float3(1, 0, 0))
            var p = eye - level.act(s.aim.sight)
            if !long {
                p += ahead * T("paim.x", 0.43)
            } else if onShoulder {
                p += ahead * dot(shoulders + ahead * 0.25 - p, ahead)
            } else {
                p += ahead * dot(pocket - (p + level.act(end)), ahead)
            }
            toward(p, level, aimW)
        }
        // Getting it out, or changing its magazine: the gun drawn in and tipped up to the left, where the hands can see it.
        let drawn = Swift.max(b.draw, w.kind == .frag ? 0 : b.throwing)
        if drawn > 0.001 {
            let e = smoothstep(0, 1, drawn)
            toward(shoulders + chest.act(float3(0.20, -0.42, 0.10)), chest * about(0.5, -0.95, 0.2), e * 0.85)
        }
        let reloadU = s.reloadT > 0 ? 1 - saturate(s.reloadT / Swift.max(s.reloadTime, 0.2)) : 1
        if b.reload > 0.001 {
            let shove = smoothstep(0.68, 0.76, reloadU) * (1 - smoothstep(0.76, 0.88, reloadU))
            if long && !onShoulder {
                let q = about(T("reload.yaw", 0.22), T("reload.pitch", 0.20) + 0.05 * shove + s.pitch * 0.4, T("reload.roll", -0.42))
                toward(shouldered(q, drop: T("reload.drop", 0.085)) + up * 0.015 * shove, q, b.reload)
            } else if !onShoulder {
                let q = about(0.30, 0.35 + 0.06 * shove + s.pitch * 0.4, -0.35)
                toward(shoulders + chest.act(float3(0.28, -0.12 + 0.012 * shove, 0.04)), q, b.reload)
            }
        }
        // The knife's slash takes the gun down out of the off hand's way.
        let dip = knifeGunDip(s)
        at += level.act(dip.offset)
        if dip.tilt != 0 { turn = turn * simd_quatf(angle: -dip.tilt, axis: float3(0, 0, 1)) }
        // It moves with them: with their steps, their breath, a landing, and back with each shot.
        at += up * (0.008 * step2 * bobbing + breath * 0.0018 * bobbing - landing * 0.12) + float3(0, 0, -0.009 * over * bobbing)
        turn = turn * about(0.018 * swing * bobbing, 0.010 * step2 * bobbing)
        at -= turn.act(float3(s.anim.fireKick * 0.03, 0, 0))

        // The hands: each on the gun's own hold, or somewhere else.
        var rightWrist = at + turn.act(h.rightWrist), rightHand = turn * h.rightHand
        var leftWrist = at + turn.act(h.leftWrist), leftHand = turn * h.leftHand
        // The elbows down and a little out, the left one under the gun.
        var rightPole = chest.act(float3(T("rpole.x", -0.5), -1, T("rpole.z", 0.9))), leftPole = chest.act(float3(T("lpole.x", 0.0), -1, T("lpole.z", -0.42)))
        if !long { rightPole = chest.act(float3(-0.3, -1, 0.5)); leftPole = chest.act(float3(-0.3, -1, -0.5)) }
        var fingers = h.fingers
        if w.kind == .frag {
            // A grenade: in the right hand at the chest; wound up behind the ear; then over and out, the left arm pointing.
            let e = b.throwing
            let wind = smoothstep(0, 0.55, throwU) * (1 - smoothstep(0.66, 0.95, throwU)), fling = smoothstep(0.66, 1, throwU)
            let held = shoulders + chest.act(float3(0.26, -0.20, 0.12))
            let back = k.p[a.rArm] + chest.act(float3(-0.16, 0.24, 0.20)), out = k.p[a.rArm] + chest.act(float3(0.42, 0.20, -0.06))
            let place = mix(mix(held, back, wind * e), out, fling * e)
            let fing = normalize(mix(mix(float3(0.55, 0.55, -0.35), float3(-0.45, 0.85, 0.05), wind * e), float3(0.9, 0.05, -0.1), fling * e))
            let thumb = normalize(mix(mix(float3(-0.3, 0.75, 0.2), float3(-0.7, -0.3, -0.6), wind * e), float3(0.1, 0.2, -1), fling * e))
            rightHand = handTurn(left: false, fingers: chest.act(fing), thumb: chest.act(thumb))
            rightWrist = place
            rightPole = mix(rightPole, chest.act(float3(-0.2, -0.35, 1)), Swift.max(wind, fling) * e)
            leftWrist = mix(shoulders + chest.act(float3(0.30, -0.24, -0.06)), k.p[a.lArm] + float3(0.44, 0.04, 0.02), wind * e)
            leftWrist = mix(leftWrist, k.p[a.lArm] + chest.act(float3(0.12, -0.38, -0.10)), fling * e)
            leftHand = handTurn(left: true, fingers: mix(float3(0.7, 0.4, 0.55), float3(1, 0.15, 0.1), wind * e), thumb: float3(0.1, 0.9, 0.3))
            // The gun space follows the hand, for whatever is drawn in it.
            turn = simd_normalize(rightHand * h.rightHand.inverse)
            at = rightWrist - turn.act(h.rightWrist)
            fingers = h.fingers.filter { a.names[$0.joint].hasPrefix("Right") } + looseHand(left: true)
        } else {
            if rightFree > 0.001 {
                // One-handed at a run: the hand where a running arm has it, the gun in it.
                looseArm(left: false, swing: swing, run: 1, chest: chest)
                let wrist = k.p[a.rHand], hand = k.q[a.rHand]
                rightWrist = mix(rightWrist, wrist, rightFree)
                rightHand = simd_slerp(rightHand, hand, rightFree)
                rightPole = mix(rightPole, k.p[a.rFore] - (k.p[a.rArm] + wrist) * 0.5, rightFree)
                turn = simd_normalize(rightHand * h.rightHand.inverse)
                at = rightWrist - turn.act(h.rightWrist)
            }
            if leftFree > 0.001 {
                looseArm(left: true, swing: -swing, run: sprint, chest: chest)
                let wrist = k.p[a.lHand], hand = k.q[a.lHand]
                leftWrist = mix(leftWrist, wrist, leftFree)
                leftHand = simd_slerp(leftHand, hand, leftFree)
                leftPole = mix(leftPole, k.p[a.lFore] - (k.p[a.lArm] + wrist) * 0.5, leftFree)
                if leftFree > 0.5 { fingers = h.fingers.filter { a.names[$0.joint].hasPrefix("Right") } + looseHand(left: true) }
            }
            if b.reload > 0.001 && !onShoulder {
                // The off hand: to the magazine, down to the belt with it, up with a full one, home, and back to its hold.
                let hips = k.q[a.hips] * k.bind[a.hips].inverse
                let pouch = k.p[a.hips] + hips.act(float3(0.13, 0.12, -0.18))
                var u = reloadU
                if w.kind.loadsSingly {
                    // A round at a time: back and forth.
                    let c = (s.reloadTime * u) / 0.55
                    u = u < 0.08 || u > 0.92 ? u : 0.3 + 0.5 * (c - floor(c))
                }
                let real = MagazineReload.of(w.kind)
                let down = smoothstep(0.24, 0.42, u) * (1 - smoothstep(0.46, 0.64, u))
                var e = smoothstep(0.02, 0.13, u) * (1 - smoothstep(0.84, 0.96, u))
                // In the gun's space: where the magazine has got to (`MagazineReload.at`), and the hand on it.
                var moved = float4x4.identity
                if let real {
                    let m = real.at(u)
                    moved = m.magazine
                    e = m.hand
                }
                let fing = normalize(real?.fingers ?? float3(0.96, -0.05, 0.28)), thumb = normalize(real?.thumb ?? float3(0.05, 1, 0))
                let grip = real?.grip ?? (long ? float3(0.14, 0.0, 0) : float3(0.0, -0.05, 0.0))
                let onMag = WeaponDef.Hold(center: grip, fingers: fing, thumb: thumb, shape: .onThickGrip).wrist(leftHand: true)
                let movedQ = simd_quatf(moved), magHand = handTurn(left: true, fingers: fing, thumb: thumb)
                let place = mix(at + turn.act(moved.transformPoint(onMag)), pouch, down)
                let hand = simd_slerp(turn * movedQ * magHand, hips * handTurn(left: true, fingers: float3(0.45, -0.75, 0.40), thumb: float3(0.75, 0.45, 0.1)), down)
                if let real, !real.dropsFree, u > 0.12, u < 0.86 {
                    // The magazine goes with the hand.
                    let held = simd_normalize(hand * magHand.inverse)
                    b.magazine = (float4x4(translation: at) * float4x4(turn)).inverse * float4x4(translation: place - held.act(onMag)) * float4x4(held)
                }
                e *= b.reload
                leftWrist = mix(leftWrist, place, e)
                leftHand = simd_slerp(leftHand, hand, e)
                leftPole = mix(leftPole, chest.act(float3(-0.4, -0.9, -0.6)), e)
                if e > 0.5 { fingers = h.fingers.filter { a.names[$0.joint].hasPrefix("Right") } + closedHand("Left", shape: .onThickGrip) }
            }
        }
        // Out of the off hand's reach (the body turned away from the gun): the hand slides back along the handguard.
        if long && b.reload < 0.5 && w.kind != .frag {
            let away = leftWrist - k.p[a.lArm], bore = turn.act(float3(1, 0, 0)), most = (k.upperArm + k.foreArm) * 0.985
            let far = length_squared(away) - most * most, along = dot(away, bore)
            if far > 0, along > 0, along * along > far { leftWrist -= bore * Swift.min(0.13, along - (along * along - far).squareRoot()) * (1 - leftFree) }
        }
        k.arm(left: false, wrist: rightWrist, hand: rightHand, pole: rightPole)
        s.anim.supportMiss = k.arm(left: true, wrist: leftWrist, hand: leftHand, pole: leftPole)
        k.fingers(fingers)
        b.gun = float4x4(translation: at) * float4x4(turn)
    }

    /// A gun cut in two for its magazine change, for someone seen changing it: the cutting is done off to the side the
    /// first time (`magazineParts` takes tens of milliseconds on a big model), and the gun drawn whole until then.
    func cutMagazine(_ model: Model, _ w: WeaponDef) -> (body: Model, magazine: Model)? {
        let key = ObjectIdentifier(model)
        if let made = magazineSplits[key] { return made }
        guard let r = MagazineReload.of(w.kind), r.part == nil, w.kind != .autoShotgun else { return magazineParts(model, w) }
        guard bodyKit.cutting.insert(key).inserted else { return nil }
        let align = w.align
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let made = Presenter.split(model, inside: r.box, align: align)
            DispatchQueue.main.async { self?.magazineSplits[key] = made }
        }
        return nil
    }
}
