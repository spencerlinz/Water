import Foundation
import simd

/// A character a player made for themselves: the side they fight on, the shape of their face and body, their skin, eyes,
/// hair and beard, and what they wear on their head. Small enough to send to everyone in a match (about fifty bytes),
/// from which each machine builds the same soldier (`CustomKit`).
///
/// A made character is worn by id, as the roster's are: `CharacterLook.prefix` and the bytes in hex.
struct CharacterLook: Equatable {
    static let prefix = "look:"
    static let version: UInt8 = 1

    /// The sliders, in the order they are sent: the face's, then the body's. They match the ids in
    /// Tools/blender/build_custom.py (FACE and BODY), which writes what each one does into custom.json.
    static let sliderIDs = [
        "brow_height", "brow_ridge", "eye_height", "eye_spacing", "eye_tilt", "eye_bags", "lids",
        "nose_length", "nose_width", "nose_depth", "nose_bridge", "nose_tip", "nostrils",
        "cheekbones", "cheeks", "cheek_height", "mouth_width", "mouth_height", "lips", "mouth_corners",
        "jaw", "chin_width", "chin_length", "chin_jut", "chin_cleft", "head_shape", "forehead", "temples", "ears", "ears_out",
        "feminine", "build", "weight", "age", "african", "asian", "european",
    ]
    /// Sliders that only go one way, from 0 to 1.
    static let oneWay: Set<String> = ["feminine", "african", "asian", "european", "chin_cleft"]

    enum Headgear: Int, CaseIterable {
        case helmetAndHeadset, helmet, bare
        var name: String {
            switch self {
            case .helmetAndHeadset: return "Helmet and headset"
            case .helmet: return "Helmet"
            case .bare: return "Bareheaded"
            }
        }
    }

    var team: Team = .attackers
    var sliders: [Float] = Array(repeating: 0, count: CharacterLook.sliderIDs.count)
    var skin = 2
    var eyes = 0
    /// How the hair on the scalp is cut (custom.json "hair").
    var hair = 2
    /// Longer hair, worn bareheaded (custom.json "hairCards"); -1 for none.
    var hairCut = -1
    var hairColor = 1
    var beard = 1
    var headgear = Headgear.helmetAndHeadset

    subscript(id: String) -> Float {
        get { CharacterLook.sliderIDs.firstIndex(of: id).map { sliders[$0] } ?? 0 }
        set {
            guard let i = CharacterLook.sliderIDs.firstIndex(of: id) else { return }
            let low: Float = CharacterLook.oneWay.contains(id) ? 0 : -1
            sliders[i] = Swift.min(Swift.max(newValue, low), 1)
        }
    }

    // MARK: skin and hair colours

    struct Tone {
        let name: String
        /// Which of custom.json's painted skins, and how it is tinted.
        let base: Int
        let tint: float3
    }

    /// Skin tones, palest first. MakeHuman's skins come pale or very dark; the browns between are the pale ones
    /// darkened and the dark ones lightened, which keeps each one's own detail.
    static let tones: [Tone] = [
        Tone(name: "Porcelain", base: 0, tint: float3(0.98, 1.0, 1.04)),
        Tone(name: "Fair", base: 1, tint: float3(0.86, 0.94, 1.0)),
        Tone(name: "Light", base: 2, tint: float3(0.9, 0.96, 1.0)),
        Tone(name: "Golden", base: 3, tint: float3(0.86, 0.92, 0.88)),
        Tone(name: "Olive", base: 4, tint: float3(0.7, 0.75, 0.72)),
        Tone(name: "Tan", base: 4, tint: float3(0.56, 0.58, 0.56)),
        Tone(name: "Caramel", base: 5, tint: float3(2.2, 3.2, 3.8)),
        Tone(name: "Bronze", base: 5, tint: float3(1.8, 2.5, 2.9)),
        Tone(name: "Brown", base: 5, tint: float3(1.4, 1.9, 2.2)),
        Tone(name: "Umber", base: 5, tint: float3(1.05, 1.35, 1.5)),
        Tone(name: "Dark", base: 6, tint: float3(1.0, 1.25, 1.4)),
        Tone(name: "Deep", base: 6, tint: float3(0.75, 0.92, 1.02)),
    ]

    struct HairColor {
        let name: String
        /// Linear, as it shows in light.
        let color: float3
    }

    static let hairColors: [HairColor] = [
        HairColor(name: "Black", color: float3(0.011, 0.010, 0.010)),
        HairColor(name: "Dark brown", color: float3(0.026, 0.017, 0.012)),
        HairColor(name: "Brown", color: float3(0.06, 0.034, 0.019)),
        HairColor(name: "Light brown", color: float3(0.12, 0.072, 0.04)),
        HairColor(name: "Dark blonde", color: float3(0.22, 0.15, 0.08)),
        HairColor(name: "Blonde", color: float3(0.42, 0.31, 0.17)),
        HairColor(name: "Auburn", color: float3(0.13, 0.045, 0.02)),
        HairColor(name: "Red", color: float3(0.27, 0.075, 0.03)),
        HairColor(name: "Grey", color: float3(0.11, 0.105, 0.1)),
        HairColor(name: "White", color: float3(0.3, 0.295, 0.285)),
    ]

    var tone: Tone { CharacterLook.tones[Swift.min(Swift.max(skin, 0), CharacterLook.tones.count - 1)] }
    var hairRGB: float3 { CharacterLook.hairColors[Swift.min(Swift.max(hairColor, 0), CharacterLook.hairColors.count - 1)].color }

    // MARK: sending and keeping

    var bytes: [UInt8] {
        var b: [UInt8] = [CharacterLook.version, UInt8(team.rawValue), UInt8(clamping: skin), UInt8(clamping: eyes),
                          UInt8(clamping: hair), UInt8(clamping: hairCut + 1), UInt8(clamping: hairColor), UInt8(clamping: beard),
                          UInt8(headgear.rawValue), UInt8(sliders.count)]
        for v in sliders { b.append(UInt8(bitPattern: Int8(clamping: Int((v * 127).rounded())))) }
        return b
    }

    init() {}

    init?(bytes b: [UInt8]) {
        guard b.count >= 10, b[0] == CharacterLook.version, let t = Team(rawValue: Int(b[1])),
              let h = Headgear(rawValue: Int(b[8])) else { return nil }
        team = t
        skin = Int(b[2]) % CharacterLook.tones.count
        eyes = Int(b[3])
        hair = Int(b[4])
        hairCut = Int(b[5]) - 1
        hairColor = Int(b[6]) % CharacterLook.hairColors.count
        beard = Int(b[7])
        headgear = h
        let n = Int(b[9])
        guard b.count >= 10 + n else { return nil }
        for i in 0..<Swift.min(n, sliders.count) {
            sliders[i] = Float(Int8(bitPattern: b[10 + i])) / 127
        }
    }

    /// The id a soldier wearing this look goes by.
    var id: String { CharacterLook.prefix + bytes.map { String(format: "%02x", $0) }.joined() }

    init?(id: String) {
        guard id.hasPrefix(CharacterLook.prefix) else { return nil }
        let hex = Array(id.utf8.dropFirst(CharacterLook.prefix.count))
        guard hex.count % 2 == 0 else { return nil }
        var b: [UInt8] = []
        b.reserveCapacity(hex.count / 2)
        func nibble(_ c: UInt8) -> UInt8? {
            switch c {
            case 48...57: return c - 48
            case 97...102: return c - 87
            case 65...70: return c - 55
            default: return nil
            }
        }
        var i = 0
        while i < hex.count {
            guard let hi = nibble(hex[i]), let lo = nibble(hex[i + 1]) else { return nil }
            b.append(hi << 4 | lo)
            i += 2
        }
        self.init(bytes: b)
    }

    static func isLook(_ id: String) -> Bool { id.hasPrefix(prefix) }

    /// The side a character fights on, made or from the roster.
    static func team(of id: String) -> Team? {
        if let look = CharacterLook(id: id) { return look.team }
        return CharacterRoster.character(id: id)?.team
    }

    // MARK: starting points

    static func preset(_ name: String, team: Team, _ build: (inout CharacterLook) -> Void) -> (String, CharacterLook) {
        var l = CharacterLook()
        l.team = team
        build(&l)
        return (name, l)
    }

    /// Faces to start from: one or two per kind of soldier, each a different heritage and age.
    static let presets: [(String, CharacterLook)] = [
        preset("Veteran", team: .attackers) { l in
            l.skin = 2; l.eyes = 6; l.hair = 4; l.hairColor = 8; l.beard = 3
            l["age"] = 0.7; l["european"] = 0.6; l["build"] = 0.4; l["weight"] = 0.3
            l["jaw"] = 0.5; l["chin_jut"] = 0.4; l["nose_bridge"] = 0.6; l["eye_bags"] = 0.6; l["brow_ridge"] = 0.4
        },
        preset("Raider", team: .attackers) { l in
            l.skin = 4; l.eyes = 0; l.hair = 3; l.hairColor = 0; l.beard = 2
            l["build"] = 0.7; l["jaw"] = 0.7; l["head_shape"] = 0.6; l["cheekbones"] = 0.5; l["nose_width"] = 0.3
        },
        preset("Scout", team: .attackers) { l in
            l.skin = 8; l.eyes = 1; l.hair = 2; l.hairCut = 2; l.hairColor = 1; l.beard = 0; l.headgear = .bare
            l["feminine"] = 1; l["african"] = 0.7; l["build"] = -0.2; l["weight"] = -0.3; l["cheekbones"] = 0.5
            l["lips"] = 0.3; l["chin_width"] = -0.3
        },
        preset("Sapper", team: .attackers) { l in
            l.skin = 6; l.eyes = 0; l.hair = 1; l.hairColor = 0; l.beard = 4
            l["asian"] = 0.7; l["age"] = 0.35; l["weight"] = 0.4; l["cheeks"] = 0.4; l["eye_tilt"] = 0.3; l["chin_length"] = -0.3
        },
        preset("Anchor", team: .defenders) { l in
            l.skin = 1; l.eyes = 5; l.hair = 2; l.hairColor = 3; l.beard = 1
            l["age"] = 0.45; l["build"] = 0.5; l["chin_jut"] = 0.6; l["nose_bridge"] = 0.5; l["cheekbones"] = 0.5
        },
        preset("Medic", team: .defenders) { l in
            l.skin = 3; l.eyes = 0; l.hair = 2; l.hairCut = 1; l.hairColor = 1; l.beard = 0; l.headgear = .helmet
            l["feminine"] = 1; l["asian"] = 0.8; l["weight"] = -0.2; l["chin_width"] = -0.3; l["nose_width"] = -0.2; l["lids"] = 0.3
        },
        preset("Marksman", team: .defenders) { l in
            l.skin = 10; l.eyes = 0; l.hair = 1; l.hairColor = 8; l.beard = 5
            l["african"] = 0.8; l["age"] = 0.8; l["weight"] = -0.4; l["cheeks"] = -0.5; l["head_shape"] = -0.4; l["chin_length"] = 0.4
        },
        preset("Point", team: .defenders) { l in
            l.skin = 5; l.eyes = 2; l.hair = 3; l.hairColor = 2; l.beard = 2
            l["build"] = 0.6; l["jaw"] = 0.4; l["mouth_width"] = 0.2; l["brow_height"] = -0.3; l["nose_tip"] = -0.2
        },
    ]

    /// Someone new, every choice and slider at random but none far out.
    static func random<G: RandomNumberGenerator>(team: Team, using rng: inout G) -> CharacterLook {
        var l = CharacterLook()
        l.team = team
        l.skin = Int.random(in: 0..<tones.count, using: &rng)
        l.eyes = Int.random(in: 0..<8, using: &rng)
        l.hair = Int.random(in: 0..<5, using: &rng)
        l.hairColor = Int.random(in: 0..<8, using: &rng)
        l.beard = Int.random(in: 0..<6, using: &rng)
        l.headgear = Headgear.allCases.randomElement(using: &rng)!
        let feminine = Bool.random(using: &rng)
        if feminine {
            l["feminine"] = Float.random(in: 0.8...1, using: &rng)
            l.beard = 0
        }
        if l.headgear == .bare && Int.random(in: 0..<3, using: &rng) > 0 { l.hairCut = Int.random(in: 0..<5, using: &rng) }
        let heritage = ["african", "asian", "european"].randomElement(using: &rng)!
        l[heritage] = Float.random(in: 0.3...0.9, using: &rng)
        for id in sliderIDs where !oneWay.contains(id) {
            l[id] = Float.random(in: -0.6...0.6, using: &rng) * Float.random(in: 0...1, using: &rng)
        }
        l["age"] = Float.random(in: -0.6...0.8, using: &rng)
        return l
    }
}
