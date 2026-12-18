import AVFoundation
import Foundation
import simd

/// `--sound-report <dir>`: every sound in the game as a WAV, for the sound critic (`Tools/sound_critic/critic.py`) to
/// measure, and to listen to. Nothing reaches the speakers.
///
/// - `<dir>/sounds/<name>.wav`: each sound as the game holds it, every take and distance band (32-bit, unclipped).
///   `<dir>/sounds.csv` lists them: name, family, whether it loops, channels, seconds.
/// - `<dir>/heard/<event>.wav`: each of the game's sound events played through the whole mix, as the player's own and
///   as someone else's 12 m and 80 m off, at the level it has in a match. `<dir>/heard.csv` lists them.
/// - `<dir>/scenes/<scene>.wav`: a few seconds of play each (a burst, a street fight, a mech at war), to hear how they sit
///   together.
enum SoundReport {
    static func run(directory: String) {
        let sounds = "\(directory)/sounds", heard = "\(directory)/heard"
        for d in [sounds, heard] { try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true) }
        let begun = ProcessInfo.processInfo.systemUptime
        let audio = AudioSystem(offline: true)
        print(String(format: "the sounds took %.2f s to be ready", ProcessInfo.processInfo.systemUptime - begun))

        var table = ["name,family,loop,channels,seconds"]
        for s in audio.catalogue() {
            write(s.buffer, to: "\(sounds)/\(s.name).wav")
            table.append("\(s.name),\(s.family),\(s.loop ? 1 : 0),\(s.buffer.format.channelCount),\(String(format: "%.3f", Double(s.buffer.frameLength) / s.buffer.format.sampleRate))")
        }
        try? table.joined(separator: "\n").write(toFile: "\(directory)/sounds.csv", atomically: true, encoding: .utf8)
        print("\(table.count - 1) sounds in \(sounds)")

        // Each event through the mix: played alone after a second of quiet, so nothing of the one before is left.
        let dt = 1.0 / 60
        let ear = float3(0, 1.7, 0)
        func play(_ seconds: Double, _ event: GameSound?) -> (l: [Float], r: [Float]) {
            var l: [Float] = [], r: [Float] = []
            for f in 0..<Int(seconds / dt) {
                audio.setListener(position: ear, forward: float3(0, 0, -1), dt: Float(dt))
                if f == 0, let event { audio.handle(event) }
                let s = audio.renderStereo(seconds: dt)
                l += s.left
                r += s.right
            }
            return (l, r)
        }
        var heardTable = ["name,distance_m"]
        for e in events() {
            for (d, own) in e.how {
                let p = own ? ear : float3(d * 0.5, 1.2, -d * 0.866)
                _ = play(1.2, nil)
                let s = play(e.seconds + Double(d) / 343, e.make(p, own))
                let name = "\(e.name)@\(own ? "own" : "\(Int(d))m")"
                AudioSystem.writeWAV(left: s.l, right: s.r, to: URL(fileURLWithPath: "\(heard)/\(name).wav"))
                heardTable.append("\(name),\(own ? 0 : d)")
            }
        }
        try? heardTable.joined(separator: "\n").write(toFile: "\(directory)/heard.csv", atomically: true, encoding: .utf8)
        print("\(heardTable.count - 1) events in \(heard)")

        let scenes = "\(directory)/scenes"
        try? FileManager.default.createDirectory(atPath: scenes, withIntermediateDirectories: true)
        for s in self.scenes() {
            _ = play(1.5, nil)
            var l: [Float] = [], r: [Float] = []
            var due = s.events.sorted { $0.0 < $1.0 }[...]
            for f in 0..<Int(s.seconds / dt) {
                audio.setListener(position: ear, forward: float3(0, 0, -1), dt: Float(dt))
                while let e = due.first, e.0 <= Double(f) * dt {
                    audio.handle(e.1)
                    due = due.dropFirst()
                }
                let out = audio.renderStereo(seconds: dt)
                l += out.left
                r += out.right
            }
            AudioSystem.writeWAV(left: l, right: r, to: URL(fileURLWithPath: "\(scenes)/\(s.name).wav"))
        }
        print("\(self.scenes().count) scenes in \(scenes)")
    }

    private struct Event {
        let name: String
        let seconds: Double
        /// From where: how far off, and whether it is the player's own.
        let how: [(Float, Bool)]
        let make: (float3, Bool) -> GameSound
    }

    private static func events() -> [Event] {
        let own: [(Float, Bool)] = [(0, true)], both: [(Float, Bool)] = [(0, true), (12, false), (80, false)], other: [(Float, Bool)] = [(12, false), (80, false)]
        let near: [(Float, Bool)] = [(0, true), (6, false)], close: [(Float, Bool)] = [(6, false)]
        var list: [Event] = []
        for kind in WeaponKind.allCases where kind != .frag {
            list.append(Event(name: "shot.\(kind)", seconds: 2.5, how: [(0, true), (12, false), (80, false), (250, false)]) { p, o in .shot(kind, p, own: o) })
        }
        list += [
            Event(name: "step", seconds: 0.8, how: near) { p, o in .step(p, own: o) },
            Event(name: "step.metal", seconds: 0.8, how: near) { p, o in .step(p, on: .metal, own: o) },
            Event(name: "step.wood", seconds: 0.8, how: near) { p, o in .step(p, on: .wood, own: o) },
            Event(name: "step.rubble", seconds: 0.8, how: near) { p, o in .step(p, on: .rubble, own: o) },
            Event(name: "impact.wall", seconds: 0.8, how: close) { p, _ in .impact(p, metal: false) },
            Event(name: "impact.metal", seconds: 0.8, how: close) { p, _ in .impact(p, metal: true) },
            Event(name: "hit", seconds: 0.8, how: close) { p, _ in .hit(p) },
            Event(name: "hitConfirm", seconds: 0.6, how: own) { _, _ in .hitConfirm(headshot: false) },
            Event(name: "hitConfirm.head", seconds: 0.8, how: own) { _, _ in .hitConfirm(headshot: true) },
            Event(name: "kill", seconds: 0.8, how: own) { _, _ in .kill },
            Event(name: "headshotDeath", seconds: 2, how: own) { _, _ in .headshotDeath },
            Event(name: "reload", seconds: 2, how: own) { _, _ in .reload(own: true) },
            Event(name: "dryFire", seconds: 0.5, how: own) { _, _ in .dryFire },
            Event(name: "explosion", seconds: 4.5, how: other) { p, _ in .explosion(p) },
            Event(name: "grenadeBlast", seconds: 3, how: other) { p, _ in .grenadeBlast(p) },
            Event(name: "flashBang", seconds: 2, how: other) { p, _ in .flashBang(p) },
            Event(name: "smokePop", seconds: 2, how: close) { p, _ in .smokePop(p) },
            Event(name: "megaBlast", seconds: 9, how: [(300, false)]) { p, _ in .megaBlast(p) },
            Event(name: "jetPass", seconds: 6, how: [(150, false)]) { p, _ in .jetPass(p) },
            Event(name: "wallPing", seconds: 1.2, how: other) { p, _ in .wallPing(p) },
            Event(name: "grenadePin", seconds: 0.6, how: own) { _, _ in .grenadePin },
            Event(name: "pickup", seconds: 0.6, how: own) { _, _ in .pickup },
            Event(name: "buy", seconds: 1, how: own) { _, _ in .buy },
            Event(name: "knock", seconds: 0.8, how: own) { _, _ in .knock },
            Event(name: "knockedDown", seconds: 1.6, how: own) { _, _ in .knockedDown },
            Event(name: "revived", seconds: 1, how: own) { _, _ in .revived },
            Event(name: "roundStart", seconds: 0.8, how: own) { _, _ in .roundStart },
            Event(name: "roundWin", seconds: 1.5, how: own) { _, _ in .roundWin },
            Event(name: "roundLose", seconds: 1.5, how: own) { _, _ in .roundLose },
            Event(name: "lockTone", seconds: 0.5, how: own) { _, _ in .lockTone(locked: true) },
            Event(name: "bombBeep", seconds: 0.5, how: close) { p, _ in .bombBeep(p) },
            Event(name: "mechCannon", seconds: 1.5, how: both) { p, o in .mechCannon(p, own: o) },
            Event(name: "mechRocket", seconds: 2, how: both) { p, o in .mechRocket(p, own: o) },
            Event(name: "plasma", seconds: 1.2, how: both) { p, o in .plasma(p, own: o) },
            Event(name: "plasmaHit", seconds: 1.2, how: other) { p, _ in .plasmaHit(p) },
            Event(name: "sniperCharge", seconds: 2.6, how: both) { p, o in .sniperCharge(p, own: o) },
            Event(name: "sniperShot", seconds: 3, how: both) { p, o in .sniperShot(p, own: o) },
            Event(name: "mechDash", seconds: 2, how: both) { p, o in .mechDash(p, own: o) },
            Event(name: "sylvaraJet", seconds: 2, how: both) { p, o in .sylvaraJet(p, own: o, burst: true) },
            Event(name: "phasmBlink", seconds: 1.5, how: both) { p, o in .phasmBlink(p, p, own: o) },
            Event(name: "raijinVoidIn", seconds: 2, how: both) { p, o in .raijinVoid(p, into: true, own: o) },
            Event(name: "raijinVoidOut", seconds: 1.5, how: both) { p, o in .raijinVoid(p, into: false, own: o) },
            Event(name: "raijinBeamStart", seconds: 3, how: both) { p, o in .raijinBeam(p, start: true, own: o) },
            Event(name: "raijinBeamHum", seconds: 2.5, how: both) { p, o in .raijinBeam(p, start: false, own: o) },
            Event(name: "vent", seconds: 2.5, how: other) { p, _ in .vent(p) },
            Event(name: "mechSwing", seconds: 1.5, how: both) { p, o in .mechSwing(p, own: o) },
            Event(name: "mechSword", seconds: 2, how: both) { p, o in .mechStrike(p, punch: false, own: o) },
            Event(name: "mechPunch", seconds: 2, how: both) { p, o in .mechStrike(p, punch: true, own: o) },
            Event(name: "mechBoard", seconds: 2, how: own) { _, _ in .mechBoard(.standard) },
            Event(name: "mechLeave", seconds: 2, how: own) { _, _ in .mechLeave(.standard) },
            Event(name: "mechPowerDown", seconds: 2.4, how: other) { p, _ in .mechPowerDown(p, kind: .standard) },
            Event(name: "mechCollapse", seconds: 3.2, how: other) { p, _ in .mechCollapse(p, kind: .standard) },
            Event(name: "mechKneel", seconds: 1.8, how: other) { p, _ in .mechKneel(p, kind: .standard, rising: false, own: false) },
            Event(name: "bubbleUp", seconds: 3, how: other) { p, _ in .clericBubble(p, up: true) },
            Event(name: "buildingGroan", seconds: 3, how: other) { p, _ in .buildingGroan(p) },
            Event(name: "buildingCrash", seconds: 6.5, how: other) { p, _ in .buildingCollapse(p, size: 1) },
            Event(name: "pieceWood", seconds: 2, how: other) { p, _ in .pieceBreak(p, .wood, size: 0.5) },
            Event(name: "pieceMetal", seconds: 2.6, how: other) { p, _ in .pieceBreak(p, .metal, size: 0.5) },
            Event(name: "pieceStone", seconds: 2, how: other) { p, _ in .pieceBreak(p, .stone, size: 0.5) },
        ]
        for tier in 0..<3 {
            list.append(Event(name: "mechHit.\(tier)", seconds: 1.5, how: own) { _, _ in .mechHit(damage: [20, 100, 500][tier], low: false) })
        }
        for kind in Mech.Kind.allCases {
            list.append(Event(name: "mechStep.\(kind)", seconds: 1.6, how: both) { p, o in .mechStep(p, kind: kind, foot: 0, strength: 0.78, own: o) })
            list.append(Event(name: "mechLand.\(kind)", seconds: 2.6, how: both) { p, o in .mechLand(p, kind: kind, strength: 1, own: o) })
        }
        for k in 0..<12 {
            guard let m = MoveSound(rawValue: UInt8(k)) else { continue }
            list.append(Event(name: "move.\(m)", seconds: 1.8, how: near) { p, o in .move(m, p, own: o) })
        }
        for k in 0..<4 {
            guard let m = KnifeSound(rawValue: UInt8(k)) else { continue }
            list.append(Event(name: "knife.\(m)", seconds: 0.8, how: near) { p, o in .knife(m, p, own: o) })
        }
        for k in 0..<3 {
            guard let m = KatanaSound(rawValue: UInt8(k)) else { continue }
            list.append(Event(name: "katana.\(m)", seconds: 1.2, how: near) { p, o in .katana(m, p, own: o) })
        }
        for cue in [PingCue.location, .enemy, .reply, .cancel] {
            list.append(Event(name: "ping.\(cue)", seconds: 0.8, how: own) { _, _ in .ping(cue) })
        }
        return list
    }

    private struct Scene {
        let name: String
        let seconds: Double
        /// When, and what.
        let events: [(Double, GameSound)]
    }

    private static func scenes() -> [Scene] {
        let me = float3(0, 0, 0)
        /// So far off, so many degrees to the right of straight ahead.
        func at(_ d: Float, _ degrees: Float, _ y: Float = 0) -> float3 {
            let a = degrees * .pi / 180
            return float3(sin(a) * d, y, -cos(a) * d)
        }
        func burst(_ kind: WeaponKind, _ start: Double, _ count: Int, _ gap: Double, from p: float3? = nil) -> [(Double, GameSound)] {
            (0..<count).map { (start + Double($0) * gap, .shot(kind, p ?? me, own: p == nil)) }
        }
        func walk(_ start: Double, _ end: Double, _ gap: Double, _ e: (Int) -> GameSound) -> [(Double, GameSound)] {
            stride(from: start, to: end, by: gap).enumerated().map { ($1, e($0)) }
        }
        var fight = burst(.carbine, 0.3, 4, 0.085)
        fight += burst(.rifle, 1.0, 5, 0.1, from: at(14, 60))
        fight += burst(.smg, 1.5, 7, 0.075, from: at(45, -70))
        fight += burst(.machineGun, 2.2, 10, 0.09, from: at(160, 20))
        fight += burst(.carbine, 2.4, 6, 0.085)
        fight += burst(.marksman, 3.1, 2, 0.9, from: at(320, -20))
        fight += burst(.rifle, 3.6, 4, 0.1, from: at(14, 60))
        fight.append((2.9, .grenadeBlast(at(18, -40))))
        for (t, p, metal) in [(1.05, at(3, 40, 1), false), (1.15, at(2, -30, 1), false), (1.25, at(4, 10, 2), true), (3.65, at(2, 70, 1), false), (3.85, at(3, 20, 0), true)] {
            fight.append((t, .impact(p, metal: metal)))
        }
        fight += [(0.45, .hitConfirm(headshot: false)), (2.6, .hitConfirm(headshot: false)), (2.75, .hitConfirm(headshot: true)), (2.85, .kill)]
        fight += [(4.3, .reload(own: true))]
        fight += walk(0.1, 4.2, 0.36) { _ in .step(me, own: true) }

        var mech: [(Double, GameSound)] = walk(0.2, 6.5, 0.62) { .mechStep(me, kind: .standard, foot: $0 % 2, strength: 0.8, own: true) }
        mech += (0..<14).map { (1.6 + Double($0) * 0.12, .mechCannon(me, own: true)) }
        mech += [(3.7, .mechRocket(me, own: true)), (4.4, .explosion(at(45, 10))), (4.9, .mechHit(damage: 20, low: false)), (5.0, .mechHit(damage: 20, low: false)),
                 (5.3, .mechHit(damage: 100, low: false)), (6.0, .mechHit(damage: 500, low: false)), (6.6, .mechDash(me, own: true)), (7.4, .mechLand(me, kind: .standard, strength: 1, own: true))]

        var passing: [(Double, GameSound)] = walk(0.2, 5.5, 0.66) { .mechStep(at(30 - Float($0) * 2.4, -50 + Float($0) * 14), kind: .anvil, foot: $0 % 2, strength: 1, own: false) }
        passing += (0..<12).map { (2.0 + Double($0) * 0.12, .mechCannon(at(22, 0, 4), own: false)) }
        passing += [(3.9, .plasma(at(18, 25, 4), own: false)), (4.2, .plasmaHit(at(8, -30, 1))), (4.8, .mechRocket(at(16, 40, 5), own: false)), (5.3, .explosion(at(20, -60)))]

        var foot: [(Double, GameSound)] = walk(0.1, 2.0, 0.33) { _ in .step(me, own: true) }
        foot += [(2.1, .move(.jump, me, own: true)), (2.7, .move(.land, me, own: true)),
            (3.1, .move(.slide, me, own: true)), (3.9, .move(.mantle, me, own: true)), (4.8, .reload(own: true)), (6.5, .pickup), (7.0, .dryFire), (7.4, .knife(.swing, me, own: true)),
            (7.9, .knife(.metal, me, own: true)), (8.5, .knife(.flesh, me, own: true)), (9.0, .move(.splash, me, own: true)), (10.0, .move(.hardLand, me, own: true))]

        let hits: [(Double, GameSound)] = [(0.1, .hitConfirm(headshot: false)), (0.25, .hitConfirm(headshot: false)), (0.4, .hitConfirm(headshot: true)), (0.6, .kill),
            (1.5, .ping(.location)), (2.2, .ping(.enemy)), (3.0, .buy), (3.7, .knock), (4.5, .revived), (5.5, .lockTone(locked: true)), (6.0, .roundStart), (6.7, .roundWin)]

        var bursts = burst(.carbine, 0.1, 3, 0.085)
        bursts += burst(.carbine, 0.8, 5, 0.085)
        bursts += burst(.carbine, 1.7, 14, 0.085)
        let over = walkingOver()
        let guns: [WeaponKind] = [.pistol, .smg, .carbine, .rifle, .machineGun, .fal, .heavyPistol, .marksman, .fifty, .rocketLauncher, .pistolShotgun, .pumpShotgun, .autoShotgun]
        return [
            Scene(name: "carbine", seconds: 4.2, events: bursts),
            Scene(name: "every-gun", seconds: 12.5, events: guns.enumerated().flatMap { burst($1, 0.1 + Double($0) * 1.1, 2, 0.42) }),
            Scene(name: "street-fight", seconds: 6, events: fight),
            Scene(name: "in-a-mech", seconds: 9, events: mech),
            Scene(name: "a-mech-comes", seconds: 8, events: passing),
            Scene(name: "explosions", seconds: 16, events: [(0.1, .grenadeBlast(at(9, 30))), (2.6, .flashBang(at(10, -30))), (4.4, .explosion(at(14, -20))), (8.0, .buildingCollapse(at(50, 15), size: 1))]),
            Scene(name: "walking-over-things", seconds: over.seconds, events: over.now),
            Scene(name: "walking-over-things-as-it-was", seconds: over.seconds, events: over.was),
            Scene(name: "on-foot", seconds: 11.5, events: foot),
            Scene(name: "interface", seconds: 8.5, events: hits),
        ]
    }

    /// A soldier jogging over a row of things knee high and lower (metal, crates, rubble) and over a few stairs, really walked:
    /// what is heard, and what was heard when coming down off something low was a jump's landing, and brushing the next thing
    /// on the way down a climb.
    static func walkingOver() -> (seconds: Double, now: [(Double, GameSound)], was: [(Double, GameSound)]) {
        let map = GameMap(id: .proving)
        let game = Game(map: map)
        game.setupTeams(player: CharacterRoster.fallback, name: "Tester")
        for s in game.soldiers where !s.isPlayer {
            s.brain = nil
            s.pos = float3(0, -50, 0)
        }
        let world = map.world
        let before = world.solids.count
        // Going north, from z = 60: eight things with a stride between them, then three stairs up and three down.
        for (k, h) in ([0.2, 0.3, 0.42, 0.25, 0.35, 0.2, 0.4, 0.3] as [Float]).enumerated() {
            let z = 57.5 - Float(k) * 1.9
            world.addSolid(AABB(min: float3(-1.5, 0, z - 0.8), max: float3(1.5, h, z)), metal: k % 3 == 0, tag: k % 3 == 1 ? SolidTag.tree : k % 3 == 2 ? SolidTag.rubble : SolidTag.other)
        }
        for k in 0..<6 {
            let z = 41 - Float(k) * 0.3, up = Float(Swift.min(k, 5 - k) + 1)
            world.addSolid(AABB(min: float3(-1.5, 0, z - 0.3), max: float3(1.5, up * 0.18, z)))
        }
        defer { world.removeSolids(keepingFirst: before) }
        let s = game.player!
        s.pos = float3(0, 0, 60)
        s.vel = .zero
        s.yaw = 0
        s.motion = Motion()
        s.onGround = true
        var now: [(Double, GameSound)] = [], was: [(Double, GameSound)] = []
        var t = 0.0, paces: Float = 0
        game.onSound = { e in
            switch e {
            case let .step(_, on, own) where own: now.append((t, .step(.zero, on: on, own: true)))
            case let .move(k, _, own) where own: now.append((t, .move(k, .zero, own: true)))
            default: break
            }
        }
        let dt: Float = 1 / 60
        while t < 12, s.pos.z > 34 {
            var c = UserCmd(yaw: 0, pitch: 0)
            c.forward = 1
            let state = s.motion.state
            game.move(s, cmd: c, dt: dt)
            t += Double(dt)
            // As it was: a step every 2.3 m, a landing whenever the feet had been off the ground, a climb whatever its height.
            if state != .mantle && s.motion.state == .mantle { was.append((t, .move(.mantle, .zero, own: true))) }
            let speed = length(float2(s.vel.x, s.vel.z))
            if state == .air && s.motion.state == .ground && s.motion.landSpeed > 2.5 { was.append((t, .move(.land, .zero, own: true))) }
            if s.onGround && s.motion.state == .ground && speed > Move.quietSpeed {
                paces += speed * dt
                if paces > 2.3 {
                    paces = 0
                    was.append((t, .step(.zero, own: true)))
                }
            }
        }
        return (t + 0.6, now, was)
    }

    /// A buffer as it is, 32-bit, so nothing over full scale is lost.
    private static func write(_ b: AVAudioPCMBuffer, to path: String) {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: b.format.sampleRate,
                                       AVNumberOfChannelsKey: b.format.channelCount, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true]
        if let file = try? AVAudioFile(forWriting: URL(fileURLWithPath: path), settings: settings) { try? file.write(from: b) }
    }
}
