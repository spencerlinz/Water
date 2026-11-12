import Foundation
import simd

/// Section 11: South Congress. South Congress Avenue's shops, the street south of the river.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
struct S11SouthCongress: DecorSectionPlan {
    let name = "South Congress"

    func decorate(_ ctx: DecorContext) {
        // Not decorated yet: every building here keeps its plain furniture.
    }
}
