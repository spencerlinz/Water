import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// `--river-shots <dir> [--map id] [--only name] [--strips]`: pictures of a big map's water, offscreen at 1920x1080.
/// Hill Country: the canyon river, its rapids, the dam's spillway from below and above, Blue Hole, the low water crossing
/// and the bridge's piers. Austin: Lady Bird Lake from the Congress Avenue bridge and from the shore, Barton Creek and
/// Barton Springs pool. With `--strips`, each view is also drawn four times a second apart, side by side in one picture
/// (`<name>_strip.png`), so the current shows.
enum RiverShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        let id = RoyaleSim.arg("--map").flatMap(MapID.init(rawValue:)) ?? .hillCountry
        let map = GameMap(id: id)
        _ = map.world.raycast(origin: float3(0, 300, 0), dir: float3(0, -1, 0), maxT: 400)
        _ = MapBuilder.buildGeometry(map: map, renderer: renderer)
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let only = RoyaleSim.arg("--only")
        let strips = CommandLine.arguments.contains("--strips")
        let g = { (x: Float, z: Float) -> Float in map.terrain?.height(x, z) ?? 0 }
        let top = { (x: Float, z: Float) -> Float in map.world.groundHeight(at: float3(x, 400, z)) }

        /// A point on a line through points, `s` metres along it, and which way the line runs there.
        func along(_ line: [float2], _ s: Float) -> (p: float2, dir: float2) {
            var run: Float = 0
            for i in 0..<(line.count - 1) {
                let a = line[i], b = line[i + 1]
                let len = length(b - a)
                if run + len >= s || i == line.count - 2 {
                    let t = simd_clamp((s - run) / Swift.max(len, 1e-4), 0, 1)
                    return (a + (b - a) * t, normalize(b - a))
                }
                run += len
            }
            return (line[0], float2(1, 0))
        }
        /// Somewhere to stand on the bank beside a line's point: low, dry ground, nearest the water first.
        func bank(_ line: [float2], _ s: Float, water: Float, prefer: Float = 0) -> float3 {
            let (p, d) = along(line, s)
            let n = float2(-d.y, d.x)
            let sides: [Float] = prefer == 0 ? [1, -1] : [prefer, -prefer]
            for dist in stride(from: Float(8), through: 70, by: 2) {
                for side in sides {
                    let q = p + n * side * dist
                    let h = top(q.x, q.y)
                    if h > water + 0.5 && h < water + 7 { return float3(q.x, h + 1.7, q.y) }
                }
            }
            return float3(p.x + n.x * 30, g(p.x + n.x * 30, p.y + n.y * 30) + 1.7, p.y + n.y * 30)
        }
        func lengthOf(_ line: [float2]) -> Float {
            var t: Float = 0
            for i in 0..<(line.count - 1) { t += length(line[i + 1] - line[i]) }
            return t
        }

        var views: [(String, float3, float3)] = []
        if id == .hillCountry {
            let river = HillLand.river
            let s0 = HillLand.damAlong
            func sAt(_ x: Float, _ z: Float) -> Float { HillLand.nearest(float2(x, z), river).along }
            func pt(_ s: Float, _ y: Float) -> float3 { let p = along(river, s).p; return float3(p.x, y, p.y) }
            let named = Dictionary(HillCountryGenerator.views.map { ($0.name, ($0.eye, $0.target)) }, uniquingKeysWith: { a, _ in a })
            // The canyon below Blue Hole, looking downstream from the bar.
            if let v = named["canyon_from_blue_hole"] { views.append(("hc_canyon_river", v.0, v.1)) }
            // The rapids below Blue Hole, from the bank downstream of them looking up into them.
            let sr = sAt(110, 58)
            views.append(("hc_rapids", bank(river, sr + 40, water: 4.6), pt(sr - 5, 4.6)))
            // The dam's spillway: from the river below, and from the crest road looking down its face.
            let foot = sAt(-232, 4)
            views.append(("hc_spillway_below", bank(river, foot + 70, water: 4.8), float3(-250, 13, 6)))
            views.append(("hc_spillway_above", float3(HillLand.damX - 6 + 9.3, HillLand.lake + 3.5 + 2.2, -7.5), float3(-240, 5, 4)))
            views.append(("hc_stilling_pool", bank(river, foot + 30, water: 4.85), float3(-242, 5, 4)))
            views.append(("hc_dam_overview", float3(-150, 42, 62), float3(-252, 14, 4)))
            if let v = named["blue_hole"] { views.append(("hc_blue_hole", v.0, v.1)) }
            if let v = named["low_water_crossing"] { views.append(("hc_ford", v.0, v.1)) }
            if let v = named["low_water_crossing_from_south"] { views.append(("hc_ford_from_south", v.0, float3(497, 4.4, 150))) }
            // The bridge's north pier, standing in the edge of the water, from a swimmer's eye.
            views.append(("hc_bridge_piers", float3(234, 6.3, -27), float3(205, 4.4, -36)))
            views.append(("hc_lake", float3(-267.5, HillLand.lake + 3.5 + 2.6, -16), float3(-520, 26, -70)))
            _ = s0
        } else {
            let river = AustinLand.river, creek = AustinLand.creek
            // Lady Bird Lake from the Congress Avenue bridge, and from Auditorium Shores.
            let deck = top(4, 330)
            views.append(("au_ladybird_from_bridge", float3(-13, deck + 3.2, 322), float3(-260, 4, 360)))
            let shore = AustinLand.distance(float2(-300, 250), river)
            _ = shore
            views.append(("au_ladybird_from_bridge_east", float3(13, deck + 3.2, 322), float3(260, 4, 380)))
            views.append(("au_ladybird_shore", float3(-300, top(-300, 262) + 1.7, 262), float3(-160, 4, 335)))
            // Barton Creek in its canyon, upstream and downstream.
            let total = lengthOf(creek)
            // The creek runs from its mouth up: look downstream along it, toward the mouth.
            for (k, frac) in [Float(0.36), 0.47].enumerated() {
                let s = total * frac
                let (p, _) = along(creek, s)
                let level = map.world.waterLevel(p.x, p.y) ?? g(p.x, p.y)
                views.append(("au_barton_creek_\(k + 1)", bank(creek, s, water: level), { let q = along(creek, s - 50).p; return float3(q.x, (map.world.waterLevel(q.x, q.y) ?? g(q.x, q.y)), q.y) }()))
            }
            // Barton Springs pool.
            let p = AustinLand.pool
            views.append(("au_barton_springs", float3(p.x0 - 6, top(p.x0 - 6, p.z0 - 8) + 1.7, p.z0 - 8), float3((p.x0 + p.x1) * 0.5, p.level, (p.z0 + p.z1) * 0.5)))
        }

        let w = 1920, h = 1080
        let frame = RenderFrame()
        for (name, eye, target) in views where only == nil || name.contains(only!) {
            let (yaw, pitch) = FrameBench.look(from: eye, at: target)
            frame.eye = eye
            frame.yaw = yaw
            frame.pitch = pitch
            frame.time = 3
            FrameBench.settle(renderer, frame, width: w, height: h)
            func draw(_ t: Float) {
                frame.time = t
                renderer.ui.begin(size: float2(Float(w), Float(h)))
                if let cb = renderer.render(frame: frame, width: w, height: h) {
                    cb.commit()
                    cb.waitUntilCompleted()
                }
            }
            draw(3)
            renderer.savePNG(to: "\(directory)/\(name).png")
            print(String(format: "%@: eye (%.0f, %.1f, %.0f) looking at (%.0f, %.1f, %.0f)", name, eye.x, eye.y, eye.z, target.x, target.y, target.z))
            guard strips else { continue }
            // Four frames a second apart, each at half size, side by side.
            let fw = w / 2, fh = h / 2, n = 4
            var strip = [UInt8](repeating: 0, count: fw * n * fh * 4)
            for k in 0..<n {
                draw(3 + Float(k))
                guard let px = renderer.finalPixels() else { continue }
                for y in 0..<fh {
                    for x in 0..<fw {
                        for c in 0..<4 {
                            var sum = 0
                            for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] { sum += Int(px[((y * 2 + dy) * w + x * 2 + dx) * 4 + c]) }
                            strip[(y * fw * n + k * fw + x) * 4 + c] = UInt8(sum / 4)
                        }
                    }
                }
            }
            writePNG(strip, width: fw * n, height: fh, to: "\(directory)/\(name)_strip.png")
        }
    }

    static func writePNG(_ bgra: [UInt8], width: Int, height: Int, to path: String) {
        var px = bgra
        px.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                  let img = ctx.makeImage(),
                  let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil) else { return }
            CGImageDestinationAddImage(dest, img, nil)
            CGImageDestinationFinalize(dest)
        }
    }
}
