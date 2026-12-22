import AVFoundation
import AudioToolbox
import Foundation
import simd

/// The game's sound: its effects, where they are heard from, and how loud. The effects are the project's own, so there is
/// nothing to license: made ahead of time by `Tools/sfx` and kept as files (`SoundBank.swift`), or, those that aren't
/// there, synthesized at launch.
final class AudioSystem {
    let engine = AVAudioEngine()
    let environment = AVAudioEnvironmentNode()
    /// Zombie mode's voices and sounds (`ZombieAudio.swift`).
    let zombieKit = ZombieAudioKit()
    private var spatial: [AVAudioPlayerNode] = []
    /// Sounds in both ears, placed nowhere: each one's last volume, and when its sound ends, so a sound can go on one
    /// that needs no time to settle (`play2D`).
    private var flat: [AVAudioPlayerNode] = []
    private var flatVolume: [Float] = []
    private var flatEnds: [Double] = []
    /// Only ever play the player's own gunfire, so nothing else can cut it off, however much is going on: their guns'
    /// (and their ANVIL's plasma fists'), and on voices of its own their mech's cannon, a little to the right where it is
    /// on its arm. Neither ever changes volume or side (`tuneOwnGuns`), so a shot of theirs never waits for a voice to
    /// settle (`play2D`) nor starts at the level or on the side of the sound before it.
    private var ownShots: [AVAudioPlayerNode] = []
    private var nextOwnShot = 0
    private var ownCannon: [AVAudioPlayerNode] = []
    private var nextOwnCannon = 0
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
    /// The mechs' sounds (`Mech.swift`), each placed and panned, from voices of their own so a cannon's rounds don't
    /// take everyone else's: long ones (a dash, a charge, a shot, a landing, a stroke), which never cut off a charge
    /// still sounding if anything else can go; the cannons' rounds and the rockets; and their feet. The player's own
    /// mech's feet and landings are in both ears, on voices of their own.
    fileprivate struct MechVoice {
        let node: AVAudioPlayerNode
        let pan: AVAudioPlayerNode
        var ends: Double = -10
        var charge = false
        /// How loud its last sound reached the listener (its volume and distance), to tell whether the next needs time
        /// to settle (`startSettled`). A new voice is at full volume.
        var gain: Float = 1
    }
    fileprivate var mechLong: [MechVoice] = []
    fileprivate var mechGuns: [MechVoice] = []
    fileprivate var mechFeet: [MechVoice] = []
    fileprivate var nextMechGun = 0
    fileprivate var nextMechFoot = 0
    fileprivate var ownMech: [AVAudioPlayerNode] = []
    fileprivate var ownMechGain: [Float] = Array(repeating: 1, count: 8)
    fileprivate var ownMechEnds: [Double] = Array(repeating: -10, count: 8)
    /// A moment of silence, for the voices of one channel and those of two.
    fileprivate var settleQuiet: [Bool: AVAudioPCMBuffer] = [:]
    /// Each mech sound by how far off it is heard from (`MechBand`), a few takes of each.
    fileprivate var mechBank: [String: [[AVAudioPCMBuffer]]] = [:]
    /// Mech sounds on their way here at the speed of sound.
    fileprivate var pendingMech: [(at: Double, play: () -> Void)] = []
    /// The footfall take last played for each kind and foot, so the same one doesn't come twice running.
    fileprivate var lastStep: [Int: Int] = [:]
    /// The player's own mech, while they pilot one: where its hull is, so what sounds on it is heard in the cockpit.
    fileprivate var ownHull: (pos: float3, radius: Float, height: Float)?
    /// When the player's own mech was last heard walking through something.
    private var lastUnderfoot: Double = -1
    /// The cockpit's loops (`setMechAmbience`): its reactor, its servos and its cannon spinning (each pitched by a
    /// varispeed), and the armour alarm; and the voices for SYLVARA's jets (the player's own first, in both ears; then
    /// the two nearest others, placed): each a low roar, a high one (pitched) and the wind.
    fileprivate var cockpitLoops: [AVAudioPlayerNode] = []
    fileprivate var cockpitSpeed: [AVAudioUnitVarispeed] = []
    fileprivate var cockpitLevels: [Float] = [0, 0, 0, 0]
    fileprivate struct JetVoice {
        let low: AVAudioPlayerNode
        let high: AVAudioPlayerNode
        let wind: AVAudioPlayerNode
        let speed: AVAudioUnitVarispeed
        let mix: AVAudioMixerNode
        var id: Int?
        var level: [Float] = [0, 0, 0]
        var sputter: Float = 1
        var sputterT: Float = 0
    }
    fileprivate var jetVoices: [JetVoice] = []
    /// Nothing reaches the speakers over full scale, however much is going off at once: the limiter holds peaks at full
    /// scale, and `master` takes them a decibel under.
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private let master = AVAudioMixerNode()
    /// While the player fires, the world around them drops by this fraction, and comes back over `duckRecovery` seconds.
    var duckDepth: Float = 0.5
    private let duckRecovery: Float = 0.3
    private var duck: Float = 0
    var ownShotVolume: Float = 0.85 { didSet { tuneOwnGuns() } }
    /// The player's own ANVIL's plasma fists, on the voices of their own gunfire: made this much quieter in the sound
    /// itself (`buffers["ownPlasma"]`), so those voices keep the one volume.
    static let ownPlasmaVolume: Float = 0.6
    private var nextSpatial = 0
    let format: AVAudioFormat
    private(set) var running = false
    private(set) var listener = float3.zero
    static let sampleRate: Double = 44100
    static let ownStepVolume: Float = 0.11
    static let otherStepVolume: Float = 0.28

    /// The player's own gun, by weapon: a few takes of each, in stereo.
    private var shotSounds: [[AVAudioPCMBuffer]] = []
    private var steps: [AVAudioPCMBuffer] = []
    /// Each in one channel, to be placed in the world; what is heard in both ears is `inStereo` of it.
    private let buffers = SoundTakes()
    /// The stereo sound each of `buffers` is the one-channel mix of, or a copy of it in both ears, made as it is first played.
    /// (With the one-channel one, which must last as long as it is the key.)
    private var stereoOf: [ObjectIdentifier: (one: AVAudioPCMBuffer, two: AVAudioPCMBuffer)] = [:]
    private let stereoFormat: AVAudioFormat
    /// A sound of one channel comes out of the mixer this much quieter in each ear; one of two channels doesn't, so the
    /// voices that play those are turned down by as much.
    static let bothEars: Float = 0.7071

    /// With `offline`, nothing reaches the speakers: `measure` renders the mix to measure how loud it is.
    init(offline: Bool = false) {
        self.offline = offline
        format = AVAudioFormat(standardFormatWithSampleRate: AudioSystem.sampleRate, channels: 1)!
        stereoFormat = AVAudioFormat(standardFormatWithSampleRate: AudioSystem.sampleRate, channels: 2)!
        buildSounds()
        installRecordings()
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
        func mechVoice(_ algorithm: AVAudio3DMixingRenderingAlgorithm) -> MechVoice {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: environment, format: format)
            n.renderingAlgorithm = algorithm
            return MechVoice(node: n, pan: panNode())
        }
        mechLong = (0..<10).map { _ in mechVoice(.HRTFHQ) }
        mechGuns = (0..<10).map { _ in mechVoice(.HRTFHQ) }
        mechFeet = (0..<6).map { _ in mechVoice(.HRTF) }
        for _ in 0..<8 {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: out, format: format)
            ownMech.append(n)
        }
        for _ in 0..<12 {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: out, format: stereoFormat)
            flat.append(n)
        }
        // A new voice is at full volume.
        flatVolume = flat.map { _ in 1 }
        flatEnds = flat.map { _ in -10 }
        func ownVoice() -> AVAudioPlayerNode {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: out, format: stereoFormat)
            return n
        }
        // A rifle's tail outlasts the next few shots (and a mech cannon's round the next five).
        ownShots = (0..<6).map { _ in ownVoice() }
        ownCannon = (0..<6).map { _ in ownVoice() }
        buildZombieAudio()
        installZombieRecordings()
        applyTweaks()
        engine.attach(limiter)
        engine.attach(master)
        connectLimiter()
        startEngine()
        // Plugging in headphones, say, stops the engine and every voice with it.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            self?.connectLimiter()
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
        // Here, not in `init`: a change of output device starts the engine again, and can't leave them unset.
        tuneOwnGuns()
        do {
            try engine.start()
            running = true
            // Voices play for as long as the engine runs, and are only ever given new sounds. See `start(_:_:)`.
            startLoops()
            let mechNodes = (mechLong + mechGuns + mechFeet).flatMap { [$0.node, $0.pan] } + ownMech + cockpitLoops
                + jetVoices.flatMap { [$0.low, $0.high, $0.wind] }
            (spatial + flat + ownShots + ownCannon + loops + waterLoops + weatherLoops + smokeLoops + shipLoops + shotVoices.map(\.node) + panVoices + spatialPan + mechNodes + zombieKit.nodes).forEach { $0.play() }
        } catch {
            running = false
            print("audio disabled: \(error)")
        }
    }

    /// Starts a sound on a voice, cutting off whatever it was playing. `stop()` and `play()` on a player node both make
    /// the caller wait for the sound card's next cycle: at 32v32 that was the worst stutter in the game, up to 400 ms
    /// in one frame. Scheduling a buffer doesn't wait for anything.
    func start(_ node: AVAudioPlayerNode, _ buffer: AVAudioPCMBuffer) {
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
        playDueMech()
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
        playOwnGun(b)
        duck = 1
        environment.outputVolume = 1 - duckDepth
    }

    /// One of the player's own gunshots (or plasma bolts) on the voices of their own gunfire, at once.
    private func playOwnGun(_ b: AVAudioPCMBuffer) {
        guard running else { return }
        start(ownShots[nextOwnShot], b)
        nextOwnShot = (nextOwnShot + 1) % ownShots.count
    }

    /// The volume and side of the voices of the player's own gunfire: set here, not with each shot, so there is never a
    /// change for a shot to wait on.
    private func tuneOwnGuns() {
        for n in ownShots {
            n.volume = ownShotVolume * AudioSystem.bothEars
            n.pan = 0
        }
        for n in ownCannon {
            n.volume = AudioSystem.ownCannonVolume * AudioSystem.bothEars
            n.pan = 0.2
        }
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

    /// A sound in both ears. The main mixer eases a voice to a new volume over the first stretch it plays after the
    /// change (`AudioSystem.unsettled`), so a quiet sound on a voice last used for a loud one started as loud as that one
    /// (`--mech-sound-report`: a hit's confirm 8 dB over, your footstep after a headshot's sting 24). It goes on a free
    /// voice already at its volume, to start at once; else on any free one, or the one nearest done, after a moment of
    /// silence that takes the change (`startSettled`). The environment's voices, placed in the world, take a new volume
    /// or place at once, and need none of this.
    func play2D(_ b: AVAudioPCMBuffer, volume: Float = 1) {
        guard running else { return }
        let free = flat.indices.filter { flatEnds[$0] <= clock }
        let k = free.first { !AudioSystem.unsettled(flatVolume[$0], volume) } ?? free.first
            ?? flat.indices.min { flatEnds[$0] < flatEnds[$1] }!
        let settle = AudioSystem.unsettled(flatVolume[k], volume)
        flat[k].volume = volume * AudioSystem.bothEars
        flatVolume[k] = volume
        flatEnds[k] = clock + Double(b.frameLength) / AudioSystem.sampleRate + (settle ? AudioSystem.settleTime : 0)
        startSettled(flat[k], inStereo(b), settle)
    }

    /// A sound as the voices in both ears play it: its stereo version, or the same in each.
    private func inStereo(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        if b.format.channelCount == 2 { return b }
        if let s = stereoOf[ObjectIdentifier(b)] { return s.two }
        let s = b.inBothEars(stereoFormat)
        stereoOf[ObjectIdentifier(b)] = (b, s)
        return s
    }

    func handle(_ e: GameSound) {
        switch e {
        case .zombie, .zombieStep, .zombieClaw, .zombieWave:
            handleZombie(e)
        case let .shot(kind, pos, own):
            let takes = shotSounds[kind.rawValue]
            if own { playOwnShot(takes[buffers.fresh("gun.\(kind).own", of: takes.count)]) } else { queueShot(kind, at: pos + float3(0, 1.4, 0)) }
        case let .step(pos, on, own):
            let b = (on == .hard ? nil : buffers[on.sound]) ?? steps[buffers.fresh("step", of: steps.count)]
            if own { play2D(b, volume: AudioSystem.ownStepVolume) } else if inEarshot(pos, 25) { play3D(b, at: pos, volume: AudioSystem.otherStepVolume) }
        case let .impact(pos, metal):
            // On the player's own mech's hull: in the cockpit, not from where the camera is.
            if metal && onOwnHull(pos) { playOwnMech(buffers["ping"]!, volume: AudioSystem.ownHullPing) } else if inEarshot(pos, 40) { play3D(buffers[metal ? "ping" : "tick"]!, at: pos, volume: 0.45) }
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
        case let .pump(pos, own):
            if own { play2D(buffers["pump"]!, volume: 0.55) } else if inEarshot(pos, 30) { play3D(buffers["pump"]!, at: pos + float3(0, 1.3, 0), volume: 0.5) }
        case .shellIn:
            play2D(buffers["shellIn"]!, volume: 0.4)
        case let .lightClick(pos, own):
            if own { play2D(buffers["lightClick"]!, volume: 0.5) } else if inEarshot(pos, 10) { play3D(buffers["lightClick"]!, at: pos + float3(0, 1.4, 0), volume: 0.35) }
        case let .bombBeep(pos):
            play3D(buffers["beep"]!, at: pos, volume: 1.0)
        case .plantComplete:
            play2D(buffers["armed"]!, volume: 0.55)
        case let .grenadeBlast(pos):
            let b = buffers["frag"]!
            play3D(b, at: pos, volume: 1.0)
            if inEarshot(pos, 20) { play2D(b, volume: 0.35) }
        case let .flashBang(pos):
            let b = buffers["flashbang"]!
            play3D(b, at: pos, volume: 1.0)
            if inEarshot(pos, 24) { play2D(b, volume: 0.45) }
        case let .earsRinging(amount):
            play2D(buffers["ring"]!, volume: 0.5 * amount)
        case .grenadePin:
            play2D(buffers["pin"]!, volume: 0.5)
        case let .smokePop(pos):
            play3D(buffers["smoke.pop"]!, at: pos, volume: 0.9)
        case let .explosion(pos):
            let b = buffers["boom"]!
            play3D(b, at: pos, volume: 1.0)
            // Close by, a blast is felt as much as heard, all round you: that goes by 40 m. Further off it is only
            // where it is, as loud as its distance leaves it (a car going up across the map is a far thud).
            let near = saturate(1 - length(pos - listener) / 40)
            if near > 0 { play2D(b, volume: 0.6 * near * near) }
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
            play2D(buffers["pickup"]!, volume: 0.6)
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
            if own { playOwnGun(inStereo(buffers["ownPlasma"]!)) } else if inEarshot(pos, 320) { play3D(buffers["plasma"]!, at: pos, volume: 1.0) }
        case let .plasmaHit(pos):
            if onOwnHull(pos) { playOwnMech(buffers["plasmaHit"]!, volume: AudioSystem.ownHullPlasma) } else if inEarshot(pos, 160) { play3D(buffers["plasmaHit"]!, at: pos, volume: 0.85) }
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
            if own { playOwnMech(buffers["mechDash"]!, volume: 0.7) } else { placeMech("mechDash", at: pos, volume: 1.0, pool: .long, range: 400) }
        case let .sylvaraJet(pos, own, burst):
            // Lighting (a takeoff, a roll): about 3 dB under a dash. Their roar as they hold it up is a loop
            // (`setMechAmbience`); held as a one-off (`burst` false), about 6 dB under. Heard all match long, they mustn't tire.
            let name = burst ? "jetIgnite" : "mechDash"
            if own { playOwnMech(buffers[name]!, volume: burst ? 0.5 : 0.35) } else { placeMech(name, at: pos, volume: burst ? 0.7 : 0.5, pool: .long, range: 400) }
        case let .phasmBlink(from, to, own):
            // Torn open where it goes in, and where it comes out (its pilot hears that one as their own).
            if own { playOwnMech(buffers["phasmBlink"]!, volume: 0.55) } else { placeMech("phasmBlink", at: from, volume: 0.4, pool: .long, range: 220) }
            if !own { placeMech("phasmBlink", at: to, volume: 0.4, pool: .long, range: 220) }
        case let .raijinVoid(pos, into, own):
            let name = into ? "raijinVoidIn" : "raijinVoidOut"
            if own { playOwnMech(buffers[name]!, volume: 0.8) } else { placeMech(name, at: pos, volume: 0.75, pool: .long, range: 320) }
        case let .raijinBeam(pos, start, own):
            let name = start ? "raijinBeamStart" : "raijinBeamHum"
            if own { playOwnMech(buffers[name]!, volume: start ? 0.9 : 0.5) } else { placeMech(name, at: pos, volume: start ? 1 : 0.6, pool: .long, range: start ? 900 : 450) }
        case let .phasmCloak(pos, on):
            // Only close by: it is meant to be missed.
            if inEarshot(pos, 30) { play3D(buffers["phasmCloak"]!, at: pos, volume: on ? 0.35 : 0.25) }
        case let .mechCannon(pos, own):
            // The pilot's own: on the voices of their own gunfire, a little to the right where the cannon is.
            if own, let b = buffers["mech.cannon.own"] { playOwnCannon(inStereo(b)) } else if !own { placeMech("cannon", at: pos, volume: 1.0, pool: .guns, range: 700) }
        case let .vent(pos):
            if onOwnHull(pos) { playOwnMech(buffers["vent"]!, volume: AudioSystem.ownHullVent) } else if inEarshot(pos, 120) { play3D(buffers["vent"]!, at: pos, volume: 0.9) }
        case let .wallPing(pos):
            if inEarshot(pos, 150) { play3D(buffers["wallPing"]!, at: pos, volume: 0.8) }
        case let .jetPass(pos):
            if inEarshot(pos, 2500) { play3D(buffers["jet"]!, at: pos, volume: 1.0) }
        case let .megaBlast(pos):
            let b = buffers["megaboom"]!
            play3D(b, at: pos, volume: 1.0)
            // Felt as much as heard, all round you, a long way off.
            let near = saturate(1 - length(pos - listener) / 2500)
            if near > 0 { play2D(b, volume: 0.75 * near) }
        case let .announce(line):
            announce(line.rawValue, lead: line.lead)
        case let .mechHit(damage, _):
            // A rattle of small arms, a clang (a round, a bolt), or a heavy blow (a rocket, a sword); the armour alarm is
            // a loop of its own (`setMechAmbience`).
            let tier = damage >= 400 ? 2 : damage >= 50 ? 1 : 0
            if let takes = mechBank["hullHit\(tier)"]?[0], !takes.isEmpty { let b = takes[buffers.fresh("hullHit\(tier)", of: takes.count)]; playOwnMech(b, volume: AudioSystem.hullHitVolume[tier]) }
        case .mechTargeted:
            playOwnMech(buffers["mechTargeted"]!, volume: 0.32)
        case let .mechStep(pos, kind, foot, strength, own):
            mechStep(at: pos, kind: kind, foot: foot, strength: strength, own: own)
        case let .mechLand(pos, kind, strength, own):
            let name = "land\(kind.rawValue)"
            let v = 0.35 + 0.65 * saturate(strength)
            if own, let b = mechBank[name]?[0].randomElement() { playOwnMech(b, volume: AudioSystem.ownLandVolume * v) } else if !own {
                placeMech(name, at: pos + float3(0, 0.5, 0), volume: v, pool: .long, range: 600)
            }
        case let .mechRocket(pos, own):
            if own { playOwnMech(buffers["mechRocket"]!, volume: AudioSystem.ownRocketVolume) } else { placeMech("mechRocket", at: pos, volume: 1.0, pool: .guns, range: 500) }
        case let .mechSwing(pos, own):
            if own { playOwnMech(buffers["mechSwing"]!, volume: 0.55) } else { placeMech("mechSwing", at: pos, volume: 1.0, pool: .long, range: 250) }
        case let .mechStrike(pos, punch, own):
            let name = punch ? "mechPunch" : "mechSword"
            if own { playOwnMech(buffers[name]!, volume: 0.7) } else { placeMech(name, at: pos, volume: 1.0, pool: .long, range: 700) }
        case .mechBoard:
            playOwnMech(buffers["mechBoard"]!, volume: 0.42)
        case .mechLeave:
            playOwnMech(buffers["mechLeave"]!, volume: 0.42)
        case let .mechPowerDown(pos, kind):
            placeMech("mechPowerDown", at: pos, volume: 0.85, pool: .long, range: 450, rate: AudioSystem.kindPitch(kind))
        case let .mechCollapse(pos, kind):
            placeMech("mechCollapse", at: pos, volume: 1.0, pool: .long, range: 800, rate: AudioSystem.kindPitch(kind))
        case let .buildingGroan(pos):
            placeMech("buildingGroan", at: pos, volume: 0.9, pool: .long, range: 300)
        case let .clericBubble(pos, up):
            placeMech(up ? "bubbleUp" : "bubbleDown", at: pos, volume: 1.0, pool: .long, range: 400)
        case let .buildingCollapse(pos, size):
            placeMech("buildingCrash", at: pos, volume: 0.65 + 0.35 * saturate(size), pool: .long, range: 1400, rate: 1.08 - 0.16 * saturate(size))
        case let .pieceBreak(pos, kind, size):
            let name = kind == .wood ? "pieceWood" : kind == .metal ? "pieceMetal" : kind == .glass ? "pieceGlass" : "pieceStone"
            // Walked through by the player's own mech, it is underfoot and outside the hull; and several things broken at
            // once are one crash, not each on top of the last.
            let under = ownHull.map { length(pos - $0.pos) < $0.radius + 5 } ?? false
            guard !under || clock - lastUnderfoot > 0.12 else { return }
            if under { lastUnderfoot = clock }
            placeMech(name, at: pos, volume: (0.55 + 0.45 * saturate(size)) * (under ? 0.45 : 1), pool: .long, range: 160 + 240 * saturate(size), rate: 1.12 - 0.2 * saturate(size))
        case let .door(pos, open, metal):
            // The latch, and a hand's shove or the thump of it home: the light switch's click, and a boot on a wall or on boards.
            if inEarshot(pos, 22) { play3D(buffers["lightClick"]!, at: pos, volume: open ? 0.4 : 0.3) }
            if inEarshot(pos, 28), let b = buffers[open ? "m.kick" : metal ? "m.hardland" : "m.land"] { play3D(b, at: pos, volume: open ? 0.16 : metal ? 0.13 : 0.2) }
        case let .streetLight(pos, kind, size):
            // A building's creak, quicker and higher for a steel pole; and steel breaking, small and then flat on the road.
            // Quieter, too, from inside the mech that walks into it.
            let k: Float = (ownHull.map { length(pos - $0.pos) < $0.radius + 8 } ?? false) ? 0.6 : 1
            switch kind {
            case .bend: placeMech("buildingGroan", at: pos, volume: k * (0.3 + 0.2 * size), pool: .long, range: 120, rate: 1.75 - 0.2 * size)
            case .snap: placeMech("pieceMetal", at: pos, volume: k * (0.4 + 0.3 * size), pool: .long, range: 180, rate: 1.4 - 0.25 * size)
            case .land: placeMech("pieceMetal", at: pos, volume: k * (0.35 + 0.35 * size), pool: .long, range: 200, rate: 1.1 - 0.2 * size)
            }
        case let .mechKneel(pos, kind, rising, own):
            let name = rising ? "mechRise" : "mechKneel"
            if own { playOwnMech(buffers[name]!, volume: 0.3) } else { placeMech(name, at: pos, volume: 0.75, pool: .long, range: 180, rate: AudioSystem.kindPitch(kind)) }
        case let .lockTone(locked):
            play2D(buffers[locked ? "locked" : "locking"]!, volume: 0.4)
        case let .sniperCharge(pos, own):
            // Heard a long way off: it is the warning.
            if own { playOwnMech(buffers["sniperCharge"]!, volume: 0.45) } else { placeMech("sniperCharge", at: pos, volume: 1.0, pool: .long, range: 450, charge: true) }
        case let .sniperShot(pos, own):
            if own { playOwnMech(buffers["sniperShot"]!, volume: 0.75) } else { placeMech("sniperShot", at: pos, volume: 1.0, pool: .long, range: 900) }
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
    /// Next to none: each carries its own echo off the street, and a room's wash over that runs a fight's shots together.
    private static let bandReverb: [Float] = [0.04, 0.02, 0, 0]
    private var pendingShots: [(at: Double, kind: WeaponKind, pos: float3)] = []
    private(set) var clock: Double = 0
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
        let b = variants[buffers.fresh("gun.\(kind).\(band)", of: variants.count)]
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

    // MARK: sounds made ahead of time

    /// Puts the sounds that come as files (`SoundFiles`) in place of those made above. Every one of them is optional.
    private func installRecordings() {
        let files = SoundFiles.all
        // Names that aren't a sound of `buffers` alone: guns, footsteps, and the mechs' by distance.
        for (name, takes) in files where !name.hasPrefix("gun.") && !name.hasPrefix("mech.") && !name.hasPrefix("zombie.") && name != "step" { give(name, takes) }
        if let t = files["step"] { steps = t.map { $0.inOneChannel(format) } }
        for kind in WeaponKind.allCases {
            // The launchers have none of their own made above: without files, they fire with the nearest gun's.
            if kind == .rocketLauncher {
                shotSounds[kind.rawValue] = shotSounds[WeaponKind.marksman.rawValue]
                shotBank[kind.rawValue] = shotBank[WeaponKind.marksman.rawValue]
            }
            if let t = files["gun.\(kind).own"] { shotSounds[kind.rawValue] = t.map { $0.inBothEars(stereoFormat) } }
            for band in ShotBand.allCases {
                if let t = files["gun.\(kind).\(band)"] {
                    shotBank[kind.rawValue][band.rawValue] = t.map { $0.inOneChannel(format) }
                } else if band != .close, let close = files["gun.\(kind).close"] {
                    // Only the close one made (the sound editor's replacement): further off, it is dulled from that.
                    let (cutoff, echo): (Double, Float) = band == .mid ? (2600, 0.2) : band == .far ? (1100, 0.35) : (500, 0.45)
                    shotBank[kind.rawValue][band.rawValue] = close.map { dulled($0.inOneChannel(format), cutoff: cutoff, echo: echo) }
                }
            }
        }
        // A mech's sound close by, and from it, unless those come as files too, how it sounds a way off and far off.
        for (file, takes) in files where file.hasPrefix("mech.") && file.hasSuffix(".near") {
            let name = String(file.dropFirst(5).dropLast(5))
            let near = takes.map { $0.inOneChannel(format) }
            if buffers.takes[name] != nil { give(name, takes) }
            guard let (mid, far, echo) = AudioSystem.distances(name) else {
                mechBank[name] = [near]
                continue
            }
            mechBank[name] = [near, near.map { dulled($0, cutoff: mid) }, near.map { dulled($0, cutoff: far, echo: echo) }]
            for (k, band) in [(1, "mid"), (2, "far")] {
                if let t = files["mech.\(name).\(band)"] { mechBank[name]?[k] = t.map { $0.inOneChannel(format) } }
            }
        }
        // PHASM's blink, heard by others: it was looked for here and never made, so nobody heard one but its pilot.
        if mechBank["phasmBlink"] == nil, let t = buffers.takes["phasmBlink"], let (mid, far, echo) = AudioSystem.distances("phasmBlink") {
            mechBank["phasmBlink"] = [t, t.map { dulled($0, cutoff: mid) }, t.map { dulled($0, cutoff: far, echo: echo) }]
        }
        // SYLVARA's shot is one of `buffers` and the mechs' both.
        if files["sniperShot"] != nil, let t = buffers.takes["sniperShot"], let (mid, far, echo) = AudioSystem.distances("sniperShot") {
            mechBank["sniperShot"] = [t, t.map { dulled($0, cutoff: mid) }, t.map { dulled($0, cutoff: far, echo: echo) }]
        }
        if let own = files["mech.cannon.own"] { give("mech.cannon.own", own) } else if let near = mechBank["cannon"]?[0] { buffers.set("mech.cannon.own", near) }
        if files["plasma"] != nil, let t = buffers.takes["plasma"] {
            buffers.set("ownPlasma", t.map { p in
                let own = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: p.frameLength)!
                own.frameLength = p.frameLength
                let k = AudioSystem.ownPlasmaVolume / ownShotVolume
                for i in 0..<Int(p.frameLength) { own.floatChannelData![0][i] = p.floatChannelData![0][i] * k }
                return own
            })
        }
        if buffers.takes["pickup"] == nil { buffers.set("pickup", buffers.takes["dry"] ?? []) }
    }

    /// The dead's feet and claws (their voices are made in `ZombieAudio.swift`).
    private func installZombieRecordings() {
        func one(_ name: String) -> [AVAudioPCMBuffer]? { SoundFiles.all[name]?.map { $0.inOneChannel(format) } }
        for kind in ZombieKind.allCases {
            if let t = one("zombie.\(kind).step") { zombieKit.steps[kind.rawValue] = t }
        }
        if let t = one("zombie.drag") { zombieKit.drags = t }
        if let t = one("zombie.claw") { zombieKit.claws = t }
        // Their voices and the night's sounds, made here unless one comes as a file (the sound editor's replacements).
        for kind in ZombieKind.allCases where kind.rawValue < zombieKit.cries.count {
            for cry in [ZombieCry.groan, .snarl, .shriek, .death] where cry.rawValue < zombieKit.cries[kind.rawValue].count {
                if let t = one("zombie.\(kind).\(cry)") { zombieKit.cries[kind.rawValue][cry.rawValue] = t }
            }
        }
        if let t = one("zombie.owl") { zombieKit.owls = t }
        if let t = one("zombie.horn")?.first { zombieKit.waveStart = t }
        if let t = one("zombie.wavedone")?.first { zombieKit.waveDone = t }
        if let t = one("zombie.night")?.first { zombieKit.bed = t }
        if let t = one("zombie.fire")?.first { zombieKit.fire = t }
        if let t = one("zombie.drone")?.first { zombieKit.drone = t }
    }

    /// Takes of a sound of `buffers`: in one channel for the world, their stereo kept for both ears.
    private func give(_ name: String, _ takes: [AVAudioPCMBuffer]) {
        buffers.set(name, takes.map { t in
            let one = t.inOneChannel(format)
            if t.format.channelCount == 2 { stereoOf[ObjectIdentifier(one)] = (one, t) }
            return one
        })
    }

    /// How a mech's sound dulls with distance: what is left of it (Hz) a way off and far off, and how much echo then. About
    /// as those made here do (`buildMechBanks`, `buildCollapseSounds`); none for one only heard in the cockpit.
    private static func distances(_ name: String) -> (mid: Double, far: Double, echo: Float)? {
        switch name {
        case _ where name.hasPrefix("step") || name.hasPrefix("land"): return (1300, 170, 0)
        case _ where name.hasPrefix("hullHit"): return nil
        case "cannon": return (1600, 350, 0)
        case "mechDash", "jetIgnite": return (1800, 500, 0.35)
        case "sniperShot": return (2200, 700, 0.4)
        case "mechRocket": return (2400, 700, 0.35)
        case "mechSwing": return (1500, 400, 0)
        case "mechSword", "mechPunch": return (1800, 450, 0.35)
        case "mechCollapse": return (1500, 350, 0.4)
        case "buildingCrash", "buildingGroan": return (2000, 400, 0.45)
        case "pieceWood", "pieceMetal", "pieceStone", "pieceGlass": return (2200, 500, 0.3)
        default: return (1800, 500, 0.35)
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

    /// Says one of the announcer's lines (`Assets/audio/announcer/<name>.m4a`), after any she is still saying, and no
    /// sooner than `lead` seconds from now.
    private func announce(_ name: String, lead: Double = 0) {
        guard running, !muted else { return }
        if offline {
            announceOffline(name, lead: lead)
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
        let start = Swift.max(now + lead, announcerFreeAt + 0.3)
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

    private func announceOffline(_ name: String, lead: Double) {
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
        let start = Swift.max(clock + lead, announcerFreeAt + 0.3)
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

    // MARK: SYLVARA's feed

    /// The sound of the clip SYLVARA's feed is showing (`HijackFeed`), in both ears, where the squad's voices would be.
    private var feedNode: AVAudioPlayerNode?
    private var feedFormat: AVAudioFormat?
    static let feedVolume: Float = 0.5

    /// A clip's sound from its start, for as long as its picture runs (`seconds`): nil stops it.
    func playFeed(_ url: URL?, seconds: Double) {
        guard running else { return }
        feedNode?.stop()
        guard let url, let file = try? AVAudioFile(forReading: url) else { return }
        let format = file.processingFormat
        if feedNode == nil || feedFormat != format {
            if let old = feedNode { engine.detach(old) }
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: engine.mainMixerNode, format: format)
            n.volume = AudioSystem.feedVolume
            feedNode = n
            feedFormat = format
        }
        guard let n = feedNode else { return }
        // Some clips' sound runs on, silent, past their picture's end.
        let frames = Swift.min(file.length, AVAudioFramePosition(Swift.max(seconds, 0.1) * format.sampleRate))
        n.scheduleSegment(file, startingFrame: 0, frameCount: AVAudioFrameCount(frames), at: nil)
        n.play()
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

    // MARK: weather

    /// The rain falling all round, and a storm's wind (`Weather.swift`): always playing, at a volume set every frame.
    private var weatherLoops: [AVAudioPlayerNode] = []
    private var weatherLevels: [Float] = [0, 0]
    /// Thunder on its way at the speed of sound: when it gets here, which, how loud.
    private var pendingThunder: [(at: Double, near: Bool, volume: Float)] = []

    /// How hard it rains and how hard a storm's wind blows where the listener is, 0 to 1 each; `sheltered` under a
    /// roof, where the rain is a muffled drumming further off. Call once a frame.
    func setWeather(rain: Float, wind: Float, sheltered: Bool, dt: Float) {
        guard running else { return }
        if weatherLoops.count == 2 {
            for (i, target) in [rain * (sheltered ? 0.45 : 1), wind * (sheltered ? 0.5 : 1)].enumerated() {
                weatherLevels[i] += (target - weatherLevels[i]) * Swift.min(1, 2 * dt)
                weatherLoops[i].volume = weatherLevels[i] * [0.34, 0.26][i]
            }
        }
        while let k = pendingThunder.firstIndex(where: { $0.at <= clock }) {
            let t = pendingThunder.remove(at: k)
            if let b = buffers[t.near ? "wx.thunder.near" : "wx.thunder.far"] { play2D(b, volume: t.volume) }
        }
    }

    /// Lightning `distance` metres off: its thunder, heard as long after as sound takes to cross that, a crack and a
    /// roar close by, a long low rumble from far off.
    func thunder(distance: Float) {
        guard running else { return }
        let near = distance < 1300
        let volume = Swift.min(1, 0.95 * sqrt(500 / Swift.max(distance, 250)))
        pendingThunder.append((clock + Double(distance / 343), near, volume))
        if pendingThunder.count > 6 { pendingThunder.removeFirst() }
    }

    /// The rain: a hiss of countless drops, a few close ones ticking out of it, and the low drumming of it on roofs and
    /// the road further off. A storm's wind: deep gusts that swell and die. Thunder near (a crack that tears across the
    /// sky, a boom, then the rolling) and far (the rolling only, slow to come in and low), three takes of each.
    private func buildWeatherSounds() {
        let sr = Float(AudioSystem.sampleRate)
        func pole(_ hz: Float) -> Float { 1 - exp(-2 * .pi * hz / sr) }
        var h1: Float = 0, h2: Float = 0, low: Float = 0, low2: Float = 0, swell: Float = 0
        var drops: [(start: Double, freq: Double, amp: Float, decay: Double)] = []
        var next = 0.0
        while next < 8.6 {
            drops.append((next, Double.random(in: 1400...5200), Float.random(in: 0.02...0.16) * (Float.random(in: 0...1) < 0.06 ? 3 : 1),
                          Double.random(in: 180...520)))
            next += Double.random(in: 0.001...0.012)
        }
        var cursor = 0
        let aH = pole(5200), aH2 = pole(900), aL = pole(260), aL2 = pole(140)
        buffers["wx.rain"] = seamless(8.0) { t in
            let n = Float.random(in: -1...1)
            h1 += (n - h1) * aH
            h2 += (h1 - h2) * aH2
            low += (n - low) * aL
            low2 += (low - low2) * aL2
            swell += (Float.random(in: -1...1) - swell) * 0.00025
            var d: Float = 0
            while cursor < drops.count && drops[cursor].start + 0.03 < t { cursor += 1 }
            var k = cursor
            while k < drops.count && drops[k].start <= t {
                let e = drops[k], a = t - e.start
                if a < 0.03 { d += e.amp * Float(sin(2 * .pi * e.freq * a) * exp(-a * e.decay)) }
                k += 1
            }
            return Swift.max(-1, Swift.min(1, (h1 - h2) * 0.9 * (1 + 4 * swell) + low2 * 3.2 + d * 0.5))
        }
        var w1: Float = 0, w2: Float = 0, gust: Float = 0.5, gustTo: Float = 0.5
        let aW = pole(320), aW2 = pole(90)
        buffers["wx.wind"] = seamless(9.0) { t in
            if Float.random(in: 0...1) < 0.00004 { gustTo = Float.random(in: 0.25...1) }
            gust += (gustTo - gust) * 0.00003
            let n = Float.random(in: -1...1)
            w1 += (n - w1) * aW * (0.6 + gust)
            w2 += (w1 - w2) * aW2
            let whistle = Float(sin(2 * .pi * (210 + 60 * Double(gust)) * t)) * 0.015 * gust * gust
            return Swift.max(-1, Swift.min(1, (w1 * 2.2 + w2 * 4) * gust + whistle))
        }
        func thunderTake(near: Bool) -> AVAudioPCMBuffer {
            let seconds = near ? 9.5 : 11.5
            // The rolls: the sound of each part of the bolt arriving in turn, the nearest first.
            var rolls: [(at: Double, width: Double, amp: Float)] = []
            var at = near ? 0.05 : Double.random(in: 0.3...0.8)
            while at < seconds - 1.5 {
                rolls.append((at, Double.random(in: 0.25...1.1), Float.random(in: 0.35...1) * Float(exp(-at / (near ? 2.6 : 3.6)))))
                at += Double.random(in: 0.15...0.9) * (near ? 1 : 1.4)
            }
            // The crack: a tearing run of sharp bursts in the first few tenths of a second.
            var cracks: [(at: Double, amp: Float)] = []
            if near {
                var c = 0.0
                for k in 0..<Int.random(in: 8...15) {
                    cracks.append((c, Float.random(in: 0.5...1) * Float(exp(-Double(k) * 0.18))))
                    c += Double.random(in: 0.006...0.045)
                }
            }
            var r1: Float = 0, r2: Float = 0, r3: Float = 0, m1: Float = 0, m2: Float = 0, c1: Float = 0, flutter: Float = 0
            let aR = pole(near ? 160 : 95), aR2 = pole(near ? 110 : 70), aM = pole(near ? 900 : 420), aM2 = pole(180), aC = pole(2400)
            let buffer = make(seconds) { t, _ in
                let n = Float.random(in: -1...1)
                r1 += (n - r1) * aR
                r2 += (r1 - r2) * aR2
                r3 += (r2 - r3) * aR2
                m1 += (n - m1) * aM
                m2 += (m1 - m2) * aM2
                flutter += (Float.random(in: -1...1) - flutter) * 0.0012
                var env: Float = 0
                for r in rolls {
                    let x = (t - r.at) / r.width
                    if x > -3 && x < 4 { env += r.amp * Float(x < 0 ? exp(-x * x * 2) : exp(-x * 1.2)) }
                }
                env *= 1 + flutter * 12
                // Comes in, at the start, as a swell from far off; close by, at once.
                let onset = near ? 1 : Float(Swift.min(1, t / 0.9))
                var v = (r3 * 34 + (m1 - m2) * (near ? 2.4 : 0.9)) * env * onset
                if near {
                    c1 += (n - c1) * aC
                    let hi = n - c1
                    var crack: Float = 0
                    for c in cracks where t >= c.at && t < c.at + 0.08 {
                        crack += c.amp * Float(exp(-(t - c.at) * 70))
                    }
                    // And the boom right after: the air's own shove, low and falling.
                    let boom = Float(sin(2 * .pi * (55 * t - 18 * t * t)) * exp(-t * 3.5)) * (t < 1 ? 1 : 0)
                    v += hi * crack * 1.6 + boom * 0.7 * Float(Swift.min(1, t / 0.04))
                }
                return v
            }
            // Peak to just under full.
            let d = buffer.floatChannelData![0]
            var peak: Float = 0
            for i in 0..<Int(buffer.frameLength) { peak = Swift.max(peak, abs(d[i])) }
            if peak > 0 {
                for i in 0..<Int(buffer.frameLength) { d[i] = d[i] / peak * (near ? 0.95 : 0.8) }
            }
            return buffer
        }
        buffers.set("wx.thunder.near", (0..<3).map { _ in thunderTake(near: true) })
        buffers.set("wx.thunder.far", (0..<3).map { _ in thunderTake(near: false) })
    }

    // MARK: smoke

    /// A smoke grenade's canister hissing (`Smoke.swift`): one loop, placed at the loudest one near the listener and set
    /// every frame (`setSmokeHiss`).
    private var smokeLoops: [AVAudioPlayerNode] = []
    private var smokeLevel: Float = 0
    private var smokeSpot: float3?

    /// Where the loudest canister near the listener is and how hard it is still pouring, 0 to 1; nil for none.
    func setSmokeHiss(_ want: (float3, Float)?, dt: Float) {
        guard running, let n = smokeLoops.first else { return }
        let target = want.map { $0.1 * saturate(1.15 - length($0.0 - listener) / 45) } ?? 0
        smokeLevel += (target - smokeLevel) * Swift.min(1, 4 * dt)
        if let p = want?.0 {
            // A jump to another canister is made while it is quiet, or slid over.
            let q = smokeSpot.map { length(p - $0) > 4 && smokeLevel > 0.1 ? $0 + (p - $0) * Swift.min(1, 3 * dt) : p } ?? p
            smokeSpot = q
            n.position = AVAudio3DPoint(x: q.x, y: q.y, z: q.z)
        }
        n.volume = smokeLevel * 0.5
    }

    private func startLoops() {
        if smokeLoops.isEmpty, let b = buffers["smoke.hiss"] {
            let n = AVAudioPlayerNode()
            engine.attach(n)
            engine.connect(n, to: environment, format: format)
            n.renderingAlgorithm = .HRTFHQ
            n.reverbBlend = 0.08
            n.volume = 0
            n.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
            smokeLoops.append(n)
        }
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
        if weatherLoops.isEmpty {
            // The rain and a storm's wind: all round, the same in both ears.
            for name in ["wx.rain", "wx.wind"] {
                guard let b = buffers[name] else { continue }
                let n = AVAudioPlayerNode()
                engine.attach(n)
                engine.connect(n, to: engine.mainMixerNode, format: format)
                n.volume = 0
                n.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
                weatherLoops.append(n)
            }
        }
        startMechLoops()
        startZombieLoops()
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
    func normalized(_ b: AVAudioPCMBuffer, peak: Float) -> AVAudioPCMBuffer {
        let d = b.floatChannelData![0], n = Int(b.frameLength)
        var top: Float = 0
        for i in 0..<n { top = Swift.max(top, abs(d[i])) }
        guard top > 0 else { return b }
        let k = peak / top
        for i in 0..<n { d[i] *= k }
        return b
    }

    /// The mechs': the dash's thrusters (picked by ear from a few made to sample), and the katana; the rest of the mechs'
    /// sounds are made in `buildMechBanks`.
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

        // PHASM's blink (`MechPhasm.swift`): the air torn open and sucked shut, a hollow rush rising through a resonant
        // sweep into a sharp inward clap, and a low sub-drop under it as the rift closes.
        var blinkLP: Float = 0, blinkBP: Float = 0, blinkBP2: Float = 0, subPh: Double = 0, sweepPh: Double = 0
        buffers["phasmBlink"] = normalized(make(0.75) { t, _ in
            let n = Float.random(in: -1...1)
            let x = Float(Swift.min(t / 0.25, 1))
            let cutoff = 300 + 5200 * Double(x * x) * exp(-Swift.max(t - 0.25, 0) * 9)
            blinkLP += (n - blinkLP) * coef(cutoff)
            // A two-pole band round a sweeping centre: the rift's hollow ring.
            let c = coef(400 + 2600 * Double(x))
            blinkBP += (blinkLP - blinkBP) * c
            blinkBP2 += (blinkBP - blinkBP2) * c
            let rush = (blinkBP - blinkBP2) * 3.2 * Float(Swift.min(t / 0.05, 1)) * Float(exp(-Swift.max(t - 0.24, 0) * 14))
            sweepPh += 2 * .pi * (180 + 900 * Double(x * x)) / AudioSystem.sampleRate
            let tone = Float(sin(sweepPh) + 0.4 * sin(sweepPh * 1.98)) * 0.18 * x * Float(exp(-Swift.max(t - 0.25, 0) * 16))
            let clap = n * env(Swift.max(t - 0.24, 0), 0.001, 55) * (t >= 0.24 ? 0.9 : 0)
            subPh += 2 * .pi * (70 - 35 * Swift.min(Swift.max(t - 0.22, 0) / 0.4, 1)) / AudioSystem.sampleRate
            let sub = Float(sin(subPh)) * env(Swift.max(t - 0.22, 0), 0.01, 6) * (t >= 0.22 ? 0.8 : 0)
            return soft(rush + tone + clap + sub, 1.4)
        }, peak: 0.8)
        // Its cloak: a glassy shimmer, a cluster of high detuned partials drifting down and thinning out, very quiet.
        var cloakPh = [Double](repeating: 0, count: 5)
        buffers["phasmCloak"] = normalized(make(0.9) { t, _ in
            var v: Float = 0
            for k in 0..<5 {
                let f = (2400 + 530 * Double(k)) * (1 - 0.35 * Swift.min(t / 0.8, 1)) * (1 + 0.004 * sin(2 * .pi * (5 + Double(k)) * t))
                cloakPh[k] += 2 * .pi * f / AudioSystem.sampleRate
                v += Float(sin(cloakPh[k])) * Float(exp(-t * (3 + Double(k))))
            }
            return v * 0.2 * Float(Swift.min(t / 0.04, 1)) + Float.random(in: -1...1) * env(t, 0.02, 9) * 0.05
        }, peak: 0.5)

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

        buildMechBanks()
        buildCollapseSounds()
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
            // The rocket launcher's comes as a file, or the marksman's (`installRecordings`): this only keeps the list in
            // step with the kinds.
            GunVoice(crack: 0, body: 0, bodyFreq: 100, tail: 0, tailDecay: 10, brightness: 0.5, length: 0.1),
            // The grenade launcher's slot, retired, is the underbarrel launcher's now (`Attachments.swift`): a 40 mm round
            // is a low hollow thump, hardly a crack at all, and a short rush of gas.
            GunVoice(crack: 0.15, body: 1.0, bodyFreq: 105, tail: 0.25, tailDecay: 9, brightness: 0.22, length: 0.6),
            // FAL: a full-power 7.62 NATO round, heavier than any of the 5.56s and the AK. A hard crack, a deep chest
            // punch lower than the AK's, and a long rolling tail; short of the marksman rifle's boom only in its length.
            GunVoice(crack: 1.0, body: 1.15, bodyFreq: 76, tail: 0.95, tailDecay: 3.0, brightness: 0.7, length: 1.6),
            // .50 cal: the biggest round there is, through a muzzle brake. A hard, bright blast from the brake's ports,
            // a body lower than anything else and a long thunder of a tail.
            GunVoice(crack: 1.0, body: 1.3, bodyFreq: 56, tail: 1.0, tailDecay: 2.2, brightness: 0.85, length: 2.3),
            // HOWDAH 12: a 12-gauge from barrels a hand long. All blast and flash, a flat slap with a big low thump
            // and a short tail.
            GunVoice(crack: 1.0, body: 1.2, bodyFreq: 70, tail: 0.6, tailDecay: 6, brightness: 0.62, length: 1.0),
            // R-12 pump: the deep, round boom of a 12-gauge from a full barrel, darker than any rifle, rolling off.
            GunVoice(crack: 0.75, body: 1.3, bodyFreq: 62, tail: 0.8, tailDecay: 4.0, brightness: 0.45, length: 1.4),
            // AUTO-12: the same shell from a gas-operated gun with a brake: a little sharper, a shorter tail that
            // stacks up when it runs.
            GunVoice(crack: 0.9, body: 1.15, bodyFreq: 68, tail: 0.6, tailDecay: 6.0, brightness: 0.58, length: 1.0),
        ]
        assert(guns.count == WeaponKind.allCases.count)
        // Your own gun, close up and in full.
        shotSounds = guns.map { [gunshot(duration: $0.length, crack: $0.crack, body: $0.body, bodyFreq: $0.bodyFreq, tail: $0.tail, tailDecay: $0.tailDecay, brightness: $0.brightness).inBothEars(stereoFormat)] }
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
        // The pilot's own: on the voices of their own gunfire (`playOwnGun`), which keep the one volume, so as much
        // quieter as it was played (`ownPlasmaVolume`) in the sound itself.
        if let p = buffers["plasma"], let own = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: p.frameLength) {
            own.frameLength = p.frameLength
            let k = AudioSystem.ownPlasmaVolume / ownShotVolume
            for i in 0..<Int(p.frameLength) { own.floatChannelData![0][i] = p.floatChannelData![0][i] * k }
            buffers["ownPlasma"] = own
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
        // SYLVARA's rifle charging: a whine climbing for a second over a hum, beeping faster and faster to the end.
        var chargePhase: Double = 0, beepPhase: Double = 0
        buffers["sniperCharge"] = make(1.05) { t, _ in
            let x = Swift.min(t, 1)
            let f = 220 + 1500 * x * x
            chargePhase += 2 * .pi * f / AudioSystem.sampleRate
            let whine = Float(sin(chargePhase) + 0.3 * sin(chargePhase * 2.01)) * Float(0.18 + 0.22 * x)
            let hum = Float(sin(2 * .pi * 82 * t) * (0.5 + 0.5 * sin(2 * .pi * (3 + 9 * x) * t))) * 0.16
            // Beeps: five a second at first, eighteen at the end.
            beepPhase += (5 + 13 * x * x) / AudioSystem.sampleRate
            let inBeep = beepPhase.truncatingRemainder(dividingBy: 1) < 0.35
            let beep = inBeep ? Float(sin(2 * .pi * 2350 * t)) * 0.16 : 0
            let tail = Float(Swift.min(1, (1.05 - t) / 0.03))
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
        // A pump racked (`Shotguns.pumpRackStart`): the forend slammed back, the empty hull ticking off, and run forward
        // home with a heavier clack. A little after the shot, as the hand goes back.
        var pumpLP: Float = 0
        buffers["pump"] = make(0.62) { t, _ in
            let n = Float.random(in: -1...1)
            pumpLP += (n - pumpLP) * 0.25
            let slide = (t > 0.2 && t < 0.3) || (t > 0.42 && t < 0.5) ? pumpLP * 0.12 : 0
            return click(t, at: 0.2, 620, 0.75) + click(t, at: 0.235, 1900, 0.25) + click(t, at: 0.5, 430, 0.9) + click(t, at: 0.515, 980, 0.4) + slide
        }
        // A shell pushed into a tube or a barrel: a soft slide and a click.
        buffers["shellIn"] = make(0.2) { t, _ in click(t, at: 0.02, 1300, 0.35) + click(t, at: 0.09, 700, 0.45) }
        // A weapon light's tailcap pressed.
        buffers["lightClick"] = make(0.06) { t, _ in click(t, at: 0, 3100, 0.45) + click(t, at: 0.018, 2400, 0.3) }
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
        // A smoke grenade popping: the igniter's sharp crack, a hollow knock from the canister, and the first rush of smoke
        // out of its holes, which settles into the hiss (`smoke.hiss`).
        var popHi: Float = 0, popLo: Float = 0, rush: Float = 0, rush2: Float = 0
        buffers["smoke.pop"] = make(1.3) { t, _ in
            let n = Float.random(in: -1...1)
            popHi += (n - popHi) * 0.6
            popLo += (n - popLo) * 0.08
            rush += (n - rush) * 0.32
            rush2 += (rush - rush2) * 0.45
            let crack = popHi * 1.4 * Float(exp(-t * 90))
            let knock = Float(sin(2 * Double.pi * (310 * t - 400 * t * t))) * Float(exp(-t * 28)) * 0.55 + popLo * 0.8 * Float(exp(-t * 22))
            // The jet coming on: a fast swell, then a little down to where the hiss carries on.
            let on = Float(Swift.min(1, Swift.max(0, (t - 0.03) / 0.12)))
            let jet = (rush - rush2 * 0.6) * on * Float(0.55 + 0.45 * exp(-t * 3)) * Float(Swift.min(1, (1.3 - t) / 0.4)) * 0.9
            return Swift.max(-1, Swift.min(1, crack + knock + jet))
        }
        // The canister's hiss: a rough jet of gas out of a few holes, its pitch high and breathy, sputtering a little as
        // the burning mix in it catches unevenly.
        var hissA: Float = 0, hissB: Float = 0, hissC: Float = 0, sputter: Float = 0, sputterTo: Float = 1
        buffers["smoke.hiss"] = seamless(4.0) { t in
            let n = Float.random(in: -1...1)
            hissA += (n - hissA) * 0.55
            hissB += (hissA - hissB) * 0.5
            hissC += (n - hissC) * 0.12
            if Float.random(in: 0...1) < 0.0009 { sputterTo = Float.random(in: 0.55...1) }
            sputter += (sputterTo - sputter) * 0.002
            sputterTo += (1 - sputterTo) * 0.0004
            let flutter = 0.85 + 0.15 * Float(sin(2 * Double.pi * 23 * t) * sin(2 * Double.pi * 3.1 * t))
            return ((hissA - hissB) * 0.95 + hissC * 0.35) * sputter * flutter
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
    func seamless(_ seconds: Double, _ gen: (Double) -> Float) -> AVAudioPCMBuffer {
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
        buildWeatherSounds()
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

// MARK: - mechs

extension AudioSystem {
    /// How far off a mech sound is heard from: close, in full; a way off, dulled, its highs gone; far off, only its
    /// low end. Each band has takes of its own (`mechBank`).
    fileprivate enum MechBand: Int { case near, mid, far }
    fileprivate enum MechPool { case long, guns, feet }
    fileprivate static func mechBand(_ d: Float) -> MechBand { d < 60 ? .near : d < 200 ? .mid : .far }
    /// Some reverb close, little a way off, none far: it has no direction and doesn't fall away with distance as the
    /// sound does (at 0.12 everywhere, a dash 200 m off was as loud as one 60 m off, and from nowhere in particular).
    fileprivate static let mechReverb: [Float] = [0.1, 0.025, 0]

    // How loud, set by ear and measured (`--mech-sound-report`): the player's own mech's feet about -22 dBFS (its
    // loudest 300 ms) walking; another's at 15 m about -35 (an ANVIL's -29), under its cannon's round there (-27).
    static let ownMechStepVolume: Float = 0.6
    static let otherMechStepVolume: Float = 1.0
    static let ownLandVolume: Float = 0.6
    static let ownRocketVolume: Float = 0.4
    static let ownCannonVolume: Float = 0.65
    /// In the cockpit: a small-arms rattle, a round's clang and a heavy blow on the hull (about 4 dB under the one
    /// sound they had before); and what sounds on its hull.
    static let hullHitVolume: [Float] = [0.32, 0.52, 0.72]
    static let ownHullPing: Float = 0.15
    static let ownHullPlasma: Float = 0.45
    static let ownHullVent: Float = 0.4
    /// The cockpit's loops at full: reactor, servos, cannon spinning, armour alarm.
    static let cockpitVolume: [Float] = [0.12, 0.16, 0.22, 0.12]
    /// SYLVARA's jets held: the player's own and another's, under main's pulses of a dash (0.35 and 0.5) on average.
    static let ownJetVolume: Float = 0.24
    static let otherJetVolume: Float = 0.5

    /// A mech's sound from `p`, from its own pool of voices: heard after the time sound takes to get here, as dulled
    /// as the distance leaves it, a take at random (or `take`), pitched by `rate`. `charge`: one not to be cut off.
    fileprivate func placeMech(_ name: String, at p: float3, volume: Float, pool: MechPool, range: Float,
                               take: Int? = nil, rate: Float = 1, charge: Bool = false) {
        guard running, let bank = mechBank[name] else { return }
        let d = length(p - listener)
        guard d < range else { return }
        let band = AudioSystem.mechBand(d)
        let takes = bank[band.rawValue]
        guard !takes.isEmpty else { return }
        let k = take.map { $0 % takes.count } ?? buffers.fresh("mech.\(name)", of: takes.count)
        let b = rate == 1 ? takes[k] : varied(takes[k], rate: rate)
        let play: () -> Void = { [weak self] in self?.startMech(b, at: p, volume: volume, pool: pool, band: band, charge: charge) }
        if d < 20 { play() } else { pendingMech.append((clock + Double(d / AudioSystem.speedOfSound), play)) }
    }

    fileprivate func playDueMech() {
        guard !pendingMech.isEmpty else { return }
        let now = clock + 0.004
        let due = pendingMech.filter { $0.at <= now }
        guard !due.isEmpty else { return }
        pendingMech.removeAll { $0.at <= now }
        for d in due { d.play() }
    }

    private func startMech(_ b: AVAudioPCMBuffer, at p: float3, volume: Float, pool: MechPool, band: MechBand, charge: Bool) {
        func use(_ v: inout MechVoice) {
            let d = Swift.max(length(p - listener), 3)
            let gain = volume * 3 / (3 + 1.1 * (d - 3))
            let settle = AudioSystem.unsettled(v.gain, gain)
            v.node.position = AVAudio3DPoint(x: p.x, y: p.y, z: p.z)
            v.node.reverbBlend = AudioSystem.mechReverb[band.rawValue]
            v.node.volume = volume * AudioSystem.placedShare
            v.pan.position = v.node.position
            v.pan.reverbBlend = v.node.reverbBlend
            v.pan.volume = volume * AudioSystem.panShare
            startSettled(v.node, b, settle)
            startSettled(v.pan, b, settle)
            v.ends = clock + Double(b.frameLength) / AudioSystem.sampleRate + (settle ? AudioSystem.settleTime : 0)
            v.charge = charge
            v.gain = gain
        }
        switch pool {
        case .long:
            // A free voice; else the one with least left to play, a charge still sounding only if all of them are.
            var k = mechLong.indices.first { mechLong[$0].ends <= clock }
            if k == nil {
                k = mechLong.indices.min { a, c in
                    let x = mechLong[a], y = mechLong[c]
                    if x.charge != y.charge { return !x.charge }
                    return x.ends < y.ends
                }
            }
            if let k { use(&mechLong[k]) }
        case .guns:
            use(&mechGuns[nextMechGun])
            nextMechGun = (nextMechGun + 1) % mechGuns.count
        case .feet:
            use(&mechFeet[nextMechFoot])
            nextMechFoot = (nextMechFoot + 1) % mechFeet.count
        }
    }

    /// The same sound a little higher or lower (`rate` over 1 higher, and shorter).
    fileprivate func varied(_ b: AVAudioPCMBuffer, rate: Float) -> AVAudioPCMBuffer {
        let n = Int(b.frameLength)
        let m = Swift.max(1, Int(Float(n) / rate))
        let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(m))!
        out.frameLength = AVAudioFrameCount(m)
        let s = b.floatChannelData![0], d = out.floatChannelData![0]
        for i in 0..<m {
            let x = Float(i) * rate
            let j = Swift.min(Int(x), n - 1)
            let f = x - Float(j)
            let a = s[j], c = s[Swift.min(j + 1, n - 1)]
            d[i] = a + (c - a) * f
        }
        return out
    }

    /// One of the player's own mech's sounds, in both ears: on a voice that has finished, else the one nearest done.
    fileprivate func playOwnMech(_ b: AVAudioPCMBuffer, volume: Float) {
        guard running, !ownMech.isEmpty else { return }
        let k = ownMechEnds.indices.first { ownMechEnds[$0] <= clock } ?? ownMechEnds.indices.min { ownMechEnds[$0] < ownMechEnds[$1] }!
        let settle = AudioSystem.unsettled(ownMechGain[k], volume)
        ownMech[k].volume = volume
        ownMechGain[k] = volume
        ownMechEnds[k] = clock + Double(b.frameLength) / AudioSystem.sampleRate + (settle ? AudioSystem.settleTime : 0)
        startSettled(ownMech[k], b, settle)
    }

    /// The mixer eases a voice to a new volume or place over the first stretch it plays after the change (one render,
    /// 512 to 1024 frames) rather than at once, so a quiet sound on a voice last used for a loud one (or one far off,
    /// for one close by) would start with a click as loud as that one was. Changed by more than this, the sound plays
    /// after a moment of silence (`settleTime`) that takes the change.
    fileprivate static func unsettled(_ was: Float, _ now: Float) -> Bool {
        abs(20 * log10(Swift.max(now, 1e-3) / Swift.max(was, 1e-3))) > 2
    }
    fileprivate static let settleFrames = 1152
    fileprivate static var settleTime: Double { Double(settleFrames) / AudioSystem.sampleRate }

    /// `b` on `node` now, or after the silence that settles its new volume and place.
    fileprivate func startSettled(_ node: AVAudioPlayerNode, _ b: AVAudioPCMBuffer, _ settle: Bool) {
        guard settle else {
            start(node, b)
            return
        }
        let stereo = b.format.channelCount == 2
        if settleQuiet[stereo] == nil, let q = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: AVAudioFrameCount(AudioSystem.settleFrames)) {
            q.frameLength = AVAudioFrameCount(AudioSystem.settleFrames)
            for c in 0..<Int(b.format.channelCount) { q.floatChannelData![c].update(repeating: 0, count: AudioSystem.settleFrames) }
            settleQuiet[stereo] = q
        }
        guard let q = settleQuiet[stereo] else { return start(node, b) }
        node.scheduleBuffer(q, at: nil, options: .interrupts, completionHandler: nil)
        node.scheduleBuffer(b, at: nil, options: [], completionHandler: nil)
    }

    /// The pilot's own cannon: on voices of its own (nothing else takes them), a little to the right where the cannon is on
    /// its arm (`tuneOwnGuns`). It doesn't hush the world as a rifle does: they fire it for seconds at a time.
    fileprivate func playOwnCannon(_ b: AVAudioPCMBuffer) {
        guard running else { return }
        start(ownCannon[nextOwnCannon], b)
        nextOwnCannon = (nextOwnCannon + 1) % ownCannon.count
    }

    /// Whether something sounds on the player's own mech (its vents, a bolt or bullets on its hull).
    fileprivate func onOwnHull(_ p: float3) -> Bool {
        guard let h = ownHull else { return false }
        let across = length(float2(p.x - h.pos.x, p.z - h.pos.z))
        return across < h.radius * 1.8 + 1 && p.y > h.pos.y - 1 && p.y < h.pos.y + h.height + 2
    }

    /// A footfall: its foot's own takes (each foot alternate ones, never the same twice running), a little higher or
    /// lower and louder or softer each time, as hard as it is going.
    fileprivate func mechStep(at p: float3, kind: Mech.Kind, foot: Int, strength: Float, own: Bool) {
        let name = "step\(kind.rawValue)"
        guard let takes = mechBank[name]?[0], takes.count >= 6 else { return }
        let key = Int(kind.rawValue) * 2 + foot
        var k = 2 * Int.random(in: 0..<3) + foot
        if k == lastStep[key] { k = (k + 2) % 6 }
        lastStep[key] = k
        let rate = Float.random(in: 0.96...1.04)
        let gain = pow(10, Float.random(in: -1.5...1.5) / 20) * simd_clamp(strength, 0.3, 1.25)
        if own {
            playOwnMech(varied(takes[k], rate: rate), volume: AudioSystem.ownMechStepVolume * gain)
        } else {
            placeMech(name, at: p + float3(0, 0.5, 0), volume: AudioSystem.otherMechStepVolume * gain, pool: .feet, range: 350, take: k, rate: rate)
        }
    }

    /// Every frame: the player's own mech (its reactor humming as it powers up, its servos whining as it turns, its
    /// cannon spinning, its armour alarm), and SYLVARA's jets in the air (the player's own in both ears, the two nearest
    /// others where they are): a low roar and a high one as they push, pitched by how hard and how much fuel is left,
    /// sputtering on the last of it; and the wind gliding.
    func setMechAmbience(_ a: MechAmbience, dt: Float) {
        guard running else { return }
        ownHull = a.cockpit.map { ($0.pos, $0.radius, $0.height) }
        if cockpitLoops.count == 4 && cockpitSpeed.count == 2 {
            let c = a.cockpit
            let power: Float = c.map { saturate($0.power) } ?? 0
            let reactor: Float = c == nil ? 0 : 0.3 + 0.7 * power
            let servo: Float = c.map { saturate($0.turn / 1.6) * power } ?? 0
            let spin: Float = c.map { pow(saturate($0.spin), 0.8) } ?? 0
            let alarm: Float = c.map { $0.low ? 1 : 0 } ?? 0
            let targets = [reactor, servo, spin, alarm]
            let rise: [Float] = [3, 14, 25, 10], fall: [Float] = [1.5, 6, 25, 4]
            for i in 0..<4 {
                let rate = targets[i] > cockpitLevels[i] ? rise[i] : fall[i]
                cockpitLevels[i] += (targets[i] - cockpitLevels[i]) * Swift.min(1, rate * dt)
                cockpitLoops[i].volume = cockpitLevels[i] * AudioSystem.cockpitVolume[i]
            }
            cockpitSpeed[0].rate = 0.8 + 0.5 * saturate((c?.turn ?? 0) / 2.5)
            cockpitSpeed[1].rate = 0.45 + 0.7 * saturate(c?.spin ?? 0)
        }
        guard jetVoices.count == 3 else { return }
        // The player's own in the first voice; each of the others keeps the mech it had while it is still near enough.
        var others = a.jets.filter { !$0.own && length($0.pos - listener) < 450 }
            .sorted { length($0.pos - listener) < length($1.pos - listener) }
        others = Array(others.prefix(2))
        var assigned: [MechAmbience.Jet?] = [a.jets.first { $0.own }, nil, nil]
        for i in 1...2 {
            if let id = jetVoices[i].id, let k = others.firstIndex(where: { $0.id == id }) { assigned[i] = others.remove(at: k) }
        }
        for i in 1...2 where assigned[i] == nil && !others.isEmpty { assigned[i] = others.removeFirst() }
        for i in 0..<3 {
            var v = jetVoices[i]
            let j = assigned[i]
            if j?.id != v.id { v.level = [0, 0, 0] }
            v.id = j?.id
            let thrust: Float = j?.thrust ?? 0
            let fuel: Float = j?.fuel ?? 1
            let low = saturate(fuel / 0.3)
            // On the last of its fuel the jets cough and catch.
            v.sputterT -= dt
            if v.sputterT <= 0 {
                v.sputterT = Float.random(in: 0.05...0.13)
                let coughing = j != nil && thrust > 0.5 && fuel < 0.15
                v.sputter = coughing && Float.random(in: 0...1) < 0.4 ? 0.15 : 1
            }
            var targets: [Float] = [0, 0, 0]
            if let j {
                targets[0] = (0.4 + 0.6 * thrust) * (0.6 + 0.4 * low)
                targets[1] = thrust * (0.5 + 0.5 * low)
                targets[2] = saturate((j.airspeed - 6) / 20) * (1 - 0.6 * thrust)
            }
            for k in 0..<3 {
                let rate: Float = targets[k] > v.level[k] ? 8 : 3
                v.level[k] += (targets[k] - v.level[k]) * Swift.min(1, rate * dt)
            }
            let base = i == 0 ? AudioSystem.ownJetVolume : AudioSystem.otherJetVolume
            v.low.volume = v.level[0] * base * v.sputter
            v.high.volume = v.level[1] * base * 0.8 * v.sputter
            v.wind.volume = v.level[2] * base * 0.7
            v.speed.rate = 0.85 + 0.2 * thrust - 0.12 * (1 - low)
            if i > 0, let p = j?.pos {
                v.mix.position = AVAudio3DPoint(x: p.x, y: p.y, z: p.z)
                let d = length(p - listener)
                v.mix.reverbBlend = d < 40 ? 0.08 : d < 150 ? 0.02 : 0
            }
            jetVoices[i] = v
        }
    }

    /// The cockpit's loops and the jets' voices: made once the sounds are, each playing silently until wanted.
    fileprivate func startMechLoops() {
        guard cockpitLoops.isEmpty else { return }
        for (i, name) in ["c.reactor", "c.servo", "c.spin", "c.alarm"].enumerated() {
            guard let b = buffers[name] else { return }
            let n = AVAudioPlayerNode()
            engine.attach(n)
            if i == 1 || i == 2 {
                let v = AVAudioUnitVarispeed()
                engine.attach(v)
                engine.connect(n, to: v, format: format)
                engine.connect(v, to: engine.mainMixerNode, format: format)
                cockpitSpeed.append(v)
            } else {
                engine.connect(n, to: engine.mainMixerNode, format: format)
            }
            n.volume = 0
            n.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil)
            cockpitLoops.append(n)
        }
        guard let lowB = buffers["j.low"], let highB = buffers["j.high"], let windB = buffers["m.wind"] else { return }
        for i in 0..<3 {
            let mix = AVAudioMixerNode()
            let speed = AVAudioUnitVarispeed()
            engine.attach(mix)
            engine.attach(speed)
            if i == 0 {
                engine.connect(mix, to: engine.mainMixerNode, format: format)
            } else {
                engine.connect(mix, to: environment, format: format)
                mix.renderingAlgorithm = .HRTFHQ
            }
            let players = [lowB, highB, windB].map { b -> AVAudioPlayerNode in
                let n = AVAudioPlayerNode()
                engine.attach(n)
                n.volume = 0
                return n
            }
            engine.connect(players[0], to: mix, fromBus: 0, toBus: mix.nextAvailableInputBus, format: format)
            engine.connect(players[1], to: speed, format: format)
            engine.connect(speed, to: mix, fromBus: 0, toBus: mix.nextAvailableInputBus, format: format)
            engine.connect(players[2], to: mix, fromBus: 0, toBus: mix.nextAvailableInputBus, format: format)
            for (n, b) in zip(players, [lowB, highB, windB]) { n.scheduleBuffer(b, at: nil, options: .loops, completionHandler: nil) }
            jetVoices.append(JetVoice(low: players[0], high: players[1], wind: players[2], speed: speed, mix: mix))
        }
    }

    /// The limiter between everything and the speakers (again after the output changes, a different device's format).
    fileprivate func connectLimiter() {
        let out: AVAudioFormat
        if offline {
            out = engine.manualRenderingFormat
        } else {
            let hw = engine.outputNode.outputFormat(forBus: 0)
            guard hw.sampleRate > 0, hw.channelCount > 0,
                  let f = AVAudioFormat(standardFormatWithSampleRate: hw.sampleRate, channels: hw.channelCount) else { return }
            out = f
        }
        engine.disconnectNodeOutput(engine.mainMixerNode)
        engine.disconnectNodeOutput(limiter)
        engine.disconnectNodeOutput(master)
        engine.connect(engine.mainMixerNode, to: limiter, format: out)
        engine.connect(limiter, to: master, format: out)
        engine.connect(master, to: engine.outputNode, format: out)
        // Fast enough for a blast's first crack. It holds peaks at full scale; then a decibel under that.
        AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_AttackTime, kAudioUnitScope_Global, 0, 0.002, 0)
        AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_DecayTime, kAudioUnitScope_Global, 0, 0.04, 0)
        AudioUnitSetParameter(limiter.audioUnit, kLimiterParam_PreGain, kAudioUnitScope_Global, 0, 0, 0)
        master.outputVolume = pow(10, -1.0 / 20)
    }

    // MARK: making them

    /// A wreck's and kneeling's sounds pitched by the mech: the ANVIL lower, SYLVARA higher.
    fileprivate static func kindPitch(_ k: Mech.Kind) -> Float { k == .anvil ? 0.85 : k == .sylvara ? 1.15 : k == .cleric ? 0.78 : k == .phasm ? 1.25 : k == .seeker ? 0.72 : k == .raijin ? 1.1 : 1 }

    fileprivate static func coef(_ hz: Double) -> Float { Float(1 - exp(-2 * .pi * hz / AudioSystem.sampleRate)) }
    fileprivate static func env(_ t: Double, _ attack: Double, _ decay: Double) -> Float {
        Float(Swift.min(t / attack, 1) * exp(-Swift.max(t - attack, 0) * decay))
    }
    fileprivate static func soft(_ x: Float, _ drive: Float) -> Float { tanh(x * drive) / tanh(drive) }

    /// A buffer from samples, its tail faded so it doesn't click.
    fileprivate func pcm(_ samples: [Float]) -> AVAudioPCMBuffer {
        let n = samples.count
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Swift.max(n, 1)))!
        b.frameLength = AVAudioFrameCount(n)
        let d = b.floatChannelData![0]
        for i in 0..<n { d[i] = samples[i] }
        let fade = Swift.min(800, n)
        for i in 0..<fade { d[n - 1 - i] *= Float(i) / Float(fade) }
        return b
    }

    fileprivate func energy(_ b: AVAudioPCMBuffer) -> Float {
        let d = b.floatChannelData![0]
        var e: Float = 0
        for i in 0..<Int(b.frameLength) { e += d[i] * d[i] }
        return e
    }

    /// `b` scaled to carry as much sound in all as `reference` does (times `k` in level).
    fileprivate func matched(_ b: AVAudioPCMBuffer, to reference: AVAudioPCMBuffer, by k: Float = 1) -> AVAudioPCMBuffer {
        let e = energy(b)
        guard e > 0 else { return b }
        let g = k * (energy(reference) / e).squareRoot()
        let d = b.floatChannelData![0]
        for i in 0..<Int(b.frameLength) { d[i] *= g }
        return b
    }

    /// A sound as heard from a way off: through two poles at `cutoff`, and with its echo off the buildings, if `echo`.
    fileprivate func dulled(_ b: AVAudioPCMBuffer, cutoff: Double, echo: Float = 0) -> AVAudioPCMBuffer {
        let n = Int(b.frameLength), s = b.floatChannelData![0]
        let echoAt = Int(Double.random(in: 0.12...0.2) * AudioSystem.sampleRate)
        let total = n + (echo > 0 ? echoAt : 0)
        var out = [Float](repeating: 0, count: total)
        let k = AudioSystem.coef(cutoff)
        var a: Float = 0, c: Float = 0
        for i in 0..<total {
            let x: Float = i < n ? s[i] : 0
            a += (x - a) * k
            c += (a - c) * k
            out[i] += c
            if echo > 0 && i + echoAt < total { out[i + echoAt] += c * echo }
        }
        return pcm(out)
    }

    /// One mech's footfall, or (`landing`) coming down onto both feet from a height. A deep thud as the weight goes
    /// down, the plate of the foot ringing, grit crunching under it and a rumble through the ground, then the
    /// hydraulics taking the weight. Three ways: whole (close by), its thud and rumble (a way off), its sub alone.
    fileprivate struct FootVoice {
        var thudFrom: Double, thudTo: Double, thudDecay: Double
        var partials: [Double], ringDecay: Double, ring: Float
        var hissLow: Double, hissHigh: Double, hiss: Float
        var debris: Float
        var rumbleHz: Double, rumble: Float, rumbleDecay: Double
        var length: Double
    }

    fileprivate func footfall(_ v: FootVoice, landing: Bool) -> [AVAudioPCMBuffer] {
        let sr = AudioSystem.sampleRate
        let length = landing ? v.length + 0.9 : v.length
        let n = Int(length * sr)
        var full = [Float](repeating: 0, count: n), mid = full, far = full
        let pitch = Double.random(in: 0.94...1.06)
        let amps = v.partials.map { _ in Float.random(in: 0.6...1.4) }
        let phases = v.partials.map { _ in Double.random(in: 0...(2 * .pi)) }
        let hissAt = landing ? Double.random(in: 0.28...0.36) : Double.random(in: 0.08...0.14)
        let second = Double.random(in: 0.05...0.08)
        let cRumble = AudioSystem.coef(v.rumbleHz), cHi = AudioSystem.coef(v.hissHigh), cLo = AudioSystem.coef(v.hissLow)
        let cD1 = AudioSystem.coef(1400), cD2 = AudioSystem.coef(250), cSub = AudioSystem.coef(110), cDeb = AudioSystem.coef(400)
        var ph1 = 0.0, ph2 = 0.0
        var r1: Float = 0, r2: Float = 0, d1: Float = 0, d2: Float = 0, h1: Float = 0, h2: Float = 0
        var s1: Float = 0, s2: Float = 0, db: Float = 0
        let rumbleDecay = landing ? v.rumbleDecay * 0.45 : v.rumbleDecay
        let debrisDecay: Double = landing ? 12 : 30
        for i in 0..<n {
            let t = Double(i) / sr
            let nz = Float.random(in: -1...1)
            ph1 += 2 * .pi * (v.thudTo + (v.thudFrom - v.thudTo) * exp(-t * 28)) * pitch / sr
            var thud = Float(sin(ph1)) * AudioSystem.env(t, 0.002, v.thudDecay)
            if landing && t > second {
                let x = t - second
                ph2 += 2 * .pi * (v.thudTo + (v.thudFrom - v.thudTo) * exp(-x * 28)) * pitch * 0.93 / sr
                thud += Float(sin(ph2)) * AudioSystem.env(x, 0.002, v.thudDecay) * 0.8
            }
            r1 += (nz - r1) * cRumble
            r2 += (r1 - r2) * cRumble
            let rumble = r2 * AudioSystem.env(t, 0.008, rumbleDecay) * v.rumble * 6
            d1 += (nz - d1) * cD1
            d2 += (d1 - d2) * cD2
            let crunch = (d1 - d2) * AudioSystem.env(t, 0.001, debrisDecay) * v.debris * (landing ? 1.8 : 1)
            var ring: Float = 0
            let tr = t - 0.004
            if tr > 0 {
                for (j, f) in v.partials.enumerated() {
                    let e = AudioSystem.env(tr, 0.0005, v.ringDecay * (1 + Double(j) * 0.35))
                    ring += Float(sin(2 * .pi * f * pitch * tr + phases[j])) * amps[j] * e
                }
            }
            ring *= v.ring
            var hiss: Float = 0
            if t > hissAt {
                h1 += (nz - h1) * cHi
                h2 += (h1 - h2) * cLo
                hiss = (h1 - h2) * AudioSystem.env(t - hissAt, landing ? 0.08 : 0.03, landing ? 3 : 9) * v.hiss
            }
            s1 += (thud + rumble - s1) * cSub
            s2 += (s1 - s2) * cSub
            db += (crunch - db) * cDeb
            full[i] = thud + rumble + crunch + ring + hiss
            mid[i] = thud + rumble + db * 1.5
            far[i] = s2
        }
        // One scale for all three: each band as loud as what is left of it.
        var top: Float = 1e-6
        for x in full { top = Swift.max(top, abs(x)) }
        let k: Float = 0.8 / top
        return [full, mid, far].map { band in pcm(band.map { AudioSystem.soft($0 * k, 1.2) }) }
    }

    /// Everything of the mechs' made here: each sound by distance band (`mechBank`), and the cockpit's.
    fileprivate func buildMechBanks() {
        let sr = AudioSystem.sampleRate
        func c(_ hz: Double) -> Float { AudioSystem.coef(hz) }
        func env(_ t: Double, _ a: Double, _ d: Double) -> Float { AudioSystem.env(t, a, d) }
        func soft(_ x: Float, _ k: Float) -> Float { AudioSystem.soft(x, k) }
        func bands(_ near: [AVAudioPCMBuffer], mid: Double, far: Double, echo: Float = 0.35) -> [[AVAudioPCMBuffer]] {
            [near, near.map { dulled($0, cutoff: mid) }, near.map { dulled($0, cutoff: far, echo: echo) }]
        }

        // Feet: the first mech, the ANVIL (heavier, lower, longer) and SYLVARA (lighter, higher, quicker).
        let feet: [Mech.Kind: FootVoice] = [
            .standard: FootVoice(thudFrom: 85, thudTo: 40, thudDecay: 9, partials: [290, 470, 690, 1040, 1520], ringDecay: 9, ring: 0.16,
                                 hissLow: 2200, hissHigh: 6000, hiss: 0.1, debris: 0.6, rumbleHz: 140, rumble: 1.0, rumbleDecay: 4, length: 0.9),
            .anvil: FootVoice(thudFrom: 70, thudTo: 33, thudDecay: 7, partials: [205, 340, 515, 780, 1170], ringDecay: 7, ring: 0.15,
                              hissLow: 1300, hissHigh: 3800, hiss: 0.12, debris: 0.8, rumbleHz: 120, rumble: 1.3, rumbleDecay: 3.2, length: 1.05),
            .sylvara: FootVoice(thudFrom: 110, thudTo: 52, thudDecay: 13, partials: [470, 770, 1190, 1760, 2480], ringDecay: 13, ring: 0.14,
                                hissLow: 3000, hissHigh: 8000, hiss: 0.06, debris: 0.35, rumbleHz: 170, rumble: 0.6, rumbleDecay: 5.5, length: 0.7),
            // GABRIEL: the heaviest, slowest tread of them all, deep and long, its plate ringing low.
            .cleric: FootVoice(thudFrom: 62, thudTo: 28, thudDecay: 6, partials: [180, 300, 455, 690, 1030], ringDecay: 6, ring: 0.17,
                               hissLow: 1100, hissHigh: 3400, hiss: 0.12, debris: 0.95, rumbleHz: 105, rumble: 1.5, rumbleDecay: 2.8, length: 1.2),
            // PHASM: lighter again, a quick high knock of its narrow foot and the click of its claws.
            .phasm: FootVoice(thudFrom: 125, thudTo: 60, thudDecay: 16, partials: [620, 980, 1480, 2150, 3000], ringDecay: 16, ring: 0.12,
                              hissLow: 3500, hissHigh: 9000, hiss: 0.04, debris: 0.25, rumbleHz: 190, rumble: 0.4, rumbleDecay: 7, length: 0.55),
            // THE SEEKER: as deep as GABRIEL's, duller (its feet are grown over), more grit and ground under it.
            .seeker: FootVoice(thudFrom: 58, thudTo: 26, thudDecay: 5.5, partials: [150, 245, 380, 560, 840], ringDecay: 9, ring: 0.07,
                               hissLow: 900, hissHigh: 2600, hiss: 0.16, debris: 1.1, rumbleHz: 95, rumble: 1.6, rumbleDecay: 2.6, length: 1.25),
            // RAIJIN: light and quick, a sharp armoured step between SYLVARA's and the first mech's.
            .raijin: FootVoice(thudFrom: 100, thudTo: 48, thudDecay: 12, partials: [400, 650, 980, 1450, 2100], ringDecay: 12, ring: 0.15,
                               hissLow: 2800, hissHigh: 7200, hiss: 0.07, debris: 0.4, rumbleHz: 160, rumble: 0.7, rumbleDecay: 5, length: 0.75),
        ]
        for (kind, v) in feet {
            let steps = (0..<6).map { _ in footfall(v, landing: false) }
            mechBank["step\(kind.rawValue)"] = (0..<3).map { b in steps.map { $0[b] } }
            let lands = (0..<2).map { _ in footfall(v, landing: true) }
            mechBank["land\(kind.rawValue)"] = (0..<3).map { b in lands.map { $0[b] } }
        }

        // The cannon's round: a hard crack and the bark of the blast out of the barrel over a deep thump, what is left
        // of the old chirp a quick electric drop, and a tick of the links. Far off, a dull thump and its echo.
        func round() -> AVAudioPCMBuffer {
            var chirpPh = 0.0, thumpPh = 0.0, hp: Float = 0, bk1: Float = 0, bk2: Float = 0, fz: Float = 0
            let pitch = Double.random(in: 0.95...1.05)
            return normalized(make(0.42) { t, _ in
                let nz = Float.random(in: -1...1)
                hp += (nz - hp) * c(1800)
                let crack = (nz - hp) * env(t, 0.0003, 230) * 1.1
                bk1 += (nz - bk1) * c(950)
                bk2 += (bk1 - bk2) * c(260)
                let barkTone = Float(sin(2 * .pi * (420 + 260 * exp(-t * 60)) * pitch * t)) * env(t, 0.001, 32) * 0.3
                let bark = (bk1 - bk2) * env(t, 0.0008, 38) * 2.6 + barkTone
                chirpPh += 2 * .pi * (110 + 900 * exp(-t * 95)) * pitch / sr
                let chirp = Float(tanh(sin(chirpPh) * 2.5)) * env(t, 0.001, 30) * 0.2
                thumpPh += 2 * .pi * (34 + 41 * exp(-t * 22)) * pitch / sr
                let thump = Float(sin(thumpPh)) * env(t, 0.001, 15)
                let sub = Float(sin(2 * .pi * 42 * t)) * env(t, 0.004, 13) * 0.4
                fz += ((nz - hp) - fz) * c(7000)
                let fizz = fz * env(t, 0.0008, 70) * 0.2
                let link: Float = t > 0.02 ? Float(sin(2 * .pi * 3300 * (t - 0.02))) * env(t - 0.02, 0.0004, 110) * 0.08 : 0
                return soft(crack + bark + chirp + thump + sub + fizz + link, 1.6)
            }, peak: 1)
        }
        func thump(_ freq: Double, length: Double) -> AVAudioPCMBuffer {
            var lp1: Float = 0, lp2: Float = 0, lpe: Float = 0
            let echoAt = Double.random(in: 0.14...0.24)
            let pitch = Double.random(in: 0.95...1.05)
            return make(length) { t, _ in
                let nz = Float.random(in: -1...1)
                lp1 += (nz - lp1) * 0.025
                lp2 += (lp1 - lp2) * 0.025
                let tone = Float(sin(2 * .pi * freq * pitch * t)) * 0.6
                let body = (lp2 * 9 + tone) * Float(exp(-t * 20)) * Float(Swift.min(1, t / 0.003))
                var echo: Float = 0
                if t > echoAt {
                    let te = t - echoAt
                    lpe += (nz - lpe) * 0.02
                    echo = lpe * 4 * Float(exp(-te * 14)) * Float(Swift.min(1, te / 0.01))
                }
                return body + echo
            }
        }
        let rounds = (0..<3).map { _ in round() }
        mechBank["cannon"] = [rounds, rounds.map { dulled($0, cutoff: 1600) },
                              rounds.map { matched(thump(55, length: 0.6), to: dulled($0, cutoff: 350)) }]

        // The dash: close, as it is; far off, the roar's rumble and a deep thump.
        if let dash = buffers["mechDash"] {
            var rl1: Float = 0, rl2: Float = 0, ph = 0.0
            let rumble = make(1.6) { t, _ in
                let nz = Float.random(in: -1...1)
                rl1 += (nz - rl1) * c(240)
                rl2 += (rl1 - rl2) * c(240)
                ph += 2 * .pi * (36 + 30 * exp(-t * 8)) / sr
                return rl2 * env(t, 0.06, 2.4) * 8 + Float(sin(ph)) * env(t, 0.004, 7) * 0.5
            }
            mechBank["mechDash"] = [[dash], [dulled(dash, cutoff: 1800)], [matched(rumble, to: dulled(dash, cutoff: 300))]]
        }

        // SYLVARA's jets lighting: a crack, a roar opening up and dying quickly, a thump; as much sound in all as a dash.
        var jh: Float = 0, jr: Float = 0, jph = 0.0
        let ignite = make(1.1) { t, _ in
            let nz = Float.random(in: -1...1)
            jh += (nz - jh) * c(3000)
            let crack = (nz - jh) * env(t, 0.0008, 60) * 0.8
            let cutoff = 900 + 3800 * exp(-pow((t - 0.08) / 0.12, 2)) + 500 * exp(-t * 4)
            jr += (nz - jr) * c(cutoff)
            let roar = jr * env(t, 0.015, 3.6) * 1.5
            jph += 2 * .pi * (45 + 60 * exp(-t * 10)) / sr
            let boom = Float(sin(jph)) * env(t, 0.003, 10) * 0.7
            return soft(crack + roar + boom, 1.5)
        }
        if let dash = buffers["mechDash"] { buffers["jetIgnite"] = matched(ignite, to: dash) }
        if let b = buffers["jetIgnite"] { mechBank["jetIgnite"] = bands([b], mid: 1800, far: 500) }
        // Their roar held, a loop each: low, and high (pitched by how hard they push).
        var jl1: Float = 0, jl2: Float = 0
        buffers["j.low"] = normalized(seamless(3) { t in
            let nz = Float.random(in: -1...1)
            jl1 += (nz - jl1) * c(650)
            jl2 += (jl1 - jl2) * c(90)
            let flutter = Float(0.85 + 0.15 * sin(2 * .pi * 3 * t))
            return (jl1 * 2.2 + jl2 * 4) * flutter
        }, peak: 0.8)
        var jg1: Float = 0, jg2: Float = 0
        buffers["j.high"] = normalized(seamless(3) { t in
            let nz = Float.random(in: -1...1)
            jg1 += (nz - jg1) * c(3200)
            jg2 += (jg1 - jg2) * c(500)
            return (jg1 - jg2) * 1.8 + Float(sin(2 * .pi * 1180 * t) * 0.04)
        }, peak: 0.8)

        // SYLVARA's rifle: the charge's beeps carry (they are the warning); the shot far off is a boom and its echo.
        // The charge is the warning: a way off it keeps its beep, and a little more than distance alone would leave it.
        if let b = buffers["sniperCharge"] {
            let mid = dulled(b, cutoff: 3500), far = dulled(b, cutoff: 2800)
            mechBank["sniperCharge"] = [[b], [matched(mid, to: mid, by: 1.6)], [matched(far, to: far, by: 1.6)]]
        }
        if let b = buffers["sniperShot"] { mechBank["sniperShot"] = bands([b], mid: 2200, far: 700, echo: 0.4) }

        // RAIJIN, the thunder god's mech (`MechRaijin.swift`). Into the void: the air sucked in, swelling, then a
        // thunderclap as it tears and a falling shimmer; out of it: an electric crack, a buzz, a shimmer rising.
        func rc(_ hz: Double) -> Float { Float(1 - exp(-2 * .pi * hz / AudioSystem.sampleRate)) }
        func renv(_ t: Double, _ a: Double, _ d: Double) -> Float { Float(Swift.min(t / a, 1) * exp(-Swift.max(t - a, 0) * d)) }
        func rsoft(_ x: Float, _ k: Float) -> Float { tanh(x * k) / tanh(k) }
        var viLP: Float = 0, viLP2: Float = 0, viBoom: Double = 0, viShim: Double = 0
        buffers["raijinVoidIn"] = normalized(make(1.4) { t, _ in
            let n = Float.random(in: -1...1)
            let x = Swift.min(t / 0.32, 1)
            viLP += (n - viLP) * rc(200 + 3800 * x * x)
            let suck = viLP * Float(x * x) * (t < 0.32 ? 1 : Float(exp(-(t - 0.32) * 30))) * 1.4
            let k = Swift.max(t - 0.32, 0), hit: Float = t >= 0.32 ? 1 : 0
            viLP2 += (n - viLP2) * rc(900 * exp(-k * 3) + 120)
            let crack = (n * renv(k, 0.001, 40) * 0.9 + viLP2 * renv(k, 0.005, 3.2) * 1.6) * hit
            viBoom += 2 * .pi * (55 - 25 * Swift.min(k / 0.6, 1)) / AudioSystem.sampleRate
            let boom = Float(sin(viBoom)) * renv(k, 0.01, 2.6) * 0.9 * hit
            viShim += 2 * .pi * (1300 * exp(-k * 2.5) + 260) / AudioSystem.sampleRate
            let shim = Float(sin(viShim) + 0.5 * sin(viShim * 1.5)) * renv(k, 0.02, 3) * 0.22 * hit
            return rsoft(suck + crack + boom + shim, 1.5)
        }, peak: 0.85)
        var voBuzz: Double = 0, voShim: Double = 0, voLP: Float = 0
        buffers["raijinVoidOut"] = normalized(make(1.0) { t, _ in
            let n = Float.random(in: -1...1)
            voLP += (n - voLP) * rc(2500 * exp(-t * 6) + 200)
            let crack = n * renv(t, 0.0008, 60) + voLP * renv(t, 0.003, 7) * 1.2
            voBuzz += 2 * .pi * 140 / AudioSystem.sampleRate
            let buzz = Float(sin(voBuzz) > 0 ? 1 : -1) * renv(t, 0.002, 9) * 0.25
            voShim += 2 * .pi * (350 + 1500 * Swift.min(t / 0.5, 1)) / AudioSystem.sampleRate
            let shim = Float(sin(voShim)) * renv(t, 0.05, 5) * 0.2
            let thump = Float(sin(2 * .pi * 60 * t)) * renv(t, 0.004, 10) * 0.8
            return rsoft(crack + buzz + shim + thump, 1.5)
        }, peak: 0.85)
        // Its beam: thunder breaking as it fires, an electric roar; then while it lasts, a crackling hum (two seconds,
        // faded at both ends so one laid over the last carries on).
        var bsLP: Float = 0, bsLP2: Float = 0, bsRoar: Double = 0, bsBoom: Double = 0
        buffers["raijinBeamStart"] = normalized(make(2.4) { t, _ in
            let n = Float.random(in: -1...1)
            bsLP += (n - bsLP) * rc(1400 * exp(-t * 1.5) + 150)
            bsLP2 += (bsLP - bsLP2) * rc(90)
            let crack = n * renv(t, 0.001, 30) * 0.9 + bsLP * renv(t, 0.01, 1.6) * 1.3 + bsLP2 * renv(t, 0.05, 1.2) * 2.5
            bsBoom += 2 * .pi * (48 - 20 * Swift.min(t / 1.2, 1)) / AudioSystem.sampleRate
            let boom = Float(sin(bsBoom)) * renv(t, 0.01, 1.4)
            bsRoar += 2 * .pi * (110 + 30 * sin(2 * .pi * 7 * t)) / AudioSystem.sampleRate
            let roar = Float(sin(bsRoar) + 0.5 * sin(bsRoar * 2) + 0.33 * sin(bsRoar * 3)) * renv(t, 0.08, 1.1) * 0.35
            return rsoft(crack + boom + roar, 1.8)
        }, peak: 0.9)
        var bhPh: Double = 0, bhLP: Float = 0
        buffers["raijinBeamHum"] = normalized(make(2.0) { t, _ in
            let n = Float.random(in: -1...1)
            bhPh += 2 * .pi * (98 + 4 * sin(2 * .pi * 0.7 * t)) / AudioSystem.sampleRate
            var saw: Float = 0
            for h in 1...7 { saw += Float(sin(bhPh * Double(h))) / Float(h) }
            let tremolo = Float(0.75 + 0.25 * sin(2 * .pi * 23 * t))
            bhLP += (n - bhLP) * rc(3000)
            // Crackle: sparse snaps of noise.
            let snap: Float = Float.random(in: 0...1) < 0.0009 ? 6 : 0
            let crackle = bhLP * (0.25 + snap)
            let fade = Float(Swift.min(t / 0.15, 1) * Swift.min((2.0 - t) / 0.15, 1))
            return rsoft((saw * 0.35 * tremolo + crackle * 0.4) * fade, 1.4)
        }, peak: 0.7)
        for (name, mid, far, echo) in [("raijinVoidIn", 1800.0, 500.0, Float(0.35)), ("raijinVoidOut", 2000, 500, 0.3),
                                       ("raijinBeamStart", 2000, 600, 0.45), ("raijinBeamHum", 1500, 400, 0)] {
            if let b = buffers[name] { mechBank[name] = bands([b], mid: mid, far: far, echo: echo) }
        }

        // A rocket leaving its pod: a pop, a whoomp swelling as it lights, and the motor's roar going away with a crackle.
        var rh: Float = 0, rr: Float = 0, rr2: Float = 0, rph = 0.0
        buffers["mechRocket"] = normalized(make(1.1) { t, _ in
            let nz = Float.random(in: -1...1)
            rh += (nz - rh) * c(2500)
            let pop = (nz - rh) * env(t, 0.0005, 80) * 0.6
            rph += 2 * .pi * (60 + 80 * Swift.min(t / 0.06, 1)) / sr
            let whoomp = Float(sin(rph)) * env(t, 0.01, 9) * 0.9
            let cutoff = 700 + 3600 * exp(-t * 2.4)
            rr += (nz - rr) * c(cutoff)
            rr2 += (rr - rr2) * c(cutoff * 1.5)
            let crackle: Float = Float.random(in: 0...1) < 0.004 ? Float.random(in: -1...1) * 0.7 : 0
            let roar = (rr2 * 1.6 + crackle * env(t, 0.02, 3)) * env(t, 0.03, 2.4)
            return soft(pop + whoomp + roar, 1.4)
        }, peak: 0.8)
        if let b = buffers["mechRocket"] { mechBank["mechRocket"] = bands([b], mid: 1600, far: 500) }

        // A stroke starting: a heavy whoosh swept up and down as the blade (the fist) comes round, its servos whining.
        var sw1: Float = 0, sw2: Float = 0, sph = 0.0
        buffers["mechSwing"] = normalized(make(0.75) { t, _ in
            let nz = Float.random(in: -1...1)
            let sweep = exp(-pow((t - 0.3) / 0.14, 2))
            let f = 140 + 650 * sweep
            sw1 += (nz - sw1) * c(f * 1.6)
            sw2 += (sw1 - sw2) * c(f * 0.5)
            let air = (sw1 - sw2) * Float(sweep) * 2.4 + sw2 * Float(sweep) * 1.2
            sph += 2 * .pi * (520 + 520 * Swift.min(t / 0.35, 1)) / sr
            let whine = Float(sin(sph) * 0.6 + sin(sph * 2.02) * 0.3 + sin(sph * 3.01) * 0.12)
            let servo = whine * env(t, 0.04, 4) * 0.22
            let hiss = (nz - sw1) * env(t, 0.01, 18) * 0.06
            return soft(air + servo + hiss, 1.3)
        }, peak: 0.75)
        if let b = buffers["mechSwing"] { mechBank["mechSwing"] = bands([b], mid: 1500, far: 400, echo: 0) }

        // The cleric's bubble (`MechCleric.swift`): going up, a deep swell under a rising chord of bell tones that
        // shimmer as the pieces fly out; coming down, the same falling away.
        func bubble(up: Bool) -> AVAudioPCMBuffer {
            var ph = [Double](repeating: 0, count: 6), lo = 0.0
            var n1: Float = 0
            let chord: [Double] = [196, 293.7, 392, 587.3, 784, 1174.7]
            let len = up ? 2.4 : 1.6
            return normalized(make(len) { t, _ in
                let x = t / len
                let rise = up ? Swift.min(x * 3, 1) : 1 - x
                lo += 2 * .pi * (up ? 48 + 30 * Swift.min(x * 2, 1) : 70 - 30 * x) / sr
                let swell = Float(sin(lo)) * Float(up ? env(t, 0.35, 1.4) : env(t, 0.02, 2.2)) * 0.9
                var bells: Float = 0
                for (i, f) in chord.enumerated() {
                    let on = up ? Double(i) * 0.09 : 0
                    guard t >= on else { continue }
                    let bend = up ? 1 + 0.015 * Swift.min((t - on) * 4, 1) : 1 - 0.04 * x
                    ph[i] += 2 * .pi * f * bend / sr
                    let shimmer = 1 + 0.25 * sin(2 * .pi * (5 + Double(i)) * t)
                    bells += Float(sin(ph[i]) * shimmer) * env(t - on, 0.01, up ? 1.3 : 2.4) * (0.32 - Float(i) * 0.035)
                }
                let nz = Float.random(in: -1...1)
                n1 += (nz - n1) * c(3500)
                let air = (nz - n1) * Float(rise) * env(t, 0.2, 2.5) * 0.08
                return soft(swell + bells * Float(0.6 + 0.4 * rise) + air, 1.2)
            }, peak: 0.7)
        }
        mechBank["bubbleUp"] = bands([bubble(up: true)], mid: 2500, far: 700)
        mechBank["bubbleDown"] = bands([bubble(up: false)], mid: 2500, far: 700)

        // Landing: the blade shearing metal (a high tearing scream sweeping down) and ringing, or the fist's hard
        // clang; under either a deep thud, what it hit giving way, and a rumble.
        func strike(punch: Bool) -> AVAudioPCMBuffer {
            let partials: [Double] = punch ? [380, 615, 925, 1370, 2050] : [1240, 1870, 2930, 4120]
            let decays: [Double] = punch ? [5, 6.5, 8, 11, 14] : [6, 8, 11, 15]
            let phases = partials.map { _ in Double.random(in: 0...(2 * .pi)) }
            var sh1: Float = 0, sh2: Float = 0, cr1: Float = 0, cr2: Float = 0, rb1: Float = 0, rb2: Float = 0, thPh = 0.0
            return normalized(make(punch ? 1.3 : 1.5) { t, _ in
                let nz = Float.random(in: -1...1)
                let shearF: Double = punch ? 3000 : 7000 * exp(-t * 6) + 1800
                sh1 += (nz - sh1) * c(shearF)
                sh2 += (sh1 - sh2) * c(shearF * 0.4)
                let shear = (sh1 - sh2) * (punch ? env(t, 0.0005, 70) : env(t, 0.004, 9) * 0.9)
                var ring: Float = 0
                for (j, f) in partials.enumerated() { ring += Float(sin(2 * .pi * f * t + phases[j])) * env(t, 0.0008, decays[j]) }
                ring *= punch ? 0.16 : 0.1
                thPh += 2 * .pi * (48 + 70 * exp(-t * 22)) / sr
                let thud = Float(sin(thPh)) * env(t, 0.002, 6)
                cr1 += (nz - cr1) * c(1600)
                cr2 += (cr1 - cr2) * c(200)
                let crunch = (cr1 - cr2) * env(t, 0.003, 11) * 1.2
                rb1 += (nz - rb1) * c(120)
                rb2 += (rb1 - rb2) * c(120)
                let rumble = rb2 * env(t, 0.02, 2.4) * 7
                return soft(shear + ring + thud + crunch + rumble, 1.5)
            }, peak: 0.85)
        }
        buffers["mechSword"] = strike(punch: false)
        buffers["mechPunch"] = strike(punch: true)
        if let b = buffers["mechSword"] { mechBank["mechSword"] = bands([b], mid: 1800, far: 450) }
        if let b = buffers["mechPunch"] { mechBank["mechPunch"] = bands([b], mid: 1800, far: 450) }

        // Hits on the pilot's own hull, two takes each: small arms ticking off it; a round's clang; a heavy blow and the
        // frame groaning after it.
        func hullHit(_ tier: Int) -> AVAudioPCMBuffer {
            switch tier {
            case 0:
                let ticks = (0..<Int.random(in: 2...3)).map { _ in (Double.random(in: 0...0.04), Double.random(in: 2300...3900)) }
                var l1: Float = 0
                return normalized(make(0.3) { t, _ in
                    let nz = Float.random(in: -1...1)
                    l1 += (nz - l1) * c(2500)
                    var v: Float = Float(sin(2 * .pi * 90 * t)) * env(t, 0.002, 30) * 0.3
                    for (at, f) in ticks where t >= at {
                        let x = t - at
                        v += Float(sin(2 * .pi * f * x)) * env(x, 0.0003, 45) * 0.35 + (nz - l1) * env(x, 0.0002, 300) * 0.5
                    }
                    return v
                }, peak: 0.85)
            case 1:
                let partials: [Double] = [520, 830, 1310, 1960].map { $0 * Double.random(in: 0.92...1.08) }
                var m1: Float = 0
                return normalized(make(0.55) { t, _ in
                    let nz = Float.random(in: -1...1)
                    m1 += (nz - m1) * c(1800)
                    let knock = Float(sin(2 * .pi * (70 + 40 * exp(-t * 30)) * t)) * env(t, 0.002, 16) * 0.8
                    let blow = m1 * env(t, 0.0008, 50) * 2.0 + knock
                    var ring: Float = 0
                    for (j, f) in partials.enumerated() { ring += Float(sin(2 * .pi * f * t)) * env(t, 0.001, 10 + Double(j) * 3) }
                    return soft(blow + ring * 0.14, 1.3)
                }, peak: 0.85)
            default:
                var h1: Float = 0, h2: Float = 0, ph = 0.0
                let creakF = Double.random(in: 260...340)
                return normalized(make(1.1) { t, _ in
                    let nz = Float.random(in: -1...1)
                    h1 += (nz - h1) * c(2000)
                    h2 += (h1 - h2) * c(160)
                    ph += 2 * .pi * (44 + 60 * exp(-t * 18)) / sr
                    let blow = Float(sin(ph)) * env(t, 0.002, 5) + (h1 - h2) * env(t, 0.001, 13) * 1.6 + h2 * env(t, 0.01, 3) * 4
                    let plates = sin(2 * .pi * 180 * t) + 0.7 * sin(2 * .pi * 291 * t) + 0.45 * sin(2 * .pi * 455 * t)
                    let ring = Float(plates) * env(t, 0.002, 4) * 0.14
                    let creak: Float = t > 0.15 ? Float(sin(2 * .pi * creakF * (t + 0.004 * sin(2 * .pi * 7 * t)))) * env(t - 0.15, 0.08, 4) * 0.08 : 0
                    return soft(blow + ring + creak, 1.4)
                }, peak: 0.85)
            }
        }
        for tier in 0..<3 { mechBank["hullHit\(tier)"] = [(0..<2).map { _ in hullHit(tier) }] }

        // An enemy SYLVARA's laser on it: two short rising beeps.
        buffers["mechTargeted"] = make(0.3) { t, _ in
            let second = t >= 0.14
            let x = second ? t - 0.14 : t
            let f: Double = second ? 1900 : 1500
            guard x < 0.1 else { return 0 }
            let e = Float(Swift.min(x / 0.006, 1) * exp(-x * 14))
            return Float(sin(2 * .pi * f * x) + 0.3 * sin(4 * .pi * f * x)) * e * 0.5
        }
        // Climbing in: the hatch shutting with a clunk and its latch, then its power spooling up to its running note.
        var bph = 0.0, bh: Float = 0
        buffers["mechBoard"] = normalized(make(1.6) { t, _ in
            let nz = Float.random(in: -1...1)
            bh += (nz - bh) * c(1500)
            let plate = Float(sin(2 * .pi * 410 * t) + 0.6 * sin(2 * .pi * 760 * t)) * env(t, 0.001, 22) * 0.18
            let clunk = Float(sin(2 * .pi * 62 * t)) * env(t, 0.002, 18) * 0.8 + bh * env(t, 0.001, 45) * 1.2 + plate
            let latch: Float = t > 0.12 ? (nz - bh) * env(t - 0.12, 0.0005, 160) * 0.4 : 0
            let x = Swift.min(Swift.max((t - 0.2) / 1.1, 0), 1)
            bph += 2 * .pi * (70 + 330 * (1 - pow(1 - x, 2))) / sr
            let note = Float(sin(bph) + 0.4 * sin(bph * 2) + 0.15 * sin(bph * 3))
            let spool = note * Float(Swift.min(x * 3, 1)) * env(Swift.max(t - 0.2, 0), 0.4, 1.4) * 0.35
            return soft(clunk + latch + spool, 1.3)
        }, peak: 0.75)
        // Climbing out: its power winding down, the air let out, the hatch.
        var lph = 0.0, lh1: Float = 0, lh2: Float = 0, lb: Float = 0
        buffers["mechLeave"] = normalized(make(1.5) { t, _ in
            let nz = Float.random(in: -1...1)
            let x = Swift.min(t / 1.0, 1)
            lph += 2 * .pi * (400 - 340 * x * (2 - x)) / sr
            let spool = Float(sin(lph) + 0.4 * sin(lph * 2)) * Float(Swift.max(0, 1 - x)) * 0.35
            lh1 += (nz - lh1) * c(5000)
            lh2 += (lh1 - lh2) * c(900)
            let hiss: Float = t > 0.55 ? (lh1 - lh2) * env(t - 0.55, 0.02, 4) * 0.6 : 0
            lb += (nz - lb) * c(1500)
            let te = t - 0.95
            let clunk: Float = te > 0 ? Float(sin(2 * .pi * 58 * te)) * env(te, 0.002, 16) * 0.8 + lb * env(te, 0.001, 45) * 1.1 : 0
            return soft(spool + hiss + clunk, 1.3)
        }, peak: 0.75)

        // A mech wrecked, its power dying: the relays' clunk, its reactor's whine falling away, sparks crackling as they
        // short, and its frame groaning lower as its knees give.
        var pdPh = 0.0, pdL: Float = 0, pdH: Float = 0, pdCrk: Float = 0, gr1: Float = 0, gr2: Float = 0, grPh = 0.0
        buffers["mechPowerDown"] = normalized(make(1.6) { t, _ in
            let nz = Float.random(in: -1...1)
            pdL += (nz - pdL) * c(900)
            let clunk = Float(sin(2 * .pi * 70 * t)) * env(t, 0.002, 14) * 0.7 + pdL * env(t, 0.001, 40) * 0.9
            pdPh += 2 * .pi * (60 + 1250 * exp(-t * 2.6)) / sr
            let whine = Float(sin(pdPh) + 0.45 * sin(pdPh * 2.01) + 0.2 * sin(pdPh * 3.02)) * Float(exp(-t * 1.6) * Swift.min(1, t / 0.01)) * 0.32
            pdH += (nz - pdH) * c(3500)
            if Double.random(in: 0...1) < 0.0009 * exp(-t * 2.2) { pdCrk = Float.random(in: 0.5...1) }
            pdCrk *= 0.995
            let crackle = (nz - pdH) * pdCrk * 0.9
            let g = t - 0.2
            var groan: Float = 0
            if g > 0 {
                grPh += 2 * .pi * (95 - 30 * Swift.min(g / 1.1, 1) + 6 * sin(2 * .pi * 5.5 * g)) / sr
                let saw = Float(grPh.truncatingRemainder(dividingBy: 2 * .pi) / .pi - 1)
                gr1 += (saw - gr1) * c(420)
                gr2 += (gr1 - gr2) * c(260)
                groan = gr2 * env(g, 0.18, 1.6) * Float(0.7 + 0.3 * sin(2 * .pi * 3.1 * g)) * 2.2
            }
            return soft(clunk + whine + crackle + groan, 1.4)
        }, peak: 0.8)
        // Its hull hitting the ground: a deep thud to feel, plates crumpling and ringing, pieces clattering down after,
        // and the rumble of it.
        let plates: [Double] = [173, 268, 419, 611, 887, 1290]
        let platePhases = plates.map { _ in Double.random(in: 0...(2 * .pi)) }
        var coPh = 0.0, cr1: Float = 0, cr2: Float = 0, rb1: Float = 0, rb2: Float = 0, db1: Float = 0, clat: Float = 0, clatF = 2000.0, clatPh = 0.0
        buffers["mechCollapse"] = normalized(make(2.4) { t, _ in
            let nz = Float.random(in: -1...1)
            coPh += 2 * .pi * (28 + 34 * exp(-t * 9)) / sr
            let thud = Float(sin(coPh)) * env(t, 0.003, 3.2) * 1.2
            cr1 += (nz - cr1) * c(1700)
            cr2 += (cr1 - cr2) * c(240)
            let gate = Float(0.6 + 0.4 * sin(2 * .pi * 23 * t + 3 * sin(2 * .pi * 7 * t)))
            let crumple = (cr1 - cr2) * env(t, 0.002, 6) * gate * 1.6
            var ring: Float = 0
            for (j, f) in plates.enumerated() { ring += Float(sin(2 * .pi * f * t + platePhases[j])) * env(t, 0.002, 2.2 + Double(j) * 0.9) }
            if t > 0.15 && t < 1.4 && Double.random(in: 0...1) < 0.00025 * exp(-(t - 0.15) * 1.5) {
                clat = 1
                clatF = Double.random(in: 900...3200)
            }
            clat *= 0.9993
            clatPh += 2 * .pi * clatF / sr
            db1 += (nz - db1) * c(2500)
            let debris = (Float(sin(clatPh)) * 0.5 + (nz - db1)) * clat * 0.35
            rb1 += (nz - rb1) * c(110)
            rb2 += (rb1 - rb2) * c(110)
            let rumble = rb2 * env(t, 0.02, 1.3) * 9
            return soft(thud + crumple + ring * 0.12 + debris + rumble, 1.5)
        }, peak: 0.9)
        // Its hydraulics: kneeling, the servos' note falling and the air let out; rising, the note climbing and the
        // pressure let in first. A lock's clunk as it settles.
        func hydraulics(rising: Bool) -> AVAudioPCMBuffer {
            var ph = 0.0, h1: Float = 0, h2: Float = 0, gb: Float = 0
            return normalized(make(1.25) { t, _ in
                let nz = Float.random(in: -1...1)
                let x = Swift.min(t / 0.95, 1)
                ph += 2 * .pi * (rising ? 380 + 520 * x : 880 - 470 * x) / sr
                let teeth = Float(0.65 + 0.35 * sin(2 * .pi * 34 * t))
                let whine = Float(sin(ph) * 0.55 + sin(ph * 2) * 0.22 + sin(ph * 3) * 0.08) * teeth
                let servo = whine * env(t, 0.05, 0.9) * Float(t < 0.95 ? 1 : Swift.max(0, 1 - (t - 0.95) / 0.06)) * 0.3
                h1 += (nz - h1) * c(6500)
                h2 += (h1 - h2) * c(1500)
                let hiss = (h1 - h2) * (rising ? env(t, 0.01, 7) * 0.7 + env(t, 0.15, 1.6) * 0.25 : env(t, 0.08, 1.4) * 0.55)
                let te = t - 0.97
                gb += (nz - gb) * c(1200)
                let clunk: Float = te > 0 ? Float(sin(2 * .pi * 64 * te)) * env(te, 0.002, 18) * 0.85 + gb * env(te, 0.001, 50) * 0.8
                    + Float(sin(2 * .pi * 1540 * te)) * env(te, 0.0005, 60) * 0.12 : 0
                return soft(servo + hiss + clunk, 1.3)
            }, peak: 0.75)
        }
        buffers["mechKneel"] = hydraulics(rising: false)
        buffers["mechRise"] = hydraulics(rising: true)
        for name in ["mechKneel", "mechRise"] {
            if let b = buffers[name] { mechBank[name] = bands([b], mid: 1800, far: 500, echo: 0.2) }
        }
        if let b = buffers["mechPowerDown"] { mechBank["mechPowerDown"] = bands([b], mid: 1600, far: 450) }
        if let b = buffers["mechCollapse"] { mechBank["mechCollapse"] = bands([b], mid: 1500, far: 350, echo: 0.4) }

        // The cockpit's loops: the reactor's hum, slowly beating; the servos' whine and their gears; the cannon's barrels
        // spinning; the armour alarm, two soft tones a second.
        var ra: Float = 0
        buffers["c.reactor"] = normalized(seamless(4) { t in
            let nz = Float.random(in: -1...1)
            ra += (nz - ra) * 0.01
            let beat = 0.8 + 0.2 * sin(2 * .pi * 0.5 * t)
            let hum = (sin(2 * .pi * 55 * t) * 0.6 + sin(2 * .pi * 110 * t) * 0.35 + sin(2 * .pi * 165.5 * t) * 0.12) * beat
            let whine = sin(2 * .pi * 2210 * t) * 0.025 * (0.6 + 0.4 * sin(2 * .pi * 0.25 * t))
            return Float(hum + whine) * 0.5 + ra * 3
        }, peak: 0.8)
        var sg: Float = 0
        buffers["c.servo"] = normalized(seamless(2) { t in
            let nz = Float.random(in: -1...1)
            sg += (nz - sg) * 0.15
            let teeth = Float(0.6 + 0.4 * sin(2 * .pi * 40 * t))
            let whine = Float(sin(2 * .pi * 880 * t) * 0.5 + sin(2 * .pi * 1760 * t) * 0.22 + sin(2 * .pi * 2640 * t) * 0.08)
            return whine * 0.35 + (nz - sg) * teeth * 0.08 + sg * 0.2
        }, peak: 0.8)
        var sp1: Float = 0
        buffers["c.spin"] = normalized(seamless(2) { t in
            let nz = Float.random(in: -1...1)
            sp1 += (nz - sp1) * 0.05
            let rattle = Float(0.7 + 0.3 * sin(2 * .pi * 30 * t))
            let whine = Float(sin(2 * .pi * 1100 * t) * 0.45 + sin(2 * .pi * 2200 * t) * 0.2 + sin(2 * .pi * 550 * t) * 0.25)
            return whine * rattle * 0.35 + sp1 * 2.5 * rattle
        }, peak: 0.8)
        buffers["c.alarm"] = seamless(2) { t in
            let x = t.truncatingRemainder(dividingBy: 1)
            guard x < 0.32 else { return 0 }
            let f: Double = x < 0.16 ? 880 : 660
            let local = x < 0.16 ? x : x - 0.16
            let e = Float(Swift.min(local / 0.015, 1) * Swift.min((0.16 - local) / 0.03, 1))
            return Float(sin(2 * .pi * f * t) + 0.25 * sin(4 * .pi * f * t)) * e * 0.6
        }
    }
}

extension AudioSystem {
    /// Buildings coming down (`GameCollapse.swift`), each by distance band like the mechs' (`mechBank`): the groan of
    /// what is about to go, a crack and then a deep creak as it gives, grit sifting; and the crash, a heavy thud,
    /// the roar of it breaking up and coming down, pieces clattering on long after, and a rumble rolling under it all.
    fileprivate func buildCollapseSounds() {
        let sr = AudioSystem.sampleRate
        func c(_ hz: Double) -> Float { AudioSystem.coef(hz) }
        func env(_ t: Double, _ a: Double, _ d: Double) -> Float { AudioSystem.env(t, a, d) }
        func soft(_ x: Float, _ k: Float) -> Float { AudioSystem.soft(x, k) }
        func bands(_ near: [AVAudioPCMBuffer], mid: Double, far: Double, echo: Float) -> [[AVAudioPCMBuffer]] {
            [near, near.map { dulled($0, cutoff: mid) }, near.map { dulled($0, cutoff: far, echo: echo) }]
        }
        /// A resonance struck by `x`: rings at `hz`, dying in about `decay` seconds.
        struct Resonator {
            var a1: Float, a2: Float, y1: Float = 0, y2: Float = 0
            init(_ hz: Double, decay: Double, rate: Double) {
                let r = exp(-1 / (decay * rate))
                a1 = Float(2 * r * cos(2 * .pi * hz / rate))
                a2 = Float(-r * r)
            }
            mutating func step(_ x: Float) -> Float {
                let y = x + a1 * y1 + a2 * y2
                y2 = y1
                y1 = y
                return y
            }
        }

        // The groan: a sharp crack as it fractures, then stick-slip creaking, slow and deep, with the steel in it
        // complaining higher up, and grit pattering down.
        func groan() -> AVAudioPCMBuffer {
            var creak = [Resonator(118, decay: 0.05, rate: sr), Resonator(233, decay: 0.04, rate: sr), Resonator(391, decay: 0.025, rate: sr)]
            var steel = Resonator(Double.random(in: 820...1100), decay: 0.09, rate: sr)
            var crackBody = Resonator(Double.random(in: 1400...2100), decay: 0.02, rate: sr)
            var phase = 0.0, lp: Float = 0, hp: Float = 0, rb: Float = 0, rb2: Float = 0, grit: Float = 0
            let wobble = Double.random(in: 0.5...0.9), start = Double.random(in: 0.12...0.2)
            return normalized(make(2.4) { t, _ in
                let nz = Float.random(in: -1...1)
                // The crack.
                hp += (nz - hp) * c(3000)
                let crack = (nz - hp) * env(t, 0.0005, 45) * 1.4 + crackBody.step(nz * env(t, 0.0005, 60)) * 0.08
                // Stick-slip: a pulse each time it gives, as often as it is moving, slowing and quickening.
                var creaking: Float = 0
                if t > start {
                    let tt = t - start
                    let rate = 22 + 18 * sin(2 * .pi * wobble * tt) + 8 * sin(2 * .pi * 2.3 * tt)
                    phase += rate / sr
                    var pulse: Float = 0
                    if phase >= 1 {
                        phase -= 1
                        pulse = Float.random(in: 0.6...1.0)
                    }
                    let swell = env(tt, 0.25, 0.9) * Float(tt < 1.9 ? 1 : Swift.max(0, 1 - (tt - 1.9) / 0.3))
                    let x = pulse * swell
                    creaking = (creak[0].step(x) * 0.05 + creak[1].step(x) * 0.035 + creak[2].step(x) * 0.02) * 1.0
                        + steel.step(x * Float(0.3 + 0.7 * sin(2 * .pi * 0.4 * tt) * sin(2 * .pi * 0.4 * tt))) * 0.012
                }
                // Grit sifting down.
                if Double.random(in: 0...1) < 0.0018 * Double(env(t, 0.2, 1.4)) { grit = Float.random(in: 0.3...1) }
                grit *= 0.995
                lp += (nz - lp) * c(4500)
                let patter = (nz - lp) * grit * 0.25
                // Felt more than heard under it.
                rb += (nz - rb) * c(70)
                rb2 += (rb - rb2) * c(70)
                let rumble = rb2 * env(t, 0.1, 1.2) * 7
                return soft(crack + creaking + patter + rumble, 1.4)
            }, peak: 0.85)
        }
        mechBank["buildingGroan"] = bands([groan(), groan()], mid: 1400, far: 380, echo: 0.35)

        // The crash.
        func crash() -> AVAudioPCMBuffer {
            var ph = 0.0, rb1: Float = 0, rb2: Float = 0, rr1: Float = 0, rr2: Float = 0, hp: Float = 0, cl: Float = 0
            var pieces = (0..<6).map { _ in Resonator(Double.random(in: 180...2400), decay: Double.random(in: 0.01...0.05), rate: sr) }
            var thuds: [Double] = (0..<4).map { _ in Double.random(in: 0.35...1.9) }.sorted()
            var thudAt = -10.0, thudHz = 50.0
            return normalized(make(5.5) { t, _ in
                let nz = Float.random(in: -1...1)
                // The first blow: a deep thud, falling.
                ph += 2 * .pi * (36 + 30 * exp(-t * 6)) / sr
                let blow = Float(sin(ph)) * env(t, 0.004, 2.6) * 1.1
                // Slabs landing after.
                if let next = thuds.first, t >= next {
                    thuds.removeFirst()
                    thudAt = t
                    thudHz = Double.random(in: 38...62)
                }
                let te = t - thudAt
                let thud: Float = te >= 0 && te < 1 ? Float(sin(2 * .pi * thudHz * te)) * env(te, 0.003, 7) * 0.8 : 0
                // The roar of it breaking up and coming down: crumbling noise, a dense rain of pieces thinning out.
                rr1 += (nz - rr1) * c(1100)
                rr2 += (rr1 - rr2) * c(180)
                let roar = (rr1 - rr2) * env(t, 0.03, 1.1) * Float(0.7 + 0.3 * sin(2 * .pi * 9 * t + 2 * sin(2 * .pi * 3 * t))) * 2.2
                let density = 0.012 * exp(-t * 0.9) + 0.0006
                var clatter: Float = 0
                if Double.random(in: 0...1) < density {
                    cl = Float.random(in: 0.3...1)
                    let k = Int.random(in: 0..<pieces.count)
                    clatter += pieces[k].step(cl) * 0.02
                }
                for k in pieces.indices { clatter += pieces[k].step(0) * 0.02 }
                hp += (nz - hp) * c(5000)
                let grit = (nz - hp) * env(t, 0.01, 0.6) * 0.35
                // The rumble rolling on.
                rb1 += (nz - rb1) * c(90)
                rb2 += (rb1 - rb2) * c(90)
                let rumble = rb2 * env(t, 0.05, 0.55) * 16
                return soft(blow + thud + roar + clatter + grit + rumble, 1.6)
            }, peak: 0.95)
        }
        mechBank["buildingCrash"] = bands([crash(), crash()], mid: 1300, far: 300, echo: 0.45)

        // Something out in the open breaking (`GamePieces.swift`).
        // Boards: a sharp crack or two as it splinters, the boards knocking as they fly and land, a dull thump under it.
        func wood() -> AVAudioPCMBuffer {
            var body = [Resonator(Double.random(in: 280...360), decay: 0.04, rate: sr), Resonator(Double.random(in: 620...760), decay: 0.025, rate: sr),
                        Resonator(Double.random(in: 1300...1700), decay: 0.015, rate: sr)]
            var cracks: [Double] = [0, Double.random(in: 0.03...0.09)] + (0..<Int.random(in: 1...2)).map { _ in Double.random(in: 0.1...0.22) }
            var knocks: [Double] = (0..<Int.random(in: 5...8)).map { _ in Double.random(in: 0.25...1.1) }.sorted()
            var hp: Float = 0, lp: Float = 0, at = -10.0, knockAt = -10.0, ph = 0.0
            var knock = Resonator(500, decay: 0.03, rate: sr)
            return normalized(make(1.5) { t, _ in
                let nz = Float.random(in: -1...1)
                if let c = cracks.first, t >= c { cracks.removeFirst(); at = t }
                let ce = t - at
                hp += (nz - hp) * c(2500)
                let snap = ce >= 0 && ce < 0.2 ? (nz - hp) * env(ce, 0.0003, 70) * 1.3 : 0
                var b: Float = 0
                for k in body.indices { b += body[k].step(snap * 0.6) * 0.05 }
                if let k = knocks.first, t >= k {
                    knocks.removeFirst()
                    knockAt = t
                    knock = Resonator(Double.random(in: 380...900), decay: Double.random(in: 0.02...0.05), rate: sr)
                }
                let ke = t - knockAt
                let kn: Float = ke >= 0 && ke < 0.15 ? knock.step(nz * env(ke, 0.0004, 120)) * 0.09 : knock.step(0) * 0.09
                ph += 2 * .pi * (70 + 40 * exp(-t * 18)) / sr
                let thump = Float(sin(ph)) * env(t, 0.002, 14) * 0.7
                lp += (nz - lp) * c(1800)
                let rustle = lp * env(t, 0.01, 5) * 0.25
                return soft(snap + b + kn + thump + rustle, 1.3)
            }, peak: 0.9)
        }
        mechBank["pieceWood"] = bands([wood(), wood(), wood()], mid: 1600, far: 420, echo: 0.3)

        // Steel: a hollow bang ringing out, the tear of it giving way, panels clanging down after.
        func metal() -> AVAudioPCMBuffer {
            var ring = [Resonator(Double.random(in: 85...110), decay: 0.5, rate: sr), Resonator(Double.random(in: 190...240), decay: 0.35, rate: sr),
                        Resonator(Double.random(in: 430...560), decay: 0.25, rate: sr), Resonator(Double.random(in: 900...1250), decay: 0.18, rate: sr),
                        Resonator(Double.random(in: 1900...2600), decay: 0.1, rate: sr)]
            var clangs: [Double] = (0..<Int.random(in: 3...5)).map { _ in Double.random(in: 0.35...1.5) }.sorted()
            var clang = [Resonator(700, decay: 0.12, rate: sr), Resonator(1500, decay: 0.08, rate: sr)]
            var clangAt = -10.0, hp: Float = 0, bp1: Float = 0, bp2: Float = 0
            let tearHz = Double.random(in: 1400...2200)
            let gains: [Float] = [0.06, 0.045, 0.03, 0.02, 0.012]
            return normalized(make(2.2) { t, _ in
                let nz = Float.random(in: -1...1)
                let strike = nz * env(t, 0.0005, 90)
                var bang: Float = 0
                for k in ring.indices { bang += ring[k].step(strike) * gains[k] }
                // The tear: a narrow band of noise, wavering, as it rips.
                bp1 += (nz - bp1) * c(tearHz)
                bp2 += (bp1 - bp2) * c(tearHz * 0.6)
                let tear = (bp1 - bp2) * env(t - 0.04, 0.05, 3.5) * Float(0.6 + 0.4 * sin(2 * .pi * 31 * t)) * Float(t > 0.04 ? 1 : 0) * 1.4
                if let k = clangs.first, t >= k {
                    clangs.removeFirst()
                    clangAt = t
                    clang = [Resonator(Double.random(in: 500...900), decay: 0.12, rate: sr), Resonator(Double.random(in: 1200...1900), decay: 0.08, rate: sr)]
                }
                let ke = t - clangAt
                let hit = ke >= 0 && ke < 0.1 ? nz * env(ke, 0.0004, 160) : 0
                let cl = clang[0].step(hit) * 0.05 + clang[1].step(hit) * 0.03
                hp += (nz - hp) * c(6000)
                let grit = (nz - hp) * env(t, 0.001, 30) * 0.3
                return soft(bang + tear + cl + grit, 1.5)
            }, peak: 0.92)
        }
        mechBank["pieceMetal"] = bands([metal(), metal(), metal()], mid: 1500, far: 380, echo: 0.35)

        // Glass: the crack of the pane going, a wash of splinters, then pieces ringing as they land, thinning out.
        func glass() -> AVAudioPCMBuffer {
            var tinks: [Double] = (0..<Int.random(in: 22...30)).map { _ in 0.05 + pow(Double.random(in: 0...1), 1.7) * 0.95 }.sorted()
            var rings = (0..<5).map { _ in Resonator(Double.random(in: 2600...7200), decay: Double.random(in: 0.02...0.07), rate: sr) }
            var hits = [Double](repeating: -10, count: 5), loud = [Float](repeating: 0, count: 5), next = 0
            var body = Resonator(Double.random(in: 900...1300), decay: 0.035, rate: sr)
            var hp: Float = 0, bp: Float = 0
            return normalized(make(1.35) { t, _ in
                let nz = Float.random(in: -1...1)
                hp += (nz - hp) * c(4200)
                let high = nz - hp
                bp += (high - bp) * c(9000)
                let crack = high * env(t, 0.0002, 55) * 1.1 + body.step(nz * env(t, 0.0003, 200)) * 0.12
                let wash = bp * (env(t, 0.006, 9) * 0.5 + env(t - 0.09, 0.02, 7) * (t > 0.09 ? 0.28 : 0))
                if let k = tinks.first, t >= k {
                    tinks.removeFirst()
                    rings[next] = Resonator(Double.random(in: 2300...7600), decay: Double.random(in: 0.015...0.075), rate: sr)
                    hits[next] = t
                    loud[next] = Float.random(in: 0.3...1) * Float(1 - 0.6 * t)
                    next = (next + 1) % 5
                }
                var tink: Float = 0
                for k in rings.indices {
                    let ke = t - hits[k]
                    tink += rings[k].step(ke >= 0 && ke < 0.02 ? nz * env(ke, 0.0002, 500) * loud[k] : 0) * 0.055
                }
                return soft(crack + wash + tink, 1.2)
            }, peak: 0.85)
        }
        mechBank["pieceGlass"] = bands([glass(), glass(), glass()], mid: 3200, far: 900, echo: 0.2)

        // Concrete: a hard crack, lumps knocking apart and grit pattering down, a short thud.
        func stone() -> AVAudioPCMBuffer {
            var lumps: [Double] = (0..<Int.random(in: 6...10)).map { _ in Double.random(in: 0.05...0.9) }.sorted()
            var lump = Resonator(300, decay: 0.02, rate: sr)
            var lumpAt = -10.0, hp: Float = 0, lp1: Float = 0, lp2: Float = 0, ph = 0.0
            var crackBody = Resonator(Double.random(in: 1100...1600), decay: 0.02, rate: sr)
            return normalized(make(1.4) { t, _ in
                let nz = Float.random(in: -1...1)
                hp += (nz - hp) * c(2000)
                let crack = (nz - hp) * env(t, 0.0003, 55) * 1.2 + crackBody.step(nz * env(t, 0.0003, 80)) * 0.06
                if let k = lumps.first, t >= k {
                    lumps.removeFirst()
                    lumpAt = t
                    lump = Resonator(Double.random(in: 180...520), decay: Double.random(in: 0.012...0.03), rate: sr)
                }
                let le = t - lumpAt
                let kn = lump.step(le >= 0 && le < 0.08 ? nz * env(le, 0.0005, 140) : 0) * 0.1
                lp1 += (nz - lp1) * c(900)
                lp2 += (lp1 - lp2) * c(250)
                let crumble = (lp1 - lp2) * env(t, 0.01, 3.2) * 1.6
                ph += 2 * .pi * (55 + 30 * exp(-t * 12)) / sr
                let thud = Float(sin(ph)) * env(t, 0.003, 11) * 0.8
                return soft(crack + kn + crumble + thud, 1.4)
            }, peak: 0.9)
        }
        mechBank["pieceStone"] = bands([stone(), stone(), stone()], mid: 1400, far: 350, echo: 0.3)
    }
}

// MARK: - the sound report

extension AudioSystem {
    /// One sound as the game has it in memory: for `--sound-report` (`SoundReport.swift`) and `--sound-export`.
    struct Catalogued {
        let name: String
        /// The sound this is a take or distance band of: what `Assets/audio/tweaks.json` and the sound editor call it.
        let group: String
        /// Which of the report's families it is judged in.
        let family: String
        /// Plays over and over, so its end must meet its start.
        let loop: Bool
        let buffer: AVAudioPCMBuffer
    }

    /// The sounds that play over and over.
    static let loopNames: Set<String> = ["smoke.hiss", "w.babble", "w.roar", "d.engine", "m.wind", "m.zipwhine", "m.scrape",
                                         "c.reactor", "c.servo", "c.spin", "c.alarm", "j.low", "j.high", "wx.rain", "wx.wind",
                                         "zombie.night", "zombie.fire", "zombie.drone"]

    /// Every sound there is, each take and each distance band of it.
    func catalogue() -> [Catalogued] {
        var out: [Catalogued] = []
        func add(_ name: String, _ group: String, _ family: String, _ b: AVAudioPCMBuffer) {
            out.append(Catalogued(name: name, group: group, family: family, loop: AudioSystem.loopNames.contains(group), buffer: b))
        }
        for kind in WeaponKind.allCases where kind.rawValue < shotSounds.count {
            // A grenade isn't fired.
            if kind == .frag { continue }
            for (k, b) in shotSounds[kind.rawValue].enumerated() { add("gun.\(kind).own.\(k)", "gun.\(kind).own", "guns", b) }
            for band in ShotBand.allCases {
                for (k, b) in shotBank[kind.rawValue][band.rawValue].enumerated() { add("gun.\(kind).\(band).\(k)", "gun.\(kind)", "guns far off", b) }
            }
        }
        for (k, b) in steps.enumerated() { add("step.\(k)", "step", "footsteps", b) }
        // What a mech sound's near takes are: the bands further off are made from them.
        for (name, bank) in mechBank {
            for (band, takes) in bank.enumerated() {
                for (k, b) in takes.enumerated() {
                    let bandName = ["near", "mid", "far"][band]
                    add("mech.\(name).\(bandName).\(k)", "mech.\(name)", band == 0 ? AudioSystem.family(name) : AudioSystem.family(name) + " far off", b)
                }
            }
        }
        let banked = Set(mechBank.keys)
        for (name, takes) in buffers.takes where !banked.contains(name) {
            for (k, b) in takes.enumerated() {
                add(takes.count > 1 ? "\(name).\(k)" : name, name, AudioSystem.family(name), stereoOf[ObjectIdentifier(b)]?.two ?? b)
            }
        }
        let z = zombieKit
        for kind in ZombieKind.allCases {
            for cry in [ZombieCry.groan, .snarl, .shriek, .death] {
                for (k, b) in z.cries[kind.rawValue][cry.rawValue].enumerated() { add("zombie.\(kind).\(cry).\(k)", "zombie.\(kind).\(cry)", "zombies", b) }
            }
            for (k, b) in z.steps[kind.rawValue].enumerated() { add("zombie.\(kind).step.\(k)", "zombie.\(kind).step", "footsteps", b) }
        }
        for (k, b) in z.drags.enumerated() { add("zombie.drag.\(k)", "zombie.drag", "footsteps", b) }
        for (k, b) in z.claws.enumerated() { add("zombie.claw.\(k)", "zombie.claw", "impacts", b) }
        for (k, b) in z.owls.enumerated() { add("zombie.owl.\(k)", "zombie.owl", "ambience", b) }
        for (name, b) in [("horn", z.waveStart), ("wavedone", z.waveDone), ("night", z.bed), ("fire", z.fire), ("drone", z.drone)] {
            if let b { add("zombie.\(name)", "zombie.\(name)", name == "wavedone" || name == "horn" ? "interface" : "ambience", b) }
        }
        return out.sorted { $0.name < $1.name }
    }

    /// Every sound held, each made over by `f` (given what `catalogue` calls it and whether it loops), in place: the guns,
    /// the footsteps, the mechs' at each distance, the rest, the stereo each of those is heard in close up, and the dead's.
    /// A take two sounds share is made over once for each, so each keeps its own.
    fileprivate func remake(_ f: (_ group: String, _ loop: Bool, AVAudioPCMBuffer) -> AVAudioPCMBuffer) {
        // The sounds as they were, kept until the end, so no new buffer can take the place (and identity) of an old one.
        var kept: [AVAudioPCMBuffer] = []
        var made: [String: [ObjectIdentifier: AVAudioPCMBuffer]] = [:]
        func one(_ group: String, _ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
            if let m = made[group]?[ObjectIdentifier(b)] { return m }
            let m = f(group, AudioSystem.loopNames.contains(group), b)
            kept.append(b)
            made[group, default: [:]][ObjectIdentifier(b)] = m
            return m
        }
        func all(_ group: String, _ t: [AVAudioPCMBuffer]) -> [AVAudioPCMBuffer] { t.map { one(group, $0) } }
        for kind in WeaponKind.allCases where kind.rawValue < shotSounds.count {
            shotSounds[kind.rawValue] = all("gun.\(kind).own", shotSounds[kind.rawValue])
            if kind.rawValue < shotBank.count { shotBank[kind.rawValue] = shotBank[kind.rawValue].map { all("gun.\(kind)", $0) } }
        }
        steps = all("step", steps)
        for (name, bank) in mechBank { mechBank[name] = bank.map { all("mech.\(name)", $0) } }
        let banked = Set(mechBank.keys)
        var stereo: [ObjectIdentifier: (one: AVAudioPCMBuffer, two: AVAudioPCMBuffer)] = [:]
        for (name, takes) in buffers.takes {
            let group = banked.contains(name) ? "mech.\(name)" : name
            buffers.set(name, takes.map { b in
                let n = one(group, b)
                if let s = stereoOf[ObjectIdentifier(b)] { stereo[ObjectIdentifier(n)] = (n, n === b ? s.two : one(group, s.two)) }
                return n
            })
        }
        stereoOf = stereo
        let z = zombieKit
        for kind in ZombieKind.allCases where kind.rawValue < z.cries.count {
            z.cries[kind.rawValue] = z.cries[kind.rawValue].enumerated().map { c, t in
                all("zombie.\(kind).\(ZombieCry(rawValue: c).map { "\($0)" } ?? "\(c)")", t)
            }
            if kind.rawValue < z.steps.count { z.steps[kind.rawValue] = all("zombie.\(kind).step", z.steps[kind.rawValue]) }
        }
        z.drags = all("zombie.drag", z.drags)
        z.claws = all("zombie.claw", z.claws)
        z.owls = all("zombie.owl", z.owls)
        z.waveStart = z.waveStart.map { one("zombie.horn", $0) }
        z.waveDone = z.waveDone.map { one("zombie.wavedone", $0) }
        z.bed = z.bed.map { one("zombie.night", $0) }
        z.fire = z.fire.map { one("zombie.fire", $0) }
        z.drone = z.drone.map { one("zombie.drone", $0) }
        withExtendedLifetime(kept) {}
    }

    /// Each sound played as `Assets/audio/tweaks.json` has it (`SoundTweaks`): louder or quieter, higher or lower.
    fileprivate func applyTweaks() {
        guard SoundTweaks.enabled else { return }
        applyTweaks(SoundTweaks.load())
    }

    /// The sounds made over by `tweaks`, by what `catalogue` calls them. Before the engine starts (or for a test).
    func applyTweaks(_ tweaks: [String: SoundTweak]) {
        guard !tweaks.isEmpty else { return }
        remake { group, loop, b in tweaks[group].map { SoundTweaks.apply($0, to: b, loop: loop) } ?? b }
    }

    private static func family(_ name: String) -> String {
        if name.hasPrefix("wx.") { return "weather" }
        if name.hasPrefix("step.") { return "footsteps" }
        if name.hasPrefix("step") || name.hasPrefix("land") { return "mech feet" }
        switch name {
        case "cannon", "mech.cannon.own", "mechRocket", "plasma", "ownPlasma", "sniperShot", "sniperCharge", "mechSword", "mechPunch", "mechSwing": return "mech weapons"
        case "boom", "frag", "megaboom", "flashbang", "plasmaHit", "smoke.pop": return "explosions"
        case "buildingGroan", "buildingCrash", "pieceWood", "pieceMetal", "pieceStone", "pieceGlass", "mechCollapse": return "destruction"
        case "tick", "ping", "thud", "wallPing", "k.flesh", "k.metal", "k.wall", "headshot", "katanaDeflect": return "impacts"
        case "reload", "dry", "pickup", "pin": return "gun handling"
        case "k.swing", "katanaDraw", "katanaSwing": return "blades"
        case "smoke.hiss", "w.babble", "w.roar", "d.engine", "m.wind", "jet": return "ambience"
        case "ring", "beep", "armed", "defused", "radio", "win", "lose", "sad", "buy", "fanfare", "confirm", "ding", "kill", "knock", "knockedDown",
             "revived", "locking", "locked", "mechTargeted", "c.alarm": return "interface"
        case _ where name.hasPrefix("ping"): return "interface"
        case _ where name.hasPrefix("m."): return "movement"
        case _ where name.hasPrefix("hullHit"): return "impacts"
        default: return "mech body"
        }
    }
}
