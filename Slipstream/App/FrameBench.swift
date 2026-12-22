import Foundation
import Metal
import QuartzCore
import simd

/// Frame timing and pictures of the big map, all offscreen.
///
/// `--frame-bench`: flies a scripted camera over Austin at 1920x1080 and 2560x1440 (the dropship line at 420 m, a
/// skydive into downtown, runs through the streets with fast turns, a look round from a rooftop) and reports, per
/// segment, CPU and GPU frame times, how much is resident, draw calls and triangles.
/// `--austin-shots <dir>`: pictures from a dozen places in the city.
/// `--austin-check`: checks every loot spot can be stood at, and reports the layout.
enum FrameBench {
    struct Key {
        var t: Float
        var eye: float3
        var yaw: Float
        var pitch: Float
    }

    struct Segment {
        var name: String
        var frames: Int
        var camera: (Int) -> (float3, Float, Float)
    }

    static func setUp(map id: MapID = RoyaleSim.royaleMap) -> (Renderer, GameMap)? {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else {
            print("no Metal device")
            return nil
        }
        let t0 = CACurrentMediaTime()
        let map = GameMap(id: id)
        let t1 = CACurrentMediaTime()
        // The collision grid is built on first use: count it as part of loading.
        _ = map.world.raycast(origin: float3(0, 300, 0), dir: float3(0, -1, 0), maxT: 400)
        let t2 = CACurrentMediaTime()
        _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let t3 = CACurrentMediaTime()
        print(String(format: "load: map %.2fs, collision grid %.2fs (map + collision %.2fs); renderer setup %.2fs; %d solids",
                     t1 - t0, t2 - t1, t2 - t0, t3 - t2, map.world.solids.count))
        print("GPU: \(device.name)")
        // `--quality <step>`: drawn at that step of the graphics slider (`GraphicsQuality`), else the top.
        renderer.quality = .preset(GraphicsQuality.forced ?? GraphicsQuality.top)
        if renderer.quality.step < 3 { renderer.plain?.finish() }
        print("graphics step \(renderer.quality.step) of \(GraphicsQuality.top)")
        return (renderer, map)
    }

    static func look(from eye: float3, at target: float3) -> (Float, Float) {
        let d = normalize(target - eye)
        return (atan2(-d.x, -d.z), asin(d.y))
    }

    /// Frames until the stream has everything it wants from here (or a limit).
    static func settle(_ renderer: Renderer, _ frame: RenderFrame, width: Int, height: Int, maxFrames: Int = 600) {
        var calm = 0
        for _ in 0..<maxFrames {
            renderer.ui.begin(size: float2(Float(width), Float(height)))
            if let cb = renderer.render(frame: frame, width: width, height: height) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            if let ws = renderer.worldStream, ws.isSettled, ws.stats.fallbacks == 0 { calm += 1 } else { calm = 0 }
            if calm >= 3 { return }
            Thread.sleep(forTimeInterval: 0.002)
        }
    }

    // MARK: --frame-bench

    static func run() {
        guard let (renderer, map) = setUp(), let ws = renderer.worldStream else { return }
        let frame = RenderFrame()
        frame.time = 0
        let segments = segments(map)

        for (w, h) in [(1920, 1080), (2560, 1440)] {
            print("\n== \(w)x\(h) ==")
            // Start from the dropship's first view, settled, as a match would.
            let (e0, y0, p0) = segments[0].camera(0)
            frame.eye = e0
            frame.yaw = y0
            frame.pitch = p0
            settle(renderer, frame, width: w, height: h)
            print("segment          frames  CPU p50/p95/p99/max ms     GPU p50/p95/p99/max ms     frame p50/p95/p99/max ms   chunks  regions  draws(avg/max)  tris avg/max (k)  MB    fallback/frame  prepare max ms  waits")
            for seg in segments {
                let r = runSegment(renderer, ws, frame, seg, width: w, height: h)
                print(String(format: "%-16@ %6d  %@  %@  %@  %6d  %7d  %5d/%5d  %7d/%7d  %5.0f  %8.2f  %8.2f  %5d",
                             seg.name as NSString, seg.frames, pct(r.cpu), pct(r.gpu), pct(Array(r.interval.dropFirst())), r.chunks, r.regions, r.avgDraw,
                             r.maxDraw, r.avgTri / 1000, r.maxTri / 1000, Double(r.bytes) / 1048576, Double(r.fallbacks) / Double(seg.frames),
                             r.prepareMax, r.waits))
            }
            print(String(format: "chunks built %d, evicted %d", ws.stats.built, ws.stats.evicted))
        }
    }

    static func pct(_ v: [Double]) -> String {
        let s = v.sorted()
        guard !s.isEmpty else { return "  -  " }
        func at(_ p: Double) -> Double { s[Swift.min(s.count - 1, Int(Double(s.count) * p))] }
        return String(format: "%5.2f/%5.2f/%5.2f/%6.2f", at(0.5), at(0.95), at(0.99), s.last ?? 0)
    }

    struct SegmentResult {
        var cpu: [Double] = [], gpu: [Double] = [], interval: [Double] = []
        var chunks = 0, regions = 0, bytes = 0, fallbacks = 0, waits = 0, prepareMax = 0.0
        var avgDraw = 0, maxDraw = 0, avgTri = 0, maxTri = 0
    }

    /// Flies one segment, a frame after another as fast as they go (three in flight, as in the game).
    static func runSegment(_ renderer: Renderer, _ ws: WorldStream, _ frame: RenderFrame, _ seg: Segment, width w: Int, height h: Int) -> SegmentResult {
        var r = SegmentResult()
        var gpu = [Double](repeating: 0, count: seg.frames)
        var draws: [Int] = [], tris: [Int] = []
        let gpuLock = NSLock()
        var last = CACurrentMediaTime()
        var lastCB: MTLCommandBuffer?
        for i in 0..<seg.frames {
            let (eye, yaw, pitch) = seg.camera(i)
            frame.eye = eye
            frame.yaw = yaw
            frame.pitch = pitch
            frame.time += 1 / 60
            renderer.ui.begin(size: float2(Float(w), Float(h)))
            guard let cb = renderer.render(frame: frame, width: w, height: h) else { continue }
            let index = i
            cb.addCompletedHandler { c in
                gpuLock.lock()
                gpu[index] = (c.gpuEndTime - c.gpuStartTime) * 1000
                gpuLock.unlock()
            }
            cb.commit()
            let now = CACurrentMediaTime()
            r.cpu.append((now - renderer.frameBuildStart) * 1000)
            r.interval.append((now - last) * 1000)
            last = now
            lastCB = cb
            let s = ws.stats
            draws.append(s.drawCalls)
            tris.append(s.triangles)
            r.chunks = Swift.max(r.chunks, s.chunksResident)
            r.regions = Swift.max(r.regions, s.regionsResident)
            r.bytes = Swift.max(r.bytes, s.bytes)
            r.fallbacks += s.fallbacks
            r.prepareMax = Swift.max(r.prepareMax, s.prepareMs)
            r.waits += s.waits
        }
        lastCB?.waitUntilCompleted()
        gpuLock.lock()
        r.gpu = gpu
        gpuLock.unlock()
        r.avgDraw = draws.reduce(0, +) / Swift.max(draws.count, 1)
        r.maxDraw = draws.max() ?? 0
        r.avgTri = tris.reduce(0, +) / Swift.max(tris.count, 1)
        r.maxTri = tris.max() ?? 0
        return r
    }

    // MARK: --quality-bench

    /// `--quality-bench [WxH]`: the graphics slider's steps against each other, offscreen, at 2560x1600 (an M1 MacBook
    /// Air's screen; an M1 Pro's is drawn at 2560 wide too) unless told another size. The street-level run and the
    /// dropship line are cut into blocks of 120 frames, and every step flies each block in turn (starting from a
    /// different step each time), so anything else on the GPU for a while falls on all the steps alike. The first frames
    /// after a change of step are left out. Then each step's GPU frame times, and its share of the top step's.
    static func qualityRun() {
        guard let (renderer, map) = setUp(), let ws = renderer.worldStream else { return }
        var w = 2560, h = 1600
        let a = CommandLine.arguments
        if let i = a.firstIndex(of: "--quality-bench"), i + 1 < a.count {
            let parts = a[i + 1].split(separator: "x").compactMap { Int($0) }
            if parts.count == 2 { (w, h) = (parts[0], parts[1]) }
        }
        let frame = RenderFrame()
        frame.time = 0
        let all = segments(map)
        let chosen = [all[2], all[0]]
        let block = 120, skip = 12
        renderer.plain?.finish()
        let n = GraphicsQuality.steps
        var gpu = [[[Double]]](repeating: [[Double]](repeating: [], count: chosen.count), count: n)
        var tris = [[[Int]]](repeating: [[Int]](repeating: [], count: chosen.count), count: n)
        print("\n== graphics steps at \(w)x\(h), blocks of \(block) frames ==")
        var turn = 0
        for (k, seg) in chosen.enumerated() {
            for b in stride(from: 0, to: seg.frames, by: block) {
                let count = Swift.min(block, seg.frames - b)
                for j in 0..<n {
                    let step = (turn + j) % n
                    renderer.quality = .preset(step)
                    let (e0, y0, p0) = seg.camera(b)
                    frame.eye = e0
                    frame.yaw = y0
                    frame.pitch = p0
                    settle(renderer, frame, width: w, height: h, maxFrames: 120)
                    let part = Segment(name: seg.name, frames: count) { i in seg.camera(b + i) }
                    let r = runSegment(renderer, ws, frame, part, width: w, height: h)
                    gpu[step][k] += r.gpu.dropFirst(skip)
                    tris[step][k].append(r.avgTri)
                }
                turn += 1
            }
        }
        func at(_ v: [Double], _ p: Double) -> Double { v.isEmpty ? 0 : v[Swift.min(v.count - 1, Int(Double(v.count) * p))] }
        print("step  segment           GPU p25/p50/p95 ms         p50 of top  p95 of top  tris avg (k)")
        for step in stride(from: n - 1, through: 0, by: -1) {
            for (k, seg) in chosen.enumerated() {
                let s = gpu[step][k].sorted(), t = gpu[n - 1][k].sorted()
                let tri = tris[step][k].reduce(0, +) / Swift.max(tris[step][k].count, 1)
                print(String(format: "%4d  %-16@  %6.2f/%6.2f/%6.2f   %8.0f%%  %8.0f%%  %10d", step, seg.name as NSString, at(s, 0.25), at(s, 0.5), at(s, 0.95),
                             at(s, 0.5) / Swift.max(at(t, 0.5), 1e-6) * 100, at(s, 0.95) / Swift.max(at(t, 0.95), 1e-6) * 100, tri / 1000))
            }
        }
    }

    /// The scripted flights over the big map.
    static func segments(_ map: GameMap) -> [Segment] {
        let g = { (x: Float, z: Float) -> Float in map.terrain?.height(x, z) ?? 0 }

        // Hill Country is 1.3 km a side, not 4: its own path over the same kinds of ground.
        let hill = map.id == .hillCountry
        // (a) The dropship line, south-west to north-east across the whole map at 420 m, looking round.
        let a0 = hill ? float3(-700, 400, 700) : float3(-1850, 420, 1750), a1 = hill ? float3(700, 400, -700) : float3(1850, 420, -1750)
        let dropship = Segment(name: "dropship 420 m", frames: 1200) { i in
            let t = Float(i) / 1200
            let eye = a0 + (a1 - a0) * t
            let yaw = -Float.pi / 4 + sin(t * 9) * 2.0
            let pitch = -0.35 - 0.3 * sin(t * 13)
            return (eye, yaw, pitch)
        }
        // (b) Out of the dropship, a skydive into downtown.
        let b0 = hill ? float3(-100, 400, 600) : float3(-150, 420, 520), b1 = hill ? float3(20, g(20, 360) + 25, 360) : float3(0, g(0, 60) + 25, 60)
        let skydive = Segment(name: "skydive", frames: 480) { i in
            let t = Float(i) / 480
            let e = t * t * (3 - 2 * t)
            let eye = b0 + (b1 - b0) * e
            let pitch = -1.25 + 1.1 * e
            let yaw = 0.25 * sin(t * 6)
            return (eye, yaw, pitch)
        }
        // (c) On foot, fast, with fast turns: up Congress to the Capitol, along the river, up Mount Bonnell.
        let routes: [[float2]] = hill ? [
            [float2(-30, 450), float2(-30, 335), float2(76, 335), float2(80, 250), float2(160, 170), float2(205, 100), float2(205, -60), float2(210, -150)],
            [float2(-262, 30), float2(-262, -20), float2(-282, -60), float2(-340, -112), float2(-460, -190), float2(-385, -262), float2(-400, -290)],
            [float2(-40, 50), float2(-22, 15), float2(10, -35), float2(60, -85), float2(130, -125)],
        ] : [
            [float2(-6, 180), float2(-6, -200), float2(80, -215), float2(160, -215), float2(160, -470), float2(10, -560), float2(10, -660), float2(-60, -760)],
            [float2(-80, 225), float2(-300, 238), float2(-520, 245), float2(-600, 300), float2(-600, 420), float2(-760, 470)],
            [float2(-1460, -860), float2(-1500, -840), float2(-1540, -822), float2(-1565, -815), float2(-1600, -790)],
        ]
        func pathPoint(_ pts: [float2], _ t: Float) -> float2 {
            var lens: [Float] = []
            for k in 0..<(pts.count - 1) { lens.append(length(pts[k + 1] - pts[k])) }
            var d = t * lens.reduce(0, +)
            for k in 0..<lens.count {
                if d <= lens[k] { return pts[k] + (pts[k + 1] - pts[k]) * (d / lens[k]) }
                d -= lens[k]
            }
            return pts.last!
        }
        let streetFrames = 1500
        let street = Segment(name: "street level", frames: streetFrames) { i in
            let per = streetFrames / routes.count
            let r = Swift.min(i / per, routes.count - 1)
            let t = Float(i - r * per) / Float(per)
            let p = pathPoint(routes[r], t)
            let ahead = pathPoint(routes[r], Swift.min(1, t + 0.01))
            var (yaw, _) = look(from: float3(p.x, 0, p.y), at: float3(ahead.x, 0, ahead.y))
            // Snap turns: a quick look over a shoulder every couple of seconds.
            let phase = Float(i % 120) / 120
            if phase > 0.7 { yaw += sin((phase - 0.7) / 0.3 * .pi) * 2.2 }
            let eye = float3(p.x, map.world.groundHeight(at: float3(p.x, 400, p.y)) + 1.65, p.y)
            return (eye, yaw, 0.05 * sin(Float(i) * 0.05))
        }
        // (d) On top of the stacked tower, looking all the way round the city.
        let roofAt = hill ? float2(-448, -440) : float2(-205, 83)
        let roofTop = map.world.groundHeight(at: float3(roofAt.x, 400, roofAt.y)) + 1.7
        let rooftop = Segment(name: hill ? "mesa top" : "rooftop", frames: 360) { i in
            (float3(roofAt.x, roofTop, roofAt.y), Float(i) / 360 * 2 * .pi, -0.12)
        }
        return [dropship, skydive, street, rooftop]
    }

    // MARK: --austin-shots

    static func shots(directory: String) {
        guard let (renderer, map) = setUp() else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let g = { (x: Float, z: Float) -> Float in map.terrain?.height(x, z) ?? 0 }
        let stand = { (x: Float, z: Float) -> float3 in float3(x, map.world.groundHeight(at: float3(x, 500, z)) + 1.65, z) }
        let frame = RenderFrame()
        frame.time = 3
        var views: [(String, float3, float3)] = [
            ("01_dropship_overview", float3(-350, 420, 1150), float3(0, 40, -300)),
            ("02_skyline_from_south_bank", stand(40, 445), float3(0, 70, 60)),
            ("03_congress_to_capitol", stand(-4, 170), float3(0, g(0, -790) + 30, -790)),
            ("04_ut_tower", stand(8, -1075), float3(0, g(0, -1220) + 70, -1222)),
            ("05_i35_upper_deck", float3(552, 34.2, -380), float3(565, 30, 60)),
            ("06_rainey_street", stand(400, 292), float3(398, g(400, 160) + 8, 160)),
            ("07_south_congress", stand(-4, 1450), float3(0, g(0, 500) + 40, 300)),
            ("08_zilker_barton_springs", float3(-800, g(-800, 760) + 14, 760), float3(-940, g(-940, 815), 815)),
            ("10_mueller", float3(1520, 50, -1180), float3(1360, 24, -1330)),
            ("13_greenbelt", float3(-1330, g(-1330, 1230) + 4, 1230), float3(-1500, g(-1500, 1380) + 10, 1380)),
            ("14_aerial_downtown", float3(300, 260, 420), float3(-20, 40, -250)),
            ("15_bridges", float3(-330, 60, 560), float3(-120, 15, 320)),
            // The pitched roofs of the South Mall's halls (forty metres deep) and the campus round it.
            ("16_south_mall_roofs", float3(30, g(30, -1060) + 34, -1060), float3(-80, g(-80, -1140) + 8, -1140)),
            ("17_campus_halls", float3(120, g(120, -1000) + 60, -1000), float3(60, g(60, -1250), -1250)),
        ]
        // A barrel of the city's, now drawn as the barrels' own (`Barrels.swift`), close up.
        if let barrel = map.props.first(where: { Game.isBarrel($0.name) }) {
            let p = barrel.position
            views.append(("18_city_barrel", stand(p.x + 3.2, p.z + 2.4), p + float3(0, 0.5, 0)))
        }
        // Mount Bonnell: from its top toward downtown.
        if let bonnell = map.royale?.pois.first(where: { $0.name == "Mount Bonnell" }) {
            let p = bonnell.center + float3(9, 0, 7)
            views.append(("09_mount_bonnell_view", float3(p.x, map.world.groundHeight(at: float3(p.x, 500, p.z)) + 1.7, p.z), float3(0, 40, 0)))
        }
        // Inside a building, and on a roof: found from the loot spots.
        if let royale = map.royale {
            let indoor = royale.loot.first { l in
                let p = l.position
                return abs(p.x) < 300 && abs(p.z + 100) < 250 && p.y > g(p.x, p.z) + 4 && p.y < g(p.x, p.z) + 12
                    && map.world.raycast(origin: p + float3(0, 0.5, 0), dir: float3(0, 1, 0), maxT: 6) != nil
            }
            if let p = indoor?.position {
                views.append(("11_inside_a_building", p + float3(0, 1.6, 0), p + float3(6, 1.2, 3)))
            }
            let roof = royale.loot.first { l in
                let p = l.position
                return abs(p.x - 150) < 250 && abs(p.z + 300) < 200 && p.y > g(p.x, p.z) + 14 && l.tier >= 2
            }
            if let p = roof?.position {
                views.append(("12_rooftop", p + float3(0, 1.7, 0), float3(0, 90, 60)))
            }
        }
        // The barrels, as a match draws them where they stand (no game here to draw them).
        frame.items = Array(map.barrelItems.values)
        for (name, eye, target) in views {
            let (yaw, pitch) = look(from: eye, at: target)
            frame.eye = eye
            frame.yaw = yaw
            frame.pitch = pitch
            settle(renderer, frame, width: 1920, height: 1080)
            renderer.ui.begin(size: float2(1920, 1080))
            if let cb = renderer.render(frame: frame, width: 1920, height: 1080) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
            print("\(name): eye \(eye), \(renderer.worldStream?.stats.drawCalls ?? 0) draws")
        }
    }

    // MARK: --hill-shots

    /// `--hill-shots <dir> [--only <name>]`: Hill Country from the places its generator noted
    /// (`HillCountryGenerator.views`): from the air, down the canyon, off a mesa, along a zipline, and each named place from
    /// the ground.
    static func hillShots(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        let map = GameMap(id: .hillCountry)
        _ = map.world.raycast(origin: float3(0, 300, 0), dir: float3(0, -1, 0), maxT: 400)
        _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let frame = RenderFrame()
        frame.time = 3
        var views = HillCountryGenerator.views.map { ($0.name, $0.eye, $0.target) }
        let only = CommandLine.arguments.firstIndex(of: "--only").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }
        /// Whether a tree's crown is in the first few metres of the view (a trunk in your face hides everything).
        func leafy(_ eye: float3, _ target: float3) -> Bool {
            guard let city = map.city else { return false }
            let d = normalize(target - eye)
            for t in city.trees {
                let r = CityModel.treeRadius(t) * 0.8, h = CityModel.treeHeight(t)
                let rel = t.position - eye
                guard length_squared(float2(rel.x, rel.z)) < 400 else { continue }
                for k in stride(from: Float(0.5), through: 16, by: 1.5) {
                    let p = eye + d * k
                    let q = p - t.position
                    if length(float2(q.x, q.z)) < r && q.y > -0.5 && q.y < h { return true }
                }
            }
            return false
        }
        for (name, eye0, target) in views where only == nil || name.contains(only!) {
            // Step aside, back or up from foliage in the way.
            var eye = eye0
            let d = normalize(target - eye0), side = normalize(float3(-d.z, 0, d.x))
            for o in [float3.zero, side * 3, -side * 3, -d * 4, side * 6, -side * 6, float3(0, 3, 0), -d * 8 + float3(0, 2, 0)] where leafy(eye, target) {
                var e = eye0 + o
                e.y = Swift.max(e.y + o.y, map.world.groundHeight(at: float3(e.x, e.y + 5, e.z)) + 1.7)
                eye = e
            }
            let (yaw, pitch) = look(from: eye, at: target)
            frame.eye = eye
            frame.yaw = yaw
            frame.pitch = pitch
            settle(renderer, frame, width: 1920, height: 1080)
            renderer.ui.begin(size: float2(1920, 1080))
            if let cb = renderer.render(frame: frame, width: 1920, height: 1080) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
            print("\(name): eye (\(Int(eye.x)), \(Int(eye.y)), \(Int(eye.z))), \(renderer.worldStream?.stats.drawCalls ?? 0) draws")
        }
    }

    // MARK: --austin-check

    static func check() {
        let t0 = CACurrentMediaTime()
        let map = GameMap(id: RoyaleSim.royaleMap)
        _ = map.world.raycast(origin: float3(0, 300, 0), dir: float3(0, -1, 0), maxT: 400)
        print(String(format: "map + collision: %.2fs", CACurrentMediaTime() - t0))
        guard let royale = map.royale else { return }
        var blocked = 0, floating = 0, underground = 0
        var byTier = [Int](repeating: 0, count: 4)
        var bad: [float3] = []
        for l in royale.loot {
            byTier[Swift.min(3, Swift.max(0, l.tier))] += 1
            let p = l.position
            let body = AABB(min: p + float3(-0.3, 0.12, -0.3), max: p + float3(0.3, 1.0, 0.3))
            if map.world.overlaps(body) {
                blocked += 1
                if bad.count < 12 { bad.append(p) }
                continue
            }
            let floor = map.world.groundHeight(at: p + float3(0, 0.3, 0), radius: 0.2)
            if p.y - floor > 0.25 { floating += 1; if bad.count < 12 { bad.append(p) } }
            if floor - p.y > 0.25 { underground += 1 }
        }
        print("loot spots: \(royale.loot.count) (tier 0-3: \(byTier)); blocked \(blocked), floating \(floating), under a floor \(underground)")
        for p in bad { print("  look at \(p)") }
        print("POIs: \(royale.pois.count): " + royale.pois.map { "\($0.name) (tier \($0.tier))" }.joined(separator: ", "))
        print("ziplines: \(royale.ziplines.count), jump towers: \(royale.jumpTowers.count), water bodies: \(map.world.water.count)")
        for z in royale.ziplines {
            let d = z.b - z.a
            let n = Int(length(d) / 2)
            var hits = 0
            for k in 1..<Swift.max(n, 2) {
                let p = z.a + d * (Float(k) / Float(n))
                if length(p - z.a) < 4 || length(p - z.b) < 4 { continue }
                if map.world.overlaps(AABB(min: p - float3(0.3, Zipline.hang, 0.3), max: p - float3(-0.3, 0.3, -0.3))) { hits += 1 }
            }
            print(String(format: "  zipline %.0f m from (%.0f, %.0f, %.0f) to (%.0f, %.0f, %.0f)%@", length(d), z.a.x, z.a.y, z.a.z, z.b.x, z.b.y, z.b.z,
                         hits > 0 ? " - rider would hit something at \(hits) points" as NSString : ""))
        }
        for j in royale.jumpTowers {
            let floor = map.world.groundHeight(at: j.base + float3(0, 0.3, 0))
            if abs(floor - j.base.y) > 0.1 { print("  jump tower at \(j.base) isn't on its pad (floor \(floor))") }
        }
        if let w = map.world.water.last {
            print("river under Congress bridge: \(w.contains(0, 330)), downtown dry: \(!w.contains(0, -100))")
        }
    }
}
