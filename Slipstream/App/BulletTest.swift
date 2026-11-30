import Foundation
import simd

/// Part of `--feature-test`: bullets that travel (`Bullets.swift`), fired high over Saltline where nothing is in the
/// way. One at someone 8 m off hits as it is fired; one at someone 200 m off takes about as long as its speed says to
/// get there; one fired level has not dropped at 25 m and has dropped about what `bulletDrop` says at 300 m; aimed at
/// the head 300 m off it lands lower, and held over by the drop it hits; a client's drawn bullet hurts nobody; a wall
/// stops one.
enum BulletTest {
    static func run(_ report: (String, Bool, String) -> Void) {
        func check(_ name: String, _ ok: Bool, _ detail: String = "") { report(name, ok, detail) }
        let dt: Float = 1 / 60
        let map = GameMap(id: .saltline)
        let g = Game(map: map)
        var settings = MatchSettings()
        settings.setBotCount(1, team: .attackers)
        settings.setBotCount(1, team: .defenders)
        g.settings = settings
        g.setupTeams(player: CharacterRoster.fallback, name: "Shooter")
        g.startMatch()
        g.phase = .live
        let p = g.player!
        guard let enemy = g.soldiers.first(where: { $0.team != p.team }) else {
            check("bullets: someone to shoot at", false)
            return
        }
        for s in g.soldiers { s.brain = nil }
        let ak = WeaponDef.def(.rifle)
        let up: Float = 300
        let eye = float3(0, up + Body.standEye, 0)

        /// Someone `distance` m ahead (along -z), whole; a bullet at `aim` on them; how many steps until they are hurt
        /// (0: as it was fired), or nil, and where it struck (the zone of the last hit).
        func shoot(at distance: Float, aim: (Soldier) -> float3, visual: Bool = false) -> (steps: Int?, headshot: Bool) {
            g.bullets.removeAll()
            enemy.alive = true
            enemy.health = 100
            enemy.armor = 0
            enemy.pos = float3(0, up, -distance)
            enemy.vel = .zero
            p.pos = float3(0, up, 0)
            let headshotsBefore = p.matchHeadshots
            let dir = normalize(aim(enemy) - eye)
            g.spawnBullet(p, ak, origin: eye, dir: dir, muzzle: eye, visual: visual)
            var steps = 0
            while enemy.health >= 100 && enemy.alive && steps < 120 && !g.bullets.isEmpty {
                g.updateBullets(dt: dt)
                steps += 1
            }
            let hurt = enemy.health < 100 || !enemy.alive
            return (hurt ? steps : nil, p.matchHeadshots > headshotsBefore)
        }
        let chest: (Soldier) -> float3 = { $0.pos + float3(0, Body.standEye - 0.35, 0) }
        let head: (Soldier) -> float3 = { $0.pos + float3(0, Body.standEye, 0) }

        let near = shoot(at: 8, aim: chest)
        check("bullets: someone 8 m off is hit as the shot is fired", near.steps == 0, "\(near.steps.map(String.init) ?? "missed") steps")
        let far = shoot(at: 200, aim: chest)
        let expected = 200 / ak.muzzleVelocity
        let took = Float(far.steps ?? 0) * dt + Game.bulletFirstStep
        check("bullets: someone 200 m off is hit as long after as the bullet takes to get there", far.steps != nil && abs(took - expected) < 0.05,
              String(format: "%.2f s, %.2f s at %.0f m/s", took, expected, ak.muzzleVelocity))

        // The drop: a bullet fired level into the empty sky, followed.
        g.bullets.removeAll()
        enemy.pos = float3(0, -60, 0)
        g.spawnBullet(p, ak, origin: eye, dir: float3(0, 0, -1), muzzle: eye, visual: false)
        var at25: Float?, at300: Float?
        for _ in 0..<120 {
            guard let b = g.bullets.first else { break }
            if at25 == nil && b.travelled >= Game.bulletZero - 1 { at25 = eye.y - b.pos.y }
            if b.travelled >= 300 {
                // (Back to 300 m along its way, from where this step left it.)
                at300 = eye.y - b.pos.y
                break
            }
            g.updateBullets(dt: dt)
        }
        let predicted = Game.bulletDrop(over: 300, speed: ak.muzzleVelocity)
        check("bullets: none of the drop by 25 m", (at25 ?? 1) < 0.01, String(format: "%.3f m", at25 ?? -1))
        check("bullets: about what the sights are told to hold over by 300 m", at300.map { $0 > predicted * 0.8 && $0 < predicted * 1.6 } ?? false,
              String(format: "%.2f m, %.2f m held over", at300 ?? -1, predicted))

        // Aimed at a head 300 m off, it lands lower; held over by the drop, on the head.
        let low = shoot(at: 300, aim: head)
        check("bullets: aimed straight at a head 300 m off, it lands lower", !low.headshot, low.steps == nil ? "missed" : "a body shot")
        let held = shoot(at: 300, aim: { head($0) + float3(0, Game.bulletDrop(over: 300, speed: ak.muzzleVelocity), 0) })
        check("bullets: held over by the drop, it hits", held.steps != nil, held.headshot ? "a headshot" : "a body shot")

        // Seen only.
        let drawn = shoot(at: 50, aim: chest, visual: true)
        check("bullets: a client's own drawn bullet hurts nobody", drawn.steps == nil && enemy.health == 100)

        // A wall: fired down at the ground from just above it, it goes no further.
        g.bullets.removeAll()
        let ground = float3(0, g.world.groundHeight(at: float3(0, 2, 22)), 22)
        g.spawnBullet(p, ak, origin: ground + float3(0, 1, 0), dir: float3(0, -1, 0), muzzle: ground + float3(0, 1, 0), visual: false)
        for _ in 0..<5 where !g.bullets.isEmpty { g.updateBullets(dt: dt) }
        check("bullets: the ground stops one", g.bullets.isEmpty)
    }
}
