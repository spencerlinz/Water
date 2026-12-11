import Foundation
import simd

// Mech Royale in the match (`HexRoyale.swift` has the board and the plan): the drop, the walls holding soldiers and
// mechs in, the clock, the pay for making it through, and the bombers.

extension Game {
    /// Whether this royale is Mech Royale (`HexRoyale.swift`).
    var isHexRoyale: Bool { royale?.hexes != nil }

    /// A seed near `seed` whose Mech Royale ends somewhere other than the last one did on this Mac: the end moves from
    /// match to match. The host chooses it; clients are sent it.
    func freshHexSeed(_ seed: UInt64) -> UInt64 {
        guard let layout = map.royale else { return seed }
        let board = HexBoard(playable: layout.playable)
        var s = seed
        while HexPlan.trio(board, seed: s) == lastHexTrio { s &+= 1 }
        return s
    }

    /// A new Mech Royale's board and plan, and the walls in the world. On the host and every client alike.
    func setupHexes(_ r: RoyaleState) {
        let hx = HexState(board: HexBoard(playable: r.layout.playable), seed: r.seed, world: world, spots: r.layout.loot)
        lastHexTrio = hx.trio
        hx.pace = r.pace
        r.hexes = hx
        world.fence = { [weak hx] o, d, maxT in hx?.wallCast(o, d, maxT: maxT) }
        r.nav?.fence(hx)
        r.mechNav?.fence(hx)
        // No ring of the classic kind, and no ship: everyone falls from high over their own hex.
        r.stages = []
        r.shipT = 1
        r.phase = .live
        r.damage = hx.damage
    }

    /// Off Mech Royale: no walls in the world, nor in the bots' maps of it.
    func clearHexes(_ r: RoyaleState?) {
        r?.hexes = nil
        world.fence = nil
        r?.nav?.fence(nil)
        r?.mechNav?.fence(nil)
    }

    /// Each squad to a hex played first or second, two or three to a hex, and everyone falling from high over their own:
    /// bots toward a building in it, spread from the other squads there; a person wherever they steer.
    func hexDrop(_ r: RoyaleState, _ hx: HexState) {
        var die = SplitMix(r.seed ^ 0x0D20_9B0B)
        // The hexes played first, and those played second that the rest move into: a squad dropped in one of those has
        // rings of its own this stage (`HexState.earlyCircles`), and the others coming to it after.
        var outer = hx.members(0) + hx.members(1).filter { !hx.isMember($0, stage: 0) }
        for i in outer.indices.reversed() { outer.swapAt(i, die.int(i + 1)) }
        let height = r.layout.dropHeight
        // Landing spots: buildings well inside each hex.
        var spots = [[float3]](repeating: [], count: HexBoard.count)
        for spot in r.layout.loot where spot.building >= 0 {
            let p = float2(spot.position.x, spot.position.z)
            if let h = hx.board.hex(at: p), outer.contains(h), hx.board.contains(h, p, margin: 70) { spots[h].append(spot.position) }
        }
        var taken = [[float3]](repeating: [], count: HexBoard.count)
        // The map's own people in a hex bombed from the start, or off the board altogether (in a corner of the square
        // it stands in, where the play moves them onto it), were never there.
        for s in soldiers where s.npc {
            if let h = hx.board.hex(at: float2(s.pos.x, s.pos.z)) {
                if hx.flattened[h] { s.alive = false }
            } else {
                s.alive = false
            }
        }
        for sq in 0..<r.squadCount {
            let h = outer[sq % outer.count]
            let centre = hx.board.centers[h]
            // The spot furthest from every squad already put in this hex, of a few dozen tried.
            var at = float3(centre.x, 0, centre.y)
            if !spots[h].isEmpty {
                var bestScore = -Float.greatestFiniteMagnitude
                for _ in 0..<40 {
                    let q = spots[h][die.int(spots[h].count)]
                    let spread = taken[h].map { length(float2(q.x - $0.x, q.z - $0.z)) }.min() ?? hx.board.size
                    let score = spread + die.float() * 20
                    if score > bestScore {
                        bestScore = score
                        at = q
                    }
                }
            }
            taken[h].append(at)
            let people = soldiers.contains { $0.squad == sq && isHuman($0) }
            for (k, s) in soldiers.filter({ $0.squad == sq && !$0.npc }).enumerated() {
                s.kit.aboard = false
                s.kit.hex = h
                // Over the hex, between its middle and the squad's spot, a few metres apart.
                let over = float2(centre.x + (at.x - centre.x) * 0.5, centre.y + (at.z - centre.y) * 0.5)
                let a = Float(k) * 2.1
                s.pos = float3(over.x + cos(a) * 6, height, over.y + sin(a) * 6)
                let toward = float2(at.x - s.pos.x, at.z - s.pos.z)
                s.yaw = atan2(-toward.x, -toward.y)
                s.pitch = -0.6
                // A person's squadmates follow them down; a bot squad makes for its spot.
                s.kit.dropTarget = people ? nil : at + float3(Float(k % 3) - 1, 0, Float(k / 3) - 0.5) * 9
                beginSkydive(s, velocity: float3(0, -12, 0))
            }
        }
        r.log.append("hexes: \(r.squadCount) squads over \(outer.count) hexes; the final three are \(hx.trio), bombed from the start \(hx.plan.ruined)")
        hexAnnounce(hx, .start)
    }

    enum HexMoment { case start, closing, move, wallsUp }

    /// What the player is told as Mech Royale moves on, on the host and on a client alike.
    func hexAnnounce(_ hx: HexState, _ moment: HexMoment) {
        guard let me = player else { return }
        switch moment {
        case .start:
            let mine = hx.board.hex(at: float2(me.pos.x, me.pos.z)) ?? me.kit.hex
            royaleNotice = hx.isMember(mine, stage: 0) || mine < 0
                ? RoyaleNotice(title: "MECH ROYALE", sub: "Your hex is walled in. Three rings, then the walls drop and you move on.")
                : RoyaleNotice(title: "MECH ROYALE", sub: "Your hex is played next. Three rings here too, then the others come through when the walls drop.")
            onSound?(.announce(.welcome))
            return
        case .closing:
            // Only where there is a ring.
            let here = hx.board.hex(at: float2(me.pos.x, me.pos.z))
            if me.alive && (hx.phase == .final || here.map { hx.ringed($0) } == true) {
                onSound?(.announce(hx.phase == .final ? .finalThree : .ringClosing))
            }
            return
        case .move:
            guard me.alive else { return }
            let here = hx.board.hex(at: float2(me.pos.x, me.pos.z))
            if let h = here, hx.isMember(h, stage: hx.stage + 1) {
                royaleNotice = RoyaleNotice(title: "WALLS DOWN", sub: "The others are coming through into your hex.")
            } else {
                royaleNotice = RoyaleNotice(title: "WALLS DOWN", sub: "Get into the next hex: \(Int(hx.window.rounded())) seconds before they go back up.")
            }
            onSound?(.announce(.wallsDown))
        case .wallsUp:
            guard me.alive, let h = hx.board.hex(at: float2(me.pos.x, me.pos.z)) else { return }
            guard hx.isMember(h) else {
                // Left behind.
                onSound?(.announce(.wallsUp))
                onSound?(.announce(.bombers))
                return
            }
            royaleNotice = hx.stage >= 2
                ? RoyaleNotice(title: "FINAL THREE", sub: "+$\(HexRules.survivalPay). The walls between the last three hexes stay down. One ring closes on them all.")
                : RoyaleNotice(title: "HEX SURVIVED", sub: "+$\(HexRules.survivalPay). The walls are back up, and the bombers are on their way behind you.")
            onSound?(.announce(.hexSurvived))
            onSound?(.announce(hx.stage >= 2 ? .finalThree : .bombers))
        }
        onSound?(.roundStart)
    }

    // MARK: each frame, on the host

    func updateHexes(_ r: RoyaleState, _ hx: HexState, dt: Float) {
        if let e = hx.advance(dt) {
            switch e {
            case .closing:
                r.log.append(String(format: "%.0fs: hex ring %d closing (stage %d)", r.time, hx.ring + 1, hx.stage + 1))
                hexAnnounce(hx, .closing)
            case .ringDone:
                break
            case .move:
                hx.window = hexMoveWindow(r, hx)
                r.log.append(String(format: "%.0fs: walls down, %.0f s to move", r.time, hx.window))
                hexAnnounce(hx, .move)
                for s in soldiers where s.alive && !s.npc { s.brain?.royaleMind.ringUrgent = true }
            case .wallsUp:
                hexWallsUp(r, hx)
            }
        }
        r.damage = hx.damage
        hexNavFence(r, hx)
        hexMeasureWalks(r, hx)
        hexBombing(r, hx, dt: dt)
        // A pilot's hex is their mech's.
        for s in soldiers where s.alive {
            if let id = s.mechID, let h = hx.mechHex[id] { s.kit.hex = h }
        }
    }

    /// How long the move lasts: the walk, round what is in the way, from the far side of the furthest last circle to
    /// well inside its next hex, at a run, plus the spare; never less than the straight line makes it.
    func hexMoveWindow(_ r: RoyaleState, _ hx: HexState) -> Float {
        var worst: Float = 0
        for h in hx.members where hx.next[h] != h {
            guard hx.circles[h].count == 4, let walk = hx.walks[h] else { continue }
            worst = Swift.max(worst, walk + hx.circles[h][3].r)
        }
        return Swift.max(hx.moveWindow(), worst / HexRules.runPace + HexRules.spare)
    }

    /// Measures one hex's walk out a frame, while its rings run: from the middle of its last circle to just inside the
    /// side it leaves by (the bots' map, round buildings and water), then straight on to the way into the next hex.
    func hexMeasureWalks(_ r: RoyaleState, _ hx: HexState) {
        guard hx.phase == .rings, let nav = r.nav else { return }
        for h in hx.members where hx.next[h] != h && hx.walks[h] == nil {
            guard hx.circles[h].count == 4, let arrive = hx.arrival[h], let side = hx.board.side(between: h, hx.next[h]) else {
                hx.walks[h] = 0
                return
            }
            let out = HexBoard.normal(side), last = hx.circles[h][3].c
            let inset = dot(arrive.c - hx.board.centers[h], out) - hx.board.inradius + 10
            let door = arrive.c - out * inset
            var walk = length(door - last)
            if let path = nav.findPath(from: float3(last.x, 0, last.y), to: float3(door.x, 0, door.y)), !path.isEmpty {
                var d: Float = 0, at = last
                for q in path {
                    d += length(float2(q.x, q.z) - at)
                    at = float2(q.x, q.z)
                }
                if length(at - door) < 12 { walk = Swift.max(walk, d) }
            }
            hx.walks[h] = walk + length(arrive.c - door)
            return
        }
    }

    /// The bots' maps of the ground told of walls that rose or fell.
    func hexNavFence(_ r: RoyaleState, _ hx: HexState) {
        if let nav = r.nav, nav.fenceRevision != hx.wallRevision { nav.fence(hx) }
        if let nav = r.mechNav, nav.fenceRevision != hx.wallRevision { nav.fence(hx) }
    }

    /// The move is over: the walls go back up. Everyone who made it into the next stage's hexes is paid, and the hexes
    /// left behind are given to the bombers.
    func hexWallsUp(_ r: RoyaleState, _ hx: HexState) {
        let left = hx.raiseWalls()
        hx.paidAtWalls.removeAll()
        for s in soldiers where s.alive && !s.npc {
            guard let h = hx.board.hex(at: float2(s.pos.x, s.pos.z)), hx.isMember(h) else { continue }
            let before = s.bank ?? s.money
            pay(s, HexRules.survivalPay, .hexSurvived)
            hx.paidAtWalls[s.id] = (s.bank ?? s.money) - before
        }
        hexSchedule(r, hx, left)
        hexAnnounce(hx, .wallsUp)
        r.log.append(String(format: "%.0fs: walls up, stage %d; %d hexes to bomb", r.time, hx.stage + 1, left.count))
    }

    // MARK: the walls holding everyone in

    /// Keeps a soldier inside their hex: through a side whose wall is down they move on into the next, otherwise they
    /// are pushed back in. Off a zipline that runs into a wall. Whatever puts someone somewhere new says which hex they
    /// are in (or -1 to take the one they are over); one found a long way out of theirs (a client put right by the host)
    /// belongs where they now are.
    func hexKeep(_ s: Soldier, _ hx: HexState) {
        let p2 = float2(s.pos.x, s.pos.z)
        let here = hx.board.hex(at: p2)
        if s.kit.hex < 0 {
            s.kit.hex = here ?? hx.board.nearest(p2)
        } else if let h = here, h != s.kit.hex, hx.passable(from: s.kit.hex, to: h) {
            s.kit.hex = h
        }
        var p = s.pos, v = s.vel
        let home = s.kit.hex
        let pushed = hx.board.keep(&p, &v, in: home, radius: Body.halfWidth) { a, b in hx.passable(from: home, to: a == home ? b : a) }
        guard pushed > 0 else { return }
        if pushed > 30, let h = here {
            s.kit.hex = h
            return
        }
        s.pos = p
        s.vel = v
        if s.motion.state == .zipline { setState(s, .air) }
    }

    /// The same for a mech, as it moves a piece at a time (`moveMech`).
    func hexKeepMech(_ m: Mech, _ p: inout float3, _ hx: HexState) {
        let p2 = float2(p.x, p.z)
        let here = hx.board.hex(at: p2)
        var home = hx.mechHex[m.id] ?? -1
        if home < 0 {
            home = here ?? hx.board.nearest(p2)
        } else if let h = here, h != home, hx.passable(from: home, to: h) {
            home = h
        }
        hx.mechHex[m.id] = home
        var v = m.vel
        let from = home
        let pushed = hx.board.keep(&p, &v, in: home, radius: m.spec.radius) { a, b in hx.passable(from: from, to: a == from ? b : a) }
        if pushed > 30, let h = here {
            hx.mechHex[m.id] = h
            return
        }
        if pushed > 0 { m.vel = v }
    }

    // MARK: the bombers

    /// One huge bomb for each hex left behind, on its middle, the hexes in a shuffled order a second or so apart.
    func hexSchedule(_ r: RoyaleState, _ hx: HexState, _ left: [Int]) {
        guard !left.isEmpty else { return }
        var die = SplitMix(r.seed ^ UInt64(hx.stage) &* 0x9E37_79B9)
        var order = left
        for i in order.indices.reversed() { order.swapAt(i, die.int(i + 1)) }
        var t = hx.bombs.last?.at ?? hx.bombClock
        for h in order {
            let c = hx.board.centers[h]
            // On the ground (or the water), not a roof: the fireball and the cloud rise from the street as the
            // buildings come down round them.
            let floor = world.terrain?.height(c.x, c.y) ?? world.groundHeight(at: float3(c.x, 600, c.y))
            let q = float3(c.x, Swift.max(floor, world.waterLevel(c.x, c.y) ?? floor), c.y)
            t += die.range(HexRules.bombGap.0, HexRules.bombGap.1)
            let a = die.range(0, 2 * .pi)
            hx.bombs.append(HexBomb(at: t + HexRules.bombFall + 4, hex: h, pos: q, last: true, heading: float2(cos(a), sin(a))))
        }
    }

    /// The bombs falling due, on the host.
    private func hexBombing(_ r: RoyaleState, _ hx: HexState, dt: Float) {
        guard !hx.bombs.isEmpty else {
            hx.bombClock = 0
            return
        }
        hx.bombClock += dt
        hexJetsPass(hx)
        while let b = hx.bombs.first, b.at <= hx.bombClock {
            hx.bombs.removeFirst()
            hexBomb(r, hx, b)
        }
    }

    /// Each jet heard as it lets its bomb go.
    private func hexJetsPass(_ hx: HexState) {
        for i in hx.bombs.indices where !hx.bombs[i].released {
            guard hx.bombs[i].at - HexRules.bombFall <= hx.bombClock else { break }
            hx.bombs[i].released = true
            onSound?(.jetPass(hx.bombs[i].jet(at: 0)))
        }
    }

    /// On a client: the bombers' clock runs on, the jets heard and the bombs falling as the host has them (the same
    /// schedule, from the seed); where each goes off comes from the host (`presentHexBomb`).
    func hexClientStep(_ hx: HexState, dt: Float) {
        guard !hx.bombs.isEmpty else {
            hx.bombClock = 0
            return
        }
        hx.bombClock += dt
        hexJetsPass(hx)
        hx.bombs.removeAll { $0.at <= hx.bombClock }
    }

    /// The bomb on a hex: everyone still in it dies and can't be bought back, and every mech in it is wrecked.
    private func hexBomb(_ r: RoyaleState, _ hx: HexState, _ b: HexBomb) {
        func inHex(_ p: float3) -> Bool { hx.board.hex(at: float2(p.x, p.z)) == b.hex }
        presentHexBomb(at: b.pos)
        onNetEvent?(.hexBomb(pos: b.pos))
        for m in mechs where m.landed && inHex(m.pos) {
            wreckMech(m, by: nil, now: true)
        }
        for s in soldiers where s.alive && inHex(s.pos) {
            if !s.npc { hx.lost.insert(s.id) }
            kill(s, by: nil, weapon: "Bombed", headshot: false)
        }
        if b.last {
            hx.doomed[b.hex] = false
            hx.flattened[b.hex] = true
        }
    }

    /// A hex's bomb going off, as everyone sees and hears it: a blinding flash, a fireball the size of a city block, a
    /// mushroom cloud and a shockwave, and the hex brought down under the flash (`hexRuin` in the shaders). Fires burn on
    /// in the ruins.
    func presentHexBomb(at p: float3) {
        if let hx = royale?.hexes {
            if let h = hx.board.hex(at: float2(p.x, p.z)), hx.struckAt[h] < 0 { hx.struckAt[h] = time }
            hx.blasts.removeAll { time - $0.at > 6 }
            hx.blasts.append((p, time))
        }
        let eye = player.map { $0.pos } ?? p
        if length(eye - p) < 4000 {
            effects.addMegaBlast(at: p)
            for k in 0..<4 {
                let a = Float(k) * 1.7 + randf(0, 1), d = randf(60, 220)
                let q = p + float3(cos(a) * d, 0, sin(a) * d)
                // On the ground itself, not a roof: the buildings come down under the flash, and a fire on a roof
                // would be left burning in the sky.
                guard world.waterLevel(q.x, q.z) == nil else { continue }
                let floor = world.terrain?.height(q.x, q.z) ?? world.groundHeight(at: q + float3(0, 300, 0))
                effects.addFire(at: float3(q.x, floor + 0.5, q.z), size: 24, life: 120)
            }
        }
        onSound?(.megaBlast(p))
        if let me = player, me.alive { shake = Swift.max(shake, saturate(1 - length(me.pos - p) / 1500) * 1.8) }
    }

    /// A hex wall struck where `p` is: it lights up there, and pings. On the host it is passed on.
    func hexWallStruck(at p: float3, sendOn: Bool = true) {
        guard let r = royale, let hx = r.hexes else { return }
        let side = hx.board.nearestSide(float2(p.x, p.z))
        let n = HexBoard.normal(side.side)
        hx.pings.removeAll { r.time - $0.born > 1.2 }
        if hx.pings.count < 64 { hx.pings.append((p, float3(n.x, 0, n.y), r.time)) }
        onSound?(.wallPing(p))
        if sendOn && role == .host { onNetEvent?(.wallPing(pos: p)) }
    }

    // MARK: over the network

    /// On the host: the clock for the snapshot.
    func hexNet(_ hx: HexState) -> HexNet {
        var n = HexNet()
        n.stage = UInt8(clamping: hx.stage)
        n.phase = hx.phase.rawValue
        n.ring = UInt8(clamping: hx.ring)
        n.closing = hx.closing
        n.t = hx.t
        n.window = hx.window
        for h in 0..<HexBoard.count {
            if hx.doomed[h] { n.doomed |= 1 << UInt32(h) }
            if hx.flattened[h] { n.flattened |= 1 << UInt32(h) }
        }
        n.lost = hx.lost.sorted().map { UInt8(clamping: $0) }
        return n
    }

    /// On a client: the clock as the host has it. The walls follow from it.
    func applyHexNet(_ n: HexNet, _ r: RoyaleState, _ hx: HexState) {
        let phase = HexPhase(rawValue: n.phase) ?? .rings
        let doomedBefore = hx.doomed
        let moved = phase == .move && hx.phase != .move, raised = Int(n.stage) > hx.stage
        let closed = n.closing && !hx.closing && phase == .rings
        let jumped = phase != hx.phase || Int(n.stage) != hx.stage || Int(n.ring) != hx.ring || n.closing != hx.closing
        hx.stage = Int(n.stage)
        hx.phase = phase
        hx.ring = Swift.min(Int(n.ring), 2)
        hx.closing = n.closing
        if jumped || abs(n.t - hx.t) > 0.5 { hx.t = n.t } else { hx.t += (n.t - hx.t) * 0.15 }
        hx.window = n.window
        for h in 0..<HexBoard.count {
            hx.doomed[h] = n.doomed & (1 << UInt32(h)) != 0
            hx.flattened[h] = n.flattened & (1 << UInt32(h)) != 0
        }
        hx.lost = Set(n.lost.map(Int.init))
        r.damage = hx.damage
        hx.refreshWalls()
        hexNavFence(r, hx)
        if moved { hexAnnounce(hx, .move) }
        if closed { hexAnnounce(hx, .closing) }
        if raised {
            hexAnnounce(hx, .wallsUp)
            // The same bombers as the host's, worked out the same way.
            let left = (0..<HexBoard.count).filter { hx.doomed[$0] && !doomedBefore[$0] }
            hexSchedule(r, hx, left)
        }
    }

    // MARK: sound

    /// In Mech Royale only the hex you are listening from and the ones touching it are heard; but the bombers and their
    /// bombs are heard right across the city, as their flash is seen.
    func hearable(_ sound: GameSound, from ear: float3) -> Bool {
        switch sound {
        case .megaBlast, .jetPass: return true
        default: break
        }
        guard let hx = royale?.hexes, let p = sound.position else { return true }
        guard let mine = hx.board.hex(at: float2(ear.x, ear.z)), let there = hx.board.hex(at: float2(p.x, p.z)) else { return true }
        return mine == there || hx.board.touch(mine, there)
    }
}

extension GameSound {
    /// Where it is, for one heard in the world.
    var position: float3? {
        switch self {
        case let .shot(_, p, _), let .step(p, _, _), let .impact(p, _), let .hit(p), let .bombBeep(p), let .explosion(p),
             let .grenadeBlast(p), let .flashBang(p), let .smokePop(p), let .move(_, p, _), let .plasma(p, _), let .katana(_, p, _),
             let .mechDash(p, _), let .sylvaraJet(p, _, _), let .mechCannon(p, _), let .plasmaHit(p), let .vent(p), let .sniperCharge(p, _),
             let .sniperShot(p, _), let .knife(_, p, _), let .wallPing(p), let .jetPass(p), let .megaBlast(p),
             let .mechStep(p, _, _, _, _), let .mechLand(p, _, _, _), let .mechRocket(p, _), let .mechSwing(p, _),
             let .mechStrike(p, _, _), let .mechPowerDown(p, _), let .mechCollapse(p, _), let .mechKneel(p, _, _, _),
             let .buildingGroan(p), let .buildingCollapse(p, _), let .pieceBreak(p, _, _):
            return p
        default:
            return nil
        }
    }
}
