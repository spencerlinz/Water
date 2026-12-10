import CoreGraphics
import Foundation
import ImageIO
import Metal
import simd

/// The inventory's icons: one picture per thing carried (a box of rounds, a med pack, a gun), drawn by Grok Bot
/// (`art/inventory-icons`) and imported into `Assets/icons` by `Tools/import_icons.py`, with `index.json` listing each
/// one's size and whether it's a mask to be drawn in the thing's colour (a black silhouette) or a picture in its own.
///
/// All of them are loaded once, with mipmaps, when the first renderer starts. One not made yet is nil, and the caller
/// draws what it drew before icons (the name, the colour): a set half done works, and new icons come in with a rebuild.
final class Icons {
    struct Icon {
        let texture: MTLTexture
        /// Width over height.
        let aspect: Float
        /// A mask (white, its coverage in alpha), drawn in the colour of the thing it stands for.
        let tinted: Bool
    }

    static private(set) var shared: Icons?

    /// The game's name with SYLVARA beside it, turning from water, for the main menu (`Tools/make_logo.swift`): nil
    /// if it isn't in the assets, and the menu writes the name instead.
    static private(set) var logo: Icon?

    private var icons: [String: Icon] = [:]

    /// Loads them, once (the shots make a renderer per run).
    static func load(device: MTLDevice) {
        guard shared == nil else { return }
        shared = Icons(device: device, directory: AssetPath.root.appendingPathComponent("icons"))
        logo = picture(AssetPath.root.appendingPathComponent("logo/water_logo.png"), device: device, blackIsClear: true)
    }

    /// One picture on its own, with its mipmaps.
    /// `blackIsClear`: a picture made on black (the logo) has its black made see-through, as much as each pixel is
    /// dark, so it lies over whatever is behind it (the menu's backdrop) as it lay on black.
    static func picture(_ url: URL, device: MTLDevice, blackIsClear: Bool = false) -> Icon? {
        guard let tex = texture(url, device: device, blackIsClear: blackIsClear), let queue = device.makeCommandQueue(), let cb = queue.makeCommandBuffer(),
              let blit = cb.makeBlitCommandEncoder() else { return nil }
        blit.generateMipmaps(for: tex)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
        return Icon(texture: tex, aspect: Float(tex.width) / Float(Swift.max(tex.height, 1)), tinted: false)
    }

    /// For the shots: the icons in another folder (a test set kept out of the game's assets).
    static func load(device: MTLDevice, directory: URL) {
        shared = Icons(device: device, directory: directory)
    }

    private init(device: MTLDevice, directory: URL) {
        struct Entry: Decodable {
            var w: Int
            var h: Int
            var tint: Bool?
        }
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("index.json")),
              let index = try? JSONDecoder().decode([String: Entry].self, from: data), !index.isEmpty,
              let queue = device.makeCommandQueue(), let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return }
        for (name, e) in index {
            let url = directory.appendingPathComponent(name + ".png")
            guard let tex = Icons.texture(url, device: device) else { continue }
            blit.generateMipmaps(for: tex)
            icons[name] = Icon(texture: tex, aspect: Float(e.w) / Float(Swift.max(e.h, 1)), tinted: e.tint ?? false)
        }
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
    }

    func icon(_ name: String) -> Icon? { icons[name] }

    var count: Int { icons.count }

    /// A PNG as straight display colours multiplied by coverage (what `ui_icon_fs` expects), with room for mipmaps.
    private static func texture(_ url: URL, device: MTLDevice, blackIsClear: Bool = false) -> MTLTexture? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let w = img.width, h = img.height
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        if blackIsClear {
            // Colours stay as they are (they are already what shows over black); coverage is the brightest channel.
            for i in stride(from: 0, to: pixels.count, by: 4) {
                pixels[i + 3] = Swift.min(pixels[i + 3], Swift.max(pixels[i], pixels[i + 1], pixels[i + 2]))
            }
        }
        let levels = Int(log2(Double(Swift.max(w, h)))) + 1
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
        d.mipmapLevelCount = levels
        d.usage = .shaderRead
        guard let tex = device.makeTexture(descriptor: d) else { return nil }
        tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w * 4)
        return tex
    }
}

extension UIBatch {
    /// An icon fitted inside a box, kept to its shape and centred; a mask is drawn in `color`. False if that icon isn't
    /// made yet, for the caller to draw its stand-in.
    @discardableResult
    func icon(_ name: String, _ x: Float, _ y: Float, _ w: Float, _ h: Float, color: float4 = float4(1, 1, 1, 1), alpha: Float = 1) -> Bool {
        guard let ic = Icons.shared?.icon(name) else { return false }
        var iw = w, ih = w / ic.aspect
        if ih > h {
            ih = h
            iw = h * ic.aspect
        }
        let tint = ic.tinted ? float4(color.x, color.y, color.z, color.w * alpha) : float4(1, 1, 1, alpha)
        icon(ic.texture, x + (w - iw) * 0.5, y + (h - ih) * 0.5, iw, ih, tint: tint)
        return true
    }

    /// Whether an icon is made, for laying out around it.
    func hasIcon(_ name: String) -> Bool { Icons.shared?.icon(name) != nil }
}
