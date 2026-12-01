import simd

// Who the dead watch in a battle royale. Their own squad while any of it is alive; once it is out, the squad that wiped
// it out; once that one is out too, the squad that wiped *them* out, and so on down the line. Nobody else, and no free
// camera. It goes by squad (`Soldier.squad`), never by the colour a character wears (`Soldier.team`).
//
// The host notes each kill as it makes it (`royaleDeath`); a client notes the same kills as their events arrive, so
// both keep the same `RoyaleState.wipedBy` without anything more on the wire.

extension Game {
    /// A squad member was killed by `killer`: their squad is noted as last hit by the killer's. Only a kill by someone in
    /// another squad counts; anything else leaves it as it was.
    func noteRoyaleKill(_ v: Soldier, by killer: Soldier?) {
        guard let r = royale, !v.npc, let k = killer, !k.npc, k.squad != v.squad else { return }
        r.wipedBy[v.squad] = k.squad
    }

    /// Whether anyone in `squad` is still alive (down counts: they can still be got up).
    func royaleSquadIn(_ squad: Int) -> Bool {
        soldiers.contains { $0.squad == squad && $0.alive && !$0.npc }
    }

    /// The squad whose living members `squad`'s dead may watch: their own while it is in, then down the line of who
    /// wiped out whom to the first squad still in. Where the line gives out (nobody is credited with a squad: the ring
    /// took it; or it loops back to a squad already out), the squad still in nearest `near`. Nil once nobody is left.
    func royaleWatchedSquad(from squad: Int, near: float3) -> Int? {
        guard let r = royale else { return nil }
        var at = squad
        var seen: Set<Int> = []
        while seen.insert(at).inserted {
            if royaleSquadIn(at) { return at }
            guard let next = r.wipedBy[at] else { break }
            at = next
        }
        return soldiers.filter { $0.alive && !$0.npc }.min { length_squared($0.pos - near) < length_squared($1.pos - near) }?.squad
    }

    /// Everyone the dead of `squad` may watch now, in roster order: the living of the squad they follow.
    func royaleWatchable(for squad: Int, near: float3) -> [Soldier] {
        guard let w = royaleWatchedSquad(from: squad, near: near) else { return [] }
        return soldiers.filter { $0.squad == w && $0.alive && !$0.npc }
    }
}
