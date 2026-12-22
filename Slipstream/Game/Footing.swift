import Foundation
import simd

/// What a boot comes down on, as far as it can be heard.
enum Footing: UInt8, CaseIterable {
    /// Road, floor, stone, earth: anything that isn't one of the rest.
    case hard
    /// A container, a catwalk, a car: sheet or plate that rings.
    case metal
    /// A crate, a deck, a tree lying over: hollow.
    case wood
    /// What is left of a building: loose, and it shifts.
    case rubble

    /// The footstep on it, by name (`AudioSystem.buffers`).
    var sound: String { self == .hard ? "step" : "step.\(self)" }
}

extension Game {
    /// What is under a pair of boots at `p`: the highest thing solid that holds them up there, by however little of them.
    func footing(at p: float3) -> Footing {
        let r = Body.halfWidth
        var top = (world.terrain?.height(p.x, p.z) ?? 0) + 0.02
        var on: Int?
        world.eachSolidIndex(x0: p.x - r, x1: p.x + r, z0: p.z - r, z1: p.z + r) { i in
            let s = world.solids[i]
            guard s.max.y > top, s.max.y > p.y - 0.3, s.max.y < p.y + 0.15,
                  p.x + r > s.min.x, p.x - r < s.max.x, p.z + r > s.min.z, p.z - r < s.max.z else { return }
            top = s.max.y
            on = i
        }
        guard let i = on else { return .hard }
        if world.solidMetal[i] { return .metal }
        switch world.solidTags[i] {
        case SolidTag.rubble: return .rubble
        case SolidTag.tree: return .wood
        case SolidTag.piece: return pieceFooting(at: p)
        default: return .hard
        }
    }

    /// What the crate, boxcar or barrier out in the open under `p` is made of.
    private func pieceFooting(at p: float3) -> Footing {
        guard let st = map.city?.structure else { return .hard }
        let r: Float = 0.3
        let down = world.damage.current.down
        for b in st.buildings(near: AABB(min: p - r, max: p + r)) where st.buildings[Int(b)].piece {
            let id = st.buildings[Int(b)].foundation + 1
            let at = st.bounds(id)
            guard !down.contains(id), p.x > at.min.x - r, p.x < at.max.x + r, p.z > at.min.z - r, p.z < at.max.z + r else { continue }
            switch PieceSound(st.material(id)) {
            case .wood: return .wood
            case .metal: return .metal
            case .stone, .glass: return .hard
            }
        }
        return .hard
    }

    /// A boot coming down, heard by whoever is near and, through the host, on everyone else's Mac, on what it comes down on
    /// there. Never two in the time of one: going up stairs, a foot for each would be a rattle.
    func footfall(_ s: Soldier) {
        // The dead's footfalls are their own, made on every Mac from where they go (`ZombieNoise.swift`).
        guard !replayingPrediction, s.zombie == nil, s.sinceFoot > Move.footGap else { return }
        s.sinceFoot = 0
        onSound?(.step(s.pos, on: footing(at: s.pos), own: s === player))
        effects.addStep(at: s.pos, size: 0.07, strength: saturate(length(float2(s.vel.x, s.vel.z)) / 6))
        onNetEvent?(.step(soldier: UInt8(clamping: s.id)))
    }
}
