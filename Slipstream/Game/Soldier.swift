import Foundation
import simd

enum Team: Int {
    case attackers = 0, defenders = 1
    var other: Team { self == .attackers ? .defenders : .attackers }
    var name: String { self == .attackers ? "ATTACKERS" : "DEFENDERS" }
    var color: float4 { self == .attackers ? float4(0.95, 0.62, 0.22, 1) : float4(0.40, 0.68, 1.0, 1) }
}

enum WeaponKind: Int, CaseIterable {
    /// The raw value indexes `WeaponDef.all`. `rifle` is the attackers' AK, `carbine` the defenders' M4.
    case pistol = 0, rifle, marksman, carbine, smg, heavyPistol, machineGun, frag
    /// Battle royale, on a map with mechs: a shoulder-fired launcher whose rockets home on a mech it has locked onto,
    /// and a six-shot launcher that fires the frag grenades its carrier has (`Launchers.swift`).
    case rocketLauncher, grenadeLauncher
    /// The FN FAL: a 7.62 mm battle rifle, one shot a pull from a 20-round magazine, between the automatic rifles and the
    /// bolt-action marksman. It alone takes the 6x sniper scope (`Sight.sniper`).
    case fal
    /// The .50 cal: a heavy bolt-action anti-materiel rifle that kills anyone on foot with one hit. It carries its own
    /// twelve rounds and no more are found or sold: loaded one at a time, and they go with the gun (`FiftyCal.swift`).
    case fifty
    /// The shotguns (`Shotguns.swift`): each pull fires a spread of pellets that fall off fast with range. The HOWDAH 12,
    /// a double-barrelled pistol carried as a sidearm, two shells and then a reload; the R-12 pump, loaded a shell at a
    /// time through its tube; and the AUTO-12, fed from an 8-round box, firing as fast as the trigger holds for about 60%
    /// of the pump's damage a shot.
    case pistolShotgun, pumpShotgun, autoShotgun

    /// The grenade launcher is retired (archived in `Archive/grenade-launcher`): its kind stays, so that every other
    /// kind keeps its number, but it is never found, sold, carried or fired. Its grenades go on in the underbarrel
    /// launcher a gun can be fitted with (`Attachments.swift`).
    var isLauncher: Bool { self == .rocketLauncher || self == .grenadeLauncher }
    var retired: Bool { self == .grenadeLauncher }
    /// Its rounds are its own, in the gun, and never come from a carried or bought supply (`FiftyCal.swift`).
    var ownRounds: Bool { self == .fifty }
    var isShotgun: Bool { self == .pistolShotgun || self == .pumpShotgun || self == .autoShotgun }
    /// Loaded a round at a time, any reload stopped by a pull of the trigger: the .50 through its port, the pump's tube
    /// a shell at a time, the HOWDAH a shell into each chamber (`Game.singleLoadStep`).
    var loadsSingly: Bool { self == .fifty || self == .pumpShotgun || self == .pistolShotgun }
}

struct WeaponDef {
    var kind: WeaponKind
    var name: String
    var model: String
    var damage: Float
    var headMultiplier: Float
    var rangeFalloff: Float  // damage fraction lost per 10 m
    var interval: Float
    var automatic: Bool
    var magazine: Int
    var reserve: Int
    var reloadTime: Float
    var drawTime: Float
    var price: Int
    var spreadBase: Float
    var spreadMove: Float
    var heatPerShot: Float
    var heatMax: Float
    var kick: Float
    var moveScale: Float
    var killReward: Int
    var armorPen: Float = 0.55  // fraction of the damage that gets through armor
    /// A headshot kills outright, through a helmet and at any range.
    var headshotKills = false
    /// How many pellets a shot fires, and how wide their cone is (radians from its middle to its edge): one, for
    /// anything but a shotgun (`Shotguns.swift`).
    var pellets = 1
    var pelletSpread: Float = 0

    // Asset fit: the transform taking model space to weapon space (+X muzzle, +Y up, origin at grip)
    var modelScale: Float
    var modelRotation: float4x4
    var gripOffset: float3     // grip position in rotated + scaled model space
    var muzzle: float3         // muzzle tip in weapon space
    var support: float3        // where the off hand closes, in weapon space
    var viewOffset: float3     // grip position in view space while hip firing
    var viewYaw: Float         // toe-in toward the crosshair
    var viewPitch: Float = 0   // and muzzle up: a gun held below the eye still points at what it looks at
    // The first-person arms. The middle of the shoulder line: forward, up and right of the eye; how far the body is
    // turned, negative bringing the left shoulder forward; how much longer than life the upper arms are; and which way
    // each elbow points, in the body's own space (forward, up, right).
    var viewShoulders = float3(0.0, -0.21, 0.02)
    var viewBlade: Float = -0.5
    var viewReach: Float = 1.12
    var viewLeftElbow = float3(-0.15, -1, -0.45)
    var viewRightElbow = float3(-0.5, -0.8, 0.6)

    /// How a hand closes around what it holds. Curls are degrees at each knuckle, base first. Each thumb
    /// segment aims along the hand's own axes: (along the fingers, toward the thumb side, out of the palm).
    /// `reach` and `depth` say where the middle of the closed fingers ends up: that far from the wrist along
    /// the hand, and that far out of the palm.
    struct HandShape {
        var index: float3
        var fingers: float3
        var thumb: (float3, float3, float3)
        var reach: Float
        var depth: Float

        /// Three fingers around a pistol grip, the index free for the trigger, the thumb lying forward along the far
        /// side of the frame rather than wrapped over the top of it.
        static let onGrip = HandShape(
            index: float3(-24, 40, 26), fingers: float3(40, 54, 30),
            thumb: (float3(0.3, 0.05, 0.95), float3(0.8, -0.05, 0.6), float3(0.96, -0.1, 0.25)), reach: 0.100, depth: 0.027)
        /// The same around a thick grip that the fingers can't close as far on.
        static let onThickGrip = HandShape(
            index: float3(-24, 40, 26), fingers: float3(34, 48, 26),
            thumb: (float3(0.3, 0.05, 0.95), float3(0.8, -0.05, 0.62), float3(0.96, -0.1, 0.28)), reach: 0.104, depth: 0.031)
        /// Resting under a handguard: the gun lies along the open palm, the fingers reach forward under it with only
        /// a slight curl, and the thumb runs forward and up the near side.
        static let underHandguard = HandShape(
            index: float3(4, 8, 5), fingers: float3(7, 11, 7),
            thumb: (float3(0.5, 0.62, 0.6), float3(0.62, 0.58, 0.5), float3(0.72, 0.55, 0.4)), reach: 0.075, depth: 0.025)
        /// Cupped under the other hand on a pistol: the fingers close up round the outside of its lower fingers, and
        /// the thumb lies forward and in under the front of its fist, out of sight from behind the gun.
        static let cupping = HandShape(
            index: float3(36, 46, 26), fingers: float3(40, 50, 30),
            thumb: (float3(0.3, 0.88, 0.36), float3(0.38, 0.85, 0.36), float3(0.45, 0.8, 0.4)), reach: 0.095, depth: 0.03)
    }

    /// One hand on the weapon. Where the wrist goes follows from the shape: the closed fingers wrap `center`.
    struct Hold {
        var center: float3     // weapon space; the left hand's is relative to `support`
        var fingers: float3    // wrist toward the knuckles
        var thumb: float3      // along the knuckles, little finger toward the index
        var shape: HandShape
        /// The hold worked out joint by joint instead, for the gun's own left hand moved along with a part of it.
        var fitted: FittedHold? = nil

        func wrist(leftHand: Bool) -> float3 {
            let f = normalize(fingers)
            let out = normalize(cross(f, thumb))   // left palm faces along this, right palm against it
            return center - f * shape.reach + out * (leftHand ? -shape.depth : shape.depth)
        }
    }

    /// Right hand: wrapped on the grip with the knuckle line along it, leaning with the grip. Left hand: on a long gun,
    /// resting under the handguard with the gun along the open palm; on a pistol, cupped round the right.
    struct Grip {
        var right: Hold
        var left: Hold
    }

    /// One-handed in first person. A grenade counts: it is only ever held for the moment of a throw.
    var isHandgun: Bool { kind == .pistol || kind == .heavyPistol || kind == .frag || kind == .pistolShotgun }

    /// The most the right wrist bends off the line of the hand in first person, in radians. A pistol's firing grip
    /// keeps it straight, the gun carrying on the line of the forearm. (The Howdah's grip rakes back so far that the hand
    /// on it points down: its forearm comes from below, not from up by the eye.)
    var viewWristBend: Float { kind == .pistolShotgun ? 0.38 : isHandgun ? 0 : 0.35 }

    /// A handgun's off hand: under the grip hand, palm up below the trigger guard, its fingers curled up round the
    /// grip hand's lower fingers and its thumb forward along the frame. From behind the gun the grip hand hides most of
    /// it. Relative to `support`, which sits to the left of the grip.
    private static let cuppedHand = Hold(
        center: float3(0.04, -0.045, 0.035), fingers: float3(0.0, 0.35, 0.94), thumb: float3(0.95, 0.1, -0.05), shape: .cupping)

    /// The off hand under a long gun's handguard, centred where the handguard's bottom is. The game then fits it to
    /// the gun's real shape so no finger sinks in (Presenter.holdWeapon).
    private static func underneath(_ drop: Float, across: Float = 0) -> Hold {
        Hold(center: float3(0, -drop, across), fingers: float3(0.85, 0.2, 0.48), thumb: float3(0.48, 0, -0.85), shape: .underHandguard)
    }

    var grip: Grip {
        switch kind {
        case .pistol:
            return Grip(right: Hold(center: float3(-0.004, 0, 0), fingers: float3(0.99, -0.14, -0.06), thumb: float3(0.14, 0.99, 0), shape: .onGrip),
                        left: WeaponDef.cuppedHand)
        case .heavyPistol:
            return Grip(right: Hold(center: float3(-0.008, -0.003, 0), fingers: float3(1.0, -0.035, -0.06), thumb: float3(0.035, 1.0, 0), shape: .onThickGrip),
                        left: WeaponDef.cuppedHand)
        case .rifle:
            return Grip(right: Hold(center: float3(0, 0.02, 0), fingers: float3(0.966, -0.259, -0.18), thumb: float3(0.259, 0.966, 0), shape: .onGrip),
                        left: WeaponDef.underneath(0.025))
        case .carbine:
            return Grip(right: Hold(center: float3(0.002, 0, 0), fingers: float3(0.866, -0.5, -0.18), thumb: float3(0.5, 0.866, 0), shape: .onGrip),
                        left: WeaponDef.underneath(0.027))
        case .smg:
            return Grip(right: Hold(center: float3(-0.005, 0, 0), fingers: float3(0.951, -0.309, -0.18), thumb: float3(0.309, 0.951, 0), shape: .onGrip),
                        left: WeaponDef.underneath(0.027))
        case .frag:
            return Grip(right: Hold(center: float3(-0.008, -0.004, 0), fingers: float3(0.98, -0.08, -0.06), thumb: float3(0.18, 0.98, 0), shape: .onThickGrip),
                        left: WeaponDef.cuppedHand)
        case .machineGun:
            return Grip(right: Hold(center: float3(-0.005, 0, 0), fingers: float3(0.951, -0.309, -0.18), thumb: float3(0.309, 0.951, 0), shape: .onGrip),
                        left: WeaponDef.underneath(0.032, across: -0.013))
        case .rocketLauncher, .grenadeLauncher:
            // Both hands closed round grips: the pistol grip, leaning back, and the upright foregrip ahead of it.
            return Grip(right: Hold(center: float3(0, 0, 0), fingers: float3(0.974, -0.225, -0.18), thumb: float3(0.225, 0.974, 0), shape: .onThickGrip),
                        left: Hold(center: float3(0, 0, 0), fingers: float3(0.96, 0, 0.28), thumb: float3(0, 1, 0), shape: .onThickGrip))
        case .fal:
            // The FAL's grip leans back further than the AK's, 22 degrees; the off hand rides under the deep wood handguard.
            return Grip(right: Hold(center: float3(0.002, 0.012, 0), fingers: float3(0.927, -0.375, -0.18), thumb: float3(0.375, 0.927, 0), shape: .onThickGrip),
                        left: WeaponDef.underneath(0.022))
        case .marksman:
            // No pistol grip: the hand takes the narrow wrist of the stock, thumb over the top.
            return Grip(right: Hold(center: float3(-0.115, 0.006, -0.006), fingers: float3(0.95, -0.22, -0.2), thumb: float3(0.34, 0.94, 0), shape: .onGrip),
                        left: WeaponDef.underneath(0.013, across: 0.006))
        case .fifty:
            // A thick polymer pistol grip leaning back 18 degrees; the off hand flat under the wide slotted handguard.
            return Grip(right: Hold(center: float3(0.002, 0.008, 0), fingers: float3(0.951, -0.309, -0.18), thumb: float3(0.309, 0.951, 0), shape: .onThickGrip),
                        left: WeaponDef.underneath(0.032))
        case .pistolShotgun:
            // A full curved grip, thicker than the P9's, the off hand cupped under it as on any handgun.
            // Its grip curves down and back, a revolver's, but the hand takes it as the Desert Eagle's, square to the
            // bore: the wrist stays straight behind it (in first person the forearm runs down out of sight, not up
            // past the eye) and the curve fills the palm.
            return Grip(right: Hold(center: float3(-0.008, -0.004, 0), fingers: float3(1.0, -0.035, -0.06), thumb: float3(0.035, 1.0, 0), shape: .onThickGrip),
                        left: WeaponDef.cuppedHand)
        case .pumpShotgun:
            // A polymer pistol grip leaning back 18 degrees; the off hand under the pump, which it works.
            return Grip(right: Hold(center: float3(0.0, 0.004, 0), fingers: float3(0.951, -0.309, -0.18), thumb: float3(0.309, 0.951, 0), shape: .onThickGrip),
                        left: WeaponDef.underneath(0.03))
        case .autoShotgun:
            // Its grip leans back 20 degrees; the off hand under the bottom rail.
            return Grip(right: Hold(center: float3(0.0, 0.004, 0), fingers: float3(0.94, -0.342, -0.18), thumb: float3(0.342, 0.94, 0), shape: .onThickGrip),
                        left: WeaponDef.underneath(0.03))
        }
    }

    var align: float4x4 {
        float4x4(translation: -gripOffset) * modelRotation * float4x4(scale: float3(repeating: modelScale))
    }

    /// A recoil pattern: each shot's kick in units of the gun's `kick`, as (rightward, upward). It is the same every
    /// time, so it can be learned and pulled against. Past its end it goes round the last `loop` shots again.
    struct RecoilPattern {
        var steps: [float2]
        var loop: Int

        func step(_ n: Int) -> float2 {
            guard !steps.isEmpty else { return .zero }
            if n < steps.count { return steps[n] }
            let loop = Swift.max(1, Swift.min(self.loop, steps.count))
            return steps[steps.count - loop + (n - steps.count) % loop]
        }

        /// Runs of shots that each kick the same way: (how many, rightward, upward).
        static func legs(_ legs: [(Int, Float, Float)], loop: Int) -> RecoilPattern {
            RecoilPattern(steps: legs.flatMap { leg in Array(repeating: float2(leg.1, leg.2), count: leg.0) }, loop: loop)
        }
    }

    /// Aiming down the sights.
    struct Aim {
        /// Seconds to bring the sights up to the eye.
        var time: Float
        /// The view's width aimed, as a fraction of its width at the hip (the scope sets its own).
        var zoom: Float
        /// The scatter aimed, as a fraction of the hip's: standing still, on the move, and from a long burst's heat.
        var spread: Float
        var moveSpread: Float
        var heat: Float
        /// The pattern's size against the hip kick, and the pattern.
        var kick: Float
        var pattern: RecoilPattern
        /// The walk aimed, as a fraction of a jog.
        var walk: Float
        /// Where the eye goes behind the sights: a point on the line of sight in weapon space (at the rear sight, as high
        /// as the front post's tip, which then sits in the middle of the view), and how far in front of the eye it is.
        /// Measured from each gun's model: the rear notch or aperture and the front post's tip, side to side as well
        /// (`--fp-shots` shows the post on the middle of the view, where aimed shots go).
        var sight: float3
        var eyeRelief: Float
        /// The line through the sights rises this much over the gun's own length axis (front sight above rear).
        var sightRise: Float = 0
        /// How much of its kick goes aside, aimed and from the hip: 0 for a gun that only climbs.
        var side: Float = 1
        /// How much each aimed kick differs from the pattern's, up and aside: a few percent for most guns, a lot for a
        /// gun that bucks (the M249).
        var jitter: Float = 0
        /// Crouched: how much of its scatter is left, and of its kick (and the kick's jitter), aimed and from the hip.
        var crouch: Float = 0.75
        var crouchKick: Float = 1
    }

    /// Down the sights every gun's rounds go where its sights point: of its scatter and of the heat a spray builds
    /// only a tenth is left (a quarter of a degree at most), and moving costs it far less than from the hip. What moves
    /// is the view, by the gun's own kick (`Game.kickView`), with the sights on it; the rest is the round's own flight.
    var aim: Aim {
        switch kind {
        case .rifle:
            // The AK climbs hard for the first third of the magazine, then pulls right, swings left and wanders.
            return Aim(time: 0.26, zoom: 0.72, spread: 0.1, moveSpread: 0.22, heat: 0.1, kick: 0.8,
                       pattern: .legs([(1, 0, 1.0), (7, 0.08, 1.05), (4, 0.45, 0.6), (5, -0.65, 0.35), (6, 0.55, 0.3), (7, -0.45, 0.25)], loop: 13),
                       walk: 0.58, sight: float3(0.20, 0.1395, 0.0005), eyeRelief: 0.29)
        case .carbine:
            // The M4 goes mostly straight up, leaning a little left, then sways gently either way.
            return Aim(time: 0.24, zoom: 0.72, spread: 0.1, moveSpread: 0.22, heat: 0.1, kick: 0.85,
                       pattern: .legs([(1, 0, 1.0), (7, -0.08, 1.0), (6, -0.32, 0.55), (8, 0.35, 0.4), (8, -0.3, 0.35)], loop: 16),
                       walk: 0.58, sight: float3(0.027, 0.1525, -0.001), eyeRelief: 0.16, sightRise: 0.0133)
        case .smg:
            // The MP5 climbs straight up and never aside: hard for its first ten rounds, then a little less, about 10.5
            // degrees over a magazine aimed. All of it is pulling down.
            return Aim(time: 0.18, zoom: 0.8, spread: 0.1, moveSpread: 0.24, heat: 0.1, kick: 1.95,
                       pattern: .legs([(1, 0, 1.0), (9, 0, 1.0), (20, 0, 0.85)], loop: 20),
                       walk: 0.68, sight: float3(0.01, 0.1469, 0.0004), eyeRelief: 0.2, sightRise: -0.004, side: 0)
        case .machineGun:
            // The SAW climbs steadily for a few seconds, then swings wide either way. Standing it is wild: a heavy kick that
            // is never the same twice, up or aside, and more scatter left aimed than any other gun's (a degree and a
            // half after a long burst). Crouched it settles right down: a quarter of the scatter and under half the kick.
            return Aim(time: 0.4, zoom: 0.76, spread: 0.35, moveSpread: 0.24, heat: 0.45, kick: 1.5,
                       pattern: .legs([(1, 0, 1.0), (9, 0.05, 0.9), (10, 0.55, 0.35), (10, -0.6, 0.25), (10, 0.5, 0.2)], loop: 20),
                       walk: 0.5, sight: float3(0.03, 0.1465, -0.0002), eyeRelief: 0.22, jitter: 0.45, crouch: 0.25, crouchKick: 0.4)
        case .pistol:
            // Each shot flips the muzzle up and a touch right; quick taps walk it up, then drift back left.
            return Aim(time: 0.15, zoom: 0.86, spread: 0.1, moveSpread: 0.26, heat: 0.1, kick: 0.75,
                       pattern: .legs([(1, 0.1, 1.0), (4, 0.15, 0.9), (6, -0.15, 0.8)], loop: 6),
                       walk: 0.75, sight: float3(0.0, 0.078, 0), eyeRelief: 0.46)
        case .heavyPistol:
            // A big straight flip every shot, leaning right.
            return Aim(time: 0.18, zoom: 0.84, spread: 0.1, moveSpread: 0.26, heat: 0.1, kick: 0.8,
                       pattern: .legs([(1, 0.15, 1.0), (6, 0.22, 0.9)], loop: 6),
                       walk: 0.72, sight: float3(-0.01, 0.103, 0), eyeRelief: 0.4)
        case .marksman:
            // The scope: its own view and a single heavy kick, and the bolt takes it off the eye.
            return Aim(time: 0.22, zoom: 1, spread: 1, moveSpread: 1, heat: 1, kick: 1,
                       pattern: .legs([(1, 0.05, 1.0)], loop: 1),
                       walk: 0.55, sight: float3(0, 0.09, 0), eyeRelief: 0.1)
        case .fal:
            // A heavy single kick each pull, leaning right, then back left as the shots come quick: paced, it barely
            // wanders. The aperture is close to the eye (`Tools/build_fal.py` prints the sights).
            return Aim(time: 0.3, zoom: 0.68, spread: 0.1, moveSpread: 0.2, heat: 0.1, kick: 0.75,
                       pattern: .legs([(1, 0.06, 1.0), (3, 0.16, 0.95), (4, -0.2, 0.9), (12, 0.14, 0.85)], loop: 8),
                       walk: 0.55, sight: float3(-0.0307, 0.1244, 0), eyeRelief: 0.16, sightRise: 0.001)
        case .fifty:
            // The same scope as the marksman's, slower up to the eye under the weight; one huge kick, and the bolt
            // takes it off the eye.
            return Aim(time: 0.32, zoom: 1, spread: 1, moveSpread: 1, heat: 1, kick: 1,
                       pattern: .legs([(1, 0.08, 1.0)], loop: 1),
                       walk: 0.45, sight: float3(-0.0687, 0.1602, 0), eyeRelief: 0.09)
        case .pistolShotgun:
            // Down the twin barrels: one big flip a shot, the second barrel's on top of the first's.
            return Aim(time: 0.17, zoom: 0.86, spread: 0.6, moveSpread: 0.5, heat: 0.5, kick: 1,
                       pattern: .legs([(1, 0.12, 1.0), (1, 0.18, 1.0)], loop: 1),
                       walk: 0.75, sight: WeaponDef.shotgunSights.pistol, eyeRelief: 0.42, sightRise: 0.0075)
        case .pumpShotgun:
            // A shove straight up each shot, and the pump brings it back down: what an aim tightens is the shot's own
            // scatter (the pellets' cone is the barrel's).
            return Aim(time: 0.24, zoom: 0.78, spread: 0.5, moveSpread: 0.5, heat: 0.5, kick: 1,
                       pattern: .legs([(1, 0.05, 1.0)], loop: 1),
                       walk: 0.6, sight: WeaponDef.shotgunSights.pump, eyeRelief: 0.2)
        case .autoShotgun:
            // Climbs hard and wanders right, then left, through the box.
            return Aim(time: 0.27, zoom: 0.78, spread: 0.5, moveSpread: 0.5, heat: 0.4, kick: 0.9,
                       pattern: .legs([(1, 0, 1.0), (3, 0.2, 0.9), (4, -0.3, 0.7)], loop: 4),
                       walk: 0.58, sight: WeaponDef.shotgunSights.auto, eyeRelief: 0.2)
        case .frag:
            return Aim(time: 0.2, zoom: 1, spread: 1, moveSpread: 1, heat: 1, kick: 1, pattern: .legs([], loop: 1),
                       walk: 1, sight: .zero, eyeRelief: 0.3)
        case .rocketLauncher:
            return Aim(time: 0.45, zoom: 0.6, spread: 1, moveSpread: 1, heat: 1, kick: 1, pattern: .legs([(1, 0, 1.0)], loop: 1),
                       walk: 0.45, sight: WeaponDef.launcherSights.rocket, eyeRelief: 0.07)
        case .grenadeLauncher:
            return Aim(time: 0.3, zoom: 0.75, spread: 1, moveSpread: 1, heat: 1, kick: 1, pattern: .legs([(1, 0, 1.0)], loop: 1),
                       walk: 0.55, sight: WeaponDef.launcherSights.grenade, eyeRelief: 0.19)
        }
    }

    /// The sight is a scope with its own view in place of the gun in hand.
    var hasScope: Bool { kind == .marksman || kind == .fifty || kind == .rocketLauncher }

    static let all: [WeaponDef] = [pistol, rifle, marksman, carbine, smg, heavyPistol, machineGun, frag, rocketLauncher, grenadeLauncher, fal, fifty,
                                    pistolShotgun, pumpShotgun, autoShotgun]
    static func def(_ k: WeaponKind) -> WeaponDef { all[k.rawValue] }

    /// Each team's assault rifle: the AK for attackers, the M4 for defenders.
    static func teamRifle(_ team: Team) -> WeaponKind { team == .attackers ? .rifle : .carbine }

    static let pistol = WeaponDef(
        kind: .pistol, name: "P9 SIDEARM", model: "service_pistol",
        damage: 31, headMultiplier: 3.6, rangeFalloff: 0.09,
        interval: 0.16, automatic: false, magazine: 12, reserve: 48,
        reloadTime: 2.0, drawTime: 0.45, price: 200,
        spreadBase: 0.0055, spreadMove: 0.018, heatPerShot: 0.008, heatMax: 0.03, kick: 0.011,
        moveScale: 1.0, killReward: 300,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.066, 0.049, 0),
        muzzle: float3(0.176, 0.067, 0),
        support: float3(0.0, -0.01, -0.035),
        viewOffset: float3(0.1, -0.085, -0.32), viewYaw: 0.05, viewPitch: 0.04)

    static let rifle = WeaponDef(
        kind: .rifle, name: "AKM RIFLE", model: "ak_rifle",
        damage: 35, headMultiplier: 4, rangeFalloff: 0.04,
        interval: 0.105, automatic: true, magazine: 30, reserve: 90,
        reloadTime: 2.5, drawTime: 0.7, price: 2700,
        spreadBase: 0.0034, spreadMove: 0.055, heatPerShot: 0.005, heatMax: 0.04, kick: 0.0115,
        moveScale: 0.9, killReward: 300, armorPen: 0.6, headshotKills: true,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.178, 0.107, -0.009),
        muzzle: float3(0.618, 0.096, 0),
        support: float3(0.295, 0.096, 0),
        viewOffset: float3(0.165, -0.115, -0.33), viewYaw: 0.08, viewPitch: 0.02)

    static let carbine = WeaponDef(
        kind: .carbine, name: "M4 CARBINE", model: "m4_carbine",
        // A headshot through a helmet leaves about 8 health up close: close, but not the AK's one shot.
        damage: 31, headMultiplier: 5.4, rangeFalloff: 0.02,
        interval: 0.09, automatic: true, magazine: 30, reserve: 90,
        reloadTime: 2.3, drawTime: 0.65, price: 2900,
        spreadBase: 0.0018, spreadMove: 0.048, heatPerShot: 0.0029, heatMax: 0.028, kick: 0.0068,
        moveScale: 0.92, killReward: 300,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.201, 0.103, 0),
        muzzle: float3(0.631, 0.095, 0),
        support: float3(0.28, 0.095, 0),
        viewOffset: float3(0.165, -0.12, -0.33), viewYaw: 0.08, viewPitch: 0.02)

    static let smg = WeaponDef(
        kind: .smg, name: "MP5 SMG", model: "mp5_smg",
        damage: 25, headMultiplier: 3.2, rangeFalloff: 0.1,
        interval: 0.06, automatic: true, magazine: 30, reserve: 120,
        reloadTime: 2.2, drawTime: 0.45, price: 1500,
        // Sprayed, it stays close to a line: about a third of the scatter it used to have, and it climbs straight up,
        // never aside (`aim.side`).
        spreadBase: 0.0012, spreadMove: 0.0085, heatPerShot: 0.0009, heatMax: 0.0095, kick: 0.0049,
        moveScale: 0.98, killReward: 600, armorPen: 0.45,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.204, 0.136, 0.004),
        muzzle: float3(0.495, 0.085, 0),
        support: float3(0.26, 0.085, 0),
        viewOffset: float3(0.16, -0.11, -0.34), viewYaw: 0.08, viewPitch: 0.02)

    static let heavyPistol = WeaponDef(
        kind: .heavyPistol, name: "DESERT EAGLE", model: "desert_eagle",
        damage: 56, headMultiplier: 3.2, rangeFalloff: 0.06,
        interval: 0.36, automatic: false, magazine: 7, reserve: 35,
        reloadTime: 2.2, drawTime: 0.6, price: 700,
        spreadBase: 0.0045, spreadMove: 0.032, heatPerShot: 0.016, heatMax: 0.04, kick: 0.03,
        moveScale: 0.97, killReward: 300, armorPen: 0.78, headshotKills: true,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.075, 0.056, 0),
        muzzle: float3(0.212, 0.084, 0),
        support: float3(0, -0.01, -0.035),
        viewOffset: float3(0.1, -0.09, -0.33), viewYaw: 0.05, viewPitch: 0.04)

    /// A light gun to start: a 50-round belt and a fast cyclic rate, paid for in a long reload, a slow walk and poor
    /// accuracy on the move. A territory machine gunner's upgrades take it to a 100-round belt and 30 a hit
    /// (`Game.fullBelt`).
    static let machineGun = WeaponDef(
        kind: .machineGun, name: "M249 SAW", model: "m249_lmg",
        // A little lighter than the M4: a headshot through a helmet leaves about 18 health up close.
        damage: 27, headMultiplier: 5.1, rangeFalloff: 0.025,
        interval: 0.08, automatic: true, magazine: 50, reserve: 100,
        reloadTime: 5.2, drawTime: 1.05, price: 5200,
        spreadBase: 0.006, spreadMove: 0.085, heatPerShot: 0.0034, heatMax: 0.055, kick: 0.0066,
        moveScale: 0.78, killReward: 200, armorPen: 0.6,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.139, 0.111, 0.018),
        muzzle: float3(0.663, 0.085, 0),
        support: float3(0.37, 0.04, 0),
        viewOffset: float3(0.19, -0.14, -0.38), viewYaw: 0.08, viewPitch: 0.02)

    /// Never carried in a slot. Only here so that the hand and the renderer can treat it like anything else held.
    /// Its fuze points along the model's +X, so it stands upright through the rotation.
    static let frag = WeaponDef(
        kind: .frag, name: "FRAG", model: "frag_grenade",
        damage: 0, headMultiplier: 1, rangeFalloff: 0,
        interval: 1, automatic: false, magazine: 1, reserve: 0,
        reloadTime: 1, drawTime: 0.3, price: 300,
        spreadBase: 0, spreadMove: 0, heatPerShot: 0, heatMax: 0, kick: 0,
        moveScale: 1, killReward: 300,
        modelScale: 1.0,
        modelRotation: float4x4(rotationZ: .pi / 2),
        gripOffset: float3(-0.032, -0.013, 0.006),
        muzzle: float3(0, 0.06, 0),
        support: float3(0, -0.01, -0.035),
        viewOffset: float3(0.12, -0.11, -0.40), viewYaw: 0.1)

    /// The launchers' sights, in weapon space (measured from their models, `Tools/build_launchers.py`).
    static let launcherSights = (rocket: float3(-0.2705, 0.2385, 0), grenade: float3(0.0682, 0.3105, 0))

    /// One rocket at a time, reloaded by hand; its numbers are the rocket's (`Launchers.swift`), not a bullet's.
    static let rocketLauncher = WeaponDef(
        kind: .rocketLauncher, name: "ROCKET LAUNCHER", model: "rocket_launcher",
        damage: 0, headMultiplier: 1, rangeFalloff: 0,
        interval: 2.6, automatic: false, magazine: 1, reserve: 0,
        reloadTime: 2.6, drawTime: 1.1, price: 1800,
        spreadBase: 0, spreadMove: 0, heatPerShot: 0, heatMax: 0, kick: 0.06,
        moveScale: 0.8, killReward: 250,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(0.2005, 0.06, 0),
        muzzle: float3(0.3545, 0.126, 0),
        support: float3(0.207, 0.008, 0),
        viewOffset: float3(0.2, -0.3, -0.3), viewYaw: 0.05, viewPitch: 0.02)

    /// Retired (`Archive/grenade-launcher`; the underbarrel launcher took its place): its kind is kept so the others'
    /// raw values hold, drawn, if ever, as the rocket launcher (its own model is archived).
    static let grenadeLauncher = WeaponDef(
        kind: .grenadeLauncher, name: "GRENADE LAUNCHER", model: "rocket_launcher",
        damage: 0, headMultiplier: 1, rangeFalloff: 0,
        interval: 0.55, automatic: false, magazine: 6, reserve: 0,
        reloadTime: 3, drawTime: 0.8, price: 1400,
        spreadBase: 0, spreadMove: 0, heatPerShot: 0, heatMax: 0, kick: 0.04,
        moveScale: 0.85, killReward: 250,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.1117, 0.0595, 0),
        muzzle: float3(0.4842, 0.2165, 0),
        support: float3(0.3292, 0.1125, 0),
        viewOffset: float3(0.19, -0.25, -0.42), viewYaw: 0.07, viewPitch: 0.03)

    /// 7.62 x 51 mm from a 533 mm barrel, one shot a pull. Two body shots kill someone without armour and three someone
    /// with it, out to a hundred metres; a headshot kills outright. Firing as fast as the trigger goes builds heat that
    /// opens the scatter: paced at about four a second it stays on target. 20 rounds and a slow magazine change pay
    /// for it. The magazine's pivot for the reload is `falMagazinePivot`.
    static let fal = WeaponDef(
        kind: .fal, name: "FN FAL", model: "fal_rifle",
        damage: 39, headMultiplier: 3.2, rangeFalloff: 0.012,
        interval: 0.17, automatic: false, magazine: 20, reserve: 60,
        reloadTime: 3.0, drawTime: 0.8, price: 3500,
        spreadBase: 0.004, spreadMove: 0.06, heatPerShot: 0.022, heatMax: 0.04, kick: 0.02,
        moveScale: 0.88, killReward: 300, armorPen: 0.68, headshotKills: true,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.2498, 0.0969, 0.0065),
        muzzle: float3(0.8218, 0.0786, 0),
        support: float3(0.40, 0.079, 0),
        viewOffset: float3(0.165, -0.12, -0.34), viewYaw: 0.075, viewPitch: 0.02)

    /// Where the FAL's magazine rocks about as it goes in and out: the lug at its front top, which hooks into the front
    /// of the magazine well, in weapon space (`Tools/build_fal.py`).
    static let falMagazinePivot = float3(0.2183, 0.0476, 0)

    static let marksman = WeaponDef(
        kind: .marksman, name: "M62 MARKSMAN", model: "bolt_action_rifle_7_62",
        damage: 118, headMultiplier: 3, rangeFalloff: 0.005,
        interval: 1.35, automatic: false, magazine: 5, reserve: 25,
        reloadTime: 3.4, drawTime: 0.95, price: 4750,
        spreadBase: 0.06, spreadMove: 0.12, heatPerShot: 0, heatMax: 0.0, kick: 0.03,
        moveScale: 0.82, killReward: 150, headshotKills: true,
        modelScale: 0.85,
        modelRotation: .identity,
        gripOffset: float3(-0.148, 0.078, 0),
        muzzle: float3(0.675, 0.052, 0),
        support: float3(0.28, 0.05, -0.006),
        viewOffset: float3(0.16, -0.105, -0.36), viewYaw: 0.08, viewPitch: 0.017)

    /// .50 BMG from a 737 mm fluted barrel. One hit kills anyone on foot, full health and armour or not; a headshot
    /// does 500. Five in the gun and seven more to load, and that is all it ever has: no box of them is found or sold
    /// (`FiftyCal.swift`). Slow to bring up, slower to walk with.
    static let fifty = WeaponDef(
        kind: .fifty, name: "AM-50 .50 CAL", model: "fifty_cal",
        damage: 250, headMultiplier: 2, rangeFalloff: 0.002,
        interval: 1.6, automatic: false, magazine: 5, reserve: 7,
        reloadTime: FiftyCal.open + 5 * FiftyCal.perRound + FiftyCal.close, drawTime: 1.4, price: 6500,
        spreadBase: 0.07, spreadMove: 0.14, heatPerShot: 0, heatMax: 0.0, kick: 0.045,
        moveScale: 0.78, killReward: 100, armorPen: 1, headshotKills: true,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.3534, 0.0564, 0.0248),
        muzzle: float3(1.1313, 0.0782, 0),
        support: float3(0.40, 0.0782, 0),
        viewOffset: float3(0.17, -0.12, -0.34), viewYaw: 0.075, viewPitch: 0.015)
}

struct UserCmd {
    /// From a remote player: the moment on the host's clock (ms) their screen was showing everyone else at
    /// (`LagCompensation.swift`), or 0.
    var view: Double = 0
    var forward: Float = 0
    var strafe: Float = 0
    var yaw: Float = 0
    var pitch: Float = 0
    var jump = false
    var crouch = false
    /// Run flat out (hold, or toggled by the player's settings). Only forward.
    var sprint = false
    var fire = false
    var firePressed = false
    var reload = false
    var use = false
    var scopeToggle = false
    var selectSlot: Int? = nil
    var drop = false
    var grenade = false
    /// The player's grenade setting (`ControlSettings.grenadeImpact`): their frags go off on what they first hit, not on
    /// the fuse. Sent with every command, so the host throws theirs as they set it.
    var impactFuse = false
    /// The player pilots from over the shoulder (`ControlSettings.mechThirdPerson`): their guns aim down that view.
    var shoulderView = false
    /// Throw a flashbang, or with none a smoke. The grenade button throws one too, once there is no frag left to throw.
    var flash = false
    /// Throw a smoke grenade (`Smoke.swift`).
    var smoke = false
    /// Royale: start using a heal (a `Consumable` raw value).
    var heal: Int? = nil
    /// Royale: something done in the inventory screen, or a slot's pick changed (`Inventory.swift`). The host does it.
    var inv: InvAction? = nil
    /// In the anti-mech suit: fire the grapple, or let go of it (the swap key, pressed). See `SuitMovement.swift`.
    var grapple = false
    /// A ping, or taking one down (`Comms.swift`).
    var ping: PingRequest? = nil
    /// The knife (pressed): a slash, or the next one after it (`Knife.swift`).
    var melee = false
    /// The gun's attachment input tapped: its underbarrel launcher fired, or with none its light switched; and held: its
    /// light switched on or off (`Attachments.swift`).
    var attachment = false
    var lightSwitch = false
    /// In the anti-mech suit: the katana drawn or put away (the swap key, pressed). See `Katana.swift`.
    var katana = false
    /// In the anti-mech suit with the katana out: on guard (the sights key, right click, held). See `Katana.swift`.
    var katanaGuard = false
    /// Flying SYLVARA: a barrel roll to the left (-1) or the right (1), pressed (`MechSylvara.swift`).
    var roll = 0
    /// Not input: the push toward someone a slash gave while this command was played, kept so the client's prediction
    /// replays it (`Game.replayMove`). Never sent.
    var lunge: float3? = nil
}

/// A piece of a soldier that bullets hit: a capsule, or a ball where the ends meet, in the soldier's own space (x
/// forward, y up, z right). Zone 0 is the head, 1 the body and arms, 2 the legs.
struct HitCapsule {
    var a: float3
    var b: float3
    var radius: Float
    var zone: Int
}

/// Bullet-relevant proportions; soldiers have one stance-dependent standing height.
enum Body {
    static let standHeight: Float = 1.8
    static let crouchHeight: Float = 1.22
    static let standEye: Float = 1.65
    static let crouchEye: Float = 1.08
    /// Knocked down, kneeling and bowed: the eye this far below the crouching one.
    static let downedDrop: Float = 0.22
    static let halfWidth: Float = 0.3
    /// Soldiers are athletes: a jump lifts the feet a metre, enough to land on a table (0.75 m) with time to
    /// spare, though not on a 1.1 m crate without a step up.
    static let gravity: Float = 17
    static let jumpHeight: Float = 1.0
    static let jumpSpeed: Float = (2 * gravity * jumpHeight).squareRoot()
    /// Zombie mode: the dead leap twice as high, and claw their way up a wall twice as long (`Movement`), so that a
    /// roof or a rock is no refuge (`ZombieBrain`'s climbing).
    static let zombieJumpSpeed: Float = (2 * gravity * jumpHeight * 2).squareRoot()
    static let zombieClimbScale: Float = 2
}

final class Soldier {
    let id: Int
    /// How long a bot has leant on a window (`Game.leanOnGlass`): the host's alone.
    var glassT: Float = 0
    var name: String
    let team: Team
    var isPlayer: Bool
    /// How good this soldier is when a bot plays them: 0 a beginner, 1 sharp reactions and tight aim (the old single
    /// number, still what the map's own people go by and the match recorder notes).
    var skill: Float = 0.65
    /// When a bot plays them: how it moves, aims and plays, each 1 to 3 (`BotSkills`).
    var botSkills = BotSkills()
    /// Played by someone on another machine: their input arrives over the network (host only).
    var remoteControlled = false
    /// The finish on each of their guns, by the gun's kind: 0 as it comes, otherwise a `WeaponSkin` id. Theirs to
    /// choose, and what everyone sees them carrying.
    var weaponSkins = [UInt8](repeating: 0, count: WeaponKind.allCases.count)
    /// How many times this player has reached level 100. One or more, and they reload a little faster.
    var stars = 0
    /// The characters this player has given a red bandana (`Career.bandanaMask`). They wear it when they play as one.
    var bandanas: UInt8 = 0
    var veteran: Bool { stars > 0 }
    /// How long this soldier takes to reload the gun in hand.
    var reloadTime: Float { weapon.reloadTime * (veteran ? Career.veteranReload : 1) }
    /// Their input as it arrived, each with the time it covered on their machine and its number.
    var pendingCommands: [(cmd: UserCmd, dt: Float, seq: UInt32)] = []
    /// The newest of their commands the host has played, which is what it tells them it has.
    var appliedCommand: UInt32 = 0
    /// Time the host owes their input: what has passed here that none of their commands has been played for yet.
    var inputCredit: Float = 0
    /// On the host, a remote player's: the moment on the host's clock (ms) their screen was showing everyone else at, as
    /// of the command being played, which is where their shots are tested against (`LagCompensation.swift`). 0: unknown.
    var seenAt: Double = 0
    /// On the host, a remote player's: how unevenly their input arrives, and so how much of it is kept in hand.
    var inputArrival = InputArrival()
    /// Eases the camera after a prediction correction, so small fixes aren't visible as a jump.
    var visualOffset = float3.zero
    var brain: BotBrain?
    /// Royale: the squad they fight for, and what they carry.
    var squad = 0
    var kit = RoyaleKit()
    /// Royale: one of the map's own people, not a player: they hold a place, fight whoever comes close, and carry cash
    /// (`RoyaleNPC.swift`). They are in no squad and nobody counts them toward who is left.
    var npc = false
    var npcMind = NPCMind()
    /// Zombie mode: one of the dead, and what kind (`Zombies.swift`); nil for everyone else. Each is an `npc` too.
    var zombie: ZombieTraits?
    var zombieMind = ZombieMind()
    /// And how it looks and carries itself (`ZombieLook`), the same on every Mac.
    var zombieLook: ZombieLook?
    /// Royale: the mech they are in (`Game.mechs` id), if any.
    var mechID: Int?
    /// Royale, a rocket launcher up to the eye: the mech it is locking onto, and for how long (`Launchers.swift`).
    var lockMech: Int?
    var lockT: Float = 0
    /// Royale, in the anti-mech suit (`kit.suit`): its rocket pistol, shield and battery, the pistol in the
    /// right (`Suit.swift`).
    var suitGuns = SuitGuns()

    var pos = float3.zero
    var vel = float3.zero
    var yaw: Float = 0
    var pitch: Float = 0
    var onGround = true
    var crouch: Float = 0
    var wantsCrouch = false
    var moveStepAccum: Float = 0
    /// Since a foot of theirs was last heard coming down (here: it isn't part of `Motion`, which goes to the other Macs).
    var sinceFoot: Float = 10
    /// Sliding, mantling, ziplines, skydiving and the rest: see Movement.swift.
    var motion = Motion()

    var health: Float = 100
    var armor: Float = 0
    /// When (`Game.time`) a building last came down on them: it can't again for a while (`Game.collapseGrace`).
    var collapseHitAt: Float = -100
    var alive = true
    var money = 800
    var kills = 0
    var deaths = 0
    /// This round only, for the cards shown after it. Damage is what actually came off the enemy's health.
    var roundKills = 0
    var roundDamage: Float = 0
    var roundHeadshots = 0
    /// The same over the whole match, for the cards at its end. Unlike `kills`, a teammate killed doesn't count.
    var matchKills = 0
    var matchDamage: Float = 0
    var matchHeadshots = 0

    /// Counts damage done to an enemy toward this round's cards and the match's.
    func credit(damage: Float, headshot: Bool = false) {
        roundDamage += damage
        matchDamage += damage
        if headshot {
            roundHeadshots += 1
            matchHeadshots += 1
        }
    }

    /// Counts an enemy killed toward this round's cards and the match's.
    func creditKill() {
        roundKills += 1
        matchKills += 1
    }

    var primary: WeaponKind? = nil
    var sidearm: WeaponKind = .pistol
    /// The anti-mech weapon, carried as well as the main gun and the sidearm: a rocket or grenade launcher, or none
    /// (`Launchers.swift`).
    var launcher: WeaponKind? = nil
    /// Territory matches: the class they are, and the gun they chose to come back with the next time, which says the
    /// class (nil until they choose: `classGun`).
    var soldierClass = SoldierClass.rifleman
    var wantedGun: WeaponKind?
    /// The area they asked to come back in, or -1 for wherever is nearest the fighting.
    var spawnChoice = -1
    /// Territory progress, for one match: how far each class is upgraded (0 to 4), points earned and not yet spent,
    /// and how many advances they have taken, which sets the next one's price.
    var classLevel = [0, 0, 0, 0]
    var xp = 0
    var advancesTaken = 0
    /// A bigger magazine for the primary, from upgrades. 0 leaves it as the gun comes.
    var bigMagazine = 0
    /// What the gunsmith has done to each gun, by slot: the main gun, the sidearm, then the launcher (which has
    /// nothing done to it). It is the gun's, and goes where the gun goes (`Game.buyMod`).
    var mods = [GunMods(), GunMods(), GunMods()]
    /// Seconds until the underbarrel launcher can fire again (`Attachments.swift`).
    var underbarrelCool: Float = 0
    /// Territory: the work done on each class gun (`SoldierClass.choices`), fitted to it each time it is handed out.
    var classGunMods = [GunMods](repeating: GunMods(), count: SoldierClass.choices.count)
    var magazineSize: Int { magazineSize(of: slot) }
    /// What the magazine of the gun in a slot holds, whichever is in hand.
    func magazineSize(of slot: Int) -> Int {
        if slot == 0 {
            let base = bigMagazine > 0 ? bigMagazine : primary.map { WeaponDef.def($0).magazine } ?? 0
            return Game.moddedMagazine(base, level: mods[0].magazine)
        }
        if slot == 2 { return launcher.map { WeaponDef.def($0).magazine } ?? 0 }
        return Game.moddedMagazine(WeaponDef.def(sidearm).magazine, level: mods[1].magazine)
    }
    /// Seconds since they died, and whether a wave of the returning dead went without them: see `Game.deathWatch`.
    var deadFor: Float = 0
    var missedWave = false
    /// Frag grenades carried: in the inventory's spaces (`Inventory.swift`), in every mode.
    var grenades: Int {
        get { kit.bag.count(.frag) }
        set { kit.bag.set(.frag, newValue) }
    }
    /// A grenade taken in hand to throw with the trigger, like a gun: 0 none, else its `GrenadeKind` (1 a frag, 2 a
    /// flashbang, 3 a smoke).
    var grenadeInHand: UInt8 = 0
    /// Flashbangs carried, likewise, and whether the grenade leaving the hand just now is one.
    var flashbangs: Int {
        get { kit.bag.count(.flash) }
        set { kit.bag.set(.flash, newValue) }
    }
    var throwingFlash: Bool { throwing == .flash }
    /// Smoke grenades carried, likewise (`Smoke.swift`).
    var smokes: Int {
        get { kit.bag.count(.smoke) }
        set { kit.bag.set(.smoke, newValue) }
    }
    /// What the grenade leaving the hand just now is.
    var throwing = GrenadeKind.frag
    /// Royale: the heal picked for the healing slot and the explosive for the explosive slot (`Inventory.swift`): what
    /// the heal key uses and the explosive key throws, takes in hand or plants. Each falls back to another they carry.
    var healPick = Consumable.patch
    var explosivePick = Explosive.frag
    /// Seconds of blindness and of deafness left, from a flashbang.
    var blind: Float = 0
    var deaf: Float = 0
    /// Enemies killed since they last died.
    var streak = 0
    /// Their own money, put by while their team has the underdog bonus and they have the most there is to spend.
    /// What they earn in that round goes here, and it is theirs again when the round ends.
    var bank: Int?
    /// Time left in a throw: pin out, arm back. The grenade leaves the hand when this runs out.
    var throwT: Float = 0
    /// A grenade in hand held wound up, the trigger down: its path is shown, and letting go throws it (`weaponLogic`).
    var throwAim = false
    /// The knife's slash under way, if any (`Knife.swift`).
    var melee = MeleeState()
    /// The anti-mech suit's katana: out or not, and the cut under way (`Katana.swift`).
    var katana = KatanaState()
    /// Where a bot means its next throw to land. A person's goes where they are looking.
    var grenadeTarget: float3?
    /// The fuse their frags are thrown with: on what they first hit, or on time (`UserCmd.impactFuse`).
    var impactFuse = false
    /// Their mech view is over the shoulder (`UserCmd.shoulderView`).
    var shoulderView = false
    /// Whether they carry a sidearm. Without one `sidearm` only remembers the last; with no gun at all they have the knife
    /// in hand (`knifeOnly`).
    var hasSidearm = true
    var useWasHeld = false
    /// The gun in hand, by slot: 0 the main gun, 1 the sidearm, 2 the launcher. `mag`, `reserve` and `mods` go by it.
    var slot = 1
    var mag = [0, WeaponDef.pistol.magazine, 0]
    var reserve = [0, WeaponDef.pistol.reserve, 0]
    var cooldown: Float = 0
    var reloadT: Float = 0
    var drawT: Float = 0
    var heat: Float = 0
    var recoil = float2.zero
    /// Of the kicks of shots fired down the sights, what is still to come into the view (right, up; radians): each comes
    /// in over a few hundredths of a second rather than all at once (`Game.applyViewKick`).
    var viewKick = float2.zero
    var shotIndex = 0
    /// Aiming down the sights (looking through the scope, on the marksman rifle). It stays on through a reload, the gun
    /// coming back up after it.
    var scoped = false
    /// How far the sights are up, 0 at the hip to 1 at the eye.
    var adsT: Float = 0
    var triggerHeld = false
    /// Riding helpless in a mech of theirs someone else's mind has (`MindControl.swift`).
    var captive = false
    /// Use held, commandeering a mech (`Commandeer.swift`): each press counts once.
    var mashHeld = false
    /// On foot, holding on to a mech they are fighting for (`Commandeer.swift`): its number, where on it they hold, in its
    /// own frame (right, up, forward), and the wait after being thrown off one before they can try again.
    var boarding: Int?
    var boardAt = float3()
    var boardCool: Float = 0
    /// Held fast by THE SEEKER's vines (`MechSeeker.swift`): the mech that holds them, and how near they are to tearing
    /// free (Jump, again and again: 1 is free).
    var vinedBy: Int?
    var vineFree: Float = 0
    var vineJumpHeld = false

    var hasBomb = false
    /// The `!god` cheat: nothing hurts them and their money doesn't run out (`Cheats.swift`).
    var god = false
    var plantT: Float = 0
    var defuseT: Float = 0

    // Presentation
    var anim = SoldierAnim()
    var skyVis: Float = 1
    var lampLight = float3.zero
    var lightTimer: Float = 0
    var lastHitFrom: float3? = nil
    var hurtFlash: Float = 0

    init(id: Int, name: String, team: Team, isPlayer: Bool) {
        self.id = id
        self.name = name
        self.team = team
        self.isPlayer = isPlayer
    }

    var hasPrimary: Bool { primary != nil }
    var hasLauncher: Bool { launcher != nil }

    /// The gun carried in a slot (0 the main gun, 1 the sidearm, 2 the launcher), if any.
    func gun(in slot: Int) -> WeaponKind? {
        switch slot {
        case 0: return primary
        case 1: return hasSidearm ? sidearm : nil
        default: return launcher
        }
    }

    func has(slot: Int) -> Bool { gun(in: slot) != nil }

    /// The gun a box of rounds is for: the one in hand, or with the launcher in hand (its rockets are bought on their
    /// own) the main gun, else the sidearm.
    var ammoGun: WeaponKind? { slot == 2 ? primary ?? gun(in: 1) : gun(in: slot) }

    /// The slot a gun goes in: launchers their own, handguns the sidearm's, the rest the main gun's.
    static func slot(for k: WeaponKind) -> Int { k.isLauncher ? 2 : WeaponDef.def(k).isHandgun ? 1 : 0 }

    /// Empties a slot and puts another weapon in hand: from the main gun the sidearm, from the sidearm the main gun,
    /// from the launcher the main gun, whichever of the others they have (with none, the knife).
    func remove(slot removed: Int) {
        switch removed {
        case 0: primary = nil
        case 1: hasSidearm = false
        default: launcher = nil
        }
        mods[removed] = GunMods()
        mag[removed] = 0
        reserve[removed] = 0
        reloadT = 0
        scoped = false
        heat = 0
        shotIndex = 0
        if slot == removed {
            let order = removed == 0 ? [1, 2] : removed == 1 ? [0, 2] : [0, 1]
            slot = order.first { has(slot: $0) } ?? 1
            drawT = alive && has(slot: slot) ? weapon.drawTime : 0
        }
    }

    /// Takes a specific gun, with the ammunition it was found with, and readies it.
    func equip(_ k: WeaponKind, mag newMag: Int, reserve newReserve: Int, mods newMods: GunMods = GunMods()) {
        let d = WeaponDef.def(k)
        let newSlot = Soldier.slot(for: k)
        mods[newSlot] = newMods
        if k.isLauncher {
            launcher = k
        } else if d.isHandgun {
            sidearm = k
            hasSidearm = true
        } else {
            primary = k
        }
        mag[newSlot] = newMag
        reserve[newSlot] = newReserve
        slot = newSlot
        holdingKnife = false
        holdingCharge = false
        reloadT = 0
        scoped = false
        heat = 0
        shotIndex = 0
        drawT = d.drawTime
    }

    var weapon: WeaponDef {
        if slot == 0, let p = primary { return WeaponDef.def(p) }
        if slot == 2, let l = launcher { return WeaponDef.def(l) }
        return WeaponDef.def(sidearm)
    }

    /// What is in the hand right now, which for the moment of a throw isn't either weapon.
    /// What the hands are posed for. The charge is held as a handgun is, one hand under it (`ChargeInHand.swift`).
    var heldWeapon: WeaponDef { chargeInHand ? WeaponDef.pistol : throwT > 0 || grenadeInHand != 0 ? WeaponDef.frag : weapon }
    /// Whether the grenade in their hand, held or being thrown, is a flashbang; a smoke.
    var flashInHand: Bool { grenadeInHand == 2 || (throwT > 0 && throwing == .flash) }
    var smokeInHand: Bool { grenadeInHand == 3 || (throwT > 0 && throwing == .smoke) }
    /// How many of a kind of grenade they carry.
    func carried(_ kind: GrenadeKind) -> Int {
        switch kind {
        case .frag: return grenades
        case .flash: return flashbangs
        case .smoke: return smokes
        case .cluster, .bomblet: return 0
        }
    }
    /// What is in their hands, as the number keys count it: 0 the main gun, 1 the sidearm, 2 a frag, 3 a flashbang, 4 the
    /// knife (taken in hand, or all there is), 5 the launcher, 6 a smoke, 7 the charge (`ChargeInHand.swift`).
    var holding: Int {
        chargeInHand ? 7 : grenadeInHand == 3 ? 6 : grenadeInHand != 0 ? Int(grenadeInHand) + 1 : holdingKnife || knifeOnly ? 4 : slot == 2 ? 5 : slot
    }
    /// The knife taken in hand on its own key, the guns put away (`Knife.swift`).
    var holdingKnife = false
    /// The charge taken in hand from the inventory, the guns put away: the trigger plants it (`ChargeInHand.swift`).
    var holdingCharge = false

    /// What the quick swap takes in hand: whatever was there before, grenades included. If that has gone (thrown,
    /// dropped) or is what they are holding, the other gun.
    /// The weapon's input tapped: from one gun to the other; from anything else (the knife, a grenade, the launcher, the
    /// charge), back to the gun last held; with no gun, the knife.
    var switchTarget: Int {
        switch holding {
        case 0: return hasSidearm ? 1 : 0
        case 1: return hasPrimary ? 0 : 1
        default:
            if !hasPrimary && !hasSidearm { return 4 }
            return (slot == 0 && hasPrimary) || !hasSidearm ? 0 : 1
        }
    }

    func swapTarget(before: Int) -> Int {
        let have: Bool
        switch before {
        case 0: have = hasPrimary
        case 1: have = hasSidearm
        case 2: have = grenades > 0
        case 3: have = flashbangs > 0
        case 6: have = smokes > 0
        case 5: have = hasLauncher
        case 7: have = hasBomb
        default: have = !kit.suit
        }
        if before != holding && have { return before }
        if holding == 5 { return hasPrimary ? 0 : 1 }
        return slot == 0 || !hasPrimary ? 1 : 0
    }

    var height: Float { lerp(Body.standHeight, Body.crouchHeight, crouch) }
    /// Where the camera sits in first person.
    var viewEye: float3 { eye + visualOffset }
    var eye: float3 { pos + float3(0, lerp(Body.standEye, Body.crouchEye, crouch) - motion.eyeDrop - (kit.downed ? Body.downedDrop : 0), 0) }
    /// The middle of the head and of the chest: where they're drawn, while something draws the soldier, so that bots aim
    /// at what they'd hit; otherwise where they'd be standing straight or crouched.
    var headCenter: float3 { anim.headPoint.map(placed) ?? pos + float3(0, height - 0.14, 0) }
    var chest: float3 { anim.chestPoint.map(placed) ?? pos + float3(0, height * 0.72, 0) }

    /// A point in the soldier's own space as drawn (x forward, y up, z right), where it is in the world.
    func placed(_ p: float3) -> float3 {
        (float4x4(translation: pos) * float4x4(rotationY: yaw + .pi / 2)).transformPoint(p)
    }

    var box: AABB {
        AABB(min: pos - float3(Body.halfWidth, 0, Body.halfWidth),
             max: pos + float3(Body.halfWidth, height, Body.halfWidth))
    }

    var forward: float3 { viewForward(yaw: yaw, pitch: pitch) }

    /// Hands over a weapon. Handguns replace the sidearm, launchers the launcher and everything else the primary. With `draw` the
    /// soldier also switches to it.
    func give(_ k: WeaponKind, draw: Bool = true) {
        let d = WeaponDef.def(k)
        let newSlot = Soldier.slot(for: k)
        // Someone with only the knife takes their first gun in hand whatever is asked.
        let draw = draw || knifeOnly
        if draw {
            holdingKnife = false
            holdingCharge = false
        }
        if k.isLauncher {
            launcher = k
        } else if d.isHandgun {
            sidearm = k
            hasSidearm = true
        } else {
            primary = k
        }
        mods[newSlot] = GunMods()
        mag[newSlot] = d.magazine
        reserve[newSlot] = d.reserve
        guard draw else { return }
        slot = newSlot
        reloadT = 0
        drawT = d.drawTime
        scoped = false
    }

    func resetForRound(at spawn: float3, facing: Float) {
        roundKills = 0
        roundDamage = 0
        roundHeadshots = 0
        pos = spawn
        vel = .zero
        yaw = facing
        pitch = 0
        crouch = 0
        wantsCrouch = false
        motion = Motion()
        if !alive {
            // Dead soldiers lose their kit, pistol and all: they start again with the knife (`Knife.swift`).
            primary = nil
            sidearm = .pistol
            hasSidearm = false
            launcher = nil
            mods = [GunMods(), GunMods(), GunMods()]
            armor = 0
            grenades = 0
            flashbangs = 0
            smokes = 0
        }
        blind = 0
        deaf = 0
        grenadeInHand = 0
        holdingKnife = false
        holdingCharge = false
        useWasHeld = false
        alive = true
        health = 100
        collapseHitAt = -100
        hasBomb = false
        plantT = 0
        defuseT = 0
        cooldown = 0
        reloadT = 0
        drawT = 0
        heat = 0
        recoil = .zero
        viewKick = .zero
        shotIndex = 0
        scoped = false
        adsT = 0
        triggerHeld = false
        throwAim = false
        captive = false
        lastHitFrom = nil
        hurtFlash = 0
        throwT = 0
        melee = MeleeState()
        grenadeTarget = nil
        slot = primary != nil ? 0 : 1
        let side = WeaponDef.def(sidearm)
        mag[1] = hasSidearm ? magazineSize(of: 1) : 0
        reserve[1] = hasSidearm ? side.reserve : 0
        if let p = primary {
            let d = WeaponDef.def(p)
            // The .50 keeps what it has left: its twelve rounds are all it gets (`FiftyCal.swift`).
            if !p.ownRounds {
                mag[0] = magazineSize(of: 0)
                reserve[0] = d.reserve
            }
        } else {
            mag[0] = 0
            reserve[0] = 0
        }
        mag[2] = magazineSize(of: 2)
        reserve[2] = 0
        anim.reset()
    }

}

extension WeaponDef {
    /// Each shotgun's sights in weapon space, the rear notch or aperture as high as the front bead's tip (measured from
    /// the models, `Tools/build_shotguns.py`).
    static let shotgunSights = (pistol: float3(0.1021, 0.0786, 0), pump: float3(0.0188, 0.123, 0), auto: float3(0.0152, 0.1452, 0))

    /// The HOWDAH 12: a double-barrelled 12-gauge pistol, the sidearm's slot. Two shells, one a barrel, a trigger each,
    /// then the barrels tip down to load two more. Nine pellets a barrel at 46.8: everything in them is 421, four lives
    /// without armour. Its pellets fly in a tight knot, the narrowest cone of the three, so a barrel lands whole a
    /// long way further than the others' do.
    static let pistolShotgun = WeaponDef(
        kind: .pistolShotgun, name: "HOWDAH 12", model: "pistol_shotgun",
        damage: 46.8, headMultiplier: 1.5, rangeFalloff: 0.45,
        interval: 0.22, automatic: false, magazine: 2, reserve: 16,
        reloadTime: Shotguns.howdahOpen + 2 * Shotguns.howdahPerShell + Shotguns.howdahClose, drawTime: 0.5, price: 650,
        spreadBase: 0.006, spreadMove: 0.02, heatPerShot: 0.01, heatMax: 0.02, kick: 0.055,
        moveScale: 0.98, killReward: 600, armorPen: 0.5,
        pellets: 9, pelletSpread: 0.012,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.1486, 0.0618, 0),
        muzzle: float3(0.3486, 0.0627, 0),
        support: float3(0.0, -0.01, -0.035),
        viewOffset: float3(0.1, -0.09, -0.34), viewYaw: 0.05, viewPitch: 0.04)

    /// The R-12: a 12-gauge pump. Ten pellets of 00 buck at 54: 540 if every one lands. Racked each shot, six in the
    /// tube and loaded a shell at a time (`Game.singleLoadStep`).
    static let pumpShotgun = WeaponDef(
        kind: .pumpShotgun, name: "R-12 PUMP", model: "pump_shotgun",
        damage: 54, headMultiplier: 1.5, rangeFalloff: 0.35,
        interval: 1.05, automatic: false, magazine: 6, reserve: 24,
        reloadTime: Shotguns.pumpOpen + 6 * Shotguns.pumpPerShell + Shotguns.pumpClose, drawTime: 0.75, price: 1800,
        spreadBase: 0.004, spreadMove: 0.03, heatPerShot: 0.0, heatMax: 0.0, kick: 0.045,
        moveScale: 0.92, killReward: 900, armorPen: 0.5,
        pellets: 10, pelletSpread: 0.034,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.1893, 0.0561, 0),
        muzzle: float3(0.6626, 0.092, 0),
        support: float3(0.3786, 0.075, 0),
        viewOffset: float3(0.165, -0.12, -0.34), viewYaw: 0.075, viewPitch: 0.02)

    /// The AUTO-12: an automatic 12-gauge fed from an 8-round box, four shots a second. Ten pellets at 31.5: 315 if
    /// every one lands, 58% of the pump's.
    static let autoShotgun = WeaponDef(
        kind: .autoShotgun, name: "AUTO-12", model: "auto_shotgun",
        damage: 31.5, headMultiplier: 1.5, rangeFalloff: 0.38,
        interval: 0.24, automatic: true, magazine: 8, reserve: 32,
        reloadTime: 3.0, drawTime: 0.8, price: 3100,
        spreadBase: 0.005, spreadMove: 0.035, heatPerShot: 0.006, heatMax: 0.02, kick: 0.03,
        moveScale: 0.88, killReward: 600, armorPen: 0.5,
        pellets: 10, pelletSpread: 0.039,
        modelScale: 1.0,
        modelRotation: .identity,
        gripOffset: float3(-0.1845, 0.0708, 0.0055),
        muzzle: float3(0.6452, 0.0897, 0),
        support: float3(0.4282, 0.0747, 0),
        viewOffset: float3(0.165, -0.12, -0.34), viewYaw: 0.075, viewPitch: 0.02)
}
