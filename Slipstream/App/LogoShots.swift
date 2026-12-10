import Foundation
import Metal
import simd

/// The pictures the logo and the app icon are made from, rendered from the game as it is (`Tools/make_logo.swift` puts
/// them together).
///
/// `--logo-shots <dir>`: on Congress Avenue, a mech walking at a camera down on the road, looking up at it between the
/// towers. For each framing, `<name>.png` as the game draws it, and `<name>_bare.png` the same instant with the mech
/// and its pilot gone, so the two differ only where the mech is: what it is cut out by.
enum LogoShots {
    struct Framing {
        var name: String
        var width: Int
        var height: Int
        /// How far ahead of the mech the camera stands, and how high; how far off the avenue's middle.
        var distance: Float
        var height0: Float
        var side: Float = 0
        /// What it looks at, as a height up the mech, and the field of view.
        var lookUp: Float
        var fov: Float
        var roll: Float = 0
        /// Seconds of walking before the picture, to catch the stride.
        var walk: Float = 1.6
        var bare = true
    }

    /// The icon's (square, the mech filling it) and the logo's (wide, the mech whole, to be cut out). Others to choose
    /// between can go in beside them.
    static let framings: [Framing] = [
        Framing(name: "icon_a", width: 2048, height: 2048, distance: 15, height0: 0.5, lookUp: 9.5, fov: 70, bare: false),
        Framing(name: "wide_a", width: 3072, height: 1536, distance: 17, height0: 0.6, lookUp: 9, fov: 58),
    ]

    /// `--logo-pose <file>`: SYLVARA standing still on the avenue as the game poses it, for the logo and icon
    /// (`Tools/blender/water_logo.py`): each part's frame in game metres, Y up, facing -Z, the point under its hips at
    /// the origin, column by column; and the scale the parts are drawn at.
    static func pose(to path: String) -> Bool {
        guard let st = TrailerStage() else {
            print("logo: no Metal device")
            return false
        }
        st.clear()
        let at = st.at(0, -55)
        st.game.mechSerial += 1
        let m = Mech(id: st.game.mechSerial, owner: st.cast(0).id, squad: 0, at: at, yaw: 0, kind: .sylvara)
        m.health = m.maxHealth
        m.pos.y = st.game.mechGround(float3(at.x, st.ground(at) + 1, at.z))
        m.dropT = 0
        st.game.mechs.append(m)
        for _ in 0..<240 { st.step(1 / 60) }
        let p = st.game.pose(of: m)
        let base = m.shownPos
        func frame(_ x: float4x4) -> [Float] {
            var x = x
            x.columns.3 -= float4(base, 0)
            return [x.columns.0, x.columns.1, x.columns.2, x.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] }
        }
        let frames: [String: [Float]] = [
            "pelvis": frame(p.pelvis), "torso": frame(p.torso), "arm_rifle": frame(p.armR), "arm_left": frame(p.armL),
            "thigh_L": frame(p.thigh[0]), "thigh_R": frame(p.thigh[1]), "shin_L": frame(p.shin[0]), "shin_R": frame(p.shin[1]),
            "foot_L": frame(p.foot[0]), "foot_R": frame(p.foot[1]), "wing_r": frame(p.wing[0]), "wing_l": frame(p.wing[1]),
        ]
        let ground = st.game.mechGround(base) - base.y
        guard let data = try? JSONSerialization.data(withJSONObject: ["size": Mech.size, "ground": ground, "frames": frames], options: [.prettyPrinted, .sortedKeys]),
              (try? data.write(to: URL(fileURLWithPath: path))) != nil else {
            print("logo: couldn't write \(path)")
            return false
        }
        print(String(format: "logo: SYLVARA's pose written to %@ (ground %.2f m under its base)", path, ground))
        return true
    }

    static func run(directory: String) {
        let out = URL(fileURLWithPath: directory)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        guard let st = TrailerStage() else {
            print("logo: no Metal device")
            return
        }
        let only = RoyaleSim.arg("--only").map { Set($0.split(separator: ",").map(String.init)) }
        for f in framings where only == nil || only!.contains(f.name) {
            shoot(st, f, out: out)
        }
    }

    private static func shoot(_ st: TrailerStage, _ f: Framing, out: URL) {
        st.shot = ShotInfo(name: "logo_" + f.name)
        st.clear()
        // The mech faces north, up the avenue toward the Capitol, with the sun on its face; the camera is ahead of it.
        let start = st.at(0, -55)
        let m = st.mech(at: start, yaw: 0, squad: 0, owner: st.cast(0).id)
        st.pilot(st.cast(0), m)
        var t: Float = 0
        while t < f.walk {
            var c = UserCmd(yaw: 0, pitch: -0.08)
            c.forward = 1
            st.commands[st.cast(0).id] = c
            st.step(1 / 60)
            st.presenter.buildFrame(st.frame, dt: 1 / 60)
            t += 1 / 60
        }
        let base = m.shownPos
        let eye = float3(base.x + f.side, st.ground(float3(base.x + f.side, base.y, base.z - f.distance)) + f.height0, base.z - f.distance)
        let target = base + float3(0, f.lookUp, 0)
        st.presenter.directedCamera = DirectedCamera(eye: eye, target: target, fov: f.fov, roll: f.roll)
        render(st, f, to: out.appendingPathComponent(f.name + ".png").path)
        print(String(format: "logo: %@ mech at (%.1f %.1f %.1f), eye (%.1f %.1f %.1f)", f.name, base.x, base.y, base.z, eye.x, eye.y, eye.z))
        guard f.bare else { return }
        // The same instant without it: nothing moves on, only the mech and its pilot go.
        st.game.mechs.removeAll()
        st.offstage(st.cast(0))
        render(st, f, to: out.appendingPathComponent(f.name + "_bare.png").path)
    }

    /// The frame, drawn until the city round the camera has all come in, then kept.
    private static func render(_ st: TrailerStage, _ f: Framing, to path: String) {
        st.presenter.buildFrame(st.frame, dt: 1e-4)
        var calm = 0
        for i in 0..<900 {
            st.renderer.ui.begin(size: float2(Float(f.width), Float(f.height)))
            if let cb = st.renderer.render(frame: st.frame, width: f.width, height: f.height) {
                cb.commit()
                cb.waitUntilCompleted()
            }
            if let ws = st.renderer.worldStream, !(ws.isSettled && ws.stats.fallbacks == 0) { calm = 0 } else { calm += 1 }
            if calm >= 4 { break }
            if i > 0 { Thread.sleep(forTimeInterval: 0.002) }
        }
        st.renderer.savePNG(to: path)
    }
}
