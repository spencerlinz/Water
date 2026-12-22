import Foundation
import simd

// Mechs, on a battle royale map that has them (`RoyaleRules.mechs`). Saved up for and bought at a buy station, a mech
// falls from the sky in front of it, crushing whatever it lands on, and stands there for its owner (or their squad) to
// climb in. Piloted, it walks faster than anyone runs and runs faster still, and tramples whoever it steps on.
//
// That is all it comes with, and half its armour. The rest is paid for a feature at a time, at any station, while it
// stands: the other half of its armour, the rotary cannon on its right arm, the pod of rockets on its left, the
// thrusters that dash it in short bursts (two charges that come back), and a great blade folded along its left forearm
// that swings out to cut down whatever is in front of it. It soaks up a great deal, but not everything: when it is
// wrecked the pilot is thrown clear, as they would be from a titan, and it blows up.
//
// The host runs it like everything else; the others are told where it is and what it is doing (`MechNet`), and pose its
// legs themselves from the same numbers. Its shape for bullets is the pose it is drawn in.
//
// There are three kinds (`Mech.Kind`), sold side by side: the first mech, all of the above; the ANVIL
// (`MechAnvil.swift`), a heavier, slower brawler with a plasma cannon in each fist, rocket boxes on its shoulders and a
// ground smash; and SYLVARA (`MechSylvara.swift`), a slender winged sniper that flies for a while and fires a rifle
// that charges for two seconds behind a laser, sold whole for a high price with nothing more to buy, and half as tough
// as the first. What differs between them is in their `Spec`; the static numbers below are the first mech's.

final class Mech {
    static let price = 10000

    /// What has been bought for it beyond its legs.
    struct Features: OptionSet, Hashable {
        let rawValue: UInt8
        static let armor = Features(rawValue: 1)
        static let cannon = Features(rawValue: 2)
        static let rockets = Features(rawValue: 4)
        static let boost = Features(rawValue: 8)
        static let sword = Features(rawValue: 16)
        /// The cleric's shield bubble (`MechCleric.swift`): bought apart, like the rest of a mech's features.
        static let bubble = Features(rawValue: 32)
        /// PHASM's cloak and its cluster grenades (`MechPhasm.swift`): bought apart, as the cleric's bubble is.
        static let cloak = Features(rawValue: 64)
        static let cluster = Features(rawValue: 128)
        /// SYLVARA's MK-Ultra Shot (`MindControl.swift`): the same bit as PHASM's grenades, which no SYLVARA has.
        static let ultra = cluster
        static let all: Features = [.armor, .cannon, .rockets, .boost, .sword]
        /// What every mech comes with: its main gun on the trigger (the first mech's rotary cannon, the ANVIL's plasma
        /// fists). Everything else is bought. (The gun keeps its line in the shops below, never shown while it's fitted.)
        static let starting: Features = [.cannon]

        /// What each costs, what it is called at a station, and what it does, in the order a station lists them (the
        /// first mech's; each kind has its own, `Spec.shop`).
        static let shop: [(feature: Features, price: Int, name: String, note: String)] = [
            (.armor, 5000, "MECH ARMOR", "The other half of its armor: 12,000 in all."),
            (.cannon, 3000, "MECH CANNON", "The rotary cannon on its right arm."),
            (.rockets, 3000, "MECH ROCKETS", "A pod of four rockets on its left arm."),
            (.boost, 2000, "MECH BOOST", "Thrusters: Jump dashes, two charges."),
            (.sword, 2500, "MECH SWORD", "A great blade on the left forearm."),
        ]
    }

    /// Which machine it is.
    enum Kind: UInt8, CaseIterable {
        /// The first mech: the rotary cannon, the rocket pod and the sword.
        case standard = 0
        /// The ANVIL (`MechAnvil.swift`): plasma fists, shoulder rockets and a ground smash.
        case anvil = 1
        /// SYLVARA (`MechSylvara.swift`): wings and a charged sniper rifle, bought whole.
        case sylvara = 2
        /// The cleric, GABRIEL (`MechCleric.swift`): a spear and a tower shield, the bubble bought after.
        case cleric = 3
        /// PHASM (`MechPhasm.swift`): the stealth climber, six limbs, a cloak, a big pistol and a blink, bought whole.
        case phasm = 4
        /// THE SEEKER (`MechSeeker.swift`): a vine-grown giant that punches buildings in, tears pieces out of them and
        /// throws them, poisons the ground it walks on and holds enemies in its vines; bought whole.
        case seeker = 5
        /// RAIJIN (`MechRaijin.swift`): a quick samurai with a lightning katana, a combo that bounces it about, a spin
        /// that stabs and drains whoever is behind it, and a beam out of its chest charged by the damage it does to mechs.
        case raijin = 6

        var spec: Spec {
            switch self {
            case .standard: return Spec.standard
            case .anvil: return Spec.anvil
            case .sylvara: return Spec.sylvara
            case .cleric: return Spec.cleric
            case .phasm: return Spec.phasm
            case .seeker: return Spec.seeker
            case .raijin: return Spec.raijin
            }
        }
    }

    /// What a kind of mech is: its price and armour, its body (in metres, at its full size), how it walks, and how its
    /// pilot sees. A class, so that a mech carries its own without copying it about.
    final class Spec {
        let kind: Kind
        /// What a station calls it, and its price with half its armour.
        let name: String
        let price: Int
        let maxHealth: Float
        let baseHealth: Float
        /// Its column for walking (`Mech.radius`, `Mech.height`).
        let radius: Float
        let height: Float
        let walkSpeed: Float
        let runSpeed: Float
        let dashSpeed: Float
        let dashTime: Float
        let dashCharges: Float
        let dashRecharge: Float
        /// How hard it gets up to speed, in metres a second each second.
        let accel: Float
        let reach: Float
        let embarkTime: Float
        // The body, standing straight.
        let hipHeight: Float
        let hipHalf: Float
        let thigh: Float
        let shin: Float
        let ankle: Float
        let waist: Float
        let shoulder: float3
        let cockpit: float3
        /// Its legs' shape for bullets: how thick the thigh, the shin and the foot.
        let thighR: Float
        let shinR: Float
        let footR: Float
        // Its walk (`Mech.pose`): half a step's length (`strideHalf`), how far the body bobs and leans, how high and how
        // far out each foot goes; how far the hips sway over the foot that is down and roll with it, how far the hull
        // twists with each step, and how far the feet turn out and dip their toes as they swing through.
        let strideBase: Float
        let strideGain: Float
        let bob: Float
        let lean: Float
        let liftBase: Float
        let liftGain: Float
        let footOut: Float
        let sway: Float
        let roll: Float
        let twist: Float
        let toeOut: Float
        let toeDip: Float
        /// Stepping on someone: how close to a foot coming down.
        let stompRadius: Float
        /// Its pilot's view (`Mech.view`): how far over the waist and to the right of it the middle of the view turns
        /// about, and how far behind that the eye is.
        let viewUp: Float
        let viewSide: Float
        let viewBack: Float
        /// Its parts (`Tools/build_mech.py`, `Tools/build_mech_anvil.py`, `Tools/build_mech_sylvara.py`): the file that
        /// says where their joints are.
        let parts: String
        /// Its features, as `Features.shop`.
        let shop: [(feature: Features, price: Int, name: String, note: String)]

        init(kind: Kind, name: String, price: Int, maxHealth: Float, baseHealth: Float, radius: Float, height: Float,
             walkSpeed: Float, runSpeed: Float, dashSpeed: Float, dashTime: Float, dashCharges: Float, dashRecharge: Float,
             accel: Float, reach: Float, embarkTime: Float, hipHeight: Float, hipHalf: Float, thigh: Float, shin: Float,
             ankle: Float, waist: Float, shoulder: float3, cockpit: float3, thighR: Float, shinR: Float, footR: Float,
             strideBase: Float, strideGain: Float, bob: Float, lean: Float, liftBase: Float, liftGain: Float, footOut: Float,
             sway: Float, roll: Float, twist: Float, toeOut: Float, toeDip: Float, stompRadius: Float,
             viewUp: Float, viewSide: Float, viewBack: Float, parts: String,
             shop: [(feature: Features, price: Int, name: String, note: String)]) {
            self.kind = kind; self.name = name; self.price = price; self.maxHealth = maxHealth; self.baseHealth = baseHealth
            self.radius = radius; self.height = height; self.walkSpeed = walkSpeed; self.runSpeed = runSpeed
            self.dashSpeed = dashSpeed; self.dashTime = dashTime; self.dashCharges = dashCharges; self.dashRecharge = dashRecharge
            self.accel = accel; self.reach = reach; self.embarkTime = embarkTime; self.hipHeight = hipHeight; self.hipHalf = hipHalf
            self.thigh = thigh; self.shin = shin; self.ankle = ankle; self.waist = waist; self.shoulder = shoulder; self.cockpit = cockpit
            self.thighR = thighR; self.shinR = shinR; self.footR = footR; self.strideBase = strideBase; self.strideGain = strideGain
            self.bob = bob; self.lean = lean; self.liftBase = liftBase; self.liftGain = liftGain; self.footOut = footOut
            self.sway = sway; self.roll = roll; self.twist = twist; self.toeOut = toeOut; self.toeDip = toeDip
            self.stompRadius = stompRadius; self.viewUp = viewUp; self.viewSide = viewSide; self.viewBack = viewBack
            self.parts = parts; self.shop = shop
        }

        /// Half a step's length at a speed: longer strides as it goes faster.
        func strideHalf(_ speed: Float) -> Float { Mech.size * (strideBase + strideGain * Swift.min(speed, 20)) }

        /// The first mech, from the numbers above.
        static let standard = Spec(
            kind: .standard, name: "MECH", price: Mech.price, maxHealth: Mech.maxHealth, baseHealth: Mech.baseHealth,
            radius: Mech.radius, height: Mech.height, walkSpeed: Mech.walkSpeed, runSpeed: Mech.runSpeed, dashSpeed: Mech.dashSpeed,
            dashTime: Mech.dashTime, dashCharges: Mech.dashCharges, dashRecharge: Mech.dashRecharge, accel: 28,
            reach: Mech.reach, embarkTime: Mech.embarkTime, hipHeight: Mech.hipHeight, hipHalf: Mech.hipHalf, thigh: Mech.thigh,
            shin: Mech.shin, ankle: Mech.ankle, waist: Mech.waist, shoulder: Mech.shoulder, cockpit: Mech.cockpit,
            thighR: 0.42 * Mech.size, shinR: 0.36 * Mech.size, footR: 0.45 * Mech.size,
            strideBase: 0.55, strideGain: 0.035, bob: 0.12, lean: 0.06, liftBase: 0.25, liftGain: 0.02, footOut: 0.05,
            sway: 0.05, roll: 0.03, twist: 0.05, toeOut: 0, toeDip: 0, stompRadius: Mech.stompRadius,
            viewUp: 2.2 * Mech.size, viewSide: 1.3 * Mech.size, viewBack: 8.5 * Mech.size, parts: "mech_parts.json", shop: Features.shop)
    }
    /// How much bigger it is built than the parts were drawn: three times, a fifteen-metre machine.
    static let size: Float = 3
    static let debug = ProcessInfo.processInfo.environment["MECH_DEBUG"] != nil
    /// Really tough: small arms barely mark it (`smallArms`), and it takes rockets to bring it down. It comes with half
    /// its armour; the rest is bought (`Features.armor`).
    static let maxHealth: Float = 12000
    static let baseHealth: Float = 6000
    /// What a bullet from a soldier's gun does to it, of what it would do to a soldier.
    static let smallArms: Float = 0.5
    /// Its body for walking: a column this wide and tall, which steps over what is lower than `step` (a car) and
    /// tramples anything smaller across than `trample` (lamp posts, trees, kiosks, props).
    static let radius: Float = 1.3 * size
    static let height: Float = 5.1 * size
    static let step: Float = 0.8 * size
    static let trample: Float = 3
    static let walkSpeed: Float = 12
    static let runSpeed: Float = 20
    static let dashSpeed: Float = 42
    static let dashTime: Float = 0.35
    static let dashCharges: Float = 2
    /// Seconds to get one dash back.
    static let dashRecharge: Float = 4
    static let dropTime: Float = 2.2
    static let dropHeight: Float = 230
    /// How close to its feet you must be to climb in.
    static let reach: Float = 1.3 * size + 3
    /// Seconds climbing in: lifted up to the cab on its crane (`MechBoarding.swift`).
    static let embarkTime: Float = 4.2
    /// Climbing out takes this much of the time climbing in does.
    static let leaveTimeScale: Float = 0.8
    /// The longest any mech takes to climb out of (for waiting on one in tests).
    static var longestLeave: Float { (Kind.allCases.map { $0.spec.embarkTime }.max() ?? embarkTime) * leaveTimeScale }

    // The body, standing straight (`mech_parts.json` has the drawn parts' own numbers).
    static let hipHeight: Float = 2.72 * size
    static let hipHalf: Float = 0.55 * size
    static let thigh: Float = 1.25 * size
    static let shin: Float = 1.3 * size
    static let ankle: Float = 0.25 * size
    static let waist: Float = 0.35 * size
    static let shoulder = float3(1.25, 1.35, 0) * size
    /// From the right shoulder to the cannon's muzzle, and from the left to the rocket pod's.
    static let gunMuzzle = float3(0.42, -0.55, -1.9) * size
    static let rocketMuzzle = float3(-0.57, -0.62, -0.9) * size
    /// From the waist: where the pilot looks out, in its cab: sitting forward, up to the glass, from the seat at
    /// `Tools/build_mech.py`'s `SEAT_EYE` (0, 1.55, -0.36), so the dash sits low and the frame out to the sides.
    static let cockpit = float3(0, 1.6, -0.5) * size
    /// The weak spot in its front, where a shot gets at the cockpit: its visor, before the seat.
    static let visorWeakSpot = float3(0, 1.45, -0.55) * size

    // The cannon.
    static let gunInterval: Float = 1 / 12
    static let gunDamage: Float = 15
    static let gunHead: Float = 1.3
    static let gunVsMech: Float = 60
    static let gunSpread: Float = 0.011
    /// How big a round is to someone on foot, and what its burst does to those round where it lands. (Mechs feel only the
    /// round itself.)
    struct Shell {
        /// How far off its middle it still strikes someone, m.
        var fat: Float
        /// Its burst: how far it reaches, and what it does in the middle, falling to 35% at the edge.
        var radius: Float
        var damage: Float
    }
    static let gunRound = Shell(fat: 0.3, radius: 1.6, damage: 9)
    static let spinUp: Float = 0.35
    static let heatPerShot: Float = 0.011
    static let coolPerSecond: Float = 0.3
    // The rockets.
    static let salvo = 4
    static let salvoGap: Float = 0.14
    static let rocketReload: Float = 7
    static let rocketSpeed: Float = 80
    static let blastRadius: Float = 7
    static let rocketDamage: Float = 110
    /// A rocket of a mech's against another mech: half what it once was (900), as every rocket's is.
    static let rocketVsMech: Float = 450
    /// A frag grenade going off against it.
    /// Where on it a hit at one point landed (`Game.hitZone`), and what that does to the damage.
    enum Zone {
        case weak, normal, tough
        var scale: Float {
            switch self {
            case .weak: return 1.5
            case .normal: return 1
            case .tough: return 0.5
            }
        }
        /// How near its cockpit, in the parts' own metres, counts as the cockpit.
        static let cockpitReach: Float = 0.75
    }
    static let fragVsMech: Float = 300
    /// A frag set to go off on contact, hitting a mech square: what it does to that one (in place of the blast's).
    static let fragDirect: Float = 1000
    // The sword: raised, brought down and across in front, then back; what it reaches, and what it does.
    static let swingTime: Float = 0.75
    static let swingStrike: Float = 0.42
    static let swingCooldown: Float = 0.6
    static let swordReach: Float = 15
    static let swordArc: Float = 1.25
    static let swordDamage: Float = 400
    static let swordVsMech: Float = 2500
    /// Where the blade's hinge is on the left forearm (from the shoulder, at the parts' own size), and how long it is
    /// swung out.
    static let swordHinge = float3(-1.07, -0.62, -0.78)
    static let swordLength: Float = 3.2 * size
    /// Stepping on someone: how close to a foot coming down.
    static let stompRadius: Float = 1.7

    let id: Int
    /// Which kind it is, and that kind's numbers.
    let kind: Kind
    let spec: Spec
    /// Who bought it, and their squad, whose members may climb in.
    var owner: Int
    var squad: Int
    var pilot: Int?
    var features: Features = .starting
    /// How far each feature bought has been taken, Mk I to III (`MechMarks.swift`), and whether it is on the tide in Mech
    /// Killstreak (every line one mark higher, Mk IV the top).
    var marks = Marks()
    var tide = false
    /// How long since it was last hurt: armour that seals itself starts after `sealAfter` (`Mech.seal`).
    var sinceHit: Float = 99
    /// Where it stands (between its feet, on the ground) and how it is moving.
    var pos: float3
    var vel = float3.zero
    /// Where it aims (its body and arms) and which way its legs walk.
    var yaw: Float
    var pitch: Float = 0
    var legYaw: Float
    var health: Float
    /// When (`Game.time`) a building last came down on it: it can't again for a while (`Game.collapseGrace`).
    var collapseHitAt: Float = -100
    var maxHealth: Float { armorTop }
    /// What it has over its full armour, from SYLVARA's mend round (`SylvaraRounds.swift`): a shield that goes first,
    /// up to as much again as its armour.
    var overshield: Float { Swift.max(0, health - maxHealth) }
    /// Seconds of its fall from the sky still to go.
    var dropT: Float = Mech.dropTime
    /// Bought: how high over the ground it hangs above the skyline before it falls (`SkyDrop.swift`); 0 for the old
    /// quick drop. And what is left of the hidden bubble it hangs in.
    var skyH: Float = 0
    var skyShield: Float = 0
    /// Whether it was falling at the last step (the roar as it is let go is heard once).
    var skyWasFalling = false
    /// Its walk: how far round the stride is, in radians.
    var stride: Float = 0
    var dashes: Float
    var dashT: Float = 0
    var dashDir = float2.zero
    /// The cannon: how far spun up (0 to 1), its barrels' turn, until its next shot, how hot (1 is too hot to fire
    /// until it is cool again), and whether it is firing.
    var spin: Float = 0
    var barrels: Float = 0
    var gunCool: Float = 0
    var heat: Float = 0
    var overheated = false
    var firing = false
    /// The rockets: until the pod is loaded again, and the rest of a salvo still to go.
    var rocketCool: Float = 0
    var salvoLeft = 0
    var salvoT: Float = 0
    var embarkT: Float = 0
    /// Climbing out: the way in played backward, `embarkT` running down to 0 (`MechBoarding.swift`), and then out.
    var leaving = false
    /// The sword (the ANVIL's smash): how far through a swing (0 for none), and until it can swing again.
    var swingT: Float = 0
    var swingCool: Float = 0
    var hurtFlash: Float = 0
    /// How hard the last blow was, 0–1 (`noteHit`): how far the hull is drawn rocking back from it.
    var hurtHard: Float = 0
    /// Each foot (left, then right) as it is turned from the legs, kept facing the way it was put down while it is down
    /// (`Game.turnFeet`), and the legs' yaw that was last seen there. Only to be seen: each Mac keeps its own.
    var footTurn: [Float] = [0, 0]
    var footTurnYaw: Float?
    /// Each foot where it stands while it is down (its sole's middle, on the ground) and which way the ground faces
    /// there, kept from when it came down; whether it was down when last seen; and, once lifted, how far it was from
    /// where its stride had it, made up as it swings (`Game.turnFeet`, `pose`). Only to be seen: each Mac keeps its own.
    var footAt: [float3?] = [nil, nil]
    var footNormal: [float3] = [float3(0, 1, 0), float3(0, 1, 0)]
    var footWasDown = [false, false]
    var footOff: [float3] = [.zero, .zero]
    /// The lie of the ground it walks on, eased: how far it rises for each metre east and south (`Game.turnFeet`). Its
    /// steps go shorter up and down a slope and its hips lower over it (`stepHalf`, `pose`). Each Mac's own.
    var grade = float2.zero
    /// On a client: someone else's mech's speed when last seen there, and how fast it is changing (metres a second each
    /// second), for its stride (`strideOn`).
    var seenSpeed: Float?
    var seenAccel: Float = 0
    /// A held use that got the pilot in shouldn't also get them out.
    var useHeld = true
    /// On a client: where the host last had it; and for its own pilot there, how far it is drawn from where it is
    /// after the host's word put it somewhere a little different, easing away (`NetGameClient.reconcileMech`).
    var netPos: float3?
    /// On a client, for everyone else's: its stride as the host last had it (`applyMechNet`).
    var netStride: Float?
    var visualOffset = float3.zero
    /// How much of the reach out from its hull to the shoulder its pilot's view turns about there is room for, 0 to 1
    /// (`Game.fitView`): less with a wall at that shoulder or a ceiling over it.
    var viewRoom: Float = 1
    /// Its pilot looks from over its shoulder (`Soldier.shoulderView`), so the view and its guns' aim turn about that.
    var shoulderView = false
    /// How far its hull is bowed after its pilot's look down, radians: about half as far as they look (`nodWanted`), so
    /// they see the street under them past the dash, and a little more of the dash too. Eased (`Game.turnFeet`).
    var nod: Float = 0
    /// As far as it bows: its pilot's eye stays inside `Spec.radius`, so it never leans into a wall.
    static let nodMost: Float = 0.42
    /// How much of a look down the hull takes, once well down; near level, almost none, so it stands straight in a fight.
    static var nodShare: Float = 0.55
    /// How quickly it follows, a second.
    static let nodRate: Float = 9
    var nodWanted: Float {
        let d = Swift.max(-pitch, 0)
        // (THE SEEKER's hull is always bowed, its eye far out in front already.)
        return Swift.min(Mech.nodShare * d * d / (d + 0.15), Mech.nodMost) * (isSeeker ? 0.4 : 1)
    }
    // The ANVIL's (`MechAnvil.swift`): which fist fires next (0 right, 1 left) and until it may; seconds of venting the
    // plasma cannons' heat still to go; which fist the punch is thrown with; and for drawing, how far each fist has
    // just kicked back from a shot (1 just fired, easing to 0).
    var plasmaSide = 0
    var plasmaCool: Float = 0
    var venting: Float = 0
    var fistKick: [Float] = [0, 0]
    // SYLVARA's (`MechSylvara.swift`): its flight's fuel (1 full); whether its thrusters hold it up, and whether they're
    // lifting it (Jump held); how far through its rifle's charge it is (seconds, 0 for none); for drawing, how far its
    // wings are spread (0 folded, 1 out) and their beat; when its jets were last heard; and where its laser falls while
    // it charges.
    var fuel: Float = 1
    var aloft = false
    var thrust = false
    var chargeT: Float = 0
    var wings: Float = 0
    var flap: Float = 0
    var jetT: Float = 0
    var laserEnd: float3?
    // Its moves in the air: how far through a barrel roll it is (seconds, 0 for none) and which way (-1 left, 1 right),
    // and how soon it may roll again; whether it hovers, and for drawing, how far it has settled into it; and the time
    // since Jump was last pressed (for a double tap).
    var rollT: Float = 0
    var rollDir: Float = 1
    var rollWait: Float = 0
    var hover = false
    var hoverK: Float = 0
    var jumpTapT: Float = 9
    // The cleric's (`MechCleric.swift`): whether its pilot holds its shield up, and how far it is raised (0 at its side,
    // 1 in front); its spear (`ClericSpear`); how far through a jab it is and the wait after one (seconds); how far
    // through a throw (seconds, 0 for none) and the wait before the next; how long since it caught the spear back; its
    // bubble's seconds left (0 for none), the wait before it can be put up again, the time to its next tick and what it
    // can still take of what's fired into it (`bubbleHealth` as it goes up); and
    // whether Fire was held last step, so a press throws and the next recalls.
    var guardUp = false
    var guardK: Float = 0
    var spear = ClericSpear()
    var jabT: Float = 0
    var jabCool: Float = 0
    /// Which of the spear's moves that is (`Mech.spearMoves`), and whether another is to follow it.
    var jabStep = 0
    var jabNext = false
    var throwT: Float = 0
    var spearCool: Float = 0
    var catchT: Float = 9
    var bubbleT: Float = 0
    var bubbleCool: Float = 0
    var bubbleTick: Float = 0
    var bubbleHP: Float = 0
    /// Where something has struck its bubble lately (which way from its middle) and when (`Game.time`), to be drawn.
    var bubblePings: [(dir: float3, born: Float)] = []
    var fireHeld = false
    /// On a client: whether the host's last word was that it was rolling.
    var rollHeard = false
    // SYLVARA's MK-Ultra Shot (`MindControl.swift`): how far through its charge (seconds, 0 for none) and the wait till
    // the next; which mech its pilot's mind is in (on the host), and while it is away, whose mind that is.
    var ultraT: Float = 0
    var ultraCool: Float = 0
    var mindIn: Int?
    var away: Int?
    // And a mech taken with it: the pilot riding helpless in it, and whose side it was on (on the host). `trance` is
    // the seconds left, of the mech taken and of the SYLVARA both.
    var captive: Int?
    var ownSquad: Int?
    var trance: Float = 0
    // SYLVARA's special rounds (`SylvaraRounds.swift`): the one in its chamber, and how long till the mend and the surge
    // can be loaded again. (The MK-Ultra round's wait is `ultraCool`.)
    var round: Mech.Round = .standard
    /// Whether its pilot held the load key (the grenade's) last step: a round is loaded as it goes down, not while held.
    var loadHeld = false
    var mendCool: Float = 0
    var surgeCool: Float = 0
    /// A surge round's electricity in it (on any mech): seconds of it left, and on the host, what each of its ticks does,
    /// how many are left, the time to the next and whose round it was.
    var surgeT: Float = 0
    var surgeTicks = 0
    var surgeTick: Float = 0
    var surgeHurt: Float = 0
    var surgeBy: Int?
    // Being commandeered (`Commandeer.swift`): by whom, how near they are to having it (1 theirs, 0 shaken off), and
    // how long is left of the fight.
    var contestBy: Int?
    /// Someone else on foot fighting them for it while it stands empty (`Commandeer.swift`): they press against them, as a
    /// pilot would, and win it for themselves.
    var contestRival: Int?
    var contest: Float = 0
    var contestLeft: Float = 0
    var contestSpark: Float = 0
    var mashT: (attack: Float, defend: Float) = (0, 0)
    /// PHASM's own (`MechPhasm.swift`): its cloak, insect mode and climbing, slide, pistol, grenades and blink.
    var phasm = PhasmState()
    /// THE SEEKER's own (`MechSeeker.swift`); and for any mech, the SEEKER whose vines hold it (slowed, kept down).
    var seeker = SeekerState()
    var vinedBy: Int?
    /// RAIJIN's own (`MechRaijin.swift`).
    var raijin = RaijinState()
    // Stuck (`MechStuck.swift`): how long its pilot has pushed it without it getting anywhere from where it was
    // (`stuckAt`), and how long they have held Crouch since to break free.
    var stuckT: Float = 0
    var freeT: Float = 0
    var stuckAt: float3?
    // Coming down to the ground (`Game.noteLanding`): the time since it last touched down (seconds) and how hard, 0–1;
    // for telling a touchdown, whether it was up last step, its height then and how fast it was sinking.
    var landT: Float = 9
    var landK: Float = 0
    var wasUp = false
    var lastY: Float?
    var sink: Float = 0
    /// What it last made heard (`MechSounds.swift`).
    var heard = MechHeard()
    /// Wrecked, kneeling, smoking, hopping (`MechStates.swift`).
    var states = MechState()

    init(id: Int, owner: Int, squad: Int, at p: float3, yaw: Float, kind: Kind = .standard) {
        self.id = id
        self.kind = kind
        spec = kind.spec
        self.owner = owner
        self.squad = squad
        pos = p
        self.yaw = yaw
        legYaw = yaw
        // What it comes with (`Mech.startingFeatures`): the rest is bought.
        features = Mech.startingFeatures(kind)
        health = features.contains(.armor) ? spec.maxHealth : spec.baseHealth
        dashes = spec.dashCharges
    }

    var landed: Bool { dropT <= 0 }
    var speed: Float { length(float2(vel.x, vel.z)) }
    var isAnvil: Bool { kind == .anvil }
    var isSylvara: Bool { kind == .sylvara }
    var isCleric: Bool { kind == .cleric }

    /// Where it is drawn and shot at while it falls.
    var shownPos: float3 { pos + visualOffset + float3(0, dropLift, 0) }
    /// Just over the top of it as drawn, `over` metres up, for what hangs over it (a squadmate's name tag, an enemy's
    /// armour bar): its own height, PHASM's lower as it goes down on its limbs, out from the wall it holds.
    func shownTop(over: Float) -> float3 {
        guard isPhasm else { return shownPos + float3(0, spec.height + over, 0) }
        let n = phasm.low > 0.01 ? phasm.shownNormal : float3(0, 1, 0)
        return shownPos + n * (spec.height * (1 - 0.6 * phasm.low) + over)
    }

    /// How far above the ground it still is, falling from the sky: slowing as its retros fire, but still coming down at
    /// about 25 m/s as it hits.
    var dropLift: Float {
        guard dropT > 0 else { return 0 }
        if skyH > 0 { return skyLift }
        let x = dropT / Mech.dropTime
        return Mech.dropHeight * (0.24 * x + 0.76 * x * x)
    }

    // MARK: its pose

    /// Where each part of it is, as joint frames in the world (x right, y up, z back; each at its joint): the same on
    /// every Mac, from where it is, how it is moving and its stride. `ground` gives the height under a point.
    struct Pose {
        var pelvis = float4x4.identity
        var torso = float4x4.identity
        var armR = float4x4.identity
        var armL = float4x4.identity
        var thigh = [float4x4](repeating: .identity, count: 2)
        var shin = [float4x4](repeating: .identity, count: 2)
        var foot = [float4x4](repeating: .identity, count: 2)
        var hip = [float3](repeating: .zero, count: 2)
        var knee = [float3](repeating: .zero, count: 2)
        var ankle = [float3](repeating: .zero, count: 2)
        // The ANVIL's (`MechAnvil.swift`): each forearm and fist, at its elbow, and each rocket box, at its mount; right
        // then left. (`armR` and `armL` are its upper arms.)
        var fore = [float4x4](repeating: .identity, count: 2)
        var pod = [float4x4](repeating: .identity, count: 2)
        /// SYLVARA's wings (`MechSylvara.swift`), each at its hinge: right, then left.
        var wing = [float4x4](repeating: .identity, count: 2)
        /// The cleric's (`MechCleric.swift`; `armR`, `armL` its upper arms and `fore` its forearms, as the ANVIL's): its
        /// shield at the grip on its back, its spear at its grip in the right hand, and the hinges of its tabard and cape.
        var shield = float4x4.identity
        var spear = float4x4.identity
        var tabard = float4x4.identity
        var cape = float4x4.identity
        /// PHASM's head, four arms and pistol (`MechPhasmPose.swift`).
        var phasm: PhasmPose?
        /// THE SEEKER's three claws at their hinges round its right wrist (`MechSeeker.swift`; its held boulder is `spear`,
        /// the vines down its front and back `tabard` and `cape`).
        var claws = [float4x4](repeating: .identity, count: 3)
    }

    func pose(ground: (float3) -> Float) -> Pose {
        pose(ground: ground) { xs, zs in
            var h = SIMD8<Float>(repeating: 0)
            for k in 0..<8 { h[k] = ground(float3(xs[k], 0, zs[k])) }
            return (h, h)
        }
    }

    /// Its pose, `ground` giving the height under its body and `soles` the ground under each point of a sole
    /// (`Game.mechSoles`). PHASM's may be down on its limbs (`phasmPose`).
    func pose(ground: (float3) -> Float, soles: (SIMD8<Float>, SIMD8<Float>) -> (land: SIMD8<Float>, top: SIMD8<Float>)) -> Pose {
        isPhasm ? phasmPose(ground: ground, soles: soles, probe: nil) : bipedPose(ground: ground, soles: soles)
    }

    /// Standing on two legs, walking.
    func bipedPose(ground: (float3) -> Float, soles: (SIMD8<Float>, SIMD8<Float>) -> (land: SIMD8<Float>, top: SIMD8<Float>)) -> Pose {
        var p = Pose()
        let sp = spec
        let base = shownPos
        let legs = float4x4(translation: base) * float4x4(rotationY: legYaw)
        let fwd = float3(-sin(legYaw), 0, -cos(legYaw)), right = float3(cos(legYaw), 0, -sin(legYaw))
        // In the air its legs hang, trailing a little, and don't walk: all the way from a little over a metre up (SYLVARA's
        // flying in from under one), reaching down for the ground as it comes in and leaving it as it lifts off. SYLVARA
        // flying, as its wings spread and with room under it, leans on into the flight, one knee drawn up and its toes
        // pointed (`MechSylvara.swift`). Come down, its knees give and its hips drop (`landingDip`).
        let above = base.y - ground(base)
        let hang = isSylvara && aloft ? saturate((above - 0.05) / 0.75) : saturate((above - 0.6) / 1.2)
        let fly = isSylvara ? saturate(wings) * saturate(above / (2 * Mech.size)) * (1 - 0.75 * saturate(hoverK)) : 0
        let dip = landingDip
        let moving = saturate(speed / sp.walkSpeed) * (1 - hang)
        let sf = surge
        let g = gait(hang: hang)
        let stride = footStride
        let drop = Mech.bobDrop(stride, g.bob)
        // The ANVIL drops into a smash, bending its knees; the first mech lunges into a sword's cut; SYLVARA braces to
        // fire; dashing, it crouches low on its thrusters; limping, its hips dip as the bad leg takes the weight.
        let blow = isAnvil ? smashPose : nil
        // The cleric leans into a jab, and crouches behind its shield raised (`MechCleric.swift`).
        let lunge = isCleric ? clericLunge : swingLunge
        let braced = brace * (1 - hang)
        let lame = limp * moving * (1 - sf)
        let badSide: Float = badLeg == 0 ? 1 : -1
        let onBad = lame > 0 ? pow(Swift.max(0, sin(stride - Mech.footfallPhase) * badSide), 2) * lame : 0
        var low = drop + g.sink + (blow?.crouch ?? 0) + dip * sp.landDrop + 0.18 * Mech.size * sf + 0.08 * Mech.size * braced
            + 0.2 * Mech.size * lunge + Mech.limpDip * sp.hipHeight * onBad + (isCleric ? Mech.clericBrace * Mech.size * guardEase : 0)
        // RAIJIN down into a move (`MechRaijin.swift`).
        if isRaijin { low += raijinLow * Mech.size }

        // The feet first: each that is down where it came down (`footAt`), on the ground under it with its sole to the
        // lie of the land; each swinging from where it lifted to where its stride puts it down, clear of the ground
        // under its way.
        var ankle = [float3](repeating: .zero, count: 2), level = [float3](repeating: .zero, count: 2)
        var facing = [float3](repeating: float3(0, 1, 0), count: 2)
        // How far a swinging sole is over what is under it, so a claw dipping its point doesn't dig into a step.
        var room = [Float](repeating: .greatestFiniteMagnitude, count: 2)
        let up = float3(0, 1, 0)
        let keep = landed && sf < 0.5 ? 1 - 2 * sf : 0
        for i in 0..<2 {
            let side: Float = i == 0 ? -1 : 1
            let plan = footPlan(i, g, base: base)
            let turn = legYaw + footTurn[i]
            let footRight = float3(cos(turn), 0, -sin(turn))
            let lift = plan.up * g.lift * (i == badLeg ? 1 - 0.3 * lame : 1)
            var foot = plan.at, n = up
            var standing = base.y
            if landed {
                let kept = keep > 0 ? footAt[i] : nil
                if plan.down {
                    if footWasDown[i], let a = kept {
                        foot = float3(plan.at.x + (a.x - plan.at.x) * keep, a.y, plan.at.z + (a.z - plan.at.z) * keep)
                        n = footNormal[i]
                    } else {
                        let r = soleRest(plan.at, turn: turn, soles: soles)
                        foot.y = r.y
                        n = r.n
                    }
                } else {
                    // How far it was from where its stride had it as it lifted, made up over the swing.
                    var off = float3.zero
                    if let a = kept { off = footWasDown[i] ? float3(a.x - plan.at.x, 0, a.z - plan.at.z) : footOff[i] * keep }
                    let k = plan.swing
                    let ease = k * k * (3 - 2 * k)
                    foot = plan.at + off * (1 - ease)
                    // Where it comes down: where its stride puts it, as far on as the mech goes meanwhile.
                    let rate = stepsRound ? Mech.turnStepRate : strideRate * (1 - sf)
                    let soon = Swift.min(plan.toLand / Swift.max(rate, 0.5), 1)
                    let land = base + footRight * (side * g.width) + g.dir * g.reach + float3(vel.x, 0, vel.z) * soon
                    let there = soleRest(land, turn: turn, soles: soles)
                    let here = soleRest(foot, turn: turn, soles: soles)
                    let from = kept ?? float3(foot.x, here.y, foot.z)
                    let fromN = kept != nil ? footNormal[i] : here.n
                    let way = float2(land.x - from.x, land.z - from.z)
                    let along = dot(way, way) > 0.01 ? simd_clamp(dot(float2(foot.x - from.x, foot.z - from.z), way) / dot(way, way), 0, 1) : ease
                    n = normalize(fromN + (there.n - fromN) * along)
                    var y = Swift.max(from.y + (there.y - from.y) * along + lift, here.y + 0.3 * lift)
                    // Setting down onto the ground right under it.
                    let settle = saturate((k - 0.8) / 0.2)
                    y += (here.y + lift - y) * settle * settle * (3 - 2 * settle)
                    foot.y = y - lift
                    room[i] = y - here.y
                }
                standing = foot.y + lift
            }
            level[i] = float3(plan.at.x, base.y + sp.ankle + lift, plan.at.z)
            let hung: float3 = base + right * (side * (sp.hipHalf + sp.footOut * Mech.size)) - fwd * (0.4 * Mech.size)
            foot += (hung - foot) * hang
            foot.y = standing + (base.y + 0.15 * Mech.size - standing) * hang
            n = normalize(n + (up - n) * Swift.max(hang, fly))
            if fly > 0 {
                let f = Mech.flyFeet[i] * Mech.size
                let flying = base + right * (side * (sp.hipHalf + sp.footOut * Mech.size) + f.x) + fwd * f.z + float3(0, f.y, 0)
                foot += (flying - foot) * fly
            }
            ankle[i] = foot + n * sp.ankle
            facing[i] = n
        }

        // Its weight going over the foot that is down: how far through its sway it is (-1–1) and how far its hips
        // roll with it (limping, further to the bad side).
        let sway = sp.sway > 0 ? sin(stride - Mech.footfallPhase) * moving * (1 - sf) : 0
        let swayRoll = sp.roll * sway + Mech.limpRoll * onBad * badSide
        // The hips low enough over the feet that neither leg reaches past a knee bent to 150° any more than it would on
        // level ground, swayed and rolled as they are. On a slope (`grade`), as low as either foot needs at either end
        // of its step, the whole stride through, so they don't pump up and down with each step; lower still over a foot
        // that is down a step, or kept further off than its stride has it. A slope across them, they roll a little with
        // it, the hull upright.
        let slope = landed ? grade * (1 - hang) : .zero
        let slopeRoll = simd_clamp(atan(slope.x * right.x + slope.y * right.z) * Mech.slopeRoll, -Mech.slopeRollMost, Mech.slopeRollMost)
        var under: Float = 0
        if landed && hang < 1 {
            let want = base.y + sp.hipHeight - low, r2 = sp.walkReach * sp.walkReach
            let middle = base + fwd * (0.3 * Mech.size * lunge)
            // At either end of a step on the slope, the hips swayed and rolled as far from the foot as they go.
            let swayMost = sp.sway * Mech.size * moving, rollMost = sp.roll * moving + Mech.limpRoll * lame
            for i in 0..<2 {
                let side: Float = i == 0 ? -1 : 1
                func over(_ a: float3, out: Float, raised: Float) -> Float {
                    let hip = middle + right * (side * sp.hipHalf + out)
                    let h2 = (a.x - hip.x) * (a.x - hip.x) + (a.z - hip.z) * (a.z - hip.z)
                    return Swift.max(0, want + raised - a.y - (r2 - Swift.min(h2, r2)).squareRoot())
                }
                let out = -sp.sway * Mech.size * sway, raised = side * sp.hipHalf * sin(slopeRoll + swayRoll)
                under = Swift.max(under, over(ankle[i], out: out, raised: raised) - over(level[i], out: out, raised: raised))
                let outMost = -side * swayMost, raisedMost = side * sp.hipHalf * sin(slopeRoll) + sp.hipHalf * sin(rollMost)
                for end: Float in [-1, 1] {
                    let off = right * (side * g.width) + g.dir * (end * g.reach)
                    let flat = base + off + float3(0, sp.ankle, 0)
                    let onSlope = flat + float3(0, slope.x * off.x + slope.y * off.z, 0)
                    under = Swift.max(under, over(onSlope, out: outMost, raised: raisedMost) - over(flat, out: outMost, raised: raisedMost))
                }
            }
            under = Swift.min(under, Mech.slopeDropMost * sp.hipHeight) * (1 - hang)
        }
        p.pelvis = legs * float4x4(translation: float3(0, sp.hipHeight - low - under, -0.3 * Mech.size * lunge))
            * float4x4(rotationZ: slopeRoll)
        if fly > 0 { p.pelvis = p.pelvis * float4x4(rotationX: -Mech.flyHips * fly) }
        if dip > 0 { p.pelvis = p.pelvis * float4x4(rotationX: -Mech.landHips * dip) }
        if sp.sway > 0 {
            // Its weight goes over the foot that is down: its hips shift that way and roll a little.
            p.pelvis = p.pelvis * float4x4(translation: float3(-sp.sway * Mech.size * sway, 0, 0)) * float4x4(rotationZ: swayRoll)
        }
        for i in 0..<2 {
            let side: Float = i == 0 ? -1 : 1
            let hip = p.pelvis.transformPoint(float3(side * sp.hipHalf, 0, 0))
            let turn = legYaw + footTurn[i]
            let footRight = float3(cos(turn), 0, -sin(turn)), footFwd = float3(-sin(turn), 0, -cos(turn))
            var a = ankle[i]
            // Never further than the leg reaches.
            let reach = sp.thigh + sp.shin - 0.02 * Mech.size
            let d = a - hip
            if length(d) > reach { a = hip + normalize(d) * reach }
            let knee = Mech.knee(hip: hip, ankle: a, forward: footFwd, thigh: sp.thigh, shin: sp.shin)
            p.hip[i] = hip
            p.knee[i] = knee
            p.ankle[i] = a
            p.thigh[i] = Mech.bone(from: hip, to: knee, right: footRight)
            p.shin[i] = Mech.bone(from: knee, to: a, right: footRight)
            // The foot turned the way it was put down, its sole to the ground it stands on.
            let n = facing[i]
            let back = normalize(n * dot(footFwd, n) - footFwd)
            p.foot[i] = float4x4(columns: (float4(cross(n, back), 0), float4(n, 0), float4(back, 0), float4(a, 1)))
            if fly > 0 { p.foot[i] = p.foot[i] * float4x4(rotationX: -Mech.flyToe * fly) }
            if sp.toeOut != 0 || sp.toeDip != 0 {
                // Splayed claws turn out a little, and dip their points as the foot swings through, never into what is
                // under it.
                let path = Mech.footPath(stride - Mech.footfallPhase + (i == 0 ? 0 : .pi), duty: g.duty)
                let dip = Swift.min(sp.toeDip * path.up * moving, asin(saturate(0.8 * room[i] / Swift.max(sp.sole.toe, 0.1))))
                p.foot[i] = p.foot[i] * float4x4(rotationY: -side * sp.toeOut) * float4x4(rotationX: -dip)
            }
        }
        // Leaning into a run and a climb (back, going down); dashing, into the thrust and then back against it as it
        // slows; bowed over a landing and braced to fire. The arms take all but the jolt of a landing back, so the guns
        // stay on their aim.
        let run = saturate((speed - sp.walkSpeed) / Swift.max(sp.runSpeed - sp.walkSpeed, 1))
        let into = saturate(dashT / 0.1)
        let walkLean = sp.lean * moving + 0.05 * run * moving * (1 - sf)
            + Mech.slopeLean * (slope.x * g.dir.x + slope.y * g.dir.z) * moving + nod
        let bend = sf * (0.18 * into - 0.1 * (1 - into)) + Mech.landBow * dip + 0.06 * braced
        let settle = (Mech.landHips - Mech.landJolt) * dip
        // The hull twists a little against the legs with each step, the arms turning back so the guns stay on the aim.
        let walkTwist = sp.twist * moving * (1 - sf) * cos(stride - Mech.footfallPhase)
        if isAnvil {
            anvilUpperBody(&p, lean: walkLean, bend: bend, settle: settle, twist: walkTwist, upright: slopeRoll)
            return p
        }
        if isPhasm {
            phasmUpperBody(&p, lean: walkLean, bend: bend, settle: settle, twist: walkTwist, upright: slopeRoll)
            return p
        }
        if isCleric {
            clericUpperBody(&p, lean: walkLean, bend: bend, settle: settle, twist: walkTwist, upright: slopeRoll)
            return p
        }
        if isSeeker {
            seekerUpperBody(&p, lean: walkLean, bend: bend, settle: settle, twist: walkTwist, upright: slopeRoll)
            return p
        }
        if isRaijin {
            raijinUpperBody(&p, lean: walkLean, bend: bend, settle: settle, twist: walkTwist, upright: slopeRoll)
            return p
        }
        let lean = walkLean + Mech.flyLean * fly
        // A sword stroke: the body winds back, then turns through the cut; the left arm goes up and comes down across.
        let cut = swingPose
        p.torso = p.pelvis * float4x4(translation: float3(0, sp.waist, 0)) * float4x4(rotationZ: -slopeRoll)
            * float4x4(rotationY: yaw - legYaw + cut.twist + walkTwist)
            * float4x4(rotationX: -lean - cut.bow - bend)
        // Flying, the arms take back what the body and hips lean, so the rifle stays on its aim.
        let aimPitch = simd_clamp(pitch + walkLean, -0.95, 0.7) + (Mech.flyLean + Mech.flyHips) * fly + bend + settle
        p.armR = p.torso * float4x4(translation: sp.shoulder) * float4x4(rotationY: -walkTwist) * float4x4(rotationX: aimPitch)
        p.armL = p.torso * float4x4(translation: sp.shoulder * float3(-1, 1, 1)) * float4x4(rotationY: cut.sweep - walkTwist)
            * float4x4(rotationX: aimPitch + cut.raise)
        if isSylvara {
            sylvaraCarry(&p, twist: walkTwist)
            sylvaraWings(&p)
            if rollT > 0 { sylvaraRoll(&p) }
        }
        return p
    }

    /// How far through a sword stroke it is, as angles: the body's twist and bow, and the left arm's sweep across and
    /// raise over where it aims (all 0 outside a stroke). Wound up, then cut down and across from the left to the right, then back.
    var swingPose: (twist: Float, bow: Float, sweep: Float, raise: Float) {
        guard swingT > 0 else { return (0, 0, 0, 0) }
        let t = swingT / Mech.swingTime
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        let up = ease(t / 0.35)
        let down = ease((t - 0.35) / 0.25)
        let back = ease((t - 0.7) / 0.3)
        let twist = (0.45 * up - 0.95 * down) * (1 - back)
        let bow = 0.25 * down * (1 - back)
        let sweep = (0.5 * up - 0.8 * down) * (1 - back)
        let raise = (2.3 * up - 2.7 * down) * (1 - back)
        return (twist, bow, sweep, raise)
    }

    /// The blade, folded along the forearm, or swung out through a stroke: 0 folded, 1 out.
    var bladeOut: Float {
        guard swingT > 0 else { return 0 }
        let t = swingT / Mech.swingTime
        return saturate(t / 0.2) * (1 - saturate((t - 0.85) / 0.15))
    }

    /// The knee of a leg from its hip to its ankle, bent forward.
    static func knee(hip: float3, ankle: float3, forward: float3, thigh a: Float = Mech.thigh, shin b: Float = Mech.shin) -> float3 {
        let d = ankle - hip
        let l = simd_clamp(length(d), abs(a - b) + 0.01, a + b - 0.003)
        let down = d / Swift.max(length(d), 1e-4)
        var out = forward - down * dot(forward, down)
        out = length(out) > 1e-4 ? normalize(out) : forward
        let cosA = simd_clamp((a * a + l * l - b * b) / (2 * a * l), -1, 1)
        return hip + down * (a * cosA) + out * (a * (1 - cosA * cosA).squareRoot())
    }

    /// A bone's frame: at `from`, its y running back up the bone (a part is drawn hanging down its own -y).
    static func bone(from a: float3, to b: float3, right: float3) -> float4x4 {
        let y = normalize(a - b)
        var x = right - y * dot(right, y)
        x = length(x) > 1e-4 ? normalize(x) : float3(1, 0, 0)
        let z = cross(x, y)
        return float4x4(columns: (float4(x, 0), float4(y, 0), float4(z, 0), float4(a, 1)))
    }

    /// Where the pilot looks out, and the muzzles, as posed: the first mech's cannon and rocket pod, the ANVIL's right
    /// fist and the middle of its right rocket box, SYLVARA's rifle.
    func cockpit(_ p: Pose) -> float3 { p.torso.transformPoint(spec.cockpit) }
    func gunMuzzle(_ p: Pose) -> float3 {
        isPhasm ? phasmMuzzle(p) : isRaijin ? corePoint(p) : isCleric || isSeeker ? p.spear.transformPoint(.zero)
            : isAnvil ? fistMuzzle(p, 0) : isSylvara ? p.armR.transformPoint(Mech.sylvaraMuzzle) : p.armR.transformPoint(Mech.gunMuzzle)
    }
    func rocketMuzzle(_ p: Pose) -> float3 {
        isPhasm ? phasmMuzzle(p) : isRaijin ? corePoint(p) : isCleric || isSeeker ? p.spear.transformPoint(.zero)
            : isAnvil ? podTube(p, 0, 4) : isSylvara ? p.armR.transformPoint(Mech.sylvaraMuzzle) : p.armL.transformPoint(Mech.rocketMuzzle)
    }

    /// Whether a point is inside its shape (`shapes`), or within `margin` of it.
    func holds(_ q: float3, _ p: Pose, margin: Float = 0) -> Bool {
        shapes(p).contains { c in
            let ab = c.b - c.a
            let t = saturate(dot(q - c.a, ab) / Swift.max(dot(ab, ab), 1e-6))
            return length(q - (c.a + ab * t)) < c.r + margin
        }
    }

    /// Its shape for bullets: capsules round the hull, the arms and each leg, as posed.
    func shapes(_ p: Pose) -> [(a: float3, b: float3, r: Float)] {
        if isAnvil { return anvilShapes(p) }
        if isSylvara { return sylvaraShapes(p) }
        if isCleric { return clericShapes(p) }
        if isSeeker { return seekerShapes(p) }
        if isRaijin { return raijinShapes(p) }
        if isPhasm { return phasmShapes(p) }
        let k = Mech.size
        var out: [(float3, float3, Float)] = [
            (p.torso.transformPoint(float3(-0.75, 0.95, 0.05) * k), p.torso.transformPoint(float3(0.75, 0.95, 0.05) * k), 1.0 * k),
            (p.pelvis.transformPoint(float3(-0.45, 0.1, 0) * k), p.pelvis.transformPoint(float3(0.45, 0.1, 0) * k), 0.5 * k),
            (p.armR.transformPoint(float3(0.3, -0.4, 0.2) * k), p.armR.transformPoint(Mech.gunMuzzle + float3(0, 0, 0.3) * k), 0.42 * k),
            (p.armL.transformPoint(float3(-0.4, -0.45, 0.4) * k), p.armL.transformPoint(Mech.rocketMuzzle + float3(0, 0, 0.2) * k), 0.55 * k),
        ]
        for i in 0..<2 {
            out.append((p.hip[i], p.knee[i], 0.42 * k))
            out.append((p.knee[i], p.ankle[i], 0.36 * k))
            let heel = p.ankle[i] + float3(0, -0.12, 0) * k
            out.append((heel, heel + float3(-sin(legYaw), 0, -cos(legYaw)) * 0.5 * k, 0.25 * k))
        }
        return out
    }

    /// The view a pilot has: from the cockpit (`spec.cockpit`), turned with the hull. Where it aims is where the middle
    /// of that view meets something (`Game.mechAim`).
    static func view(of m: Mech, yaw: Float, pitch: Float) -> (eye: float3, forward: float3, pivot: float3) {
        let fwd = viewForward(yaw: yaw, pitch: pitch)
        let pivot = viewPivot(of: m, yaw: yaw)
        return (pivot, fwd, pivot)
    }

    /// Watching a pilot over their shoulder (a spectator's third person): from behind and above the hull, over its
    /// right shoulder.
    static func chaseView(of m: Mech, yaw: Float, pitch: Float) -> (eye: float3, forward: float3, pivot: float3) {
        let fwd = viewForward(yaw: yaw, pitch: pitch)
        let sp = m.spec
        let side = float3(cos(yaw), 0, -sin(yaw)) * sp.viewSide
        let pivot = viewRoot(of: m) + (float3(0, sp.viewUp, 0) + side) * m.viewRoom
        return (pivot - fwd * sp.viewBack, fwd, pivot)
    }

    /// What the middle of a pilot's view turns about: over the hull's right shoulder (the ANVIL's, over its dome,
    /// between its rocket boxes), reached out to from the middle of the hull as far as there is room (`viewRoom`), so it
    /// is never inside a wall or a ceiling.
    static func viewPivot(of m: Mech, yaw: Float) -> float3 {
        viewRoot(of: m) + viewReach(of: m, yaw: yaw) * m.viewRoom
    }

    /// The middle of the hull, where a pilot's view reaches out to its shoulder from (`viewPivot`); PHASM's, off whatever
    /// it holds.
    static func viewRoot(of m: Mech) -> float3 {
        let sp = m.spec
        if m.isPhasm {
            let k = phasmLowK(m)
            return m.shownPos + float3(0, (sp.hipHeight + sp.waist) * (1 - k), 0) + m.phasm.shownNormal * (0.6 * k)
        }
        return m.shownPos + float3(0, sp.hipHeight + sp.waist, 0)
    }

    /// From the middle of the hull out to the shoulder a pilot's view turns about, at `yaw`, with nothing in the way:
    /// up and to the right; PHASM's, low or standing, out from whatever it holds (the view itself stays level).
    static func viewReach(of m: Mech, yaw: Float) -> float3 {
        let sp = m.spec
        // The cockpit, turned with the hull (not its walk's sway: that's for the eye, `Presenter`).
        if m.shoulderView {
            // Piloted from behind: the view turns about the hull's right shoulder instead of the seat.
            let side = float3(cos(yaw), 0, -sin(yaw)) * sp.viewSide
            if m.isPhasm {
                let k = phasmLowK(m)
                return float3(0, sp.viewUp * (1 - k) + 1.6 * k, 0) + m.phasm.shownNormal * (3.6 * k) + side
            }
            return float3(0, sp.viewUp, 0) + side
        }
        let c = sp.cockpit
        let seat = float3(c.x * cos(yaw) + c.z * sin(yaw), c.y, -c.x * sin(yaw) + c.z * cos(yaw))
        if m.isPhasm {
            let k = phasmLowK(m)
            return seat * (1 - k) + float3(0, 1.6 * k, 0) + m.phasm.shownNormal * (1.2 * k)
        }
        return seat
    }

    /// How far down on its limbs PHASM is drawn, eased: 0 standing, 1 low.
    private static func phasmLowK(_ m: Mech) -> Float {
        let l = m.phasm.low
        return l * l * (3 - 2 * l)
    }

    /// How far a pilot's view keeps from anything drawn, metres: its shoulder, and its eye pulled in from behind.
    static let viewClearance: Float = 0.3
    /// How fat the ray pulling a pilot's eye in is (`Game.mechEyeBack`): wider than a window or a doorway is half.
    static let viewRadius: Float = 0.8

    /// The yaw and pitch that put the middle of a pilot's view, and so its guns, on a point. The view's pivot moves
    /// with the yaw, so a few turns settle it.
    static func aim(at t: float3, from m: Mech, yaw guess: Float) -> (yaw: Float, pitch: Float) {
        var yaw = guess, pitch: Float = 0
        for _ in 0..<4 {
            let to = t - viewPivot(of: m, yaw: yaw)
            let d = length(to)
            guard d > 0.5 else { break }
            yaw = atan2(-to.x, -to.z)
            pitch = asin(simd_clamp(to.y / d, -1, 1))
        }
        return (yaw, pitch)
    }
}

/// Something fired that flies until it meets something: a rocket from a mech's pod or a rocket launcher, or a grenade
/// from a grenade launcher. A rocket launcher's homes on the mech it was locked onto.
struct Projectile {
    enum Kind: UInt8 {
        case mechRocket = 0, rocket, grenade
        /// The anti-mech suit's rocket pistol (`Suit.swift`): small, quick, drifting onto a mech near the crosshair.
        case suitRocket = 3
        /// A local's rocket, fired from the hip at a mech (`RoyaleNPC.swift`).
        case localRocket = 4
        /// A bolt from one of the ANVIL's plasma cannons (`MechAnvil.swift`): no round, only light, quick and straight.
        case plasma = 5
        /// A boulder THE SEEKER tore out of a building and threw (`MechSeeker.swift`): concrete, or brick.
        case boulder = 6, boulderBrick = 7

        /// What it does going off: to soldiers within `radius` (most at the middle), and to a mech.
        var blast: (radius: Float, soldier: Float, mech: Float) {
            switch self {
            case .mechRocket: return (Mech.blastRadius, Mech.rocketDamage, Mech.rocketVsMech)
            case .rocket: return (6, 150, Launchers.rocketVsMech)
            case .grenade: return (4.5, 105, Launchers.grenadeVsMech)
            case .suitRocket: return (Suit.rocketBlast, Suit.rocketVsSoldier, Suit.rocketVsMech)
            case .localRocket: return (5.5, 90, Game.npcRocketVsMech)
            case .plasma: return (Mech.plasmaSplash, Mech.plasmaDamage, Mech.plasmaVsMech)
            case .boulder, .boulderBrick: return Mech.rockBlast
            }
        }
        /// How fast it turns onto the mech it homes on, in radians a second.
        var homingTurn: Float { self == .suitRocket ? Suit.rocketTurn : Launchers.homingTurn }
        var weaponName: String {
            switch self {
            case .mechRocket: return "Mech rockets"
            case .rocket, .localRocket: return "ROCKET LAUNCHER"
            case .grenade: return "GRENADE LAUNCHER"
            case .suitRocket: return Suit.rocketName
            case .plasma: return "Plasma cannon"
            case .boulder, .boulderBrick: return Mech.rockName
            }
        }
        /// The launcher's rocket, the locals' and a mech's: the heavy ones, that go off with a bigger blast
        /// (`Game.presentRocketBlast`).
        var heavy: Bool { self == .rocket || self == .localRocket || self == .mechRocket }
        /// How hard it falls, as a share of everything else's.
        var gravity: Float { self == .grenade || isBoulder ? 1 : 0 }
        var life: Float { self == .grenade ? 6 : self == .plasma ? Mech.plasmaLife : isBoulder ? 14 : 5 }
        var isBoulder: Bool { self == .boulder || self == .boulderBrick }
    }

    var kind: Kind = .mechRocket
    var pos: float3
    var vel: float3
    var shooter: Int
    var mech: Int
    var life: Float = 5
    /// The mech it homes on, if it was locked when it left.
    var target: Int?
    /// How much harder than the first mark it hits: the mark of what fired it (`Mech.power`).
    var power: Float = 1
}

extension Game {
    // MARK: finding

    func mech(_ id: Int?) -> Mech? { id.flatMap { i in mechs.first { $0.id == i } } }
    func mech(piloting s: Soldier) -> Mech? { mech(s.mechID) }
    /// The mech the soldier bought last that is still standing (they may have bought another while one stood).
    func ownMech(_ s: Soldier) -> Mech? { mechs.filter { $0.owner == s.id && !$0.wrecked }.max { $0.id < $1.id } }
    /// The mech a station's upgrades are for: the one of their own they pilot, else the one they bought last.
    func upgradeMech(_ s: Soldier) -> Mech? {
        if let m = mech(piloting: s), m.owner == s.id { return m }
        return ownMech(s)
    }
    /// The mech a station's battery is for: the one they pilot (anyone's), else the one they bought last.
    func batteryMech(_ s: Soldier) -> Mech? { mech(piloting: s) ?? ownMech(s) }
    /// Its armour charged full: `RoyaleShopItem.mechBatteryShare` of what it costs, for as much as it has lost.
    func mechBatteryPrice(_ m: Mech) -> Int {
        Game.priceForShare(Int(Float(m.spec.price) * RoyaleShopItem.mechBatteryShare), of: Swift.max(0, 1 - m.health / Swift.max(m.maxHealth, 1)))
    }

    /// The mech a soldier could climb into from where they are: their own or their squad's, landed and empty (not
    /// wrecked, not in a hop).
    func mechToBoard(_ s: Soldier) -> Mech? {
        guard s.alive, !s.kit.downed, s.mechID == nil, s.boardCool <= 0 else { return nil }
        return mechs.first { m in
            m.landed && m.pilot == nil && m.away == nil && !m.wrecked && !m.hopping && m.contestBy == nil && (m.owner == s.id || m.squad == s.squad)
                && length(float2(m.pos.x - s.pos.x, m.pos.z - s.pos.z)) < m.spec.reach && abs(m.pos.y - s.pos.y) < 3
        }
    }

    // MARK: buying

    /// Whether a soldier may buy a mech now: on a map with them. One of their own still standing, or in a mech, they may
    /// still buy another: it drops in by the station, and the first stays where it is, still theirs.
    func canBuyMech(_ s: Soldier) -> Bool {
        // In Mech Killstreak the mech is picked, not bought.
        royaleRules.mechs && royale?.killstreak == nil
    }

    /// Calls a mech (of `kind`) down in front of the station a soldier is at. On the host.
    @discardableResult
    func callMech(for s: Soldier, kind: Mech.Kind = .standard) -> Mech? {
        let sp = kind.spec
        guard let st = buyStation(near: s) else { return nil }
        let face = float2(sin(st.yaw), cos(st.yaw))
        // Somewhere open in front of the station, then further round it.
        var spot: float3?
        for k in 0..<120 where spot == nil {
            let a = Float(k) * 2.39996, d: Float = 9 + Float(k) * 0.45
            let q = float2(st.pos.x, st.pos.z) + (k == 0 ? face * d : float2(cos(a), sin(a)) * d)
            let y = mechGround(float3(q.x, st.pos.y + 1, q.y))
            guard abs(y - st.pos.y) < 2.5, world.waterLevel(q.x, q.y).map({ $0 < y + 0.5 }) ?? true else { continue }
            let p = float3(q.x, y, q.y)
            guard !mechBlocked(p, sp) else { continue }
            // Open sky over it all the way up to where it hangs before it falls (`SkyDrop.swift`).
            if world.raycast(origin: p + float3(0, sp.height + 0.2, 0), dir: float3(0, 1, 0), maxT: skyDropHeight(over: p) + 20) != nil { continue }
            // Not onto another mech (theirs, standing by the station they buy another at).
            if mechs.contains(where: { length(float2($0.pos.x - p.x, $0.pos.z - p.z)) < $0.spec.radius + sp.radius + 1.5 }) { continue }
            spot = p
        }
        guard let p = spot else { return nil }
        mechSerial += 1
        let toStation = float2(st.pos.x - p.x, st.pos.z - p.z)
        // Facing whoever called it.
        let m = Mech(id: mechSerial, owner: s.id, squad: s.squad, at: p, yaw: atan2(-toStation.x, -toStation.y), kind: kind)
        // Down out of the clouds to hang over the skyline, then dropped (`SkyDrop.swift`).
        skyDrop(m)
        mechs.append(m)
        return m
    }

    // MARK: getting in and out

    /// Climbs in. On the host.
    func boardMech(_ s: Soldier, _ m: Mech) {
        m.pilot = s.id
        m.embarkT = 0
        m.leaving = false
        m.useHeld = true
        m.yaw = s.yaw
        // Lifted in by its arm: its hull turns to them, as far as it can over its knees, to reach down in front of them.
        if m.boardsByHand {
            let to = float2(s.pos.x - m.pos.x, s.pos.z - m.pos.z)
            let toward = length(to) > 0.5 ? atan2(-to.x, -to.y) : m.legYaw
            m.yaw = m.legYaw + simd_clamp(wrapAngle(toward - m.legYaw), -1.2, 1.2)
        }
        m.pitch = 0
        s.mechID = m.id
        s.scoped = false
        s.reloadT = 0
        s.grenadeInHand = 0
        s.kit.using = nil
        if s === player { onSound?(.mechBoard(m.kind)) }
    }

    /// Gets out, beside it, or thrown up and clear when it is wrecked.
    func leaveMech(_ s: Soldier, _ m: Mech, ejected: Bool, at feet: float3? = nil) {
        let climbedOut = m.leaving
        m.pilot = nil
        m.firing = false
        m.leaving = false
        s.mechID = nil
        if s === player && !ejected && !climbedOut { onSound?(.mechLeave(m.kind)) }
        // Out of SYLVARA's scope too: still scoped, they would be aiming down their own sights on foot, and no sprint.
        s.scoped = false
        let p = pose(of: m)
        let right = float3(cos(m.yaw), 0, -sin(m.yaw))
        if ejected {
            s.pos = cockpit(of: m, p) + float3(0, 1.5, 0)
            s.vel = float3(0, 16, 0) - right * 2 + float3(-sin(m.yaw), 0, -cos(m.yaw)) * 3
            s.onGround = false
            return
        }
        // Where the way out set them down, if there is room to stand there.
        if let q = feet {
            let g = world.groundHeight(at: q + float3(0, 3.5, 0), radius: 0.3)
            if !world.overlaps(AABB(min: float3(q.x - 0.3, g + 0.1, q.z - 0.3), max: float3(q.x + 0.3, g + 1.75, q.z + 0.3))) {
                s.pos = float3(q.x, g, q.z)
                s.vel = .zero
                return
            }
        }
        // Beside it, on whichever side there is room.
        for side in [float3](arrayLiteral: right, -right, float3(sin(m.yaw), 0, cos(m.yaw)), float3(-sin(m.yaw), 0, -cos(m.yaw))) {
            let q = m.pos + side * (m.spec.radius + 1.2)
            let g = world.groundHeight(at: q + float3(0, 3.5, 0), radius: 0.3)
            if !world.overlaps(AABB(min: float3(q.x - 0.3, g + 0.1, q.z - 0.3), max: float3(q.x + 0.3, g + 1.75, q.z + 0.3))) {
                s.pos = float3(q.x, g, q.z)
                s.vel = .zero
                return
            }
        }
        s.pos = m.pos + float3(0, m.spec.height + 0.3, 0)
        s.vel = .zero
    }

    /// How it stands this moment. `boarding`: bowed and reaching, as it lifts its pilot in (`MechBoarding.swift`); false,
    /// how it would kneel without.
    func pose(of m: Mech, boarding: Bool = true) -> Mech.Pose {
        let top = m.pos.y + Mech.step + 0.1
        let ground: (float3) -> Float = { [unowned self] p in self.mechGround(float3(p.x, m.pos.y, p.z)) }
        let soles: (SIMD8<Float>, SIMD8<Float>) -> (land: SIMD8<Float>, top: SIMD8<Float>) = { [unowned self] xs, zs in self.mechSoles(xs, zs, top: top) }
        // PHASM's limbs put down on what it holds.
        var p = m.isPhasm ? m.phasmPose(ground: ground, soles: soles, probe: { [unowned self] o, d, t in self.phasmCast(o, d, t) })
            : m.pose(ground: ground, soles: soles)
        applyStates(m, &p)
        if boarding && Game.boarding(m) { p = boardingState(m, p).pose }
        return p
    }

    func cockpit(of m: Mech, _ p: Mech.Pose) -> float3 { m.cockpit(p) }

    /// Nobody walks through a mech's legs or feet: someone inside one is put back outside it. Between its legs and
    /// under its body there is room.
    func pushOutOfMechs(_ s: Soldier) {
        for m in mechs where m.landed && m.id != s.mechID {
            let d0 = float2(s.pos.x - m.pos.x, s.pos.z - m.pos.z)
            let sp = m.spec
            guard length(d0) < sp.radius * 1.6, s.pos.y < m.pos.y + sp.hipHeight else { continue }
            let p = pose(of: m)
            let at = s.pos + float3(0, 0.9, 0)
            for i in 0..<2 {
                for (a, b, r) in [(p.hip[i], p.knee[i], sp.thighR), (p.knee[i], p.ankle[i], sp.shinR), (p.ankle[i], p.ankle[i] - float3(0, sp.ankle, 0), sp.footR)] {
                    let ab = b - a
                    let t = simd_clamp(dot(at - a, ab) / Swift.max(dot(ab, ab), 1e-4), 0, 1)
                    let c = a + ab * t
                    let d = float2(at.x - c.x, at.z - c.z)
                    let reach = r + Body.halfWidth
                    let l = length(d)
                    guard abs(at.y - c.y) < 1.2, l < reach else { continue }
                    let out = l > 1e-3 ? d / l : float2(1, 0)
                    let to = float2(c.x, c.z) + out * reach
                    let q = float3(to.x, s.pos.y, to.y)
                    // Not into a wall: then it stays where it was.
                    guard !world.overlaps(AABB(min: q + float3(-Body.halfWidth, 0.3, -Body.halfWidth), max: q + float3(Body.halfWidth, Body.standHeight, Body.halfWidth))) else { continue }
                    s.pos.x = to.x
                    s.pos.z = to.y
                    let v = float2(s.vel.x, s.vel.z)
                    let inward = dot(v, out)
                    if inward < 0 { s.vel.x -= out.x * inward; s.vel.z -= out.y * inward }
                }
            }
        }
    }

    // MARK: each step

    /// Mechs falling, burning and firing their rockets: everything about them but their pilots' input. On the host.
    func updateMechs(dt: Float) {
        surgeOnFootEffects(dt: dt)
        noteSkyArrivals()
        for m in mechs {
            skyStep(m, dt: dt)
            m.hurtFlash = Swift.max(0, m.hurtFlash - dt * 3)
            surgeEffects(m, dt: dt)
            // A step up eases away as it is drawn (a client eases its own mech's in `clientStepMechs`).
            m.visualOffset *= exp(-dt * 12)
            fitView(m, dt: dt)
            noteLanding(m, dt: dt)
            turnFeet(m, dt: dt)
            if mechStates(m, dt: dt) { continue }
            if !m.landed {
                m.dropT -= dt
                if m.landed { mechLanded(m) }
                continue
            }
            mechFootfalls(m, strideBefore: m.heard.stride)
            // Left standing empty, it settles, down onto whatever is left if what it stood on was blown away.
            if m.pilot == nil {
                m.vel.x *= exp(-dt * 6)
                m.vel.z *= exp(-dt * 6)
                m.firing = false
                m.spin = Swift.max(0, m.spin - dt * 2)
                m.aloft = false
                m.thrust = false
                m.hover = false
                m.rollT = 0
                m.chargeT = 0
                let g = mechGround(m.pos)
                if g < m.pos.y - 0.02 {
                    m.vel.y -= Body.gravity * dt
                    m.pos.y = Swift.max(g, m.pos.y + m.vel.y * dt)
                    if m.pos.y <= g { m.vel.y = 0 }
                }
            }
            m.dashes = Swift.min(m.dashCharges, m.dashes + dt / m.dashRechargeTime)
            if role != .client { m.seal(dt) }
            m.rocketCool = Swift.max(0, m.rocketCool - dt)
            if m.isAnvil { anvilIdle(m, dt) } else if m.isSylvara { sylvaraIdle(m, dt) } else if m.isCleric { clericIdle(m, dt) } else if m.isSeeker { seekerIdle(m, dt) } else if m.isPhasm { phasmIdle(m, dt) } else if m.isRaijin { raijinIdle(m, dt) } else if !m.firing { cool(m, dt) }
        }
        // A pilot who has gone (died, left the game) leaves it standing empty.
        for m in mechs where m.pilot != nil {
            if let s = soldier(m.pilot!), s.alive, s.mechID == m.id { continue }
            m.pilot = nil
        }
        updateMindControl(dt: dt)
        updateSurges(dt: dt)
        updateContests(dt: dt)
        updateRockets(dt: dt)
        // Cars its feet come down on.
        updateDestruction(dt: dt)
    }

    private func cool(_ m: Mech, _ dt: Float) {
        m.heat = Swift.max(0, m.heat - Mech.coolPerSecond * dt)
        if m.overheated && m.heat <= 0.2 { m.overheated = false }
    }

    /// It hits the ground: whoever is under it is crushed.
    private func mechLanded(_ m: Mech) {
        m.dropT = 0
        m.pos.y = mechGround(m.pos + float3(0, 3, 0))
        // A car under it goes up, and it comes down onto the wreck.
        if crushCars(landing: m) { m.pos.y = mechGround(m.pos + float3(0, 3, 0)) }
        if m.skyH > 0 {
            // Bought, and dropped from over the skyline at 200 mph: the big crash (`SkyDrop.swift`).
            skyCrashEffects(m, at: m.pos)
            skyCrashHarm(m)
        } else {
            effects.addGrenadeBlast(at: m.pos + float3(0, 0.3, 0))
            onSound?(.explosion(m.pos))
            onSound?(.mechLand(m.pos, kind: m.kind, strength: 1, own: false))
            if let me = player, me.alive { shake = Swift.max(shake, saturate(1 - length(me.pos - m.pos) / 30)) }
        }
        // (In Downpour a mech called down spares its own side, and comes down hard on the other side's mechs.)
        let sides = downpourMode
        for s in soldiers where s.alive && !s.kit.aboard && s.mechID == nil && !(sides && s.squad == m.squad) {
            if length(float2(s.pos.x - m.pos.x, s.pos.z - m.pos.z)) < m.spec.radius + 0.6 && abs(s.pos.y - m.pos.y) < 4 {
                kill(s, by: soldier(m.owner), weapon: "Mech drop", headshot: false)
            }
        }
        if (sides || m.skyH > 0) && role != .client {
            for o in mechs where o !== m && !o.wrecked && o.landed && o.squad != m.squad
                && length(float2(o.pos.x - m.pos.x, o.pos.z - m.pos.z)) < o.spec.radius + m.spec.radius + 1 {
                damageMech(o, Downpour.crushMech, by: soldier(m.owner), at: o.pos + float3(0, o.spec.hipHeight, 0), field: true)
            }
        }
        onNetEvent?(.mechLanded(id: UInt8(truncatingIfNeeded: m.id), pos: m.pos))
    }

    /// A pilot's input, in place of their own movement and guns: walking, running and dashing, the cannon and the
    /// rockets, and Use to climb out. On the host, for whoever pilots it.
    func mechSimulate(_ s: Soldier, _ m: Mech, cmd: UserCmd, dt: Float) {
        let ready = mechTakeAim(s, m, cmd: cmd, dt: dt)
        // Climbing out (`MechBoarding.swift`): it does nothing else until they are down, and then they are out.
        if m.leaving {
            m.firing = false
            m.useHeld = cmd.use
            if m.embarkT <= 0 {
                finishLeaving(s, m)
            } else {
                mechMove(s, m, cmd: cmd, ready: false, dt: dt)
            }
            return
        }
        // Someone on its hull taking it (`Commandeer.swift`): Use, again and again, throws them off; and it can do nothing
        // else but stagger about.
        if m.contestBy != nil {
            if cmd.use && !m.useHeld { mash(m, attacker: false) }
            m.useHeld = cmd.use
            m.firing = false
            mechMove(s, m, cmd: cmd, ready: ready, dt: dt)
            return
        }
        // In a mech taken with the MK-Ultra Shot, Use lets it go.
        if m.trance > 0, cmd.use, !m.useHeld, ready, let sylvara = sylvaraHolding(m) {
            endMindControl(sylvara)
            s.useWasHeld = true
            return
        }
        // Use again, once let go of, climbs out.
        // (Never in Mech Killstreak: a mech is all anyone has there.)
        if cmd.use && !m.useHeld && ready && m.dashT <= 0 && !(m.isSylvara && m.pos.y > mechGround(m.pos) + 1) && !phasmHeld(m) && royale?.killstreak == nil {
            startLeaving(s, m)
            s.useWasHeld = true
            return
        }
        m.useHeld = cmd.use
        let p = mechMove(s, m, cmd: cmd, ready: ready, dt: dt)

        // Coming down on someone: they're under its foot.
        stomp(s, m, p)

        if m.isAnvil {
            // The plasma cannons and the shoulder rockets (`MechAnvil.swift`).
            anvilWeapons(s, m, cmd: cmd, pose: p, ready: ready, dt: dt)
        } else if m.isSylvara {
            // The charged rifle (`MechSylvara.swift`).
            sylvaraWeapons(s, m, cmd: cmd, pose: p, ready: ready, dt: dt)
        } else if m.isCleric {
            // The spear, the shield and the bubble (`MechCleric.swift`): its jab in place of the sword.
            clericWeapons(s, m, cmd: cmd, pose: p, ready: ready, dt: dt)
            return
        } else if m.isSeeker {
            // The fist, the claw and its boulders, the shove and the grasp (`MechSeeker.swift`).
            seekerWeapons(s, m, cmd: cmd, pose: p, ready: ready, dt: dt)
            return
        } else if m.isRaijin {
            // The katana's combo, the spin and stab, and the core's beam (`MechRaijin.swift`).
            raijinWeapons(s, m, cmd: cmd, pose: p, ready: ready, dt: dt)
            return
        } else if m.isPhasm {
            // The pistol and the cluster grenades (`MechPhasm.swift`).
            phasmWeapons(s, m, cmd: cmd, pose: p, ready: ready, dt: dt)
        } else {
            mechGuns(s, m, cmd: cmd, pose: p, ready: ready, dt: dt)
        }
        mechSword(s, m, cmd: cmd, ready: ready, dt: dt)
    }

    /// On a client, for the player's own mech: it turns and moves here at once, as the host will turn and move it
    /// (`NetGameClient.reconcileMech` puts it where the host has it when the host's word comes, and plays on again the
    /// input the host hasn't had yet). Its guns, its sword and getting out are the host's.
    func mechPredict(_ s: Soldier, _ m: Mech, cmd: UserCmd, dt: Float) {
        let ready = mechTakeAim(s, m, cmd: cmd, dt: dt)
        m.useHeld = cmd.use
        mechMove(s, m, cmd: cmd, ready: ready, dt: dt)
    }

    /// Where the pilot aims is where it aims; and how far its pilot is through climbing in. Whether it is ready to go.
    private func mechTakeAim(_ s: Soldier, _ m: Mech, cmd: UserCmd, dt: Float) -> Bool {
        if m.leaving {
            // Climbing out: its hull stays where it is while the way in plays backward; they look about as they go.
            m.pitch = 0
            s.yaw = cmd.yaw
            s.pitch = cmd.pitch
            m.embarkT = Swift.max(0, m.embarkT - dt / (m.spec.embarkTime * Mech.leaveTimeScale))
            return false
        }
        if m.boardsByHand && m.embarkT < 1 {
            // Climbing in: its hull stays turned where the crane came down until they sit, then comes round to where
            // they look.
            if m.embarkT >= m.boardTurnAt {
                let left = Swift.max(1 - m.embarkT, 1e-3) * m.spec.embarkTime
                m.yaw += wrapAngle(cmd.yaw - m.yaw) * Swift.min(1, dt / left)
            }
            m.pitch = 0
        } else {
            m.yaw = cmd.yaw
            m.pitch = simd_clamp(cmd.pitch, -0.95, 0.75)
        }
        s.yaw = cmd.yaw
        s.pitch = cmd.pitch
        m.embarkT = Swift.min(1, m.embarkT + dt / m.spec.embarkTime)
        return m.embarkT >= 1
    }

    /// How it moves for its pilot's input: walking, running, dashing (SYLVARA flying), the legs, the pilot carried in
    /// the cockpit and SYLVARA's scope. Everything of it a client predicts. Its pose as it now stands.
    @discardableResult
    private func mechMove(_ s: Soldier, _ m: Mech, cmd given: UserCmd, ready: Bool, dt: Float) -> Mech.Pose {
        let sp = m.spec
        var cmd = given
        // SYLVARA down on one knee for the MK-Ultra Shot stays there; a mech being commandeered staggers.
        if m.ultraT > 0 || m.contestBy != nil {
            let slow: Float = m.ultraT > 0 ? 0 : 0.45
            cmd.forward *= slow
            cmd.strafe *= slow
            cmd.jump = false
            cmd.sprint = false
            cmd.roll = 0
        }
        // Where it wants to go, in the world.
        let fwd = float2(-sin(m.yaw), -cos(m.yaw)), right = float2(cos(m.yaw), -sin(m.yaw))
        var wish = fwd * cmd.forward + right * cmd.strafe
        if length(wish) > 1 { wish = normalize(wish) }
        // The cleric's shield, up while the sights key is held (not while it is the bubble), and only a walk behind it.
        if m.isCleric { clericGuard(m, held: cmd.katanaGuard && ready, dt: dt) }
        let running = cmd.sprint && cmd.forward > 0.3 && !(m.isCleric && m.guardUp)
        var target = wish * (running ? sp.runSpeed : sp.walkSpeed) * (ready ? 1 : 0)
        // Held in a SEEKER's vines: a crawl, no dash, no flight (`MechSeeker.swift`).
        let vined = m.vinedBy.flatMap { mech($0) }.map { $0.seeker.graspT > 0 && !$0.wrecked } ?? false
        if vined {
            target *= Mech.graspSlow
            cmd.jump = false
        }
        // PHASM low on its limbs, climbing, sliding, in a blink (`MechPhasm.swift`); its pistol's shove fading.
        if m.isPhasm { phasmShoveStep(s, m, dt: dt) }
        let before = m.pos
        if m.isPhasm && phasmMove(s, m, cmd: cmd, ready: ready, dt: dt) {
            keepMechsApart(m, from: before, dt: dt)
            let p = pose(of: m)
            s.pos = cockpit(of: m, p) - float3(0, Body.standEye, 0)
            s.vel = m.vel
            s.onGround = true
            s.crouch = 0
            if cmd.scopeToggle && !replayingPrediction { s.scoped.toggle() }
            return p
        }
        // SYLVARA flies on Jump in place of dashing (`MechSylvara.swift`).
        if m.isSylvara {
            sylvaraFlight(s, m, cmd: cmd, wish: wish, running: running, ready: ready, dt: dt)
            target = float2(m.vel.x, m.vel.z)
        }
        // Jump dashes, the way it is going (or straight ahead), while there is a charge, with the thrusters bought.
        if !m.isSylvara && cmd.jump && !s.motion.jumpHeld && ready && m.has(.boost) && m.dashes >= 1 && m.dashT <= 0 {
            m.dashes -= 1
            m.dashT = sp.dashTime
            m.dashDir = length(wish) > 0.1 ? normalize(wish) : fwd
            if !replayingPrediction { onSound?(.mechDash(m.pos + float3(0, Mech.size * 2, 0), own: s === player)) }
        }
        s.motion.jumpHeld = cmd.jump
        if m.dashT > 0 && !m.isSylvara {
            m.dashT -= dt
            target = m.dashDir * sp.dashSpeed
        }
        // Its fists coming down, the ANVIL plants its feet.
        if m.isAnvil && m.swingT > 0 { target *= 0.2 }
        // RAIJIN: its combo, the void, its jump and its beam move it their own way (`MechRaijin.swift`).
        var raijinAccel: Float?
        if m.isRaijin, let r = raijinMotion(s, m, cmd: cmd, wish: wish, running: running, ready: ready, dt: dt) {
            target = vined ? r.target * Mech.graspSlow : r.target
            raijinAccel = r.accel
        }
        // PHASM shoved back by its pistol: as if it were walking that way too.
        if m.isPhasm { target += float2(m.phasm.shove.x, m.phasm.shove.z) }
        let accel: Float = raijinAccel ?? (m.dashT > 0 ? 200 : sp.accel)
        let speedWas = m.speed
        var v = float2(m.vel.x, m.vel.z)
        let dv = target - v
        let most = accel * dt
        v += length(dv) > most ? normalize(dv) * most : dv
        m.vel.x = v.x
        m.vel.z = v.y
        moveMech(m, dt: dt)
        keepMechsApart(m, from: before, dt: dt)
        // Pushed and getting nowhere: the way out (`MechStuck.swift`).
        noteStuck(m, cmd: cmd, wish: wish, ready: ready, dt: dt)

        // The legs walk the way it moves, turning to face that way (or away, walking backwards), never too far from
        // where it aims; standing, they come round under it a step at a time (`MechStep.swift`). In the air (SYLVARA)
        // they hang, turning with the body.
        if m.isSylvara && m.pos.y > mechGround(m.pos) + 0.8 {
            m.legYaw += wrapAngle(m.yaw - m.legYaw) * Swift.min(1, dt * 3)
        } else {
            m.legsOn(wish: wish, dt: dt)
            m.strideOn(dt, accel: dt > 0 ? (m.speed - speedWas) / dt : 0)
        }

        // The pilot rides in the cockpit, out of reach of bullets but there for everything else.
        let p = pose(of: m)
        let seat = cockpit(of: m, p)
        s.pos = seat - float3(0, Body.standEye, 0)
        s.vel = m.vel
        s.onGround = true
        s.crouch = 0
        // SYLVARA's scope: the sights key zooms its view in and out (not again as a client plays input on again). No
        // other mech has one.
        if m.isSylvara || m.isPhasm {
            if cmd.scopeToggle && !replayingPrediction { s.scoped.toggle() }
        } else {
            s.scoped = false
        }
        return p
    }

    /// The sword (the ANVIL's ground smash), on the drop key or the swap key, or the knife's.
    private func mechSword(_ s: Soldier, _ m: Mech, cmd: UserCmd, ready: Bool, dt: Float) {
        m.swingCool = Swift.max(0, m.swingCool - dt)
        if (cmd.drop || cmd.selectSlot != nil || cmd.melee) && ready && m.has(.sword) && m.swingT <= 0 && m.swingCool <= 0 {
            m.swingT = dt
            onSound?(.mechSwing(m.pos + float3(0, m.spec.hipHeight, 0), own: s === player))
        } else if m.swingT > 0 {
            let before = m.swingT
            m.swingT += dt
            if before < m.swingLands && m.swingT >= m.swingLands {
                if m.isAnvil { smashStrike(s, m) } else { swordStrike(s, m) }
            }
            if m.swingT >= m.swingLength {
                m.swingT = 0
                m.swingCool = m.swingRest
            }
        }
    }

    /// The first mech's cannon and rocket pod, for its pilot's input.
    private func mechGuns(_ s: Soldier, _ m: Mech, cmd: UserCmd, pose p: Mech.Pose, ready: Bool, dt: Float) {
        // The cannon spins up while the trigger is held and fires once it is up to speed, until it is too hot.
        let wasShooting = m.firing && m.spin >= 1 && !m.overheated
        m.firing = cmd.fire && ready && m.has(.cannon)
        m.spin = m.firing ? Swift.min(1, m.spin + dt / Mech.spinUp) : Swift.max(0, m.spin - dt / (Mech.spinUp * 2))
        m.barrels += m.spin * dt * 40
        if m.firing && m.spin >= 1 && !m.overheated {
            // What is left over carries to the next round, so they come evenly at any frame rate (a hair's float error
            // isn't a frame's wait); a burst starts afresh.
            m.gunCool = wasShooting ? m.gunCool - dt : Swift.max(0, m.gunCool - dt)
            while m.gunCool <= 1e-4 {
                m.gunCool += Mech.gunInterval
                fireMechGun(s, m, p)
                m.heat += Mech.heatPerShot * m.heatScale
                if m.heat >= 1 {
                    m.overheated = true
                    break
                }
            }
        } else {
            cool(m, dt)
            m.gunCool = Swift.max(0, m.gunCool - dt)
        }
        // A salvo of rockets on the grenade key or the sights key, a rocket at a time.
        if (cmd.grenade || cmd.scopeToggle) && ready && m.has(.rockets) && m.rocketCool <= 0 && m.salvoLeft == 0 {
            m.salvoLeft = m.salvoSize
            m.salvoT = 0
            m.rocketCool = m.rocketLoadTime
        }
        if m.salvoLeft > 0 {
            m.salvoT -= dt
            if m.salvoT <= 0 {
                m.salvoT = Mech.salvoGap
                m.salvoLeft -= 1
                fireRocket(s, m, p)
            }
        }
    }

    /// The sword's cut lands: everyone and every other squad's mech in front of it, within its reach, is struck. The
    /// flash is at the blade's tip, where it meets the ground.
    func swordStrike(_ s: Soldier, _ m: Mech) {
        let blade = m.blade(pose(of: m))
        var tip = blade.tip
        tip.y = Swift.max(tip.y, mechGround(tip) + 1)
        effects.addGrenadeBlast(at: tip)
        onSound?(.mechStrike(tip, punch: false, own: s === player))
        if let me = player, me.alive { shake = Swift.max(shake, saturate(1 - length(me.pos - tip) / 40) * 0.6) }
        let k = m.power(.sword)
        meleeStrike(s, m, reach: Mech.swordReach + m.bladeReach, arc: Mech.swordArc, soldierDamage: Mech.swordDamage * k, mechDamage: Mech.swordVsMech * k,
                    weapon: "Mech sword")
        onNetEvent?(.grenadeBlast(id: UInt16.max, pos: tip, kind: .frag))
        // Cars in the way of the blade go up, and a wall it cuts into on the way down is hurt.
        blastCars(at: tip, reach: Mech.swordReach * 0.45, by: s)
        hurtStructure(at: swordCut(m) ?? tip, damage: Game.swordVsStructure.damage, reach: Game.swordVsStructure.reach, by: s)
    }

    /// Where the sword's cut first meets a building still standing: the blade from the mech's middle out to its tip
    /// (up against a building, the tip and even the hilt are inside it), as it comes down from over its head to where
    /// the blow lands. Looking down at a wall close in front, the blade is past it and into the ground by then.
    func swordCut(_ m: Mech) -> float3? {
        let was = m.swingT
        defer { m.swingT = was }
        let from = Mech.swingTime * 0.35, steps = 6
        for k in 0...steps {
            m.swingT = from + (Mech.swingStrike - from) * Float(k) / Float(steps)
            let blade = m.blade(pose(of: m))
            let hilt = float3(m.pos.x, blade.hinge.columns.3.y, m.pos.z)
            if let p = structureAlong(hilt, blade.tip, within: 0.5) { return p }
        }
        return nil
    }

    /// A blow lands (the sword's): everyone and every other squad's mech in front of it, within
    /// `reach` and `arc` either side of where it faces, is struck.
    /// Whether it struck anyone.
    @discardableResult
    func meleeStrike(_ s: Soldier, _ m: Mech, reach: Float, arc: Float, soldierDamage: Float, mechDamage: Float, weapon: String) -> Bool {
        let fwd = float2(-sin(m.yaw), -cos(m.yaw))
        var struck = false
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, s) && inMelee(m, v.pos, wide: 0.8, reach: reach, arc: arc) {
            struck = true
            var dmg = soldierDamage
            let blow = float3(fwd.x, 0.3, fwd.y)
            hurtByMech(v, &dmg, by: s, weapon: weapon, headshot: false)
            effects.addHitSmoke(at: v.chest, dir: blow, headshot: false)
            onNetEvent?(.hitSmoke(pos: v.chest, dir: blow, headshot: false))
            meleeSparks(at: v.chest, dir: blow, size: 0.5)
        }
        for o in mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad && inMelee(m, o.pos, wide: o.spec.radius, reach: reach, arc: arc) {
            let to = float2(o.pos.x - m.pos.x, o.pos.z - m.pos.z), l = Swift.max(length(to), 0.1)
            // Sparks off the side of it that was struck, thrown back at whoever struck it.
            let skin = o.pos + float3(0, o.spec.hipHeight + o.spec.waist + 0.3 * Mech.size, 0) - float3(to.x / l, 0, to.y / l) * (o.spec.radius * 0.75)
            meleeSparks(at: skin, dir: float3(-to.x / l, 0.5, -to.y / l), size: 1)
            damageMech(o, mechDamage, by: s, at: o.pos + float3(0, o.spec.hipHeight, 0), from: m.pos + float3(0, m.spec.hipHeight, 0), parry: true)
            struck = true
        }
        return struck
    }

    /// Whether a body at `q`, `wide` from its middle to its side, is where a blow of mech `m`'s lands: no further than
    /// `reach`, and within `arc` either side of where it faces, any part of it. There is no such thing as too close: up
    /// against it, anything in front of it is.
    func inMelee(_ m: Mech, _ q: float3, wide: Float, reach: Float, arc: Float) -> Bool {
        let d = float2(q.x - m.pos.x, q.z - m.pos.z), l = length(d)
        guard l < reach + wide, q.y < m.pos.y + m.spec.height else { return false }
        guard l > 1 else { return true }
        let off = acos(simd_clamp(dot(d / l, float2(-sin(m.yaw), -cos(m.yaw))), -1, 1))
        if l < m.spec.radius + wide + 3 { return off < 1.5 }
        return off < arc + asin(Swift.min(wide / l, 1))
    }

    /// Whether the next blow of a mech's own (the sword, the smash, the spear) would land on anyone: for the pilot's
    /// crosshair, which changes colour (`HUD.drawCrosshair`).
    func meleeInReach(_ m: Mech) -> Bool {
        guard m.has(.sword), !m.isCleric || m.spear.phase == .hand else { return false }
        let pilot = m.pilot.flatMap(soldier)
        let reach: Float = m.isAnvil ? m.smashRadius : m.isCleric ? m.spearMove.reach : Mech.swordReach + m.bladeReach
        let arc: Float = m.isAnvil ? 10 : m.isCleric ? m.spearMove.arc : Mech.swordArc
        func lands(_ q: float3, _ wide: Float) -> Bool {
            if m.isAnvil { return length(float2(q.x - m.pos.x, q.z - m.pos.z)) < reach + wide && abs(q.y - m.pos.y) < Mech.smashUp }
            return inMelee(m, q, wide: wide, reach: reach, arc: arc)
        }
        for o in mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad && (!o.isPhasm || o.phasm.cloak < 0.5) && lands(o.pos, o.spec.radius) { return true }
        guard let pilot else { return false }
        return soldiers.contains { v in
            v.alive && v.mechID == nil && !v.kit.aboard && abs(v.pos.x - m.pos.x) < 40 && abs(v.pos.z - m.pos.z) < 40 && isEnemy(v, pilot) && lands(v.pos, 0.8)
        }
    }

    /// A blow landing, seen and heard here and on everyone's screen: sparks thrown along `dir`. `size` 1 is a mech's.
    func meleeSparks(at p: float3, dir: float3, size: Float) {
        presentMeleeSparks(at: p, dir: dir, size: size)
        onNetEvent?(.meleeSparks(pos: p, dir: dir, size: UInt8(clamping: Int(size * 100))))
    }

    func presentMeleeSparks(at p: float3, dir: float3, size: Float) {
        effects.addMeleeSparks(at: p, dir: dir, size: size)
        if size >= 0.9 { onSound?(.mechStrike(p, punch: true, own: false)) } else { onSound?(.impact(p, metal: true)) }
    }

    /// Whoever a foot comes down on, moving, is crushed: the enemies of its pilot, and the map's own people.
    private func stomp(_ s: Soldier, _ m: Mech, _ p: Mech.Pose) {
        guard m.speed > 1.5, !m.inRift else { return }
        let sp = m.spec
        for i in 0..<2 {
            let foot = p.ankle[i]
            // Only a foot on its way down, near the ground.
            guard foot.y - mechGround(float3(foot.x, m.pos.y, foot.z)) < sp.ankle + 0.6 * Mech.size else { continue }
            for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, s) {
                let d = length(float2(v.pos.x - foot.x, v.pos.z - foot.z))
                guard d < sp.stompRadius, v.pos.y < foot.y + 0.5, v.pos.y > foot.y - sp.ankle - 2 else { continue }
                if v.kit.downed {
                    kill(v, by: s, weapon: "Mech stomp", headshot: false)
                } else {
                    var dmg: Float = 1000
                    hurtByMech(v, &dmg, by: s, weapon: "Mech stomp", headshot: false)
                }
            }
        }
    }

    /// Mechs are solid: one that has moved (from `was`) into another, friend or enemy, is put back outside it, going on
    /// round it if it can. One that is well inside another (they came down on the same spot) is let out over a moment.
    func keepMechsApart(_ m: Mech, from was: float3, dt: Float) {
        guard m.landed, !m.inRift else { return }
        for o in mechs where o !== m && o.landed && !o.wrecked && !o.inRift {
            let reach = m.spec.radius + o.spec.radius
            let d = float2(m.pos.x - o.pos.x, m.pos.z - o.pos.z), l = length(d)
            guard l < reach, m.pos.y < o.pos.y + o.spec.height * 0.9, o.pos.y < m.pos.y + m.spec.height * 0.9 else { continue }
            let out = l > 0.05 ? d / l : float2(cos(m.yaw), -sin(m.yaw))
            // Out by as much as it and the other went in, and a little more.
            let push = Swift.min(reach - l, (m.speed + o.speed + 10) * dt)
            var next = m.pos + float3(out.x, 0, out.y) * push
            if let hx = royale?.hexes { hexKeepMech(m, &next, hx) }
            let before = length(float2(was.x - o.pos.x, was.z - o.pos.z))
            // (Hanging off a wall or a ceiling, PHASM is only stopped; so is one with a wall at its back.)
            if phasmHeld(m) || mechBlocked(next, m.spec) {
                if before > l { (m.pos.x, m.pos.z) = (was.x, was.z) }
            } else {
                m.pos.x = next.x
                m.pos.z = next.z
                m.pos.y = Swift.max(m.pos.y, mechGround(m.pos))
            }
            let inward = m.vel.x * out.x + m.vel.z * out.y
            if inward < 0 {
                m.vel.x -= out.x * inward
                m.vel.z -= out.y * inward
            }
        }
    }

    /// Moves it by its velocity: up steps lower than `step`, down to the ground, sliding along walls.
    func moveMech(_ m: Mech, dt: Float) {
        if hopHolds(m) { return }
        let fall = m.vel.y
        defer { mechTouchdown(m, fall: fall) }
        let r = m.spec.radius
        func blocked(_ p: float3) -> Bool { mechBlocked(p, m.spec) }
        func ground(_ p: float3) -> Float { mechGround(p) }
        // Wedged into something big (off a ledge whose wall it now stands part way into, down out of the air beside a
        // building), it slides out the shortest way first (`MechStuck.swift`).
        if let out = mechPushOut(m.pos, m.spec), length(out) > 1e-4 {
            var next = m.pos + out * (Swift.min(length(out), Mech.pushOutSpeed * dt) / length(out))
            if let k = world.keepIn {
                next.x = simd_clamp(next.x, k.min.x + r, k.max.x - r)
                next.z = simd_clamp(next.z, k.min.z + r, k.max.z - r)
            }
            if let hx = royale?.hexes { hexKeepMech(m, &next, hx) }
            m.pos.x = next.x
            m.pos.z = next.z
            m.pos.y = Swift.max(m.pos.y, ground(m.pos))
        }
        let move = float3(m.vel.x, 0, m.vel.z) * dt
        // In pieces no longer than a quarter metre, so it can't step through something thin.
        let n = Swift.max(1, Int((length(move) / 0.25).rounded(.up)))
        for _ in 0..<n {
            let part = move / Float(n)
            var next = m.pos + part
            if blocked(next) {
                // Along a wall: each way alone.
                let alongX = m.pos + float3(part.x, 0, 0), alongZ = m.pos + float3(0, 0, part.z)
                if !blocked(alongX) { next = alongX; m.vel.z = 0 } else if !blocked(alongZ) { next = alongZ; m.vel.x = 0 } else {
                    m.vel.x = 0
                    m.vel.z = 0
                    m.dashT = 0
                    break
                }
            }
            // On the edge of the map, as for anyone.
            if let k = world.keepIn {
                next.x = simd_clamp(next.x, k.min.x + r, k.max.x - r)
                next.z = simd_clamp(next.z, k.min.z + r, k.max.z - r)
            }
            // Mech Royale's walls hold it in its hex (`HexGame.swift`).
            if let hx = royale?.hexes { hexKeepMech(m, &next, hx) }
            m.pos.x = next.x
            m.pos.z = next.z
            let g = ground(m.pos)
            // Up a step, it is drawn rising onto it over a moment (`visualOffset`, eased away), not in one frame. Walking
            // on the ground, down a slope or off a step no deeper than half what it steps up, it keeps to the ground,
            // drawn stepping down over a moment the same way, rather than falling.
            if g > m.pos.y + 0.25 && !replayingPrediction { m.visualOffset.y -= g - m.pos.y }
            if g < m.pos.y && m.pos.y - g < Mech.step * 0.5 && m.vel.y == 0 && !m.aloft && m.landed {
                if m.pos.y - g > 0.25 && !replayingPrediction { m.visualOffset.y += m.pos.y - g }
                m.pos.y = g
            }
            // Onto the ground underfoot (not while thrusters lift it off it).
            if g >= m.pos.y - 0.05 && !(m.aloft && m.vel.y > 0) {
                m.pos.y = g
                m.vel.y = 0
            } else if g > m.pos.y {
                m.pos.y = g
            }
        }
        let g = ground(m.pos)
        if m.aloft {
            // Held up by its thrusters (SYLVARA): up or down as fast as they take it, never into what is overhead.
            let next = m.pos + float3(0, m.vel.y * dt, 0)
            if m.vel.y > 0 && blocked(next) { m.vel.y = 0 } else { m.pos.y = Swift.max(g, next.y) }
            if m.pos.y <= g && m.vel.y < 0 { m.vel.y = 0 }
            return
        }
        // Falling off something, or down a slope steeper than it walks (or out of the sky, its flight spent).
        if m.pos.y > g + 0.02 {
            m.vel.y -= Body.gravity * dt
            m.pos.y = Swift.max(g, m.pos.y + m.vel.y * dt)
            if m.pos.y <= g { m.vel.y = 0 }
        }
    }

    /// Whether a mech standing at `p` would be in something big: a wall, a building, the hillside. What is smaller
    /// across than `Mech.trample` (posts, kiosks, every prop) it walks through, and what is lower than its step it
    /// walks over; a tree too, however thick its trunk (a bald cypress's is up to four metres across as drawn).
    func mechBlocked(_ p: float3, _ sp: Mech.Spec = .standard) -> Bool {
        let r = sp.radius
        let box = AABB(min: p + float3(-r, Mech.step, -r), max: p + float3(r, sp.height, r))
        if let k = world.keepIn, !(p.x - r >= k.min.x && p.x + r <= k.max.x && p.z - r >= k.min.z && p.z + r <= k.max.z) { return true }
        var hit = false
        world.eachSolidIndex(x0: box.min.x, x1: box.max.x, z0: box.min.z, z1: box.max.z) { i in
            let s = world.solids[i]
            // Rubble it walks up onto (`mechGround`), never into.
            guard !hit, world.solidTags[i] != SolidTag.tree, world.solidTags[i] != SolidTag.rubble, world.solidTags[i] != SolidTag.piece, s.overlaps(box) else { return }
            if Swift.max(s.max.x - s.min.x, s.max.z - s.min.z) >= Mech.trample { hit = true }
        }
        return hit
    }

    /// The ground under a mech: the land, or the top of something big it stands on (not a car or a crate).
    func mechGround(_ p: float3) -> Float {
        var y = world.terrain?.height(p.x, p.z) ?? 0
        let r = Mech.radius * 0.5
        let top = p.y + Mech.step + 0.1
        world.eachSolidIndex(x0: p.x - r, x1: p.x + r, z0: p.z - r, z1: p.z + r) { i in
            let s = world.solids[i]
            // A heap of rubble, however small its pieces, it walks up onto, whatever height it is up to its own.
            let rubble = world.solidTags[i] == SolidTag.rubble
            guard s.max.y <= (rubble ? p.y + Mech.height : top), s.max.y > y, p.x + r > s.min.x, p.x - r < s.max.x, p.z + r > s.min.z, p.z - r < s.max.z,
                  rubble || Swift.max(s.max.x - s.min.x, s.max.z - s.min.z) >= Mech.trample, world.solidTags[i] != SolidTag.tree,
                  world.solidTags[i] != SolidTag.piece else { return }
            y = s.max.y
        }
        return y
    }

    // MARK: guns

    /// How much of the reach out to its pilot's view's shoulder (`Mech.viewReach`) there is room for before something
    /// drawn is in the way: a wall at that shoulder, a ceiling over it. It comes in at once as something comes nearer
    /// and eases out again once it clears. Each step, on the host and on clients.
    func fitView(_ m: Mech, dt: Float) {
        m.shoulderView = m.pilot.flatMap { id in soldiers.first { $0.id == id } }?.shoulderView ?? false
        let root = Mech.viewRoot(of: m)
        let reach = Mech.viewReach(of: m, yaw: m.yaw)
        let len = length(reach)
        var room: Float = 1
        if len > 0.01, let t = viewCast(root, reach / len, maxT: len + Mech.viewClearance) {
            room = saturate((t - Mech.viewClearance) / len)
        }
        m.viewRoom = room < m.viewRoom ? room : m.viewRoom + (room - m.viewRoom) * Swift.min(1, dt * 5)
    }

    /// How far behind its shoulder (`pivot`) a pilot's eye can be, up to `back`, before something is in the way:
    /// pulled in as close as it needs, right up to the shoulder, never into a wall behind. Cast as a fat ray
    /// (`Mech.viewRadius` round), so it can't slip through a window or a doorway into the room behind: the middle line
    /// and eight round it, each from as far out from the shoulder as there is room for.
    func mechEyeBack(pivot: float3, forward: float3, back: Float) -> Float {
        var best = back
        let side = normalize(cross(forward, float3(0, 1, 0)) + float3(1e-4, 0, 0))
        let up = cross(side, forward)
        for k in 0..<9 {
            var start = pivot
            if k > 0 {
                let a = Float(k - 1) * .pi / 4
                let out = side * cos(a) + up * sin(a)
                let room = viewCast(pivot, out, maxT: Mech.viewRadius) ?? Mech.viewRadius
                start = pivot + out * Swift.max(room - 0.05, 0)
            }
            if let t = viewCast(start, -forward, maxT: best + Mech.viewClearance) { best = Swift.min(best, Swift.max(t - Mech.viewClearance, 0)) }
        }
        return best
    }

    /// How far a pilot's view may reach along a ray before it meets anything: what is drawn (the collision sits up to
    /// `World.skin` inside it in places), or the collision, whichever is nearer. A window's glass isn't drawn for shots
    /// (bullets go through it), so the drawn alone would let the view through a window into the room behind; the
    /// collision fills the building, glass and all. (A collision the ray starts inside says nothing: left out.)
    func viewCast(_ o: float3, _ d: float3, maxT: Float) -> Float? {
        var best: Float?
        if let h = world.shotCast(origin: o, dir: d, maxT: maxT) { best = h.t }
        if let c = world.raycast(origin: o, dir: d, maxT: best ?? maxT), c.t > 0.01 { best = Swift.min(best ?? c.t, c.t) }
        return best
    }

    /// Where a pilot is aiming: what the middle of their view meets.
    func mechAim(_ m: Mech) -> float3 {
        let v = Mech.view(of: m, yaw: m.yaw, pitch: m.pitch)
        // As far as its gun reaches: SYLVARA's rifle and PHASM's pistol a long way.
        let far: Float = m.isSylvara ? Mech.sniperRange : m.isPhasm && m.phasm.pistol ? Mech.slugRange : 400
        let hit = world.shotCast(origin: v.pivot, dir: v.forward, maxT: far)
        var best = hit?.t ?? far
        for t in soldiers where t.alive && t.mechID == nil && !t.kit.aboard {
            if let (d, _) = hitTest(t, origin: v.pivot, dir: v.forward, maxT: best) { best = d }
        }
        for o in mechs where o !== m && o.landed {
            if let d = mechHit(o, origin: v.pivot, dir: v.forward, maxT: best) { best = d }
        }
        return v.pivot + v.forward * best
    }

    /// Where a ray first meets a mech, within `maxT`.
    func mechHit(_ m: Mech, origin o: float3, dir d: float3, maxT: Float) -> Float? {
        // In a blink's rift it is nowhere.
        if m.inRift { return nil }
        // Nowhere near it.
        let middle = m.shownPos + float3(0, m.spec.height * 0.5, 0)
        guard length(o + d * Swift.max(dot(middle - o, d), 0) - middle) < Swift.max(4.5 * Mech.size, m.spec.height * 0.75) else { return nil }
        var best: Float?
        let p = pose(of: m)
        for c in m.shapes(p) {
            if let t = rayCapsule(origin: o, dir: d, a: c.a, b: c.b, r: c.r), t < (best ?? maxT) { best = t }
        }
        // The cleric's shield is in the way of what comes at it from in front (`MechCleric.swift`).
        if m.isCleric, let t = m.shieldRay(p, origin: o, dir: d), t < (best ?? maxT) { best = t }
        return best
    }

    private func fireMechGun(_ s: Soldier, _ m: Mech, _ p: Mech.Pose) {
        let muzzle = m.gunMuzzle(p)
        let aim = mechAim(m)
        var dir = normalize(aim - muzzle)
        // A little scatter, more as it heats.
        let spread = Mech.gunSpread * (1 + m.heat)
        let side = normalize(cross(dir, float3(0, 1, 0)))
        let up = cross(side, dir)
        dir = normalize(dir + side * randf(-spread, spread) + up * randf(-spread, spread))
        let k = m.power(.cannon)
        traceMechShot(s, m, from: muzzle, dir: dir, soldierDamage: Mech.gunDamage * k, mechDamage: Mech.gunVsMech * k, weapon: "Mech cannon", round: Mech.gunRound, power: k)
        onSound?(.mechCannon(muzzle, own: s === player))
        noiseEvents.append((muzzle, s.team, 0))
    }

    /// A shell from a mech's cannon (PHASM's pistol round): the first thing in its way takes it.
    /// `falloff`: how much of the damage is left after so many metres. `lethalWithin`: someone on foot it hits that
    /// close dies of it (`hurtByMech`). An enemy cleric's bubble stops it at its edge (`bubbleWall`).
    /// `round`: how big it is to those on foot, and its burst where it lands, `power` times as strong.
    func traceMechShot(_ s: Soldier, _ m: Mech, from o: float3, dir: float3, soldierDamage: Float, mechDamage: Float, weapon: String,
                       maxT: Float = 350, head: Float = Mech.gunHead, shotKind: WeaponKind = .machineGun, falloff: ((Float) -> Float)? = nil,
                       lethalWithin: Float = 0, round: Mech.Shell = Mech.gunRound, power: Float = 1) {
        let bubble = bubbleWall(o, dir, maxT: maxT, squad: s.squad)
        let reach = bubble?.t ?? maxT
        let wall = world.shotCast(origin: o, dir: dir, maxT: reach)
        var best = wall?.t ?? reach
        var victim: Soldier?
        var zone = 1
        for t in soldiers where t.alive && t.mechID == nil && !t.kit.aboard && isEnemy(t, s) {
            if let (d, z) = hitTest(t, origin: o, dir: dir, maxT: best) {
                best = d
                victim = t
                zone = z
            }
        }
        // Struck by none dead on: the first it passes within its own width of, if nothing solid is between it and them.
        if victim == nil {
            for t in soldiers where t.alive && t.mechID == nil && !t.kit.aboard && isEnemy(t, s) {
                guard let (d, _) = hitTest(t, origin: o, dir: dir, maxT: best, pad: round.fat), sees(o + dir * d, t) else { continue }
                best = d
                victim = t
            }
        }
        var struck: Mech?
        for other in mechs where other !== m && other.landed && other.squad != s.squad {
            if let d = mechHit(other, origin: o, dir: dir, maxT: best) {
                best = d
                struck = other
                victim = nil
            }
        }
        // A suit's katana on guard may turn even this aside (`katanaGlance`).
        if let v = victim, let glance = katanaGlance(v, hit: o + dir * best, dir: dir) {
            effects.addTracer(from: o, to: glance)
            onNetEvent?(.shot(soldier: UInt8(clamping: s.id), weapon: UInt8(shotKind.rawValue), muzzle: o, end: glance))
            return
        }
        let end = o + dir * best
        // Stopped at the edge of a cleric's bubble, before anything else: the bubble rings there and takes it
        // (`strikeBubble`).
        if let b = bubble, wall == nil, victim == nil, struck == nil {
            let at = o + dir * b.t
            presentMechRound(m, from: o, to: at)
            onNetEvent?(.shot(soldier: UInt8(clamping: s.id), weapon: UInt8(shotKind.rawValue), muzzle: o, end: at))
            strikeBubble(b.cleric, mechDamage * (falloff?(b.t) ?? 1), at: at)
            return
        }
        let k = falloff?(best) ?? 1
        if Mech.debug { print(String(format: "mech shot from (%.1f %.1f %.1f) dir (%.2f %.2f %.2f) %.1f m: %@", o.x, o.y, o.z, dir.x, dir.y, dir.z, best, victim.map { "soldier \($0.id)" } ?? struck.map { _ in "mech" } ?? (wall != nil ? "wall" : "nothing"))) }
        presentMechRound(m, from: o, to: end)
        onNetEvent?(.shot(soldier: UInt8(clamping: s.id), weapon: UInt8(shotKind.rawValue), muzzle: o, end: end))
        if let other = struck {
            damageMech(other, mechDamage * k, by: s, at: end, from: end - dir * 2, zoned: true, parry: true)
        } else if let v = victim {
            var dmg = soldierDamage * k * (zone == 0 ? head : zone == 2 ? 0.8 : 1)
            hurtByMech(v, &dmg, by: s, weapon: weapon, headshot: zone == 0, lethal: best <= lethalWithin)
            effects.addHitSmoke(at: end, dir: -dir, headshot: zone == 0)
            onNetEvent?(.hitSmoke(pos: end, dir: -dir, headshot: zone == 0))
        } else if let h = wall {
            effects.addImpact(at: h.position, normal: h.normal, metal: h.isMetal)
            onNetEvent?(.impact(pos: h.position, normal: h.normal, metal: h.isMetal))
        }
        // Its burst, on everyone else on foot round where it landed (not where it only ran out of reach).
        guard victim != nil || struck != nil || wall != nil else { return }
        let from = end - dir * 0.15
        for v in soldiers where v !== victim && v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, s) {
            let d = [v.chest, v.headCenter, v.pos + float3(0, 0.3, 0)].map { length($0 - from) }.min()!
            guard d < round.radius, sees(from, v) else { continue }
            var dmg = round.damage * power * k * (1 - 0.65 * d / round.radius)
            hurtByMech(v, &dmg, by: s, weapon: weapon, headshot: false)
        }
    }

    /// Whether any of someone's head, chest or feet is in plain sight of a point.
    private func sees(_ p: float3, _ t: Soldier) -> Bool {
        world.lineOfSight(p, t.chest) || world.lineOfSight(p, t.headCenter) || world.lineOfSight(p, t.pos + float3(0, 0.3, 0))
    }

    /// A mech's round on its way and bursting, as big as it is: PHASM's slug the biggest. On every Mac.
    func presentMechRound(_ m: Mech, from a: float3, to b: float3) {
        let size: Float = m.isPhasm ? (m.phasm.pistol ? 1 : 0.5) : 0.4
        effects.addTracer(from: a, to: b, width: 0.13 * size, life: 0.05 + 0.05 * size)
        effects.addRoundBurst(at: b - Game.unit(b - a, or: float3(0, -1, 0)) * 0.1, size: size)
    }

    /// Where a ray from `o` first meets the edge of the bubble of a cleric not of `squad`, coming at it from outside, within
    /// `maxT`, and whose it is: nothing gets in past that.
    /// A mech bought and hanging over the skyline is in a bubble too, hidden until it is struck (`SkyDrop.swift`); `center`
    /// is the middle of whichever bubble it is.
    func bubbleWall(_ o: float3, _ d: float3, maxT: Float, squad: Int) -> (t: Float, cleric: Mech, center: float3)? {
        var best: (t: Float, cleric: Mech, center: float3)?
        for c in mechs where c.isCleric && c.bubbleT > 0 && c.squad != squad && !inBubble(c, o) {
            if let t = raySphere(origin: o, dir: d, center: c.pos, r: Mech.bubbleRadius), t <= (best?.t ?? maxT) { best = (t, c, c.pos) }
        }
        for c in mechs where c.skyHeld && c.squad != squad {
            let at = skyBubbleCenter(c), r = skyBubbleRadius(c)
            guard length(o - at) > r else { continue }
            if let t = raySphere(origin: o, dir: d, center: at, r: r), t <= (best?.t ?? maxT) { best = (t, c, at) }
        }
        return best
    }

    /// Damage to a soldier from a mech's guns: through their shield, knocking them down or killing them.
    /// `field` is a cleric's bubble's own harm, which its shelter doesn't take from (`MechCleric.swift`). `lethal` (PHASM's
    /// pistol up close) kills with the one blow: through their shield or the suit's armour, and dead, not knocked down,
    /// whoever in their squad still stands; never in a cleric's bubble.
    func hurtByMech(_ v: Soldier, _ dmg: inout Float, by s: Soldier, weapon: String, headshot: Bool, field: Bool = false, lethal: Bool = false) {
        let fired = dmg
        if !field { dmg = bubbleTakes(dmg, squad: v.squad, at: v.chest, from: s, or: s.pos) }
        // In a station's shield, not even the field's harm reaches them (`DownpourStations.swift`).
        else if stationShield(at: v.chest) != nil, stationShield(at: s.pos) == nil { dmg = 0 }
        let sheltered = dmg < fired
        if sheltered && dmg <= 0 { return }
        v.lastHitFrom = s.pos
        v.hurtFlash = 1
        onNetEvent?(.hurt(victim: UInt8(clamping: v.id), from: s.pos))
        onNetEvent?(.hitConfirm(shooter: UInt8(clamping: s.id), headshot: headshot))
        if s === player {
            hitMarker = 0.22
            hitMarkerHead = headshot
            onSound?(.hitConfirm(headshot: headshot))
        }
        if lethal && !sheltered {
            // What it took: all they had left, the shield in front of it included.
            let shield = v.kit.suit ? v.suitGuns.shield : mode == .royale ? v.kit.shield : 0
            dmg = v.kit.downed ? Swift.max(v.kit.bleed, 0) : Swift.max(v.health, 0) + Swift.max(shield, 0)
            s.credit(damage: dmg, headshot: headshot)
            v.brain?.notifyHit(by: s)
            kill(v, by: s, weapon: weapon, headshot: headshot)
            return
        }
        if v.kit.downed {
            hurtDowned(v, dmg, by: s, weapon: weapon, headshot: headshot)
            return
        }
        let before = dmg
        dmg = shieldAbsorb(v, dmg)
        s.credit(damage: before - dmg + Swift.min(dmg, Swift.max(v.health, 0)), headshot: headshot)
        v.health -= dmg
        v.brain?.notifyHit(by: s)
        if v.health <= 0 { fall(v, by: s, weapon: weapon, headshot: headshot) }
    }

    func fireRocket(_ s: Soldier, _ m: Mech, _ p: Mech.Pose, from tube: float3? = nil) {
        let muzzle = tube ?? m.rocketMuzzle(p)
        let aim = mechAim(m)
        var dir = normalize(aim - muzzle)
        let side = normalize(cross(dir, float3(0, 1, 0)))
        dir = normalize(dir + side * randf(-0.02, 0.02) + float3(0, randf(-0.01, 0.015), 0))
        projectiles.append(Projectile(pos: muzzle, vel: dir * Mech.rocketSpeed, shooter: s.id, mech: m.id, power: m.power(.rockets) * (m.isAnvil ? Mech.anvilRocketPower : 1)))
        onSound?(.mechRocket(muzzle, own: s === player))
        onNetEvent?(.rocket(kind: 0, pos: muzzle, vel: dir * Mech.rocketSpeed, target: 255))
    }

    private func updateRockets(dt: Float) {
        guard !projectiles.isEmpty else { return }
        var keep: [Projectile] = []
        for var r in projectiles {
            r.life -= dt
            steer(&r, dt: dt)
            let step = r.vel * dt
            let len = length(step)
            let dir = step / Swift.max(len, 1e-5)
            let wall = world.shotCast(origin: r.pos, dir: dir, maxT: len)
            glassStruck(from: r.pos, dir: dir, len: wall?.t ?? len)
            var t = wall?.t
            var struckWall = wall != nil
            for s in soldiers where s.alive && s.id != r.shooter && s.mechID == nil && !s.kit.aboard {
                if let (d, _) = hitTest(s, origin: r.pos, dir: dir, maxT: t ?? len) { t = d; struckWall = false }
            }
            for m in mechs where m.id != r.mech && m.landed {
                if let d = mechHit(m, origin: r.pos, dir: dir, maxT: t ?? len) { t = d; struckWall = false }
            }
            // An enemy cleric's bubble: it goes off on its face, which takes it whole (those in it nothing more of it), and
            // is hard against it: only `bubbleHard` of it comes off the bubble.
            if let squad = soldier(r.shooter)?.squad, let b = bubbleWall(r.pos, dir, maxT: t ?? len, squad: squad) {
                let at = r.pos + dir * Swift.max(b.t - 0.05, 0)
                bubbleSheltering = b.cleric
                strikeBubble(b.cleric, r.kind.blast.mech * r.power * Mech.bubbleHard, at: at)
                if r.kind == .plasma { plasmaImpact(r, at: at, dir: dir, wall: nil) } else { projectileBlast(r, at: at) }
                bubbleSheltering = nil
                continue
            }
            if let d = t {
                if r.kind == .plasma {
                    plasmaImpact(r, at: r.pos + dir * Swift.max(d - 0.05, 0), dir: dir, wall: struckWall ? wall : nil)
                } else {
                    projectileBlast(r, at: r.pos + dir * Swift.max(d - 0.1, 0), wall: struckWall ? wall : nil)
                }
                continue
            }
            r.pos += step
            if r.life <= 0 {
                // A plasma bolt that meets nothing fades out; anything else goes off.
                if r.kind != .plasma { projectileBlast(r, at: r.pos) }
                continue
            }
            keep.append(r)
        }
        projectiles = keep
    }

    /// Falling, for a grenade, and turning toward the mech it is locked onto, for a homing rocket. The same on every
    /// Mac, so the ones drawn on a client fly where the host's do.
    func steer(_ r: inout Projectile, dt: Float) {
        r.vel.y -= Body.gravity * r.kind.gravity * dt
        guard let id = r.target, let m = mechs.first(where: { $0.id & 255 == id & 255 }), m.landed else { return }
        // Cloaked or gone into a rift, it is lost: the rocket flies on straight.
        if m.cloaked || m.inRift { r.target = nil; return }
        let aim = m.pos + float3(0, m.spec.hipHeight + m.spec.waist + 0.9 * Mech.size, 0) - r.pos
        let speed = length(r.vel)
        guard speed > 1, length(aim) > 0.5 else { return }
        let have = r.vel / speed, want = normalize(aim)
        let angle = acos(simd_clamp(dot(have, want), -1, 1))
        let turn = Swift.min(angle, r.kind.homingTurn * dt)
        guard angle > 1e-4 else { return }
        let axis = cross(have, want)
        let dir = length(axis) > 1e-5 ? simd_quatf(angle: turn, axis: normalize(axis)).act(have) : want
        r.vel = dir * speed
    }

    /// One going off: soldiers and mechs round it hurt by how close they are, if nothing solid is between.
    func projectileBlast(_ r: Projectile, at p: float3, wall: RayHit? = nil) {
        if Mech.debug { print(String(format: "blast %d from %d at (%.1f %.1f %.1f), %.1f m from where it was fired", r.kind.rawValue, r.shooter, p.x, p.y, p.z, length(p - (soldier(r.shooter)?.eye ?? p)))) }
        if r.kind.isBoulder {
            presentRockLanding(at: p, brick: r.kind == .boulderBrick)
            onNetEvent?(.grenadeBlast(id: r.kind == .boulderBrick ? Game.rockLandBrickID : Game.rockLandID, pos: p, kind: .frag))
        } else if r.kind.heavy {
            presentRocketBlast(at: p)
            onNetEvent?(.grenadeBlast(id: Game.heavyBlastID, pos: p, kind: .frag))
        } else {
            presentGrenadeBlast(at: p)
            onNetEvent?(.grenadeBlast(id: UInt16.max, pos: p, kind: .frag))
        }
        // The wall it went off against, and cars by it: before anyone is hurt, so the blast reaches through the hole.
        blastDestruction(at: p, wall: wall, kind: r.kind.rawValue, by: soldier(r.shooter))
        guard let owner = soldier(r.shooter) else { return }
        var (R, soldierDamage, mechDamage) = r.kind.blast
        soldierDamage *= r.power
        mechDamage *= r.power
        let weapon = r.kind.weaponName
        // The one who fired it is caught in their own blast too, except the suit's rockets (fired from right up against
        // mechs) and the map's own people.
        let selfHarm = r.kind != .suitRocket && !owner.npc
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && ((v === owner && selfHarm) || isEnemy(v, owner)) {
            let exposed = [v.chest, v.headCenter, v.pos + float3(0, 0.3, 0)].filter { world.lineOfSight(p, $0) }
            guard let d = exposed.map({ length($0 - p) }).min(), d < R else { continue }
            var dmg = soldierDamage * pow(1 - d / R, 1.2) * (v === owner ? 0.5 : 1)
            hurtByMech(v, &dmg, by: owner, weapon: weapon, headshot: false)
        }
        blastMechs(at: p, by: owner, radius: R, damage: mechDamage, parry: r.kind == .plasma)
    }

    // MARK: damage

    /// Mechs of other squads caught in a blast: hurt by how close it was to their body.
    /// `parry`: a plasma bolt's or SYLVARA's shot's, which a RAIJIN on guard turns half of.
    func blastMechs(at p: float3, by owner: Soldier, radius: Float, damage: Float, sparing: Int? = nil, parry: Bool = false) {
        for m in mechs where m.landed && m.squad != owner.squad && m.id != sparing {
            let d = blastDistance(m, p)
            if d < radius { damageMech(m, damage * (1 - 0.6 * d / radius), by: owner, at: p, parry: parry) }
        }
    }

    /// How far a point is from a mech's body (its shape for bullets), 0 inside it.
    func blastDistance(_ m: Mech, _ p: float3) -> Float {
        m.shapes(pose(of: m)).map { c -> Float in
            let ab = c.b - c.a
            let t = simd_clamp(dot(p - c.a, ab) / Swift.max(dot(ab, ab), 1e-4), 0, 1)
            return Swift.max(0, length(p - (c.a + ab * t)) - c.r)
        }.min() ?? .greatestFiniteMagnitude
    }

    /// Where on a mech something struck it, for how much that hurts (`Mech.Zone`): its cockpit and head, and its back
    /// above the hips (where its works are) are weak; its legs, below the hips, are tough; the rest is plain armour.
    func hitZone(_ m: Mech, at p: float3, from: float3?) -> Mech.Zone {
        let pose = pose(of: m)
        let hips = m.shownPos.y + m.spec.hipHeight
        // (The first mech's is its visor, in front of its seat; SYLVARA's its head, over its seat in its chest.)
        let weak = m.weakSpot(pose)
        if length(p - weak) < Mech.Zone.cockpitReach * Mech.size { return .weak }
        if p.y < hips - 0.15 * m.spec.hipHeight { return .tough }
        // The back: struck from behind it, on the half of it facing away.
        let fwd = float3(-sin(m.yaw), 0, -cos(m.yaw))
        var out = p - m.shownPos
        out.y = 0
        let came = (from ?? p) - m.shownPos
        if length(out) > 0.1, dot(normalize(out), fwd) < -0.35, dot(float3(came.x, 0, came.z), fwd) < 0 { return .weak }
        return .normal
    }

    /// Takes damage, and is wrecked at none left: it throws its pilot clear, collapses and blows up (`wreckMech`).
    /// `from` is where a blow came from when that isn't `p` (a blade's swing). A cleric's shield takes most of what
    /// strikes it or comes at it from in front of it, and a cleric's bubble what comes into it from enemies outside, while
    /// it holds (`MechCleric.swift`); `field` is the bubble's own harm, which neither stops.
    /// `zoned`: a hit at one point (a bullet, a blade, a spear), which hurts by where on it it struck (`hitZone`); a
    /// blast or a crush does not. `parry`: a blow a sword can turn (a bullet, a blade or a blow, a plasma bolt,
    /// SYLVARA's shot), which a RAIJIN on guard takes half of (`raijinParry`).
    func damageMech(_ m: Mech, _ amount: Float, by s: Soldier?, at p: float3, from: float3? = nil, field: Bool = false, zoned: Bool = false,
                    weakSpot: Bool = false, parry: Bool = false) {
        guard m.health > 0 else { return }
        // A pilot in god mode (`Cheats.swift`): their mech can't be hurt either.
        if let pilot = m.pilot.flatMap(soldier), pilot.god { return }
        // In a rift (PHASM's blink, RAIJIN's void) nothing reaches it; a hit shows a PHASM.
        if m.inRift { return }
        if m.isPhasm { phasmHit(m) }
        var amount = amount
        // `weakSpot`: a weak spot struck, already counted in `amount` (SYLVARA's rifle), shown as one.
        var zone = weakSpot ? Mech.Zone.weak : Mech.Zone.normal
        if !field {
            // GABRIEL's shield: up or down, what strikes it does a tenth (`Mech.shieldBlock`), wherever it is.
            let shield = m.isCleric ? m.shieldPasses(pose(of: m), at: p, from: from) : 1
            amount *= shield
            if m.isRaijin { amount = raijinParry(m, amount, parry: parry) }
            if zoned && shield >= 1 {
                zone = hitZone(m, at: p, from: from)
                amount *= zone.scale
            }
            amount = bubbleTakes(amount, squad: m.squad, at: m.pos + float3(0, m.spec.hipHeight, 0), from: s, or: from ?? p)
            if amount <= 0 { return }
        }
        let had = m.health
        m.health -= amount
        m.sinceHit = 0
        // What a RAIJIN does to another mech charges its core (`MechRaijin.swift`).
        if role != .client { chargeCore(by: s, Swift.min(amount, Swift.max(had, 0)), on: m) }
        m.noteHit(amount)
        if let pilot = m.pilot, pilot == player?.id { shake = Swift.max(shake, Mech.hitShake(amount)) }
        // A weak spot struck shows and sounds as a headshot does.
        let weak = zone == .weak
        // Mech Killstreak is fought mech against mech: what came off an enemy's counts as damage done, for its end
        // screen and its stage. (Elsewhere a mech's thousands would swamp the damage done to people, and its badges.)
        if let s, royale?.killstreak != nil, s.squad != m.squad { s.credit(damage: Swift.min(amount, Swift.max(had, 0)), headshot: weak) }
        if let s, s === player {
            hitMarker = 0.22
            hitMarkerHead = weak
            onSound?(.hitConfirm(headshot: weak))
        }
        if let s { onNetEvent?(.hitConfirm(shooter: UInt8(clamping: s.id), headshot: weak)) }
        effects.addImpact(at: p, normal: normalize(p - (m.pos + float3(0, 3, 0))), metal: true)
        onNetEvent?(.impact(pos: p, normal: float3(0, 1, 0), metal: true))
        if let pilot = m.pilot.flatMap(soldier) { pilot.lastHitFrom = s?.pos ?? p; pilot.hurtFlash = Swift.max(pilot.hurtFlash, 0.4) }
        guard m.health <= 0 else { return }
        wreckMech(m, by: s, from: p)
    }
}
