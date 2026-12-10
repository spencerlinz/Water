// Makes Water's app icon and the main menu's logo from SYLVARA as Tools/blender/water_logo.py renders it: side on,
// on black, water from its feet and back turning into the solid mech toward the front, the rifle solid.
//
//   Slipstream.app/Contents/MacOS/Slipstream --logo-pose <renders>/pose.json
//   Blender -b -P Tools/blender/water_logo.py -- Assets/models <renders>/pose.json <renders>
//   swift Tools/make_logo.swift <renders> [<preview dir>]
//
// Run from the project root. The icon is `icon.png` in the macOS icon's rounded square, black; the small sizes are
// `close.png`, the hull and rifle. The logo is `logo.png` on a black ground that fades out at its edges, with WATER
// under the rifle. They go into the asset catalog and `Assets/logo/water_logo.png`.

import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("usage: swift Tools/make_logo.swift <renders dir> [<preview dir>]")
    exit(1)
}
let renders = URL(fileURLWithPath: args[1])
let preview = args.count >= 3 ? URL(fileURLWithPath: args[2]) : nil
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconSet = root.appendingPathComponent("Slipstream/AppAssets.xcassets/AppIcon.appiconset")
let logoDir = root.appendingPathComponent("Assets/logo")
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

// MARK: pictures

/// A picture as straight RGBA bytes, row 0 at the top.
struct Picture {
    var w: Int
    var h: Int
    var px: [UInt8]

    init(w: Int, h: Int) {
        self.w = w
        self.h = h
        px = [UInt8](repeating: 0, count: w * h * 4)
    }

    init?(_ url: URL) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        self.init(w: img.width, h: img.height)
        let (w, h) = (self.w, self.h)
        px.withUnsafeMutableBytes { buf in
            let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: sRGB,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
    }

    /// As a CGImage (the bytes taken as premultiplied).
    var image: CGImage {
        let data = CFDataCreate(nil, px, px.count)!
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: sRGB,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: CGDataProvider(data: data)!,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

func save(_ img: CGImage, _ url: URL) {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
}

/// A drawing surface `w` by `h`, y up as CoreGraphics has it.
func canvas(_ w: Int, _ h: Int) -> CGContext {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: sRGB,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    return ctx
}

func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: sRGB, components: [r, g, b, a])! }

/// A picture given more punch: a little brighter, more contrast and colour, as key art is graded from a game's frame.
func graded(_ img: CGImage, exposure: Double = 0.2, contrast: Double = 1.1, saturation: Double = 1.1) -> CGImage {
    let ci = CIImage(cgImage: img)
        .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: exposure])
        .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: contrast, kCIInputSaturationKey: saturation])
    let context = CIContext(options: [.workingColorSpace: sRGB, .outputColorSpace: sRGB])
    return context.createCGImage(ci, from: CGRect(x: 0, y: 0, width: img.width, height: img.height), format: .RGBA8, colorSpace: sRGB)!
}

/// The box round what is lit in a picture on black (brighter than `floor`), in pixels from the top left.
func lit(_ p: Picture, floor: Int = 14) -> CGRect {
    var x0 = p.w, y0 = p.h, x1 = 0, y1 = 0
    for y in 0..<p.h {
        for x in 0..<p.w {
            let i = (y * p.w + x) * 4
            guard max(p.px[i], max(p.px[i + 1], p.px[i + 2])) > floor else { continue }
            x0 = min(x0, x); x1 = max(x1, x)
            y0 = min(y0, y); y1 = max(y1, y)
        }
    }
    return CGRect(x: x0, y: y0, width: max(0, x1 - x0 + 1), height: max(0, y1 - y0 + 1))
}

// MARK: lettering

/// The outline of a line of capitals in a font, at the origin, `tracking` (of the size) between letters.
func lettering(_ text: String, font name: String, size: CGFloat, tracking: CGFloat = 0) -> CGPath {
    let font = CTFontCreateWithName(name as CFString, size, nil)
    let path = CGMutablePath()
    var x: CGFloat = 0
    for ch in text.unicodeScalars {
        var u = UniChar(ch.value), g: CGGlyph = 0
        CTFontGetGlyphsForCharacters(font, &u, &g, 1)
        var adv = CGSize.zero
        CTFontGetAdvancesForGlyphs(font, .horizontal, &g, &adv, 1)
        if let gp = CTFontCreatePathForGlyph(font, g, nil) { path.addPath(gp, transform: CGAffineTransform(translationX: x, y: 0)) }
        x += adv.width + tracking * size
    }
    return path
}

// MARK: the icon

/// The macOS icon's rounded square in a canvas `s` wide: 824 of 1024, its corners 185.
func iconShape(_ s: CGFloat) -> CGPath {
    let k = s / 1024
    return CGPath(roundedRect: CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k), cornerWidth: 185 * k, cornerHeight: 185 * k, transform: nil)
}

/// The icon `s` pixels across: the picture filling the square, `zoom` above 1 cropping in round `focus`.
func icon(_ picture: CGImage, size s: Int, zoom: CGFloat, focus: CGPoint) -> CGImage {
    let S = CGFloat(s)
    let ctx = canvas(s, s)
    let shape = iconShape(S)
    let box = shape.boundingBox
    // A soft shadow under it, as macOS's own icons have.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -S * 0.012), blur: S * 0.03, color: color(0, 0, 0, 0.45))
    ctx.addPath(shape)
    ctx.setFillColor(color(0, 0, 0))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    // The picture, filling the square, centred on `focus` (0 to 1 across it, 0 at the top) and zoomed in.
    let pw = CGFloat(picture.width), ph = CGFloat(picture.height)
    let fit = max(box.width / pw, box.height / ph) * zoom
    let dw = pw * fit, dh = ph * fit
    var dx = box.midX - focus.x * dw
    var dy = box.midY - (1 - focus.y) * dh
    // Kept over the whole square where it covers it; smaller, the black round it is the square's own.
    if dw >= box.width { dx = min(box.minX, max(box.maxX - dw, dx)) }
    if dh >= box.height { dy = min(box.minY, max(box.maxY - dh, dy)) }
    ctx.draw(picture, in: CGRect(x: dx, y: dy, width: dw, height: dh))
    // Darker toward the corners, a little, so the middle holds the eye.
    let glow = CGGradient(colorsSpace: sRGB, colors: [color(0, 0, 0, 0), color(0, 0, 0, 0.32)] as CFArray, locations: [0.55, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: box.midX, y: box.midY + box.height * 0.08), startRadius: 0,
                           endCenter: CGPoint(x: box.midX, y: box.midY + box.height * 0.08), endRadius: box.width * 0.78, options: [.drawsAfterEndLocation])
    ctx.restoreGState()

    // A thin light edge round it.
    ctx.addPath(shape)
    ctx.setStrokeColor(color(1, 1, 1, 0.16))
    ctx.setLineWidth(max(1, S * 0.004))
    ctx.strokePath()
    return ctx.makeImage()!
}

// MARK: the logo

/// The lockup: SYLVARA on the left, its rifle reaching out over WATER on the right, BATTLE ROYALE under it, all on
/// black that fades out toward the logo's edges, so it sits on whatever the menu shows behind.
func logo(_ render: Picture) -> CGImage {
    let W = 2400, H = 1000
    let Wf = CGFloat(W), Hf = CGFloat(H)

    // The mech and its reflection, as tall as the logo, toward the left.
    let b = lit(render)
    let s = Hf * 0.97 / b.height
    let mechRect = CGRect(x: Wf * 0.07 - b.minX * s, y: Hf * 0.015 - (CGFloat(render.h) - b.maxY) * s,
                          width: CGFloat(render.w) * s, height: CGFloat(render.h) * s)
    let layer = canvas(W, H)
    layer.setFillColor(color(0, 0, 0))
    layer.fill(CGRect(x: 0, y: 0, width: Wf, height: Hf))
    layer.draw(render.image, in: mechRect)
    // Gone to nothing at the edges, so there is no box round it on the menu: solid but for a soft band round the outside.
    let inset = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: CGRect(x: 110, y: 90, width: Wf - 220, height: Hf - 180))
        .clampedToExtent().cropped(to: CGRect(x: 110, y: 90, width: Wf - 220, height: Hf - 180))
    let soft = inset.composited(over: CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: CGRect(x: -200, y: -200, width: Wf + 400, height: Hf + 400)))
        .applyingGaussianBlur(sigma: 55).cropped(to: CGRect(x: 0, y: 0, width: Wf, height: Hf))
    let edge = CIContext(options: [.workingColorSpace: sRGB, .outputColorSpace: sRGB])
        .createCGImage(soft, from: CGRect(x: 0, y: 0, width: Wf, height: Hf), format: .RGBA8, colorSpace: sRGB)!
    let fade = canvas(W, H)
    fade.draw(edge, in: CGRect(x: 0, y: 0, width: Wf, height: Hf))
    let ctx = canvas(W, H)
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 0, width: Wf, height: Hf), mask: grey(fade.makeImage()!))
    ctx.draw(layer.makeImage()!, in: CGRect(x: 0, y: 0, width: Wf, height: Hf))
    ctx.restoreGState()

    // The name, under the rifle, to the right of the mech's water.
    let size: CGFloat = 300
    let name = lettering("WATER", font: "HelveticaNeue-CondensedBlack", size: size, tracking: 0.05)
    let nb = name.boundingBoxOfPath
    var place = CGAffineTransform(translationX: Wf * 0.665 - nb.midX, y: Hf * 0.31 - nb.minY)
    let letters = name.copy(using: &place)!
    let lb = letters.boundingBoxOfPath
    // Its reflection in the black water under it, faint and going.
    ctx.saveGState()
    var flip = CGAffineTransform(translationX: 0, y: 2 * lb.minY - 10).scaledBy(x: 1, y: -1)
    let mirrored = letters.copy(using: &flip)!
    ctx.addPath(mirrored)
    ctx.clip()
    let below = CGGradient(colorsSpace: sRGB, colors: [color(0.55, 0.72, 0.85, 0.22), color(0.55, 0.72, 0.85, 0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(below, start: CGPoint(x: 0, y: lb.minY - 10), end: CGPoint(x: 0, y: lb.minY - 10 - lb.height * 0.6), options: [])
    ctx.restoreGState()
    // Shadow and a dark edge.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: color(0, 0, 0, 0.8))
    ctx.addPath(letters)
    ctx.setLineWidth(12)
    ctx.setLineJoin(.round)
    ctx.setStrokeColor(color(0.02, 0.03, 0.04, 1))
    ctx.strokePath()
    ctx.restoreGState()
    // The fill: white at the top, going to the pale blue of the water at the foot.
    ctx.saveGState()
    ctx.addPath(letters)
    ctx.clip()
    let ice = CGGradient(colorsSpace: sRGB, colors: [color(1, 1, 1), color(0.93, 0.97, 1), color(0.58, 0.78, 0.92)] as CFArray,
                         locations: [0, 0.45, 1])!
    ctx.drawLinearGradient(ice, start: CGPoint(x: 0, y: lb.maxY), end: CGPoint(x: 0, y: lb.minY), options: [])
    ctx.restoreGState()

    // Under it, BATTLE ROYALE between two rules, in the water's blue.
    let blue = color(0.62, 0.84, 1, 1)
    let sub = lettering("BATTLE ROYALE", font: "HelveticaNeue-CondensedBold", size: 50, tracking: 0.32)
    let sb = sub.boundingBoxOfPath
    var subPlace = CGAffineTransform(translationX: lb.midX - sb.midX, y: lb.minY - 70 - sb.maxY)
    let subPath = sub.copy(using: &subPlace)!
    let spb = subPath.boundingBoxOfPath
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: color(0, 0, 0, 0.8))
    ctx.addPath(subPath)
    ctx.setFillColor(blue)
    ctx.fillPath()
    let ruleY = spb.midY - 2
    let ruleLen = max(40, lb.width * 0.5 - spb.width * 0.5 - 30)
    for x in [spb.minX - 28 - ruleLen, spb.maxX + 28] {
        let rule = CGGradient(colorsSpace: sRGB, colors: (x < spb.minX ? [color(0.62, 0.84, 1, 0), blue] : [blue, color(0.62, 0.84, 1, 0)]) as CFArray,
                              locations: [0, 1])!
        ctx.saveGState()
        ctx.clip(to: CGRect(x: x, y: ruleY, width: ruleLen, height: 4))
        ctx.drawLinearGradient(rule, start: CGPoint(x: x, y: 0), end: CGPoint(x: x + ruleLen, y: 0), options: [])
        ctx.restoreGState()
    }
    ctx.restoreGState()
    return ctx.makeImage()!
}

/// A greyscale mask from a picture's brightness, for `clip(to:mask:)`.
func grey(_ img: CGImage) -> CGImage {
    let g = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    g.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    return g.makeImage()!
}

/// A greyscale mask from a picture's alpha, for `clip(to:mask:)`.
func maskFromAlpha(_ img: CGImage) -> CGImage {
    let w = img.width, h = img.height
    let gray = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                         bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    gray.setFillColor(gray: 0, alpha: 1)
    gray.fill(CGRect(x: 0, y: 0, width: w, height: h))
    // The mask's alpha drawn as white over black.
    let a = canvas(w, h)
    a.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    a.setBlendMode(.sourceIn)
    a.setFillColor(color(1, 1, 1, 1))
    a.fill(CGRect(x: 0, y: 0, width: w, height: h))
    gray.draw(a.makeImage()!, in: CGRect(x: 0, y: 0, width: w, height: h))
    return gray.makeImage()!
}

// MARK: making them

guard let iconRender = Picture(renders.appendingPathComponent("icon.png")), let closeRender = Picture(renders.appendingPathComponent("close.png")),
      let logoRender = Picture(renders.appendingPathComponent("logo.png")) else {
    print("make_logo: icon.png, close.png and logo.png are needed in \(renders.path) (Tools/blender/water_logo.py)")
    exit(1)
}

let sizes: [(name: String, px: Int)] = [
    ("icon_16x16@1x", 16), ("icon_16x16@2x", 32), ("icon_32x32@1x", 32), ("icon_32x32@2x", 64),
    ("icon_128x128@1x", 128), ("icon_128x128@2x", 256), ("icon_256x256@1x", 256), ("icon_256x256@2x", 512),
    ("icon_512x512@1x", 512), ("icon_512x512@2x", 1024),
]
/// The icon at a size: small, the whole mech is too fine to read, so in close on its hull and rifle.
/// Large, the whole mech in the square with a little room round it, the wings' tips to the muzzle.
let whole = lit(iconRender, floor: 40)
let wholeZoom = min(0.9 * CGFloat(iconRender.w) / whole.width, 0.9 * CGFloat(iconRender.h) / whole.height)
let wholeFocus = CGPoint(x: whole.midX / CGFloat(iconRender.w), y: whole.midY / CGFloat(iconRender.h))
func iconAt(_ px: Int) -> CGImage {
    px <= 64 ? icon(closeRender.image, size: px, zoom: 1.0, focus: CGPoint(x: 0.5, y: 0.5))
        : icon(iconRender.image, size: px, zoom: wholeZoom, focus: wholeFocus)
}
for (name, px) in sizes {
    save(iconAt(px), iconSet.appendingPathComponent(name + ".png"))
}
print("make_logo: icon written to \(iconSet.path)")

let logoImage = logo(logoRender)
save(logoImage, logoDir.appendingPathComponent("water_logo.png"))
print("make_logo: logo written to \(logoDir.path)/water_logo.png")

if let preview {
    for px in [1024, 128, 64, 32] { save(iconAt(px), preview.appendingPathComponent("icon_\(px).png")) }
    // The logo over a dark backdrop, as the menu has it.
    let ctx = canvas(2400, 1000)
    ctx.setFillColor(color(0.16, 0.18, 0.2))
    ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1000))
    ctx.draw(logoImage, in: CGRect(x: 0, y: 0, width: 2400, height: 1000))
    save(ctx.makeImage()!, preview.appendingPathComponent("logo_on_dark.png"))
    print("make_logo: previews in \(preview.path)")
}
