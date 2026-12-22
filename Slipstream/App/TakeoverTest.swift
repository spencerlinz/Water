import Foundation
import simd

/// `--takeover-test`: mechs that change hands, and what else came with it, headless on Austin. SYLVARA's MK-Ultra Shot
/// (`MindControl.swift`): not hers until bought; she kneels for it, rooted, and can be hurt meanwhile; it takes an enemy's
/// mech, which is then on her pilot's side, its own pilot riding in it; it ends by time, by letting go, by either mech being
/// wrecked; each mark holds longer. The anti-mech suit's commandeering (`Commandeer.swift`): how hard each kind fights.
/// PHASM's clusters splitting short and sticking to mechs; the path a throw is shown to take, and takes; mechs solid to
/// each other; blows landing however close; GABRIEL's combos.
enum TakeoverTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        func f(_ x: Float, _ n: Int = 1) -> String { String(format: "%.\(n)f", x) }
        let dt: Float = 1 / 60

        // MARK: the network

        do {
            var n = MechNet()
            n.id = 11; n.kind = Mech.Kind.sylvara.rawValue; n.owner = 4; n.squad = 2; n.pilot = 9
            n.bound = 17; n.trance = 60; n.contestBy = 3; n.contest = 130; n.contestRival = 6; n.ultra = 80; n.ultraCool = 200
            var w = ByteWriter(kind: .snapshot)
            n.encode(&w)
            var r = ByteReader(w.data)
            _ = (r.u32(), r.u8(), r.u8())
            check("who has whose mech crosses the network in its state", MechNet(&r) == n && r.ok && r.remaining == 0)
            let events: [NetEvent] = [.ultraShot(mech: 3, from: float3(1, 2, 3), to: float3(4, 5, 6), took: 9), .commandeered(mech: 7, by: 12, won: true),
                                      .commandeered(mech: 7, by: 12, won: false), .commandeered(mech: 7, by: 12, won: true, back: true), .grenadeStuck(id: 700, mech: 4, shape: 6, along: 0.25, out: float3(0, 1, 0.5))]
            var ok = true
            for e in events {
                var ew = ByteWriter(kind: .snapshot)
                e.encode(&ew)
                var er = ByteReader(ew.data)
                _ = (er.u32(), er.u8(), er.u8())
                if NetEvent(&er) != e || er.remaining != 0 { ok = false }
            }
            check("and the shot, a commandeering and a bomblet sticking, as events", ok)
        }

        // MARK: Austin

        let t0 = Date()
        let map = GameMap(id: .austin)
        let game = Game(map: map)
        let world = map.world
        simRandom.state = 7
        game.setupRoyale(player: CharacterRoster.fallback, players: 60, seed: 11)
        print(String(format: "Austin ready in %.1f s", Date().timeIntervalSince(t0)))
        guard let r = game.royale, let me = game.player else {
            check("Austin has a battle royale", false)
            return false
        }
        let fighters = game.soldiers.filter { !$0.npc }
        for s in fighters where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s.npc { s.alive = false }
        for s in fighters { s.brain = nil }
        func put(_ s: Soldier, _ p: float3) {
            s.pos = float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.kit.aboard = false
            s.onGround = true
            s.motion = Motion()
            s.alive = true
            s.health = 100
            s.kit.downed = false
        }
        for (i, s) in fighters.enumerated() where s !== me { put(s, r.stations[0].pos + float3(Float(i % 8) * 3, 0, 500 + Float(i / 8) * 3)) }
        // Somewhere open: level ground with room for the biggest mech to walk, sixty metres each way along a line.
        var field: (at: float3, yaw: Float)?
        func clear(_ p: float3, _ yaw: Float, _ length: Float, level: Float) -> Bool {
            let y0 = game.mechGround(p + float3(0, 3, 0))
            var d: Float = -6
            while d <= length {
                for side in [Float(-12), 0, 12] {
                    var q = p + viewForward(yaw: yaw, pitch: 0) * d + float3(cos(yaw), 0, -sin(yaw)) * side
                    q.y = game.mechGround(q + float3(0, 3, 0))
                    if abs(q.y - y0) > level || game.mechBlocked(q, .cleric) { return false }
                }
                d += 3
            }
            // (And nothing in the way of a grapple fired up at a mech's hull forty metres along.)
            let ahead = viewForward(yaw: yaw, pitch: 0)
            var from = p + ahead * 14, to = p + ahead * 40
            from.y = game.mechGround(from + float3(0, 3, 0)) + 1.6
            to.y = game.mechGround(to + float3(0, 3, 0))
            for h in [Float(4), 7, 10, 13] {
                let q = to + float3(0, h, 0)
                if map.world.raycast(origin: from, dir: normalize(q - from), maxT: simd_length(q - from)) != nil { return false }
            }
            return true
        }
        // (As level as there is.)
        for level in [Float(0.3), 0.6, 1.2] where field == nil { for st in r.stations where field == nil {
            for ring in [Float(25), 45, 70, 100] where field == nil {
                for k in 0..<12 where field == nil {
                    let a = Float(k) * .pi / 6
                    let p = st.pos + float3(cos(a), 0, sin(a)) * ring
                    for j in 0..<8 where field == nil {
                        let yaw = Float(j) * .pi / 4
                        if clear(p, yaw, 70, level: level) { field = (p, yaw) }
                    }
                }
            }
        } }
        guard let field else {
            check("somewhere open to fight", false)
            return false
        }
        let ahead = viewForward(yaw: field.yaw, pitch: 0), right = float3(cos(field.yaw), 0, -sin(field.yaw))
        let foes = fighters.filter { $0.squad != me.squad }
        let foe = foes[0]
        guard let ally = foes.first(where: { $0 !== foe && $0.squad == foe.squad }), let mate = fighters.first(where: { $0 !== me && $0.squad == me.squad }),
              let third = foes.first(where: { $0.squad != foe.squad }) else {
            check("squads to fight in", false)
            return false
        }
        func ground(_ p: float3) -> float3 { float3(p.x, game.mechGround(float3(p.x, p.y + 3, p.z)), p.z) }
        /// A mech of someone's, standing, all of its kind bought or only what it comes with.
        func mech(_ kind: Mech.Kind, of s: Soldier, at p: float3, yaw: Float, all: Bool = true) -> Mech {
            game.mechSerial += 1
            let m = Mech(id: game.mechSerial, owner: s.id, squad: s.squad, at: ground(p), yaw: yaw, kind: kind)
            m.dropT = 0
            if all { m.features = Mech.Features(rawValue: 255) }
            m.health = m.maxHealth
            game.mechs.append(m)
            s.alive = true
            s.kit = RoyaleKit()
            s.mechID = nil
            s.captive = false
            s.yaw = yaw
            game.boardMech(s, m)
            m.embarkT = 1
            m.useHeld = false
            return m
        }
        func clean() {
            game.mechs.removeAll()
            game.thrownGrenades.removeAll()
            game.projectiles.removeAll()
            for s in [me, foe, ally, mate, third] {
                s.mechID = nil
                s.captive = false
                s.alive = true
                s.health = 100
                s.kit = RoyaleKit()
                s.motion = Motion()
                s.grenadeInHand = 0
                s.throwAim = false
                s.throwT = 0
                s.scoped = false
                s.useWasHeld = false
                s.boarding = nil
                s.boardCool = 0
                s.mashHeld = false
                s.brain = nil
            }
            for (i, s) in [foe, ally, mate, third].enumerated() { put(s, field.at + right * (200 + Float(i) * 5)) }
            game.timeLeft = 1000
        }
        var each: (() -> Void)?
        func step(_ seconds: Float, _ cmd: UserCmd? = nil) {
            for _ in 0..<Swift.max(1, Int((seconds / dt).rounded())) {
                each?()
                game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
            }
        }
        func step(until seconds: Float, _ cmd: UserCmd? = nil, _ done: () -> Bool) -> Float {
            var t: Float = 0
            while t < seconds {
                each?()
                game.update(dt: dt, playerCmd: cmd ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
                t += dt
                if done() { break }
            }
            return t
        }
        /// The player's view in mech `m`, looking at `q`.
        func aim(_ m: Mech, at q: float3) -> UserCmd {
            let want = Mech.aim(at: q, from: m, yaw: m.yaw)
            return UserCmd(yaw: want.yaw, pitch: want.pitch)
        }
        func hip(_ m: Mech) -> float3 { m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist * 0.5, 0) }

        // MARK: mechs are solid

        for kind in Mech.Kind.allCases {
            for friend in [true, false] {
                clean()
                let m = mech(kind, of: me, at: field.at, yaw: field.yaw)
                let o = mech(.anvil, of: friend ? mate : foe, at: field.at + ahead * 26, yaw: field.yaw)
                o.health = 90000
                var walk = UserCmd(yaw: field.yaw, pitch: 0)
                walk.forward = 1
                walk.sprint = true
                var nearest: Float = 1e9, furthest: Float = 0
                _ = step(until: 6, walk) {
                    nearest = Swift.min(nearest, length(float2(m.pos.x - o.pos.x, m.pos.z - o.pos.z)))
                    furthest = Swift.max(furthest, dot(m.pos - o.pos, ahead))
                    return false
                }
                let reach = m.spec.radius + o.spec.radius
                check("\(m.spec.name) walks into \(friend ? "a squadmate's" : "an enemy's") mech and not through it", nearest > reach - 0.6,
                      "nearest \(f(nearest)) m of \(f(reach))")
            }
        }

        // MARK: blows land however close

        for kind in [Mech.Kind.standard, .anvil, .cleric] {
            for d in [Float(0.6), 1, 1.35] {
                clean()
                let m = mech(kind, of: me, at: field.at, yaw: field.yaw)
                let o = mech(.phasm, of: foe, at: field.at, yaw: field.yaw)
                o.pos = ground(m.pos + ahead * (m.spec.radius + o.spec.radius) * d)
                o.health = 90000
                o.phasm.cloak = 0
                let lit = game.meleeInReach(m)
                var hit = UserCmd(yaw: field.yaw, pitch: 0)
                hit.melee = true
                step(dt, hit)
                step(1.3, UserCmd(yaw: field.yaw, pitch: 0))
                check("\(m.spec.name)'s blow lands on a mech \(d < 1 ? "pressed into it" : d == 1 ? "right up against it" : "close by"), and its crosshair said so",
                      o.health < 90000 && lit, "\(f(90000 - o.health, 0)) off it, lit \(lit)")
            }
            clean()
            let m = mech(kind, of: me, at: field.at, yaw: field.yaw)
            let o = mech(.phasm, of: foe, at: field.at + ahead * 45, yaw: field.yaw)
            check("and not with it 45 m off", !game.meleeInReach(m), "")
            game.mechs.removeAll { $0 === o }
        }

        // MARK: GABRIEL's combos

        for mark in 1...3 {
            clean()
            let m = mech(.cleric, of: me, at: field.at, yaw: field.yaw)
            m.marks = Mech.Marks()
            m.marks.set(.cannon, mark)
            let o = mech(.anvil, of: foe, at: field.at + ahead * 14, yaw: field.yaw)
            o.health = 90000
            var blows: [Float] = []
            var last = o.health
            var strike = UserCmd(yaw: field.yaw, pitch: 0)
            for k in 0..<150 {
                strike.melee = k % 8 == 0 && k < 90
                o.vel = .zero
                o.pos = ground(field.at + ahead * 14)
                step(dt, strike)
                if o.health < last - 1 { blows.append(last - o.health) }
                last = o.health
                if m.jabT == 0 && k > 20 && !blows.isEmpty { break }
            }
            check("GABRIEL's spear at Mk \(["I", "II", "III"][mark - 1]) makes \(mark) quick move\(mark == 1 ? "" : "s in a row")", m.comboMoves == mark && blows.count == mark,
                  blows.map { f($0, 0) }.joined(separator: ", "))
        }

        // MARK: the clusters

        do {
            clean()
            let m = mech(.phasm, of: me, at: field.at, yaw: field.yaw)
            let o = mech(.anvil, of: foe, at: field.at + ahead * 45, yaw: field.yaw + .pi)
            o.health = 90000
            let look = aim(m, at: hip(o))
            step(0.3, look)
            var lob = look
            lob.grenade = true
            step(dt, lob)
            var splitAt: float3?, can: float3?
            var stuck = 0
            _ = step(until: 4, look) {
                if let g = game.thrownGrenades.first(where: { $0.kind == .cluster }) { can = g.pos }
                if splitAt == nil, game.thrownGrenades.contains(where: { $0.kind == .bomblet }) { splitAt = can }
                stuck = Swift.max(stuck, game.thrownGrenades.filter { $0.stuck?.mech == o.id }.count)
                return splitAt != nil && game.thrownGrenades.isEmpty
            }
            let short = splitAt.map { length($0 - hip(o)) - o.spec.radius } ?? -1
            check("a cluster grenade thrown at a mech splits about 15 m short of it, and most of its bomblets stick to it and go off on it",
                  stuck >= 12 && short > 10 && short < 19 && o.health < 88000, "\(stuck) of \(Mech.bomblets) stuck, split \(f(short)) m short, \(f(90000 - o.health, 0)) off it")

            // As far as it can: twice the 85 m it used to.
            let far = farthest()
            check("thrown as hard as it can be, over level ground it goes 170 m", far > 165 && far < 185, "\(f(far, 0)) m")
            func farthest() -> Float {
                let v = Game.lobVelocity(from: .zero, to: float3(0, 0, -1000), speed: Mech.clusterSpeed)
                var p = float3.zero, vel = v
                while p.y >= 0 {
                    vel.y -= Game.grenadeGravity * dt
                    p += vel * dt
                }
                return length(float2(p.x, p.z))
            }

            // One that walks over those lying in wait.
            let spot = ground(field.at + ahead * 30)
            o.pos = ground(field.at + ahead * 60)
            o.health = 90000
            o.vel = .zero
            game.thrownGrenades.removeAll()
            let down = aim(m, at: spot)
            (m.phasm.clusters, m.phasm.throwCool) = (1, 0)
            step(0.3, down)
            var lob2 = down
            lob2.grenade = true
            step(dt, lob2)
            var lying = 0
            _ = step(until: 3, down) {
                lying = game.thrownGrenades.filter { $0.kind == .bomblet && $0.resting }.count
                return lying >= Mech.bomblets - 2
            }
            let before = o.health
            o.pos = ground(spot)
            var trod = 0
            _ = step(until: 3, down) {
                trod = Swift.max(trod, game.thrownGrenades.filter { $0.stuck?.mech == o.id }.count)
                return game.thrownGrenades.isEmpty
            }
            check("on the ground they lie in wait, and stick to a mech that walks on them", lying >= Mech.bomblets - 2 && trod >= 2 && before == 90000 && o.health < 90000,
                  "\(lying) lay, \(trod) stuck, \(f(90000 - o.health, 0)) off it")
        }

        // MARK: the path of a throw

        do {
            clean()
            put(me, field.at)
            me.pitch = 0.1
            me.yaw = field.yaw
            me.grenades = 2
            let look = UserCmd(yaw: field.yaw, pitch: 0.1)
            var take = look
            take.selectSlot = 2
            step(dt, take)
            step(0.8, look)
            var hold = look
            hold.fire = true
            hold.firePressed = true
            step(dt, hold)
            hold.firePressed = false
            step(0.4, hold)
            let path = game.throwPath()
            let held = me.throwAim && game.thrownGrenades.isEmpty
            step(dt, look)
            var flown: [float3] = []
            _ = step(until: 2, look) {
                if let g = game.thrownGrenades.first { flown.append(g.pos) }
                return flown.count > 4 && length(game.thrownGrenades.first?.vel ?? .zero) < 12
            }
            var off: Float = 0
            if let path {
                for p in flown.prefix(Swift.max(0, path.points.count - 3)) {
                    off = Swift.max(off, path.points.indices.dropFirst().map { i -> Float in
                        let a = path.points[i - 1], b = path.points[i], ab = b - a
                        let t = simd_clamp(dot(p - a, ab) / Swift.max(dot(ab, ab), 1e-6), 0, 1)
                        return length(p - (a + ab * t))
                    }.min() ?? 99)
                }
            }
            check("a soldier holding Fire with a grenade out is shown its path, and let go, it flies it", held && path?.end != nil && flown.count > 20 && off < 0.5,
                  "\(path?.points.count ?? 0) points, \(flown.count) flown, \(f(off, 2)) m off at most")
            let m = mech(.phasm, of: me, at: field.at, yaw: field.yaw)
            step(0.2, look)
            m.phasm.grenadeAim = true
            let its = game.throwPath()
            m.phasm.grenadeAim = false
            check("and PHASM's, with where it splits on it", its?.end != nil && its?.splits != nil, "\(its?.points.count ?? 0) points")
        }

        // MARK: the MK-Ultra Shot

        do {
            clean()
            let s = mech(.sylvara, of: me, at: field.at, yaw: field.yaw, all: false)
            let t = mech(.standard, of: foe, at: field.at + ahead * 50, yaw: field.yaw + .pi)
            let a = mech(.standard, of: ally, at: field.at + ahead * 50 + right * 30, yaw: field.yaw + .pi)
            let b = mech(.standard, of: mate, at: field.at + ahead * 30 - right * 30, yaw: field.yaw)
            func look() -> UserCmd { aim(s, at: hip(t)) }
            // Only the MK-Ultra round in turn (`SylvaraRounds.swift`): its mend and surge rounds kept waiting.
            s.mendCool = 999
            s.surgeCool = 999
            step(0.2, look())
            // The MK-Ultra round loaded (the grenade's input) and fired at once.
            func fire() -> UserCmd { var c = look(); c.grenade = true; c.fire = true; return c }
            step(dt, { var c = look(); c.grenade = true; return c }())
            check("without it bought, SYLVARA has no MK-Ultra Shot: the load key loads nothing", s.ultraT == 0 && s.round == .standard, "")
            // Bought, at a station: its price, and its marks.
            let shop = Mech.tracks(.sylvara).first { $0.feature == .ultra }
            check("it is sold for SYLVARA at $8,000, and two marks more", shop?.steps.map { $0.price } == [8000, 6000, 9000] && RoyaleShopItem.item(for: .ultra, kind: .sylvara) == .sylvaraUltra,
                  "\((shop?.steps ?? []).map { $0.price })")
            s.features.insert(.ultra)
            // Each mark more is a new kind of round (`SylvaraRounds.swift`), not more of the MK-Ultra Shot.
            var kinds: [String] = []
            var same = true
            s.mendCool = 0
            s.surgeCool = 0
            for k in 1...3 {
                s.marks.set(.ultra, k)
                same = same && s.ultraTime == 12 && s.ultraRest == 60
                kinds.append(Mech.Round.allCases.filter { game.roundReady(s, $0) }.map(\.name).joined(separator: "+"))
            }
            check("each mark more gives her a new kind of special round: MK-Ultra, then mend, then surge; the MK-Ultra Shot stays as it was",
                  same && kinds == ["STANDARD+MK-ULTRA", "STANDARD+MK-ULTRA+MEND", "STANDARD+MK-ULTRA+MEND+SURGE"], kinds.joined(separator: ", "))
            s.marks = Mech.Marks()
            s.mendCool = 999
            s.surgeCool = 999

            // She kneels, rooted, and can be hurt.
            let stood = game.pose(of: s).pelvis.translation.y - s.pos.y
            let from = s.pos
            step(dt, look())
            step(dt, fire())
            var walk = look()
            walk.forward = 1
            walk.jump = true
            step(Mech.ultraCharge * 0.8, walk)
            let knelt = game.pose(of: s).pelvis.translation.y - s.pos.y
            let armor = s.health
            game.damageMech(s, 200, by: ally, at: hip(s), from: hip(a))
            check("she goes down on one knee to fire it, rooted to the spot, and can be hurt", s.ultraT > 0 && knelt < stood * 0.8 && length(s.pos - from) < 0.4 && !s.aloft && s.health < armor,
                  "hips \(f(stood)) m up, then \(f(knelt)); moved \(f(length(s.pos - from), 2)) m")
            _ = step(until: 1, look()) { me.mechID == t.id }
            check("it takes the mech it hits: its guns are hers, its own pilot riding along", me.mechID == t.id && t.pilot == me.id && t.captive == foe.id && foe.captive && s.pilot == nil && s.away == me.id,
                  "in \(me.mechID ?? -1), pilot \(t.pilot ?? -1)")
            check("it is on her side: her squad's friend, its own squad's enemy", t.squad == me.squad && a.squad != t.squad && !game.isEnemy(foe, me) && game.isEnemy(me, ally), "")
            check("nobody can climb into her while she is gone", game.mechToBoard(mate) == nil, "")
            // It shoots its own side, not hers.
            each = { (me.yaw, me.pitch) = (t.yaw, t.pitch) }
            for m in [a, b] { m.health = 20000 }
            func shootAt(_ o: Mech, _ seconds: Float) -> Float {
                let was = o.health
                for _ in 0..<Int(seconds / dt) {
                    var c = aim(t, at: hip(o))
                    c.fire = true
                    game.update(dt: dt, playerCmd: c)
                }
                return was - o.health
            }
            let theirs = shootAt(a, 1.2), ours = shootAt(b, 1.2)
            check("with it, they can shoot its own team's mechs and not their own", theirs > 100 && ours == 0, "\(f(theirs, 0)) off theirs, \(f(ours, 0)) off ours")
            let full = t.health
            game.damageMech(t, 300, by: ally, at: hip(t), from: hip(a))
            let hurt = full - t.health
            check("and its own team can shoot it", hurt > 50, "\(f(hurt, 0))")
            let was = s.health
            game.damageMech(s, 150, by: ally, at: hip(s), from: hip(a))
            check("and SYLVARA, left kneeling", s.health < was && game.pose(of: s).pelvis.translation.y - s.pos.y < stood * 0.8, "")
            let leftAt = t.trance
            each = nil
            _ = step(until: 14, UserCmd(yaw: t.yaw, pitch: 0)) { me.mechID == s.id }
            check("when its time is up they're back in her, and it is its own pilot's again", me.mechID == s.id && s.pilot == me.id && t.pilot == foe.id && t.squad == foe.squad && !foe.captive && t.captive == nil
                  && foe.mechID == t.id && s.ultraCool > s.ultraRest - 1 && leftAt > 3, "\(f(s.ultraCool)) s to the next")
            check("the next has to wait", { step(1); step(dt, fire()); return s.ultraT == 0 }(), "")

            // Let go early.
            func again() -> Bool {
                s.ultraCool = 0
                s.health = s.maxHealth
                t.health = t.maxHealth
                // (Fire with no round ready to load fires her standard round: its charge and reload over first.)
                step(Mech.chargeTime + Mech.sniperReload + 0.5, look())
                step(dt, fire())
                _ = step(until: 2, look()) { me.mechID == t.id }
                return me.mechID == t.id
            }
            if again() {
                step(1, UserCmd(yaw: t.yaw, pitch: 0))
                var use = UserCmd(yaw: t.yaw, pitch: 0)
                use.use = true
                step(dt, use)
                check("Use lets it go early", me.mechID == s.id && t.pilot == foe.id, "")
            } else { check("it takes the mech again", false) }
            // The mech it holds wrecked by its own side.
            if again() {
                step(0.5, UserCmd(yaw: t.yaw, pitch: 0))
                game.damageMech(t, 99999, by: ally, at: hip(t), from: hip(a))
                step(0.3)
                check("wrecked, it lets her go: back in SYLVARA, and the wreck throws its own pilot out", me.mechID == s.id && s.pilot == me.id && foe.mechID == nil && !foe.captive && me.alive, "")
            } else { check("it takes the mech again", false) }
            // SYLVARA wrecked.
            game.mechs.removeAll { $0 === t }
            let u = mech(.standard, of: foe, at: field.at + ahead * 50, yaw: field.yaw + .pi)
            s.ultraCool = 0
            s.health = s.maxHealth
            step(2, aim(s, at: hip(u)))
            var go = aim(s, at: hip(u))
            go.grenade = true
            go.fire = true
            step(dt, go)
            _ = step(until: 2, aim(s, at: hip(u))) { me.mechID == u.id }
            let held = me.mechID == u.id
            step(0.5, UserCmd(yaw: u.yaw, pitch: 0))
            // Its pilot tries to get out meanwhile, and can't.
            game.captiveRide(foe, u, cmd: UserCmd())
            var bail = UserCmd()
            bail.use = true
            game.captiveRide(foe, u, cmd: bail)
            game.captiveRide(foe, u, cmd: UserCmd())
            game.captiveRide(foe, u, cmd: bail)
            check("its own pilot can't get out of it", held && foe.mechID == u.id && foe.captive && u.captive == foe.id && u.pilot == me.id, "")
            game.damageMech(s, 99999, by: ally, at: hip(s), from: hip(a))
            step(0.3)
            check("SYLVARA wrecked, it is over: her pilot is out of both, and it is its own pilot's again", me.mechID == nil && u.pilot == foe.id && foe.mechID == u.id && !foe.captive
                  && u.squad == foe.squad && u.trance == 0, "in \(me.mechID ?? -1), its pilot \(u.pilot ?? -1)")
        }
        // The player's own taken: SYLVARA's feed in their headset, and no way out of it.
        do {
            clean()
            let hers = mech(.sylvara, of: foe, at: field.at + ahead * 50, yaw: field.yaw + .pi)
            let mine = mech(.standard, of: me, at: field.at, yaw: field.yaw)
            put(mate, field.at + right * 12)
            step(0.3, UserCmd(yaw: field.yaw, pitch: 0))
            let hud = HUD(game: game)
            let before = hud.hijacked
            game.beginMindControl(foe, hers, mine)
            step(0.3, UserCmd(yaw: field.yaw, pitch: 0))
            check("taken, the HUD shows them her feed (not before)", !before && hud.hijacked && me.captive && me.mechID == mine.id, "")
            let callouts = game.comms.callouts.count
            game.addPing(Ping(id: 9001, owner: mate.id, kind: .enemy, pos: field.at + ahead * 20, target: -1, label: "", life: PingKind.enemy.life))
            check("a squadmate's ping neither reads nor sounds in it", game.comms.callouts.count == callouts, "")
            game.addChat(name: mate.name, team: mate.team, text: "you there?")
            check("nor does anything said in chat, then or after", game.chatLines.last?.unheard == true, "")
            // Everything pressed at once: nothing comes of it.
            let pick = me.healPick, slot = me.holding
            var all = UserCmd(yaw: field.yaw + 1, pitch: 0.2)
            all.use = true
            all.fire = true
            all.grenade = true
            all.jump = true
            all.forward = 1
            all.drop = true
            all.heal = Consumable.medpack.rawValue
            all.selectSlot = 1
            all.inv = .pick(heal: pick == .medpack ? Consumable.patch.rawValue : Consumable.medpack.rawValue, explosive: me.explosivePick.rawValue)
            let at = mine.pos
            for k in 0..<60 {
                all.use = k % 10 < 5
                step(dt, all)
            }
            check("and nothing they press does anything: not Use to get out, not the inventory, not the mech", me.mechID == mine.id && me.captive && mine.captive == me.id
                  && me.healPick == pick && me.holding == slot && length(mine.pos - at) < 0.5 && !mine.firing && mine.pilot == foe.id, "moved \(f(length(mine.pos - at), 2)) m")
            game.endMindControl(hers)
            step(0.2, UserCmd(yaw: field.yaw, pitch: 0))
            game.addChat(name: mate.name, team: mate.team, text: "there you are")
            game.addPing(Ping(id: 9002, owner: mate.id, kind: .enemy, pos: field.at + ahead * 20, target: -1, label: "", life: PingKind.enemy.life))
            check("let go, it is theirs again, and the squad is heard again", !hud.hijacked && me.mechID == mine.id && mine.pilot == me.id && game.chatLines.last?.unheard == false
                  && game.comms.callouts.count == callouts + 1, "")
        }
        // A miss.
        do {
            clean()
            let s = mech(.sylvara, of: me, at: field.at, yaw: field.yaw)
            var c = UserCmd(yaw: field.yaw, pitch: 0.3)
            s.mendCool = 999
            s.surgeCool = 999
            step(0.2, c)
            c.grenade = true
            c.fire = true
            step(dt, c)
            step(Mech.ultraCharge + 0.2, UserCmd(yaw: field.yaw, pitch: 0.3))
            check("fired at nothing, it can be tried again soon", me.mechID == s.id && s.ultraCool > 5 && s.ultraCool <= Mech.ultraMiss, "\(f(s.ultraCool)) s")
        }

        // MARK: commandeering

        /// Up onto a mech's hull by the grapple, in the suit.
        func climb(_ m: Mech) -> Bool {
            me.mechID = nil
            me.kit.suit = true
            me.suitGuns = SuitGuns()
            put(me, m.pos - viewForward(yaw: field.yaw, pitch: 0) * 26)
            me.kit.suit = true
            let q = m.pos + float3(0, m.spec.hipHeight + m.spec.waist, 0)
            var yaw = field.yaw, pitch: Float = 0
            for _ in 0..<4 {
                (me.yaw, me.pitch) = (yaw, pitch)
                let to = q - game.suitPivot(me)
                yaw = atan2(-to.x, -to.z)
                pitch = asin(to.y / length(to))
            }
            let look = UserCmd(yaw: yaw, pitch: pitch)
            var hook = look
            hook.grapple = true
            step(dt, hook)
            return step(until: 4, look) { me.motion.hookRide > 0.2 } < 4
        }
        /// The two of them at it, each pressing so many times a second: who won, and how long it took.
        func fight(_ m: Mech, _ pilot: Soldier?, mine: Float, theirs: Float) -> (won: Bool, time: Float, began: Bool) {
            var t: Float = 0, began = false
            while t < 14 {
                var c = UserCmd(yaw: me.yaw, pitch: me.pitch)
                c.use = fmod(t * mine, 1) < 0.5
                var d = UserCmd(yaw: m.yaw, pitch: 0)
                d.use = fmod(t * theirs, 1) < 0.5
                d.forward = 1
                d.fire = true
                if began, let pilot, m.pilot == pilot.id { game.mechSimulate(pilot, m, cmd: d, dt: dt) }
                game.update(dt: dt, playerCmd: c)
                t += dt
                if m.contestBy == me.id { began = true }
                if began && m.contestBy == nil { break }
            }
            return (m.pilot == me.id, t, began)
        }
        func trial(_ kind: Mech.Kind, mine: Float, theirs: Float, empty: Bool = false) -> (won: Bool, time: Float, began: Bool, m: Mech)? {
            clean()
            let m = mech(kind, of: foe, at: field.at + ahead * 40, yaw: field.yaw + .pi)
            m.health = 90000
            if empty { game.leaveMech(foe, m, ejected: true) ; put(foe, field.at + right * 200) }
            guard climb(m) else { return nil }
            // (As a person is: a bot's mashing is its own.)
            foe.remoteControlled = true
            defer { foe.remoteControlled = false }
            let r = fight(m, empty ? nil : foe, mine: mine, theirs: theirs)
            return (r.won, r.time, r.began, m)
        }
        for (kind, mine, theirs, wins) in [(Mech.Kind.phasm, Float(5), Float(8), true), (.sylvara, 5, 8, true), (.phasm, 2, 9, false), (.standard, 7, 6, true), (.standard, 6, 8, false),
                                           (.anvil, 7, 7, false), (.anvil, 10, 5, true), (.cleric, 7, 7, false), (.cleric, 10, 5, true)] {
            guard let r = trial(kind, mine: mine, theirs: theirs) else {
                check("onto \(kind.spec.name)'s hull by the grapple", false)
                continue
            }
            check("commandeering \(kind.spec.name), \(Int(mine)) presses a second to \(Int(theirs)): \(wins ? "taken" : "shaken off")", r.began && r.won == wins, "\(f(r.time)) s")
            if r.won && wins && kind == .sylvara || r.won && kind == .anvil {
                check("won, it is theirs: the pilot out of it, and on its new side", r.m.owner == me.id && r.m.squad == me.squad && me.mechID == r.m.id && foe.mechID == nil && foe.alive && me.motion.hook == .none, "")
            }
            if r.won && kind == .anvil {
                check("and its pilot, thrown out, waits 5 s before they can climb into a mech or fight for it back",
                      foe.boardCool > Mech.kickedOutWait - 0.5 && game.mechToBoard(foe) == nil && game.hatchInReach(foe) == nil, "\(f(foe.boardCool)) s")
            }
            if !r.won && kind == .anvil {
                check("lost, they are flung off, and the grapple has to wait", me.mechID == nil && me.motion.hook == .none && me.motion.grappleCool > 4 && r.m.pilot == foe.id && length(me.vel) > 5, "")
            }
        }
        if let r = trial(.anvil, mine: 6, theirs: 0, empty: true) {
            check("an empty one fights nobody", r.won && r.time < 3 && r.m.owner == me.id, "\(f(r.time)) s")
        } else { check("onto an empty ANVIL's hull", false) }
        // The guns are locked meanwhile, on both sides, and it can't be climbed out of.
        do {
            clean()
            let m = mech(.standard, of: foe, at: field.at + ahead * 40, yaw: field.yaw + .pi)
            if climb(m) {
                foe.remoteControlled = true
                var c = UserCmd(yaw: me.yaw, pitch: me.pitch)
                c.use = true
                step(dt, c)
                let began = m.contestBy == me.id
                var fired = false
                for k in 0..<60 {
                    var d = UserCmd(yaw: m.yaw, pitch: 0)
                    d.fire = true
                    d.use = k % 20 == 0
                    game.mechSimulate(foe, m, cmd: d, dt: dt)
                    var mine = UserCmd(yaw: me.yaw, pitch: me.pitch)
                    mine.fire = true
                    mine.use = k % 12 == 0
                    let mag = me.mag[me.slot]
                    game.update(dt: dt, playerCmd: mine)
                    fired = fired || m.firing || me.mag[me.slot] < mag
                }
                check("while they fight for it neither can fire, and its pilot can't climb out", began && !fired && foe.mechID == m.id && m.contestBy == me.id, "\(f(m.contest, 2))")
                foe.remoteControlled = false
            } else { check("onto its hull", false) }
        }
        // A mech of theirs that an enemy's mind has: taking it back gives it to its own pilot.
        do {
            clean()
            let mine = mech(.standard, of: mate, at: field.at + ahead * 40, yaw: field.yaw + .pi)
            let s = mech(.sylvara, of: foe, at: field.at + ahead * 40 + right * 60, yaw: 0)
            game.beginMindControl(foe, s, mine)
            let enemy = mine.squad == foe.squad && mate.captive
            if climb(mine) {
                foe.remoteControlled = true
                let r = fight(mine, foe, mine: 10, theirs: 1)
                foe.remoteControlled = false
                check("a squadmate's mech an enemy's mind has, commandeered, goes back to its own pilot, and the enemy to their SYLVARA",
                      enemy && r.began && mine.pilot == mate.id && mine.squad == me.squad && !mate.captive && foe.mechID == s.id && me.mechID == nil, "")
            } else { check("onto its hull", false) }
        }

        // MARK: boarding on foot

        /// Someone's mech, left standing empty, its owner gone off.
        func empty(_ kind: Mech.Kind, of owner: Soldier, at p: float3? = nil) -> Mech {
            let m = mech(kind, of: owner, at: p ?? field.at + ahead * 40, yaw: field.yaw + .pi)
            game.leaveMech(owner, m, ejected: false)
            put(owner, field.at + right * 260)
            return m
        }
        /// The player on foot hitting Use so many times a second (trying to walk off all the while), with `tick` before
        /// each step: whether they got in, how long it took, whether it began, and how far they moved from where they
        /// held on.
        func mashOnFoot(_ m: Mech, rate: Float, seconds: Float = 14, _ tick: ((Float) -> Void)? = nil) -> (won: Bool, time: Float, began: Bool, drift: Float) {
            var t: Float = 0, began = false, drift: Float = 0
            var held: float3?
            while t < seconds {
                var c = UserCmd(yaw: me.yaw, pitch: me.pitch)
                c.use = fmod(t * rate, 1) < 0.5
                c.forward = 1
                tick?(t)
                game.update(dt: dt, playerCmd: c)
                t += dt
                if m.contestBy == me.id || m.contestRival == me.id {
                    began = true
                    // Measured in its own frame: where on it they hold.
                    let d = me.pos - m.pos
                    let local = float3(dot(d, float3(cos(m.yaw), 0, -sin(m.yaw))), d.y, dot(d, viewForward(yaw: m.yaw, pitch: 0)))
                    if let h = held { drift = Swift.max(drift, length(local - h)) } else { held = local }
                }
                if began && m.contestBy == nil { break }
            }
            return (m.pilot == me.id, t, began, drift)
        }
        func side(_ m: Mech) -> float3 { float3(cos(m.yaw), 0, -sin(m.yaw)) }
        // An enemy's mech standing empty, from the ground beside its leg.
        do {
            clean()
            let m = empty(.standard, of: foe)
            put(me, m.pos + side(m) * (m.spec.radius + 1))
            check("beside an enemy's empty mech, on foot, Use is for taking it", game.hatchToFight(me) === m && game.mashes(me) && game.mechToBoard(me) == nil, "")
            let r = mashOnFoot(m, rate: 8)
            check("alone, hitting Use, they are in it in a second or two, holding on meanwhile, and it's theirs", r.won && r.time < 2.5 && r.drift < 0.3 && m.owner == me.id && m.squad == me.squad && me.boarding == nil,
                  "\(f(r.time)) s, moved \(f(r.drift, 2)) m")
        }
        // From its top, as off a roof.
        do {
            clean()
            let m = empty(.anvil, of: foe)
            me.pos = m.pos + float3(0, m.spec.height + 0.3, 0)
            me.vel = .zero
            me.onGround = false
            let reach = game.hatchToFight(me) === m
            let r = mashOnFoot(m, rate: 8)
            check("an empty one can be taken from any height on it: from its top", reach && r.won, "\(f(r.time)) s")
        }
        // A squadmate's, standing empty: in at once, as before.
        do {
            clean()
            let m = empty(.standard, of: mate)
            put(me, m.pos + side(m) * (m.spec.radius + 1))
            var c = UserCmd(yaw: me.yaw, pitch: me.pitch)
            c.use = true
            step(dt, c)
            step(dt)
            check("a squadmate's empty mech is still climbed into at once", me.mechID == m.id && m.owner == mate.id, "")
        }
        // Two of them at it: a third squad's mech standing empty, the player taking it, an enemy bot pressing against them.
        for (rate, wins) in [(Float(10), true), (2, false)] {
            clean()
            let m = empty(.standard, of: third)
            put(me, m.pos + side(m) * (m.spec.radius + 1))
            var rivalled = false, mateCould = false
            let r = mashOnFoot(m, rate: rate) { _ in
                guard m.contestBy == me.id else { return }
                if ally.boarding == nil && m.contestRival == nil && ally.boardCool <= 0 {
                    put(ally, m.pos - side(m) * (m.spec.radius + 1))
                    put(mate, m.pos + ahead * (m.spec.radius + 1))
                }
                if m.contestRival == ally.id { rivalled = true }
                if game.hatchToFight(mate) != nil { mateCould = true }
            }
            check("two on foot fight for an empty mech, \(Int(rate)) presses a second against a bot's: \(wins ? "the player has it" : "the bot has it")",
                  r.began && rivalled && r.won == wins && (wins ? m.owner == me.id && ally.mechID == nil && ally.boardCool > 4 : m.pilot == ally.id && m.owner == ally.id && me.mechID == nil && me.boardCool > 4),
                  "\(f(r.time)) s")
            if wins { check("a squadmate of the one taking it can't fight them for it", !mateCould, "") }
        }
        // An enemy in it: only from above its hips.
        for (rate, theirs, wins) in [(Float(10), Float(5), true), (4, 9, false)] {
            clean()
            let m = mech(.standard, of: foe, at: field.at + ahead * 40, yaw: field.yaw + .pi)
            m.health = 90000
            put(me, m.pos + side(m) * (m.spec.radius + 1))
            let below = game.hatchToFight(me) == nil
            // Up beside its body, at the top of a jump off something.
            me.pos = m.pos + side(m) * (m.spec.radius + 1) + float3(0, m.spec.hipHeight - 0.6, 0)
            me.vel = .zero
            me.onGround = false
            let above = game.hatchToFight(me) === m
            foe.remoteControlled = true
            let at = m.pos
            let r = mashOnFoot(m, rate: rate) { t in
                var d = UserCmd(yaw: m.yaw, pitch: 0)
                d.use = fmod(t * theirs, 1) < 0.5
                d.forward = 1
                d.fire = true
                if m.contestBy == me.id, m.pilot == foe.id { game.mechSimulate(foe, m, cmd: d, dt: dt) }
            }
            foe.remoteControlled = false
            if wins {
                check("on foot, from the ground below its hips, a manned mech can't be fought for", below, "")
                check("above its hips, it can, and holding on they go wherever it does", above && r.began && r.drift < 0.3 && length(m.pos - at) > 1,
                      "moved \(f(r.drift, 2)) m on it, it \(f(length(m.pos - at))) m")
                check("\(Int(rate)) presses a second to its pilot's \(Int(theirs)): taken, its pilot out", r.won && m.owner == me.id && foe.mechID == nil && foe.alive, "\(f(r.time)) s")
            } else {
                check("\(Int(rate)) presses a second to its pilot's \(Int(theirs)): thrown off, with a wait before trying again", above && r.began && !r.won && m.pilot == foe.id
                      && me.mechID == nil && me.boarding == nil && me.boardCool > 4 && game.hatchToFight(me) == nil, "\(f(r.time)) s")
            }
        }
        // A bot goes and takes an enemy's mech it finds standing empty.
        do {
            clean()
            let m = empty(.standard, of: foe)
            put(me, field.at + right * 300)
            put(third, m.pos - ahead * 30 + right * 4)
            third.brain = BotBrain(soldier: third)
            let t = step(until: 25) { third.mechID == m.id }
            check("a bot on foot goes and takes an enemy's mech left standing empty", third.mechID == m.id && m.owner == third.id, "\(f(t)) s")
            third.brain = nil
        }

        print(failures == 0 ? "All takeover checks passed" : "\(failures) takeover check(s) FAILED")
        return failures == 0
    }
}
