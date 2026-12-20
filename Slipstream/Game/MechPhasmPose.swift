import simd

// How PHASM stands, runs, crawls and clings (`MechPhasm.swift`), the same on every Mac from what is synced.
//
// Upright it walks on its two long legs as the other mechs do (`Mech.bipedPose`), the hull turned to the aim; its
// upper arms folded tight against its back, the lower left hanging long and swinging with the stride (wound back to
// throw a grenade), the lower right held out at the aim with the pistol, kicking up with each shot.
//
// Low (insect mode, a slide), it lies along the surface it holds, whichever way that faces: hips and chest low over
// it, the head up looking where it goes, the two legs splayed back and the three arms but the gun arm reaching out
// ahead and to the sides. Crawling, they step in two sets (the upper left arm and the left leg; the upper right, the
// lower left and the right leg), each limb down for most of its cycle, as an insect's. On a client and in the game
// alike each limb's end is put down onto the surface under it (`Game.phasmPlant`). Between upright and low it eases,
// joint by joint.

extension Mech {
    // MARK: upright

    /// Over the legs its walk gave: the hull, head and four arms, and the pistol.
    func phasmUpperBody(_ p: inout Pose, lean: Float, bend: Float, settle: Float, twist: Float, upright: Float) {
        let sp = spec
        p.torso = p.pelvis * float4x4(translation: float3(0, sp.waist, 0)) * float4x4(rotationZ: -upright)
            * float4x4(rotationY: yaw - legYaw + twist) * float4x4(rotationX: -lean - bend)
        var ph = PhasmPose()
        let aimPitch = simd_clamp(pitch, -0.95, 0.75)
        let aim = viewForward(yaw: yaw, pitch: aimPitch)
        let t = p.torso
        let right = normalize(t.transformDir(float3(1, 0, 0)))
        ph.head = t * float4x4(translation: Mech.phasmNeck * Mech.size) * float4x4(rotationX: (aimPitch + lean) * 0.6)
        let reach = Mech.phasmUpperArm + Mech.phasmForearm
        let moving = saturate(speed / spec.walkSpeed)
        let up = normalize(t.transformDir(float3(0, 1, 0)))
        let upAim = normalize(up - aim * dot(up, aim) + float3(0, 1e-4, 0))
        // The revolver in both lower hands: before the chest at the hip, or up at the eye aimed down its sights, the
        // rear sight just under the eye on the line of the aim. Kicking back and up with each shot.
        let kick = phasm.kick
        let a = phasm.ads * phasm.ads * (3 - 2 * phasm.ads)
        // (Low enough that its top stays under its pilot's view ahead from the cab, `Mech.phasmCabEye`: the bigger the
        // gun, the lower.)
        let hip = t.transformPoint(float3(0.05, 0.135 - 0.36 * (pistolSize - 1), -0.1) * Mech.size) + aim * (reach * (0.74 - 0.1 * kick)) + up * (0.25 * kick)
        let eye = t.transformPoint(sp.cockpit)
        let sight = phasmOnGun(Mech.phasmSightRear)
        let atEye = eye + aim * (Mech.phasmSightFromEye - 0.05 * Mech.size + sight.z - 0.08 * Mech.size * kick)
            - upAim * (sight.y - 0.06 * Mech.size + 0.03 * Mech.size) + upAim * (0.12 * Mech.size * kick)
        let gunWrist = hip + (atEye - hip) * a
        func arm(_ i: Int, _ w: float3, _ pole: float3) {
            let s = t.transformPoint(Mech.phasmShoulders[i] * Mech.size)
            let r = Mech.phasmArm(shoulder: s, wrist: w, pole: pole, right: right)
            ph.shoulder[i] = s
            ph.elbow[i] = r.elbow
            ph.wrist[i] = r.wrist
            ph.upper[i] = r.upper
            ph.fore[i] = r.fore
            ph.pole[i] = pole
        }
        // Folded tight against the back: the elbow down behind, the claws back up by the shoulder.
        for i in 0..<2 {
            let side: Float = i % 2 == 0 ? -1 : 1
            arm(i, t.transformPoint((Mech.phasmShoulders[i] + float3(side * 0.03, -0.05, 0.17)) * Mech.size),
                t.transformDir(float3(side * 0.18, -1, 0.42)))
        }
        // The gun hand, and the gun in it.
        arm(3, gunWrist, t.transformDir(float3(0.55, -1, 0.3)))
        // Aimed down the sights it holds the gun under its eye, off the line down the middle of its pilot's view: turned
        // a little, so that the sights' line runs onto the mark there (a second pass, for the sights sit over the wrist
        // it turns about). Steadier in both hands up at the eye: the muzzle flips half as far.
        var gunAim = aim
        if a > 0.01 {
            let mark = Mech.viewPivot(of: self, yaw: yaw) + viewForward(yaw: yaw, pitch: pitch) * phasm.aimDist
            var d = aim
            for _ in 0..<2 { d = normalize(mark - phasmGun(wrist: ph.wrist[3], aim: d, up: up, flip: 0).transformPoint(sight)) }
            if dot(d, aim) > cos(0.5) { gunAim = normalize(aim + (d - aim) * a) }
        }
        ph.gun = phasmGun(wrist: ph.wrist[3], aim: gunAim, up: up, flip: Mech.phasmFlip * kick * (1 - 0.5 * a))
        // The other lower hand under the gun hand's fist, but to throw: wound back, thrown, and back onto the gun.
        do {
            let k = Swift.max(phasm.throwT > 0 ? 1 - phasm.throwT / Mech.clusterWindup : 0, phasm.grenadeRaise * 0.75)
            let follow = saturate((phasm.throwCool - (Mech.clusterGap - 0.35)) / 0.35)
            let s = t.transformPoint(Mech.phasmShoulders[2] * Mech.size)
            let swing = sin(stride) * 0.4 * moving
            let hang = normalize(t.transformDir(float3(-0.14, -cos(swing), -sin(swing) - 0.1)))
            let wound = normalize(t.transformDir(float3(-0.25, 0.55, 0.8)))
            var d = normalize(hang + (wound - hang) * (k * k * (3 - 2 * k)))
            if follow > 0 { d = normalize(d + (aim - d) * follow) }
            let thrown = s + d * reach * (k > 0 ? 0.72 : 0.92)
            let held = ph.gun.transformPoint(Mech.phasmSupport)
            let busy = Swift.max(saturate(k * 3), saturate(phasm.throwCool / Mech.clusterGap))
            let b = busy * busy * (3 - 2 * busy)
            let w = held + (thrown - held) * b
            let pole = normalize(t.transformDir(float3(-0.6, -1, 0.15)) * (1 - b) + t.transformDir(float3(-0.3, k > 0 ? -1 : 0.1, 1)) * b)
            arm(2, w, pole)
        }
        p.phasm = ph
        p.armL = ph.upper[2]
        p.armR = ph.upper[3]
    }

    /// The pistol at its grip in the lower right hand, its barrel on `aim` (kicked up with a shot).
    func phasmGun(wrist w: float3, aim: float3, up: float3, flip: Float? = nil) -> float4x4 {
        let across = normalize(cross(aim, abs(dot(aim, up)) > 0.98 ? float3(1, 0, 0) : up))
        let lift = simd_quatf(angle: flip ?? Mech.phasmFlip * phasm.kick, axis: across)
        let d = normalize(lift.act(aim))
        let z = -d
        var y = up - d * dot(up, d)
        y = length(y) > 1e-3 ? normalize(y) : normalize(cross(z, across))
        let x = cross(y, z)
        let grip = w + d * (0.05 * Mech.size) - y * (0.06 * Mech.size)
        return float4x4(columns: (float4(x, 0), float4(y, 0), float4(z, 0), float4(grip, 1)))
    }

    /// An arm from its shoulder to its wrist, the elbow bent toward `pole`: its two frames and where its joints are.
    static func phasmArm(shoulder s: float3, wrist w: float3, pole: float3, right: float3)
        -> (upper: float4x4, fore: float4x4, elbow: float3, wrist: float3) {
        var w2 = w
        let reach = phasmUpperArm + phasmForearm - 0.02 * size
        if length(w - s) > reach { w2 = s + normalize(w - s) * reach }
        let e = knee(hip: s, ankle: w2, forward: pole, thigh: phasmUpperArm, shin: phasmForearm)
        return (bone(from: s, to: e, right: right), bone(from: e, to: w2, right: right), e, w2)
    }

    // MARK: low

    /// Down on its limbs over the surface it holds (`phasm.shownNormal`), as far into its crawl as its stride is, or flat
    /// in a slide. `probe` finds the surface under each limb (nil: a flat one).
    func phasmLowPose(probe: ((float3, float3, Float) -> (t: Float, n: float3)?)?) -> Pose {
        var p = Pose()
        let sp = spec
        let base = shownPos
        let n = phasm.shownNormal
        let f = Game.tangent(phasm.heading, n)
        let r = normalize(cross(f, n))
        let sliding = phasm.slideT > 0
        let aimPitch = simd_clamp(pitch, -1.2, 1.2)
        let aim = viewForward(yaw: yaw, pitch: aimPitch)
        // The body along the surface, its chest a little up.
        let hb: Float = sliding ? 0.95 : 1.45
        let up = normalize(f * 0.96 + n * (sliding ? 0.12 : 0.28))
        let back = cross(r, up)
        let hips = base + n * hb - f * (sliding ? 1.4 : 0.9)
        p.pelvis = float4x4(columns: (float4(r, 0), float4(up, 0), float4(back, 0), float4(hips, 1)))
        p.torso = p.pelvis * float4x4(translation: float3(0, sp.waist, 0))
        var ph = PhasmPose()
        let neck = p.torso.transformPoint(Mech.phasmNeck * Mech.size)
        var face = f + Game.tangent(aim, n) * 0.6
        face = length(face) > 1e-3 ? normalize(face) : f
        var hy = n - face * dot(n, face)
        hy = length(hy) > 1e-3 ? normalize(hy) : up
        ph.head = float4x4(columns: (float4(cross(hy, -face), 0), float4(hy, 0), float4(-face, 0), float4(neck, 1)))

        // Where each limb's end comes down round it, and how it steps.
        let v = vel - n * dot(vel, n)
        let spd = length(v)
        let along = spd > 0.3 ? v / spd : float3.zero
        let stepLen = sliding ? 0 : Mech.crawlStep * saturate(spd / 3)
        func plant(_ home: float3, offset: Float) -> float3 {
            var at = home
            var lift: Float = 0
            if stepLen > 0 {
                var t = stride / (2 * .pi) + offset
                t -= t.rounded(.down)
                let duty = Mech.crawlDuty
                if t < duty {
                    at += along * (stepLen * (0.5 - t / duty))
                } else {
                    let u = (t - duty) / (1 - duty)
                    at += along * (stepLen * (-0.5 + u))
                    lift = sin(.pi * u) * 0.9
                }
            }
            if let probe, let g = probe(at + n * 1.6, -n, 3.6) { at = at + n * 1.6 - n * g.t }
            return at + n * lift
        }
        // The legs, splayed back, knees up and out.
        for i in 0..<2 {
            let side: Float = i == 0 ? -1 : 1
            let hip = p.pelvis.transformPoint(float3(side * sp.hipHalf, 0, 0))
            let home = sliding ? base + r * (side * 1.5) - f * 3.6 : base + r * (side * 2.6) - f * 2.3
            let foot = plant(home, offset: i == 0 ? 0 : 0.5)
            var a = foot + n * sp.ankle
            let reach = sp.thigh + sp.shin - 0.02 * Mech.size
            if length(a - hip) > reach { a = hip + normalize(a - hip) * reach }
            let pole = normalize(n + r * (side * 0.6) + f * 0.1)
            let knee = Mech.knee(hip: hip, ankle: a, forward: pole, thigh: sp.thigh, shin: sp.shin)
            p.hip[i] = hip
            p.knee[i] = knee
            p.ankle[i] = a
            p.thigh[i] = Mech.bone(from: hip, to: knee, right: r)
            p.shin[i] = Mech.bone(from: knee, to: a, right: r)
            let toes = normalize(r * (side * 0.55) - f * 0.8)
            let heel = normalize(n * dot(toes, n) - toes)
            p.foot[i] = float4x4(columns: (float4(cross(n, heel), 0), float4(n, 0), float4(heel, 0), float4(a, 1)))
            ph.legPole[i] = pole
        }
        // The arms: three reaching out to hold on, the lower right at the aim.
        let reach = Mech.phasmUpperArm + Mech.phasmForearm
        for i in 0..<4 {
            let side: Float = i % 2 == 0 ? -1 : 1
            let s = p.torso.transformPoint(Mech.phasmShoulders[i] * Mech.size)
            var w: float3, pole: float3
            if i == 3 {
                w = s + aim * (reach * (0.8 - 0.1 * phasm.kick)) + n * (0.3 * phasm.kick)
                pole = normalize(r * 0.7 - n * 0.2 + f * -0.3)
            } else {
                let home: float3
                if sliding {
                    home = i < 2 ? base + r * (side * 1.4) + f * 3.4 : base - r * 1.9 + f * 1.4
                } else {
                    home = i < 2 ? base + r * (side * 2.5) + f * 3.9 : base - r * 3.1 + f * 1.0
                }
                var tip = plant(home, offset: i == 0 ? 0 : 0.5)
                // Winding up a throw, the lower left comes off the surface and back.
                if i == 2 && (phasm.throwT > 0 || phasm.grenadeRaise > 0) {
                    let k = Swift.max(phasm.throwT > 0 ? 1 - phasm.throwT / Mech.clusterWindup : 0, phasm.grenadeRaise * 0.75)
                    tip += (s + n * 2.5 - f * 1.5 - tip) * (k * k * (3 - 2 * k))
                }
                // The wrist back from the claws' tips, off the surface a little.
                let to = tip - s
                w = tip + n * 0.35 - (length(to) > 1e-3 ? normalize(to) : f) * Mech.phasmClaw * 0.8
                pole = normalize(n + r * (side * 0.5) - f * 0.2)
            }
            let a = Mech.phasmArm(shoulder: s, wrist: w, pole: pole, right: r)
            ph.shoulder[i] = s
            ph.elbow[i] = a.elbow
            ph.wrist[i] = a.wrist
            ph.upper[i] = a.upper
            ph.fore[i] = a.fore
            ph.pole[i] = pole
        }
        ph.gun = phasmGun(wrist: ph.wrist[3], aim: aim, up: n)
        p.phasm = ph
        p.armL = ph.upper[2]
        p.armR = ph.upper[3]
        return p
    }

    // MARK: all of it

    /// Its pose: upright, low, or between, eased joint by joint; not drawn in a blink's rift. `probe` finds the surface
    /// under a limb (nil: a flat one).
    func phasmPose(ground: (float3) -> Float, soles: (SIMD8<Float>, SIMD8<Float>) -> (land: SIMD8<Float>, top: SIMD8<Float>),
                   probe: ((float3, float3, Float) -> (t: Float, n: float3)?)?) -> Pose {
        let l = phasm.low
        let k = l * l * (3 - 2 * l)
        var p: Pose
        if k > 0.999 {
            p = phasmLowPose(probe: probe)
        } else if k < 0.001 {
            p = bipedPose(ground: ground, soles: soles)
        } else {
            p = Mech.phasmBlend(bipedPose(ground: ground, soles: soles), phasmLowPose(probe: probe), k, spec)
        }
        if phasm.blinkT > 0 { p.phasm?.hidden = true }
        return p
    }

    /// Between two poses, `k` of the way to the second: each frame turned and moved part way, each limb's ends moved
    /// part way and its middle joint found again (so no limb stretches).
    static func phasmBlend(_ a: Pose, _ b: Pose, _ k: Float, _ sp: Spec) -> Pose {
        func mix(_ x: float4x4, _ y: float4x4) -> float4x4 {
            let qx = simd_quatf(float3x3(x.columns.0.xyz, x.columns.1.xyz, x.columns.2.xyz))
            let qy = simd_quatf(float3x3(y.columns.0.xyz, y.columns.1.xyz, y.columns.2.xyz))
            return float4x4(q: simd_slerp(qx, qy, k), t: x.translation + (y.translation - x.translation) * k)
        }
        func lerp3(_ x: float3, _ y: float3) -> float3 { x + (y - x) * k }
        var p = b
        p.pelvis = mix(a.pelvis, b.pelvis)
        p.torso = mix(a.torso, b.torso)
        let right = normalize(p.torso.transformDir(float3(1, 0, 0)))
        for i in 0..<2 {
            let hip = lerp3(a.hip[i], b.hip[i]), ankle = lerp3(a.ankle[i], b.ankle[i])
            let poleA = normalize(a.knee[i] - (a.hip[i] + a.ankle[i]) * 0.5 + float3(0, 1e-4, 0))
            let pole = normalize(lerp3(poleA, b.phasm?.legPole[i] ?? poleA) + float3(0, 1e-4, 0))
            let knee = knee(hip: hip, ankle: ankle, forward: pole, thigh: sp.thigh, shin: sp.shin)
            p.hip[i] = hip
            p.knee[i] = knee
            p.ankle[i] = ankle
            p.thigh[i] = bone(from: hip, to: knee, right: right)
            p.shin[i] = bone(from: knee, to: ankle, right: right)
            p.foot[i] = mix(a.foot[i], b.foot[i])
        }
        if var ph = b.phasm, let pa = a.phasm {
            ph.head = mix(pa.head, ph.head)
            ph.gun = mix(pa.gun, ph.gun)
            for i in 0..<4 {
                let s = lerp3(pa.shoulder[i], ph.shoulder[i]), w = lerp3(pa.wrist[i], ph.wrist[i])
                let pole = normalize(lerp3(pa.pole[i], ph.pole[i]) + float3(0, 1e-4, 0))
                let arm = phasmArm(shoulder: s, wrist: w, pole: pole, right: right)
                ph.shoulder[i] = s
                ph.elbow[i] = arm.elbow
                ph.wrist[i] = arm.wrist
                ph.upper[i] = arm.upper
                ph.fore[i] = arm.fore
                ph.pole[i] = pole
            }
            p.phasm = ph
            p.armL = ph.upper[2]
            p.armR = ph.upper[3]
        }
        return p
    }

    /// Its shape for bullets: capsules round its hull, head, legs and arms, and the pistol, as posed. Nothing in a rift.
    func phasmShapes(_ p: Pose) -> [(a: float3, b: float3, r: Float)] {
        guard let ph = p.phasm, !ph.hidden else { return [] }
        let k = Mech.size
        var out: [(float3, float3, Float)] = [
            (p.pelvis.translation, p.torso.transformPoint(Mech.phasmNeck * k), 0.19 * k),
            (p.pelvis.transformPoint(float3(-0.14, 0, 0) * k), p.pelvis.transformPoint(float3(0.14, 0, 0) * k), 0.1 * k),
            (ph.head.translation, ph.head.transformPoint(float3(0, 0.32, -0.06) * k), 0.13 * k),
            (ph.gun.translation, ph.gun.transformPoint(Mech.phasmMuzzle), 0.1 * k),
        ]
        for i in 0..<2 {
            out.append((p.hip[i], p.knee[i], spec.thighR))
            out.append((p.knee[i], p.ankle[i], spec.shinR))
            out.append((p.ankle[i], p.foot[i].transformPoint(float3(0, -0.06, -0.3) * k), spec.footR))
        }
        for i in 0..<4 {
            out.append((ph.shoulder[i], ph.elbow[i], 0.065 * k))
            out.append((ph.elbow[i], ph.wrist[i], 0.06 * k))
        }
        return out
    }
}

extension Game {
    /// A direction laid along a surface (`phasmTangent`), for the pose, which has no game.
    static func tangent(_ v: float3, _ n: float3) -> float3 {
        let t = v - n * dot(v, n)
        if length(t) > 1e-3 { return normalize(t) }
        let any = abs(n.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0)
        return normalize(any - n * dot(any, n))
    }
}

private extension float4 {
    var xyz: float3 { float3(x, y, z) }
}
