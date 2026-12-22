import Foundation
import simd

// THE SEEKER: the sixth mech, from the user's own sketch. A hunched metal giant about as tall as GABRIEL, grown over
// with a mass of black vines that hang off it like hair, two red eyes glowing through them (`Tools/build_mech_seeker.py`).
// Part machine, part something that grew. It is the slowest thing on two legs, and it fights with what the city is
// made of.
//
// $20,000 at a station, all 20,000 of its armour on it. What it does:
//  - Its left fist (the swap or melee key) is a battering ram: a haymaker that breaks walls and the parts of buildings
//    it lands on, bringing down what they held, and throws soldiers and mechs about.
//  - Its right forearm ends in a bud of three claws. It throws debris, and gets it by breaking things: every punch that
//    lands on a building leaves a piece lying at its foot, a shove into one leaves two, and any building coming down
//    leaves pieces where it falls (`Game.dropLump`). Fire, with nothing held and debris in reach, opens the claw: the
//    arm reaches down for the nearest piece and comes up with it. With none in reach Fire does nothing (the HUD says
//    so). Fire again pitches it like a boulder, overarm, where its pilot aims: it flies in an arc and
//    shatters where it lands, hurting everything round it and caving in walls. The melee key while it holds one swings
//    it instead of the fist; a boulder takes two swings before it breaks up.
//  - The sights key shoves: both arms out in front of it, into whatever is there. A small building it puts its hands to
//    comes down whole (every support of its ground floor gives way); a big one has its front broken in. A mech in front
//    is shoved back and hurt.
//  - Wherever it walks it leaves a faint trail of black vines that stays a while and poisons enemies on foot standing in
//    it (`trail`).
//  - Its vines grow back over what is hurt: once it has gone `regrowAfter` seconds unhit, a little armour a second.
//  - Bought after ($12,000), the grasp (the grenade key): vines burst from the ground under every enemy within
//    `graspRadius` of it (as far as GABRIEL's bubble reaches) and hold them. Someone on foot can't walk or jump while held
//    (they can still shoot), and takes poison; they can tear free by pressing Jump again and again. A mech held is slowed
//    to a crawl and can't dash or fly. It lasts `graspTime`, then the vines let go and it grows back over `graspCooldown`.
//
// The host runs it; the others are told what it is doing (`MechNet.seeker`) and draw it, and each Mac lays its trail
// itself from where it walks.

extension Mech {
    /// What its grasp is, of the features (`Features`): GABRIEL's bubble's bit, which no SEEKER has.
    static let seekerGraspPrice = 12000

    // Its arms (the parts' size): the upper arm, and the forearm to the middle of the fist (left) or the wrist (right).
    static let seekerUpperArm: Float = 1.5
    static let seekerForearm: Float = 1.5
    static let seekerWrist: Float = 1.25
    /// Where a held boulder's middle is, down the right forearm; and the claws, round the wrist at this radius.
    static let seekerHold: Float = 1.95
    static let seekerRing: Float = 0.42
    /// The claws' turn (radians, about their hinges): splayed open, closed on a boulder, closed into the bud.
    static var seekerClawAngles = float3(-0.62, -0.2185, 0.30)
    /// The hinges of the vines hanging down its front and its back, on its torso, and how long each hangs.
    static let seekerVineFront = float3(0, 0.3, -0.8)
    static let seekerVineBack = float3(0, 2.1, 0.7)
    static let seekerFrontLength: Float = 2.4
    static let seekerBackLength: Float = 4.4

    // The fist: its time, when it lands, the rest after; its reach, how wide; what it does.
    static let punchTime: Float = 0.85
    static let punchLands: Float = 0.42
    static let punchRest: Float = 0.3
    static let punchReach: Float = 17
    static let punchArc: Float = 0.45
    static let punchVsMech: Float = 1200
    static let punchVsSoldier: Float = 160
    /// What it does to a building where it lands, and how far round that.
    static let punchVsStructure: (damage: Float, reach: Float) = (900, 3.2)
    // Swinging a boulder in place of the fist: harder, a little further; a boulder takes this many.
    static let rockSwingTime: Float = 1.0
    static let rockSwingLands: Float = 0.5
    static let rockSwingReach: Float = 20
    static let rockSwingVsMech: Float = 1800
    static let rockSwingVsSoldier: Float = 220
    static let rockSwingVsStructure: (damage: Float, reach: Float) = (1100, 3.8)
    static let rockSwings = 2

    // Picking debris up: how far round it its claw reaches for a piece, the reach out, the claws closing, the pull back.
    // (`tearVsStructure` and `WallHole.tear` are from when it tore pieces out of walls: not used now.)
    static let tearReach: Float = 17
    static let tearTime: Float = 1.15
    static let tearGrab: Float = 0.55
    static let tearVsStructure: (damage: Float, reach: Float) = (700, 2.4)
    /// Debris lying about to pick up: how long it lies there, and the most at once.
    static let lumpLife: Float = 150
    static let lumpsMost = 80
    /// How deep rubble must be for its claw to pull a chunk out of it.
    static let rubbleDeep: Float = 0.5
    // Throwing it: wound back over the shoulder, let go at `rockRelease`, followed through to `rockThrowTime`; how fast it
    // leaves the hand.
    static let rockThrowTime: Float = 0.95
    static let rockRelease: Float = 0.58
    /// Thrown like a beast: fast and straight where it's aimed, dropping like a rifle bullet (3 m by 150 m off).
    static let rockSpeed: Float = 150 * (Body.gravity / (2 * 3)).squareRoot()
    /// Its blast where it lands: how far, what it does to someone on foot and to a mech at the middle (`Projectile.Kind.boulder`).
    static let rockBlast: (radius: Float, soldier: Float, mech: Float) = (9, 220, 2200)
    static let rockVsStructure: (damage: Float, reach: Float) = (800, 4.5)
    static let rockName = "SEEKER boulder"

    // The shove: its time, when its hands land, the wait after; how far in front and how wide; what it does.
    static let shoveTime: Float = 1.1
    static let shoveLands: Float = 0.62
    static let shoveCooldown: Float = 6
    static let shoveReach: Float = 13
    static let shoveWide: Float = 9
    static let shoveVsMech: Float = 900
    static let shoveVsSoldier: Float = 120
    static let shoveVsStructure: Float = 2600
    /// The most a building can be (tall, across) and still come down whole when it is shoved.
    static let shoveWholeHeight: Float = 30
    static let shoveWholeAcross: Float = 34
    static let shoveName = "SEEKER shove"
    static let punchName = "SEEKER fist"

    // The trail: a patch laid every so far it walks, how long each lasts, how near one hurts and what it does a second.
    static let trailEvery: Float = 3.2
    static let trailLife: Float = 14
    static let trailRadius: Float = 2.7
    static let trailHurt: Float = 18
    static let trailMost = 70
    static let trailName = "SEEKER vines"

    // The grasp: how far it reaches (GABRIEL's bubble's reach), how long it holds, the wait after; the poison while held
    // a second; how much a press of Jump frees someone held; how slow a mech held goes.
    static let graspRadius: Float = 33
    static let graspTime: Float = 8
    static let graspCooldown: Float = 40
    static let graspHurt: Float = 15
    static let graspTear: Float = 0.06
    static let botTear: Float = 2.5
    static let graspSlow: Float = 0.3
    static let graspMost = 12
    static let graspGrow: Float = 0.5

    /// Its vines growing back over what is hurt: after this long unhit, this much a second.
    static let regrowAfter: Float = 6
    static let regrowRate: Float = 40

    var isSeeker: Bool { kind == .seeker }

    /// Its claws, 0 closed into the bud to 1 splayed open, and whether they're closed on a boulder.
    var clawOpen: Float {
        let s = seeker
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        if s.tearT > 0 {
            // Open reaching in, shut on what it grabs.
            return ease(s.tearT / 0.3) * (1 - ease((s.tearT - Mech.tearGrab + 0.05) / 0.15))
        }
        if s.throwT > 0 {
            // Open as it lets go, then shut again.
            return ease((s.throwT - Mech.rockRelease + 0.04) / 0.08) * (1 - ease((s.throwT - Mech.rockRelease - 0.15) / 0.25))
        }
        return 0
    }

    /// How far round each claw is turned, now.
    var clawTurn: Float {
        let a = Mech.seekerClawAngles
        let shut = seeker.rock != 0 && (seeker.throwT <= 0 || seeker.throwT < Mech.rockRelease) ? a.y : a.z
        return shut + (a.x - shut) * clawOpen
    }

    /// Its upper body as posed: hunched; the fist thrown, the claw reaching, carrying and pitching, both arms shoving or
    /// raised to call its vines; the vines down its front and back hanging clear of its legs.
    func seekerUpperBody(_ p: inout Pose, lean: Float, bend: Float, settle: Float, twist walkTwist: Float, upright: Float) {
        let sp = spec, k = Mech.size, s = seeker
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        let up = float3(0, 1, 0)
        let aim = aimDir
        let flatFwd = float3(-sin(yaw), 0, -cos(yaw))
        // The punch: drawn back, thrown, back. The throw: wound back high, whipped over, followed through.
        let pt = s.punchT / Mech.punchTime
        let draw = s.punchT > 0 ? ease(pt / 0.35) * (1 - ease((pt - 0.4) / 0.12)) : 0
        let thrown = s.punchT > 0 ? ease((pt - 0.38) / 0.14) * (1 - ease((pt - 0.68) / 0.32)) : 0
        let tt = s.throwT
        let wind = tt > 0 ? ease(tt / 0.45) : 0
        let whip = tt > 0 ? ease((tt - 0.45) / 0.15) : 0
        let done = tt > 0 ? ease((tt - 0.65) / (Mech.rockThrowTime - 0.65)) : 0
        let st = s.swingT / Mech.rockSwingTime
        let cock = s.swingT > 0 ? ease(st / 0.4) : 0
        let cut = s.swingT > 0 ? ease((st - 0.38) / 0.18) : 0
        let home = s.swingT > 0 ? 1 - ease((st - 0.7) / 0.3) : 0
        let sh = s.shoveT / Mech.shoveTime
        let brace = s.shoveT > 0 ? ease(sh / 0.45) * (1 - ease((sh - 0.75) / 0.25)) : 0
        let push = s.shoveT > 0 ? ease((sh - 0.45) / 0.15) * (1 - ease((sh - 0.75) / 0.25)) : 0
        let call = s.graspUp > 0 ? Swift.min(1, s.graspUp) : 0
        let tear = s.tearT > 0 ? ease(s.tearT / 0.45) * (1 - ease((s.tearT - 0.75) / 0.4)) : 0
        // The body turns into a punch (left fist forward: turning right) and a throw, bows into a shove.
        let turn = (-0.3 * draw + 0.55 * thrown) * (1 - 0) + (0.45 * wind - 0.75 * whip) * (1 - done) + (0.5 * cock - 0.9 * cut) * home
        let bow = 0.28 + 0.25 * push + 0.12 * brace + 0.25 * whip * (1 - done) + 0.15 * tear + 0.15 * cut * home - 0.15 * call
        p.torso = p.pelvis * float4x4(translation: float3(0, sp.waist, 0)) * float4x4(rotationZ: -upright)
            * float4x4(rotationY: yaw - legYaw + walkTwist + turn)
            * float4x4(rotationX: -lean - bend - bow)
        let torsoRight = normalize(p.torso.transformDir(float3(1, 0, 0)))
        let torsoBack = normalize(p.torso.transformDir(float3(0, 0, 1)))
        let shoulderR = p.torso.transformPoint(sp.shoulder), shoulderL = p.torso.transformPoint(sp.shoulder * float3(-1, 1, 1))
        let upper = Mech.seekerUpperArm * k, fore = Mech.seekerForearm * k
        // The arms hang, swinging a little against its stride, the hands at its knees.
        let swing = 0.35 * saturate(speed / sp.walkSpeed) * sin(stride - Mech.footfallPhase)
        let restR = shoulderR + torsoRight * (0.25 * k) - up * (2.45 * k) + flatFwd * ((0.55 + swing) * k)
        let restL = shoulderL - torsoRight * (0.25 * k) - up * (2.45 * k) + flatFwd * ((0.55 - swing) * k)

        // The left fist.
        var handL = restL
        if s.punchT > 0 {
            let back = shoulderL - flatFwd * (1.0 * k) - up * (0.7 * k) - torsoRight * (0.3 * k)
            let out = shoulderL + aim * (2.85 * k) + torsoRight * (0.55 * k) - up * (0.25 * k)
            handL += (back - handL) * draw
            handL += (out - handL) * thrown
        }
        // The right claw.
        var handR = restR
        if s.rock != 0 && s.throwT <= 0 && s.swingT <= 0 {
            // Carried up at its shoulder, ready.
            let carry = shoulderR + torsoRight * (0.35 * k) - up * (0.55 * k) + flatFwd * (1.4 * k)
            handR = carry
        }
        if s.tearT > 0 {
            let reach = s.tearAt
            let to = reach - shoulderR
            let out = shoulderR + Game.unit(to, or: flatFwd) * Swift.min(length(to), (Mech.seekerUpperArm + Mech.seekerHold) * k * 0.97)
            let carry = shoulderR + torsoRight * (0.35 * k) - up * (0.55 * k) + flatFwd * (1.4 * k)
            handR += (out - handR) * tear
            if s.tearT > 0.75 { handR += (carry - handR) * ease((s.tearT - 0.75) / 0.4) }
        }
        if s.throwT > 0 {
            // Overarm, a pitcher's: back and up behind its head, over the top along the aim, down across.
            let back = shoulderR + up * (1.0 * k) - flatFwd * (1.5 * k) + torsoRight * (0.4 * k)
            let over = shoulderR + up * (0.6 * k) + aim * (2.6 * k)
            let follow = shoulderR - up * (1.6 * k) + flatFwd * (1.6 * k) - torsoRight * (0.9 * k)
            let carry = shoulderR + torsoRight * (0.35 * k) - up * (0.55 * k) + flatFwd * (1.4 * k)
            handR = carry + (back - carry) * wind
            handR += (over - handR) * whip
            handR += (follow - handR) * ease((tt - 0.6) / 0.15) * (1 - done)
            handR += (restR - handR) * done
        }
        if s.swingT > 0 {
            // A boulder brought round from high on the right, across and down in front.
            let high = shoulderR + up * (1.1 * k) + torsoRight * (0.9 * k) - flatFwd * (0.6 * k)
            let low = shoulderR + flatFwd * (2.6 * k) - up * (1.4 * k) - torsoRight * (1.4 * k)
            let held = cock * home
            handR = restR + (high + (low - high) * cut - restR) * held
        }
        if s.shoveT > 0 {
            let palm = shoulderR - up * (0.6 * k) + flatFwd * ((1.4 + 1.3 * push) * k) - torsoRight * (0.25 * k)
            handR += (palm - handR) * brace
            let palmL = shoulderL - up * (0.6 * k) + flatFwd * ((1.4 + 1.3 * push) * k) + torsoRight * (0.25 * k)
            handL += (palmL - handL) * brace
        }
        if call > 0 {
            // Both arms flung out and up as its vines burst from the ground.
            let rise = ease(call * 3) * (1 - ease((call - 0.6) / 0.4))
            let lift: float3 = up * (0.8 * k) + flatFwd * (0.5 * k)
            let outR: float3 = shoulderR + torsoRight * (2.2 * k) + lift
            let outL: float3 = shoulderL - torsoRight * (2.2 * k) + lift
            let held: Float = s.rock == 0 ? 1 : 0.3
            handR += (outR - handR) * (rise * held)
            handL += (outL - handL) * rise
        }
        let poleR = normalize(torsoBack * 0.8 + torsoRight * 0.6 - up * 0.2)
        let poleL = normalize(torsoBack * 0.8 - torsoRight * 0.6 - up * 0.2)
        // The claw's middle (where a boulder sits) at the hand.
        let (armR, foreR) = Mech.seekerArm(shoulder: shoulderR, hand: handR, upper: upper, fore: Mech.seekerHold * k, pole: poleR, right: torsoRight)
        let (armL, foreL) = Mech.seekerArm(shoulder: shoulderL, hand: handL, upper: upper, fore: fore, pole: poleL, right: torsoRight)
        p.armR = armR
        p.armL = armL
        p.fore[0] = foreR
        p.fore[1] = foreL
        let turnC = clawTurn
        for c in 0..<3 {
            p.claws[c] = foreR * float4x4(translation: float3(0, -Mech.seekerWrist * k, 0)) * float4x4(rotationY: Float(c) * 2 * .pi / 3)
                * float4x4(translation: float3(0, 0, Mech.seekerRing * k)) * float4x4(rotationX: turnC)
        }
        // A boulder held in the claws, turned a little as it goes.
        p.spear = foreR * float4x4(translation: float3(0, -Mech.seekerHold * k, 0)) * float4x4(rotationY: 0.6) * float4x4(rotationX: 0.4)

        // The vines down its front from its chest, swung forward clear of the thigh that is ahead; down its back, out
        // behind it clear of its legs, and blown back as it goes.
        let hinge = p.torso.transformPoint(Mech.seekerVineFront * k)
        let legFwd = float3(-sin(legYaw), 0, -cos(legYaw))
        var front: Float = 0.05
        for i in 0..<2 {
            for q in [p.knee[i], (p.knee[i] + p.hip[i]) * 0.5] {
                let d = q - hinge
                let drop = Swift.max(-d.y, 0.5 * k)
                front = Swift.max(front, atan2(dot(d, legFwd) + 0.5 * k, drop))
            }
        }
        p.tabard = Mech.frame(at: hinge, back: -legFwd, up: up) * float4x4(rotationX: Swift.min(front, 1.2))
        let backAt = p.torso.transformPoint(Mech.seekerVineBack * k)
        let flatBack = Game.unit(float3(torsoBack.x, 0, torsoBack.z), or: -flatFwd)
        var behind = 0.08 + 0.18 * saturate(speed / sp.runSpeed)
        for i in 0..<2 {
            for q in [p.knee[i], p.ankle[i], (p.hip[i] + p.knee[i]) * 0.5] {
                let d = q - backAt
                let drop = Swift.max(-d.y, 0.5 * k)
                behind = Swift.max(behind, atan2(dot(d, flatBack) + 0.5 * k, drop))
            }
        }
        p.cape = Mech.frame(at: backAt, back: flatBack, up: up) * float4x4(rotationX: -Swift.min(behind, 1.0))
    }

    /// An arm from the shoulder to a hand: its elbow where the two bones meet, on the side of `pole`; the hand as near as
    /// the arm reaches. The upper arm's frame and the forearm's (each hanging down its own -y), turned so their x is as
    /// near `right` as it can be.
    static func seekerArm(shoulder s: float3, hand h: float3, upper a: Float, fore b: Float, pole: float3, right: float3)
        -> (upper: float4x4, fore: float4x4) {
        var d = h - s
        var l = length(d)
        if l > a + b - 0.01 { d *= (a + b - 0.01) / l; l = a + b - 0.01 }
        if l < abs(a - b) + 0.01 {
            d = (l > 1e-4 ? d / l : float3(0, -1, 0)) * (abs(a - b) + 0.01)
            l = abs(a - b) + 0.01
        }
        let dir = d / l
        var side = pole - dir * dot(pole, dir)
        side = length(side) > 1e-4 ? normalize(side) : normalize(cross(dir, float3(1, 0, 0)))
        let cosA = simd_clamp((a * a + l * l - b * b) / (2 * a * l), -1, 1)
        let elbow = s + dir * (a * cosA) + side * (a * (1 - cosA * cosA).squareRoot())
        let hand = s + d
        return (Mech.bone(from: s, to: elbow, right: right), Mech.bone(from: elbow, to: hand, right: right))
    }

    /// Where the middle of its claw is (where a boulder is held), as posed.
    func seekerHold(_ p: Pose) -> float3 { p.spear.transformPoint(.zero) }
    /// The front of its fist, as posed.
    func seekerKnuckles(_ p: Pose) -> float3 { p.fore[1].transformPoint(float3(0, -1.85, 0) * Mech.size) }

    /// Its shape for bullets: its hunched chest and head, its hips, each arm and each leg.
    func seekerShapes(_ p: Pose) -> [(a: float3, b: float3, r: Float)] {
        let k = Mech.size
        var out: [(float3, float3, Float)] = [
            (p.torso.transformPoint(float3(-0.85, 1.15, 0.1) * k), p.torso.transformPoint(float3(0.85, 1.15, 0.1) * k), 1.05 * k),
            (p.torso.transformPoint(float3(0, 0.2, 0) * k), p.torso.transformPoint(float3(0, 0.75, 0) * k), 0.75 * k),
            (p.torso.transformPoint(float3(0, 1.9, -0.55) * k), p.torso.transformPoint(float3(0, 2.3, -0.5) * k), 0.5 * k),
            (p.pelvis.transformPoint(float3(-0.6, 0.1, 0) * k), p.pelvis.transformPoint(float3(0.6, 0.1, 0) * k), 0.6 * k),
        ]
        for i in 0..<2 {
            let arm = i == 0 ? p.armR : p.armL
            out.append((arm.transformPoint(.zero), arm.transformPoint(float3(0, -Mech.seekerUpperArm, 0) * k), 0.45 * k))
            out.append((p.fore[i].transformPoint(.zero), p.fore[i].transformPoint(float3(0, -(i == 0 ? Mech.seekerHold : 1.75), 0) * k), 0.4 * k))
            out.append((p.hip[i], p.knee[i], spec.thighR))
            out.append((p.knee[i], p.ankle[i], spec.shinR))
            let heel = p.ankle[i] + float3(0, -0.15, 0) * k
            out.append((heel, heel + float3(-sin(legYaw), 0, -cos(legYaw)) * 0.6 * k, 0.32 * k))
        }
        return out
    }

    /// How long its grasp holds, and how long it takes to grow back, at its mark.
    var graspLasts: Float { [Mech.graspTime, Mech.graspTime, 10, 12, 14][Swift.min(Swift.max(mark(.grasp), 0), 4)] }
    var graspRest: Float { [Mech.graspCooldown, Mech.graspCooldown, 35, 30, 25][Swift.min(Swift.max(mark(.grasp), 0), 4)] }
    var graspReach: Float { [Mech.graspRadius, Mech.graspRadius, 37, 41, 45][Swift.min(Swift.max(mark(.grasp), 0), 4)] }
}

extension Mech.Features {
    /// THE SEEKER's grasp (`MechSeeker.swift`): GABRIEL's bubble's bit, which no SEEKER has.
    static let grasp = bubble
}

/// THE SEEKER's own (`MechSeeker.swift`): what its fist, its claw and its vines are doing.
struct SeekerState: Equatable {
    /// How far through its punch, its tearing a boulder out, its throw, its swing with a boulder and its shove (seconds,
    /// 0 for none), and the waits after a punch and a shove.
    var punchT: Float = 0
    var punchCool: Float = 0
    var tearT: Float = 0
    var throwT: Float = 0
    var swingT: Float = 0
    var shoveT: Float = 0
    var shoveCool: Float = 0
    /// What its claw holds: 0 nothing, 1 a lump of concrete, 2 of brick; and how many swings that has left in it.
    var rock: UInt8 = 0
    var swings: Int = 0
    /// Where its claw reaches for the piece of debris it picks up (`tearWall` no longer used).
    var tearAt = float3.zero
    var tearWall = false
    /// The grasp: seconds left (0 for none) and the wait after; who it holds (soldier ids, then mech ids). `graspUp`: how
    /// long since it went up, for drawing its arms flung up (each Mac's own).
    var graspT: Float = 0
    var graspCool: Float = 0
    var held: [Int] = []
    var heldMechs: [Int] = []
    var graspUp: Float = 0
    var graspTick: Float = 0
    /// Fire held last step, so a press does one thing.
    var fireHeld = false
    // The trail (each Mac's own, from where it walks): each patch where it lies, when it was laid (`Game.time`), and
    // its turn; where the last was laid; the next time the host hurts those in it.
    var trail: [SeekerPatch] = []
    var lastPatch: float3?
    var trailTick: Float = 0
    var trailSeed: UInt32 = 0

    static func == (a: SeekerState, b: SeekerState) -> Bool {
        a.punchT == b.punchT && a.tearT == b.tearT && a.throwT == b.throwT && a.swingT == b.swingT && a.shoveT == b.shoveT
            && a.rock == b.rock && a.graspT == b.graspT && a.held == b.held && a.heldMechs == b.heldMechs
    }
}

/// A patch of THE SEEKER's trail.
struct SeekerPatch {
    var at: float3
    var born: Float
    var turn: Float
    var size: Float
}

extension Game {
    // MARK: its pilot's input (host)

    /// Its fist, its claw, its shove and its grasp, for whoever pilots it. On the host.
    func seekerWeapons(_ s: Soldier, _ m: Mech, cmd: UserCmd, pose p: Mech.Pose, ready: Bool, dt: Float) {
        var st = m.seeker
        let press = cmd.fire && !st.fireHeld
        st.fireHeld = cmd.fire
        let busy = st.punchT > 0 || st.tearT > 0 || st.throwT > 0 || st.swingT > 0 || st.shoveT > 0
        m.seeker = st
        if press && ready && !busy {
            if m.seeker.rock == 0 {
                if m.has(.cannon) { beginTear(s, m, p) }
            } else {
                m.seeker.throwT = dt
                onSound?(.mechSwing(m.pos + float3(0, m.spec.hipHeight, 0), own: s === player))
            }
        }
        let strike = (cmd.drop || cmd.selectSlot != nil || cmd.melee) && ready
        if strike && !busy && m.seeker.punchCool <= 0 && m.has(.sword) {
            if m.seeker.rock != 0 { m.seeker.swingT = dt } else { m.seeker.punchT = dt }
            onSound?(.mechSwing(m.pos + float3(0, m.spec.hipHeight, 0), own: s === player))
        }
        if cmd.scopeToggle && ready && !busy && m.seeker.shoveCool <= 0 {
            m.seeker.shoveT = dt
            onSound?(.mechSwing(m.pos + float3(0, m.spec.hipHeight, 0), own: s === player))
        }
        if cmd.grenade && ready && m.has(.grasp) && m.seeker.graspT <= 0 && m.seeker.graspCool <= 0 { seekerGrasp(s, m) }
        seekerMoves(s, m, dt: dt)
    }

    /// Its moves played on, each striking when it comes to it. On the host.
    func seekerMoves(_ s: Soldier?, _ m: Mech, dt: Float) {
        func on(_ t: inout Float, _ at: Float, _ end: Float, _ hit: () -> Void) -> Bool {
            guard t > 0 else { return false }
            let before = t
            t += dt
            if before < at && t >= at { hit() }
            if t >= end { t = 0; return true }
            return false
        }
        let by = s ?? m.pilot.flatMap(soldier) ?? soldier(m.owner)
        var t = m.seeker.punchT
        if on(&t, Mech.punchLands, Mech.punchTime, { if let by { seekerPunch(by, m) } }) { m.seeker.punchCool = Mech.punchRest }
        m.seeker.punchT = t
        t = m.seeker.swingT
        if on(&t, Mech.rockSwingLands, Mech.rockSwingTime, { if let by { seekerSwing(by, m) } }) { m.seeker.punchCool = Mech.punchRest }
        m.seeker.swingT = t
        t = m.seeker.tearT
        _ = on(&t, Mech.tearGrab, Mech.tearTime, { tearOut(by, m) })
        m.seeker.tearT = t
        t = m.seeker.throwT
        _ = on(&t, Mech.rockRelease, Mech.rockThrowTime, { if let by { throwRock(by, m) } })
        m.seeker.throwT = t
        t = m.seeker.shoveT
        if on(&t, Mech.shoveLands, Mech.shoveTime, { if let by { seekerShove(by, m) } }) { m.seeker.shoveCool = Mech.shoveCooldown }
        m.seeker.shoveT = t
    }

    // MARK: the fist

    /// The fist lands: everyone and every mech in front within its reach, and the building it meets broken in where it
    /// lands. On the host.
    func seekerPunch(_ s: Soldier, _ m: Mech) {
        let power = m.power(.sword)
        meleeStrike(s, m, reach: Mech.punchReach, arc: Mech.punchArc, soldierDamage: Mech.punchVsSoldier * power,
                    mechDamage: Mech.punchVsMech * power, weapon: Mech.punchName)
        let p = pose(of: m)
        let fist = m.seekerKnuckles(p)
        knockBack(m, reach: Mech.punchReach, arc: Mech.punchArc, push: 9)
        seekerSmash(s, m, from: p.armL.transformPoint(.zero), to: fist + aimFlat(m) * 3, blow: Mech.punchVsStructure, power: power,
                    reach: length(float2(fist.x - m.pos.x, fist.z - m.pos.z)) + 3)
    }

    /// A boulder swung: harder than the fist, further; it breaks up after its last swing. On the host.
    func seekerSwing(_ s: Soldier, _ m: Mech) {
        let power = m.power(.sword) * m.power(.cannon)
        meleeStrike(s, m, reach: Mech.rockSwingReach, arc: 0.9, soldierDamage: Mech.rockSwingVsSoldier * power,
                    mechDamage: Mech.rockSwingVsMech * power, weapon: Mech.rockName)
        knockBack(m, reach: Mech.rockSwingReach, arc: 0.9, push: 12)
        let p = pose(of: m)
        let at = m.seekerHold(p)
        seekerSmash(s, m, from: p.armR.transformPoint(.zero), to: at + aimFlat(m) * 4, blow: Mech.rockSwingVsStructure, power: power,
                    reach: length(float2(at.x - m.pos.x, at.z - m.pos.z)) + 4)
        m.seeker.swings -= 1
        if m.seeker.swings <= 0 {
            let kind = m.seeker.rock
            m.seeker.rock = 0
            rockBurst(at: at, dir: aimFlat(m), brick: kind == 2, big: false)
            onNetEvent?(.grenadeBlast(id: Game.rockBreakID, pos: at, kind: .frag))
        }
    }

    /// The flat way it faces.
    func aimFlat(_ m: Mech) -> float3 { float3(-sin(m.yaw), 0, -cos(m.yaw)) }

    /// `v` made a unit long; `or` where it is too short to have a way (a point inside a wall gives a line of no length,
    /// and a NaN way crashed the ground's raycast).
    static func unit(_ v: float3, or fallback: float3) -> float3 {
        let l = length(v)
        return l > 1e-3 && l.isFinite ? v / l : fallback
    }

    /// A blow from `a` to `b` (its shoulder to past its fist): the building it meets there broken in (a hole, the parts
    /// round it hurt, cars by it blown up), and the dust and stone of it. Nothing met: a shock in the air.
    /// It stands taller than most of what it punches: the blow's line from its shoulder, else the same reach in front of
    /// it lower down (a low building, a wall), the first that meets something.
    func seekerSmash(_ s: Soldier, _ m: Mech, from a: float3, to b: float3, blow: (damage: Float, reach: Float), power: Float, reach: Float) {
        let fwd = aimFlat(m)
        let body = m.pos + fwd * (m.spec.radius * 0.6)
        var lines = [(a, b)]
        for h: Float in [0.55, 0.3, 0.12] {
            let y = float3(0, m.spec.height * h, 0)
            lines.append((body + y, m.pos + fwd * reach + y))
        }
        guard let (from, at) = lines.lazy.compactMap({ l in self.structureAlong(l.0, l.1, within: 0.8).map { (l.0, $0) } }).first else {
            blastCars(at: b, reach: 4, by: s)
            return
        }
        let d = Game.unit(at - from, or: fwd)
        let hit = world.shotCast(origin: at - d * 2, dir: d, maxT: 5)
        blastWall(at: hit?.position ?? at, hit: hit, kind: WallHole.fist)
        hurtStructure(at: at, damage: blow.damage * power, reach: blow.reach, by: s)
        blastCars(at: at, reach: 5, by: s)
        effects.addPunch(at: at, dir: -d)
        meleeSparks(at: at, dir: -d, size: 1.2)
        onNetEvent?(.grenadeBlast(id: Game.rockDustID, pos: at, kind: .frag))
        // Lumps of the wall knocked out of it, and dust; one big enough to pick up and throw left at its foot.
        rockBurst(at: at, dir: -d, brick: brickAt(at), big: false)
        dropLump(at: at - float3(d.x, 0, d.z) * 1.5, brick: brickAt(at))
        if let me = player, me.alive { shake = Swift.max(shake, 0.35 * saturate(1 - length(me.pos - at) / 40)) }
    }

    /// Soldiers in front of it, within `reach`, thrown back and up.
    func knockBack(_ m: Mech, reach: Float, arc: Float, push: Float) {
        guard let by = m.pilot.flatMap(soldier) ?? soldier(m.owner) else { return }
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, by) && inMelee(m, v.pos, wide: 0.8, reach: reach, arc: arc) {
            var away = float3(v.pos.x - m.pos.x, 0, v.pos.z - m.pos.z)
            away = length(away) > 0.1 ? normalize(away) : aimFlat(m)
            v.vel += away * push + float3(0, push * 0.45, 0)
            v.onGround = false
        }
    }

    // MARK: the claw and its boulder

    /// Fire with the claw empty: it reaches for the nearest piece of debris within its reach, if there is one (none:
    /// nothing happens; the HUD says so). On the host.
    func beginTear(_ s: Soldier, _ m: Mech, _ p: Mech.Pose) {
        guard let at = lumpInReach(m).map({ collapse.lumps[$0].at }) ?? rubbleInReach(m) else { return }
        m.seeker.tearAt = at
        m.seeker.tearWall = false
        m.seeker.tearT = 1e-3
        onSound?(.mechSwing(m.pos + float3(0, m.spec.hipHeight, 0), own: s === player))
    }

    /// The claws close on the piece it reached for: it comes up in the claw, if it is still there. On the host.
    func tearOut(_ s: Soldier?, _ m: Mech) {
        let at = m.seeker.tearAt
        let brick: Bool
        if let i = collapse.lumps.indices.min(by: { length(collapse.lumps[$0].at - at) < length(collapse.lumps[$1].at - at) }),
           length(collapse.lumps[i].at - at) < 3 {
            brick = collapse.lumps[i].brick
            takeLump(i)
        } else if Game.rubbleDepth(world.damage.current.fallen.values, at: at) > Mech.rubbleDeep {
            // A chunk pulled out of a heap of rubble: there is always more.
            brick = brickAt(at)
        } else { return }
        m.seeker.rock = brick ? 2 : 1
        m.seeker.swings = Mech.rockSwings
        rockDust(at: at, dir: float3(0, 1, 0))
        onSound?(.mechStrike(at, punch: true, own: false))
    }

    // MARK: debris to pick up

    /// The nearest piece of debris its claw can reach: in front of it or beside it, within its reach.
    func lumpInReach(_ m: Mech) -> Int? {
        let fwd = aimFlat(m)
        var best: (i: Int, d: Float)?
        for (i, l) in collapse.lumps.enumerated() where time - l.born < Mech.lumpLife {
            let off = float3(l.at.x - m.pos.x, 0, l.at.z - m.pos.z)
            let d = length(off)
            guard d <= Mech.tearReach, Game.clawHeight(l.at.y - m.pos.y), d < 2 || dot(off / d, fwd) > -0.3 else { continue }
            if best == nil || d < best!.d { best = (i, d) }
        }
        return best?.i
    }

    /// Whether `dy` (debris less the mech's feet) is in its claw's reach: down off a heap it stands on, or up on one.
    static func clawHeight(_ dy: Float) -> Bool { dy > -14 && dy < 8 }

    /// A heap of rubble its claw can reach (where a building came down, whenever it did, a SEEKER in the match or not):
    /// the nearest point of it, at its top, under its feet or in front of it or beside it. A heap never runs out.
    func rubbleInReach(_ m: Mech) -> float3? {
        let heaps = world.damage.current.fallen.values.filter { f in
            !f.field.isEmpty && f.field.bounds.min.x < m.pos.x + Mech.tearReach && f.field.bounds.max.x > m.pos.x - Mech.tearReach
                && f.field.bounds.min.z < m.pos.z + Mech.tearReach && f.field.bounds.max.z > m.pos.z - Mech.tearReach
        }
        guard !heaps.isEmpty else { return nil }
        let fwd = aimFlat(m)
        let side = float3(-fwd.z, 0, fwd.x)
        for r: Float in [0, 3, 6, 9, 12, 15, Mech.tearReach] {
            var best: (p: float3, d: Float)?
            for a in stride(from: Float(-2.2), through: 2.2, by: r < 1 ? 10 : 0.35) {
                let off = r < 1 ? float3(0, 0, 0) : (fwd * cos(a) + side * sin(a)) * r
                let p = float3(m.pos.x + off.x, m.pos.y, m.pos.z + off.z)
                guard let top = Game.rubbleTopIn(heaps, at: p, below: m.pos.y + 8), Game.clawHeight(top - m.pos.y),
                      Game.rubbleDepth(heaps, at: float3(p.x, top, p.z)) > Mech.rubbleDeep else { continue }
                let d = abs(a)
                if best == nil || d < best!.d { best = (float3(p.x, top, p.z), d) }
            }
            if let b = best { return b.p }
        }
        return nil
    }

    /// The top of the rubble at `p` in any of `heaps`, the highest at or under `y`.
    static func rubbleTopIn<S: Sequence>(_ heaps: S, at p: float3, below y: Float) -> Float? where S.Element == CityDamage.FallenBuilding {
        var best: Float?
        for f in heaps { if let t = rubbleTop(f.field, at: p, below: y), best == nil || t > best! { best = t } }
        return best
    }

    /// How deep the rubble is at `p` (its top at about `p.y`) in any of `heaps`: 0 where there is none.
    static func rubbleDepth<S: Sequence>(_ heaps: S, at p: float3) -> Float where S.Element == CityDamage.FallenBuilding {
        var deep: Float = 0
        for f in heaps {
            guard !f.field.isEmpty, let c = f.field.index(p.x, p.z) else { continue }
            for l in f.field.layers where !l.floor[c].isNaN && abs(l.top[c] - p.y) < 1.5 { deep = Swift.max(deep, l.top[c] - l.floor[c]) }
        }
        return deep
    }

    /// Whether there is anything its claw can pick up: debris lying in reach, or a heap of rubble.
    func debrisInReach(_ m: Mech) -> Bool { lumpInReach(m) != nil || rubbleInReach(m) != nil }

    /// How many pieces of debris its claw can reach (the HUD's count).
    func lumpsInReach(_ m: Mech) -> Int {
        let fwd = aimFlat(m)
        return collapse.lumps.filter { l in
            let off = float3(l.at.x - m.pos.x, 0, l.at.z - m.pos.z)
            let d = length(off)
            return time - l.born < Mech.lumpLife && d <= Mech.tearReach && Game.clawHeight(l.at.y - m.pos.y) && (d < 2 || dot(off / d, fwd) > -0.3)
        }.count
    }

    /// On the host: a piece of debris left lying at `p` (on the ground under it), one a SEEKER can pick up. Only while
    /// there is a SEEKER in the match. Everyone is told.
    func dropLump(at p: float3, brick: Bool) {
        guard role != .client, mechs.contains(where: { $0.isSeeker && !$0.wrecked }) else { return }
        var q = p
        q.y = world.groundHeight(at: float3(p.x, p.y + 2, p.z), radius: 0.5)
        addLump(at: q, brick: brick)
        onNetEvent?(.grenadeBlast(id: brick ? Game.lumpBrickID : Game.lumpID, pos: q, kind: .frag))
    }

    /// A piece of debris lying at `p`. Here and there.
    func addLump(at p: float3, brick: Bool) {
        collapse.lumps.removeAll { time - $0.born > Mech.lumpLife }
        collapse.lumps.append(SeekerLump(at: p, brick: brick, born: time, turn: Float(Int(p.x * 7 + p.z * 13) % 628) / 100))
        if collapse.lumps.count > Mech.lumpsMost { collapse.lumps.removeFirst(collapse.lumps.count - Mech.lumpsMost) }
    }

    /// On the host: piece `i` picked up. Everyone is told.
    func takeLump(_ i: Int) {
        let at = collapse.lumps[i].at
        collapse.lumps.remove(at: i)
        onNetEvent?(.grenadeBlast(id: Game.lumpTakenID, pos: at, kind: .frag))
    }

    /// A client told a piece was picked up: the one lying there.
    func lumpTaken(at p: float3) {
        guard let i = collapse.lumps.indices.min(by: { length(collapse.lumps[$0].at - p) < length(collapse.lumps[$1].at - p) }),
              length(float2(collapse.lumps[i].at.x - p.x, collapse.lumps[i].at.z - p.z)) < 1 else { return }
        collapse.lumps.remove(at: i)
    }

    /// Let go of at the top of the throw: from the claw, straight at where its pilot aims, fast, gravity dropping it a
    /// little over a long way (a rifle bullet's drop: hold over for a long throw). On the host.
    func throwRock(_ s: Soldier, _ m: Mech) {
        guard m.seeker.rock != 0 else { return }
        let from = m.seekerHold(pose(of: m))
        let to = mechAim(m)
        // Straight at the crosshair's point (no lob): what drops it is gravity alone, a little over a long way.
        let vel = Game.unit(to - from, or: viewForward(yaw: s.yaw, pitch: s.pitch)) * Mech.rockSpeed
        let kind = m.seeker.rock
        m.seeker.rock = 0
        m.seeker.swings = 0
        var r = Projectile(pos: from, vel: vel, shooter: s.id, mech: m.id, power: m.power(.cannon))
        r.kind = kind == 2 ? Projectile.Kind.boulderBrick : .boulder
        r.life = r.kind.life
        projectiles.append(r)
        onNetEvent?(.rocket(kind: r.kind.rawValue, pos: from, vel: vel, target: 255))
        noiseEvents.append((from, s.team, 0))
        onSound?(.mechSwing(from, own: s === player))
    }

    /// What it must be thrown at, at `speed`, to come down at `to`: the lower of the two arcs that do; 45 degrees on, as
    /// far as it goes, if it can't reach.
    static func lob(from a: float3, to b: float3, speed v: Float) -> float3 {
        let d = b - a
        let flat = float2(d.x, d.z)
        let x = length(flat), y = d.y
        let g = Body.gravity
        guard x > 0.5 else { return normalize(d + float3(0, 1e-3, 0)) * v }
        let dir = flat / x
        let v2 = v * v
        let disc = v2 * v2 - g * (g * x * x + 2 * y * v2)
        let angle: Float = disc >= 0 ? atan((v2 - disc.squareRoot()) / (g * x)) : .pi / 4
        return float3(dir.x * cos(angle), sin(angle), dir.y * cos(angle)) * v
    }

    /// A boulder landing (`projectileBlast`): what it does is a heavy blast's, and it shatters. Everyone, here and there.
    func presentRockLanding(at p: float3, brick: Bool) {
        rockBurst(at: p, dir: float3(0, 1, 0), brick: brick, big: true)
        onSound?(.explosion(p))
        if let me = player, me.alive { shake = Swift.max(shake, 0.5 * saturate(1 - length(me.pos - p) / 45)) }
    }

    static func isBrick(_ m: CityMat) -> Bool { m == .brick || m == .sootbrick }

    /// Whether the building at `at`, or whose rubble lies there, is of brick: the same on every Mac.
    func brickAt(_ at: float3) -> Bool {
        guard let s = map.city?.structure else { return false }
        let r = AABB(min: at - 3, max: at + 3)
        var best: (d: Float, brick: Bool)?
        for b in s.buildings(near: r, margin: 3) where !s.buildings[Int(b)].piece && !s.buildings[Int(b)].bridge {
            let bd = s.buildings[Int(b)]
            let d = length(float2(at.x - simd_clamp(at.x, bd.x0, bd.x1), at.z - simd_clamp(at.z, bd.z0, bd.z1)))
            if best == nil || d < best!.d { best = (d, Game.isBrick(bd.wallMat)) }
        }
        return best?.brick ?? false
    }

    /// Lumps lying in `r` come down onto what is under them now: a floor has gone from under them, or a heap has landed.
    func settleLumps(in r: AABB) {
        for i in collapse.lumps.indices {
            let p = collapse.lumps[i].at
            guard p.x > r.min.x, p.x < r.max.x, p.z > r.min.z, p.z < r.max.z else { continue }
            collapse.lumps[i].at.y = world.groundHeight(at: p + float3(0, 1.5, 0), radius: 0.5)
        }
    }

    /// A boulder breaking up: lumps of it flying, dust. Seen here only.
    func rockBurst(at p: float3, dir: float3, brick: Bool, big: Bool) {
        var rng = SplitMix(UInt64(bitPattern: Int64(Int(p.x * 13) ^ Int(p.z * 7) &* 31)) &+ 0x5EE4)
        let mat: CityMat = brick ? .brick : .concrete
        let info = UInt32(mat.rawValue)
        let core = Game.brokenInside(mat, 0)
        let floor = world.groundHeight(at: p, radius: 0.5)
        for _ in 0..<(big ? 22 : 12) {
            let most = 0.12 + 0.75 * rng.float() * rng.float()
            let half = float3(most, most * rng.range(0.5, 0.9), most * rng.range(0.6, 1)) * (big ? 1 : 0.8)
            let out = normalize(float3(rng.range(-1, 1), rng.range(0.2, 1.2), rng.range(-1, 1)) + dir * 0.4)
            let c = p + out * rng.range(0.3, 1.5) + float3(0, 0.4, 0)
            let rot = simd_quatf(angle: rng.range(0, 3), axis: normalize(float3(rng.range(-1, 1), 1, rng.range(-1, 1))))
            var chunk = DebrisChunk(pos: c, half: half, vel: out * rng.range(4, 13), rot: rot,
                                    spin: float3(rng.range(-6, 6), rng.range(-4, 4), rng.range(-6, 6)), origin: c, info: info, core: core,
                                    outer: UInt8(rng.int(64)), floor: Swift.max(floor, c.y - 40), sampledAt: float2(c.x, c.z), hub: float2(p.x, p.z))
            chunk.linger = 5
            breakUp(&chunk)
            collapse.debris.append(chunk)
        }
        if collapse.debris.count > Game.maxDebris { collapse.debris.removeFirst(collapse.debris.count - Game.maxDebris) }
        rockDust(at: p, dir: dir, big: big)
    }

    /// Dust thrown up where it tears, strikes or lands.
    func rockDust(at p: float3, dir: float3, big: Bool = false) {
        let dust = float3(0.62, 0.58, 0.52)
        let floor = world.groundHeight(at: p, radius: 0.5)
        for _ in 0..<(big ? 26 : 14) {
            let a = randf(0.14, 0.26)
            let life = randf(1.6, 3.4)
            let v = normalize(float3(randf(-1, 1), randf(0.1, 0.9), randf(-1, 1)) + dir * 0.5) * randf(2, big ? 9 : 6)
            effects.add(Effects.Particle(pos: p + float3(randf(-1.5, 1.5), randf(-0.5, 1), randf(-1.5, 1.5)), vel: v,
                                         life: life, maxLife: 3.4, size: randf(1.0, big ? 2.6 : 1.8), growth: 1.6,
                                         color: float4(dust.x * a, dust.y * a, dust.z * a, a), gravity: 0.1, drag: 1.4, floor: floor + 0.05))
        }
        for _ in 0..<(big ? 40 : 20) {
            let life = randf(0.6, 1.5)
            let shade = randf(0.45, 0.8)
            effects.add(Effects.Particle(pos: p + float3(randf(-0.8, 0.8), randf(0, 1), randf(-0.8, 0.8)),
                                         vel: float3(randf(-6, 6), randf(2, 9), randf(-6, 6)), life: life, maxLife: life * 0.4,
                                         size: randf(0.04, 0.12), growth: 0, color: float4(shade, shade * 0.95, shade * 0.88, 1),
                                         gravity: 9.8, drag: 0.3, floor: floor + 0.02, solid: true))
        }
    }

    // MARK: the shove

    /// Its hands land: a small building in front of it comes down whole; a big one has what is in front broken in; a
    /// mech in front shoved back and hurt; soldiers thrown. On the host.
    func seekerShove(_ s: Soldier, _ m: Mech) {
        let power = m.power(.sword)
        let fwd = aimFlat(m), right = float3(cos(m.yaw), 0, -sin(m.yaw))
        let k = Mech.size
        // The box its hands reach: in front from its body to its reach, as wide as it is, from the ground up.
        let near = m.pos + fwd * (m.spec.radius * 0.5)
        let corners = [near - right * Mech.shoveWide, near + right * Mech.shoveWide,
                       near + fwd * Mech.shoveReach - right * Mech.shoveWide, near + fwd * Mech.shoveReach + right * Mech.shoveWide]
        var lo = corners.reduce(float3(repeating: .greatestFiniteMagnitude)) { simd_min($0, $1) }
        var hi = corners.reduce(float3(repeating: -.greatestFiniteMagnitude)) { simd_max($0, $1) }
        lo.y = m.pos.y - 1
        hi.y = m.pos.y + 5.5 * k
        func inside(_ q: float3) -> Bool {
            let d = q - near
            let f = dot(d, fwd), r = dot(d, right)
            return f >= -2 && f <= Mech.shoveReach && abs(r) <= Mech.shoveWide && q.y >= lo.y && q.y <= hi.y
        }
        var struck = false, wallStruck = false
        if let st = map.city?.structure, !buildingsStand {
            let down = world.damage.current.down
            for b in st.buildings(near: AABB(min: lo, max: hi)) {
                let bd = st.buildings[Int(b)]
                guard !bd.bridge else { continue }
                var touched: [UInt32] = []
                for id in bd.parts where id != bd.foundation && !down.contains(id) && !collapse.doomed.contains(id) {
                    let r = st.bounds(id)
                    guard r.min.x <= r.max.x else { continue }
                    let q = simd_clamp((lo + hi) * 0.5, r.min, r.max)
                    let c = simd_clamp(q, lo, hi)
                    if inside(simd_clamp(c, r.min, r.max)) || (r.min.x <= hi.x && r.max.x >= lo.x && r.min.z <= hi.z && r.max.z >= lo.z
                        && r.min.y <= hi.y && r.max.y >= lo.y && inside((r.min + r.max) * 0.5)) {
                        touched.append(id)
                    }
                }
                guard !touched.isEmpty else { continue }
                struck = true
                wallStruck = true
                let size = bd.bounds.max - bd.bounds.min
                if bd.piece || (size.y <= Mech.shoveWholeHeight && Swift.max(size.x, size.z) <= Mech.shoveWholeAcross) {
                    // Small enough: its ground floor goes, and all it held with it.
                    let base = bd.bounds.min.y
                    let floor = bd.parts.filter { id in
                        guard id != bd.foundation, !down.contains(id), !collapse.doomed.contains(id) else { return false }
                        let r = st.bounds(id)
                        return r.min.x <= r.max.x && r.min.y < base + 4.5
                    }
                    if !floor.isEmpty { bringDown(b, floor, by: s.id) }
                } else {
                    // Too big: what its hands are on is broken in.
                    for id in touched.prefix(40) {
                        let r = st.bounds(id)
                        hurtStructure(at: simd_clamp((lo + hi) * 0.5, r.min, r.max), damage: Mech.shoveVsStructure * power, reach: 2.5, by: s)
                    }
                }
            }
        }
        // Mechs in front shoved back.
        for o in mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad && inMelee(m, o.pos, wide: o.spec.radius, reach: Mech.shoveReach + 2, arc: 0.7) {
            damageMech(o, Mech.shoveVsMech * power, by: s, at: o.pos + float3(0, o.spec.hipHeight, 0), from: m.pos + float3(0, m.spec.hipHeight, 0), parry: true)
            let away = Game.unit(float3(o.pos.x - m.pos.x, 0, o.pos.z - m.pos.z) + fwd * 0.5, or: fwd)
            o.vel += away * 16
            // And shoved back where it stands, empty or not, if there is room.
            for d: Float in [5, 3, 1.5] {
                var q = o.pos + away * d
                q.y = mechGround(q + float3(0, 3, 0))
                if abs(q.y - o.pos.y) < 2.5 && !mechBlocked(q, o.spec) { o.pos = q; break }
            }
            o.noteHit(2500)
            struck = true
        }
        knockBack(m, reach: Mech.shoveReach + 1, arc: 0.8, push: 14)
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, s) && inMelee(m, v.pos, wide: 0.8, reach: Mech.shoveReach + 1, arc: 0.8) {
            var dmg = Mech.shoveVsSoldier * power
            hurtByMech(v, &dmg, by: s, weapon: Mech.shoveName, headshot: false)
        }
        let at = near + fwd * (Mech.shoveReach * 0.6) + float3(0, 2.5 * k, 0)
        blastCars(at: m.pos + fwd * (Mech.shoveReach * 0.7), reach: 6, by: s)
        if wallStruck {
            let side = float3(cos(m.yaw), 0, -sin(m.yaw))
            for x: Float in [-3, 3] { dropLump(at: m.pos + fwd * (Mech.shoveReach * 0.6) + side * x, brick: brickAt(at + side * x)) }
        }
        if struck {
            rockDust(at: at, dir: fwd, big: true)
            onNetEvent?(.grenadeBlast(id: Game.rockDustID, pos: at, kind: .frag))
            onSound?(.mechStrike(at, punch: true, own: false))
        }
    }

    // MARK: the trail

    /// Each step, on every Mac: a patch of its trail laid wherever it has walked far enough since the last, and the old
    /// ones gone. On the host, enemies on foot standing in it poisoned.
    func seekerTrail(_ m: Mech, dt: Float) {
        guard m.landed, !m.wrecked else { return }
        var st = m.seeker
        st.trail.removeAll { time - $0.born > Mech.trailLife }
        let here = float3(m.pos.x, mechGround(m.pos + float3(0, 2, 0)), m.pos.z)
        if st.lastPatch.map({ length(float2($0.x - here.x, $0.z - here.z)) >= Mech.trailEvery }) ?? true {
            st.trailSeed = st.trailSeed &* 1_664_525 &+ 1_013_904_223
            let turn = Float(st.trailSeed >> 8 & 0xFFFF) / 65536 * 2 * .pi
            let size = 0.8 + Float(st.trailSeed >> 24) / 255 * 0.5
            st.trail.append(SeekerPatch(at: here, born: time, turn: turn, size: size))
            if st.trail.count > Mech.trailMost { st.trail.removeFirst(st.trail.count - Mech.trailMost) }
            st.lastPatch = here
        }
        m.seeker = st
        guard role != .client else { return }
        m.seeker.trailTick -= dt
        guard m.seeker.trailTick <= 0 else { return }
        m.seeker.trailTick += 0.5
        guard let by = m.pilot.flatMap(soldier) ?? soldier(m.owner) else { return }
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, by) && inTrail(m, v.pos) {
            var dmg = Mech.trailHurt * 0.5
            hurtByMech(v, &dmg, by: by, weapon: Mech.trailName, headshot: false, field: true)
            effects.addHitSmoke(at: v.pos + float3(0, 0.4, 0), dir: float3(0, 1, 0), headshot: false)
        }
    }

    /// Whether a point on the ground is in its trail.
    func inTrail(_ m: Mech, _ q: float3) -> Bool {
        m.seeker.trail.contains { p in
            abs(q.y - p.at.y) < 2.2 && length(float2(q.x - p.at.x, q.z - p.at.z)) < Mech.trailRadius * p.size
        }
    }

    // MARK: the grasp

    /// Its vines burst up under every enemy round it and hold them. On the host.
    func seekerGrasp(_ s: Soldier, _ m: Mech) {
        let reach = m.graspReach
        var held: [Int] = [], heldMechs: [Int] = []
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, s) && held.count < Mech.graspMost {
            guard length(float2(v.pos.x - m.pos.x, v.pos.z - m.pos.z)) < reach, abs(v.pos.y - m.pos.y) < 30 else { continue }
            held.append(v.id)
            v.vinedBy = m.id
            v.vineFree = 0
            v.vel = float3(0, Swift.min(v.vel.y, 0), 0)
        }
        for o in mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad && heldMechs.count < 4 {
            guard length(float2(o.pos.x - m.pos.x, o.pos.z - m.pos.z)) < reach + o.spec.radius else { continue }
            heldMechs.append(o.id)
            o.vinedBy = m.id
            o.aloft = false
            o.thrust = false
        }
        m.seeker.held = held
        m.seeker.heldMechs = heldMechs
        m.seeker.graspT = m.graspLasts
        m.seeker.graspTick = 1
        m.seeker.graspUp = 1e-3
        effects.addLight(m.pos + float3(0, m.spec.hipHeight, 0), color: float3(14, 2, 2), radius: 30, life: 0.6)
        onSound?(.buildingGroan(m.pos))
    }

    /// Its grasp lets go of everyone. On the host (a client lets go as the host's word says).
    func endGrasp(_ m: Mech) {
        for id in m.seeker.held { if let v = soldier(id), v.vinedBy == m.id { v.vinedBy = nil; v.vineFree = 0 } }
        for id in m.seeker.heldMechs { if let o = mech(id), o.vinedBy == m.id { o.vinedBy = nil } }
        m.seeker.held = []
        m.seeker.heldMechs = []
        m.seeker.graspT = 0
        m.seeker.graspCool = m.graspRest
    }

    /// Someone held: they can't walk, jump or crouch, and each press of Jump tears them a little freer. On the host, and
    /// on a client for itself.
    func vineHold(_ s: Soldier, _ cmd: inout UserCmd, dt: Float) {
        guard let id = s.vinedBy else { return }
        guard let m = mech(id), m.seeker.graspT > 0, s.alive, s.mechID == nil else {
            if role != .client { s.vinedBy = nil }
            return
        }
        if cmd.jump && !s.vineJumpHeld { s.vineFree += Mech.graspTear }
        // A bot tears at them steadily, as someone pressing Jump a couple of times a second.
        if role != .client && !isHuman(s) { s.vineFree += Mech.botTear * Mech.graspTear * dt }
        s.vineJumpHeld = cmd.jump
        cmd.forward = 0
        cmd.strafe = 0
        cmd.jump = false
        cmd.sprint = false
        cmd.crouch = false
        s.vel.x = 0
        s.vel.z = 0
        if s.vineFree >= 1 && role != .client {
            s.vinedBy = nil
            s.vineFree = 0
            m.seeker.held.removeAll { $0 == s.id }
        }
    }

    // MARK: its own step (host)

    /// A SEEKER's own step, whoever pilots it or none: its moves, its waits, its grasp, its vines growing back. On the host.
    func seekerIdle(_ m: Mech, _ dt: Float) {
        m.seeker.punchCool = Swift.max(0, m.seeker.punchCool - dt)
        m.seeker.shoveCool = Swift.max(0, m.seeker.shoveCool - dt)
        if m.seeker.graspUp > 0 { m.seeker.graspUp = m.seeker.graspUp + dt < 1.5 ? m.seeker.graspUp + dt : 0 }
        if m.pilot == nil {
            m.seeker.fireHeld = false
            seekerMoves(nil, m, dt: dt)
        }
        if m.seeker.graspT > 0 {
            m.seeker.graspT -= dt
            // Those it holds poisoned, a second at a time; a mech it holds kept down.
            m.seeker.graspTick -= dt
            let by = m.pilot.flatMap(soldier) ?? soldier(m.owner)
            if m.seeker.graspTick <= 0 {
                m.seeker.graspTick += 1
                for id in m.seeker.held {
                    guard let v = soldier(id), v.alive, v.vinedBy == m.id, let by else { continue }
                    var dmg = Mech.graspHurt
                    hurtByMech(v, &dmg, by: by, weapon: Mech.trailName, headshot: false, field: true)
                }
            }
            m.seeker.held.removeAll { id in soldier(id).map { !$0.alive || $0.vinedBy != m.id || $0.mechID != nil } ?? true }
            m.seeker.heldMechs.removeAll { id in mech(id).map { $0.wrecked || $0.vinedBy != m.id } ?? true }
            if m.seeker.graspT <= 0 || m.wrecked { endGrasp(m) }
        } else {
            m.seeker.graspCool = Swift.max(0, m.seeker.graspCool - dt)
        }
        // Its vines grow back over what is hurt.
        if m.sinceHit >= Mech.regrowAfter && m.health > 0 && m.health < m.maxHealth {
            m.health = Swift.min(m.maxHealth, m.health + Mech.regrowRate * dt)
        }
        seekerTrail(m, dt: dt)
    }
}

extension Game {
    // MARK: online

    /// What the others are told of a SEEKER. On the host.
    func seekerNet(_ m: Mech) -> SeekerNet {
        var n = SeekerNet()
        let s = m.seeker
        n.rock = s.rock | (s.tearWall ? 4 : 0)
        func t(_ x: Float) -> UInt8 { UInt8(clamping: Int((x * 200).rounded(.up))) }
        n.punchT = t(s.punchT); n.tearT = t(s.tearT); n.throwT = t(s.throwT); n.swingT = t(s.swingT); n.shoveT = t(s.shoveT)
        n.shoveCool = UInt8(clamping: Int((s.shoveCool * 10).rounded(.up)))
        n.graspT = UInt8(clamping: Int((s.graspT * 10).rounded(.up)))
        n.graspCool = UInt8(clamping: Int((s.graspCool * 4).rounded(.up)))
        n.tearAt = s.tearAt
        n.held = s.held.prefix(Mech.graspMost).map { UInt8(clamping: $0) }
        n.heldMechs = s.heldMechs.prefix(4).map { UInt8(truncatingIfNeeded: $0) }
        return n
    }

    /// On a client: a SEEKER as the host has it, its moves eased onto the host's where they've drifted; who its vines
    /// hold, held here too (the player's own Mac holds them still, as the host does).
    func takeSeekerNet(_ m: Mech, _ n: SeekerNet) {
        var s = m.seeker
        func take(_ v: inout Float, _ host: UInt8) {
            let h = Float(host) / 200
            if host == 0 || v == 0 || abs(v - h) > 0.1 { v = h }
        }
        take(&s.punchT, n.punchT); take(&s.tearT, n.tearT); take(&s.throwT, n.throwT); take(&s.swingT, n.swingT); take(&s.shoveT, n.shoveT)
        s.rock = n.rock & 3
        s.tearWall = n.rock & 4 != 0
        s.tearAt = n.tearAt
        s.shoveCool = Float(n.shoveCool) / 10
        let grasp = Float(n.graspT) / 10
        if grasp > 0 && s.graspT <= 0 {
            s.graspUp = 1e-3
            effects.addLight(m.pos + float3(0, m.spec.hipHeight, 0), color: float3(14, 2, 2), radius: 30, life: 0.6)
            onSound?(.buildingGroan(m.pos))
        }
        if grasp == 0 || abs(grasp - s.graspT) > 0.3 { s.graspT = grasp }
        s.graspCool = Float(n.graspCool) / 4
        let held = n.held.map(Int.init)
        for v in soldiers {
            if held.contains(v.id) {
                if v.vinedBy != m.id { v.vinedBy = m.id; v.vineFree = 0 }
            } else if v.vinedBy == m.id {
                v.vinedBy = nil
            }
        }
        let heldMechs = n.heldMechs.map(Int.init)
        for o in mechs {
            if heldMechs.contains(o.id & 255) { o.vinedBy = m.id } else if o.vinedBy == m.id { o.vinedBy = nil }
        }
        s.held = held
        s.heldMechs = mechs.filter { heldMechs.contains($0.id & 255) }.map(\.id)
        m.seeker = s
    }

    /// On a client, each frame: a SEEKER's moves play on until the host's word, its grasp counts down, its trail is laid.
    func seekerClientStep(_ m: Mech, dt: Float) {
        func run(_ v: inout Float, _ end: Float) { if v > 0 { v = v + dt < end ? v + dt : 0 } }
        run(&m.seeker.punchT, Mech.punchTime)
        run(&m.seeker.tearT, Mech.tearTime)
        run(&m.seeker.throwT, Mech.rockThrowTime)
        run(&m.seeker.swingT, Mech.rockSwingTime)
        run(&m.seeker.shoveT, Mech.shoveTime)
        run(&m.seeker.graspUp, 1.5)
        m.seeker.graspT = Swift.max(0, m.seeker.graspT - dt)
        m.seeker.shoveCool = Swift.max(0, m.seeker.shoveCool - dt)
        if m.seeker.graspT <= 0 { m.seeker.graspCool = Swift.max(0, m.seeker.graspCool - dt) }
        seekerTrail(m, dt: dt)
    }
}

/// A SEEKER's own over the network (`MechNet.seeker`): what its claw holds (bits 1-2; 4 reaching for a wall); how far
/// through its punch, tear, throw, swing and shove (200ths of a second); the shove's wait (tenths) and the grasp's time
/// (tenths) and wait (quarters); where its claw reaches; who its vines hold.
/// A piece of debris lying where it fell, big enough for a SEEKER to pick up and throw (`Game.dropLump`).
struct SeekerLump {
    var at: float3
    var brick: Bool
    var born: Float
    var turn: Float
}

struct SeekerNet: Equatable {
    var rock: UInt8 = 0
    var punchT: UInt8 = 0
    var tearT: UInt8 = 0
    var throwT: UInt8 = 0
    var swingT: UInt8 = 0
    var shoveT: UInt8 = 0
    var shoveCool: UInt8 = 0
    var graspT: UInt8 = 0
    var graspCool: UInt8 = 0
    var tearAt = float3.zero
    var held: [UInt8] = []
    var heldMechs: [UInt8] = []

    func encode(_ w: inout ByteWriter) {
        w.u8(rock); w.u8(punchT); w.u8(tearT); w.u8(throwT); w.u8(swingT); w.u8(shoveT)
        w.u8(shoveCool); w.u8(graspT); w.u8(graspCool)
        w.vec(tearAt)
        w.u8(UInt8(clamping: held.count))
        for h in held { w.u8(h) }
        w.u8(UInt8(clamping: heldMechs.count))
        for h in heldMechs { w.u8(h) }
    }

    init() {}

    init(_ r: inout ByteReader) {
        rock = r.u8(); punchT = r.u8(); tearT = r.u8(); throwT = r.u8(); swingT = r.u8(); shoveT = r.u8()
        shoveCool = r.u8(); graspT = r.u8(); graspCool = r.u8()
        tearAt = r.vec()
        let n = Int(r.u8())
        held = (0..<n).map { _ in r.u8() }
        let k = Int(r.u8())
        heldMechs = (0..<k).map { _ in r.u8() }
    }
}

extension Mech.Spec {
    /// THE SEEKER: about GABRIEL's height, the slowest walker there is, bought whole with its fist and its claw; its
    /// grasp bought after.
    static let seeker = Mech.Spec(
        kind: .seeker, name: "SEEKER", price: 20000, maxHealth: 20000, baseHealth: 20000,
        radius: 1.6 * Mech.size, height: 6.7 * Mech.size, walkSpeed: 6.5, runSpeed: 10, dashSpeed: 0, dashTime: 0, dashCharges: 0,
        dashRecharge: 1, accel: 11, reach: 1.6 * Mech.size + 3, embarkTime: Mech.embarkTime,
        hipHeight: 3.36 * Mech.size, hipHalf: 0.7 * Mech.size, thigh: 1.55 * Mech.size, shin: 1.6 * Mech.size, ankle: 0.33 * Mech.size,
        waist: 0.5 * Mech.size, shoulder: float3(1.6, 1.7, 0.15) * Mech.size, cockpit: Mech.seekerSeatEye * Mech.size,
        thighR: 0.52 * Mech.size, shinR: 0.46 * Mech.size, footR: 0.58 * Mech.size,
        strideBase: 0.68, strideGain: 0.04, bob: 0.16, lean: 0.06, liftBase: 0.26, liftGain: 0.02, footOut: 0.08,
        sway: 0.11, roll: 0.055, twist: 0.05, toeOut: 0.06, toeDip: 0, stompRadius: 2.6,
        viewUp: 2.9 * Mech.size, viewSide: 1.7 * Mech.size, viewBack: 10.5 * Mech.size, parts: "seeker_parts.json",
        shop: [(.grasp, Mech.seekerGraspPrice, "SEEKER GRASP",
                "Vines burst up under every enemy within 33 m and hold them 8 s: no walking, poison; mechs slowed to a crawl.")])
}
