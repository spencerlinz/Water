import Foundation
import simd

/// `--mech-sound-report <dir>`: every sound the mechs make, rendered offline (nothing reaches the speakers), written as
/// stereo WAVs with their levels printed, to listen to and measure.
///
/// - Each sound alone: as the pilot's own (from where the pilot hears it: most are played flat, some are placed in the
///   world and heard from the pilot's camera, 25 m behind and above the hull) and as another mech's at 15, 60 and 200 m
///   (30 degrees to the right, from as high on the hull as the sound comes from).
/// - Beside them, to judge them by: your own rifle shot and burst, your own footstep and someone's 5 m away, a frag and a
///   big blast 20 m away, and someone's rifle shot at 15, 60 and 200 m.
/// - The same sound over and over, to hear whether it is the very same take each time.
/// - Scenes from the game itself on Big Austin, its own events heard as they are raised, from where a player would hear
///   them: another mech walking past 30 m away; your own walking, running and dashing; SYLVARA lifting off, jetting,
///   rolling and coming down (yours, and another's 40 m away); cannon bursts (yours, and another's 60 m away); another's
///   rockets 200 m away; the ANVIL's plasma fists until they vent; the sword and the punch. Each scene lists the events
///   the game raised (`events.txt`).
///
/// `levels.csv` has every render's numbers: its peak, its loudest 300 ms, its level while it sounds and how long that is.
enum MechSoundReport {
    typealias Stereo = (l: [Float], r: [Float])

    /// One of the mechs' sounds: how long to render it, how high on a mech it comes from, where it is heard from as the
    /// pilot's own (from the listener; `.zero` for one played flat; nil for one a pilot doesn't hear as their own), and
    /// whether it is heard as another mech's.
    struct Sound {
        let name: String
        let seconds: Double
        let height: Float
        let own: float3?
        let others: Bool
        let event: (float3, Bool) -> GameSound
    }

    static let frame = 1.0 / 60
    /// The listener's ear, over the ground at the origin, facing -z.
    static let ear = float3(0, 1.7, 0)
    static let distances: [Float] = [15, 60, 200]

    /// Somewhere `d` metres off across the ground, 30 degrees to the right, `h` metres up.
    static func at(_ d: Float, _ h: Float) -> float3 { float3(d * 0.5, h, -d * 0.8660254) }

    /// A scene played a frame at a time: `events(frameIndex, audio)` makes its sounds.
    static func render(seconds: Double, ear: float3 = MechSoundReport.ear, facing: float3 = float3(0, 0, -1),
                       _ events: (Int, AudioSystem) -> Void) -> Stereo {
        let audio = AudioSystem(offline: true)
        var l: [Float] = [], r: [Float] = []
        let frames = Int((seconds / frame).rounded())
        l.reserveCapacity(frames * 740)
        r.reserveCapacity(frames * 740)
        for f in 0..<frames {
            audio.setListener(position: ear, forward: facing, dt: Float(frame))
            events(f, audio)
            let out = audio.renderStereo(seconds: frame)
            l += out.left
            r += out.right
        }
        return (l, r)
    }

    /// In dB full scale: the highest peak, the loudest 300 ms, the level while it sounds (10 ms windows within 40 dB of
    /// its loudest), and how long that is.
    static func measure(_ s: Stereo) -> (peak: Double, loud: Double, active: Double, sounding: Double) {
        let n = Swift.min(s.l.count, s.r.count)
        guard n > 0 else { return (-200, -200, -200, 0) }
        var top: Float = 0
        for i in 0..<n { top = Swift.max(top, Swift.max(abs(s.l[i]), abs(s.r[i]))) }
        let w = Int(0.01 * AudioSystem.sampleRate)
        var windows: [Double] = []
        var i = 0
        while i + w <= n {
            var e = 0.0
            for k in i..<(i + w) { e += Double(s.l[k] * s.l[k]) + Double(s.r[k] * s.r[k]) }
            windows.append(e / Double(2 * w))
            i += w
        }
        func db(_ v: Double) -> Double { 10 * log10(Swift.max(v, 1e-20)) }
        var loudest = 0.0, run = 0.0
        for (k, e) in windows.enumerated() {
            run += e
            if k >= 30 { run -= windows[k - 30] }
            loudest = Swift.max(loudest, run / 30)
        }
        let most = windows.max() ?? 0
        guard most > 0, let first = windows.firstIndex(where: { $0 > most * 1e-4 }),
              let last = windows.lastIndex(where: { $0 > most * 1e-4 }) else { return (20 * log10(Swift.max(Double(top), 1e-10)), -200, -200, 0) }
        let active = windows[first...last].reduce(0, +) / Double(last - first + 1)
        return (20 * log10(Swift.max(Double(top), 1e-10)), db(loudest), db(active), Double(last - first + 1) * 0.01)
    }

    static func run(directory: String) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        var table: [String] = ["name,distance_m,peak_dbfs,loudest300ms_dbfs,active_rms_dbfs,sounding_s"]
        var eventLog: [String] = []

        func save(_ name: String, _ s: Stereo, distance: Float?, note: String = "") {
            AudioSystem.writeWAV(left: s.l, right: s.r, to: URL(fileURLWithPath: directory).appendingPathComponent(name + ".wav"))
            let m = measure(s)
            let d: String = distance.map { String(format: "%.0f", $0) } ?? "-"
            let line = String(format: "%@ %@  peak %6.1f  loudest 300 ms %6.1f  active %6.1f dBFS  sounding %5.2f s  %@",
                              name.padding(toLength: 46, withPad: " ", startingAt: 0), d.padding(toLength: 4, withPad: " ", startingAt: 0),
                              m.peak, m.loud, m.active, m.sounding, note)
            print(line)
            table.append(String(format: "%@,%@,%.2f,%.2f,%.2f,%.3f", name, d, m.peak, m.loud, m.active, m.sounding))
        }
        func finish() {
            try? table.joined(separator: "\n").write(toFile: directory + "/levels.csv", atomically: true, encoding: .utf8)
            try? eventLog.joined(separator: "\n").write(toFile: directory + "/events.txt", atomically: true, encoding: .utf8)
            print("written to \(directory)")
        }

        // MARK: each sound alone

        // Where the pilot hears their own mech from: its camera (`Mech.view`), over the right shoulder, 25.5 m behind and
        // 15.8 m over its feet (the ANVIL's over its dome, 14.6 m; SYLVARA's 20.4 m behind and 10.4 m up). These are
        // its feet, from that camera.
        let standardFeet = float3(-3.9, -15.81, -25.5)
        let anvilFeet = float3(0, -14.61, -25.5)
        let sylvaraFeet = float3(-2.85, -10.44, -20.4)
        let sounds: [Sound] = [
            // The dash; also SYLVARA's takeoff, its roll and its jets while they hold it up, every 1.1 s.
            Sound(name: "dash", seconds: 1.8, height: 6, own: .zero, others: true, event: { p, o in .mechDash(p, own: o) }),
            // One round of the first mech's rotary cannon (15 a second).
            Sound(name: "cannon_round", seconds: 0.8, height: 10, own: .zero, others: true, event: { p, o in .mechCannon(p, own: o) }),
            // A bolt from one of the ANVIL's plasma fists.
            Sound(name: "plasma_fist", seconds: 0.8, height: 9, own: .zero, others: true, event: { p, o in .plasma(p, own: o) }),
            // SYLVARA's rifle charging, and its shot.
            Sound(name: "sylvara_charge", seconds: 2.4, height: 9, own: .zero, others: true, event: { p, o in .sniperCharge(p, own: o) }),
            Sound(name: "sylvara_shot", seconds: 2.6, height: 9, own: .zero, others: true, event: { p, o in .sniperShot(p, own: o) }),
            // The ANVIL venting its fists' heat: placed on the hull even for its own pilot.
            Sound(name: "anvil_vent", seconds: 2.4, height: 8, own: anvilFeet + float3(0, 7.86, 0), others: true, event: { p, _ in .vent(p) }),
            // SYLVARA's thrusters cutting out, its fuel spent: the same vent.
            Sound(name: "sylvara_flameout", seconds: 2.4, height: 6.5, own: sylvaraFeet + float3(0, 6.54, 0), others: false, event: { p, _ in .vent(p) }),
            // The big blast (`explosion`): a mech coming down from the sky, the sword's cut and the punch landing, SYLVARA's
            // shot landing, a mech wrecked. Own: the sword's cut, 9 m ahead of its feet.
            Sound(name: "big_blast", seconds: 3.8, height: 1, own: standardFeet + float3(0, 1, -9), others: true, event: { p, _ in .explosion(p) }),
            // A mech rocket going off (`grenadeBlast`).
            Sound(name: "rocket_blast", seconds: 2.0, height: 1, own: nil, others: true, event: { p, _ in .grenadeBlast(p) }),
            // A mech rocket leaving its pod (`grenadePin`): it has no place, so it is played flat for everyone.
            Sound(name: "rocket_launch", seconds: 0.5, height: 9, own: .zero, others: true, event: { _, _ in .grenadePin }),
            // The sword raised or the punch drawn back (`move(.mantle)`), from its feet.
            Sound(name: "sword_swing_start", seconds: 0.6, height: 0, own: .zero, others: true, event: { p, o in .move(.mantle, p, own: o) }),
            // A bullet striking a hull (`impact(metal)`); your own from the camera.
            Sound(name: "hull_hit_bullet", seconds: 0.5, height: 7, own: standardFeet + float3(0, 9, 0), others: true, event: { p, _ in .impact(p, metal: true) }),
            // A plasma bolt bursting where it strikes.
            Sound(name: "plasma_bolt_burst", seconds: 0.9, height: 1, own: nil, others: true, event: { p, _ in .plasmaHit(p) }),
            // In the cockpit: a blow on the hull; with the armour low, the alarm with it; a rocket locking on, and locked.
            Sound(name: "cockpit_hull_hit", seconds: 0.7, height: 0, own: .zero, others: false, event: { _, _ in .mechHit(low: false) }),
            Sound(name: "cockpit_hull_hit_low_armour", seconds: 0.7, height: 0, own: .zero, others: false, event: { _, _ in .mechHit(low: true) }),
            Sound(name: "cockpit_lock_locking", seconds: 0.3, height: 0, own: .zero, others: false, event: { _, _ in .lockTone(locked: false) }),
            Sound(name: "cockpit_lock_locked", seconds: 0.3, height: 0, own: .zero, others: false, event: { _, _ in .lockTone(locked: true) }),
            // Climbing in (`pickup`).
            Sound(name: "boarding", seconds: 0.3, height: 0, own: .zero, others: false, event: { _, _ in .pickup }),
        ]
        print("== each sound alone (own: as the pilot hears it; other: another mech's, 30 degrees right) ==")
        for s in sounds {
            if let o = s.own {
                let p = ear + o
                let flat = o == .zero
                save("own_" + s.name, render(seconds: s.seconds) { f, a in if f == 3 { a.handle(s.event(p, true)) } },
                     distance: flat ? nil : length(o), note: flat ? "flat or cockpit" : "placed, heard from the pilot's camera")
            }
            if s.others {
                for d in distances {
                    let p = at(d, s.height)
                    save("other_\(s.name)_\(Int(d))m", render(seconds: s.seconds) { f, a in if f == 3 { a.handle(s.event(p, false)) } },
                         distance: length(p - ear))
                }
            }
        }
        // Bursts as the guns fire them: the cannon 15 rounds a second for 1.5 s, the plasma fists a bolt every 0.17 s.
        func cannonBurst(_ own: Bool, _ p: float3) -> Stereo {
            render(seconds: 2.4) { f, a in if f >= 3 && f < 93 && (f - 3) % 4 == 0 { a.handle(.mechCannon(p, own: own)) } }
        }
        func plasmaBurst(_ own: Bool, _ p: float3) -> Stereo {
            render(seconds: 2.4) { f, a in if f >= 3 && f < 93 && (f - 3) % 10 == 0 { a.handle(.plasma(p, own: own)) } }
        }
        save("own_cannon_burst_1.5s", cannonBurst(true, .zero), distance: nil, note: "23 rounds")
        save("own_plasma_burst_1.5s", plasmaBurst(true, .zero), distance: nil, note: "9 bolts")
        for d in distances {
            save("other_cannon_burst_1.5s_\(Int(d))m", cannonBurst(false, at(d, 10)), distance: length(at(d, 10) - ear))
            save("other_plasma_burst_1.5s_\(Int(d))m", plasmaBurst(false, at(d, 9)), distance: length(at(d, 9) - ear))
        }

        // MARK: to judge them by

        print("== references ==")
        save("ref_own_rifle", render(seconds: 1.2) { f, a in if f == 3 { a.handle(.shot(.rifle, .zero, own: true)) } }, distance: nil, note: "your AK, one shot")
        save("ref_own_rifle_burst", render(seconds: 2.0) { f, a in if f >= 3 && f < 63 && (f - 3) % 6 == 0 { a.handle(.shot(.rifle, .zero, own: true)) } },
             distance: nil, note: "your AK, 10 rounds")
        save("ref_own_step", render(seconds: 0.4) { f, a in if f == 3 { a.handle(.step(.zero, own: true)) } }, distance: nil, note: "your own footstep")
        save("ref_other_step_5m", render(seconds: 0.4) { f, a in if f == 3 { a.handle(.step(at(5, 0), own: false)) } }, distance: 5, note: "someone's footstep")
        save("ref_frag_20m", render(seconds: 2.0) { f, a in if f == 3 { a.handle(.grenadeBlast(at(20, 1))) } }, distance: 20)
        save("ref_explosion_20m", render(seconds: 3.8) { f, a in if f == 3 { a.handle(.explosion(at(20, 1))) } }, distance: 20)
        for d in distances {
            save("ref_other_rifle_\(Int(d))m", render(seconds: 1.4) { f, a in if f == 3 { a.handle(.shot(.rifle, at(d, 0), own: false)) } }, distance: d)
        }

        // MARK: over and over

        print("== the same sound again and again ==")
        save("repeat_own_hull_hit_x4", render(seconds: 1.6) { f, a in if [6, 24, 42, 60].contains(f) { a.handle(.mechHit(low: false)) } }, distance: nil)
        save("repeat_own_dash_x3", render(seconds: 4.2) { f, a in if [3, 75, 147].contains(f) { a.handle(.mechDash(.zero, own: true)) } }, distance: nil)
        save("repeat_other_dash_x3_60m", render(seconds: 4.2) { f, a in if [3, 75, 147].contains(f) { a.handle(.mechDash(at(60, 6), own: false)) } }, distance: 60)
        save("repeat_own_plasma_x4", render(seconds: 2.0) { f, a in if [3, 33, 63, 93].contains(f) { a.handle(.plasma(.zero, own: true)) } }, distance: nil)

        // MARK: sharing voices, and the whole mix

        // The mechs' sounds share ten voices, each new one cutting off whatever the oldest was playing: another SYLVARA's
        // two-second charge (the warning) 60 m off, alone, then with your own cannon firing half a second into it, and
        // with another mech's cannon 30 m off on the other side.
        print("== ten voices shared, and the whole mix ==")
        let warning = at(60, 9)
        let otherGun = float3(-15, 10, -26)
        save("steal_sylvara_charge_60m_alone", render(seconds: 3) { f, a in if f == 3 { a.handle(.sniperCharge(warning, own: false)) } }, distance: 60)
        save("steal_sylvara_charge_60m_with_own_cannon", render(seconds: 3) { f, a in
            if f == 3 { a.handle(.sniperCharge(warning, own: false)) }
            if f >= 33 && f < 93 && (f - 33) % 4 == 0 { a.handle(.mechCannon(.zero, own: true)) }
        }, distance: 60, note: "your cannon from 0.55 s")
        save("steal_sylvara_charge_60m_with_cannon_30m", render(seconds: 3) { f, a in
            if f == 3 { a.handle(.sniperCharge(warning, own: false)) }
            if f >= 33 && f < 93 && (f - 33) % 4 == 0 { a.handle(.mechCannon(otherGun, own: false)) }
        }, distance: 60, note: "another's cannon 30 m off from 0.55 s")
        // A pilot under fire while firing: their cannon, the hull struck every 0.25 s with the armour low, and a rocket
        // going off 15 m away. Is the sum over full scale (the mix has no limiter)?
        save("mix_pilot_under_fire", render(seconds: 2.4) { f, a in
            if f >= 3 && f < 93 && (f - 3) % 4 == 0 { a.handle(.mechCannon(.zero, own: true)) }
            if f >= 10 && f < 100 && (f - 10) % 15 == 0 { a.handle(.mechHit(low: true)) }
            if f == 40 { a.handle(.grenadeBlast(at(15, 1))) }
        }, distance: nil, note: "peak over 0 dBFS clips at the speakers")

        // MARK: scenes, from the game itself

        print("== scenes on Big Austin ==")
        let t0 = Date()
        let map = GameMap(id: .austin)
        let game = Game(map: map)
        simRandom.state = 7
        game.setupRoyale(player: CharacterRoster.fallback, players: 12, seed: 7)
        guard let r = game.royale, let me = game.player, !r.stations.isEmpty else {
            print("no royale on Austin: no scenes")
            finish()
            return
        }
        print(String(format: "Austin ready in %.1f s", Date().timeIntervalSince(t0)))
        let world = map.world
        let fighters = game.soldiers.filter { !$0.npc }
        for s in game.soldiers where s.kit.aboard { game.leaveShip(s, r) }
        r.phase = .live
        for s in game.soldiers where s.npc { s.alive = false }
        for s in fighters where s !== me { s.brain = nil; s.pos = float3(5000, 0, 5000) }
        me.brain = nil
        let mate = fighters.first { $0 !== me && $0.squad == me.squad } ?? fighters.first { $0 !== me } ?? me

        func ground(_ p: float3) -> float3 { float3(p.x, game.mechGround(p + float3(0, 3, 0)), p.z) }
        func room(_ from: float3, _ yaw: Float) -> Float {
            let d = viewForward(yaw: yaw, pitch: 0)
            var least: Float = 160
            for h in [Float(3), 8, 14] { least = Swift.min(least, world.raycast(origin: from + float3(0, h, 0), dir: d, maxT: 160)?.t ?? 160) }
            return least
        }
        // The most open street by a station: room ahead and behind, so a mech can walk the length of it.
        var best: (p: float3, yaw: Float, room: Float)?
        for st in r.stations {
            for k in 0..<8 {
                let a = Float(k) * .pi / 4
                let q = ground(st.pos + float3(cos(a), 0, sin(a)) * 14)
                guard abs(q.y - st.pos.y) < 2, !game.mechBlocked(q) else { continue }
                for j in 0..<16 {
                    let yaw = Float(j) * .pi / 8
                    let both = Swift.min(room(q, yaw), room(q, yaw + .pi))
                    if both > (best?.room ?? 0) { best = (q, yaw, both) }
                }
            }
        }
        guard let street = best else {
            print("no open street: no scenes")
            finish()
            return
        }
        let dir = viewForward(yaw: street.yaw, pitch: 0)
        let across = float3(cos(street.yaw), 0, -sin(street.yaw))
        print(String(format: "the street: %.0f m clear each way from (%.0f, %.1f, %.0f)", street.room, street.p.x, street.p.y, street.p.z))

        // What the game raises goes to the scene's own mix, and is listed.
        var audio: AudioSystem?
        var heard: [(t: Float, what: String, distance: Float?)] = []
        var clock: Float = 0
        var listenAt = ear
        game.onSound = { s in
            guard let a = audio else { return }
            let d = s.position.map { length($0 - listenAt) }
            heard.append((clock, String(String(describing: s).prefix(while: { $0 != "(" })), d))
            a.handle(s)
        }
        var otherPilot: Soldier?
        var otherCmd: UserCmd?
        game.directedCommand = { s in s === otherPilot ? otherCmd : nil }

        func put(_ s: Soldier, _ p: float3) {
            s.alive = true
            s.health = 100
            s.kit.downed = false
            s.kit.aboard = false
            s.pos = float3(p.x, world.groundHeight(at: p + float3(0, 2, 0), radius: 0.2), p.z)
            s.vel = .zero
            s.onGround = true
            s.motion = Motion()
        }
        func clear() {
            for m in game.mechs {
                if let id = m.pilot, let s = game.soldier(id) { game.leaveMech(s, m, ejected: false) }
            }
            game.mechs.removeAll()
            game.projectiles.removeAll()
            game.effects.clear()
            otherPilot = nil
            otherCmd = nil
            // The player stands still on the street, out of the way, and makes no sound of their own.
            put(me, street.p - dir * 8 - across * 6)
            me.yaw = street.yaw
        }
        func mech(_ kind: Mech.Kind, at p: float3, pilot: Soldier) -> Mech {
            game.mechSerial += 1
            let m = Mech(id: game.mechSerial, owner: pilot.id, squad: pilot.squad, at: ground(p), yaw: street.yaw, kind: kind)
            m.dropT = 0
            m.features = kind == .sylvara ? [.cannon, .boost] : .all
            m.health = m.maxHealth
            game.mechs.append(m)
            put(pilot, p + across * (m.spec.radius + 1.5))
            pilot.yaw = street.yaw
            pilot.pitch = 0
            game.boardMech(pilot, m)
            m.embarkT = 1
            if pilot !== me { otherPilot = pilot }
            return m
        }
        /// The pilot's camera, as the presenter places it (`Presenter`: pulled in where something is in the way).
        func pilotEar(_ m: Mech, _ s: Soldier) -> (float3, float3) {
            let v = Mech.view(of: m, yaw: s.yaw, pitch: s.pitch)
            var back = length(v.eye - v.pivot)
            if let h = world.raycast(origin: v.pivot, dir: -v.forward, maxT: back + 0.3) { back = Swift.max(h.t - 0.3, 1.5) }
            return (v.pivot - v.forward * back, v.forward)
        }
        /// A spot on the ground beside the street, `side` metres across from `along` metres down it, ears up, facing the
        /// street.
        func beside(_ along: Float, _ side: Float) -> (float3, float3) {
            (street.p + dir * along + across * side + float3(0, 1.7, 0), -across)
        }
        func scene(_ name: String, seconds: Float, note: String, listener: () -> (float3, float3),
                   mine: (Float) -> UserCmd?, theirs: (Float) -> UserCmd?) {
            let a = AudioSystem(offline: true)
            audio = a
            heard = []
            var l: [Float] = [], rr: [Float] = []
            let dt = Float(frame)
            var t: Float = 0
            while t < seconds {
                clock = t
                otherCmd = theirs(t)
                game.update(dt: dt, playerCmd: mine(t) ?? UserCmd(yaw: me.yaw, pitch: me.pitch))
                let (pos, fwd) = listener()
                listenAt = pos
                a.setListener(position: pos, forward: fwd, dt: dt)
                let out = a.renderStereo(seconds: frame)
                l += out.left
                rr += out.right
                t += dt
            }
            audio = nil
            save("scene_" + name, (l, rr), distance: nil, note: note)
            var counts: [String: Int] = [:]
            for h in heard { counts[h.what, default: 0] += 1 }
            let list = counts.keys.sorted().map { "\($0) x\(counts[$0]!)" }.joined(separator: ", ")
            print("      events: " + (list.isEmpty ? "none" : list))
            eventLog.append("scene_\(name): " + (list.isEmpty ? "no events" : list))
            for h in heard {
                let d = h.distance.map { String(format: "%.1f m", $0) } ?? "flat"
                eventLog.append(String(format: "    %5.2f s  %@  %@", h.t, h.what, d))
            }
        }
        // Another mech walking down the street, past a listener 30 m off it.
        clear()
        let walker = mech(.standard, at: street.p - dir * 36, pilot: mate)
        let walkStart = walker.pos
        scene("other_mech_walks_past_30m", seconds: 6.5, note: "standard mech at walking pace", listener: { beside(0, 30) }, mine: { _ in nil },
              theirs: { _ in var c = UserCmd(yaw: street.yaw, pitch: 0); c.forward = 1; return c })
        print(String(format: "      it walked %.0f m", length(walker.pos - walkStart)))

        // The same with the ANVIL, slower and heavier.
        clear()
        let anvilWalker = mech(.anvil, at: street.p - dir * 28, pilot: mate)
        scene("other_anvil_walks_past_30m", seconds: 6.5, note: "ANVIL at walking pace", listener: { beside(0, 30) }, mine: { _ in nil },
              theirs: { _ in var c = UserCmd(yaw: street.yaw, pitch: 0); c.forward = 1; return c })
        print(String(format: "      it walked %.0f m", length(anvilWalker.pos - (street.p - dir * 28))))

        // Your own: walking, running, a dash, and running on.
        clear()
        let ownMech = mech(.standard, at: street.p - dir * 40, pilot: me)
        scene("own_mech_walk_run_dash", seconds: 6.5, note: "walk 0-2 s, run 2-3.5 s, dash at 3.5 s, let go at 4.5 s",
              listener: { pilotEar(ownMech, me) },
              mine: { t in
                  var c = UserCmd(yaw: street.yaw, pitch: 0)
                  c.forward = t < 4.5 ? 1 : 0
                  c.sprint = t > 2 && t < 4.5
                  c.jump = t > 3.5 && t < 3.55
                  return c
              }, theirs: { _ in nil })

        // SYLVARA: up off the street, climbing on its jets, a roll, letting go, dropping, and down.
        func sylvaraFlight(_ t: Float) -> UserCmd {
            var c = UserCmd(yaw: street.yaw, pitch: 0)
            c.forward = t > 0.5 && t < 6 ? 0.5 : 0
            c.jump = t > 0.5 && t < 3.6
            c.roll = t > 2.4 && t < 2.45 ? 1 : 0
            c.crouch = t > 4.2
            return c
        }
        clear()
        let syl = mech(.sylvara, at: street.p - dir * 20, pilot: me)
        syl.fuel = 1
        var touchdown: Float?
        scene("own_sylvara_takeoff_jets_roll_land", seconds: 9, note: "lift off 0.5 s, climb to 3.6 s, roll 2.4 s, drop from 4.2 s",
              listener: { pilotEar(syl, me) },
              mine: { t in
                  if touchdown == nil && t > 1 && !syl.aloft { touchdown = t }
                  return sylvaraFlight(t)
              }, theirs: { _ in nil })
        print(String(format: "      down again at %.2f s", touchdown ?? -1))
        clear()
        let otherSyl = mech(.sylvara, at: street.p - dir * 20, pilot: mate)
        otherSyl.fuel = 1
        scene("other_sylvara_takeoff_jets_roll_land_40m", seconds: 9, note: "the same, another's, from 40 m to the side",
              listener: { beside(-20, 40) }, mine: { _ in nil }, theirs: { t in sylvaraFlight(t) })

        // Cannon bursts: your own (2 s of fire), and another's from 60 m.
        clear()
        let gunner = mech(.standard, at: street.p, pilot: me)
        scene("own_cannon_burst_2s", seconds: 4, note: "trigger 0.3-2.3 s (spins up 0.35 s)", listener: { pilotEar(gunner, me) },
              mine: { t in var c = UserCmd(yaw: street.yaw, pitch: 0); c.fire = t > 0.3 && t < 2.3; return c }, theirs: { _ in nil })
        clear()
        _ = mech(.standard, at: street.p, pilot: mate)
        scene("other_cannon_burst_2s_60m", seconds: 4, note: "another's, from 60 m to the side", listener: { beside(0, 60) }, mine: { _ in nil },
              theirs: { t in var c = UserCmd(yaw: street.yaw, pitch: 0); c.fire = t > 0.3 && t < 2.3; return c })

        // Another's rockets, from 200 m.
        clear()
        _ = mech(.standard, at: street.p, pilot: mate)
        scene("other_rocket_salvo_200m", seconds: 4, note: "a salvo of four down the street, from 200 m to the side", listener: { beside(0, 200) },
              mine: { _ in nil }, theirs: { t in var c = UserCmd(yaw: street.yaw, pitch: 0); c.grenade = t > 0.3 && t < 0.35; return c })

        // The ANVIL's fists, yours, firing until they lock and vent.
        clear()
        let anvil = mech(.anvil, at: street.p, pilot: me)
        scene("own_anvil_plasma_until_vent", seconds: 7, note: "trigger 0.3-5 s", listener: { pilotEar(anvil, me) },
              mine: { t in var c = UserCmd(yaw: street.yaw, pitch: 0); c.fire = t > 0.3 && t < 5; return c }, theirs: { _ in nil })

        // The sword and the punch, yours.
        clear()
        let swordsman = mech(.standard, at: street.p, pilot: me)
        scene("own_sword_swing", seconds: 2.5, note: "swing at 0.3 s, the cut lands 0.42 s later", listener: { pilotEar(swordsman, me) },
              mine: { t in var c = UserCmd(yaw: street.yaw, pitch: 0); c.drop = t > 0.3 && t < 0.35; return c }, theirs: { _ in nil })
        clear()
        let boxer = mech(.anvil, at: street.p, pilot: me)
        scene("own_anvil_punch", seconds: 2.5, note: "punch at 0.3 s", listener: { pilotEar(boxer, me) },
              mine: { t in var c = UserCmd(yaw: street.yaw, pitch: 0); c.drop = t > 0.3 && t < 0.35; return c }, theirs: { _ in nil })

        clear()
        game.onSound = nil
        game.directedCommand = nil
        finish()
    }
}
