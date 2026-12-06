import Foundation
import simd

// Squad bots in zombie mode (`Zombies.swift`). They fight the dead as they would anyone, from where they hold rather
// than chasing them into the trees: round the squad's anchor (the first person in the squad who is up, or the lodge's
// yard), each at a place of its own facing out, so the circle covers every side. They loot only close to the anchor
// (further in a breather than in a wave), revive and buy as in a royale, and back off from any of the dead that gets
// within a few steps while they shoot.

extension BotBrain {
    /// Where the squad holds: by the first person in it who is up, or at the camp.
    func zombieAnchor(_ g: Game, _ z: ZombieState) -> float3 {
        if let lead = g.soldiers.first(where: { !$0.npc && $0.alive && !$0.kit.downed && g.isHuman($0) && $0 !== me }) { return lead.pos }
        return z.camp
    }

    /// How far from the anchor a bot goes for loot: further in a breather.
    func zombieLeash(_ z: ZombieState) -> Float { z.phase == .wave ? 22 : 48 }

    /// Whether a bot may go for a piece of loot: near enough the anchor.
    func zombieMayLoot(_ g: Game, _ z: ZombieState, _ item: LootItem) -> Bool {
        let a = zombieAnchor(g, z)
        return length(float2(item.pos.x - a.x, item.pos.z - a.z)) < zombieLeash(z)
    }

    /// Nothing else to do: its place round the anchor, looking out.
    func zombieHold(_ g: Game, _ z: ZombieState, mind: inout RoyaleMind, dt: Float) -> (float3?, float3?, Bool) {
        let a = zombieAnchor(g, z)
        let mates = g.soldiers.filter { !$0.npc && !g.isHuman($0) }
        let k = mates.firstIndex { $0 === me } ?? me.id
        // Round the anchor on rings of eight, by its place among the bots.
        let ring = Float(k / 8), slot = Float(k % 8) + ring * 0.5
        let angle = slot * (2 * .pi / 8) + 0.3
        let r: Float = 4 + ring * 2.5
        let out = float3(cos(angle), 0, sin(angle))
        var spot = a + out * r
        spot.y = a.y
        let close = length(float2(spot.x - me.pos.x, spot.z - me.pos.z)) < 1.4
        // Looking out past its place, sweeping a little either way.
        let sweep = sin(g.time * 0.35 + Float(me.id) * 1.3) * 0.6
        let look = float3(cos(angle + sweep), 0, sin(angle + sweep))
        note(close ? "zombie-hold" : "zombie-to-place", dt)
        mind.exactGoal = false
        return (spot, me.eye + look * 12, close)
    }

    /// In a fight: one of the dead within a few steps is backed away from as it is shot, unless the way back is blocked.
    func zombieKite(_ g: Game, _ z: ZombieState, desiredMove: inout float2) {
        var near: Soldier?
        var nearest: Float = 6.5
        for s in g.soldiers where s.alive && s.zombie != nil {
            let d = length(float2(s.pos.x - me.pos.x, s.pos.z - me.pos.z))
            if d < nearest && abs(s.pos.y - me.pos.y) < 2 {
                nearest = d
                near = s
            }
        }
        guard let threat = near else { return }
        var away = float2(me.pos.x - threat.pos.x, me.pos.z - threat.pos.z)
        guard length_squared(away) > 1e-4 else { return }
        away = normalize(away)
        // Not into a wall: try straight back, then back and to either side.
        let side = float2(-away.y, away.x)
        for dir in [away, normalize(away + side * 0.8), normalize(away - side * 0.8)] {
            let to = me.pos + float3(dir.x, 0, dir.y) * 1.6
            if g.world.lineOfSight(me.pos + float3(0, 0.6, 0), to + float3(0, 0.6, 0)) {
                desiredMove = dir
                return
            }
        }
    }
}
