import Foundation
import simd

// PHASM over the network (`MechNet.phasm`, sent for that kind only): everything of `PhasmState` a client needs to draw
// it, hear it and, for its own pilot, to play their input on from where the host has it (`takeHostMovement`). What is
// only drawn (how low it is, the surface's facing eased, the pistol's kick) each Mac works out for itself.

extension PhasmState {
    func encode(_ w: inout ByteWriter) {
        var bits: UInt8 = 0
        for (i, b) in [insect, attached, crouchHeld, aiming, pistol].enumerated() where b { bits |= 1 << UInt8(i) }
        w.u8(bits)
        w.vec(normal); w.vec(heading); w.vec(blinkFrom); w.vec(blinkTo); w.vec(shove)
        for f in [regrip, slideT, slideCool, stillT, cloak, cloakWait, reloadT, fireCool, clusterT, throwT, throwCool,
                  blinkCool, blinkT, riftT] { w.f32(f) }
        w.u8(UInt8(clamping: ammo)); w.u8(UInt8(clamping: clusters))
    }

    init(_ r: inout ByteReader) {
        self.init()
        let bits = r.u8()
        insect = bits & 1 != 0; attached = bits & 2 != 0; crouchHeld = bits & 4 != 0; aiming = bits & 8 != 0; pistol = bits & 16 != 0
        normal = r.vec(); heading = r.vec(); blinkFrom = r.vec(); blinkTo = r.vec(); shove = r.vec()
        regrip = r.f32(); slideT = r.f32(); slideCool = r.f32(); stillT = r.f32(); cloak = r.f32(); cloakWait = r.f32()
        reloadT = r.f32(); fireCool = r.f32(); clusterT = r.f32(); throwT = r.f32(); throwCool = r.f32()
        blinkCool = r.f32(); blinkT = r.f32(); riftT = r.f32()
        ammo = Int(r.u8()); clusters = Int(r.u8())
        shownNormal = attached || slideT > 0 ? normal : float3(0, 1, 0)
        low = attached || slideT > 0 ? 1 : 0
        ads = aiming ? 1 : 0
    }
}

extension Game {
    /// On a client: PHASM as the host has it. Its weapons and cloak are the host's word for everyone; how it moves
    /// too, but for the player's own, which moves here as they steer it (`takePhasmMovement`). What the host did since
    /// its last word is heard here: a shot's cylinder turning, a blink, a slide, a kick off a wall, the cloak.
    func takePhasm(_ m: Mech, _ n: PhasmState, own: Bool) {
        var st = m.phasm
        let was = st
        let mine = pilotedByPlayer(m)
        let top = m.shownPos + float3(0, 4, 0)
        // (A round fired the moment it was loaded: no fewer, but it has just fired.)
        if n.ammo < was.ammo || n.fireCool > was.fireCool + 0.12 {
            st.turn += Float(Swift.max(was.ammo - n.ammo, 1))
            st.kick = 1
        }
        st.ammo = n.ammo
        if mine && n.ammo > was.ammo && was.reloadT > 0 { onSound?(.dryFire) }
        if mine && n.reloadT > 0 && was.reloadT <= 0 { onSound?(.reload(own: true)) }
        st.clusters = n.clusters
        // The pistol or the shotgun: the host's word, for everyone (its own pilot hears it change).
        if mine && n.pistol != was.pistol { onSound?(.pickup) }
        st.pistol = n.pistol
        // Counted down here between the host's words (`phasmClientStep`), taken when they differ by much.
        func near(_ a: inout Float, _ b: Float) { if b == 0 || abs(a - b) > 0.1 { a = b } }
        near(&st.reloadT, n.reloadT)
        near(&st.fireCool, n.fireCool)
        near(&st.clusterT, n.clusterT)
        near(&st.throwT, n.throwT)
        near(&st.throwCool, n.throwCool)
        if n.riftT > st.riftT + 0.1 || n.riftT == 0 { st.riftT = n.riftT }
        st.stillT = n.stillT
        st.cloak = n.cloak
        st.cloakWait = n.cloakWait
        if was.cloak == 0 && n.cloak > 0 { onSound?(.phasmCloak(top, on: true)) }
        if was.cloak >= 1 && n.cloak < 1 { onSound?(.phasmCloak(top, on: false)) }
        if !own {
            // A blink, a slide or a kick off a wall the host has begun, heard here as it begins.
            if n.blinkT > 0 && (was.blinkT <= 0 || was.blinkTo != n.blinkTo) {
                onSound?(.phasmBlink(n.blinkFrom + float3(0, 4, 0), n.blinkTo + float3(0, 4, 0), own: mine))
            }
            if n.slideT > 0 && was.slideT <= 0 { onSound?(.mechDash(m.shownPos + float3(0, 2, 0), own: mine)) }
            if n.regrip > was.regrip + 0.1 { onSound?(.mechDash(m.shownPos + n.normal * 2, own: mine)) }
            st.aiming = n.aiming
            takePhasmMovement(m, n, into: &st)
        }
        m.phasm = st
    }

    /// Everything of how PHASM moves, as the host has it: for the player's own to be played on from
    /// (`takeHostMovement`), and everyone else's as it is.
    func takePhasmMovement(_ m: Mech, _ n: PhasmState) {
        var st = m.phasm
        takePhasmMovement(m, n, into: &st)
        m.phasm = st
    }

    private func takePhasmMovement(_ m: Mech, _ n: PhasmState, into st: inout PhasmState) {
        st.insect = n.insect
        st.attached = n.attached
        st.crouchHeld = n.crouchHeld
        st.normal = n.normal
        st.heading = n.heading
        st.regrip = n.regrip
        st.slideT = n.slideT
        st.slideCool = n.slideCool
        st.blinkCool = n.blinkCool
        st.blinkT = n.blinkT
        st.blinkFrom = n.blinkFrom
        st.blinkTo = n.blinkTo
        st.shove = n.shove
    }

    /// On a client, each frame: PHASM's timers run on between the host's words, and its body eases onto the surface
    /// it holds. Someone else's goes through a rift as the host's did.
    func phasmClientStep(_ m: Mech, own: Bool, dt: Float) {
        phasmTimers(m, dt)
        m.phasm.throwT = Swift.max(0, m.phasm.throwT - dt)
        if !own {
            m.phasm.blinkCool = Swift.max(0, m.phasm.blinkCool - dt)
            m.phasm.slideCool = Swift.max(0, m.phasm.slideCool - dt)
            m.phasm.regrip = Swift.max(0, m.phasm.regrip - dt)
            if m.phasm.blinkT > 0 {
                m.phasm.blinkT = Swift.max(0, m.phasm.blinkT - dt)
                let k = 1 - m.phasm.blinkT / Mech.blinkTime
                m.pos = m.phasm.blinkFrom + (m.phasm.blinkTo - m.phasm.blinkFrom) * (k * k * (3 - 2 * k))
            }
        }
        phasmEase(m, dt)
    }

    /// How it is drawn eases onto how it is: the surface's facing, and how low it is on its limbs. Each frame, on every
    /// Mac (not in `phasmMove`, which a client plays again and again as the host's word comes).
    func phasmEase(_ m: Mech, _ dt: Float) {
        let on = m.phasm.attached || m.phasm.slideT > 0
        let n = on ? m.phasm.normal : float3(0, 1, 0)
        let eased = m.phasm.shownNormal + (n - m.phasm.shownNormal) * Swift.min(1, dt * 12)
        m.phasm.shownNormal = length(eased) > 1e-3 ? normalize(eased) : n
        m.phasm.low += ((on ? 1 : 0) - m.phasm.low) * Swift.min(1, dt * 7)
        // The gun up at the eye, aimed down its sights; never low on its limbs.
        m.phasm.ads += ((m.phasm.aiming && !on ? 1 : 0) - m.phasm.ads) * Swift.min(1, dt * 10)
        if m.phasm.ads > 0.01 { m.phasm.aimDist = Swift.max(4, length(mechAim(m) - Mech.viewPivot(of: m, yaw: m.yaw))) }
    }
}
