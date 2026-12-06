import AVFoundation
import simd

/// Zombie mode's sound, made here like the rest of the game's (nothing taken from anywhere): the dead's voices, each
/// kind its own (rotters' moans, runners' rasps and shrieks, brutes' bellows, lurkers' hisses and clicks), their snarls
/// as they swipe and last breaths as they go down, their footfalls (a shuffle, a dragged leg, a runner's pounding, a
/// brute's thud) and their claws landing; and the night itself: wind in the pines and crickets, an owl now and then,
/// the lodge's fire crackling where it is, a low drone while a wave is on, and a horn as one comes and a tone as one is
/// put down. The dead's sounds have voices of their own (`voices`), so a wave of them can't take the gunfire's.
///
/// A voice is a glottal pulse (a Rosenberg pulse's slope), its period wavering and now and then doubled for a growl,
/// with breath, through three or four formant resonators that move from one vowel to another as it goes, driven a
/// little into distortion. Each sound's loudness is in the sound itself, so a voice's volume never changes.
final class ZombieAudioKit {
    var voices: [(node: AVAudioPlayerNode, pan: AVAudioPlayerNode)] = []
    var ends: [Double] = []
    var heard: [Float] = []
    var next = 0
    /// By kind (`ZombieKind`'s raw value) and cry (`ZombieCry`'s): a few takes of each.
    var cries: [[[AVAudioPCMBuffer]]] = []
    var steps: [[AVAudioPCMBuffer]] = []
    var drags: [AVAudioPCMBuffer] = []
    var claws: [AVAudioPCMBuffer] = []
    var owls: [AVAudioPCMBuffer] = []
    var waveStart: AVAudioPCMBuffer?
    var waveDone: AVAudioPCMBuffer?
    var bed: AVAudioPCMBuffer?
    var fire: AVAudioPCMBuffer?
    var drone: AVAudioPCMBuffer?
    /// The night's loops (the wind and crickets, the drone; both ears), the fire (placed), and the stings.
    var bedNode: AVAudioPlayerNode?
    var droneNode: AVAudioPlayerNode?
    var fireNode: AVAudioPlayerNode?
    var stingNode: AVAudioPlayerNode?
    var loopsStarted = false
    var levels: [Float] = [0, 0, 0]
    var owlT: Float = 12

    var nodes: [AVAudioPlayerNode] {
        voices.flatMap { [$0.node, $0.pan] } + [bedNode, droneNode, fireNode, stingNode].compactMap { $0 }
    }
}

extension AudioSystem {
    static let zombieVoiceCount = 14

    // MARK: playing

    /// Each frame: whether a zombie night is being played, where the lodge's fire is, and whether a wave is on.
    func setZombieNight(on: Bool, fire: float3?, wave: Bool, dt: Float) {
        let z = zombieKit
        guard running, z.bedNode != nil else { return }
        let targets: [Float] = [on ? 1 : 0, on && fire != nil ? 1 : 0, on && wave ? 1 : 0]
        for i in 0..<3 {
            let rate: Float = targets[i] > z.levels[i] ? (i == 2 ? 0.5 : 0.8) : (i == 2 ? 0.25 : 1.5)
            z.levels[i] += (targets[i] - z.levels[i]) * Swift.min(1, dt * rate * 2)
            if targets[i] == 0 && z.levels[i] < 0.002 { z.levels[i] = 0 }
        }
        z.bedNode?.volume = z.levels[0] * 0.5
        z.droneNode?.volume = z.levels[2] * 0.42
        if let f = fire, let n = z.fireNode {
            n.position = AVAudio3DPoint(x: f.x, y: f.y, z: f.z)
            n.volume = z.levels[1] * 0.9
        } else {
            z.fireNode?.volume = 0
        }
        // An owl, somewhere off in the trees.
        if on {
            z.owlT -= dt
            if z.owlT <= 0, let b = z.owls.randomElement() {
                z.owlT = Float.random(in: 28...65)
                let a = Float.random(in: 0..<(2 * .pi))
                let at = listener + float3(cos(a), 0, sin(a)) * Float.random(in: 55...110) + float3(0, 14, 0)
                playZombie(b, at: at, range: 400)
            }
        } else {
            z.owlT = 12
        }
    }

    func handleZombie(_ e: GameSound) {
        let z = zombieKit
        switch e {
        case let .zombie(cry, p, kind, take):
            guard kind < z.cries.count, cry.rawValue < z.cries[kind].count else { return }
            let takes = z.cries[kind][cry.rawValue]
            guard !takes.isEmpty else { return }
            playZombie(takes[take % takes.count], at: p + float3(0, 1.5, 0), range: Game.zombieCryRange + 10)
        case let .zombieStep(p, kind, drag):
            let set = drag ? z.drags : (kind < z.steps.count ? z.steps[kind] : [])
            guard let b = set.randomElement() else { return }
            playZombie(b, at: p + float3(0, 0.1, 0), range: Game.zombieStepRange + 4)
        case let .zombieClaw(p, own):
            guard let b = z.claws.randomElement() else { return }
            if own { play2D(b, volume: 0.9) } else { playZombie(b, at: p, range: 40) }
        case let .zombieWave(coming):
            guard let b = coming ? z.waveStart : z.waveDone, let n = z.stingNode else { return }
            start(n, b)
        default:
            break
        }
    }

    /// On one of the dead's own voices: one that has finished if there is one, else the one whose sound is the furthest
    /// off, if further than this one. Placed and panned, as `play3D` does.
    private func playZombie(_ b: AVAudioPCMBuffer, at p: float3, range: Float) {
        let z = zombieKit
        guard running, !z.voices.isEmpty else { return }
        let d = length(p - listener)
        guard d < range else { return }
        var k = z.voices.indices.first { z.ends[$0] <= clock }
        if k == nil, let far = z.voices.indices.max(by: { z.heard[$0] < z.heard[$1] }), z.heard[far] > d { k = far }
        guard let i = k else { return }
        let v = z.voices[i]
        v.node.position = AVAudio3DPoint(x: p.x, y: p.y, z: p.z)
        v.pan.position = v.node.position
        let reverb: Float = d < 40 ? 0.18 : d < 150 ? 0.08 : 0.02
        v.node.reverbBlend = reverb
        v.pan.reverbBlend = reverb
        start(v.node, b)
        start(v.pan, b)
        z.ends[i] = clock + Double(b.frameLength) / AudioSystem.sampleRate
        z.heard[i] = d
    }

    /// The loops, once the engine runs (`startLoops`).
    func startZombieLoops() {
        let z = zombieKit
        guard !z.loopsStarted else { return }
        z.loopsStarted = true
        for (n, b) in [(z.bedNode, z.bed), (z.droneNode, z.drone), (z.fireNode, z.fire)] {
            guard let n, let b else { continue }
            n.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
        }
    }

    // MARK: making them

    /// The voices and every sound, once.
    func buildZombieAudio() {
        let z = zombieKit
        let out = engine.mainMixerNode
        func placed(_ algorithm: AVAudio3DMixingRenderingAlgorithm) -> AVAudioPlayerNode {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: environment, format: format)
            n.renderingAlgorithm = algorithm
            return n
        }
        for _ in 0..<AudioSystem.zombieVoiceCount {
            let node = placed(.HRTFHQ)
            node.volume = AudioSystem.placedShare
            let pan = placed(.equalPowerPanning)
            pan.volume = AudioSystem.panShare
            z.voices.append((node, pan))
        }
        z.ends = z.voices.map { _ in -10 }
        z.heard = z.voices.map { _ in 0 }
        func flatNode() -> AVAudioPlayerNode {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: out, format: format)
            return n
        }
        z.bedNode = flatNode()
        z.bedNode?.volume = 0
        z.droneNode = flatNode()
        z.droneNode?.volume = 0
        z.stingNode = flatNode()
        z.stingNode?.volume = 0.8
        let fire = placed(.HRTFHQ)
        fire.reverbBlend = 0.1
        fire.volume = 0
        z.fireNode = fire

        var rng = SeededRandom(seed: 0x2_0B1E_5A0D)
        z.cries = ZombieKind.allCases.map { kind in
            [ZombieCry.groan, .snarl, .shriek, .death].map { cry in
                (0..<(cry == .groan ? 5 : 3)).map { _ in zombieCry(kind, cry, &rng) }
            }
        }
        z.steps = ZombieKind.allCases.map { kind in (0..<4).map { _ in zombieStep(kind, &rng) } }
        z.drags = (0..<3).map { _ in zombieDrag(&rng) }
        z.claws = (0..<3).map { _ in zombieClawSound(&rng) }
        z.owls = (0..<2).map { _ in owl(&rng) }
        z.waveStart = waveHorn(&rng)
        z.waveDone = waveClearedTone()
        z.bed = nightBed(&rng)
        z.fire = campfire(&rng)
        z.drone = waveDrone(&rng)
    }

    /// Samples into a buffer, its loudest at `peak`, faded at both ends.
    private func zbuffer(_ s: [Float], peak: Float) -> AVAudioPCMBuffer {
        let n = s.count
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Swift.max(n, 1)))!
        b.frameLength = AVAudioFrameCount(n)
        let d = b.floatChannelData![0]
        let top = s.reduce(0) { Swift.max($0, abs($1)) }
        let k = top > 0 ? peak / top : 0
        let fadeIn = Swift.min(64, n), fadeOut = Swift.min(900, n)
        for i in 0..<n {
            var g = k
            if i < fadeIn { g *= Float(i) / Float(fadeIn) }
            if i >= n - fadeOut { g *= Float(n - 1 - i) / Float(fadeOut) }
            d[i] = s[i] * g
        }
        return b
    }

    /// A loop with no seam, its loudest at `peak` (`seamless`).
    private func zloop(_ seconds: Double, peak: Float, _ gen: (Double) -> Float) -> AVAudioPCMBuffer {
        normalized(seamless(seconds, gen), peak: peak)
    }

    private static let vowels: [String: (Double, Double, Double)] = [
        "oo": (310, 870, 2250), "oh": (460, 820, 2550), "uh": (620, 1050, 2400),
        "ah": (760, 1220, 2600), "ae": (680, 1700, 2450), "ee": (330, 2200, 2950), "er": (500, 1350, 1700),
    ]

    /// A voice: `seconds` long; its pitch over the way through (0..1); the vowel it moves from and to; how unsteady its
    /// pitch is, how often a period is doubled (a growl), how much breath, how hard it is driven; how loud it is over
    /// time; and a bubbling (a throat full of blood) by how much.
    private func zvoice(_ seconds: Double, pitch: (Double) -> Double, from: String, to: String, jitter: Double, growl: Double,
                        breath: Float, drive: Float, bright: Float = 0.12, bubble: Float = 0, tremolo: Double = 0,
                        envelope: (Double, Double) -> Float, _ rng: inout SeededRandom) -> [Float] {
        let fs = AudioSystem.sampleRate
        let n = Int(seconds * fs)
        var out = [Float](repeating: 0, count: n)
        var phase = 0.0, wobble = 1.0, amp: Float = 1, doubled = false
        var bp = [ZBiquad](repeating: ZBiquad(), count: 4)
        let a = AudioSystem.vowels[from]!, b = AudioSystem.vowels[to]!
        var breathLP: Float = 0, bubbleLP: Float = 0, bubbleNoise: Float = 0
        let tremRate = 4 + 3 * Double(rng.float())
        for i in 0..<n {
            let t = Double(i) / fs, u = t / seconds
            if i % 32 == 0 {
                let w = u * u * (3 - 2 * u)
                let f1 = a.0 + (b.0 - a.0) * w, f2 = a.1 + (b.1 - a.1) * w, f3 = a.2 + (b.2 - a.2) * w
                bp[0].bandpass(f1, q: 4.5)
                bp[1].bandpass(f2, q: 7)
                bp[2].bandpass(f3, q: 10)
                bp[3].bandpass(3600, q: 6)
            }
            phase += pitch(u) * wobble / fs
            if phase >= 1 {
                phase -= 1
                wobble = 1 + jitter * Double(rng.float() * 2 - 1)
                amp = 1 + 0.25 * Float(rng.float() * 2 - 1) * Float(jitter * 6)
                doubled = !doubled && Double(rng.float()) < growl
            }
            // The slope of a glottal pulse: opening slowly, snapping shut.
            let tp = 0.55, tn = 0.16
            var g: Double = 0
            if phase < tp { g = 0.5 * .pi / tp * sin(.pi * phase / tp) } else if phase < tp + tn { g = -(.pi / (2 * tn)) * sin(.pi * (phase - tp) / (2 * tn)) }
            var src = Float(g) * amp * (doubled ? 0.45 : 1)
            breathLP += (Float(rng.float() * 2 - 1) - breathLP) * 0.5
            src += breathLP * breath * 6
            var y = bp[0].run(src) + 0.55 * bp[1].run(src) + 0.28 * bp[2].run(src) + bright * bp[3].run(src)
            if bubble > 0 {
                bubbleNoise += (Float(rng.float() * 2 - 1) - bubbleNoise) * 0.004
                bubbleLP += (Swift.max(0, bubbleNoise * 40) - bubbleLP) * 0.02
                y *= 1 - bubble + bubble * Swift.min(1, bubbleLP * 3)
            }
            if tremolo > 0 { y *= Float(1 - tremolo * 0.5 * (1 + sin(2 * .pi * tremRate * t))) }
            out[i] = y * envelope(t, u)
        }
        let top = out.reduce(0) { Swift.max($0, abs($1)) }
        if top > 0 { for i in 0..<n { out[i] = tanh(out[i] / top * drive) } }
        return out
    }

    /// Breath through the teeth, with the tongue's clicks: a lurker's.
    private func zhiss(_ seconds: Double, rising: Bool, _ rng: inout SeededRandom) -> [Float] {
        let fs = AudioSystem.sampleRate
        let n = Int(seconds * fs)
        var out = [Float](repeating: 0, count: n)
        var hiss = ZBiquad(), hiss2 = ZBiquad(), click = ZBiquad()
        hiss.bandpass(rising ? 3800 : 4600, q: 1.6)
        hiss2.bandpass(2400, q: 2.5)
        click.bandpass(1900, q: 9)
        var nextClick = 0.05 + 0.08 * Double(rng.float())
        for i in 0..<n {
            let t = Double(i) / fs, u = t / seconds
            let noise = Float(rng.float() * 2 - 1)
            let env = Float(rising ? pow(u, 0.6) * (u < 0.85 ? 1 : (1 - u) / 0.15) : sin(.pi * u) * sin(.pi * u))
            var x = (hiss.run(noise) * 0.9 + hiss2.run(noise) * 0.4) * env
            var impulse: Float = 0
            if t >= nextClick {
                impulse = Float(0.6 + 0.4 * Double(rng.float()))
                nextClick = t + 0.055 + 0.07 * Double(rng.float())
            }
            x += click.run(impulse) * 2.2 * (0.4 + 0.6 * env)
            out[i] = x
        }
        return out
    }

    private func zombieCry(_ kind: ZombieKind, _ cry: ZombieCry, _ r: inout SeededRandom) -> AVAudioPCMBuffer {
        func rr(_ a: Double, _ b: Double) -> Double { a + (b - a) * Double(r.float()) }
        func swell(_ attack: Double, _ release: Double, _ seconds: Double) -> (Double, Double) -> Float {
            { t, _ in Float(Swift.min(t / attack, 1) * Swift.min(Swift.max((seconds - t) / release, 0), 1)) }
        }
        switch (kind, cry) {
        // Rotters: a long low moan, its pitch sagging; a ragged snarl; a gurgling last breath.
        case (.rotter, .groan), (.rotter, .shriek):
            let s = rr(1.1, 1.9), f = rr(92, 122), end = rr(64, 82)
            let vowel = ["oh", "uh", "er"][r.int(3)]
            return zbuffer(zvoice(s, pitch: { f + (end - f) * $0 }, from: vowel, to: ["uh", "oo", "ah"][r.int(3)], jitter: rr(0.04, 0.09),
                                  growl: rr(0.15, 0.4), breath: Float(rr(0.15, 0.3)), drive: Float(rr(1.6, 2.6)), tremolo: rr(0.1, 0.3),
                                  envelope: swell(rr(0.15, 0.3), rr(0.35, 0.6), s), &r), peak: 0.72)
        case (.rotter, .snarl):
            let s = rr(0.42, 0.6), f = rr(140, 170)
            return zbuffer(zvoice(s, pitch: { f - 40 * $0 }, from: "ah", to: "uh", jitter: 0.1, growl: 0.5, breath: 0.4, drive: 2.5, bright: 0.3,
                                  envelope: swell(0.03, 0.18, s), &r), peak: 0.56)
        case (.rotter, .death):
            let s = rr(1.2, 1.7), f = rr(95, 115)
            return zbuffer(zvoice(s, pitch: { f * pow(0.45, $0) }, from: "uh", to: "oo", jitter: 0.08, growl: 0.35, breath: 0.35, drive: 2,
                                  bubble: 0.75, envelope: { t, u in Float(Swift.min(t / 0.05, 1) * pow(1 - u, 1.4)) }, &r), peak: 0.7)
        // Runners: quick rasping breaths, a shriek as they come, a choked end.
        case (.runner, .groan):
            let s = rr(0.55, 0.85), f = rr(200, 240)
            return zbuffer(zvoice(s, pitch: { f - 50 * $0 }, from: "ae", to: "ah", jitter: 0.11, growl: 0.25, breath: 0.65, drive: 2.0, bright: 0.3,
                                  envelope: swell(0.05, 0.25, s), &r), peak: 0.66)
        case (.runner, .snarl):
            let s = rr(0.35, 0.5), f = rr(260, 300)
            return zbuffer(zvoice(s, pitch: { f - 60 * $0 }, from: "ae", to: "ah", jitter: 0.12, growl: 0.4, breath: 0.7, drive: 2.5, bright: 0.4,
                                  envelope: swell(0.02, 0.15, s), &r), peak: 0.56)
        case (.runner, .shriek):
            let s = rr(0.9, 1.25), f = rr(360, 420)
            return zbuffer(zvoice(s, pitch: { u in f * (1 - 0.32 * u) * (1 + 0.03 * sin(2 * .pi * 7 * u * s)) }, from: "ee", to: "ah",
                                  jitter: 0.08, growl: 0.3, breath: 0.6, drive: 2.1, bright: 0.4, envelope: swell(0.06, 0.4, s), &r), peak: 0.85)
        case (.runner, .death):
            let s = rr(0.7, 1.0), f = rr(200, 230)
            return zbuffer(zvoice(s, pitch: { f * pow(0.4, $0) }, from: "ae", to: "uh", jitter: 0.1, growl: 0.3, breath: 0.6, drive: 2.4,
                                  bubble: 0.6, envelope: { t, u in Float(Swift.min(t / 0.03, 1) * pow(1 - u, 1.2)) }, &r), peak: 0.66)
        // Brutes: a deep bellow, a roar, a long sinking groan.
        case (.brute, .groan), (.brute, .shriek):
            let s = rr(1.4, 2.0), f = rr(58, 70)
            return zbuffer(zvoice(s, pitch: { f - 12 * $0 }, from: "oh", to: "uh", jitter: 0.06, growl: rr(0.4, 0.6), breath: 0.25, drive: 2.8,
                                  tremolo: 0.2, envelope: swell(0.25, 0.5, s), &r), peak: 0.95)
        case (.brute, .snarl):
            let s = rr(0.7, 0.95), f = rr(85, 100)
            return zbuffer(zvoice(s, pitch: { f + 20 * sin(.pi * $0) }, from: "uh", to: "ah", jitter: 0.08, growl: 0.65, breath: 0.35, drive: 2.7,
                                  bright: 0.25, envelope: swell(0.06, 0.3, s), &r), peak: 0.7)
        case (.brute, .death):
            let s = rr(1.8, 2.3), f = rr(70, 80)
            return zbuffer(zvoice(s, pitch: { f * pow(0.5, $0) }, from: "oh", to: "oo", jitter: 0.07, growl: 0.55, breath: 0.3, drive: 2.4,
                                  bubble: 0.6, envelope: { t, u in Float(Swift.min(t / 0.08, 1) * pow(1 - u, 1.1)) }, &r), peak: 0.9)
        // Lurkers: hardly a voice at all, a hiss and the tongue clicking; a hiss rising as they strike; a sigh.
        case (.lurker, .groan), (.lurker, .shriek):
            return zbuffer(zhiss(rr(0.9, 1.4), rising: false, &r), peak: 0.42)
        case (.lurker, .snarl):
            return zbuffer(zhiss(rr(0.45, 0.6), rising: true, &r), peak: 0.62)
        case (.lurker, .death):
            let s = rr(0.9, 1.2), f = rr(120, 140)
            return zbuffer(zvoice(s, pitch: { f * pow(0.6, $0) }, from: "uh", to: "oo", jitter: 0.06, growl: 0.1, breath: 1.0, drive: 1.4,
                                  bubble: 0.4, envelope: { t, u in Float(Swift.min(t / 0.05, 1) * pow(1 - u, 1.5)) }, &r), peak: 0.5)
        }
    }

    /// A footfall: a shuffle in the dirt, a runner's pounding, a brute's thud, a lurker's soft step.
    private func zombieStep(_ kind: ZombieKind, _ r: inout SeededRandom) -> AVAudioPCMBuffer {
        let fs = AudioSystem.sampleRate
        let (seconds, thudHz, thud, dirt, dirtDecay, grit, peak): (Double, Double, Float, Float, Double, Float, Float)
        switch kind {
        case .rotter: (seconds, thudHz, thud, dirt, dirtDecay, grit, peak) = (0.24, 85, 0.22, 1.0, 16, 0.55, 0.42)
        case .runner: (seconds, thudHz, thud, dirt, dirtDecay, grit, peak) = (0.16, 105, 0.45, 0.9, 38, 0.6, 0.6)
        case .brute: (seconds, thudHz, thud, dirt, dirtDecay, grit, peak) = (0.36, 60, 0.7, 0.9, 14, 0.6, 0.9)
        case .lurker: (seconds, thudHz, thud, dirt, dirtDecay, grit, peak) = (0.16, 100, 0.15, 0.8, 30, 0.45, 0.26)
        }
        let n = Int(seconds * fs)
        var out = [Float](repeating: 0, count: n)
        var lp: Float = 0
        var hi = ZBiquad()
        hi.bandpass(1800 + 1200 * Double(r.float()), q: 1.2)
        let f = thudHz * (0.9 + 0.2 * Double(r.float()))
        for i in 0..<n {
            let t = Double(i) / fs
            let noise = Float(r.float() * 2 - 1)
            lp += (noise - lp) * 0.22
            let rise = Float(Swift.min(t / 0.012, 1))
            let d = lp * dirt * rise * Float(exp(-t * dirtDecay))
            let th = Float(sin(2 * .pi * f * t * (1 - 0.6 * t))) * thud * Float(exp(-t * (kind == .brute ? 12 : 34)))
            let g = hi.run(noise) * grit * rise * Float(exp(-t * 30))
            out[i] = d + th + g
        }
        return zbuffer(out, peak: peak * 0.7)
    }

    /// A dragged foot scraping through the dirt.
    private func zombieDrag(_ r: inout SeededRandom) -> AVAudioPCMBuffer {
        let fs = AudioSystem.sampleRate
        let seconds = 0.38 + 0.15 * Double(r.float())
        let n = Int(seconds * fs)
        var out = [Float](repeating: 0, count: n)
        var bp = ZBiquad()
        bp.bandpass(800 + 500 * Double(r.float()), q: 1.3)
        var gritLP: Float = 0
        for i in 0..<n {
            let u = Double(i) / Double(n)
            let noise = Float(r.float() * 2 - 1)
            gritLP += (abs(Float(r.float() * 2 - 1)) - gritLP) * 0.01
            out[i] = bp.run(noise) * Float(pow(sin(.pi * u), 1.5)) * (0.5 + gritLP)
        }
        return zbuffer(out, peak: 0.36)
    }

    /// Claws landing: the swish, the blow, and something wet.
    private func zombieClawSound(_ r: inout SeededRandom) -> AVAudioPCMBuffer {
        let fs = AudioSystem.sampleRate
        let seconds = 0.34
        let n = Int(seconds * fs)
        var out = [Float](repeating: 0, count: n)
        var swish = ZBiquad(), wet = ZBiquad()
        wet.bandpass(700 + 300 * Double(r.float()), q: 4)
        var lp: Float = 0
        for i in 0..<n {
            let t = Double(i) / fs
            if i % 32 == 0 { swish.bandpass(1500 + 3000 * Swift.min(t / 0.06, 1), q: 1.4) }
            let noise = Float(r.float() * 2 - 1)
            let s = swish.run(noise) * Float(Swift.min(t / 0.035, 1) * exp(-Swift.max(t - 0.035, 0) * 40))
            let hit = t > 0.045 ? t - 0.045 : -1
            var blow: Float = 0, squelch: Float = 0
            if hit >= 0 {
                lp += (noise - lp) * 0.06
                blow = (lp * 1.6 + Float(sin(2 * .pi * 120 * hit)) * 0.35) * Float(exp(-hit * 30))
                squelch = wet.run(noise) * Float(exp(-hit * 12)) * Float(0.6 + 0.4 * sin(2 * .pi * 33 * hit)) * 1.6
            }
            out[i] = s * 1.5 + blow + squelch
        }
        return zbuffer(out, peak: 0.78)
    }

    /// An owl: hoo, hoo-hoo.
    private func owl(_ r: inout SeededRandom) -> AVAudioPCMBuffer {
        let fs = AudioSystem.sampleRate
        let seconds = 1.7
        let n = Int(seconds * fs)
        var out = [Float](repeating: 0, count: n)
        let f = 360 + 50 * Double(r.float())
        let notes: [(Double, Double)] = [(0, 0.34), (0.62, 0.22), (0.9, 0.5)]
        var phase = 0.0, lp: Float = 0
        for i in 0..<n {
            let t = Double(i) / fs
            var e = 0.0, glide = 1.0
            for (s, l) in notes where t >= s && t < s + l {
                let x = (t - s) / l
                e = pow(sin(.pi * x), 1.4)
                glide = 1 - 0.06 * x
            }
            phase += f * glide / fs
            lp += (Float(r.float() * 2 - 1) - lp) * 0.05
            out[i] = Float(e) * (Float(sin(2 * .pi * phase)) + 0.12 * Float(sin(4 * .pi * phase)) + lp * 0.25)
        }
        return zbuffer(out, peak: 0.5)
    }

    /// A wave coming: a low horn swelling out of the dark, and under it the dead far off, moaning together.
    private func waveHorn(_ r: inout SeededRandom) -> AVAudioPCMBuffer {
        let fs = AudioSystem.sampleRate
        let seconds = 4.6
        let n = Int(seconds * fs)
        var out = [Float](repeating: 0, count: n)
        var p1 = 0.0, p2 = 0.0, p3 = 0.0
        var lp: Float = 0, lp2: Float = 0
        for i in 0..<n {
            let t = Double(i) / fs, u = t / seconds
            p1 += 55 / fs
            p2 += 55.4 / fs
            p3 += 82.6 / fs
            let saw = Float((p1 - floor(p1)) * 2 - 1) + Float((p2 - floor(p2)) * 2 - 1) + 0.6 * Float((p3 - floor(p3)) * 2 - 1)
            let cutoff = 0.004 + 0.05 * pow(sin(.pi * Swift.min(u * 1.3, 1)), 2)
            lp += (saw - lp) * Float(cutoff)
            lp2 += (lp - lp2) * Float(cutoff)
            let env = Float(Swift.min(t / 1.2, 1) * Swift.min(Swift.max((seconds - t) / 1.6, 0), 1))
            out[i] = (lp2 * 0.9 + Float(sin(2 * .pi * 27.5 * t)) * 0.35) * env
        }
        // The far-off chorus: moans, darkened by distance, coming in one after another.
        for k in 0..<6 {
            let f = 70 + 40 * Double(r.float())
            let s = 1.6 + 0.8 * Double(r.float())
            let v = zvoice(s, pitch: { f - 15 * $0 }, from: "oh", to: "uh", jitter: 0.07, growl: 0.3, breath: 0.25, drive: 1.8,
                           envelope: { t, _ in Float(Swift.min(t / 0.4, 1) * Swift.min(Swift.max((s - t) / 0.6, 0), 1)) }, &r)
            let start = Int((0.5 + Double(k) * 0.45 + 0.2 * Double(r.float())) * fs)
            var dark: Float = 0
            for (j, x) in v.enumerated() where start + j < n {
                dark += (x - dark) * 0.08
                out[start + j] += dark * 0.32
            }
        }
        return zbuffer(out, peak: 0.6)
    }

    /// A wave put down: a low tone, a moment's quiet.
    private func waveClearedTone() -> AVAudioPCMBuffer {
        let fs = AudioSystem.sampleRate
        let seconds = 3.2
        let n = Int(seconds * fs)
        var out = [Float](repeating: 0, count: n)
        let notes: [(Double, Double)] = [(0, 196), (0.42, 261.6)]
        for i in 0..<n {
            let t = Double(i) / fs
            var x = 0.0
            for (s, f) in notes where t >= s {
                let a = t - s
                let e = Swift.min(a / 0.02, 1) * exp(-a * 1.6)
                x += e * (sin(2 * .pi * f * a) + 0.4 * sin(2 * .pi * f * 2.0 * a) * exp(-a * 3) + 0.2 * sin(2 * .pi * f * 2.76 * a) * exp(-a * 5))
            }
            out[i] = Float(x)
        }
        return zbuffer(out, peak: 0.4)
    }

    /// The night: wind through the pines rising and falling, the needles' hiss on its gusts, and crickets near and far.
    private func nightBed(_ r: inout SeededRandom) -> AVAudioPCMBuffer {
        let fs = AudioSystem.sampleRate
        var brown: Float = 0, lp: Float = 0
        var needles = ZBiquad()
        needles.bandpass(2900, q: 0.8)
        let crickets: [(f: Double, every: Double, at: Double, level: Float)] = (0..<6).map { _ in
            (3900 + 1400 * Double(r.float()), 0.5 + 0.8 * Double(r.float()), Double(r.float()), Float(0.012 + 0.03 * r.float()))
        }
        return zloop(16, peak: 0.3) { t in
            let noise = Float.random(in: -1...1)
            brown = brown * 0.996 + noise * 0.04
            lp += (brown - lp) * 0.035
            let gust = Float(0.55 + 0.45 * sin(2 * .pi * 0.063 * t + 2 * sin(2 * .pi * 0.017 * t)))
            var x = lp * 2.2 * gust + needles.run(noise) * 0.13 * gust * gust
            for c in crickets {
                let local = (t + c.at * c.every).truncatingRemainder(dividingBy: c.every)
                for k in 0..<3 {
                    let s = Double(k) * 0.034, l = 0.018
                    if local >= s && local < s + l {
                        let e = pow(sin(.pi * (local - s) / l), 2)
                        x += Float(e * sin(2 * .pi * c.f * t)) * c.level
                    }
                }
            }
            return x
        }
    }

    /// The lodge's fire: logs popping and spitting over a low roar and the hiss of sap.
    private func campfire(_ r: inout SeededRandom) -> AVAudioPCMBuffer {
        let fs = AudioSystem.sampleRate
        var brown: Float = 0, roar: Float = 0, pop: Float = 0, popLP: Float = 0, popCoef: Float = 0.3
        var nextPop = 0.0, popAmp: Float = 0, popDecay = 200.0, popStart = 0.0
        var hiss = ZBiquad()
        hiss.bandpass(6000, q: 0.9)
        return zloop(6, peak: 0.55) { t in
            let noise = Float.random(in: -1...1)
            brown = brown * 0.995 + noise * 0.05
            roar += (brown - roar) * 0.03
            let flicker = Float(0.7 + 0.3 * sin(2 * .pi * 0.7 * t + sin(2 * .pi * 0.23 * t) * 3))
            if t >= nextPop {
                popStart = t
                popAmp = pow(Float.random(in: 0.15...1), 2)
                popDecay = Double.random(in: 120...420)
                popCoef = Float.random(in: 0.25...0.8)
                nextPop = t - log(Double.random(in: 0.0001...1)) * 0.085
            }
            let a = t - popStart
            popLP += (noise - popLP) * popCoef
            pop = (noise - popLP) * popAmp * Float(exp(-a * popDecay))
            _ = fs
            return roar * 1.4 * flicker + pop * 1.6 + hiss.run(noise) * 0.03
        }
    }

    /// While a wave is on: a low drone, two notes beating against each other, and a dark rumble.
    private func waveDrone(_ r: inout SeededRandom) -> AVAudioPCMBuffer {
        var lp: Float = 0, brown: Float = 0
        var p = 0.0, sawLP: Float = 0
        return zloop(12, peak: 0.32) { t in
            let noise = Float.random(in: -1...1)
            brown = brown * 0.997 + noise * 0.03
            lp += (brown - lp) * 0.012
            p += 110.3 / AudioSystem.sampleRate
            let saw = Float((p - floor(p)) * 2 - 1)
            sawLP += (saw - sawLP) * 0.02
            let swell = Float(0.75 + 0.25 * sin(2 * .pi * t / 12))
            let tones = sin(2 * .pi * 36.7 * t) * 0.5 + sin(2 * .pi * 55 * t) * 0.6 + sin(2 * .pi * 55.18 * t) * 0.5 + sin(2 * .pi * 73.4 * t) * 0.25
            return (Float(tones) + lp * 3 + sawLP * 0.35) * swell
        }
    }
}

/// A two-pole resonator (Robert Bristow-Johnson's band-pass, its peak at unity).
struct ZBiquad {
    var b0: Float = 0, b2: Float = 0, a1: Float = 0, a2: Float = 0
    var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0

    mutating func bandpass(_ f: Double, q: Double) {
        let w = 2 * .pi * Swift.min(f, AudioSystem.sampleRate * 0.45) / AudioSystem.sampleRate
        let alpha = sin(w) / (2 * q)
        let a0 = 1 + alpha
        b0 = Float(alpha / a0)
        b2 = Float(-alpha / a0)
        a1 = Float(-2 * cos(w) / a0)
        a2 = Float((1 - alpha) / a0)
    }

    mutating func run(_ x: Float) -> Float {
        let y = b0 * x + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1
        x1 = x
        y2 = y1
        y1 = y
        return y
    }
}
