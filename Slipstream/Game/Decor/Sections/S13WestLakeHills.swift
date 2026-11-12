import Foundation
import simd

/// Section 13: West Lake Hills. West Lake Hills: houses on steep cedar hills in the south-west.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
struct S13WestLakeHills: DecorSectionPlan {
    let name = "West Lake Hills"

    func decorate(_ ctx: DecorContext) {
        // Not decorated yet: every building here keeps its plain furniture.
    }
}
