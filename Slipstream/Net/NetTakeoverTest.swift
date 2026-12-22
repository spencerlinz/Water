import Foundation
import QuartzCore
import simd

/// `Slipstream --net-takeover`: mechs changing hands online, between two copies of the game in one process over real UDP on
/// loopback (port 0, never the game's own) through a simulated bad link. The joining player's SYLVARA takes the host's
/// mech with the MK-Ultra Shot: they steer it on their own Mac as they would their own, and its own pilot rides in it.
/// Let go, each is back where they were. The other way, the joiner riding helpless in theirs. The joiner commandeers the
/// host's mech with the anti-mech suit. And a cluster's bomblets stick to the same mech on both.
enum NetTakeoverTest {
    static func run() -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            print("\(ok ? "PASS" : "FAIL")  \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let hostGame = Game(map: GameMap(id: .austinCompact)), clientGame = Game(map: GameMap(id: .austinCompact))
        hostGame.playerAutopilot = true
        hostGame.royaleHexes = false
        hostGame.settings.royaleSquadSize = 1
        hostGame.settings.royaleBots = 3
        let host = NetHost(game: hostGame, hostName: "Host", hostCharacter: "rook")
        host.start(port: 0, advertise: false)
        func wait(_ seconds: Double, _ body: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end {
                if body() { return true }
                Thread.sleep(forTimeInterval: 0.002)
            }
            return false
        }
        check("host opens a port", wait(3) { host.server.boundPort != 0 })
        host.server.simulatedDelay = 0.04
        host.server.simulatedLoss = 0.05
        let socket = NetClient(host: "127.0.0.1", port: host.server.boundPort)!
        socket.simulatedDelay = 0.04
        socket.simulatedLoss = 0.05
        let client = NetGameClient(client: socket, game: clientGame, name: "Kid", characterId: "osei")
        client.onMapChange = { print("unexpected map change to \($0)") }
        client.start()

        let dt: Float = 1 / 60
        var cmd: UserCmd?
        var hostCmd: UserCmd?
        var frameAt = CACurrentMediaTime()
        func step() {
            host.pump()
            if host.started { hostGame.update(dt: dt, playerCmd: hostCmd) }
            host.flush(dt: dt)
            client.tick(dt: dt, cmd: cmd)
            frameAt += Double(dt)
            let wait = frameAt - CACurrentMediaTime()
            if wait > 0 { Thread.sleep(forTimeInterval: wait) } else { frameAt = CACurrentMediaTime() }
        }
        func play(_ seconds: Float, _ c: UserCmd? = nil) {
            if let c { cmd = c }
            for _ in 0..<Swift.max(1, Int((seconds / dt).rounded())) { step() }
        }
        check("client reaches the lobby", wait(5) {
            step()
            return client.state == .lobby && client.lobby.players.count == 2
        })
        host.beginMatch()
        check("client enters the match", wait(8) {
            step()
            return client.state == .playing
        })
        guard let hr = hostGame.royale, let you = clientGame.player, you.id < hostGame.soldiers.count, let theirs = hostGame.player else {
            check("both sides have a royale", false)
            return false
        }
        let me = hostGame.soldiers[you.id]
        hr.phase = .live
        for s in hostGame.soldiers where s.kit.aboard {
            s.kit.aboard = false
            s.motion = Motion()
            s.onGround = true
        }
        hostGame.playerAutopilot = false
        func ground(_ p: float3) -> float3 { float3(p.x, hostGame.mechGround(p + float3(0, 3, 0)), p.z) }
        // Open, level ground, with nothing in the way of the MK-Ultra Shot or the suit's grapple at a mech standing 30 to
        // 45 m along it. (A mech walks through what is out in the open, a crate or a post, but a shot stops at it.)
        let distances: [Float] = [30, 40, 45], offsets: [Float] = [-1.5, 0, 1.5], lows: [Float] = [0.5, 1.6, 5], highs: [Float] = [4, 7, 10]
        func clearLine(_ a: float3, _ b: float3) -> Bool {
            let to: float3 = b - a
            return hostGame.world.shotCast(origin: a, dir: normalize(to), maxT: length(to)) == nil
        }
        func inSight(_ p: float3, _ yaw: Float) -> Bool {
            let ahead: float3 = viewForward(yaw: yaw, pitch: 0)
            let side = float3(cos(yaw), 0, -sin(yaw))
            for d in distances {
                let q: float3 = ground(p + ahead * d)
                for across in offsets {
                    let shift: float3 = side * across
                    for low in lows {
                        let from: float3 = p + shift + float3(0, low, 0)
                        for high in highs where !clearLine(from, q + shift + float3(0, high, 0)) { return false }
                    }
                }
            }
            return true
        }
        var field: (at: float3, yaw: Float)?
        for st in hr.stations where field == nil {
            for ring in [Float(20), 40, 70] where field == nil {
                for k in 0..<12 where field == nil {
                    let a = Float(k) * .pi / 6
                    let p = ground(st.pos + float3(cos(a), 0, sin(a)) * ring)
                    for j in 0..<8 where field == nil {
                        let yaw = Float(j) * .pi / 4
                        var ok = true
                        var d: Float = -4
                        while ok && d <= 60 {
                            let q = ground(p + viewForward(yaw: yaw, pitch: 0) * d)
                            ok = abs(q.y - p.y) < 1.5 && !hostGame.mechBlocked(q, .anvil)
                            d += 3
                        }
                        if ok && inSight(p, yaw) { field = (p, yaw) }
                    }
                }
            }
        }
        guard let field else {
            check("somewhere open", false)
            return false
        }
        let ahead = viewForward(yaw: field.yaw, pitch: 0)
        for (k, s) in hostGame.soldiers.enumerated() where s !== me && s !== theirs {
            s.brain = nil
            s.pos = ground(field.at + float3(400 + Float(k) * 20, 0, 400))
        }
        for s in [me, theirs] {
            s.vel = .zero
            s.motion = Motion()
            s.health = 100
        }
        func mech(_ kind: Mech.Kind, of s: Soldier, at p: float3, yaw: Float) -> Mech {
            hostGame.mechSerial += 1
            let m = Mech(id: hostGame.mechSerial, owner: s.id, squad: s.squad, at: ground(p), yaw: yaw, kind: kind)
            m.dropT = 0
            m.features = Mech.Features(rawValue: 255)
            m.health = m.maxHealth
            hostGame.mechs.append(m)
            s.yaw = yaw
            hostGame.boardMech(s, m)
            m.embarkT = 1
            m.useHeld = false
            return m
        }
        func hip(_ m: Mech) -> float3 { m.shownPos + float3(0, m.spec.hipHeight + m.spec.waist * 0.5, 0) }
        func aim(_ m: Mech, at q: float3) -> UserCmd {
            let want = Mech.aim(at: q, from: m, yaw: m.yaw)
            return UserCmd(yaw: want.yaw, pitch: want.pitch)
        }
        func has(_ s: Soldier) -> Mech? { clientGame.mech(piloting: s) }

        // MARK: the joiner's MK-Ultra Shot

        let sylvara = mech(.sylvara, of: me, at: field.at, yaw: field.yaw)
        let other = mech(.standard, of: theirs, at: field.at + ahead * 45, yaw: field.yaw + .pi)
        hostCmd = UserCmd(yaw: field.yaw + .pi, pitch: 0)
        cmd = UserCmd(yaw: field.yaw, pitch: 0)
        _ = wait(4) {
            step()
            return has(you).map { clientGame.predictsMech($0) } == true && clientGame.mechs.count == 2
        }
        guard let mine = has(you), let seen = clientGame.mechs.first(where: { $0.id == other.id }) else {
            check("the joiner is in their SYLVARA, the host's mech in sight", false)
            return false
        }
        play(1, aim(mine, at: hip(seen)))
        cmd = aim(mine, at: hip(seen))
        play(0.5)
        // The MK-Ultra round loaded (the grenade's input) and fired (`SylvaraRounds.swift`).
        var fire = aim(mine, at: hip(seen))
        fire.grenade = true
        fire.fire = true
        play(dt, fire)
        cmd?.grenade = false
        play(0.8)
        check("the joiner's SYLVARA goes down to fire the MK-Ultra Shot, on the host and on their own Mac", sylvara.ultraT > 0 && mine.ultraT > 0 && mine.states.kneel > 0.5,
              String(format: "%.2f and %.2f", sylvara.ultraT, mine.ultraT))
        let took = wait(3) {
            step()
            return has(you)?.id == other.id
        }
        check("it takes the host's mech: theirs to steer on their own Mac, and the host's pilot rides along", took && me.mechID == other.id && other.captive == theirs.id && theirs.captive
              && clientGame.predictsMech(seen) && clientGame.soldiers[theirs.id].captive && seen.squad == you.squad && seen.trance > 5 && mine.trance > 5 && mine.away == you.id,
              "joiner in \(has(you)?.id ?? -1), on the host in \(me.mechID ?? -1)")
        // Steered: at once, and the host agrees.
        play(0.6, UserCmd(yaw: seen.yaw, pitch: 0))
        var walk = UserCmd(yaw: wrapAngle(field.yaw + .pi / 2), pitch: 0)
        walk.forward = 1
        walk.sprint = true
        let from = seen.pos
        cmd = walk
        step()
        let first = length(seen.pos - from)
        play(0.8)
        check("it moves the moment they steer it, and the host has it where they do", first > 0.003 && length(seen.pos - from) > 2 && length(seen.pos - other.pos) < 2.5,
              String(format: "%.3f m the first frame, %.1f m in all, %.2f m apart", first, length(seen.pos - from), length(seen.pos - other.pos)))
        check("and its own pilot is carried along in it", length(theirs.pos - other.pos) < 20 && theirs.mechID == other.id, "")
        var shot = UserCmd(yaw: seen.yaw, pitch: 0)
        shot.fire = true
        play(0.5, shot)
        check("its guns fire for them", other.firing && other.heat > 0, "")
        // Let go.
        play(0.4, UserCmd(yaw: seen.yaw, pitch: 0))
        var use = UserCmd(yaw: seen.yaw, pitch: 0)
        use.use = true
        play(0.1, use)
        cmd = UserCmd(yaw: field.yaw, pitch: 0)
        let back = wait(3) {
            step()
            return has(you)?.id == sylvara.id
        }
        play(0.5)
        check("let go, they are back in SYLVARA, and the host in their own", back && me.mechID == sylvara.id && theirs.mechID == other.id && other.pilot == theirs.id && !theirs.captive
              && clientGame.predictsMech(mine) && !clientGame.soldiers[theirs.id].captive && mine.ultraCool > 10 && seen.squad == theirs.squad,
              String(format: "%.0f s to the next", mine.ultraCool))

        // MARK: and the host's, of the joiner's

        hostGame.mechs.removeAll()
        me.mechID = nil
        theirs.mechID = nil
        let hers = mech(.sylvara, of: theirs, at: field.at, yaw: field.yaw)
        let ours = mech(.standard, of: me, at: field.at + ahead * 40, yaw: field.yaw + .pi)
        hostCmd = UserCmd(yaw: field.yaw, pitch: 0)
        cmd = UserCmd(yaw: field.yaw + .pi, pitch: 0)
        _ = wait(3) {
            step()
            return has(you)?.id == ours.id
        }
        play(0.5)
        hostGame.beginMindControl(theirs, hers, ours)
        let lost = wait(2) {
            step()
            return you.captive
        }
        hostCmd = UserCmd(yaw: field.yaw + .pi / 2, pitch: 0)
        hostCmd?.forward = 1
        play(2)
        // A word each way between the two, made squadmates for it (voices go only to a squad): how many got through.
        func voices() -> (out: Int, in: Int) {
            var heardByHost = 0, heardByClient = 0
            host.onVoice = { _ in heardByHost += 1 }
            client.onVoice = { _ in heardByClient += 1 }
            let squad = me.squad
            me.squad = theirs.squad
            for k in 0..<5 {
                client.sendVoice(VoicePacket(seq: UInt16(k), opus: Data([1, 2, 3, UInt8(k)])))
                host.sendVoice(VoicePacket(seq: UInt16(k), opus: Data([4, 5, 6, UInt8(k)])))
                host.pump()
                client.tick(dt: 0, cmd: nil)
            }
            _ = wait(0.6) {
                host.pump()
                client.tick(dt: 0, cmd: nil)
                return heardByHost > 0 && heardByClient > 0
            }
            me.squad = squad
            host.onVoice = nil
            client.onVoice = nil
            return (heardByHost, heardByClient)
        }
        let carried = clientGame.mechs.first { $0.id == ours.id }
        check("the joiner's mech taken by the host's, they ride in it on their own Mac and can't steer it", lost && has(you)?.id == ours.id && carried.map { !clientGame.predictsMech($0) } == true
              && carried.map { length($0.pos - you.pos) < 20 } == true && length(ours.pos - (field.at + ahead * 40)) > 4,
              String(format: "%.1f m from it, which went %.1f m", carried.map { length($0.pos - you.pos) } ?? -1, length(ours.pos - ground(field.at + ahead * 40))))
        // Her feed in their headset: nothing they say or press gets out, and nothing their squad says gets in.
        let hijackedThere = { (h: HUD) -> Bool in h.hijacked }
        check("their own Mac knows: the HUD shows them SYLVARA's feed, and the input is theirs no longer", hijackedThere(HUD(game: clientGame)) && !hijackedThere(HUD(game: hostGame)), "")
        let (heardThere, heardHere) = voices()
        check("no voice from them reaches their squad, nor theirs them", heardThere == 0 && heardHere == 0, "\(heardThere) out, \(heardHere) in")
        client.say("can anyone hear me")
        host.say("where are you")
        play(1)
        let saidOut = hostGame.chatLines.contains { $0.text == "can anyone hear me" }
        let toldThem = clientGame.chatLines.first { $0.text == "where are you" }
        check("what they type is said to nobody, and what is said doesn't reach them, then or later", !saidOut && toldThem?.unheard == true
              && hostGame.chatLines.first { $0.text == "where are you" }?.unheard == false, "out \(saidOut), in \(toldThem.map { "\($0.unheard ? "unheard" : "heard")" } ?? "never")")
        let pickBefore = me.healPick
        var press = UserCmd(yaw: field.yaw, pitch: 0)
        press.use = true
        press.inv = .pick(heal: pickBefore == .medpack ? Consumable.patch.rawValue : Consumable.medpack.rawValue, explosive: me.explosivePick.rawValue)
        press.fire = true
        play(0.3, press)
        cmd = UserCmd(yaw: field.yaw + .pi, pitch: 0)
        play(0.3)
        check("Use doesn't get them out, nor anything from the inventory go through", me.mechID == ours.id && me.captive && you.captive && me.healPick == pickBefore, "")
        hostGame.endMindControl(hers)
        hostCmd = UserCmd(yaw: field.yaw, pitch: 0)
        let free = wait(2) {
            step()
            return !you.captive && has(you).map { clientGame.predictsMech($0) } == true
        }
        var stride = UserCmd(yaw: field.yaw, pitch: 0)
        stride.forward = 1
        play(0.8, UserCmd(yaw: field.yaw, pitch: 0))
        let stood = carried?.pos ?? .zero
        play(1, stride)
        check("let go, it is theirs to steer again", free && carried.map { length($0.pos - stood) > 2 && length($0.pos - ours.pos) < 1.5 } == true, "")
        let (outAgain, inAgain) = voices()
        client.say("back again")
        play(1)
        check("and they talk and hear their squad again, and type to everyone", outAgain > 0 && inAgain > 0 && hostGame.chatLines.contains { $0.text == "back again" }, "\(outAgain) out, \(inAgain) in")

        // MARK: bomblets

        do {
            hostGame.mechs.removeAll()
            me.mechID = nil
            theirs.mechID = nil
            let ph = mech(.phasm, of: theirs, at: field.at, yaw: field.yaw)
            let mk = mech(.anvil, of: me, at: field.at + ahead * 40, yaw: field.yaw + .pi)
            mk.health = 60000
            hostCmd = aim(ph, at: hip(mk))
            cmd = UserCmd(yaw: field.yaw + .pi, pitch: 0)
            play(1)
            hostCmd?.grenade = true
            step()
            hostCmd?.grenade = false
            var most = 0, worst: Float = 0
            _ = wait(4) {
                step()
                let here = clientGame.thrownGrenades.filter { $0.stuck?.mech == mk.id }
                most = Swift.max(most, here.count)
                for g in here {
                    if let h = hostGame.thrownGrenades.first(where: { $0.id == g.id }), h.stuck != nil { worst = Swift.max(worst, length(h.pos - g.pos)) }
                }
                return most > 0 && clientGame.thrownGrenades.isEmpty
            }
            check("a cluster's bomblets stick to the joiner's mech on their own Mac as on the host", most >= 8 && worst < 1.5, String(format: "%d stuck, %.2f m apart at most", most, worst))
        }

        // MARK: commandeering

        do {
            hostGame.mechs.removeAll()
            me.mechID = nil
            theirs.mechID = nil
            let target = mech(.standard, of: theirs, at: field.at + ahead * 30, yaw: field.yaw + .pi)
            hostCmd = UserCmd(yaw: field.yaw + .pi, pitch: 0)
            me.kit.suit = true
            me.suitGuns = SuitGuns()
            me.pos = ground(field.at)
            me.vel = .zero
            me.motion = Motion()
            me.alive = true
            me.health = 100
            cmd = UserCmd(yaw: field.yaw, pitch: 0)
            play(1.5)
            func look() -> UserCmd {
                let q = hip(target)
                let to = q - clientGame.suitPivot(you)
                return UserCmd(yaw: atan2(-to.x, -to.z), pitch: asin(simd_clamp(to.y / length(to), -1, 1)))
            }
            for _ in 0..<20 {
                cmd = look()
                step()
            }
            var hook = look()
            hook.grapple = true
            cmd = hook
            step()
            cmd = look()
            let on = wait(5) {
                step()
                return you.motion.hookRide > 0.3 && me.motion.hookRide > 0.2
            }
            check("the joiner grapples up onto the host's mech", on, "hook \(you.motion.hook), \(me.motion.hook)")
            check("and Use is for taking it", clientGame.hasUseTarget(you) && clientGame.mashes(you), "")
            var t: Float = 0, contested = false, highest: Float = 0, rode = true
            while t < 12 {
                var c = look()
                c.use = fmod(t * 7, 1) < 0.5
                cmd = c
                hostCmd?.use = fmod(t * 3, 1) < 0.5
                step()
                t += dt
                if let here = clientGame.mechs.first(where: { $0.id == target.id }), here.contestBy == you.id {
                    contested = true
                    highest = Swift.max(highest, here.contest)
                    if you.motion.hookRide <= 0 { rode = false }
                }
                if contested && target.contestBy == nil { break }
            }
            hostCmd?.use = false
            cmd = UserCmd(yaw: field.yaw, pitch: 0)
            play(0.8)
            let here = clientGame.mechs.first { $0.id == target.id }
            check("they fight for it, as their Mac shows, hanging on all the while", contested && highest > 0.6 && rode, String(format: "to %.2f in %.1f s", highest, t))
            check("won, it is the joiner's on both: they steer it, and the host is out of it", target.pilot == me.id && target.owner == me.id && target.squad == me.squad && theirs.mechID == nil
                  && has(you)?.id == target.id && here.map { clientGame.predictsMech($0) && $0.owner == you.id && $0.squad == you.squad } == true && clientGame.soldiers[theirs.id].mechID == nil,
                  "host: pilot \(target.pilot ?? -1); joiner in \(has(you)?.id ?? -1)")
            let at = here?.pos ?? .zero
            var go = UserCmd(yaw: field.yaw + .pi / 2, pitch: 0)
            go.forward = 1
            play(1.2, go)
            check("and walks off in it", here.map { length($0.pos - at) > 3 && length($0.pos - target.pos) < 1.5 } == true, "")
        }

        // MARK: boarding on foot

        // The host leaves their mech standing empty; the joiner, on foot beside its leg, takes it, the host pressing
        // against them, slower.
        do {
            hostGame.mechs.removeAll()
            me.mechID = nil
            theirs.mechID = nil
            me.kit.suit = false
            me.motion = Motion()
            theirs.motion = Motion()
            // (Thrown off the last one, fighting the suit for it: no wait carried into this.)
            for s in [me, theirs] { s.boardCool = 0 }
            let target = mech(.standard, of: theirs, at: field.at + ahead * 30, yaw: field.yaw + .pi)
            hostCmd = UserCmd(yaw: field.yaw + .pi, pitch: 0)
            play(0.5)
            hostGame.leaveMech(theirs, target, ejected: false)
            theirs.pos = ground(field.at - ahead * 30)
            let side = float3(cos(target.yaw), 0, -sin(target.yaw))
            me.pos = ground(target.pos + side * (target.spec.radius + 1))
            me.vel = .zero
            me.health = 100
            cmd = UserCmd(yaw: field.yaw, pitch: 0)
            play(1.2)
            check("on foot beside the empty mech, the joiner's Use is for taking it", clientGame.mashes(you) && clientGame.hatchToFight(you)?.id == target.id, "")
            var t: Float = 0, contested = false, rivalled = false, hostRivalled = false, highest: Float = 0, drift: Float = 0
            var held: float3?
            while t < 12 {
                var c = UserCmd(yaw: field.yaw, pitch: 0)
                c.use = fmod(t * 8, 1) < 0.5
                // (Trying to walk off meanwhile: holding on, they can't.)
                c.forward = 1
                cmd = c
                if contested, theirs.boarding == nil && hostGame.hatchToFight(theirs) == nil {
                    // The host, on foot, comes to fight them for it.
                    theirs.pos = ground(target.pos - side * (target.spec.radius + 1))
                    theirs.vel = .zero
                }
                hostCmd?.use = fmod(t * 3, 1) < 0.5
                step()
                t += dt
                if let here = clientGame.mechs.first(where: { $0.id == target.id }), here.contestBy == you.id {
                    contested = true
                    highest = Swift.max(highest, here.contest)
                    if here.contestRival == theirs.id { rivalled = true }
                    if let h = held { drift = Swift.max(drift, length(you.pos - h)) } else { held = you.pos }
                }
                if target.contestRival == theirs.id { hostRivalled = true }
                if contested && target.contestBy == nil { break }
            }
            hostCmd?.use = false
            cmd = UserCmd(yaw: field.yaw, pitch: 0)
            play(0.8)
            check("they fight for it on foot, the host pressing against them, as the joiner's Mac shows, and the joiner holds on", contested && rivalled && highest > 0.6 && drift < 1,
                  String(format: "to %.2f in %.1f s, moved %.2f m", highest, t, drift) + (hostRivalled ? "; the host pressed against them" : "; the host never joined"))
            check("won, the joiner pilots it on both, and it's theirs", target.pilot == me.id && target.owner == me.id && has(you)?.id == target.id && theirs.mechID == nil
                  && theirs.boarding == nil && you.boarding == nil, "host: pilot \(target.pilot ?? -1)")
        }

        check("nothing the host sent was too big for a Wi-Fi frame", host.server.fragmentedSent == 0, "\(host.server.largestSent) bytes at most")
        client.stop()
        host.stop()
        print(failures == 0 ? "All online takeover checks passed" : "\(failures) online takeover check(s) FAILED")
        return failures == 0
    }
}
