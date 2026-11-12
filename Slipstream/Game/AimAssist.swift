import Foundation
import simd

/// Aim help for controllers, whose sticks can't match a mouse. It only ever applies to controller input.
/// Three effects, all fading out with distance from the target and all needing the player to be engaged (moving,
/// aiming or firing). Hands off the controller, it does nothing, so it never aims by itself:
/// - slowdown: the right stick turns more slowly over an enemy, making it easier to stay on them.
/// - follow: the view keeps up with an enemy who moves, or who appears to as the player strafes.
/// - pull: a gentle drift toward the target while actively aiming or firing near them.
final class AimAssist {
    struct Output {
        var lookScale: Float = 1
        var yaw: Float = 0
        var pitch: Float = 0
        var target: Int?
    }

    private var lastTarget = -1
    private var lastYaw: Float = 0
    private var lastPitch: Float = 0

    func reset() {
        lastTarget = -1
    }

    func update(game: Game, me: Soldier, strength: Float, stickActive: Bool, moving: Bool, firing: Bool, dt: Float) -> Output {
        var out = Output()
        guard strength > 0, me.alive else {
            reset()
            return out
        }
        let eye = me.eye
        struct Candidate {
            var soldier: Soldier
            var wantYaw, wantPitch, errYaw, errPitch, err, body, zone: Float
        }
        var candidates: [Candidate] = []
        for e in game.soldiers where e.alive && e.team != me.team {
            let to = e.chest - eye
            let d = length(to)
            guard d > 0.5, d < 70 else { continue }
            let wantYaw = atan2(-to.x, -to.z)
            let wantPitch = asin(simd_clamp(to.y / d, -1, 1))
            let errYaw = wrapAngle(wantYaw - me.yaw)
            let errPitch = wantPitch - me.pitch
            let err = length(float2(errYaw * cos(me.pitch), errPitch))
            // The window is the enemy's apparent size plus a margin, capped so distant targets aren't magnetic.
            let body = atan(0.5 / d)
            let zone = Swift.min(body * 1.6 + 0.05, 0.16)
            if err < zone { candidates.append(Candidate(soldier: e, wantYaw: wantYaw, wantPitch: wantPitch, errYaw: errYaw, errPitch: errPitch, err: err, body: body, zone: zone)) }
        }
        candidates.sort { $0.err < $1.err }
        // Never through a wall: only an enemy who can actually be seen counts.
        guard let t = candidates.prefix(3).first(where: { game.world.lineOfSight(eye, $0.soldier.headCenter) || game.world.lineOfSight(eye, $0.soldier.chest) }) else {
            reset()
            return out
        }
        out.target = t.soldier.id
        let span = Swift.max(t.zone - t.body, 0.001)
        let falloff = 1 - saturate((t.err - t.body) / span)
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
