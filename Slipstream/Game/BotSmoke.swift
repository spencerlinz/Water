import simd

// Bots and smoke grenades (`Smoke.swift`): a cloud between a downed squadmate and whoever can see them before going in
// for the revive, or between itself and the one shooting it when it is getting out of a fight it is losing. Only the
// bots that think ahead do it, and not every time.

extension BotBrain {
    /// How long after throwing one before it thinks of another.
    static let smokeEvery: Float = 12

    /// Throws a smoke now when there is something to cover.
    func smokeCover(_ g: Game, cmd: inout UserCmd, engaged: Bool, dt: Float) {
        smokeT -= dt
        guard me.smokes > 0, smokeT <= 0, strategy >= 2, me.alive, !me.kit.downed, !me.kit.suit, me.mechID == nil,
              g.royale?.zombies == nil, me.throwT <= 0, me.reloadT <= 0, !cmd.grenade, !cmd.flash,
              let t = target, t.alive, !t.kit.downed, hasLOS || lastSeenAge < 3,
              let landing = smokeSpot(g, from: t, engaged: engaged) else { return }
        // Thought of: whether it does or not, not again for a moment.
        smokeT = 1.5
        guard Int.random(in: 0..<(strategy >= 3 ? 2 : 3), using: &simRandom) == 0, g.canLob(me, at: landing, gentle: true) else { return }
        smokeT = BotBrain.smokeEvery
        me.grenadeTarget = landing
        cmd.smoke = true
    }

    /// Where a smoke would cover what needs covering, if anything does.
    func smokeSpot(_ g: Game, from t: Soldier, engaged: Bool) -> float3? {
        let w = g.world
        // A squadmate down that this bot is on its way to, not far off, where the enemy can see them or it: the cloud a
        // little in front of them, on the enemy's side.
        if g.mode == .royale, let mate = downedMateToRevive(g), length(mate.pos - me.pos) < 16,
           w.canSee(t.eye, mate.chest) || w.canSee(t.eye, me.chest) {
            let off = float2(t.pos.x - mate.pos.x, t.pos.z - mate.pos.z)
            guard length(off) > 7 else { return nil }
            let dir = off / length(off)
            return mate.pos + float3(dir.x, 0, dir.y) * 2.2
        }
        // Hurt in a fight and getting out of it (in a royale, off to cover to heal, `BotCare.swift`; in a 5v5 match, where
        // nobody heals, losing a fight at range and breaking it off): between itself and them, a few steps out.
        let leaving = g.mode == .royale ? coverSpot != nil && me.health <= BotBrain.coverHealth : me.health <= 60
        guard engaged, leaving else { return nil }
        let off = float2(t.pos.x - me.pos.x, t.pos.z - me.pos.z)
        let d = length(off)
        guard d > 8 && d < 40 else { return nil }
        let dir = off / d
        return me.pos + float3(dir.x, 0, dir.y) * Swift.min(4, d * 0.35)
    }
}
