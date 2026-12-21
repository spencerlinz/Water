import Foundation
import simd

// GABRIEL, the cleric: the fourth mech, and the only one built to keep others alive (`Tools/build_mech_cleric.py`). A
// knight about twenty metres tall, a third taller than the first mech, in white plate like old stone, cracked fine,
// trimmed in gold and lit in blue lines; gold crosses on its pauldrons, knees and chest, a winged crest on its helm,
// a white tabard down its front and a torn cape down its back. It carries a spear taller than itself and a tower shield
// from its feet to its head.
//
// It is the slowest walker of them all and the toughest: $20,000 at a station, all 20,000 of its armour fitted, its spear
// and shield with it. What it does:
//  - Fire throws the spear (after a wind-up): it flies straight through every building in its way, a hole twice the
//    width of SYLVARA's in each wall and floor and the part of the building hurt, until it meets the ground and sticks.
//    Fire again calls it back: it flies to the hand through everything again. Every mech of another squad it goes
//    through on the way out, and again on the way back, is hurt (not much), and so is everyone on foot it passes. It
//    comes back on its own after `spearAutoBack` seconds, and can't be thrown again for `spearCooldown` after it's back.
//  - The swap or melee key jabs with it, quickly: a long reach straight ahead. Each mark of the spear adds a move to
//    follow it with, the key pressed again before the last is done: at Mk II a sweep right across its front, at Mk III
//    an overhead chop into the ground after that, harder than either.
//  - The sights key, held, raises the shield in front of it, braced behind it: it is as wide as the mech and from its
//    feet to its head, and takes 90% of whatever strikes it or comes at it from in front of it. Held up, it can only walk.
//    Down at its side it still takes 90% of what strikes it.
//  - Bought after ($15,000), its bubble (the grenade key): the shield breaks into its twelve pieces, which fly out round
//    it and hold up a dome of light `bubbleRadius` round it for `bubbleTime` seconds, going with it. Its squad come and go
//    in it freely. Each second it does 200 to every enemy in it (on foot or a mech) and heals itself, every squadmate's
//    mech in it by 200 and everyone of the squad on foot (an anti-mech suit's battery by 2% too), a glow going over each
//    as it does. Nothing enemies outside it fire at those in it gets through: the bubble takes it, `bubbleHealth` of it
//    (10,000, the user's), and breaks when it has taken that, letting through what it couldn't hold. Then (or at the end
//    of its time) the pieces fly back into the shield, and the bubble needs `bubbleCooldown` seconds before it can go up
//    again.
//
// The host runs it; the others are told its shield, spear, jab, throw and bubble (`MechNet.cleric`) and draw them.

extension Mech {
    static let bubblePrice = 15000
    /// The most armour any mech has (the cleric's): what the buy center's armour bars are drawn against.
    static var mostArmor: Float { Kind.allCases.map(\.spec.maxHealth).max() ?? 20000 }
    // Its arms (the parts' size): the upper arm and the forearm to the middle of the fist.
    static let clericUpperArm: Float = 1.35
    static let clericForearm: Float = 1.3
    /// The right hand at rest, by its side with the forearm forward (from its waist, the parts' size).
    static let clericRestHand = float3(1.5, 0.45, -1.15)
    /// The shield at rest: the left elbow this way from the shoulder (in the torso's frame), the forearm turned in from
    /// straight ahead this far (radians), the shield along it at its front left, its face turned out.
    static let clericRestElbow = float3(-0.15, -1.3, -0.3)
    static let clericRestTurn: Float = 0.25
    /// And the forearm down from level this far (radians): the shield carried low, tipped forward along its arm, its
    /// crest under the pilot's line of sight out of the visor and its point trailing behind the left leg.
    static let clericRestDrop: Float = 0.75
    /// The shield raised: its handle this far right of the middle of it, as it aims.
    static let clericRaisedAcross: Float = 0.05
    /// Behind its shield it crouches this much (of the parts' size) and turns its left shoulder forward this far.
    static let clericBrace: Float = 0.5
    static let guardTurn: Float = 0.3
    /// And leans forward into it this far (radians).
    static let guardLean: Float = 0.1
    /// Seconds to raise the shield or lower it.
    static let guardTime: Float = 0.35
    /// The hinges of its tabard (on its hips) and its cape (on its back), and how long each hangs.
    static let clericTabard = float3(0, 0.3, -0.42)
    static let clericCape = float3(0, 1.95, 0.5)
    static let tabardLength: Float = 2.4
    static let capeLength: Float = 4.4
    /// The shield, from its handle (the parts' size, `Tools/build_mech_cleric.py`), its face toward -z: the full width
    /// from its crest down to where it narrows, and its point below that (a little wider than it is, guarding the feet).
    /// Its handle is `shieldHandle` above its point, held `shieldClear` off the ground. And what it takes of a blow.
    static let shieldBoxes: [(lo: float3, hi: float3)] = [(float3(-1.8, -2.6, -0.72), float3(1.8, 1.8, -0.3)),
                                                          (float3(-1.15, -4.4, -0.72), float3(1.15, -2.6, -0.3))]
    static let shieldHandle: Float = 4.4
    static let shieldClear: Float = 0.15
    static let shieldBlock: Float = 0.9

    // The spear (the parts' size from its grip): how far the tip and the butt are.
    static let spearTip: Float = 4.45
    static let spearButt: Float = 3.05
    /// Its gem, under the blade (lit as it flies, and where it stands stuck).
    static let spearGem: Float = 3.03
    // Thrown: how fast it flies out and back, how far it goes before it stops in the air, and how long it stays out
    // before it comes back by itself; how long before it can be thrown again once it's back.
    static let spearSpeed: Float = 120
    static let spearBackSpeed: Float = 150
    static let spearRange: Float = 260
    static let spearAutoBack: Float = 15
    static let spearCooldown: Float = 8
    /// What it does to a mech it goes through, and to someone on foot, each way; how near its line a body is struck.
    static let spearVsMech: Float = 800
    static let spearVsSoldier: Float = 90
    static let spearReach: Float = 1.6
    /// The throw: wound up over the shoulder, let go at `throwRelease`, the arm following through until `throwTime`;
    /// the arm taking it back as it's caught, over `catchTime`.
    static let throwTime: Float = 0.9
    static let throwRelease: Float = 0.56
    static let catchTime: Float = 0.35
    // The jab: its time, when it strikes, the rest after; its reach and how wide; what it does.
    static let jabTime: Float = 0.5
    static let jabStrike: Float = 0.24
    static let jabRest: Float = 0.25
    static let jabReach: Float = 23
    static let jabArc: Float = 0.3
    static let jabVsMech: Float = 500
    static let jabVsSoldier: Float = 120
    /// A move of the spear's up close: how long it takes, when in it it strikes, and when the next may follow it; its
    /// reach and how wide; and how hard it hits, against the jab.
    struct SpearMove {
        var time: Float, strike: Float, chain: Float
        var reach: Float, arc: Float
        var power: Float
    }
    /// The jab; the sweep that follows it (Mk II); and the chop that follows that (Mk III).
    static let spearMoves = [
        SpearMove(time: jabTime, strike: jabStrike, chain: 0.36, reach: jabReach, arc: jabArc, power: 1),
        SpearMove(time: 0.56, strike: 0.2, chain: 0.36, reach: 20, arc: 1.25, power: 1.2),
        SpearMove(time: 0.72, strike: 0.3, chain: 0.72, reach: 19, arc: 0.6, power: 1.8),
    ]
    /// How many of them in a row its spear's mark lets it make, and the one it is on (or would start with).
    var comboMoves: Int { Swift.min(Swift.max(mark(.cannon), 1), Mech.spearMoves.count) }
    var spearMove: SpearMove { Mech.spearMoves[Swift.min(Swift.max(jabStep, 0), Mech.spearMoves.count - 1)] }
    static let spearName = "GABRIEL spear"

    // The bubble: how far it reaches (66 m across, the user's 1.5x of the first 22), how long it lasts, the wait after; each
    // second, what it does to enemies in it and heals squadmates (and of a suit's battery); how much of what's fired into
    // it it takes before it breaks (the user's 10,000, doubled at their word on 2026-12-21); how long its pieces take to fly
    // out into it (and back into the shield).
    static let bubbleRadius: Float = 33
    static let bubbleTime: Float = 20
    static let bubbleCooldown: Float = 60
    static let bubbleHurt: Float = 200
    static let bubbleHeal: Float = 200
    static let bubbleBattery: Float = 0.02
    static let bubbleHealth: Float = 20000
    /// How much of the heavy things it stops it feels: rockets (a mech's, a launcher's, a suit's, a local's), the ANVIL's
    /// plasma, THE SEEKER's thrown boulders and launched grenades all go off on its face and take only half their weight
    /// off it (the user: hard against them). Bullets, cannon shells and the rest take all of theirs.
    static let bubbleHard: Float = 0.5
    static let bubbleForm: Float = 0.9
    /// How long the ring of light where something struck it takes to spread and fade, as a hex wall's does, and how fast
    /// it spreads (m/s).
    static let bubblePingTime: Float = 1.2
    static let bubblePingSpeed: Float = 11
    static let bubbleName = "GABRIEL bubble"
    static let shards = 12

    /// The shield raised, eased: 0 at its side, 1 in front.
    var guardEase: Float {
        let g = saturate(guardK)
        return g * g * (3 - 2 * g)
    }

    /// Whether the shield is whole: not broken into the bubble, nor its pieces still flying back.
    var shieldWhole: Bool { bubbleT <= 0 && bubbleCool <= bubbleRest - Mech.bubbleForm }

    /// How far out its bubble's pieces are, 0 in the shield to 1 out round the bubble, flying out as it goes up and back
    /// as it ends.
    var bubbleOut: Float {
        if bubbleT > 0 {
            let x = saturate((bubbleLasts - bubbleT) / Mech.bubbleForm)
            return x * x * (3 - 2 * x)
        }
        let back = bubbleRest - bubbleCool
        guard bubbleCool > 0, back < Mech.bubbleForm else { return 0 }
        let x = 1 - saturate(back / Mech.bubbleForm)
        return x * x * (3 - 2 * x)
    }

    /// How far it leans into a jab (0–1), for its hips (`pose`).
    var clericLunge: Float {
        guard jabT > 0 else { return 0 }
        let t = jabT / spearMove.time
        let ease = { (x: Float) -> Float in let c = saturate(x); return c * c * (3 - 2 * c) }
        return [0.6, 0.45, 0.95][jabStep] * ease((t - 0.15) / 0.3) * (1 - ease((t - 0.6) / 0.4))
    }

    /// The way it aims, as a direction.
    var aimDir: float3 { float3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)) }

    /// Its upper body as posed: the torso braced behind the shield and turned into a jab or a throw; the spear hand where
    /// its spear is held, thrown from or jabbed with, the shield hand on the shield's grip, both reached by their elbows;
    /// the spear in the hand; the shield at its side or raised; the tabard and cape hanging clear of its legs.
    func clericUpperBody(_ p: inout Pose, lean: Float, bend: Float, settle: Float, twist walkTwist: Float, upright: Float) {
        let sp = spec, k = Mech.size
        let g = guardEase
        func ease(_ x: Float) -> Float { let c = saturate(x); return c * c * (3 - 2 * c) }
        // The throw: wound back (`wind`), then whipped forward (`whip`), then the arm back to its side (`done`).
        let tt = throwT
        let wind = tt > 0 ? ease(tt / 0.42) : 0
        let whip = tt > 0 ? ease((tt - 0.44) / 0.16) : 0
        let done = tt > 0 ? ease((tt - 0.62) / (Mech.throwTime - 0.62)) : 0
        // The jab: drawn back a little, thrust out, held, and back.
        let jt = jabT / spearMove.time
        let jabbing = jabT > 0 && jabStep == 0, sweeping = jabT > 0 && jabStep == 1, chopping = jabT > 0 && jabStep == 2
        let draw = jabbing ? ease(jt / 0.2) * (1 - ease((jt - 0.2) / 0.22)) : 0
        let thrust = jabbing ? ease((jt - 0.2) / 0.25) * (1 - ease((jt - 0.62) / 0.38)) : 0
        // The sweep: out to its right, across its front to its left, and home. The chop: up over its head, down into
        // the ground in front, and home.
        let cock = sweeping || chopping ? ease(jt / (sweeping ? 0.2 : 0.3)) : 0
        let cut: Float = sweeping ? ease((jt - 0.2) / 0.32) : chopping ? pow(saturate((jt - 0.3) / 0.12), 2) : 0
        let home = sweeping || chopping ? 1 - ease((jt - 0.7) / 0.3) : 0
        let swing = sweeping ? (-0.5 * cock + 1.15 * cut) * home : 0
        let bow = chopping ? (-0.2 * cock + 0.62 * cut) * home : 0
        let turn = swing + -Mech.guardTurn * g + (0.35 * wind - 0.55 * whip) * (1 - done) - 0.2 * thrust
        p.torso = p.pelvis * float4x4(translation: float3(0, sp.waist, 0)) * float4x4(rotationZ: -upright)
            * float4x4(rotationY: yaw - legYaw + walkTwist + turn)
            * float4x4(rotationX: -lean - bend - Mech.guardLean * g - 0.12 * thrust - bow + 0.08 * wind * (1 - whip))
        let up = float3(0, 1, 0)
        let aim = aimDir
        let flatFwd = float3(-sin(yaw), 0, -cos(yaw)), flatRight = float3(cos(yaw), 0, -sin(yaw))
        let torsoRight = normalize(p.torso.transformDir(float3(1, 0, 0)))
        let torsoBack = normalize(p.torso.transformDir(float3(0, 0, 1)))
        let shoulderR = p.torso.transformPoint(sp.shoulder), shoulderL = p.torso.transformPoint(sp.shoulder * float3(-1, 1, 1))
        let upper = Mech.clericUpperArm * k, fore = Mech.clericForearm * k

        // The spear hand, and the way the spear's tip points.
        // Behind the shield, the spear hand comes in a little, behind its edge.
        let rest = p.torso.transformPoint((Mech.clericRestHand - float3(0.15 * g, 0, 0)) * k)
        var hand = rest
        // Upright, leaning a little out to its right (clear of the pilot's view out of the visor).
        var tipDir = normalize(up + flatFwd * 0.02 + torsoRight * 0.1)
        if tt > 0 {
            let back = shoulderR + up * (0.95 * k) - aim * (1.1 * k) + torsoRight * (0.15 * k)
            let out = shoulderR + aim * (2.3 * k) - up * (0.5 * k)
            hand = rest + (back - rest) * wind
            hand += (out - hand) * whip
            hand += (rest - hand) * done
            // Levelled along the aim to be thrown; after, the empty hand.
            tipDir = normalize(tipDir + (aim - tipDir) * Swift.min(1, wind * 1.5))
        } else if sweeping {
            // Round it goes, levelled, from out on the right across to the left, as far out as the arm reaches.
            let ang: Float = 1.35 - 2.2 * cut
            let way = flatFwd * cos(ang) + flatRight * sin(ang)
            let middle = shoulderR + (p.torso.transformPoint(float3(0, sp.shoulder.y, sp.shoulder.z)) - shoulderR) * (0.75 * cut)
            let held = cock * home
            hand = rest + (middle + way * (1.9 * k) - up * (0.45 * k) - rest) * held
            let tip = normalize(way - up * 0.12)
            tipDir = normalize(tipDir + (tip - tipDir) * held)
        } else if chopping {
            let high = shoulderR + up * (1.5 * k) - flatFwd * (0.5 * k)
            let low = shoulderR + flatFwd * (1.9 * k) - up * (1.25 * k)
            let held = cock * home
            hand = rest + (high + (low - high) * cut - rest) * held
            let over = normalize(up * 0.75 - flatFwd * 0.65), down = normalize(flatFwd - up * 0.42)
            // (Over the top, not through itself.)
            let a0 = atan2(over.y, dot(over, flatFwd)), a1 = atan2(down.y, dot(down, flatFwd))
            let at = a0 + (a1 - a0) * cut
            let tip = flatFwd * cos(at) + up * sin(at)
            tipDir = normalize(tipDir + (tip - tipDir) * held)
        } else if jabbing {
            let back = shoulderR - aim * (0.3 * k) - up * (1.0 * k) + torsoRight * (0.1 * k)
            let out = shoulderR + aim * (2.4 * k) - up * (0.35 * k)
            let level = ease(jt / 0.18) * (1 - ease((jt - 0.7) / 0.3))
            hand = rest + (back - rest) * draw * level
            hand += (out - hand) * thrust
            tipDir = normalize(tipDir + (aim - tipDir) * level)
        }
        // Just caught: the arm gives with it and comes back.
        if catchT < Mech.catchTime {
            let c = catchT / Mech.catchTime
            hand += (-aim * 0.35 * k - up * 0.25 * k) * sin(c * .pi) * (1 - c)
        }
        // The haft goes through the fist along the fist's own z, so the forearm stands square to it.
        let (armR, foreR) = Mech.clericSquareArm(shoulder: shoulderR, hand: hand, handle: -tipDir, upper: upper, fore: fore,
                                                 pole: normalize(torsoBack * 0.7 + torsoRight * 0.6 - up * 0.3))
        p.armR = armR
        p.fore[0] = foreR
        p.spear = foreR * float4x4(translation: float3(0, -fore, 0))

        // The shield, fixed on the left forearm (its handle in the fist, its width along the forearm, its face the way the
        // back of the hand looks): at rest, the upper arm hanging and the forearm turned in at its front left; raised, in
        // front of it as it aims, its point just off the ground, as far out as the arm puts it.
        let elbowRest = shoulderL + normalize(p.torso.transformDir(Mech.clericRestElbow)) * upper
        let drop = Mech.clericRestDrop
        let across = p.torso.transformDir(float3(sin(Mech.clericRestTurn) * cos(drop), -sin(drop), -cos(Mech.clericRestTurn) * cos(drop)))
        let torsoUp = normalize(p.torso.transformDir(float3(0, 1, 0)))
        let along = normalize(across)
        let restRot = Mech.frame(at: .zero, back: cross(along, torsoUp), up: torsoUp - along * dot(torsoUp, along))
        var restShield = restRot
        restShield.columns.3 = float4(elbowRest + normalize(across) * fore, 1)
        let base = shownPos
        let handleUp = (Mech.shieldHandle + Mech.shieldClear) * k
        let rel = shoulderL - base
        let ex = Mech.clericRaisedAcross * k - fore - dot(rel, flatRight), ey = handleUp - rel.y
        let ahead = dot(rel, flatFwd) + sqrt(Swift.max(0, upper * upper - ex * ex - ey * ey))
        let raised = float4x4(translation: base + flatRight * (Mech.clericRaisedAcross * k) + up * handleUp + flatFwd * ahead)
            * float4x4(rotationY: yaw)
        p.shield = Mech.blend(restShield, raised, g)
        // The elbow where the shield puts it, and the shield moved with it as far as the upper arm reaches.
        let elbowL = p.shield.transformPoint(float3(-fore, 0, 0))
        let reach = shoulderL + normalize(elbowL - shoulderL) * upper
        p.shield.columns.3 += float4(reach - elbowL, 0)
        p.fore[1] = Mech.shieldForearm(p.shield, fore: fore)
        p.armL = Mech.bone(from: shoulderL, to: reach, right: cross(normalize(shoulderL - reach), normalize(torsoBack * 0.7 - torsoRight * 0.6 - up * 0.3)) * -1)

        // The tabard from its hips, swung forward clear of the thigh that is ahead; the cape from its back, out behind
        // clear of the legs and blown back as it goes.
        let hinge = p.pelvis.transformPoint(Mech.clericTabard * k)
        let legFwd = float3(-sin(legYaw), 0, -cos(legYaw))
        var tabard: Float = 0.04
        for i in 0..<2 {
            for q in [p.knee[i], (p.knee[i] + p.ankle[i]) * 0.5] {
                let d = q - hinge
                let drop = Swift.max(-d.y, 0.5 * k)
                tabard = Swift.max(tabard, atan2(dot(d, legFwd) + 0.42 * k, drop))
            }
        }
        p.tabard = Mech.frame(at: hinge, back: -legFwd, up: up) * float4x4(rotationX: Swift.min(tabard, 1.2))
        let capeAt = p.torso.transformPoint(Mech.clericCape * k)
        let torsoFlatBack = normalize(float3(torsoBack.x, 0, torsoBack.z))
        var cape = 0.06 + 0.22 * saturate(speed / sp.runSpeed)
        for i in 0..<2 {
            for q in [p.knee[i], p.ankle[i], (p.hip[i] + p.knee[i]) * 0.5] {
                let d = q - capeAt
                let drop = Swift.max(-d.y, 0.5 * k)
                cape = Swift.max(cape, atan2(dot(d, torsoFlatBack) + 0.45 * k, drop))
            }
        }
        p.cape = Mech.frame(at: capeAt, back: torsoFlatBack, up: up) * float4x4(rotationX: -Swift.min(cape, 1.0))
    }

    /// An arm from the shoulder to a hand holding a handle through its fist (the fist's own z along `handle`): the forearm
    /// square to the handle, so its elbow is on the ring round the hand square to it, on the side of `pole`, where the
    /// upper arm reaches; where it can't, the hand comes as near as it can. The upper arm's frame and the forearm's.
    static func clericSquareArm(shoulder s: float3, hand h: float3, handle: float3, upper a: Float, fore b: Float, pole: float3)
        -> (upper: float4x4, fore: float4x4) {
        let t = normalize(handle)
        let d = h - s
        var u = d - t * dot(d, t)
        let n = length(u)
        if n < 1e-4 { u = abs(t.y) < 0.9 ? cross(t, float3(0, 1, 0)) : cross(t, float3(1, 0, 0)) }
        u = normalize(u)
        let v = cross(t, u)
        // From the hand to the elbow, w (square to the handle): |d + b w| = a, so d . w = c.
        let c = (a * a - dot(d, d) - b * b) / (2 * b)
        var cosA: Float = c >= 0 ? 1 : -1, sinA: Float = 0
        if n > 1e-4 && abs(c) <= n {
            cosA = c / n
            sinA = (1 - cosA * cosA).squareRoot()
        }
        let w1 = u * cosA + v * sinA, w2 = u * cosA - v * sinA
        let w = dot(w1, pole) >= dot(w2, pole) ? w1 : w2
        let elbow0 = h + w * b
        let elbow = s + normalize(elbow0 - s) * a
        let hand = h + (elbow - elbow0)
        let upper = Mech.bone(from: s, to: elbow, right: cross(normalize(s - elbow), pole) * -1)
        let fore = Mech.bone(from: elbow, to: hand, right: cross(normalize(elbow - hand), t))
        return (upper, fore)
    }

    /// The left forearm, from the shield it holds (`Tools/build_mech_cleric.py`): the fist on the handle (the shield's
    /// origin), the forearm along the shield's width toward its -x, the fist's z up the handle, the back of the hand the
    /// way the shield faces.
    static func shieldForearm(_ shield: float4x4, fore: Float) -> float4x4 {
        let sx = normalize(shield.transformDir(float3(1, 0, 0))), sy = normalize(shield.transformDir(float3(0, 1, 0)))
        let sz = normalize(shield.transformDir(float3(0, 0, 1)))
        let elbow = shield.translation - sx * fore
        return float4x4(columns: (float4(-sz, 0), float4(-sx, 0), float4(sy, 0), float4(elbow, 1)))
    }

    /// A frame at `at` with its z along `back` and its y as near `up` as that allows.
    static func frame(at p: float3, back: float3, up: float3) -> float4x4 {
        let z = normalize(back)
        var y = up - z * dot(up, z)
        if length(y) < 1e-3 { y = abs(z.y) < 0.9 ? float3(0, 1, 0) - z * z.y : float3(1, 0, 0) - z * z.x }
        y = normalize(y)
        let x = cross(y, z)
        return float4x4(columns: (float4(x, 0), float4(y, 0), float4(z, 0), float4(p, 1)))
    }

    /// Two rigid frames blended: `t` of the way from one to the other, turning the shortest way.
    static func blend(_ a: float4x4, _ b: float4x4, _ t: Float) -> float4x4 {
        guard t > 0 else { return a }
        guard t < 1 else { return b }
        func rot(_ m: float4x4) -> simd_quatf {
            simd_quatf(float3x3(columns: (normalize(m.transformDir(float3(1, 0, 0))), normalize(m.transformDir(float3(0, 1, 0))),
                                          normalize(m.transformDir(float3(0, 0, 1))))))
        }
        let q = simd_slerp(rot(a), rot(b), t)
        var m = float4x4(q)
        m.columns.3 = float4(a.translation + (b.translation - a.translation) * t, 1)
        return m
    }

    /// Where a ray from `o` along `d` (in a box's own frame) first meets the box, at or past `o`.
    static func rayBox(_ o: float3, _ d: float3, _ lo: float3, _ hi: float3) -> Float? {
        var t0: Float = 0, t1: Float = .greatestFiniteMagnitude
        for i in 0..<3 {
            if abs(d[i]) < 1e-8 {
                if o[i] < lo[i] || o[i] > hi[i] { return nil }
                continue
            }
            var a = (lo[i] - o[i]) / d[i], b = (hi[i] - o[i]) / d[i]
            if a > b { swap(&a, &b) }
            t0 = Swift.max(t0, a)
            t1 = Swift.min(t1, b)
            if t0 > t1 { return nil }
        }
        return t0
    }

    /// Where a ray first meets its shield, while it is whole.
    func shieldRay(_ p: Pose, origin o: float3, dir d: float3) -> Float? {
        guard shieldWhole else { return nil }
        let inv = p.shield.inverse
        let lo = inv.transformPoint(o), ld = inv.transformDir(d)
        return Mech.shieldBoxes.compactMap { Mech.rayBox(lo, ld, $0.lo * Mech.size, $0.hi * Mech.size) }.min()
    }

    /// What its shield lets through of a blow at `q` (coming from `from`, if that's elsewhere): 10% of what strikes the
    /// shield or comes at its body through it, all of anything else.
    func shieldPasses(_ p: Pose, at q: float3, from: float3?) -> Float {
        guard shieldWhole else { return 1 }
        let k = Mech.size
        let inv = p.shield.inverse
        let lq = inv.transformPoint(q)
        let pass = 1 - Mech.shieldBlock
        let src = inv.transformPoint(from ?? q)
        let body = inv.transformPoint(p.torso.transformPoint(float3(0, 1.0, 0) * k))
        let seg = body - src, len = length(seg)
        for b in Mech.shieldBoxes {
            let lo = b.lo * k, hi = b.hi * k
            if all(lq .>= lo - 0.6) && all(lq .<= hi + 0.6) { return pass }
            if len > 0.01, let t = Mech.rayBox(src, seg / len, lo, hi), t <= len { return pass }
        }
        return 1
    }

    /// The cleric's shape for bullets: capsules round its chest and helm, its hips, each arm and each leg.
    func clericShapes(_ p: Pose) -> [(a: float3, b: float3, r: Float)] {
        let k = Mech.size
        var out: [(float3, float3, Float)] = [
            (p.torso.transformPoint(float3(-0.75, 1.15, 0.05) * k), p.torso.transformPoint(float3(0.75, 1.15, 0.05) * k), 0.95 * k),
            (p.torso.transformPoint(float3(0, 0.2, 0) * k), p.torso.transformPoint(float3(0, 0.75, 0) * k), 0.62 * k),
            (p.torso.transformPoint(float3(0, 1.85, -0.1) * k), p.torso.transformPoint(float3(0, 2.4, -0.1) * k), 0.42 * k),
            (p.pelvis.transformPoint(float3(-0.55, 0.1, 0) * k), p.pelvis.transformPoint(float3(0.55, 0.1, 0) * k), 0.55 * k),
        ]
        for i in 0..<2 {
            let arm = i == 0 ? p.armR : p.armL
            out.append((arm.transformPoint(.zero), arm.transformPoint(float3(0, -Mech.clericUpperArm, 0) * k), 0.42 * k))
            out.append((p.fore[i].transformPoint(.zero), p.fore[i].transformPoint(float3(0, -Mech.clericForearm, 0) * k), 0.32 * k))
            out.append((p.hip[i], p.knee[i], spec.thighR))
            out.append((p.knee[i], p.ankle[i], spec.shinR))
            let heel = p.ankle[i] + float3(0, -0.15, 0) * k
            out.append((heel, heel + float3(-sin(legYaw), 0, -cos(legYaw)) * 0.55 * k, 0.3 * k))
        }
        return out
    }

    /// Where its thrown spear is, as drawn: its grip, and the way its tip points. Nil while it's in the hand.
    var spearFlying: (at: float3, tip: float3)? {
        spear.phase == .hand ? nil : (spear.at, spear.tip)
    }
}

/// The cleric's spear, once it has left the hand: flying out, stuck where it struck, or flying back.
struct ClericSpear: Equatable {
    enum Phase: UInt8 { case hand = 0, out, stuck, back }
    var phase: Phase = .hand
    /// Its grip, and the way its tip points (flying out, the way it flies; coming back, away from the hand).
    var at = float3.zero
    var tip = float3(0, 0, -1)
    /// Seconds since it left the hand (or began to come back), and how far it has flown out.
    var t: Float = 0
    var flown: Float = 0
    /// Who it has struck on this way, out or back (mech ids, soldier ids): each once. On the host.
    var struckMechs: [Int] = []
    var struckSoldiers: [Int] = []
}

extension Mech.Spec {
    /// GABRIEL: a third taller than the first mech, the toughest and the slowest of all, bought whole with its spear and
    /// shield; its bubble bought after. Its reach to climb in covers where its hand sets a pilot down on the way out.
    static let cleric = Mech.Spec(
        kind: .cleric, name: "GABRIEL", price: 20000, maxHealth: 20000, baseHealth: 20000,
        radius: 1.4 * Mech.size, height: 6.8 * Mech.size, walkSpeed: 7, runSpeed: 11, dashSpeed: 0, dashTime: 0, dashCharges: 0,
        dashRecharge: 1, accel: 13, reach: 1.4 * Mech.size + 4.5, embarkTime: 5.2,
        hipHeight: 3.62 * Mech.size, hipHalf: 0.66 * Mech.size, thigh: 1.66 * Mech.size, shin: 1.73 * Mech.size, ankle: 0.33 * Mech.size,
        waist: 0.47 * Mech.size, shoulder: float3(1.42, 1.8, 0) * Mech.size, cockpit: Mech.gabrielSeat * Mech.size,
        thighR: 0.5 * Mech.size, shinR: 0.44 * Mech.size, footR: 0.55 * Mech.size,
        strideBase: 0.72, strideGain: 0.04, bob: 0.13, lean: 0.03, liftBase: 0.3, liftGain: 0.02, footOut: 0.07,
        sway: 0.08, roll: 0.045, twist: 0.04, toeOut: 0.05, toeDip: 0, stompRadius: 2.4,
        viewUp: 2.9 * Mech.size, viewSide: 1.6 * Mech.size, viewBack: 10.5 * Mech.size, parts: "cleric_parts.json",
        shop: [(.bubble, Mech.bubblePrice, "GABRIEL BUBBLE",
                "Its shield becomes a bubble for 20 s: 200 a second to enemies in it, heals you and your squad 200 a second, takes 10,000 of what's fired in.")])
}

extension Game {
    // MARK: its pilot's input

    /// The shield up while the sights key is held (not while it is the bubble), raised and lowered over `guardTime`. Its
    /// pilot's own Mac does this as the host does, so it moves alike on both.
    func clericGuard(_ m: Mech, held: Bool, dt: Float) {
        m.guardUp = held && m.shieldWhole
        m.guardK = m.guardUp ? Swift.min(1, m.guardK + dt / Mech.guardTime) : Swift.max(0, m.guardK - dt / Mech.guardTime)
    }

    /// The spear (Fire throws it, and calls it back; the swap or melee key jabs) and the bubble (the grenade key). On the
    /// host, for whoever pilots it.
    func clericWeapons(_ s: Soldier, _ m: Mech, cmd: UserCmd, pose p: Mech.Pose, ready: Bool, dt: Float) {
        let press = cmd.fire && !m.fireHeld
        m.fireHeld = cmd.fire
        if press && ready && m.has(.cannon) {
            switch m.spear.phase {
            case .hand:
                if m.throwT <= 0 && m.jabT <= 0 && m.spearCool <= 0 && m.catchT >= Mech.catchTime {
                    m.throwT = dt
                    onSound?(.mechSwing(m.pos + float3(0, m.spec.hipHeight, 0), own: s === player))
                }
            case .out, .stuck:
                recallSpear(m)
            case .back:
                break
            }
        }
        if m.throwT > 0 {
            let before = m.throwT
            m.throwT += dt
            if before < Mech.throwRelease && m.throwT >= Mech.throwRelease { releaseSpear(s, m) }
            if m.throwT >= Mech.throwTime { m.throwT = 0 }
        }
        m.jabCool = Swift.max(0, m.jabCool - dt)
        let strike = (cmd.drop || cmd.selectSlot != nil || cmd.melee) && ready && m.has(.sword)
        if strike && m.spear.phase == .hand && m.throwT <= 0 && m.jabT <= 0 && m.jabCool <= 0 && m.catchT >= Mech.catchTime {
            m.jabT = dt
            m.jabStep = 0
            m.jabNext = false
            onSound?(.mechSwing(m.pos + float3(0, m.spec.hipHeight, 0), own: s === player))
        } else if m.jabT > 0 {
            let move = m.spearMove
            let before = m.jabT
            m.jabT += dt
            // Pressed again in the middle of a move: the next follows it.
            if strike && m.jabStep + 1 < m.comboMoves { m.jabNext = true }
            if before < move.strike && m.jabT >= move.strike { jabStrike(s, m) }
            if m.jabNext && m.jabT >= move.chain {
                m.jabT = dt
                m.jabStep += 1
                m.jabNext = false
                onSound?(.mechSwing(m.pos + float3(0, m.spec.hipHeight, 0), own: s === player))
            } else if m.jabT >= move.time {
                m.jabT = 0
                m.jabStep = 0
                m.jabCool = Mech.jabRest
            }
        }
        if cmd.grenade && ready && m.has(.bubble) && m.bubbleT <= 0 && m.bubbleCool <= 0 { raiseBubble(m) }
    }

    // MARK: the spear

    /// Let go of, at the top of the throw: from the hand toward where its pilot aims. On the host.
    func releaseSpear(_ s: Soldier, _ m: Mech) {
        let p = pose(of: m)
        let grip = p.spear.transformPoint(.zero)
        let d = normalize(mechAim(m) - grip + float3(0, 1e-4, 0))
        m.spear = ClericSpear(phase: .out, at: grip, tip: d)
        noiseEvents.append((grip, s.team, 0))
        // Anything already between the hand and its tip.
        let tip = Mech.spearTip * Mech.size
        if let stop = spearPass(m, from: grip, to: grip + d * tip, dir: d, back: false) {
            m.spear.at = grip + d * (stop - tip + 1.5)
            m.spear.phase = .stuck
            spearStuck(m)
        }
    }

    /// Called back: it turns for the hand at once, wherever it is. On the host.
    func recallSpear(_ m: Mech) {
        guard m.spear.phase == .out || m.spear.phase == .stuck else { return }
        m.spear.phase = .back
        m.spear.t = 0
        m.spear.struckMechs = []
        m.spear.struckSoldiers = []
    }

    /// The spear's flight, each step: out (striking and tunnelling) until it meets the ground or has gone its range,
    /// stuck there until called back (or long enough), and back to the hand. On the host.
    func stepSpear(_ m: Mech, dt: Float) {
        let k = Mech.size
        switch m.spear.phase {
        case .hand:
            return
        case .out:
            m.spear.t += dt
            if m.spear.t > Mech.spearAutoBack {
                recallSpear(m)
                return
            }
            let d = m.spear.tip
            let front = m.spear.at + d * (Mech.spearTip * k)
            let go = Swift.min(Mech.spearSpeed * dt, Mech.spearRange - m.spear.flown)
            guard go > 0 else {
                m.spear.phase = .stuck
                return
            }
            if let stop = spearPass(m, from: front, to: front + d * go, dir: d, back: false) {
                // Into the ground, a metre and a half deep.
                m.spear.at += d * (stop + 1.5)
                m.spear.phase = .stuck
                spearStuck(m)
            } else {
                m.spear.at += d * go
                m.spear.flown += go
                if m.spear.flown >= Mech.spearRange { m.spear.phase = .stuck }
            }
        case .stuck:
            m.spear.t += dt
            if m.spear.t > Mech.spearAutoBack { recallSpear(m) }
        case .back:
            m.spear.t += dt
            let hand = pose(of: m).spear.transformPoint(.zero)
            let to = hand - m.spear.at
            let dist = length(to)
            let step = Mech.spearBackSpeed * dt
            if dist <= step + 0.5 || m.spear.t > 6 {
                m.spear = ClericSpear()
                m.spearCool = m.spearRest
                m.catchT = 0
                return
            }
            let dir = to / dist
            m.spear.tip = -dir
            // Its butt leads it home, through walls; all of it, tip to butt, goes by whoever is near its line.
            let tail = m.spear.at - dir * (Mech.spearTip * k)
            let lead = m.spear.at + dir * (Mech.spearButt * k)
            _ = spearPass(m, from: lead, to: lead + dir * step, dir: dir, back: true)
            m.spear.at += dir * step
            spearStrikes(m, from: tail, to: m.spear.at + dir * (Mech.spearButt * k), by: m.pilot.flatMap(soldier) ?? soldier(m.owner))
        }
    }

    /// Where it struck the ground, flying out: the thud and the dust. On the host.
    private func spearStuck(_ m: Mech) {
        let tip = m.spear.at + m.spear.tip * (Mech.spearTip * Mech.size - 1.5)
        effects.addImpact(at: tip, normal: -m.spear.tip, metal: false, size: 0.25)
        onNetEvent?(.impact(pos: tip, normal: -m.spear.tip, metal: false, size: 250))
        onSound?(.explosion(tip))
    }

    /// The spear going from `a` to `b` along `d`: through every wall and floor on the way (a hole in each, the part of
    /// the building it went through hurt), and every body near its line struck. Flying out it stops at the ground: how
    /// far along it met it. On the host.
    func spearPass(_ m: Mech, from a: float3, to b: float3, dir d: float3, back: Bool) -> Float? {
        let len = length(b - a)
        guard len > 1e-4 else { return nil }
        let by = m.pilot.flatMap(soldier) ?? soldier(m.owner)
        // An enemy cleric's bubble rings as it goes through.
        if let b = bubbleWall(a, d, maxT: len, squad: m.squad) { bubbleStruck(b.cleric, at: a + d * b.t) }
        var along: Float = 0
        var count = 0
        while along < len && count < 24 {
            count += 1
            guard let h = world.shotCast(origin: a + d * along, dir: d, maxT: len - along) else { break }
            let t = along + h.t
            let at = a + d * t
            // A hex wall is light: it goes through.
            if h.fence {
                along = t + 0.1
                continue
            }
            if spearMeetsGround(at, dir: d) {
                if back {
                    along = t + 2
                    continue
                }
                spearStrikes(m, from: a, to: at, by: by)
                return t
            }
            punchSpearHole(at, hit: RayHit(t: h.t, position: at, normal: h.normal, isMetal: h.isMetal, fence: false), by: by)
            guard let through = spearThrough(at: at, dir: d) else {
                if back {
                    along = t + 2
                    continue
                }
                spearStrikes(m, from: a, to: at, by: by)
                return t
            }
            along = t + through + 0.05
        }
        spearStrikes(m, from: a, to: b, by: by)
        return nil
    }

    /// Whether what it met at `p` is the ground (the terrain, not a building on it).
    func spearMeetsGround(_ p: float3, dir: float3) -> Bool {
        if let g = world.terrain?.raycast(origin: p - dir * 0.3, dir: dir, maxT: 0.6), g.t < 0.5 { return true }
        return false
    }

    /// How far it goes through what it struck at `p` before it's out the other side, whatever it is (up to forty metres
    /// of it); nil if it never comes out.
    func spearThrough(at p: float3, dir: float3) -> Float? {
        let step: Float = 0.1
        var t: Float = step
        while t <= 40 {
            let q = p + dir * t
            if !world.overlaps(AABB(min: q - 0.02, max: q + 0.02)) {
                if let again = world.shotCast(origin: q, dir: dir, maxT: 0.15), again.t < 0.12 {
                    t += again.t + step
                    continue
                }
                return t
            }
            t += step
        }
        return nil
    }

    /// A hole where it goes in, the part of the building it goes through hurt, and the dust of it. On the host.
    func punchSpearHole(_ p: float3, hit: RayHit, by s: Soldier?) {
        blastWall(at: p, hit: hit, kind: WallHole.spear)
        blastStructure(at: p, kind: WallHole.spear, by: s)
        effects.addImpact(at: p, normal: hit.normal, metal: hit.isMetal, size: 0.25)
        onNetEvent?(.impact(pos: p, normal: hit.normal, metal: hit.isMetal, size: 250))
    }

    /// Every mech of another squad and everyone of another side on foot whose body comes near the line from `a` to `b`:
    /// struck, once each way.
    func spearStrikes(_ m: Mech, from a: float3, to b: float3, by s: Soldier?) {
        for o in mechs where o !== m && o.landed && !o.wrecked && o.squad != m.squad && !m.spear.struckMechs.contains(o.id) {
            var hit: float3?
            for c in o.shapes(pose(of: o)) {
                let (dist, at) = Game.segmentGap(a, b, c.a, c.b)
                if dist < c.r + Mech.spearReach { hit = at; break }
            }
            guard let at = hit else { continue }
            m.spear.struckMechs.append(o.id)
            damageMech(o, Mech.spearVsMech * m.power(.cannon), by: s, at: at, from: a, zoned: true, parry: true)
            effects.addPunch(at: at, dir: normalize(b - a))
            meleeSparks(at: at, dir: a - b, size: 1)
            onSound?(.explosion(at))
        }
        guard let s else { return }
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && isEnemy(v, s) && !m.spear.struckSoldiers.contains(v.id) {
            let near = [v.chest, v.headCenter, v.pos + float3(0, 0.3, 0)].map { Game.segmentGap(a, b, $0, $0).dist }.min() ?? 99
            guard near < Mech.spearReach else { continue }
            m.spear.struckSoldiers.append(v.id)
            var dmg = Mech.spearVsSoldier * m.power(.cannon)
            hurtByMech(v, &dmg, by: s, weapon: Mech.spearName, headshot: false)
            effects.addHitSmoke(at: v.chest, dir: normalize(b - a), headshot: false)
            onNetEvent?(.hitSmoke(pos: v.chest, dir: normalize(b - a), headshot: false))
        }
    }

    /// How near two segments come, and the point on the first where they come nearest.
    static func segmentGap(_ p1: float3, _ q1: float3, _ p2: float3, _ q2: float3) -> (dist: Float, at: float3) {
        let d1 = q1 - p1, d2 = q2 - p2, r = p1 - p2
        let a = dot(d1, d1), e = dot(d2, d2), f = dot(d2, r)
        var s: Float = 0, t: Float = 0
        if a <= 1e-8 && e <= 1e-8 { return (length(p1 - p2), p1) }
        if a <= 1e-8 {
            t = simd_clamp(f / e, 0, 1)
        } else {
            let c = dot(d1, r)
            if e <= 1e-8 {
                s = simd_clamp(-c / a, 0, 1)
            } else {
                let b = dot(d1, d2), den = a * e - b * b
                s = den > 1e-8 ? simd_clamp((b * f - c * e) / den, 0, 1) : 0
                t = (b * s + f) / e
                if t < 0 { t = 0; s = simd_clamp(-c / a, 0, 1) } else if t > 1 { t = 1; s = simd_clamp((b - c) / a, 0, 1) }
            }
        }
        let c1 = p1 + d1 * s, c2 = p2 + d2 * t
        return (length(c1 - c2), c1)
    }

    /// A move of the spear's, as it strikes: everyone and every mech in front within its reach, and the wall its tip
    /// meets holed (a building it sweeps or chops through hurt); the chop into the ground besides, with a shock to it.
    func jabStrike(_ s: Soldier, _ m: Mech) {
        let move = m.spearMove
        let k = m.power(.cannon) * move.power
        meleeStrike(s, m, reach: move.reach, arc: move.arc, soldierDamage: Mech.jabVsSoldier * k, mechDamage: Mech.jabVsMech * k,
                    weapon: Mech.spearName)
        let p = pose(of: m)
        if m.jabStep > 0 {
            let tip = p.spear.transformPoint(float3(0, 0, -Mech.spearTip * Mech.size))
            let hip = float3(m.pos.x, p.spear.transformPoint(.zero).y, m.pos.z)
            if let at = structureAlong(hip, tip, within: 0.6) {
                hurtStructure(at: at, damage: Game.swordVsStructure.damage * move.power, reach: 2, by: s)
            }
            blastCars(at: tip, reach: 5, by: s)
            if m.jabStep == 2 {
                var down = tip
                down.y = mechGround(float3(tip.x, m.pos.y, tip.z)) + 0.2
                meleeSparks(at: down, dir: float3(0, 1, 0), size: 1.2)
                effects.addPunch(at: down, dir: float3(0, 0.3, 0))
            }
            return
        }
        let a = p.spear.transformPoint(.zero)
        let d = normalize(p.spear.transformDir(float3(0, 0, -1)))
        let reach = Mech.spearTip * Mech.size + 1
        if let h = world.shotCast(origin: a, dir: d, maxT: reach), !h.fence, !spearMeetsGround(h.position, dir: d) {
            punchSpearHole(h.position, hit: h, by: s)
        }
    }

    // MARK: the bubble

    /// Its shield breaks into the bubble. On the host.
    func raiseBubble(_ m: Mech) {
        m.bubbleT = m.bubbleLasts
        m.bubbleTick = 1
        m.bubbleHP = m.bubbleHold
        m.guardUp = false
        effects.addLight(m.pos + float3(0, m.spec.hipHeight, 0), color: float3(3, 6, 14), radius: 40, life: 0.8)
        onSound?(.clericBubble(m.pos + float3(0, m.spec.hipHeight, 0), up: true))
    }

    /// A cleric's own step, whoever pilots it or none: its spear, its bubble and the waits. On the host.
    func clericIdle(_ m: Mech, _ dt: Float) {
        m.spearCool = Swift.max(0, m.spearCool - dt)
        m.catchT += dt
        if m.pilot == nil {
            m.guardUp = false
            m.guardK = Swift.max(0, m.guardK - dt / Mech.guardTime)
            m.fireHeld = false
            m.throwT = 0
            m.jabT = 0
            m.jabStep = 0
        }
        stepSpear(m, dt: dt)
        if m.bubbleT > 0 {
            m.bubbleT -= dt
            m.bubbleTick -= dt
            if m.bubbleTick <= 1e-3 {
                m.bubbleTick += 1
                bubbleTickNow(m)
            }
            if m.bubbleT <= 0 { endBubble(m) }
        } else {
            m.bubbleCool = Swift.max(0, m.bubbleCool - dt)
        }
    }

    /// Its bubble comes down, at the end of its time or broken: its pieces fly back into the shield, and it waits
    /// `bubbleCooldown` before it can go up again. On the host.
    func endBubble(_ m: Mech) {
        m.bubbleT = 0
        m.bubbleTick = 0
        m.bubbleHP = 0
        m.bubbleCool = m.bubbleRest
        onSound?(.clericBubble(m.pos + float3(0, m.spec.hipHeight, 0), up: false))
    }

    /// Its bubble takes a blow of `amount` at `p` on its face: what it can still hold of it, and it breaks (a flash of
    /// its light, and down) when it has taken all `bubbleHealth`. What it couldn't hold goes on. On the host.
    @discardableResult
    func strikeBubble(_ c: Mech, _ amount: Float, at p: float3) -> Float {
        // A mech hanging over the skyline in its hidden bubble (`SkyDrop.swift`).
        if c.skyHeld { return strikeSkyBubble(c, amount, at: p) }
        let held = Swift.min(amount, c.bubbleHP)
        c.bubbleHP -= held
        bubbleStruck(c, at: p)
        if c.bubbleHP <= 0 {
            effects.addLight(c.pos + float3(0, c.spec.hipHeight, 0), color: float3(6, 10, 20), radius: Mech.bubbleRadius * 1.5, life: 0.6)
            endBubble(c)
        }
        return amount - held
    }

    /// Something has struck a cleric's bubble at `p` on its face: as a hex wall does (`hexWallStruck`), it lights up there,
    /// a ring of light spreading over it from the spot (`Presenter.addBubble`), and pings. On the host it is passed on.
    func bubbleStruck(_ c: Mech, at p: float3, sendOn: Bool = true) {
        let off = p - (c.skyH > 0 && !c.landed ? skyBubbleCenter(c) : c.pos)
        let dir = length(off) > 0.1 ? normalize(off) : float3(0, 1, 0)
        c.bubblePings.removeAll { time - $0.born > Mech.bubblePingTime }
        // Several at once on one spot (a burst of pellets, a blast that reaches two in it) ring once.
        if c.bubblePings.contains(where: { time - $0.born < 0.07 && dot($0.dir, dir) > 0.998 }) { return }
        if c.bubblePings.count < 32 { c.bubblePings.append((dir, time)) }
        onSound?(.wallPing(p))
        if sendOn && role == .host { onNetEvent?(.bubblePing(mech: UInt8(truncatingIfNeeded: c.id), pos: p)) }
    }

    /// Whether a point is in a cleric's bubble.
    func inBubble(_ m: Mech, _ q: float3) -> Bool { m.bubbleT > 0 && length(q - m.pos) < Mech.bubbleRadius }

    /// A second of the bubble: every enemy in it hurt, every squadmate in it healed. On the host.
    func bubbleTickNow(_ m: Mech) {
        let by = m.pilot.flatMap(soldier) ?? soldier(m.owner)
        for o in mechs where o.landed && !o.wrecked && o.health > 0 && inBubble(m, o.pos + float3(0, Swift.min(o.spec.hipHeight, 8), 0)) {
            if o.squad == m.squad {
                // Its armour only: never more than full, and a SYLVARA's mend shield over it left as it is.
                if o.health < o.maxHealth { o.health = Swift.min(o.maxHealth, o.health + m.bubbleHealRate) }
            } else {
                damageMech(o, Mech.bubbleHurt, by: by, at: o.pos + float3(0, o.spec.hipHeight, 0), field: true)
            }
        }
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && inBubble(m, v.chest) {
            if v.squad == m.squad && !v.kit.downed && !(by.map { isEnemy(v, $0) } ?? false) {
                v.health = Swift.min(100, v.health + m.bubbleHealRate)
                if v.kit.suit { v.suitGuns.battery = Swift.min(1, v.suitGuns.battery + Mech.bubbleBattery) }
            } else if let by, isEnemy(v, by) {
                var dmg = Mech.bubbleHurt
                hurtByMech(v, &dmg, by: by, weapon: Mech.bubbleName, headshot: false, field: true)
            }
        }
    }

    /// What reaches someone of `squad` at `q` of a blow of `amount` from `attacker` (or from `src`): if they're in a
    /// bubble of their squad's and it came from outside it, the bubble takes it where it comes through its face, and only
    /// what it couldn't hold before it broke gets through; all of it otherwise. On the host.
    func bubbleTakes(_ amount: Float, squad: Int, at q: float3, from attacker: Soldier?, or src: float3) -> Float {
        guard amount > 0 else { return amount }
        let origin = attacker.map { a in mech(piloting: a).map { cockpit(of: $0, pose(of: $0)) } ?? a.eye } ?? src
        // Downpour: a station's shield stops it, coming in or going out (`DownpourStations.swift`).
        if shieldBlocks(q, from: origin) { return 0 }
        guard mechs.contains(where: { $0.isCleric && $0.bubbleT > 0 }) else { return amount }
        if let a = attacker, a.squad == squad { return amount }
        var left = amount
        for c in mechs where c.isCleric && c.bubbleT > 0 && c.squad == squad && inBubble(c, q) && !inBubble(c, origin) {
            // What went off on its face it has taken already.
            if c === bubbleSheltering { return 0 }
            let to = q - origin, len = length(to)
            let dir = len > 1e-3 ? to / len : float3(0, 1, 0)
            let face = raySphere(origin: origin, dir: dir, center: c.pos, r: Mech.bubbleRadius).map { origin + dir * $0 } ?? q
            left = strikeBubble(c, left, at: face)
            if left <= 0 { return 0 }
        }
        return left
    }
}

extension Game {
    // MARK: online

    /// What the others are told of a cleric. On the host.
    func clericNet(_ m: Mech) -> ClericNet {
        var c = ClericNet()
        c.flags = (m.guardUp ? 1 : 0) | UInt8(m.jabStep & 3) << 1
        c.guardK = UInt8(clamping: Int((m.guardK * 255).rounded()))
        c.phase = m.spear.phase.rawValue
        c.spearAt = m.spear.at
        let t = m.spear.tip
        c.spearYaw = Int16(clamping: Int((atan2(-t.x, -t.z) * 10000).rounded()))
        c.spearPitch = Int16(clamping: Int((asin(simd_clamp(t.y, -1, 1)) * 10000).rounded()))
        c.throwT = UInt8(clamping: Int((m.throwT * 200).rounded(.up)))
        c.jabT = UInt8(clamping: Int((m.jabT * 200).rounded(.up)))
        c.catchT = UInt8(clamping: Int((m.catchT * 200).rounded()))
        c.spearCool = UInt8(clamping: Int((m.spearCool * 10).rounded(.up)))
        c.bubbleT = UInt8(clamping: Int((m.bubbleT * 7).rounded(.up)))
        c.bubbleCool = UInt8(clamping: Int((m.bubbleCool * 4).rounded(.up)))
        c.bubbleHP = UInt16(clamping: Int(m.bubbleHP.rounded(.up)))
        return c
    }

    /// On a client: a cleric as the host has it, its throw, jab and spear eased onto the host's where they've drifted.
    /// Its own pilot raises their shield here as they hold the key (`clericGuard`), as the host does.
    func takeClericNet(_ m: Mech, _ c: ClericNet, own: Bool) {
        if !own {
            m.guardUp = c.flags & 1 != 0
            m.guardK = Float(c.guardK) / 255
        }
        let phase = ClericSpear.Phase(rawValue: c.phase) ?? .hand
        let yaw = Float(c.spearYaw) / 10000, pitch = Float(c.spearPitch) / 10000
        let tip = float3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
        if phase != m.spear.phase || length(m.spear.at - c.spearAt) > 10 {
            m.spear.at = c.spearAt
        } else {
            m.spear.at += (c.spearAt - m.spear.at) * 0.4
        }
        m.spear.phase = phase
        m.spear.tip = tip
        func take(_ v: inout Float, _ host: Float, by gap: Float) {
            if host == 0 || v == 0 || abs(v - host) > gap { v = host }
        }
        take(&m.throwT, Float(c.throwT) / 200, by: 0.1)
        let step = Swift.min(Int(c.flags >> 1 & 3), Mech.spearMoves.count - 1)
        if step != m.jabStep { m.jabT = Float(c.jabT) / 200 }
        m.jabStep = step
        take(&m.jabT, Float(c.jabT) / 200, by: 0.1)
        let caught = Float(c.catchT) / 200
        if caught < m.catchT - 0.1 || caught < Mech.catchTime && m.catchT >= Mech.catchTime { m.catchT = caught }
        m.spearCool = Float(c.spearCool) / 10
        let bubble = Float(c.bubbleT) / 7
        if bubble > 0 && m.bubbleT <= 0 { onSound?(.clericBubble(m.pos + float3(0, m.spec.hipHeight, 0), up: true)) }
        if bubble == 0 && m.bubbleT > 0 {
            // Down before its time here: broken. (At its time, its own countdown here has already brought it down.)
            if m.bubbleT > 0.5 { effects.addLight(m.pos + float3(0, m.spec.hipHeight, 0), color: float3(6, 10, 20), radius: Mech.bubbleRadius * 1.5, life: 0.6) }
            onSound?(.clericBubble(m.pos + float3(0, m.spec.hipHeight, 0), up: false))
        }
        if bubble == 0 || abs(bubble - m.bubbleT) > 0.3 { m.bubbleT = bubble }
        m.bubbleHP = Float(c.bubbleHP)
        let cool = Float(c.bubbleCool) / 4
        if cool == 0 || abs(cool - m.bubbleCool) > 0.5 { m.bubbleCool = cool }
    }

    /// On a client, each frame: a cleric's throw, jab and catch play on, its bubble and waits count down, and its spear
    /// flies on as it was going, until the host's word.
    func clericClientStep(_ m: Mech, dt: Float, own: Bool) {
        if !own { m.guardK = m.guardUp ? Swift.min(1, m.guardK + dt / Mech.guardTime) : Swift.max(0, m.guardK - dt / Mech.guardTime) }
        if m.throwT > 0 { m.throwT = m.throwT + dt < Mech.throwTime ? m.throwT + dt : 0 }
        if m.jabT > 0 { m.jabT = m.jabT + dt < m.spearMove.time ? m.jabT + dt : 0 }
        m.catchT += dt
        m.spearCool = Swift.max(0, m.spearCool - dt)
        if m.bubbleT > 0 {
            m.bubbleT = Swift.max(0, m.bubbleT - dt)
            if m.bubbleT == 0 {
                m.bubbleHP = 0
                m.bubbleCool = m.bubbleRest
                onSound?(.clericBubble(m.pos + float3(0, m.spec.hipHeight, 0), up: false))
            }
        } else {
            m.bubbleCool = Swift.max(0, m.bubbleCool - dt)
        }
        switch m.spear.phase {
        case .out:
            m.spear.at += m.spear.tip * (Mech.spearSpeed * dt)
        case .back:
            let hand = pose(of: m).spear.transformPoint(.zero)
            let to = hand - m.spear.at
            let dist = length(to)
            if dist > 1 {
                let step = Swift.min(Mech.spearBackSpeed * dt, dist - 0.5)
                m.spear.at += to / dist * step
                m.spear.tip = -to / dist
            }
        default:
            break
        }
    }
}
