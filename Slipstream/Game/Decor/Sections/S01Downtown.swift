import Foundation
import simd

/// Section 1: Downtown. Downtown's towers and office blocks between the river and the Capitol.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
struct S01Downtown: DecorSectionPlan {
    let name = "Downtown"

    func decorate(_ ctx: DecorContext) {
        // Not decorated yet: every building here keeps its plain furniture.
    }
}
