import AVFoundation
import Foundation
import simd

/// `--zombie-sound <dir> [--seconds n] [--map id]`: a zombie night's sound, rendered offline where the player is, as the
/// game would play it (`AudioSystem(offline:)`): the player played by a bot, the squad's bots and the dead about them.
/// Writes `<dir>/zombies.wav`, and prints how loud each second is and which of the game's sounds came, by kind. With
/// `--map`, another map's match instead, to compare. `--samples` and `--levels`: see below.
enum ZombieSound {
    static func run(directory: String) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        // `--samples`: each of zombie mode's sounds by itself, `<dir>/samples/<name>.wav`, to hear (and see) one at a time.
        if CommandLine.arguments.contains("--samples") {
            let audio = AudioSystem(offline: true)
            let z = audio.zombieKit
            let dir = "\(directory)/samples"
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            func save(_ name: String, _ b: AVAudioPCMBuffer?) {
                guard let b else { return }
                let s = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
                AudioSystem.writeWAV(left: s, right: s, to: URL(fileURLWithPath: "\(dir)/\(name).wav"))
            }
            for kind in ZombieKind.allCases {
                for cry in [ZombieCry.groan, .snarl, .shriek, .death] {
                    for (k, b) in z.cries[kind.rawValue][cry.rawValue].enumerated() { save("\(kind.name.lowercased())_\(cry)_\(k)", b) }
                }
                for (k, b) in z.steps[kind.rawValue].enumerated() { save("step_\(kind.name.lowercased())_\(k)", b) }
            }
            for (k, b) in z.drags.enumerated() { save("drag_\(k)", b) }
            for (k, b) in z.claws.enumerated() { save("claw_\(k)", b) }
            for (k, b) in z.owls.enumerated() { save("owl_\(k)", b) }
            save("wave_horn", z.waveStart)
            save("wave_done", z.waveDone)
            save("night", z.bed)
            save("fire", z.fire)
            save("drone", z.drone)
            print("wrote \(dir)")
            return
        }
        // `--levels`: how loud each of zombie mode's sounds is beside the game's own, one at a time at set distances in
        // front of the listener: the loudest 50 ms and the peak, in dB below full scale.
        if CommandLine.arguments.contains("--levels") {
            levels()
            return
        }
        let id = RoyaleSim.arg("--map").flatMap(MapID.init(rawValue:)) ?? .timberfallNight
        let seconds = RoyaleSim.arg("--seconds").flatMap(Float.init) ?? 150
        let game = Game(map: GameMap(id: id))
        game.playerAutopilot = true
        let audio = AudioSystem(offline: true)
        var kinds: [String: Int] = [:]
        game.onSound = { s in
            let name = String(describing: s).prefix { $0 != "(" }
            kinds[String(name), default: 0] += 1
            audio.handle(s)
        }
        if game.map.royale != nil {
            game.setupRoyale(player: CharacterRoster.fallback, size: 8, players: game.zombieMode ? 8 : 24, seed: 5, skill: 0.7)
        } else {
            game.setupTeams(player: CharacterRoster.fallback, name: "You")
            game.startMatch()
        }
        let dt: Float = 1 / 60
        var left: [Float] = [], right: [Float] = []
        var t: Float = 0
        var second: [Float] = []
        while t < seconds {
            game.update(dt: dt, playerCmd: nil)
            if let p = game.player {
                audio.deafness = p.alive ? saturate(p.deaf / 2.5) : 0
                audio.setListener(position: p.eye, forward: p.forward, dt: dt)
            }
            audio.setZombieNight(on: game.zombieMode, fire: game.zombieMode ? game.zombieFirePosition : nil,
                                 wave: game.royale?.zombies?.phase == .wave, dt: dt)
            let s = audio.renderStereo(seconds: Double(dt))
            left += s.left
            right += s.right
            second += s.left
            t += dt
            if second.count >= Int(AudioSystem.sampleRate) {
                let rms = sqrt(second.reduce(0) { $0 + $1 * $1 } / Float(second.count))
                let peak = second.map(abs).max() ?? 0
                var line = String(format: "%4.0f s  rms %.4f  peak %.3f", t, rms, peak)
                if let z = game.royale?.zombies { line += "  wave \(z.wave) \(z.phase) left \(z.left)" }
                print(line)
                second.removeAll(keepingCapacity: true)
            }
        }
        AudioSystem.writeWAV(left: left, right: right, to: URL(fileURLWithPath: "\(directory)/zombies.wav"))
        print("sounds by kind:")
        for (k, n) in kinds.sorted(by: { $0.value > $1.value }) { print("  \(k): \(n)") }
        print("wrote \(directory)/zombies.wav")
    }

    private static func levels() {
        let audio = AudioSystem(offline: true)
        let ear = float3(0, 1.6, 0)
        let dt: Float = 1 / 60
        func db(_ x: Float) -> String { String(format: "%6.1f", 20 * log10(Swift.max(x, 1e-6))) }
        func run(_ seconds: Float, night: Bool = false, wave: Bool = false) -> [Float] {
            var out: [Float] = []
            var t: Float = 0
            while t < seconds {
                audio.setListener(position: ear, forward: float3(0, 0, -1), dt: dt)
                audio.setZombieNight(on: night, fire: night ? float3(6, 0.5, -25) : nil, wave: wave, dt: dt)
                let s = audio.renderStereo(seconds: Double(dt))
                for i in 0..<s.left.count { out.append(Swift.max(abs(s.left[i]), abs(s.right[i]))) }
                t += dt
            }
            return out
        }
        func loudest(_ x: [Float]) -> Float {
            let w = Int(AudioSystem.sampleRate * 0.05)
            var best: Float = 0, sum: Float = 0
            for i in 0..<x.count {
                sum += x[i] * x[i]
                if i >= w { sum -= x[i - w] * x[i - w] }
                best = Swift.max(best, sum)
            }
            return sqrt(Swift.max(best, 0) / Float(w))
        }
        _ = run(1)
        print("sound                                 loudest-50ms  peak (dBFS)")
        func check(_ name: String, _ e: GameSound) {
            audio.handle(e)
            let x = run(2.5)
            print(name.padding(toLength: 38, withPad: " ", startingAt: 0) + "  " + db(loudest(x)) + "      " + db(x.max() ?? 0))
            _ = run(0.5)
        }
        func at(_ d: Float) -> float3 { float3(d * 0.5, 0, -d * 0.866) }
        check("own rifle shot", .shot(.rifle, ear, own: true))
        check("rifle shot, 20 m", .shot(.rifle, at(20), own: false))
        check("rifle shot, 60 m", .shot(.rifle, at(60), own: false))
        check("someone's step, 6 m", .step(at(6), own: false))
        check("own step", .step(ear, own: true))
        check("hit thud, 10 m", .hit(at(10)))
        for kind in ZombieKind.allCases {
            for d: Float in [6, 15, 35] {
                check("\(kind.name) groan, \(Int(d)) m", .zombie(.groan, at(d), kind: kind.rawValue, take: 1))
            }
        }
        check("Rotter snarl, 2 m", .zombie(.snarl, at(2), kind: 0, take: 2))
        check("Brute snarl, 3 m", .zombie(.snarl, at(3), kind: 2, take: 2))
        check("Runner shriek, 25 m", .zombie(.shriek, at(25), kind: 1, take: 0))
        check("Rotter death, 12 m", .zombie(.death, at(12), kind: 0, take: 0))
        for kind in ZombieKind.allCases { check("\(kind.name) step, 5 m", .zombieStep(at(5), kind: kind.rawValue, drag: false)) }
        check("Rotter drag, 5 m", .zombieStep(at(5), kind: 0, drag: true))
        check("claws on the player", .zombieClaw(ear, own: true))
        check("claws on someone, 8 m", .zombieClaw(at(8), own: false))
        check("wave coming", .zombieWave(start: true))
        check("wave put down", .zombieWave(start: false))
        _ = run(4, night: true)
        let bed = run(3, night: true)
        print("night bed (wind, crickets, fire 25 m)  rms " + db(sqrt(bed.reduce(0) { $0 + $1 * $1 } / Float(bed.count))) + "  peak " + db(bed.max() ?? 0))
        _ = run(4, night: true, wave: true)
        let drone = run(3, night: true, wave: true)
        print("night bed + wave drone                 rms " + db(sqrt(drone.reduce(0) { $0 + $1 * $1 } / Float(drone.count))) + "  peak " + db(drone.max() ?? 0))
    }
}
