import Foundation
import Metal
import simd

/// `--weather-shots <dir> [--only <weather>]`: the same places on Big Austin under every weather and time of day
/// (`Weather.swift`): down Congress Avenue to the Capitol from the street, and over downtown from a roof; the storm again
/// in a lightning flash with its bolt in view. And `--weather-test`: the weather's choices, how they reach the clients,
/// how they put a map under them and back, and what they draw, headless.
enum WeatherShots {
    static func run(directory: String) {
        guard let (renderer, map) = FrameBench.setUp() else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let only = CommandLine.arguments.firstIndex(of: "--only").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }
        let g = { (x: Float, z: Float) -> Float in map.terrain?.height(x, z) ?? 0 }
        let stand = { (x: Float, z: Float) -> float3 in float3(x, map.world.groundHeight(at: float3(x, 500, z)) + 1.65, z) }
        let views: [(String, float3, float3)] = [
            ("congress", stand(-4, 170), float3(0, g(0, -790) + 30, -790)),
            ("downtown", float3(300, 120, 420), float3(-20, 40, -250)),
        ]
        let frame = RenderFrame()
        frame.items = Array(map.barrelItems.values)
        let barrels = frame.items
        let fx = WeatherFX()
        let w = 1920, h = 1080
        func shoot(_ name: String, eye: float3, target: float3, weather: Weather, strike: Bool = false) {
            map.setWeather(weather)
            renderer.apply(environment: map.environment, area: map.playArea)
            let (yaw, pitch) = FrameBench.look(from: eye, at: target)
            frame.eye = eye
            frame.yaw = yaw
            frame.pitch = pitch
            frame.fovY = 70 * .pi / 180
            frame.time = 3
            func build(_ dt: Float) {
                frame.reset()
                frame.items = barrels
                frame.eye = eye
                frame.yaw = yaw
                frame.pitch = pitch
                frame.exposure = map.environment.exposure
                fx.build(into: frame, environment: map.environment, world: map.world, city: map.city, eye: eye, dt: dt)
            }
            // Enough frames for the roofs over the rain to be known.
            for _ in 0..<6 { build(1 / 60) }
            if strike {
                // Ahead and a little to the right, a kilometre and a half off, its bolt in the picture.
                let d = normalize(float3(target.x - eye.x, 0, target.z - eye.z))
                let side = float3(-d.z, 0, d.x)
                let at = eye + d * 1500 + side * 260
                fx.begin(at: float3(at.x, g(at.x, at.z), at.z), distance: length(at - eye), bolt: true, eye: eye)
                fx.hold(age: 0.015)
                build(0)
            }
            settle(renderer, frame, width: w, height: h)
            renderer.ui.begin(size: float2(Float(w), Float(h)))
            if let cb = renderer.render(frame: frame, width: w, height: h) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: "\(directory)/\(name).png")
            }
            print("\(name): rain \(frame.rain?.amount ?? 0), \(frame.cityLamps.count) lamps, lightning \(frame.lightning.w)")
        }
        for (place, eye, target) in views {
            for (i, weather) in Weather.allCases.enumerated() where only == nil || weather.key == only {
                shoot("\(place)_\(i + 1)_\(weather.key)", eye: eye, target: target, weather: weather)
            }
            if only == nil || only == "storm" {
                shoot("\(place)_8_storm_lightning", eye: eye, target: target, weather: .storm, strike: true)
            }
        }
    }

    /// Frames until the stream has what it wants, without touching the frame's particles (`FrameBench.settle`).
    private static func settle(_ renderer: Renderer, _ frame: RenderFrame, width: Int, height: Int) {
        FrameBench.settle(renderer, frame, width: width, height: height, maxFrames: 400)
    }

    // MARK: --weather-test

    static func test() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }

        // The choices, on the wire and saved.
        for pick in WeatherPick.all {
            check("\(pick.title) comes back from its number", WeatherPick(code: pick.code) == pick)
        }
        check("an unknown number is chance", WeatherPick(code: 200) == .random)
        for w in Weather.allCases {
            check("\(w.title) has a name for the command line", Weather(key: w.key) == w)
        }
        var settings = MatchSettings()
        check("a new match is left to chance", settings.weatherPick == .random)
        settings.weatherPick = .weather(.storm)
        let saved = try? JSONEncoder().encode(settings)
        let loaded = saved.flatMap { try? JSONDecoder().decode(MatchSettings.self, from: $0) }
        check("the host's pick is not saved: the next session starts random", loaded != nil && loaded?.weatherPick == .random)
        if let data = saved, var json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            json["weather"] = Int(WeatherPick.weather(.rain).code)
            let old = (try? JSONSerialization.data(withJSONObject: json)).flatMap { try? JSONDecoder().decode(MatchSettings.self, from: $0) }
            check("a pick saved by an earlier build is forgotten too", old?.weatherPick == .random)
        }
        var lobby = LobbyPacket()
        lobby.hostName = "Host"
        lobby.weather = Weather.rain.rawValue
        lobby.weatherPick = WeatherPick.weather(.rain).code
        lobby.players = [LobbyPacket.Player(name: "Host", characterId: CharacterRoster.fallback.id, isHost: true)]
        var r = ByteReader(lobby.encode())
        let header = r.header()
        let back = LobbyPacket(&r)
        check("the lobby tells the clients the weather", header == .lobby && back?.weather == Weather.rain.rawValue
              && back?.weatherPick == WeatherPick.weather(.rain).code && back?.players.count == 1)

        // Chance: everything comes up, never the same twice running.
        var rng = WeatherRandom(state: 42)
        var seen: [Weather: Int] = [:]
        var last: Weather?
        var repeats = 0
        for _ in 0..<4000 {
            let w = Weather.roll(avoiding: last, using: &rng)
            if w == last { repeats += 1 }
            seen[w, default: 0] += 1
            last = w
        }
        check("chance picks every weather", seen.count == Weather.allCases.count, "\(seen.mapValues { $0 })")
        check("and never the last one again", repeats == 0)
        check("a clear day most often", (seen[.midday] ?? 0) > (seen[.storm] ?? 0))

        // A map under it, and back.
        let map = GameMap(id: .saltline)
        let own = map.environment
        map.setWeather(.night)
        map.setWeather(.rain)
        let rain = map.environment
        check("rain is wet, raining, dark and hazy", rain.wet == 1 && rain.rain > 0.5 && rain.skyFile == "sky_rain.jpg"
              && rain.fogDensity > own.fogDensity * 2 && !rain.lightning)
        check("its haze is from the map's own, not the last weather's", abs(rain.fogDensity - (own.fogDensity * 2 + 0.0026)) < 1e-6)
        map.setWeather(.storm)
        check("a storm has lightning", map.environment.lightning && map.weather == .storm)
        map.setWeather(.night)
        check("the night has the city's lights on", map.environment.cityLights == 1 && map.environment.rain == 0 && map.environment.wet == 0)
        map.setWeather(nil)
        let e = map.environment
        check("and the map's own light comes back as it was", e.skyFile == own.skyFile && e.sunDirection == own.sunDirection
              && e.sunColor == own.sunColor && e.fogDensity == own.fogDensity && e.ambient == own.ambient && e.weather == nil && e.wet == 0)
        let zombies = GameMap(id: .timberfallNight)
        let night = zombies.environment
        zombies.setWeather(.midday)
        check("zombie mode's forest stays its own night", zombies.environment.skyFile == night.skyFile && zombies.weather == nil
              && !Weather.applies(to: .timberfallNight))
        let textures = AssetPath.root.appendingPathComponent("textures")
        for w in Weather.allCases {
            let file = w.environment(over: MapEnvironment()).skyFile
            check("\(w.title)'s sky is there", FileManager.default.fileExists(atPath: textures.appendingPathComponent(file).path), file)
        }

        // What it draws, on a small map: rain round the eye, none under a roof, and lightning with its thunder. None of
        // it touches the simulation's random numbers.
        let fx = WeatherFX()
        let f = RenderFrame()
        let world = map.world
        let open = float3(0, world.groundHeight(at: float3(0, 60, 22)) + 1.65, 22)
        f.eye = open
        map.setWeather(.storm)
        simRandom.state = 1234
        func drops(at eye: float3) -> Int {
            var n = 0
            for _ in 0..<8 {
                f.reset()
                f.eye = eye
                fx.build(into: f, environment: map.environment, world: world, city: nil, eye: eye, dt: 1 / 60)
                n = f.rain?.openCells(above: eye.y) ?? 0
            }
            return n
        }
        let outside = drops(at: open)
        check("it rains round the eye", outside > 300, "over \(outside) squares")
        check("the simulation's random numbers are untouched", simRandom.state == 1234)
        // Under a roof: a spot on the ground floor with a roof over it for three metres round, somewhere on the map.
        var roofed: float3?
        let area = map.playArea
        search: for x in stride(from: area.min.x + 6, to: area.max.x - 6, by: 1) {
            for z in stride(from: area.min.z + 6, to: area.max.z - 6, by: 1) {
                let floor = world.groundHeight(at: float3(x, 1.5, z))
                let p = float3(x, floor + 1.65, z)
                guard floor > -1, floor < 1 else { continue }
                var covered = true
                for dx in stride(from: Float(-3), through: 3, by: 1) {
                    for dz in stride(from: Float(-3), through: 3, by: 1) where world.groundHeight(at: float3(x + dx, 60, z + dz)) < p.y + 0.5 {
                        covered = false
                    }
                }
                if covered {
                    roofed = p
                    break search
                }
            }
        }
        check("the map has somewhere under a roof", roofed != nil)
        if let p = roofed {
            let under = drops(at: p)
            check("under a roof less of it falls in view, and it is heard muffled", under < outside && fx.sheltered, "over \(under) squares at \(p)")
        }
        fx.thunder.removeAll()
        fx.begin(at: open + float3(600, 0, 0), distance: 600, bolt: true, eye: open)
        f.reset()
        fx.build(into: f, environment: map.environment, world: world, city: nil, eye: open, dt: 0.01)
        check("lightning lights the scene from where it struck", f.lightning.w > 0.3 && f.lightning.x > 0.3 && f.lightning.y > 0.3, "\(f.lightning)")
        check("and its thunder is on its way", fx.thunder == [600])
        for _ in 0..<120 {
            f.reset()
            fx.build(into: f, environment: map.environment, world: world, city: nil, eye: open, dt: 1 / 60)
        }
        check("then it is over", fx.strike == nil || f.lightning.w < 0.05)
        map.setWeather(.midday)
        f.reset()
        fx.build(into: f, environment: map.environment, world: world, city: nil, eye: open, dt: 1 / 60)
        check("a clear day draws none of it", f.particles.isEmpty && f.rain == nil && f.lightning.w == 0 && f.cityLamps.isEmpty)

        // At night on Big Austin, the street lights near the eye light the street; by day none do.
        let austin = GameMap(id: .austinKillstreak)
        if let lights = austin.city?.structure?.lights.all {
            let eye = float3(-4, austin.world.groundHeight(at: float3(-4, 500, 170)) + 1.65, 170)
            austin.setWeather(.night)
            f.reset()
            fx.build(into: f, environment: austin.environment, world: austin.world, city: austin.city, eye: eye, dt: 1 / 60)
            let lamps = f.cityLamps
            check("at night the nearest street lights are lit", lamps.count >= 8 && lamps.count <= Int(CITY_LAMPS), "\(lamps.count) of \(lights.count)")
            check("each of them near", lamps.allSatisfy { length(float2($0.position.x - eye.x, $0.position.z - eye.z)) < 200 })
            f.reset()
            fx.build(into: f, environment: austin.environment, world: austin.world, city: austin.city, eye: eye, dt: 1 / 60) { _ in false }
            check("not one that is broken", f.cityLamps.isEmpty)
            austin.setWeather(.goldenHour)
            f.reset()
            fx.build(into: f, environment: austin.environment, world: austin.world, city: austin.city, eye: eye, dt: 1 / 60)
            check("and none by day", f.cityLamps.isEmpty)
        } else {
            check("Big Austin has its street lights", false)
        }

        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
