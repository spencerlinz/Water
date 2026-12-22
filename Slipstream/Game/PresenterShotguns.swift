import Foundation
import Metal
import simd

// The shotguns' moving parts in first person (the R-12's pump worked, the HOWDAH's barrels tipped down to load, shells
// in hand), and what the gunsmith hangs on a gun beside its sight, drawn on it (`Attachments.swift`): the underbarrel
// launcher, the light and the laser; the light's lens lit and its cone thrown, the laser's beam and dot.

/// Where the R-12's or the HOWDAH's moving parts are, and the off hand with them: worked out from the soldier's reload
/// and the time since the last shot. Weapon space throughout.
struct ShotgunView {
    /// How far into its reload pose the gun is held, 0 to 1.
    var pose: Float = 0
    /// How far back the pump's forend is, in metres.
    var forend: Float = 0
    /// How far the HOWDAH's barrels are tipped down, 0 (shut) to 1 (open, `barrelsOpen`).
    var barrels: Float = 0
    /// Shells in hand or on their way out: where each one's base is and the way it points (base to crimp).
    var shells: [(base: float3, dir: float3, inBarrels: Bool)] = []
    /// The off hand away from its hold, and where it goes.
    var hand: Float = 0
    var handAt: float3 = .zero

    /// The gun held to load it: moved (right, up, back) and turned, as `MagazineReload.pose`. The R-12 rolled over to
    /// show its loading port under the receiver; the HOWDAH's muzzle tipped up, its open chambers toward the eye.
    static let pumpPose: [Float] = [-0.05, 0.05, 0.05, 0.12, 0.6, 0.45]
    static let pistolPose: [Float] = [-0.03, 0.05, 0.03, 0.32, 0.3, 0.25]

    /// The pump's travel, and the HOWDAH's hinge and how far its barrels tip (the model's own, `Tools/build_shotguns.py`).
    static let forendTravel: Float = 0.09
    static let hinge = float3(0.1506, 0.0387, 0)
    static let barrelsOpen: Float = -40 * .pi / 180
    /// The HOWDAH's chamber mouths, barrels shut, and the R-12's loading port.
    static let chambers = [float3(0.0986, 0.0627, -0.0118), float3(0.0986, 0.0627, 0.0118)]
    static let loadingPort = float3(0.1476, 0.0515, 0)
    /// A shell's length, and where a spare one is taken from: down at the belt, out of sight.
    static let shellLength: Float = 0.07
    static let pouch = float3(-0.05, -0.22, -0.08)

    /// The barrels' turn about the hinge, as far down as `open` (0 to 1) says.
    static func barrelsMatrix(_ open: Float) -> float4x4 {
        float4x4(translation: hinge) * float4x4(rotationZ: barrelsOpen * open) * float4x4(translation: -hinge)
    }

    /// The moving part's own matrix in weapon space: the pump's forend slid back, or the barrels tipped down.
    var partMatrix: float4x4 {
        barrels > 0 ? ShotgunView.barrelsMatrix(barrels) : float4x4(translation: float3(-forend, 0, 0))
    }

    /// Back fast, a moment there, forward again.
    static func rack(_ u: Float) -> Float {
        u < 0.5 ? smoothstep(0, 0.42, u) : 1 - smoothstep(0.58, 1, u)
    }

    static func at(_ s: Soldier, _ w: WeaponDef) -> ShotgunView? {
        switch w.kind {
        case .pumpShotgun: return pump(s, w)
        case .pistolShotgun: return s.reloadT > 0 ? pistol(s) : nil
        default: return nil
        }
    }

    private static func pump(_ s: Soldier, _ w: WeaponDef) -> ShotgunView {
        var v = ShotgunView()
        let r = s.reloadT
        if r > 0 {
            let t = s.singleLoadTiming
            let left = Float(s.singleLoadCount)
            if r <= t.close {
                // Racked to chamber one, and the gun back up.
                let u = 1 - r / t.close
                v.forend = rack(u) * forendTravel
                v.pose = 1 - smoothstep(0.4, 1, u)
            } else if r <= t.close + left * t.round {
                // A shell from the belt, up to the port, and thumbed in forward past the lifter.
                let k = ((r - t.close) / t.round).rounded(.up)
                let u = (t.close + k * t.round - r) / t.round
                let down = smoothstep(0, 0.3, u), up = smoothstep(0.32, 0.66, u), push = smoothstep(0.68, 0.92, u)
                let ready = loadingPort + float3(-0.075, -0.03, 0)
                var base = simd_mix(loadingPort + float3(-0.06, -0.01, 0), pouch, float3(repeating: down))
                base = simd_mix(base, ready, float3(repeating: up))
                base = simd_mix(base, loadingPort + float3(0.01, 0.004, 0), float3(repeating: push))
                if u > 0.28 && u < 0.95 { v.shells = [(base, float3(1, 0, 0), false)] }
                v.pose = 1
                v.hand = 1
                v.handAt = base
            } else {
                // The hand off the pump and down under the receiver.
                let u = saturate(1 - (r - t.close - left * t.round) / t.open)
                v.pose = smoothstep(0, 0.6, u)
                v.hand = smoothstep(0.2, 0.7, u)
                v.handAt = loadingPort + float3(-0.06, -0.01, 0)
            }
            return v
        }
        // Worked after a shot, once the kick has settled.
        guard s.cooldown > 0, w.interval > 0 else { return v }
        let u = ((1 - s.cooldown / w.interval) - Shotguns.pumpRackStart) / (Shotguns.pumpRackEnd - Shotguns.pumpRackStart)
        if u > 0 && u < 1 { v.forend = rack(u) * forendTravel }
        return v
    }

    private static func pistol(_ s: Soldier) -> ShotgunView {
        var v = ShotgunView()
        let r = s.reloadT
        let t = s.singleLoadTiming
        let left = Float(s.singleLoadCount)
        let loaded = Swift.min(s.mag[s.slot], chambers.count)
        // Whatever is still in a chamber stays there, seated, while the barrels are down.
        let seated = { (n: Int) in (0..<n).map { (chambers[$0], float3(1, 0, 0), true) } }
        if r > t.close + left * t.round {
            // The lever pushed over, the barrels let fall, and the extractor throwing the spent hulls out behind.
            let u = saturate(1 - (r - t.close - left * t.round) / t.open)
            v.pose = smoothstep(0, 0.35, u)
            v.barrels = smoothstep(0.1, 0.45, u)
            v.shells = seated(loaded)
            if u > 0.42 && u < 0.85 {
                let e = (u - 0.42) / 0.43
                for c in chambers[loaded...] {
                    let out = float3(-0.025 - 0.12 * e * e, -0.18 * e * e, c.z * 2 * e)
                    v.shells.append((c + float3(-shellLength * 0.25, 0, 0) + out, float3(1, 0, 0), true))
                }
            }
            // The off hand away to the belt for the first shell.
            v.hand = smoothstep(0.55, 1, u)
            v.handAt = pouch
        } else if r > t.close {
            // One shell from the belt, up to the next empty chamber and pushed home; the hand back down for the next.
            let k = ((r - t.close) / t.round).rounded(.up)
            let u = (t.close + k * t.round - r) / t.round
            let c = chambers[Swift.min(loaded, chambers.count - 1)]
            let up = smoothstep(0.08, 0.55, u), push = smoothstep(0.55, 0.78, u)
            let start = c + float3(-shellLength - 0.05, 0, 0)
            let from = barrelsMatrix(1).inverse.transformPoint(pouch + float3(0, 0, c.z * 2))
            let base = simd_mix(simd_mix(from, start, float3(repeating: up)), c, float3(repeating: push))
            v.pose = 1
            v.barrels = 1
            v.shells = seated(loaded)
            if u < 0.97 { v.shells.append((base, float3(1, 0, 0), true)) }
            v.hand = 1
            let held = barrelsMatrix(1).transformPoint(base * float3(1, 1, 0) + float3(-shellLength * 0.6, 0, 0))
            v.handAt = u < 0.8 ? held : simd_mix(held, pouch, float3(repeating: smoothstep(0.8, 1, u)))
        } else {
            // Up under the barrels and flicked shut, and the gun back up to the eye.
            let u = saturate(1 - r / t.close)
            v.barrels = 1 - smoothstep(0.1, 0.5, u)
            v.pose = 1 - smoothstep(0.45, 1, u)
            v.shells = v.barrels > 0 ? seated(loaded) : []
            v.hand = 1 - smoothstep(0.55, 0.95, u)
            v.handAt = hinge + float3(0.06, -0.02, 0)
        }
        return v
    }

    /// The off hand on a shell in hand: palm up under it, the thumb along it to push it home.
    var hold: WeaponDef.Hold {
        WeaponDef.Hold(center: handAt + float3(-0.02, -0.018, -0.012), fingers: float3(0.35, 0.25, 0.9), thumb: float3(0.95, 0.15, -0.25),
                       shape: .onThickGrip)
    }
}

extension Presenter {
    /// The off hand on the underbarrel launcher's tube when one is fitted, or riding back with the R-12's pump: in
    /// weapon space, for `holdWeapon`'s `leftOverride`. Nil to keep it on the handguard.
    func supportOverride(_ w: WeaponDef, _ mods: GunMods, forend: Float) -> (hold: WeaponDef.Hold, weight: Float)? {
        let under = w.grip.left
        if mods.hasLauncher(on: w), let mount = w.launcherMount {
            let ride = mount.onForend ? float3(-forend, 0, 0) : .zero
            let at = w.mountMatrix(mount).transformPoint(WeaponDef.launcherHold) + ride
            return (WeaponDef.Hold(center: at + float3(0, -0.004, 0), fingers: under.fingers, thumb: under.thumb, shape: under.shape), 1)
        }
        guard forend > 0.0005 else { return nil }
        if let fit = fittedGrips[w.kind.rawValue] {
            return (WeaponDef.Hold(center: .zero, fingers: under.fingers, thumb: under.thumb, shape: under.shape,
                                   fitted: fit.left.shifted(float3(-forend, 0, 0))), 1)
        }
        return (WeaponDef.Hold(center: w.support + under.center + float3(-forend, 0, 0), fingers: under.fingers, thumb: under.thumb,
                               shape: under.shape), 1)
    }

    /// The attachments on a gun, drawn where `weapon` takes weapon space. `part` is the gun's moving part's own matrix
    /// (the R-12's forend, the HOWDAH's barrels), which what is clamped to it rides with.
    func attachmentItems(_ w: WeaponDef, _ mods: GunMods, at weapon: float4x4, baked: float4, part: float4x4 = .identity) -> [DrawItem] {
        var items: [DrawItem] = []
        func add(_ name: String, _ mount: AttachmentMount, foot: float3, rides: Bool) {
            let model = renderer.models.model(name)
            items.append(DrawItem(model: model, matrix: weapon * (rides ? part : .identity) * w.mountMatrix(mount) * float4x4(translation: -foot),
                                  baked: baked))
        }
        if mods.hasLauncher(on: w), let m = w.launcherMount { add(WeaponDef.launcherModel, m, foot: WeaponDef.launcherFoot, rides: m.onForend) }
        if mods.hasLight(on: w), let m = w.lightMount { add(w.lightModel, m, foot: w.lightFoot, rides: w.kind == .pistolShotgun) }
        if mods.hasLaser(on: w), let m = w.laserMount { add(WeaponDef.laserModel, m, foot: WeaponDef.laserFoot, rides: false) }
        return items
    }

    /// The light's lens and the way it shines, in the space `weapon` takes weapon space to; nil without one on.
    func lightLens(_ w: WeaponDef, _ mods: GunMods, at weapon: float4x4, part: float4x4 = .identity) -> (at: float3, dir: float3)? {
        guard mods.lightShining(on: w), let m = w.lightMount else { return nil }
        let place = weapon * (w.kind == .pistolShotgun ? part : .identity) * w.mountMatrix(m)
        return (place.transformPoint(w.lightLens), normalize(place.transformDir(float3(1, 0, 0))))
    }

    /// A gun's light on and its laser, for anyone holding one: the lens lit and its cone thrown into the world; the laser's
    /// dot where the shots go and a faint beam out to it. `eye` and `aim` are where the soldier looks from and the
    /// way; `firstPerson` puts the lens and the beam's start in the view model's pass.
    func addGunLights(_ f: RenderFrame, _ w: WeaponDef, _ mods: GunMods, at weapon: float4x4, part: float4x4 = .identity,
                      eye: float3, aim: float3, firstPerson: Bool) {
        let camRight = float3(view: f.yaw, axis: 0, pitch: f.pitch), camUp = float3(view: f.yaw, axis: 1, pitch: f.pitch)
        if let lens = lightLens(w, mods, at: weapon, part: part) {
            // Seen from in front, the lens is a hot white disc; from the side, only a rim of it.
            let toEye = normalize(f.eye - lens.at)
            let facing = firstPerson ? 0.15 : saturate(dot(toEye, lens.dir))
            let glow = 0.02 + 0.05 * facing * facing
            let size: Float = w.isHandgun ? 0.016 : 0.02
            if firstPerson {
                addFlash(to: &f.vmParticles, at: lens.at + lens.dir * 0.002, size: size, right: camRight, up: camUp, color: float4(6, 6, 5.5, 0))
            } else {
                addFlash(to: &f.particles, at: lens.at + lens.dir * 0.004, size: size * (1 + 6 * facing * facing), right: camRight, up: camUp,
                         color: float4(14, 13.5, 12, 0) * (glow / 0.07))
            }
            // Your own lights the way you look (where the shots go); anyone else's, the way their gun points.
            let from = firstPerson ? eye + aim * 0.8 - float3(0, 0.06, 0) : lens.at
            f.torches.append(SpotLight(position: from, direction: firstPerson ? aim : lens.dir, range: Attachments.lightRange,
                                       color: Attachments.lightColor, cosOuter: Attachments.lightOuter, cosInner: Attachments.lightInner))
        }
        guard mods.hasLaser(on: w), let m = w.laserMount else { return }
        let place = weapon * w.mountMatrix(m)
        let emitter = place.transformPoint(WeaponDef.laserEmitter)
        // In first person the gun is drawn in a pass of its own with a narrower field of view (`Renderer`, `vmFovY`): the
        // beam starts at the world point seen exactly where the emitter is on screen, and the gun, drawn over the world,
        // hides it where the gun is in front. The barrel's way is taken the same way, from a point a metre down it.
        let start = firstPerson ? onScreenLikeTheGun(emitter, f) : emitter
        let ahead = emitter + normalize(place.transformDir(float3(1, 0, 0)))
        let barrel = normalize((firstPerson ? onScreenLikeTheGun(ahead, f) : ahead) - start)
        // With the gun up, the dot is where the shots go. Turned away from that (run, reloaded, drawn, put away), the
        // beam goes straight out of the barrel instead, so it never bends from the gun to the sights: a few degrees
        // off (a gun held at the hip) still aims at the shots, past `laserFollowsBarrel` it is all the barrel's.
        var spot = game.world.raycast(origin: eye, dir: aim, maxT: Attachments.laserRange).map { $0.position + $0.normal * 0.01 }
        let toShots = normalize((spot ?? eye + aim * Attachments.laserRange) - start)
        let follow = smoothstep(Attachments.laserFollowsBarrel.x, Attachments.laserFollowsBarrel.y, acos(simd_clamp(dot(barrel, toShots), -1, 1)))
        laserOff = (acos(simd_clamp(dot(barrel, toShots), -1, 1)), follow)
        if follow > 0 {
            let way = normalize(toShots + (barrel - toShots) * follow)
            spot = game.world.raycast(origin: start, dir: way, maxT: Attachments.laserRange).map { $0.position + $0.normal * 0.01 }
            if spot == nil {
                addLaserBeam(to: &f.particles, from: start, to: start + way * Attachments.laserRange, width: firstPerson ? 0.0011 : 0.003, eye: f.eye,
                             color: float4(Attachments.laserColor * (firstPerson ? 1.4 : 0.9), 0))
                return
            }
        }
        let end = spot ?? eye + aim * Attachments.laserRange
        let far = length(end - f.eye)
        // The dot, where it lands on something (into the open sky the beam just goes on).
        if spot != nil {
            addFlash(to: &f.particles, at: end, size: 0.008 + far * 0.0016, right: camRight, up: camUp, color: float4(Attachments.laserColor * 9, 0))
            addFlash(to: &f.particles, at: end, size: 0.03 + far * 0.004, right: camRight, up: camUp, color: float4(Attachments.laserColor * 0.8, 0))
        }
        // The beam, from the emitter all the way to the dot (or out into the sky).
        addLaserBeam(to: &f.particles, from: start, to: end, width: firstPerson ? 0.0011 : 0.003, eye: f.eye,
                     color: float4(Attachments.laserColor * (firstPerson ? 1.4 : 0.9), 0))
    }

    /// The world point seen at the same place on screen as `p` drawn in the view model's pass: as far in front of the eye,
    /// its offset from the middle of the view scaled from the view model's field of view to the world's.
    func onScreenLikeTheGun(_ p: float3, _ f: RenderFrame) -> float3 {
        let forward = viewForward(yaw: f.yaw, pitch: f.pitch)
        let d = p - f.eye
        let along = dot(d, forward)
        let k = tan(f.fovY * 0.5) / tan(f.vmFovY * 0.5)
        return f.eye + forward * along + (d - forward * along) * k
    }

    /// A laser's beam from `a` to `b`, in pieces each wider with its distance from the eye, so that however far it
    /// goes it stays a fine line on screen (about a pixel) rather than fading to nothing.
    func addLaserBeam(to list: inout [ParticleVertex], from a: float3, to b: float3, width: Float, eye: float3, color: float4) {
        let len = length(b - a)
        guard len > 0.01 else { return }
        // Pieces in a growing series: short near the gun, long far off.
        var t: Float = 0
        var step = Swift.min(0.25, len)
        while t < len {
            let t1 = Swift.min(len, t + step)
            let p0 = a + (b - a) * (t / len), p1 = a + (b - a) * (t1 / len)
            let far = length((p0 + p1) * 0.5 - eye)
            addBeam(to: &list, from: p0, to: p1, width: Swift.max(width, far * 0.0006), eye: eye, color: color, solid: true)
            t = t1
            step *= 1.6
        }
    }

    /// A thin glowing line from `a` to `b`, turned to face the eye (the tracer's shading).
    /// `solid` draws it at full strength end to end, without the tracer's fade-in at its tail (a laser's pieces).
    func addBeam(to list: inout [ParticleVertex], from a: float3, to b: float3, width: Float, eye: float3, color: float4, solid: Bool = false) {
        let d = b - a
        let len = length(d)
        guard len > 0.01 else { return }
        var side = cross(d / len, eye - a)
        guard length(side) > 1e-4 else { return }
        side = normalize(side) * width
        func v(_ p: float3, _ u: Float, _ w: Float) -> ParticleVertex {
            ParticleVertex(px: p.x, py: p.y, pz: p.z, u: u, v: w, mode: 1, r: color.x, g: color.y, b: color.z, a: color.w)
        }
        let u0: Float = solid ? 1 : 0
        let p0 = v(a + side, u0, 0), p1 = v(b + side, 1, 0), p2 = v(b - side, 1, 1), p3 = v(a - side, u0, 1)
        list.append(contentsOf: [p0, p1, p2, p0, p2, p3])
    }

    /// A shotgun shell drawn with its base at `base`, pointing along `dir` (in the space `at` takes weapon space to).
    func shellItem(base: float3, dir: float3, at: float4x4, baked: float4) -> DrawItem {
        let model = renderer.models.model("shotgun_shell")
        let x = normalize(dir)
        let y = abs(x.y) > 0.9 ? float3(1, 0, 0) : normalize(float3(0, 1, 0) - x * x.y)
        let z = cross(x, y)
        let turn = float4x4(columns: (float4(x, 0), float4(y, 0), float4(z, 0), float4(0, 0, 0, 1)))
        // The model stands with its middle at the origin and its lowest point at y = 0: its axis is a radius up.
        let length = model.bounds.max.x - model.bounds.min.x, radius = (model.bounds.max.y - model.bounds.min.y) * 0.5
        return DrawItem(model: model, matrix: at * float4x4(translation: base) * turn * float4x4(translation: float3(length * 0.5, -radius, 0)),
                        baked: baked)
    }
}
