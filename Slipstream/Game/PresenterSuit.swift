import Foundation
import Metal
import simd

/// The anti-mech suit's drawn parts (`Tools/build_suit_kit.py`, read with `Assets/human/suit.json`): armour pieces each
/// carried by a joint of the body, made to fit each character; the thruster pack's nozzles; and the rocket pistol. Anything
/// not made yet is left out (the rocket pistol stands in with the heavy pistol), so the game runs before the art.
struct SuitLook {
    /// One piece of armour: its model, the joint that carries it, and where it sits in the body's bind space.
    struct Piece {
        var model: Model
        var joint: Int
        var place: float4x4
    }

    /// A gun in hand: its model, model space to weapon space (+X out of the muzzle, +Y up, the grip at the origin),
    /// its muzzle in weapon space, and how the right hand closes on its grip (the left takes the mirror of it).
    struct Gun {
        var model: Model
        var align: float4x4
        var muzzle: float3
        var hold: WeaponDef.Hold
    }

    /// A thruster nozzle: the joint it rides on, where it is and which way it fires, in the bind space.
    struct Nozzle {
        var joint: Int
        var point: float3
        var dir: float3
    }

    /// By character id, `custom` for made characters: the armour, the thrusters' nozzles, and the outfit's parts (by
    /// name) hidden under the suit.
    var pieces: [String: [Piece]] = [:]
    var nozzles: [String: [Nozzle]] = [:]
    var hides: [String: Set<String>] = [:]
    var rocketPistol: Gun
    /// The rocket pistol's rocket in flight, nose along +X, and how high its axis is above its base as loaded.
    var rocket: (model: Model, axis: Float, scale: Float)?
    /// The rocket pistol's drum: its model, and its axis as loaded in the pistol and in itself.
    var drum: (model: Model, inPistol: float3, inDrum: float3)?

    /// The fitting a character wears: their own, or a made character's.
    func fitting(_ character: String) -> String { pieces[character] != nil ? character : "custom" }

    static func load(_ models: ModelLibrary, rig: HumanRig, weaponModels: [Model]) -> SuitLook {
        let root = AssetPath.root
        func exists(_ name: String) -> Bool {
            FileManager.default.fileExists(atPath: root.appendingPathComponent("models/\(name)/\(name).gltf").path)
        }
        func vec(_ a: Any?) -> float3? {
            guard let n = a as? [NSNumber], n.count == 3 else { return nil }
            return float3(n[0].floatValue, n[1].floatValue, n[2].floatValue)
        }
        func joint(_ a: Any?) -> Int? { (a as? String).flatMap { rig.names.firstIndex(of: $0) } }
        // Stand-ins until the suit's own guns are made.
        func standIn(_ k: WeaponKind) -> Gun {
            let w = WeaponDef.def(k)
            return Gun(model: weaponModels[k.rawValue], align: w.align, muzzle: w.muzzle, hold: w.grip.right)
        }
        var look = SuitLook(rocketPistol: standIn(.heavyPistol))
        let file = root.appendingPathComponent("human/suit.json")
        let json = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        loadGuns(&look, json, models)

        // Armour, for each character: each piece names its model, the joint that carries it and where in the bind
        // space its base goes (the loader stands every model on the middle of its base). The thruster pack has its
        // nozzles too, and some of each outfit is hidden under it all.
        for (id, v) in json["characters"] as? [String: Any] ?? [:] {
            guard let pieces = v as? [String: Any] else { continue }
            var list: [Piece] = []
            for (key, value) in pieces {
                if key == "hide" {
                    let names = (value as? [[String: Any]] ?? []).compactMap { $0["object"] as? String }
                    look.hides[id] = Set(names)
                    continue
                }
                guard let p = value as? [String: Any], let name = p["model"] as? String, exists(name), let j = joint(p["joint"]) else { continue }
                list.append(Piece(model: models.model(name), joint: j, place: float4x4(translation: vec(p["place"]) ?? .zero)))
                if let points = p["nozzles"] as? [Any] {
                    let d = vec(p["nozzleDir"]) ?? float3(-0.3, -1, 0)
                    look.nozzles[id] = points.compactMap(vec).map { Nozzle(joint: j, point: $0, dir: normalize(d)) }
                }
            }
            look.pieces[id] = list
        }
        return look
    }

    /// The guns, the drum and the rocket: where Tools/build_suit_kit.py measured the grip, which way it runs and the
    /// muzzle, as loaded (suit.json may say otherwise). The hand's knuckles run up the grip and its fingers wrap round
    /// it, so the back of the hand lies along the gun. Made before the armour, so they are there without it.
    static func loadGuns(_ look: inout SuitLook, _ json: [String: Any], _ models: ModelLibrary) {
        func exists(_ name: String) -> Bool {
            FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/\(name)/\(name).gltf").path)
        }
        func vec(_ a: Any?) -> float3? {
            guard let n = a as? [NSNumber], n.count == 3 else { return nil }
            return float3(n[0].floatValue, n[1].floatValue, n[2].floatValue)
        }
        func gun(_ key: String, standIn: Gun, grip defaultGrip: float3, axis defaultAxis: float3, muzzle defaultMuzzle: float3,
                 shape: WeaponDef.HandShape) -> Gun {
            guard exists(key) else { return standIn }
            let g = json[key] as? [String: Any] ?? (json["guns"] as? [String: Any])?[key] as? [String: Any] ?? [:]
            let grip = vec(g["grip"]) ?? defaultGrip
            let up = normalize(vec(g["gripAxis"]) ?? defaultAxis)
            let muzzle = (vec(g["muzzle"]) ?? defaultMuzzle) - grip
            return Gun(model: models.model(key), align: float4x4(translation: -grip), muzzle: muzzle,
                       hold: WeaponDef.Hold(center: .zero, fingers: normalize(float3(up.y, -up.x, -0.06)), thumb: up, shape: shape))
        }
        look.rocketPistol = gun("rocket_pistol", standIn: look.rocketPistol, grip: float3(-0.188, 0.071, 0), axis: float3(0.2346, 0.9721, 0),
                                muzzle: float3(0.239, 0.265, 0), shape: .onThickGrip)
        // The rocket pistol's four-round drum turns a quarter round each shot, about its axis along +X.
        if exists("rocket_pistol"), exists("rocket_pistol_drum") {
            let d = json["rocket_pistol_drum"] as? [String: Any] ?? [:]
            let inPistol = vec(d["axisInPistol"]) ?? float3(-0.054, 0.218, 0), inDrum = vec(d["axisInDrum"]) ?? float3(0.003, 0.0865, 0)
            look.drum = (models.model("rocket_pistol_drum"), inPistol, inDrum)
        }
        if exists("suit_rocket") {
            let r = json["suit_rocket"] as? [String: Any] ?? [:]
            look.rocket = (models.model("suit_rocket"), (r["axisHeight"] as? NSNumber)?.floatValue ?? 0.0332, 1)
        }
    }
}

extension Presenter {
    // MARK: the camera

    /// Over the suit's right shoulder, from behind, pulled in where a wall is in the way: its view turns about the
    /// pivot the game aims from (`Game.suitPivot`), so the middle of the picture is where its guns converge.
    func suitCamera(_ v: Soldier, dt: Float, ownEyes: Bool = true) -> float3 {
        var pivot = game.suitPivot(v, at: v.pos + v.visualOffset)
        // Up a step or onto a ledge the view eases rather than jumps, as the first-person eye does.
        if let y = suitPivotY, abs(pivot.y - y) < 0.8, v.onGround {
            suitPivotY = y + (pivot.y - y) * (1 - exp(-18 * dt))
            pivot.y = suitPivotY!
        } else {
            suitPivotY = pivot.y
        }
        // Through their own eyes, never inside their own body: as far forward as the drawn head and its eyes (the pose
        // last drawn), which a crouch carries forward over the knees and down.
        if ownEyes {
            if v.anim.globals.count > rig.head {
                let head = rootMatrix(v).transformPoint(v.anim.globals[rig.head].translation)
                let ahead = float3(-sin(v.yaw), 0, -cos(v.yaw))
                let eyes = head + ahead * Suit.eyesAhead + float3(0, Suit.eyesUp, 0)
                let along = dot(eyes - pivot, ahead)
                if along > 0 { pivot += ahead * along }
                pivot.y = Swift.max(pivot.y, eyes.y - 0.04)
            }
            return pivot
        }
        let fwd = viewForward(yaw: v.yaw, pitch: v.pitch)
        // Watched over their shoulder: up and out to the right of their eyes (as far as the wall beside them lets it).
        let side = float3(cos(v.yaw), 0, -sin(v.yaw)) * Suit.watchSide + float3(0, Suit.watchLift, 0)
        if let h = game.world.raycast(origin: pivot, dir: normalize(side), maxT: length(side) + 0.25) {
            pivot += normalize(side) * Swift.max(h.t - 0.25, 0)
        } else {
            pivot += side
        }
        // Further back the faster they go.
        let want = Suit.cameraBack + 0.9 * saturate((length(v.vel) - 8) / 20)
        var back = want
        // Kept out of walls: the middle and a little box round it, so the near plane doesn't cut into one.
        let right = float3(cos(v.yaw), 0, -sin(v.yaw)), up = cross(right, fwd)
        for o in [float3.zero, right * 0.2, -right * 0.2, up * 0.15, -up * 0.15] {
            if let h = game.world.raycast(origin: pivot + o, dir: -fwd, maxT: want + 0.3) { back = Swift.min(back, Swift.max(h.t - 0.3, 0.3)) }
        }
        return pivot - fwd * back
    }

    /// What a suit's wearer is aiming at, from their eyes: the first thing in the way, never nearer than a few metres
    /// (the view would swing round right beside it), its distance eased so passing an edge doesn't jerk the view.
    func suitAimPoint(_ v: Soldier, dt: Float) -> float3 {
        let from = v.viewEye, dir = viewForward(yaw: v.yaw, pitch: v.pitch)
        var best = game.world.shotCast(origin: from, dir: dir, maxT: 200)?.t ?? 200
        for t in game.soldiers where t !== v && t.alive && t.mechID == nil && !t.kit.aboard {
            if let (d, _) = game.hitTest(t, origin: from, dir: dir, maxT: best) { best = d }
        }
        for m in game.mechs where m.landed {
            if let d = game.mechHit(m, origin: from, dir: dir, maxT: best) { best = d }
        }
        suitAimDistance = damp(suitAimDistance, Swift.max(best, 5), 14, dt)
        return from + dir * suitAimDistance
    }

    // MARK: the pose

    /// Both arms out with a gun each, the way they aim: their sidearm in the left fist, the rocket pistol in the right, both
    /// guns along the view and toed in a little so their lines meet ahead. Each gun is placed where the hand holding it
    /// ends up with the wrist straight, the forearm on the line the hand gives it and the elbow bent a little out and
    /// down, so nothing has to bend at the wrist to reach it. `kick` is how far into each gun's kick it is (the sidearm's,
    /// the rocket pistol's); a gun being loaded or drawn is dipped down out of the way. Gives back each gun's frame, weapon space to the body's own space.
    func holdSuitGuns(_ s: Soldier, kick kicks: (left: Float, right: Float), pose: inout Pose, globals g: inout [float4x4]) -> (left: float4x4, right: float4x4) {
        let a = rig
        let sidearm = WeaponDef.def(s.sidearm).grip.right, rocketPistol = suitLook.rocketPistol.hold
        // Loading: down over the first fifth of it and up over the last; drawn, up from below.
        func dipped(_ left: Float, of whole: Float) -> Float {
            guard left > 0, whole > 0 else { return 0 }
            let t = 1 - saturate(left / whole)
            return smoothstep(0, 0.2, t) * (1 - smoothstep(0.8, 1, t))
        }
        let raise = s.drawT > 0 ? saturate(s.drawT / Swift.max(s.weapon.drawTime, 0.01)) : 0
        let dips = (left: Swift.max(dipped(s.reloadT, of: s.reloadTime), raise), right: Swift.max(dipped(s.suitGuns.rocketReload, of: Suit.rocketReload), raise))
        var frames = (left: float4x4.identity, right: float4x4.identity)
        for left in [false, true] {
            let grip = left ? sidearm : rocketPistol
            let (upper, lower, hand, middle, index, pinky) = left ? (a.lArm, a.lFore, a.lHand, a.lMiddle, a.lIndex, a.lPinky)
                                                                  : (a.rArm, a.rFore, a.rHand, a.rMiddle, a.rIndex, a.rPinky)
            // Mirrored for the left hand: the same grip from the other side.
            let mirror = float3(1, 1, left ? -1 : 1)
            let fit = left ? fittedGrips[s.sidearm.rawValue]?.other : nil
            let hold = WeaponDef.Hold(center: grip.center * mirror, fingers: fit?.along ?? grip.fingers * mirror, thumb: fit?.thumb ?? grip.thumb * mirror, shape: grip.shape)
            // The gun's turn: along the aim, square (not toed in), and kicked up a moment after it fires (the sidearm's is
            // the smaller).
            let kick = left ? kicks.left * 0.14 : kicks.right * 0.3
            let turn = float4x4(rotationZ: s.pitch + kick - (left ? dips.left : dips.right) * Presenter.suitDip)
            let fingers = turn.transformDir(hold.fingers), thumb = turn.transformDir(hold.thumb)
            let forearm = a.straightForearm(hand: hand, middle: middle, index: index, pinky: pinky, fingers: fingers, thumbSide: thumb)
            let shoulder = g[upper].translation
            let upperLength = length(g[lower].translation - shoulder)
            let foreLength = length(g[hand].translation - g[lower].translation)
            // Each arm straight out ahead of its own shoulder along the aim, the guns a shoulder's width apart; the
            // elbow just off locked, pointing down.
            let ahead = turn.transformDir(float3(1, 0, 0))
            var bend = float3(0, -1, left ? -0.2 : 0.2)
            bend -= ahead * dot(bend, ahead)
            bend = length(bend) > 1e-4 ? normalize(bend) : float3(0, -1, 0)
            // (A touch below the aim, so the guns sit under the middle of the view rather than across it.)
            let under = turn.transformDir(float3(0, 1, 0))
            // The sidearm, a much smaller gun, is held up higher, or its wearer would see no more than its muzzle; crouched,
            // when their eyes come forward over it, higher still.
            let down = left ? -lerp(Presenter.suitSidearmUp.standing, Presenter.suitSidearmUp.crouched, s.crouch) : Presenter.suitArmsDown
            let reachDir = ahead * cos(down) - under * sin(down)
            var wrist = shoulder + reachDir * ((upperLength + foreLength) * Presenter.suitReach)
            // A shot pushes the hand back along the arm.
            wrist -= ahead * (left ? kicks.left * 0.025 : kicks.right * 0.05)
            _ = forearm
            let frame = float4x4(translation: wrist - turn.transformDir(fit?.wrist ?? hold.wrist(leftHand: left))) * turn
            a.solveTwoBone(upper: upper, lower: lower, end: hand, target: wrist, pole: bend, pose: &pose, globals: &g)
            a.orientHand(hand: hand, middle: middle, index: index, pinky: pinky, fingers: fingers, thumbSide: thumb, pose: &pose, globals: &g)
            for f in fit?.fingers ?? (left ? closedHand(hold.shape) : suitFist) { pose.q[f.joint] = f.q }
            a.globals(from: pose, into: &g)
            if left { frames.left = frame } else { frames.right = frame }
        }
        return frames
    }

    /// How far out the hands are held, of the arm's whole length: just short of locked.
    static let suitReach: Float = 0.95
    /// How far below the aim the arm with the rocket pistol points, in radians.
    static let suitArmsDown: Float = 0.12
    /// How far above the aim the arm with the sidearm points, in radians.
    static let suitSidearmUp: (standing: Float, crouched: Float) = (0.05, 0.16)
    /// How far down a gun being loaded or drawn is dipped, in radians.
    static let suitDip: Float = 0.7

    // MARK: its picture

    /// The anti-mech suit for its picture in the buy center: the player's own character in it, standing square behind
    /// both guns, turned `turn` from facing the camera, lit at full charge. The body, its armour and the guns are fitted
    /// together the way `showcaseFit` fits one model.
    func suitShowcase(turn: Float) -> (items: [DrawItem], skins: [SkinItem]) {
        let me = game.player
        let s = Soldier(id: me?.id ?? 0, name: "", team: me?.team ?? .attackers, isPlayer: false)
        s.give(me.flatMap { $0.hasSidearm ? $0.sidearm : nil } ?? .pistol)
        s.drawT = 0
        s.kit.suit = true
        s.suitGuns = SuitGuns()
        s.alive = true
        s.onGround = true
        s.pos = .zero
        s.yaw = .pi + turn
        s.pitch = -0.04
        // Settle into the stance before it is pictured, on a level floor (not the map's ground where it stands).
        posingForPicture = true
        for _ in 0..<30 { updatePose(s, dt: 1 / 30) }
        posingForPicture = false
        let root = rootMatrix(s)
        let baked = float4(0.04, 0.04, 0.04, 1)
        let scratch = RenderFrame()
        addSuit(scratch, s, root: root, baked: baked, isViewer: false, dt: 0)
        var skin = SkinItem(matrix: root, palette: s.anim.palette, outfit: outfit(for: s), baked: baked, dualQuaternion: true)
        skin.suit = true
        skin.suitHides = suitLook.hides[suitLook.fitting(characterID(of: s))] ?? []
        skin.suitGlow = 1
        // Its extent: every joint of the body, the soles at the floor, and every part and gun as drawn, turned the way
        // the picture looks at it.
        let r = float4x4(rotationX: 0.06)
        var low = float3(repeating: .greatestFiniteMagnitude), high = -low
        func take(_ q: float3) {
            low = simd_min(low, q)
            high = simd_max(high, q)
        }
        for g in s.anim.globals { take((r * root).transformPoint(g.translation)) }
        take(r.transformPoint(.zero))
        for item in scratch.items {
            let b = item.model.bounds
            for x in [b.min.x, b.max.x] {
                for y in [b.min.y, b.max.y] {
                    for z in [b.min.z, b.max.z] { take((r * item.matrix).transformPoint(float3(x, y, z))) }
                }
            }
        }
        // (A joint is inside the body: a little more all round for the flesh and the suit over it.)
        low -= float3(repeating: 0.06)
        high += float3(repeating: 0.06)
        let size = high - low
        let scale = Swift.min(0.9 / Swift.max(size.x, 0.001), 0.46 / Swift.max(size.y, 0.001))
        let fit = float4x4(scale: float3(repeating: scale)) * float4x4(translation: -(low + high) * 0.5) * r
        skin.matrix = fit * root
        let items = scratch.items.map { item -> DrawItem in
            var v = item
            v.matrix = fit * item.matrix
            return v
        }
        return (items, [skin])
    }

    // MARK: drawing

    /// The suit on a soldier: its armour, the pair or the katana, the thrusters, and the grapple's rope. (Any other gun is
    /// drawn as on anyone.)
    /// Suits standing empty (`Game.emptySuits`), each as a figure in the suit with nobody in it: down on one knee where it
    /// was left, powered down, its guns lowered. Kept from frame to frame so they settle into the pose once.
    func emptySuitStands() -> [Soldier] {
        var kept: [Int: Soldier] = [:]
        for e in game.emptySuits {
            let s = suitStands[e.id] ?? Soldier(id: Presenter.emptySuitIDBase + e.id, name: "", team: .attackers, isPlayer: false)
            s.pos = e.pos
            s.yaw = e.yaw
            s.pitch = -0.6
            s.vel = .zero
            s.alive = true
            s.onGround = true
            s.squad = -1
            s.kit.suit = true
            s.suitGuns = e.guns
            s.crouch = 1
            s.slot = 1
            kept[e.id] = s
        }
        suitStands = kept
        return Array(kept.values)
    }

    /// How brightly a suit's lights shine: with its battery, a little dimmer as it runs down, dark once it's flat. The
    /// host tells everyone everyone's battery, so enemies' suits dim too.
    static func suitGlow(_ s: Soldier) -> Float { saturate(s.suitGuns.battery) }

    func addSuit(_ f: RenderFrame, _ s: Soldier, root: float4x4, baked: float4, isViewer: Bool, dt: Float) {
        let look = suitLook
        let g = s.anim.globals
        guard g.count == rig.jointCount else { return }
        let right = float3(view: f.yaw, axis: 0, pitch: f.pitch), up = float3(view: f.yaw, axis: 1, pitch: f.pitch)
        func carried(_ j: Int) -> float4x4 { root * (g[j] * rig.invBind[j]) }
        let fit = look.fitting(characterID(of: s))
        // Its lights dim with its battery, on anyone's suit (`suitGlow`).
        let charge = Presenter.suitGlow(s)
        for p in look.pieces[fit] ?? [] {
            // Seen from inside the helmet, the helmet isn't drawn (`headless`).
            if headless == s.id && headJoints.contains(p.joint) { continue }
            var item = DrawItem(model: p.model, matrix: carried(p.joint) * p.place, baked: baked, visibleInScene: !isViewer)
            item.glow = 0.04 + 0.96 * charge
            f.items.append(item)
        }
        // The katana in both hands, with the guns put away; or the pair, out in the hands, unless the body is falling
        // in a skydive or knocked down. (An empty suit has only its own rocket pistol.)
        if s.alive && s.anim.katana != nil {
            addKatana(f, s, root: root, baked: baked, isViewer: isViewer)
        } else if s.alive && s.suitPair && s.anim.skyW < 0.5 && s.anim.downW < 0.5 {
            let w = WeaponDef.def(s.sidearm), mods = game.mods(of: s, firing: w), side = inHand(s, w)
            let sidearm = SuitLook.Gun(model: fitted(side.model, w, mods), align: side.align, muzzle: w.muzzle, hold: w.grip.right)
            let empty = s.id >= Presenter.emptySuitIDBase
            if !empty {
                let at = root * s.anim.suitGunL
                if let optic = opticItem(w, mods, at: at, baked: baked) { f.items.append(optic) }
                f.items += attachmentItems(w, mods, at: at, baked: baked)
                addGunLights(f, w, mods, at: at, eye: s.eye, aim: s.forward, firstPerson: false)
            }
            let pair = [(sidearm, s.anim.suitGunL, s.anim.muzzleFlash, Float(0.12)), (look.rocketPistol, s.anim.suitGunR, s.anim.rocketFlash, 0.2)]
            for (gun, frame, flash, size) in empty ? Array(pair.dropFirst()) : pair {
                let at = root * frame
                f.items.append(DrawItem(model: gun.model, matrix: at * gun.align, baked: baked, visibleInScene: !isViewer))
                if size > 0.15, let drum = look.drum {
                    // A quarter turn for each rocket gone from it, turning over quickly as one goes.
                    let turned = Float(Suit.rocketShots - s.suitGuns.rockets) * .pi / 2
                    if abs(turned - s.anim.drumTurn) > .pi { s.anim.drumTurn = turned }
                    s.anim.drumTurn += (turned - s.anim.drumTurn) * Swift.min(1, dt * 18)
                    let m = at * gun.align * float4x4(translation: drum.inPistol) * float4x4(rotationX: -s.anim.drumTurn) * float4x4(translation: -drum.inDrum)
                    f.items.append(DrawItem(model: drum.model, matrix: m, baked: baked, visibleInScene: !isViewer))
                }
                if flash > 0 {
                    let tip = at.transformPoint(gun.muzzle)
                    let shot: Float = ((f.time + flash) * 60).rounded()
                    f.fxLive.sharp.append(.star(tip, size * 1.7, float4(7, 4.5, 2.0, 0), seed: fract(shot * 0.618 + size)))
                    f.fxLive.sharp.append(.glow(tip, size * 1.9, float4(1.0, 0.6, 0.25, 0)))
                    f.lights.append(DynamicLight(position: tip, radius: size > 0.15 ? 9 : 6, color: float3(9, 6, 3)))
                }
            }
        }
        guard s.alive else { return }
        // The thrusters: a blue-white flame for a moment after a double jump, a faint glow the rest of the time (as faint
        // as the battery is low; none once it's flat).
        let burn = 1 - smoothstep(0.05, 0.4, s.motion.boostT)
        let nozzles = charge > 0 ? look.nozzles[fit] ?? Presenter.packNozzles(rig) : []
        for n in nozzles {
            let m = carried(n.joint)
            let at = m.transformPoint(n.point)
            let dir = normalize(m.transformDir(n.dir))
            addFlash(to: &f.particles, at: at, size: 0.045 + burn * 0.03, right: right, up: up, color: float4(0.3, 1.1, 1.6, 0) * (0.25 + 0.75 * charge))
            if burn > 0.01 {
                // A tight blue cone, hot white at the nozzle, thinning and dimming down its length: overlapping, so it
                // reads as one flame.
                for k in 0..<14 {
                    let t = Float(k) / 13
                    let hot = 1 - t
                    addFlash(to: &f.particles, at: at + dir * (0.03 + t * 0.6 * burn), size: (0.085 - t * 0.055) * (0.6 + 0.4 * burn), right: right, up: up,
                             color: float4(0.3 + 1.1 * hot * hot, 0.7 + 0.8 * hot, 1.6, 0) * burn * 0.45)
                }
                f.lights.append(DynamicLight(position: at + dir * 0.25, radius: 4 * burn, color: float3(1.5, 3, 5.5) * burn))
            }
        }
        // The grapple: a cable from the right forearm to the hook, glowing faintly cyan.
        if s.motion.hook != .none, let hook = s.motion.hook == .flying ? s.motion.hookAt : game.hookPoint(s) {
            let from = (root * g[rig.rFore]).transformPoint(float3.zero) * 0.35 + (root * g[rig.rHand]).transformPoint(float3.zero) * 0.65
            addRope(f, from: from, to: hook, baked: baked, slack: s.motion.hook == .flying)
        }
    }

    /// The suit on the first-person arms, holding any gun but the pair: its dark metal over them, and its gauntlets.
    func addSuitArms(_ f: RenderFrame, _ s: Soldier, skin: inout SkinItem, root: float4x4, globals g: [float4x4], rightOnly: Bool, baked: float4) {
        let fit = suitLook.fitting(characterID(of: s)), charge = Presenter.suitGlow(s)
        skin.suit = true
        skin.suitHides = suitLook.hides[fit] ?? []
        skin.suitGlow = charge
        for p in suitLook.pieces[fit] ?? [] where p.joint == rig.rFore || (p.joint == rig.lFore && !rightOnly) {
            var item = DrawItem(model: p.model, matrix: root * (g[p.joint] * rig.invBind[p.joint]) * p.place, baked: baked, castsShadow: false)
            item.glow = 0.04 + 0.96 * charge
            f.vmItems.append(item)
        }
    }

    /// Between the pair (seen through the drawn body's eyes) and any other gun (the usual first person), the eye is not
    /// quite in the same place: it eases from the one to the other rather than jumping.
    func easeSuitEye(_ v: Soldier, eye: inout float3, dt: Float) {
        let at = eye - v.pos
        if let last = suitEye, last.id == v.id, last.held != v.suitHeld, length(last.at - at) < 1 { suitEyeShift += last.at - at }
        if suitEye?.id != v.id { suitEyeShift = .zero }
        suitEye = (v.id, v.suitHeld, at)
        suitEyeShift *= exp(-14 * dt)
        eye += suitEyeShift
    }

    /// Where the thrusters are when the pack has no nozzles of its own yet: two on the upper back, firing down and back.
    static func packNozzles(_ rig: HumanRig) -> [SuitLook.Nozzle] {
        let back = rig.bindGlobal[rig.spine2].translation
        return [float3(-0.2, -0.08, -0.1), float3(-0.2, -0.08, 0.1)].map {
            SuitLook.Nozzle(joint: rig.spine2, point: back + $0, dir: normalize(float3(-0.35, -1, 0)))
        }
    }

    /// The grapple's cable, as a dark line with a cyan glow round it. Still going out, it sags a little.
    func addRope(_ f: RenderFrame, from a: float3, to b: float3, baked: float4, slack: Bool) {
        let d = b - a
        let len = length(d)
        guard len > 0.05 else { return }
        let eye = f.eye
        let pieces = Swift.max(1, Swift.min(24, Int(len / 2)))
        let sag = (slack ? 0.03 : 0.006) * len
        func point(_ t: Float) -> float3 { a + d * t - float3(0, sin(t * .pi) * sag, 0) }
        for k in 0..<pieces {
            let p0 = point(Float(k) / Float(pieces)), p1 = point(Float(k + 1) / Float(pieces))
            let seg = p1 - p0
            let l = length(seg)
            guard l > 1e-4 else { continue }
            let z = seg / l
            let x = normalize(cross(abs(z.y) > 0.95 ? float3(1, 0, 0) : float3(0, 1, 0), z))
            let y = cross(z, x)
            let w: Float = 0.026
            let m = float4x4(columns: (float4(x * w, 0), float4(y * w, 0), float4(z * l, 0), float4(p0, 1)))
            f.items.append(DrawItem(model: unitCube, matrix: m, baked: baked, tint: float4(0.05, 0.06, 0.07, 1), castsShadow: false))
            // The glow, a ribbon facing the camera, wider further off so it still reads as a line there.
            let away = length(eye - (p0 + p1) * 0.5)
            let side = normalize(cross(z, normalize(eye - (p0 + p1) * 0.5))) * (0.04 + away * 0.0025)
            let c = float4(0.25, 1.2, 1.6, 0)
            func v(_ p: float3, _ u: Float, _ vv: Float) -> ParticleVertex {
                ParticleVertex(px: p.x, py: p.y, pz: p.z, u: u, v: vv, mode: 1, r: c.x, g: c.y, b: c.z, a: c.w)
            }
            let q0 = v(p0 - side, 1, 0), q1 = v(p0 + side, 1, 1), q2 = v(p1 + side, 1, 1), q3 = v(p1 - side, 1, 0)
            f.particles.append(contentsOf: [q0, q1, q2, q0, q2, q3])
        }
        // The hook's own glint.
        addFlash(to: &f.particles, at: b, size: 0.1, right: float3(view: f.yaw, axis: 0, pitch: f.pitch), up: float3(view: f.yaw, axis: 1, pitch: f.pitch),
                 color: float4(0.6, 2.4, 3.5, 0))
    }
}
