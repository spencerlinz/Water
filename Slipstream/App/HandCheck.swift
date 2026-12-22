import Foundation
import Metal
import simd

/// `--hand-shots <dir> [--guns pistol,rifle] [--poses ready,aimed] [--as hale,mina]`: other people's hands on every gun,
/// close up from all round, in each way it is carried, and how well they hold it: how far each wrist bends, how far the
/// palms and fingers are from the metal, how far round it the fingers go. `--print` leaves the pictures out;
/// `--dump <dir>` writes what `Tools/fit_hands.py` works the holds out from.
enum HandCheck {
    /// A character's hands as points on their skin, with what carries them.
    struct Skin {
        var points: [float3], normals: [float3]
        var joints: [SIMD4<Int32>], weights: [float4]
        var triangles: [UInt32]
    }

    static func skin(_ o: Outfit, _ rig: HumanRig) -> Skin {
        let n = o.vertexBuffer.length / MemoryLayout<Vertex>.stride
        let v = o.vertexBuffer.contents().bindMemory(to: Vertex.self, capacity: n)
        let s = o.skinBuffer.contents().bindMemory(to: SkinVertex.self, capacity: n)
        let isHand = rig.names.map { $0.contains("Hand") }
        var place = [Int32](repeating: -1, count: n)
        var out = Skin(points: [], normals: [], joints: [], weights: [], triangles: [])
        for i in 0..<n {
            let j = SIMD4<Int32>(Int32(s[i].j0), Int32(s[i].j1), Int32(s[i].j2), Int32(s[i].j3)), w = float4(s[i].w0, s[i].w1, s[i].w2, s[i].w3)
            var on: Float = 0
            for k in 0..<4 where w[k] > 0 && isHand[Int(j[k])] { on += w[k] }
            guard on > 0.35 else { continue }
            place[i] = Int32(out.points.count)
            out.points.append(float3(v[i].px, v[i].py, v[i].pz))
            out.normals.append(float3(v[i].nx, v[i].ny, v[i].nz))
            out.joints.append(j)
            out.weights.append(w)
        }
        let ni = o.indexBuffer.length / 4
        let idx = o.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: ni)
        var t = 0
        while t + 2 < ni {
            let a = place[Int(idx[t])], b = place[Int(idx[t + 1])], c = place[Int(idx[t + 2])]
            if a >= 0 && b >= 0 && c >= 0 { out.triangles += [UInt32(a), UInt32(b), UInt32(c)] }
            t += 3
        }
        return out
    }

    /// How far a wrist bends from straight, in degrees.
    static func bend(_ rig: HumanRig, left: Bool, _ g: [float4x4]) -> Float {
        let hand = left ? rig.lHand : rig.rHand, fore = left ? rig.lFore : rig.rFore
        let rest = normalize(rig.bindGlobal[hand].translation - rig.bindGlobal[fore].translation)
        let straight = (simd_quatf(g[hand]) * simd_quatf(rig.bindGlobal[hand]).inverse).act(rest)
        return acos(simd_clamp(dot(straight, normalize(g[hand].translation - g[fore].translation)), -1, 1)) * 180 / .pi
    }

    struct Grip {
        var wrist: Float = 0
        /// The palm's and each finger's nearest skin to the gun (or, for a pistol's support hand, to the other hand too), metres.
        /// Negative: that far inside it.
        var palm: Float = 9
        var fingers: [Float] = [9, 9, 9, 9, 9]
        /// How far each finger is closed, its three knuckles together, degrees.
        var curl: [Float] = [0, 0, 0, 0]
    }

    /// `gun` takes the gun's own space to the rig's; `near` is the gun's triangles by the hand.
    static func grip(_ rig: HumanRig, _ skin: Skin, left: Bool, globals g: [float4x4], gun: float4x4, triangles tris: [float3], alsoOtherHand: Bool) -> Grip {
        let side = left ? "Left" : "Right"
        let names = ["Index", "Middle", "Ring", "Pinky", "Thumb"]
        var out = Grip()
        out.wrist = bend(rig, left: left, g)
        let hand = left ? rig.lHand : rig.rHand
        let back = gun.inverse
        let palette = (0..<rig.jointCount).map { back * g[$0] * rig.invBind[$0] }
        let middle = left ? rig.lMiddle : rig.rMiddle, index = left ? rig.lIndex : rig.rIndex, pinky = left ? rig.lPinky : rig.rPinky
        let b = rig.bindGlobal
        let along = normalize(b[middle].translation - b[hand].translation)
        let across = normalize(cross(along, b[index].translation - b[pinky].translation))
        let palmOut = left ? across : -across
        var group = [Int](repeating: -1, count: rig.jointCount)
        group[hand] = 5
        for (f, n) in names.enumerated() { for k in 1...3 { if let j = rig.names.firstIndex(of: "\(side)Hand\(n)\(k)") { group[j] = f } } }
        // The other hand's skin, which a pistol's support hand lies on.
        var solid = tris
        if alsoOtherHand {
            let other = rig.names.map { $0.hasPrefix(left ? "RightHand" : "LeftHand") }
            func at(_ i: Int) -> float3 {
                var p = float3.zero
                for k in 0..<4 where skin.weights[i][k] > 0 { p += palette[Int(skin.joints[i][k])].transformPoint(skin.points[i]) * skin.weights[i][k] }
                return p
            }
            var t = 0
            while t + 2 < skin.triangles.count {
                let i = Int(skin.triangles[t])
                if other[Int(skin.joints[i].x)] { solid += [at(i), at(Int(skin.triangles[t + 1])), at(Int(skin.triangles[t + 2]))] }
                t += 3
            }
        }
        let wristAt = palette[hand].transformPoint(b[hand].translation)
        var near: [float3] = []
        var t = 0
        while t + 2 < solid.count {
            if length(solid[t] - wristAt) < 0.26 { near += [solid[t], solid[t + 1], solid[t + 2]] }
            t += 3
        }
        for i in skin.points.indices {
            var most = 0
            for k in 1..<4 where skin.weights[i][k] > skin.weights[i][most] { most = k }
            let f = group[Int(skin.joints[i][most])]
            guard f >= 0 else { continue }
            // The palm's own side of the hand only, clear of the wrist.
            if f == 5 && (dot(skin.normals[i], palmOut) < 0.4 || dot(skin.points[i] - b[hand].translation, along) < 0.03) { continue }
            var p = float3.zero
            for k in 0..<4 where skin.weights[i][k] > 0 { p += palette[Int(skin.joints[i][k])].transformPoint(skin.points[i]) * skin.weights[i][k] }
            let limit = f == 5 ? out.palm : out.fingers[f]
            // (Under the skin by more than half a millimetre: it matters which side.)
            var d = distance(p, near, under: Swift.max(limit, 0.03))
            if d < 0.03, d > 0.0005, inside(p, near) { d = -d }
            if f == 5 { out.palm = Swift.min(out.palm, d) } else { out.fingers[f] = Swift.min(out.fingers[f], d) }
        }
        for f in 0..<4 {
            let js = (1...3).map { rig.names.firstIndex(of: "\(side)Hand\(names[f])\($0)")! }
            var parent = hand
            for j in js {
                let rest = simd_quatf(b[parent]).inverse * simd_quatf(b[j]), now = simd_quatf(g[parent]).inverse * simd_quatf(g[j])
                let turn = simd_quatf(b[parent]) * (now * rest.inverse) * simd_quatf(b[parent]).inverse
                let axis = cross(along, palmOut)
                let by = 2 * atan2(dot(turn.imag, axis), turn.real)
                out.curl[f] += (by > .pi ? by - 2 * .pi : by < -.pi ? by + 2 * .pi : by) * 180 / .pi
                parent = j
            }
        }
        return out
    }

    /// The distance from a point to the nearest triangle, if that is under `under`.
    static func distance(_ p: float3, _ t: [float3], under: Float) -> Float {
        var best = under * under
        var i = 0
        while i + 2 < t.count {
            let a = t[i], b = t[i + 1], c = t[i + 2]
            i += 3
            let lo = simd_min(a, simd_min(b, c)), hi = simd_max(a, simd_max(b, c))
            if length_squared(p - simd_clamp(p, lo, hi)) >= best { continue }
            best = Swift.min(best, length_squared(p - closest(p, a, b, c)))
        }
        return best.squareRoot()
    }

    /// The nearest point of triangle abc to p (Ericson, Real-Time Collision Detection 5.1.5).
    static func closest(_ p: float3, _ a: float3, _ b: float3, _ c: float3) -> float3 {
        let ab = b - a, ac = c - a, ap = p - a
        let d1 = dot(ab, ap), d2 = dot(ac, ap)
        if d1 <= 0 && d2 <= 0 { return a }
        let bp = p - b, d3 = dot(ab, bp), d4 = dot(ac, bp)
        if d3 >= 0 && d4 <= d3 { return b }
        let vc = d1 * d4 - d3 * d2
        if vc <= 0 && d1 >= 0 && d3 <= 0 { return a + ab * (d1 / (d1 - d3)) }
        let cp = p - c, d5 = dot(ab, cp), d6 = dot(ac, cp)
        if d6 >= 0 && d5 <= d6 { return c }
        let vb = d5 * d2 - d1 * d6
        if vb <= 0 && d2 >= 0 && d6 <= 0 { return a + ac * (d2 / (d2 - d6)) }
        let va = d3 * d6 - d5 * d4
        if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 { return b + (c - b) * ((d4 - d3) / ((d4 - d3) + (d5 - d6))) }
        let denom = 1 / (va + vb + vc)
        return a + ab * (vb * denom) + ac * (vc * denom)
    }

    /// Whether a point is inside the triangles, by the solid angle they take up seen from it.
    static func inside(_ p: float3, _ t: [float3]) -> Bool {
        var w: Float = 0, i = 0
        while i + 2 < t.count {
            let a = t[i] - p, b = t[i + 1] - p, c = t[i + 2] - p
            let la = length(a), lb = length(b), lc = length(c)
            w += 2 * atan2(dot(a, cross(b, c)), la * lb * lc + dot(a, b) * lc + dot(b, c) * la + dot(c, a) * lb)
            i += 3
        }
        return abs(w) > 2 * .pi
    }

    static func line(_ name: String, _ r: Grip, _ l: Grip) -> String {
        func mm(_ v: Float) -> String { String(format: "%.0f", v * 1000) }
        func one(_ g: Grip) -> String {
            "wrist \(Int(g.wrist.rounded()))°, palm \(mm(g.palm)) mm off, fingers \(g.fingers.map(mm).joined(separator: "/")) mm, closed \(g.curl.map { String(Int($0.rounded())) }.joined(separator: "/"))°"
        }
        return "\(name): RIGHT \(one(r)); LEFT \(one(l))"
    }

    static let guns: [(String, WeaponKind)] = [("pistol", .pistol), ("deagle", .heavyPistol), ("howdah", .pistolShotgun), ("ak", .rifle), ("m4", .carbine), ("mp5", .smg),
                                               ("m249", .machineGun), ("fal", .fal), ("marksman", .marksman), ("fifty", .fifty), ("pump", .pumpShotgun),
                                               ("auto12", .autoShotgun), ("rocket", .rocketLauncher), ("frag", .frag)]

    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let arguments = CommandLine.arguments
        func value(_ flag: String) -> String? { arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil } }
        func list(_ flag: String) -> [String]? { value(flag)?.split(separator: ",").map(String.init) }
        let rig = renderer.rig
        let map = GameMap(id: .proving)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        if let d = value("--dump") { dump(to: d, renderer: renderer, presenter: presenter); return }
        let frame = RenderFrame()
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        game.startMatch()
        game.phase = .live
        game.playerAutopilot = false
        for s in game.soldiers { s.brain = nil; s.pos = float3(0, -60, 0) }
        let spot = float3(0, game.world.groundHeight(at: float3(0, 20, 62)), 62)
        game.player.pos = spot + float3(0, 0, 14)
        presenter.buildFrame(frame, dt: 1e-5)
        let wantGuns = list("--guns"), wantPoses = list("--poses"), who = list("--as") ?? ["hale"]
        let poses = ["ready", "aimed", "low", "kneel", "walk", "jog", "sprint", "card0", "card1", "card2"]
        let views: [(String, float3)] = [("right", float3(0.02, 0.06, 0.62)), ("left", float3(0.05, 0.03, -0.62)), ("front", float3(0.55, 0.1, -0.28)), ("behind", float3(-0.45, 0.3, 0.32)),
                                       ("whole", float3(0.5, 0.2, 1.5)), ("above", float3(-0.35, 1.3, 0.55))]
        for id in who {
            guard let index = CharacterRoster.all.firstIndex(where: { $0.id == id }), let outfit = rig.outfit(id: id, distance: nil) else { print("no \(id)"); continue }
            let hands = skin(outfit, rig)
            for (name, kind) in guns where wantGuns?.contains(name) ?? true {
                let w = WeaponDef.def(kind), tris = Presenter.weaponTriangles(w, models: renderer.models)
                for pose in poses where wantPoses?.contains(pose) ?? true {
                    let s: Soldier
                    if pose.hasPrefix("card") {
                        // As the cards, the line-up and the lobby stand them: easy, in one of four ways (`Presenter.eases`).
                        s = Soldier(id: Presenter.lineUpIDBase + Int(pose.suffix(1))!, name: "", team: .attackers, isPlayer: false)
                    } else {
                        s = Soldier(id: 900, name: "", team: .attackers, isPlayer: false)
                    }
                    if kind == .frag {
                        s.give(.pistol)
                        s.grenades = 1
                        s.grenadeInHand = 1
                    } else {
                        s.give(kind)
                        s.slot = Soldier.slot(for: kind)
                    }
                    s.drawT = 0
                    s.pos = spot
                    s.yaw = .pi
                    let ahead: Float = pose == "walk" ? 1.5 : pose == "jog" ? 4.6 : pose == "sprint" ? 7.2 : 0
                    s.vel = viewForward(yaw: s.yaw, pitch: 0) * ahead
                    var worst = (Float(0), Float(0))
                    for i in 0..<150 {
                        if pose == "ready" || pose == "kneel" { s.anim.body.calm = 0 }
                        if pose == "kneel" { s.crouch = 1 }
                        if pose == "aimed" { s.scoped = true; s.adsT = 1 }
                        presenter.updatePose(s, dt: 1 / 60)
                        if i > 60 { worst = (Swift.max(worst.0, bend(rig, left: false, s.anim.globals)), Swift.max(worst.1, bend(rig, left: true, s.anim.globals))) }
                    }
                    guard let gun = s.anim.body.gun else { continue }
                    let g = s.anim.globals
                    let r = grip(rig, hands, left: false, globals: g, gun: gun, triangles: tris, alsoOtherHand: false)
                    let l = grip(rig, hands, left: true, globals: g, gun: gun, triangles: tris, alsoOtherHand: w.isHandgun)
                    print(line("\(id) \(name) \(pose)", r, l) + (ahead > 0 ? String(format: "; at most %.0f° right, %.0f° left through the stride", worst.0, worst.1) : ""))
                    if arguments.contains("--arms") {
                        // Where each arm comes from, in the gun's space: what a wrist has to work with.
                        let back = gun.inverse
                        for left in [false, true] {
                            let (up, low, end) = left ? (rig.lArm, rig.lFore, rig.lHand) : (rig.rArm, rig.rFore, rig.rHand)
                            let line = (simd_quatf(back * g[end]) * simd_quatf(rig.bindGlobal[end]).inverse).act(normalize(rig.bindGlobal[end].translation - rig.bindGlobal[low].translation))
                            let at = [up, low, end].map { back.transformPoint(g[$0].translation) } + [line, back.transformDir(float3(0, 1, 0))]
                            print("  \(left ? "left" : "right") shoulder, elbow, wrist, straight, up: " + at.map { String(format: "(%.3f %.3f %.3f)", $0.x, $0.y, $0.z) }.joined(separator: " "))
                        }
                    }
                    if !arguments.contains("--print") {
                        let root = presenter.rootMatrix(s), baked = float4(0.05, 0.05, 0.05, 1)
                        let middle = w.isHandgun || pose == "sprint" ? gun.transformPoint(float3(0.02, -0.01, 0)) : gun.transformPoint(float3(w.support.x * 0.45, w.support.y * 0.4, 0))
                        for (view, from) in views {
                            presenter.buildFrame(frame, dt: 1e-6)
                            frame.vmItems.removeAll(); frame.vmSkins.removeAll()
                            frame.skins.append(SkinItem(matrix: root, palette: s.anim.palette, outfit: outfit, baked: baked, dualQuaternion: true))
                            frame.items.append(DrawItem(model: presenter.weaponModels[kind.rawValue], matrix: root * gun * w.align, baked: baked))
                            let at = root.transformPoint(middle), eye = root.transformPoint(middle + from * (w.isHandgun || length(from) > 1 ? 1 : 1.35))
                            let to = normalize(at - eye)
                            frame.eye = eye
                            frame.yaw = atan2(-to.x, -to.z)
                            frame.pitch = asin(to.y)
                            frame.roll = 0
                            frame.fovY = 0.62
                            renderer.ui.begin(size: float2(1600, 900))
                            if let cb = renderer.render(frame: frame, width: 900, height: 800) {
                                cb.commit()
                                cb.waitUntilCompleted()
                                renderer.savePNG(to: "\(directory)/\(id)_\(name)_\(pose)_\(view).png")
                            }
                        }
                    }
                }
            }
        }
    }

    /// Everything the fitting needs: the skeleton, each gun in its own space, everyone's hands, and the holds as they are.
    static func dump(to directory: String, renderer: Renderer, presenter: Presenter) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let rig = renderer.rig
        func write<T>(_ name: String, _ v: [T]) { try? v.withUnsafeBytes { Data($0) }.write(to: URL(fileURLWithPath: "\(directory)/\(name)")) }
        func rows(_ m: float4x4) -> [Float] { (0..<4).flatMap { r in (0..<4).map { m[$0][r] } } }
        func flat(_ v: [float3]) -> [Float] { v.flatMap { [$0.x, $0.y, $0.z] } }
        var info: [String: Any] = ["names": rig.names, "parents": rig.parents, "bind": rig.bindGlobal.map(rows)]
        var guns: [String: Any] = [:]
        for w in WeaponDef.all where w.kind != .grenadeLauncher {
            let key = "\(w.kind)"
            write("gun_\(key).f32", flat(Presenter.weaponTriangles(w, models: renderer.models)))
            var pose = rig.restPose, g = rig.bindGlobal
            let gun = float4x4(translation: float3(0.40 - w.support.x, 1.30 - w.support.y, w.isHandgun ? 0.02 : 0.03))
            presenter.holdWeapon(w, gun: gun, leftPole: float3(-0.3, -1, -0.8), rightPole: float3(-0.3, -1, 0.8), pose: &pose, globals: &g)
            guns[key] = ["support": [w.support.x, w.support.y, w.support.z], "muzzle": [w.muzzle.x, w.muzzle.y, w.muzzle.z], "handgun": w.isHandgun,
                         "globals": g.map { rows(gun.inverse * $0) }] as [String: Any]
        }
        info["guns"] = guns
        for c in CharacterRoster.all {
            for (tag, o) in [("fp", rig.arms(id: c.id)), ("body", rig.outfit(id: c.id, distance: nil))] {
                guard let o else { continue }
                let s = skin(o, rig)
                write("\(tag)_\(c.id).pos", flat(s.points))
                write("\(tag)_\(c.id).nrm", flat(s.normals))
                write("\(tag)_\(c.id).jnt", s.joints.flatMap { [$0.x, $0.y, $0.z, $0.w] })
                write("\(tag)_\(c.id).wgt", s.weights.flatMap { [$0.x, $0.y, $0.z, $0.w] })
                write("\(tag)_\(c.id).idx", s.triangles)
            }
        }
        info["characters"] = CharacterRoster.all.map(\.id)
        if let d = try? JSONSerialization.data(withJSONObject: info) { try? d.write(to: URL(fileURLWithPath: "\(directory)/info.json")) }
        print("dumped to \(directory)")
    }
}
