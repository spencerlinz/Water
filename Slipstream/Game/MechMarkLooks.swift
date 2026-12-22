import Foundation
import Metal
import simd

// How a mech shows what it has been bought: every upgrade's marks (`MechMarks.swift`) are parts of their own, drawn on
// the mech's own parts where they hang: plate over plate for its armour, more nozzles and fins for its thrusters, a
// heavier gun. What each kind has is in `Assets/models/<kind>_marks.json`, made by `Tools/build_mech_<kind>_marks.py`:
//
//   { "parts": { "hull_plates_2": {
//       "model": "anvil_mk_hull_plates_2",     a model in Assets/models, as the mech's own parts are
//       "pivot": [x, y, z],                    the joint of the part it hangs on, in the model as loaded
//       "points": { "nozzle": [x, y, z] },     named points, from that joint (as the mech's own parts have)
//       "on": "hull",                          the mech's part it hangs on and moves with (`<kind>_parts.json`)
//       "side": "right",                       only on the right of a pair ("left"); without it, on both
//       "feature": "armor", "from": 2, "to": 3, drawn while that upgrade's mark is from 2 to 3 (`to` left out: and up)
//       "replaces": true                       in place of the part it hangs on
//   } } }
//
// A part with no "on" isn't drawn here: the kind's own file (`MarkLooks<Kind>.swift`) places it (`MechLook.extra`).

extension MechLook {
    struct Fitting {
        var name: String
        var part: Part
        /// 0 for the right of a pair, 1 for the left; nil for both.
        var side: Int?
        var feature: Mech.Features
        var from: Int
        var to: Int
        var replaces: Bool

        func on(_ m: Mech, side s: Int) -> Bool {
            if let side, side != s { return false }
            let mark = m.mark(feature)
            return mark >= from && mark <= to
        }
    }

    /// A kind's marks file.
    static func marksFile(_ kind: Mech.Kind) -> String { kind.spec.parts.replacingOccurrences(of: "_parts", with: "_marks") }

    static let featureNames: [String: Mech.Features] = ["armor": .armor, "cannon": .cannon, "rockets": .rockets, "boost": .boost, "sword": .sword,
                                                        "bubble": .bubble, "cloak": .cloak, "cluster": .cluster]

    /// A kind's fittings, by the part they hang on; and those that hang on none, by name. What can't be read is left out
    /// (and said, for whoever is making it).
    static func fittings(_ models: ModelLibrary, _ kind: Mech.Kind) -> (hung: [String: [Fitting]], loose: [String: Fitting]) {
        let file = AssetPath.root.appendingPathComponent("models/\(marksFile(kind))")
        guard let data = try? Data(contentsOf: file) else { return ([:], [:]) }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let list = json["parts"] as? [String: [String: Any]] else {
            print("mech marks: \(file.lastPathComponent) can't be read")
            return ([:], [:])
        }
        func vec(_ a: Any?) -> float3? {
            guard let n = a as? [NSNumber], n.count == 3 else { return nil }
            return float3(n[0].floatValue, n[1].floatValue, n[2].floatValue)
        }
        var hung: [String: [Fitting]] = [:], loose: [String: Fitting] = [:]
        for (name, p) in list.sorted(by: { $0.key < $1.key }) {
            guard let model = p["model"] as? String, let pivot = vec(p["pivot"]), let feature = (p["feature"] as? String).flatMap({ featureNames[$0] }),
                  FileManager.default.fileExists(atPath: AssetPath.root.appendingPathComponent("models/\(model)/\(model).gltf").path) else {
                print("mech marks: \(file.lastPathComponent) part \(name) left out (its model, pivot or feature is missing)")
                continue
            }
            var points: [String: float3] = [:]
            for (k, v) in p["points"] as? [String: Any] ?? [:] { if let q = vec(v) { points[k] = q } }
            let side = (p["side"] as? String).flatMap { $0 == "right" ? 0 : $0 == "left" ? 1 : nil }
            let fit = Fitting(name: name, part: Part(model: models.model(model), pivot: pivot, points: points), side: side, feature: feature,
                              from: (p["from"] as? NSNumber)?.intValue ?? 1, to: (p["to"] as? NSNumber)?.intValue ?? 9,
                              replaces: (p["replaces"] as? NSNumber)?.boolValue ?? false)
            if let on = p["on"] as? String { hung[on, default: []].append(fit) } else { loose[name] = fit }
        }
        return (hung, loose)
    }

    /// The first fitting of this name that shows on a mech now (hung or loose), for where its points are.
    func extra(_ name: String, _ m: Mech, side: Int = 0) -> Part? {
        if let l = loose[name] { return l.on(m, side: side) ? l.part : nil }
        for list in hung.values { if let f = list.first(where: { $0.name == name && $0.on(m, side: side) }) { return f.part } }
        return nil
    }
}

extension Presenter {
    /// One of a mech's parts, placed with its joint at `frame`, and what its upgrades hang on it there (or put in its
    /// place). `side` is 0 for the right of a pair, 1 for the left.
    func addPiece(_ look: MechLook, _ m: Mech, _ name: String, _ frame: float4x4, side: Int = 0, _ put: (Model, float4x4) -> Void) {
        var bare = true
        // (A growth of a part, "thigh~2", hangs what the part does.)
        if let list = look.hung[name.split(separator: "~").first.map(String.init) ?? name] {
            for fit in list where fit.on(m, side: side) {
                put(fit.part.model, fit.part.matrix(frame))
                if fit.replaces { bare = false }
            }
        }
        if bare, let part = look.parts[name] { put(part.model, part.matrix(frame)) }
        if bare, let kit = look.kits[name] { put(kit.model, kit.matrix(frame)) }
    }
}

extension Mech.Loadout {
    /// What a kind has with every line of its upgrades at one mark (0: as it comes; past Mk III: as bought at Mk III, for
    /// the tide to lift).
    static func every(_ kind: Mech.Kind, at mark: Int) -> Mech.Loadout {
        guard mark > 0 else { return Mech.Loadout(features: Mech.startingFeatures(kind)) }
        var l = Mech.Loadout(features: Mech.trackFeatures(kind))
        for t in Mech.tracks(kind) { l.marks.set(t.feature, Swift.min(mark, Mech.topMark)) }
        return l
    }

    /// The next mark of one line on it: the feature itself, or its mark up one (as `Game.fitNextMark` puts it on a mech).
    mutating func fitNext(_ f: Mech.Features) {
        if features.contains(f) { marks.set(f, Swift.min(marks.of(f) + 1, Mech.topMark)) } else { features.insert(f); marks.set(f, 1) }
    }
}
