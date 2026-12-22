import Foundation
import simd

/// `--edge-shots <dir> [--places <file>]`: pictures of where the game's edges and the drawn ones part ways, rendered with
/// no window, the collision drawn over the scene:
/// - red: what people bump into at a tree (its trunk's collision); orange: a building's trim and fittings; yellow: other
///   collision. Bold where it stands in front of what is drawn (air that stops people), faint where it is behind or
///   inside it;
/// - green: the drawn trunk's outline at knee and head height (`TreeTrunks`);
/// - cyan: the path of a soldier sprinting there, and blue their body where they ended up.
///
/// The places are found by the probes of `--edge-test` and written to `places.txt` in the folder; `--places` reads such a
/// file instead, so pictures taken before and after a change show the same places and the same runs.
enum EdgeShots {
    struct Place {
        var name: String
        var start: float3
        var yaw: Float
        var seconds: Float
        var eye: float3
        var look: float3
        /// The tree shown, an index into the city's trees, or -1.
        var tree: Int
        var label: String

        var line: String {
            String(format: "%@|%.3f %.3f %.3f|%.4f|%.2f|%.3f %.3f %.3f|%.3f %.3f %.3f|%d|", name, start.x, start.y, start.z, yaw, seconds,
                   eye.x, eye.y, eye.z, look.x, look.y, look.z, tree) + label
        }

        init(name: String, start: float3, yaw: Float, seconds: Float, eye: float3, look: float3, tree: Int, label: String) {
            self.name = name
            self.start = start
            self.yaw = yaw
            self.seconds = seconds
            self.eye = eye
            self.look = look
            self.tree = tree
            self.label = label
        }

        init?(line: String) {
            let f = line.components(separatedBy: "|")
            guard f.count >= 8 else { return nil }
            func v(_ s: String) -> float3? {
                let n = s.split(separator: " ").compactMap { Float($0) }
                return n.count == 3 ? float3(n[0], n[1], n[2]) : nil
            }
            guard let s = v(f[1]), let y = Float(f[2]), let t = Float(f[3]), let e = v(f[4]), let l = v(f[5]), let tree = Int(f[6]) else { return nil }
            self.init(name: f[0], start: s, yaw: y, seconds: t, eye: e, look: l, tree: tree, label: f[7...].joined(separator: "|"))
        }
    }

    static func run(directory: String) {
        guard let (renderer, map) = FrameBench.setUp(), let city = map.city else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        EdgeTest.waitForShots(map)
        let game = Game(map: map)
        EdgeTest.quiet(game)
        var places: [Place] = []
        if let file = RoyaleSim.arg("--places"), let text = try? String(contentsOfFile: file, encoding: .utf8) {
            places = text.split(separator: "\n").compactMap { Place(line: String($0)) }
            print("\(places.count) places from \(file)")
        } else {
            places = find(game, city)
            let text = places.map(\.line).joined(separator: "\n") + "\n"
            try? text.write(toFile: directory + "/places.txt", atomically: true, encoding: .utf8)
            print("\(places.count) places found, written to \(directory)/places.txt")
        }
        let rig = MoveTest.Rig(game: game, dt: 1 / 60)
        let frame = RenderFrame()
        frame.time = 3
        for p in places {
            // The run, again.
            rig.place(p.start + float3(0, 0.3, 0), yaw: p.yaw)
            var path: [float3] = [rig.s.pos]
            rig.run(p.seconds, until: {
                path.append(rig.s.pos)
                return false
            }) { _ in MoveTest.command(yaw: p.yaw, forward: 1, sprint: true) }
            let body = rig.s.box
            let (yaw, pitch) = FrameBench.look(from: p.eye, at: p.look)
            frame.eye = p.eye
            frame.yaw = yaw
            frame.pitch = pitch
            FrameBench.settle(renderer, frame, width: 1600, height: 900)
            renderer.ui.begin(size: float2(1600, 900))
            let view = View(eye: p.eye, yaw: yaw, pitch: pitch, fovY: frame.fovY, world: map.world, tree: p.tree >= 0 && p.tree < city.trees.count ? city.trees[p.tree] : nil)
            overlay(view, renderer.ui, map.world, city: city, place: p, path: path, body: body)
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(p.name).png")
                print("saved \(directory)/\(p.name).png: \(p.label)")
            }
        }
    }

    // MARK: finding places

    static func find(_ game: Game, _ city: CityModel) -> [Place] {
        let world = game.world
        var out: [Place] = []
        // A tree of each kind (and each drawn model of the cypress, which differ most), on level ground, from where its
        // trunk can be seen whole.
        var shown = Set<String>()
        var count = 0
        // Level ground first; a kind that only grows on banks (the cypress, by the water) on whatever it stands on.
        let trees = EdgeTest.sampleTrees(city, perSpecies: 200)
        for (pass, ti) in (trees.map { (0, $0) } + trees.map { (1, $0) }) {
            let t = city.trees[ti]
            guard let kind = TreeSpecies(rawValue: t.kind), let model = TreeTrunks.model(t) else { continue }
            let key = kind == .cypress ? model : kind.name
            guard !shown.contains(key) else { continue }
            let outlines = TreeTrunks.footprint(t, ground: { city.heightAt($0, $1) }).map(\.outline)
            guard !outlines.isEmpty else { continue }
            let c = float2(t.position.x, t.position.z)
            var reach: Float = 0
            for o in outlines { for q in o { reach = Swift.max(reach, length(q - c)) } }
            let level = (0..<8).allSatisfy { k -> Bool in
                let a = Float(k) * .pi / 4
                let q = t.position + float3(cos(a), 0, sin(a)) * (reach + 1.5)
                return abs(world.groundHeight(at: q + float3(0, 1, 0)) - t.position.y) < 0.2
            }
            guard level || pass == 1 else { continue }
            for k in 0..<8 {
                let a = Float(k) * .pi / 4 + 0.3
                let toward = float3(cos(a), 0, sin(a)), side = float3(-toward.z, 0, toward.x)
                let eye = t.position + toward * (reach + 3.2) + float3(0, 1.5, 0)
                let groundHere = world.groundHeight(at: eye + float3(0, 0.5, 0))
                guard abs(groundHere - t.position.y) < (pass == 0 ? 0.6 : 1.2),
                      !world.overlaps(AABB(min: eye - float3(0.4, 1.3, 0.4), max: eye + float3(0.4, 0.3, 0.4))) else { continue }
                let target = t.position + float3(0, 1.0, 0)
                let d = target - eye
                guard let h = world.shotCast(origin: eye, dir: normalize(d), maxT: length(d) + 1), h.t > length(d) - reach - 0.6 else { continue }
                // A soldier runs at it across the view, from the left.
                let start = t.position - side * (reach + 2.4)
                let runYaw = atan2(-side.x, -side.z)
                let name = String(format: "%02d_tree_%@", out.count + 1, (model as NSString).lastPathComponent.replacingOccurrences(of: "_lod0.gltf", with: ""))
                let label = "\(kind.name), \((model as NSString).lastPathComponent), scale \(String(format: "%.2f", t.scale))"
                out.append(Place(name: name + "_a", start: start, yaw: runYaw, seconds: 1.3, eye: eye, look: target, tree: ti, label: label))
                let above = t.position + toward * (reach + 1.6) + float3(0, 2.6, 0)
                out.append(Place(name: name + "_b", start: start, yaw: runYaw, seconds: 1.3, eye: above, look: t.position + float3(0, 0.3, 0), tree: ti,
                                 label: label + ", from above"))
                shown.insert(key)
                count += 1
                break
            }
        }
        // Dead stops sliding along walls, one of each kind of thing that stopped them.
        let w = EdgeTest.walls(game, faces: 300)
        var kinds = Set<String>()
        for s in w.snags where out.count < count * 2 + 6 {
            let kind = s.what.components(separatedBy: " ").prefix(2).joined(separator: " ") + String(format: " %.1f %.1f", s.proud, s.top)
            guard !kinds.contains(kind) else { continue }
            kinds.insert(kind)
            let eye = s.at + s.out * 2.8 - s.along * 1.4 + float3(0, 1.6, 0)
            out.append(Place(name: String(format: "%02d_wall", out.count + 1), start: s.at - s.along * 2.2 + s.out * 0.2, yaw: s.yaw, seconds: 1.2,
                             eye: eye, look: s.at + s.along * 0.4 + float3(0, 0.8, 0), tree: -1,
                             label: "sliding along a wall, stopped by " + s.what + String(format: ", standing out %.2f m", s.proud)))
        }
        // Clipping a building's corner.
        let c = EdgeTest.corners(game, buildings: 120)
        for s in c.stops.prefix(3) {
            let eye = s.at + s.out * 2.6 - s.along * 2.2 + float3(0, 1.8, 0)
            out.append(Place(name: String(format: "%02d_corner", out.count + 1), start: s.at - s.along * 2.4, yaw: s.yaw, seconds: 1.1,
                             eye: eye, look: s.at + s.along * 0.6 + float3(0, 0.6, 0), tree: -1, label: "running past a corner, clipping it: stopped by " + s.what))
        }
        return out
    }

    // MARK: drawing

    /// The camera, and what is drawn in front of it.
    struct View {
        let eye: float3
        let viewProj: float4x4
        let world: World
        /// The shown tree's wood, in the world: what is drawn of it.
        let wood: [ShapeReader.Tri]

        init(eye: float3, yaw: Float, pitch: Float, fovY: Float, world: World, tree: CityTree?) {
            self.eye = eye
            self.world = world
            let forward = viewForward(yaw: yaw, pitch: pitch)
            let view = float4x4.lookAt(eye: eye, target: eye + forward, up: float3(0, 1, 0))
            viewProj = float4x4.perspective(fovY: fovY, aspect: 1600 / 900, near: 0.05) * view
            var w: [ShapeReader.Tri] = []
            if let t = tree, let mesh = TreeTrunks.mesh(t) {
                let m = CityModel.treeMatrix(t)
                for tr in mesh.triangles { w.append((m.transformPoint(tr.0), m.transformPoint(tr.1), m.transformPoint(tr.2))) }
            }
            wood = w
        }

        func screen(_ p: float3) -> float2? {
            let c = viewProj * float4(p.x, p.y, p.z, 1)
            guard c.w > 0.06 else { return nil }
            return float2((c.x / c.w + 1) * 0.5 * 1600, (1 - c.y / c.w) * 0.5 * 900)
        }

        /// Whether a point is in front of what is drawn, seen from the eye.
        func visible(_ p: float3) -> Bool {
            let d = p - eye
            let l = length(d)
            guard l > 0.05 else { return true }
            let dir = d / l
            var nearest = world.shotCast(origin: eye, dir: dir, maxT: l)?.t ?? l
            for tr in wood {
                if let t = EdgeTest.hit(eye, dir, tr.0, tr.1, tr.2), t < nearest { nearest = t }
            }
            return nearest >= l - 0.05
        }

        /// A line in the world: bold where it is in front of what is drawn, faint where it is behind.
        func line(_ ui: UIBatch, _ a: float3, _ b: float3, _ color: float4, width: Float = 2.5) {
            let n = Swift.max(2, Swift.min(48, Int(length(b - a) / 0.04)))
            var last: (float2, Bool)?
            for k in 0...n {
                let p = a + (b - a) * (Float(k) / Float(n))
                guard let s = screen(p) else {
                    last = nil
                    continue
                }
                let seen = visible(p)
                if let prev = last {
                    if seen && prev.1 {
                        ui.line(prev.0, s, width, color)
                    } else {
                        ui.line(prev.0, s, 1, float4(color.x, color.y, color.z, color.w * 0.35))
                    }
                }
                last = (s, seen)
            }
        }

        func box(_ ui: UIBatch, _ b: AABB, _ color: float4, width: Float = 2.5) {
            let c = (0..<8).map { k in float3(k & 1 == 0 ? b.min.x : b.max.x, k & 2 == 0 ? b.min.y : b.max.y, k & 4 == 0 ? b.min.z : b.max.z) }
            for (i, j) in [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)] {
                line(ui, c[i], c[j], color, width: width)
            }
        }
    }

    static func overlay(_ v: View, _ ui: UIBatch, _ world: World, city: CityModel, place p: Place, path: [float3], body: AABB) {
        let red = float4(1, 0.15, 0.1, 1), orange = float4(1, 0.55, 0.1, 1), yellow = float4(1, 0.9, 0.2, 0.9)
        let green = float4(0.2, 1, 0.3, 1), cyan = float4(0.2, 0.9, 1, 1), blue = float4(0.3, 0.45, 1, 1)
        // The collision round where the run ended (and round the tree), from the ground to above a head.
        var focus = body.center
        var ground = body.min.y
        if p.tree >= 0 && p.tree < city.trees.count {
            focus = city.trees[p.tree].position
            ground = focus.y
        }
        let r: Float = 2.6
        let region = AABB(min: float3(focus.x - r, ground + 0.03, focus.z - r), max: float3(focus.x + r, ground + 2.6, focus.z + r))
        var seen = Set<Int>()
        var drawn = 0
        world.eachSolidIndex(x0: region.min.x, x1: region.max.x, z0: region.min.z, z1: region.max.z) { i in
            guard !seen.contains(i), drawn < 160 else { return }
            seen.insert(i)
            let b = world.solids[i]
            guard b.overlaps(region) else { return }
            let size = b.max - b.min
            // Not the ground, nor a building's whole wall seen edge on from a metre away.
            guard size.x < 14 || size.z < 14, b.max.y > ground + 0.05 else { return }
            let tag = world.solidTags[i]
            var color = yellow
            if tag == SolidTag.tree { color = red } else if tag == SolidTag.facade { color = orange }
            v.box(ui, b, color, width: tag == SolidTag.tree ? 3 : 2)
            drawn += 1
        }
        if p.tree >= 0 && p.tree < city.trees.count {
            let t = city.trees[p.tree]
            for stem in TreeTrunks.footprint(t, ground: { city.heightAt($0, $1) }) {
                for h in [Float(0.3), 1.6] {
                    for k in stem.outline.indices {
                        let a = stem.outline[k], b = stem.outline[(k + 1) % stem.outline.count]
                        v.line(ui, float3(a.x, t.position.y + h, a.y), float3(b.x, t.position.y + h, b.y), green, width: 3)
                    }
                }
            }
        }
        for k in stride(from: 1, to: path.count, by: 3) {
            v.line(ui, path[k - 1] + float3(0, 0.05, 0), path[Swift.min(k + 2, path.count - 1)] + float3(0, 0.05, 0), cyan, width: 3)
        }
        v.box(ui, body, blue, width: 3)
        ui.rect(0, 0, 1600, 74, float4(0, 0, 0, 0.55))
        ui.text(p.label, 18, 10, size: 24, color: float4(1, 1, 1, 1))
        ui.text("red trunk collision, orange facade trim, yellow other collision (bold: in front of what is drawn); green drawn trunk at 0.3 and 1.6 m; cyan run, blue body",
                18, 44, size: 16, color: float4(0.85, 0.85, 0.85, 1))
    }
}
