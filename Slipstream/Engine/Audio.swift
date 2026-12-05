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
    /// Beside each gunshot (and every other sound) placed in the world, the same sound panned plainly left or right.
    /// The head's own cues (HRTF) place a sound well in its highs, but a gunshot's weight is in its lows, which a head
    /// barely shadows, and on speakers those cues blur: panned as well (the environment's equal-power panning, so it
    /// falls off with distance the same), which side a shot came from is plain with your eyes shut, on headphones or
    /// speakers. In front or behind is still the head's cues' to tell. (Through a mixer of their own beside the
    /// environment, these voices left the environment's own placing undone: everything came out in the middle.)
    private var panVoices: [AVAudioPlayerNode] = []
    private var spatialPan: [AVAudioPlayerNode] = []
    private var listenerRight = float3(1, 0, 0)
    private var listenerForward = float3(0, 0, -1)
    /// How loud the panned layer is, against the world's own fall-off, and how much of the placed sound is kept.
    static let panShare: Float = 0.6
    static let placedShare: Float = 0.8
    /// The mechs' own sounds (`Mech.swift`): the cannon's rounds and the dash's thrusters, placed and panned.
    private var mechVoices: [AVAudioPlayerNode] = []
    private var mechPan: [AVAudioPlayerNode] = []
    private var nextMechVoice = 0
    private var mechCannon: [AVAudioPCMBuffer] = []
    /// While the player fires, the world around them drops by this fraction, and comes back over `duckRecovery` seconds.
    var duckDepth: Float = 0.5
    private let duckRecovery: Float = 0.3
    private var duck: Float = 0
    var ownShotVolume: Float = 0.85
    private var nextSpatial = 0
    private var nextFlat = 0
    private let format: AVAudioFormat
    private var running = false
    private(set) var listener = float3.zero
    static let sampleRate: Double = 44100
    static let ownStepVolume: Float = 0.11
    static let otherStepVolume: Float = 0.28

    private var shotSounds: [AVAudioPCMBuffer] = []
    private var steps: [AVAudioPCMBuffer] = []
    private var buffers: [String: AVAudioPCMBuffer] = [:]

    /// With `offline`, nothing reaches the speakers: `measure` renders the mix to measure how loud it is.
    init(offline: Bool = false) {
        self.offline = offline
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
        // Sound keeps getting quieter right out to the far side of the map: past this it would stop falling, and every
        // distant fight would play as loud as one at this range.
        environment.distanceAttenuationParameters.maximumDistance = 2000
        // Outdoors among buildings: a short, quiet room rather than a concert hall, so nothing hangs in the air.
        environment.reverbParameters.enable = true
        environment.reverbParameters.level = -12
        environment.reverbParameters.loadFactoryReverbPreset(.largeRoom)
        for _ in 0..<20 {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: environment, format: format)
            n.renderingAlgorithm = .HRTFHQ
            n.reverbBlend = 0.15
            spatial.append(n)
        }
        for _ in 0..<AudioSystem.shotVoiceCount {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: environment, format: format)
            n.renderingAlgorithm = .HRTFHQ
            shotVoices.append(ShotVoice(node: n))
        }
        func panNode() -> AVAudioPlayerNode {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: environment, format: format)
            n.renderingAlgorithm = .equalPowerPanning
            n.reverbBlend = 0
            return n
        }
        panVoices = (0..<AudioSystem.shotVoiceCount).map { _ in panNode() }
        spatialPan = spatial.map { _ in panNode() }
        for _ in 0..<10 {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: environment, format: format)
            n.renderingAlgorithm = .HRTFHQ
            n.reverbBlend = 0.12
            mechVoices.append(n)
            mechPan.append(panNode())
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
            (spatial + flat + ownShots + loops + waterLoops + shipLoops + shotVoices.map(\.node) + panVoices + spatialPan + mechVoices + mechPan).forEach { $0.play() }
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
        didSet {
            engine.mainMixerNode.outputVolume = muted ? 0 : 1
            if musicOn { music?.volume = muted ? 0 : AudioSystem.musicVolume }
            if lobbyOn { lobbyMusic?.volume = muted ? 0 : AudioSystem.lobbyVolume }
        }
    }

    /// Call once a frame.
    /// How deafened the player is, 0 to 1: set every frame.
    var deafness: Float = 0
    private var wasDeaf = false

    func setListener(position: float3, forward: float3, dt: Float) {
        listener = position
        clock += Double(dt)
        hdrTop -= 15 * dt
        playDueShots()
        if !announcerDue.isEmpty { sayDueLines() }
        if duck > 0 || deafness > 0 || wasDeaf {
            duck = Swift.max(0, duck - dt / duckRecovery)
            // Deafened by a flashbang, the world is all but silent and comes back as the ringing fades.
            environment.outputVolume = (1 - duckDepth * duck) * (1 - 0.9 * deafness)
            wasDeaf = deafness > 0
        }
        environment.listenerPosition = AVAudio3DPoint(x: position.x, y: position.y, z: position.z)
        // Up square to the view, so looking up or down doesn't skew where things sound.
        let side = cross(forward, float3(0, 1, 0))
        listenerRight = length_squared(side) > 1e-6 ? normalize(side) : float3(1, 0, 0)
        listenerForward = forward
        let up = length_squared(side) > 1e-6 ? normalize(cross(normalize(side), forward)) : float3(0, 0, 1)
        environment.listenerVectorOrientation = AVAudio3DVectorOrientation(
            forward: AVAudio3DVector(x: forward.x, y: forward.y, z: forward.z),
            up: AVAudio3DVector(x: up.x, y: up.y, z: up.z))
    }

    private func play3D(_ b: AVAudioPCMBuffer, at p: float3, volume: Float = 1) {
        guard running else { return }
        let k = nextSpatial
        nextSpatial = (nextSpatial + 1) % spatial.count
        let n = spatial[k]
        n.position = AVAudio3DPoint(x: p.x, y: p.y, z: p.z)
        // Some reverb close, none far off: it has no direction, and it doesn't fall away with distance as the sound does.
        let d = length(p - listener)
        n.reverbBlend = d < 40 ? 0.15 : d < 150 ? 0.06 : 0
        n.volume = volume * AudioSystem.placedShare
        start(n, b)
        panned(spatialPan[k], b, from: p, volume: volume, reverb: n.reverbBlend)
    }

    /// A mech's sound, placed and panned, from its own voices so a cannon's rounds don't take everyone else's.
    private func playMech(_ b: AVAudioPCMBuffer, at p: float3, volume: Float) {
        guard running else { return }
        let k = nextMechVoice
        nextMechVoice = (nextMechVoice + 1) % mechVoices.count
        let n = mechVoices[k]
        n.position = AVAudio3DPoint(x: p.x, y: p.y, z: p.z)
        n.volume = volume * AudioSystem.placedShare
        start(n, b)
        panned(mechPan[k], b, from: p, volume: volume, reverb: n.reverbBlend)
    }

    /// The panned layer of a sound placed at `p`: the same place, panned by the environment (equal power), as loud
    /// as the world's fall-off would have it.
    private func panned(_ node: AVAudioPlayerNode, _ b: AVAudioPCMBuffer, from p: float3, volume: Float, reverb: Float = 0) {
        node.position = AVAudio3DPoint(x: p.x, y: p.y, z: p.z)
        // As much of the room as the placed sound has, so the two together keep its ring.
        node.reverbBlend = reverb
        node.volume = volume * AudioSystem.panShare
        start(node, b)
    }

    /// How much of a sound is left this far off: the environment's own fall-off (inverse, from 3 m).
    private func distanceGain(_ d: Float) -> Float {
        let p = environment.distanceAttenuationParameters
        let ref = p.referenceDistance, roll = p.rolloffFactor
        return ref / (ref + roll * (Swift.max(d, ref) - ref))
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

    /// Renders `seconds` of the mix in stereo, for tests.
    func renderStereo(seconds: Double) -> (left: [Float], right: [Float]) {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount) else { return ([], []) }
        var left: [Float] = [], right: [Float] = []
        var remaining = AVAudioFrameCount((seconds * AudioSystem.sampleRate).rounded())
        while remaining > 0 {
            let frames = Swift.min(remaining, buffer.frameCapacity)
            guard (try? engine.renderOffline(frames, to: buffer)) == .success, let data = buffer.floatChannelData else { break }
            let n = Int(buffer.frameLength)
            left += UnsafeBufferPointer(start: data[0], count: n)
            right += UnsafeBufferPointer(start: data[buffer.format.channelCount > 1 ? 1 : 0], count: n)
            remaining -= frames
        }
        return (left, right)
    }

    /// A stereo 16-bit WAV, to listen to a test's render.
    static func writeWAV(left: [Float], right: [Float], to url: URL) {
        guard let f = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2),
              let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(left.count)) else { return }
        b.frameLength = AVAudioFrameCount(left.count)
        for i in 0..<left.count {
            b.floatChannelData![0][i] = left[i]
            b.floatChannelData![1][i] = right[i]
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16]
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let file = try? AVAudioFile(forWriting: url, settings: settings) { try? file.write(from: b) }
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
            if own { playOwnShot(b) } else { queueShot(kind, at: pos + float3(0, 1.4, 0)) }
        case let .step(pos, own):
            let b = steps.randomElement()!
            if own { play2D(b, volume: AudioSystem.ownStepVolume) } else if inEarshot(pos, 25) { play3D(b, at: pos, volume: AudioSystem.otherStepVolume) }
        case let .impact(pos, metal):
            if inEarshot(pos, 40) { play3D(buffers[metal ? "ping" : "tick"]!, at: pos, volume: 0.45) }
        case let .hit(pos):
            if inEarshot(pos, 60) { play3D(buffers["thud"]!, at: pos, volume: 0.7) }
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
            // Close by, a blast is felt as much as heard, all round you: that goes by 40 m. Further off it is only
            // where it is, as loud as its distance leaves it (a car going up across the map is a far thud).
            let near = saturate(1 - length(pos - listener) / 40)
            if near > 0 { play2D(buffers["boom"]!, volume: 0.6 * near * near) }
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
        case let .ping(cue):
            switch cue {
            case .location: play2D(buffers["pingPlace"]!, volume: 0.42)
            case .enemy: play2D(buffers["pingEnemy"]!, volume: 0.5)
            case .reply: play2D(buffers["pingReply"]!, volume: 0.3)
            case .cancel: play2D(buffers["pingCancel"]!, volume: 0.3)
            }
        case let .plasma(pos, own):
            if own { play2D(buffers["plasma"]!, volume: 0.6) } else if inEarshot(pos, 320) { play3D(buffers["plasma"]!, at: pos, volume: 1.0) }
        case let .plasmaHit(pos):
            if inEarshot(pos, 160) { play3D(buffers["plasmaHit"]!, at: pos, volume: 0.85) }
        case let .katana(kind, pos, own):
            switch kind {
            case .deflect:
                // A bullet off the blade: heard well off, as a ricochet is.
                let b = buffers["katanaDeflect"]!
                if own { play2D(b, volume: 0.6) } else if inEarshot(pos, 90) { play3D(b, at: pos, volume: 1.0) }
            case .draw, .swing:
                let b = buffers[kind == .draw ? "katanaDraw" : "katanaSwing"]!
                if own { play2D(b, volume: kind == .draw ? 0.45 : 0.55) } else if inEarshot(pos, 45) { play3D(b, at: pos + float3(0, 1.2, 0), volume: 0.8) }
            }
        case let .mechDash(pos, own):
            if own { play2D(buffers["mechDash"]!, volume: 0.7) } else if inEarshot(pos, 400) { playMech(buffers["mechDash"]!, at: pos, volume: 1.0) }
        case let .sylvaraJet(pos, own, burst):
            // About 6 dB under a dash while they hold it up, 3 dB as they light: heard all match long, they mustn't tire.
            if own { play2D(buffers["mechDash"]!, volume: burst ? 0.5 : 0.35) } else if inEarshot(pos, 400) { playMech(buffers["mechDash"]!, at: pos, volume: burst ? 0.7 : 0.5) }
        case let .mechCannon(pos, own):
            guard !mechCannon.isEmpty else { return }
            let b = mechCannon[Int.random(in: 0..<mechCannon.count)]
            // In the cockpit: ahead and a little right, where the cannon is on its arm.
            if own { playMech(b, at: listener + listenerForward * 2 + listenerRight * 0.6, volume: 0.55) } else if inEarshot(pos, 700) { playMech(b, at: pos, volume: 1.0) }
        case let .vent(pos):
            if inEarshot(pos, 120) { play3D(buffers["vent"]!, at: pos, volume: 0.9) }
        case let .wallPing(pos):
            if inEarshot(pos, 150) { play3D(buffers["wallPing"]!, at: pos, volume: 0.8) }
        case let .jetPass(pos):
            if inEarshot(pos, 2500) { play3D(buffers["jet"]!, at: pos, volume: 1.0) }
        case let .megaBlast(pos):
            play3D(buffers["megaboom"]!, at: pos, volume: 1.0)
            // Felt as much as heard, all round you, a long way off.
            let near = saturate(1 - length(pos - listener) / 2500)
            if near > 0 { play2D(buffers["megaboom"]!, volume: 0.75 * near) }
        case let .announce(line):
            announce(line.rawValue)
        case let .mechHit(low):
            play2D(buffers["mechHit"]!, volume: 0.7)
            if low { play2D(buffers["mechLow"]!, volume: 0.35) }
        case let .lockTone(locked):
            play2D(buffers[locked ? "locked" : "locking"]!, volume: 0.4)
        case let .sniperCharge(pos, own):
            // Heard a long way off: it is the warning.
            if own { play2D(buffers["sniperCharge"]!, volume: 0.45) } else if inEarshot(pos, 450) { playMech(buffers["sniperCharge"]!, at: pos, volume: 1.0) }
        case let .sniperShot(pos, own):
            if own { play2D(buffers["sniperShot"]!, volume: 0.75) } else if inEarshot(pos, 900) { playMech(buffers["sniperShot"]!, at: pos, volume: 1.0) }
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
                // The anti-mech suit: its thrusters, the grapple's hook going out on its cable, and biting.
                case .boost: return ("m.launch", 0.55, 60)
                case .hookOut: return ("m.zip", 0.5, 40)
                case .hookIn: return ("m.kick", 0.65, 45)
                }
            }()
            guard let b = buffers[name] else { return }
            if own { play2D(b, volume: volume * 0.6) } else if inEarshot(pos, range) { play3D(b, at: pos + float3(0, 0.5, 0), volume: volume) }
        case let .knife(kind, pos, own):
            let (name, volume, range): (String, Float, Float) = {
                switch kind {
                case .swing: return ("k.swing", 0.5, 18)
                case .flesh: return ("k.flesh", 0.85, 30)
                case .metal: return ("k.metal", 0.6, 45)
                case .wall: return ("k.wall", 0.5, 25)
                }
            }()
            guard let b = buffers[name] else { return }
            if own { play2D(b, volume: volume * 0.8) } else if inEarshot(pos, range) { play3D(b, at: pos, volume: volume) }
        }
    }

    // MARK: other people's gunfire

    // What makes a busy match readable, as the big battle royales do it:
    // - Each gun has four sounds by distance. Close, the full crack, body and a short tail; then the crack dulls and
    //   the body thins; far off, only a low thump with an echo off the city behind it. No long rumbles: those are what
    //   piled up into a constant roar.
    // - Sound takes time to arrive (343 m/s), so a distant fight is heard a beat after its flashes.
    // - Only so many shots at once, and the quietest give way: a shooter has two voices at most (a long burst
    //   replaces its own oldest shot rather than stacking), and a shot 30 dB under the loudest one just heard isn't
    //   played, so far fights drop out while one is close and come back as it quietens.
    // - Little reverb close, none far: reverb has no direction, and on every shot it fills the air with a wash.

    private struct ShotVoice {
        let node: AVAudioPlayerNode
        var started: Double = -10
        var ends: Double = -10
        var level: Float = -200
        var pos = float3.zero
    }
    private enum ShotBand: Int, CaseIterable { case close, mid, far, distant }
    static let shotVoiceCount = 20
    /// Beyond this a shot isn't heard at all.
    static let shotRange: Float = 1300
    static let speedOfSound: Float = 343
    private var shotVoices: [ShotVoice] = []
    /// By weapon, band and variant.
    private var shotBank: [[[AVAudioPCMBuffer]]] = []
    private static let bandGain: [Float] = [1.0, 0.9, 1.3, 1.6]
    private static let bandReverb: [Float] = [0.1, 0.05, 0, 0]
    private var pendingShots: [(at: Double, kind: WeaponKind, pos: float3)] = []
    private var clock: Double = 0
    /// The level of the loudest shot heard lately, in dB, falling 15 dB a second.
    private var hdrTop: Float = -200

    private static func band(_ d: Float) -> ShotBand { d < 35 ? .close : d < 110 ? .mid : d < 350 ? .far : .distant }

    /// How loud a shot arrives, in dB: the environment's own fall-off (inverse, 3 m reference) and the band's level.
    private func arrivingLevel(_ d: Float, _ band: ShotBand) -> Float {
        20 * log10(Swift.max(distanceGain(d) * AudioSystem.bandGain[band.rawValue], 1e-6))
    }

    private func queueShot(_ kind: WeaponKind, at p: float3) {
        guard running, kind.rawValue < shotBank.count else { return }
        let d = length(p - listener)
        guard d < AudioSystem.shotRange else { return }
        pendingShots.append((clock + Double(d / AudioSystem.speedOfSound), kind, p))
        if d < 20 { playDueShots() }
    }

    private func playDueShots() {
        guard !pendingShots.isEmpty else { return }
        var i = 0
        while i < pendingShots.count {
            if pendingShots[i].at <= clock + 0.004 {
                let s = pendingShots.remove(at: i)
                startShot(s.kind, at: s.pos)
            } else {
                i += 1
            }
        }
    }

    private func startShot(_ kind: WeaponKind, at p: float3) {
        let d = length(p - listener)
        let band = AudioSystem.band(d)
        let level = arrivingLevel(d, band)
        // Drowned out by something much louder just now: not worth a voice.
        guard level > hdrTop - 30 else { return }
        func remaining(_ v: ShotVoice) -> Float {
            // A voice's claim fades as its sound does.
            let life = Swift.max(v.ends - v.started, 0.01)
            return v.level - 30 * Float(Swift.max(0, clock - v.started) / life)
        }
        var pick: Int?
        // The same shooter (or one right beside them) already has two shots ringing: replace the older.
        let mine = shotVoices.indices.filter { shotVoices[$0].ends > clock && length_squared(shotVoices[$0].pos - p) < 9 }
        if mine.count >= 2 {
            pick = mine.min { shotVoices[$0].started < shotVoices[$1].started }
        } else if let free = shotVoices.indices.first(where: { shotVoices[$0].ends <= clock }) {
            pick = free
        } else if let weakest = shotVoices.indices.min(by: { remaining(shotVoices[$0]) < remaining(shotVoices[$1]) }),
                  remaining(shotVoices[weakest]) < level {
            pick = weakest
        }
        guard let k = pick else { return }
        let variants = shotBank[kind.rawValue][band.rawValue]
        let b = variants[Int.random(in: 0..<variants.count)]
        let n = shotVoices[k].node
        n.position = AVAudio3DPoint(x: p.x, y: p.y, z: p.z)
        n.reverbBlend = AudioSystem.bandReverb[band.rawValue]
        let take = AudioSystem.bandGain[band.rawValue] * Float.random(in: 0.88...1.0)
        n.volume = take * AudioSystem.placedShare
        start(n, b)
        panned(panVoices[k], b, from: p, volume: take, reverb: n.reverbBlend)
        shotVoices[k].started = clock
        shotVoices[k].ends = clock + Double(b.frameLength) / AudioSystem.sampleRate
        shotVoices[k].level = level
        shotVoices[k].pos = p
        hdrTop = Swift.max(hdrTop, level)
    }

    /// A gun's character: the same numbers its own close-up sound is made from.
    private struct GunVoice { var crack: Float; var body: Float; var bodyFreq: Double; var tail: Float; var tailDecay: Double; var brightness: Float; var length: Double }

    /// One shot of a gun as heard from a distance band. Each call is a fresh take (its own noise, pitch a little off),
    /// so overlapping shots don't line up into a flanging whoosh.
    private func gunshot(_ g: GunVoice, band: ShotBand) -> AVAudioPCMBuffer {
        let pitch = Double.random(in: 0.96...1.04)
        switch band {
        case .close:
            return gunshot(duration: Swift.min(g.length, 0.5), crack: g.crack, body: g.body, bodyFreq: g.bodyFreq * pitch,
                           tail: g.tail * 0.45, tailDecay: g.tailDecay * 1.8, brightness: g.brightness)
        case .mid:
            return gunshot(duration: 0.38, crack: g.crack * 0.7, body: g.body * 0.65, bodyFreq: g.bodyFreq * pitch,
                           tail: g.tail * 0.25, tailDecay: g.tailDecay * 2.4, brightness: g.brightness * 0.45)
        case .far, .distant:
            // A dull report and, a moment later, its echo off the buildings: the crack's highs don't carry.
            let far = band == .far
            let cutoff: Float = far ? 0.07 : 0.035
            let echoAt = far ? Double.random(in: 0.11...0.2) : Double.random(in: 0.22...0.36)
            let echoGain: Float = far ? 0.32 : 0.45
            let decay = far ? 30.0 : 22.0
            var lp1: Float = 0, lp2: Float = 0, lpe: Float = 0
            let freq = g.bodyFreq * pitch * (far ? 0.9 : 0.75)
            return make(far ? 0.48 : 0.62) { t, _ in
                let noise = Float.random(in: -1...1)
                // Two poles, so it really is dull.
                lp1 += (noise - lp1) * cutoff * 2
                lp2 += (lp1 - lp2) * cutoff * 2
                let attack = Float(Swift.min(1, t / 0.002))
                let thump = (lp2 * 6 + Float(sin(2 * Double.pi * freq * t)) * 0.5) * Float(exp(-t * decay)) * attack
                // A first edge of mid frequencies, short, so the ear still has something to place it by.
                let edge = (noise - lp1) * 0.25 * Float(exp(-t * (far ? 260 : 400))) * g.crack
                var echo: Float = 0
                if t > echoAt {
                    let te = t - echoAt
                    lpe += (noise - lpe) * cutoff
                    echo = lpe * 5 * echoGain * Float(exp(-te * decay * 0.8)) * Float(Swift.min(1, te / 0.01))
                }
                return Swift.max(-1, Swift.min(1, (thump * g.body.squareRoot() + edge + echo) * 0.9))
            }
        }
    }

    private func buildShotBank(_ guns: [GunVoice]) {
        shotBank = guns.map { g in ShotBand.allCases.map { band in (0..<3).map { _ in gunshot(g, band: band) } } }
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

    // MARK: the dropship

    /// The dropship's engines: heard from inside while aboard, and from outside as it flies away once jumped.
    private var shipLoops: [AVAudioPlayerNode] = []
    private var shipLevels: [Float] = [0, 0]
    /// The music played aboard the ship (`Assets/audio/dropship_music.m4a`): from a file, not made here. It starts
    /// with the flight and fades out on the jump.
    private var music: AVAudioPlayer?
    /// Rendered offline for a test: the music, which plays to the speakers by itself, is left out.
    private let offline: Bool
    private var musicOn = false
    private var musicOffAt: Double?
    /// The recording's first seconds are silent.
    private static let musicLead: TimeInterval = 2.4
    private static let musicVolume: Float = 0.5

    /// Every frame: whether the player is aboard the dropship, and where the ship is while it is still flying.
    func setDropship(aboard: Bool, ship: float3?, dt: Float) {
        guard running else { return }
        if shipLoops.count == 2 {
            let targets: [Float] = [aboard ? 1 : 0, !aboard && ship != nil ? 1 : 0]
            for i in 0..<2 {
                let rate: Float = targets[i] > shipLevels[i] ? 2 : 0.8
                shipLevels[i] += (targets[i] - shipLevels[i]) * Swift.min(1, rate * dt)
            }
            shipLoops[0].volume = shipLevels[0] * 0.42
            shipLoops[1].volume = shipLevels[1] * 0.9
            if let p = ship { shipLoops[1].position = AVAudio3DPoint(x: p.x, y: p.y, z: p.z) }
        }
        let now = ProcessInfo.processInfo.systemUptime
        if offline { return }
        if aboard && !musicOn {
            musicOn = true
            musicOffAt = nil
            if music == nil {
                music = try? AVAudioPlayer(contentsOf: AssetPath.root.appendingPathComponent("audio/dropship_music.m4a"))
                music?.numberOfLoops = -1
                music?.prepareToPlay()
            }
            if let m = music {
                if !m.isPlaying { m.currentTime = AudioSystem.musicLead }
                m.volume = 0
                m.play()
                m.setVolume(muted ? 0 : AudioSystem.musicVolume, fadeDuration: 1.5)
            }
        } else if !aboard && musicOn {
            // Out of the door: the music fades under the wind.
            musicOn = false
            music?.setVolume(0, fadeDuration: 2.5)
            musicOffAt = now + 2.6
        }
        if let off = musicOffAt, now >= off {
            music?.stop()
            musicOffAt = nil
        }
    }

    // MARK: the announcer

    /// The announcer's lines as loaded, and when the one speaking now finishes: the next waits its turn.
    private var announcerLines: [String: AVAudioPlayer] = [:]
    private var announcerFreeAt: Double = 0
    private static let announcerVolume: Float = 0.95
    /// A line that would have to wait longer than this behind the others is left unsaid.
    private static let announcerStale: Double = 6

    /// Offline (a film's sound track): the lines as sounds through the mix, each started on the render's own clock.
    private var announcerBuffers: [String: AVAudioPCMBuffer] = [:]
    private var announcerDue: [(at: Double, buffer: AVAudioPCMBuffer)] = []
    private var announcerNode: AVAudioPlayerNode?

    /// Says one of the announcer's lines (`Assets/audio/announcer/<name>.m4a`), after any she is still saying.
    private func announce(_ name: String) {
        guard running, !muted else { return }
        if offline {
            announceOffline(name)
            return
        }
        let player: AVAudioPlayer
        if let known = announcerLines[name] {
            player = known
        } else {
            let url = AssetPath.root.appendingPathComponent("audio/announcer/\(name).m4a")
            guard let made = try? AVAudioPlayer(contentsOf: url) else { return }
            made.prepareToPlay()
            announcerLines[name] = made
            player = made
        }
        let now = ProcessInfo.processInfo.systemUptime
        let start = Swift.max(now, announcerFreeAt + 0.3)
        // Too many at once: one that would come this late is old news.
        guard start - now < AudioSystem.announcerStale else { return }
        announcerFreeAt = start + player.duration
        player.volume = AudioSystem.announcerVolume
        if start <= now + 0.01 {
            player.currentTime = 0
            player.play()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + (start - now)) { [weak self] in
                guard let self, self.running, !self.muted else { return }
                player.currentTime = 0
                player.play()
            }
        }
    }

    private func announceOffline(_ name: String) {
        let buffer: AVAudioPCMBuffer
        if let known = announcerBuffers[name] {
            buffer = known
        } else {
            let url = AssetPath.root.appendingPathComponent("audio/announcer/\(name).m4a")
            guard let file = try? AVAudioFile(forReading: url),
                  let made = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: made)) != nil else { return }
            announcerBuffers[name] = made
            buffer = made
        }
        let start = Swift.max(clock, announcerFreeAt + 0.3)
        guard start - clock < AudioSystem.announcerStale else { return }
        announcerFreeAt = start + Double(buffer.frameLength) / buffer.format.sampleRate
        announcerDue.append((start, buffer))
    }

    /// Offline: the lines due by now, started.
    private func sayDueLines() {
        // In the order said: each starts after the last.
        while let due = announcerDue.first, due.at <= clock + 0.004 {
            if announcerNode == nil {
                let n = AVAudioPlayerNode()
                engine.attach(n)
                engine.connect(n, to: engine.mainMixerNode, format: due.buffer.format)
                n.volume = AudioSystem.announcerVolume
                n.play()
                announcerNode = n
            }
            announcerNode?.scheduleBuffer(due.buffer, at: nil, options: [], completionHandler: nil)
            announcerDue.removeFirst()
        }
    }

    // MARK: the lobby

    /// The music in the menus and the lobby (`Assets/audio/lobby_music.*`), turned well down under everything else. It
    /// fades in when the menus come up and out when a match starts; without the file there is none.
    private var lobbyMusic: AVAudioPlayer?
    private var lobbyOn = false
    private var lobbyOffAt: Double?
    private static let lobbyVolume: Float = 0.5

    /// Every frame: whether the menus or the lobby are up.
    func setLobby(_ on: Bool) {
        guard running, !offline else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if on && !lobbyOn {
            lobbyOn = true
            lobbyOffAt = nil
            if lobbyMusic == nil {
                let dir = AssetPath.root.appendingPathComponent("audio")
                if let file = ["m4a", "mp3", "wav"].map({ dir.appendingPathComponent("lobby_music.\($0)") }).first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
                    lobbyMusic = try? AVAudioPlayer(contentsOf: file)
                    lobbyMusic?.numberOfLoops = -1
                    lobbyMusic?.prepareToPlay()
                }
            }
            if let m = lobbyMusic {
                m.volume = 0
                if !m.isPlaying { m.play() }
                m.setVolume(muted ? 0 : AudioSystem.lobbyVolume, fadeDuration: 2)
            }
        } else if !on && lobbyOn {
            lobbyOn = false
            lobbyMusic?.setVolume(0, fadeDuration: 1.5)
            lobbyOffAt = now + 1.6
        }
        if let off = lobbyOffAt, now >= off {
            // Paused, not stopped: back in the menus it carries on where it left off.
            lobbyMusic?.pause()
            lobbyOffAt = nil
        }
    }

    // MARK: running water

    /// Running water: a riffle's babble and a fall's roar, each a loop placed at the nearest loud water and set every
    /// frame (`setWater`). Still water is silent.
    private var waterLoops: [AVAudioPlayerNode] = []
    private var waterLevels: [Float] = [0, 0]
    private var waterSpots: [float3?] = [nil, nil]

    /// Where each sound is (the loudest spot near the listener) and how loud it is there, 0 to 1; nil for none.
    func setWater(babble: (float3, Float)?, roar: (float3, Float)?, dt: Float) {
        guard running, waterLoops.count == 2 else { return }
        for (i, want) in [babble, roar].enumerated() {
            let target = want?.1 ?? 0
            // Slow in and out, so walking along a river it never clicks or jumps from one riffle to the next.
            waterLevels[i] += (target - waterLevels[i]) * Swift.min(1, 1.5 * dt)
            if let p = want?.0 {
                let q = waterSpots[i].map { $0 + (p - $0) * Swift.min(1, 2 * dt) } ?? p
                waterSpots[i] = q
                waterLoops[i].position = AVAudio3DPoint(x: q.x, y: q.y, z: q.z)
            }
            waterLoops[i].volume = waterLevels[i] * [0.55, 0.7][i]
        }
    }

    private func startLoops() {
        if waterLoops.isEmpty {
            for name in ["w.babble", "w.roar"] {
                guard let b = buffers[name] else { continue }
                let n = AVAudioPlayerNode()
                engine.attach(n)
                engine.connect(n, to: environment, format: format)
                n.renderingAlgorithm = .HRTFHQ
                // Next to no reverb: it doesn't fall away with distance, and water a long way off should.
                n.reverbBlend = 0.03
                n.volume = 0
                n.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
                waterLoops.append(n)
            }
        }
        if shipLoops.isEmpty, let b = buffers["d.engine"] {
            // Inside the ship: the cabin all round, the same in both ears.
            let inside = AVAudioPlayerNode()
            engine.attach(inside)
            engine.connect(inside, to: engine.mainMixerNode, format: format)
            inside.volume = 0
            inside.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
            // Outside, once jumped: the ship itself, flying on and away.
            let outside = AVAudioPlayerNode()
            engine.attach(outside)
            engine.connect(outside, to: environment, format: format)
            outside.renderingAlgorithm = .HRTFHQ
            outside.reverbBlend = 0.05
            outside.volume = 0
            outside.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
            shipLoops = [inside, outside]
        }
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

    /// The knife: a short swish through the air that rises as the blade speeds up; the dull, wet thud of a blade going
    /// in, with a tear of cloth on top; a bright clang off a mech or the suit; a gritty scrape off a wall.
    private func buildKnifeSounds() {
        var low: Float = 0, lower: Float = 0
        buffers["k.swing"] = make(0.24) { t, _ in
            let n = Float.random(in: -1...1)
            let k: Float = 0.08 + 0.5 * Float(Swift.min(t / 0.12, 1))
            low += (n - low) * k
            lower += (low - lower) * 0.08
            let env = Float(sin(Double.pi * Swift.min(t / 0.2, 1)))
            return (low - lower) * env * env * 1.4
        }
        var wet: Float = 0
        buffers["k.flesh"] = make(0.22) { t, _ in
            let n = Float.random(in: -1...1)
            wet += (n - wet) * 0.12
            let thud = Float(sin(2 * Double.pi * (140 - 200 * t) * t) * exp(-t * 28)) * 0.7
            let body = wet * 2.2 * Float(exp(-t * 22))
            let tear = n * 0.35 * Float(exp(-t * 60))
            return thud + body + tear
        }
        buffers["k.metal"] = make(0.5) { t, _ in
            let w = 2 * Double.pi * t
            let ring = sin(w * 1630) + 0.7 * sin(w * 2470) + 0.45 * sin(w * 3910) + 0.3 * sin(w * 5230)
            return Float(ring * exp(-t * 9)) * 0.28 + Float.random(in: -1...1) * 0.5 * Float(exp(-t * 150))
        }
        var grit: Float = 0
        buffers["k.wall"] = make(0.18) { t, _ in
            let n = Float.random(in: -1...1)
            grit += (n - grit) * 0.45
            let rasp = grit * Float(exp(-t * 18)) * (0.6 + 0.4 * Float(sin(2 * Double.pi * 90 * t)))
            let tick = Float(sin(2 * Double.pi * 2900 * t) * exp(-t * 70)) * 0.3
            return rasp + tick
        }
    }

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

    /// A buffer scaled so its loudest moment is `peak`.
    private func normalized(_ b: AVAudioPCMBuffer, peak: Float) -> AVAudioPCMBuffer {
        let d = b.floatChannelData![0], n = Int(b.frameLength)
        var top: Float = 0
        for i in 0..<n { top = Swift.max(top, abs(d[i])) }
        guard top > 0 else { return b }
        let k = peak / top
        for i in 0..<n { d[i] *= k }
        return b
    }

    /// The mechs': the dash's thrusters and the cannon's rounds (picked by ear from a few made to sample).
    private func buildMechSounds() {
        func coef(_ hz: Double) -> Float { Float(1 - exp(-2 * .pi * hz / AudioSystem.sampleRate)) }
        func env(_ t: Double, _ attack: Double, _ decay: Double) -> Float { Float(Swift.min(t / attack, 1) * exp(-Swift.max(t - attack, 0) * decay)) }
        func soft(_ x: Float, _ drive: Float) -> Float { tanh(x * drive) / tanh(drive) }

        // The dash ("jet burst"): an ignition crack, a roaring blast of thrust that opens up and dies away, a rumble,
        // and a deep thump under it.
        var hp: Float = 0, roarLP: Float = 0, rumbleLP: Float = 0, phase: Double = 0
        buffers["mechDash"] = normalized(make(1.3) { t, _ in
            let n = Float.random(in: -1...1), n2 = Float.random(in: -1...1)
            hp += (n - hp) * coef(2500)
            let crack = (n - hp) * env(t, 0.001, 70) * 0.9
            let cutoff = 500 + 3200 * exp(-pow((t - 0.12) / 0.16, 2)) + 600 * exp(-t * 3)
            roarLP += (n - roarLP) * coef(cutoff)
            let roar = roarLP * env(t, 0.02, 3.2) * 1.6
            rumbleLP += (n2 - rumbleLP) * coef(120)
            let rumble = rumbleLP * env(t, 0.03, 2.5) * 3.0
            phase += 2 * .pi * (38 + 52 * exp(-t * 9)) / AudioSystem.sampleRate
            let thump = Float(sin(phase)) * env(t, 0.003, 9) * 0.9
            return soft(crack + roar + rumble + thump, 1.6)
        }, peak: 0.85)

        // The cannon ("pulse cannon", deeper): a hard chirp dropping like a stone to a low growl, a deep thump with a
        // sub under it, the body of the blast, and a quick electric fizz. Three takes, so a burst isn't one sound
        // repeated.
        func pulse(top: Double, floor: Double, thumpFrom: Double, thumpTo: Double, sub: Double, subAmount: Float, chirpAmount: Float,
                   length: Double) -> AVAudioPCMBuffer {
            var chirpPh: Double = 0, thumpPh: Double = 0, hpS: Float = 0, fizzLP: Float = 0, bodyLP: Float = 0
            return normalized(make(length) { t, _ in
                let n = Float.random(in: -1...1)
                chirpPh += 2 * .pi * (floor + top * exp(-t * 42)) / AudioSystem.sampleRate
                let chirp = Float(tanh(sin(chirpPh) * 3) * exp(-t * 14)) * chirpAmount
                thumpPh += 2 * .pi * (thumpTo + (thumpFrom - thumpTo) * exp(-t * 22)) / AudioSystem.sampleRate
                let thump = Float(sin(thumpPh)) * env(t, 0.001, 14) * 1.15
                hpS += (n - hpS) * coef(2500)
                fizzLP += ((n - hpS) - fizzLP) * coef(7000)
                let fizz = fizzLP * env(t, 0.0008, 55) * 0.35
                let low = Float(sin(2 * .pi * sub * t)) * env(t, 0.004, 9) * subAmount
                bodyLP += (n - bodyLP) * coef(450)
                let body = bodyLP * env(t, 0.002, 20) * 0.5
                return soft(chirp + thump + fizz + low + body, 1.7)
            }, peak: 0.8)
        }
        // The katana: drawn, a bright ring of steel off the guard and the laser's hum coming up under it; a cut, a
        // quick rush of air past the blade, a low hum of the laser riding it, and a faint fizz.
        var drawPh: Double = 0, humPh: Double = 0
        buffers["katanaDraw"] = normalized(make(0.7) { t, _ in
            drawPh += 2 * .pi * (2600 + 900 * Swift.min(t / 0.25, 1)) / AudioSystem.sampleRate
            let ring = Float(sin(drawPh) + 0.5 * sin(drawPh * 1.51)) * env(t, 0.004, 7) * 0.35
            let scrape = Float.random(in: -1...1) * env(t, 0.01, 18) * Float(Swift.min(t / 0.12, 1)) * 0.25
            humPh += 2 * .pi * (95 + 25 * Swift.min(t / 0.3, 1)) / AudioSystem.sampleRate
            let hum = Float(sin(humPh) + 0.3 * sin(humPh * 2)) * Float(Swift.min(t / 0.18, 1)) * env(t, 0.2, 2.5) * 0.45
            return soft(ring + scrape + hum, 1.3)
        }, peak: 0.7)
        var swLP: Float = 0, swHP: Float = 0, swPh: Double = 0
        buffers["katanaSwing"] = normalized(make(0.45) { t, _ in
            let n = Float.random(in: -1...1)
            // The rush: noise swept up through a band and down again as the blade comes past.
            let sweep = Float(exp(-pow((t - 0.12) / 0.07, 2)))
            swLP += (n - swLP) * coef(900 + 2400 * Double(sweep))
            swHP += (swLP - swHP) * coef(250)
            let air = (swLP - swHP) * sweep * 1.4
            swPh += 2 * .pi * (120 + 60 * Double(sweep)) / AudioSystem.sampleRate
            let hum = Float(sin(swPh) + 0.25 * sin(swPh * 3)) * sweep * 0.35
            let fizz = (n - swLP) * sweep * 0.08
            return soft(air + hum + fizz, 1.4)
        }, peak: 0.65)

        // A bullet glancing off the blade: a hard click, then the steel ringing high and inharmonic, a whine of the
        // round going off, and the laser's buzz knocked.
        var dfPh = [Double](repeating: 0, count: 4), whinePh: Double = 0, dfLP: Float = 0
        let partials: [(Double, Float, Double)] = [(2870, 0.5, 9), (4410, 0.36, 12), (6230, 0.24, 16), (8120, 0.14, 22)]
        buffers["katanaDeflect"] = normalized(make(0.55) { t, _ in
            let n = Float.random(in: -1...1)
            dfLP += (n - dfLP) * coef(5000)
            let click = (n - dfLP) * env(t, 0.0003, 160) * 0.9
            var ring: Float = 0
            for (k, p) in partials.enumerated() {
                dfPh[k] += 2 * .pi * p.0 / AudioSystem.sampleRate
                ring += Float(sin(dfPh[k])) * p.1 * env(t, 0.0008, p.2)
            }
            whinePh += 2 * .pi * (3300 - 1700 * Swift.min(t / 0.18, 1)) / AudioSystem.sampleRate
            let whine = Float(sin(whinePh)) * env(t, 0.01, 11) * 0.12
            return soft(click + ring + whine, 1.5)
        }, peak: 0.75)

        mechCannon = (0..<3).map { _ in
            pulse(top: 1100, floor: 110, thumpFrom: 75, thumpTo: 34, sub: 42, subAmount: 0.6, chirpAmount: 0.42, length: 0.5)
        }
    }

    private func buildSounds() {
        let guns = [
            GunVoice(crack: 0.75, body: 0.5, bodyFreq: 170, tail: 0.3, tailDecay: 11, brightness: 0.55, length: 0.55),
            // AKM: a deep, chesty bark
            GunVoice(crack: 0.8, body: 1.0, bodyFreq: 98, tail: 0.55, tailDecay: 7.5, brightness: 0.5, length: 0.85),
            GunVoice(crack: 1.0, body: 1.0, bodyFreq: 74, tail: 0.85, tailDecay: 4.2, brightness: 0.75, length: 1.5),
            // M4: a sharper, brighter crack with less low end
            GunVoice(crack: 1.0, body: 0.62, bodyFreq: 148, tail: 0.42, tailDecay: 9, brightness: 0.82, length: 0.7),
            // MP5: 9 mm from a short barrel, a quick high snap with almost no tail
            GunVoice(crack: 0.5, body: 0.5, bodyFreq: 235, tail: 0.14, tailDecay: 17, brightness: 0.38, length: 0.34),
            // Desert Eagle: a heavy boom, close to the marksman rifle but shorter
            GunVoice(crack: 1.0, body: 1.0, bodyFreq: 86, tail: 0.7, tailDecay: 5.5, brightness: 0.6, length: 1.1),
            // M249: the M4's round from a heavier gun, with more thump and a tail that stacks up in a long burst
            GunVoice(crack: 0.95, body: 0.85, bodyFreq: 118, tail: 0.5, tailDecay: 7.5, brightness: 0.68, length: 0.8),
            // Grenades aren't fired, but the list is indexed by weapon kind.
            GunVoice(crack: 0, body: 0, bodyFreq: 100, tail: 0, tailDecay: 10, brightness: 0.5, length: 0.1),
            // The launchers make their own sounds (`Launchers.swift`): these only keep the list in step with the kinds.
            GunVoice(crack: 0, body: 0, bodyFreq: 100, tail: 0, tailDecay: 10, brightness: 0.5, length: 0.1),
            GunVoice(crack: 0, body: 0, bodyFreq: 100, tail: 0, tailDecay: 10, brightness: 0.5, length: 0.1),
            // FAL: a full-power 7.62 NATO round, heavier than any of the 5.56s and the AK. A hard crack, a deep chest
            // punch lower than the AK's, and a long rolling tail; short of the marksman rifle's boom only in its length.
            GunVoice(crack: 1.0, body: 1.15, bodyFreq: 76, tail: 0.95, tailDecay: 3.0, brightness: 0.7, length: 1.6),
        ]
        assert(guns.count == WeaponKind.allCases.count)
        // Your own gun, close up and in full.
        shotSounds = guns.map { gunshot(duration: $0.length, crack: $0.crack, body: $0.body, bodyFreq: $0.bodyFreq, tail: $0.tail, tailDecay: $0.tailDecay, brightness: $0.brightness) }
        buildShotBank(guns)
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
        // The pilot's own mech hit: a heavy blow on the hull and the plate ringing after it; and, with its armour low,
        // two short alarm tones.
        var hlp: Float = 0
        buffers["mechHit"] = make(0.45) { t, _ in
            let n = Float.random(in: -1...1)
            hlp += (n - hlp) * 0.18
            let blow = hlp * 2.2 * Float(exp(-t * 55)) + Float(sin(2 * .pi * 58 * t) * exp(-t * 14)) * 0.8
            let ring = Float(sin(2 * .pi * 830 * t) * 0.18 + sin(2 * .pi * 1390 * t) * 0.1) * Float(exp(-t * 9))
            return blow + ring
        }
        buffers["mechLow"] = make(0.42) { t, _ in
            let on = (t > 0.18 && t < 0.3) || t < 0.12
            return on ? (sin(2 * .pi * 990 * t) > 0 ? Float(0.32) : -0.32) : 0
        }
        // A rocket locking on: a short tone over and over; locked, a higher, harder one.
        buffers["locking"] = make(0.07) { t, _ in Float(sin(2 * .pi * 1250 * t)) * 0.4 * Float(exp(-t * 20)) }
        buffers["locked"] = make(0.1) { t, _ in (sin(2 * .pi * 1900 * t) > 0 ? Float(0.36) : -0.36) * Float(exp(-t * 12)) }
        // A hex's bomb (`HexGame.swift`): a hard crack, a roar, then a deep rumble rolling on for seconds under a falling
        // sub-bass sweep.
        var mlp: Float = 0, mlp2: Float = 0, mlp3: Float = 0
        buffers["megaboom"] = make(8.0) { t, _ in
            let n = Float.random(in: -1...1)
            mlp += (n - mlp) * 0.25
            mlp2 += (n - mlp2) * 0.03
            mlp3 += (n - mlp3) * 0.006
            let crack = n * Float(exp(-t * 28)) * 0.9 + mlp * Float(exp(-t * 6)) * 1.4
            let roar = mlp2 * 5 * Float(exp(-t * 1.1))
            let rumble = mlp3 * 18 * Float(exp(-t * 0.45)) * Float(1 - exp(-t * 3))
            let sub = Float(sin(2 * .pi * (48 * t - 2.4 * t * t))) * Float(exp(-t * 0.6)) * 0.7
            return Swift.max(-1, Swift.min(1, crack + roar + rumble + sub))
        }
        // A bomber going over (`HexGame.swift`): a tearing roar that swells and fades, a turbine's whine falling under it.
        var jlp: Float = 0, jlp2: Float = 0
        buffers["jet"] = make(5.0) { t, _ in
            let n = Float.random(in: -1...1)
            jlp += (n - jlp) * 0.09
            jlp2 += (n - jlp2) * 0.018
            let env = Float(exp(-pow((t - 1.6) / 1.0, 2))) + 0.35 * Float(exp(-pow((t - 2.6) / 1.6, 2)))
            let whine = Float(sin(2 * .pi * (1150 - 140 * t) * t)) * 0.05
            return Swift.max(-1, Swift.min(1, (jlp * 1.6 + jlp2 * 4.0 + whine) * env))
        }
        // A hex wall struck (`HexGame.swift`): a bright electric ping falling away, with a crackle under it.
        buffers["wallPing"] = make(0.7) { t, _ in
            let f = 1800 * exp(-t * 2.2) + 700
            let a = sin(2 * .pi * f * t) + 0.45 * sin(2 * .pi * f * 1.51 * t) + 0.25 * sin(2 * .pi * 260 * t)
            let crackle = Float.random(in: -1...1) * 0.25 * Float(exp(-t * 26))
            return Float(a * exp(-t * 6.5)) * 0.42 + crackle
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
        // Pings (`Comms.swift`). A place or a thing: two soft bell notes rising, a fifth apart. An enemy: three quick
        // hard notes, lower and reedy, the last one up, which cuts through gunfire. A bot's answer: one low soft note.
        // A marker taken down: the place sound's two notes falling.
        buffers["pingPlace"] = make(0.42) { t, _ in
            let second: Bool = t >= 0.07
            let f: Double = second ? 1567.98 : 1046.5
            let x: Double = second ? t - 0.07 : t
            let w: Double = 2 * Double.pi * f * x
            let bell: Double = sin(w) + 0.25 * sin(w * 2.76) * exp(-x * 30)
            let decay: Double = second ? 9 : 22
            return Float(bell * exp(-x * decay)) * 0.42
        }
        buffers["pingEnemy"] = make(0.4) { t, _ in
            let i: Int = Swift.min(2, Int(t / 0.075))
            let notes: [Double] = [740.0, 740.0, 987.77]
            let x: Double = t - Double(i) * 0.075
            let w: Double = 2 * Double.pi * notes[i] * x
            let reed: Double = sin(w) + 0.45 * sin(w * 3) + 0.22 * sin(w * 5)
            let decay: Double = i == 2 ? 11 : 34
            let env: Double = Swift.min(x / 0.004, 1) * exp(-x * decay)
            return Float(reed * env) * 0.34
        }
        buffers["pingReply"] = make(0.25) { t, _ in
            let w: Double = 2 * Double.pi * 587.33 * t
            let tone: Double = sin(w) + 0.2 * sin(w * 2)
            let env: Double = Swift.min(t / 0.01, 1) * exp(-t * 16)
            return Float(tone * env) * 0.4
        }
        buffers["pingCancel"] = make(0.25) { t, _ in
            let second: Bool = t >= 0.06
            let f: Double = second ? 783.99 : 1046.5
            let x: Double = second ? t - 0.06 : t
            let decay: Double = second ? 18 : 30
            return Float(sin(2 * Double.pi * f * x) * exp(-x * decay)) * 0.35
        }
        // The ANVIL's plasma cannon: a falling electric zap over a heavy low thump, with a crackle as it leaves the fist.
        var zapPhase: Double = 0, zapLP: Float = 0
        buffers["plasma"] = make(0.5) { t, _ in
            let f = 165 + 1250 * exp(-t * 17)
            zapPhase += 2 * .pi * f / AudioSystem.sampleRate
            let zap = Float(sin(zapPhase + 2.4 * sin(zapPhase * 0.5)) * exp(-t * 8.5)) * 0.5
            let thump = Float(sin(2 * .pi * (70 - 25 * Swift.min(t, 0.2)) * t) * exp(-t * 13)) * 0.7
            let n = Float.random(in: -1...1)
            zapLP += (n - zapLP) * 0.25
            let crackle = (n - zapLP) * Float(exp(-t * 32)) * 0.45
            let hum = Float(sin(2 * .pi * 110 * t) * sin(2 * .pi * 7 * t) * exp(-t * 6)) * 0.12
            return Swift.max(-1, Swift.min(1, (zap + thump + crackle + hum) * 0.95))
        }
        // A bolt bursting: a sharp crack, a hiss that sizzles away, and a soft whump under it.
        var hitLP: Float = 0, hitHP: Float = 0
        buffers["plasmaHit"] = make(0.6) { t, _ in
            let n = Float.random(in: -1...1)
            hitLP += (n - hitLP) * 0.5
            hitHP += (n - hitHP) * 0.08
            let crack = (n - hitHP) * Float(exp(-t * 60)) * 0.7
            let sizzle = (hitLP - hitHP) * Float(exp(-t * 7)) * (Float.random(in: 0...1) < 0.9 ? 0.5 : 1.2)
            let whump = Float(sin(2 * .pi * (95 - 50 * Swift.min(t, 0.25)) * t) * exp(-t * 16)) * 0.6
            return Swift.max(-1, Swift.min(1, crack + sizzle + whump))
        }
        // Venting: a release of steam, loud at first and dying away, with a low rumble of the pumps behind it.
        var ventLP: Float = 0, ventHP: Float = 0
        buffers["vent"] = make(2.0) { t, _ in
            let n = Float.random(in: -1...1)
            ventLP += (n - ventLP) * 0.35
            ventHP += (ventLP - ventHP) * 0.04
            let attack = Float(Swift.min(t / 0.04, 1))
            let hiss = (ventLP - ventHP) * attack * Float(exp(-t * 1.6)) * 0.9
            let rumble = Float(sin(2 * .pi * 48 * t) * exp(-t * 2.5)) * 0.25
            return Swift.max(-1, Swift.min(1, hiss + rumble))
        }
        // SYLVARA's rifle charging: a whine climbing for two seconds over a hum, beeping faster and faster to the end.
        var chargePhase: Double = 0, beepPhase: Double = 0
        buffers["sniperCharge"] = make(2.05) { t, _ in
            let x = Swift.min(t / 2.0, 1)
            let f = 220 + 1500 * x * x
            chargePhase += 2 * .pi * f / AudioSystem.sampleRate
            let whine = Float(sin(chargePhase) + 0.3 * sin(chargePhase * 2.01)) * Float(0.18 + 0.22 * x)
            let hum = Float(sin(2 * .pi * 82 * t) * (0.5 + 0.5 * sin(2 * .pi * (3 + 9 * x) * t))) * 0.16
            // Beeps: four a second at first, sixteen at the end.
            beepPhase += (4 + 12 * x * x) / AudioSystem.sampleRate
            let inBeep = beepPhase.truncatingRemainder(dividingBy: 1) < 0.35
            let beep = inBeep ? Float(sin(2 * .pi * 2350 * t)) * 0.16 : 0
            let tail = Float(Swift.min(1, (2.05 - t) / 0.03))
            return Swift.max(-1, Swift.min(1, (whine + hum + beep) * tail))
        }
        // The shot: a hard crack, an electric snap, and a deep boom that rolls away.
        var shotLP: Float = 0, shotHP: Float = 0, snapPhase: Double = 0
        buffers["sniperShot"] = normalized(make(2.2) { t, _ in
            let n = Float.random(in: -1...1)
            shotLP += (n - shotLP) * 0.12
            shotHP += (n - shotHP) * 0.6
            let crack = (n - shotHP * 0.5) * Float(exp(-t * 55)) * 0.9
            snapPhase += 2 * .pi * (3200 * exp(-t * 30) + 140) / AudioSystem.sampleRate
            let snap = Float(sin(snapPhase)) * Float(exp(-t * 18)) * 0.45
            let boom = Float(sin(2 * .pi * (58 - 22 * Swift.min(t, 0.6)) * t)) * Float(exp(-t * 3.2)) * 0.8
            let roll = shotLP * Float(exp(-t * 1.6)) * 1.4
            return Swift.max(-1, Swift.min(1, crack + snap + boom + roll))
        }, peak: 0.95)
        buildMechSounds()
        buffers["kill"] = make(0.22) { t, _ in
            let f = t < 0.08 ? 1400.0 : 2100.0
            return Float(sin(2 * .pi * f * t) * exp(-(t < 0.08 ? t : t - 0.08) * 26)) * 0.5
        }
        buildKnifeSounds()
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
        buildShipSounds()
    }

    /// A loop with no seam: made a little long, then its overrun faded into its start.
    private func seamless(_ seconds: Double, _ gen: (Double) -> Float) -> AVAudioPCMBuffer {
        let n = Int(seconds * AudioSystem.sampleRate), over = Int(0.4 * AudioSystem.sampleRate)
        var raw = [Float](repeating: 0, count: n + over)
        for i in raw.indices { raw[i] = gen(Double(i) / AudioSystem.sampleRate) }
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        b.frameLength = AVAudioFrameCount(n)
        let d = b.floatChannelData![0]
        for i in 0..<n { d[i] = raw[i] }
        for i in 0..<over {
            let w = Float(i) / Float(over)
            d[i] = raw[i] * w + raw[n + i] * (1 - w)
        }
        return b
    }

    private func buildWaterSounds() {
        // A riffle: the hiss of broken water and, over it, bubbles, each a little rising ring that dies in a few
        // hundredths of a second.
        var hiss: Float = 0, hiss2: Float = 0, swell: Float = 0
        var bubbles: [(start: Double, freq: Double, rise: Double, amp: Float, decay: Double)] = []
        var next = 0.0
        while next < 6.4 {
            bubbles.append((next, Double.random(in: 380...2200), Double.random(in: 1.5...5), Float.random(in: 0.04...0.22), Double.random(in: 25...70)))
            next += Double.random(in: 0.004...0.03)
        }
        var cursor = 0
        buffers["w.babble"] = seamless(6.0) { t in
            let n = Float.random(in: -1...1)
            hiss += (n - hiss) * 0.45
            hiss2 += (hiss - hiss2) * 0.5
            swell += (Float.random(in: -1...1) - swell) * 0.0004
            var b: Float = 0
            while cursor < bubbles.count && bubbles[cursor].start + 0.12 < t { cursor += 1 }
            var k = cursor
            while k < bubbles.count && bubbles[k].start <= t {
                let e = bubbles[k], a = t - e.start
                if a < 0.12 { b += e.amp * Float(sin(2 * .pi * e.freq * a * (1 + e.rise * a)) * exp(-a * e.decay)) }
                k += 1
            }
            return (hiss - hiss2) * 0.5 * (0.8 + 6 * swell) + b * 0.8
        }
        // A fall: a deep, steady roar with spray hissing over it.
        var r1: Float = 0, r2: Float = 0, r3: Float = 0, spray: Float = 0, spray2: Float = 0
        buffers["w.roar"] = seamless(5.0) { t in
            let n = Float.random(in: -1...1)
            r1 += (n - r1) * 0.02
            r2 += (r1 - r2) * 0.05
            r3 += (n - r3) * 0.12
            spray += (n - spray) * 0.6
            spray2 += (spray - spray2) * 0.4
            let throb = Float(0.85 + 0.15 * sin(2 * .pi * 0.6 * t))
            return Swift.max(-1, Swift.min(1, r2 * 9 * throb + r3 * 0.9 + (spray - spray2) * 0.35))
        }
    }

    /// Filtered noise shaped by an envelope: the base of nearly every movement sound.
    private func noisy(_ seconds: Double, cutoff: Float, _ envelope: @escaping (Double) -> Float) -> AVAudioPCMBuffer {
        var lp: Float = 0
        return make(seconds) { t, _ in
            lp += (Float.random(in: -1...1) - lp) * cutoff
            return lp * envelope(t)
        }
    }

    /// The dropship's engines, a loop: two turboprops a little out of tune with each other, so their drone throbs
    /// slowly, the blades' buzz over it, a deep rumble through the airframe, and the rush of air past the hull.
    private func buildShipSounds() {
        var rumble: Float = 0, rumble2: Float = 0, air: Float = 0
        let f1: Double = 96, f2: Double = 96 * 1.012
        let harmonics: [(Double, Double)] = [(1, 0.22), (2, 0.24), (3, 0.16), (4, 0.12), (6, 0.05)]
        buffers["d.engine"] = seamless(6) { t in
            let n = Float.random(in: -1...1)
            rumble += (n - rumble) * 0.012
            rumble2 += (rumble - rumble2) * 0.02
            air += (n - air) * 0.18
            var drone: Double = 0
            for (k, g) in harmonics {
                let a: Double = sin(2 * .pi * f1 * k * t)
                let b: Double = sin(2 * .pi * f2 * k * t + 0.7 * k)
                drone += g * (a + b)
            }
            // The blades: a buzz at four times the turn, coming and going a little.
            let swell: Double = 0.5 + 0.5 * sin(2 * .pi * 0.35 * t)
            let buzz: Double = (sin(2 * .pi * f1 * 4 * t) + 0.5 * sin(2 * .pi * f2 * 4 * t)) * swell * 0.1
            let body = Float(drone * 0.5 + buzz)
            let mix: Float = body * 0.6 + rumble2 * 4 + air * 0.4
            return Swift.max(-1, Swift.min(1, mix))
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
        buildWaterSounds()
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
