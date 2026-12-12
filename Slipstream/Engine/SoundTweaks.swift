import AVFoundation
import Accelerate
import Foundation

/// How much louder or quieter, and how much higher or lower, a sound is played than it is made: `Assets/audio/tweaks.json`,
/// written by the sound editor (`Tools/sound_editor`), one entry per sound as the editor and `--sound-export` name them
/// (`AudioSystem.Catalogued.group`): `{"wx.rain": {"volume": 0.4, "semitones": 0}, ...}`. Keys starting with `_` are notes.
/// Applied once, to every take and distance band of the sound, as the sounds are made (`AudioSystem.applyTweaks`).
struct SoundTweak: Equatable {
    /// Times the sound's own loudness (1 as made).
    var volume: Float = 1
    /// Higher (+) or lower (-), in semitones; played faster or slower to get there, like a tape, so it gets shorter or longer.
    var semitones: Float = 0

    var isNone: Bool { volume == 1 && semitones == 0 }
}

enum SoundTweaks {
    /// Off for `--sound-export`, which writes the sounds as made so the editor can apply its own.
    static var enabled = true

    static func load(from root: URL = AssetPath.root) -> [String: SoundTweak] {
        guard let data = try? Data(contentsOf: root.appendingPathComponent("audio/tweaks.json")) else { return [:] }
        return parse(data)
    }

    static func parse(_ data: Data) -> [String: SoundTweak] {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        var out: [String: SoundTweak] = [:]
        for (name, value) in json where !name.hasPrefix("_") {
            guard let d = value as? [String: Any] else { continue }
            var t = SoundTweak()
            if let v = (d["volume"] as? NSNumber)?.floatValue { t.volume = Swift.max(0, Swift.min(v, 8)) }
            if let s = (d["semitones"] as? NSNumber)?.floatValue { t.semitones = Swift.max(-24, Swift.min(s, 24)) }
            if !t.isNone { out[name] = t }
        }
        return out
    }

    /// The sound as `t` has it: a new buffer, or `b` itself when there is nothing to do. A loop stays a loop: its end is
    /// read round into its start, so it still meets itself.
    static func apply(_ t: SoundTweak, to b: AVAudioPCMBuffer, loop: Bool) -> AVAudioPCMBuffer {
        guard !t.isNone, b.frameLength > 1 else { return b }
        let rate = Double(pow(2, t.semitones / 12))
        let n = Int(b.frameLength)
        let m = t.semitones == 0 ? n : Swift.max(1, loop ? Int((Double(n) / rate).rounded()) : Int((Double(n) / rate).rounded(.up)))
        guard let out = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: AVAudioFrameCount(m)) else { return b }
        out.frameLength = AVAudioFrameCount(m)
        // A loop is read at exactly as many steps as fit it, so the last sample leads into the first.
        let step = loop ? Double(n) / Double(m) : rate
        for c in 0..<Int(b.format.channelCount) {
            let src = b.floatChannelData![c], dst = out.floatChannelData![c]
            if m == n {
                dst.update(from: src, count: n)
            } else {
                for i in 0..<m {
                    let p = Double(i) * step
                    let k = Int(p), f = Float(p - Double(k))
                    let a = src[loop ? k % n : Swift.min(k, n - 1)]
                    let z = src[loop ? (k + 1) % n : Swift.min(k + 1, n - 1)]
                    dst[i] = a + (z - a) * f
                }
            }
            var g = t.volume
            if g != 1 { vDSP_vsmul(dst, 1, &g, dst, 1, vDSP_Length(m)) }
        }
        return out
    }
}
