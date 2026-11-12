# Kit: rooftop

Roofs and the outsides of buildings: rooftop machinery (air conditioners, cooling towers, water tanks, antennas, dishes,
vents, ducts, skylights, sheds, solar arrays, helipads), rooftop bars, lounges and gardens, billboards, and the wall
dressing of a facade (awnings, balconies, fire escapes, murals, split air-conditioners, blade signs). It belongs on flat
roofs (`DecorRoof`), on the ground beside buildings (the mechanical pieces) and on building walls. Everything is outdoors
(`solid | small`); the big silhouettes (tank, billboard, cooling tower, shed, chimney) are not `small` so they still show on
the skyline from far away. Most colour comes from the `limewash` material and the tint palette; the pieces are weathered on
purpose.

Two kinds of piece, both `Placer`-based (back at v = 0, facing +v, centred on u = 0, y = 0 at the roof or ground):

- **Roof and ground pieces** stand on a surface and keep 0.72 m of walking gap round themselves (so two are never closer than
  a person can squeeze through).
- **Wall pieces** (`awning`, `balcony`, `fireEscape`, `mural`, `splitUnit`, `bladeSign`) hang on the OUTSIDE of a wall: the wall
  face is v = 0 and the piece sticks out toward +v, so the placer **faces away from the building** (`ctx.outdoors(x, z, turn:)` with
  `x, z` on the wall line, turn 0 on a south wall at `spec.z1`, 1 on the west wall `spec.x0`, 2 on the north wall `spec.z0`, 3 on the
  east wall `spec.x1`). For the ones at a floor above the ground, y = 0 is that storey's floor: use
  `p.moved(0, 0, y: record.base + Float(k) * record.fh - p.origin.y)`. Wall pieces check the ground in front from 1.05 m out
  (the building's own cells touch the wall), so ask for them right at the wall. Awnings (without posts), balconies, split units and
  blade signs hang above head height: they claim no ground, so benches and bollards can still go under them, but they refuse
  roads, water, trees, buildings and other sections' ground.

## Room furnishers (indoor kits) / arrangements (outdoor kits)

| Function | What it does | Good for |
| --- | --- | --- |
| `KitRooftop.dressRoof(_ roof: DecorRoof, _ ctx: DecorContext, flavor: RoofFlavor = .auto, amount: Float = 1)` | One call per roof: picks a main feature by the building's purpose (`.auto`) or the one you name (`.mechanical .lounge .garden .solar .billboard .helipad`), adds a flagpole on civic and some office roofs, then fills the rest with `roofCover` (two lanes kept free). Offices: helipad, masts, plant; shops: lounge or billboard; apartments: garden, solar or lounge; houses: garden or solar; warehouses: solar field or billboard; civic: flagpole and light plant | Every flat roof you want to be interesting; use `flavor` to make a roof a bar, a garden or a solar farm on purpose |
| `KitRooftop.roofCover(_ roof: DecorRoof, _ ctx: DecorContext, amount: Float = 1)` | Machinery cover: two crossing lanes (1.6 m) are claimed free, then 4.4 m cells (about 55 to 60 % of them, at most 36 pieces at `amount` 1) get an AC unit or bank, duct, vent, skylight, cabinet, generator, solar row, or on bigger roofs one water tank, cooling tower, shed, up to two antenna masts and dishes, chimneys. `amount` 0 to 1.5 | Roofs people fight on: chest-high boxes to crouch behind, a few tall ones to break sight lines, lanes always left |
| `KitRooftop.roofLounge(_ roof: DecorRoof, _ ctx: DecorContext) -> Bool` | A rooftop bar against one parapet (stools, shade roof), planters either side, patio sets with parasols in front, and on the other sides cabanas, fire pits, sofas with sun loungers, a hot tub or festoon lights. Needs about 7 x 7 m free; builds what fits | Roofs of shops, bars, offices, condos: a social, covered fight space |
| `KitRooftop.roofGarden(_ roof: DecorRoof, _ ctx: DecorContext) -> Bool` | A glass greenhouse (roofs 8 m and up), a pergola, planters and clipped hedges along the parapet, raised vegetable beds, potted trees. Needs about 6 x 4 m free | Apartments, houses, schools: leafy waist- and chest-high cover |
| `KitRooftop.roofSolarField(_ roof: DecorRoof, _ ctx: DecorContext) -> Int` | Rows of 4-module solar arrays facing south (+z), rows 5.2 m apart along x, 2.9 m along z, at most 14; returns how many | Big flat roofs: warehouses, apartments, hangars |
| `KitRooftop.roofBillboards(_ roof: DecorRoof, _ ctx: DecorContext, max count: Int = 1) -> Int` | One or two billboards at the roof edges, faces turned out to the street (needs an edge of 8 m or more); returns how many | Roofs along streets, shops and bars |
| `KitRooftop.roofHelipad(_ roof: DecorRoof, _ ctx: DecorContext) -> Bool` | A 9 m helipad in the middle of a big roof (12 m or more each way) | Tall offices and hospitals |
| `KitRooftop.dressFacade(_ record: BuildingRecord, _ ctx: DecorContext, amount: Float = 1)` | Dresses the outside walls: an awning over every door (striped on shops, with a blade sign beside the door), a fire escape up a door-less wall of tall apartments (sometimes offices and shops), balconies lined up with the windows of apartments and condos (up to 5 at `amount` 1; condos every other window), a mural on a plain wall of warehouses, split air-conditioners between the windows of apartments and offices. Uses `ctx.outdoors`, so anything that does not fit is skipped | Any building you want to read as a real one from the street |
| `KitRooftop.serviceCluster(_ ctx: DecorContext, at center: float2, radius: Float, amount: Float = 1)` | AC banks, generators, cabinets, vents and ducts scattered on free ground inside a square of half-width `radius` (at most 36 pieces); it never puts anything within 5 m of a door of a building near it | Back alleys, loading yards, the foot of a tower |

How to use it from a section:

```swift
for r in ctx.buildings {
    if let roof = DecorRoof(record: r), r.hasFlatRoofAccess { KitRooftop.dressRoof(roof, ctx) }       // accessible roofs get the full treatment
    else if let roof = DecorRoof(record: r) { KitRooftop.roofCover(roof, ctx, amount: 0.4) }          // the rest: a little for the skyline
    KitRooftop.dressFacade(r, ctx)
}
KitRooftop.serviceCluster(ctx, at: float2(x, z), radius: 25)
```

- Mark nothing: these arrangements leave interiors alone (`record.furnished` is for your room furnishing).
- Cost (boxes plus beams): `roofCover` is about 0.2 per m2 of roof at `amount` 1, a lounge or garden 90 to 130, a solar field up to
  about 100, `dressFacade` about 70 per building on average (apartments with a fire escape and balconies 100 to 250). On a section
  with many big roofs, pass `amount: 0.4` to roofs nobody can reach.
- Placement is deterministic with the section's `ctx.rng`.

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint and
builds only if it fits, returning whether it did. Counts are boxes + beams (props); "tall" means above 1.8 m.

### Roof machinery

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitRooftop.acUnit(_ p: Placer, size: ACSize = .medium, tint: UInt8 = 0)` | small 1.0 × 0.8, 0.85 m; medium 1.6 × 1.1, 1.1 m; large 2.4 × 1.4, 1.35 m (`ACSize`: `.small .medium .large`). 6 to 8 boxes | waist to chest, solid | plinth, louvred front (+v), fan(s) on top. The workhorse roof cover |
| `KitRooftop.acBank(_ p: Placer, count: Int = 3, tint: UInt8 = 0)` | count × 1.3 + gaps × 1.0, 1.15 m, count 2 to 8. 18 boxes at 3, 36 at 6 | chest-high wall, solid | a row of condensers on one pipe run; the front is +v |
| `KitRooftop.coolingTower(_ p: Placer)` | 2.6 × 2.6, 2.9 m. 30 boxes | tall, solid | louvred body, round fan stack. Far-visible |
| `KitRooftop.waterTank(_ p: Placer, legs: Float = 2.5)` | 3.2 × 3.2, legs + 4.3 m (6.8 m at default). 12 boxes + 17 beams | tall; legs are thin posts, you walk under the 2.5 m trestle | wooden tank on a steel trestle, conical roof, ladder on the front. Far-visible skyline piece |
| `KitRooftop.antennaMast(_ p: Placer, height: Float = 9)` | 1.2 × 1.2, `height` 5 to 14 m (+2 m whip). 6 boxes + 29 beams | a thin column only | lattice mast on a plinth with sector antennas; a hidden 0.3 m core is the only collision |
| `KitRooftop.satelliteDish(_ p: Placer, size: Float = 1.2)` | 1.2 × 1.1 (`size` 0.9 to 2), 2.35 m at default. 17 boxes + 2 beams | none (slim pedestal) | upright dish facing +v with a feed horn |
| `KitRooftop.solarArray(_ p: Placer, cols: Int = 4, rows: Int = 1)` | cols × 1.05 by rows × 1.7 + (rows - 1) × 1.1 aisle; 1.1 m at the back sloping to 0.3 m at the front. 5 boxes per row | chest-high behind each row, solid wedge | faces +v: **turn 0 faces south**, the way real arrays face. Rows are wedges (the whole wedge collides) |
| `KitRooftop.skylight(_ p: Placer, width: Float = 2.0, depth: Float = 1.6)` | width × depth (1 to 5, 1 to 4), 0.95 m. 3 boxes | waist-high, solid | concrete curb, glass gable |
| `KitRooftop.utilityShed(_ p: Placer, width: Float = 2.6, depth: Float = 2.2)` | width × depth (1.8 to 5, 1.6 to 4), 2.72 m. 11 boxes + 1 beam | tall, blocks sight, can be mantled | steel door, vent, light and conduit on the front (+v). Far-visible |
| `KitRooftop.ventStack(_ p: Placer, height: Float = 1.8)` | 0.9 × 0.9, `height` + 0.3 (1.5 to 3.3). 4 boxes + 4 beams | thin | round exhaust with a mushroom cap |
| `KitRooftop.chimney(_ p: Placer)` | 1.2 × 1.2, 2.95 m. 5 boxes | tall, slim | brick stack with two clay pots |
| `KitRooftop.ductRun(_ p: Placer, length: Float = 4, riser: Bool = false)` | 0.9 × length (2 to 8), 1.15 m (riser end 2.28 m). 7 to 9 boxes | chest-high wall, vaultable | duct on stands with bands; a riser at the far end gives a tall block |
| `KitRooftop.generator(_ p: Placer)` | 1.9 × 1.0, 1.14 m (exhaust 2.0 m). 10 boxes + 1 beam | chest-high, solid | orange diesel generator with louvres and a stack |
| `KitRooftop.electricalCabinet(_ p: Placer, width: Float = 1.1)` | (width + 0.1) × 0.7 (width 0.8 to 2.2), 1.9 m. 5 boxes + 1 beam | tall, solid | double-door cabinet with a conduit |
| `KitRooftop.helipad(_ p: Placer, size: Float = 9)` | size × size (6 to 12), 0.15 m. 10 boxes | none (open ground, a 0.15 step) | slab, yellow ring, H and corner lights; the paint is not solid |

### Bars, lounges and gardens

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitRooftop.barStool(_ p: Placer, tint: UInt8 = 0)` | 0.5 × 0.5, 0.7 m. 3 boxes | none | a single stool |
| `KitRooftop.rooftopBar(_ p: Placer, length: Float = 4.5, shade: Bool = true)` | length (3 to 7) × 3.1, counter 1.14 m, back bar 2.15 m, shade 2.9 m. 44 boxes at 4.5 | strong: chest-high counter, tall back bar | back at v = 0 (the parapet side), patrons and stools on +v; the shade roof is not solid, its two posts are |
| `KitRooftop.patioSet(_ p: Placer, chairs: Int = 4, umbrella: Bool = true, color: Int = 3)` | 2.6 × 2.6, table 0.78, chairs 0.92, parasol 2.65 m. 21 boxes | low only | round table, 2 to 4 chairs, a parasol (not solid); `color` 0 to 6 picks the fabric |
| `KitRooftop.loungeSofa(_ p: Placer, seats: Int = 3, color: Int = 3)` | (seats × 0.8 + 0.4) × 0.95, back 0.85 m. 7 boxes | low | outdoor sofa, back against v = 0 |
| `KitRooftop.sunLounger(_ p: Placer, color: Int = 1)` | 0.8 × 1.9, 0.66 m at the head. 9 boxes | none | head end at v = 0 |
| `KitRooftop.firePit(_ p: Placer)` | 4.0 × 3.6, pit 0.54 m (flames 1.05), benches 0.45 m. 8 boxes | low | stone ring on a paver pad with three benches |
| `KitRooftop.planterBox(_ p: Placer, length: Float = 2.4, hedge: Bool = false)` | length (1.2 to 6) × 0.7, 0.69 m with shrubs to 1.3 m; with `hedge` a solid leafy wall to 1.5 m. 6 to 7 boxes | waist-high, or chest-high hedge | back against v = 0 |
| `KitRooftop.potTree(_ p: Placer)` | 1.2 × 1.2, trunk 1.7 m, crown 2.55 m. 5 boxes | thin | the crown is overhead and not solid |
| `KitRooftop.raisedBed(_ p: Placer, width: Float = 2.4, depth: Float = 1.2)` | width × depth (1.2 to 5, 0.8 to 2), 0.72 m (stakes 1.2 m). 5 boxes + 2 beams | knee to waist | vegetable bed with rows |
| `KitRooftop.pergola(_ p: Placer, width: Float = 4, depth: Float = 3)` | width (3 to 7) × depth (2.5 to 5), 2.88 m. 18 boxes | posts only | the roof and vine are overhead (not solid) |
| `KitRooftop.cabana(_ p: Placer, color: Int = 4)` | 3.2 × 3.2, 3.3 m. 10 boxes | low (0.6 m daybed), posts | striped pyramid canopy (not solid), back curtain (not solid) |
| `KitRooftop.greenhouse(_ p: Placer)` | 3.6 × 2.8, walls 2.0 m, ridge 2.7 m. 20 boxes | walls block bullets; you can walk in through the 0.9 m door on the front (+v) | glass walls on a knee wall, gable roof (not solid), plant benches inside |
| `KitRooftop.stringLights(_ p: Placer, length: Float = 5)` | length (3 to 12) × 0.4, 2.8 m. 8 boxes + 5 beams | posts only | a post at each end with a drooping wire; the bulbs are not solid |
| `KitRooftop.hotTub(_ p: Placer)` | 2.4 × 2.9, 0.92 m. 4 boxes | waist-high | round wood tub with a rim, water and an entry step |
| `KitRooftop.flagPole(_ p: Placer, height: Float = 7, texas: Bool = true)` | 0.8 × 0.8, `height` 4 to 10 m. 6 boxes | none | Texas flag (blue bar, white over red) or a red one; the flag flies toward +u, not solid |

### Billboard

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitRooftop.billboard(_ p: Placer, width: Float = 6, height: Float = 3, legs: Float = 2.4, style: Int = 0)` | (width + 0.2) × 1.25, `legs` + `height` + 0.4 m; width 4 to 10, height 2 to 5, legs 1.5 to 12 (5 m and up for a pole billboard on the ground). 19 boxes + 6 beams | the board stops bullets, the legs are posts; you can walk under it at 2.4 m | face and catwalk toward +v, with three lamps; `style` 0 sunset, 1 sky, 2 green, 3 night. On a roof edge turn it to face out (`roofBillboards` does). Far-visible |

### Wall pieces (outside of a building, wall face at v = 0, sticking out toward +v)

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitRooftop.awning(_ p: Placer, width: Float = 3.2, depth: Float = 1.6, height: Float = 2.6, color: Int = 0, posts: Bool = false)` | width (1.5 to 7) × depth (1 to 3), underside `height` (at least 2.4) m above the placer's ground, slab 0.1 m, valance 0.3 m. 13 boxes (15 with posts) | solid slab above head height: a mantle ledge | striped in `color` and cream; with `posts` and depth over 1.8 two front posts reach the ground (and claim it) |
| `KitRooftop.balcony(_ p: Placer, width: Float = 2.4, depth: Float = 1.4, furnish: Int = 0)` | width (1.5 to 5) × depth (1 to 2), slab at y = -0.18..0, rail 1.05 m. 5 boxes + 16 beams (furnish 1: 9 + 16) | the railing is a hidden collision box (stops people and bullets at 1.05 m): chest cover from inside | y = 0 is the storey's floor. `furnish`: 0 bare, 1 potted plants, 2 bistro table and chair |
| `KitRooftop.fireEscape(_ p: Placer, floors: Int = 3, floorHeight: Float = 3.2, firstRise: Float? = nil)` | 2.8 × 1.8 (u -1.4..1.4, v 0..1.8), `floors` platforms (1 to 8). 3 floors: 28 boxes + 60 beams; 5 floors: 46 + 100 | open decks and treads (0.4 m rises): a walkable route up the wall to the windows | the platform of floor k is at `firstRise` + (k - 1) × `floorHeight` above the placer's ground (`firstRise` defaults to `floorHeight`; give `record.base + record.fh - p.origin.y` on sloping ground). The lowest flight reaches the ground |
| `KitRooftop.mural(_ p: Placer, width: Float = 6, height: Float = 3, style: Int = 0)` | width (2 to 14) × height (1.5 to 6) painted flat on the wall from y = 0. 20 boxes | none (not solid) | `style` 0 skyline at dusk, 1 waves, 2 colour blocks. Covers any windows behind it: use on warehouses and blank walls. Reserves nothing |
| `KitRooftop.splitUnit(_ p: Placer)` | 0.7 × 0.5 on a bracket; y = 0 is its bottom edge. 1 box + 2 beams + the game's `exterior_aircon_unit` prop | none | a wall-mounted air conditioner; place it between windows |
| `KitRooftop.bladeSign(_ p: Placer, height: Float = 0.9, color: Int = 1)` | 0.1 × 0.95, `height` 0.5 to 1.5; y = 0 is the panel's bottom edge. 3 boxes + 2 beams | none | a projecting sign on a bracket; edge-on seen from the front, face-on along the street |

Fabric `color` indices (awning, parasol, cushions, cabana, flags): 0 red, 1 blue, 2 green, 3 cream, 4 orange, 5 yellow, 6 teal
(taken modulo 7).

## Pictures

`--decor-gallery rooftop <dir>`: one picture per slot, in this order.

- Machinery: `ac_unit_small_medium_large`, `ac_bank`, `cooling_tower`, `water_tank`, `antenna_mast`, `satellite_dish`,
  `solar_array`, `skylight`, `utility_shed`, `vent_stack_chimney`, `duct_run`, `generator_cabinet`, `helipad`.
- Bars, lounges, gardens: `rooftop_bar`, `patio_set`, `lounge_sofa_sun_lounger`, `fire_pit`, `planter_hedge`,
  `pot_tree_raised_bed`, `pergola`, `cabana`, `greenhouse`, `string_lights`, `hot_tub`, `flag_pole`.
- Billboards: `billboard`, `billboard_styles` (the four paints).
- Wall pieces on a backdrop wall: `awning_balcony`, `balcony_close`, `awning_close`, `fire_escape`, `split_blade_close`,
  `mural_split_blade`.
- Arrangements on a fake roof with parapets and a stairs hatch in one corner: `roof_cover`, `roof_cover_small`, `roof_lounge`,
  `roof_garden`, `roof_solar_field`, `roof_billboards_helipad`, `dress_roof_apartment`, `dress_roof_office`, `dress_roof_shop`,
  `dress_roof_warehouse`, `dress_roof_small` (8 x 7 m), `dress_roof_skinny` (30 x 5 m), `dress_roof_civic`.
- `dress_facade_shop`, `dress_facade_apartment`, `dress_facade_warehouse`: `dressFacade` on a fake building (the wall behind the slot).
- `service_cluster`: `serviceCluster` on bare ground.

The gallery camera sits low, so a roof slot is seen from the side; the real map shows roofs best from above
(`--section-shots` with `ctx.showcase` spots above a roof). With `SLIPSTREAM_KIT_COUNTS=1` set, the gallery also prints a text
top view of every roof arrangement and the box count of each piece.
