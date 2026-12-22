import Foundation
import Metal
import simd

/// `--gfx-shots <dir> [--spec <file>] [--only <text>] [--map <id>] [--size 1920x1080] [--quality 0-4] [--after <s>]`: pictures of the
/// world from a list of places, each under its own weather, for comparing how the game looks before and after a change.
///
/// The list is `Tools/gfx/views.txt` (or `--spec`), a line a view: `name | weather | eye x,y,z | target x,y,z [| fov]`.
/// The weather is a `Weather.key`, or `own` for the map's own light. A `y` of `~h` is h metres over the ground there (over a
/// floor or a roof, if one is above it). An eye of `room <kind> <n> <floor>` stands in a corner of that floor of the nth
/// building with such a room there (`RoomKind`), looking across it (the target says how much further up). `--only`
/// keeps the views whose name holds the text. Prints each view's median time on the GPU over 40 frames, which only means something with nothing else drawing.
///
/// `--gfx-film <dir>`, with the same options, films the list instead (`<dir>/film.mov`, 30 frames a second): each view for
/// 3.5 s, the camera easing forward and a little across.
enum GfxShots {
    struct View {
        var name: String
        var weather: Weather?
        var eye: float3
        var target: float3
        var fov: Float
    }

    static func value(_ flag: String) -> String? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: flag), i + 1 < a.count else { return nil }
        return a[i + 1]
    }

    static func run(directory: String) {
        guard let spec = value("--spec"), let text = try? String(contentsOfFile: spec, encoding: .utf8) else {
            print("--gfx-shots needs --spec <file>: Tools/gfx/views.txt")
            return
        }
        // Any map here, the small ones too (`--map saltline`); the other tools know only the royale's.
        let id = value("--map").flatMap(MapID.init(rawValue:)) ?? RoyaleSim.royaleMap
        guard let (renderer, map) = FrameBench.setUp(map: id) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        var w = 1920, h = 1080
        if let parts = value("--size")?.split(separator: "x").compactMap({ Int($0) }), parts.count == 2 { (w, h) = (parts[0], parts[1]) }

        func point(_ s: String) -> float3? {
            let n = s.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard n.count == 3, let x = Float(n[0]), let z = Float(n[2]) else { return nil }
            if n[1].hasPrefix("~") {
                return float3(x, map.world.groundHeight(at: float3(x, 500, z)) + (Float(n[1].dropFirst()) ?? 1.65), z)
            }
            return Float(n[1]).map { float3(x, $0, z) }
        }
        /// A corner of a room, and a point across it.
        func room(_ s: String) -> (float3, float3)? {
            let f = s.split(separator: " ")
            guard f.count == 4, f[0] == "room", let k = RoomKind.allCases.first(where: { "\($0)" == f[1] }), let n = Int(f[2]), let at = Int(f[3]) else { return nil }
            return InteriorBuilding.corner(of: k, n, floor: at, in: map.city)
        }
        var views: [View] = []
        let only = value("--only")
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let f = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            if let only, f.count > 0, !f[0].contains(only) { continue }
            if f.count >= 4, let (eye, across) = room(f[2]) {
                views.append(View(name: f[0], weather: Weather(key: f[1]), eye: eye, target: across + float3(0, Float(f[3]) ?? 0, 0), fov: f.count > 4 ? Float(f[4]) ?? 80 : 80))
                continue
            }
            guard f.count >= 4, let eye = point(f[2]), let target = point(f[3]) else { continue }
            views.append(View(name: f[0], weather: Weather(key: f[1]), eye: eye, target: target, fov: f.count > 4 ? Float(f[4]) ?? 70 : 70))
        }

        let barrels = Array(map.barrelItems.values)
        let filming = CommandLine.arguments.contains("--gfx-film")
        var movie = filming ? TrailerMovie(url: URL(fileURLWithPath: "\(directory)/film.mov"), width: w, height: h, fps: 30) : nil
        var filmed = 0
        for v in views {
            // Its own for each, so that the wind, the rain and the roofs over it start the same in every run.
            let fx = WeatherFX()
            simRandom.state = 5
            map.setWeather(v.weather)
            renderer.apply(environment: map.environment, area: map.playArea)
            let (yaw, pitch) = FrameBench.look(from: v.eye, at: v.target)
            let frame = RenderFrame()
            func build(_ dt: Float, time: Float) {
                frame.reset()
                frame.items = barrels
                frame.eye = v.eye
                frame.yaw = yaw
                frame.pitch = pitch
                frame.fovY = v.fov * .pi / 180
                frame.time = time
                frame.exposure = map.environment.exposure
                fx.build(into: frame, environment: map.environment, world: map.world, city: map.city, eye: v.eye, dt: dt)
            }
            for k in 0..<6 { build(1 / 60, time: 3 + Float(k) / 60) }
            FrameBench.settle(renderer, frame, width: w, height: h, maxFrames: renderer.worldStream == nil ? 8 : 500)
            // `--after <s>`: that much later in the match, to see the clouds drift and change. 0.1 s a frame, the most the sky
            // takes at once.
            let later = value("--after").flatMap(Float.init) ?? 0
            for k in 0..<Int(later * 10) {
                build(0.1, time: 3.1 + Float(k) * 0.1)
                renderer.ui.begin(size: float2(Float(w), Float(h)))
                guard let cb = renderer.render(frame: frame, width: w, height: h) else { continue }
                cb.commit()
                cb.waitUntilCompleted()
            }
            if let movie {
                // Forward and a little across, never far enough to go through what is near: further out of doors.
                let to = v.target - v.eye
                let forward = normalize(float3(to.x, 0, to.z)), across = float3(-forward.z, 0, forward.x)
                let reach: Float = v.name.hasPrefix("ae_") ? 40 : v.name.hasPrefix("in_") ? 0.7 : 4
                for k in 0..<105 {
                    let u = Float(k) / 104, e = u * u * (3 - 2 * u)
                    var eye = v.eye + forward * reach * e + across * reach * 0.25 * (e - 0.5)
                    if !v.name.hasPrefix("in_") { eye.y = Swift.max(eye.y, map.world.groundHeight(at: eye + float3(0, 2, 0)) + 0.6) }
                    let (yaw, pitch) = FrameBench.look(from: eye, at: v.target)
                    frame.reset()
                    frame.items = barrels
                    frame.eye = eye
                    frame.yaw = yaw
                    frame.pitch = pitch
                    frame.fovY = v.fov * .pi / 180
                    frame.time = 3.1 + Float(k) / 30
                    frame.exposure = map.environment.exposure
                    fx.build(into: frame, environment: map.environment, world: map.world, city: map.city, eye: eye, dt: 1 / 30)
                    renderer.ui.begin(size: float2(Float(w), Float(h)))
                    guard let cb = renderer.render(frame: frame, width: w, height: h) else { continue }
                    cb.commit()
                    cb.waitUntilCompleted()
                    movie.append(renderer, frame: filmed)
                    filmed += 1
                }
                print("filmed \(v.name)")
                continue
            }
            var gpu: [Double] = []
            for k in 0..<40 {
                build(1 / 60, time: 3.1 + later + Float(k) / 60)
                renderer.ui.begin(size: float2(Float(w), Float(h)))
                guard let cb = renderer.render(frame: frame, width: w, height: h) else { continue }
                cb.commit()
                cb.waitUntilCompleted()
                gpu.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
            }
            renderer.savePNG(to: "\(directory)/\(v.name).png")
            print(String(format: "%@  GPU %.2f ms  %d draws  %d k tris", v.name.padding(toLength: 28, withPad: " ", startingAt: 0),
                         gpu.sorted()[gpu.count / 2], renderer.worldStream?.stats.drawCalls ?? 0, (renderer.worldStream?.stats.triangles ?? 0) / 1000))
        }
        movie?.finish()
        movie = nil
    }
}
