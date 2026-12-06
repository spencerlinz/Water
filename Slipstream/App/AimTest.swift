import Foundation
import simd

/// `--aim-test`: controller aim assist without a window. First a measurement of what it does (printed as a table, never
/// failing): who it takes as a target in a team match, a battle royale and a zombie night, how wide its window is, how
/// much it slows the stick and how hard it pulls, and how that changes with distance. Then the rules, as checks: a
/// squadmate or teammate in front of the aim is never helped onto, an enemy (and any of the dead) always is, nobody
/// through a wall, and less help the further off they are.
enum AimTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let dt: Float = 1 / 60

        // MARK: the three kinds of match

        // A team match on Saltline (5v5 charge), the player's side and the other.
        let teamGame = Game(map: GameMap(id: .saltline))
        teamGame.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        teamGame.startMatch()
        teamGame.phase = .live
        // A battle royale on Timberfall, squads of three.
        let royaleMap = GameMap(id: .timberfall)
        if royaleMap.royale == nil { royaleMap.royale = RoyaleSim.makeTestLayout(royaleMap) }
        let royaleGame = Game(map: royaleMap)
        royaleGame.playerAutopilot = true
        royaleGame.setupRoyale(player: CharacterRoster.fallback, size: 3, players: 30, seed: 7)
        // A zombie night: a squad of four, and the dead.
        let zombieGame = Game(map: GameMap(id: .timberfallNight))
        zombieGame.playerAutopilot = true
        zombieGame.setupRoyale(player: CharacterRoster.fallback, size: 4, players: 4, seed: 9, skill: 0.7)

        for g in [teamGame, royaleGame, zombieGame] {
            for s in g.soldiers where !s.isPlayer {
                s.brain = nil
            }
            g.player.alive = true
            g.player.health = 100
        }

        // MARK: a stage: the player somewhere open, everyone else put out of the way

        struct Stage {
            let game: Game
            let me: Soldier
            let origin: float3
            let yaw: Float
            /// Furthest clear sight along the yaw, in metres.
            let clear: Float
        }
        func park(_ g: Game) {
            for (i, s) in g.soldiers.enumerated() where !s.isPlayer {
                s.pos = float3(Float(i) * 3 - 600, -200, -600)
                s.vel = .zero
                s.kit.downed = false
                // Off the royale's dropship, on the ground like everyone in a fight.
                s.kit.aboard = false
                if s.zombie != nil { s.alive = false } else { s.alive = true }
            }
        }
        func ground(_ g: Game, _ x: Float, _ z: Float) -> Float {
            g.world.groundHeight(at: float3(x, (g.map.terrain?.height(x, z) ?? 0) + 3, z))
        }
        /// The longest open line from a few candidate spots: chest high, clear every 2.5 m out to 90 m if it can be.
        func stage(_ g: Game) -> Stage {
            let me = g.player!
            var spots = [me.pos]
            if let z = g.royale?.zombies { spots.insert(z.camp, at: 0) }
            for s in g.soldiers.prefix(12) { spots.append(s.pos) }
            var best = Stage(game: g, me: me, origin: me.pos, yaw: 0, clear: 0)
            for spot in spots {
                let o = float3(spot.x, ground(g, spot.x, spot.z), spot.z)
                for step in 0..<36 {
                    let yaw = Float(step) * .pi / 18
                    let dir = float3(-sin(yaw), 0, -cos(yaw))
                    let eye = o + float3(0, Body.standEye, 0)
                    var reach: Float = 0
                    var d: Float = 2.5
                    while d <= 90 {
                        let q = o + dir * d
                        let chest = float3(q.x, ground(g, q.x, q.z) + Body.standHeight * 0.72, q.z)
                        guard g.world.canSee(eye, chest) else { break }
                        reach = d
                        d += 2.5
                    }
                    if reach > best.clear { best = Stage(game: g, me: me, origin: o, yaw: yaw, clear: reach) }
                    if best.clear >= 90 { break }
                }
                if best.clear >= 90 { break }
            }
            return best
        }
        func place(_ st: Stage, _ s: Soldier, at d: Float, side: Float = 0) {
            let dir = float3(-sin(st.yaw), 0, -cos(st.yaw))
            let across = float3(cos(st.yaw), 0, -sin(st.yaw))
            let q = st.origin + dir * d + across * side
            s.pos = float3(q.x, ground(st.game, q.x, q.z), q.z)
            s.vel = .zero
            s.alive = true
            s.health = 100
            s.crouch = 0
        }
        func setUp(_ st: Stage) {
            park(st.game)
            st.me.pos = st.origin
            st.me.vel = .zero
            st.me.crouch = 0
            st.me.alive = true
            st.me.kit.downed = false
            st.me.kit.aboard = false
        }
        func aim(_ st: Stage, at s: Soldier, yawOff: Float = 0, pitchOff: Float = 0) {
            let to = s.chest - st.me.eye
            st.me.yaw = wrapAngle(atan2(-to.x, -to.z) + yawOff)
            st.me.pitch = asin(simd_clamp(to.y / length(to), -1, 1)) + pitchOff
        }

        // MARK: what the assist does to one target

        struct Reading {
            var targeted = false
            var lookScale: Float = 1
            /// The widest offset, in degrees, at which it still takes them.
            var window: Float = 0
            /// How much of a one degree miss it closes in half a second of turning the stick.
            var pulled: Float = 0
        }
        func read(_ st: Stage, _ s: Soldier) -> Reading {
            var r = Reading()
            let assist = AimAssist()
            aim(st, at: s)
            let centre = assist.update(game: st.game, me: st.me, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
            r.targeted = centre.target == s.id
            r.lookScale = centre.lookScale
            var off: Float = 0.25
            while off <= 12 {
                assist.reset()
                aim(st, at: s, yawOff: off * .pi / 180)
                let o = assist.update(game: st.game, me: st.me, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
                if o.target != s.id { break }
                r.window = off
                off += 0.25
            }
            assist.reset()
            let miss: Float = .pi / 180
            aim(st, at: s, yawOff: miss)
            let start = st.me.yaw
            for _ in 0..<30 {
                let o = assist.update(game: st.game, me: st.me, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
                st.me.yaw = wrapAngle(st.me.yaw + o.yaw)
                st.me.pitch += o.pitch
            }
            r.pulled = -wrapAngle(st.me.yaw - start) / miss
            return r
        }
        func describe(_ r: Reading) -> String {
            r.targeted || r.window > 0
                ? String(format: "TARGETED  slows stick to %3.0f%%  window %4.2f deg  pulls %3.0f%% of a 1 deg miss in 0.5 s",
                         r.lookScale * 100, r.window, r.pulled * 100)
                : "ignored"
        }

        let teamStage = stage(teamGame), royaleStage = stage(royaleGame), zombieStage = stage(zombieGame)
        print(String(format: "stages: team %.0f m clear, royale %.0f m clear, zombies %.0f m clear",
                     teamStage.clear, royaleStage.clear, zombieStage.clear))

        // MARK: 1. measure

        print("---- MEASURE: who it helps onto (one at a time, 15 m in front, aimed at their chest)")
        let me = teamGame.player!
        let teammate = teamGame.soldiers.first { !$0.isPlayer && $0.team == me.team }!
        let teamEnemy = teamGame.soldiers.first { $0.team != me.team }!
        setUp(teamStage)
        place(teamStage, teammate, at: 15)
        print("team match   teammate                         : \(describe(read(teamStage, teammate)))")
        setUp(teamStage)
        place(teamStage, teamEnemy, at: 15)
        print("team match   enemy                            : \(describe(read(teamStage, teamEnemy)))")

        let rp = royaleGame.player!
        let mates = royaleGame.soldiers.filter { !$0.isPlayer && $0.squad == rp.squad }
        let foes = royaleGame.soldiers.filter { $0.squad != rp.squad && !$0.npc }
        let mateOtherLook = mates.first { $0.team != rp.team }, mateSameLook = mates.first { $0.team == rp.team }
        let foeSameLook = foes.first { $0.team == rp.team }, foeOtherLook = foes.first { $0.team != rp.team }
        let royaleCases: [(String, Soldier?)] = [
            ("squadmate in the other team's uniform", mateOtherLook), ("squadmate in your team's uniform", mateSameLook),
            ("enemy in your team's uniform", foeSameLook), ("enemy in the other team's uniform", foeOtherLook),
        ]
        for (name, s) in royaleCases {
            guard let s else {
                print("royale       \(name.padding(toLength: 33, withPad: " ", startingAt: 0)): (none in this match)")
                continue
            }
            setUp(royaleStage)
            place(royaleStage, s, at: 15)
            print("royale       \(name.padding(toLength: 33, withPad: " ", startingAt: 0)): \(describe(read(royaleStage, s)))")
        }
        if let s = mateOtherLook ?? mateSameLook {
            setUp(royaleStage)
            place(royaleStage, s, at: 15)
            s.kit.downed = true
            print("royale       downed squadmate                 : \(describe(read(royaleStage, s)))")
            s.kit.downed = false
        }
        if let s = foeSameLook ?? foeOtherLook {
            setUp(royaleStage)
            place(royaleStage, s, at: 15)
            s.kit.downed = true
            print("royale       downed enemy                     : \(describe(read(royaleStage, s)))")
            s.kit.downed = false
        }

        let zp = zombieGame.player!
        let squad = zombieGame.soldiers.filter { !$0.isPlayer && $0.zombie == nil }
        let dead = zombieGame.soldiers.filter { $0.zombie != nil }
        let deadSame = dead.first { $0.team == zp.team }, deadOther = dead.first { $0.team != zp.team }
        let mateZ = squad.first { $0.team != zp.team } ?? squad.first
        for (name, s) in [("squadmate", mateZ), ("zombie in your team's colour", deadSame), ("zombie in the other's colour", deadOther)] {
            guard let s else { continue }
            setUp(zombieStage)
            place(zombieStage, s, at: 15)
            print("zombies      \(name.padding(toLength: 33, withPad: " ", startingAt: 0)): \(describe(read(zombieStage, s)))")
        }

        // On the longest open line of the three matches: an enemy in the other uniform, whom the old aim assist helped
        // onto too, so the numbers compare.
        let longFoe = royaleStage.clear > teamStage.clear ? foeOtherLook ?? foeSameLook : nil
        let (farStage, farEnemy) = longFoe.map { (royaleStage, $0) } ?? (teamStage, teamEnemy)
        print("---- MEASURE: an enemy at each distance (\(farStage.game === teamGame ? "team match" : "royale"))")
        var byDistance: [(Float, Reading)] = []
        for d: Float in [5, 10, 20, 35, 50, 65, 75, 85] where d <= farStage.clear {
            setUp(farStage)
            place(farStage, farEnemy, at: d)
            let r = read(farStage, farEnemy)
            byDistance.append((d, r))
            print(String(format: "%3.0f m: ", d) + describe(r))
        }

        print("---- MEASURE: behind a wall")
        // A spot with something solid between the player and a target 6 to 20 m off.
        var wall: (Stage, Float)?
        search: for st in [royaleStage, teamStage] {
            setUp(st)
            for step in 0..<72 {
                let yaw = Float(step) * .pi / 36
                let s2 = Stage(game: st.game, me: st.me, origin: st.origin, yaw: yaw, clear: 0)
                for d: Float in stride(from: 6, through: 20, by: 1) {
                    let probe = st.game === teamGame ? teamEnemy : (foeSameLook ?? foeOtherLook!)
                    place(s2, probe, at: d)
                    let eye = st.me.eye
                    // Solid, not leaves: nothing in the line of sight at all.
                    if !st.game.world.lineOfSight(eye, probe.chest) && !st.game.world.lineOfSight(eye, probe.headCenter) {
                        wall = (s2, d)
                        break search
                    }
                }
            }
        }
        if let (st, d) = wall {
            let foe = st.game === teamGame ? teamEnemy : (foeSameLook ?? foeOtherLook!)
            setUp(st)
            place(st, foe, at: d)
            print(String(format: "%@ enemy %.0f m away behind a wall: ", st.game === teamGame ? "team match" : "royale", d) + describe(read(st, foe)))
        } else {
            print("no wall found to stand behind")
        }

        // MARK: 2. the rules

        print("---- CHECKS")
        func targetFor(_ st: Stage, aimAt s: Soldier, yawOff: Float = 0) -> AimAssist.Output {
            let a = AimAssist()
            aim(st, at: s, yawOff: yawOff)
            return a.update(game: st.game, me: st.me, strength: 1, stickActive: true, moving: false, firing: false, dt: dt)
        }
        /// A friend straight ahead and an enemy just to the side of them, a little further off: help goes to the enemy.
        func friendAndEnemy(_ st: Stage, friend: Soldier, enemy: Soldier, label: String) {
            setUp(st)
            place(st, friend, at: 12)
            place(st, enemy, at: 20, side: 0.9)
            var onFriend = false
            var onEnemy = false
            for i in 0...16 {
                // Sweep the aim across both of them.
                let off = (Float(i) - 8) * 0.004
                let out = targetFor(st, aimAt: friend, yawOff: off)
                if out.target == friend.id { onFriend = true }
                if out.target == enemy.id { onEnemy = true }
            }
            check("\(label): sweeping across a friend and an enemy beside them, it helps onto the enemy and never the friend",
                  onEnemy && !onFriend, "enemy \(onEnemy) friend \(onFriend)")
            setUp(st)
            place(st, friend, at: 12)
            let alone = targetFor(st, aimAt: friend)
            let r = read(st, friend)
            check("\(label): a friend alone in front: no slowdown, no pull", alone.target == nil && alone.lookScale == 1 && abs(r.pulled) < 0.001,
                  "scale \(alone.lookScale) pulled \(r.pulled)")
        }
        friendAndEnemy(teamStage, friend: teammate, enemy: teamEnemy, label: "team match")
        for mate in [mateOtherLook, mateSameLook].compactMap({ $0 }) {
            friendAndEnemy(royaleStage, friend: mate, enemy: foeSameLook ?? foeOtherLook!,
                           label: "royale, squadmate in \(mate.team == rp.team ? "your" : "the other") team's uniform")
        }
        for foe in [foeSameLook, foeOtherLook].compactMap({ $0 }) {
            setUp(royaleStage)
            place(royaleStage, foe, at: 15)
            check("royale: an enemy in \(foe.team == rp.team ? "your" : "the other") team's uniform is helped onto",
                  targetFor(royaleStage, aimAt: foe).target == foe.id)
        }
        if let mate = mateZ {
            for z in [deadSame, deadOther].compactMap({ $0 }) {
                friendAndEnemy(zombieStage, friend: mate, enemy: z, label: "zombies, \(z.team == zp.team ? "same" : "other") colour")
            }
        }
        if let mate = mateOtherLook ?? mateSameLook {
            setUp(royaleStage)
            place(royaleStage, mate, at: 12)
            mate.kit.downed = true
            check("royale: never onto a downed squadmate", targetFor(royaleStage, aimAt: mate).target == nil)
            mate.kit.downed = false
        }
        if let foe = foeSameLook ?? foeOtherLook, let other = foes.first(where: { $0 !== foe }) {
            setUp(royaleStage)
            place(royaleStage, foe, at: 14)
            foe.kit.downed = true
            check("royale: a downed enemy can still be helped onto", targetFor(royaleStage, aimAt: foe).target == foe.id)
            place(royaleStage, other, at: 16, side: 0.35)
            let both = targetFor(royaleStage, aimAt: foe, yawOff: 0.008)
            check("royale: but one still standing comes first", both.target == other.id, "\(String(describing: both.target))")
            foe.kit.downed = false
        }

        if let (st, d) = wall {
            let foe = st.game === teamGame ? teamEnemy : (foeSameLook ?? foeOtherLook!)
            setUp(st)
            place(st, foe, at: d)
            let r = read(st, foe)
            check("never onto an enemy behind a wall", !r.targeted && r.window == 0 && abs(r.pulled) < 0.001, describe(r))
            // A friend in the open in front of that wall changes nothing.
            let friend = st.game === teamGame ? teammate : (mateOtherLook ?? mateSameLook!)
            place(st, friend, at: Swift.max(d - 4, 2.5), side: 0.6)
            let out = targetFor(st, aimAt: foe)
            check("and a friend in the open in front of the wall isn't helped onto instead", out.target == nil && out.lookScale == 1,
                  "\(String(describing: out.target)) scale \(out.lookScale)")
        } else {
            check("a wall to test against", false)
        }

        // Weaker with distance: the pull, the slowdown and the window all fall away, and nothing far off.
        let near = byDistance.filter { $0.0 >= 10 }
        let pulls = near.map(\.1.pulled)
        check("the pull gets weaker with distance", zip(pulls, pulls.dropFirst()).allSatisfy { $0.0 > $0.1 + 0.005 || $0.1 == 0 },
              near.map { String(format: "%.0f m %.0f%%", $0.0, $0.1.pulled * 100) }.joined(separator: ", "))
        let slows = near.map(\.1.lookScale)
        check("and so does the slowdown", zip(slows, slows.dropFirst()).allSatisfy { $0.0 <= $0.1 + 0.0001 } && (slows.last ?? 1) > (slows.first ?? 1),
              near.map { String(format: "%.0f m %.0f%%", $0.0, $0.1.lookScale * 100) }.joined(separator: ", "))
        if let far = byDistance.first(where: { $0.0 >= 80 }) {
            check("nothing at all past 80 m", !far.1.targeted, describe(far.1))
        }

        print(failures == 0 ? "All aim assist checks passed" : "\(failures) aim assist check(s) FAILED")
        return failures == 0
    }
}
