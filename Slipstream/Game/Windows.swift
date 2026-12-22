import Foundation
import simd

/// What of a window unit is drawn (`WindowKit`, `Tools/build_window_models.py`): a bit for each group.
enum WindowOption {
    static let arch: UInt16 = 1 << 1, lintel: UInt16 = 1 << 2, keystone: UInt16 = 1 << 3, hood: UInt16 = 1 << 4, surround: UInt16 = 1 << 5
    static let eyebrow: UInt16 = 1 << 6, pediment: UInt16 = 1 << 7
    static let shutters: UInt16 = 1 << 8, flowers: UInt16 = 1 << 9
    /// The lower sash (or a slider, or a vent) shut, or open.
    static let shut: UInt16 = 1 << 10, open: UInt16 = 1 << 11
    static let awning: UInt16 = 1 << 12, sign: UInt16 = 1 << 13
}

extension FacadeModule {
    /// The window units, in the order `Tools/build_window_models.py` writes them.
    static let windowUnits: [FacadeModule] = [
        .house66, .house31, .houseSlide, .apt22, .apt66, .apt11, .shopPair, .shopTriple, .shopPair22, .officeSlide, .officeHopper, .officeSteel,
        .whSteel, .whSteel5, .tall69, .tall22, .tallCasement, .ribbon, .curtain, .condo, .shopTimber, .shopTimber3, .shopSlim,
    ]
    /// Which of them it is, or nil for the rest of the facades' pieces.
    var windowUnit: Int? {
        rawValue >= FacadeModule.house66.rawValue && rawValue <= FacadeModule.shopSlim.rawValue ? Int(rawValue - FacadeModule.house66.rawValue) : nil
    }
}

/// How one building's windows are made: chosen for the building, so its windows match, with dice of its own (the
/// facades' own dice decide what is met by shots and bodies, and roll as they always did).
struct WindowDress {
    var unit: FacadeModule = .apt22
    /// Paint of the frames (`FacadePaint`), and of the shutters, awnings and signboards; for masonry the tone of its stone
    /// and brick (0-7).
    var paint: UInt8 = FacadePaint.white
    var accent: UInt8 = 0
    /// Over the windows, and over the ground floor's.
    var head: UInt16 = 0
    var groundHead: UInt16 = 0
    var openChance: Float = 0
    var shutters = false
    var flowerChance: Float = 0
    /// The shop front's unit, and what it has over it.
    var shop: FacadeModule = .shopTimber
    var shopAccent: UInt8 = FacadePaint.green
    var awnings = false
    var sign: UInt8 = 0

    init(_ r: BuildingRecord, paint themePaint: UInt8) {
        var rng = SplitMix(0x3150_0E5 &+ UInt64(r.id) &* 0xA24B_AED4_963E_E407)
        let s = r.spec
        let brick = s.wallMat == .brick || s.wallMat == .sootbrick
        let rendered = s.wallMat == .plaster || s.wallMat == .limewash || s.wallMat == .linen
        func pick<T>(_ a: [T]) -> T { a[rng.int(a.count)] }
        paint = themePaint == 0 ? FacadePaint.white : themePaint
        switch s.facade {
        case .house:
            unit = pick([.house66, .house66, .house31, .houseSlide])
            shutters = unit != .houseSlide && rng.chance(0.6)
            accent = pick([FacadePaint.green, FacadePaint.black, FacadePaint.navy, FacadePaint.oxblood, FacadePaint.sage, FacadePaint.charcoal])
            flowerChance = rng.chance(0.3) ? 0.7 : 0
            openChance = 0.14
        case .apartment:
            unit = pick([.apt22, .apt66, .apt11])
            accent = UInt8(rng.int(8))
            head = brick ? pick([WindowOption.arch, WindowOption.arch, WindowOption.lintel, WindowOption.keystone])
                : rendered ? pick([WindowOption.surround, WindowOption.hood, WindowOption.keystone]) : pick([WindowOption.lintel, WindowOption.keystone, WindowOption.hood])
            openChance = 0.12
        case .shop:
            unit = pick([.shopPair, .shopTriple, .shopPair22])
            accent = UInt8(rng.int(8))
            head = brick ? pick([WindowOption.arch, WindowOption.hood, WindowOption.keystone, WindowOption.arch])
                : rendered ? pick([WindowOption.surround, WindowOption.hood]) : pick([WindowOption.hood, WindowOption.keystone])
            openChance = 0.1
        case .office:
            unit = brick ? pick([.officeSteel, .officeSteel, .officeHopper]) : pick([.officeSlide, .officeHopper, .officeSteel])
            paint = unit == .officeSteel ? pick([FacadePaint.black, FacadePaint.green, FacadePaint.grey, FacadePaint.charcoal])
                : pick([FacadePaint.aluminium, FacadePaint.aluminium, FacadePaint.darkBronze, FacadePaint.charcoal])
            accent = UInt8(rng.int(8))
            head = brick ? pick([WindowOption.lintel, WindowOption.surround]) : pick([WindowOption.eyebrow, WindowOption.lintel, WindowOption.surround, WindowOption.surround])
            openChance = 0.12
        case .warehouse:
            unit = pick([.whSteel, .whSteel, .whSteel5])
            paint = pick([FacadePaint.green, FacadePaint.black, FacadePaint.grey, FacadePaint.oxblood, FacadePaint.charcoal])
            accent = UInt8(rng.int(8))
            head = brick ? pick([WindowOption.arch, WindowOption.lintel]) : pick([WindowOption.lintel, WindowOption.surround])
            openChance = 0.3
        case .stone:
            unit = pick([.tall69, .tall22, .tallCasement])
            accent = UInt8(rng.int(4))
            head = pick([WindowOption.hood, WindowOption.hood, WindowOption.keystone])
            openChance = 0.06
        case .ribbon, .curtain, .condo:
            unit = s.facade == .ribbon ? .ribbon : s.facade == .curtain ? .curtain : .condo
            paint = pick([FacadePaint.aluminium, FacadePaint.darkBronze, FacadePaint.charcoal, FacadePaint.black])
        case .none: break
        }
        groundHead = s.facade == .stone && head == WindowOption.hood && rng.chance(0.6) ? WindowOption.pediment : head
        shop = pick([.shopTimber, .shopTimber, .shopTimber3, .shopSlim])
        shopAccent = pick([FacadePaint.green, FacadePaint.oxblood, FacadePaint.navy, FacadePaint.black, FacadePaint.brickRed, FacadePaint.sage, FacadePaint.charcoal])
        awnings = rng.chance(0.4)
        sign = UInt8(rng.int(14)) * 2
    }
}

extension FacadePlanner.Planner {
    private func dice(_ p: float3) -> SplitMix {
        SplitMix(UInt64(bitPattern: Int64((p.x * 16).rounded())) &* 0x9E37_79B9 &+ UInt64(bitPattern: Int64((p.y * 16).rounded())) &* 0x85EB_CA6B
            &+ UInt64(bitPattern: Int64((p.z * 16).rounded())) &* 0xC2B2_AE3D)
    }

    /// A window in its opening: the building's own unit, some of them open, what hangs behind the glass as `look` says.
    func windowUnit(_ w: Wall, a: Float, bottom: Float, dress d: WindowDress, storey: Int, look: UInt8, glass: UInt8) {
        let o = w.point(a, bottom)
        var rng = dice(o)
        var p = FacadePiece(module: d.unit, face: w.face, paint: d.paint | d.accent << 4, look: look, glass: glass, origin: o)
        p.options = (storey == 0 ? d.groundHead : d.head) | (rng.chance(d.openChance) ? WindowOption.open : WindowOption.shut)
        if d.shutters { p.options |= WindowOption.shutters }
        if rng.chance(d.flowerChance) { p.options |= WindowOption.flowers }
        p.storey = UInt8(Swift.min(storey, 31))
        set.pieces.append(p)
    }

    /// A shop front in its opening, with an awning or a signboard over it if there is room.
    func shopUnit(_ w: Wall, a: Float, bottom: Float, height: Float, dress d: WindowDress, bay: Int, shuttered: Bool, look: UInt8, glass: UInt8) {
        var p = FacadePiece(module: d.shop, face: w.face, paint: d.paint | d.shopAccent << 4, look: look, glass: glass, origin: w.point(a, bottom))
        let width = d.shop.opening.x
        p.sign = d.sign + UInt8(bay & 1)
        if !shuttered {
            let top = bottom + height
            let q0 = w.point(a - width * 0.5 - 0.1, top + (d.awnings ? 0.0 : 0.16), out: 0.12), q1 = w.point(a + width * 0.5 + 0.1, top + 0.5, out: d.awnings ? 0.6 : 0.2)
            if clear(AABB(min: simd_min(q0, q1), max: simd_max(q0, q1))) { p.options |= d.awnings ? WindowOption.awning : WindowOption.sign }
        }
        set.pieces.append(p)
    }

    /// Trim met by shots and bodies as it always was, but drawn as part of a window unit: not drawn on its own.
    func undrawn(_ body: () -> Void) {
        let n = set.boxes.count
        body()
        for i in n..<set.boxes.count { set.boxes[i].drawn = false }
    }
}
