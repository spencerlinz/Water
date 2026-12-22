import Foundation
import simd

// Fire that is only there for the frame it is drawn in: muzzle flashes, and the flames of rockets, thrusters and mechs
// (`FrameEffects`, shaded by `Shaders/Gfx/Effects.msl`). What stays a while is `Effects`'s.

extension Presenter {
    /// How big a gun's flash is, seen by others (metres, half across), and what its tongue of fire is to that.
    private static func flashSize(_ w: WeaponDef) -> (size: Float, tongue: Float) {
        switch w.kind {
        case .fifty: return (0.42, 1.6)
        case .fal: return (0.30, 1.3)
        case .machineGun: return (0.27, 1.3)
        case .marksman: return (0.28, 1.5)
        default: return w.isHandgun ? (0.15, 1.1) : w.kind.isShotgun ? (0.27, 1.9) : (0.22, 1.25)
        }
    }

    /// A shot's own number, the same for as long as its flash lasts, so that it is one flash and not a flicker of them.
    private func shotSeed(_ s: Soldier) -> Float {
        let shot: Float = ((game.time + s.anim.muzzleFlash) * 60).rounded()
        return fract(shot * 0.61803 + Float(s.id % 97) * 0.137)
    }

    /// A gun's flash as others see it: a star of burning gas end on, a tongue of it out along the barrel, and a soft
    /// light round it; and, once a shot, a wisp of smoke and the spent case. `gun` takes the gun's own space (its barrel
    /// along +X) to the world's.
    func addGunFlash(_ f: RenderFrame, _ s: Soldier, _ w: WeaponDef, gun: float4x4, tip: float3) {
        let (size, tongue) = Presenter.flashSize(w)
        let way = normalize(gun.transformDir(float3(1, 0, 0)))
        let seed = shotSeed(s)
        muzzleFire(&f.fxLive.sharp, at: tip, way: way, size: size, tongue: tongue, seed: seed, color: float4(7, 4.6, 2.2, 0), toEye: f.eye - tip)
        guard s.anim.flashSeen != seed else { return }
        s.anim.flashSeen = seed
        guard length_squared(tip - f.eye) < 60 * 60 else { return }
        game.effects.addMuzzleSmoke(at: tip, dir: way, size: size * 0.4)
        if w.throwsCases {
            let side = normalize(gun.transformDir(float3(0, 0, 1)))
            let back: Float = w.isHandgun ? 0.12 : 0.42
            let port: float3 = tip - way * back + side * 0.02
            let out: float3 = side * 2.4 - way * 0.3 + float3(0, 1.7, 0)
            game.effects.addCasing(at: port, vel: out + s.vel, length: w.caseLength, floor: s.pos.y + 0.012)
        }
    }

    /// Your own gun's, in its own pass over the world.
    func addOwnFlash(_ f: RenderFrame, _ s: Soldier, _ w: WeaponDef, gun: float4x4, tip: float3, size: Float) {
        let way = normalize(gun.transformDir(float3(1, 0, 0)))
        let seed = shotSeed(s)
        // Down the sights it is in front of what is being shot at: smaller there.
        muzzleFire(&f.fxHand, at: tip, way: way, size: size, tongue: 1.3, seed: seed, color: float4(5.2, 3.4, 1.6, 0), toEye: f.eye - tip)
        if w.kind == .fifty {
            // The brake's ports throw the blast out to either side, flat.
            let side = normalize(gun.transformDir(float3(0, 0, 1)))
            for k in [Float(-1), 1] {
                let out = normalize(side * k - way * 0.35)
                f.fxHand.append(.jet(tip, along: out * (size * 2.2), width: size * 0.42, float4(4.6, 2.9, 1.2, 0), seed: fract(seed + k * 0.3)))
            }
        }
        guard s.anim.flashSeen != seed else { return }
        s.anim.flashSeen = seed
        let seen = onScreenLikeTheGun(tip, f)
        game.effects.addMuzzleSmoke(at: seen + way * 0.1, dir: way, size: size * 0.35, thin: 0.5)
        if w.throwsCases {
            let side = normalize(gun.transformDir(float3(0, 0, 1)))
            let back: Float = w.isHandgun ? 0.1 : 0.36
            let port: float3 = onScreenLikeTheGun(tip - way * back, f) + side * 0.03
            let out: float3 = side * 2.2 - way * 0.2 + float3(0, 1.6, 0)
            game.effects.addCasing(at: port, vel: out + s.vel, length: w.caseLength, floor: s.pos.y + 0.012)
        }
    }

    /// A muzzle's fire. Seen from the side it is the tongue that shows, end on the star.
    private func muzzleFire(_ e: inout [EffectSprite], at tip: float3, way: float3, size: Float, tongue: Float, seed: Float, color: float4, toEye: float3) {
        let end: Float = abs(dot(way, normalize(toEye)))
        // Every shot burns a little differently: some hardly at all.
        let much: Float = 0.62 + 0.55 * fract(seed * 23.7)
        let across: Float = size * much * (0.62 + 0.38 * end)
        e.append(.star(tip + way * (size * 0.12), across, color, seed: seed))
        let long: Float = size * tongue * 1.7 * much * (0.7 + 0.6 * fract(seed * 7.3))
        let thick: Float = size * 0.3 * (0.8 + 0.4 * fract(seed * 11.1))
        e.append(.jet(tip, along: way * long, width: thick, color * 0.8, seed: seed))
        e.append(.glow(tip, size * 1.7, color * 0.11))
    }

    /// A flame blown out of a nozzle along `dir`: hot at its mouth, tearing at its end.
    func addJet(_ f: RenderFrame, at p: float3, dir: float3, length l: Float, width: Float, color: float4, seed: Float = 0) {
        guard l > 0.01, length_squared(dir) > 0.25 else { return }
        let flick: Float = 0.86 + 0.14 * sin(f.time * 61 + seed * 17) * sin(f.time * 37 + seed * 5)
        let d = normalize(dir)
        f.fxLive.sharp.append(.jet(p, along: d * (l * flick), width: width, color, seed: fract(seed)))
        f.fxLive.sharp.append(.glow(p + d * (l * 0.12), width * 2.4, color * (0.10 * flick)))
    }

    /// The fire under a mech falling out of the sky: its rockets burning, spread by the air it falls through.
    func addFallFire(_ f: RenderFrame, under p: float3, size: Float) {
        for k in 0..<5 {
            let a: Float = Float(k) * 1.2566 + 0.4
            let out = float3(cos(a), 0, sin(a))
            let way = normalize(out * 0.32 - float3(0, 1, 0))
            addJet(f, at: p + out * (size * 0.28), dir: way, length: size * 1.9, width: size * 0.34, color: float4(7.5, 3.6, 1.1, 0), seed: Float(k) * 0.37)
        }
    }
}

extension WeaponDef {
    var throwsCases: Bool {
        switch kind {
        case .fifty, .marksman: return false
        default: return !kind.isLauncher && kind != .frag && !kind.isShotgun
        }
    }
    var caseLength: Float { isHandgun ? 0.02 : kind == .fal ? 0.051 : 0.042 }
}
