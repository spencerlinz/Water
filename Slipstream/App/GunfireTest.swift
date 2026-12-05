import Foundation
import simd

/// `--gunfire-test [--wav <dir>]`: how gunfire sounds in a busy royale, rendered offline (nothing reaches the speakers).
///
/// - Direction: one AK shot 12 m to the right, then to the left, then with the listener turned to face it. The ear on
///   the shot's side has to be clearly louder over its first 60 ms, the part of a shot you place it by.
/// - Wash: ten seconds of a royale's worth of fights at 20, 60, 200, 450, 900 and 2000 m. Gunfire should come in
///   distinct shots with gaps between them, not a constant roar: the spread between loud and quiet moments, and how
///   much of the time is near the top.
/// - Distance: the fights 200 m and further off, together, against one burst 25 m away. Far fights should sit well
///   under a near one, not pile up to match it.
/// - Weight: one FAL shot against the M4's, the M249's and the AK's: the FAL's full-power 7.62 has the most low end and
///   rings the longest.
/// With `--wav`, writes the renders as stereo WAVs to listen to.
enum GunfireTest {
    static func run(wavDirectory: String?) -> Bool {
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String) {
            print("\(ok ? "PASS" : "FAIL")  \(name)  \(detail)")
            if !ok { failures += 1 }
        }
        func db(_ v: Double) -> Double { 10 * log10(Swift.max(v, 1e-14)) }
        let frame = 1.0 / 60

        /// A scene played a frame at a time: `events(frameIndex, audio)` makes its sounds.
        func render(seconds: Double, facing: float3 = float3(0, 0, -1), _ events: (Int, AudioSystem) -> Void) -> (l: [Float], r: [Float]) {
            let audio = AudioSystem(offline: true)
            var l: [Float] = [], r: [Float] = []
            for f in 0..<Int(seconds / frame) {
                audio.setListener(position: .zero, forward: facing, dt: Float(frame))
                events(f, audio)
                let out = audio.renderStereo(seconds: frame)
                l += out.left
                r += out.right
            }
            return (l, r)
        }
        // The dropship: six seconds aboard, then the jump, the ship flying on at 60 m/s.
        if wavDirectory != nil {
            let ship = render(seconds: 14) { f, a in
                let t: Float = Float(f) * Float(frame)
                let aboard: Bool = t < 6
                let away: Float = Swift.max(t - 6, 0) * 60 + 8
                let at = float3(0, 4, -away)
                a.setDropship(aboard: aboard, ship: at, dt: Float(frame))
            }
            write("dropship", ship)
        }
        func energy(_ a: ArraySlice<Float>) -> Double { a.reduce(0) { $0 + Double($1 * $1) } / Double(Swift.max(a.count, 1)) }
        func onset(_ s: (l: [Float], r: [Float])) -> Int? {
            s.l.indices.first { abs(s.l[$0]) > 1e-3 || abs(s.r[$0]) > 1e-3 }
        }
        func write(_ name: String, _ s: (l: [Float], r: [Float])) {
            guard let dir = wavDirectory else { return }
            AudioSystem.writeWAV(left: s.l, right: s.r, to: URL(fileURLWithPath: dir).appendingPathComponent(name + ".wav"))
        }

        // Direction: how the two ears differ over the first 60 ms of a shot. The ear nearer it hears it first (by up
        // to about 0.7 ms) and, in its highs, louder: the head shadows the far ear.
        func ears(_ at: float3, facing: float3 = float3(0, 0, -1), sound: GameSound? = nil) -> (level: Double, highs: Double, lead: Double) {
            let s = render(seconds: 0.8, facing: facing) { f, a in if f == 3 { a.handle(sound ?? .shot(.rifle, at - float3(0, 1.4, 0), own: false)) } }
            guard let o = onset(s) else { return (0, 0, 0) }
            let n = Int(0.06 * AudioSystem.sampleRate)
            let a = Swift.max(o - 64, 1), e = Swift.min(o + n, s.l.count)
            let level = db(energy(s.r[a..<e])) - db(energy(s.l[a..<e]))
            let hl = (a..<e).map { s.l[$0] - s.l[$0 - 1] }, hr = (a..<e).map { s.r[$0] - s.r[$0 - 1] }
            let highs = db(energy(hr[...])) - db(energy(hl[...]))
            // The lag (in samples, within 1 ms) that best lines the left ear up with the right: positive when the
            // right hears it first.
            var best = 0, bestSum = -Double.infinity
            let maxLag = Int(0.001 * AudioSystem.sampleRate)
            for lag in -maxLag...maxLag {
                var sum = 0.0
                for i in Swift.max(0, -lag)..<Swift.min(hl.count, hl.count - lag) { sum += Double(hr[i] * hl[i + lag]) }
                if sum > bestSum { bestSum = sum; best = lag }
            }
            return (level, highs, Double(best) / AudioSystem.sampleRate * 1000)
        }
        let right = ears(float3(12, 1.4, 0)), left = ears(float3(-12, 1.4, 0)), ahead = ears(float3(12, 1.4, 0), facing: float3(1, 0, 0))
        for (name, e) in [("right", right), ("left", left), ("ahead", ahead)] {
            print(String(format: "      shot %@: right ear %+.1f dB overall, %+.1f dB in the highs, heard %+.2f ms sooner", name, e.level, e.highs, e.lead))
        }
        check("a shot to the right: the right ear hears it first and its highs louder", right.lead > 0.3 && right.highs > 6, String(format: "%+.2f ms, %+.1f dB", right.lead, right.highs))
        check("a shot to the left: the left ear hears it first and its highs louder", left.lead < -0.3 && left.highs < -6, String(format: "%+.2f ms, %+.1f dB", left.lead, left.highs))
        check("turned to face it, it's in the middle", abs(ahead.highs) < 3 && abs(ahead.lead) < 0.15, String(format: "%+.2f ms, %+.1f dB", ahead.lead, ahead.highs))
        // Plainly from one side with your eyes shut, on speakers as well as headphones: the whole shot, its lows and
        // all, louder in the near ear, not only its highs (`AudioSystem.panned`).
        check("a shot to one side is plainly louder on that side, lows and all", right.level > 6 && left.level < -6,
              String(format: "%+.1f dB right, %+.1f dB left", right.level, left.level))

        // A blast: as loud as its distance leaves it. One across the map is a far thud, not one beside you.
        func blast(_ d: Float) -> Double {
            let s = render(seconds: 1.5) { f, a in if f == 2 { a.handle(.explosion(float3(0, 0, -d))) } }
            return db(energy(s.l[...]) + energy(s.r[...]))
        }
        let blastNear = blast(10), blastFar = blast(300)
        check("a blast 300 m off is far quieter than one 10 m off", blastNear - blastFar > 20, String(format: "%.1f dB quieter", blastNear - blastFar))
        // A mech's dash and cannon: their own sounds, and from the side they are on.
        let dash = ears(float3(14, 1.4, 0), sound: .mechDash(float3(14, 1.4, 0), own: false))
        let cannon = ears(float3(-30, 1.4, 0), sound: .mechCannon(float3(-30, 1.4, 0), own: false))
        check("a mech dashing to the right is heard on the right, its cannon to the left on the left", dash.level > 4 && cannon.level < -4,
              String(format: "dash %+.1f dB, cannon %+.1f dB", dash.level, cannon.level))
        // SYLVARA's jets: a dash's roar, softer, heard all the time it flies (`.sylvaraJet`): about 6 dB under a dash as
        // they hold it up, 3 dB as they light; its own pilot's too.
        func loud(_ sound: GameSound) -> Double {
            let s = render(seconds: 1.5) { f, a in if f == 2 { a.handle(sound) } }
            return db(energy(s.l[...]) + energy(s.r[...]))
        }
        let jetAt = float3(0, 1.4, -40)
        let dashLoud = loud(.mechDash(jetAt, own: false)), holdLoud = loud(.sylvaraJet(jetAt, own: false, burst: false))
        let lightLoud = loud(.sylvaraJet(jetAt, own: false, burst: true))
        let ownDash = loud(.mechDash(jetAt, own: true)), ownHold = loud(.sylvaraJet(jetAt, own: true, burst: false))
        check("SYLVARA's jets are softer than a dash: about 6 dB as they hold it up, 3 dB as they light, for its pilot too",
              dashLoud - holdLoud > 4.5 && dashLoud - holdLoud < 8 && dashLoud - lightLoud > 2 && dashLoud - lightLoud < 4.5 && ownDash - ownHold > 4.5,
              String(format: "%.1f, %.1f and %.1f dB under", dashLoud - holdLoud, dashLoud - lightLoud, ownDash - ownHold))
        // Held up, in the game they are a loop (`AudioSystem.setMechAmbience`) following the thrust: over 4.4 s no louder
        // than those softer roars every 1.1 s were (the user found the jets too loud), and quieter gliding than lifting.
        func held(thrust: Float, own: Bool) -> Double {
            let jet = MechAmbience.Jet(id: 1, pos: own ? float3(0, 1.4, -2) : jetAt, own: own, thrust: thrust, fuel: 0.8, airspeed: 18)
            let s = render(seconds: 4.4) { _, a in a.setMechAmbience(MechAmbience(jets: [jet]), dt: Float(frame)) }
            return db(energy(s.l[...]) + energy(s.r[...]))
        }
        func pulsed(own: Bool) -> Double {
            let s = render(seconds: 4.4) { f, a in if f % 66 == 3 { a.handle(.sylvaraJet(own ? .zero : jetAt, own: own, burst: false)) } }
            return db(energy(s.l[...]) + energy(s.r[...]))
        }
        let lifting = held(thrust: 1, own: false), gliding = held(thrust: 0, own: false), ownLifting = held(thrust: 1, own: true)
        let pulses = pulsed(own: false), ownPulses = pulsed(own: true)
        check("SYLVARA's jets held are a loop no louder than they were pulsed, and quieter gliding",
              lifting <= pulses + 0.5 && ownLifting <= ownPulses + 0.5 && gliding < lifting - 3,
              String(format: "lifting %+.1f dB and its pilot's %+.1f dB against the pulses; gliding %.1f dB under lifting",
                     lifting - pulses, ownLifting - ownPulses, lifting - gliding))

        // The FAL's full-power 7.62 against the 5.56s and the AK's 7.62 short: one shot each from 15 m, as heard. The FAL
        // has to be the heaviest: the most energy in its lows (under about 150 Hz), and the longest ring before it has
        // fallen 35 dB.
        func report(_ kind: WeaponKind) -> (lows: Double, ring: Double) {
            var lows = 0.0, ring = 0.0
            // Each shot is a fresh take with its own noise: ten of each, averaged, so one take's noise can't flip it.
            let takes = 10
            for _ in 0..<takes {
                let s = render(seconds: 1.0) { f, a in if f == 2 { a.handle(.shot(kind, float3(0, 0, -15), own: false)) } }
                var lp = 0.0, sum = 0.0
                for x in s.l { lp += (Double(x) - lp) * 0.021; sum += lp * lp }
                lows += db(sum) / Double(takes)
                let n = Int(0.01 * AudioSystem.sampleRate)
                let levels = stride(from: 0, to: s.l.count - n, by: n).map { db(energy(s.l[$0..<($0 + n)])) }
                let peak = levels.max() ?? 0
                ring += Double(levels.lastIndex { $0 > peak - 35 } ?? 0) * 0.01 / Double(takes)
            }
            return (lows, ring)
        }
        let fal = report(.fal), m4 = report(.carbine), saw = report(.machineGun), ak = report(.rifle)
        print(String(format: "      one shot at 15 m: lows FAL %.1f, M4 %.1f, M249 %.1f, AK %.1f dB; ringing FAL %.2f, M4 %.2f, M249 %.2f, AK %.2f s",
                     fal.lows, m4.lows, saw.lows, ak.lows, fal.ring, m4.ring, saw.ring, ak.ring))
        check("the FAL's report is heavier than the 5.56 guns': more low end and a longer ring",
              fal.lows > m4.lows + 3 && fal.lows > saw.lows + 2 && fal.ring > m4.ring && fal.ring > saw.ring,
              String(format: "%+.1f dB over the M4, %+.1f over the M249", fal.lows - m4.lows, fal.lows - saw.lows))
        // Against the AK the lows are close (both are deep); the FAL's full-power round rings on clearly longer.
        check("and heavier than the AK's shorter round: as much low end, and a longer ring", fal.lows > ak.lows - 0.5 && fal.ring > ak.ring + 0.05,
              String(format: "%+.1f dB, %+.2f s", fal.lows - ak.lows, fal.ring - ak.ring))

        // A royale's fights: two shooters each, in bursts, from all round. A fixed sequence, the same every run.
        var seed: UInt64 = 12345
        func rnd() -> Float {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Float(seed >> 40) / Float(1 << 24)
        }
        struct Shooter { var pos: float3; var kind: WeaponKind; var interval: Float; var burstLeft: Float; var pause: Float; var next: Float }
        func fights(_ distances: [Float]) -> [Shooter] {
            let kinds: [WeaponKind] = [.rifle, .carbine, .smg, .machineGun, .marksman, .heavyPistol]
            let intervals: [Float] = [0.1, 0.085, 0.075, 0.09, 0.45, 0.35]
            var out: [Shooter] = []
            for (k, d) in distances.enumerated() {
                let a = Float(k) * 2.1 + 0.4
                for side in 0..<2 {
                    let p = float3(cos(a), 0, sin(a)) * d + float3(Float(side) * 18 - 9, 1.4, Float(side) * 7)
                    let w = (k * 2 + side) % kinds.count
                    out.append(Shooter(pos: p, kind: kinds[w], interval: intervals[w], burstLeft: 0, pause: rnd() * 1.2, next: 0))
                }
            }
            return out
        }
        func battle(_ distances: [Float], seconds: Double = 10, extra: ((Int, AudioSystem) -> Void)? = nil) -> (l: [Float], r: [Float]) {
            seed = 12345
            var shooters = fights(distances)
            return render(seconds: seconds) { f, audio in
                let t = Float(Double(f) * frame)
                for i in shooters.indices {
                    if shooters[i].pause > 0 {
                        shooters[i].pause -= Float(frame)
                        if shooters[i].pause <= 0 { shooters[i].burstLeft = 0.3 + rnd() * 0.9 }
                        continue
                    }
                    if t >= shooters[i].next {
                        audio.handle(.shot(shooters[i].kind, shooters[i].pos - float3(0, 1.4, 0), own: false))
                        shooters[i].next = t + shooters[i].interval
                    }
                    shooters[i].burstLeft -= Float(frame)
                    if shooters[i].burstLeft <= 0 { shooters[i].pause = 0.4 + rnd() * 1.4 }
                }
                extra?(f, audio)
            }
        }
        func windows(_ s: (l: [Float], r: [Float])) -> [Double] {
            let n = Int(0.01 * AudioSystem.sampleRate)
            return stride(from: 0, to: s.l.count - n, by: n).map { db((energy(s.l[$0..<($0 + n)]) + energy(s.r[$0..<($0 + n)])) / 2) }
        }
        func percentile(_ v: [Double], _ p: Double) -> Double {
            let s = v.sorted()
            return s[Swift.min(s.count - 1, Int(Double(s.count) * p))]
        }

        let all = battle([20, 60, 200, 450, 900, 2000])
        write("battle", all)
        let w = Array(windows(all).dropFirst(100))   // after the first second, once every fight has started
        let p95 = percentile(w, 0.95), p10 = percentile(w, 0.1)
        let nearTop = Double(w.filter { $0 > p95 - 10 }.count) / Double(w.count)
        print(String(format: "      battle: loud moments %.1f dB, quiet moments %.1f dB, %.0f%% of the time within 10 dB of the loud ones", p95, p10, nearTop * 100))
        // Before the overhaul this was 5.5 dB: a roar that never let up.
        check("gunfire comes in distinct shots, not a roar", p95 - p10 > 18, String(format: "%.1f dB between loud and quiet", p95 - p10))

        // One shot every half second from 15 m to the right, in the middle of all that: over the 110 ms after each is
        // fired, are its highs still clearly louder in the right ear? Before the overhaul the battle buried them.
        let target = float3(15, 0, 0)
        let shotFrames = Array(stride(from: 90, to: 570, by: 30))
        let marked = battle([20, 60, 200, 450, 900, 2000], extra: { f, a in if shotFrames.contains(f) { a.handle(.shot(.rifle, target, own: false)) } })
        write("battle_with_shot_to_the_right", marked)
        let span = Int(0.11 * AudioSystem.sampleRate), perFrame = Int(frame * AudioSystem.sampleRate)
        var lr = 0.0, ll = 0.0
        for f in shotFrames {
            let a = f * perFrame + 1, e = Swift.min(a + span, marked.l.count)
            for i in a..<e {
                let dl = Double(marked.l[i] - marked.l[i - 1]), dr = Double(marked.r[i] - marked.r[i - 1])
                ll += dl * dl
                lr += dr * dr
            }
        }
        let inBattle = db(lr) - db(ll)
        check("in the battle, the shot to the right still sounds from the right", inBattle > 6, String(format: "right ear %+.1f dB in the highs", inBattle))

        let far = battle([200, 450, 900, 2000], seconds: 6)
        write("far_fights", far)
        let near = render(seconds: 1.5) { f, a in if f % 6 == 0 && f < 36 { a.handle(.shot(.rifle, float3(25, 0, 0), own: false)) } }
        write("one_burst_25m", near)
        let farLevel = db(energy(far.l[...]) + energy(far.r[...]))
        let nearLevel = db(energy(near.l[0..<Int(0.6 * AudioSystem.sampleRate)]) + energy(near.r[0..<Int(0.6 * AudioSystem.sampleRate)]))
        check("far fights together sit well under one burst 25 m away", nearLevel - farLevel > 12, String(format: "burst %.1f dB, far fights %.1f dB", nearLevel, farLevel))

        print(failures == 0 ? "ALL GUNFIRE CHECKS PASSED" : "\(failures) FAILED")
        return failures == 0
    }
}
