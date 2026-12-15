import Foundation
import simd

/// Checks pictures of the menus and the HUD for text drawn over other text, for the shot flags.
///
/// `--shot-size WxH` (pixels): the shot flags draw at that size instead of their own, so that the layouts can be seen on
/// a narrow, a usual and an ultrawide screen (the UI is always 900 high; its width follows the screen's shape).
/// `--overlap-report`: each picture saved (`Renderer.savePNG`) gets a `.overlaps.txt` beside it listing every pair of
/// texts whose letters overlap and every text that runs off the screen, and the same lines are printed.
enum UIAudit {
    /// The size the shot flags draw at, if `--shot-size` gave one.
    static let shotSize: (w: Int, h: Int)? = {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--shot-size"), i + 1 < a.count else { return nil }
        let parts = a[i + 1].lowercased().split(separator: "x").compactMap { Int($0) }
        guard parts.count == 2, parts[0] > 0, parts[1] > 0 else { return nil }
        return (parts[0], parts[1])
    }()
    static let reporting = CommandLine.arguments.contains("--overlap-report")

    /// The picture's size in pixels: `--shot-size`'s, or the flag's own.
    static func pixels(_ w: Int, _ h: Int) -> (w: Int, h: Int) { shotSize ?? (w, h) }
    /// The UI's size for a picture of `pixels`: 900 high.
    static func ui(_ w: Int, _ h: Int) -> float2 {
        let p = pixels(w, h)
        return float2(900 * Float(p.w) / Float(p.h), 900)
    }

    /// A text as drawn: where its letters are (screen UI units).
    struct Run {
        var text: String
        var lo: float2
        var hi: float2
        var size: Float
    }
    /// Texts drawn since the UI's last `begin`, while reporting.
    static var runs: [Run] = []

    /// Pairs of texts whose letters overlap, and texts off the screen.
    static func problems(size: float2) -> [String] {
        var out: [String] = []
        let r = runs.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty && $0.hi.x > $0.lo.x }
        for (i, a) in r.enumerated() {
            if a.lo.x < -1 || a.hi.x > size.x + 1 || a.lo.y < -1 || a.hi.y > size.y + 1 {
                out.append(String(format: "OFF SCREEN  \"%@\" x %.0f-%.0f y %.0f-%.0f (screen %.0f x %.0f)",
                                  a.text, a.lo.x, a.hi.x, a.lo.y, a.hi.y, size.x, size.y))
            }
            for b in r[(i + 1)...] {
                let lo = simd_max(a.lo, b.lo), hi = simd_min(a.hi, b.hi)
                let d = hi - lo
                // A sliver is letters' edges touching, not one text over another.
                guard d.x > 2, d.y > Swift.min(a.size, b.size) * 0.18 else { continue }
                // The same words drawn twice in one place (a glow, an outline) are one text.
                if a.text == b.text, length(a.lo - b.lo) < 4 { continue }
                out.append(String(format: "OVERLAP  \"%@\" (%.0f,%.0f %.0fx%.0f)  x  \"%@\" (%.0f,%.0f %.0fx%.0f)",
                                  a.text, a.lo.x, a.lo.y, a.hi.x - a.lo.x, a.hi.y - a.lo.y,
                                  b.text, b.lo.x, b.lo.y, b.hi.x - b.lo.x, b.hi.y - b.lo.y))
            }
        }
        return out
    }

    /// Writes the report for the picture just saved at `path`.
    static func report(for path: String, size: float2) {
        guard reporting else { return }
        let p = problems(size: size)
        let name = (path as NSString).lastPathComponent
        let body = p.isEmpty ? "clean\n" : p.joined(separator: "\n") + "\n"
        try? body.write(toFile: path + ".overlaps.txt", atomically: true, encoding: .utf8)
        print("overlaps \(name): \(p.isEmpty ? "clean" : "\(p.count)")")
        for line in p { print("  \(line)") }
    }
}
