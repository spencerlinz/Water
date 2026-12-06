import Foundation
import simd

/// How one of the dead looks and carries itself, made the way the character creator makes the living: a made face and
/// build to start from (`Zombies.bodies`), then how far gone it is, from someone you might pass in the street (a little
/// pale, upright, clothes whole) to far gone (grey-green and veined, eyes clouded, blood down its front, hunched and
/// twitching); how torn and bloodied it is; the clothes it died in, or a soldier's uniform and kit; a hand or an arm it
/// has lost; a leg it drags; how it holds its head and its arms.
///
/// Each kind has its own run of them. Rotters are anyone, every way gone, a third of them missing something. Runners are
/// the freshly dead, young and lean, bloodied but hardly turned, arms flailing. Brutes are big, bloated and far gone.
/// Lurkers look nearly alive: upright, quiet, clothes whole, a little grey, the odd twitch.
///
/// The same on every Mac: made from the match's seed and the dead's place in the pool (`Zombies.look`). Drawn by
/// `zombieSurface` in the shaders (`ZombieDraw`) and posed in `PresenterZombies.swift`.
struct ZombieLook: Equatable {
    enum Missing: UInt8, CaseIterable {
        case none, leftHand, rightHand, leftForearm, rightForearm, leftArm, rightArm
        var name: String {
            switch self {
            case .none: return "whole"
            case .leftHand: return "no left hand"
            case .rightHand: return "no right hand"
            case .leftForearm: return "no left forearm"
            case .rightForearm: return "no right forearm"
            case .leftArm: return "no left arm"
            case .rightArm: return "no right arm"
            }
        }
        /// Which side has lost something: -1 left, 1 right, 0 neither.
        var side: Float {
            switch self {
            case .none: return 0
            case .leftHand, .leftForearm, .leftArm: return -1
            case .rightHand, .rightForearm, .rightArm: return 1
            }
        }
    }

    /// How it holds its arms as it comes.
    enum Arms: UInt8, CaseIterable {
        /// Both out ahead, grasping.
        case reach
        /// Hanging, swinging loose with its steps.
        case hang
        /// Thrown about as it runs.
        case flail
        /// One clutched to a wound in its stomach, the other reaching.
        case clutch
        /// One up and out toward whoever it is after, the other hanging.
        case one
        var name: String {
            switch self {
            case .reach: return "reaching"
            case .hang: return "arms hanging"
            case .flail: return "flailing"
            case .clutch: return "clutching a wound"
            case .one: return "one arm out"
            }
        }
    }

    /// Which of `Zombies.bodies` it was made from.
    var body: Int
    /// How far gone, 0..1.
    var decay: Float
    /// How torn and bloodied, 0..1.
    var wounds: Float
    /// Where on it the wounds and blotches fall.
    var seed: Float
    /// The clothes it died in (linear colours), and the shirt's pattern: 0 plain, 1 checked, 2 striped.
    var shirt: float3
    var trousers: float3
    var pattern: Int
    /// Still in a soldier's uniform and kit, which keep their own colours.
    var soldier: Bool
    var missing: Missing
    /// The leg it drags: -1 its left, 1 its right, by how badly; 0 neither.
    var limp: Float
    /// How far it is bent forward, radians.
    var hunch: Float
    /// How far its head lolls to one side, radians (negative to its left).
    var tilt: Float
    var arms: Arms
    /// How often it jerks and shudders, 0..1.
    var twitch: Float
    /// How big it stands.
    var scale: Float

    /// The shirts the dead died in: (colour, pattern).
    static let shirts: [(float3, Int)] = [
        (float3(0.62, 0.62, 0.58), 0),     // white, gone grey
        (float3(0.3, 0.3, 0.3), 0),        // grey
        (float3(0.42, 0.06, 0.05), 1),     // red check
        (float3(0.08, 0.14, 0.32), 1),     // blue check
        (float3(0.1, 0.22, 0.09), 1),      // green check
        (float3(0.04, 0.06, 0.15), 0),     // navy
        (float3(0.26, 0.16, 0.08), 0),     // brown
        (float3(0.5, 0.36, 0.07), 0),      // mustard
        (float3(0.035, 0.035, 0.035), 0),  // black
        (float3(0.75, 0.3, 0.04), 0),      // high-visibility orange: a road crew's
        (float3(0.55, 0.55, 0.55), 2),     // striped
        (float3(0.5, 0.24, 0.3), 0),       // pink
        (float3(0.16, 0.22, 0.3), 0),      // faded blue
        (float3(0.32, 0.04, 0.06), 0),     // maroon
    ]
    static let trousersColours: [float3] = [
        float3(0.08, 0.12, 0.22),   // jeans
        float3(0.04, 0.055, 0.1),   // dark jeans
        float3(0.33, 0.27, 0.17),   // khaki
        float3(0.025, 0.025, 0.025), // black
        float3(0.17, 0.17, 0.17),   // grey
        float3(0.2, 0.12, 0.06),    // brown cord
        float3(0.15, 0.17, 0.08),   // olive
    ]

    static func make(kind: ZombieKind, slot: Int, seed: UInt64) -> ZombieLook {
        var r = SeededRandom(seed: seed ^ (UInt64(slot + 1) &* 0xD6E8_FEB8_6659_FD93) ^ 0x2071_B1E5)
        let (shirt, pattern) = shirts[r.int(shirts.count)]
        var look = ZombieLook(body: 0, decay: 0.5, wounds: 0.5, seed: r.float() * 40, shirt: shirt * r.range(0.8, 1.15),
                              trousers: trousersColours[r.int(trousersColours.count)] * r.range(0.85, 1.15), pattern: pattern,
                              soldier: false, missing: .none, limp: 0, hunch: 0.2, tilt: 0, arms: .hang, twitch: 0,
                              scale: kind.scale)
        func side() -> Float { r.float() < 0.5 ? -1 : 1 }
        switch kind {
        case .rotter:
            look.body = r.int(Zombies.everyday + Zombies.soldiers)
            look.soldier = look.body >= Zombies.everyday
            look.decay = r.range(0.35, 1)
            look.wounds = r.range(0.2, 0.9)
            if r.float() < 0.34 {
                look.missing = [.leftHand, .rightHand, .leftForearm, .rightForearm, .leftArm, .rightArm][r.int(6)]
            }
            if r.float() < 0.4 { look.limp = side() * r.range(0.35, 1) }
            look.hunch = r.range(0.1, 0.45) * (0.5 + 0.5 * look.decay)
            look.tilt = side() * r.range(0.05, 0.45)
            let pick = r.float()
            look.arms = pick < 0.34 ? .reach : pick < 0.62 ? .hang : pick < 0.84 ? .one : .clutch
            look.twitch = look.decay * r.range(0.2, 0.9)
        case .runner:
            look.body = Zombies.everyday + Zombies.soldiers + r.int(Zombies.runners)
            look.decay = r.range(0.08, 0.4)
            look.wounds = r.range(0.35, 0.85)
            if r.float() < 0.12 { look.missing = r.float() < 0.5 ? .leftHand : .rightHand }
            look.hunch = r.range(0.2, 0.36)
            look.tilt = side() * r.range(0, 0.18)
            look.arms = .flail
            look.twitch = r.range(0.5, 1)
        case .brute:
            look.body = Zombies.everyday + Zombies.soldiers + Zombies.runners + r.int(Zombies.brutes)
            look.decay = r.range(0.6, 1)
            look.wounds = r.range(0.5, 1)
            if r.float() < 0.15 { look.missing = r.float() < 0.5 ? .leftHand : .rightHand }
            if r.float() < 0.25 { look.limp = side() * r.range(0.2, 0.5) }
            look.hunch = r.range(0.3, 0.5)
            look.tilt = side() * r.range(0.05, 0.25)
            look.arms = r.float() < 0.6 ? .hang : .one
            look.twitch = r.range(0.1, 0.3)
        case .lurker:
            look.body = r.float() < 0.25 ? Zombies.bodies.count - 1 : r.int(Zombies.everyday)
            look.decay = r.range(0.05, 0.28)
            look.wounds = r.range(0.05, 0.35)
            look.hunch = r.range(0, 0.08)
            look.tilt = side() * r.range(0, 0.14)
            look.arms = .hang
            look.twitch = r.range(0.05, 0.22)
        }
        return look
    }

    /// The bits of the joints it has lost and every joint below them (`DrawUniforms.zombieCut`), on a skeleton by its
    /// joints' names and parents.
    func cut(names: [String], parents: [Int]) -> SIMD2<UInt32> {
        let from: String
        switch missing {
        case .none: return .zero
        case .leftHand: from = "LeftHand"
        case .rightHand: from = "RightHand"
        case .leftForearm: from = "LeftForeArm"
        case .rightForearm: from = "RightForeArm"
        case .leftArm: from = "LeftArm"
        case .rightArm: from = "RightArm"
        }
        guard let root = names.firstIndex(of: from) else { return .zero }
        var bits = SIMD2<UInt32>(0, 0)
        for j in names.indices where j < 64 {
            var k = j
            while k >= 0 && k != root { k = parents[k] }
            if k == root {
                if j < 32 { bits.x |= 1 << UInt32(j) } else { bits.y |= 1 << UInt32(j - 32) }
            }
        }
        return bits
    }

    var draw: ZombieDraw {
        ZombieDraw(look: float4(Swift.max(decay, 0.02), seed, wounds, 0), shirt: float4(shirt, soldier ? 1 : 0),
                   legs: float4(soldier ? float3(0.2, 0.2, 0.2) : trousers, Float(pattern)), cut: .zero, bareKit: !soldier)
    }

    var summary: String {
        String(format: "decay %.2f, wounds %.2f, %@, %@, limp %.2f, hunch %.2f, %@", decay, wounds, soldier ? "a soldier" : "clothes",
               missing.name, limp, hunch, arms.name)
    }
}

extension Zombies {
    /// How many of `bodies` are of each sort, in order.
    static let everyday = 9, soldiers = 2, runners = 2, brutes = 2
    /// The faces and builds the dead are made from, once: anyone (old and young, heavy and thin), two soldiers in their
    /// helmets, two lean young runners, two big brutes, and one more ordinary face for the lurkers. Sixteen, so that with
    /// a full squad's own the rig keeps them all built (`HumanRig`'s forty).
    static let bodies: [String] = {
        var rng = SeededRandom(seed: 0x0DEA_D5)
        var out: [String] = []
        let count = everyday + soldiers + runners + brutes + 1
        for k in 0..<count {
            var g = SeededGenerator(seed: rng.next())
            var l = CharacterLook.random(team: k % 2 == 0 ? .attackers : .defenders, using: &g)
            l.headgear = .bare
            switch k {
            case everyday..<(everyday + soldiers):
                l.headgear = k == everyday ? .helmet : .helmetAndHeadset
                l["age"] = rng.range(-0.4, 0.3)
            case (everyday + soldiers)..<(everyday + soldiers + runners):
                l["age"] = rng.range(-0.8, -0.35)
                l["weight"] = rng.range(-0.75, -0.4)
                l["build"] = rng.range(0.1, 0.5)
            case (everyday + soldiers + runners)..<(count - 1):
                l["feminine"] = 0
                l.beard = 1 + rng.int(4)
                l["build"] = rng.range(0.85, 1)
                l["weight"] = rng.range(0.6, 1)
                l["age"] = rng.range(-0.1, 0.4)
                l.hairCut = -1
            default:
                l["age"] = rng.range(-0.5, 1)
                l["weight"] = rng.range(-0.6, 0.9)
            }
            if l.headgear == .bare && l.hairCut < 0 && rng.float() < 0.3 { l.hairCut = rng.int(5) }
            // Greyer hair on the old.
            if l["age"] > 0.55 { l.hairColor = rng.float() < 0.5 ? 8 : 9 }
            out.append(l.id)
        }
        return out
    }()

    /// The look of the dead in a place in the pool, in a match.
    static func look(slot: Int, seed: UInt64) -> ZombieLook { ZombieLook.make(kind: kind(ofSlot: slot), slot: slot, seed: seed) }
}
