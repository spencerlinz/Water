import Foundation
import simd

// Bots in PHASM (`MechPhasm.swift`): the ambusher. It gets about and fights as any mech bot does (`mechThink`), with
// this over it: hearing a fight or having lost sight of someone, it finds a tall wall near the way to them, goes low and
// climbs it, and waits there, still, until it cloaks. Whoever comes into sight it opens on with the revolver once they
// are in its reach: the shotgun close (`phasmShotgunReach`), the pistol further off (`phasmPistolReach`), changing
// over as they come and go; and a cluster grenade if they are in throwing range. Hurt, or out of rounds, it blinks away from them, then keeps still to
// cloak again; on the ground, it goes on to the next wall. A wait with nothing coming it gives up, crawling back down.

/// What a bot in PHASM is up to, over what any mech bot is (`MechMind.phasm`).
struct PhasmMind {
    enum Mode { case roam, climb, wait, hide }
    var mode = Mode.roam
    /// The wall it is going up: where it was seen, and which way it faces.
    var wallAt = float3.zero
    var wallNormal = float3.zero
    /// Seconds in this mode; until it looks for a wall again; until it may throw again.
    var modeT: Float = 0
    var lookCool: Float = 0
    var throwCool: Float = 0
    /// Where it was making for when it started up (what it heard, or last saw).
    var toward: float3?
}

extension BotBrain {
    /// Bots in PHASM fire the shotgun within this (m), where most of its pellets still count, and change to it
    /// within `phasmToShotgun`; past `phasmToPistol` they change to the pistol, and fire it within `phasmPistolReach`.
    /// (It changes to the pistol before the shotgun is out of reach: with a gap between, someone standing in it was
    /// never fired on, the shotgun held and too far.)
    static let phasmShotgunReach: Float = 40
    static let phasmToShotgun: Float = 32
    static let phasmToPistol: Float = 38
    static let phasmPistolReach: Float = 450

    /// The ambusher over a mech bot's own moves and aim (`mechThink`), changing `cmd` where it does something else.
    func phasmAmbush(_ g: Game, _ m: Mech, _ cmd: inout UserCmd, foe: Soldier?, dt: Float) {
        var mind = mechMind.phasm
        defer { mechMind.phasm = mind }
        let st = m.phasm
        mind.modeT += dt
        mind.lookCool -= dt
        mind.throwCool -= dt
        // How high it is over the street: on a wall, the street out from it (right under it is the building, in
        // parts stacked a storey or three each); on a roof or the ground, the land under it.
        let below = st.attached && st.normal.y < 0.7 ? m.pos + st.normal * 3 : m.pos
        let ground = g.mechGround(float3(below.x, (g.world.terrain?.height(below.x, below.z) ?? 0) + 2, below.z))
        let high = m.pos.y - ground
        // The ring coming, or the next hex to get to: no time to wait about on a wall.
        var hurried = false
        if let r = g.royale {
            let me2 = float2(m.pos.x, m.pos.z)
            let safe = r.safeCircle(me2)
            hurried = length(me2 - safe.c) > safe.r * 0.8 || r.edgeArrival(me2) < 20
        }
        func still() {
            cmd.forward = 0
            cmd.strafe = 0
            cmd.sprint = false
        }
        func setMode(_ to: PhasmMind.Mode) {
            mind.mode = to
            mind.modeT = 0
        }

        // In a fight: the pistol (its trigger as any mech bot's), a cluster grenade at someone in reach of a throw, a
        // reload when out, and away through a blink when it is hurt or has to reload.
        // Its sights up past where a pellet kills, for the tighter spread; down close, and with nobody to shoot.
        let sights = foe.map { length($0.pos - m.pos) > Mech.pelletNear } ?? false
        if sights != me.scoped { cmd.scopeToggle = true }
        if let t = foe {
            let d = length(t.pos - m.pos)
            if mind.throwCool <= 0 && m.has(.cluster) && st.clusters > 0 && st.throwT <= 0 && d > 18 && d < 125 && reaction <= 0 && st.blinkT <= 0 {
                cmd.grenade = true
                mind.throwCool = randf(3, 6)
            }
            // Reloading, it waits for a few rounds to be in before it fires them.
            let empty = st.ammo == 0 || (st.reloadT > 0 && st.ammo < 3)
            // The shotgun close, the pistol further off; changed over with some room between, so it doesn't dither.
            if !st.pistol && d > BotBrain.phasmToPistol { cmd.selectSlot = 1 }
            if st.pistol && d < BotBrain.phasmToShotgun { cmd.selectSlot = 0 }
            // The revolver in its own time: as fast as it fires, whatever the cannon's bursts would be; only in the reach
            // of what is loaded.
            let reach = st.pistol ? BotBrain.phasmPistolReach : BotBrain.phasmShotgunReach
            cmd.fire = reaction <= 0 && d < reach && !empty && st.blinkT <= 0
                && abs(wrapAngle(Mech.aim(at: t.chest, from: m, yaw: aimYaw).yaw - aimYaw)) < Swift.max(0.012, 2.5 / Swift.max(d, 1))
            if (royaleMind.hurt > 2.0 || empty) && st.blinkCool <= 0 && st.blinkT <= 0 {
                if m.clinging {
                    // Along the wall it holds, the way that takes it further from them, a little up; held on to.
                    let n = st.normal
                    var along = normalize(cross(n, float3(0, 1, 0)) + float3(0, 0.001, 0))
                    if dot(along, m.pos - t.pos) < 0 { along = -along }
                    cmd.yaw = atan2(-along.x, -along.z)
                    cmd.pitch = 0.12
                    cmd.crouch = true
                } else {
                    // Away from them, a little to one side.
                    let away = normalize(float2(m.pos.x - t.pos.x, m.pos.z - t.pos.z) + float2(0.001, 0))
                    let side: Float = randf(0, 1) < 0.5 ? -0.7 : 0.7
                    let dir = float2(away.x * cos(side) - away.y * sin(side), away.x * sin(side) + away.y * cos(side))
                    cmd.yaw = atan2(-dir.x, -dir.y)
                    cmd.pitch = 0.05
                    cmd.crouch = false
                }
                cmd.jump = true
                cmd.fire = false
                setMode(.hide)
                return
            }
            if empty && st.reloadT <= 0 { cmd.reload = true }
            // On its wall, or hidden: it fights from where it is.
            if mind.mode == .wait || mind.mode == .hide || m.clinging {
                still()
                cmd.crouch = st.attached
            }
            if mind.mode == .climb { setMode(.wait) }
            return
        }
        cmd.grenade = false
        if st.ammo < m.pistolRounds && st.reloadT <= 0 { cmd.reload = true }

        switch mind.mode {
        case .hide:
            // Just out of a blink: still where it came out, to cloak, low if it holds a wall.
            still()
            cmd.crouch = st.attached || m.clinging
            if mind.modeT > 5 { setMode(m.clinging || (st.attached && high > 4) ? .wait : .roam) }
        case .wait:
            // Still on its wall or roof until someone comes; in time it gives up and crawls back down.
            still()
            cmd.crouch = true
            if m.clinging {
                // On a wall: watching the street below it, the way anyone coming would come.
                let n = st.normal
                turn(toYaw: atan2(-n.x, -n.z), toPitch: -0.35, dt: dt, rate: 1.5)
                cmd.yaw = aimYaw
                cmd.pitch = aimPitch
            } else if let p = mind.toward ?? lastSeenPos ?? heardPos {
                // On a roof: toward what it heard.
                turn(toYaw: Mech.aim(at: p, from: m, yaw: aimYaw).yaw, toPitch: -0.15, dt: dt, rate: 1.5)
                cmd.yaw = aimYaw
                cmd.pitch = aimPitch
            }
            if !st.attached && mind.modeT > 1 { setMode(.roam) }
            if mind.modeT > 30 || hurried {
                if m.clinging && high > 3 {
                    // Down the wall, facing it.
                    cmd.yaw = atan2(mind.wallNormal.x, mind.wallNormal.z)
                    cmd.pitch = -0.9
                    cmd.forward = 1
                } else {
                    cmd.crouch = false
                    setMode(.roam)
                    mind.lookCool = randf(8, 15)
                }
            }
        case .climb:
            // To the wall upright, low the last few metres, and up it facing it until high enough or on its roof.
            let to = float2(mind.wallAt.x - m.pos.x, mind.wallAt.z - m.pos.z)
            let dist = length(to)
            cmd.sprint = false
            if m.clinging {
                cmd.crouch = true
                cmd.yaw = atan2(mind.wallNormal.x, mind.wallNormal.z)
                cmd.pitch = 0
                cmd.forward = 1
                cmd.strafe = 0
                aimYaw = cmd.yaw
                if high > 22 { setMode(.wait) }
            } else if st.attached && st.normal.y > 0.7 && high > 6 {
                // Over the edge onto the roof: a few steps in from it, then wait.
                cmd.crouch = true
                cmd.forward = mind.modeT.truncatingRemainder(dividingBy: 1) < 0.5 ? 1 : 0
                cmd.strafe = 0
                setMode(.wait)
            } else {
                let dir = dist > 0.1 ? to / dist : float2(0, -1)
                // First to just in front of where it made for (it knows there is room to go up there), then low and
                // square on into the wall: it goes up a wall it walks into, not one it slides along at a slant.
                var n2 = float2(mind.wallNormal.x, mind.wallNormal.z)
                n2 = length(n2) > 0.1 ? normalize(n2) : -dir
                let fromFace = -dot(to, n2), aside = abs(to.x * n2.y - to.y * n2.x)
                let lined = aside < 2.5 && fromFace < 10
                let front = to + n2 * 6
                let toFront = length(front) > 0.1 ? normalize(front) : dir
                cmd.crouch = lined && fromFace < 7
                aimYaw = lined ? atan2(n2.x, n2.y) : atan2(-toFront.x, -toFront.y)
                cmd.yaw = aimYaw
                cmd.pitch = 0
                cmd.forward = 1
                cmd.strafe = 0
                cmd.sprint = dist > 30
            }
            if mind.modeT > 25 || hurried { setMode(.roam) }
        case .roam:
            // Something going on, and a tall wall near the way to it: up that.
            let cue: float3? = lastSeenAge < 12 && target?.alive == true ? lastSeenPos : heardAge < 8 ? heardPos : nil
            if let c = cue, !hurried, mind.lookCool <= 0 {
                mind.lookCool = 2
                if let w = phasmWall(g, m, toward: c) {
                    mind.wallAt = w.at
                    mind.wallNormal = w.n
                    mind.toward = c
                    setMode(.climb)
                }
            }
            // Never caught low by accident.
            if !(mind.mode == .climb) { cmd.crouch = false }
        }
    }

    /// A tall wall within reach toward `p` (or round toward it): where a mech walking at it would meet it, and which
    /// way it faces. Tall: at least 14 m of it over the ground there.
    private func phasmWall(_ g: Game, _ m: Mech, toward p: float3) -> (at: float3, n: float3)? {
        let from = m.pos + float3(0, 2.5, 0)
        let base = atan2(p.z - m.pos.z, p.x - m.pos.x)
        var best: (at: float3, n: float3, d: Float)?
        for k in 0..<9 {
            let a = base + Float(k - 4) * 0.35
            let dir = float3(cos(a), 0, sin(a))
            guard let h = g.phasmCast(from, dir, 60), abs(h.n.y) < 0.3, h.t > 4 else { continue }
            let at = from + dir * h.t
            // Tall enough: the same wall 14 m up. And room at its foot to go up onto it (nothing stood against it).
            let up = at + h.n * 0.6 + float3(0, 14, 0)
            guard let top = g.phasmCast(up, -h.n, 2.0), abs(top.n.y) < 0.3, g.phasmRoom(float3(at.x, m.pos.y + 1.2, at.z), h.n) else { continue }
            // Nearer the way to them is better, and nearer is better.
            let d = h.t + abs(Float(k - 4)) * 6
            if best.map({ d < $0.d }) ?? true { best = (at, h.n, d) }
        }
        return best.map { ($0.at, $0.n) }
    }
}
