import Foundation
import simd

/// Section 4: Campus. The University of Texas: the Tower, the quad, halls, and the stadium.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
struct S04Campus: DecorSectionPlan {
    let name = "Campus"

    func decorate(_ ctx: DecorContext) {
        // Not decorated yet: every building here keeps its plain furniture.
    }
}
