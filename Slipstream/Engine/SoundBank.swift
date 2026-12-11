import AVFoundation
import Accelerate
import Foundation

/// The sound effects made ahead of time (`Tools/sfx/make.py`): `Assets/audio/sfx/<name>.<take>.caf`, several takes of each.
/// `AudioSystem` plays them in place of the sounds of those names it makes itself (`installRecordings`); one that isn't
/// there, it makes. Decoded once, all at once, however many `AudioSystem`s there are.
enum SoundFiles {
    /// Every take of every sound, by name, in order; placed in both ears (two channels) or to be placed in the world (one).
    static let all: [String: [AVAudioPCMBuffer]] = load()

    private static func load() -> [String: [AVAudioPCMBuffer]] {
        let folder = AssetPath.root.appendingPathComponent("audio/sfx")
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(".caf") }.sorted()
        // How much louder or quieter than its file each sound is played: `Tools/sfx/levels.py`, which fits them to the game.
        let levels = (try? Data(contentsOf: folder.appendingPathComponent("levels.json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Double] } ?? [:]
        // `boom.2.caf`: the sound, and which take of it.
        let named = files.compactMap { f -> (name: String, take: Int, file: String)? in
            let stem = f.dropLast(4)
            guard let dot = stem.lastIndex(of: "."), let take = Int(stem[stem.index(after: dot)...]) else { return nil }
            return (String(stem[..<dot]), take, f)
        }.sorted { ($0.name, $0.take) < ($1.name, $1.take) }
        var decoded = [AVAudioPCMBuffer?](repeating: nil, count: named.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: named.count) { i in
            let gain = Float(pow(10, (levels[named[i].name] ?? 0) / 20))
            guard let b = read(folder.appendingPathComponent(named[i].file), gain: gain) else { return }
            lock.lock()
            decoded[i] = b
            lock.unlock()
        }
        var out: [String: [AVAudioPCMBuffer]] = [:]
        for (i, n) in named.enumerated() {
            if let b = decoded[i] { out[n.name, default: []].append(b) }
        }
        return out
    }

    private static func read(_ url: URL, gain: Float) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate == AudioSystem.sampleRate,
              file.processingFormat.channelCount <= 2, file.length > 0,
              let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: b)) != nil, b.frameLength > 0 else { return nil }
        for c in 0..<Int(b.format.channelCount) {
            var g = gain
            vDSP_vsmul(b.floatChannelData![c], 1, &g, b.floatChannelData![c], 1, vDSP_Length(b.frameLength))
        }
        return b
    }
}

/// The game's sounds by name, each in one take or several: asking for one gives a take, never the same twice running.
final class SoundTakes {
    private(set) var takes: [String: [AVAudioPCMBuffer]] = [:]
    private var last: [String: Int] = [:]

    subscript(name: String) -> AVAudioPCMBuffer? {
        get {
            guard let t = takes[name], !t.isEmpty else { return nil }
            return t[fresh(name, of: t.count)]
        }
        set { takes[name] = newValue.map { [$0] } }
    }

    func set(_ name: String, _ t: [AVAudioPCMBuffer]) { takes[name] = t }

    /// Which of `count` takes of a sound to play: at random, but not the one before.
    func fresh(_ name: String, of count: Int) -> Int {
        guard count > 1 else { return 0 }
        var k = Int.random(in: 0..<count)
        if k == last[name] { k = (k + 1 + Int.random(in: 0..<(count - 1))) % count }
        last[name] = k
        return k
    }
}

extension AVAudioPCMBuffer {
    /// The same sound in one channel.
    func inOneChannel(_ format: AVAudioFormat) -> AVAudioPCMBuffer {
        guard self.format.channelCount == 2, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameLength) else { return self }
        b.frameLength = frameLength
        let l = floatChannelData![0], r = floatChannelData![1], d = b.floatChannelData![0]
        for i in 0..<Int(frameLength) { d[i] = (l[i] + r[i]) * 0.5 }
        return b
    }

    /// The same sound in two channels, alike.
    func inBothEars(_ format: AVAudioFormat) -> AVAudioPCMBuffer {
        guard self.format.channelCount == 1, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameLength) else { return self }
        b.frameLength = frameLength
        for c in 0..<2 { b.floatChannelData![c].update(from: floatChannelData![0], count: Int(frameLength)) }
        return b
    }
}
