import Foundation
import simd

/// The scanned models the kits put in place of their box-built pieces: furniture, appliances, street furniture,
/// cover, vehicles. They are built by `Tools/blender/build_props.py`, which lists each in `Assets/models/props.json`
/// with its size. A kit asks `Placer.model(...)` for one; when the model isn't there (a pack not downloaded yet) the
/// call returns false and the kit builds its box version, so a model plugs in by being built, with no code change.
///
/// The model is fitted into the space the kit reserved, never larger, so placement, budgets and the blocked-path
/// checks are unchanged; it collides as one hidden box over that space (or the one given).
enum PropCatalog {
    struct Entry {
        let size: float3
        /// Where the middle of its bounds is from its origin, in x and z (zero but for anchored models: poles).
        let offset: float2
        let paint: Bool
    }

    /// `SLIPSTREAM_BOX_PROPS=1` builds the city with the box versions only (for comparing).
    static var disabled = ProcessInfo.processInfo.environment["SLIPSTREAM_BOX_PROPS"] != nil

    static let entries: [String: Entry] = {
        let url = AssetPath.root.appendingPathComponent("models/props.json")
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else { return [:] }
        var out: [String: Entry] = [:]
        for (name, e) in json {
            guard let s = e["size"] as? [NSNumber], s.count == 3 else { continue }
            // Only what is really there: a listed model whose files are missing is a box.
            let file = AssetPath.root.appendingPathComponent("models/\(name)/\(name).gltf")
            guard FileManager.default.fileExists(atPath: file.path) else { continue }
            let o = e["offset"] as? [NSNumber] ?? []
            out[name] = Entry(size: float3(s[0].floatValue, s[1].floatValue, s[2].floatValue),
                              offset: o.count == 2 ? float2(o[0].floatValue, o[1].floatValue) : .zero, paint: (e["paint"] as? Bool) ?? false)
        }
        return out
    }()

    static func has(_ name: String) -> Bool { !disabled && entries[name] != nil }
    static func size(_ name: String) -> float3? { disabled ? nil : entries[name]?.size }
    static func offset(_ name: String) -> float2 { entries[name]?.offset ?? .zero }

    /// The models of a role (`veh_sedan` -> veh_sedan_a, veh_sedan_b...), in name order.
    static func variants(_ role: String) -> [String] {
        guard !disabled else { return [] }
        if let v = variantCache[role] { return v }
        let v = entries.keys.filter { $0.hasPrefix(role + "_") && $0.dropFirst(role.count + 1).count == 1 }.sorted()
        variantCache[role] = v
        return v
    }
    private static var variantCache: [String: [String]] = [:]

    /// The first of `names` that is there.
    static func first(_ names: [String]) -> String? { names.first { has($0) } }

    /// One of `names` that are there, picked by `seed`.
    static func pick(_ names: [String], seed: Int) -> String? {
        let there = names.filter { has($0) }
        guard !there.isEmpty else { return nil }
        return there[((seed % there.count) + there.count) % there.count]
    }
}

extension Placer {
    /// Puts a model in the local box u0...u1 x v0...v1 (its front toward +v, as the kits' pieces face), standing on `y`.
    /// `options` are models with the quarter turns that bring each one's long side the right way; the one that fits
    /// at the scale nearest its real size is used (`seed` chooses between equally good ones). It is scaled uniformly
    /// to fit the box (and `height`, if given), at most `grow` times its real size and at least `minScale` (a model
    /// that would have to shrink more isn't used), centred across u and against the back (v0) unless `centred`.
    /// `squash` lets the depth (v) shrink on its own, to 0.5, for things seen from the front (shelves, cabinets).
    /// `stretch` scales each axis to fill the box exactly (a fence panel, a duct run). `solid` adds a hidden collision
    /// box over the model's footprint from `y` to its top (or to `collideTop`). `paint` is a `CityProp.paints` index + 1.
    /// Returns the height of the model's top above the placer, or nil, doing nothing, when no model fits or none is
    /// there: the caller then builds its boxes.
    @discardableResult
    func fitModel(_ options: [(String, Int)], _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, y: Float = 0,
                  height: Float? = nil, grow: Float = 1.15, minScale: Float = 0.78, centred: Bool = false, squash: Bool = false,
                  stretch: Bool = false, solid: Bool = true, collideTop: Float? = nil, paint: UInt8 = 0, seed: Int? = nil) -> Float? {
        let w = u1 - u0, d = v1 - v0
        var best: (name: String, turn: Int, size: float3, s: Float, sv: Float, score: Float)?
        var good: [(String, Int, float3, Float, Float)] = []
        for (name, turn) in options {
            guard let size = PropCatalog.size(name) else { continue }
            let odd = ((turn % 2) + 2) % 2 == 1
            let su = odd ? size.z : size.x, sv = odd ? size.x : size.z
            var s = w / Swift.max(su, 0.01)
            if !squash { s = Swift.min(s, d / Swift.max(sv, 0.01)) }
            if let h = height { s = Swift.min(s, h / Swift.max(size.y, 0.01)) }
            s = Swift.min(s, grow)
            var kv: Float = 1
            if squash { kv = Swift.min(1, d / Swift.max(sv * s, 0.01)) }
            if stretch { s = 1 }
            if !stretch && (s < minScale || kv < 0.5) { continue }
            let score = abs(log(s)) + abs(log(kv)) * 0.5
            if best == nil || score < best!.score { best = (name, turn, size, s, kv, score) }
            if score < 0.12 { good.append((name, turn, size, s, kv)) }
        }
        guard var pick = best else { return nil }
        if let seed, good.count > 1 {
            let g = good[((seed % good.count) + good.count) % good.count]
            pick = (g.0, g.1, g.2, g.3, g.4, 0)
        }
        let (name, turn, size, s, kv) = (pick.name, pick.turn, pick.size, pick.s, pick.sv)
        let odd = ((turn % 2) + 2) % 2 == 1
        let su = odd ? size.z : size.x, sv = odd ? size.x : size.z
        var st = float3(1, 1, 1)
        if stretch {
            let ku = w / Swift.max(su, 0.01), kvv = d / Swift.max(sv, 0.01)
            let ky = height.map { $0 / Swift.max(size.y, 0.01) } ?? Swift.min(ku, kvv)
            st = odd ? float3(kvv, ky, ku) : float3(ku, ky, kvv)
        } else if kv < 1 {
            st = odd ? float3(kv, 1, 1) : float3(1, 1, kv)
        }
        let depth = stretch ? d : sv * s * kv
        let width = stretch ? w : su * s
        let cu = (u0 + u1) * 0.5
        let cv = centred || stretch ? (v0 + v1) * 0.5 : v0 + depth * 0.5
        let q = turned(turn)
        let off = PropCatalog.offset(name)
        let p = world(cu, cv, y) - float3(q.right.x, 0, q.right.y) * (off.x * s * st.x) - float3(q.forward.x, 0, q.forward.y) * (off.y * s * st.z)
        let f = q.forward
        b.prop(name, p.x, p.z, y: p.y, yaw: atan2(f.x, f.y), scale: s)
        let i = b.city.props.count - 1
        b.city.props[i].stretch = st
        b.city.props[i].paint = paint
        if interior { b.city.props[i].flags |= CityProp.interior }
        ctx?.propsAdded += 1
        let top = y + size.y * s * st.y
        if solid {
            box(cu - width * 0.5, cu + width * 0.5, cv - depth * 0.5, cv + depth * 0.5, y, collideTop ?? top, .concrete,
                flags: CityBox.solid | CityBox.hidden)
        }
        return top
    }

    /// `fitModel` with one model (`turn` quarter turns), saying only whether it was placed.
    @discardableResult
    func model(_ name: String, _ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, y: Float = 0, turn: Int = 0,
               height: Float? = nil, grow: Float = 1.15, minScale: Float = 0.78, centred: Bool = false, squash: Bool = false,
               stretch: Bool = false, solid: Bool = true, collideTop: Float? = nil, paint: UInt8 = 0) -> Bool {
        fitModel([(name, turn)], u0, u1, v0, v1, y: y, height: height, grow: grow, minScale: minScale, centred: centred,
                 squash: squash, stretch: stretch, solid: solid, collideTop: collideTop, paint: paint) != nil
    }

    /// Stands the model with its origin (the middle of its bounds, or its anchor: a pole's shaft) at local (u, v, y),
    /// turned `turn` quarter turns, at `scale`. Nothing collides: add a box for that. False when it isn't there.
    @discardableResult
    func placeModel(_ name: String, _ u: Float, _ v: Float, y: Float = 0, turn: Int = 0, scale: Float = 1) -> Bool {
        guard PropCatalog.has(name) else { return false }
        let p = world(u, v, y)
        let f = turned(turn).forward
        b.prop(name, p.x, p.z, y: p.y, yaw: atan2(f.x, f.y), scale: scale)
        if interior { b.city.props[b.city.props.count - 1].flags |= CityProp.interior }
        ctx?.propsAdded += 1
        return true
    }

    /// A number from where the placer stands, so neighbouring pieces pick different models without a random generator.
    var modelSeed: Int { Int(abs(origin.x * 7.31 + origin.z * 3.17).rounded()) &+ facing }
}
