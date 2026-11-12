import Foundation
import simd

/// A gun lying on the ground, with whatever ammunition it was dropped with.
struct WorldWeapon {
    var id: UInt16
    var kind: WeaponKind
    var mag: Int
    var reserve: Int
    var pos: float3
    var yaw: Float
    var bornAt: Float
    var droppedBy: Int
    /// How many times it has been upgraded: it keeps that on the ground.
    var level = 0
}

extension Game {
    static let maxWorldWeapons = 64
    static let pickupReach: Float = 1.9
    static let walkOverReach: Float = 0.9

    /// Puts a gun on the ground near `p`. The oldest goes if the world is full.
    func spawnWorldWeapon(_ kind: WeaponKind, mag: Int, reserve: Int, near p: float3, yaw: Float, droppedBy: Int, level: Int = 0) {
        let ground = world.groundHeight(at: p + float3(0, 0.6, 0))
        nextWorldWeaponId &+= 1
        worldWeapons.append(WorldWeapon(id: nextWorldWeaponId, kind: kind, mag: mag, reserve: reserve,
                                        pos: float3(p.x, ground, p.z), yaw: yaw, bornAt: time, droppedBy: droppedBy, level: level))
        if worldWeapons.count > Game.maxWorldWeapons { worldWeapons.removeFirst(worldWeapons.count - Game.maxWorldWeapons) }
        worldWeaponRevision &+= 1
    }

    /// Where a dropped gun lands: a little ahead of the soldier, or at the wall if one is in the way.
    private func tossTarget(_ s: Soldier) -> float3 {
        let flat = float3(-sin(s.yaw), 0, -cos(s.yaw))
        let from = s.pos + float3(0, 1.0, 0)
        let reach: Float = 1.5
        if let hit = world.raycast(origin: from, dir: flat, maxT: reach) {
            return from + flat * Swift.max(hit.t - 0.3, 0)
        }
        return from + flat * reach
    }

    /// Drops the weapon in hand. You always keep one: a soldier holding only one gun can't throw it away, but can
    /// still swap it for another by picking one up.
    @discardableResult
    func dropCurrentWeapon(_ s: Soldier) -> Bool {
        guard s.alive, s.hasPrimary && s.hasSidearm else { return false }
        let slot = s.slot
        let kind = s.weapon.kind
        let target = tossTarget(s)
        spawnWorldWeapon(kind, mag: s.mag[slot], reserve: s.reserve[slot], near: target, yaw: s.yaw + randf(-0.5, 0.5), droppedBy: s.id, level: s.gunLevel[slot])
        s.remove(slot: slot)
        return true
    }

    /// Buying a gun puts the one it replaces on the ground in front of you, with its ammunition and upgrades, for
    /// anyone to pick up.
    func dropForPurchase(of kind: WeaponKind, by s: Soldier) {
        let slot = WeaponDef.def(kind).isHandgun ? 1 : 0
        guard slot == 0 ? s.hasPrimary : s.hasSidearm else { return }
        let old = slot == 0 ? s.primary! : s.sidearm
        spawnWorldWeapon(old, mag: s.mag[slot], reserve: s.reserve[slot], near: tossTarget(s), yaw: s.yaw + randf(-0.5, 0.5),
                         droppedBy: s.id, level: s.gunLevel[slot])
    }

    /// A dying soldier lets go of their best gun.
    func dropOnDeath(_ s: Soldier) {
        let slot = s.hasPrimary ? 0 : 1
        guard slot == 0 || s.hasSidearm else { return }
        let kind = slot == 0 ? s.primary! : s.sidearm
        spawnWorldWeapon(kind, mag: s.mag[slot], reserve: s.reserve[slot],
                         near: s.pos + float3(randf(-0.4, 0.4), 0, randf(-0.4, 0.4)), yaw: randf(0, 2 * .pi), droppedBy: s.id, level: s.gunLevel[slot])
        s.remove(slot: slot)
    }

    /// The nearest gun within reach of `s`, preferring what they are facing.
    func weaponInReach(of s: Soldier) -> WorldWeapon? {
        let flat = float3(-sin(s.yaw), 0, -cos(s.yaw))
        var best: WorldWeapon?
        var bestScore = Float.greatestFiniteMagnitude
        for w in worldWeapons {
            let to = w.pos - s.pos
            let d = length(float2(to.x, to.z))
            guard d < Game.pickupReach, abs(to.y) < 1.2 else { continue }
            let facing = d > 0.01 ? dot(float3(to.x, 0, to.z) / d, flat) : 1
            let score = d - facing * 0.6
            if score < bestScore {
                bestScore = score
                best = w
            }
        }
        return best
    }

    /// Takes a gun off the ground. Whatever was in that slot takes its place on the ground.
    private func take(_ w: WorldWeapon, by s: Soldier) {
        worldWeapons.removeAll { $0.id == w.id }
        worldWeaponRevision &+= 1
        let def = WeaponDef.def(w.kind)
        let slot = def.isHandgun ? 1 : 0
        let occupied = slot == 0 ? s.hasPrimary : s.hasSidearm
        if occupied {
            let old = slot == 0 ? s.primary! : s.sidearm
            spawnWorldWeapon(old, mag: s.mag[slot], reserve: s.reserve[slot], near: s.pos + float3(0.2, 0, 0.2), yaw: s.yaw + 1.2, droppedBy: s.id, level: s.gunLevel[slot])
        }
        s.equip(w.kind, mag: w.mag, reserve: w.reserve, level: mode == .charge ? w.level : 0)
        if s === player { onSound?(.pickup) }
        onNetEvent?(.pickup(soldier: UInt8(s.id)))
    }

    /// Would pressing use right now plant or defuse instead?
    private func useIsForObjective(_ s: Soldier) -> Bool {
        if s.team == .attackers && s.hasBomb && map.isInSite(s.pos) != nil { return true }
        if s.team == .defenders && bombPlanted && length(s.pos - bombPos) < 1.8 { return true }
        return false
    }

    /// Runs on the host, or offline, for each soldier each step.
    func handleWorldWeapons(_ s: Soldier, cmd: UserCmd) {
        if cmd.drop { dropCurrentWeapon(s) }
        let pressedUse = cmd.use && !s.useWasHeld
        s.useWasHeld = cmd.use
        if pressedUse, !useIsForObjective(s), let w = weaponInReach(of: s), !(w.droppedBy == s.id && time - w.bornAt < 0.3) {
            take(w, by: s)
            return
        }
        // Walking over a gun fills an empty slot, except one you only just threw down.
        guard !s.hasPrimary || !s.hasSidearm else { return }
        for w in worldWeapons {
            let def = WeaponDef.def(w.kind)
            let wanted = def.isHandgun ? !s.hasSidearm : !s.hasPrimary
            guard wanted, !(w.droppedBy == s.id && time - w.bornAt < 2) else { continue }
            let to = w.pos - s.pos
            if length(float2(to.x, to.z)) < Game.walkOverReach && abs(to.y) < 1.2 {
                take(w, by: s)
                return
            }
        }
    }

    /// For bots: the nearest rifle-class gun lying about, if it's worth a short walk.
    func nearestLongGun(to p: float3, within range: Float) -> WorldWeapon? {
        var best: WorldWeapon?
        var bestD = range
        for w in worldWeapons where !WeaponDef.def(w.kind).isHandgun {
            let d = length(w.pos - p)
            // A gun that fell onto a crate is out of reach for a bot, which can't climb up to it.
            if d < bestD && nav.isOnMainArea(w.pos) {
                bestD = d
                best = w
            }
        }
        return best
    }
}
