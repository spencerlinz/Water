import Foundation
import simd

/// Section 5: Hyde Park. Hyde Park's bungalows and the north end of the map.
/// Decorated with the kits in `Decor/Kits/` (catalog: `Docs/decor/`). See `Docs/decor/SECTIONS.md` for the rules.
struct S05HydePark: DecorSectionPlan {
    let name = "Hyde Park"

    func decorate(_ ctx: DecorContext) {
        // Not decorated yet: every building here keeps its plain furniture.
    }
}
