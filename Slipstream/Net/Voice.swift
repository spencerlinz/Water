import AVFoundation
import Foundation

/// How voices travel: Opus, 20 ms to a packet, one packet to a datagram.
enum VoiceFormat {
    static let sampleRate = 48000.0
    static let frames = 960
    static let bitRate = 24000
    /// Nothing an encoder here makes comes near this; anything larger isn't a voice packet.
    static let maxPacket = 400
    static let pcm = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
    static let opus: AVAudioFormat = {
        var d = AudioStreamBasicDescription(mSampleRate: sampleRate, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
                                            mFramesPerPacket: UInt32(frames), mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0)
        return AVAudioFormat(streamDescription: &d)!
    }()
}

/// A moment of someone talking. `speaker` is their place in the lobby's list of players (the host is 0); the host
/// fills it in as it passes the packet on, so nobody can speak as someone else.
struct VoicePacket: Equatable {
    var speaker: UInt8 = 0
    var seq: UInt16 = 0
    var opus = Data()

    init(speaker: UInt8 = 0, seq: UInt16, opus: Data) {
        self.speaker = speaker
        self.seq = seq
        self.opus = opus
    }

    func encode() -> Data {
        var w = ByteWriter(kind: .voice)
        w.u8(speaker)
        w.u16(seq)
        w.u16(UInt16(opus.count))
        w.append(opus)
        return w.data
    }

    init?(_ r: inout ByteReader) {
        speaker = r.u8()
        seq = r.u16()
        let n = Int(r.u16())
        guard n > 0, n <= VoiceFormat.maxPacket, n <= r.remaining else { return nil }
        opus = r.data(n)
        if !r.ok { return nil }
    }
}

/// Turns what a microphone hears into Opus packets. It takes sound at any rate and with any number of channels,
/// brings it to one channel at 48 kHz, evens out how loud the speaker is, and hands back each packet as it fills.
final class VoiceEncoder {
    private let converter: AVAudioConverter
    private var resampler: AVAudioConverter?
    private var resamplerFormat: AVAudioFormat?
    private var pending: [Float] = []
    /// How loud this speaker has been lately, to bring a quiet microphone up and a hot one down.
    private var loudness: Float = 0.06

    init?() {
        guard let c = AVAudioConverter(from: VoiceFormat.pcm, to: VoiceFormat.opus) else { return nil }
        c.bitRate = VoiceFormat.bitRate
        converter = c
    }

    /// Before a new stretch of talking: nothing left over from the last one.
    func reset() {
        pending.removeAll(keepingCapacity: true)
        converter.reset()
        resampler?.reset()
    }

    /// Sound as the microphone gives it.
    func feed(_ buffer: AVAudioPCMBuffer) -> [Data] {
        guard buffer.frameLength > 0 else { return [] }
        let source = mono(buffer)
        var ready = source
        if source.format != VoiceFormat.pcm {
            if resamplerFormat != source.format {
                resampler = AVAudioConverter(from: source.format, to: VoiceFormat.pcm)
                resamplerFormat = source.format
            }
            let capacity = AVAudioFrameCount(Double(source.frameLength) * VoiceFormat.sampleRate / source.format.sampleRate) + 256
            guard let r = resampler, let out = AVAudioPCMBuffer(pcmFormat: VoiceFormat.pcm, frameCapacity: capacity) else { return [] }
            var fed = false
            var error: NSError?
            r.convert(to: out, error: &error) { _, status in
                if fed {
                    status.pointee = .noDataNow
                    return nil
                }
                fed = true
                status.pointee = .haveData
                return source
            }
            guard error == nil else { return [] }
            ready = out
        }
        guard let samples = ready.floatChannelData?[0] else { return [] }
        return push(Array(UnsafeBufferPointer(start: samples, count: Int(ready.frameLength))))
    }

    /// One channel from however many the microphone has: the first two averaged. An interface with eight inputs has
    /// the microphone on the first of them, and averaging all eight would leave an eighth of it.
    private func mono(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        let format = buffer.format
        guard format.channelCount > 1, format.commonFormat == .pcmFormatFloat32, !format.isInterleaved, let channels = buffer.floatChannelData,
              let one = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: 1, interleaved: false),
              let out = AVAudioPCMBuffer(pcmFormat: one, frameCapacity: buffer.frameLength), let mixed = out.floatChannelData?[0] else { return buffer }
        out.frameLength = buffer.frameLength
        for i in 0..<Int(buffer.frameLength) { mixed[i] = (channels[0][i] + channels[1][i]) * 0.5 }
        return out
    }

    /// Mono samples at 48 kHz. Returns the packets they complete.
    func push(_ samples: [Float]) -> [Data] {
        pending.append(contentsOf: samples)
        var packets: [Data] = []
        while pending.count >= VoiceFormat.frames {
            var chunk = Array(pending.prefix(VoiceFormat.frames))
            pending.removeFirst(VoiceFormat.frames)
            level(&chunk)
            packets.append(contentsOf: encode(chunk))
        }
        return packets
    }

    private func level(_ x: inout [Float]) {
        var sum: Float = 0
        for v in x { sum += v * v }
        let rms = (sum / Float(x.count)).squareRoot()
        // Only speech moves the estimate: the quiet between words would otherwise turn the room's noise up.
        if rms > 0.008 { loudness += (rms - loudness) * 0.08 }
        let gain = Swift.min(Swift.max(0.12 / Swift.max(loudness, 0.001), 0.6), 5)
        // A soft ceiling: a shout rounds off instead of clipping.
        for i in x.indices { x[i] = tanh(x[i] * gain) }
    }

    private func encode(_ chunk: [Float]) -> [Data] {
        guard let input = AVAudioPCMBuffer(pcmFormat: VoiceFormat.pcm, frameCapacity: AVAudioFrameCount(chunk.count)), let into = input.floatChannelData?[0] else { return [] }
        input.frameLength = AVAudioFrameCount(chunk.count)
        chunk.withUnsafeBufferPointer { into.update(from: $0.baseAddress!, count: chunk.count) }
        let out = AVAudioCompressedBuffer(format: VoiceFormat.opus, packetCapacity: 4, maximumPacketSize: converter.maximumOutputPacketSize)
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return input
        }
        guard error == nil, out.packetCount > 0, let d = out.packetDescriptions else { return [] }
        return (0..<Int(out.packetCount)).map { Data(bytes: out.data + Int(d[$0].mStartOffset), count: Int(d[$0].mDataByteSize)) }
    }
}

/// Turns one speaker's packets back into sound. Each speaker has their own: Opus carries state from packet to packet.
final class VoiceDecoder {
    private let converter: AVAudioConverter
    /// Voices are a little louder than they were sent, so they carry over gunfire.
    var gain: Float = 1.5

    init?() {
        guard let c = AVAudioConverter(from: VoiceFormat.opus, to: VoiceFormat.pcm) else { return nil }
        converter = c
    }

    func decode(_ packet: Data) -> AVAudioPCMBuffer? {
        guard !packet.isEmpty, packet.count <= VoiceFormat.maxPacket else { return nil }
        let input = AVAudioCompressedBuffer(format: VoiceFormat.opus, packetCapacity: 1, maximumPacketSize: packet.count)
        packet.withUnsafeBytes { raw in input.data.copyMemory(from: raw.baseAddress!, byteCount: packet.count) }
        input.byteLength = UInt32(packet.count)
        input.packetCount = 1
        input.packetDescriptions?[0] = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(packet.count))
        guard let out = AVAudioPCMBuffer(pcmFormat: VoiceFormat.pcm, frameCapacity: AVAudioFrameCount(VoiceFormat.frames * 2)) else { return nil }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return input
        }
        guard error == nil, out.frameLength > 0, let samples = out.floatChannelData?[0] else { return nil }
        for i in 0..<Int(out.frameLength) { samples[i] = tanh(samples[i] * gain) }
        return out
    }
}

/// Voice chat for one player: sends what their microphone hears while they hold the talk key, and plays everyone
/// else's as it arrives. It knows nothing of the network: `takeOutgoing` hands over packets to send and `receive`
/// takes the ones that came in.
final class VoiceChat {
    enum Mic: Equatable {
        case idle
        /// The system is asking whether Strike may use the microphone.
        case asking
        case live
        /// Refused in System Settings.
        case blocked
        case missing
    }

    private(set) var mic = Mic.idle
    /// Off, nothing is sent and nothing is played.
    var enabled = true

    private let audio: AudioSystem?
    private var capture: AVAudioEngine?
    private let encoder = VoiceEncoder()
    private let lock = NSLock()
    private var outbox: [Data] = []
    private var seq: UInt16 = 0
    private var releasedAt: Double?
    private var nextTry: Double = 0
    /// How long the microphone stays open after the key comes up, so the end of a word isn't cut off.
    static let tail = 0.25

    private final class Voice {
        let decoder: VoiceDecoder
        var node: AVAudioPlayerNode?
        var lastSeq: UInt16?
        /// Decoded but not yet handed to the speakers: a little is held back at the start of each stretch of talking,
        /// so that packets arriving unevenly still play evenly.
        var waiting: [AVAudioPCMBuffer] = []
        var waitingSince: Double = 0
        /// Handed over and not yet played.
        var queued = 0
        var lastHeard: Double = 0
        init?() {
            guard let d = VoiceDecoder() else { return nil }
            decoder = d
        }
    }
    private var voices: [UInt8: Voice] = [:]
    /// Packets and frames played, for tests.
    private(set) var statsPackets = 0
    private(set) var statsFrames = 0
    private(set) var statsDropped = 0

    /// With no `audio` nothing is played, only decoded and counted: for tests.
    init(audio: AudioSystem?) {
        self.audio = audio
    }

    // MARK: talking

    /// Called every frame with whether the talk key is down.
    func setTalking(_ on: Bool, now: Double) {
        guard enabled else {
            if capture != nil { stopMic() }
            return
        }
        if on {
            releasedAt = nil
            if capture == nil && now >= nextTry { startMic(now: now) }
        } else if capture != nil {
            if releasedAt == nil { releasedAt = now }
            if let t = releasedAt, now - t >= VoiceChat.tail { stopMic() }
        } else if mic == .blocked || mic == .missing {
            // The notice goes when they let go.
            mic = .idle
        }
    }

    private func startMic(now: Double) {
        nextTry = now + 1
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            break
        case .notDetermined:
            mic = .asking
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] ok in
                DispatchQueue.main.async {
                    self?.mic = ok ? .idle : .blocked
                    self?.nextTry = 0
                }
            }
            return
        default:
            mic = .blocked
            return
        }
        guard let encoder = encoder else {
            mic = .missing
            return
        }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            mic = .missing
            return
        }
        encoder.reset()
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(VoiceFormat.frames), format: format) { [weak self] buffer, _ in
            guard let self = self else { return }
            let packets = encoder.feed(buffer)
            guard !packets.isEmpty else { return }
            self.lock.lock()
            self.outbox.append(contentsOf: packets)
            // Nobody is taking them: don't let a second of old talk build up.
            if self.outbox.count > 50 { self.outbox.removeFirst(self.outbox.count - 50) }
            self.lock.unlock()
        }
        engine.prepare()
        do {
            try engine.start()
            capture = engine
            mic = .live
        } catch {
            input.removeTap(onBus: 0)
            mic = .missing
        }
    }

    private func stopMic() {
        capture?.inputNode.removeTap(onBus: 0)
        capture?.stop()
        capture = nil
        releasedAt = nil
        if mic == .live { mic = .idle }
    }

    /// What there is to send since last time, numbered in order.
    func takeOutgoing() -> [VoicePacket] {
        lock.lock()
        let packets = outbox
        outbox.removeAll(keepingCapacity: true)
        lock.unlock()
        return packets.map { data in
            seq &+= 1
            return VoicePacket(seq: seq, opus: data)
        }
    }

    /// For tests: speech that didn't come from a microphone.
    func speakForTest(_ samples: [Float]) {
        guard let packets = encoder?.push(samples) else { return }
        lock.lock()
        outbox.append(contentsOf: packets)
        lock.unlock()
    }

    // MARK: listening

    func receive(_ p: VoicePacket, now: Double) {
        guard enabled else { return }
        if voices[p.speaker] == nil {
            // Room for a handful of people talking at once; past that the one silent longest gives up their place.
            if voices.count >= 8, let stale = voices.min(by: { $0.value.lastHeard < $1.value.lastHeard })?.key { forget(stale) }
            voices[p.speaker] = Voice()
        }
        guard let v = voices[p.speaker] else { return }
        // A long silence, or the speaker's numbers starting again: a new stretch of talking.
        if now - v.lastHeard > 1 { v.lastSeq = nil }
        if let last = v.lastSeq {
            let ahead = Int16(truncatingIfNeeded: Int(p.seq) - Int(last))
            // Late or doubled: what came after it has already been played.
            if ahead <= 0 {
                statsDropped += 1
                return
            }
        }
        v.lastSeq = p.seq
        v.lastHeard = now
        guard let sound = v.decoder.decode(p.opus) else { return }
        statsPackets += 1
        statsFrames += Int(sound.frameLength)
        lock.lock()
        let backlog = v.queued
        lock.unlock()
        // A quarter of a second behind: skip this one and catch up.
        if backlog + v.waiting.count > 12 {
            statsDropped += 1
            return
        }
        if backlog == 0 && v.waiting.isEmpty { v.waitingSince = now }
        v.waiting.append(sound)
        if backlog > 0 || v.waiting.count >= 3 { play(v) }
    }

    /// Called every frame: starts anyone whose first packets have waited long enough for more.
    func update(now: Double) {
        for v in voices.values where !v.waiting.isEmpty && now - v.waitingSince > 0.08 { play(v) }
        for (id, v) in voices where now - v.lastHeard > 30 { forget(id, v) }
    }

    private func play(_ v: Voice) {
        defer { v.waiting.removeAll(keepingCapacity: true) }
        guard let audio = audio else { return }
        if v.node == nil { v.node = audio.makeVoiceNode(format: VoiceFormat.pcm) }
        guard let node = v.node, audio.isRunning else { return }
        for sound in v.waiting {
            lock.lock()
            v.queued += 1
            lock.unlock()
            node.scheduleBuffer(sound, completionCallbackType: .dataPlayedBack) { [weak self, weak v] _ in
                guard let self = self, let v = v else { return }
                self.lock.lock()
                v.queued = Swift.max(0, v.queued - 1)
                self.lock.unlock()
            }
        }
        if !node.isPlaying { node.play() }
    }

    private func forget(_ id: UInt8, _ known: Voice? = nil) {
        guard let v = known ?? voices[id] else { return }
        if let node = v.node {
            node.stop()
            audio?.removeVoiceNode(node)
        }
        voices[id] = nil
    }

    /// Who is talking now, by their place in the lobby's list.
    func talkers(now: Double) -> [UInt8] {
        voices.filter { now - $0.value.lastHeard < 0.35 }.keys.sorted()
    }

    /// Leaving the game: the microphone closes and nobody's voice lingers.
    func stop() {
        stopMic()
        mic = .idle
        lock.lock()
        outbox.removeAll()
        lock.unlock()
        for id in Array(voices.keys) { forget(id) }
    }
}
