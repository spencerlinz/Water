import Foundation
import Metal
import simd

/// Decoded form of Assets/human/soldier.json (written by Tools/blender/build_soldiers.py).
private struct SoldierFile: Decodable {
    struct J: Decodable {
        let name: String
        let parent: Int
        let invBind: [Float]
        let bind: [Float]
        let t: [Float]
        let q: [Float]
    }
    struct C: Decodable {
        let name: String
        let fps: Float
        let looped: Bool
        let frames: [[Float]]
    }
    struct Part: Decodable {
        let albedo: String?
        let normal: String?
        /// Ambient occlusion, roughness and metal in red, green and blue; the numbers below then scale it.
        let arm: String?
        /// How strongly it reflects, if not as most things do.
        let specular: Float?
        /// "Left" or "Right" for a part of one arm.
        let side: String?
        /// 1 for skin.
        let subsurface: Float?
        let color: [Float]
        let roughness: Float
        let metallic: Float
        let alphaCut: Float
        let twoSided: Bool
        let castsShadow: Bool
        let start: Int
        let count: Int
        /// The object it was made from in Blender (`Soldier.pack`), if said.
        let object: String?
    }
    struct O: Decodable {
        let id: String
        let team: Int
        let vertices: Int
        let indices: Int
        let submeshes: [Part]
        /// A lighter version of the outfit `lodOf`, drawn from `lodFrom` metres away.
        let lodOf: String?
        let lodFrom: Float?
    }
    let joints: [J]
    let clips: [C]
    let outfits: [O]
}

/// Decoded form of Assets/human/fp_arms.json (written by Tools/blender/build_fp_arms.py): the detailed arms the
/// player sees in first person, bound to the same skeleton.
private struct ArmsFile: Decodable {
    let joints: [String]
    let outfits: [SoldierFile.O]
}

/// One drawable piece of a soldier: skin, shirt, boots, vest and so on.
struct OutfitPart {
    enum Side { case both, left, right }
    let material: Material
    let tint: float4
    let start: Int
    let count: Int
    let alphaCut: Float
    let twoSided: Bool
    let castsShadow: Bool
    var side = Side.both
    /// A made character's head: the colour of their hair (alpha 1 to draw it) and where it grows.
    var hair = float4.zero
    var hairMask: MTLTexture?
    var beardMask: MTLTexture?
    /// Longer hair that swings (`HairChain`): its vertices say where on the chain each is and how much it follows it.
    var sways = false
    /// What it was made from (`Soldier.pack`, or a made character's `helmet`): what the anti-mech suit hides by name.
    var name = ""
    /// A made character's piece by what it is (custom.json's material: "skin", "eyes", "uniform", "soft" and so on).
    var kind = ""
}

/// A made character's longer hair, simulated (`Presenter.swingHair`): a chain of points down it, from where it is
/// held on the head to its ends, each moved by the bone its hair moves with. The chain swings with inertia under gravity,
/// is pushed back by the air as they run, springs back toward how the hair was styled and stays out of the head, neck,
/// shoulders and back. Points are in the skeleton's bind space.
struct HairChain {
    /// `HAIR_SEGMENTS + 1` points, the first where it is held.
    var points: [float3]
    /// The joint each point moves with.
    var joints: [Int]
    /// How strongly each step pulls the chain back toward its styled shape, near the roots and at the ends.
    var springRoot: Float
    var springEnd: Float
    /// How much of its own swing it loses each step (120 a second).
    var damping: Float
    /// How far back the air pushes it, as a share of how far the head moves.
    var airPush: Float
    /// The back of the body and its kit (vest and pack), which the hair lies over and never passes through.
    var back: BackSurface?
}

/// How far back the body and its kit reach, seen from behind: in the skeleton's bind space, the furthest back point (the
/// lowest x, since +x is forward) at each height and each distance to the side, on a grid. It moves with `joint`.
struct BackSurface {
    var joint: Int
    var y0: Float, z0: Float, step: Float
    var rows: Int, columns: Int
    /// Rows of heights, each a row of sides; +infinity where nothing is there.
    var x: [Float]

    /// The back at a height and side, blended between the grid's points; nil beside or above the body.
    func at(y: Float, z: Float) -> Float? {
        let fy = (y - y0) / step, fz = (z - z0) / step
        guard fy >= 0, fz >= 0, fy < Float(rows - 1), fz < Float(columns - 1) else { return nil }
        let r = Int(fy), c = Int(fz), ty = fy - Float(r), tz = fz - Float(c)
        let a = x[r * columns + c], b = x[r * columns + c + 1], d = x[(r + 1) * columns + c], e = x[(r + 1) * columns + c + 1]
        // At the edge of the body, the side that's there.
        let corners = [a, b, d, e].filter { $0.isFinite }
        guard !corners.isEmpty else { return nil }
        if corners.count < 4 { return corners.min() }
        return (a * (1 - tz) + b * tz) * (1 - ty) + (d * (1 - tz) + e * tz) * ty
    }
}

/// A dressed soldier's mesh. All outfits are bound to the same skeleton.
final class Outfit {
    let id: String
    let vertexBuffer: MTLBuffer
    let skinBuffer: MTLBuffer
    let indexBuffer: MTLBuffer
    let parts: [OutfitPart]
    /// A made character's longer hair, which swings.
    var hairChain: HairChain?

    init(id: String, vertexBuffer: MTLBuffer, skinBuffer: MTLBuffer, indexBuffer: MTLBuffer, parts: [OutfitPart]) {
        self.id = id
        self.vertexBuffer = vertexBuffer
        self.skinBuffer = skinBuffer
        self.indexBuffer = indexBuffer
        self.parts = parts
    }
}

struct Clip {
    let name: String
    let fps: Float
    let looped: Bool
    let frameCount: Int
    let data: [Float] // frame * joint * 7 (t.xyz, q.xyzw)
    var duration: Float { Float(frameCount - 1) / fps }
}

/// Local pose of a skeleton.
struct Pose {
    var t: [float3]
    var q: [simd_quatf]

    mutating func blend(with other: Pose, weight w: Float) {
        guard w > 0 else { return }
        for i in t.indices {
            t[i] += (other.t[i] - t[i]) * w
            q[i] = simd_nlerp_short(q[i], other.q[i], w)
        }
    }
}

@inline(__always)
private func simd_nlerp_short(_ a: simd_quatf, _ b: simd_quatf, _ w: Float) -> simd_quatf {
    let bv = simd_dot(a, b) < 0 ? -b.vector : b.vector
    return simd_quatf(vector: simd_normalize(a.vector + (bv - a.vector) * w))
}

/// The skeleton and clips shared by all soldiers: metres, +X forward, +Y up, +Z right.
final class HumanRig {
    let parents: [Int]
    let invBind: [float4x4]
    let bindGlobal: [float4x4]
    let restPose: Pose
    let jointCount: Int
    let names: [String]
    private var clips: [String: Clip] = [:]
    /// Outfits per team (0 attackers, 1 defenders).
    private(set) var outfits: [[Outfit]] = [[], []]
    private var outfitsByID: [String: Outfit] = [:]
    /// Lighter versions of an outfit, nearest first, each with the distance it takes over at.
    private var lighter: [String: [(from: Float, outfit: Outfit)]] = [:]
    /// Each character's first-person arms, by character id.
    private var armsByID: [String: Outfit] = [:]
    /// The made character, which every `CharacterLook` is built from; nil if its files are missing.
    private(set) var custom: CustomKit?
    /// Looks built so far, oldest first, so the ones no longer worn can go.
    private var builtLooks: [String] = []
    private var rightArmByID: [String: Outfit] = [:]

    let hips, spine, spine1, spine2, neck, head: Int
    let lShoulder, lArm, lFore, lHand: Int
    let rShoulder, rArm, rFore, rHand: Int
    let lUp, lLeg, lFoot, rUp, rLeg, rFoot: Int
    let lToe, rToe: Int
    let lMiddle, lIndex, lPinky, rMiddle, rIndex, rPinky: Int

    init?(device: MTLDevice, textures: TextureLibrary) {
        let dir = AssetPath.root.appendingPathComponent("human")
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("soldier.json")) else {
            print("soldier.json missing: run Tools/blender/build_soldiers.py")
            return nil
        }
        let file: SoldierFile
        do {
            file = try JSONDecoder().decode(SoldierFile.self, from: data)
        } catch {
            print("soldier.json failed to decode: \(error)")
            return nil
        }
        func matrix(_ m: [Float]) -> float4x4 { // row major from Python
            float4x4(rows: [float4(m[0], m[1], m[2], m[3]), float4(m[4], m[5], m[6], m[7]),
                            float4(m[8], m[9], m[10], m[11]), float4(m[12], m[13], m[14], m[15])])
        }
        parents = file.joints.map { $0.parent }
        names = file.joints.map { $0.name }
        jointCount = parents.count
        invBind = file.joints.map { matrix($0.invBind) }
        bindGlobal = file.joints.map { matrix($0.bind) }
        restPose = Pose(t: file.joints.map { float3($0.t[0], $0.t[1], $0.t[2]) },
                        q: file.joints.map { simd_quatf(ix: $0.q[0], iy: $0.q[1], iz: $0.q[2], r: $0.q[3]) })
        for c in file.clips {
            clips[c.name] = Clip(name: c.name, fps: c.fps, looped: c.looped, frameCount: c.frames.count,
                                 data: c.frames.flatMap { $0 })
        }
        let allNames = names
        func idx(_ s: String) -> Int {
            guard let i = allNames.firstIndex(of: s) else { fatalError("skeleton has no joint \(s)") }
            return i
        }
        hips = idx("Hips"); spine = idx("Spine"); spine1 = idx("Spine1"); spine2 = idx("Spine2")
        neck = idx("Neck"); head = idx("Head")
        lShoulder = idx("LeftShoulder"); lArm = idx("LeftArm"); lFore = idx("LeftForeArm"); lHand = idx("LeftHand")
        rShoulder = idx("RightShoulder"); rArm = idx("RightArm"); rFore = idx("RightForeArm"); rHand = idx("RightHand")
        lUp = idx("LeftUpLeg"); lLeg = idx("LeftLeg"); lFoot = idx("LeftFoot")
        rUp = idx("RightUpLeg"); rLeg = idx("RightLeg"); rFoot = idx("RightFoot")
        lToe = idx("LeftToeBase"); rToe = idx("RightToeBase")
        lMiddle = idx("LeftHandMiddle1"); lIndex = idx("LeftHandIndex1"); lPinky = idx("LeftHandPinky1")
        rMiddle = idx("RightHandMiddle1"); rIndex = idx("RightHandIndex1"); rPinky = idx("RightHandPinky1")

        for o in file.outfits {
            guard let outfit = HumanRig.loadOutfit(o, from: dir, device: device, textures: textures) else { return nil }
            if let full = o.lodOf, let from = o.lodFrom {
                lighter[full, default: []].append((from, outfit))
                continue
            }
            outfits[o.team].append(outfit)
            outfitsByID[o.id] = outfit
        }
        for id in lighter.keys { lighter[id]?.sort { $0.from < $1.from } }
        guard !outfits[0].isEmpty, !outfits[1].isEmpty else {
            print("soldier.json needs outfits for both teams")
            return nil
        }

        custom = CustomKit(device: device, textures: textures, head: bindGlobal[head].translation, headJoint: head)
        if custom == nil { print("custom.json missing: made characters will wear the roster's looks") }

        // First-person arms are optional: without them the view model uses the body's own arms.
        if let data = try? Data(contentsOf: dir.appendingPathComponent("fp_arms.json")) {
            if let arms = try? JSONDecoder().decode(ArmsFile.self, from: data), arms.joints == names {
                for o in arms.outfits {
                    guard let outfit = HumanRig.loadOutfit(o, from: dir, device: device, textures: textures) else { continue }
                    armsByID[o.id.hasSuffix("_fp") ? String(o.id.dropLast(3)) : o.id] = outfit
                }
            } else {
                print("fp_arms.json doesn't match soldier.json's skeleton: run Tools/blender/build_fp_arms.py")
            }
        }
    }

    private static func loadOutfit(_ o: SoldierFile.O, from dir: URL, device: MTLDevice, textures: TextureLibrary) -> Outfit? {
        let texDir = dir.appendingPathComponent("textures")
        guard let file = try? Data(contentsOf: dir.appendingPathComponent("\(o.id).bin")) else {
            print("outfit data missing: \(o.id)")
            return nil
        }
        let vStride = MemoryLayout<Vertex>.stride, sStride = MemoryLayout<SkinVertex>.stride
        let vBytes = o.vertices * vStride, sBytes = o.vertices * sStride, iBytes = o.indices * 4
        guard let bin = PackedMesh.plain(file, vertices: o.vertices, indices: o.indices) else {
            print("outfit \(o.id) has the wrong size")
            return nil
        }
        let (vb, sb, ib): (MTLBuffer, MTLBuffer, MTLBuffer) = bin.withUnsafeBytes { raw in
            let base = raw.baseAddress!
            return (device.makeBuffer(bytes: base, length: vBytes, options: .storageModeShared)!,
                    device.makeBuffer(bytes: base + vBytes, length: sBytes, options: .storageModeShared)!,
                    device.makeBuffer(bytes: base + vBytes + sBytes, length: iBytes, options: .storageModeShared)!)
        }
        let parts: [OutfitPart] = o.submeshes.map { p in
            let albedo = p.albedo.map { textures.load(texDir.appendingPathComponent($0), srgb: true) } ?? textures.white
            let normal = p.normal.map { textures.load(texDir.appendingPathComponent($0), srgb: false) } ?? textures.flatNormal
            let arm = p.arm.map { textures.load(texDir.appendingPathComponent($0), srgb: false) } ?? textures.defaultARM
            let m = Material(albedo: albedo, normal: normal, arm: arm)
            m.metallic = p.metallic
            m.roughness = p.roughness
            m.normalStrength = p.normal == nil ? 0 : 1
            m.specular = p.specular ?? 1
            m.subsurface = p.subsurface ?? 0
            m.people = PeopleMaterial.of(p.object ?? "")
            var part = OutfitPart(material: m, tint: float4(p.color[0], p.color[1], p.color[2], 1), start: p.start, count: p.count,
                                  alphaCut: p.alphaCut, twoSided: p.twoSided, castsShadow: p.castsShadow,
                                  side: p.side == "Left" ? .left : p.side == "Right" ? .right : .both)
            part.name = p.object ?? ""
            return part
        }
        return Outfit(id: o.id, vertexBuffer: vb, skinBuffer: sb, indexBuffer: ib, parts: parts)
    }

    func clip(_ name: String) -> Clip { clips[name]! }

    /// A clip that may not have been built in.
    func clipIfPresent(_ name: String) -> Clip? { clips[name] }

    private var strides: [String: Float] = [:]

    /// How far the body moves in one cycle of a walk or run. Measured from the planted foot: while it is down it moves
    /// back under the body exactly as fast as the body should move on, or it would slide.
    func stride(_ clip: Clip) -> Float {
        if let s = strides[clip.name] { return s }
        var pose = restPose
        var g = [float4x4](repeating: .identity, count: jointCount)
        var paths: [[float3]] = [[], []]
        for f in 0..<clip.frameCount {
            sample(clip, time: Float(f) / clip.fps, into: &pose)
            globals(from: pose, into: &g)
            paths[0].append(g[lFoot].translation)
            paths[1].append(g[rFoot].translation)
        }
        var speeds: [Float] = []
        for path in paths {
            let low = path.map(\.y).min() ?? 0
            for i in 1..<path.count where path[i].y < low + 0.03 && path[i - 1].y < low + 0.03 {
                speeds.append(abs(path[i].x - path[i - 1].x) * clip.fps)
            }
        }
        let speed = speeds.isEmpty ? 1.8 / clip.duration : speeds.sorted()[speeds.count / 2]
        let s = Swift.max(speed * clip.duration, 0.3)
        strides[clip.name] = s
        return s
    }

    /// A copy of a looped clip with its upper body steadied: in every frame each joint of the back, neck and head turns
    /// back toward the way it faces on average over the cycle, keeping `keep` of how far it turned from it, and the
    /// collarbones the same. Working up from the hips, each joint is set to face its own way, so turning one doesn't
    /// swing everything above it round; the hips and legs are untouched, so the stride is too.
    func steadied(_ clip: Clip, keep: Float) -> Clip {
        var data = clip.data
        let n = jointCount
        func local(_ f: Int, _ j: Int) -> simd_quatf {
            let o = (f * n + j) * 7
            return simd_quatf(ix: data[o + 3], iy: data[o + 4], iz: data[o + 5], r: data[o + 6])
        }
        func set(_ f: Int, _ j: Int, _ q: simd_quatf) {
            let o = (f * n + j) * 7
            let v = simd_normalize(q.vector)
            data[o + 3] = v.x; data[o + 4] = v.y; data[o + 5] = v.z; data[o + 6] = v.w
        }
        /// The joint's rotation in model space, from the frame's rotations down the chain.
        func global(_ f: Int, _ j: Int) -> simd_quatf {
            j < 0 ? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) : global(f, parents[j]) * local(f, j)
        }
        func average(_ qs: [simd_quatf]) -> simd_quatf {
            var sum = SIMD4<Float>.zero
            for q in qs { sum += simd_dot(q, qs[0]) < 0 ? -q.vector : q.vector }
            return simd_quatf(vector: simd_normalize(sum))
        }
        // A loop's last frame repeats its first.
        let cycle = Array(0..<(clip.looped ? clip.frameCount - 1 : clip.frameCount))
        let chain = [spine, spine1, spine2, neck, head]
        let means = chain.map { j in average(cycle.map { global($0, j) }) }
        let collarMeans = [lShoulder, rShoulder].map { j in average(cycle.map { local($0, j) }) }
        for f in 0..<clip.frameCount {
            let was = chain.map { global(f, $0) }
            for (k, j) in chain.enumerated() {
                set(f, j, global(f, parents[j]).inverse * simd_slerp(means[k], was[k], keep))
            }
            for (k, j) in [lShoulder, rShoulder].enumerated() { set(f, j, simd_slerp(collarMeans[k], local(f, j), keep)) }
        }
        return Clip(name: clip.name + "_steadied", fps: clip.fps, looped: clip.looped, frameCount: clip.frameCount, data: data)
    }

    /// How far off the lighter versions take over, of the distances they were made for: sooner on the lower graphics
    /// steps, which a near person must cost no more than before.
    static var detail: Float = 1

    /// An outfit by its character's id. A detailed outfit comes with lighter versions of itself for far away: given a
    /// `distance` from the camera in metres, the lightest one that has taken over by then.
    func outfit(id: String, distance: Float? = nil) -> Outfit? {
        if outfitsByID[id] == nil, CharacterLook.isLook(id) { buildLook(id) }
        guard let full = outfitsByID[id] else { return nil }
        guard let d = distance, let versions = lighter[id] else { return full }
        return versions.last { d >= $0.from * HumanRig.detail }?.outfit ?? full
    }

    /// A character's first-person arms, if they were built.
    func arms(id: String) -> Outfit? {
        if armsByID[id] == nil, CharacterLook.isLook(id) { buildLook(id) }
        return armsByID[id]
    }

    /// Builds a made character's outfit, its lighter versions and its arms (the kit's own, in its side's colours).
    private func buildLook(_ id: String) {
        guard let kit = custom, let look = CharacterLook(id: id) else { return }
        store(look, as: id, kit: kit)
    }

    private func store(_ look: CharacterLook, as id: String, kit: CustomKit) {
        let made = kit.outfits(for: look, id: id)
        outfitsByID[id] = made[0].outfit
        lighter[id] = Array(made.dropFirst())
        armsByID[id] = armsByID[look.team == .attackers ? "varga" : "reyes"]
        rightArmByID[id] = nil
        builtLooks.removeAll { $0 == id }
        builtLooks.append(id)
        // Keep the last few dozen: a match never has more made characters than players.
        while builtLooks.count > 40 {
            let old = builtLooks.removeFirst()
            outfitsByID[old] = nil
            lighter[old] = nil
            armsByID[old] = nil
            rightArmByID[old] = nil
        }
    }

    /// The look being made in the creator, under an id of its own that changes as it does: rebuilt at once.
    func showLook(_ look: CharacterLook, as id: String) {
        guard let kit = custom else { return }
        store(look, as: id, kit: kit)
    }

    /// The same with only the right arm, for a pistol held in one hand.
    func rightArm(id: String) -> Outfit? {
        if let o = rightArmByID[id] { return o }
        guard let both = armsByID[id] else { return nil }
        let o = Outfit(id: both.id + "_right", vertexBuffer: both.vertexBuffer, skinBuffer: both.skinBuffer, indexBuffer: both.indexBuffer,
                       parts: both.parts.filter { $0.side != .left })
        rightArmByID[id] = o
        return o
    }

    func sample(_ clip: Clip, time: Float, into pose: inout Pose) {
        let frame: Float
        if clip.looped {
            let d = clip.duration
            var x = time.truncatingRemainder(dividingBy: d)
            if x < 0 { x += d }
            frame = x * clip.fps
        } else {
            frame = Swift.min(time * clip.fps, Float(clip.frameCount - 1))
        }
        let f0 = Swift.min(Int(frame), clip.frameCount - 1)
        let f1 = clip.looped ? (f0 + 1) % clip.frameCount : Swift.min(f0 + 1, clip.frameCount - 1)
        let w = frame - Float(f0)
        clip.data.withUnsafeBufferPointer { d in
            let stride = jointCount * 7
            for j in 0..<jointCount {
                let a = f0 * stride + j * 7
                let b = f1 * stride + j * 7
                pose.t[j] = float3(d[a], d[a + 1], d[a + 2]) + (float3(d[b], d[b + 1], d[b + 2]) - float3(d[a], d[a + 1], d[a + 2])) * w
                let qa = simd_quatf(ix: d[a + 3], iy: d[a + 4], iz: d[a + 5], r: d[a + 6])
                let qb = simd_quatf(ix: d[b + 3], iy: d[b + 4], iz: d[b + 5], r: d[b + 6])
                pose.q[j] = simd_nlerp_short(qa, qb, w)
            }
        }
    }

    /// Forward kinematics into model space. Joints are ordered parents-first.
    func globals(from pose: Pose, into out: inout [float4x4]) {
        for j in 0..<jointCount {
            let local = float4x4(q: pose.q[j], t: pose.t[j])
            let p = parents[j]
            out[j] = p >= 0 ? out[p] * local : local
        }
    }

    func palette(from globals: [float4x4], into out: inout [float4x4]) {
        for j in 0..<jointCount { out[j] = globals[j] * invBind[j] }
    }

    /// Solves a two-bone chain so `end` reaches `target`, adjusting local rotations in `pose`.
    /// `globals` must be current on entry and is refreshed for the chain's subtree on exit.
    func solveTwoBone(upper: Int, lower: Int, end: Int, target: float3, pole: float3,
                      pose: inout Pose, globals g: inout [float4x4]) {
        let a = g[upper].translation
        let b = g[lower].translation
        let c = g[end].translation
        let lenAB = length(b - a)
        let lenBC = length(c - b)
        var toT = target - a
        var dist = length(toT)
        let maxReach = (lenAB + lenBC) * 0.999
        if dist > maxReach {
            toT *= maxReach / dist
            dist = maxReach
        }
        dist = Swift.max(dist, abs(lenAB - lenBC) + 0.01)
        let dir = normalize(toT)
        // Elbow / knee position from the law of cosines, in the plane holding the pole hint.
        let cosA = saturate((lenAB * lenAB + dist * dist - lenBC * lenBC) / (2 * lenAB * dist))
        let sinA = sqrt(Swift.max(0, 1 - cosA * cosA))
        var side = pole - dir * dot(pole, dir)
        if length_squared(side) < 1e-6 { side = float3(0, -1, 0) - dir * dot(float3(0, -1, 0), dir) }
        side = normalize(side)
        let newB = a + dir * (lenAB * cosA) + side * (lenAB * sinA)
        let newC = a + dir * dist

        let upperDelta = simd_quatf(from: normalize(b - a), to: normalize(newB - a))
        let parentRot = upper > 0 && parents[upper] >= 0 ? simd_quatf(g[parents[upper]]) : simd_quatf(angle: 0, axis: float3(0, 1, 0))
        let upperWorld = upperDelta * simd_quatf(g[upper])
        pose.q[upper] = simd_normalize(parentRot.inverse * upperWorld)

        // Lower joint's world rotation after the upper moved, then correct toward the target.
        let lowerWorldOld = upperDelta * simd_quatf(g[lower])
        let oldDir = upperDelta.act(normalize(c - b))
        let lowerDelta = simd_quatf(from: oldDir, to: normalize(newC - newB))
        let lowerWorld = lowerDelta * lowerWorldOld
        pose.q[lower] = simd_normalize(upperWorld.inverse * lowerWorld)
        globals(from: pose, into: &g)
    }

    /// Turns a hand so its fingers point along `fingers` with the thumb side toward `thumbSide` (model space).
    /// Must run after the arm is solved. The fingers are posed separately.
    func orientHand(hand: Int, middle: Int, index: Int, pinky: Int, fingers: float3, thumbSide: float3,
                    pose: inout Pose, globals g: inout [float4x4]) {
        let turn = handTurn(hand: hand, middle: middle, index: index, pinky: pinky, fingers: fingers, thumbSide: thumbSide)
        let world = turn * simd_quatf(bindGlobal[hand])
        // A hand turned about the forearm's axis wrings the wrist to a thin neck if the wrist takes it. A real
        // forearm rolls along with the hand, so all of that twist goes to the forearm's bone and the wrist stays
        // neutral. (All of it, not a share: at ±180 degrees the roll is then the same rotation, with no pop.)
        let fore = parents[hand]
        let bone = normalize(pose.t[hand])
        let foreWorld = simd_quatf(g[fore])
        let bent = foreWorld.inverse * world * (simd_quatf(bindGlobal[fore]).inverse * simd_quatf(bindGlobal[hand])).inverse
        let rolled = foreWorld * simd_quatf(angle: 2 * atan2(dot(bent.imag, bone), bent.real), axis: bone)
        pose.q[fore] = simd_normalize(simd_quatf(g[parents[fore]]).inverse * rolled)
        pose.q[hand] = simd_normalize(rolled.inverse * world)
        globals(from: pose, into: &g)
    }

    /// The turn that takes a hand from how it was bound to fingers along `fingers`, thumb side toward `thumbSide`.
    func handTurn(hand: Int, middle: Int, index: Int, pinky: Int, fingers: float3, thumbSide: float3) -> simd_quatf {
        let wrist = bindGlobal[hand].translation
        func basis(_ f: float3, _ t: float3) -> float3x3 {
            let x = normalize(f)
            let z = normalize(cross(x, t))
            return float3x3(x, cross(z, x), z)
        }
        // The knuckle line (pinky to index) is purely sideways across the hand; the thumb base is not.
        let restBasis = basis(bindGlobal[middle].translation - wrist, bindGlobal[index].translation - bindGlobal[pinky].translation)
        return simd_quatf(basis(fingers, thumbSide) * restBasis.transpose)
    }

    /// Which way the forearm runs, elbow to wrist, behind a hand turned so with the wrist straight (as it was bound).
    func straightForearm(hand: Int, middle: Int, index: Int, pinky: Int, fingers: float3, thumbSide: float3) -> float3 {
        let turn = handTurn(hand: hand, middle: middle, index: index, pinky: pinky, fingers: fingers, thumbSide: thumbSide)
        return turn.act(normalize(bindGlobal[hand].translation - bindGlobal[parents[hand]].translation))
    }
}
