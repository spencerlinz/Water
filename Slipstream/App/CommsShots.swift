import Foundation
import Metal
import simd

/// `--comms-shots <dir>`: squad comms (`HUDComms.swift`) rendered with the HUD and no window. First a team match, for
/// the compass under the score and the messages moved below it; then Big Austin: the compass with squadmates, your
/// mech, a buy station and the next ring on it; a location ping in the world and on the compass; an enemy ping; loot,
/// mech and station pings; the ping wheel; a ping off the screen held at its edge; name tags at a few distances, one
/// behind a wall and one on a downed squadmate; the callouts; and pings on the minimap and the full map.
enum CommsShots {
    static func run(directory: String) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        var shot = 0
        func path(_ name: String) -> String {
            shot += 1
            return "\(directory)/\(String(format: "%02d", shot))_\(name).png"
        }
        teamShots(path)
        royaleShots(path)
    }

    // MARK: a team match

    static func teamShots(_ path: (String) -> String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        let map = GameMap(id: .saltline)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        game.settings.setBotCount(4, team: .attackers)
        game.settings.setBotCount(4, team: .defenders)
        game.setupTeams(player: CharacterRoster.fallback, name: "Spencer")
        game.startMatch()
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        presenter.showMenuCamera = false
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        hud.comms.camera = frame
        guard let me = game.player else { return }
        for s in game.soldiers { s.brain = nil }
        let dt: Float = 1 / 60
        func draw() {
            presenter.buildFrame(frame, dt: dt)
            renderer.ui.begin(size: float2(1600, 900))
            hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw)
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        func settle(_ seconds: Float) {
            var t: Float = 0
            while t < seconds {
                game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                draw()
                t += dt
            }
        }
        func snap(_ name: String) {
            draw()
            let p = path(name)
            renderer.savePNG(to: p)
            print("saved \(p)")
        }
        // In the spawn, with the team spread out ahead, at the start of a round: the score, the compass under it and
        // the round's message under that.
        let mates = game.soldiers.filter { $0.team == me.team && $0 !== me }
        let ahead = viewForward(yaw: me.yaw, pitch: 0)
        let side = float3(-ahead.z, 0, ahead.x)
        for (i, m) in mates.enumerated() {
            let off = Float(i) - Float(mates.count - 1) * 0.5
            m.pos = me.pos + ahead * Float(6 + i * 5) + side * off * 3.5
            m.pos.y = map.world.groundHeight(at: m.pos + float3(0, 2, 0), radius: 0.2)
            m.yaw = me.yaw
        }
        game.phaseTime = 5
        settle(0.5)
        if let m = mates.last {
            _ = game.requestPing(PingRequest(kind: .going, pos: m.pos + ahead * 6), by: m)
        }
        settle(0.7)
        snap("team_compass")
    }

    // MARK: Big Austin

    static func royaleShots(_ path: (String) -> String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        let map = GameMap(id: .austin)
        let items = MapBuilder.buildGeometry(map: map, renderer: renderer)
        let game = Game(map: map)
        simRandom.state = 5
        game.setupRoyale(player: CharacterRoster.fallback, name: "Spencer", size: 4, players: 32, seed: 5)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: items)
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        let input = PingInput()
        hud.comms.camera = frame
        hud.comms.pingInput = input
        guard let r = game.royale, let me = game.player else { return }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s !== me {
            s.brain = nil
            s.pos = float3(5000, 0, 5000)
            if s.npc { s.alive = false }
        }
        me.brain = nil
        let mates = game.soldiers.filter { $0.squad == me.squad && $0 !== me }
        let names = ["Reyes", "Mina", "Kade"]
        for (i, m) in mates.enumerated() where i < names.count { m.name = names[i] }
        let enemy = game.soldiers.first { !$0.npc && $0.squad != me.squad }!
        let dt: Float = 1 / 60
        func draw() {
            presenter.buildFrame(frame, dt: dt)
            renderer.ui.begin(size: float2(1600, 900))
            hud.draw(renderer.ui, dt: dt, cameraYaw: frame.yaw)
            if let cb = renderer.render(frame: frame, width: 1600, height: 900) {
                cb.commit()
                cb.waitUntilCompleted()
            }
        }
        func settle(_ seconds: Float) {
            var t: Float = 0
            while t < seconds {
                game.update(dt: dt, playerCmd: UserCmd(yaw: me.yaw, pitch: me.pitch))
                draw()
                t += dt
            }
        }
        func snap(_ name: String) {
            draw()
            let p = path(name)
            renderer.savePNG(to: p)
            print("saved \(p)")
        }
        func put(_ s: Soldier, _ p: float3, yaw: Float? = nil) {
            s.alive = true
            s.kit.aboard = false
            s.kit.downed = false
            s.health = 100
            s.pos = float3(p.x, map.world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
            if let y = yaw { s.yaw = y }
        }
        func look(_ s: Soldier, at target: float3) {
            let d = target - s.eye
            s.yaw = atan2(-d.x, -d.z)
            s.pitch = asin(simd_clamp(d.y / Swift.max(length(d), 0.01), -1, 1))
        }
        func clearPings() {
            game.comms.pings.removeAll()
            game.comms.callouts.removeAll()
            game.comms.tokens.removeAll()
        }
        func room(_ from: float3, _ yaw: Float, _ reach: Float) -> Float {
            let d = viewForward(yaw: yaw, pitch: 0)
            return map.world.raycast(origin: from + float3(0, 1.3, 0) + d * 2, dir: d, maxT: reach)?.t ?? reach
        }
        // The buy station with the most open ground in front of it.
        let station = r.stations.max { a, b in
            room(a.pos, atan2(-sin(a.yaw), -cos(a.yaw)), 120) < room(b.pos, atan2(-sin(b.yaw), -cos(b.yaw)), 120)
        }!
        let face = float3(sin(station.yaw), 0, cos(station.yaw))
        let outYaw = atan2(-face.x, -face.z)
        // A mech of the player's own, bought there and landed beside it.
        put(me, station.pos + face * 1.5, yaw: outYaw)
        me.money = 30000
        settle(0.3)
        _ = game.royaleBuy(RoyaleShopItem.mech.rawValue, me)
        if let m = game.mechs.first {
            m.dropT = 0
            m.pos = station.pos + face * 6 + float3(face.z, 0, -face.x) * 12
            m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
        }
        // Out in the open in front of the station, looking back across it at an angle, the squad about.
        let stand = station.pos + face * 30
        put(me, stand)
        look(me, at: station.pos + float3(0, 1.6, 0) + float3(face.z, 0, -face.x) * 9)
        me.pitch = -0.04
        let fwd = viewForward(yaw: me.yaw, pitch: 0)
        let right = float3(-fwd.z, 0, fwd.x)
        put(mates[0], stand + fwd * 8 - right * 3, yaw: me.yaw)
        put(mates[1], stand + fwd * 19 + right * 5, yaw: me.yaw)
        put(mates[2], stand - fwd * 30 - right * 20, yaw: me.yaw)
        // The next ring off to the left, the player outside it.
        let leftFar = stand - right * 700 + fwd * 500
        r.nextCenter = float2(leftFar.x, leftFar.z)
        r.nextRadius = 300
        settle(2.5)
        snap("compass")

        // A tap at the ground ahead: "Going here", in the world and on the compass, and the callout.
        let groundDir = viewForward(yaw: me.yaw + 0.12, pitch: -0.1)
        if let req = game.resolvePing(.quick, by: me, eye: me.eye, dir: groundDir) {
            print("tap at the ground: \(req.kind)")
            _ = game.requestPing(req, by: me)
        }
        settle(0.8)
        snap("location_ping")

        // An enemy across the way, pinged; a squadmate's danger ping beside them.
        clearPings()
        put(enemy, stand + fwd * 38 + right * 9, yaw: me.yaw + .pi)
        settle(0.2)
        if let req = game.resolvePing(.quick, by: me, eye: me.eye, dir: enemy.chest - me.eye) {
            print("tap at the enemy: \(req.kind)")
            _ = game.requestPing(req, by: me)
        }
        _ = game.requestPing(PingRequest(kind: .danger, pos: stand + fwd * 30 - right * 14 + float3(0, 0.2, 0)), by: mates[1])
        settle(0.7)
        snap("enemy_ping")
        put(enemy, float3(5000, 0, 5000))

        // A gun on the ground, the mech and the station, pinged.
        clearPings()
        var gunAt = stand + fwd * 6 + right * 1.5
        gunAt.y = map.world.groundHeight(at: gunAt + float3(0, 2, 0), radius: 0.2)
        r.addLoot(LootItem(type: .gun, gun: .machineGun, count: 1, pos: gunAt))
        settle(0.2)
        if let req = game.resolvePing(.quick, by: me, eye: me.eye, dir: gunAt + float3(0, 0.15, 0) - me.eye) {
            print("tap at the gun: \(req.kind) \(req.label)")
            _ = game.requestPing(req, by: me)
        }
        if let m = game.mechs.first {
            let c = m.shownPos + float3(0, Mech.hipHeight, 0)
            if let req = game.resolvePing(.quick, by: mates[0], eye: mates[0].eye, dir: c - mates[0].eye) {
                print("a squadmate's tap at the mech: \(req.kind)")
                _ = game.requestPing(req, by: mates[0])
            }
        }
        let stationTop = station.pos + float3(0, 1.3, 0)
        if let req = game.resolvePing(.quick, by: mates[1], eye: mates[1].eye, dir: stationTop - mates[1].eye) {
            print("a squadmate's tap at the station: \(req.kind)")
            _ = game.requestPing(req, by: mates[1])
        }
        settle(0.7)
        snap("loot_mech_station")

        // The wheel, held, pointing at "Enemy here".
        clearPings()
        input.showWheel(pointing: 1)
        settle(0.3)
        snap("ping_wheel")
        input.reset()

        // A squadmate's ping behind and to the right: held at the right edge, pointing round; and at the compass's end.
        clearPings()
        _ = game.requestPing(PingRequest(kind: .defending, pos: stand - fwd * 25 + right * 30), by: mates[0])
        _ = game.requestPing(PingRequest(kind: .enemyHere, pos: stand - fwd * 40 - right * 25), by: mates[1])
        settle(0.7)
        snap("offscreen_pings")

        // Name tags at a few distances, down the most open street from here.
        clearPings()
        let ways = (0..<24).map { Float($0) * .pi / 12 }
        let open = ways.max { room(stand, $0, 160) < room(stand, $1, 160) }!
        let len = room(stand, open, 160)
        print(String(format: "the open way: %.0f m", len))
        put(me, stand, yaw: open)
        me.pitch = -0.03
        let f2 = viewForward(yaw: open, pitch: 0)
        let r2 = float3(-f2.z, 0, f2.x)
        put(mates[0], stand + f2 * 7 + r2 * 2, yaw: open + 2.6)
        put(mates[1], stand + f2 * Swift.min(35, len * 0.4) - r2 * 3, yaw: open + .pi)
        put(mates[2], stand + f2 * Swift.min(95, len * 0.85) + r2 * 1.5, yaw: open + .pi)
        settle(1.5)
        snap("name_tags_distances")

        // A squadmate in the squad's mech, its armour down to 40%: the tag's bar is the mech's, not the pilot's.
        if let m = game.mechs.first {
            m.pos = stand + f2 * Swift.min(30, len * 0.35) + r2 * 4
            m.pos.y = game.mechGround(m.pos + float3(0, 3, 0))
            game.boardMech(mates[1], m)
            m.health = m.maxHealth * 0.4
            print(String(format: "squadmate in the mech: %@, armour %.0f of %.0f", game.mech(piloting: mates[1]) === m ? "yes" : "NO",
                         m.health, m.maxHealth))
            settle(1.0)
            // Looking up at it, so its tag clears the ring box.
            look(me, at: m.shownPos + float3(0, Mech.height + 1.2, 0))
            me.pitch = Swift.min(me.pitch, 0.12)
            settle(0.3)
            snap("name_tag_mech")
        }

        // One behind a wall, one down, one in the open for comparison.
        // From the middle of the view outward: a wall 10-35 m off, someone a few metres behind it, out of sight.
        var behind: float3?
        let offsets: [Float] = [0.1, -0.1, 0.16, -0.16, 0.22, -0.22, 0.28, -0.28, 0.34, -0.34, 0.4, -0.4]
        for off in offsets where behind == nil {
            let d = viewForward(yaw: open + off, pitch: 0)
            guard let hit = map.world.raycast(origin: me.eye, dir: d, maxT: 45), hit.t > 10, hit.t < 35, abs(hit.normal.y) < 0.3 else { continue }
            var p = me.eye + d * (hit.t + 5)
            p.y = map.world.groundHeight(at: float3(p.x, me.pos.y + 2, p.z), radius: 0.2)
            let head = p + float3(0, 1.7, 0)
            if abs(p.y - me.pos.y) < 3 && !map.world.lineOfSight(me.eye, head) { behind = p }
        }
        print(behind == nil ? "no wall in view to put someone behind" : "someone behind a wall")
        if behind == nil {
            // Down a side street instead: turn until a wall is close in front.
            for j in 0..<24 where behind == nil {
                let yaw = Float(j) * .pi / 12
                let d = viewForward(yaw: yaw, pitch: 0)
                if let hit = map.world.raycast(origin: me.eye, dir: d, maxT: 30), hit.t > 8 {
                    put(me, stand, yaw: yaw)
                    var p = me.eye + d * (hit.t + 4)
                    p.y = map.world.groundHeight(at: float3(p.x, me.pos.y + 2, p.z), radius: 0.2)
                    behind = p
                }
            }
        }
        let f3 = viewForward(yaw: me.yaw, pitch: 0)
        let r3 = float3(-f3.z, 0, f3.x)
        if let b = behind { put(mates[0], b, yaw: me.yaw) }
        put(mates[1], stand + f3 * 11 - r3 * 3.5, yaw: me.yaw + 2.2)
        mates[1].kit.downed = true
        mates[1].kit.bleed = 62
        put(mates[2], stand + f3 * 14 + r3 * 4, yaw: me.yaw + .pi)
        mates[2].health = 64
        mates[2].kit.plate = 2
        mates[2].kit.shield = 30
        mates[1].kit.downed = true
        settle(1.2)
        mates[1].kit.downed = true
        snap("name_tags_wall_downed")

        // Callouts from the whole squad.
        mates[1].kit.downed = false
        _ = game.requestPing(PingRequest(kind: .danger, pos: stand + f3 * 40 + r3 * 10), by: mates[0])
        _ = game.requestPing(PingRequest(kind: .loot, pos: stand + f3 * 9 - r3 * 2, label: "Shield plate III"), by: mates[2])
        _ = game.requestPing(PingRequest(kind: .onMyWay, pos: mates[1].pos), by: mates[1])
        if let req = game.resolvePing(.quick, by: me, eye: me.eye, dir: viewForward(yaw: me.yaw - 0.15, pitch: -0.09)) {
            _ = game.requestPing(req, by: me)
        }
        settle(0.6)
        snap("callouts")

        // Chat in a royale (Y, or Enter): above the squad's list, with a line being typed.
        hud.chatShown = true
        game.addChat(name: "Reyes", team: me.team, text: "two squads fighting at the Capitol")
        game.addChat(name: "Spencer", team: me.team, text: "used !all: dropped every gun")
        hud.chatDraft = "on my way"
        settle(0.2)
        snap("royale_chat")
        hud.chatDraft = nil

        // The same pings on the minimap and the full map, with one far off the minimap's edge.
        clearPings()
        _ = game.requestPing(PingRequest(kind: .going, pos: stand + f3 * 60 + r3 * 20), by: me)
        _ = game.requestPing(PingRequest(kind: .enemyHere, pos: stand + f3 * 120 - r3 * 40), by: mates[0])
        _ = game.requestPing(PingRequest(kind: .looting, pos: stand - f3 * 50 + r3 * 70), by: mates[2])
        _ = game.requestPing(PingRequest(kind: .defending, pos: stand + f3 * 900 + r3 * 300), by: mates[1])
        settle(1.0)
        snap("map_pings_minimap")
        // The full map is up while the scoreboard key is held.
        hud.showScoreboard = true
        settle(0.3)
        snap("map_pings_full")
        hud.showScoreboard = false
    }
}
