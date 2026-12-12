import Foundation
import simd

// Mech Royale: big Austin cut into 19 walled hexagons, laid out like a Catan board.
//
// Where it ends moves from match to match: the final three are any three hexes that touch each other with two of
// them in the middle seven (`HexPlan`), never the same three twice running. Everything funnels toward them in two
// moves: every hex played first touches a hex played second, and every hex played second touches the three (or is
// one of them), so there is always a way through. Hexes too far from the three to get there in two moves start out
// already bombed.
//
// Every squad drops into one of the first or second stage's hexes, three or four squads to a hex. The walls between
// the hexes stand from the start: nobody crosses them, and no shot, blast or look goes through (a hit lights the wall
// up where it struck, with a ping). Each hex has its own ring: three of them, two minutes apiece, down to about one
// big building, which may end up by the side the hex will be left by, in the middle, or right across it from there
// (`LastSpot`). A hex played next has three rings of its own while the first stage plays, for the squads dropped in
// it, ending anywhere in it. Then the rings go, the walls along each hex's way out come down, and there is the time it
// takes to run from the far edge of the furthest last circle into the next hex, at a sprint with the heaviest gun,
// plus 10 seconds, before they go back up. Whoever is left in an old hex when the walls rise is cut off, and the bombers come for
// it; nobody bombed out can be bought back. Making it into the next hex pays $20,000. The second stage's hexes play
// the same three rings, then feed the final three, whose walls between them stay down for good. One ring closes over
// all three until nothing is left.
//
// The plan (where each hex leads, and every ring's circles) comes from the match's seed and the map, so a client
// works out the same one. Only the clock is sent (`HexNet`).

/// A circle on the ground, in x/z.
struct GroundCircle: Equatable {
    var c: float2
    var r: Float

    func lerp(_ o: GroundCircle, _ f: Float) -> GroundCircle { GroundCircle(c: c + (o.c - c) * f, r: r + (o.r - r) * f) }
    func contains(_ p: float2) -> Bool { length_squared(p - c) <= r * r }
}

/// Mech Royale's timings and sizes.
enum HexRules {
    /// Each of a hex's three rings: how long it holds, then how long it takes to close. Two minutes apiece.
    static let hold: [Float] = [50, 45, 45]
    static let close: [Float] = [70, 75, 75]
    /// The match's first ring holds this much longer, for the drop.
    static let dropHold: Float = 60
    /// The three rings' radii in a hex 440 m to the corner. The last is about one big building.
    static let radii: [Float] = [300, 140, 40]
    /// Damage a second outside them, by stage and then ring.
    static let damage: [[Float]] = [[2, 4, 6], [6, 9, 12]]
    /// The move: the time to run from the far side of the last circle to well inside the next hex at this pace (a sprint
    /// with the heaviest gun in hand: 7.2 m/s at 0.78, a touch under), plus `spare`.
    static let runPace: Float = 5.5
    static let spare: Float = 10
    /// Where a hex's last circle ends up, of every ten: by the side it is left by, in the middle, across from it.
    static let lastSpotOdds: (exit: Float, middle: Float) = (0.4, 0.35)
    /// The final three: a pause once the walls are back up, then one ring closing all the way down.
    static let finalHold: Float = 30
    static let finalClose: Float = 330
    static let finalDamage: (from: Float, to: Float) = (10, 30)
    /// Paid to everyone who makes it out of a hex and into the next.
    static let survivalPay = 20000
    /// What everyone lands with, and the most anyone can hold: enough for a mech within a minute or two, and for a mech
    /// and its upgrades from the second hex on. (The cap is as much as the wire's 16 bits carry.)
    static let startMoney = 5000
    static let maxMoney = 65000
    /// What fighting and looking round pays here, against what it does in battle royale: a kill or a knock this many
    /// times as much, a wreck and one of the map's people this many; and each stack of cash lying about holds this much.
    static let killScale = 6
    static let wreckScale = 4
    static let cashFound = 1000
    /// The bombers: one huge bomb for each hex left behind, the hexes one after another this far apart. It brings the
    /// whole hex down under its flash and kills everyone still in it.
    static let bombGap: (Float, Float) = (0.8, 1.8)
    /// Each bomb is dropped by a jet passing over at `bombAltitude` above the ground at `jetSpeed`, and falls for
    /// `bombFall` seconds, carried `bombDrift` metres on along the jet's heading.
    static let jetSpeed: Float = 160
    static let bombAltitude: Float = 170
    static let bombFall: Float = 3.2
    static let bombDrift: Float = 45
    /// Every player in a Mech Royale: always the most a match holds.
    static var players: Int { MatchSettings.royaleOnlineMax }
}

/// The 19 hexes over a royale map's playable square, flat side up and down (in x/z): the centre, the six round it
/// and the twelve round those.
struct HexBoard {
    static let count = 19
    /// Centre to corner. Big Austin's 3.8 km square makes it 439 m, a hex 878 m across.
    let size: Float
    /// Centre to the middle of a side.
    let inradius: Float
    /// 0 the centre; 1 + k the inner hex beyond side k of it; 7 + 2k the outer hex straight beyond inner hex 1 + k, and
    /// 8 + 2k the outer hex between inner hexes 1 + k and 1 + (k + 1) % 6.
    let centers: [float2]
    /// Across each side, the hex there, or -1 off the board. Side k faces `normal(k)`.
    let neighbors: [[Int]]

    /// The way out through side k: 30 degrees round from x, then 60 more for each side after.
    @inline(__always) static func normal(_ k: Int) -> float2 { HexBoard.normals[k] }
    private static let normals: [float2] = (0..<6).map { k in
        let a = Float(k) * .pi / 3 + .pi / 6
        return float2(cos(a), sin(a))
    }

    init(playable L: AABB) {
        let mid = float2(L.min.x + L.max.x, L.min.z + L.max.z) * 0.5
        let w = L.max.x - L.min.x, h = L.max.z - L.min.z
        // Eight sizes across in x, five hex heights in z.
        size = Swift.min(w / 8, h / (5 * Float(3).squareRoot()))
        inradius = size * Float(3).squareRoot() * 0.5
        let step = inradius * 2
        var c = [mid]
        for k in 0..<6 { c.append(mid + HexBoard.normals[k] * step) }
        for k in 0..<6 {
            c.append(mid + HexBoard.normals[k] * step * 2)
            c.append(mid + (HexBoard.normals[k] + HexBoard.normals[(k + 1) % 6]) * step)
        }
        centers = c
        let near = size * 0.1
        neighbors = c.indices.map { i in
            (0..<6).map { k in
                let q = c[i] + HexBoard.normals[k] * step
                return c.firstIndex { length($0 - q) < near } ?? -1
            }
        }
    }

    /// The hex a point is in, or nil off the board. A point right on a side (within 5 cm) is in the nearer hex.
    func hex(at p: float2) -> Int? {
        let h = nearest(p)
        return contains(h, p, margin: -0.05) ? h : nil
    }

    /// The hex whose centre is nearest a point: the one it is in, on the board.
    func nearest(_ p: float2) -> Int {
        var best = 0
        var bestD = Float.greatestFiniteMagnitude
        for (i, c) in centers.enumerated() {
            let d = length_squared(p - c)
            if d < bestD {
                bestD = d
                best = i
            }
        }
        return best
    }

    /// Whether a point lies in hex `h`, at least `margin` in from every side.
    func contains(_ h: Int, _ p: float2, margin: Float = 0) -> Bool {
        let d = p - centers[h]
        let ri = inradius - margin
        for k in 0..<3 where abs(dot(d, HexBoard.normals[k])) > ri { return false }
        return true
    }

    /// Corner k of hex `h`: side k runs from corner k to corner k + 1.
    func corner(_ h: Int, _ k: Int) -> float2 {
        let a = Float(k % 6) * .pi / 3
        return centers[h] + float2(cos(a), sin(a)) * size
    }

    /// The side of `a` that `b` lies across, if they touch.
    func side(between a: Int, _ b: Int) -> Int? { a >= 0 && b >= 0 ? neighbors[a].firstIndex(of: b) : nil }

    /// Whether two hexes share a side.
    func touch(_ a: Int, _ b: Int) -> Bool { side(between: a, b) != nil }

    /// Where a ray from `o` along `d` (unit length, in 3D) first meets a standing wall within `maxT`, and the wall's
    /// face toward it. A ray from off the board meets nothing.
    func wallCast(_ o: float3, _ d: float3, maxT: Float, open: (Int, Int) -> Bool) -> (t: Float, normal: float3)? {
        let dxz = float2(d.x, d.z)
        guard length_squared(dxz) > 1e-10 else { return nil }
        let o2 = float2(o.x, o.z)
        guard var h = hex(at: o2) else { return nil }
        for _ in 0..<8 {
            // Out of this hex through the side the ray reaches first.
            let rel = o2 - centers[h]
            var tExit = Float.greatestFiniteMagnitude, side = -1
            for k in 0..<6 {
                let n = HexBoard.normals[k]
                let dn = dot(dxz, n)
                guard dn > 1e-9 else { continue }
                let t = (inradius - dot(rel, n)) / dn
                if t < tExit {
                    tExit = t
                    side = k
                }
            }
            guard side >= 0, tExit <= maxT else { return nil }
            let nb = neighbors[h][side]
            if nb < 0 || !open(h, nb) {
                let n = HexBoard.normals[side]
                return (Swift.max(tExit, 0), float3(-n.x, 0, -n.y))
            }
            h = nb
        }
        return nil
    }

    /// Pushes a point back into hex `h` past every side whose wall stands, by `radius` at least, and takes away what
    /// the velocity had going into the wall. How far it had to go.
    func keep(_ p: inout float3, _ v: inout float3, in h: Int, radius: Float, open: (Int, Int) -> Bool) -> Float {
        var pushed: Float = 0
        for k in 0..<6 {
            let nb = neighbors[h][k]
            if nb >= 0 && open(h, nb) { continue }
            let n = HexBoard.normals[k]
            let over = dot(float2(p.x, p.z) - centers[h], n) - (inradius - radius)
            guard over > 0 else { continue }
            p.x -= n.x * over
            p.z -= n.y * over
            let into = v.x * n.x + v.z * n.y
            if into > 0 {
                v.x -= n.x * into
                v.z -= n.y * into
            }
            pushed = Swift.max(pushed, over)
        }
        return pushed
    }

    /// The side of the hex a point is in (or nearest) that the point is closest to: the way out through it.
    func nearestSide(_ p: float2) -> (hex: Int, side: Int) {
        let h = nearest(p)
        var best = 0
        var bestD = -Float.greatestFiniteMagnitude
        for k in 0..<6 {
            let d = dot(p - centers[h], HexBoard.normals[k])
            if d > bestD {
                bestD = d
                best = k
            }
        }
        return (h, best)
    }

    /// Hex `h`'s slot in `FrameUniforms.hexStruck` and `hexBase`: its axial place on the board, (q + 2) * 5 + (r + 2).
    func burnBit(_ h: Int) -> Int {
        let d = (centers[h] - centers[0]) / size
        let q = Int((2 / 3 * d.x).rounded()), r = Int((-d.x / 3 + d.y / Float(3).squareRoot()).rounded())
        return (q + 2) * 5 + (r + 2)
    }

}

enum HexPhase: UInt8 {
    /// A stage's three rings, in every hex of it.
    case rings
    /// The walls along each hex's way out are down.
    case move
    /// The final three hexes: one ring.
    case final
}

/// Where a hex's last circle is, against the way it is left by (`HexState.toward`): by that side, so the move is short;
/// in the middle; or right across the hex from it, with the whole hex to cross when the walls come down.
enum LastSpot: UInt8 {
    case exit, middle, far
}

/// A bomb still to fall on a hex left behind: when (seconds into the bombing), on which hex, and where.
struct HexBomb {
    var at: Float
    var hex: Int
    var pos: float3
    /// The last for its hex: anyone still there after it is gone too.
    var last = false
    /// The heading of the jet that drops it, in x/z, and whether it has let it go.
    var heading = float2(0, -1)
    var released = false

    /// Where the jet is `tau` seconds after it lets this bomb go (before, for less than 0).
    func jet(at tau: Float) -> float3 {
        let over = float2(pos.x, pos.z) - heading * HexRules.bombDrift + heading * HexRules.jetSpeed * tau
        return float3(over.x, pos.y + HexRules.bombAltitude, over.y)
    }

    /// Where the bomb is `tau` seconds into its fall (0 to `bombFall`), and which way it is going.
    func fall(at tau: Float) -> (pos: float3, dir: float3) {
        let k = saturate(tau / HexRules.bombFall)
        let flat = float2(pos.x, pos.z) - heading * HexRules.bombDrift * (1 - k)
        let p = float3(flat.x, pos.y + HexRules.bombAltitude * (1 - k * k), flat.y)
        let v = float3(heading.x * HexRules.bombDrift, -2 * HexRules.bombAltitude * k, heading.y * HexRules.bombDrift)
        return (p, normalize(v + float3(0, -1e-3, 0)))
    }
}

/// Where everything goes in a match: the final three, the hexes played first and second, where each leads, and the
/// ones that start out bombed. From the seed alone, so a client works out the same.
///
/// The three are chosen from the trios of hexes that all touch each other with at least two in the middle seven (12
/// of the board's 24): the six round the centre and the six reaching out from it to the edge. The second stage is the
/// set of hexes touching the three (or in them) that leaves the most hexes touching it to play first, then feeds
/// them most evenly, found by trying every such set (at most 4,096). Every first-stage hex goes to the second-stage hex
/// beside it with the fewest so far, and every second-stage hex to the one of the three beside it that has the fewest
/// (one of the three stays where it is). Any hex touching no second-stage hex can't get to the end in two moves: it
/// starts bombed.
struct HexPlan {
    let trio: [Int]
    /// Played in the first stage (where everyone lands), and the second.
    let first: [Int]
    let second: [Int]
    /// Never played: bombed from the start.
    let ruined: [Int]
    /// Where each hex's players go at the end of its stage (itself, for a hex of the three played second).
    let next: [Int]
    /// The hex each hex's rings close toward: the one it is left for; for one of the three played second, another of them.
    let toward: [Int]

    /// Every three hexes that touch each other with at least two in the middle seven, but never the middle one itself
    /// (a match that just closes in on the centre is too plain): two neighbours in the ring round it and the outer hex
    /// touching both, six of them round the board. In a fixed order.
    static func trios(_ board: HexBoard) -> [[Int]] {
        var out: [[Int]] = []
        for a in 1..<HexBoard.count {
            for b in (a + 1)..<HexBoard.count where board.touch(a, b) {
                for c in (b + 1)..<HexBoard.count where board.touch(a, c) && board.touch(b, c) && [a, b, c].filter({ $0 <= 6 }).count >= 2 {
                    out.append([a, b, c])
                }
            }
        }
        return out
    }

    /// The three a seed ends at.
    static func trio(_ board: HexBoard, seed: UInt64) -> [Int] {
        var die = SplitMix(seed ^ 0x4845_5850_4C41_4E21)
        let all = trios(board)
        return all[die.int(all.count)]
    }

    /// Plans worked out already, by their three: a plan depends on nothing else.
    private static var made: [[Int]: HexPlan] = [:]
    private static let madeLock = NSLock()

    init(board: HexBoard, seed: UInt64) {
        let trio = HexPlan.trio(board, seed: seed)
        HexPlan.madeLock.lock()
        let known = HexPlan.made[trio]
        HexPlan.madeLock.unlock()
        if let known {
            self = known
            return
        }
        self.init(board: board, trio: trio)
        HexPlan.madeLock.lock()
        HexPlan.made[trio] = self
        HexPlan.madeLock.unlock()
    }

    private init(board: HexBoard, trio: [Int]) {
        let n = HexBoard.count
        self.trio = trio
        let inTrio = (0..<n).map { trio.contains($0) }
        // Candidates for the second stage: the three and every hex touching them.
        let cand = (0..<n).filter { h in inTrio[h] || trio.contains { board.touch(h, $0) } }
        var best: (score: [Int], first: [Int], second: [Int], feed: [Int])?
        for mask in 1..<(1 << cand.count) {
            let second = cand.indices.filter { mask >> $0 & 1 != 0 }.map { cand[$0] }
            let first = (0..<n).filter { h in !inTrio[h] && !second.contains(h) && second.contains { board.touch(h, $0) } }
            // Fed most evenly: the hexes with the fewest ways on first, each to the one beside it with the fewest.
            var load = [Int](repeating: 0, count: n), feed = [Int](repeating: -1, count: n)
            for h in first.sorted(by: { a, b in
                let na = second.filter { board.touch(a, $0) }.count, nb = second.filter { board.touch(b, $0) }.count
                return na != nb ? na < nb : a < b
            }) {
                let to = second.filter { board.touch(h, $0) }.min { load[$0] != load[$1] ? load[$0] < load[$1] : $0 < $1 }!
                load[to] += 1
                feed[h] = to
            }
            let empty = second.filter { load[$0] == 0 }.count
            let worst = second.map { load[$0] }.max() ?? 0
            let score = [first.count, -empty, -worst, -abs(second.count - 6)]
            if best == nil || best!.score.lexicographicallyPrecedes(score) { best = (score, first, second, feed) }
        }
        let plan = best!
        let second = plan.second
        var next = plan.feed
        // Second stage to the three: each to the one beside it with the fewest so far, the three's own staying put.
        var load = [Int](repeating: 0, count: n)
        for h in second where inTrio[h] {
            next[h] = h
            load[h] += 1
        }
        for h in second where !inTrio[h] {
            let to = trio.filter { board.touch(h, $0) }.min { load[$0] != load[$1] ? load[$0] < load[$1] : $0 < $1 }!
            load[to] += 1
            next[h] = to
        }
        for h in trio { next[h] = h }
        // The three's own close toward another of them: the one played only at the end, if there is one.
        var toward = next
        for h in second where inTrio[h] {
            toward[h] = trio.first { $0 != h && !second.contains($0) } ?? trio.first { $0 != h }!
        }
        first = plan.first
        self.second = second
        ruined = (0..<n).filter { !inTrio[$0] && !plan.first.contains($0) && !second.contains($0) }
        self.next = next
        self.toward = toward
    }
}

/// Mech Royale's state: the plan for the match and where it has got to.
final class HexState {
    let board: HexBoard
    /// Where everything goes (`HexPlan`).
    let plan: HexPlan
    /// The final three: hexes all touching each other.
    let trio: [Int]
    /// Which stage each hex is played in, by stage (0 first, 1 second, 2 the final three).
    private let playedIn: [[Bool]]
    /// Where each hex's players go at the end of its stage (itself, for one of the three played second).
    let next: [Int]
    /// The hex each hex's rings close toward: the one it is left for (another of the three, for one of them).
    let toward: [Int]
    /// Each played hex's rings: the circle it starts from (round the whole hex), then the three it closes to.
    let circles: [[GroundCircle]]
    /// Where each played hex's last circle is (`LastSpot`).
    let lastSpots: [LastSpot?]
    /// Each hex played second, while the first stage plays: its own three rings, for the squads dropped in it, the same
    /// sizes and times, ending anywhere in it. Empty for every other hex.
    let earlyCircles: [[GroundCircle]]
    /// For each hex that is left, a circle just over the side into the next one: where to make for in the move.
    let arrival: [GroundCircle?]
    /// The final ring: round all three hexes, closing to nothing.
    let finalFrom: GroundCircle
    let finalTo: GroundCircle

    /// 0 the first hexes, 1 the second, 2 the final three.
    var stage = 0
    var phase = HexPhase.rings
    /// Which of the stage's three rings, and whether it is closing (or still holding).
    var ring = 0
    var closing = false
    /// Seconds into the ring's hold or close, the move, or the final three.
    var t: Float = 0
    /// How long this move lasts.
    var window: Float = 0
    /// Hexes left behind with the bombers still to come.
    var doomed = [Bool](repeating: false, count: HexBoard.count)
    /// Hexes bombed flat, and when the bombs began on each (`Game.time`, -1 for not yet): from then it is brought down
    /// and charred, a piece at a time (`Presenter.addHexWalls`).
    var flattened = [Bool](repeating: false, count: HexBoard.count)
    var struckAt = [Float](repeating: -1, count: HexBoard.count)
    /// The lowest ground in each hex: what its ruins sink toward.
    let lowGround: [Float]
    /// Soldiers cut off and bombed: they can't be bought back.
    var lost = Set<Int>()
    /// The bombs still to fall, in order, and the clock they go by.
    var bombs: [HexBomb] = []
    var bombClock: Float = 0
    /// For each hex that is left, the walk from its last circle to the way into the next (round what is in the way),
    /// measured during its rings, a hex a frame (`Game.hexMeasureWalks`).
    var walks: [Int: Float] = [:]
    /// What each soldier was paid for getting through, as the walls last went up, by soldier: told apart from what they
    /// may spend in the same moment.
    var paidAtWalls: [Int: Int] = [:]
    /// Each mech's hex, as a soldier's is `RoyaleKit.hex`.
    var mechHex: [Int: Int] = [:]
    /// The bombs gone off lately, where and when (`Game.time`): their flash is drawn over the picture (`addHexBombers`).
    var blasts: [(p: float3, at: Float)] = []
    /// Where walls were struck lately, which way the wall faces there, and when (the royale's clock), to be drawn.
    var pings: [(p: float3, n: float3, born: Float)] = []
    /// Bumped whenever a wall rises or falls: bots' maps of the ground are told.
    private(set) var wallRevision = 0
    /// Multiplies every hold and close, as `RoyaleState.pace` does the classic ring's (the tests run quicker).
    var pace: Float = 1
    /// The furthest any hex's edge has to travel in each ring's close, and in the final ring's: no edge closes faster
    /// than `RoyaleState.edgeSpeed`, whatever the pace.
    private var travel: [Float] = [0, 0, 0]
    private var finalTravel: Float = 0
    /// Whether the wall between two hexes is down, for each pair.
    private var openPairs = [Bool](repeating: false, count: HexBoard.count * HexBoard.count)

    init(board: HexBoard, seed: UInt64, world: World, spots: [LootSpot]) {
        self.board = board
        let n = HexBoard.count
        var die = SplitMix(seed ^ 0x4845_5852_4F59_414C)
        let plan = HexPlan(board: board, seed: seed)
        self.plan = plan
        trio = plan.trio
        next = plan.next
        toward = plan.toward
        playedIn = [(0..<n).map { plan.first.contains($0) }, (0..<n).map { plan.second.contains($0) }, (0..<n).map { plan.trio.contains($0) }]
        let toward = plan.toward

        // Indoor loot spots by hex: the last circle likes a building.
        let scale = board.size / 440
        let radii = HexRules.radii.map { $0 * scale }
        var near = [[float2]](repeating: [], count: n)
        for spot in spots where spot.building >= 0 {
            let p = float2(spot.position.x, spot.position.z)
            if let h = board.hex(at: p) { near[h].append(p) }
        }
        // Each circle before the last a little further in toward the middle of the hex, wholly round the next.
        func lead(_ c3: float2, _ c: float2) -> (float2, float2) {
            func toward(_ from: float2, _ most: Float) -> float2 {
                let d = c - from, l = length(d)
                return l <= most ? c : from + d / l * most
            }
            let c2 = toward(c3, (radii[1] - radii[2]) * 0.85)
            return (toward(c2, (radii[0] - radii[1]) * 0.85), c2)
        }
        // Which of the three places each hex's last circle goes: a die of its own, so the rest of the plan is as it was.
        var spotDie = SplitMix(seed ^ 0x4C41_5354_5350_4F54)
        var circles = [[GroundCircle]](repeating: [], count: n)
        var lastSpots = [LastSpot?](repeating: nil, count: n)
        var arrival = [GroundCircle?](repeating: nil, count: n)
        for h in plan.first + plan.second {
            let c = board.centers[h]
            guard let side = board.side(between: h, toward[h]) else { continue }
            let out = HexBoard.normal(side), along = float2(-out.y, out.x)
            let mid = c + out * board.inradius
            let roll = spotDie.float()
            let kind: LastSpot = roll < HexRules.lastSpotOdds.exit ? .exit : roll < HexRules.lastSpotOdds.exit + HexRules.lastSpotOdds.middle ? .middle : .far
            lastSpots[h] = kind
            // The last circle, on dry ground and by buildings: against the side it's left by, somewhere along it; about
            // the middle; or against the side across from it.
            func spot(_ a: Float, _ b: Float) -> float2 {
                switch kind {
                case .exit: return mid + along * a * board.size - out * (radii[2] + b * scale)
                case .middle: return c + along * a * 0.75 * board.size + out * (b - 21) / 9 * 0.25 * board.size
                case .far: return c - out * board.inradius + along * a * board.size + out * (radii[2] + b * scale)
                }
            }
            var best = spot(0, 20)
            var bestScore = -Float.greatestFiniteMagnitude
            for _ in 0..<16 {
                let q = spot(die.range(-0.4, 0.4), die.range(12, 30))
                var score = die.float()
                if world.waterLevel(q.x, q.y) != nil { score -= 20 }
                // Water between it and the way out makes the move a swim or a long way round.
                var wet = 0
                for k in 1...12 {
                    let w = q + out * (dot(mid - q, out) + 40 * scale) * Float(k) / 12
                    if world.waterLevel(w.x, w.y) != nil { wet += 1 }
                }
                score -= Float(wet) * 1.5
                score += Swift.min(Float(near[h].filter { length_squared($0 - q) < radii[2] * radii[2] }.count), 12) * 0.5
                if score > bestScore {
                    bestScore = score
                    best = q
                }
            }
            let c3 = best
            let (c1, c2) = lead(c3, c)
            circles[h] = [GroundCircle(c: c, r: board.size), GroundCircle(c: c1, r: radii[0]),
                          GroundCircle(c: c2, r: radii[1]), GroundCircle(c: c3, r: radii[2])]
            // Where to make for in the move: straight across from the last circle, well inside the next hex.
            if plan.next[h] != h, let way = board.side(between: h, plan.next[h]) {
                let o = HexBoard.normal(way), sideways = float2(-o.y, o.x)
                let door = c + o * board.inradius
                let off = simd_clamp(dot(c3 - door, sideways), -0.35 * board.size, 0.35 * board.size)
                arrival[h] = GroundCircle(c: door + sideways * off + o * 50 * scale, r: 30 * scale)
            }
        }
        self.circles = circles
        self.lastSpots = lastSpots
        self.arrival = arrival
        // A hex played next, while the first stage plays: its own rings, ending anywhere in it that is dry and by
        // buildings (nobody leaves it, so there is no side to end by).
        var early = [[GroundCircle]](repeating: [], count: n)
        var earlyDie = SplitMix(seed ^ 0x4541_524C_5952_494E)
        for h in plan.second where !plan.first.contains(h) {
            let c = board.centers[h]
            var best = c
            var bestScore = -Float.greatestFiniteMagnitude
            for _ in 0..<16 {
                let a = earlyDie.range(0, 2 * .pi), d = earlyDie.float().squareRoot() * (board.inradius - radii[2] - 15 * scale)
                let q = c + float2(cos(a), sin(a)) * d
                var score = earlyDie.float()
                if world.waterLevel(q.x, q.y) != nil { score -= 20 }
                score += Swift.min(Float(near[h].filter { length_squared($0 - q) < radii[2] * radii[2] }.count), 12) * 0.5
                if score > bestScore {
                    bestScore = score
                    best = q
                }
            }
            let (c1, c2) = lead(best, c)
            early[h] = [GroundCircle(c: c, r: board.size), GroundCircle(c: c1, r: radii[0]),
                        GroundCircle(c: c2, r: radii[1]), GroundCircle(c: best, r: radii[2])]
        }
        earlyCircles = early
        // The final ring: round all three from the corner they share, closing to a dry spot near it.
        let corner = (board.centers[trio[0]] + board.centers[trio[1]] + board.centers[trio[2]]) / 3
        finalFrom = GroundCircle(c: corner, r: board.size * 2.02)
        var end = corner
        for _ in 0..<16 {
            let ang = die.range(0, 2 * .pi), d = die.range(0, 0.5) * board.size
            let q = corner + float2(cos(ang), sin(ang)) * d
            if world.waterLevel(q.x, q.y) == nil, let h = board.hex(at: q), trio.contains(h) {
                end = q
                break
            }
        }
        finalTo = GroundCircle(c: end, r: 0)
        lowGround = (0..<n).map { h in
            var low = Float.greatestFiniteMagnitude
            for i in 0..<24 {
                for j in 0..<24 {
                    let p = board.centers[h] + float2(Float(i) / 23 - 0.5, Float(j) / 23 - 0.5) * board.size * 1.8
                    guard board.contains(h, p) else { continue }
                    low = Swift.min(low, world.terrain?.height(p.x, p.y) ?? 0)
                }
            }
            return low == .greatestFiniteMagnitude ? 0 : low - 1
        }
        for k in 0..<3 {
            travel[k] = (circles + early).filter { $0.count == 4 }.map { $0[k].r - $0[k + 1].r + length($0[k].c - $0[k + 1].c) }.max() ?? 0
        }
        finalTravel = finalFrom.r + length(finalTo.c - finalFrom.c)
        // Hexes too far to get to the end in two moves start out bombed flat.
        for h in plan.ruined {
            flattened[h] = true
            struckAt[h] = -1000
        }
        refreshWalls()
    }

    // MARK: who plays where

    /// The hexes played in a stage.
    func members(_ stage: Int) -> [Int] { stage == 0 ? plan.first : stage == 1 ? plan.second : trio }
    var members: [Int] { members(stage) }
    func isMember(_ h: Int, stage s: Int? = nil) -> Bool {
        let st = Swift.min(s ?? stage, 2)
        return h >= 0 && h < HexBoard.count && playedIn[st][h]
    }

    /// The stage a hex is first played in, or -1 for one never played (bombed from the start).
    func firstStage(_ h: Int) -> Int { (0...2).first { playedIn[$0][h] } ?? -1 }

    /// The circles hex `h`'s rings run through now, if it has rings: a hex played this stage its own; while the first
    /// stage plays, a hex played next (where squads drop too) its early ones (`earlyCircles`).
    func ringCircles(_ h: Int) -> [GroundCircle]? {
        guard phase == .rings, h >= 0, h < HexBoard.count else { return nil }
        if isMember(h) { return circles[h].count == 4 ? circles[h] : nil }
        if stage == 0 && earlyCircles[h].count == 4 { return earlyCircles[h] }
        return nil
    }

    /// Whether hex `h` has a ring now: in the rings, a hex played this stage or (in the first) one played next; in the
    /// final three, those three.
    func ringed(_ h: Int) -> Bool { phase == .final ? trio.contains(h) : ringCircles(h) != nil }

    /// The hexes with a ring now.
    var ringedHexes: [Int] { (0..<HexBoard.count).filter { ringed($0) } }

    // MARK: walls

    /// Whether the wall between two hexes is down.
    @inline(__always) func open(_ a: Int, _ b: Int) -> Bool {
        a >= 0 && b >= 0 && a < HexBoard.count && b < HexBoard.count && openPairs[a * HexBoard.count + b]
    }

    /// Whether someone in hex `from` may step into hex `to`: through a wall that is down, but once through into one of
    /// the next stage's hexes in the move, never back into one being left.
    @inline(__always) func passable(from a: Int, to b: Int) -> Bool {
        guard open(a, b) else { return false }
        return !(phase == .move && isMember(a, stage: stage + 1) && !isMember(b, stage: stage + 1))
    }

    /// Works out which walls are down from the stage and phase.
    func refreshWalls() {
        let n = HexBoard.count
        var m = [Bool](repeating: false, count: n * n)
        func set(_ a: Int, _ b: Int) {
            m[a * n + b] = true
            m[b * n + a] = true
        }
        // The final three are one ground from the move into them on.
        if stage == 2 || (stage == 1 && phase == .move) {
            for x in trio { for y in trio where x != y && board.touch(x, y) { set(x, y) } }
        }
        if phase == .move {
            for h in members where next[h] != h && board.touch(h, next[h]) { set(h, next[h]) }
        }
        if m != openPairs { wallRevision += 1 }
        openPairs = m
    }

    /// Where a ray first meets a standing wall (`HexBoard.wallCast`).
    func wallCast(_ o: float3, _ d: float3, maxT: Float) -> (t: Float, normal: float3)? {
        board.wallCast(o, d, maxT: maxT, open: open)
    }

    /// Each wall standing, as its two ends on the ground and the hexes either side (-1 off the board).
    func standingWalls() -> [(a: float2, b: float2, h: Int, other: Int)] {
        var out: [(float2, float2, Int, Int)] = []
        for h in 0..<HexBoard.count {
            for k in 0..<6 {
                let nb = board.neighbors[h][k]
                // Each shared side once, from the lower-numbered hex.
                if nb >= 0 && nb < h { continue }
                if nb >= 0 && open(h, nb) { continue }
                out.append((board.corner(h, k), board.corner(h, k + 1), h, nb))
            }
        }
        return out
    }

    // MARK: the clock

    /// How long the ring now holds before it closes.
    var holdTime: Float { (HexRules.hold[ring] + (stage == 0 && ring == 0 ? HexRules.dropHold : 0)) * pace }
    /// How long ring `k` takes to close.
    func closeTime(_ k: Int) -> Float { Swift.max(HexRules.close[k] * pace, travel[k] / RoyaleState.edgeSpeed) }
    /// The final three's pause, and its ring's close.
    var finalHold: Float { HexRules.finalHold * pace }
    var finalClose: Float { Swift.max(HexRules.finalClose * pace, finalTravel / RoyaleState.edgeSpeed) }

    /// Seconds to the next thing that happens.
    var timeLeft: Float {
        switch phase {
        case .rings: return Swift.max(0, (closing ? closeTime(ring) : holdTime) - t)
        case .move: return Swift.max(0, window - t)
        case .final: return Swift.max(0, t < finalHold ? finalHold - t : finalHold + finalClose - t)
        }
    }

    /// Damage a second outside the ring.
    var damage: Float {
        switch phase {
        case .rings: return HexRules.damage[Swift.min(stage, 1)][ring]
        case .move: return HexRules.damage[Swift.min(stage, 1)][2]
        case .final: return HexRules.finalDamage.from + (HexRules.finalDamage.to - HexRules.finalDamage.from) * finalProgress
        }
    }

    /// How far the final ring has closed, 0 to 1.
    var finalProgress: Float { phase == .final ? saturate((t - finalHold) / finalClose) : 0 }
    var finalCircle: GroundCircle { finalFrom.lerp(finalTo, finalProgress) }

    /// What the clock running on does next, on the host: a ring starts closing or finishes, the walls drop, or the
    /// move is over (`Game.hexWallsUp` puts them back).
    enum Event { case closing, ringDone, move, wallsUp }

    func advance(_ dt: Float) -> Event? {
        t += dt
        switch phase {
        case .rings:
            if !closing {
                if t >= holdTime {
                    closing = true
                    t = 0
                    return .closing
                }
            } else if t >= closeTime(ring) {
                t = 0
                closing = false
                if ring < 2 {
                    ring += 1
                    return .ringDone
                }
                phase = .move
                window = moveWindow()
                refreshWalls()
                return .move
            }
        case .move:
            if t >= window { return .wallsUp }
        case .final:
            break
        }
        return nil
    }

    /// The time from the far side of the furthest last circle to well inside its next hex, plus the spare.
    func moveWindow() -> Float {
        var worst: Float = 0
        for h in members where next[h] != h {
            guard circles[h].count == 4, let arrive = arrival[h] else { continue }
            let last = circles[h][3]
            worst = Swift.max(worst, length(arrive.c - last.c) + last.r)
        }
        return worst / HexRules.runPace + HexRules.spare
    }

    /// The walls go back up: the next stage starts, and the hexes left are doomed. Returns them.
    func raiseWalls() -> [Int] {
        let left = members.filter { !isMember($0, stage: stage + 1) }
        stage += 1
        ring = 0
        closing = false
        t = 0
        phase = stage >= 2 ? .final : .rings
        for h in left { doomed[h] = true }
        refreshWalls()
        return left
    }

    // MARK: the ring, where you stand

    /// The ring of hex `h` now, if it has one.
    func circle(_ h: Int) -> GroundCircle? {
        switch phase {
        case .rings:
            guard let cs = ringCircles(h) else { return nil }
            let from = cs[ring], to = cs[ring + 1]
            return closing ? from.lerp(to, saturate(t / closeTime(ring))) : from
        case .move:
            return nil
        case .final:
            return trio.contains(h) ? finalCircle : nil
        }
    }

    /// The circle hex `h`'s ring is closing (or will close) to.
    func nextCircle(_ h: Int) -> GroundCircle? {
        switch phase {
        case .rings:
            return ringCircles(h)?[ring + 1]
        case .move:
            return nil
        case .final:
            return trio.contains(h) ? finalFrom.lerp(finalTo, Swift.min(1, finalProgress + 60 / finalClose)) : nil
        }
    }

    /// Whether a point is outside the ring: off the board, in a hex no longer played, or outside its hex's ring. A hex
    /// waiting for the bombers burns nobody (the bombs see to it), and nor does one not yet played.
    func outside(_ p: float2) -> Bool {
        guard let h = board.hex(at: p) else { return true }
        if doomed[h] { return false }
        switch phase {
        case .rings:
            if let c = circle(h) { return !c.contains(p) }
            return isMember(h) || firstStage(h) <= stage
        case .move:
            if isMember(h) || isMember(h, stage: stage + 1) { return false }
            return firstStage(h) <= stage
        case .final:
            guard trio.contains(h) else { return true }
            return !finalCircle.contains(p)
        }
    }

    /// Seconds until the ring reaches a point: 0 if it is outside already (or, in the move, if it has still to get
    /// into its next hex), infinity if it never will this ring.
    func edgeArrival(_ p: float2) -> Float {
        if outside(p) { return 0 }
        guard let h = board.hex(at: p) else { return 0 }
        func sweep(_ from: GroundCircle, _ to: GroundCircle, f0: Float, duration: Float, wait: Float) -> Float {
            var f = f0
            while f < 1 {
                f = Swift.min(1, f + 0.02)
                if !from.lerp(to, f).contains(p) { return wait + (f - f0) * duration }
            }
            return .infinity
        }
        switch phase {
        case .rings:
            guard let cs = ringCircles(h) else { return .infinity }
            let from = cs[ring], to = cs[ring + 1], dur = closeTime(ring)
            if closing { return sweep(from, to, f0: saturate(t / dur), duration: dur, wait: 0) }
            return sweep(from, to, f0: 0, duration: dur, wait: Swift.max(0, holdTime - t))
        case .move:
            return isMember(h, stage: stage + 1) ? .infinity : 0
        case .final:
            let wait = Swift.max(0, finalHold - t)
            return sweep(finalFrom, finalTo, f0: finalProgress, duration: finalClose, wait: wait)
        }
    }

    /// Where a bot standing at `p` should be making for: its hex's next circle; in the move, just over into the next
    /// hex (or anywhere well inside it, once there).
    func safeCircle(_ p: float2) -> GroundCircle {
        let h = board.hex(at: p) ?? board.nearest(p)
        switch phase {
        case .rings:
            if let c = nextCircle(h) { return c }
        case .move:
            if isMember(h, stage: stage + 1) { return GroundCircle(c: board.centers[h], r: board.inradius * 0.9) }
            if let a = arrival[h] { return a }
            if next[h] >= 0 { return GroundCircle(c: board.centers[next[h]], r: board.inradius * 0.5) }
        case .final:
            if let c = nextCircle(h) { return c }
            return finalCircle
        }
        return GroundCircle(c: board.centers[h], r: board.inradius * 0.9)
    }
}
