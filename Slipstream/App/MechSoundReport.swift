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
///   rockets 200 m away; a mech wrecked (another's 60 m away, and yours); another's rising as it is climbed into and
///   kneeling as it is left, 30 m away; the ANVIL's plasma fists until they vent; the sword and the punch. Each scene
///   lists the events the game raised (`events.txt`).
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
        /// For one heard on the pilot's own hull: where its feet are, from the listener (the cockpit's hull is there).
        var hullFeet: float3? = nil
    }

    static let frame = 1.0 / 60
    /// The listener's ear, over the ground at the origin, facing -z.
    static let ear = float3(0, 1.7, 0)
    static let distances: [Float] = [15, 60, 200]

    /// Somewhere `d` metres off across the ground, 30 degrees to the right, `h` metres up.
    static func at(_ d: Float, _ h: Float) -> float3 { float3(d * 0.5, h, -d * 0.8660254) }

    /// The cockpit of a standard mech standing with its feet at `feet`, from the listener: not yet powered, still.
    static func cockpit(_ feet: float3, low: Bool = false, spin: Float = 0, power: Float = 0) -> MechAmbience {
        MechAmbience(cockpit: MechAmbience.Cockpit(kind: .standard, pos: ear + feet, radius: Mech.radius, height: Mech.height,
                                                   power: power, speed: 0, turn: 0, spin: spin, low: low))
    }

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
        var reuseTable: [String] = ["name,clean_start_ms,clean_peak_dbfs,clean_first12ms_dbfs,clean_right_ear_db,after_loud_start_ms,after_loud_peak_dbfs,after_loud_first12ms_dbfs,after_loud_right_ear_db"]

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
            // A footfall of each mech, walking (as hard as it walks: 0.78).
            Sound(name: "step_standard", seconds: 1.3, height: 0, own: .zero, others: true, event: { p, o in .mechStep(p, kind: .standard, foot: 0, strength: 0.78, own: o) }),
            Sound(name: "step_anvil", seconds: 1.4, height: 0, own: .zero, others: true, event: { p, o in .mechStep(p, kind: .anvil, foot: 0, strength: 0.78, own: o) }),
            Sound(name: "step_sylvara", seconds: 1.1, height: 0, own: .zero, others: true, event: { p, o in .mechStep(p, kind: .sylvara, foot: 0, strength: 0.78, own: o) }),
            // Coming down hard (a drop from the sky, off a ledge, SYLVARA out of the air), each mech.
            Sound(name: "land_standard", seconds: 2.2, height: 0, own: .zero, others: true, event: { p, o in .mechLand(p, kind: .standard, strength: 1, own: o) }),
            Sound(name: "land_anvil", seconds: 2.4, height: 0, own: .zero, others: true, event: { p, o in .mechLand(p, kind: .anvil, strength: 1, own: o) }),
            Sound(name: "land_sylvara", seconds: 2.0, height: 0, own: .zero, others: true, event: { p, o in .mechLand(p, kind: .sylvara, strength: 1, own: o) }),
            // The dash.
            Sound(name: "dash", seconds: 1.8, height: 6, own: .zero, others: true, event: { p, o in .mechDash(p, own: o) }),
            // SYLVARA's jets lighting, for a takeoff or a roll.
            Sound(name: "sylvara_jet_ignite", seconds: 1.5, height: 6, own: .zero, others: true, event: { p, o in .sylvaraJet(p, own: o, burst: true) }),
            // One round of the first mech's rotary cannon (12 a second).
            Sound(name: "cannon_round", seconds: 0.8, height: 10, own: .zero, others: true, event: { p, o in .mechCannon(p, own: o) }),
            // A bolt from one of the ANVIL's plasma fists.
            Sound(name: "plasma_fist", seconds: 0.8, height: 9, own: .zero, others: true, event: { p, o in .plasma(p, own: o) }),
            // SYLVARA's rifle charging, and its shot.
            Sound(name: "sylvara_charge", seconds: 2.4, height: 9, own: .zero, others: true, event: { p, o in .sniperCharge(p, own: o) }),
            Sound(name: "sylvara_shot", seconds: 2.6, height: 9, own: .zero, others: true, event: { p, o in .sniperShot(p, own: o) }),
            // The ANVIL venting its fists' heat, on its own hull: heard in the cockpit by its pilot.
            Sound(name: "anvil_vent", seconds: 2.4, height: 8, own: anvilFeet + float3(0, 7.86, 0), others: true, event: { p, _ in .vent(p) }, hullFeet: anvilFeet),
            // SYLVARA's thrusters cutting out, its fuel spent: the same vent.
            Sound(name: "sylvara_flameout", seconds: 2.4, height: 6.5, own: sylvaraFeet + float3(0, 6.54, 0), others: false, event: { p, _ in .vent(p) }, hullFeet: sylvaraFeet),
            // The big blast (`explosion`): a mech coming down from the sky (with its landing), SYLVARA's shot landing, a
            // mech wrecked.
            Sound(name: "big_blast", seconds: 3.8, height: 1, own: nil, others: true, event: { p, _ in .explosion(p) }),
            // A mech rocket going off (`grenadeBlast`).
            Sound(name: "rocket_blast", seconds: 2.0, height: 1, own: nil, others: true, event: { p, _ in .grenadeBlast(p) }),
            // A mech rocket leaving its pod.
            Sound(name: "rocket_launch", seconds: 1.4, height: 9, own: .zero, others: true, event: { p, o in .mechRocket(p, own: o) }),
            // The sword raised or the punch drawn back, and the cut or the punch landing.
            Sound(name: "sword_swing_start", seconds: 1.0, height: 8, own: .zero, others: true, event: { p, o in .mechSwing(p, own: o) }),
            Sound(name: "sword_strike", seconds: 2.0, height: 1, own: .zero, others: true, event: { p, o in .mechStrike(p, punch: false, own: o) }),
            Sound(name: "punch_strike", seconds: 1.8, height: 6, own: .zero, others: true, event: { p, o in .mechStrike(p, punch: true, own: o) }),
            // A bullet striking a hull (`impact(metal)`); your own in the cockpit.
            Sound(name: "hull_hit_bullet", seconds: 0.5, height: 7, own: standardFeet + float3(0, 9, 0), others: true, event: { p, _ in .impact(p, metal: true) },
                  hullFeet: standardFeet),
            // A plasma bolt bursting where it strikes.
            Sound(name: "plasma_bolt_burst", seconds: 0.9, height: 1, own: nil, others: true, event: { p, _ in .plasmaHit(p) }),
            // In the cockpit: a round's blow on the hull (and with the armour low: the alarm is a loop now, not with the
            // hit), small arms, a rocket's; an enemy laser on it; a rocket locking on, and locked.
            Sound(name: "cockpit_hull_hit", seconds: 0.7, height: 0, own: .zero, others: false, event: { _, _ in .mechHit(damage: 60, low: false) }),
            Sound(name: "cockpit_hull_hit_low_armour", seconds: 0.7, height: 0, own: .zero, others: false, event: { _, _ in .mechHit(damage: 60, low: true) }),
            Sound(name: "cockpit_hull_hit_small_arms", seconds: 0.5, height: 0, own: .zero, others: false, event: { _, _ in .mechHit(damage: 15, low: false) }),
            Sound(name: "cockpit_hull_hit_rocket", seconds: 1.3, height: 0, own: .zero, others: false, event: { _, _ in .mechHit(damage: 900, low: false) }),
            Sound(name: "cockpit_targeted", seconds: 0.5, height: 0, own: .zero, others: false, event: { _, _ in .mechTargeted }),
            Sound(name: "cockpit_lock_locking", seconds: 0.3, height: 0, own: .zero, others: false, event: { _, _ in .lockTone(locked: false) }),
            Sound(name: "cockpit_lock_locked", seconds: 0.3, height: 0, own: .zero, others: false, event: { _, _ in .lockTone(locked: true) }),
            // Climbing in, and out.
            Sound(name: "boarding", seconds: 1.8, height: 0, own: .zero, others: false, event: { _, _ in .mechBoard(.standard) }),
            Sound(name: "leaving", seconds: 1.8, height: 0, own: .zero, others: false, event: { _, _ in .mechLeave(.standard) }),
            // A mech wrecked (`MechStates.swift`): its power dying as its knees give, and its hull hitting the ground,
            // each mech (pitched: the ANVIL lower, SYLVARA higher).
            Sound(name: "wreck_power_down", seconds: 2.0, height: 8, own: nil, others: true, event: { p, _ in .mechPowerDown(p, kind: .standard) }),
            Sound(name: "wreck_collapse_standard", seconds: 2.8, height: 1, own: nil, others: true, event: { p, _ in .mechCollapse(p, kind: .standard) }),
            Sound(name: "wreck_collapse_anvil", seconds: 3.1, height: 1, own: nil, others: true, event: { p, _ in .mechCollapse(p, kind: .anvil) }),
            Sound(name: "wreck_collapse_sylvara", seconds: 2.6, height: 1, own: nil, others: true, event: { p, _ in .mechCollapse(p, kind: .sylvara) }),
            // Kneeling standing empty, and rising as its pilot climbs in (yours, as you climb in).
            Sound(name: "kneel", seconds: 1.6, height: 6, own: nil, others: true, event: { p, _ in .mechKneel(p, kind: .standard, rising: false, own: false) }),
            Sound(name: "rise", seconds: 1.6, height: 6, own: .zero, others: true, event: { p, o in .mechKneel(p, kind: .standard, rising: true, own: o) }),
        ]
        print("== each sound alone (own: as the pilot hears it; other: another mech's, 30 degrees right) ==")
        for s in sounds {
            if let o = s.own {
                let p = ear + o
                let flat = o == .zero
                save("own_" + s.name, render(seconds: s.seconds) { f, a in
                    if let feet = s.hullFeet { a.setMechAmbience(cockpit(feet), dt: Float(frame)) }
                    if f == 3 { a.handle(s.event(p, true)) }
                }, distance: flat ? nil : length(o), note: flat ? "flat or cockpit" : s.hullFeet != nil ? "on its own hull" : "placed, heard from the pilot's camera")
            }
            if s.others {
                for d in distances {
                    let p = at(d, s.height)
                    // As long again as the sound takes to get there.
                    let late = Double(length(p - ear) / AudioSystem.speedOfSound)
                    save("other_\(s.name)_\(Int(d))m", render(seconds: s.seconds + late) { f, a in if f == 3 { a.handle(s.event(p, false)) } },
                         distance: length(p - ear))
                }
            }
        }
        // Bursts as the guns fire them: the cannon 12 rounds a second for 1.5 s, the plasma fists a bolt every 0.17 s.
        func cannonBurst(_ own: Bool, _ p: float3) -> Stereo {
            render(seconds: 3.0) { f, a in if f >= 3 && f < 93 && (f - 3) % 5 == 0 { a.handle(.mechCannon(p, own: own)) } }
        }
        func plasmaBurst(_ own: Bool, _ p: float3) -> Stereo {
            render(seconds: 2.4) { f, a in if f >= 3 && f < 93 && (f - 3) % 10 == 0 { a.handle(.plasma(p, own: own)) } }
        }
        save("own_cannon_burst_1.5s", cannonBurst(true, .zero), distance: nil, note: "18 rounds")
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

        // MARK: a voice used again

        // The mixer eases a voice to a new volume or place over the first stretch it plays after the change, so a quiet
        // sound on a voice that last played a loud one (or one close by, for one far off) can start as loud as that one.
        // Each case renders the quiet sound twice in one mix: first with every voice of its pool last given the quiet
        // sound itself ("clean"), then with every voice last given the loud one ("after loud"). For each: when it starts
        // after it was raised, its peak, its peak over its first 12 ms, and its two ears over its first 3 ms.
        print("== a voice used again: a quiet sound after a loud one ==")
        func reuse(_ name: String, voices: Int, wait: Int = 150, tail: Int = 45, note: String,
                   loud: @escaping (AudioSystem, Int) -> Void, quiet: @escaping (AudioSystem, Int) -> Void) {
            let perFrame = Int((frame * AudioSystem.sampleRate).rounded())
            let cleanAt = 3 + wait, loudAt = cleanAt + tail + 60, dirtyAt = loudAt + wait
            let s = render(seconds: Double(dirtyAt + tail) * frame) { f, a in
                if f == 3 { for i in 0..<voices { quiet(a, i) } }
                if f == cleanAt { quiet(a, 0) }
                if f == loudAt { for i in 0..<voices { loud(a, i) } }
                if f == dirtyAt { quiet(a, 0) }
            }
            func window(_ at: Int) -> (s: Stereo, floor: Float) {
                let a = at * perFrame, e = Swift.min((at + tail) * perFrame, s.l.count)
                var floor: Float = 0
                for i in Swift.max(a - perFrame * 3, 0)..<a { floor = Swift.max(floor, abs(s.l[i]), abs(s.r[i])) }
                return ((Array(s.l[a..<e]), Array(s.r[a..<e])), floor)
            }
            func db(_ v: Float) -> Double { 20 * log10(Swift.max(Double(v), 1e-10)) }
            func onset(_ w: (s: Stereo, floor: Float)) -> (start: Double, peak: Double, first: Double, ears: Double, steps: String) {
                let x = w.s, n = x.l.count
                let threshold = Swift.max(1e-4, w.floor * 3)
                guard let o = (0..<n).first(where: { abs(x.l[$0]) > threshold || abs(x.r[$0]) > threshold }) else { return (-1, -200, -200, 0, "") }
                var peak: Float = 0, first: Float = 0
                for i in o..<n { peak = Swift.max(peak, abs(x.l[i]), abs(x.r[i])) }
                let ms12 = Int(0.012 * AudioSystem.sampleRate), ms3 = Int(0.003 * AudioSystem.sampleRate), ms2 = Int(0.002 * AudioSystem.sampleRate)
                for i in o..<Swift.min(o + ms12, n) { first = Swift.max(first, abs(x.l[i]), abs(x.r[i])) }
                var el = 0.0, er = 0.0
                for i in o..<Swift.min(o + ms3, n) { el += Double(x.l[i] * x.l[i]); er += Double(x.r[i] * x.r[i]) }
                // Its peak every 2 ms over its first 24, to see how it comes in.
                let steps = (0..<12).map { k -> String in
                    var p: Float = 0
                    for i in (o + k * ms2)..<Swift.min(o + (k + 1) * ms2, n) { p = Swift.max(p, abs(x.l[i]), abs(x.r[i])) }
                    return String(format: "%.0f", db(p))
                }.joined(separator: " ")
                return (Double(o) / AudioSystem.sampleRate * 1000, db(peak), db(first), 10 * log10(Swift.max(er, 1e-20) / Swift.max(el, 1e-20)), steps)
            }
            let clean = window(cleanAt), dirty = window(dirtyAt)
            save("reuse_\(name)_clean", clean.s, distance: nil, note: note)
            save("reuse_\(name)_after_loud", dirty.s, distance: nil)
            let c = onset(clean), d = onset(dirty)
            print(String(format: "      clean:      starts %6.1f ms  peak %6.1f  first 12 ms %6.1f dBFS  right ear %+5.1f dB  | 2 ms peaks: %@", c.start, c.peak, c.first, c.ears, c.steps))
            print(String(format: "      after loud: starts %6.1f ms  peak %6.1f  first 12 ms %6.1f dBFS  right ear %+5.1f dB  | 2 ms peaks: %@", d.start, d.peak, d.first, d.ears, d.steps))
            print(String(format: "      => %+.1f dB at its peak, %+.1f dB over its first 12 ms, %+.1f ms later", d.peak - c.peak, d.first - c.first, d.start - c.start))
            reuseTable.append(String(format: "%@,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f,%.2f", name, c.start, c.peak, c.first, c.ears, d.start, d.peak, d.first, d.ears))
        }
        /// A ring of `count` places `r` metres round the listener, the first straight ahead.
        func ring(_ i: Int, _ count: Int, _ r: Float) -> float3 {
            let a = Float(i) / Float(count) * 2 * .pi
            return float3(r * sin(a), 0, -r * cos(a))
        }
        // The flat voices (12): a hit after a headshot kill's sting; your own footstep after it.
        reuse("flat_hit_confirm_after_headshot", voices: 12, note: "0.3 after 0.8",
              loud: { a, _ in a.handle(.headshotDeath) }, quiet: { a, _ in a.handle(.hitConfirm(headshot: false)) })
        reuse("flat_own_step_after_headshot", voices: 12, note: "0.11 after 0.8 (a random take each)",
              loud: { a, _ in a.handle(.headshotDeath) }, quiet: { a, _ in a.handle(.step(.zero, own: true)) })
        // The voices placed in the world, through the environment, take a new volume or place at once (these four came out
        // the same clean or after loud before any fix, its side too): kept to show it stays so.
        // The placed voices (20, each with its panned twin): a bullet striking someone 20 m off, after a bomb's beep 2 m off.
        reuse("placed_hit_20m_after_beep_2m", voices: 20, note: "thud 0.7 at 20 m after beep 1.0 at 2 m",
              loud: { a, _ in a.handle(.bombBeep(at(2, 1.5))) }, quiet: { a, _ in a.handle(.hit(at(20, 1))) })
        // The shot voices (20, each with its panned twin): someone's rifle 300 m off, after rifles 10 m off.
        reuse("shot_300m_after_shots_10m", voices: 20, tail: 100, note: "a shot 300 m off after shots 10 m off (0.87 s on its way)",
              loud: { a, i in a.handle(.shot(.rifle, ring(i, 20, 10), own: false)) },
              quiet: { a, i in a.handle(.shot(.rifle, ring(i, 20, 300), own: false)) })
        // The same distance, the other side: 12 m to the left after 12 m to the right (the first free voice either way).
        reuse("shot_12m_left_after_12m_right", voices: 1, note: "which side its first moments are on",
              loud: { a, _ in a.handle(.shot(.rifle, float3(12, 0, 0), own: false)) },
              quiet: { a, _ in a.handle(.shot(.rifle, float3(-12, 0, 0), own: false)) })
        // Your own gunfire (6 voices): your rifle after your mech's cannon, the cannon after the rifle, and the ANVIL's
        // fists after a headshot's sting.
        reuse("own_rifle_after_own_cannon", voices: 6, note: "your rifle after your cannon",
              loud: { a, _ in a.handle(.mechCannon(.zero, own: true)) }, quiet: { a, _ in a.handle(.shot(.rifle, .zero, own: true)) })
        reuse("own_cannon_after_own_rifle", voices: 6, note: "your cannon after your rifle",
              loud: { a, _ in a.handle(.shot(.rifle, .zero, own: true)) }, quiet: { a, _ in a.handle(.mechCannon(.zero, own: true)) })
        reuse("own_plasma_after_headshot", voices: 12, note: "your plasma fist after a headshot's sting",
              loud: { a, _ in a.handle(.headshotDeath) }, quiet: { a, _ in a.handle(.plasma(.zero, own: true)) })
        try? reuseTable.joined(separator: "\n").write(toFile: directory + "/reuse.csv", atomically: true, encoding: .utf8)

        // MARK: over and over

        print("== the same sound again and again ==")
        save("repeat_own_hull_hit_x4", render(seconds: 1.6) { f, a in if [6, 24, 42, 60].contains(f) { a.handle(.mechHit(damage: 60, low: false)) } }, distance: nil)
        save("repeat_own_step_x6", render(seconds: 3.4) { f, a in
            if f >= 6 && f < 186 && (f - 6) % 26 == 0 { a.handle(.mechStep(.zero, kind: .standard, foot: ((f - 6) / 26) % 2, strength: 0.78, own: true)) }
        }, distance: nil, note: "walking, 0.43 s apart")
        save("repeat_other_step_x6_30m", render(seconds: 3.6) { f, a in
            if f >= 6 && f < 186 && (f - 6) % 26 == 0 { a.handle(.mechStep(at(30, 0), kind: .standard, foot: ((f - 6) / 26) % 2, strength: 0.78, own: false)) }
        }, distance: 30)
        save("repeat_own_dash_x3", render(seconds: 4.2) { f, a in if [3, 75, 147].contains(f) { a.handle(.mechDash(.zero, own: true)) } }, distance: nil)
        save("repeat_other_dash_x3_60m", render(seconds: 4.2) { f, a in if [3, 75, 147].contains(f) { a.handle(.mechDash(at(60, 6), own: false)) } }, distance: 60)
        save("repeat_own_plasma_x4", render(seconds: 2.0) { f, a in if [3, 33, 63, 93].contains(f) { a.handle(.plasma(.zero, own: true)) } }, distance: nil)

        // MARK: sharing voices, and the whole mix

        // Another SYLVARA's two-second charge (the warning) 60 m off, alone, then with your own cannon firing half a second
        // into it, and with another mech's cannon 30 m off on the other side: it had shared ten voices with them, each
        // round cutting off whatever the oldest was playing.
        print("== voices shared, and the whole mix ==")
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
        // A pilot under fire while firing: their cannon (spun up), the hull struck every 0.25 s with the armour low (its
        // alarm sounding), a rocket's blow on it, and a rocket going off 15 m away. Is the sum over full scale?
        save("mix_pilot_under_fire", render(seconds: 2.4) { f, a in
            a.setMechAmbience(cockpit(standardFeet, low: true, spin: f >= 3 && f < 93 ? 1 : 0, power: 1), dt: Float(frame))
            if f >= 3 && f < 93 && (f - 3) % 5 == 0 { a.handle(.mechCannon(.zero, own: true)) }
            if f >= 10 && f < 100 && (f - 10) % 15 == 0 { a.handle(.mechHit(damage: 60, low: true)) }
            if f == 40 { a.handle(.grenadeBlast(at(15, 1))) }
            if f == 41 { a.handle(.mechHit(damage: 900, low: true)) }
        }, distance: nil, note: "peak over 0 dBFS clips at the speakers")

        // SYLVARA's jets held for 4.4 s 40 m off and as its own pilot: as main had them (a dash's roar, softer, every
        // 1.1 s), and as the loop, lifting and gliding.
        print("== SYLVARA's jets ==")
        let jetAt = at(40, 8)
        func jet(_ own: Bool, thrust: Float) -> MechAmbience {
            MechAmbience(jets: [MechAmbience.Jet(id: 1, pos: own ? ear + sylvaraFeet + float3(0, 6, 0) : jetAt, own: own, thrust: thrust, fuel: 0.8, airspeed: 18)])
        }
        save("jets_pulsed_as_before_40m", render(seconds: 4.4) { f, a in if f % 66 == 3 { a.handle(.sylvaraJet(jetAt, own: false, burst: false)) } }, distance: 40)
        save("jets_loop_lifting_40m", render(seconds: 4.4) { f, a in a.setMechAmbience(jet(false, thrust: 1), dt: Float(frame)) }, distance: 40)
        save("jets_loop_gliding_40m", render(seconds: 4.4) { f, a in a.setMechAmbience(jet(false, thrust: 0), dt: Float(frame)) }, distance: 40)
        save("jets_pulsed_as_before_own", render(seconds: 4.4) { f, a in if f % 66 == 3 { a.handle(.sylvaraJet(.zero, own: true, burst: false)) } }, distance: nil)
        save("jets_loop_lifting_own", render(seconds: 4.4) { f, a in a.setMechAmbience(jet(true, thrust: 1), dt: Float(frame)) }, distance: nil)
        save("jets_loop_sputtering_own", render(seconds: 4.4) { f, a in
            var j = jet(true, thrust: 1)
            j.jets[0].fuel = 0.08
            a.setMechAmbience(j, dt: Float(frame))
        }, distance: nil, note: "the last of its fuel")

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
        var takes: [String: Stereo] = [:]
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
                a.setMechAmbience(game.mechAmbience(dt: dt), dt: dt)
                let out = a.renderStereo(seconds: frame)
                l += out.left
                rr += out.right
                t += dt
            }
            audio = nil
            takes[name] = (l, rr)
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

        // Another's salvo from 60 m, and yours.
        clear()
        _ = mech(.standard, at: street.p, pilot: mate)
        scene("other_rocket_salvo_60m", seconds: 3, note: "a salvo of four down the street, from 60 m to the side", listener: { beside(0, 60) },
              mine: { _ in nil }, theirs: { t in var c = UserCmd(yaw: street.yaw, pitch: 0); c.grenade = t > 0.3 && t < 0.35; return c })
        clear()
        let launcher = mech(.standard, at: street.p, pilot: me)
        scene("own_rocket_salvo", seconds: 3, note: "a salvo of four down the street", listener: { pilotEar(launcher, me) },
              mine: { t in var c = UserCmd(yaw: street.yaw, pitch: 0); c.grenade = t > 0.3 && t < 0.35; return c }, theirs: { _ in nil })

        // Coming down off a height: yours, 8 m up, and another's from 40 m.
        clear()
        let faller = mech(.standard, at: street.p, pilot: me)
        faller.pos.y += 8
        scene("own_mech_fall_8m_land", seconds: 3, note: "let go 8 m up", listener: { pilotEar(faller, me) }, mine: { _ in nil }, theirs: { _ in nil })
        clear()
        let otherFaller = mech(.anvil, at: street.p, pilot: mate)
        otherFaller.pos.y += 8
        scene("other_anvil_fall_8m_land_40m", seconds: 3, note: "another's ANVIL, let go 8 m up, from 40 m", listener: { beside(0, 40) },
              mine: { _ in nil }, theirs: { _ in UserCmd(yaw: street.yaw, pitch: 0) })

        // The cockpit: climbing in, powering up, turning, the cannon spinning up and firing and down, the armour going
        // low, and climbing out.
        clear()
        game.mechSerial += 1
        let cab = Mech(id: game.mechSerial, owner: me.id, squad: me.squad, at: ground(street.p), yaw: street.yaw, kind: .standard)
        cab.dropT = 0
        cab.features = .all
        cab.health = cab.maxHealth
        game.mechs.append(cab)
        put(me, street.p + across * (cab.spec.radius + 1.5))
        var boarded = false
        scene("own_cockpit_board_turn_fire_low_leave", seconds: 8.5,
              note: "in at 0.3 s, turn 1.6-2.6 s, fire 3-4.4 s, armour low 5-6.5 s, out at 7 s",
              listener: { boarded ? pilotEar(cab, me) : (me.eye, viewForward(yaw: me.yaw, pitch: 0)) },
              mine: { t in
                  if t >= 0.3 && !boarded {
                      game.boardMech(me, cab)
                      boarded = true
                  }
                  cab.health = t > 5 && t < 6.5 ? cab.maxHealth * 0.2 : cab.maxHealth
                  let turn: Float = t > 1.6 && t < 2.6 ? (t - 1.6) * 2.4 : t >= 2.6 ? 2.4 : 0
                  var c = UserCmd(yaw: street.yaw + turn, pitch: 0)
                  c.fire = t > 3 && t < 4.4
                  c.use = t > 7 && t < 7.1
                  return c
              }, theirs: { _ in nil })

        // Wrecked (`MechStates.swift`): another's, walking 60 m off, its power dying, its hull coming down and going up;
        // and yours, from the cockpit and then thrown clear.
        clear()
        let doomed = mech(.standard, at: street.p - dir * 6, pilot: mate)
        scene("other_mech_wrecked_60m", seconds: 4.5, note: "walking, wrecked at 1 s: power down, crunch at 1.8 s, blows up at 2.3 s",
              listener: { beside(0, 60) },
              mine: { t in
                  if abs(t - 1) < 0.5 * Float(frame), game.mechs.contains(where: { $0 === doomed }) {
                      game.damageMech(doomed, doomed.health + 1, by: nil, at: doomed.pos + float3(0, doomed.spec.hipHeight, 0) + dir * doomed.spec.radius)
                  }
                  return nil
              }, theirs: { t in var c = UserCmd(yaw: street.yaw, pitch: 0); c.forward = t < 1 ? 1 : 0; return c })
        clear()
        let ownWreck = mech(.standard, at: street.p, pilot: me)
        scene("own_mech_wrecked", seconds: 4.5, note: "wrecked at 1 s, thrown clear: from the cockpit, then where you are",
              listener: { me.mechID != nil ? pilotEar(ownWreck, me) : (me.eye, viewForward(yaw: street.yaw, pitch: 0)) },
              mine: { t in
                  if abs(t - 1) < 0.5 * Float(frame), game.mechs.contains(where: { $0 === ownWreck }) {
                      game.damageMech(ownWreck, ownWreck.health + 1, by: nil, at: ownWreck.pos + float3(0, ownWreck.spec.hipHeight, 0) + dir * ownWreck.spec.radius)
                  }
                  return UserCmd(yaw: street.yaw, pitch: 0)
              }, theirs: { _ in nil })

        // Kneeling and rising (`MechStates.swift`): another's, 30 m off, standing empty (knelt), climbed into at 0.5 s
        // (it rises), and out again at 3 s (it kneels).
        clear()
        game.mechSerial += 1
        let kneeler = Mech(id: game.mechSerial, owner: mate.id, squad: mate.squad, at: ground(street.p), yaw: street.yaw, kind: .standard)
        kneeler.dropT = 0
        kneeler.features = .all
        kneeler.health = kneeler.maxHealth
        game.mechs.append(kneeler)
        put(mate, street.p + across * (kneeler.spec.radius + 1.5))
        scene("other_mech_rise_and_kneel_30m", seconds: 5, note: "knelt empty; climbed into at 0.5 s, it rises; out at 3 s, it kneels",
              listener: { beside(0, 30) },
              mine: { t in
                  if abs(t - 0.5) < 0.5 * Float(frame) { game.boardMech(mate, kneeler); otherPilot = mate }
                  if abs(t - 3) < 0.5 * Float(frame), mate.mechID == kneeler.id { game.leaveMech(mate, kneeler, ejected: false); otherPilot = nil }
                  return nil
              }, theirs: { _ in UserCmd(yaw: street.yaw, pitch: 0) })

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

        // MARK: one to listen to

        // The mechs' sounds back to back, a second of quiet between: your own walking, running and dashing; another
        // walking past; your cannon; another's rockets from 60 m; coming down off a height; your sword.
        var demoL: [Float] = [], demoR: [Float] = []
        var marks: [String] = []
        let gap = [Float](repeating: 0, count: Int(AudioSystem.sampleRate))
        for (name, label) in [("own_mech_walk_run_dash", "your mech: walk, run, dash"), ("other_mech_walks_past_30m", "another mech walking past 30 m off"),
                              ("own_cannon_burst_2s", "your cannon, 2 s"), ("other_rocket_salvo_60m", "another's rocket salvo, 60 m"),
                              ("own_mech_fall_8m_land", "your mech dropping 8 m and landing"), ("own_sword_swing", "your sword: the swing and the strike"),
                              ("other_mech_wrecked_60m", "another mech wrecked 60 m off"), ("other_mech_rise_and_kneel_30m", "another's rising and kneeling, 30 m")] {
            guard let take = takes[name] else { continue }
            marks.append(String(format: "%6.2f s  %@", Double(demoL.count) / AudioSystem.sampleRate, label))
            demoL += take.l + gap
            demoR += take.r + gap
        }
        if !demoL.isEmpty {
            AudioSystem.writeWAV(left: demoL, right: demoR, to: URL(fileURLWithPath: directory).appendingPathComponent("demo_mech_sounds.wav"))
            marks.append(String(format: "%6.2f s  end", Double(demoL.count) / AudioSystem.sampleRate))
            try? marks.joined(separator: "\n").write(toFile: directory + "/demo_timestamps.txt", atomically: true, encoding: .utf8)
            print("demo_mech_sounds.wav:\n" + marks.joined(separator: "\n"))
        }
        finish()
    }
}
