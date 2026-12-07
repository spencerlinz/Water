// Makes Slipstream's app icon and the main menu's logo from pictures rendered by the game itself.
//
//   Slipstream.app/Contents/MacOS/Slipstream --logo-shots <shots>
//   swift Tools/make_logo.swift <shots> [<preview dir>]
//
// Run from the project root. The icon is the mech on Congress Avenue looking down at the camera, between the towers
// (`icon_a.png`), in the macOS icon's rounded square; the small sizes are cropped in closer, to its hull. The logo is
// the same mech cut out of the sky (`wide_a.png` against `wide_a_bare.png`, the same instant without it), standing
// behind the name. They go into the asset catalog and `Assets/logo/slipstream_logo.png`.

import CoreGraphics
import CoreImage
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 2 else {
    print("usage: swift Tools/make_logo.swift <shots dir> [<preview dir>]")
    exit(1)
}
let shots = URL(fileURLWithPath: args[1])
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

// MARK: the cut-out

/// The mech alone, out of the picture with it and the one without: where they differ is the mech. The largest piece
/// that differs is kept (a little of the sky's glow round it changes too, and goes), holes in it are filled, and the
/// colour at its edges has the sky behind taken back out.
func cutOut(_ with: Picture, _ bare: Picture) -> Picture {
    let w = with.w, h = with.h
    var alpha = [Float](repeating: 0, count: w * h)
    for i in 0..<(w * h) {
        var d: Float = 0
        for c in 0..<3 { d = max(d, abs(Float(with.px[i * 4 + c]) - Float(bare.px[i * 4 + c])) / 255) }
        alpha[i] = smoothstep(0.035, 0.11, d)
    }
    // On a coarse grid: what is solidly mech, its largest piece, and that piece's holes.
    let k = 4, gw = w / k, gh = h / k
    var solid = [Bool](repeating: false, count: gw * gh)
    for gy in 0..<gh {
        for gx in 0..<gw {
            var s: Float = 0
            for y in 0..<k { for x in 0..<k { s += alpha[(gy * k + y) * w + gx * k + x] } }
            solid[gy * gw + gx] = s / Float(k * k) > 0.5
        }
    }
    var label = [Int](repeating: -1, count: gw * gh)
    var sizes: [Int] = []
    for start in 0..<(gw * gh) where solid[start] && label[start] < 0 {
        let id = sizes.count
        var stack = [start], n = 0
        label[start] = id
        while let c = stack.popLast() {
            n += 1
            let cx = c % gw, cy = c / gw
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let x = cx + dx, y = cy + dy
                guard x >= 0, y >= 0, x < gw, y < gh else { continue }
                let j = y * gw + x
                if solid[j] && label[j] < 0 {
                    label[j] = id
                    stack.append(j)
                }
            }
        }
        sizes.append(n)
    }
    guard let biggest = sizes.indices.max(by: { sizes[$0] < sizes[$1] }) else { return Picture(w: w, h: h) }
    var keep = label.map { $0 == biggest }
    // Holes: whatever isn't the mech and can't be reached from the picture's edge without crossing it.
    var outside = [Bool](repeating: false, count: gw * gh)
    var stack: [Int] = []
    for x in 0..<gw { stack += [x, (gh - 1) * gw + x] }
    for y in 0..<gh { stack += [y * gw, y * gw + gw - 1] }
    while let c = stack.popLast() {
        guard !outside[c], !keep[c] else { continue }
        outside[c] = true
        let cx = c % gw, cy = c / gw
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
            let x = cx + dx, y = cy + dy
            if x >= 0, y >= 0, x < gw, y < gh { stack.append(y * gw + x) }
        }
    }
    let hole = (0..<(gw * gh)).map { !outside[$0] && !keep[$0] }
    for c in 0..<(gw * gh) where hole[c] { keep[c] = true }
    // Grown by two cells, so the soft edge round the piece stays.
    var near = keep
    for _ in 0..<2 {
        let was = near
        for c in 0..<(gw * gh) where !was[c] {
            let cx = c % gw, cy = c / gw
            if (cx > 0 && was[c - 1]) || (cx < gw - 1 && was[c + 1]) || (cy > 0 && was[c - gw]) || (cy < gh - 1 && was[c + gw]) { near[c] = true }
        }
    }
    var out = Picture(w: w, h: h)
    for y in 0..<h {
        for x in 0..<w {
            let gx = min(x / k, gw - 1), gy = min(y / k, gh - 1)
            let c = gy * gw + gx
            guard near[c] else { continue }
            let i = y * w + x
            let a = hole[c] ? 1 : alpha[i]
            guard a > 0.002 else { continue }
            // The colour with the sky behind it taken out: with = a * mech + (1 - a) * sky.
            for ch in 0..<3 {
                let wv = Float(with.px[i * 4 + ch]) / 255, bv = Float(bare.px[i * 4 + ch]) / 255
                let f = min(max((wv - (1 - a) * bv) / max(a, 0.05), 0), 1)
                out.px[i * 4 + ch] = UInt8((f * a * 255).rounded())
            }
            out.px[i * 4 + 3] = UInt8((a * 255).rounded())
        }
    }
    return out
}

/// The box round what isn't clear, in pixels from the top left.
func bounds(_ p: Picture) -> CGRect {
    var x0 = p.w, y0 = p.h, x1 = 0, y1 = 0
    for y in 0..<p.h {
        for x in 0..<p.w where p.px[(y * p.w + x) * 4 + 3] > 24 {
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

/// The icon `s` pixels across. `zoom` above 1 crops in on the picture's middle-top, to the hull, for the small sizes.
func icon(_ picture: CGImage, size s: Int, zoom: CGFloat, focus: CGPoint) -> CGImage {
    let S = CGFloat(s)
    let ctx = canvas(s, s)
    let shape = iconShape(S)
    let box = shape.boundingBox
    // A soft shadow under it, as macOS's own icons have.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -S * 0.012), blur: S * 0.03, color: color(0, 0, 0, 0.45))
    ctx.addPath(shape)
    ctx.setFillColor(color(0.05, 0.06, 0.08))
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
    dx = min(box.minX, max(box.maxX - dw, dx))
    dy = min(box.minY, max(box.maxY - dh, dy))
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

/// The name, with the mech standing behind it, cut out, its legs going into the dark under the letters. Transparent
/// round it: it goes over the menu's backdrop.
func logo(mech: Picture) -> CGImage {
    let W = 2400, H = 1000
    let ctx = canvas(W, H)
    let Wf = CGFloat(W), Hf = CGFloat(H)

    // The mech from its guns to its knees, big, its top near the logo's top; its legs go on down behind the letters.
    let b = bounds(mech)
    let shown = CGRect(x: b.minX, y: b.minY, width: b.width, height: b.height * 0.64)
    let s = Hf * 0.8 / shown.height
    let mechRect = CGRect(x: Wf * 0.5 - shown.width * s * 0.5, y: Hf * 0.985 - shown.height * s, width: shown.width * s, height: shown.height * s)
    let layer = canvas(W, H)
    // A soft shadow round it, so it stands off whatever the menu shows behind.
    layer.saveGState()
    let shade = CGGradient(colorsSpace: sRGB, colors: [color(0.01, 0.015, 0.02, 0.55), color(0.01, 0.015, 0.02, 0)] as CFArray, locations: [0.3, 1])!
    layer.translateBy(x: mechRect.midX, y: mechRect.midY + mechRect.height * 0.12)
    layer.scaleBy(x: 1, y: 0.62)
    layer.drawRadialGradient(shade, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: mechRect.width * 0.68, options: [])
    layer.restoreGState()
    // The mech, cut out of the street it was rendered in.
    layer.draw(graded(mech.image.cropping(to: shown)!, exposure: 0.3, contrast: 1.12, saturation: 1.12), in: mechRect)
    // Under the letters it all fades out.
    let fade = canvas(W, H)
    let fg = CGGradient(colorsSpace: sRGB, colors: [color(1, 1, 1, 1), color(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
    fade.drawLinearGradient(fg, start: CGPoint(x: 0, y: Hf * 0.5), end: CGPoint(x: 0, y: Hf * 0.22), options: [.drawsBeforeStartLocation])
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: 0, width: Wf, height: Hf), mask: maskFromAlpha(fade.makeImage()!))
    ctx.draw(layer.makeImage()!, in: CGRect(x: 0, y: 0, width: Wf, height: Hf))
    ctx.restoreGState()

    // The name.
    let size: CGFloat = 330
    let font = "HelveticaNeue-CondensedBlack"
    let name = lettering("SLIPSTREAM", font: font, size: size, tracking: 0.03)
    let nb = name.boundingBoxOfPath
    // Leaned forward, as if into the wind.
    let lean = CGAffineTransform(a: 1, b: 0, c: 0.16, d: 1, tx: 0, ty: 0)
    var place = lean.concatenating(CGAffineTransform(translationX: Wf * 0.5 - nb.midX - nb.midY * 0.16, y: Hf * 0.2 - nb.minY))
    let letters = name.copy(using: &place)!
    let lb = letters.boundingBoxOfPath

    // A dark haze behind the letters, so they read over the mech and over whatever the menu shows.
    ctx.saveGState()
    let haze = CGGradient(colorsSpace: sRGB, colors: [color(0.01, 0.015, 0.02, 0.62), color(0.01, 0.015, 0.02, 0)] as CFArray, locations: [0, 1])!
    ctx.translateBy(x: lb.midX, y: lb.midY)
    ctx.scaleBy(x: 1, y: 0.34)
    ctx.drawRadialGradient(haze, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: lb.width * 0.62, options: [])
    ctx.restoreGState()

    // Shadow and a dark edge.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0, 0, 0, 0.75))
    ctx.addPath(letters)
    ctx.setLineWidth(18)
    ctx.setLineJoin(.round)
    ctx.setStrokeColor(color(0.03, 0.035, 0.045, 1))
    ctx.strokePath()
    ctx.restoreGState()
    // The fill: white at the top, a cool steel at the foot, as the towers' glass is.
    ctx.saveGState()
    ctx.addPath(letters)
    ctx.clip()
    let steel = CGGradient(colorsSpace: sRGB, colors: [color(1, 1, 1), color(0.93, 0.95, 0.98), color(0.66, 0.73, 0.82)] as CFArray,
                           locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(steel, start: CGPoint(x: 0, y: lb.maxY), end: CGPoint(x: 0, y: lb.minY), options: [])
    ctx.restoreGState()

    // Under it, gold: a rule either side of BATTLE ROYALE.
    let gold = color(1, 0.8, 0.36, 1)
    let sub = lettering("BATTLE ROYALE", font: "HelveticaNeue-CondensedBold", size: 62, tracking: 0.32)
    let sb = sub.boundingBoxOfPath
    var subPlace = CGAffineTransform(translationX: Wf * 0.5 - sb.midX, y: lb.minY - 44 - sb.maxY)
    let subPath = sub.copy(using: &subPlace)!
    let spb = subPath.boundingBoxOfPath
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: color(0, 0, 0, 0.8))
    ctx.addPath(subPath)
    ctx.setFillColor(gold)
    ctx.fillPath()
    let ruleY = spb.midY - 3
    let ruleLen = lb.width * 0.5 - spb.width * 0.5 - 40
    for x in [spb.minX - 34 - ruleLen, spb.maxX + 34] {
        let rule = CGGradient(colorsSpace: sRGB, colors: (x < spb.minX ? [color(1, 0.8, 0.36, 0), gold] : [gold, color(1, 0.8, 0.36, 0)]) as CFArray,
                              locations: [0, 1])!
        ctx.saveGState()
        ctx.clip(to: CGRect(x: x, y: ruleY, width: ruleLen, height: 6))
        ctx.drawLinearGradient(rule, start: CGPoint(x: x, y: 0), end: CGPoint(x: x + ruleLen, y: 0), options: [])
        ctx.restoreGState()
    }
    ctx.restoreGState()
    return ctx.makeImage()!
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

guard let iconShot = Picture(shots.appendingPathComponent("icon_a.png")),
      let wide = Picture(shots.appendingPathComponent("wide_a.png")),
      let wideBare = Picture(shots.appendingPathComponent("wide_a_bare.png")) else {
    print("make_logo: icon_a.png, wide_a.png and wide_a_bare.png are needed in \(shots.path) (--logo-shots)")
    exit(1)
}

let iconPicture = graded(iconShot.image, exposure: 0.12, contrast: 1.1, saturation: 1.12)
let sizes: [(name: String, px: Int)] = [
    ("icon_16x16@1x", 16), ("icon_16x16@2x", 32), ("icon_32x32@1x", 32), ("icon_32x32@2x", 64),
    ("icon_128x128@1x", 128), ("icon_128x128@2x", 256), ("icon_256x256@1x", 256), ("icon_256x256@2x", 512),
    ("icon_512x512@1x", 512), ("icon_512x512@2x", 1024),
]
for (name, px) in sizes {
    // Small, the whole street is a blur: in close on the hull instead.
    let zoom: CGFloat = px <= 32 ? 1.75 : (px <= 64 ? 1.5 : 1.3)
    let img = icon(iconPicture, size: px, zoom: zoom, focus: CGPoint(x: 0.5, y: px <= 64 ? 0.47 : 0.4))
    save(img, iconSet.appendingPathComponent(name + ".png"))
}
print("make_logo: icon written to \(iconSet.path)")

let mech = cutOut(wide, wideBare)
let logoImage = logo(mech: mech)
save(logoImage, logoDir.appendingPathComponent("slipstream_logo.png"))
print("make_logo: logo written to \(logoDir.path)/slipstream_logo.png")

if let preview {
    save(mech.image, preview.appendingPathComponent("mech_cutout.png"))
    save(icon(iconPicture, size: 1024, zoom: 1.3, focus: CGPoint(x: 0.5, y: 0.4)), preview.appendingPathComponent("icon_1024.png"))
    save(icon(iconPicture, size: 64, zoom: 1.5, focus: CGPoint(x: 0.5, y: 0.47)), preview.appendingPathComponent("icon_64.png"))
    save(icon(iconPicture, size: 32, zoom: 1.75, focus: CGPoint(x: 0.5, y: 0.47)), preview.appendingPathComponent("icon_32.png"))
    // The logo over a dark backdrop, as the menu has it.
    let ctx = canvas(2400, 1000)
    ctx.setFillColor(color(0.06, 0.07, 0.09))
    ctx.fill(CGRect(x: 0, y: 0, width: 2400, height: 1000))
    ctx.draw(logoImage, in: CGRect(x: 0, y: 0, width: 2400, height: 1000))
    save(ctx.makeImage()!, preview.appendingPathComponent("logo_on_dark.png"))
    print("make_logo: previews in \(preview.path)")
}
