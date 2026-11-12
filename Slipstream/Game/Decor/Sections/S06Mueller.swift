import Foundation
import simd

/// Section 6: Mueller. Mueller's old airfield: hangars, the runway, new apartments.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
struct S06Mueller: DecorSectionPlan {
    let name = "Mueller"

    func decorate(_ ctx: DecorContext) {
        // Not decorated yet: every building here keeps its plain furniture.
    }
}
