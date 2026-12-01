import Foundation
import simd

/// Part of `--feature-test`: bots' three skills (`BotSkills`, `Bot.swift`). Each tier rolls skills adding up to its
/// totals (a newb 1/1/1, a normal bot 4 to 7 with every skill at every level, a hard one 8, an evil one 9); aim skill
/// picks the aim; on Saltline, in a fight, a newb mover stands and shoots while a quick one never stops sidestepping; a
/// newb strategist throws no grenades and a sharp one does; and a sharp one hears a shot further off than a normal one,
/// a newb none at all.
enum BotSkillTest {
    static func run(_ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }

        // The tiers' rolls.
        do {
            var ok = true
            var normalSeen = Set<String>()
            for _ in 0..<400 {
                for tier in BotDifficulty.allCases {
                    let s = BotSkills.roll(tier)
                    if !tier.totals.contains(s.total) || s.tier != tier { ok = false }
                    for v in [s.movement, s.aim, s.strategy] where !(1...3).contains(v) { ok = false }
                    if tier == .normal { normalSeen.insert("m\(s.movement)a\(s.aim)s\(s.strategy)") }
                }
            }
            let fits = BotSkills.all.filter { BotDifficulty.normal.totals.contains($0.total) }.count
            check("bot skills: a newb is 1/1/1, an evil bot 3/3/3, a hard one adds up to 8, a normal one 4 to 7", ok
                  && BotSkills.roll(.newb) == BotSkills(movement: 1, aim: 1, strategy: 1) && BotSkills.roll(.evil) == BotSkills(movement: 3, aim: 3, strategy: 3))
            check("bot skills: normal bots come in every mix that adds up to 4 to 7", normalSeen.count == fits, "\(normalSeen.count) of \(fits)")
            check("bot skills: the tier goes by the total", BotSkills(movement: 1, aim: 1, strategy: 2).tier == .normal
                  && BotSkills(movement: 3, aim: 2, strategy: 3).tier == .hard && BotSkills(movement: 3, aim: 3, strategy: 1).tier == .normal
                  && BotDifficulty.allCases.map(\.label) == ["NEWB", "NORMAL", "HARD", "EVIL"] && BotDifficulty.evil.next == .newb)
        }

        // On Saltline: one bot (the one being measured) and an enemy in the open in front of it.
        let map = GameMap(id: .saltline)
        let g = Game(map: map)
        g.settings.setBotCount(2, team: .attackers)
        g.settings.setBotCount(2, team: .defenders)
        g.setupTeams(player: CharacterRoster.fallback, name: "Watcher")
        g.startMatch()
        g.phase = .live
        g.timeLeft = Game.roundTime
        g.playerAutopilot = false
        guard let bot = g.soldiers.first(where: { !$0.isPlayer && $0.team == .attackers }),
              let foe = g.soldiers.first(where: { !$0.isPlayer && $0.team == .defenders }) else {
            check("bot skills: a bot and an enemy to measure with", false)
            return
        }
        for s in g.soldiers where s !== bot {
            s.brain = nil
            s.pos = float3(0, -60, 0)
        }
        let dt: Float = 1 / 60
        func ground(_ q: float3) -> float3 { float3(q.x, map.world.groundHeight(at: q + float3(0, 2, 0)), q.z) }
        // An open stretch: from the bot's start, the way with the most room.
        let start = ground(bot.pos)
        var way = float3(0, 0, -1), room: Float = 0
        for k in 0..<16 {
            let a = Float(k) * .pi / 8
            let d = float3(sin(a), 0, cos(a))
            let clear = map.world.raycast(origin: start + float3(0, 1.2, 0), dir: d, maxT: 40)?.t ?? 40
            if clear > room { room = clear; way = d }
        }
        let range = Swift.min(14, room - 2)
        func stage(_ skills: BotSkills) {
            bot.botSkills = skills
            bot.brain = BotBrain(soldier: bot)
            bot.alive = true
            bot.health = 100
            bot.pos = start
            bot.vel = .zero
            bot.yaw = atan2(-way.x, -way.z)
            bot.grenades = 0
            bot.flashbangs = 0
            foe.alive = true
            foe.health = 100
            foe.pos = ground(start + way * range)
            foe.vel = .zero
            // Already onto the foe in front of it, as a bot is once it has seen someone.
            bot.brain!.aimYaw = bot.yaw
            bot.brain!.target = foe
            bot.brain!.hasLOS = true
        }
        /// Seconds of the fight: the foe kept alive and where it stood; gives back how far the bot went sideways.
        func fight(_ seconds: Float, each: () -> Void = {}) -> Float {
            let right = normalize(cross(way, float3(0, 1, 0)))
            var sideways: Float = 0
            var last = bot.pos
            for _ in 0..<Int(seconds / dt) {
                foe.health = 100
                foe.alive = true
                foe.vel = .zero
                each()
                g.update(dt: dt, playerCmd: UserCmd())
                sideways += abs(dot(bot.pos - last, right))
                last = bot.pos
                if !bot.alive { bot.alive = true; bot.health = 100 }
            }
            return sideways
        }

        // Aim skill picks the aim.
        stage(BotSkills(movement: 2, aim: 1, strategy: 2))
        let aims = (1...3).map { level -> BotAim in
            bot.botSkills.aim = level
            return bot.brain!.aim
        }
        check("bot skills: aim 1, 2 and 3 aim as the newb, normal and hard aim do", aims == [.easy, .normal, .hard])

        // Movement: a newb stands and shoots, a quick mover keeps sidestepping.
        stage(BotSkills(movement: 1, aim: 2, strategy: 2))
        let still = fight(4)
        stage(BotSkills(movement: 3, aim: 2, strategy: 2))
        let quick = fight(4)
        check("bot skills: in a fight a newb mover stands and shoots, a quick one keeps sidestepping", still < 0.6 && quick > 1.5,
              String(format: "%.1f m sideways, and %.1f m (%.0f m apart)", still, quick, range))

        // Strategy: grenades.
        func throwsIn(_ strategy: Int) -> Int {
            stage(BotSkills(movement: 2, aim: 2, strategy: strategy))
            var thrown = 0, throwing = false
            _ = fight(30) {
                bot.grenades = Swift.max(bot.grenades, 2)
                if bot.throwT > 0 && !throwing { thrown += 1 }
                throwing = bot.throwT > 0
            }
            return thrown
        }
        let newbThrows = throwsIn(1), sharpThrows = throwsIn(3)
        check("bot skills: a newb strategist throws no grenades, a sharp one does", newbThrows == 0 && sharpThrows > 0,
              "\(newbThrows) and \(sharpThrows)")

        // Strategy: hearing. A shot 45 m off, out of sight.
        func hears(_ strategy: Int, at metres: Float) -> Bool {
            stage(BotSkills(movement: 2, aim: 2, strategy: strategy))
            foe.pos = float3(0, -60, 0)
            g.update(dt: dt, playerCmd: UserCmd())
            bot.brain!.heardAge = 99
            g.noiseEvents.append((start + float3(metres, 0, 0), foe.team, 0))
            g.update(dt: dt, playerCmd: UserCmd())
            return bot.brain!.heardAge < 1
        }
        check("bot skills: a sharp strategist hears a shot 45 m off, a normal one doesn't, a newb not even at 20 m",
              hears(3, at: 45) && !hears(2, at: 45) && hears(2, at: 20) && !hears(1, at: 20))
    }
}
