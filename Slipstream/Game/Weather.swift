import Foundation
import simd

// The weather and the time of day a match is played in: the same map at dawn, at noon, at golden hour, at night, under a
// grey sky, in the rain or in a thunderstorm. The host picks it in the lobby (or leaves it to chance, the default), it is
// rolled when the match starts, and the clients hear which through the lobby (`LobbyPacket.weather`). It is only light,
// sky, haze and rain: nothing a bot or a bullet goes by, so the simulation is the same under any of it.
//
// Each look sets the whole `MapEnvironment`: the sky (and the sun where the sky's own sun is, so shadows fall from it),
// the sun's colour, the sky's light, the haze (thicker the worse the weather, from the map's own: a small map's haze is
// already thicker than the big city's), how wet everything is, how hard it rains, whether there is lightning, and how
// much of the city's own light is on (street lights and windows, `cityLights`).

enum Weather: UInt8, CaseIterable, Codable {
    case morning = 1, midday, goldenHour, night, overcast, rain, storm

    var title: String {
        switch self {
        case .morning: return "MORNING"
        case .midday: return "MIDDAY"
        case .goldenHour: return "GOLDEN HOUR"
        case .night: return "NIGHT"
        case .overcast: return "OVERCAST"
        case .rain: return "RAIN"
        case .storm: return "THUNDERSTORM"
        }
    }

    var blurb: String {
        switch self {
        case .morning: return "A hazy sun low in the east, the air still cool"
        case .midday: return "High sun, hard shadows, a few clouds"
        case .goldenHour: return "The sun on the horizon, long shadows, everything amber"
        case .night: return "Street lights and lit windows under a low moon"
        case .overcast: return "Flat grey light under a low, even sky"
        case .rain: return "Steady rain, dark streets, the far city gone to grey"
        case .storm: return "Heavy rain, lightning and thunder rolling over the city"
        }
    }

    /// The command-line names (`--weather <name>`), and what the shots are saved as.
    var key: String {
        switch self {
        case .morning: return "morning"
        case .midday: return "midday"
        case .goldenHour: return "golden"
        case .night: return "night"
        case .overcast: return "overcast"
        case .rain: return "rain"
        case .storm: return "storm"
        }
    }

    /// Set by `--weather <name>` (or `own`): every match is played in it, whatever the lobby says. For testing.
    static var forced: Weather??

    init?(key: String) {
        guard let w = Weather.allCases.first(where: { $0.key == key.lowercased() }) else { return nil }
        self = w
    }

    /// How often chance picks each: a clear day most of all, the rest about as often as each other.
    var odds: Int {
        switch self {
        case .midday: return 3
        case .morning, .goldenHour, .night, .overcast, .rain, .storm: return 2
        }
    }

    /// Whether a map takes weather at all: zombie mode's forest is night by its own design (its waves and its lamps are
    /// laid out for the dark), and the movement course is a test bed.
    static func applies(to map: MapID) -> Bool { map != .timberfallNight && map != .proving }

    /// One rolled by chance, by `odds`, never the same as `avoid` when there is a choice (a change from the last match).
    static func roll<G: RandomNumberGenerator>(avoiding avoid: Weather? = nil, using rng: inout G) -> Weather {
        let pool = allCases.filter { $0 != avoid }
        var n = Int.random(in: 0..<pool.reduce(0) { $0 + $1.odds }, using: &rng)
        for w in pool {
            n -= w.odds
            if n < 0 { return w }
        }
        return .midday
    }

    /// The map's own light (`base`, as its builder left it) under this weather.
    func environment(over base: MapEnvironment) -> MapEnvironment {
        var e = base
        e.weather = self
        // The haze: the map's own (a small map's is thicker than the big city's, which is seen kilometres across), and
        // as much again as the weather brings.
        func haze(_ times: Float, _ plus: Float) { e.fogDensity = base.fogDensity * times + plus }
        switch self {
        case .morning:
            // A clear early sun thirty degrees up in the east, warm, with cool blue shadows and a soft, pale distance.
            e.skyFile = "sky_morning.jpg"
            e.sunDirection = normalize(float3(0.79, 0.475, -0.39))
            e.sunColor = float3(1.0, 0.82, 0.6) * 3.4
            e.ambient = 1.05
            e.fogColor = float3(0.66, 0.70, 0.78)
            haze(0.95, 0)
            e.exposure = 1.0
        case .midday:
            e.skyFile = "sky.jpg"
            e.sunDirection = normalize(float3(0.673, 0.504, -0.545))
            e.sunColor = float3(1.0, 0.93, 0.80) * 3.6
            e.ambient = 1.0
            e.fogColor = float3(0.70, 0.75, 0.82)
            haze(1, 0)
            e.exposure = 1.0
        case .goldenHour:
            // The sun fifteen degrees up in the west, deep orange; the sky's light pale blue against it.
            e.skyFile = "sky_golden.jpg"
            e.sunDirection = normalize(float3(-0.86, 0.25, -0.44))
            e.sunColor = float3(1.0, 0.58, 0.27) * 4.6
            e.ambient = 0.85
            e.fogColor = float3(0.52, 0.42, 0.34)
            haze(1.15, 0.0002)
            e.exposure = 1.05
        case .night:
            // A low moon; the light is the city's own: street lights in pools on the road, windows lit, the haze
            // over it orange from below.
            e.skyFile = "sky_city_night.jpg"
            e.sunDirection = normalize(float3(0.62, 0.36, 0.70))
            e.sunColor = float3(0.55, 0.66, 0.95) * 0.32
            e.ambient = 1.4
            e.fogColor = float3(0.034, 0.027, 0.024)
            haze(1.3, 0.0005)
            e.exposure = 1.75
            e.cityLights = 1
        case .overcast:
            // No sun to speak of: light from the whole grey sky, brightest overhead, soft under everything.
            e.skyFile = "sky_overcast.jpg"
            e.sunDirection = normalize(float3(0.3, 0.88, -0.36))
            e.sunColor = float3(0.92, 0.94, 1.0) * 0.32
            e.ambient = 1.15
            e.fogColor = float3(0.30, 0.31, 0.325)
            haze(1.5, 0.0009)
            e.exposure = 1.3
            e.wet = 0.12
        case .rain:
            e.skyFile = "sky_rain.jpg"
            e.sunDirection = normalize(float3(0.3, 0.88, -0.36))
            e.sunColor = float3(0.9, 0.93, 1.0) * 0.08
            e.ambient = 1.15
            e.fogColor = float3(0.11, 0.118, 0.126)
            haze(2.0, 0.0026)
            e.exposure = 1.45
            e.wet = 1
            e.rain = 0.75
            e.cityLights = 0.35
        case .storm:
            e.skyFile = "sky_storm.jpg"
            e.sunDirection = normalize(float3(0.3, 0.88, -0.36))
            e.sunColor = float3(0.85, 0.92, 1.0) * 0.04
            e.ambient = 1.2
            e.fogColor = float3(0.06, 0.066, 0.072)
            haze(2.0, 0.0034)
            e.exposure = 1.8
            e.wet = 1
            e.rain = 1
            e.lightning = true
            e.cityLights = 0.7
        }
        return e
    }
}

/// The weather as the host chose it in the lobby: the map's own light, one in particular, or chance (the default).
enum WeatherPick: Equatable {
    case mapOwn
    case weather(Weather)
    case random

    /// For the wire and the saved settings: 0 the map's own, 255 chance, else the weather's own number.
    var code: UInt8 {
        switch self {
        case .mapOwn: return 0
        case .weather(let w): return w.rawValue
        case .random: return 255
        }
    }

    init(code: UInt8) {
        if code == 0 {
            self = .mapOwn
        } else if let w = Weather(rawValue: code) {
            self = .weather(w)
        } else {
            self = .random
        }
    }

    var title: String {
        switch self {
        case .mapOwn: return "THE MAP'S OWN"
        case .weather(let w): return w.title
        case .random: return "SURPRISE ME"
        }
    }

    /// The choices, in the order the lobby shows them.
    static let all: [WeatherPick] = [.random] + Weather.allCases.map { .weather($0) } + [.mapOwn]
}

/// What the presenter draws of the weather that isn't light: the rain, the splashes, the lightning and its thunder.
/// Random as it likes (its own generator, never the simulation's).
struct WeatherRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func float() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func range(_ a: Float, _ b: Float) -> Float { a + (b - a) * float() }
}

extension GameMap {
    /// Puts the map under `weather` (nil: its own light, as built). The light the builder left is kept, so it can be
    /// put back or put under another weather.
    func setWeather(_ weather: Weather?) {
        if baseEnvironment == nil { baseEnvironment = environment }
        let base = baseEnvironment ?? environment
        if let w = weather, Weather.applies(to: id) {
            environment = w.environment(over: base)
        } else {
            environment = base
        }
    }

    /// The weather the map is under, nil for its own light.
    var weather: Weather? { environment.weather }
}
