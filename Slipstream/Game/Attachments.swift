import Foundation
import simd

/// What the gunsmith hangs on a gun besides a sight (`GunPart.underbarrel`, `.light`, and the recoil kit's laser):
///
/// - An underbarrel 40 mm grenade launcher, on the AK, the M4, the R-12 pump and the AUTO-12 (not the MP5). The
///   attachment input fires it: it lobs the frag grenades its carrier has, as the grenade launcher it took the place of
///   did (that one is retired, archived in `Archive/grenade-launcher`). One shot every `launcherInterval`.
/// - A weapon light, on anything but the marksman rifle, the .50 and the FAL. The attachment input held switches it on
///   or off (tapped, too, on a gun with no launcher). On, it throws a cone of light in the renderer (`Renderer`'s
///   torches) that lights the world, and anyone else sees its lens glow.
/// - A laser, with the third level of the recoil kit, on the same guns as the light: its beam and dot go where the
///   gun points (`Presenter.addLasers`), and from the hip the shots bunch tighter round the dot (`laserHipSpread`).
///
/// They are the gun's, like the rest of its work: they go where it goes, and travel in `GunMods.packed`.
enum Attachments {
    /// The recoil kit's level that brings the laser.
    static let laserLevel = 3
    /// From the hip, the scatter with a laser on the gun, as a share of what it was.
    static let laserHipSpread: Float = 0.8
    /// Seconds between the underbarrel launcher's shots: the breech swung open, a round in, closed.
    static let launcherInterval: Float = 1.6
    /// The light: how far it reaches, how wide its cone (the cosines of its edge and of its bright middle), how bright.
    static let lightRange: Float = 38
    static let lightOuter: Float = cos(0.34)
    static let lightInner: Float = cos(0.12)
    static let lightColor = float3(46, 44, 40)
    /// The laser's colour and how far its beam is drawn.
    static let laserColor = float3(1.0, 0.08, 0.05)
    /// How far (radians) the barrel may point off the shots' way before the laser leaves the shots for the barrel: under
    /// `x` the dot is where the shots go (a gun at the hip, angled in a little), over `y` the beam goes straight out of the
    /// barrel (running, reloading), and between, part of each (`Presenter.addGunLights`).
    static let laserFollowsBarrel = float2(0.12, 0.26)
    /// How far the laser's dot and beam reach: as far as anyone sees, near enough forever.
    static let laserRange: Float = 3000

    /// The inputs named in the gunsmith, as they come.
    static let fireKeyName = "the attachment key (B)"
    static let lightKeyName = "B"

    static func takesLauncher(_ w: WeaponDef) -> Bool {
        [.rifle, .carbine, .pumpShotgun, .autoShotgun].contains(w.kind)
    }

    /// Anything but the snipers and the FAL, and nothing that isn't a gun.
    static func takesLight(_ w: WeaponDef) -> Bool {
        !w.kind.isLauncher && w.kind != .frag && w.kind != .marksman && w.kind != .fifty && w.kind != .fal
    }

    /// The laser fits as the light does: not on the FAL or the scoped rifles.
    static func takesLaser(_ w: WeaponDef) -> Bool { takesLight(w) }
}

extension GunMods {
    func hasLauncher(on w: WeaponDef) -> Bool { underbarrel > 0 && Attachments.takesLauncher(w) }
    func hasLight(on w: WeaponDef) -> Bool { light > 0 && Attachments.takesLight(w) }
    func hasLaser(on w: WeaponDef) -> Bool { stock >= Attachments.laserLevel && Attachments.takesLaser(w) }
    func lightShining(on w: WeaponDef) -> Bool { lightOn && hasLight(on: w) }
}

/// Where an attachment goes on a gun, in weapon space (x forward, y up, z the gun's right; the firing grip at 0): the
/// middle of its foot on the rail, and which way it stands off it. Each attachment model is built from its foot, standing
/// up (+Y) or, a handgun's light, hanging under its clamp; it is rolled about the bore onto its rail.
struct AttachmentMount {
    var at: float3
    /// Radians about the bore (+X) from standing up: pi/2 onto the right side (+Z), -pi/2 onto the left, pi hanging under.
    var roll: Float
    /// Moves with the pump's forend (the R-12's launcher is clamped to it, and the hand on it works the pump).
    var onForend = false
}

extension WeaponDef {
    /// The underbarrel launcher's clamp: under the handguard or its bottom rail, its tube ending about at the muzzle and
    /// clear of the magazine; on the R-12, under the pump's forend, which it rides with. Measured from the models.
    var launcherMount: AttachmentMount? {
        switch kind {
        case .rifle: return AttachmentMount(at: float3(0.395, 0.072, 0), roll: 0)
        case .carbine: return AttachmentMount(at: float3(0.375, 0.065, 0), roll: 0)
        case .pumpShotgun: return AttachmentMount(at: float3(0.40, 0.045, 0), roll: 0, onForend: true)
        case .autoShotgun: return AttachmentMount(at: float3(0.42, 0.0447, 0), roll: 0)
        default: return nil
        }
    }

    /// The light: a long gun's on the right of its handguard ahead of the off hand, the R-12's clamped to its magazine
    /// tube near the muzzle; a handgun's under its dust cover, the HOWDAH's under its barrels (it tips with them).
    var lightMount: AttachmentMount? {
        switch kind {
        case .pistol: return AttachmentMount(at: float3(0.135, 0.045, 0), roll: 0)
        case .heavyPistol: return AttachmentMount(at: float3(0.14, 0.046, 0), roll: 0)
        case .pistolShotgun: return AttachmentMount(at: float3(0.24, 0.034, 0), roll: 0)
        case .rifle: return AttachmentMount(at: float3(0.37, 0.095, 0.015), roll: .pi / 2)
        case .carbine: return AttachmentMount(at: float3(0.35, 0.095, 0.032), roll: .pi / 2)
        case .smg: return AttachmentMount(at: float3(0.335, 0.085, 0.02), roll: .pi / 2)
        case .machineGun: return AttachmentMount(at: float3(0.28, 0.07, 0.033), roll: .pi / 2)
        case .pumpShotgun: return AttachmentMount(at: float3(0.57, 0.066, 0.012), roll: .pi / 2)
        case .autoShotgun: return AttachmentMount(at: float3(0.47, 0.0805, 0.033), roll: .pi / 2)
        default: return nil
        }
    }

    /// The laser: a long gun's on the left of its handguard, across from the light; a handgun's on the right of its
    /// frame over the light.
    var laserMount: AttachmentMount? {
        switch kind {
        case .pistol: return AttachmentMount(at: float3(0.13, 0.065, 0.013), roll: .pi / 2)
        case .heavyPistol: return AttachmentMount(at: float3(0.14, 0.07, 0.017), roll: .pi / 2)
        case .pistolShotgun: return AttachmentMount(at: float3(0.07, 0.05, 0.026), roll: .pi / 2)
        case .rifle: return AttachmentMount(at: float3(0.37, 0.095, -0.015), roll: -.pi / 2)
        case .carbine: return AttachmentMount(at: float3(0.35, 0.095, -0.032), roll: -.pi / 2)
        case .smg: return AttachmentMount(at: float3(0.335, 0.085, -0.02), roll: -.pi / 2)
        case .machineGun: return AttachmentMount(at: float3(0.28, 0.07, -0.033), roll: -.pi / 2)
        case .pumpShotgun: return AttachmentMount(at: float3(0.57, 0.066, -0.012), roll: -.pi / 2)
        case .autoShotgun: return AttachmentMount(at: float3(0.47, 0.0805, -0.033), roll: -.pi / 2)
        default: return nil
        }
    }

    /// From an attachment's own space (its foot at the origin, as built) to weapon space, on this mount.
    func mountMatrix(_ m: AttachmentMount) -> float4x4 {
        float4x4(translation: m.at) * float4x4(rotationX: m.roll)
    }

    /// The attachments' models (`Tools/build_attachments.py`), and their own points from the foot: the launcher's muzzle
    /// and where an off hand holds its tube; each light's lens; the laser's emitter. The loader stands every model with
    /// its middle at the origin and its lowest point at y = 0, so each also says where its foot ended up (`Foot`).
    static let launcherModel = "ugl_launcher"
    static let launcherFoot = float3(-0.0471, 0.127, 0.0019)
    static let launcherMuzzle = float3(0.24, -0.0465, 0)
    static let launcherHold = float3(0.08, -0.071, 0)
    var lightModel: String { isHandgun ? "weapon_light_pistol" : "weapon_light" }
    var lightFoot: float3 { isHandgun ? float3(0.0021, 0.0343, 0) : float3(0.0077, 0, -0.0027) }
    var lightLens: float3 { isHandgun ? float3(0.0352, -0.0195, 0) : float3(0.0478, 0.0285, 0) }
    static let laserModel = "laser_module"
    static let laserFoot = float3(0.0004, 0, -0.0008)
    static let laserEmitter = float3(0.0308, 0.0205, 0)
}

extension Game {
    /// The attachment inputs, for the gun in hand (`weaponLogic`): the underbarrel launcher fired, the light switched.
    /// A client only feels a shot; the host fires it and switches the light, and says so.
    func attachmentLogic(_ s: Soldier, cmd: UserCmd, dt: Float) {
        if s.underbarrelCool > 0 { s.underbarrelCool -= dt }
        guard cmd.attachment || cmd.lightSwitch, s.slot < 2, !s.knifeInHand, s.grenadeInHand == 0, !s.chargeInHand, !s.kit.suit else { return }
        let w = s.weapon
        let m = s.mods[s.slot]
        if cmd.attachment && m.hasLauncher(on: w) {
            fireUnderbarrel(s, w)
            return
        }
        guard m.hasLight(on: w) else { return }
        onSound?(.lightClick(s.pos, own: s === player))
        if role != .client { s.mods[s.slot].lightOn.toggle() }
    }

    /// The underbarrel launcher fired: a frag carried, lobbed from under the barrel.
    func fireUnderbarrel(_ s: Soldier, _ w: WeaponDef) {
        guard s.underbarrelCool <= 0, s.drawT <= 0, s.reloadT <= 0 else { return }
        guard s.grenades > 0 else {
            if s === player { onSound?(.dryFire) }
            s.underbarrelCool = 0.3
            return
        }
        s.underbarrelCool = Attachments.launcherInterval
        s.anim.fireKick = 1
        s.recoil.y += 0.05
        onSound?(.shot(.grenadeLauncher, s.pos, own: s === player))
        noiseEvents.append((s.pos, s.team, 0))
        if role == .client { return }
        s.grenades -= 1
        let dir = viewForward(yaw: s.yaw + s.recoil.x, pitch: s.pitch + s.recoil.y * 0.3)
        let right = normalize(cross(dir, float3(0, 1, 0)))
        let from = s.eye + dir * 0.75 + right * 0.1 - float3(0, 0.16, 0)
        // A little lofted, as its sight is set for the middle distance.
        let lob = normalize(dir + float3(0, 0.04, 0))
        let r = Projectile(kind: .grenade, pos: from, vel: lob * Launchers.grenadeSpeed, shooter: s.id, mech: -1, life: Projectile.Kind.grenade.life)
        projectiles.append(r)
        onNetEvent?(.rocket(kind: Projectile.Kind.grenade.rawValue, pos: from, vel: r.vel, target: 255))
    }
}
