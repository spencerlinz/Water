import Foundation
import simd

// The two weapons a soldier fights a mech with, on a battle royale map that has mechs. Either goes in a slot of its own,
// carried as well as the main gun, the sidearm and the knife (H, or on a controller the main gun's button again).
//
// The rocket launcher fires one rocket at a time and reloads from the rockets carried. Up to the eye and held on an
// enemy mech for `lockTime`, it locks on: the rocket then homes on that mech, turning hard enough to follow one that
// walks or dashes. Unlocked, it flies straight, at anything. It hurts soldiers too, but it is a mech's worst fear.
//
// The grenade launcher is retired: its code and model are archived in `Archive/grenade-launcher`. What it fired, the
// frags its carrier has lobbed on an arc, an underbarrel launcher on a gun fires now (`Attachments.swift`), with the
// same speed and the same grenade (`grenadeSpeed`, `grenadeVsMech`).

enum Launchers {
    /// Seconds held on a mech, sights up, to lock on; and how far off the middle of the view it may be.
    static let lockTime: Float = 1.1
    static let lockCone: Float = 0.12
    static let lockRange: Float = 600
    /// How fast a homing rocket turns, in radians a second.
    static let homingTurn: Float = 2.4
    static let rocketSpeed: Float = 62
    static let grenadeSpeed: Float = 42
    /// Against a mech: a rocket, then a grenade (soldiers take what `Projectile.Kind.blast` says).
    /// Rockets do half against a mech what they once did (this was 2000), in every mode, as every rocket does.
    static let rocketVsMech: Float = 1000
    static let grenadeVsMech: Float = 450
}

extension Game {
    /// Firing a launcher, in place of a gun's magazine and bullets. Its sights still come up as any gun's do.
    func launcherLogic(_ s: Soldier, _ w: WeaponDef, cmd: UserCmd, dt: Float) {
        updateLock(s, w, dt: dt)
        let pulled = cmd.fire && !s.triggerHeld
        s.triggerHeld = cmd.fire
        // Reloading the rocket launcher: one rocket from what is carried, when the time is up.
        if s.reloadT > 0 {
            s.reloadT -= dt
            if s.reloadT <= 0 && role != .client && s.mag[s.slot] == 0 && s.kit.bag.count(.rockets) > 0 {
                s.kit.bag.remove(.rockets, 1)
                s.mag[s.slot] = 1
            }
            return
        }
        if w.kind == .rocketLauncher && s.mag[s.slot] == 0 && s.kit.ammo[AmmoType.rocket.rawValue] > 0 && (cmd.reload || pulled) {
            startReload(s)
            return
        }
        // (Only the rocket launcher is still carried.)
        guard w.kind == .rocketLauncher, pulled, s.cooldown <= 0, s.drawT <= 0 else { return }
        let loaded = s.mag[s.slot] > 0
        guard loaded else {
            if s === player { onSound?(.dryFire) }
            s.cooldown = 0.3
            return
        }
        s.cooldown = w.interval
        s.anim.fireKick = 1
        s.anim.muzzleFlash = 0.08
        s.recoil.y += w.kick
        onSound?(.shot(w.kind, s.pos, own: s === player))
        noiseEvents.append((s.pos, s.team, 0))
        // A client only feels it: the host fires it and says where it goes.
        if role == .client { return }
        let dir = viewForward(yaw: s.yaw + s.recoil.x, pitch: s.pitch + s.recoil.y * 0.3)
        let right = normalize(cross(dir, float3(0, 1, 0)))
        let from = s.eye + dir * 0.7 + right * 0.12 - float3(0, 0.08, 0)
        s.mag[s.slot] = 0
        let locked = s.lockT >= Launchers.lockTime ? s.lockMech : nil
        let r = Projectile(kind: .rocket, pos: from, vel: dir * Launchers.rocketSpeed, shooter: s.id, mech: -1,
                           life: Projectile.Kind.rocket.life, target: locked)
        projectiles.append(r)
        onNetEvent?(.rocket(kind: Projectile.Kind.rocket.rawValue, pos: from, vel: r.vel, target: locked.map { UInt8(truncatingIfNeeded: $0) } ?? 255))
        s.lockT = 0
        // The next one goes in by itself, while there are any.
        if s.kit.ammo[AmmoType.rocket.rawValue] > 0 { s.reloadT = s.reloadTime }
    }

    /// Locking a rocket launcher onto a mech: sights up and held on one of another squad's, in reach and in view.
    func updateLock(_ s: Soldier, _ w: WeaponDef, dt: Float) {
        guard w.kind == .rocketLauncher, s.scoped, s.adsT >= 0.9, let m = lockable(s) else {
            s.lockMech = nil
            s.lockT = 0
            return
        }
        if s.lockMech == m.id {
            s.lockT += dt
        } else {
            s.lockMech = m.id
            s.lockT = 0
        }
    }

    /// The enemy mech nearest the middle of a soldier's view that a rocket could lock onto.
    func lockable(_ s: Soldier) -> Mech? {
        let fwd = viewForward(yaw: s.yaw, pitch: s.pitch)
        var best: (m: Mech, off: Float)?
        for m in mechs where m.landed && !m.wrecked && m.squad != s.squad && !m.cloaked && !m.inRift {
            let centre = m.pos + float3(0, m.spec.hipHeight + m.spec.waist, 0)
            let to = centre - s.eye
            let d = length(to)
            guard d > 4, d < Launchers.lockRange else { continue }
            // Off the middle of the view by less than the cone, or than the mech's own breadth seen from here.
            let off = acos(simd_clamp(dot(to / d, fwd), -1, 1))
            guard off < Swift.max(Launchers.lockCone, atan(m.spec.radius * 1.2 / d)), best.map({ off < $0.off }) ?? true else { continue }
            guard world.lineOfSight(s.eye, centre) || world.lineOfSight(s.eye, m.pos + float3(0, m.spec.hipHeight * 0.6, 0)) else { continue }
            best = (m, off)
        }
        return best?.m
    }
}
