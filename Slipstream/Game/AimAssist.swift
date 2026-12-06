import Foundation
import simd

/// Aim help for controllers, whose sticks can't match a mouse. It only ever applies to someone playing the match on a
/// controller (`GameView` asks for it only then). Three effects, all needing the player to be engaged (moving, aiming
/// or firing), so hands off the controller it does nothing and never aims by itself:
/// - slowdown: the right stick turns more slowly over an enemy, making it easier to stay on them.
/// - follow: the view keeps up with an enemy who moves, or who appears to as the player strafes.
/// - pull: a gentle drift toward the target while actively aiming or firing near them.
///
/// Who counts: enemies only, by `Game.isEnemy` (another squad in a royale, the dead in zombie mode, the other team in a
/// team match), never a squadmate or teammate, whatever uniform they wear. Never through a wall, thick leaves or (once
/// smoke grenades are in) smoke: `World.canSee`. All three effects fade with distance: full to 10 m, half at about
/// 42 m, nothing past 75 m.
final class AimAssist {
    struct Output {
        var lookScale: Float = 1
        var yaw: Float = 0
        var pitch: Float = 0
        var target: Int?
    }

    /// Full help this close, fading to none at `maxRange`.
    static let fullRange: Float = 10
    static let maxRange: Float = 75
    /// A downed enemy is helped onto only when nobody standing is about as close to the aim: this much further off
    /// (radians) counts the same.
    static let downedPenalty: Float = 0.08

    /// How much of the help reaches a target this far off: 1 near, falling smoothly to 0 at `maxRange`.
    static func reach(_ distance: Float) -> Float {
        1 - smoothstep(fullRange, maxRange, distance)
    }

    private var lastTarget = -1
    private var lastYaw: Float = 0
    private var lastPitch: Float = 0

    func reset() {
        lastTarget = -1
    }

    func update(game: Game, me: Soldier, strength: Float, stickActive: Bool, moving: Bool, firing: Bool, dt: Float) -> Output {
        var out = Output()
        guard strength > 0, me.alive, !me.kit.downed else {
            reset()
            return out
        }
        let eye = me.eye
        struct Candidate {
            var soldier: Soldier
            var wantYaw, wantPitch, errYaw, errPitch, err, body, zone, reach, score: Float
        }
        var candidates: [Candidate] = []
        for e in game.soldiers where e !== me && e.alive && !e.kit.aboard && e.mechID == nil && game.isEnemy(me, e) {
            let to = e.chest - eye
            let d = length(to)
            guard d > 0.5, d < AimAssist.maxRange else { continue }
            let reach = AimAssist.reach(d)
            let wantYaw = atan2(-to.x, -to.z)
            let wantPitch = asin(simd_clamp(to.y / d, -1, 1))
            let errYaw = wrapAngle(wantYaw - me.yaw)
            let errPitch = wantPitch - me.pitch
            let err = length(float2(errYaw * cos(me.pitch), errPitch))
            // The window is the enemy's apparent size plus a margin that shrinks with distance, capped so nobody is
            // magnetic.
            let body = atan(0.5 / d)
            let zone = Swift.min(body * 1.6 + 0.05 * reach, 0.16)
            guard err < zone else { continue }
            let score = err + (e.kit.downed ? AimAssist.downedPenalty : 0)
            candidates.append(Candidate(soldier: e, wantYaw: wantYaw, wantPitch: wantPitch, errYaw: errYaw, errPitch: errPitch, err: err,
                                        body: body, zone: zone, reach: reach, score: score))
        }
        candidates.sort { $0.score < $1.score }
        // Never through a wall, leaves or smoke: only an enemy who can actually be seen counts.
        guard let t = candidates.prefix(3).first(where: { game.world.canSee(eye, $0.soldier.headCenter) || game.world.canSee(eye, $0.soldier.chest) }) else {
            reset()
            return out
        }
        out.target = t.soldier.id
        let span = Swift.max(t.zone - t.body, 0.001)
        let falloff = (1 - saturate((t.err - t.body) / span)) * t.reach
        out.lookScale = Swift.max(1 - 0.5 * Swift.min(strength, 1.2) * falloff, 0.3)

        let engaged = stickActive || moving || firing
        if engaged {
            if lastTarget == t.soldier.id {
                let k = Swift.min(0.6 * strength, 0.9) * falloff
                out.yaw += wrapAngle(t.wantYaw - lastYaw) * k
                out.pitch += (t.wantPitch - lastPitch) * k
            }
            if stickActive || firing {
                let k = (1 - exp(-dt * 2.4 * strength)) * 0.6 * falloff
                out.yaw += t.errYaw * k
                out.pitch += t.errPitch * k
            }
        }
        lastTarget = t.soldier.id
        lastYaw = t.wantYaw
        lastPitch = t.wantPitch
        return out
    }
}
