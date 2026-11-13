import AVFoundation
import Foundation
import simd

/// Every sound in the game is synthesized at launch, so there are no audio assets to license.
final class AudioSystem {
    private let engine = AVAudioEngine()
    private let environment = AVAudioEnvironmentNode()
    private var spatial: [AVAudioPlayerNode] = []
    private var flat: [AVAudioPlayerNode] = []
    /// Only ever play the player's own gunfire, so nothing else can cut it off, however much is going on.
    private var ownShots: [AVAudioPlayerNode] = []
    private var nextOwnShot = 0
    /// While the player fires, the world around them drops by this fraction, and comes back over `duckRecovery` seconds.
    var duckDepth: Float = 0.5
    private let duckRecovery: Float = 0.3
    private var duck: Float = 0
    var ownShotVolume: Float = 0.85
    private var nextSpatial = 0
    private var nextFlat = 0
    private let format: AVAudioFormat
    private var running = false
    private var listener = float3.zero
    static let sampleRate: Double = 44100
    static let ownStepVolume: Float = 0.11
    static let otherStepVolume: Float = 0.28

    private var shotSounds: [AVAudioPCMBuffer] = []
    private var steps: [AVAudioPCMBuffer] = []
    private var buffers: [String: AVAudioPCMBuffer] = [:]

    /// With `offline`, nothing reaches the speakers: `measure` renders the mix to measure how loud it is.
    init(offline: Bool = false) {
        format = AVAudioFormat(standardFormatWithSampleRate: AudioSystem.sampleRate, channels: 1)!
        buildSounds()
        if offline, let stereo = AVAudioFormat(standardFormatWithSampleRate: AudioSystem.sampleRate, channels: 2) {
            try? engine.enableManualRenderingMode(.offline, format: stereo, maximumFrameCount: 4096)
        }
        engine.attach(environment)
        let out = engine.mainMixerNode
        engine.connect(environment, to: out, format: AVAudioFormat(standardFormatWithSampleRate: AudioSystem.sampleRate, channels: 2))
        environment.distanceAttenuationParameters.distanceAttenuationModel = .inverse
        environment.distanceAttenuationParameters.referenceDistance = 3
        environment.distanceAttenuationParameters.rolloffFactor = 1.1
        environment.distanceAttenuationParameters.maximumDistance = 160
        environment.reverbParameters.enable = true
        environment.reverbParameters.level = -8
        environment.reverbParameters.loadFactoryReverbPreset(.mediumHall)
        for _ in 0..<28 {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: environment, format: format)
            n.renderingAlgorithm = .HRTFHQ
            n.reverbBlend = 0.28
            spatial.append(n)
        }
        for _ in 0..<12 {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: out, format: format)
            flat.append(n)
        }
        // A rifle's tail outlasts the next few shots.
        for _ in 0..<4 {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: out, format: format)
            ownShots.append(n)
        }
        startEngine()
        // Plugging in headphones, say, stops the engine and every voice with it.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.startEngine()
        }
    }

    /// Whether anything can be heard at all.
    var isRunning: Bool { running }

    /// A player for someone's voice: straight to the speakers, not placed anywhere in the world.
    func makeVoiceNode(format: AVAudioFormat) -> AVAudioPlayerNode {
        let n = AVAudioPlayerNode()
        engine.attach(n)
        engine.connect(n, to: engine.mainMixerNode, format: format)
        return n
    }

    func removeVoiceNode(_ n: AVAudioPlayerNode) {
        engine.disconnectNodeOutput(n)
        engine.detach(n)
    }

    private func startEngine() {
        do {
            try engine.start()
            running = true
            // Voices play for as long as the engine runs, and are only ever given new sounds. See `start(_:_:)`.
            startLoops()
            (spatial + flat + ownShots + loops).forEach { $0.play() }
        } catch {
            running = false
            print("audio disabled: \(error)")
        }
    }

    /// Starts a sound on a voice, cutting off whatever it was playing. `stop()` and `play()` on a player node both make
    /// the caller wait for the sound card's next cycle: at 32v32 that was the worst stutter in the game, up to 400 ms
    /// in one frame. Scheduling a buffer doesn't wait for anything.
    private func start(_ node: AVAudioPlayerNode, _ buffer: AVAudioPCMBuffer) {
        node.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
    }

    /// Whether a quiet sound this far from the listener is worth taking a voice from a louder one.
    private func inEarshot(_ p: float3, _ range: Float) -> Bool {
        length_squared(p - listener) < range * range
    }

    /// Everything still runs, just silently. For measuring on someone's Mac without firing guns at them.
    var muted = false {
        didSet { engine.mainMixerNode.outputVolume = muted ? 0 : 1 }
    }

    /// Call once a frame.
    /// How deafened the player is, 0 to 1: set every frame.
    var deafness: Float = 0
    private var wasDeaf = false

    func setListener(position: float3, forward: float3, dt: Float) {
        listener = position
        if duck > 0 || deafness > 0 || wasDeaf {
            duck = Swift.max(0, duck - dt / duckRecovery)
            // Deafened by a flashbang, the world is all but silent and comes back as the ringing fades.
            environment.outputVolume = (1 - duckDepth * duck) * (1 - 0.9 * deafness)
            wasDeaf = deafness > 0
        }
        environment.listenerPosition = AVAudio3DPoint(x: position.x, y: position.y, z: position.z)
        environment.listenerVectorOrientation = AVAudio3DVectorOrientation(
            forward: AVAudio3DVector(x: forward.x, y: forward.y, z: forward.z),
            up: AVAudio3DVector(x: 0, y: 1, z: 0))
    }

    private func play3D(_ b: AVAudioPCMBuffer, at p: float3, volume: Float = 1) {
        guard running else { return }
        let n = spatial[nextSpatial]
        nextSpatial = (nextSpatial + 1) % spatial.count
        n.position = AVAudio3DPoint(x: p.x, y: p.y, z: p.z)
        n.volume = volume
        start(n, b)
    }

    private func playOwnShot(_ b: AVAudioPCMBuffer) {
        guard running else { return }
        let n = ownShots[nextOwnShot]
        nextOwnShot = (nextOwnShot + 1) % ownShots.count
        n.volume = ownShotVolume
        start(n, b)
        duck = 1
        environment.outputVolume = 1 - duckDepth
    }

    /// Renders `seconds` of the mix, for measuring. Returns its loudness and its highest peak, with 1 being full scale.
    func measure(seconds: Double) -> (rms: Float, peak: Float) {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount) else { return (0, 0) }
        var left = AVAudioFrameCount(seconds * AudioSystem.sampleRate)
        var sum: Double = 0, count: Double = 0
        var peak: Float = 0
        while left > 0 {
            let frames = Swift.min(left, buffer.frameCapacity)
            guard (try? engine.renderOffline(frames, to: buffer)) == .success, let data = buffer.floatChannelData else { break }
            for c in 0..<Int(buffer.format.channelCount) {
                for i in 0..<Int(buffer.frameLength) {
                    let v = data[c][i]
                    sum += Double(v * v)
                    peak = Swift.max(peak, abs(v))
                }
                count += Double(buffer.frameLength)
            }
            left -= frames
        }
        return (Float(sqrt(sum / Swift.max(count, 1))), peak)
    }

    private func play2D(_ b: AVAudioPCMBuffer, volume: Float = 1) {
        guard running else { return }
        let n = flat[nextFlat]
        nextFlat = (nextFlat + 1) % flat.count
        n.volume = volume
        start(n, b)
    }

    func handle(_ e: GameSound) {
        switch e {
        case let .shot(kind, pos, own):
            let b = shotSounds[kind.rawValue]
            if own { playOwnShot(b) } else { play3D(b, at: pos + float3(0, 1.4, 0), volume: 1.0) }
        case let .step(pos, own):
            let b = steps.randomElement()!
            if own { play2D(b, volume: AudioSystem.ownStepVolume) } else if inEarshot(pos, 25) { play3D(b, at: pos, volume: AudioSystem.otherStepVolume) }
        case let .impact(pos, metal):
            if inEarshot(pos, 40) { play3D(buffers[metal ? "ping" : "tick"]!, at: pos, volume: 0.45) }
        case let .hit(pos):
            play3D(buffers["thud"]!, at: pos, volume: 0.7)
        case let .hitConfirm(headshot):
            play2D(buffers[headshot ? "ding" : "confirm"]!, volume: headshot ? 0.6 : 0.3)
        case .kill:
            play2D(buffers["kill"]!, volume: 0.5)
        case .headshotDeath:
            play2D(buffers["headshot"]!, volume: 0.8)
        case let .reload(own):
            if own { play2D(buffers["reload"]!, volume: 0.5) }
        case .dryFire:
            play2D(buffers["dry"]!, volume: 0.5)
        case let .bombBeep(pos):
            play3D(buffers["beep"]!, at: pos, volume: 1.0)
        case .plantComplete:
            play2D(buffers["armed"]!, volume: 0.55)
        case let .grenadeBlast(pos):
            play3D(buffers["frag"]!, at: pos, volume: 1.0)
            if inEarshot(pos, 20) { play2D(buffers["frag"]!, volume: 0.35) }
        case let .flashBang(pos):
            play3D(buffers["flashbang"]!, at: pos, volume: 1.0)
            if inEarshot(pos, 24) { play2D(buffers["flashbang"]!, volume: 0.45) }
        case let .earsRinging(amount):
            play2D(buffers["ring"]!, volume: 0.5 * amount)
        case .grenadePin:
            play2D(buffers["pin"]!, volume: 0.5)
        case let .explosion(pos):
            play3D(buffers["boom"]!, at: pos, volume: 1.0)
            play2D(buffers["boom"]!, volume: 0.6)
        case .defused:
            play2D(buffers["defused"]!, volume: 0.6)
        case .roundStart:
            play2D(buffers["radio"]!, volume: 0.32)
        case .roundWin:
            play2D(buffers["win"]!, volume: 0.42)
        case .roundLose:
            play2D(buffers["lose"]!, volume: 0.42)
        case .worstCard:
            play2D(buffers["sad"]!, volume: 0.5)
        case .buy:
            play2D(buffers["buy"]!, volume: 0.42)
        case .fanfare:
            play2D(buffers["fanfare"]!, volume: 0.6)
        case .pickup:
            play2D(buffers["dry"]!, volume: 0.6)
        case .knock:
            play2D(buffers["knock"]!, volume: 0.5)
        case .knockedDown:
            play2D(buffers["knockedDown"]!, volume: 0.7)
        case .revived:
            play2D(buffers["revived"]!, volume: 0.55)
        case let .move(kind, pos, own):
            let (name, volume, range): (String, Float, Float) = {
                switch kind {
                case .jump: return ("m.jump", 0.35, 25)
                case .land: return ("m.land", 0.45, 30)
                case .hardLand: return ("m.hardland", 0.7, 45)
                case .slide: return ("m.slide", 0.55, 35)
                case .kick: return ("m.kick", 0.6, 35)
                case .mantle: return ("m.mantle", 0.45, 25)
                case .zip: return ("m.zip", 0.6, 45)
                case .launch: return ("m.launch", 0.8, 80)
                case .splash: return ("m.splash", 0.7, 45)
                }
            }()
            guard let b = buffers[name] else { return }
            if own { play2D(b, volume: volume * 0.6) } else if inEarshot(pos, range) { play3D(b, at: pos + float3(0, 0.5, 0), volume: volume) }
        }
    }

    // MARK: movement loops

    /// Wind in free fall, the cable's whine on a zipline, and the grit under a slide: always playing, at a volume set
    /// every frame from what the viewed soldier is doing, 0 to 1 each.
    private var loops: [AVAudioPlayerNode] = []
    private var loopLevels: [Float] = [0, 0, 0]

    func setMovementLoops(wind: Float, zip: Float, slide: Float, dt: Float) {
        guard running, loops.count == 3 else { return }
        for (i, target) in [wind, zip, slide].enumerated() {
            // Quick to come in, a little slower to die away, so nothing clicks.
            let rate: Float = target > loopLevels[i] ? 10 : 5
            loopLevels[i] += (target - loopLevels[i]) * Swift.min(1, rate * dt)
            loops[i].volume = loopLevels[i] * [0.5, 0.32, 0.4][i]
        }
    }

    private func startLoops() {
        guard loops.isEmpty else { return }
        for name in ["m.wind", "m.zipwhine", "m.scrape"] {
            guard let b = buffers[name] else { continue }
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: engine.mainMixerNode, format: format)
            n.volume = 0
            n.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
            loops.append(n)
        }
    }

    // MARK: synthesis

    private func make(_ seconds: Double, _ gen: (Double, Int) -> Float) -> AVAudioPCMBuffer {
        let n = Int(seconds * AudioSystem.sampleRate)
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        b.frameLength = AVAudioFrameCount(n)
        let d = b.floatChannelData![0]
        for i in 0..<n {
            d[i] = gen(Double(i) / AudioSystem.sampleRate, i)
        }
        // Avoid a click at the tail.
        let fade = Swift.min(800, n)
        for i in 0..<fade {
            d[n - 1 - i] *= Float(i) / Float(fade)
        }
        return b
    }

    private func gunshot(duration: Double, crack: Float, body: Float, bodyFreq: Double, tail: Float, tailDecay: Double, brightness: Float) -> AVAudioPCMBuffer {
        var lpBody: Float = 0, lpTail: Float = 0, lpCrack: Float = 0
        return make(duration) { t, _ in
            let noise = Float.random(in: -1...1)
            // Sharp supersonic crack
            lpCrack += (noise - lpCrack) * brightness
            let c = lpCrack * crack * Float(exp(-t * 170))
            // Chesty powder burst, pitch falling
            lpBody += (noise - lpBody) * 0.16
            let sweep = sin(2 * Double.pi * (bodyFreq * t - 16 * t * t))
            let b = (lpBody * 1.8 + Float(sweep) * 0.7) * body * Float(exp(-t * 26))
            // Environment slap and rumble
            lpTail += (noise - lpTail) * 0.05
            let delayed = t > 0.05 ? Float(exp(-(t - 0.05) * tailDecay)) : 0
            let l = lpTail * 2.4 * tail * delayed
            return Swift.max(-1, Swift.min(1, (c + b + l) * 1.1))
        }
    }

    private func buildSounds() {
        shotSounds = [
            gunshot(duration: 0.55, crack: 0.75, body: 0.5, bodyFreq: 170, tail: 0.3, tailDecay: 11, brightness: 0.55),
            // AKM: a deep, chesty bark
            gunshot(duration: 0.85, crack: 0.8, body: 1.0, bodyFreq: 98, tail: 0.55, tailDecay: 7.5, brightness: 0.5),
            gunshot(duration: 1.5, crack: 1.0, body: 1.0, bodyFreq: 74, tail: 0.85, tailDecay: 4.2, brightness: 0.75),
            // M4: a sharper, brighter crack with less low end
            gunshot(duration: 0.7, crack: 1.0, body: 0.62, bodyFreq: 148, tail: 0.42, tailDecay: 9, brightness: 0.82),
            // MP5: 9 mm from a short barrel, a quick high snap with almost no tail
            gunshot(duration: 0.34, crack: 0.5, body: 0.5, bodyFreq: 235, tail: 0.14, tailDecay: 17, brightness: 0.38),
            // Desert Eagle: a heavy boom, close to the marksman rifle but shorter
            gunshot(duration: 1.1, crack: 1.0, body: 1.0, bodyFreq: 86, tail: 0.7, tailDecay: 5.5, brightness: 0.6),
            // M249: the M4's round from a heavier gun, with more thump and a tail that stacks up in a long burst
            gunshot(duration: 0.8, crack: 0.95, body: 0.85, bodyFreq: 118, tail: 0.5, tailDecay: 7.5, brightness: 0.68),
            // Grenades aren't fired, but the list is indexed by weapon kind.
            gunshot(duration: 0.1, crack: 0, body: 0, bodyFreq: 100, tail: 0, tailDecay: 10, brightness: 0.5),
        ]
        for v in 0..<4 {
            var lp: Float = 0
            let f = Float(0.08 + 0.03 * Double(v))
            steps.append(make(0.16) { t, _ in
                let n = Float.random(in: -1...1)
                lp += (n - lp) * f
                let grit = n * 0.1 * Float(exp(-t * 60))
                return (lp * 1.6 * Float(exp(-t * 34)) + grit)
            })
        }
        var lp1: Float = 0
        buffers["tick"] = make(0.09) { t, _ in
            let n = Float.random(in: -1...1)
            lp1 += (n - lp1) * 0.35
            return lp1 * Float(exp(-t * 80))
        }
        buffers["ping"] = make(0.3) { t, _ in
            let a = sin(2 * .pi * 2210 * t) + 0.6 * sin(2 * .pi * 3347 * t) + 0.3 * sin(2 * .pi * 5120 * t)
            return Float(a * exp(-t * 18)) * 0.4 + Float.random(in: -1...1) * 0.2 * Float(exp(-t * 200))
        }
        var lp2: Float = 0
        buffers["thud"] = make(0.14) { t, _ in
            let n = Float.random(in: -1...1)
            lp2 += (n - lp2) * 0.1
            return lp2 * 2.5 * Float(exp(-t * 40)) + Float(sin(2 * .pi * 110 * t) * exp(-t * 30)) * 0.5
        }
        buffers["confirm"] = make(0.05) { t, _ in Float(sin(2 * .pi * 1900 * t) * exp(-t * 90)) * 0.7 }
        buffers["ding"] = make(0.35) { t, _ in
            Float((sin(2 * .pi * 2637 * t) + 0.5 * sin(2 * .pi * 5274 * t)) * exp(-t * 14)) * 0.5
        }
        // Being shot in the head: the crack of it on the helmet, the thump after, and a ringing that fades.
        var hiss: Float = 0
        buffers["headshot"] = make(1.5) { t, _ in
            hiss += (Float.random(in: -1...1) - hiss) * 0.6
            let crack = Float((sin(2 * .pi * 3140 * t) + 0.6 * sin(2 * .pi * 4730 * t) + 0.4 * sin(2 * .pi * 7120 * t)) * exp(-t * 46)) * 0.34
            let snap = hiss * Float(exp(-t * 130)) * 0.7
            let thump = Float(sin(2 * .pi * (95 - 40 * Swift.min(t, 0.25)) * t) * exp(-t * 13)) * 0.75
            let ring = Float(sin(2 * .pi * 5900 * t) * Swift.min(t * 12, 1) * exp(-t * 2.6)) * 0.07
            return crack + snap + thump + ring
        }
        // Knocking someone down: two low notes, a step down. Being knocked down: a heavy thud and a falling tone.
        // Getting back up: three notes rising.
        buffers["knock"] = make(0.3) { t, _ in
            let f = t < 0.1 ? 880.0 : 660.0
            return Float(sin(2 * .pi * f * t) * exp(-(t < 0.1 ? t : t - 0.1) * 18)) * 0.5
        }
        buffers["knockedDown"] = make(1.1) { t, _ in
            let thump = Float(sin(2 * .pi * (80 - 30 * Swift.min(t, 0.3)) * t) * exp(-t * 9)) * 0.8
            let fall = Float(sin(2 * .pi * (520 - 300 * t) * t) * Swift.min(t * 20, 1) * exp(-t * 3)) * 0.18
            return thump + fall
        }
        buffers["revived"] = make(0.55) { t, _ in
            let i = Swift.min(2, Int(t / 0.13))
            let f = [523.25, 659.25, 783.99][i]
            let x = t - Double(i) * 0.13
            return Float(sin(2 * .pi * f * t) * exp(-x * (i == 2 ? 6 : 14))) * 0.4
        }
        buffers["kill"] = make(0.22) { t, _ in
            let f = t < 0.08 ? 1400.0 : 2100.0
            return Float(sin(2 * .pi * f * t) * exp(-(t < 0.08 ? t : t - 0.08) * 26)) * 0.5
        }
        func click(_ t: Double, at: Double, _ freq: Double, _ gain: Float) -> Float {
            guard t >= at else { return 0 }
            let x = t - at
            return (Float(sin(2 * .pi * freq * x) * exp(-x * 120)) + Float.random(in: -1...1) * Float(exp(-x * 240)) * 0.8) * gain
        }
        buffers["reload"] = make(1.5) { t, _ in
            click(t, at: 0.15, 900, 0.5) + click(t, at: 0.55, 520, 0.6) + click(t, at: 1.15, 1100, 0.5) + click(t, at: 1.28, 760, 0.7)
        }
        buffers["dry"] = make(0.08) { t, _ in click(t, at: 0, 2200, 0.7) }
        buffers["beep"] = make(0.09) { t, _ in
            (sin(2 * .pi * 1760 * t) > 0 ? Float(0.5) : -0.5) * Float(exp(-t * 18))
        }
        func tones(_ list: [(Double, Double)], spacing: Double, gain: Float) -> AVAudioPCMBuffer {
            let total = spacing * Double(list.count) + 0.4
            return make(total) { t, _ in
                var v: Float = 0
                for (i, item) in list.enumerated() {
                    let start = spacing * Double(i)
                    if t >= start {
                        let x = t - start
                        v += Float((sin(2 * .pi * item.0 * x) + 0.3 * sin(4 * .pi * item.0 * x)) * exp(-x * item.1))
                    }
                }
                return v * gain
            }
        }
        buffers["armed"] = tones([(880, 9), (1175, 9), (1568, 7)], spacing: 0.13, gain: 0.35)
        buffers["defused"] = tones([(1568, 8), (1175, 8), (880, 6)], spacing: 0.16, gain: 0.35)
        buffers["win"] = tones([(523, 4), (659, 4), (784, 4), (1047, 3)], spacing: 0.13, gain: 0.26)
        buffers["lose"] = tones([(392, 4), (330, 4), (262, 3)], spacing: 0.2, gain: 0.3)
        buffers["buy"] = tones([(1320, 18), (1760, 14)], spacing: 0.06, gain: 0.32)
        // Level 100: a rising call, three quick notes and a long one, then the chord under it, in brass.
        buffers["fanfare"] = make(3.4) { t, _ in
            let notes: [(at: Double, hz: Double, long: Double)] = [
                (0.0, 392, 0.16), (0.18, 523.25, 0.16), (0.36, 659.25, 0.16), (0.54, 783.99, 0.5),
                (1.1, 659.25, 0.16), (1.28, 783.99, 0.16), (1.46, 1046.5, 1.7),
                (1.46, 783.99, 1.7), (1.46, 659.25, 1.7), (1.46, 523.25, 1.7),
            ]
            var v = 0.0
            for n in notes where t >= n.at {
                let x = t - n.at
                let env = Swift.min(x / 0.025, 1) * (x < n.long ? 1 : exp(-(x - n.long) * 7))
                var tone = 0.0
                for h in 1...6 { tone += sin(2 * .pi * n.hz * Double(h) * x) / pow(Double(h), 1.15) }
                v += tone * env * (n.at >= 1.46 && n.hz < 1000 ? 0.5 : 1)
            }
            return Float(v * 0.085)
        }
        // A sad trombone, for the worst card at the end of a match: four notes falling a semitone at a time, each
        // opening and closing like a plunger mute, the last held, wobbling and sagging.
        let sadNotes: [(freq: Double, length: Double)] = [(233.08, 0.34), (220.0, 0.34), (207.65, 0.34), (196.0, 1.15)]
        var sadPhase = 0.0
        buffers["sad"] = make(2.45) { t, _ in
            var start = 0.0
            for (i, note) in sadNotes.enumerated() {
                defer { start += note.length + 0.06 }
                guard t >= start && t < start + note.length else { continue }
                let x = t - start
                let last = i == sadNotes.count - 1
                let wobble = last ? sin(2 * .pi * 5.2 * x) * 0.012 * Swift.min(x / 0.4, 1) : 0
                let sag = last ? -0.03 * Swift.max(0, x - 0.75) / 0.4 : 0
                sadPhase += note.freq * (1 + wobble + sag) / AudioSystem.sampleRate
                let open = pow(sin(.pi * x / note.length), 0.6)
                let envelope = Swift.min(x / 0.03, 1) * Swift.min((note.length - x) / 0.07, 1)
                let bright = 0.3 + 0.55 * open
                var v = 0.0
                for k in 1...8 { v += sin(2 * .pi * Double(k) * sadPhase) * pow(bright, Double(k - 1)) / Double(k) }
                return Float(v * envelope * 0.3)
            }
            return 0
        }
        var rlp: Float = 0
        buffers["radio"] = make(0.34) { t, _ in
            let tone = t < 0.13 ? sin(2 * .pi * 1200 * t) : (t > 0.18 ? sin(2 * .pi * 1500 * t) : 0)
            let n = Float.random(in: -1...1)
            rlp += (n - rlp) * 0.5
            return Float(tone) * 0.5 + rlp * 0.06
        }
        var blp: Float = 0, blp2: Float = 0
        // A frag: a hard crack and a short thump, with a dry rumble after it. The charge's boom is far bigger.
        var fragCrack: Float = 0, fragRumble: Float = 0
        buffers["frag"] = make(1.7) { t, _ in
            let noise = Float.random(in: -1...1)
            fragCrack += (noise - fragCrack) * 0.4
            fragRumble += (noise - fragRumble) * 0.035
            let crack = fragCrack * 1.3 * Float(exp(-t * 34))
            let thump = Float(sin(2 * Double.pi * (78 * t - 13 * t * t))) * Float(exp(-t * 8))
            let rumble = fragRumble * 3.4 * Float(exp(-t * 3.4))
            return Swift.max(-1, Swift.min(1, crack + thump + rumble))
        }
        // A flashbang: all crack and no rumble, and the ringing it leaves, which dies away over some seconds.
        var bangCrack: Float = 0
        buffers["flashbang"] = make(0.9) { t, _ in
            let noise = Float.random(in: -1...1)
            bangCrack += (noise - bangCrack) * 0.75
            let crack = bangCrack * 1.6 * Float(exp(-t * 26))
            let snap = Float(sin(2 * Double.pi * (240 * t - 300 * t * t))) * Float(exp(-t * 20)) * 0.8
            return Swift.max(-1, Swift.min(1, crack + snap))
        }
        buffers["ring"] = make(5.0) { t, _ in
            let fade = Float(Swift.min(t * 6, 1) * exp(-t * 0.85))
            return Float(sin(2 * Double.pi * 4150 * t) + 0.45 * sin(2 * Double.pi * 6230 * t) + 0.25 * sin(2 * Double.pi * 2980 * t)) * 0.3 * fade
        }
        // The pin coming out: two small metal clicks.
        buffers["pin"] = make(0.2) { t, _ in
            let first = Float(sin(2 * Double.pi * 3400 * t)) * Float(exp(-t * 130))
            let late = t - 0.075
            let second = late > 0 ? Float(sin(2 * Double.pi * 4600 * late)) * Float(exp(-late * 110)) : 0
            return (first + second * 0.8) * 0.8
        }
        buffers["boom"] = make(3.6) { t, _ in
            let n = Float.random(in: -1...1)
            blp += (n - blp) * 0.05
            blp2 += (n - blp2) * 0.012
            let sub = Float(sin(2 * .pi * (58 * t - 7 * t * t)) * exp(-t * 3.2))
            return Swift.max(-1, Swift.min(1, blp * 3.6 * Float(exp(-t * 3.4)) + blp2 * 9 * Float(exp(-t * 1.5)) + sub * 0.85))
        }
        buildMovementSounds()
    }

    /// Filtered noise shaped by an envelope: the base of nearly every movement sound.
    private func noisy(_ seconds: Double, cutoff: Float, _ envelope: @escaping (Double) -> Float) -> AVAudioPCMBuffer {
        var lp: Float = 0
        return make(seconds) { t, _ in
            lp += (Float.random(in: -1...1) - lp) * cutoff
            return lp * envelope(t)
        }
    }

    private func buildMovementSounds() {
        // A jump: a scuff of the shoes and a breath of cloth.
        var cloth: Float = 0
        buffers["m.jump"] = make(0.22) { t, _ in
            let n = Float.random(in: -1...1)
            cloth += (n - cloth) * 0.25
            let scuff = n * 0.35 * Float(exp(-t * 70))
            return scuff + cloth * 0.9 * Float(sin(.pi * Swift.min(t / 0.22, 1)))
        }
        // Landing: a low thump of both feet, harder with a scrape after it from a long fall.
        buffers["m.land"] = noisy(0.25, cutoff: 0.08) { t in Float(exp(-t * 26)) * 2.2 + Float(sin(2 * .pi * 90 * t) * exp(-t * 30)) * 0.5 }
        var grit: Float = 0
        buffers["m.hardland"] = make(0.55) { t, _ in
            let n = Float.random(in: -1...1)
            grit += (n - grit) * 0.06
            let thump = Float(sin(2 * .pi * (70 - 30 * Swift.min(t, 0.2)) * t) * exp(-t * 14))
            return Swift.max(-1, Swift.min(1, thump * 0.9 + grit * 3 * Float(exp(-t * 12)) + n * 0.15 * Float(exp(-t * 40))))
        }
        // A slide starting: a rush of grit that settles into the loop below.
        buffers["m.slide"] = noisy(0.45, cutoff: 0.3) { t in Float(Swift.min(t * 40, 1) * exp(-t * 6)) * 0.9 }
        // A wall kick: a flat-footed slap off the wall.
        buffers["m.kick"] = make(0.2) { t, _ in
            let n = Float.random(in: -1...1)
            return n * 0.6 * Float(exp(-t * 55)) + Float(sin(2 * .pi * 140 * t) * exp(-t * 35)) * 0.7
        }
        // Pulling up onto a ledge: hands slap the top, then a scrape of the body over it.
        buffers["m.mantle"] = make(0.4) { t, _ in
            let n = Float.random(in: -1...1)
            let slap = n * 0.5 * Float(exp(-t * 60))
            let over = t > 0.12 ? n * 0.18 * Float(sin(.pi * Swift.min((t - 0.12) / 0.28, 1))) : 0
            return slap + over
        }
        // Grabbing a zipline: the trolley's clack on the cable, ringing a moment.
        buffers["m.zip"] = make(0.5) { t, _ in
            let clack = Float.random(in: -1...1) * 0.5 * Float(exp(-t * 90))
            let ring = Float((sin(2 * .pi * 1320 * t) + 0.5 * sin(2 * .pi * 2290 * t)) * exp(-t * 9)) * 0.25
            return clack + ring
        }
        // A jump pad: a deep whoomp and the air rushing past on the way up.
        var rush: Float = 0
        buffers["m.launch"] = make(1.4) { t, _ in
            let n = Float.random(in: -1...1)
            rush += (n - rush) * Float(0.05 + 0.25 * Swift.min(t / 1.2, 1))
            let whoomp = Float(sin(2 * .pi * (55 + 60 * t) * t) * exp(-t * 6))
            return Swift.max(-1, Swift.min(1, whoomp * 0.9 + rush * 1.6 * Float(Swift.min(t * 6, 1) * exp(-t * 1.6))))
        }
        // Into deep water.
        var spl: Float = 0
        buffers["m.splash"] = make(0.8) { t, _ in
            let n = Float.random(in: -1...1)
            spl += (n - spl) * 0.35
            let bubbles = Float(sin(2 * .pi * (600 + 400 * sin(t * 40)) * t)) * 0.08 * Float(exp(-t * 5))
            return spl * 1.1 * Float(exp(-t * 7)) + bubbles
        }
        // Loops, each a whole number of slow wobbles long so the seam doesn't show, and faded at both ends by `make`
        // only over its last few milliseconds (unnoticeable at these levels).
        var wind: Float = 0, wind2: Float = 0
        buffers["m.wind"] = make(4.0) { t, _ in
            let n = Float.random(in: -1...1)
            let gust = Float(0.75 + 0.25 * sin(2 * .pi * 0.5 * t) + 0.12 * sin(2 * .pi * 1.75 * t))
            wind += (n - wind) * 0.04 * gust
            wind2 += (wind - wind2) * 0.3
            return wind2 * 5 * gust
        }
        var whine: Float = 0
        buffers["m.zipwhine"] = make(2.0) { t, _ in
            whine += (Float.random(in: -1...1) - whine) * 0.5
            let tone = Float(sin(2 * .pi * 880 * t) + 0.4 * sin(2 * .pi * 1760 * t)) * 0.18 * Float(0.85 + 0.15 * sin(2 * .pi * 6 * t))
            return tone + whine * 0.12
        }
        var scrape: Float = 0
        buffers["m.scrape"] = make(2.0) { t, _ in
            let n = Float.random(in: -1...1)
            scrape += (n - scrape) * 0.22
            return scrape * Float(0.8 + 0.2 * sin(2 * .pi * 11 * t)) * 1.1
        }
    }
}
