import Foundation
import simd

extension Presenter {
    /// THE SEEKER (`MechSeeker.swift`): its parts as posed, its claws opening and closing round a boulder, its red eyes; the
    /// trail of black vines behind it, and the vines holding whoever its grasp has.
    func addSeeker(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        let k = Mech.size
        // Its face, the hatch of its cab (`MechBoardingSeeker.swift`): its eyes are on it, and go down with it.
        var hatch: float4x4?
        if let look = seekerLook {
            // Each SEEKER grows its own vines: one of the growths of each part, by its id (the same on every screen).
            func addPiece(_ look: MechLook, _ m: Mech, _ name: String, _ frame: float4x4, side: Int = 0, _ put: (Model, float4x4) -> Void) {
                var n = 1
                while look.parts["\(name)~\(n)"] != nil { n += 1 }
                let pick = Int(UInt32(truncatingIfNeeded: (m.id &* 2_654_435_761) ^ (name.utf8.reduce(0) { $0 &* 31 &+ Int($1) })) % UInt32(n))
                self.addPiece(look, m, pick == 0 ? name : "\(name)~\(pick)", frame, side: side, put)
            }
            addPiece(look, m, "pelvis", p.pelvis, put)
            addPiece(look, m, "torso", p.torso, put)
            for i in 0..<2 {
                addPiece(look, m, "thigh", p.thigh[i], side: i, put)
                addPiece(look, m, "shin", p.shin[i], side: i, put)
                addPiece(look, m, "foot", p.foot[i], side: i, put)
            }
            addPiece(look, m, "upper_arm_r", p.armR, put)
            addPiece(look, m, "upper_arm_l", p.armL, side: 1, put)
            addPiece(look, m, "forearm_r", p.fore[0], put)
            addPiece(look, m, "forearm_l", p.fore[1], side: 1, put)
            for c in 0..<3 { addPiece(look, m, "claw", p.claws[c], put) }
            addPiece(look, m, "vines_front", p.tabard, put)
            addPiece(look, m, "vines_back", p.cape, put)
            if m.seeker.rock != 0 { addPiece(look, m, m.seeker.rock == 2 ? "rock_b" : "rock", p.spear, put) }
            hatch = addSeekerCab(look, m, p, put)
        } else {
            // The parts not made yet: blocks the size of them.
            func block(_ frame: float4x4, _ centre: float3, _ size: float3) {
                put(unitCube, frame * float4x4(translation: centre * k) * float4x4(scale: size * k) * float4x4(translation: float3(0, 0, -0.5)))
            }
            block(p.pelvis, float3(0, 0.1, 0.3), float3(1.5, 0.7, 0.7))
            block(p.torso, float3(0, 1.1, 0.5), float3(2.6, 2.0, 1.2))
            block(p.torso, float3(0, 2.2, -0.2), float3(0.9, 0.9, 0.9))
            for i in 0..<2 {
                block(p.thigh[i], float3(0, -0.78, 0.3), float3(0.7, 1.55, 0.6))
                block(p.shin[i], float3(0, -0.8, 0.3), float3(0.6, 1.6, 0.6))
                block(p.foot[i], float3(0, -0.2, -0.3), float3(0.7, 0.35, 1.3))
                block(i == 0 ? p.armR : p.armL, float3(0, -0.75, 0.3), float3(0.6, 1.5, 0.6))
                block(p.fore[i], float3(0, -0.8, 0.25), float3(0.5, 1.5, 0.5))
            }
            for c in 0..<3 { block(p.claws[c], float3(0, -0.55, 0.1), float3(0.15, 1.1, 0.2)) }
            block(p.tabard, float3(0, -1.2, 0.05), float3(1.8, 2.4, 0.1))
            block(p.cape, float3(0, -2.2, 0.05), float3(3.0, 4.4, 0.1))
            if m.seeker.rock != 0 { block(p.spear, float3(0, 0, 0.6), float3(1.2, 1.0, 1.2)) }
        }
        // Its eyes: two red lights through the vines.
        if !m.wrecked && !Presenter.seekerEyesDark {
            let glow = 0.85 + 0.15 * sin(f.time * 2.3 + Float(m.id))
            let face = hatch ?? Game.seekerHatchFrame(p, angle: 0)
            // (Not in its own pilot's view: they look out between them, and the flashes would fill it.)
            for side: Float in [-1, 1] where glassHidden != m.id {
                // (Just in front of each lens, as the face is turned.)
                let eye = face.transformPoint((Mech.seekerEye(side) - Mech.seekerHinge + float3(0, 0, -0.01)) * k)
                addFlash(to: &f.particles, at: eye, size: 0.9, right: right, up: up, color: float4(6, 0.35, 0.2, 0) * glow)
            }
            // (Nor their light, which would flood the cab red from in front: the pilot's displays light it.)
            if glassHidden != m.id {
                f.lights.append(DynamicLight(position: face.transformPoint((float3(0, 2.1, -1.1) - Mech.seekerHinge) * k), radius: 9,
                                             color: float3(5, 0.3, 0.2) * glow))
            }
        }
        addSeekerTrail(f, m, put: put)
        addSeekerGrasp(f, m, p, put: put, right: right, up: up)
        // The debris lying about to pick up: drawn once, with the first SEEKER.
        if m === game.mechs.first(where: { $0.isSeeker }) { addSeekerLumps(f, m, put: put) }
    }

    /// The pieces of debris lying about that a SEEKER can pick up (`Game.dropLump`), half sunk where they fell.
    func addSeekerLumps(_ f: RenderFrame, _ m: Mech, put: (Model, float4x4) -> Void) {
        let k = Mech.size
        for l in game.collapse.lumps where length(l.at - f.eye) < 300 && game.time - l.born < Mech.lumpLife {
            let frame = float4x4(translation: l.at + float3(0, 0.3 * k, 0)) * float4x4(rotationY: l.turn) * float4x4(rotationX: 0.3)
            if let look = seekerLook {
                addPiece(look, m, l.brick ? "rock_b" : "rock", frame, put)
            } else {
                put(unitCube, frame * float4x4(scale: float3(1.2, 0.8, 1.2) * k) * float4x4(translation: float3(0, 0, -0.5)))
            }
        }
    }

    /// Its trail: patches of black vines on the ground where it walked, sinking away as they die.
    func addSeekerTrail(_ f: RenderFrame, _ m: Mech, put: (Model, float4x4) -> Void) {
        guard let part = seekerLook?.parts["trail"], !m.seeker.trail.isEmpty else { return }
        let eye = f.eye
        for patch in m.seeker.trail where length(patch.at - eye) < 260 {
            let age = game.time - patch.born
            // Growing out as it is laid, withering away at the end.
            let grow = saturate(age / 0.8), wither = saturate((Mech.trailLife - age) / 2.5)
            let s = patch.size * (0.4 + 0.6 * grow) * (0.5 + 0.5 * wither)
            let frame = float4x4(translation: patch.at + float3(0, 0.03 - 0.12 * (1 - wither), 0)) * float4x4(rotationY: patch.turn)
                * float4x4(scale: float3(s, 1, s))
            put(part.model, part.matrix(frame))
        }
    }

    /// Whoever its grasp holds: a vine from the ground at its feet out to each, wound round them.
    func addSeekerGrasp(_ f: RenderFrame, _ m: Mech, _ p: Mech.Pose, put: (Model, float4x4) -> Void, right: float3, up: float3) {
        guard m.seeker.graspT > 0 else { return }
        let look = seekerLook
        let k = Mech.size
        // Out of the ground just in front of its feet.
        let fwd = float3(-sin(m.yaw), 0, -cos(m.yaw))
        var root = m.shownPos + fwd * (0.8 * k)
        root.y = game.world.groundHeight(at: root, radius: 0.5)
        let rise = saturate(m.seeker.graspUp > 0 ? m.seeker.graspUp / Mech.graspGrow : 1)
        func vine(to target: float3, thick: Float) {
            let d = target - root
            let len = length(d)
            guard len > 0.5 else { return }
            let reach = len * rise
            let y = d / len
            let side = normalize(cross(y, abs(y.y) > 0.95 ? float3(1, 0, 0) : float3(0, 1, 0)))
            let z = cross(side, y)
            let frame = float4x4(columns: (float4(side * thick, 0), float4(y * (reach / (10 * k)), 0), float4(z * thick, 0), float4(root, 1)))
            if let part = look?.parts["tendril"] {
                put(part.model, frame * float4x4(scale: float3(repeating: k)) * float4x4(translation: -part.pivot))
            } else {
                put(unitCube, frame * float4x4(translation: float3(0, 5 * k, 0)) * float4x4(scale: float3(0.4, 10 * k, 0.4)) * float4x4(translation: float3(0, 0, -0.5)))
            }
        }
        for id in m.seeker.held {
            guard let v = game.soldier(id), v.alive else { continue }
            vine(to: v.pos + float3(0, 0.9, 0), thick: 1)
            guard rise >= 1 else { continue }
            if let part = look?.parts["coil"] {
                let wobble = float4x4(rotationY: f.time * 0.6 + Float(id))
                put(part.model, float4x4(translation: v.pos) * wobble * float4x4(scale: float3(repeating: k)) * float4x4(translation: -part.pivot))
            }
        }
        for id in m.seeker.heldMechs {
            guard let o = game.mech(id) else { continue }
            for i in 0..<2 {
                let shin = game.drawnPose(of: o).shin[i]
                vine(to: shin.transformPoint(float3(0, -0.5 * k, 0)), thick: 2.4)
            }
        }
    }
}
