import Foundation
import Metal
import simd

/// The Water concept art behind the loading screens and the main menu: drawn by Grok Bot for the backstory
/// (`art/water-concept` in the Strike folder), picked for the game in its `game_picks.json` and imported into
/// `Assets/backdrops` by `Tools/import_backdrops.py`, whose `index.json` lists the menu's picture and the loading
/// screens' (each with a title and a caption from the backstory). The list is all the game goes by: new pictures come
/// in with the importer and a rebuild, and with a picture or the whole list missing the screens are drawn as before.
///
/// Pictures are loaded when first shown and only a few kept, as each is a few megabytes on the GPU.
enum Backdrops {
    struct Picture: Decodable, Equatable {
        var file: String
        var title: String
        var caption: String
    }
    private struct Index: Decodable {
        var menu: String?
        var loading: [Picture]
    }

    /// Whether the loading screens show the picture's title and caption along the bottom.
    static var showCaptions = true

    private static var index: Index? = {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("index.json")) else { return nil }
        return try? JSONDecoder().decode(Index.self, from: data)
    }()
    private static let folder = AssetPath.root.appendingPathComponent("backdrops")
    private static var kept: [(file: String, texture: MTLTexture)] = []
    private static var recent: [String] = []

    /// For the shots: another picture behind the menu.
    static var menuInstead: String?
    static var menu: String? { menuInstead ?? index?.menu }
    static var loading: [Picture] { index?.loading ?? [] }

    /// A loading screen's picture: any of them, never one of the last few shown. Nil with none in the assets.
    static func nextLoading() -> Picture? {
        let all = loading
        guard !all.isEmpty else { return nil }
        let fresh = all.filter { !recent.contains($0.file) }
        let pick = (fresh.isEmpty ? all : fresh).randomElement()!
        recent.append(pick.file)
        if recent.count > Swift.min(8, all.count / 2) { recent.removeFirst() }
        return pick
    }

    /// The picture in that file, loaded the first time (nil if it can't be).
    static func texture(_ file: String, device: MTLDevice) -> MTLTexture? {
        if let i = kept.firstIndex(where: { $0.file == file }) {
            let k = kept.remove(at: i)
            kept.append(k)
            return k.texture
        }
        guard let tex = Icons.picture(folder.appendingPathComponent(file), device: device)?.texture else { return nil }
        kept.append((file, tex))
        if kept.count > 3 { kept.removeFirst() }
        return tex
    }
}

extension UIBatch {
    /// A picture over the whole screen, scaled to fill it and cut to its shape, centred.
    func cover(_ texture: MTLTexture, tint: float4 = float4(1, 1, 1, 1)) {
        let W = size.x, H = size.y
        let pictureAspect = Float(texture.width) / Float(Swift.max(texture.height, 1)), screenAspect = W / Swift.max(H, 1)
        var u0: Float = 0, u1: Float = 1, v0: Float = 0, v1: Float = 1
        if screenAspect > pictureAspect {
            let keep = pictureAspect / screenAspect
            v0 = 0.5 - keep * 0.5; v1 = 0.5 + keep * 0.5
        } else {
            let keep = screenAspect / pictureAspect
            u0 = 0.5 - keep * 0.5; u1 = 0.5 + keep * 0.5
        }
        let a = (at: float2(0, 0), uv: float2(u0, v0)), b = (at: float2(W, 0), uv: float2(u1, v0))
        let c = (at: float2(W, H), uv: float2(u1, v1)), d = (at: float2(0, H), uv: float2(u0, v1))
        image(texture, triangles: [a, b, c, a, c, d], tint: tint, displayColours: true)
    }
}

/// The menus' colours, taken from Water's art: storm slate under the buttons (dark enough to read over the
/// backdrops), water blue for the main choice and whatever is picked, ice white for words, dust amber for small notes.
enum MenuPalette {
    /// A button at rest.
    static let slate = float4(0.055, 0.085, 0.115, 0.78)
    /// A button under the pointer.
    static let slateHover = float4(0.13, 0.22, 0.3, 0.9)
    /// The main choice, and whatever is picked: a toggle on, a slider's fill.
    static let water = float4(0.2, 0.56, 0.84, 0.96)
    /// The edge along a button under the pointer, and the picked one's top light.
    static let waterEdge = float4(0.55, 0.82, 1, 1)
    static let ice = float4(0.93, 0.97, 1, 1)
    static let amber = float4(0.94, 0.68, 0.32, 1)
}
