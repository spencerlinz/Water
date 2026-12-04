import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// `--melee-shots <dir>`: the knife, rendered headless. The knife close up from each side; first-person frames across a
/// forehand and the backhand after it (and with a pistol and a grenade in the other hand), strung into strips; the same
/// pair of slashes seen from outside, from the side, the front and behind, as strips; close-ups of the knife hand from
/// outside and in first person; with only the knife, drawn from the hip, held ready and on guard (`bare_*`); and the kill feed with a knife
/// kill in it. Prints how the body moves over the two
/// slashes (shoulders, head, knees, feet) and how straight the knife hand's wrist is at every frame.
///
/// For tuning without a rebuild, `SLIPSTREAM_KNIFE_TUNE` may name a JSON file of slash keys and hold numbers
/// (`MeleeShots.tune`), and `SLIPSTREAM_ASSETS` the folder the knife's model is read from.
enum MeleeShots {
    static func run(directory: String) {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = Renderer(device: device) else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        tune()
        let map = GameMap(id: .saltline)
        let game = Game(map: map)
        let presenter = Presenter(game: game, renderer: renderer, staticItems: MapBuilder.buildGeometry(map: map, renderer: renderer))
        let hud = HUD(game: game)
        hud.inputName = { InputCode.label(ControlSettings().keyboardCode($0)) }
        let frame = RenderFrame()
        let rig = renderer.rig
        game.setupTeams(player: CharacterRoster.fallback, name: "You")
        game.startMatch()
        game.phase = .live
        game.phaseTime = 0
        game.playerAutopilot = false
        let me = game.player!
        guard let model = game.soldiers.first(where: { $0 !== me && $0.team == me.team }),
              let enemy = game.soldiers.first(where: { $0.team != me.team }) else { return }
        for s in game.soldiers where s !== me {
            s.brain = nil
            s.pos = float3(0, -50, 0)
        }
        let spot = float3(0, 0, 22)
        func ground(_ p: float3) -> float3 { float3(p.x, game.world.groundHeight(at: p + float3(0, 2, 0)), p.z) }
        func settle(_ frames: Int = 30, dt: Float = 1 / 60) { for _ in 0..<frames { presenter.buildFrame(frame, dt: dt) } }
        var saved: [String] = []
        func render(_ name: String, width: Int = 1920, height: Int = 1080, withHUD: Bool = false) -> String {
            renderer.ui.begin(size: float2(1600, 900))
            if withHUD { hud.draw(renderer.ui, dt: 1 / 60, cameraYaw: frame.yaw) }
            let path = "\(directory)/\(name).png"
            if let cb = renderer.render(frame: frame, width: width, height: height) {
                cb.commit()
                cb.waitUntilCompleted()
                renderer.savePNG(to: path)
            }
            saved.append(path)
            return path
        }
        func look(from eye: float3, at target: float3, fov: Float) {
            let d = normalize(target - eye)
            frame.eye = eye
            frame.yaw = atan2(-d.x, -d.z)
            frame.pitch = asin(d.y)
            frame.roll = 0
            frame.fovY = fov
        }

        // The knife on its own, close up -----------------------------------------------------------------
        do {
            me.pos = ground(spot)
            me.yaw = 0
            settle(5)
            let knife = renderer.models.model(Knife.model)
            let at = ground(spot + float3(0, 0, -3)) + float3(0, 1.2, 0)
            // The model stands centred on its own origin: the grip's middle and the guard are where its JSON says.
            let place = float4x4(translation: at)
            let grip = KnifeKit.gripPoint()
            let middle = float3(0, 0.031, 0)
            let views: [(String, float3, float3, Float)] = [
                ("knife_side_left", middle + float3(0, 0, 0.34), middle, 0.62),
                ("knife_side_right", middle + float3(0, 0, -0.34), middle, 0.62),
                ("knife_tip_quarter", float3(0.32, 0.16, 0.18), float3(0.08, 0.03, 0), 0.45),
                ("knife_spine_top", middle + float3(0, 0.34, 0.04), middle, 0.62),
                ("knife_grip_close", grip + float3(0.02, 0.05, 0.16), grip, 0.5),
                ("knife_guard_close", grip + float3(0.11, 0.03, 0.1), grip + float3(0.05, -0.005, 0), 0.45),
            ]
            for (name, offset, target, fov) in views {
                presenter.buildFrame(frame, dt: 1 / 60)
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                frame.items.append(DrawItem(model: knife, matrix: place, baked: float4(0.05, 0.05, 0.05, 1)))
                look(from: at + offset, at: at + target, fov: fov)
                _ = render(name, width: 1600, height: 900)
            }
        }

        // First person --------------------------------------------------------------------------------
        func fpStage(_ gun: WeaponKind) {
            me.alive = true
            me.give(gun)
            me.drawT = 0
            me.reloadT = 0
            me.grenadeInHand = 0
            me.pos = ground(spot)
            me.vel = .zero
            me.yaw = 0
            me.pitch = -0.05
            me.melee = MeleeState()
            enemy.alive = true
            enemy.pos = ground(spot + float3(0.15, 0, -1.6))
            enemy.yaw = .pi
            enemy.vel = .zero
            settle(40)
        }
        /// The slash pair as it plays: the forehand from 0, chained into the backhand at the forehand's chain point.
        func state(at t: Float) -> MeleeState {
            var first = MeleeState()
            first.t = t
            if t < first.chainTime { return first }
            var second = MeleeState(code: 3)
            second.t = t - first.chainTime
            return second
        }
        let pair = MeleeState().chainTime + MeleeState(code: 3).duration
        var wrists: [String] = []
        var upperInSight: [String] = []
        func leftWristBend(_ joints: [float4x4]) -> Float {
            let hand = rig.lHand, fore = rig.parents[hand]
            let rest = normalize(rig.bindGlobal[hand].translation - rig.bindGlobal[fore].translation)
            let neutral = (simd_quatf(joints[hand]) * simd_quatf(rig.bindGlobal[hand]).inverse).act(rest)
            let actual = normalize(joints[hand].translation - joints[fore].translation)
            return acos(simd_clamp(dot(neutral, actual), -1, 1)) * 180 / .pi
        }
        fpStage(WeaponDef.teamRifle(me.team))
        var fpFiles: [String] = []
        let fpTimes: [Float] = [0.02, 0.05, 0.08, 0.11, 0.13, 0.16, 0.2, 0.27, 0.31, 0.34, 0.36, 0.39, 0.45, 0.55, 0.62, 0.7]
        for (k, t) in fpTimes.enumerated() where t < pair {
            me.melee = state(at: t)
            presenter.buildFrame(frame, dt: 1 / 60)
            if let vm = presenter.viewModelHands {
                wrists.append(String(format: "%.2f s %.0f°", t, leftWristBend(vm.joints)))
                // The elbow and the middle of the upper arm, in the view: in sight if inside the arms' field of view.
                let cam = float4x4(translation: frame.eye) * float4x4(rotationY: frame.yaw) * float4x4(rotationX: frame.pitch)
                let toView = cam.inverse * vm.rig
                let half = tan(frame.vmFovY / 2)
                func inSight(_ p: float3) -> Bool {
                    let q = toView.transformPoint(p)
                    return q.z < -0.02 && abs(q.y) < -q.z * half && abs(q.x) < -q.z * half * 16 / 9
                }
                let elbow = vm.joints[rig.lFore].translation, shoulder = vm.joints[rig.lArm].translation
                if inSight(elbow) || inSight((elbow + shoulder) * 0.5) { upperInSight.append(String(format: "%.2f", t)) }
            }
            fpFiles.append(render(String(format: "fp_slash_%02d", k), withHUD: true))
        }
        print("first person, left wrist bend through the two slashes: " + wrists.joined(separator: ", "))
        print("first person, the knife arm's elbow or upper arm in sight at: " + (upperInSight.isEmpty ? "never" : upperInSight.joined(separator: ", ")))
        MoveShots.stitch(fpFiles, columns: 4, to: "\(directory)/fp_slash_strip.png")
        // A close look at the knife hand in first person, from the eye and from round it: the arms are where they are in the
        // world, so a camera moved round them sees the hand as the player has it.
        for (name, t) in [("strike", Float(0.13)), ("backhand", Float(0.36)), ("windup", Float(0.08))] {
            me.melee = state(at: t)
            for (k, turn) in [Float(0), 1.3, -1.3, 2.6].enumerated() {
                presenter.buildFrame(frame, dt: 1 / 60)
                guard let vm = presenter.viewModelHands else { continue }
                let joints = vm.joints
                let hand = (vm.rig * joints[rig.lHand]).translation + (vm.rig * joints[rig.lMiddle]).translation
                let middle = hand * 0.5
                let from = frame.eye - middle
                let around = simd_quatf(angle: turn, axis: float3(0, 1, 0)).act(from)
                let eye = middle + normalize(around) * 0.32
                look(from: eye, at: middle, fov: 0.6)
                frame.vmFovY = 0.6
                _ = render("fp_hand_\(name)_\(k)", width: 960, height: 720)
            }
        }
        for (name, gun, grenade) in [("fp_pistol", WeaponKind.pistol, false), ("fp_grenade_in_hand", WeaponKind.pistol, true)] {
            fpStage(gun)
            if grenade {
                me.grenades = 1
                me.grenadeInHand = 1
            }
            for (k, t) in [Float(0.13), 0.36].enumerated() {
                me.melee = state(at: t)
                presenter.buildFrame(frame, dt: 1 / 60)
                _ = render("\(name)_\(k)", withHUD: true)
            }
            me.grenadeInHand = 0
        }
        me.melee = MeleeState()

        // From outside: the body through the two slashes ---------------------------------------------------
        enemy.pos = float3(0, -50, 0)
        me.pos = ground(spot + float3(30, 0, 0))
        me.yaw = 0
        model.alive = true
        model.give(WeaponDef.teamRifle(model.team))
        model.drawT = 0
        model.pos = ground(spot)
        model.vel = .zero
        model.yaw = 0
        model.pitch = -0.05
        model.onGround = true
        model.melee = MeleeState()
        game.playerAutopilot = true
        settle(90)
        // Every frame of the pair at 60 a second: the shoulders' turn and tilt, the head's sway and turn, the knees, the
        // hips, the planted feet, and the knife wrist.
        var turn: [Float] = [], tilt: [Float] = [], head: [float3] = [], headYaw: [Float] = [], knees: [Float] = [], hips: [Float] = []
        var feet: [[float3]] = [], bends: [Float] = []
        var tt: Float = 0
        while tt < pair {
            model.melee = state(at: tt)
            presenter.buildFrame(frame, dt: 1 / 60)
            let g = model.anim.globals
            let line = g[rig.rArm].translation - g[rig.lArm].translation
            turn.append(atan2(line.x, line.z) * 180 / .pi)
            tilt.append(atan2(line.y, length(float2(line.x, line.z))) * 180 / .pi)
            head.append(g[rig.head].translation)
            // Which way the face points: from the middle of the skull to the eye, carried by the head.
            let carried = g[rig.head] * rig.invBind[rig.head]
            let ahead = carried.transformPoint(Presenter.rightEye) - carried.transformPoint(Presenter.skullCentre)
            headYaw.append(atan2(ahead.z, ahead.x) * 180 / .pi)
            for (up, leg, foot) in [(rig.lUp, rig.lLeg, rig.lFoot), (rig.rUp, rig.rLeg, rig.rFoot)] {
                let thigh = normalize(g[up].translation - g[leg].translation), shin = normalize(g[foot].translation - g[leg].translation)
                knees.append(acos(simd_clamp(dot(thigh, shin), -1, 1)) * 180 / .pi)
            }
            hips.append(g[rig.hips].translation.y)
            feet.append([g[rig.lFoot].translation, g[rig.rFoot].translation])
            if model.anim.knife != nil { bends.append(leftWristBend(g)) }
            tt += 1 / 60
        }
        func range(_ v: [Float]) -> Float { (v.max() ?? 0) - (v.min() ?? 0) }
        let slide = (0..<2).map { k in feet.map { length(float2($0[k].x, $0[k].z) - float2(feet[0][k].x, feet[0][k].z)) }.max() ?? 0 }
        print(String(format: "outside, over both slashes: the shoulders turn through %.0f° and tilt through %.0f°; the head moves %.1f cm side to side, %.1f forward and back, %.1f up and down, and turns through %.0f°",
                     range(turn), range(tilt), range(head.map(\.z)) * 100, range(head.map(\.x)) * 100, range(head.map(\.y)) * 100, range(headYaw)))
        print(String(format: "outside: the knees bend between %.0f° and %.0f° (locked straight in %.0f%% of frames), the hips dip %.1f cm; the feet slide %.1f and %.1f cm",
                     knees.min() ?? 0, knees.max() ?? 0, Float(knees.filter { $0 > 172 }.count) / Float(Swift.max(knees.count, 1)) * 100,
                     range(hips) * 100, slide[0] * 100, slide[1] * 100))
        print(String(format: "outside: the knife wrist bends %.0f° on average, %.0f° at most, over %d frames with the knife out",
                     bends.reduce(0, +) / Float(Swift.max(bends.count, 1)), bends.max() ?? 0, bends.count))
        // The strips: sixteen frames across the pair, from the side, the front quarter and behind.
        // The soldier faces -z: the camera at -z sees their front.
        let views: [(String, Float)] = [("side", .pi / 2), ("front", .pi - 0.5), ("back", 0.4)]
        for (view, side) in views {
            var files: [String] = []
            settle(30)
            for k in 0..<16 {
                let t = Float(k) / 15 * (pair - 0.02)
                model.melee = state(at: Swift.max(t, 0.005))
                presenter.buildFrame(frame, dt: 1 / 60)
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                let target = model.pos + float3(0, 1.0, 0)
                look(from: target + float3(sin(side) * 2.5, 0.25, cos(side) * 2.5), at: target, fov: 0.75)
                files.append(render(String(format: "tp_%@_%02d", view, k), width: 960, height: 720))
            }
            MoveShots.stitch(files, columns: 8, to: "\(directory)/tp_strip_\(view).png")
        }
        // The knife hand from outside, close: at the strike and on the backhand, from several sides.
        for (name, t) in [("strike", Float(0.13)), ("backhand", Float(0.36)), ("follow", Float(0.25))] {
            model.melee = state(at: t)
            settle(2)
            let root = presenter.rootMatrix(model)
            let hand = root.transformPoint(model.anim.globals[rig.lHand].translation)
            for (k, a) in [Float(0.2), 1.6, 3.0, 4.4].enumerated() {
                presenter.buildFrame(frame, dt: 0)
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                look(from: hand + float3(sin(a) * 0.55, 0.12, cos(a) * 0.55), at: hand, fov: 0.5)
                _ = render("tp_hand_\(name)_\(k)", width: 960, height: 720)
            }
        }
        model.melee = MeleeState()

        // Only the knife -----------------------------------------------------------------------------------
        // No gun at all: the knife held ready in the off hand and the other up on guard, in first person (still, walking,
        // through a slash pair, and the hand close up) and from outside (still from four sides, through the pair, walking,
        // and both hands close up), with the HUD's knife panel and dot. Prints how straight both wrists are.
        func bareStage(_ s: Soldier) {
            s.alive = true
            s.primary = nil
            s.hasSidearm = false
            s.mag = [0, 0, 0]
            s.reserve = [0, 0, 0]
            s.grenadeInHand = 0
            s.throwT = 0
            s.drawT = 0
            s.reloadT = 0
            s.scoped = false
            s.adsT = 0
            s.melee = MeleeState()
        }
        func rightWristBend(_ joints: [float4x4]) -> Float {
            let hand = rig.rHand, fore = rig.parents[hand]
            let rest = normalize(rig.bindGlobal[hand].translation - rig.bindGlobal[fore].translation)
            let neutral = (simd_quatf(joints[hand]) * simd_quatf(rig.bindGlobal[hand]).inverse).act(rest)
            let actual = normalize(joints[hand].translation - joints[fore].translation)
            return acos(simd_clamp(dot(neutral, actual), -1, 1)) * 180 / .pi
        }
        game.playerAutopilot = false
        model.pos = float3(0, -50, 0)
        bareStage(me)
        me.pos = ground(spot)
        me.vel = .zero
        me.yaw = 0
        me.pitch = -0.05
        enemy.alive = true
        enemy.pos = ground(spot + float3(0.6, 0, -2.4))
        enemy.yaw = .pi
        settle(40)
        let bareHUD = render("bare_fp_ready", withHUD: true)
        crop(bareHUD, CGRect(x: 1920 - 640, y: 1080 - 230, width: 640, height: 230), scale: 2, to: "\(directory)/bare_hud_close.png")
        crop(bareHUD, CGRect(x: 960 - 60, y: 540 - 60, width: 120, height: 120), scale: 3, to: "\(directory)/bare_crosshair_close.png")
        if let vm = presenter.viewModelHands {
            print(String(format: "only the knife, first person, held ready: knife wrist bent %.0f°", leftWristBend(vm.joints)))
        }
        var bareFiles: [String] = []
        var bareWrists: [String] = []
        for (k, t) in fpTimes.enumerated() where t < pair {
            me.melee = state(at: t)
            presenter.buildFrame(frame, dt: 1 / 60)
            if let vm = presenter.viewModelHands { bareWrists.append(String(format: "%.2f s %.0f°", t, leftWristBend(vm.joints))) }
            bareFiles.append(render(String(format: "bare_fp_slash_%02d", k), withHUD: true))
        }
        print("only the knife, first person, knife wrist through the two slashes: " + bareWrists.joined(separator: ", "))
        MoveShots.stitch(bareFiles, columns: 4, to: "\(directory)/bare_fp_strip.png")
        me.melee = MeleeState()
        for (k, t) in [Float(0), 0.13].enumerated() {
            me.melee = t > 0 ? state(at: t) : MeleeState()
            for (j, turn) in [Float(0), 1.3, -1.3].enumerated() {
                presenter.buildFrame(frame, dt: 1 / 60)
                guard let vm = presenter.viewModelHands else { continue }
                let hand = ((vm.rig * vm.joints[rig.lHand]).translation + (vm.rig * vm.joints[rig.lMiddle]).translation) * 0.5
                let around = simd_quatf(angle: turn, axis: float3(0, 1, 0)).act(frame.eye - hand)
                look(from: hand + normalize(around) * 0.32, at: hand, fov: 0.6)
                frame.vmFovY = 0.6
                _ = render("bare_fp_hand_\(k == 0 ? "ready" : "strike")_\(j)", width: 960, height: 720)
            }
        }
        me.melee = MeleeState()
        me.vel = float3(0, 0, -4)
        me.onGround = true
        var walking: [String] = []
        for k in 0..<4 {
            settle(9)
            walking.append(render("bare_fp_walk_\(k)", width: 960, height: 540))
        }
        MoveShots.stitch(walking, columns: 4, to: "\(directory)/bare_fp_walk_strip.png")
        me.vel = .zero
        settle(30)
        // Taken in hand: the knife drawn from the hip, in eight steps (`KnifeSlash.frame`'s `draw`).
        func drawn(_ s: Soldier, _ k: Int) {
            s.anim.knifeDraw = Swift.max(0, Float(k) / 7 - (1 / 60) / Knife.drawShown)
            presenter.buildFrame(frame, dt: 1 / 60)
        }
        var drawFP: [String] = []
        for k in 0..<8 {
            drawn(me, k)
            drawFP.append(render(String(format: "bare_fp_draw_%02d", k), width: 960, height: 540))
        }
        MoveShots.stitch(drawFP, columns: 4, to: "\(directory)/bare_fp_draw_strip.png")

        // From outside.
        enemy.pos = float3(0, -50, 0)
        me.pos = ground(spot + float3(30, 0, 0))
        bareStage(model)
        model.pos = ground(spot)
        model.vel = .zero
        model.yaw = 0
        model.pitch = -0.05
        model.onGround = true
        game.playerAutopilot = true
        settle(90)
        let g0 = model.anim.globals
        print(String(format: "only the knife, from outside, held ready: knife wrist bent %.0f°, guard wrist %.0f°", leftWristBend(g0), rightWristBend(g0)))
        var stills: [String] = []
        for (view, side) in [("front", Float.pi - 0.5), ("side_left", Float.pi / 2), ("back", 0.4), ("side_right", -Float.pi / 2)] {
            presenter.buildFrame(frame, dt: 1 / 60)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            let target = model.pos + float3(0, 1.0, 0)
            look(from: target + float3(sin(side) * 2.6, 0.3, cos(side) * 2.6), at: target, fov: 0.75)
            stills.append(render("bare_tp_ready_\(view)", width: 960, height: 720))
        }
        MoveShots.stitch(stills, columns: 4, to: "\(directory)/bare_tp_ready_strip.png")
        // The draw from outside: from the front quarter, then from the knife's side.
        var drawTP: [String] = []
        for (view, side) in [("front", Float.pi - 0.5), ("side", Float.pi / 2)] {
            for k in 0..<8 {
                drawn(model, k)
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                let target = model.pos + float3(0, 1.0, 0)
                look(from: target + float3(sin(side) * 2.6, 0.3, cos(side) * 2.6), at: target, fov: 0.75)
                drawTP.append(render(String(format: "bare_tp_draw_%@_%02d", view, k), width: 960, height: 720))
            }
        }
        MoveShots.stitch(drawTP, columns: 8, to: "\(directory)/bare_tp_draw_strip.png")
        settle(30)
        var bareTP: [String] = []
        for k in 0..<16 {
            let t = Float(k) / 15 * (pair - 0.02)
            model.melee = state(at: Swift.max(t, 0.005))
            presenter.buildFrame(frame, dt: 1 / 60)
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            let target = model.pos + float3(0, 1.0, 0)
            look(from: target + float3(sin(Float.pi - 0.5) * 2.5, 0.25, cos(Float.pi - 0.5) * 2.5), at: target, fov: 0.75)
            bareTP.append(render(String(format: "bare_tp_slash_%02d", k), width: 960, height: 720))
        }
        MoveShots.stitch(bareTP, columns: 8, to: "\(directory)/bare_tp_slash_strip.png")
        model.melee = MeleeState()
        // Walking on the spot, a full stride, from the front quarter: the arms, shoulders and head as it goes.
        model.vel = float3(0, 0, -1.8)
        settle(60)
        var walkTP: [String] = []
        var guardBends: [Float] = []
        for k in 0..<16 {
            settle(4)
            guardBends.append(rightWristBend(model.anim.globals))
            frame.vmItems.removeAll()
            frame.vmSkins.removeAll()
            let target = model.pos + float3(0, 1.0, 0)
            look(from: target + float3(sin(Float.pi - 0.7) * 2.8, 0.3, cos(Float.pi - 0.7) * 2.8), at: target, fov: 0.75)
            walkTP.append(render(String(format: "bare_tp_walk_%02d", k), width: 960, height: 720))
        }
        print(String(format: "only the knife, walking: guard wrist bent %.0f° to %.0f°", guardBends.min() ?? 0, guardBends.max() ?? 0))
        MoveShots.stitch(walkTP, columns: 8, to: "\(directory)/bare_tp_walk_strip.png")
        model.vel = .zero
        settle(30)
        for (name, joint) in [("knife", rig.lHand), ("guard", rig.rHand)] {
            let root = presenter.rootMatrix(model)
            let hand = root.transformPoint(model.anim.globals[joint].translation)
            for (k, a) in [Float(0.2), 1.6, 3.0, 4.4].enumerated() {
                presenter.buildFrame(frame, dt: 0)
                frame.vmItems.removeAll()
                frame.vmSkins.removeAll()
                look(from: hand + float3(sin(a) * 0.55, 0.12, cos(a) * 0.55), at: hand, fov: 0.5)
                _ = render("bare_tp_hand_\(name)_\(k)", width: 960, height: 720)
            }
        }
        model.give(WeaponDef.teamRifle(model.team))

        // The kill feed --------------------------------------------------------------------------------
        game.playerAutopilot = false
        me.pos = ground(spot)
        me.yaw = 0
        me.melee = MeleeState()
        game.killFeed = [KillEntry(killer: me.name, killerTeam: me.team, victim: enemy.name, victimTeam: enemy.team, weapon: WeaponDef.teamRifle(me.team) == .rifle ? "AKM RIFLE" : "M4 CARBINE", headshot: true),
                         KillEntry(killer: me.name, killerTeam: me.team, victim: model.name, victimTeam: model.team, weapon: Knife.name, headshot: false),
                         KillEntry(killer: enemy.name, killerTeam: enemy.team, victim: me.name, victimTeam: me.team, weapon: Knife.name, headshot: false)]
        settle(5)
        let feed = render("killfeed", withHUD: true)
        crop(feed, CGRect(x: 1920 - 760, y: 0, width: 760, height: 150), scale: 2, to: "\(directory)/killfeed_close.png")
        print("melee shots: \(saved.count) pictures in \(directory)")
    }

    /// Cuts a piece out of a PNG and blows it up.
    static func crop(_ path: String, _ rect: CGRect, scale: Int, to out: String) {
        guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil), let piece = img.cropping(to: rect) else { return }
        let w = piece.width * scale, h = piece.height * scale
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
        ctx.interpolationQuality = .none
        ctx.draw(piece, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let made = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL, "public.png" as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, made, nil)
        CGImageDestinationFinalize(dest)
    }

    /// Slash keys and hold numbers from `SLIPSTREAM_KNIFE_TUNE`, for trying changes without a rebuild. Keys are
    /// `[u, wrist x y z, roll in degrees, twist]`.
    static func tune() {
        guard let path = ProcessInfo.processInfo.environment["SLIPSTREAM_KNIFE_TUNE"], !path.isEmpty,
              let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        func floats(_ v: Any?) -> [Float]? { (v as? [NSNumber])?.map(\.floatValue) }
        func vec(_ v: Any?) -> float3? { floats(v).flatMap { $0.count == 3 ? float3($0[0], $0[1], $0[2]) : nil } }
        func key(_ f: [Float]) -> SlashKey? {
            guard f.count == 6 else { return nil }
            return SlashKey(u: f[0], wrist: float3(f[1], f[2], f[3]), roll: f[4], twist: f[5])
        }
        func keys(_ v: Any?) -> [SlashKey]? {
            guard let list = v as? [[NSNumber]] else { return nil }
            let out = list.compactMap { key($0.map(\.floatValue)) }
            return out.count == list.count && out.count >= 2 ? out : nil
        }
        if let k = keys(json["forehand"]) { KnifeSlash.forehand = k }
        if let k = keys(json["backhand"]) { KnifeSlash.backhand = k }
        if let f = floats(json["stow"]), let k = key(f) { KnifeSlash.stow = k }
        if let k = keys(json["viewForehand"]) { KnifeSlash.viewForehand = k }
        if let k = keys(json["viewBackhand"]) { KnifeSlash.viewBackhand = k }
        if let f = floats(json["viewStow"]), let k = key(f) { KnifeSlash.viewStow = k }
        if let v = vec(json["elbowPole"]) { KnifeSlash.elbowPole = v }
        if let f = floats(json["ready"]), let k = key(f) { KnifeSlash.ready = k }
        if let f = floats(json["viewReady"]), let k = key(f) { KnifeSlash.viewReady = k }
        if let v = vec(json["guardFist"]) { KnifeSlash.guardFist = v }
        if let v = vec(json["guardPole"]) { KnifeSlash.guardPole = v }
        if let v = vec(json["viewGuard"]) { KnifeSlash.viewGuard = v }
        if let v = (json["knifeBlade"] as? NSNumber)?.floatValue { KnifeSlash.knifeBlade = v }
        if let v = vec(json["viewGunDip"]) { KnifeSlash.viewGunDip = v }
        if let v = vec(json["viewGunTurn"]) { KnifeSlash.viewGunTurn = v }
        if let v = vec(json["bodyGunDip"]) { KnifeSlash.bodyGunDip = v }
        if let v = (json["bodyGunTilt"] as? NSNumber)?.floatValue { KnifeSlash.bodyGunTilt = v }
        if let h = json["hold"] as? [String: Any] {
            var hold = KnifeSlash.hold
            if let v = vec(h["index"]) { hold.shape.index = v }
            if let v = vec(h["fingers"]) { hold.shape.fingers = v }
            if let t = h["thumb"] as? [[NSNumber]], t.count == 3, let a = vec(t[0]), let b = vec(t[1]), let c = vec(t[2]) { hold.shape.thumb = (a, b, c) }
            if let v = (h["reach"] as? NSNumber)?.floatValue { hold.reach = v }
            if let v = (h["depth"] as? NSNumber)?.floatValue { hold.depth = v }
            if let v = (h["slant"] as? NSNumber)?.floatValue { hold.slant = v }
            KnifeSlash.hold = hold
        }
        print("knife: tuned from \(path)")
    }
}
