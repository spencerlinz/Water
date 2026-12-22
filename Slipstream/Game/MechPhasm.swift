import Foundation
import simd

// PHASM: the fifth mech (`Tools/build_mech_phasm.py`), the user's design (`art/stealth-mech/SPEC.md`, look B). Nine
// metres tall and very thin, enderman-like, with six limbs: two legs and four arms, the upper pair for gripping walls
// (folded against its back as it runs), the lower pair for its big six-shot pistol (right) and its cluster grenades
// (left). Its skin is dark blue-black faceted solar panels.
//
// It is $13,000 with its pistol, its blink and all its armour, 3,000 (SYLVARA's); its cloak ($2,000) and its cluster
// grenades ($5,000) are bought after, at a station. It is the fastest mech (walk 15, run 26 m/s), and:
//  - Its cloak bought, standing still for three seconds it cloaks, fading over 0.8 s to a shimmer you can barely tell
//    is there. Crawling on (Crouch held, low on its limbs) it stays gone. Walking, running, firing, throwing, sliding,
//    blinking or any hit brings it back over 0.15 s; a hit also keeps it from cloaking again for two seconds. Its pilot and their squad see a ghost of it. Cloaked, bots don't see it and
//    nothing locks on. Its first shot out of the cloak is a sneak attack: four times the damage.
//  - Crouch drops it onto all six limbs (insect mode, 8 m/s), and whatever big thing it walks into it climbs: a wall, a
//    cliff, the underside of an overhang, wrapping over edges onto the next face (`phasmCrawl`). Let go of Crouch on a
//    wall and it drops off. Crouch while sprinting slides (28 m/s, easing off as a soldier's slide does).
//  - Jump blinks: into a rift and out of another 25 m along the aim, 0.25 s later, untouchable meanwhile, stopped short
//    by what is in the way (and, with Crouch held, clinging to it); 6 s before it can again. On a wall while it comes
//    back, Jump kicks it off the wall instead.
//  - Its revolver (Fire): six shots, 0.25 s apart, 2.8 s to reload all six (Reload early). Its pilot picks what it
//    fires with the swap key (`PhasmState.pistol`), the cylinder shared, `gunSwap` seconds to change:
//     - the shotgun: each shot eight pellets spread over 2.9 degrees from the hip, half that aimed: 500 to a mech when
//       all of them strike within 20 m, falling to 15% of that by 60 m; a pellet kills someone on foot within 20 m (the
//       anti-mech suit too), and does less and less past that;
//       Each pellet is wide enough to strike someone it only just misses, and bursts where it lands (`pelletRound`);
//     - the pistol: each shot one slug, 60% of that (300), reaching as far as SYLVARA's rifle and falling off as it does
//       (half by 1,333 m); a little spread from the hip, none aimed. It is as wide as a dinner plate and its burst
//       reaches those on foot 3.5 m round (`slugRound`).
//    Nothing of either gets into an enemy cleric's bubble.
//  - Its cluster grenades (Grenade), once bought: two, one back every 12 s, 1 s between throws; each splits after
//    1.5 s, or on whatever it hits, into 24 bomblets that blanket the circle under it, 6 m round, and go off one after
//    another 0.6 to 1 s after they land (`Grenades.swift`: `GrenadeKind.cluster`, `.bomblet`). Each is a blast bigger
//    than a mech's rocket: it kills anyone on foot near it and reaches 8 m, holes and brings down buildings as a mech's
//    rocket does, and does up to 300 to a mech; all of them together wreck most of a mech they come down on.
// It can shoot and throw while it clings to a wall: other arms hold on.
//
// The host runs it; the others are told everything about it (`MechNet.phasm`) and pose it the same.

/// Everything PHASM has that the others don't. Kept together, on `Mech.phasm`.
struct PhasmState: Equatable {
    // Insect mode: whether its pilot holds it low (Crouch), and whether it is on a surface that way (else it stands, or
    // falls); the surface's facing there and the way along it the body points; as drawn, that facing eased, and how
    // low it is (0 upright, 1 down on six limbs). After a kick off a wall, seconds before it can take hold again.
    var insect = false
    var attached = false
    var normal = float3(0, 1, 0)
    var heading = float3(0, 0, -1)
    var shownNormal = float3(0, 1, 0)
    var low: Float = 0
    var regrip: Float = 0
    // The slide: seconds into it (0 for none), and until it can slide again; whether Crouch was held last step.
    var slideT: Float = 0
    var slideCool: Float = 0
    var crouchHeld = false
    // The cloak: how long it has been still, and where; how hidden it is (0 seen, 1 gone); seconds after a hit before it
    // can start again; whether its pilot did something this step (moved, fired, threw), and whether it crawled.
    var stillT: Float = 0
    var stillAt = float3.zero
    var cloak: Float = 0
    var cloakWait: Float = 0
    var busy = false
    var crept = false
    // The pistol: rounds in the cylinder, seconds till the next round is in while it reloads (0 when it isn't), until it can fire again; for drawing, its kick (1 just
    // fired) and how far round the cylinder has turned (in chambers).
    var ammo = Mech.pistolShots
    /// What it fires: the pistol's one long-reaching slug, or (false) the shotgun's pellets. Its pilot's pick (swap).
    var pistol = false
    var reloadT: Float = 0
    var fireCool: Float = 0
    var kick: Float = 0
    // Aimed down the sights, how far ahead the mark in the middle of its pilot's view is (on each Mac, for drawing).
    var aimDist: Float = 60
    var turn: Float = 0
    // Aiming down its sights (its pilot's sights key): every shot exactly where they aim; as drawn, how far the gun is
    // up at the eye (0 at the hip, 1 at the eye). Each shot's shove back, fading: added to where it walks.
    var aiming = false
    var ads: Float = 0
    var shove = float3.zero
    // Cluster grenades: how many it carries, seconds toward the next coming back; the throw's wind-up (seconds left, 0
    // for none) and the wait before the next.
    var clusters = Mech.clusterCarry
    var clusterT: Float = 0
    var throwT: Float = 0
    var throwCool: Float = 0
    // Its pilot has one in hand (Grenade), and is aiming it (Fire held): on their own Mac alone, for drawing.
    var grenadeOut = false
    var grenadeAim = false
    var grenadeRaise: Float = 0
    // The blink: until it can again; seconds left in the rift (0 for none), from where to where; and for drawing, how
    // long the two rifts still hang there.
    var blinkCool: Float = 0
    var blinkT: Float = 0
    var blinkFrom = float3.zero
    var blinkTo = float3.zero
    var riftT: Float = 0
}

extension Mech {
    // The cloak: seconds still before it goes, seconds fading out and back, the wait after a hit, and how far it may
    // drift where it stands (a step settling, a slope) and still count as still.
    static let phasmStill: Float = 3
    static let phasmFadeOut: Float = 0.8
    static let phasmFadeIn: Float = 0.15
    static let phasmHitWait: Float = 2
    static let phasmDrift: Float = 0.5
    /// What the cloak and the cluster grenades cost, bought after PHASM itself.
    static let cloakPrice = 2000
    static let clusterPrice = 5000
    /// Its first shot out of the cloak does this many times the damage.
    static let sneakAttack: Float = 4
    // The pistol.
    static let pistolShots = 6
    static let pistolInterval: Float = 0.25
    static let pistolReload: Float = 2.8
    static let pistolRange: Float = 150
    /// A whole shot's damage to a mech, every pellet striking, up close.
    static let pistolVsMech: Float = 500
    /// A shot is this many pellets, each its own way within `pelletSpread` of the aim (radians, round it) from the hip,
    /// `pelletAimed` of that down the sights.
    static let pellets = 8
    static let pelletSpread: Float = 0.05
    static let pelletAimed: Float = 0.5
    /// Each pellet's whole damage within `pelletNear` m, falling evenly to `pelletFarDamage` of it by `pelletFar` m and
    /// that beyond; within `pelletNear` m a pellet kills someone on foot (`hurtByMech`'s `lethal`).
    static let pelletNear: Float = 20
    static let pelletFar: Float = 60
    static let pelletFarDamage: Float = 0.15
    /// How much of a pellet's damage is left after `d` metres.
    static func pelletFalloff(_ d: Float) -> Float {
        1 + (pelletFarDamage - 1) * saturate((d - pelletNear) / (pelletFar - pelletNear))
    }
    /// A shot shoves it back the way it came (m/s), fading over a fraction of a second (per second); in the air or a
    /// slide it goes straight into how it moves, at this much of it. Holding a wall, it holds on.
    static let pistolShove: Float = 9
    static let pistolShoveFade: Float = 6
    static let pistolShoveAir: Float = 0.7
    static let pistolName = "PHASM pistol"
    static let shotgunName = "PHASM shotgun"
    /// The pistol's slug: this much of a whole shotgun shot's damage, as far as SYLVARA's rifle reaches and falling off
    /// as its shot does; its spread from the hip (radians, round the aim), none down the sights.
    static let slugShare: Float = 0.6
    static let slugRange: Float = sniperRange
    static let slugSpread: Float = 0.012
    /// How big each is to someone on foot, and its burst: the slug's hurts badly 3.5 m round where it lands (two kill);
    /// each pellet's less and less far, but eight come down together.
    static let slugRound = Shell(fat: 0.45, radius: 3.5, damage: 120)
    static let pelletRound = Shell(fat: 0.25, radius: 1.8, damage: 36)
    /// Seconds to change from one to the other, before it can fire.
    static let gunSwap: Float = 0.4
    // Cluster grenades: carried, seconds for one to come back, seconds between throws, the wind-up; the canister's
    // split; the bomblets (how many, how far out, their fuse once down, and what each does).
    static let clusterCarry = 2
    static let clusterEvery: Float = 12
    static let clusterGap: Float = 1
    static let clusterWindup: Float = 0.2
    static let clusterSplit: Float = 10
    static let bomblets = 24
    static let bombletSpread: Float = 6
    static let bombletFuse: Float = 0.9
    /// The bomblets go off one after another, over this long after `bombletFuse`.
    static let bombletRoll: Float = 0.4
    /// Each one's blast: how far it reaches, what it does to someone on foot beside it and to a mech it is against.
    static let bombletRadius: Float = 8
    static let bombletDamage: Float = 150
    static let bombletVsMech: Float = 300
    /// What it breaks as: a mech's rocket (holes, buildings, cars).
    static let bombletBreaks = Projectile.Kind.mechRocket.rawValue
    static let clusterName = "PHASM cluster"
    // Insect mode: its speed on anything, how quickly it gets to it, how low the body goes (of its height standing), and
    // the size of what it can take hold of (anything bigger across than this, not a tree or a prop).
    static let insectSpeed: Float = 8
    static let insectAccel: Float = 40
    static let insectHeight: Float = 0.4
    static let phasmGrip: Float = 2.5
    /// How high it climbs over the ground under it, at most.
    static let phasmCeiling: Float = 60
    // The slide.
    static let phasmSlideSpeed: Float = 28
    static let phasmSlideFrom: Float = 15
    static let phasmSlideCool: Float = 2
    // The blink, and the kick off a wall.
    static let blinkReach: Float = 25
    static let blinkTime: Float = 0.25
    static let blinkCooldown: Float = 6
    static let riftLinger: Float = 0.5
    static let wallKick: Float = 12
    static let wallKickUp: Float = 8
    static let regripTime: Float = 0.45
    /// How much closer its sights bring things.
    static let phasmZoom: Float = 2
    /// How far the revolver's muzzle flips up as it fires, from the hip (radians); half that up at the eye.
    static let phasmFlip: Float = 0.32

    var isPhasm: Bool { kind == .phasm }
    /// Hidden from its enemies: no bot sees it, nothing locks onto it, no marker shows it.
    var cloaked: Bool { isPhasm && phasm.cloak > 0.5 }
    /// In a blink's rift: nowhere to be hit.
    /// In a blink's rift, or a RAIJIN in the void (`MechRaijin.swift`): nowhere, for anyone to see, strike or aim at.
    var inRift: Bool { isPhasm && phasm.blinkT > 0 || inVoid }
    /// On a wall, a cliff or under something: anything it couldn't stand on.
    var clinging: Bool { isPhasm && phasm.attached && phasm.normal.y < 0.7 }
}

extension Mech.Spec {
    /// PHASM: as frail as SYLVARA and a little shorter, very thin, and the quickest of them all. Its legs are long for
    /// its height, its strides with them.
    static let phasm = Mech.Spec(
        kind: .phasm, name: "PHASM", price: 13000, maxHealth: 3000, baseHealth: 3000,
        radius: 0.53 * Mech.size, height: 3.0 * Mech.size, walkSpeed: 15, runSpeed: 26, dashSpeed: 0, dashTime: 0, dashCharges: 0,
        dashRecharge: 1, accel: 40, reach: 0.53 * Mech.size + 3, embarkTime: 4.0,
        hipHeight: 1.6 * Mech.size, hipHalf: 0.15 * Mech.size, thigh: 0.8 * Mech.size, shin: 0.82 * Mech.size, ankle: 0.1 * Mech.size,
        waist: 0.14 * Mech.size, shoulder: float3(0.24, 0.66, 0.04) * Mech.size, cockpit: Mech.phasmCabEye * Mech.size,
        thighR: 0.09 * Mech.size, shinR: 0.08 * Mech.size, footR: 0.1 * Mech.size,
        strideBase: 0.3, strideGain: 0.034, bob: 0.07, lean: 0.08, liftBase: 0.2, liftGain: 0.016, footOut: 0.02,
        sway: 0.03, roll: 0.03, twist: 0.06, toeOut: 0, toeDip: 0, stompRadius: 1.4,
        viewUp: 1.2 * Mech.size, viewSide: 0.85 * Mech.size, viewBack: 6.2 * Mech.size, parts: "phasm_parts.json",
        shop: [(.cloak, Mech.cloakPrice, "PHASM CLOAK",
                "Hold still 3 s and it's all but gone, and crawling it stays gone; bots can't see it, nothing locks on. Its first shot out of it does 4x damage."),
               (.cluster, Mech.clusterPrice, "PHASM CLUSTER",
                "Cluster grenades (G, then Fire): each splits 15 m short into 24 bomblets that stick to mechs, and to any that tread on one. Two carried, one back every 12 s.")])
}

extension Game {
    // MARK: finding what it can hold

    /// Where a ray first meets something PHASM can take hold of: the ground, or anything big (a building's wall or
    /// floor, a cliff, rubble), not a tree, a prop, a piece out in the open that breaks under it, or a mech. Its distance and the way the face there faces.
    func phasmCast(_ o: float3, _ d: float3, _ maxT: Float) -> (t: Float, n: float3)? {
        var best: (t: Float, n: float3)? = world.terrain?.raycast(origin: o, dir: d, maxT: maxT).map { ($0.t, $0.normal) }
        var bestT = best?.t ?? maxT
        let e = o + d * maxT
        let inv = float3(1 / (abs(d.x) < 1e-7 ? 1e-7 : d.x), 1 / (abs(d.y) < 1e-7 ? 1e-7 : d.y), 1 / (abs(d.z) < 1e-7 ? 1e-7 : d.z))
        var bestI = -1
        world.eachSolidIndex(x0: Swift.min(o.x, e.x), x1: Swift.max(o.x, e.x), z0: Swift.min(o.z, e.z), z1: Swift.max(o.z, e.z)) { i in
            let tag = world.solidTags[i]
            guard tag != SolidTag.tree, tag != SolidTag.prop, tag != SolidTag.piece else { return }
            let s = world.solids[i]
            let ext = s.max - s.min
            guard Swift.max(ext.x, Swift.max(ext.y, ext.z)) >= Mech.phasmGrip else { return }
            // Starting inside it (a hair's float error at a face) isn't meeting it.
            if let t = s.raycast(origin: o, invDir: inv, maxT: bestT), t > 1e-4, t < bestT {
                bestT = t
                bestI = i
            }
        }
        // A window or a door is wall to it, glass or none, with the strips over and under it too small to grip
        // (`GlassField`): it climbs on over, and never in.
        var plate: AABB?
        world.glass?.eachPlate(x0: Swift.min(o.x, e.x), x1: Swift.max(o.x, e.x), z0: Swift.min(o.z, e.z), z1: Swift.max(o.z, e.z)) { s in
            if let t = s.raycast(origin: o, invDir: inv, maxT: bestT), t > 1e-4, t < bestT {
                bestT = t
                plate = s
            }
        }
        if bestI >= 0 || plate != nil {
            let p = o + d * bestT
            let b = plate ?? world.solids[bestI]
            let d0 = abs(p - b.min), d1 = abs(p - b.max)
            var normal = float3(0, 1, 0)
            var m: Float = .greatestFiniteMagnitude
            for axis in 0..<3 {
                if d0[axis] < m { m = d0[axis]; normal = .zero; normal[axis] = -1 }
                if d1[axis] < m { m = d1[axis]; normal = .zero; normal[axis] = 1 }
            }
            best = (bestT, normal)
        }
        return best
    }

    /// Whether PHASM's body, low on its limbs with its feet at `p` on a surface facing `n`, has room there: not into
    /// a doorway or through a window it wouldn't fit.
    /// `over` a roof's steps or a low thing under its belly, its limbs spanning them: only what is higher counts.
    func phasmRoom(_ p: float3, _ n: float3, over: Bool = false) -> Bool {
        let c = p + n * (over ? 2.15 : 1.6)
        let box = AABB(min: c - float3(repeating: 1.05), max: c + float3(repeating: 1.05))
        var hit = false
        world.eachSolidIndex(x0: box.min.x, x1: box.max.x, z0: box.min.z, z1: box.max.z) { i in
            guard !hit else { return }
            let tag = world.solidTags[i]
            guard tag != SolidTag.tree, tag != SolidTag.prop, tag != SolidTag.piece else { return }
            let s = world.solids[i]
            let ext = s.max - s.min
            guard Swift.max(ext.x, Swift.max(ext.y, ext.z)) >= Mech.phasmGrip, s.overlaps(box) else { return }
            hit = true
        }
        if !hit { world.glass?.eachPlate(x0: box.min.x, x1: box.max.x, z0: box.min.z, z1: box.max.z) { if $0.overlaps(box) { hit = true } } }
        return !hit
    }

    /// The middle of its body, as it is now: low over the surface it holds, or standing.
    func phasmCentre(_ m: Mech) -> float3 {
        let st = m.phasm
        if st.attached || st.slideT > 0 { return m.pos + st.normal * 1.6 }
        return m.pos + float3(0, m.spec.hipHeight + m.spec.waist + 0.3 * Mech.size, 0)
    }

    // MARK: moving

    /// Its pilot's input where it isn't walking upright: low on its six limbs on any surface, sliding, in a blink's
    /// rift, kicked off a wall or falling with Crouch held. True if it moved it here (`mechMove`'s own walking is then
    /// skipped); false to walk, run and fall as the other mechs do. On the host, and for its own pilot on a client.
    func phasmMove(_ s: Soldier, _ m: Mech, cmd: UserCmd, ready: Bool, dt: Float) -> Bool {
        m.phasm.slideCool = Swift.max(0, m.phasm.slideCool - dt)
        m.phasm.blinkCool = Swift.max(0, m.phasm.blinkCool - dt)
        m.phasm.regrip = Swift.max(0, m.phasm.regrip - dt)
        defer {
            s.motion.jumpHeld = cmd.jump
            m.phasm.crouchHeld = cmd.crouch
        }
        // Going anywhere gives it away, but crawling (`phasmCrawl` says, and `phasmCloakStep` judges).
        if (cmd.forward != 0 || cmd.strafe != 0) && !(cmd.crouch && ready) || cmd.jump { m.phasm.busy = true }
        // In the rift: carried along the way, untouchable, until it comes out of the other.
        if m.phasm.blinkT > 0 {
            m.phasm.blinkT = Swift.max(0, m.phasm.blinkT - dt)
            let k = 1 - m.phasm.blinkT / Mech.blinkTime
            m.pos = m.phasm.blinkFrom + (m.phasm.blinkTo - m.phasm.blinkFrom) * (k * k * (3 - 2 * k))
            return true
        }
        let press = cmd.jump && !s.motion.jumpHeld && ready
        if press && m.phasm.blinkCool <= 0 {
            phasmBlink(s, m, crouch: cmd.crouch)
            return true
        }
        if press && m.clinging {
            phasmWallKick(s, m)
            return true
        }
        // Crouch while sprinting: a slide, as fast as it was going or faster.
        let speed = m.speed
        if cmd.crouch && !m.phasm.crouchHeld && ready && !m.phasm.attached && m.phasm.slideCool <= 0 && cmd.sprint
            && speed >= Mech.phasmSlideFrom && m.pos.y <= mechGround(m.pos) + 0.1 {
            let dir = float2(m.vel.x, m.vel.z) / Swift.max(speed, 1e-3)
            let v = Swift.max(speed, Mech.phasmSlideSpeed)
            m.vel = float3(dir.x * v, 0, dir.y * v)
            m.phasm.slideT = dt
            m.phasm.slideCool = Mech.phasmSlideCool
            m.phasm.normal = groundNormal(m.pos)
            m.phasm.heading = normalize(float3(dir.x, 0, dir.y))
            m.phasm.busy = true
            if !replayingPrediction { onSound?(.mechDash(m.pos + float3(0, 2, 0), own: s === player)) }
        }
        if m.phasm.slideT > 0 {
            phasmSlide(s, m, cmd: cmd, ready: ready, dt: dt)
            return true
        }
        let low = cmd.crouch && ready
        if low {
            m.phasm.insect = true
            if !m.phasm.attached {
                // On the ground: down onto its limbs where it stands.
                if m.pos.y <= mechGround(m.pos) + 0.1 {
                    m.phasm.attached = true
                    m.phasm.normal = groundNormal(m.pos)
                    m.phasm.heading = float3(-sin(m.legYaw), 0, -cos(m.legYaw))
                } else {
                    // Falling: it takes hold of whatever it falls against.
                    phasmFall(s, m, dt: dt)
                    return true
                }
            }
            phasmCrawl(s, m, cmd: cmd, ready: ready, dt: dt)
            return true
        }
        m.phasm.insect = false
        if m.phasm.attached {
            m.phasm.attached = false
            if m.phasm.normal.y >= 0.7 {
                // Up off its limbs onto its feet, facing the way it went.
                let h = m.phasm.heading
                if h.x * h.x + h.z * h.z > 0.01 { m.legYaw = atan2(-h.x, -h.z) }
                m.vel.y = 0
            } else {
                // Let go of a wall or a ceiling: it drops off it, clear of it.
                m.pos += m.phasm.normal * (m.spec.radius + 0.3)
                m.vel = m.phasm.normal * 2 + float3(0, Swift.min(m.vel.y, 0), 0)
                m.phasm.busy = true
            }
        }
        return false
    }

    /// The facing of the ground under a point: the land's, or straight up on something built.
    func groundNormal(_ p: float3) -> float3 {
        if let t = world.terrain, abs(t.height(p.x, p.z) - mechGround(p)) < 0.05 { return t.normal(p.x, p.z) }
        return float3(0, 1, 0)
    }

    /// Low on its six limbs, on whatever it holds: its pilot's input along the surface as they see it, and the surface
    /// followed round corners and over edges.
    private func phasmCrawl(_ s: Soldier, _ m: Mech, cmd: UserCmd, ready: Bool, dt: Float) {
        let n = m.phasm.normal
        // Where the pilot looks, laid along the surface; looking straight at it, up it (as the view's up is).
        let f = viewForward(yaw: m.yaw, pitch: m.pitch)
        let r = float3(cos(m.yaw), 0, -sin(m.yaw))
        let u = cross(r, f)
        let ft = f - n * dot(f, n), ut = u - n * dot(u, n)
        var ahead = ft
        let lf = length(ft)
        if lf < 0.5 { ahead = ft + ut * (0.5 - lf) * 2 }
        ahead = length(ahead) > 1e-4 ? normalize(ahead) : m.phasm.heading
        let across = normalize(cross(ahead, n))
        var wish = ahead * cmd.forward + across * cmd.strafe
        if length(wish) > 1 { wish = normalize(wish) }
        let target = wish * Mech.insectSpeed * (ready ? 1 : 0)
        var v = m.vel - n * dot(m.vel, n)
        let dv = target - v
        let most = Mech.insectAccel * dt
        v += length(dv) > most ? normalize(dv) * most : dv
        m.vel = v
        let speed = length(v)
        if speed > 0.2 {
            m.phasm.crept = true
            phasmSurfaceStep(m, m.vel * dt)
        }
        // The body turns to the way it goes.
        let along = m.vel - m.phasm.normal * dot(m.vel, m.phasm.normal)
        if length(along) > 0.5 {
            let want = normalize(along)
            m.phasm.heading = normalize(m.phasm.heading + (want - m.phasm.heading) * Swift.min(1, dt * 8))
        }
        m.phasm.heading = phasmTangent(m.phasm.heading, m.phasm.normal)
        if m.phasm.normal.y > 0.7 { m.legYaw = atan2(-m.phasm.heading.x, -m.phasm.heading.z) }
        // Its limbs step on as it goes (`phasmPose`): a full cycle for each `crawlStep` it goes, over the share of it
        // each foot is down.
        m.stride += length(along) * dt * Mech.crawlDuty / Mech.crawlStep * 2 * .pi
    }

    /// A direction laid along a surface: `v` with what goes into it taken out, or any direction along it if `v` goes
    /// straight into it.
    func phasmTangent(_ v: float3, _ n: float3) -> float3 {
        let t = v - n * dot(v, n)
        if length(t) > 1e-3 { return normalize(t) }
        let any = abs(n.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0)
        return normalize(any - n * dot(any, n))
    }

    /// Moves it along the surface it holds by `move`: onto whatever it walks into, along the surface as it bends, and
    /// round an edge onto the face beyond. Lets go if there is nothing to hold. Its velocity and heading turn with it.
    func phasmSurfaceStep(_ m: Mech, _ move: float3) {
        let total = length(move)
        guard total > 1e-5 else { return }
        let pieces = Swift.max(1, Int((total / 0.5).rounded(.up)))
        let piece = total / Float(pieces)
        var dir = move / total
        let h: Float = 1.2, front: Float = 2.0
        func turn(to n2: float3, at p: float3) {
            let n1 = m.phasm.normal
            let q = simd_quatf(from: n1, to: n2)
            dir = phasmTangent(q.act(dir), n2)
            m.vel = q.act(m.vel)
            m.phasm.heading = phasmTangent(q.act(m.phasm.heading), n2)
            if !replayingPrediction { m.visualOffset += m.pos - p }
            m.pos = p
            m.phasm.normal = n2
        }
        // A pitched roof is built of steps a hand high, and there are low things on flat ones, that its body has no room
        // close over or against: up onto what is there on its limbs, over them. Never into anything: what it comes
        // onto faces up, with the room of its body clear over it.
        func scramble() -> Bool {
            let n = m.phasm.normal
            var way = n.y > 0.7 ? dir : -n
            way.y = 0
            guard n.y > -0.3, length(way) > 0.2, n.y > 0.7 || dir.y > 0.2 else { return false }
            way = normalize(way)
            for ahead in n.y > 0.7 ? [piece, piece + 0.4, 1.2, 1.7, 2.2] : [Float(0.35), 0.8] {
                // (Across a gap no wider than its limbs span, with nothing standing in it.)
                if n.y > 0.7, ahead > 1, phasmCast(m.pos + float3(0, 1.6, 0), way, ahead + 1) != nil { return false }
                let q = m.pos + way * ahead + float3(0, 2.6, 0)
                guard let g = phasmCast(q, float3(0, -1, 0), 4.2), g.n.y > 0.7 else { continue }
                let at = q - float3(0, g.t, 0)
                guard at.y > m.pos.y - 1.3 || n.y > 0.7, phasmRoom(at, float3(0, 1, 0), over: true) else { continue }
                if dir.y > 0, let t = world.terrain, at.y > t.height(at.x, at.z) + Mech.phasmCeiling { return false }
                if dot(g.n, n) < 0.9999 {
                    turn(to: g.n, at: at)
                } else {
                    if !replayingPrediction { m.visualOffset += m.pos + way * piece - at }
                    m.pos = at
                }
                return true
            }
            return false
        }
        for _ in 0..<pieces {
            let n = m.phasm.normal
            // Something ahead to go up onto (a wall from the ground, a ceiling from a wall).
            if let a = phasmCast(m.pos + n * h, dir, piece + front), dot(a.n, n) < 0.7 {
                let at = m.pos + n * h + dir * a.t
                guard phasmRoom(at, a.n) else {
                    guard scramble() else { break }
                    continue
                }
                turn(to: a.n, at: at)
                continue
            }
            var next = m.pos + dir * piece
            // No higher than it may climb.
            if dir.y > 0, let t = world.terrain, next.y > t.height(next.x, next.z) + Mech.phasmCeiling { break }
            keepPhasmIn(m, &next)
            // Along the surface, as it bends.
            if var g = phasmCast(next + n * h, -n, h + 2.0) {
                var at = next + n * h - n * g.t
                if !phasmRoom(at, g.n) {
                    // Just past a lip lower than it is (a roof's parapet, a kerb) its body doesn't fit: over it, to
                    // where it does a little further on, if anywhere. Anything taller was met ahead, above.
                    var fit: (at: float3, g: (t: Float, n: float3))?
                    for extra in [Float(0.5), 1.0, 1.5, 2.0] {
                        let q = next + dir * extra
                        if let g2 = phasmCast(q + n * h, -n, h + 2.0), dot(g2.n, n) > 0.9, phasmRoom(q + n * h - n * g2.t, g2.n) {
                            fit = (q + n * h - n * g2.t, g2)
                            break
                        }
                    }
                    guard let f = fit else {
                        if scramble() { continue }
                        // A ledge or a sign's board along the wall it is on is under its belly.
                        guard abs(n.y) < 0.5, dot(g.n, n) > 0.9, g.t > h - 0.1, phasmRoom(at, g.n, over: true) else {
                            break
                        }
                        m.pos = at
                        continue
                    }
                    if !replayingPrediction { m.visualOffset += m.pos - f.at }
                    m.pos = f.at
                    at = f.at
                    g = f.g
                }
                if dot(g.n, n) < 0.9999 {
                    turn(to: g.n, at: at)
                } else {
                    m.pos = at
                }
                continue
            }
            // Over an edge: back round onto the face beyond it.
            if let w = phasmCast(next - n * 0.1, -dir, 3) {
                let at = next - n * 0.1 - dir * w.t
                guard phasmRoom(at, w.n) else {
                    guard scramble() else { break }
                    continue
                }
                turn(to: w.n, at: at)
                continue
            }
            // Nothing there to hold: it lets go.
            m.phasm.attached = false
            m.pos = next
            break
        }
    }

    /// The edge of the map, and Mech Royale's walls round its hex, hold it in as they do any mech.
    private func keepPhasmIn(_ m: Mech, _ p: inout float3) {
        let r = m.spec.radius
        if let k = world.keepIn {
            p.x = simd_clamp(p.x, k.min.x + r, k.max.x - r)
            p.z = simd_clamp(p.z, k.min.z + r, k.max.z - r)
        }
        if let hx = royale?.hexes { hexKeepMech(m, &p, hx) }
    }

    /// Falling (let go of a wall, kicked off one, out of a blink) with Crouch held: it takes hold of whatever it falls
    /// against, and onto the ground on its limbs.
    private func phasmFall(_ s: Soldier, _ m: Mech, dt: Float) {
        m.vel.y -= Body.gravity * dt
        let step = m.vel * dt
        let len = length(step)
        if len > 1e-4 && m.phasm.regrip <= 0 {
            let c = phasmCentre(m)
            let d = step / len
            if let h = phasmCast(c, d, len + m.spec.radius) {
                let at = c + d * h.t
                if phasmRoom(at, h.n) {
                    m.pos = at
                    m.phasm.normal = h.n
                    m.phasm.heading = phasmTangent(d, h.n)
                    m.phasm.attached = true
                    m.vel = m.vel - h.n * dot(m.vel, h.n)
                    return
                }
            }
        }
        var next = m.pos + step
        keepPhasmIn(m, &next)
        let g = mechGround(next)
        if next.y <= g {
            next.y = g
            m.vel.y = 0
            m.phasm.attached = true
            m.phasm.normal = groundNormal(next)
            m.phasm.heading = phasmTangent(float3(m.vel.x, 0, m.vel.z), m.phasm.normal)
        }
        // Not into a building on the way down.
        if mechBlocked(next, m.spec) && !mechBlocked(m.pos, m.spec) {
            next.x = m.pos.x
            next.z = m.pos.z
            m.vel.x = 0
            m.vel.z = 0
        }
        m.pos = next
    }

    /// The slide: low and flat on its limbs, fast, easing off as a soldier's slide does, steered a little. Into a wall
    /// with Crouch held, it goes up it; let go of Crouch, it stands; slow enough, it crawls on.
    private func phasmSlide(_ s: Soldier, _ m: Mech, cmd: UserCmd, ready: Bool, dt: Float) {
        m.phasm.slideT += dt
        m.phasm.busy = true
        var v = float2(m.vel.x, m.vel.z)
        let speed = length(v)
        if speed > 1e-3 {
            let drop = (Move.slideDrag + Move.slideFrictionFlat * speed) * dt
            v *= Swift.max(speed - drop, 0) / speed
        }
        // A little steering, as a soldier's slide has.
        let fwd = float2(-sin(m.yaw), -cos(m.yaw)), right = float2(cos(m.yaw), -sin(m.yaw))
        let wish = fwd * cmd.forward + right * cmd.strafe
        if length(wish) > 0.1 { v += normalize(wish) * Move.slideSteerAccel * dt * 2 }
        m.vel = float3(v.x, m.vel.y, v.y)
        let now = length(v)
        if now > 0.5 { m.phasm.heading = normalize(float3(v.x, 0, v.y)) }
        m.legYaw = atan2(-m.phasm.heading.x, -m.phasm.heading.z)
        m.stride += now * dt * 0.05
        // Into a wall, with Crouch still held: onto it.
        let c = m.pos + float3(0, 1.2, 0)
        let step = float3(v.x, 0, v.y) * dt
        if now > 0.5, cmd.crouch, let w = phasmCast(c, normalize(step), length(step) + 2.0), w.n.y < 0.7 {
            let at = c + normalize(step) * w.t
            if phasmRoom(at, w.n) {
                let q = simd_quatf(from: m.phasm.normal, to: w.n)
                m.pos = at
                m.phasm.normal = w.n
                m.phasm.heading = phasmTangent(q.act(m.phasm.heading), w.n)
                m.vel = phasmTangent(q.act(m.vel), w.n) * Swift.min(now, Mech.insectSpeed)
                m.phasm.slideT = 0
                m.phasm.insect = true
                m.phasm.attached = true
                return
            }
        }
        moveMech(m, dt: dt)
        m.phasm.normal = groundNormal(m.pos)
        if !cmd.crouch || !ready || now < Mech.insectSpeed {
            m.phasm.slideT = 0
            m.phasm.slideCool = Swift.max(m.phasm.slideCool, Mech.phasmSlideCool * 0.5)
            if cmd.crouch && ready {
                // Slowed to a crawl: on its limbs where it is.
                m.phasm.insect = true
                m.phasm.attached = true
                m.phasm.heading = phasmTangent(m.phasm.heading, m.phasm.normal)
            } else {
                m.phasm.attached = false
            }
        }
    }

    /// Jump, on a wall, while the blink comes back: kicked off it, away and up, to take hold again of whatever it meets
    /// (Crouch held) or to land on its feet.
    private func phasmWallKick(_ s: Soldier, _ m: Mech) {
        let n = m.phasm.normal
        m.pos += n * (m.spec.radius + 0.3)
        m.vel = n * Mech.wallKick + float3(0, Mech.wallKickUp, 0)
        m.phasm.attached = false
        m.phasm.regrip = Mech.regripTime
        m.phasm.busy = true
        if !replayingPrediction { onSound?(.mechDash(m.pos + n * 2, own: s === player)) }
    }

    /// Into a rift and out of another along the aim, `blinkReach` on or as far as is clear, keeping its momentum. With
    /// Crouch held it takes hold of what stopped it.
    private func phasmBlink(_ s: Soldier, _ m: Mech, crouch: Bool) {
        let d = viewForward(yaw: m.yaw, pitch: m.pitch)
        let c = phasmCentre(m)
        // The way, for a thin body: its middle and four rays round it.
        let side = normalize(cross(d, abs(d.y) > 0.95 ? float3(1, 0, 0) : float3(0, 1, 0)))
        let up = cross(side, d)
        var hit: (t: Float, n: float3)?
        for off in [float3.zero, side, -side, up, -up] {
            if let h = phasmCast(c + off * 0.9, d, m.blinkReach), h.t < (hit?.t ?? .greatestFiniteMagnitude) { hit = h }
        }
        // Its full reach with nothing in the way; else up to its own breadth short of what is.
        let reach = hit.map { Swift.max(0, $0.t - m.spec.radius) } ?? m.blinkReach
        var to: float3
        let from = m.pos
        if let h = hit, crouch, let on = phasmCast(c, d, m.blinkReach), phasmRoom(c + d * on.t, on.n) {
            // Onto what stopped it.
            to = c + d * on.t
            m.phasm.normal = on.n
            m.phasm.heading = phasmTangent(d, on.n)
            m.phasm.attached = true
            m.phasm.insect = true
            m.vel = m.vel - on.n * dot(m.vel, on.n)
            _ = h
        } else if crouch, m.clinging, let w = phasmCast(c + d * reach, -m.phasm.normal, 3.5), w.n.y < 0.7,
                  phasmRoom(c + d * reach - m.phasm.normal * w.t, w.n) {
            // Along the wall it holds, Crouch held: onto the wall again where it comes out.
            to = c + d * reach - m.phasm.normal * w.t
            m.phasm.normal = w.n
            m.phasm.heading = phasmTangent(d, w.n)
            m.phasm.attached = true
            m.phasm.insect = true
            m.vel = .zero
        } else {
            let out = c + d * reach
            to = out - (phasmCentre(m) - m.pos)
            if m.phasm.attached && m.phasm.normal.y < 0.7 {
                // Out from a wall, upright, to fall.
                to = out - float3(0, m.spec.hipHeight + m.spec.waist + 0.3 * Mech.size, 0)
            }
            to.y = Swift.max(to.y, mechGround(to + float3(0, 0.5, 0)))
            m.phasm.attached = crouch && to.y <= mechGround(to) + 0.1
            if !m.phasm.attached { m.phasm.insect = false }
            m.phasm.normal = m.phasm.attached ? groundNormal(to) : float3(0, 1, 0)
        }
        keepPhasmIn(m, &to)
        m.phasm.slideT = 0
        m.phasm.blinkFrom = from
        m.phasm.blinkTo = to
        m.phasm.blinkT = Mech.blinkTime
        m.phasm.blinkCool = m.blinkRest
        m.phasm.riftT = Mech.blinkTime + Mech.riftLinger
        m.phasm.busy = true
        m.phasm.stillT = 0
        if !replayingPrediction { onSound?(.phasmBlink(from + float3(0, 4, 0), to + float3(0, 4, 0), own: s === player)) }
    }

    // MARK: the cloak

    /// Its cloak, each step on the host: still long enough, it goes; crawling on, it stays gone; anything else brings it
    /// back. Crawling before it has gone counts as moving.
    func phasmCloakStep(_ m: Mech, dt: Float) {
        m.phasm.cloakWait = Swift.max(0, m.phasm.cloakWait - dt)
        if m.phasm.crept {
            if m.phasm.stillT >= m.cloakStill { m.phasm.stillAt = m.pos } else { m.phasm.busy = true }
            m.phasm.crept = false
        }
        let drifted = length(m.pos - m.phasm.stillAt) > Mech.phasmDrift
        if m.phasm.busy || drifted || m.phasm.cloakWait > 0 || m.phasm.blinkT > 0 || m.phasm.slideT > 0 || !m.landed || m.wrecked {
            m.phasm.stillT = 0
            m.phasm.stillAt = m.pos
        } else {
            m.phasm.stillT += dt
        }
        m.phasm.busy = false
        let hidden = m.phasm.stillT >= m.cloakStill && m.has(.cloak)
        let was = m.phasm.cloak
        m.phasm.cloak = hidden ? Swift.min(1, was + dt / Mech.phasmFadeOut) : Swift.max(0, was - dt / Mech.phasmFadeIn)
        if was == 0 && m.phasm.cloak > 0 { onSound?(.phasmCloak(m.pos + float3(0, 4, 0), on: true)) }
        if was >= 1 && m.phasm.cloak < 1 { onSound?(.phasmCloak(m.pos + float3(0, 4, 0), on: false)) }
    }

    /// Whether its pilot can't climb out now: on a wall, in a rift, sliding or in the air.
    func phasmHeld(_ m: Mech) -> Bool {
        m.isPhasm && (m.clinging || m.phasm.blinkT > 0 || m.phasm.slideT > 0 || m.pos.y > mechGround(m.pos) + 1)
    }

    /// Something gave it away (a shot, a throw): it starts being still over again.
    func phasmReveal(_ m: Mech) {
        m.phasm.busy = true
        m.phasm.stillT = 0
        m.phasm.stillAt = m.pos
    }

    /// Hit: seen at once, and no cloak again for a while.
    func phasmHit(_ m: Mech) {
        phasmReveal(m)
        m.phasm.cloakWait = Mech.phasmHitWait
    }

    // MARK: each step

    /// Its timers, piloted or not, on the host: the cloak, the pistol's reload, grenades coming back, the rifts.
    func phasmIdle(_ m: Mech, _ dt: Float) {
        phasmCloakStep(m, dt: dt)
        phasmTimers(m, dt)
        phasmEase(m, dt)
        if m.pilot == nil {
            m.phasm.throwT = 0
            if m.phasm.attached && m.phasm.normal.y < 0.7 {
                // Nobody holding on: it drops off the wall.
                m.phasm.attached = false
                m.pos += m.phasm.normal * (m.spec.radius + 0.3)
            }
            m.phasm.attached = m.phasm.attached && m.phasm.normal.y >= 0.7
            m.phasm.slideT = 0
            m.phasm.blinkT = 0
        }
    }

    /// What counts down the same on every Mac.
    func phasmTimers(_ m: Mech, _ dt: Float) {
        if m.phasm.reloadT > 0 {
            // A round at a time, each ready to fire the moment it is in. (A client waits for the host to say it is.)
            m.phasm.reloadT -= dt
            if role == .client {
                m.phasm.reloadT = Swift.max(m.phasm.reloadT, 0.001)
            } else if m.phasm.reloadT <= 0 {
                m.phasm.ammo += 1
                m.phasm.reloadT = m.phasm.ammo < m.pistolRounds ? m.phasm.reloadT + m.pistolRoundTime : 0
                if pilotedByPlayer(m) { onSound?(.dryFire) }
            }
        }
        // (Off the tide, a smaller cylinder than it had.)
        if role != .client && m.phasm.ammo >= m.pistolRounds {
            m.phasm.ammo = m.pistolRounds
            m.phasm.reloadT = 0
        }
        if m.phasm.clusters < m.clusterCarry {
            m.phasm.clusterT += dt
            if m.phasm.clusterT >= m.clusterEvery {
                m.phasm.clusterT = 0
                if role != .client { m.phasm.clusters += 1 }
            }
        } else {
            m.phasm.clusterT = 0
        }
        m.phasm.fireCool = Swift.max(0, m.phasm.fireCool - dt)
        m.phasm.throwCool = Swift.max(0, m.phasm.throwCool - dt)
        m.phasm.riftT = Swift.max(0, m.phasm.riftT - dt)
        m.phasm.kick = Swift.max(0, m.phasm.kick - dt * 5)
    }

    // MARK: weapons

    /// Its pilot's pistol and grenades: Fire shoots (again each `pistolInterval` while held), Reload reloads early (it
    /// goes on firing what is in the cylinder as it reloads),
    /// Grenade throws a cluster. Not from inside a rift. On the host.
    func phasmWeapons(_ s: Soldier, _ m: Mech, cmd: UserCmd, pose p: Mech.Pose, ready: Bool, dt: Float) {
        let free = ready && m.phasm.blinkT <= 0
        m.phasm.aiming = s.scoped
        // The swap key picks the pistol (1) or the shotgun (0); a moment to change over.
        if let slot = cmd.selectSlot, slot == 0 || slot == 1, ready, (slot == 1) != m.phasm.pistol {
            m.phasm.pistol = slot == 1
            m.phasm.fireCool = Swift.max(m.phasm.fireCool, Mech.gunSwap)
            if s === player { onSound?(.pickup) }
        }
        if cmd.reload && free && m.phasm.ammo < m.pistolRounds && m.phasm.reloadT <= 0 { phasmStartReload(s, m) }
        if cmd.fire && free && m.phasm.fireCool <= 0 {
            if m.phasm.ammo > 0 {
                // Out of the cloak: a sneak attack (the next shot isn't, the cloak gone and the stillness with it).
                let sneak = m.cloaked && m.phasm.stillT >= m.cloakStill
                m.phasm.ammo -= 1
                m.phasm.fireCool = Mech.pistolInterval
                m.phasm.kick = 1
                m.phasm.turn += 1
                phasmFire(s, m, p, sneak: sneak)
                phasmRecoil(m)
                phasmReveal(m)
                if m.phasm.reloadT > 0 {
                    // Fired as it reloads: it goes on reloading, the round going in begun again after the shot (so firing
                    // each round as it goes in is no faster than emptying a full cylinder and filling it).
                    m.phasm.reloadT = Mech.pistolInterval + m.pistolRoundTime
                } else if m.phasm.ammo == 0 {
                    phasmStartReload(s, m)
                }
            } else if m.phasm.reloadT <= 0 {
                phasmStartReload(s, m)
            }
        }
        m.firing = cmd.fire && free
        // A cluster grenade: thrown from the lower left hand, a moment after it is let go (its pilot winds it up and
        // aims on their own Mac: `grenadeAim`).
        if cmd.grenade && free && m.has(.cluster) && m.phasm.clusters > 0 && m.phasm.throwT <= 0 && m.phasm.throwCool <= 0 {
            m.phasm.throwT = Mech.clusterWindup
            phasmReveal(m)
            if s === player { onSound?(.grenadePin) }
        }
        if m.phasm.throwT > 0 {
            m.phasm.throwT -= dt
            if m.phasm.throwT <= 0 {
                m.phasm.throwT = 0
                m.phasm.throwCool = Mech.clusterGap
                m.phasm.clusters -= 1
                phasmThrow(s, m, pose(of: m))
                phasmReveal(m)
            }
        }
    }

    /// Which way a pellet from `muzzle` goes: anywhere evenly within `Mech.pelletSpread` round what the pilot aims at
    /// from the hip, `Mech.pelletAimed` of that down the sights. The pistol's slug: within `Mech.slugSpread` from the hip,
    /// dead on down the sights.
    func phasmShotDir(_ m: Mech, from muzzle: float3) -> float3 {
        let dir = normalize(mechAim(m) - muzzle)
        let side = normalize(cross(dir, abs(dir.y) > 0.98 ? float3(1, 0, 0) : float3(0, 1, 0)))
        let up = cross(side, dir)
        let spread = m.phasm.pistol ? (m.phasm.aiming ? 0 : Mech.slugSpread) : Mech.pelletSpread * (m.phasm.aiming ? Mech.pelletAimed : 1)
        let r = spread * sqrt(randf(0, 1))
        let a = randf(0, 2 * .pi)
        return normalize(dir + side * (r * cos(a)) + up * (r * sin(a)))
    }

    /// The big revolver's kick: shoved back the way the shot went. On its feet a shove that fades as it walks (synced,
    /// so a client steering it plays it on as the host does); in the air or a slide, straight into how it moves; holding
    /// a wall or a ceiling, it holds on.
    func phasmRecoil(_ m: Mech) {
        let st = m.phasm
        if st.attached && st.slideT <= 0 { return }
        let back = -viewForward(yaw: m.yaw, pitch: m.pitch)
        if st.slideT > 0 || st.blinkT > 0 || m.pos.y > mechGround(m.pos) + 1 {
            m.vel += back * Mech.pistolShove * Mech.pistolShoveAir
            return
        }
        let flat = normalize(float3(back.x, 0, back.z) + float3(0.0001, 0, 0))
        m.phasm.shove += flat * Mech.pistolShove
        m.vel += flat * Mech.pistolShove
    }

    /// Each step of its movement (on the host, and as a client plays its own on): the shove fades, and whether its pilot
    /// aims down the sights.
    func phasmShoveStep(_ s: Soldier, _ m: Mech, dt: Float) {
        m.phasm.aiming = s.scoped
        m.phasm.shove *= exp(-Mech.pistolShoveFade * dt)
        if length(m.phasm.shove) < 0.05 { m.phasm.shove = .zero }
    }

    private func phasmStartReload(_ s: Soldier, _ m: Mech) {
        m.phasm.reloadT = m.pistolRoundTime
        onSound?(.reload(own: s === player))
    }

    /// Where its shots start: the muzzle, unless what it aims at is nearer than that, or a wall is between (the barrel is
    /// as long as a house is wide): then as far back along it as it takes, so nothing is too close to hit and nothing is
    /// shot through a wall.
    func phasmShotFrom(_ m: Mech, _ p: Mech.Pose) -> float3 {
        let muzzle = m.phasmMuzzle(p)
        guard let gun = p.phasm?.gun else { return muzzle }
        let breech = gun.transformPoint(m.phasmOnGun(float3(Mech.phasmMuzzle.x, Mech.phasmMuzzle.y, -0.25 * Mech.size)))
        let length = simd_length(muzzle - breech), along = (muzzle - breech) / Swift.max(length, 0.01)
        let near = dot(mechAim(m) - breech, along) - 1.5
        let from = near < length ? breech + along * Swift.max(near, 0) : muzzle
        if world.lineOfSight(breech, from) { return from }
        let wall = world.shotCast(origin: breech, dir: along, maxT: length)?.t ?? 0
        return breech + along * Swift.max(wall - 0.3, 0)
    }

    private func phasmFire(_ s: Soldier, _ m: Mech, _ p: Mech.Pose, sneak: Bool) {
        let muzzle = phasmShotFrom(m, p)
        // A shotgun's load from a revolver: each pellet its own way, doing less the further it goes; one that strikes
        // someone on foot up close kills them (`hurtByMech`'s `lethal`); none gets into an enemy cleric's bubble. Out of
        // the cloak, four times it all.
        let power = (sneak ? m.sneakTimes : 1) * m.power(.cannon), whole = Mech.pistolVsMech * power
        if m.phasm.pistol {
            // The pistol: one slug, as far as SYLVARA's rifle reaches.
            let slug = whole * Mech.slugShare
            traceMechShot(s, m, from: muzzle, dir: phasmShotDir(m, from: muzzle), soldierDamage: slug, mechDamage: slug, weapon: Mech.pistolName,
                          maxT: Mech.slugRange, head: 1, shotKind: .fifty, falloff: Mech.sniperFalloff,
                          round: Mech.slugRound, power: power)
            onSound?(.shot(.fifty, muzzle, own: s === player))
            noiseEvents.append((muzzle, s.team, 0))
            return
        }
        let pellet = whole / Float(Mech.pellets)
        for _ in 0..<Mech.pellets {
            traceMechShot(s, m, from: muzzle, dir: phasmShotDir(m, from: muzzle), soldierDamage: pellet, mechDamage: pellet, weapon: Mech.shotgunName,
                          maxT: Mech.pistolRange, head: 1, shotKind: .fifty, falloff: Mech.pelletFalloff, lethalWithin: Mech.pelletNear,
                          round: Mech.pelletRound, power: power)
        }
        onSound?(.shot(.fifty, muzzle, own: s === player))
        noiseEvents.append((muzzle, s.team, 0))
    }

    /// A cluster grenade leaves the lower left hand: lobbed onto where the pilot aims if it reaches, else thrown as far
    /// as it goes that way.
    private func phasmThrow(_ s: Soldier, _ m: Mech, _ p: Mech.Pose) {
        let (start, vel) = clusterThrow(m, p)
        nextGrenadeId &+= 1
        thrownGrenades.append(ThrownGrenade(id: nextGrenadeId, owner: s.id, pos: start, vel: vel, fuse: GrenadeKind.cluster.fuse, kind: .cluster))
        onNetEvent?(.grenadeThrown(id: nextGrenadeId, owner: UInt8(clamping: s.id), pos: start, vel: vel, kind: .cluster))
        onSound?(.mechSwing(start, own: s === player))
    }

    /// Where one thrown now would leave its hand, and how fast.
    func clusterThrow(_ m: Mech, _ p: Mech.Pose) -> (start: float3, vel: float3) {
        var start = m.phasmHand(p, 2)
        let c = phasmCentre(m)
        if !world.lineOfSight(c, start) { start = c }
        let aim = mechAim(m)
        var vel = Game.lobVelocity(from: start, to: aim, speed: Mech.clusterSpeed)
        if length(aim - start) < 2 { vel = viewForward(yaw: m.yaw, pitch: m.pitch + 0.3) * Mech.clusterSpeed }
        vel += float3(m.vel.x, Swift.max(m.vel.y, 0), m.vel.z) * 0.3
        return (start, vel)
    }

    /// The canister splits: its bomblets fan out onto what it is coming at (`bombletThrows`). On the host.
    func clusterBurst(_ g: ThrownGrenade) {
        presentClusterPop(at: g.pos)
        onNetEvent?(.grenadeBlast(id: g.id, pos: g.pos, kind: .cluster))
        for vel in bombletThrows(g) {
            nextGrenadeId &+= 1
            thrownGrenades.append(ThrownGrenade(id: nextGrenadeId, owner: g.owner, pos: g.pos, vel: vel,
                                                fuse: GrenadeKind.bomblet.fuse, kind: .bomblet))
            onNetEvent?(.grenadeThrown(id: nextGrenadeId, owner: UInt8(clamping: g.owner), pos: g.pos, vel: vel, kind: .bomblet))
        }
    }

    /// What the split is seen and heard as, on the host and clients alike: a sharp pop and a puff.
    func presentClusterPop(at p: float3) {
        onSound?(.impact(p, metal: true))
        effects.addImpact(at: p, normal: float3(0, 1, 0), metal: true)
        effects.addLight(p, color: float3(8, 6, 4), radius: 4, life: 0.08)
    }

    /// A bomblet goes off: a blast bigger than a mech's rocket's (`presentBombletBlast`) that breaks what is round it as
    /// one does (walls holed, buildings brought down, cars set off), and kills or hurts soldiers and other squads' mechs
    /// out to `bombletRadius`. On the host.
    func bombletBlast(_ g: ThrownGrenade) {
        presentBombletBlast(at: g.pos, id: g.id)
        onNetEvent?(.grenadeBlast(id: g.id, pos: g.pos, kind: .bomblet))
        let owner = soldiers.first { $0.id == g.owner }
        blastDestruction(at: g.pos, wall: nil, kind: Mech.bombletBreaks, by: owner)
        guard let owner else { return }
        noiseEvents.append((g.pos, owner.team, 0))
        blastMechs(at: g.pos, by: owner, radius: Mech.bombletRadius, damage: Mech.bombletVsMech)
        let from = g.pos + float3(0, 0.15, 0)
        for v in soldiers where v.alive && v.mechID == nil && !v.kit.aboard && (v === owner || isEnemy(v, owner)) {
            let exposed = [v.chest, v.headCenter, v.pos + float3(0, 0.3, 0)].filter { world.lineOfSight(from, $0) }
            guard let d = exposed.map({ length($0 - from) }).min(), d < Mech.bombletRadius else { continue }
            var dmg = Mech.bombletDamage * pow(1 - d / Mech.bombletRadius, 1.2) * (v === owner ? 0.5 : 1)
            hurtByMech(v, &dmg, by: owner, weapon: Mech.clusterName, headshot: false)
        }
    }

    /// What a bomblet going off is seen and heard as, on the host and clients alike: a fireball bigger than a mech
    /// rocket's, earth and burning pieces thrown up, a ring of dust, black smoke left hanging, a wide scorch, here and
    /// there the ground left burning, and the shake of it out to 45 m. Every fourth booms (two dozen at once would take
    /// every voice there is, and one after another they roll like thunder anyway).
    func presentBombletBlast(at p: float3, id: UInt16) {
        if id % 4 == 0 { onSound?(.explosion(p)) }
        let under = world.raycast(origin: p + float3(0, 0.3, 0), dir: float3(0, -1, 0), maxT: 4)
        effects.addBombletBlast(at: p, ground: under?.position.y)
        if let g = under, g.t < 1.5 {
            effects.addScorch(at: g.position, normal: g.normal, size: 2.6)
            if id % 5 == 0 { effects.addFire(at: g.position + float3(0, 0.1, 0), size: 0.9, life: randf(6, 10)) }
        }
        // Blackening a wall it went off beside.
        if map.city != nil {
            var near: RayHit?
            for d in [float3(1, 0, 0), float3(-1, 0, 0), float3(0, 0, 1), float3(0, 0, -1)] {
                if let h = world.shotCast(origin: p + float3(0, 0.4, 0), dir: d, maxT: 1.5), h.t < (near?.t ?? .greatestFiniteMagnitude) { near = h }
            }
            if let h = near { effects.addScorch(at: h.position, normal: h.normal, size: 2.2) }
        }
        if let me = player, me.alive { shake = Swift.max(shake, 1.4 * saturate(1 - length(me.pos - p) / 45)) }
    }
}

extension Mech {
    // MARK: its body as posed

    /// Insect mode's stepping: how far each limb's step goes, and the share of the cycle it is down.
    static let crawlStep: Float = 2.6
    static let crawlDuty: Float = 0.6

    /// Each arm's shoulder on the torso, at the parts' size: upper left, upper right, lower left, lower right.
    static let phasmShoulders = [float3(-0.24, 0.66, 0.04), float3(0.24, 0.66, 0.04), float3(-0.2, 0.48, -0.02), float3(0.2, 0.48, -0.02)]
    static let phasmNeck = float3(0, 0.8, 0)
    static let phasmUpperArm: Float = 0.66 * size
    static let phasmForearm: Float = 0.62 * size
    /// From the wrist to the talons' tips (the claws), and from the gun hand's wrist to the grip; along the pistol from
    /// the grip to its muzzle (parts' size, `phasm_parts.json` has the drawn numbers).
    static let phasmClaw: Float = 0.18 * size
    static let phasmGripAt = float3(0, -0.1, -0.02) * size
    static let phasmMuzzle = float3(0, 0.375, -1.30) * size
    /// On the revolver (its own frame, at its grip): the rear sight, and where the other lower hand's wrist holds it,
    /// under the gun hand's fist. The head's eye, on the head; how far ahead of it the rear sight comes, aimed down.
    static let phasmSightRear = float3(0, 0.49, -0.085) * size
    static let phasmSupport = float3(-0.0509, -0.2168, 0.0905) * size
    static let phasmEye = float3(0, 0.2, -0.08) * size
    static let phasmSightFromEye: Float = 0.9 * size

    /// How much bigger than stock the pistol is at each mark: all of it over and ahead of the hand, about this point on
    /// it, the grip as it was (`Tools/build_mech_phasm_marks.py` has the same, `GUN_SIZE` and `GUN_PIVOT`).
    static let pistolSizes: [Float] = [1, 1.2, 1.45, 1.75, 2.1]
    static let phasmGunPivot = float3(0, 0.10, -0.06) * size
    var pistolSize: Float { Mech.pistolSizes[Swift.min(Swift.max(mark(.cannon), 0), Mech.pistolSizes.count - 1)] }
    /// Where a point on the stock pistol (over the hand) is on this one, in its own frame.
    func phasmOnGun(_ at: float3) -> float3 { Mech.phasmGunPivot + (at - Mech.phasmGunPivot) * pistolSize }

    /// The pistol's muzzle, as posed.
    func phasmMuzzle(_ p: Pose) -> float3 { (p.phasm?.gun ?? p.armR).transformPoint(phasmOnGun(Mech.phasmMuzzle)) }
    /// Where a hand is (0 upper left, 1 upper right, 2 lower left, 3 lower right): its wrist.
    func phasmHand(_ p: Pose, _ i: Int) -> float3 { p.phasm?.wrist[i] ?? p.armL.translation }
}

/// PHASM's own frames as posed, beyond the legs and the hull every mech has (`Mech.Pose.phasm`): its head and four
/// arms (upper left, upper right, lower left, lower right), and the pistol at its grip in the lower right hand.
struct PhasmPose {
    var head = float4x4.identity
    var upper = [float4x4](repeating: .identity, count: 4)
    var fore = [float4x4](repeating: .identity, count: 4)
    var shoulder = [float3](repeating: .zero, count: 4)
    var elbow = [float3](repeating: .zero, count: 4)
    var wrist = [float3](repeating: .zero, count: 4)
    var gun = float4x4.identity
    /// Which way each elbow bends (and each knee, down low), for easing between poses (`phasmBlend`).
    var pole = [float3](repeating: float3(0, -1, 0), count: 4)
    var legPole = [float3](repeating: float3(0, 0, -1), count: 2)
    /// In a blink's rift: not drawn, not hit.
    var hidden = false
}
