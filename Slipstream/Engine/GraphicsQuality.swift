import Foundation
import Metal

/// The settings' one graphics slider, FASTER to BETTER QUALITY: five steps, each a set of the renderer's costliest
/// knobs. The top step is the game as it has always looked. Only how the picture is drawn changes: nothing here reaches
/// the simulation, collision or the network, so players on different steps play the same match. What hides a player
/// (grass, shrubs, buildings, their windows, smoke) is drawn the same on every step, so a lower one never sees more.
struct GraphicsQuality: Equatable {
    static let steps = 5
    static let top = steps - 1

    let step: Int
    /// Of the picture's width and height, the scene is drawn at this, then smoothed up to the screen (`fxaa_fs`); the
    /// HUD and the menus are always drawn at the screen's own size.
    let renderScale: Float
    /// Each of the sun's two shadow maps, texels a side.
    let shadowSize: Int
    /// How far the wide shadow cascade reaches on the big map, of the top step's (it fades out at its edge as ever).
    let shadowDistance: Float
    /// Screen-space ambient occlusion: the soft dark in corners and under things.
    let ambientOcclusion: Bool
    /// The distances at which trees go to their lighter mesh and then to a picture of themselves, of the top step's.
    let treeDetail: Float

    static func preset(_ step: Int) -> GraphicsQuality {
        let s = Swift.min(Swift.max(step, 0), top)
        switch s {
        case 0: return GraphicsQuality(step: 0, renderScale: 0.5, shadowSize: 2048, shadowDistance: 0.45, ambientOcclusion: false, treeDetail: 0.55)
        case 1: return GraphicsQuality(step: 1, renderScale: 0.62, shadowSize: 2048, shadowDistance: 0.6, ambientOcclusion: false, treeDetail: 0.7)
        case 2: return GraphicsQuality(step: 2, renderScale: 0.75, shadowSize: 2048, shadowDistance: 0.75, ambientOcclusion: true, treeDetail: 0.85)
        case 3: return GraphicsQuality(step: 3, renderScale: 0.87, shadowSize: 4096, shadowDistance: 0.9, ambientOcclusion: true, treeDetail: 1)
        default: return GraphicsQuality(step: top, renderScale: 1, shadowSize: 4096, shadowDistance: 1, ambientOcclusion: true, treeDetail: 1)
        }
    }

    static let best = preset(top)

    // MARK: the player's choice

    /// Where the player's choice is kept, with their other settings. Nothing is kept until they choose.
    static let key = "graphicsQuality"

    /// `--quality <0-4>`: the step an offscreen test or benchmark draws at (they draw at the top step otherwise).
    static let forced: Int? = {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--quality"), i + 1 < a.count, let n = Int(a[i + 1]), (0...top).contains(n) else { return nil }
        return n
    }()

    /// The step the player chose, or, until they have, the one this Mac starts at.
    static func saved(device: MTLDevice, defaults: UserDefaults = .standard) -> Int {
        if let n = defaults.object(forKey: key) as? Int, (0...top).contains(n) { return n }
        return defaultStep(gpuName: device.name)
    }

    static func save(_ step: Int, defaults: UserDefaults = .standard) {
        defaults.set(Swift.min(Swift.max(step, 0), top), forKey: key)
    }

    /// The first Apple silicon (the M1, M1 Pro and M1 Max) starts lower, by how much GPU it has; every other Mac at
    /// the top. (The M1 Ultra, two M1 Maxes, keeps the top.)
    static func defaultStep(gpuName: String) -> Int {
        let name = gpuName.trimmingCharacters(in: .whitespaces)
        switch name {
        case "Apple M1": return 1
        case "Apple M1 Pro": return 2
        case "Apple M1 Max": return 3
        default: return top
        }
    }
}
