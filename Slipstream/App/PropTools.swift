import Foundation
import simd

/// `--prop-shots <dir> [--views <file>] [names...]`: close-ups of the scanned prop models where the city put them,
/// one placement of each model (the middle one of its placements), from in front and a little above. The views are
/// written to `<dir>/views.txt`; run again with `SLIPSTREAM_BOX_PROPS=1` and `--views` that file to photograph the same
/// spots with the box-built pieces, for before and after. No window opens.
enum PropTools {
    static func shots() {
        guard let dir = DecorTools.arg("--prop-shots") else {
            print("usage: --prop-shots <dir> [--views <file>]")
            return
        }
        guard let (renderer, map) = FrameBench.setUp(), let city = map.city else { return }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        var views: [(String, float3, float3)] = []
        if let file = DecorTools.arg("--views"), let text = try? String(contentsOfFile: file, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let f = line.split(separator: " ")
                guard f.count == 7, let v = Optional(f[1...].compactMap { Float($0) }), v.count == 6 else { continue }
                views.append((String(f[0]), float3(v[0], v[1], v[2]), float3(v[3], v[4], v[5])))
            }
        } else {
            let wanted = Set(CommandLine.arguments.drop { $0 != "--prop-shots" }.dropFirst(2).filter { !$0.hasPrefix("-") })
            for (m, name) in city.propModels.enumerated() where PropCatalog.entries[name] != nil && (wanted.isEmpty || wanted.contains(name)) {
                let all = city.props.filter { Int($0.model) == m }
                guard !all.isEmpty, let size = PropCatalog.entries[name]?.size else { continue }
                // Prefer one standing in the open: indoors, one in the middle of the list.
                let p = all[all.count / 2]
                let s = p.scale * max(p.stretch.x, max(p.stretch.y, p.stretch.z))
                let r = length(size) * 0.5 * s
                let fwd = float3(sin(p.yaw), 0, cos(p.yaw))
                let side = float3(fwd.z, 0, -fwd.x)
                let d = max(1.7, r * 2.4)
                let target = p.position + float3(0, size.y * p.scale * p.stretch.y * 0.45, 0)
                let eye = target + fwd * d + side * d * 0.35 + float3(0, max(0.6, r * 0.5), 0)
                views.append((name, eye, target))
            }
            // The models that stand in for box-built pieces: the middle one of each, from in front of it.
            for (m, name) in city.dressModels.enumerated() where wanted.isEmpty || wanted.contains(name) {
                let open = city.dress.filter { Int($0.model) == m && !$0.interior }
                let all = open.isEmpty ? city.dress.filter { Int($0.model) == m } : open
                guard !all.isEmpty else { continue }
                for (tag, d) in [("", all[all.count / 2]), ("_b", all[all.count / 5])] {
                    let boxes = city.boxes.filter { $0.dress == d.group && $0.flags & CityBox.hidden == 0 }
                    guard let first = boxes.first else { continue }
                    var lo = first.min, hi = first.max
                    for b in boxes { lo = simd_min(lo, b.min); hi = simd_max(hi, b.max) }
                    let c = (lo + hi) * 0.5, r = max(0.35, length(hi - lo) * 0.5)
                    let z = simd_normalize(float3(d.matrix.columns.2.x, 0, d.matrix.columns.2.z)), x = float3(z.z, 0, -z.x)
                    let away = max(1.6, r * 2.1)
                    views.append((name + tag, c + z * away + x * away * 0.55 + float3(0, max(0.45, r * 0.45), 0), c))
                }
            }
            let text = views.map { "\($0.0) \($0.1.x) \($0.1.y) \($0.1.z) \($0.2.x) \($0.2.y) \($0.2.z)" }.joined(separator: "\n")
            try? text.write(toFile: "\(dir)/views.txt", atomically: true, encoding: .utf8)
        }
        for (name, eye, target) in views {
            DecorTools.render(renderer, eye: eye, target: target, to: "\(dir)/\(name).png")
            let ps = renderer.worldStream?.props?.stats
            print("\(name).png: eye (\(Int(eye.x)), \(Int(eye.y)), \(Int(eye.z))), props \(ps?.instances ?? 0) drawn, \(ps?.drawCalls ?? 0) draws")
        }
    }
}
