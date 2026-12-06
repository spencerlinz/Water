import Foundation
import simd

/// What one of the dead cries out (`GameSound.zombie`): its groan as it comes, now and then; a snarl as it swipes; a
/// shriek as a runner is sent in; and its last breath as it goes down. Each kind's own (`ZombieAudio.swift`): rotters
/// moan, runners rasp and shriek, brutes bellow, lurkers hiss and click.
enum ZombieCry: Int {
    case groan, snarl, shriek, death
}

/// The dead's sounds, made each frame on the host and on a client alike from what both know of them (who of them is
/// up, where, and swinging; `ZombieNet`'s wave), so everyone hears the same without anything more sent. Their timing
/// comes from a hash of who they are and how often they have cried out, never from the simulation's random numbers,
/// which would change the match. Only those near enough to hear are voiced: groans within `cryRange`, footfalls of the
/// nearest `stepVoices` within `stepRange`.
extension Game {
    static let zombieCryRange: Float = 60
    static let zombieStepRange: Float = 26
    static let zombieStepVoices = 6

    func zombieNoise(_ z: ZombieState, dt: Float) {
        guard dt > 0 else { return }
        // A wave coming, and put down.
        if let was = z.heardPhase, was != z.phase {
            if z.phase == .wave { onSound?(.zombieWave(start: true)) } else if was == .wave && z.phase == .breather { onSound?(.zombieWave(start: false)) }
        }
        z.heardPhase = z.phase
        let ear = player?.pos ?? z.camp
        var near: [(d: Float, s: Soldier)] = []
        for s in soldiers where s.zombie != nil {
            guard let kind = s.zombie?.kind else { continue }
            var m = s.zombieMind
            let d = length(s.pos - ear)
            let up = s.alive && s.health > 0
            // Down: its last breath, once.
            if m.heardUp && !up {
                if d < Game.zombieCryRange { onSound?(.zombie(.death, s.pos, kind: kind.rawValue, take: zombieTake(s, &m))) }
                m.heardUp = false
                m.heardAt = nil
                s.zombieMind = m
                continue
            }
            guard up else {
                s.zombieMind = m
                continue
            }
            // Sent in: its first cry a moment later; a runner shrieks as it comes, now and then.
            if !m.heardUp {
                m.heardUp = true
                m.heardAt = s.pos
                m.stride = 0
                m.noiseT = 0.3 + 2.2 * zombieHash(s.id, m.cries &+ 101)
                if kind == .runner && zombieHash(s.id, m.cries &+ 7) < 0.45 && d < Game.zombieCryRange * 1.5 {
                    onSound?(.zombie(.shriek, s.pos, kind: kind.rawValue, take: zombieTake(s, &m)))
                }
            }
            // A swipe: a snarl as it starts, and a moment later its claws in whoever is still in reach.
            if m.swinging && !m.heardSwing {
                if d < Game.zombieCryRange { onSound?(.zombie(.snarl, s.pos, kind: kind.rawValue, take: zombieTake(s, &m))) }
                m.clawDue = kind == .brute ? 0.42 : 0.28
                m.noiseT = Swift.max(m.noiseT, 1.2)
            }
            m.heardSwing = m.swinging
            if m.clawDue > 0 {
                m.clawDue -= dt
                if m.clawDue <= 0 {
                    let reach = kind.reach + 0.6
                    if let v = soldiers.filter({ $0.alive && !$0.npc && length($0.pos - s.pos) < reach }).min(by: { length($0.pos - s.pos) < length($1.pos - s.pos) }) {
                        onSound?(.zombieClaw(v.pos + float3(0, 1.1, 0), own: v === player))
                    }
                }
            }
            // Its groans, every few seconds, each kind at its own pace (lurkers seldom).
            m.noiseT -= dt
            if m.noiseT <= 0 {
                let (lo, hi): (Float, Float)
                switch kind {
                case .rotter: (lo, hi) = (2.4, 6.5)
                case .runner: (lo, hi) = (1.6, 3.8)
                case .brute: (lo, hi) = (3.0, 7.0)
                case .lurker: (lo, hi) = (5.5, 11)
                }
                if d < Game.zombieCryRange { onSound?(.zombie(.groan, s.pos, kind: kind.rawValue, take: zombieTake(s, &m))) }
                m.noiseT = lo + (hi - lo) * zombieHash(s.id, m.cries &+ 31)
            }
            // How far it has walked, from where it is (the snapshots' word on a client): a footfall each stride.
            if let at = m.heardAt {
                // Up a wall, every way it moves is a scrabble of hands and feet.
                let moved = s.motion.climbing ? length(s.pos - at) : length(float2(s.pos.x - at.x, s.pos.z - at.z))
                // A jump to a new place (sent back to the pool and in again) is no walk.
                if moved < 3 { m.stride += moved }
            }
            m.heardAt = s.pos
            s.zombieMind = m
            near.append((d, s))
        }
        // Footfalls: the nearest few, close enough to hear.
        near.sort { $0.d < $1.d }
        for (k, e) in near.enumerated() {
            let s = e.s
            guard let kind = s.zombie?.kind else { continue }
            let stride: Float
            switch kind {
            case .rotter: stride = 0.72
            case .runner: stride = 1.5
            case .brute: stride = 1.05
            case .lurker: stride = 0.95
            }
            let scaled = stride * (s.zombieLook?.scale ?? 1)
            guard s.zombieMind.stride >= scaled else { continue }
            s.zombieMind.stride -= scaled
            if s.zombieMind.stride > scaled { s.zombieMind.stride = 0 }
            s.zombieMind.foot ^= 1
            guard k < Game.zombieStepVoices, e.d < Game.zombieStepRange else { continue }
            // A dragged leg scrapes on its own foot's step.
            let limp = s.zombieLook?.limp ?? 0
            let drag = limp != 0 && (s.zombieMind.foot == 0) == (limp < 0)
            onSound?(.zombieStep(s.pos, kind: kind.rawValue, drag: drag))
        }
    }

    /// Where the lodge's fire burns, to hear it crackle.
    var zombieFirePosition: float3 {
        let f = GameMap.zombieFire
        return float3(f.x, world.groundHeight(at: float3(f.x, 60, f.y)) + 0.5, f.y)
    }

    /// A number to pick one of a cry's takes by, a new one each time it cries out.
    private func zombieTake(_ s: Soldier, _ m: inout ZombieMind) -> Int {
        m.cries &+= 1
        return Int(zombieHash(s.id, m.cries) * 9973)
    }

    /// 0..<1 from two numbers, the same on every Mac.
    private func zombieHash(_ a: Int, _ b: Int) -> Float {
        var h = UInt64(bitPattern: Int64(a)) &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(bitPattern: Int64(b)) &* 0xC2B2_AE3D_27D4_EB4F
        h ^= h >> 31
        h &*= 0x94D0_49BB_1331_11EB
        h ^= h >> 29
        return Float(h >> 40) / Float(1 << 24)
    }
}
