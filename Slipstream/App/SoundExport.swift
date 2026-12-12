import AVFoundation
import Foundation

/// `--sound-export <dir>`: every sound in the game as made, before `Assets/audio/tweaks.json`, for the sound editor
/// (`Tools/sound_editor`) to play with its own volume and pitch on top. Nothing reaches the speakers.
///
/// - `<dir>/sounds/<name>.wav`: each take and distance band (32-bit float, as the game holds it).
/// - `<dir>/manifest.json`: the sounds by what the editor and `tweaks.json` call them (`group`), each with its category,
///   whether it loops, its files, and the volume and pitch `tweaks.json` gives it now.
///
/// Set `SLIPSTREAM_ASSETS` to a checkout's `Assets` to export its sound files rather than the build's.
enum SoundExport {
    static func run(directory: String) {
        SoundTweaks.enabled = false
        let sounds = "\(directory)/sounds"
        try? FileManager.default.removeItem(atPath: sounds)
        try? FileManager.default.createDirectory(atPath: sounds, withIntermediateDirectories: true)
        let audio = AudioSystem(offline: true)
        let tweaks = SoundTweaks.load()
        var groups: [String: [String: Any]] = [:]
        var order: [String] = []
        for s in audio.catalogue() {
            write(s.buffer, to: "\(sounds)/\(s.name).wav")
            if groups[s.group] == nil {
                order.append(s.group)
                let t = tweaks[s.group] ?? SoundTweak()
                groups[s.group] = ["group": s.group, "family": s.family.replacingOccurrences(of: " far off", with: ""), "loop": s.loop,
                                   "channels": Int(s.buffer.format.channelCount), "volume": Double(t.volume), "semitones": Double(t.semitones),
                                   "takes": [[String: Any]]()]
            }
            var takes = groups[s.group]!["takes"] as! [[String: Any]]
            takes.append(["name": s.name, "file": "sounds/\(s.name).wav", "far": s.family.hasSuffix("far off"),
                          "seconds": Double(s.buffer.frameLength) / s.buffer.format.sampleRate])
            groups[s.group]!["takes"] = takes
        }
        let list = order.sorted().map { groups[$0]! }
        if let data = try? JSONSerialization.data(withJSONObject: ["sounds": list], options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: "\(directory)/manifest.json"))
        }
        print("\(list.count) sounds (\(list.reduce(0) { $0 + ($1["takes"] as! [Any]).count }) takes) in \(sounds)")
    }

    private static func write(_ b: AVAudioPCMBuffer, to path: String) {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: b.format.sampleRate,
                                       AVNumberOfChannelsKey: b.format.channelCount, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true]
        if let file = try? AVAudioFile(forWriting: URL(fileURLWithPath: path), settings: settings) { try? file.write(from: b) }
    }
}
