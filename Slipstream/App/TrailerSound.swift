import AVFoundation
import Foundation

/// The trailer's sound: the drop-ship music for the length of the edit, faded in and out, the game's own sounds under
/// it as they were rendered with the picture, and a deep boom under each title card. Not ducked: the music carries it.
enum TrailerSound {
    static let rate: Double = 48000

    /// Writes the mix as a 48 kHz stereo WAV. `sfx` is the game's sound, at the game's own rate, from the first frame.
    static func mix(sfx: URL, cues: URL, to out: URL) -> Bool {
        let program = Trailer.program
        let start = program.start, end = program.end
        let n = Int(((end - start) * rate).rounded())
        var l = [Float](repeating: 0, count: n), r = [Float](repeating: 0, count: n)
        for (i, piece) in program.music.enumerated() {
            // Each stretch of it comes in as the one before goes, over a few hundredths of a second.
            let over = i == 0 ? 0 : 0.03
            let tail = i + 1 < program.music.count ? 0.03 : 0
            let first = Int(((piece.at - start - over) * rate).rounded()), count = Int(((piece.length + over + tail) * rate).rounded())
            guard let (pl, pr) = music(from: piece.from - over, frames: count) else { return false }
            let fi = Int(over * 2 * rate), fo = Int(tail * 2 * rate)
            for k in 0..<count where first + k >= 0 && first + k < n {
                var g: Float = 1
                if k < fi { g *= sin(Float(k) / Float(fi) * .pi / 2) }
                if count - k <= fo { g *= sin(Float(count - k) / Float(fo) * .pi / 2) }
                l[first + k] += pl[k] * g
                r[first + k] += pr[k] * g
            }
        }
        // In from nothing, out to nothing.
        let fadeIn = Int(TrailerEdit.musicFadeIn * rate), fadeOut = Int(0.35 * rate)
        for i in 0..<Swift.min(fadeIn, n) {
            let x = Float(i) / Float(fadeIn)
            let g = x * x * (3 - 2 * x)
            l[i] *= g
            r[i] *= g
        }
        for i in 0..<Swift.min(fadeOut, n) {
            let g = Float(i) / Float(fadeOut)
            l[n - 1 - i] *= g
            r[n - 1 - i] *= g
        }
        for i in 0..<n {
            l[i] *= program.musicLevel
            r[i] *= program.musicLevel
        }
        // The game's sounds.
        if let (gl, gr, gRate) = read(sfx) {
            let step = gRate / rate
            for i in 0..<n {
                let x = Double(i) * step
                let j = Int(x)
                guard j + 1 < gl.count else { break }
                let f = Float(x - Double(j))
                let sl = (gl[j] + (gl[j + 1] - gl[j]) * f) * program.sfxLevel, sr = (gr[j] + (gr[j + 1] - gr[j]) * f) * program.sfxLevel
                l[i] += program.driven ? tanh(sl) : sl
                r[i] += program.driven ? tanh(sr) : sr
            }
        } else {
            print("trailer: no game sound at \(sfx.path): music alone")
        }
        // A boom on each title card and the end.
        for (t, level) in program.booms {
            let at = Int(((t - start) * rate).rounded())
            boom(into: &l, &r, at: at, level: level)
        }
        for (k, b) in program.rumbles.enumerated() {
            rumble(into: &l, &r, at: Int(((b.at - start) * rate).rounded()), length: b.length, level: b.level, seed: 77 + UInt32(k) * 991)
        }
        // What the game has no sound for: a mech's feet, rockets leaving, thrusters, hits.
        if let text = try? String(contentsOf: cues, encoding: .utf8) {
            var seed: UInt32 = 0x2545F491
            for line in text.split(separator: "\n") {
                let f = line.split(separator: " ")
                guard f.count == 3, let t = Double(f[0]), let k = Float(f[2]) else { continue }
                let at = Int((t * rate).rounded())
                seed = seed &* 1664525 &+ 1013904223
                switch f[1] {
                case "thud": thud(into: &l, &r, at: at, level: k * TrailerEdit.cueLevel, seed: seed)
                case "whoosh": whoosh(into: &l, &r, at: at, level: k * TrailerEdit.cueLevel, seed: seed)
                default: break
                }
            }
        }
        limit(&l, &r)
        AudioSystemWAV.write(left: l, right: r, rate: rate, to: out)
        return true
    }

    /// `frames` of the music from `from` seconds into it, at 48 kHz.
    private static func music(from: Double, frames n: Int) -> ([Float], [Float])? {
        let url = AssetPath.root.appendingPathComponent("audio/dropship_music.m4a")
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let fmt = file.processingFormat
        let fileRate = fmt.sampleRate
        let first = AVAudioFramePosition(from * fileRate)
        let count = AVAudioFrameCount(Double(n) * fileRate / rate) + 2
        file.framePosition = Swift.min(first, file.length)
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: count) else { return nil }
        try? file.read(into: buf, frameCount: count)
        let got = Int(buf.frameLength)
        guard let data = buf.floatChannelData else { return nil }
        let ch = Int(fmt.channelCount)
        var l = [Float](repeating: 0, count: n), r = [Float](repeating: 0, count: n)
        let step = fileRate / rate
        for i in 0..<n {
            let x = Double(i) * step
            let j = Int(x)
            guard j + 1 < got else { break }
            let f = Float(x - Double(j))
            l[i] = data[0][j] + (data[0][j + 1] - data[0][j]) * f
            let c = ch > 1 ? 1 : 0
            r[i] = data[c][j] + (data[c][j + 1] - data[c][j]) * f
        }
        return (l, r)
    }

    private static func read(_ url: URL) -> ([Float], [Float], Double)? {
        guard let file = try? AVAudioFile(forReading: url),
              let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return nil }
        try? file.read(into: buf)
        guard let d = buf.floatChannelData else { return nil }
        let n = Int(buf.frameLength)
        let c = file.processingFormat.channelCount > 1 ? 1 : 0
        return (Array(UnsafeBufferPointer(start: d[0], count: n)), Array(UnsafeBufferPointer(start: d[c], count: n)), file.processingFormat.sampleRate)
    }

    /// A trailer hit: a sub drop, a thump of low noise and a crack on top, with a short tail.
    private static func boom(into l: inout [Float], _ r: inout [Float], at: Int, level: Float) {
        let len = Int(2.2 * rate)
        var phase: Double = 0
        var lp: Float = 0, lp2: Float = 0
        var seed: UInt32 = 0x9E3779B9
        func noise() -> Float {
            seed ^= seed << 13
            seed ^= seed >> 17
            seed ^= seed << 5
            return Float(seed) / Float(UInt32.max) * 2 - 1
        }
        for i in 0..<len {
            let j = at + i
            guard j >= 0, j < l.count else { continue }
            let t = Double(i) / rate
            let f = 32 + 70 * exp(-t / 0.18)
            phase += 2 * .pi * f / rate
            let attack = Float(Swift.min(1, t / 0.004))
            let sub = Float(sin(phase)) * Float(exp(-t / 0.7)) * attack
            let nz = noise()
            lp += (nz - lp) * 0.04
            lp2 += (lp - lp2) * 0.04
            let thump = lp2 * 9 * Float(exp(-t / 0.16)) * attack
            let crack = (nz - lp) * 0.35 * Float(exp(-t / 0.018))
            let v = (sub * 0.9 + thump + crack) * level
            l[j] += v
            r[j] += v
        }
    }

    /// A building coming down: a deep roar that swells as it goes, floors landing on one another in it, and the rubble's
    /// clatter over it, dying away at the end.
    private static func rumble(into l: inout [Float], _ r: inout [Float], at: Int, length: Double, level: Float, seed: UInt32) {
        var s = seed | 1
        func noise() -> Float {
            s ^= s << 13; s ^= s >> 17; s ^= s << 5
            return Float(s) / Float(UInt32.max) * 2 - 1
        }
        // A one-pole low-pass at `hz`.
        func k(_ hz: Double) -> Float { Float(1 - exp(-2 * .pi * hz / rate)) }
        let deep = k(70), mid = k(420), low = k(150), bright = k(2600), body = k(700)
        // Two of everything, one for each ear.
        var a = [Float](repeating: 0, count: 2), b = a, c = a, d = a, e = a, f = a
        var knock = a, grit: [Float] = [0, 0], phase = 0.0, thump: Float = 0, nextFloor = 0.12
        let tail = 1.6
        for i in 0..<Int((length + tail) * rate) {
            let j = at + i
            guard j >= 0, j < l.count else { continue }
            let t = Double(i) / rate
            let x = Float(t / length)
            var env = Swift.min(1, Float(t / 0.35)) * (0.55 + 0.45 * Swift.min(1, x * 1.4))
            if t > length { env *= pow(Float(1 - (t - length) / tail), 2) }
            // A floor lands: a thump, faster and faster.
            if t > nextFloor, t < length {
                thump = 1
                phase = 0
                nextFloor = t + Double(0.34 - 0.2 * Swift.min(1, x)) * Double(0.75 + 0.5 * abs(noise()))
            }
            thump *= 1 - Float(1 / (0.11 * rate))
            phase += 2 * .pi * Double(34 + 46 * thump) / rate
            let floor = Float(sin(phase)) * thump * 0.55
            for q in 0..<2 {
                let n = noise()
                a[q] += (n - a[q]) * deep
                b[q] += (a[q] - b[q]) * low
                c[q] += (n - c[q]) * mid
                d[q] += (c[q] - d[q]) * low
                // Rubble: short knocks, at random, rounded off.
                if abs(noise()) > 0.9994 { knock[q] = 0.4 + 0.6 * abs(noise()) }
                knock[q] *= 1 - Float(1 / (0.012 * rate))
                let m = noise()
                e[q] += (m - e[q]) * bright
                f[q] += (e[q] - f[q]) * body
                grit[q] = (e[q] - f[q]) * knock[q]
                let v = (b[q] * 13 + (c[q] - d[q]) * 0.9 + grit[q] * 0.9 + floor) * env * level
                if q == 0 { l[j] += v } else { r[j] += v }
            }
        }
    }

    /// A heavy foot or a hit: a short low thump.
    private static func thud(into l: inout [Float], _ r: inout [Float], at: Int, level: Float, seed: UInt32) {
        var s = seed | 1
        var lp: Float = 0, lp2: Float = 0
        var phase: Double = 0
        for i in 0..<Int(0.6 * rate) {
            let j = at + i
            guard j >= 0, j < l.count else { continue }
            let t = Double(i) / rate
            s ^= s << 13; s ^= s >> 17; s ^= s << 5
            let nz = Float(s) / Float(UInt32.max) * 2 - 1
            lp += (nz - lp) * 0.03
            lp2 += (lp - lp2) * 0.03
            phase += 2 * .pi * (38 + 40 * exp(-t / 0.05)) / rate
            let attack = Float(Swift.min(1, t / 0.002))
            let v = (Float(sin(phase)) * Float(exp(-t / 0.16)) * 0.8 + lp2 * 10 * Float(exp(-t / 0.06))) * attack * level
            l[j] += v
            r[j] += v
        }
    }

    /// Something going past fast: a rush of noise that rises and falls, brighter at its height.
    private static func whoosh(into l: inout [Float], _ r: inout [Float], at: Int, level: Float, seed: UInt32) {
        var s = seed | 1
        var lp: Float = 0
        let len = Int(0.55 * rate)
        for i in 0..<len {
            let j = at + i
            guard j >= 0, j < l.count else { continue }
            let x = Float(i) / Float(len)
            s ^= s << 13; s ^= s >> 17; s ^= s << 5
            let nz = Float(s) / Float(UInt32.max) * 2 - 1
            let env = x < 0.12 ? x / 0.12 : pow(1 - (x - 0.12) / 0.88, 2.2)
            let cut = 0.02 + 0.12 * env
            lp += (nz - lp) * cut
            let v = lp * env * level * 3
            l[j] += v * (1 - 0.3 * x)
            r[j] += v * (0.7 + 0.3 * x)
        }
    }

    /// Keeps the sum under full scale: a fast peak limiter with a few milliseconds' look ahead, letting go slowly.
    private static func limit(_ l: inout [Float], _ r: inout [Float]) {
        let ceiling: Float = 0.94
        let ahead = Int(0.004 * rate)
        let n = l.count
        var need = [Float](repeating: 1, count: n)
        for i in 0..<n {
            let p = Swift.max(abs(l[i]), abs(r[i]))
            if p > ceiling { need[i] = ceiling / p }
        }
        // The lowest gain needed in the next few milliseconds, then eased back up.
        var g: Float = 1
        let release = Float(exp(-1 / (0.12 * rate)))
        var out = [Float](repeating: 1, count: n)
        for i in stride(from: n - 1, through: 0, by: -1) {
            // Minimum over [i, i + ahead]: computed simply, the window is short.
            var m = need[i]
            let hi = Swift.min(n - 1, i + ahead)
            if hi > i { for k in (i + 1)...hi where need[k] < m { m = need[k] } }
            out[i] = m
        }
        for i in 0..<n {
            let want = out[i]
            g = want < g ? want : want + (g - want) * release
            l[i] *= g
            r[i] *= g
        }
    }
}

/// A WAV at any rate (the game's own `AudioSystem.writeWAV` is at its rate).
enum AudioSystemWAV {
    static func write(left: [Float], right: [Float], rate: Double, float: Bool = false, to url: URL) {
        guard let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2),
              let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(left.count)) else { return }
        b.frameLength = AVAudioFrameCount(left.count)
        for i in 0..<left.count {
            b.floatChannelData![0][i] = left[i]
            b.floatChannelData![1][i] = right[i]
        }
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
                                       AVLinearPCMBitDepthKey: float ? 32 : 24, AVLinearPCMIsFloatKey: float]
        try? FileManager.default.removeItem(at: url)
        if let file = try? AVAudioFile(forWriting: url, settings: settings) { try? file.write(from: b) }
    }
}
