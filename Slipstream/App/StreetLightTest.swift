import Foundation
import simd

/// `--street-light-test`: street lights, lamp posts and signals giving way to a mech, on Mech Killstreak's Austin, headless
/// (`StreetLights.swift`, `GameStreetLights.swift`). None of them is anything that stops a mech or that it steps up onto;
/// a mech walks, and runs, straight through a street light, a two-armed one, an old lamp post, a crossing's signal and a
/// traffic signal, its pole or the arm of it out over the road, without slowing; each leans the way it was pushed, then
/// ends down that way, dark, and no longer in anyone's way. One only brushed stays up, bent; one hardly touched springs
/// back. A wall still stops a mech. Another Mac, told what one is, lays them down too, and bends them by itself meanwhile;
/// so does one joining part way; and a new match stands them all up again.
enum StreetLightTest {
    /// Somewhere to walk a mech at a light from: where it starts, and the way it goes. `aside`, it passes so far to the
    /// side of it. The ground is fair and nothing big is in the way, all the way from 18 m before it to 14 m past.
    static func approach(_ game: Game, _ l: StreetLight, at target: float2, aside: Float = 0, spec: Mech.Spec, before: Float = 18, past: Float = 14,
                         along only: ((float2) -> Bool)? = nil) -> (from: float3, way: float2)? {
        guard let city = game.map.city else { return nil }
        for way in [float2(1, 0), float2(-1, 0), float2(0, 1), float2(0, -1)] where only?(way) ?? true {
            let side = float2(-way.y, way.x)
            let start = target + side * aside - way * before
            var y = city.heightAt(start.x, start.y) + 0.3
            guard abs(y - l.foot.y) < 3 else { continue }
            var ok = true
            var d: Float = 0
            while ok && d < before + past {
                let q = start + way * d
                let g = game.mechGround(float3(q.x, y, q.y))
                if abs(g - y) > 0.6 || abs(g - city.heightAt(q.x, q.y)) > 0.5 || game.mechBlocked(float3(q.x, g, q.y), spec) { ok = false }
                y = g
                d += 0.5
            }
            if ok { return (float3(start.x, game.mechGround(float3(start.x, city.heightAt(start.x, start.y) + 0.3, start.y)), start.y), way) }
        }
        return nil
    }

    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60
        let map = GameMap(id: .austinKillstreak)
        let game = Game(map: map)
        game.settings.killstreakMech = Killstreak.index(of: .anvil)
        game.setupRoyale(player: CharacterRoster.fallback, size: 3, players: 12, seed: 31, skill: 0.7)
        guard let k = game.royale?.killstreak, let me = game.player, let city = map.city, let s = city.structure else {
            check("a Mech Killstreak match is set up", false)
            return false
        }
        let world = map.world
        let field = s.lights
        let pristine = DestructionTest.solidsHash(world)
        let waitStart = Date()
        while world.shots == nil && Date().timeIntervalSince(waitStart) < 90 { Thread.sleep(forTimeInterval: 0.05) }

        // MARK: what there are, and that none of it is in a mech's way

        var byKind: [String: Int] = [:]
        var mine = Set<Int>()
        for l in field.all {
            byKind[String(describing: l.kind), default: 0] += 1
            for i in city.partSolids[l.part] ?? [] { mine.insert(Int(i)) }
        }
        let big = mine.filter { i in
            let d = world.solids[i].max - world.solids[i].min
            return Swift.max(d.x, d.z) >= Mech.trample
        }
        check("the city's street lights, lamp posts and signals are all found", field.all.count > 300 && (byKind["signal"] ?? 0) > 40 && (byKind["lamp"] ?? 0) > 100
              && s.buildings.count < 65_000,
              byKind.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", ") + "; \(s.buildings.count) buildings in all")
        check("none of any of them stops a mech, or is stepped up onto", !mine.isEmpty && mine.allSatisfy { world.solidTags[$0] == SolidTag.piece },
              "\(mine.count) boxes of collision, \(big.count) of them big enough to stop one otherwise")
        // What else there is up off the ground, long and thin as a signal's arm, that would.
        var poles = 0
        for i in world.solids.indices where world.solidTags[i] != SolidTag.piece && world.solidTags[i] != SolidTag.tree && world.solidTags[i] != SolidTag.rubble {
            let q = world.solids[i], d = q.max - q.min
            guard Swift.max(d.x, d.z) >= Mech.trample, Swift.min(d.x, d.z) < 0.16, d.y < 0.16 else { continue }
            let c = (q.min + q.max) * 0.5, up = q.min.y - city.heightAt(c.x, c.z)
            if up > Mech.step && up < Mech.height && s.building(at: c, margin: 1) == nil { poles += 1 }
        }
        print("    \(poles) other long thin things up off the ground, out of any building, stop a mech")
        let most = city.chunks.indices.map { field.inChunk($0).count }.max() ?? 0
        check("no chunk has more than its mesh can tell apart", most > 0 && most < 255, "the most in one is \(most)")

        // MARK: a match to walk about in: only the player's mech moves

        var events: [NetEvent] = []
        game.onNetEvent = { events.append($0) }
        for v in game.soldiers where v !== me { v.brain = nil }
        me.brain = nil
        while k.opening > 0 { game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: 0)) }
        guard let mech = game.mech(piloting: me) else {
            check("the player is in a mech", false)
            return false
        }
        for m in game.mechs where m !== mech { m.pos = float3(0, 0, 0) + float3(2000, 0, 2000) }
        func tick(_ cmd: UserCmd) {
            mech.health = mech.spec.maxHealth
            game.update(dt: dt, playerCmd: cmd)
        }
        func place(_ p: float3, _ way: float2) {
            mech.pos = p
            mech.vel = .zero
            mech.yaw = atan2(-way.x, -way.y)
            mech.legYaw = mech.yaw
            me.yaw = mech.yaw
            for _ in 0..<10 { tick(UserCmd(yaw: mech.yaw, pitch: 0)) }
        }
        func idle(_ seconds: Float) { for _ in 0..<Int(seconds / dt) { tick(UserCmd(yaw: mech.yaw, pitch: 0)) } }
        func stands(_ i: Int) -> Bool { !world.damage.current.down.contains(field.all[i].part) && game.streetLights.bent[Int32(i)] == nil }

        // MARK: walked into

        /// Walks the mech at a light and past it: how it went.
        struct Walk {
            var slowest: Float = .infinity
            var rose: Float = 0
            var most: Float = 0
            /// How far the way it leant was from the way the mech went, at most, degrees.
            var off: Float = 0
            var leant = 0
            var down: Float?
        }
        func walk(_ i: Int, _ from: float3, _ way: float2, run: Bool = false, for distance: Float = 30) -> Walk {
            var out = Walk()
            place(from, way)
            var cmd = UserCmd(yaw: mech.yaw, pitch: 0)
            cmd.forward = 1
            cmd.sprint = run
            let foot = float2(field.all[i].foot.x, field.all[i].foot.z)
            var t: Float = 0
            while t < 12 {
                tick(cmd)
                t += dt
                let at = float2(mech.pos.x, mech.pos.z)
                let come = simd_dot(at - float2(from.x, from.z), way)
                let ahead = simd_dot(foot - at, way)
                if ahead < 7 && ahead > -8 { out.slowest = Swift.min(out.slowest, mech.speed) }
                out.rose = Swift.max(out.rose, mech.pos.y - city.heightAt(mech.pos.x, mech.pos.z))
                if let b = game.streetLights.bent[Int32(i)] {
                    if b.phase == .standing && simd_length(b.lean) > 0.05 {
                        out.leant += 1
                        out.most = Swift.max(out.most, simd_length(b.lean))
                        out.off = Swift.max(out.off, acos(simd_clamp(simd_dot(simd_normalize(b.lean), way), -1, 1)) * 180 / .pi)
                    }
                    if b.phase != .standing && out.down == nil { out.down = t }
                }
                if come > distance { break }
            }
            return out
        }
        /// Whether light `i` lies down, the way `way`, dark, on the ground.
        func lies(_ i: Int, _ way: float2) -> (ok: Bool, detail: String) {
            let l = field.all[i]
            guard let b = game.streetLights.bent[Int32(i)] else { return (false, "stands") }
            let g = Game.pose(l, b)
            let tip = StreetLight.bent(float3(0, l.length, 0), g)
            let out = float2(tip.x - l.foot.x, tip.z - l.foot.z)
            let up = tip.y - city.heightAt(tip.x, tip.z)
            let along = simd_dot(out, way) / Swift.max(simd_length(out), 0.01)
            return (b.phase == .down && world.damage.current.down.contains(l.part) && along > 0.75 && up < 1.6 && simd_length(out) > l.length * 0.75 && g.look.x > 0.5,
                    String(format: "%@, %.0f degrees over, its top %.1f m out and %.1f m up, %@", b.snapped ? "snapped off" : "folded", b.tilt * 180 / .pi,
                           simd_length(out), up, g.look.x > 0.5 ? "dark" : "lit"))
        }
        // How fast it goes with nothing in the way.
        let steady = mech.spec.walkSpeed
        struct Case {
            var name: String
            var pick: (StreetLight, Int) -> Bool
            /// Where it is walked into: its pole, or so far out along its arm; and how far to the side of the middle of
            /// the mech, of its hull.
            var out: Float = 0
            var aside: Float = 0
            var run = false
        }
        // (A two-armed street light has a lamp either side of its pole.)
        func arms(_ i: Int) -> Int {
            let l = field.all[i]
            let across = simd_length(l.arm) > 0.1 ? simd_normalize(l.arm) : float2(1, 0)
            var ahead = false, behind = false
            for b in city.boxes where PartID.id(b.part) == l.part && PartID.isRider(b.part) && b.min.y > l.foot.y + l.height * 0.6 {
                let a = simd_dot(float2(b.center.x - l.foot.x, b.center.z - l.foot.z), across)
                if a > 0.4 { ahead = true }
                if a < -0.4 { behind = true }
            }
            return (ahead ? 1 : 0) + (behind ? 1 : 0)
        }
        let cases = [Case(name: "a street light", pick: { l, i in l.kind == .lamp && arms(i) == 1 }),
                     Case(name: "a two-armed street light", pick: { l, i in l.kind == .lamp && arms(i) == 2 }),
                     Case(name: "an old lamp post", pick: { l, _ in l.kind == .post }),
                     Case(name: "a traffic signal", pick: { l, _ in l.kind == .signal }),
                     Case(name: "a traffic signal's arm out over the road", pick: { l, _ in l.kind == .signal }, out: 0.75),
                     Case(name: "a crossing's signal", pick: { l, _ in l.kind == .walker }),
                     Case(name: "a street light to one side of it, in the way of a leg", pick: { l, i in l.kind == .lamp && arms(i) == 1 }, aside: 0.6),
                     Case(name: "a street light, running", pick: { l, i in l.kind == .lamp && arms(i) == 1 }, run: true),
                     Case(name: "a traffic signal, running", pick: { l, _ in l.kind == .signal }, run: true)]
        var downed: [Int] = []
        for c in cases {
            var done = false
            for i in field.all.indices where !done && stands(i) {
                let l = field.all[i]
                // (On level ground: what is measured is how it falls, not how far the hill falls away from under it.)
                guard c.pick(l, i), LevelGround.unevenness(world, l.foot, reach: 10) < 0.5 else { continue }
                let target = float2(l.foot.x, l.foot.z) + l.arm * c.out
                // (At its arm, along the road under it.)
                guard let (from, way) = approach(game, l, at: target, aside: c.aside * mech.spec.radius, spec: mech.spec, along: c.out > 0 ? { abs(simd_dot($0, simd_normalize(l.arm))) < 0.1 } : nil)
                else { continue }
                done = true
                let w = walk(i, from, way, run: c.run)
                idle(2)
                let lying = lies(i, way)
                downed.append(i)
                check("a mech walks straight through \(c.name)", w.slowest > steady * 0.8 && w.rose < 0.8,
                      String(format: "never under %.1f m/s of %.1f, never over %.2f m off the land, at (%.0f, %.0f)", w.slowest, c.run ? mech.spec.runSpeed : steady, w.rose, l.foot.x, l.foot.z))
                check("it leans the way it is pushed, and ends down that way", w.leant >= 3 && w.most > 0.3 && w.off < 40 && w.down != nil && lying.ok,
                      String(format: "seen leaning %d times, to %.0f degrees, at most %.0f degrees off the mech's way; then %@", w.leant, w.most * 180 / .pi, w.off, lying.detail))
            }
            if !done { check("there is \(c.name) with room to walk at it", false) }
        }

        // MARK: no longer in the way of people or bullets

        if let i = downed.first {
            let l = field.all[i]
            let waist = AABB(min: l.foot + float3(-0.3, 0.8, -0.3), max: l.foot + float3(0.3, 1.5, 0.3))
            func hit() -> Bool {
                let o = l.foot + float3(3, 2, 0)
                guard let h = world.shots?.cast(origin: o, dir: float3(-1, 0, 0), maxT: 6, damage: world.damage.current) else { return false }
                return h.t < 3.3
            }
            let after = (world.overlaps(waist), hit())
            game.resetDestruction()
            let before = (world.overlaps(waist), hit())
            check("standing it stops people and bullets; down, neither", before.0 && before.1 && !after.0 && !after.1, "\(before) / \(after)")
            check("a new match stands every one of them up again", game.streetLights.bent.isEmpty && world.damage.current.isEmpty
                  && DestructionTest.solidsHash(world) == pristine && (field.changes(since: -1)?.lights.isEmpty ?? false))
        }

        // MARK: brushed, and hardly touched

        var brushed = false
        for i in field.all.indices where !brushed && field.all[i].kind == .lamp {
            let l = field.all[i]
            guard let (from, way) = approach(game, l, at: float2(l.foot.x, l.foot.z), aside: mech.spec.radius * 0.82, spec: mech.spec) else { continue }
            brushed = true
            _ = walk(i, from, way)
            idle(4)
            let b = game.streetLights.bent[Int32(i)]
            let lean = b.map { simd_length($0.lean) } ?? 0
            let toward = simd_dot(float2(l.foot.x, l.foot.z) - float2(from.x, from.z), float2(-way.y, way.x))
            let away = b.map { simd_dot($0.lean, float2(-way.y, way.x)) * (toward > 0 ? 1 : -1) } ?? 0
            check("one a mech only brushes stays up, bent away from it", (b?.phase ?? .standing) == .standing && !world.damage.current.down.contains(l.part)
                  && lean > 0.05 && lean < 0.7 && away > 0.01 && game.streetLights.moving.isEmpty, String(format: "%.0f degrees over, %.0f of them away from it", lean * 180 / .pi, away * 180 / .pi))
        }
        check("there is one to brush past", brushed)
        game.resetDestruction()
        var touched = false
        for i in field.all.indices where !touched && field.all[i].kind == .lamp && stands(i) {
            let l = field.all[i]
            let foot = float2(l.foot.x, l.foot.z)
            guard let (from, way) = approach(game, l, at: foot, spec: mech.spec) else { continue }
            touched = true
            // Up to it, a quarter of a metre into it, and back.
            let at = foot - way * (mech.spec.radius - 0.3)
            place(float3(at.x, from.y, at.y), way)
            let lean = game.streetLights.bent[Int32(i)].map { simd_length($0.lean) } ?? 0
            mech.pos = from
            var swung: Float = 0
            for _ in 0..<40 {
                tick(UserCmd(yaw: mech.yaw, pitch: 0))
                if let b = game.streetLights.bent[Int32(i)] { swung = Swift.min(swung, simd_dot(b.lean, way)) }
            }
            idle(4)
            check("one hardly touched leans a little, swings, and springs back upright", lean > 0.03 && lean < StreetLight.springLean && swung < -0.01 && stands(i),
                  String(format: "%.1f degrees over, %.1f back past upright", lean * 180 / .pi, -swung * 180 / .pi))
        }

        // MARK: a wall

        game.resetDestruction()
        for i in field.all.indices where field.all[i].kind == .lamp {
            let l = field.all[i]
            let foot = float2(l.foot.x, l.foot.z)
            guard let (from, way) = approach(game, l, at: foot, spec: mech.spec) else { continue }
            let kept = world.solids.count
            // A wall five metres past it.
            let c = foot + way * 7, half = float2(abs(way.y) * 12 + abs(way.x) * 2, abs(way.x) * 12 + abs(way.y) * 2)
            world.addSolid(AABB(min: float3(c.x - half.x, l.foot.y - 2, c.y - half.y), max: float3(c.x + half.x, l.foot.y + 20, c.y + half.y)))
            place(from, way)
            var cmd = UserCmd(yaw: mech.yaw, pitch: 0)
            cmd.forward = 1
            for _ in 0..<Int(5 / dt) { tick(cmd) }
            let came = simd_dot(float2(mech.pos.x, mech.pos.z) - foot, way)
            let stopped = mech.speed
            let b = game.streetLights.bent[Int32(i)]
            let reach = b.map { b -> Float in
                let p = StreetLight.bent(float3(0, l.length, 0), Game.pose(l, b))
                return simd_dot(float2(p.x - foot.x, p.z - foot.y), way)
            } ?? 0
            check("a wall still stops a mech", came < 5 - mech.spec.radius + 0.3 && came > 0 && stopped < 1, String(format: "%.1f m past the light, %.1f m short of the wall", came, 5 - came - mech.spec.radius))
            check("and the light it pushed over leans against it, not through it", b?.phase == .down && reach < 5.2 && reach > 3, String(format: "its top %.1f m out, the wall 5.0 m", reach))
            world.removeSolids(keepingFirst: kept)
            break
        }

        // MARK: another Mac, someone joining part way

        game.resetDestruction()
        events.removeAll()
        var felled: [Int] = []
        for i in field.all.indices where felled.count < 3 && stands(i) {
            let l = field.all[i]
            guard let (from, way) = approach(game, l, at: float2(l.foot.x, l.foot.z), spec: mech.spec) else { continue }
            _ = walk(i, from, way)
            if world.damage.current.down.contains(l.part) { felled.append(i) }
        }
        idle(2)
        let sent = events.compactMap { e -> BuildingDown? in
            if case let .buildingDown(b) = e { return b }
            return nil
        }
        let hostDown = world.damage.current.down
        let hostSolids = DestructionTest.solidsHash(world)
        let records = game.collapseRecords
        // (And the cars it trod on, which the others hear of by themselves.)
        let wrecks = game.destructionRecords
        check("the host tells the others of each that comes down, as it does anything that breaks", felled.count == 3 && felled.allSatisfy { i in
            sent.contains { $0.building == UInt16(field.all[i].building) }
        }, "\(sent.count) sent, \(records.count) for someone joining")
        game.resetDestruction()
        game.role = .client
        mech.pos = float3(2000, 0, -2000)
        game.applyDestruction(wrecks: wrecks.wrecks, holes: wrecks.holes)
        for e in sent { game.applyBuildingDownEvent(e) }
        for _ in 0..<240 { game.updateCollapseEffects(dt: dt) }
        func same() -> (ok: Bool, detail: String) {
            let down = world.damage.current.down == hostDown, solids = DestructionTest.solidsHash(world) == hostSolids
            let lying = felled.allSatisfy { game.streetLights.bent[Int32($0)]?.phase == .down }
            return (down && solids && lying, "what is down the same: \(down), what is solid: \(solids), the lights lying: \(lying)")
        }
        var told = same()
        check("another Mac told so lays them down too, and has the same world", told.ok, told.detail)
        game.resetDestruction()
        // On it, before it hears: bent by the mech it sees, but still standing.
        if let i = felled.first {
            let l = field.all[i]
            mech.pos = float3(l.foot.x, mech.pos.y, l.foot.z)
            mech.pos.y = city.heightAt(l.foot.x, l.foot.z)
            mech.vel = .zero
            for _ in 0..<60 { game.updateStreetLights(dt: dt) }
            let b = game.streetLights.bent[Int32(i)]
            let lean = b.map { simd_length($0.lean) } ?? 0
            check("before it hears, it bends what a mech there walks into, but has none of it down", b?.phase == .standing && lean > 0.5 && lean < StreetLight.clientLean + 0.1
                  && world.damage.current.down.isEmpty, String(format: "%.0f degrees", lean * 180 / .pi))
        }
        game.resetDestruction()
        mech.pos = float3(2000, 0, -2000)
        game.applyCollapseRecords(records)
        game.applyDestruction(wrecks: wrecks.wrecks, holes: wrecks.holes)
        told = same()
        check("someone joining part way finds them lying", told.ok, told.detail)
        game.role = .offline
        game.resetDestruction()
        check("and a new match stands them all up again", game.streetLights.bent.isEmpty && DestructionTest.solidsHash(world) == pristine)

        // MARK: how long it takes

        for (n, m) in game.mechs.enumerated() {
            let l = field.all[(n * 37) % field.all.count]
            m.pos = l.foot - float3(2.5, 0, 0)
        }
        let t0 = Date()
        for _ in 0..<2000 { game.updateStreetLights(dt: dt) }
        let each = Date().timeIntervalSince(t0) / 2000 * 1e6
        check("a step with \(game.mechs.count) mechs each against one takes next to no time", each < 150, String(format: "%.1f microseconds", each))
        game.resetDestruction()

        print(failures == 0 ? "ALL STREET LIGHT CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
