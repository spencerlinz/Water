import Foundation
import simd

// A mech that can't get free.
//
// Two ways out:
//  - Wedged into something big (it walked off a ledge whose wall it now overlaps, or came down out of the air beside a
//    building), it slides out by itself, the shortest way, `pushOutSpeed` metres a second (`mechPushOut`, from
//    `moveMech`). Its feet find the ground over half its breadth while walls are looked for over all of it, so a ledge
//    higher than its step can leave it standing part way into the wall it came off.
//  - Penned in (down in a hole it can't climb out of, boxed in between buildings) or caught on something however it
//    turns: once its pilot has pushed it for `stuckShow` seconds and it hasn't gone anywhere, the HUD says STUCK? HOLD
//    (Crouch) TO BREAK FREE. Held for `freeTime`, it hops out on its thrusters, an arc over what pens it in, down onto
//    the nearest open ground it couldn't have walked to; if it isn't penned in at all, a few metres off where there is
//    room to turn (`breakFree`, the hop in `MechStates.swift`). The host does it; the pilot's own Mac shows the hold
//    filling as it goes, and the hop where the host has it.

extension Mech {
    static let pushOutSpeed: Float = 6
    /// Pushed this long without getting further than `stuckRoam` from where it was, it is stuck.
    static let stuckShow: Float = 2
    static let stuckRoam: Float = 3
    static let freeTime: Float = 1.2
    /// The search for open ground: squares this wide, out to this far each way.
    static let freeCell: Float = 2
    static let freeReach: Float = 40
}

extension Game {
    /// Which way and how far across a mech standing at `p` has to go to be out of everything big it is in (nil when it is
    /// in nothing): the shortest way out of the solid it is deepest in.
    func mechPushOut(_ p: float3, _ sp: Mech.Spec) -> float3? {
        let r = sp.radius
        let box = AABB(min: p + float3(-r, Mech.step, -r), max: p + float3(r, sp.height, r))
        // Out the edge of the map is no way out: those ways only when there is no other.
        func inside(_ q: float3) -> Bool {
            guard let k = world.keepIn else { return true }
            return q.x - r >= k.min.x && q.x + r <= k.max.x && q.z - r >= k.min.z && q.z + r <= k.max.z
        }
        var best: float3?
        world.eachSolidIndex(x0: box.min.x, x1: box.max.x, z0: box.min.z, z1: box.max.z) { i in
            let s = world.solids[i]
            guard world.solidTags[i] != SolidTag.tree, world.solidTags[i] != SolidTag.rubble, world.solidTags[i] != SolidTag.piece, s.overlaps(box),
                  Swift.max(s.max.x - s.min.x, s.max.z - s.min.z) >= Mech.trample else { return }
            // Just clear of it, each of the four ways.
            let ways = [float3(s.min.x - r - 0.03 - p.x, 0, 0), float3(s.max.x + r + 0.03 - p.x, 0, 0),
                        float3(0, 0, s.min.z - r - 0.03 - p.z), float3(0, 0, s.max.z + r + 0.03 - p.z)]
            let open = ways.filter { inside(p + $0) }
            let out = (open.isEmpty ? ways : open).min { length($0) < length($1) }!
            if best.map({ length(out) > length($0) }) ?? true { best = out }
        }
        return best
    }

    /// Each step its pilot drives it: how long they have pushed it without it getting anywhere (`stuckT`: it stays
    /// within `stuckRoam` of where it was, `stuckAt`, so sliding back and forth between two walls is still stuck), and
    /// how long they have held Crouch since (`freeT`), which on the host breaks it free when it is long enough. Played on
    /// again by a client, nothing here counts again.
    func noteStuck(_ m: Mech, cmd: UserCmd, wish: float2, ready: Bool, dt: Float) {
        guard !replayingPrediction else { return }
        guard !m.aloft, m.landed else {
            m.stuckT = 0
            m.stuckAt = nil
            m.freeT = 0
            return
        }
        let at = m.stuckAt ?? m.pos
        if length(float2(m.pos.x - at.x, m.pos.z - at.z)) > Mech.stuckRoam {
            m.stuckAt = m.pos
            m.stuckT = 0
        } else {
            m.stuckAt = at
            if ready && length(wish) > 0.3 && m.dashT <= 0 && m.rollT <= 0 { m.stuckT += dt }
        }
        guard m.stuckT >= Mech.stuckShow, cmd.crouch else {
            m.freeT = 0
            return
        }
        m.freeT = Swift.min(Mech.freeTime, m.freeT + dt)
        if m.freeT >= Mech.freeTime && role != .client { breakFree(m) }
    }

    /// Hops a stuck mech out on its thrusters (`startHop`), over what pens it in, down where `freeSpot` says; where no
    /// arc clears it, sets it down a little above there, to drop onto it. On the host.
    @discardableResult
    func breakFree(_ m: Mech) -> Bool {
        m.freeT = 0
        guard let to = freeSpot(for: m) else { return false }
        m.stuckT = 0
        m.stuckAt = nil
        m.dashT = 0
        var from = m.pos
        if !startHop(m, to: to) {
            m.pos = to + float3(0, 1.5, 0)
            m.vel = .zero
            from = to
        }
        let own = m.pilot != nil && m.pilot == player?.id
        let top = from + float3(0, Mech.size * 2, 0)
        onSound?(m.isSylvara ? .sylvaraJet(top, own: own, burst: true) : .mechDash(top, own: own))
        return true
    }

    /// Where a stuck mech should go. The ground it could walk to from where it stands is found first, a square at a time
    /// out to `freeReach` (a step up no higher than it steps, any way down, never into anything big, never out of its
    /// hex in Mech Royale). Penned in (that ground never reaches the edge of the search), the nearest open ground outside
    /// it: standing clear, with room round it. Not penned in, the roomiest of what it could walk to a few metres off. Nil
    /// when there is nowhere.
    func freeSpot(for m: Mech) -> float3? {
        let sp = m.spec
        let c = Mech.freeCell
        let n = Int(Mech.freeReach / c)
        let side = 2 * n + 1
        func index(_ i: Int, _ j: Int) -> Int { (i + n) * side + (j + n) }
        func spot(_ i: Int, _ j: Int, from y: Float) -> float3 {
            let q = m.pos + float3(Float(i) * c, 0, Float(j) * c)
            return float3(q.x, mechGround(float3(q.x, y, q.z)), q.z)
        }
        // Standing there would be allowed: out of everything big, and in its hex.
        func allowed(_ q: float3) -> Bool {
            if mechBlocked(q, sp) { return false }
            if let hx = royale?.hexes {
                // In its own hex or one open to it, and not up against a hex wall. Asked of `hexKeepMech` as if it
                // were there, then put back as it was: the asking moves nothing.
                guard let h = hx.board.hex(at: float2(q.x, q.z)) else { return false }
                let home = hx.mechHex[m.id], vel = m.vel
                if let home, h != home, !hx.passable(from: home, to: h) { return false }
                var kept = q
                hexKeepMech(m, &kept, hx)
                hx.mechHex[m.id] = home
                m.vel = vel
                if length(float2(kept.x - q.x, kept.z - q.z)) > 0.05 { return false }
            }
            return true
        }
        // The squares it could walk to, and the ground in each.
        var reached = [Float?](repeating: nil, count: side * side)
        reached[index(0, 0)] = m.pos.y
        var queue = [(0, 0)]
        var head = 0
        var escapes = false
        let around = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)]
        while head < queue.count {
            let (i, j) = queue[head]
            head += 1
            let y = reached[index(i, j)]!
            for (di, dj) in around {
                let a = i + di, b = j + dj
                guard abs(a) <= n, abs(b) <= n, reached[index(a, b)] == nil else { continue }
                let q = spot(a, b, from: y)
                guard q.y <= y + Mech.step + 0.05, allowed(q) else { continue }
                reached[index(a, b)] = q.y
                queue.append((a, b))
                if abs(a) == n || abs(b) == n { escapes = true }
            }
        }
        var best: (q: float3, score: Float)?
        for i in -n...n {
            for j in -n...n {
                let d = Float(i * i + j * j).squareRoot() * c
                if escapes {
                    // Not penned in: somewhere it could walk to, a few metres off, with the most room round it.
                    guard d >= 4, d <= 10, let y = reached[index(i, j)] else { continue }
                    let q = float3(m.pos.x + Float(i) * c, y, m.pos.z + Float(j) * c)
                    let score = Float(roomAt(q, allowed: allowed)) * 100 - d
                    if best.map({ score > $0.score }) ?? true { best = (q, score) }
                } else {
                    // Penned in: the nearest open ground it couldn't walk to.
                    guard reached[index(i, j)] == nil, best.map({ -d > $0.score }) ?? true else { continue }
                    let q = spot(i, j, from: m.pos.y)
                    guard allowed(q), roomAt(q, allowed: allowed) >= 6 else { continue }
                    best = (q, -d)
                }
            }
        }
        return best?.q
    }

    /// Of the eight spots a search square away round `q` (each on the ground there, from `q`'s height), how many a mech
    /// could stand in.
    private func roomAt(_ q: float3, allowed: (float3) -> Bool) -> Int {
        let c = Mech.freeCell
        var k = 0
        for (di, dj) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
            let x = q.x + Float(di) * c, z = q.z + Float(dj) * c
            if allowed(float3(x, mechGround(float3(x, q.y, z)), z)) { k += 1 }
        }
        return k
    }
}
