import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// `--pixel-report <dir>`: what is drawn against what is hit, pixel by pixel. From standing spots all over each map it
/// renders the view (the world only: no people, no gun in hand), reads back how far away each pixel's surface is, and
/// sends a ray through every second pixel the way a bullet goes (`World.shotCast`, what bullets meet) and the way a body
/// meets things (`World.raycast`, the collision walked into). Where they disagree by more than a little:
/// - a bullet wall: a bullet stops short of anything drawn (red);
/// - a shot through: a bullet passes something drawn (cyan; leaves, glass, water and cloth are shot through on purpose);
/// - a body wall: within 6 m and at body height, the collision stands short of anything drawn: an invisible wall to
///   walk into (orange);
/// - a walk through: within 6 m and at body height, something drawn has no collision (blue).
/// Each map gets a line of how much of each there is among the pixels near enough to matter, the views with the most
/// marked, and the worst spots, each with what is drawn there.
///
/// Options: `--map <id>` for one map, `--pixel-views <n>` standing spots a map (12, four ways from each), `--pixel-leaves`
/// to draw the trees, bushes and grass too (left out by default: they are shot and walked through on purpose).
enum PixelReport {
    static let width = 640, height = 360
    static let fov: Float = 74 * .pi / 180
    /// How far apart two distances may be and still agree: a little, more with distance (the depth buffer's precision,
    /// a mesh's level of detail far off).
    static func slack(_ d: Float) -> Float { 0.12 + 0.012 * d }
    /// What counts: surfaces nearer than this, and for a body, nearer than `bodyReach` and at body height.
    static let reach: Float = 40
    static let bodyReach: Float = 6

    enum Kind: Int, CaseIterable {
        case bulletWall, shotThrough, bodyWall, walkThrough
        var name: String { ["bullet wall", "shot through", "body wall", "walk through"][rawValue] }
        var color: (UInt8, UInt8, UInt8) { [(255, 40, 40), (40, 230, 255), (255, 150, 20), (60, 90, 255)][rawValue] }
    }

    struct View {
        var name: String
        var eye: float3
        var yaw: Float
        var counts: [Int]
        var considered: Int
        var path: String
    }

    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let args = CommandLine.arguments
        var ids = MapID.allCases
        if let i = args.firstIndex(of: "--map"), i + 1 < args.count, let id = MapID(rawValue: args[i + 1]) { ids = [id] }
        var spotsWanted = 12
        if let i = args.firstIndex(of: "--pixel-views"), i + 1 < args.count, let n = Int(args[i + 1]) { spotsWanted = n }
        for id in ids {
            let map = GameMap(id: id)
            let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
            let game = Game(map: map)
            let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
            presenter.showMenuCamera = false
            // Leaves and grass are shot through and walked through on purpose: left out, unless asked for.
            renderer.worldStream?.hideVegetation = !args.contains("--pixel-leaves")
            let frame = RenderFrame()
            // Nobody about: only the world is drawn.
            for s in game.soldiers {
                s.alive = false
                s.pos = float3(0, -500, 0)
            }
            if map.city != nil { while map.world.shots == nil { usleep(20_000) } }
            let spots = standingSpots(map, game: game, count: spotsWanted)
            // With the trees left out of the picture their trunks still stand: marks where one is are left out too.
            var treeCells = Set<SIMD2<Int32>>()
            if renderer.worldStream?.hideVegetation == true, let city = map.city {
                for t in city.trees { treeCells.insert(SIMD2(Int32((t.position.x / 2).rounded(.down)), Int32((t.position.z / 2).rounded(.down)))) }
            }
            print("\(id.rawValue): \(spots.count) standing spots")
            var views: [View] = []
            var totals = [Int](repeating: 0, count: Kind.allCases.count)
            var considered = 0
            var cells: [SIMD3<Int32>: (count: [Int], at: float3)] = [:]
            for (k, spot) in spots.enumerated() {
                for turn in 0..<4 {
                    let yaw = Float(turn) * .pi / 2 + Float(k) * 0.37
                    let eye = spot + float3(0, Body.standEye, 0)
                    // Settle what streams in (the city's facades and props) before looking.
                    for _ in 0..<(map.city != nil ? (turn == 0 ? 40 : 12) : 2) {
                        presenter.buildFrame(frame, dt: 1 / 60)
                        place(frame, eye: eye, yaw: yaw)
                        render(renderer, frame)
                    }
                    presenter.buildFrame(frame, dt: 1 / 60)
                    place(frame, eye: eye, yaw: yaw)
                    render(renderer, frame)
                    guard let depth = renderer.readDepth() else { continue }
                    let name = String(format: "%@_%02d_%d", id.rawValue, k, turn)
                    let png = "\(directory)/\(name).png"
                    renderer.savePNG(to: png)
                    let marks = compare(map: map, eye: eye, yaw: yaw, depth: depth, trees: treeCells)
                    var counts = [Int](repeating: 0, count: Kind.allCases.count)
                    for m in marks.marks {
                        counts[m.kind.rawValue] += 1
                        let key = SIMD3<Int32>(Int32((m.at.x).rounded(.down)), Int32((m.at.y).rounded(.down)), Int32((m.at.z).rounded(.down)))
                        var c = cells[key] ?? ([Int](repeating: 0, count: Kind.allCases.count), m.at)
                        c.count[m.kind.rawValue] += 1
                        cells[key] = c
                    }
                    for i in counts.indices { totals[i] += counts[i] }
                    considered += marks.considered
                    overlay(png, marks: marks.marks)
                    views.append(View(name: name, eye: eye, yaw: yaw, counts: counts, considered: marks.considered, path: png))
                }
            }
            let share = { (i: Int) in String(format: "%.2f%%", Float(totals[i]) / Float(Swift.max(considered, 1)) * 100) }
            print("\(id.rawValue): of \(considered) pixels near enough to matter: " + Kind.allCases.map { "\($0.name) \(share($0.rawValue))" }.joined(separator: ", "))
            // The worst views, kept; the rest of the pictures go.
            let ranked = views.sorted { a, b in
                let wa = a.counts[0] * 3 + a.counts[2] * 3 + a.counts[1] + a.counts[3], wb = b.counts[0] * 3 + b.counts[2] * 3 + b.counts[1] + b.counts[3]
                return wa > wb
            }
            for (n, v) in ranked.enumerated() {
                if n < 8 {
                    print("  view \(v.name): " + Kind.allCases.map { "\($0.name) \(v.counts[$0.rawValue])" }.joined(separator: ", ") + " of \(v.considered)")
                } else {
                    try? FileManager.default.removeItem(atPath: v.path)
                }
            }
            // The worst spots: metre cells with the most marks, named by what is drawn there.
            for kind in [Kind.bulletWall, .bodyWall, .walkThrough, .shotThrough] {
                let worst = cells.filter { $0.value.count[kind.rawValue] > 0 }.sorted { $0.value.count[kind.rawValue] > $1.value.count[kind.rawValue] }.prefix(8)
                guard !worst.isEmpty else { continue }
                print("  \(kind.name), worst spots:")
                for (_, c) in worst {
                    print(String(format: "    (%.0f, %.1f, %.0f) %d pixels: %@", c.at.x, c.at.y, c.at.z, c.count[kind.rawValue], nearestThing(map, c.at)))
                }
            }
        }
    }

    /// Standing spots spread over the map: open ground a body fits on, out of the water, from the play area (Austin:
    /// round its named places).
    static func standingSpots(_ map: GameMap, game: Game, count: Int) -> [float3] {
        var rng = SeededGenerator(seed: 4242)
        var centres: [float3] = []
        if let r = map.royale {
            centres = r.pois.map(\.center)
        } else {
            let a = map.playArea
            centres = [float3((a.min.x + a.max.x) * 0.5, 0, (a.min.z + a.max.z) * 0.5)]
        }
        let spread: Float = map.royale != nil ? 60 : Swift.max(map.playArea.max.x - map.playArea.min.x, map.playArea.max.z - map.playArea.min.z) * 0.45
        var out: [float3] = []
        var tries = 0
        while out.count < count && tries < count * 400 {
            tries += 1
            let c = centres[Int.random(in: 0..<centres.count, using: &rng)]
            let q = c + float3(Float.random(in: -spread...spread, using: &rng), 0, Float.random(in: -spread...spread, using: &rng))
            if map.royale == nil && (q.x < map.playArea.min.x || q.x > map.playArea.max.x || q.z < map.playArea.min.z || q.z > map.playArea.max.z) { continue }
            guard map.world.waterLevel(q.x, q.z) == nil else { continue }
            let y = map.world.groundHeight(at: q + float3(0, 60, 0), radius: 0.3)
            let p = float3(q.x, y, q.z)
            // On the ground, not up on a roof.
            if let t = map.world.terrain, y - t.height(q.x, q.z) > 1 { continue }
            guard !map.world.overlaps(AABB(min: p + float3(-0.35, 0.15, -0.35), max: p + float3(0.35, 1.9, 0.35))) else { continue }
            guard map.royale != nil || game.nav.isWalkable(p) else { continue }
            guard out.allSatisfy({ length($0 - p) > spread * 0.2 }) else { continue }
            out.append(p)
        }
        return out
    }

    static func place(_ f: RenderFrame, eye: float3, yaw: Float) {
        f.eye = eye
        f.yaw = yaw
        f.pitch = -0.06
        f.roll = 0
        f.fovY = fov
        f.vmItems.removeAll()
        f.vmSkins.removeAll()
        f.skins.removeAll()
        f.particles.removeAll()
    }

    static func render(_ renderer: Renderer, _ f: RenderFrame) {
        renderer.ui.begin(size: float2(Float(width), Float(height)))
        if let cb = renderer.render(frame: f, width: width, height: height) {
            cb.commit()
            cb.waitUntilCompleted()
        }
    }

    struct Mark {
        var x: Int, y: Int
        var kind: Kind
        var at: float3
    }

    /// Every second pixel's ray, against what is drawn, what bullets meet and what a body meets.
    static func compare(map: GameMap, eye: float3, yaw: Float, depth: (width: Int, height: Int, viewZ: [Float]),
                        trees: Set<SIMD2<Int32>> = []) -> (marks: [Mark], considered: Int) {
        /// Whether a tree stands within a couple of metres of `p` (its trunk, not drawn while the trees are left out).
        func byTree(_ p: float3) -> Bool {
            guard !trees.isEmpty else { return false }
            let cx = Int32((p.x / 2).rounded(.down)), cz = Int32((p.z / 2).rounded(.down))
            for dz in -1...1 { for dx in -1...1 where trees.contains(SIMD2(cx + Int32(dx), cz + Int32(dz))) { return true } }
            return false
        }
        let world = map.world
        let forward = viewForward(yaw: yaw, pitch: -0.06)
        let right = normalize(cross(forward, float3(0, 1, 0)))
        let up = cross(right, forward)
        let tanY = tan(fov * 0.5), aspect = Float(depth.width) / Float(depth.height)
        let rows = Array(stride(from: 1, to: depth.height, by: 2))
        var perRow = [[Mark]](repeating: [], count: rows.count)
        var consideredRow = [Int](repeating: 0, count: rows.count)
        DispatchQueue.concurrentPerform(iterations: rows.count) { r in
            let py = rows[r]
            var marks: [Mark] = []
            var considered = 0
            for px in stride(from: 1, to: depth.width, by: 2) {
                let nx = (Float(px) + 0.5) / Float(depth.width) * 2 - 1
                let ny = 1 - (Float(py) + 0.5) / Float(depth.height) * 2
                let v = forward + right * (nx * tanY * aspect) + up * (ny * tanY)
                let len = length(v)
                let dir = v / len
                let z = depth.viewZ[py * depth.width + px]
                let drawn: Float = z > 0 ? z * len : .greatestFiniteMagnitude
                guard drawn < reach || z == 0 else { continue }
                let shot = world.shotCast(origin: eye, dir: dir, maxT: reach)?.t ?? .greatestFiniteMagnitude
                let body = world.raycast(origin: eye, dir: dir, maxT: bodyReach + 1)?.t ?? .greatestFiniteMagnitude
                if drawn < reach || shot < reach { considered += 1 }
                let near = Swift.min(drawn, shot)
                if shot + slack(shot) < drawn && shot < reach {
                    if byTree(eye + dir * shot) { continue }
                    marks.append(Mark(x: px, y: py, kind: .bulletWall, at: eye + dir * shot))
                } else if drawn + slack(drawn) < shot && drawn < reach {
                    marks.append(Mark(x: px, y: py, kind: .shotThrough, at: eye + dir * drawn))
                }
                // A body: only close in, at the height of one standing on the ground there.
                let closest = Swift.min(drawn, body)
                guard closest < bodyReach else { _ = near; continue }
                let p = eye + dir * closest
                let ground = world.groundHeight(at: float3(p.x, p.y + 0.05, p.z), radius: 0)
                let above = p.y - ground
                guard above > 0.15 && above < 1.9 else { continue }
                if body + slack(body) < drawn {
                    if byTree(eye + dir * body) { continue }
                    marks.append(Mark(x: px, y: py, kind: .bodyWall, at: eye + dir * body))
                } else if drawn + slack(drawn) < body && drawn < bodyReach {
                    marks.append(Mark(x: px, y: py, kind: .walkThrough, at: eye + dir * drawn))
                }
            }
            perRow[r] = marks
            consideredRow[r] = considered
        }
        return (perRow.flatMap { $0 }, consideredRow.reduce(0, +))
    }

    /// The picture with every mark painted on it, a 2x2 block each, half see-through.
    static func overlay(_ path: String, marks: [Mark]) {
        guard !marks.isEmpty, let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return }
        let w = img.width, h = img.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        let sx = Float(w) / Float(width * 1), sy = Float(h) / Float(height * 1)
        for m in marks {
            let c = m.kind.color
            ctx.setFillColor(CGColor(srgbRed: CGFloat(c.0) / 255, green: CGFloat(c.1) / 255, blue: CGFloat(c.2) / 255, alpha: 0.7))
            // CoreGraphics counts rows from the bottom.
            ctx.fill(CGRect(x: CGFloat(Float(m.x - 1) * sx), y: CGFloat(Float(h) - Float(m.y + 1) * sy), width: CGFloat(2 * sx), height: CGFloat(2 * sy)))
        }
        guard let made = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, made, nil)
        CGImageDestinationFinalize(dest)
    }

    /// What is drawn at `p`, as near as the map says: the nearest prop's model, or a box, or (Austin) the city.
    static func nearestThing(_ map: GameMap, _ p: float3) -> String {
        if map.city != nil { return "city" }
        var best = "box"
        var bestD: Float = 1.5
        for prop in map.props {
            let d = length(float2(prop.position.x - p.x, prop.position.z - p.z))
            if d < bestD {
                bestD = d
                best = prop.name
            }
        }
        return best
    }
}
