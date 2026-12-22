import Foundation
import simd

// PHASM as drawn (`MechPhasm.swift`, `Tools/build_mech_phasm.py`): its parts as posed, the pistol's cylinder turning a
// chamber a shot, the muzzle's flash, the cloak (`Renderer`'s cloak pass, `cloak_fs`), and the rifts of a blink.

extension Presenter {
    /// PHASM: its parts as posed (nothing of it in a blink's rift), cloaked as much as it is; the rifts at either end of
    /// a blink; the pistol's flash.
    func addPhasm(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, baked: float4, tint: float4, right: float3, up: float3) {
        let k = Mech.size
        let st = m.phasm
        // Its own side (its pilot, their squad) sees a ghost of it cloaked; everyone else only the shimmer.
        let viewer = game.player
        let friend = !phasmSeenAsFoe && (viewer.map { m.pilot == $0.id || $0.squad == m.squad } ?? false)
        let cloak = st.cloak * st.cloak * (3 - 2 * st.cloak)
        func put(_ model: Model, _ matrix: float4x4) {
            var item = DrawItem(model: model, matrix: matrix, baked: baked, tint: tint)
            item.cloak = cloak
            item.ghost = friend
            item.castsShadow = cloak < 0.5
            f.items.append(item)
        }
        if let ph = p.phasm, !ph.hidden {
            if let look = phasmLook, let pistol = look.parts["pistol"] {
                addPiece(look, m, "pelvis", p.pelvis, put)
                addPiece(look, m, "torso", p.torso, put)
                addPhasmCab(look, m, p, put)
                addPiece(look, m, "head", ph.head, put)
                for i in 0..<2 {
                    addPiece(look, m, "thigh", p.thigh[i], side: i, put)
                    addPiece(look, m, "shin", p.shin[i], side: i, put)
                    addPiece(look, m, "foot", p.foot[i], side: i, put)
                }
                // Its arms: the upper right and left, then the lower left and right.
                for i in 0..<4 {
                    let side = i == 0 || i == 3 ? 0 : 1
                    addPiece(look, m, "upper_arm", ph.upper[i], side: side, put)
                    // The gun hand; the lower left cupped under it (and throwing); the upper two's claws.
                    // (The upper right's claw, that lifts its pilot in, with talons that close: `addPhasmClaw`.)
                    if i == 1 && addPhasmClaw(look, m, ph.fore[i], put) { continue }
                    let part = i == 3 ? "forearm_gun" : i == 2 && look.parts["forearm_support"] != nil ? "forearm_support" : "forearm"
                    addPiece(look, m, part, ph.fore[i], side: side, put)
                }
                addPiece(look, m, "pistol", ph.gun, put)
                // Its cylinder: six chambers, or seven or eight as the gun gets bigger.
                let bored = m.pistolRounds == 6 ? "cylinder" : "cylinder_\(m.pistolRounds)"
                let drum = look.parts[bored] != nil ? bored : "cylinder"
                if look.parts[drum] != nil, let at = pistol.points["cylinder"] {
                    // A chamber round a shot, quickly, as the hammer comes back.
                    let turn = st.turn - Swift.min(st.kick, 1)
                    addPiece(look, m, drum, ph.gun * float4x4(translation: m.phasmOnGun(at * k)) * float4x4(rotationZ: turn * 2 * .pi / (drum == bored ? Float(m.pistolRounds) : 6))
                             * float4x4(scale: float3(repeating: m.pistolSize)), put)
                }
                addMarksPhasm(f, m, p, look, put: put, right: right, up: up)
            } else {
                // The parts not made yet: blocks the size of them.
                func block(_ frame: float4x4, _ centre: float3, _ size: float3) {
                    put(unitCube, frame * float4x4(translation: centre * k) * float4x4(scale: size * k) * float4x4(translation: float3(0, 0, -0.5)))
                }
                block(p.pelvis, float3(0, 0, 0), float3(0.34, 0.24, 0.24))
                block(p.torso, float3(0, 0.4, 0), float3(0.42, 0.8, 0.3))
                block(ph.head, float3(0, 0.15, 0), float3(0.18, 0.3, 0.22))
                for i in 0..<2 {
                    block(p.thigh[i], float3(0, -0.4, 0), float3(0.16, 0.8, 0.18))
                    block(p.shin[i], float3(0, -0.41, 0), float3(0.13, 0.82, 0.15))
                    block(p.foot[i], float3(0, -0.06, -0.12), float3(0.14, 0.1, 0.4))
                }
                for i in 0..<4 {
                    block(ph.upper[i], float3(0, -0.33, 0), float3(0.11, 0.66, 0.11))
                    block(ph.fore[i], float3(0, -0.31, 0), float3(0.09, 0.62, 0.09))
                }
                block(ph.gun, float3(0, 0.1, -0.35), float3(0.1, 0.16, 0.8))
            }
            // The pistol's flash, the moment it fires (not cloaked: it never fires so).
            if st.kick > 0.7 {
                let muzzle = m.phasmMuzzle(p)
                let along = normalize(ph.gun.transformDir(float3(0, 0, -1)))
                let n = (st.kick - 0.7) / 0.3
                // A heavier gun's flash is bigger, and leaves the compensator past the muzzle it had.
                let mark = m.mark(.cannon)
                let big = m.pistolSize, out = 0.035 * Mech.size * Float(Swift.min(mark, 3)) * big
                let shot: Float = ((f.time + st.kick * 0.1) * 12).rounded()
                let seed: Float = fract(Float(m.id) * 0.37 + shot * 0.618)
                let size: Float = n * big
                f.fxLive.sharp.append(.star(muzzle + along * (0.2 + out), 1.5 * size, float4(7.5, 4.8, 2.1, 0), seed: seed))
                f.fxLive.sharp.append(.jet(muzzle + along * out, along: along * (3 * size), width: 0.42 * size, float4(7, 4, 1.5, 0), seed: seed))
                if mark >= Mech.tideMark {
                    addFlash(to: &f.particles, at: muzzle + along * (2.2 + out), size: 0.9 * n, right: right, up: up, color: float4(0.3, 2.6, 7, 0))
                }
                f.lights.append(DynamicLight(position: muzzle + along * 0.6, radius: 14, color: float3(9, 5.5, 2.5) * n))
            }
        }
        if st.riftT > 0 { addRifts(f, m, right: right, up: up) }
    }

    /// A blink's two rifts, where it went in and where it comes out: a tall dark tear edged with violet light, open at
    /// once, closing as it lingers.
    private func addRifts(_ f: RenderFrame, _ m: Mech, right: float3, up: float3) {
        let st = m.phasm
        let total = Mech.blinkTime + Mech.riftLinger
        let age = total - st.riftT
        let open = Swift.min(1, age / 0.06) * Swift.min(1, st.riftT / 0.35)
        guard open > 0 else { return }
        let h = m.spec.height * 0.55
        for (i, base) in [st.blinkFrom, st.blinkTo].enumerated() {
            // The way out opens as the way in does, and closes after it.
            let c = base + float3(0, h * 0.55, 0)
            let spin = f.time * (i == 0 ? 2.5 : -2.5)
            let n = 18
            for j in 0..<n {
                let a = Float(j) / Float(n) * 2 * .pi + spin
                let wob = 1 + 0.12 * sin(a * 3 + f.time * 9)
                let q = c + (right * cos(a) * 1.6 + up * sin(a) * h * 0.5) * wob * open
                addFlash(to: &f.particles, at: q, size: 0.55 * open, right: right, up: up, color: float4(2.6, 0.7, 6, 0))
            }
            // Its dark heart: nothing of the world through it.
            addFlash(to: &f.particles, at: c, size: 1.9 * open, right: right * 0.85, up: up * h * 0.32, color: float4(0.02, 0, 0.05, 0.9 * open))
            addFlash(to: &f.particles, at: c, size: 1.1 * open, right: right * 0.85, up: up * h * 0.32, color: float4(0.4, 0.05, 1.2, 0.2 * open))
            f.lights.append(DynamicLight(position: c, radius: 16 * open, color: float3(2.5, 0.8, 6) * open))
        }
    }

    /// PHASM's cluster grenade, or one of its bomblets, tumbling (`Grenades.swift`); a bomblet's light blinks red once
    /// it is down and counting.
    func addClusterGrenade(_ f: RenderFrame, _ g: ThrownGrenade, baked: float4) {
        let name = g.kind == .cluster ? "cluster" : "bomblet"
        let spin = float4x4(rotationX: g.spin * 2.3) * float4x4(rotationZ: g.spin * 1.4)
        if let part = phasmLook?.parts[name] {
            f.items.append(DrawItem(model: part.model, matrix: part.matrix(float4x4(translation: g.pos) * spin), baked: baked))
        } else {
            let s: Float = g.kind == .cluster ? 0.9 : 0.3
            f.items.append(DrawItem(model: unitCube, matrix: float4x4(translation: g.pos) * spin * float4x4(scale: float3(s, s * 1.4, s))
                                    * float4x4(translation: float3(0, 0, -0.5)), baked: baked, tint: float4(0.08, 0.09, 0.12, 1)))
        }
        // Lying in wait, its light winks once a second; stuck to a mech, or about to go off, fast.
        let hot = g.stuck != nil || g.fuse <= Mech.bombletFuse
        if g.kind == .bomblet && g.resting && (hot ? fmod(g.fuse, 0.2) > 0.1 : fmod(g.fuse + g.roll * 2, 1) > 0.8) {
            let right = float3(view: f.yaw, axis: 0, pitch: f.pitch), up = float3(view: f.yaw, axis: 1, pitch: f.pitch)
            addFlash(to: &f.particles, at: g.pos + float3(0, 0.25, 0), size: hot ? 0.3 : 0.2, right: right, up: up, color: float4(6, 0.4, 0.2, 0))
        }
    }
}
