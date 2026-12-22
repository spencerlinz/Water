import Foundation
import simd

// The outsides of the city's buildings, dressed: window units with frames, sills and heads in the openings the
// builder cut, door surrounds, cornices and parapet caps, quoins, plinths, storefronts with roller shutters, fire
// escapes on brick blocks, gutters and down pipes on houses, and weathering (grime under sills, at the foot of walls,
// under parapets).
//
// It is all decoration: nothing here collides, nothing changes what the builder made (its boxes, its loot, its layout),
// and it is worked out from the buildings as built with its own dice, so the city stays the same on every Mac. The
// pieces come from Poly Haven's modular facade kits (`Tools/build_facade_models.py`, `Assets/models/facade_kit`); the
// streamed renderer (`FacadeStream`) turns them into meshes a chunk at a time.

/// The kit's pieces, by the name of their node in `facade_kit.gltf`.
enum FacadeModule: UInt8, CaseIterable {
    case winSash, winSashPair, winPlain, winPlainPair, winSteel, winSteelWide
    case doorClassic, doorSteel
    case crown, cornice, plinth, coping, gutter
    case fePlatform, fePlatformLow, feRailing, feRailingLow, feHatchRail, feStairs, feLadder
    case rsWindowBox, rsWindowCurtain, rsDoorBox, rsDoorCurtain
    case pipe, pipeBend, pipeShoe, pipeClamp, gutterEnd
    // The window units (`WindowKit`, `Windows.swift`), named as their file has them.
    case house66, house31, houseSlide, apt22, apt66, apt11, shopPair, shopTriple, shopPair22, officeSlide, officeHopper, officeSteel
    case whSteel, whSteel5, tall69, tall22, tallCasement, ribbon, curtain, condo, shopTimber, shopTimber3, shopSlim

    var node: String {
        switch self {
        case .winSash: return "win_sash"
        case .winSashPair: return "win_sash_pair"
        case .winPlain: return "win_plain"
        case .winPlainPair: return "win_plain_pair"
        case .winSteel: return "win_steel"
        case .winSteelWide: return "win_steel_wide"
        case .doorClassic: return "door_classic"
        case .doorSteel: return "door_steel"
        case .crown: return "crown"
        case .cornice: return "cornice"
        case .plinth: return "plinth"
        case .coping: return "coping"
        case .gutter: return "gutter"
        case .fePlatform: return "fe_platform"
        case .fePlatformLow: return "fe_platform_low"
        case .feRailing: return "fe_railing"
        case .feRailingLow: return "fe_railing_low"
        case .feHatchRail: return "fe_hatch_rail"
        case .feStairs: return "fe_stairs"
        case .feLadder: return "fe_ladder"
        case .rsWindowBox: return "rs_window_box"
        case .rsWindowCurtain: return "rs_window_curtain"
        case .rsDoorBox: return "rs_door_box"
        case .rsDoorCurtain: return "rs_door_curtain"
        case .pipe: return "pipe"
        case .pipeBend: return "pipe_bend"
        case .pipeShoe: return "pipe_shoe"
        case .pipeClamp: return "pipe_clamp"
        case .gutterEnd: return "gutter_end"
        default: return "\(self)"
        }
    }

    /// The opening (width, height) a window or door piece is made for, as the import measured it. The city scales each
    /// to its own openings.
    var opening: float2 {
        switch self {
        case .winSash: return float2(1.12, 1.87)
        case .winSashPair: return float2(2.12, 1.87)
        case .winPlain: return float2(0.84, 1.6007)
        case .winPlainPair: return float2(1.74, 1.6007)
        case .winSteel: return float2(1.56, 1.72)
        case .winSteelWide: return float2(2.22, 1.72)
        case .doorClassic: return float2(1.6, 2.52)
        case .doorSteel: return float2(1.6, 2.2)
        case _ where windowUnit != nil: return WindowKit.unit(self)?.size ?? float2(1, 1)
        default: return float2(1, 1)
        }
    }
}

/// Which way a wall faces: out of it is -z, +z, -x or +x.
enum FacadeFace: UInt8 {
    case north = 0, south, west, east

    init(_ side: Side) {
        switch side {
        case .north: self = .north
        case .south: self = .south
        case .west: self = .west
        case .east: self = .east
        }
    }

    var out: float3 {
        switch self {
        case .north: return float3(0, 0, -1)
        case .south: return float3(0, 0, 1)
        case .west: return float3(-1, 0, 0)
        case .east: return float3(1, 0, 0)
        }
    }

    /// To the right, seen from outside.
    var right: float3 { float3(out.z, 0, -out.x) }
}

/// One kit piece, placed. Its frame: x along `face.right`, y up, z out of the wall, scaled.
struct FacadePiece {
    var module: FacadeModule
    var face: FacadeFace
    var flags: UInt8 = 0
    /// For the kit's painted pieces, a colour from `FacadePaint` (0: as it comes).
    var paint: UInt8 = 0
    /// Draws every part with this texture layer instead of its own (a shutter covered in graffiti), or 255.
    var layer: UInt8 = 255
    /// For windows: what is behind the glass (`FacadeGlassLook`), and the glass's colour (0-7).
    var look: UInt8 = 0
    var glass: UInt8 = 0
    var origin: float3
    var scale = float3(1, 1, 1)
    /// What is above this height (in the piece's own frame, before scaling) is left out: a shutter's curtain rolled up.
    var clipTop: Float = .greatestFiniteMagnitude
    /// The part of the wall it is fixed to (`CityStructure.assignFacades`), which it goes with, or 0.
    var part: UInt32 = 0
    /// For a window unit: which of its groups are drawn (`WindowOption`), its signboard's lettering and its storey.
    var options: UInt16 = 0
    var sign: UInt8 = 0
    var storey: UInt8 = 0

    static let mitreStart: UInt8 = 1
    static let mitreEnd: UInt8 = 2
    /// Too small to be worth drawing past the near range.
    static let nearOnly: UInt8 = 4
    /// Casts a shadow (close up).
    static let shadow: UInt8 = 8

    /// A point of the piece's own frame in the world.
    @inline(__always) func world(_ p: float3) -> float3 {
        origin + face.right * (p.x * scale.x) + float3(0, p.y * scale.y, 0) + face.out * (p.z * scale.z)
    }
}

/// A plain block of trim drawn in one of the city's materials: a parapet cap, a quoin, a string course, a storefront's
/// frame. `back` is the face against the wall, left out.
struct FacadeBox {
    var min: float3
    var max: float3
    var mat: CityMat
    var tint: UInt8
    var back: FacadeFace?
    var nearOnly = false
    /// The part of the wall it is fixed to (`CityStructure.assignFacades`), which it goes with, or 0.
    var part: UInt32 = 0
    /// Not drawn as it is where a window unit is drawn over it (`Planner.undrawn`).
    var drawn = true
}

/// A pane of glass the kit has no piece for (storefronts, modern frames): a rectangle on a wall, `depth` in from its face.
struct FacadePane {
    var face: FacadeFace
    /// Bottom middle, on the wall's face.
    var origin: float3
    var width: Float
    var height: Float
    var depth: Float
    var look: UInt8
    var glass: UInt8
}

/// Weathering laid over a wall: dark streaks under a sill or a parapet, grime at the foot. Drawn darkening what is behind.
struct FacadeDecal {
    enum Kind: UInt8 { case underSill = 1, foot = 2, parapet = 3 }
    var face: FacadeFace
    /// Bottom left, seen from outside, on the wall's face.
    var origin: float3
    var width: Float
    var height: Float
    var kind: Kind
    var seed: UInt8
}

/// What can be seen behind a window: the room as it is, or blinds or curtains drawn. Bits of `FacadePiece.look`.
enum FacadeGlassLook {
    static let blinds: UInt8 = 1
    static let curtains: UInt8 = 2
    static let nets: UInt8 = 4
    /// A shop's display window: clearer glass.
    static let shop: UInt8 = 8
    /// How far blinds come down, in eighths (bits 4-6).
    static func blinds(_ eighths: Int) -> UInt8 { blinds | UInt8(Swift.min(7, Swift.max(0, eighths)) << 4) }
}

/// Colours the kit's painted frames can be given (index 0 leaves them as they come).
enum FacadePaint {
    static let colors: [float3] = [
        float3(1, 1, 1),                // as textured
        float3(0.80, 0.80, 0.77),       // white
        float3(0.74, 0.68, 0.55),       // cream
        float3(0.07, 0.14, 0.10),       // dark green
        float3(0.035, 0.035, 0.04),     // black
        float3(0.20, 0.05, 0.04),       // oxblood
        float3(0.06, 0.08, 0.15),       // navy
        float3(0.20, 0.14, 0.09),       // bronze
        float3(0.42, 0.43, 0.44),       // grey
        float3(0.55, 0.47, 0.36),       // stone
        float3(0.56, 0.57, 0.58),       // mill aluminium
        float3(0.085, 0.065, 0.05),     // dark bronze aluminium
        float3(0.23, 0.29, 0.23),       // sage
        float3(0.33, 0.10, 0.06),       // brick red
        float3(0.09, 0.095, 0.10),      // charcoal
        float3(0.26, 0.15, 0.075),      // stained wood
    ]
    static let white: UInt8 = 1, cream: UInt8 = 2, green: UInt8 = 3, black: UInt8 = 4, oxblood: UInt8 = 5, navy: UInt8 = 6
    static let bronze: UInt8 = 7, grey: UInt8 = 8, stone: UInt8 = 9
    static let aluminium: UInt8 = 10, darkBronze: UInt8 = 11, sage: UInt8 = 12, brickRed: UInt8 = 13, charcoal: UInt8 = 14, stained: UInt8 = 15
}

/// Everything dressing the city's facades, sorted by the chunk it is in (`CityModel.chunkIndex`).
final class FacadeSet {
    var pieces: [FacadePiece] = []
    var boxes: [FacadeBox] = []
    var panes: [FacadePane] = []
    var decals: [FacadeDecal] = []
    /// The doorways in the outer walls, for the doors to be hung in (`DoorField.plan`).
    var doorways: [DoorSite] = []
    private(set) var pieceRanges: [Range<Int>] = []
    private(set) var boxRanges: [Range<Int>] = []
    private(set) var paneRanges: [Range<Int>] = []
    private(set) var decalRanges: [Range<Int>] = []
    /// Each chunk's facade work, as an AABB (empty where there is none).
    private(set) var bounds: [AABB] = []
    var isEmpty: Bool { pieces.isEmpty && boxes.isEmpty }

    func finalize(_ city: CityModel) {
        let n = city.chunksPerSide * city.chunksPerSide
        func sortInto<T>(_ list: inout [T], _ key: (T) -> Int) -> [Range<Int>] {
            var counts = [Int](repeating: 0, count: n + 1)
            let keys = list.map(key)
            for k in keys { counts[k + 1] += 1 }
            for i in 0..<n { counts[i + 1] += counts[i] }
            var at = counts
            var sorted = [T?](repeating: nil, count: list.count)
            for (i, k) in keys.enumerated() {
                sorted[at[k]] = list[i]
                at[k] += 1
            }
            list = sorted.map { $0! }
            return (0..<n).map { counts[$0]..<counts[$0 + 1] }
        }
        pieceRanges = sortInto(&pieces) { city.chunkIndex($0.origin.x, $0.origin.z) }
        boxRanges = sortInto(&boxes) { city.chunkIndex(($0.min.x + $0.max.x) * 0.5, ($0.min.z + $0.max.z) * 0.5) }
        paneRanges = sortInto(&panes) { city.chunkIndex($0.origin.x, $0.origin.z) }
        decalRanges = sortInto(&decals) { city.chunkIndex($0.origin.x, $0.origin.z) }
        let empty = AABB(min: float3(repeating: .greatestFiniteMagnitude), max: float3(repeating: -.greatestFiniteMagnitude))
        bounds = [AABB](repeating: empty, count: n)
        func grow(_ i: Int, _ lo: float3, _ hi: float3) {
            bounds[i].min = simd_min(bounds[i].min, lo)
            bounds[i].max = simd_max(bounds[i].max, hi)
        }
        for i in 0..<n {
            // Pieces reach at most a few metres from their anchor (a fire escape's stair, a run of cornice).
            for p in pieces[pieceRanges[i]] {
                let reach = Swift.max(p.scale.x, 1) * 3.2 + 4.5
                grow(i, p.origin - float3(reach, 3, reach), p.origin + float3(reach, reach + 2, reach))
            }
            for b in boxes[boxRanges[i]] { grow(i, b.min, b.max) }
            for p in panes[paneRanges[i]] { grow(i, p.origin - float3(p.width, 0.5, p.width), p.origin + float3(p.width, p.height + 0.5, p.width)) }
            for d in decals[decalRanges[i]] { grow(i, d.origin - float3(1, 1, 1), d.origin + float3(d.width + 1, d.height + 1, d.width + 1)) }
        }
    }

    func isEmpty(chunk: Int) -> Bool {
        guard chunk < pieceRanges.count else { return true }
        return pieceRanges[chunk].isEmpty && boxRanges[chunk].isEmpty && paneRanges[chunk].isEmpty && decalRanges[chunk].isEmpty
    }
}

/// Works out the dressing of every building the builder recorded. Run once the city is finalized (it looks round the
/// city's boxes for room, chunk by chunk).
enum FacadePlanner {
    /// Leaves every facade bare (`SLIPSTREAM_NOFACADES=1`): for comparing.
    static let disabled = ProcessInfo.processInfo.environment["SLIPSTREAM_NOFACADES"] != nil
    /// Says what stops each fire escape, shutter or pipe (`SLIPSTREAM_FACADE_DEBUG=1`).
    static let debug = ProcessInfo.processInfo.environment["SLIPSTREAM_FACADE_DEBUG"] != nil

    static func plan(_ b: CityBuilder) {
        let city = b.city
        let set = FacadeSet()
        guard !disabled else {
            set.finalize(city)
            city.facades = set
            return
        }
        let t0 = Date()
        let planner = Planner(b: b, set: set)
        for r in b.records { planner.dress(r) }
        set.finalize(city)
        city.facades = set
        if debug {
            var paints = [Int](repeating: 0, count: 16)
            for p in set.pieces where p.module.windowUnit != nil { paints[Int(p.paint & 15)] += 1 }
            print("facades: window paints \(paints)")
        }
        print(String(format: "facades: %d pieces, %d trim blocks, %d panes, %d weathering decals, %d fire escapes, in %.2f s",
                     set.pieces.count, set.boxes.count, set.panes.count, set.decals.count, planner.fireEscapes, Date().timeIntervalSince(t0)))
    }

    /// The look of one building's outside, from what it is and what it's built of.
    struct Theme {
        var window: FacadeModule?
        var door: FacadeModule?
        var paint: UInt8 = 0
        var crown = false
        var coping = false
        var cap: (CityMat, UInt8)? = (.concrete, CityTint.lightConcrete)
        var plinth = false
        var quoins = false
        var stringCourses = false
        var storefront = false
        var cornerBoards = false
        var fireEscape = false
        var gutters = false
        var downPipes = false
        var trim: (CityMat, UInt8) = (.dressed, CityTint.limestone)
        var windows: WindowDress!
    }

    final class Planner {
        let b: CityBuilder
        let set: FacadeSet
        let city: CityModel
        var fireEscapes = 0

        init(b: CityBuilder, set: FacadeSet) {
            self.b = b
            self.set = set
            city = b.city
        }

        // MARK: what goes where

        func theme(_ r: BuildingRecord, _ rng: inout SplitMix) -> Theme {
            let s = r.spec
            var t = Theme()
            let masonry = s.wallMat == .brick || s.wallMat == .sootbrick
            let rendered = s.wallMat == .plaster || s.wallMat == .limewash || s.wallMat == .linen
            let stone = s.wallMat == .dressed || s.wallMat == .ashlar || s.wallMat == .sandstone
            let paints: [UInt8] = [FacadePaint.white, FacadePaint.cream, FacadePaint.green, FacadePaint.black, FacadePaint.oxblood, FacadePaint.navy]
            switch s.facade {
            case .house:
                t.window = .winPlainPair
                t.paint = rng.chance(0.75) ? FacadePaint.white : paints[rng.int(paints.count)]
                t.cornerBoards = s.wallMat == .wood
                t.gutters = s.roof == .gable
                t.coping = false
                t.cap = s.roof == .flat ? (.concrete, CityTint.lightConcrete) : nil
                t.trim = (.white, 0)
            case .apartment:
                t.window = .winSash
                t.door = .doorClassic
                t.paint = paints[rng.int(paints.count)]
                t.crown = masonry || rendered || stone
                t.plinth = true
                t.quoins = masonry && rng.chance(0.6)
                t.stringCourses = masonry
                t.fireEscape = masonry && r.spec.floors >= 3 && rng.chance(0.75)
                t.cap = (.dressed, CityTint.lightConcrete)
            case .shop:
                t.window = .winSashPair
                t.paint = paints[rng.int(paints.count)]
                t.storefront = true
                t.crown = true
                t.quoins = masonry && rng.chance(0.4)
                t.fireEscape = masonry && r.spec.floors >= 3 && rng.chance(0.6)
                t.cap = (.dressed, CityTint.lightConcrete)
            case .office:
                t.window = .winSteel
                t.door = .doorSteel
                t.coping = true
                t.plinth = !rendered || rng.chance(0.5)
                t.stringCourses = masonry && rng.chance(0.5)
                t.downPipes = rng.chance(0.5)
                t.cap = (.concrete, CityTint.lightConcrete)
            case .warehouse:
                t.window = .winSteelWide
                t.door = rng.chance(0.5) ? .doorSteel : nil
                t.coping = true
                t.downPipes = true
                t.cap = (.steel, CityTint.lightConcrete)
            case .stone:
                t.window = .winSash
                t.door = .doorClassic
                t.paint = rng.chance(0.5) ? FacadePaint.cream : FacadePaint.white
                t.crown = true
                t.plinth = true
                t.cap = (.dressed, CityTint.limestone)
            case .condo, .curtain, .ribbon:
                t.window = nil
                t.coping = true
                t.cap = (.steel, CityTint.lightConcrete)
            case .none:
                t.window = nil
            }
            return t
        }

        /// The along-wall coordinate of a point (world x for north/south walls, z for west/east).
        struct Wall {
            let face: FacadeFace
            /// Where the outer face is (z for north/south, x for west/east).
            let plane: Float
            /// The wall's run along x or z, and its middle.
            let lo: Float, hi: Float, mid: Float, hw: Float
            var alongX: Bool { face == .north || face == .south }

            /// A point on the face at `a` along it and height y, pushed `out` metres out.
            func point(_ a: Float, _ y: Float, out: Float = 0) -> float3 {
                let o = face.out
                return alongX ? float3(a, y, plane + o.z * out) : float3(plane + o.x * out, y, a)
            }

            /// Whether `face.right` runs toward increasing a.
            var rightIncreases: Bool { (alongX ? face.right.x : face.right.z) > 0 }

            /// The left end of a run from a0 to a1, seen from outside.
            func leftEnd(_ a0: Float, _ a1: Float) -> Float { rightIncreases ? a0 : a1 }
        }

        func walls(_ r: BuildingRecord) -> [Wall] {
            let s = r.spec
            let t = CityBuilder.wall
            return Side.allCases.map { side in
                let face = FacadeFace(side)
                switch side {
                case .north: return Wall(face: face, plane: s.z0, lo: s.x0, hi: s.x1, mid: (s.x0 + s.x1) * 0.5, hw: (s.x1 - s.x0) * 0.5)
                case .south: return Wall(face: face, plane: s.z1, lo: s.x0, hi: s.x1, mid: (s.x0 + s.x1) * 0.5, hw: (s.x1 - s.x0) * 0.5)
                case .west: return Wall(face: face, plane: s.x0, lo: s.z0 + t, hi: s.z1 - t, mid: (s.z0 + s.z1) * 0.5, hw: (s.z1 - s.z0) * 0.5)
                case .east: return Wall(face: face, plane: s.x1, lo: s.z0 + t, hi: s.z1 - t, mid: (s.z0 + s.z1) * 0.5, hw: (s.z1 - s.z0) * 0.5)
                }
            }
        }

        /// Where on a wall its door is (along it), if it has one.
        func doorAt(_ r: BuildingRecord, _ w: Wall) -> Float? {
            for d in r.doors {
                let onPlane = w.alongX ? abs(d.z - w.plane) < 0.05 : abs(d.x - w.plane) < 0.05
                if onPlane { return w.alongX ? d.x : d.z }
            }
            return nil
        }

        /// Whether nothing of the city's (but the building itself) is in a box: room for a fire escape or a shutter.
        func clear(_ box: AABB) -> Bool {
            let c0 = city.chunkIndex(box.min.x - 8, box.min.z - 8), c1 = city.chunkIndex(box.max.x + 8, box.max.z + 8)
            let cps = city.chunksPerSide
            for cz in (c0 / cps)...(c1 / cps) {
                for cx in (c0 % cps)...(c1 % cps) {
                    let c = city.chunks[cz * cps + cx]
                    guard c.bounds.overlaps(box) else { continue }
                    for i in c.boxes {
                        let bx = city.boxes[i]
                        if bx.flags & CityBox.hidden != 0 && bx.flags & CityBox.solid == 0 { continue }
                        if bx.aabb.overlaps(box) {
                            if FacadePlanner.debug { print("facades: blocked by \(bx.mat) box \(bx.min) - \(bx.max) flags \(bx.flags)") }
                            return false
                        }
                    }
                }
            }
            return true
        }

        // MARK: one building

        func dress(_ r: BuildingRecord) {
            let s = r.spec
            var rng = SplitMix(0xFACA_DE00 &+ UInt64(r.id) &* 0x9E37_79B9)
            var th = theme(r, &rng)
            th.windows = WindowDress(r, paint: th.paint)
            let style = s.facade.style
            let n = s.floors
            let fh = r.fh
            let base = r.base
            let parapet: Float = s.roof == .flat ? 1.0 : 0
            let wallTop = base + Float(n) * fh + parapet
            let windowTop = Float(n) * fh + 1.0
            let section = DecorSections.index(r.center.x, r.center.y)
            let glassColor = s.glass & 7
            let ws = walls(r)
            // Fire escape: one, over a column of windows on a long wall clear of the door, if there's room.
            var fireEscape: (Wall, Float)?
            if th.fireEscape {
                fireEscape = placeFireEscape(r, ws, style: style, fh: fh, wallTop: wallTop)
            }

            for w in ws {
                let door = doorAt(r, w)
                let centres = style.windowCentres(halfWidth: w.hw)
                var doorBand: (Float, Float)?
                if let d = door { doorBand = (d - 1.05, d + 1.05) }

                // Windows.
                for f in 0..<n {
                    let y0 = base + Float(f) * fh
                    guard style.floorHasWindows(f, height: windowTop) else { continue }
                    for c in centres {
                        if f == 0, let d = door, abs(c - (d - w.mid)) < style.sp * 0.5 { continue }
                        let a = w.mid + c
                        if f == 0 && th.storefront {
                            storefront(w, a: a, y0: y0, style: style, rng: &rng, theme: th, section: section, glass: glassColor, bay: Int((c / style.sp).rounded()))
                        } else {
                            window(w, a: a, y0: y0, style: style, theme: th, rng: &rng, glass: glassColor, storey: f)
                        }
                        // Grime run off the sill, down to the window under it (or the foot of the wall).
                        let below = f == 0 ? style.sill - 0.05 : Swift.min(1.3, style.sill + fh - style.head - 0.15)
                        if below > 0.3 && !(f == 0 && th.storefront) {
                            let width = style.ww + 0.3
                            let left = w.leftEnd(a - width * 0.5, a + width * 0.5)
                            set.decals.append(FacadeDecal(face: w.face, origin: w.point(left, y0 + style.sill - below), width: width, height: below - 0.02,
                                                          kind: .underSill, seed: UInt8(truncatingIfNeeded: rng.next())))
                        }
                    }
                }
                // The door.
                if let d = door {
                    let y0 = base
                    let h = Swift.min(2.5, fh - 0.4)
                    doorway(w, a: d, y0: y0, height: h, theme: th, rng: &rng, section: section)
                    set.doorways.append(DoorSite(record: r.id, face: w.face, origin: w.point(d, y0),
                                                 dressing: th.storefront ? .storefront : th.door == .doorClassic ? .classic : th.door != nil ? .steel
                                                     : th.window == .winSteelWide ? .yard : .plain, paint: th.paint))
                }

                // Runs along the wall: plinth and foot grime round the door, string courses, the crown under the parapet.
                let runs: [(Float, Float)] = {
                    guard let band = doorBand else { return [(w.lo, w.hi)] }
                    return [(w.lo, band.0), (band.1, w.hi)].filter { $0.1 - $0.0 > 0.4 }
                }()
                // West and east walls run between the north and south ones: their runs reach out to the corners
                // through the north and south walls' thickness, so mitred trim meets.
                let cornerLo = w.alongX ? w.lo : w.lo - CityBuilder.wall
                let cornerHi = w.alongX ? w.hi : w.hi + CityBuilder.wall
                for (a0, a1) in runs {
                    let ra0 = abs(a0 - w.lo) < 0.01 ? cornerLo : a0
                    let ra1 = abs(a1 - w.hi) < 0.01 ? cornerHi : a1
                    if th.plinth {
                        strip(.plinth, w, a0: ra0, a1: ra1, y: base - 0.35, mitreLo: abs(a0 - w.lo) < 0.01, mitreHi: abs(a1 - w.hi) < 0.01,
                              paint: WallTrimPaint.plinth(r))
                    }
                    let foot = base - 0.4
                    let left = w.leftEnd(ra0, ra1)
                    set.decals.append(FacadeDecal(face: w.face, origin: w.point(left, foot), width: ra1 - ra0, height: 1.4, kind: .foot,
                                                  seed: UInt8(truncatingIfNeeded: rng.next())))
                }
                if th.crown && s.roof == .flat {
                    strip(.crown, w, a0: cornerLo, a1: cornerHi, y: wallTop - 0.75, mitreLo: true, mitreHi: true, shadow: true, paint: WallTrimPaint.crown(r))
                } else if th.coping && s.roof == .flat {
                    strip(.coping, w, a0: cornerLo, a1: cornerHi, y: wallTop - 0.32, mitreLo: true, mitreHi: true, paint: WallTrimPaint.coping(r))
                }
                if s.roof == .flat {
                    // Streaks run down from the parapet.
                    let left = w.leftEnd(cornerLo, cornerHi)
                    let top = wallTop - (th.crown ? 0.75 : th.coping ? 0.32 : 0)
                    set.decals.append(FacadeDecal(face: w.face, origin: w.point(left, top - 1.1), width: cornerHi - cornerLo, height: 1.1, kind: .parapet,
                                                  seed: UInt8(truncatingIfNeeded: rng.next())))
                }
                if th.stringCourses && n >= 2 {
                    for f in 1..<n {
                        let y = base + Float(f) * fh
                        trimBand(w, a0: cornerLo, a1: cornerHi, y0: y - 0.12, y1: y + 0.1, out: 0.045, mat: .concrete, tint: CityTint.lightConcrete)
                    }
                }
                if th.storefront && n >= 2 {
                    shopEntablature(w, base: base, style: style, fh: fh, theme: th, rng: &rng, skip: fireEscape.flatMap { $0.0.face == w.face ? $0.1 : nil })
                }
            }

            if let cap = th.cap, s.roof == .flat { parapetCap(s, top: wallTop, mat: cap.0, tint: cap.1, overhang: th.crown ? 0.02 : 0.05) }
            if th.quoins { quoins(s, base: base, top: wallTop - (th.crown ? 0.75 : 0.1), mat: th.trim.0, tint: CityTint.wall(1), rng: &rng) }
            if th.cornerBoards { cornerBoards(s, base: base, top: base + Float(n) * fh) }
            if th.gutters { gutters(r, rng: &rng) }
            if th.downPipes && s.roof == .flat { downPipes(r, ws, wallTop: wallTop, rng: &rng) }
            if let (w, a) = fireEscape { buildFireEscape(r, w, a: a, fh: fh) }
        }

        // MARK: windows and doors

        func glassLook(_ rng: inout SplitMix, shop: Bool = false) -> UInt8 {
            if shop { return FacadeGlassLook.shop }
            let roll = rng.float()
            if roll < 0.28 { return FacadeGlassLook.blinds(1 + rng.int(5)) }
            if roll < 0.46 { return FacadeGlassLook.curtains }
            if roll < 0.56 { return FacadeGlassLook.nets }
            return 0
        }

        func window(_ w: Wall, a: Float, y0: Float, style: FacadeStyle, theme th: Theme, rng: inout SplitMix, glass: UInt8, storey: Int) {
            let width = style.ww, height = style.head - style.sill
            let bottom = y0 + style.sill
            // (The slim frame of a glassy building's window is met by shots, as it always was.)
            if th.window == nil {
                undrawn { frameBoxes(w, a0: a - width * 0.5, a1: a + width * 0.5, y0: bottom, y1: bottom + height, member: 0.05, depth: 0.1, mat: .steel,
                                     tint: CityTint.lightConcrete) }
            }
            windowUnit(w, a: a, bottom: bottom, dress: th.windows, storey: storey, look: glassLook(&rng), glass: glass)
        }

        /// Four members round an opening, set into it from `depth` behind the face to 2 cm proud.
        func frameBoxes(_ w: Wall, a0: Float, a1: Float, y0: Float, y1: Float, member m: Float, depth: Float, mat: CityMat, tint: UInt8) {
            reveal(w, a0: a0, a1: a0 + m, y0: y0, y1: y1, d0: -depth, d1: 0.02, mat: mat, tint: tint)
            reveal(w, a0: a1 - m, a1: a1, y0: y0, y1: y1, d0: -depth, d1: 0.02, mat: mat, tint: tint)
            reveal(w, a0: a0 + m, a1: a1 - m, y0: y1 - m, y1: y1, d0: -depth, d1: 0.02, mat: mat, tint: tint)
            reveal(w, a0: a0 + m, a1: a1 - m, y0: y0, y1: y0 + m, d0: -depth, d1: 0.02, mat: mat, tint: tint)
        }

        /// A block from d0 to d1 out of the wall's face (negative: into its thickness), a0..a1 along it.
        func reveal(_ w: Wall, a0: Float, a1: Float, y0: Float, y1: Float, d0: Float, d1: Float, mat: CityMat, tint: UInt8, nearOnly: Bool = false,
                    back: Bool = false) {
            let p0 = w.point(a0, y0, out: d0), p1 = w.point(a1, y1, out: d1)
            // (The face against the wall is the one turned from the street. It was the street's that was left out.)
            let hidden: FacadeFace = w.face == .north ? .south : w.face == .south ? .north : w.face == .west ? .east : .west
            set.boxes.append(FacadeBox(min: simd_min(p0, p1), max: simd_max(p0, p1), mat: mat, tint: tint, back: back ? hidden : nil, nearOnly: nearOnly))
        }

        func storefront(_ w: Wall, a: Float, y0: Float, style: FacadeStyle, rng: inout SplitMix, theme th: Theme, section: Int, glass: UInt8,
                        bay: Int) {
            let width = style.ww
            let a0 = a - width * 0.5, a1 = a + width * 0.5
            let bottom = y0 + style.sill, top = y0 + style.head
            let tint = th.paint
            let metal: (CityMat, UInt8) = tint == FacadePaint.black || tint == FacadePaint.navy ? (.iron, 0) : (.metal, 6)
            // The frame, a transom bar and, wide enough, a mullion.
            // (All met by shots and bodies as it is here, and drawn as a shop front that takes it in: `shopUnit`.)
            let m: Float = 0.07
            undrawn {
            frameBoxes(w, a0: a0, a1: a1, y0: bottom, y1: top, member: m, depth: 0.16, mat: metal.0, tint: metal.1)
            let transom = top - 0.62
            reveal(w, a0: a0 + m, a1: a1 - m, y0: transom - 0.035, y1: transom + 0.035, d0: -0.14, d1: -0.02, mat: metal.0, tint: metal.1)
            if width > 2.2 { reveal(w, a0: a - 0.03, a1: a + 0.03, y0: bottom + m, y1: transom - 0.035, d0: -0.14, d1: -0.04, mat: metal.0, tint: metal.1) }
            // The panel under the glass.
            reveal(w, a0: a0 - 0.06, a1: a1 + 0.06, y0: y0 + 0.02, y1: bottom, d0: 0, d1: 0.05, mat: .wood, tint: CityTint.wall(rng.int(12)), back: true)
            reveal(w, a0: a0 - 0.08, a1: a1 + 0.08, y0: bottom - 0.04, y1: bottom + 0.02, d0: 0, d1: 0.09, mat: .dressed, tint: CityTint.lightConcrete, back: true)
            }
            let look = glassLook(&rng, shop: true)
            let before = set.pieces.count
            // Some have a roller shutter, some of those half down.
            if rng.chance(0.4) {
                shutter(w, a: a, top: top, width: width + 0.16, curtain: .rsWindowCurtain, box: .rsWindowBox, kitWidth: 2.1,
                        drop: rng.chance(0.5) ? rng.range(0.15, 0.6) : 0, graffiti: rng.chance(section == DecorSections.graffitiSection ? 0.55 : 0.2))
            }
            shopUnit(w, a: a, bottom: bottom, height: top - bottom, dress: th.windows, bay: bay, shuttered: set.pieces.count > before, look: look, glass: glass)
        }

        func shutter(_ w: Wall, a: Float, top: Float, width: Float, curtain: FacadeModule, box: FacadeModule, kitWidth: Float, drop: Float, graffiti: Bool) {
            let o = w.point(a, top)
            let room = AABB(min: simd_min(w.point(a - width * 0.5, top - drop - 0.05, out: 0.02), w.point(a + width * 0.5, top + 0.32, out: 0.32)),
                            max: simd_max(w.point(a - width * 0.5, top - drop - 0.05, out: 0.02), w.point(a + width * 0.5, top + 0.32, out: 0.32)))
            guard clear(room) else { return }
            let sx = width / kitWidth
            let layer: UInt8 = graffiti ? (box == .rsDoorBox ? FacadeLayers.rsDoorGraffiti : FacadeLayers.rsWindowGraffiti) : 255
            set.pieces.append(FacadePiece(module: box, face: w.face, flags: FacadePiece.shadow, layer: layer, origin: o, scale: float3(sx, 1, 1)))
            if drop > 0.05 {
                // The curtain hangs from inside the housing: raise it so only `drop` of it shows under the box.
                let length: Float = curtain == .rsDoorCurtain ? 2.1 : 1.5507
                var c = FacadePiece(module: curtain, face: w.face, layer: layer, origin: w.point(a, top + length - drop), scale: float3(sx, 1, 1))
                c.clipTop = -(length - drop)
                set.pieces.append(c)
            }
        }

        func doorway(_ w: Wall, a: Float, y0: Float, height: Float, theme th: Theme, rng: inout SplitMix, section: Int) {
            if th.storefront {
                let metal: (CityMat, UInt8) = (.iron, 0)
                frameBoxes(w, a0: a - 0.8, a1: a + 0.8, y0: y0 - 0.01, y1: y0 + height, member: 0.07, depth: 0.16, mat: metal.0, tint: metal.1)
                if rng.chance(0.5) {
                    shutter(w, a: a, top: y0 + height + 0.07, width: 1.76, curtain: .rsDoorCurtain, box: .rsDoorBox, kitWidth: 1.08, drop: 0,
                            graffiti: rng.chance(section == DecorSections.graffitiSection ? 0.5 : 0.15))
                }
                return
            }
            if let m = th.door {
                let open = m.opening
                var p = FacadePiece(module: m, face: w.face, flags: FacadePiece.shadow, paint: m == .doorClassic ? th.paint : 0, origin: w.point(a, y0))
                // The steel door's reveal is deeper than the city's walls: squeeze it to their thickness.
                p.scale = float3(1.6 / open.x, height / open.y, m == .doorSteel ? 0.6 : 1)
                p.glass = 0
                p.look = FacadeGlassLook.shop
                set.pieces.append(p)
                return
            }
            if th.window == .winSteelWide {
                // A loading door: a steel frame and a roller shutter's housing over it, rolled up.
                frameBoxes(w, a0: a - 0.8, a1: a + 0.8, y0: y0 - 0.01, y1: y0 + height, member: 0.08, depth: 0.25, mat: .steel, tint: 6)
                shutter(w, a: a, top: y0 + height + 0.08, width: 1.8, curtain: .rsDoorCurtain, box: .rsDoorBox, kitWidth: 1.08, drop: 0,
                        graffiti: rng.chance(section == DecorSections.graffitiSection ? 0.6 : 0.2))
                return
            }
            // A plain painted architrave.
            let (mat, tint): (CityMat, UInt8) = th.paint == FacadePaint.white || th.paint == 0 ? (.white, 0) : (.wood, CityTint.wall(rng.int(12)))
            let m: Float = 0.11
            reveal(w, a0: a - 0.8 - m, a1: a - 0.8, y0: y0 - 0.01, y1: y0 + height + m, d0: 0, d1: 0.035, mat: mat, tint: tint, back: true)
            reveal(w, a0: a + 0.8, a1: a + 0.8 + m, y0: y0 - 0.01, y1: y0 + height + m, d0: 0, d1: 0.035, mat: mat, tint: tint, back: true)
            reveal(w, a0: a - 0.8 - m - 0.04, a1: a + 0.8 + m + 0.04, y0: y0 + height + m, y1: y0 + height + m + 0.12, d0: 0, d1: 0.06, mat: mat, tint: tint, back: true)
        }

        // MARK: runs of trim

        /// Repeats a strip piece from a0 to a1 along a wall, its bottom at y, scaled to fit; mitred at the ends that
        /// turn a corner.
        func strip(_ m: FacadeModule, _ w: Wall, a0: Float, a1: Float, y: Float, mitreLo: Bool, mitreHi: Bool, shadow: Bool = false, paint: UInt8 = 0) {
            let length = a1 - a0
            guard length > 0.3 else { return }
            let unit: Float = m == .gutter ? 1.5 : 3.0
            let count = Swift.max(1, Int((length / unit).rounded()))
            let s = length / (Float(count) * unit)
            // Pieces go left to right seen from outside.
            let inc = w.rightIncreases
            let mitreLeft = inc ? mitreLo : mitreHi, mitreRight = inc ? mitreHi : mitreLo
            for k in 0..<count {
                let along = inc ? a0 + Float(k) * unit * s : a1 - Float(k) * unit * s
                var flags: UInt8 = shadow ? FacadePiece.shadow : 0
                if k == 0 && mitreLeft { flags |= FacadePiece.mitreStart }
                if k == count - 1 && mitreRight { flags |= FacadePiece.mitreEnd }
                set.pieces.append(FacadePiece(module: m, face: w.face, flags: flags, paint: paint, origin: w.point(along, y), scale: float3(s, 1, 1)))
            }
        }

        /// A band of trim across a wall, corner to corner: west and east walls' bands stop at the others' so they
        /// don't overlap at the corners.
        func trimBand(_ w: Wall, a0: Float, a1: Float, y0: Float, y1: Float, out: Float, mat: CityMat, tint: UInt8) {
            let lo = w.alongX ? a0 - out : a0 + out, hi = w.alongX ? a1 + out : a1 - out
            reveal(w, a0: lo, a1: hi, y0: y0, y1: y1, d0: 0, d1: out, mat: mat, tint: tint, back: true)
        }

        /// The storefronts' entablature: a fascia for the shop's name over the windows and a cornice on it.
        func shopEntablature(_ w: Wall, base: Float, style: FacadeStyle, fh: Float, theme th: Theme, rng: inout SplitMix, skip: Float?) {
            let y0 = base + style.head + 0.12, y1 = base + fh - 0.16
            guard y1 - y0 > 0.2 else { return }
            let tint = CityTint.wall(rng.int(12))
            var spans: [(Float, Float)] = [(w.lo - 0.05, w.hi + 0.05)]
            if let s = skip { spans = [(w.lo - 0.05, s - 2.55), (s + 2.55, w.hi + 0.05)].filter { $0.1 - $0.0 > 0.5 } }
            for (a0, a1) in spans {
                reveal(w, a0: a0, a1: a1, y0: y0, y1: y1, d0: 0, d1: 0.06, mat: .wood, tint: tint, back: true)
                reveal(w, a0: a0 - 0.05, a1: a1 + 0.05, y0: y1, y1: y1 + 0.14, d0: 0, d1: 0.2, mat: .dressed, tint: CityTint.lightConcrete, back: true)
            }
        }

        /// A cap along the top of the parapet: the north and south walls' run corner to corner, the west and east ones
        /// between them, so none overlap.
        func parapetCap(_ s: BuildingSpec, top: Float, mat: CityMat, tint: UInt8, overhang o: Float) {
            let t = CityBuilder.wall
            let h: Float = 0.08
            set.boxes.append(FacadeBox(min: float3(s.x0 - o, top, s.z0 - o), max: float3(s.x1 + o, top + h, s.z0 + t + 0.02), mat: mat, tint: tint))
            set.boxes.append(FacadeBox(min: float3(s.x0 - o, top, s.z1 - t - 0.02), max: float3(s.x1 + o, top + h, s.z1 + o), mat: mat, tint: tint))
            set.boxes.append(FacadeBox(min: float3(s.x0 - o, top, s.z0 + t + 0.02), max: float3(s.x0 + t + 0.02, top + h, s.z1 - t - 0.02), mat: mat, tint: tint))
            set.boxes.append(FacadeBox(min: float3(s.x1 - t - 0.02, top, s.z0 + t + 0.02), max: float3(s.x1 + o, top + h, s.z1 - t - 0.02), mat: mat, tint: tint))
        }

        /// Stone quoins at the four corners: courses 0.3 m high, long and short in turn, wrapping each corner.
        func quoins(_ s: BuildingSpec, base: Float, top: Float, mat: CityMat, tint: UInt8, rng: inout SplitMix) {
            let course: Float = 0.32, proud: Float = 0.025
            let count = Int((top - base) / course)
            guard count > 2 else { return }
            let corners: [(Float, Float, Float, Float)] = [(s.x0, s.z0, 1, 1), (s.x1, s.z0, -1, 1), (s.x0, s.z1, 1, -1), (s.x1, s.z1, -1, -1)]
            for (cx, cz, dx, dz) in corners {
                for k in 0..<count {
                    let y0 = base + Float(k) * course + 0.01, y1 = y0 + course - 0.02
                    let long = k % 2 == 0
                    let lx: Float = long ? 0.6 : 0.34, lz: Float = long ? 0.34 : 0.6
                    // The face along x (north or south), wrapping the corner.
                    let zOut = cz - dz * proud
                    let x0 = Swift.min(cx - dx * proud, cx + dx * lx), x1 = Swift.max(cx - dx * proud, cx + dx * lx)
                    set.boxes.append(FacadeBox(min: float3(x0, y0, Swift.min(cz, zOut)), max: float3(x1, y1, Swift.max(cz, zOut)), mat: mat, tint: tint,
                                               back: dz > 0 ? .south : .north))
                    // The face along z (west or east), from the corner on.
                    let xOut = cx - dx * proud
                    let z0 = Swift.min(cz, cz + dz * lz), z1 = Swift.max(cz, cz + dz * lz)
                    set.boxes.append(FacadeBox(min: float3(Swift.min(cx, xOut), y0, z0), max: float3(Swift.max(cx, xOut), y1, z1), mat: mat, tint: tint,
                                               back: dx > 0 ? .east : .west))
                }
            }
        }

        /// White boards up the corners of a clapboard house.
        func cornerBoards(_ s: BuildingSpec, base: Float, top: Float) {
            let w: Float = 0.12, p: Float = 0.025
            for (cx, cz, dx, dz) in [(s.x0, s.z0, Float(1), Float(1)), (s.x1, s.z0, -1, 1), (s.x0, s.z1, 1, -1), (s.x1, s.z1, -1, -1)] {
                let zo = cz - dz * p, xo = cx - dx * p
                set.boxes.append(FacadeBox(min: float3(Swift.min(xo, cx + dx * w), base - 0.05, Swift.min(cz, zo)),
                                           max: float3(Swift.max(xo, cx + dx * w), top, Swift.max(cz, zo)), mat: .white, tint: 0, back: dz > 0 ? .south : .north))
                set.boxes.append(FacadeBox(min: float3(Swift.min(cx, xo), base - 0.05, Swift.min(cz, cz + dz * w)),
                                           max: float3(Swift.max(cx, xo), top, Swift.max(cz, cz + dz * w)), mat: .white, tint: 0, back: dx > 0 ? .east : .west))
            }
        }

        // MARK: rainwater

        /// Gutters along a pitched roof's eaves, with a down pipe at each end of each.
        func gutters(_ r: BuildingRecord, rng: inout SplitMix) {
            let s = r.spec
            let over: Float = 0.5
            let ey = r.base + Float(s.floors) * r.fh
            let alongX = s.x1 - s.x0 >= s.z1 - s.z0
            let faces: [FacadeFace] = alongX ? [.north, .south] : [.west, .east]
            for face in faces {
                // The eave line, as a wall `over` out from the real one.
                let wall: Wall
                switch face {
                case .north: wall = Wall(face: face, plane: s.z0 - over, lo: s.x0 - over, hi: s.x1 + over, mid: 0, hw: 0)
                case .south: wall = Wall(face: face, plane: s.z1 + over, lo: s.x0 - over, hi: s.x1 + over, mid: 0, hw: 0)
                case .west: wall = Wall(face: face, plane: s.x0 - over, lo: s.z0 - over, hi: s.z1 + over, mid: 0, hw: 0)
                case .east: wall = Wall(face: face, plane: s.x1 + over, lo: s.z0 - over, hi: s.z1 + over, mid: 0, hw: 0)
                }
                strip(.gutter, wall, a0: wall.lo, a1: wall.hi, y: ey - 0.03, mitreLo: false, mitreHi: false, paint: WallTrimPaint.gutter(r))
                // Gutter end caps.
                set.pieces.append(FacadePiece(module: .gutterEnd, face: face, flags: FacadePiece.nearOnly, origin: wall.point(wall.leftEnd(wall.lo, wall.hi), ey - 0.03)))
                var endCap = FacadePiece(module: .gutterEnd, face: face, flags: FacadePiece.nearOnly,
                                         origin: wall.point(wall.rightIncreases ? wall.hi : wall.lo, ey - 0.03))
                endCap.scale.x = -1
                set.pieces.append(endCap)
                // A down pipe at each end, back against the wall.
                let realPlane: Float = face == .north ? s.z0 : face == .south ? s.z1 : face == .west ? s.x0 : s.x1
                let real = Wall(face: face, plane: realPlane, lo: wall.lo + over, hi: wall.hi - over, mid: 0, hw: 0)
                for a in [real.lo + 0.22, real.hi - 0.22] {
                    downPipe(real, a: a, top: ey - 0.14, out: over + 0.2, rng: &rng)
                }
            }
        }

        /// Pipes at two corners of a flat-roofed building, from a hopper under the parapet to the ground.
        func downPipes(_ r: BuildingRecord, _ ws: [Wall], wallTop: Float, rng: inout SplitMix) {
            let alongX = r.spec.x1 - r.spec.x0 >= r.spec.z1 - r.spec.z0
            let long = ws.filter { $0.alongX == alongX }
            guard let w = long.first(where: { doorAt(r, $0) == nil }) ?? long.last else { return }
            for a in [w.lo + 0.35, w.hi - 0.35] {
                downPipe(w, a: a, top: wallTop - 0.45, out: nil, rng: &rng)
            }
        }

        /// A down pipe at `a` along a wall from `top` to the ground: a swan neck out to the gutter first if `out` (how
        /// far out the gutter's outlet is) is given.
        func downPipe(_ w: Wall, a: Float, top: Float, out: Float?, rng: inout SplitMix) {
            let axis: Float = 0.13
            let x = w.point(a, 0, out: axis)
            let ground = city.heightAt(x.x, x.z)
            var y1 = top
            if let o = out {
                // The swan neck takes the pipe from under the gutter back to the wall.
                let reach = o - axis
                // The kit's neck steps 0.25 m out going down: turned round (z scaled negative) it steps back in.
                var bend = FacadePiece(module: .pipeBend, face: w.face, flags: FacadePiece.nearOnly, origin: w.point(a, top, out: o))
                bend.scale = float3(1, 1, -reach / 0.245)
                set.pieces.append(bend)
                y1 = top - 0.34
            }
            let shoe: Float = 0.4
            let length = y1 - (ground + shoe)
            guard length > 0.5 else { return }
            let room = AABB(min: simd_min(w.point(a - 0.12, ground + 0.1, out: 0.02), w.point(a + 0.12, y1, out: 0.3)),
                            max: simd_max(w.point(a - 0.12, ground + 0.1, out: 0.02), w.point(a + 0.12, y1, out: 0.3)))
            guard clear(room) else { return }
            let count = Swift.max(1, Int(length.rounded(.up)))
            let sy = length / Float(count)
            for k in 0..<count {
                var p = FacadePiece(module: .pipe, face: w.face, origin: w.point(a, ground + shoe + Float(k) * sy, out: axis))
                p.scale = float3(1, sy, 1)
                set.pieces.append(p)
            }
            set.pieces.append(FacadePiece(module: .pipeShoe, face: w.face, flags: FacadePiece.nearOnly, origin: w.point(a, ground, out: axis + 0.054)))
            var y = ground + 1.6
            while y < y1 - 0.4 {
                var c = FacadePiece(module: .pipeClamp, face: w.face, flags: FacadePiece.nearOnly, origin: w.point(a, y))
                c.scale = float3(1, 1, axis / 0.2)
                set.pieces.append(c)
                y += 2.2
            }
        }

        // MARK: fire escapes

        func placeFireEscape(_ r: BuildingRecord, _ ws: [Wall], style: FacadeStyle, fh: Float, wallTop: Float) -> (Wall, Float)? {
            let n = r.spec.floors
            let alongX = r.spec.x1 - r.spec.x0 >= r.spec.z1 - r.spec.z0
            // The door's wall first (the street), then the other long one.
            let long = ws.filter { $0.alongX == alongX }.sorted { (doorAt(r, $0) != nil ? 0 : 1) < (doorAt(r, $1) != nil ? 0 : 1) }
            for w in long {
                let door = doorAt(r, w)
                let centres = style.windowCentres(halfWidth: w.hw).sorted { abs($0) > abs($1) }
                for c in centres {
                    let a = w.mid + c
                    if abs(c) + 2.6 > w.hw - 0.2 { continue }
                    if let d = door, abs(a - d) < 3.4 { continue }
                    let y0 = r.base + fh - 0.9, y1 = r.base + Float(n - 1) * fh + 1.1
                    // Posters and signs flat on the wall don't count: only what stands out from it.
                    let p0 = w.point(a - 2.5, y0, out: 0.12), p1 = w.point(a + 2.5, y1, out: 1.45)
                    if clear(AABB(min: simd_min(p0, p1), max: simd_max(p0, p1))) { return (w, a) }
                }
            }
            return nil
        }

        func buildFireEscape(_ r: BuildingRecord, _ w: Wall, a: Float, fh: Float) {
            let n = r.spec.floors
            fireEscapes += 1
            for f in 1..<n {
                let deck = r.base + Float(f) * fh - 0.04
                let low = f == 1
                set.pieces.append(FacadePiece(module: low ? .fePlatformLow : .fePlatform, face: w.face, flags: FacadePiece.shadow, origin: w.point(a, deck)))
                set.pieces.append(FacadePiece(module: low ? .feRailingLow : .feRailing, face: w.face, flags: FacadePiece.shadow, origin: w.point(a, deck)))
                if !low { set.pieces.append(FacadePiece(module: .feHatchRail, face: w.face, flags: FacadePiece.shadow, origin: w.point(a, deck))) }
                if f < n - 1 {
                    var st = FacadePiece(module: .feStairs, face: w.face, flags: FacadePiece.shadow, origin: w.point(a, deck))
                    st.scale = float3(1, fh / 4.008, 1)
                    set.pieces.append(st)
                }
            }
            // The drop ladder, hooked up at the lowest platform's outer edge.
            let deck1 = r.base + fh - 0.04
            let right = w.rightIncreases ? Float(1) : -1
            set.pieces.append(FacadePiece(module: .feLadder, face: w.face, flags: FacadePiece.shadow, origin: w.point(a + right * 1.85, deck1 + 0.95, out: 1.3)))
        }
    }
}

/// Texture layers of the facade kit that pieces are switched to (the order of `Tools/build_facade_models.py`'s LAYERS).
enum FacadeLayers {
    static let names = ["apt_objects", "apt_trim1", "apt_trim2", "fac_windows", "fac_trim1", "fac_garage", "fac_doors", "fe_01", "fe_02",
                        "rs_door", "rs_door_graffiti", "rs_window", "rs_window_graffiti", "gutter"]
    static let rsDoorGraffiti: UInt8 = 10
    static let rsWindowGraffiti: UInt8 = 12
}
