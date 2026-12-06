import simd

/// How one of the dead is drawn over the made character it was built from (`Game/ZombieLook.swift`, `scene_fs`'s
/// `zombieSurface`): how far gone it is, its wounds, the clothes it died in and the joints it has lost.
struct ZombieDraw {
    /// x how far gone (above 0), y where its wounds fall, z how torn and bloodied it is; w is set per part.
    var look: float4
    /// rgb the shirt; a 1 to keep the uniform's own print.
    var shirt: float4
    /// rgb the trousers; a the shirt's pattern.
    var legs: float4
    /// The joints left off it, a bit each.
    var cut: SIMD2<UInt32>
    /// Its vest, pouches and pack left off (everyone but a dead soldier).
    var bareKit: Bool

    /// Which part of the made character a piece is, as `zombieSurface` tells them apart.
    static func part(_ p: OutfitPart) -> Float {
        switch p.kind {
        case "skin": return 1
        case "eyes": return 2
        case "boots": return 4
        case "soft", "hard": return 5
        default: return p.kind.hasPrefix("hair") ? 3 : 0
        }
    }

    /// Whether a piece is left off: the kit, on all but a dead soldier.
    func hides(_ p: OutfitPart) -> Bool { bareKit && p.name == "base" && (p.kind == "soft" || p.kind == "hard") }

    func apply(to u: inout DrawUniforms, part: OutfitPart) {
        u.zombie = float4(look.x, look.y, look.z, ZombieDraw.part(part))
        u.zombieShirt = shirt
        u.zombieLegs = legs
        u.zombieCut = SIMD4<UInt32>(cut.x, cut.y, 0, 0)
    }
}

extension DrawUniforms {
    /// Everything but the dead's own (`ZombieDraw`), which is zero.
    init(model: float4x4, tint: float4, baked: float4, metallic: Float, roughness: Float, useBaked: Float, normalStrength: Float,
         alphaCut: Float, specular: Float, viewModel: Float, subsurface: Float, rim: float4, hair: float4, hairChain: float4) {
        self.init()
        self.model = model
        self.tint = tint
        self.baked = baked
        self.metallic = metallic
        self.roughness = roughness
        self.useBaked = useBaked
        self.normalStrength = normalStrength
        self.alphaCut = alphaCut
        self.specular = specular
        self.viewModel = viewModel
        self.subsurface = subsurface
        self.rim = rim
        self.hair = hair
        self.hairChain = hairChain
    }
}
