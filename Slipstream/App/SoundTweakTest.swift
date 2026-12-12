import AVFoundation
import Foundation

/// `--sound-tweak-test`: `Assets/audio/tweaks.json` (`SoundTweaks`) does what it says. Nothing reaches the speakers.
///
/// - The arithmetic: half the volume is half the level; an octave up is half as long; a loop stays a loop.
/// - The game's own file reads, names only sounds the game has, and turns the rain down to 40%.
/// - Applied to every sound the game holds: each sound it names is as much quieter (or higher) as it says, in every take
///   and band, and every sound it doesn't name is just as it was.
enum SoundTweakTest {
    static func run() -> Bool {
        var ok = true
        func check(_ pass: Bool, _ what: String) {
            print("\(pass ? "PASS" : "FAIL") \(what)")
            if !pass { ok = false }
        }
        func rms(_ b: AVAudioPCMBuffer) -> Double {
            var s = 0.0
            for c in 0..<Int(b.format.channelCount) {
                for i in 0..<Int(b.frameLength) { let x = Double(b.floatChannelData![c][i]); s += x * x }
            }
            return sqrt(s / Double(Swift.max(1, Int(b.frameLength) * Int(b.format.channelCount))))
        }
        func near(_ a: Double, _ b: Double, _ tol: Double) -> Bool { abs(a - b) <= tol * Swift.max(abs(b), 1e-9) }

        // The arithmetic, on a tone.
        let f = AVAudioFormat(standardFormatWithSampleRate: AudioSystem.sampleRate, channels: 1)!
        let tone = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 44100)!
        tone.frameLength = 44100
        for i in 0..<44100 { tone.floatChannelData![0][i] = Float(sin(2 * Double.pi * 441 * Double(i) / 44100)) * 0.5 }
        let half = SoundTweaks.apply(SoundTweak(volume: 0.5, semitones: 0), to: tone, loop: false)
        check(near(rms(half), rms(tone) * 0.5, 1e-4) && half.frameLength == tone.frameLength, "half the volume is half the level, as long")
        let up = SoundTweaks.apply(SoundTweak(volume: 1, semitones: 12), to: tone, loop: false)
        check(up.frameLength == 22050, "an octave up is half as long (\(up.frameLength) samples)")
        let down = SoundTweaks.apply(SoundTweak(volume: 1, semitones: -12), to: tone, loop: true)
        let n = Int(down.frameLength), d = down.floatChannelData![0]
        check(n == 88200 && abs(d[n - 1] - d[0]) < 0.02, "an octave down of a loop is twice as long and its end meets its start")
        check(SoundTweaks.apply(SoundTweak(), to: tone, loop: false) === tone, "no tweak leaves the sound itself")
        check(SoundTweaks.parse(Data(#"{"_note": "x", "a": {"volume": 0.25}, "b": {"volume": 1, "semitones": 0}, "c": {"semitones": -3}}"#.utf8))
              == ["a": SoundTweak(volume: 0.25, semitones: 0), "c": SoundTweak(volume: 1, semitones: -3)], "the file is read, notes and no-ops left out")

        // The game's own file.
        let file = SoundTweaks.load()
        print("tweaks.json: \(file.count) sounds")
        check(file["wx.rain"]?.volume == 0.4, "the rain is at 40%")

        // Every sound the game holds, before and after.
        SoundTweaks.enabled = false
        let audio = AudioSystem(offline: true)
        SoundTweaks.enabled = true
        let before = audio.catalogue()
        let groups = Set(before.map(\.group))
        let unknown = file.keys.filter { !groups.contains($0) }.sorted()
        check(unknown.isEmpty, "every sound tweaks.json names is one the game has\(unknown.isEmpty ? "" : ": not \(unknown)")")
        // The file's own, and a pitch on top of one of them, to see that goes through too.
        var tweaks = file
        tweaks["kill"] = SoundTweak(volume: 0.7, semitones: 5)
        let levels = before.map { rms($0.buffer) }, lengths = before.map { $0.buffer.frameLength }
        audio.applyTweaks(tweaks)
        let after = audio.catalogue()
        check(after.map(\.name) == before.map(\.name), "the same \(before.count) sounds after as before")
        var wrongLevel: [String] = [], wrongLength: [String] = [], touched: [String] = []
        for (i, s) in after.enumerated() where i < before.count {
            let t = tweaks[s.group] ?? SoundTweak()
            let rate = pow(2, Double(t.semitones) / 12)
            // A take that's silent through and through stays so.
            if levels[i] > 1e-6, !near(rms(s.buffer), levels[i] * Double(t.volume), t.semitones == 0 ? 1e-3 : 0.08) { wrongLevel.append(s.name) }
            let want = t.semitones == 0 ? Double(lengths[i]) : Double(lengths[i]) / rate
            if abs(Double(s.buffer.frameLength) - want) > 1.5 { wrongLength.append(s.name) }
            if t.isNone && s.buffer !== before[i].buffer && levels[i] != rms(s.buffer) { touched.append(s.name) }
        }
        check(wrongLevel.isEmpty, "every take of every tweaked sound is at its volume\(wrongLevel.isEmpty ? "" : ": not \(wrongLevel.prefix(8))")")
        check(wrongLength.isEmpty, "every take of every pitched sound is as long as its pitch makes it\(wrongLength.isEmpty ? "" : ": not \(wrongLength.prefix(8))")")
        check(touched.isEmpty, "the sounds not named are as they were\(touched.isEmpty ? "" : ": not \(touched.prefix(8))")")
        let rain = before.indices.filter { before[$0].group == "wx.rain" }
        check(!rain.isEmpty && rain.allSatisfy { near(rms(after[$0].buffer), levels[$0] * 0.4, 1e-3) }, "the rain the game plays is 40% as loud")
        print(ok ? "ALL PASS" : "SOME FAILED")
        return ok
    }
}
