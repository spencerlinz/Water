import Foundation
import Metal
import simd

// Every gun's magazine changed by hand in first person, as the FAL's was first (`Presenter.falReload`): the gun turned
// to show its magazine well, the magazine itself (found in the gun's own model: the pieces of it inside a box, or a
// part of its own) taken out by the off hand, carried down out of sight, and a full one brought up and put in.

/// How one gun's magazine is changed. Weapon space throughout (x forward, y up, z right; the firing grip at 0).
struct MagazineReload {
    /// The gun held for it: moved (right, up, back) and turned (muzzle up, top over to the right, muzzle round to the
    /// left), as `Presenter.falReloadPose`.
    let pose: [Float]
    /// What of the model is the magazine: every piece of it wholly inside this box.
    let box: AABB
    /// Where it turns about: a magazine rocked in and out (the AK's), its front lug; one that goes straight, its top.
    let pivot: float3
    /// How far it is rocked forward to come free and back to go home (radians); none for one that goes straight.
    let rock: Float
    /// The way it comes out: down its own length (a curved one's, forward of straight down).
    let out: float3
    /// Where the off hand takes it, as it sits in the gun; the hand's fingers' and thumb's ways.
    let grip: float3
    let fingers: float3
    let thumb: float3
    /// The magazine as a part of its own in the model's file (`ModelLibrary.part`), for a gun whose model has none in
    /// it (the P9's); `box` is not used then.
    var part: String? = nil
    /// A handgun's: the empty one drops free by itself while the off hand goes down for a full one, which it brings up
    /// and pushes in, letting go into its cupped hold as the heel of the hand seats it. A long gun's is taken out by
    /// hand and the full one put in by hand.
    var dropsFree = false

    /// The gun's, if its magazine is changed by hand.
    static func of(_ kind: WeaponKind) -> MagazineReload? { table[kind] }

    static let table: [WeaponKind: MagazineReload] = [
        // Rocked forward off its front lug and pulled away, a full one hooked on by its lug and rocked back to click.
        .rifle: MagazineReload(pose: [-0.06, 0.035, 0.04, 0.12, 0.3, 0.7],
                               box: AABB(min: float3(0.108, -0.115, -0.02), max: float3(0.26, 0.08, 0.02)),
                               pivot: float3(0.168, 0.072, 0), rock: 0.5, out: normalize(float3(0.06, -1, 0)),
                               grip: float3(0.2, -0.015, 0), fingers: float3(0.96, -0.05, 0.28), thumb: float3(0.05, 1, 0)),
        // Straight down out of the well when the button is pressed, a full one pushed straight up and slapped home.
        .carbine: MagazineReload(pose: [-0.05, 0.03, 0.04, 0.1, 0.32, 0.6],
                                 box: AABB(min: float3(0.105, -0.11, -0.0125), max: float3(0.2, 0.085, 0.0105)),
                                 pivot: float3(0.146, 0.081, -0.0024), rock: 0, out: normalize(float3(0.05, -1, 0)),
                                 grip: float3(0.158, -0.02, -0.0024), fingers: float3(0.96, -0.05, 0.28), thumb: float3(0.05, 1, 0)),
        // The AUTO-12's box, rocked forward off its front lug as the AK's is; a part of its own in the model.
        .autoShotgun: MagazineReload(pose: [-0.06, 0.035, 0.04, 0.12, 0.3, 0.7],
                                     box: AABB(min: .zero, max: .zero),
                                     pivot: float3(0.1997, 0.0427, 0), rock: 0.45, out: normalize(float3(0.05, -1, 0)),
                                     grip: float3(0.17, -0.035, 0), fingers: float3(0.96, -0.05, 0.28), thumb: float3(0.05, 1, 0)),
        // The MP5's curved one, down its curve and back up it.
        .smg: MagazineReload(pose: [-0.05, 0.03, 0.04, 0.1, 0.32, 0.6],
                             box: AABB(min: float3(0.09, -0.14, -0.016), max: float3(0.178, 0.04, 0.016)),
                             pivot: float3(0.112, 0.035, 0), rock: 0, out: normalize(float3(0.145, -1, 0)),
                             grip: float3(0.13, -0.05, 0), fingers: float3(0.96, -0.05, 0.28), thumb: float3(0.05, 1, 0)),
        // The SAW's ammunition box, unhooked from under it and a full one hung on.
        .machineGun: MagazineReload(pose: [-0.05, 0.04, 0.05, 0.08, 0.38, 0.5],
                                    box: AABB(min: float3(0.085, -0.115, -0.1), max: float3(0.245, 0.035, 0.036)),
                                    pivot: float3(0.164, 0.035, -0.03), rock: 0, out: float3(0, -1, 0),
                                    grip: float3(0.164, -0.04, -0.098), fingers: float3(1, 0, 0), thumb: float3(0, 1, 0)),
        // The P9's, out of the bottom of its grip and a full one pushed up into it: its own magazine, from its model's file.
        // The off hand holds the full one by its lower half from the left, the fingers forward round its front and the
        // thumb up its back, the back of the hand to the eye (Presenter.holdWeapon lets go of the cupped hold for it).
        .pistol: MagazineReload(pose: [-0.03, 0.05, 0.03, 0.3, 0.35, 0.25], box: AABB(min: .zero, max: .zero),
                                pivot: float3(0.016, 0.057, 0), rock: 0, out: normalize(float3(-0.16, -1, 0)),
                                grip: float3(0.006, -0.028, 0.008), fingers: float3(0.98, -0.2, 0), thumb: float3(0.2, 0.98, 0),
                                part: "magazine_loaded", dropsFree: true),
        // The Desert Eagle's, out of the bottom of its grip and a full one pushed up into it by the heel of the hand.
        .heavyPistol: MagazineReload(pose: [-0.03, 0.05, 0.03, 0.3, 0.35, 0.25],
                                     box: AABB(min: float3(-0.032, -0.06, -0.0125), max: float3(0.038, 0.08, 0.0125)),
                                     pivot: float3(0.016, 0.078, 0), rock: 0, out: normalize(float3(-0.12, -1, 0)),
                                     grip: float3(0.006, -0.036, 0.009), fingers: float3(0.98, -0.2, 0), thumb: float3(0.2, 0.98, 0),
                                     dropsFree: true),
    ]

    /// From 0 (the reload starts) to 1: where the magazine is, as a move in weapon space, and how far the off hand has
    /// gone from its hold to the magazine. The hand goes to it; it is freed (rocked forward, or let drop a little) and
    /// pulled down and away to the left; the hand goes down out of sight and comes back with a full one, up from below
    /// already on its way in; it goes in (hooked on and rocked back, or pushed straight up) and home; the hand goes back.
    func at(_ t: Float) -> (magazine: float4x4, hand: Float) {
        let free = smoothstep(0.13, 0.22, t)
        let drop = smoothstep(0.2, 0.36, t)
        let rise = smoothstep(0.5, 0.66, t)
        let seat = smoothstep(0.64, 0.8, t)
        let home = smoothstep(0.74, 0.83, t)
        // Down and away to the left, out of sight.
        let away = out * 0.3 + float3(0.01, 0, -0.15)
        var angle: Float = 0
        var shift = float3.zero
        if t < 0.43 {
            angle = rock * (0.72 * free + drop)
            shift = out * 0.03 * free + away * drop * drop
        } else {
            angle = rock * (0.76 * (1 - home) + 0.9 * (1 - rise))
            shift = out * 0.03 * (1 - seat) + away * (1 - rise) * (1 - rise)
        }
        let m = float4x4(translation: pivot + shift) * float4x4(rotationZ: angle) * float4x4(translation: -pivot)
        // A handgun's off hand leaves its cupped hold as the empty one falls, follows it down out of sight, and comes back
        // with the full one; it lets go into the cup as the magazine goes home, the heel of the hand under it.
        let hand = dropsFree ? smoothstep(0.16, 0.28, t) * (1 - smoothstep(0.68, 0.84, t))
            : smoothstep(0.03, 0.13, t) * (1 - smoothstep(0.84, 0.95, t))
        return (m, hand)
    }
}

extension Presenter {
    /// A gun model cut in two on its own buffers, for its magazine change: the rest of it, and its magazine (the FAL's
    /// is a part of its own; the others' the pieces of the model inside `MagazineReload.box`). Worked out once a model.
    func magazineParts(_ model: Model, _ w: WeaponDef) -> (body: Model, magazine: Model)? {
        let key = ObjectIdentifier(model)
        if let made = magazineSplits[key] { return made }
        let made: (body: Model, magazine: Model)?
        if w.kind == .autoShotgun {
            // Its magazine is its model's last part.
            made = fiftyParts(model).map { ($0.body, $0.bolt) }
            return made
        } else if w.kind == .fal {
            guard model.submeshes.count == 2 else { return nil }
            made = (Model(name: model.name + "@body", vertexBuffer: model.vertexBuffer, indexBuffer: model.indexBuffer,
                          submeshes: [model.submeshes[0]], bounds: model.bounds),
                    Model(name: model.name + "@magazine", vertexBuffer: model.vertexBuffer, indexBuffer: model.indexBuffer,
                          submeshes: [model.submeshes[1]], bounds: model.bounds))
        } else if let r = MagazineReload.of(w.kind), let part = r.part {
            // A gun drawn without its magazine: the gun as it is, and the magazine from its file.
            made = renderer.models.part(w.model, part).map { (model, $0) }
        } else if let r = MagazineReload.of(w.kind) {
            made = Presenter.split(model, inside: r.box, align: w.align)
        } else {
            made = nil
        }
        magazineSplits[key] = made
        return made
    }

    /// The pieces of a model (triangles joined by shared corners) wholly inside `box`, in the space `align` takes the
    /// model to, as a model of their own; and the rest. Nil if there are none.
    static func split(_ model: Model, inside box: AABB, align: float4x4) -> (body: Model, magazine: Model)? {
        let count = model.vertexBuffer.length / MemoryLayout<Vertex>.stride
        let verts = model.vertexBuffer.contents().bindMemory(to: Vertex.self, capacity: count)
        let indexCount = model.indexBuffer.length / 4
        let indices = model.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: indexCount)
        // Corners at the same place are one corner (a piece's seams split its points).
        var welded: [SIMD3<Int32>: Int32] = [:]
        var corner = [Int32](repeating: 0, count: count)
        var points: [float3] = []
        for i in 0..<count {
            let p = align.transformPoint(float3(verts[i].px, verts[i].py, verts[i].pz))
            let q = SIMD3<Int32>(Int32((p.x * 1e5).rounded()), Int32((p.y * 1e5).rounded()), Int32((p.z * 1e5).rounded()))
            if let k = welded[q] {
                corner[i] = k
            } else {
                corner[i] = Int32(points.count)
                welded[q] = Int32(points.count)
                points.append(p)
            }
        }
        var parent = Array(0..<points.count)
        func find(_ a: Int) -> Int {
            var a = a
            while parent[a] != a {
                parent[a] = parent[parent[a]]
                a = parent[a]
            }
            return a
        }
        var t = 0
        while t + 2 < indexCount {
            let a = find(Int(corner[Int(indices[t])]))
            for k in 1...2 {
                let b = find(Int(corner[Int(indices[t + k])]))
                if a != b { parent[b] = a }
            }
            t += 3
        }
        var low: [Int: float3] = [:], high: [Int: float3] = [:]
        for (i, p) in points.enumerated() {
            let r = find(i)
            low[r] = simd_min(low[r] ?? p, p)
            high[r] = simd_max(high[r] ?? p, p)
        }
        let lo = box.min - 0.002, hi = box.max + 0.002
        func inBox(_ r: Int) -> Bool {
            let a = low[r]!, b = high[r]!
            return a.x >= lo.x && a.y >= lo.y && a.z >= lo.z && b.x <= hi.x && b.y <= hi.y && b.z <= hi.z
        }
        var bodyIndices: [UInt32] = [], magIndices: [UInt32] = []
        var bodySubs: [Submesh] = [], magSubs: [Submesh] = []
        for sub in model.submeshes {
            let b0 = bodyIndices.count, m0 = magIndices.count
            var t = sub.indexStart
            while t + 2 < sub.indexStart + sub.indexCount {
                let tri = [indices[t], indices[t + 1], indices[t + 2]]
                if inBox(find(Int(corner[Int(tri[0])]))) { magIndices += tri } else { bodyIndices += tri }
                t += 3
            }
            if bodyIndices.count > b0 { bodySubs.append(Submesh(indexStart: b0, indexCount: bodyIndices.count - b0, material: sub.material)) }
            if magIndices.count > m0 { magSubs.append(Submesh(indexStart: m0, indexCount: magIndices.count - m0, material: sub.material)) }
        }
        guard !magIndices.isEmpty, !bodyIndices.isEmpty else { return nil }
        let device = model.indexBuffer.device
        let bib = device.makeBuffer(bytes: bodyIndices, length: bodyIndices.count * 4, options: .storageModeShared)!
        let mib = device.makeBuffer(bytes: magIndices, length: magIndices.count * 4, options: .storageModeShared)!
        return (Model(name: model.name + "@body", vertexBuffer: model.vertexBuffer, indexBuffer: bib, submeshes: bodySubs, bounds: model.bounds),
                Model(name: model.name + "@magazine", vertexBuffer: model.vertexBuffer, indexBuffer: mib, submeshes: magSubs, bounds: model.bounds))
    }
}

/// The bolt-action's (the marksman's): no magazine to change. The bolt is drawn back, rounds are pushed down into the
/// action one at a time by the off hand, each brought up from below, and the bolt is run home. Weapon space.
enum RoundsReload {
    /// The gun held for it: down a little and turned, its top toward the eye (as `MagazineReload.pose`).
    static let pose: [Float] = [0.0, -0.07, -0.03, 0.08, -0.25, 0.35]
    /// The bolt: the pieces of the model inside this box, drawn back this far.
    static let boltBox = AABB(min: float3(-0.072, 0.024, -0.016), max: float3(0.038, 0.068, 0.031))
    static let boltBack: Float = 0.045
    /// The top of the action, where the rounds go in.
    static let port = float3(-0.005, 0.068, -0.002)
    static let rounds = 4
    /// The round, a part of its own in the model's file (`ModelLibrary.part`).
    static let roundPart = "bullet_54mm"

    /// From 0 to 1: how far back the bolt is (0 to 1), where the middle of the round in hand is (nil while none is in
    /// sight), and how far the off hand has gone from its hold to the rounds.
    static func at(_ t: Float) -> (bolt: Float, round: float3?, hand: Float) {
        let bolt = smoothstep(0.06, 0.14, t) * (1 - smoothstep(0.84, 0.92, t))
        var round: float3?
        if t > 0.18 && t < 0.82 {
            let u = (t - 0.18) / 0.64 * Float(rounds)
            let k = u - floor(u)
            // Each: up from below and the left (to 0.45), pressed down into the action (to 0.8), gone (the rest).
            if k < 0.8 {
                let up = smoothstep(0, 0.45, k), down = smoothstep(0.45, 0.8, k)
                round = port + float3(0, 0.03 * (1 - down) - 0.012 * down, 0) + float3(0, -0.16, -0.12) * (1 - up) * (1 - up)
            }
        }
        let hand = smoothstep(0.12, 0.2, t) * (1 - smoothstep(0.8, 0.88, t))
        return (bolt, round, hand)
    }
}

extension Presenter {
    /// The bolt-action cut for its reload: the rest of it, and its bolt.
    func boltParts(_ model: Model, _ w: WeaponDef) -> (body: Model, magazine: Model)? {
        let key = ObjectIdentifier(model)
        if let made = magazineSplits[key] { return made }
        let made = Presenter.split(model, inside: RoundsReload.boltBox, align: w.align)
        magazineSplits[key] = made
        return made
    }
}
