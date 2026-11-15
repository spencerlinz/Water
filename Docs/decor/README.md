# Decorating Austin

Austin's buildings, rooms and outdoors are decorated in two rounds:

1. **Kits** (`Slipstream/Game/Decor/Kits/Kit*.swift`): sets of pieces (furniture, street furniture, cover, vehicles...),
   each documented in this folder as `kit-<name>.md`. Together they are the **shared pool**.
2. **Sections** (`Slipstream/Game/Decor/Sections/S*.swift`): the map split in fourteen. Each section furnishes its own
   buildings and decorates its own ground using any kit in the pool. Rules: `SECTIONS.md`.

The framework is `Slipstream/Game/Decor/Decor.swift` (read its header comment and the types), `DecorSections.swift`,
`DecorGallery.swift`, and the tools in `Slipstream/App/DecorTools.swift`.

## How the city is built (what you're decorating)

- The world is boxes (`CityBox`): axis-aligned, each with a material (`CityMat`), a tint (`CityTint`: index into a
  64-colour palette in `Game/City.swift`), flags, and optionally a shape (`CityShape`: gable, wedge, pyramid, cylinder,
  dome, cone). Rods between two points are `CityBeam`s. Models from `Assets/models/` are props.
- **Everything collides as its whole box**, whatever its shape. A cylinder collides as its bounding box; a wedge is a
  block, not a ramp.
- **Materials** (`CityMat`): concrete, asphalt, lawn, dirt, forest, rock, pavers, flagstone, ashlar, dressed, plaster,
  linen (cloth), wood, brick, sootbrick, roof, cinder, steel, metal, wagon (rusty painted metal), iron, sandstone,
  white, limewash, floor (wood floor). Tints multiply the material: use them for colour (upholstery, paint, signs).
  `CityTint.wall(i)` and `CityTint.siding(i)` give 12 wall and 12 siding colours; 48 to 55 are glass colours;
  2 lawn, 8 oak leaves, 10 burnt orange, 11 tar black, 6 dark concrete, 7 light concrete.
- **Flags** (`CityBox.*`):
  - `solid`: collides (people, bullets, bots' navigation).
  - `detail`: only drawn within about 210 m. Use it for everything indoors and small.
  - `small`: drawn close and at middle distance, not far. Use it for outdoor pieces.
  - `interior`: indoors, so little sky light reaches it (dimmer, correct for rooms).
  - `hidden`: collision only, never drawn.
  - `noTop`/`noBottom`: skip a face nobody sees (saves triangles).
  - `Placer` picks sensible defaults: indoors `solid | detail | interior`, outdoors `solid | small`.
- **Props** (`Placer.prop`) are drawn only within 150 m, as instances: cheap, but not seen from far. The models are:
  `Barrel_01 barrel_03 ammo_box cardboard_box_01 cement_bag concrete_road_barrier covered_car exterior_aircon_unit
  hanging_industrial_lamp metal_jerrycan_green metal_trash_can old_military_crate old_tyre overhead_crane
  planter_pot_clay plastic_crate_01 propane_tank street_lamp_01 trashbag utility_box_01 wine_barrel_01 wooden_crate_01
  wooden_crate_02 wooden_lantern_01 wooden_military_crate gothic_statue fr_rock_a fr_rock_b fr_rock_c fr_log
  fr_logpile fr_stump fr_bush_a fr_bush_b`. Their sizes vary: look at one in the gallery before relying on it. Give
  `solid:` a size to make one collide (it adds a hidden box).
- **Scanned models** in place of box pieces (`Decor/DecorModels.swift`): `p.fitModel([(name, turns)], u0, u1, v0, v1, ...)`
  fits a model built by `Tools/blender/build_props.py` (listed with its size in `Assets/models/props.json`) into a
  footprint the piece has already reserved, never larger, adds one hidden collision box, and returns its top height;
  it returns nil when the model isn't there, and the piece then builds its boxes. `p.model(...)` is the same with one
  name, `p.placeModel(...)` stands one by its origin (poles). The kits already use them for sofas, armchairs, tables,
  chairs, stools, desks, shelving, cookers, benches, hydrants, power poles, chain-link, jersey barriers and more;
  vehicles use the `veh_<kind>_<letter>` models from the Sketchfab vehicle packs (`KitVehicles.roles`), the
  private cars painted in the kit's colours; food trucks, boats, trailers, motorcycles and golf carts are still boxes.
- Do **not** download anything. Build from boxes, beams, shapes, the props above and the scanned models.

## Placing things

```swift
// Indoors: a room of a building, a placer against a wall, facing into the room.
for room in record.allRooms {
    let p = ctx.placer(room, wall: .b0, at: 0.5)     // middle of the long wall b0
    if p.reserve(-1.0, 1.0, 0, 0.8) {                // a 2 m x 0.8 m footprint is free: take it
        KitOffice.desk(p)                            // build it
    }
}
// Outdoors: a spot on the section's own ground.
let q = ctx.outdoors(x, z, turn: 2)                  // facing north
if q.reserve(-0.8, 0.8, -0.3, 0.3) { KitStreet.bench(q) }
```

- Local coordinates: **u** to the piece's right, **v** forward (the way it faces), **y** up from the floor/ground.
  A piece against a wall has its back at v = 0. Facing is in quarter turns (`turned(1)`, `moved(u, v)`).
- `fits(...)` asks; `reserve(...)` asks and takes the footprint plus a walking gap (0.45 m by default) so nothing
  else is put there. Inside a room the area refuses the stairs, the doors, the dividing wall's doorways and loot.
  Outdoors it refuses roads, buildings, water, slopes, trees, loot, other sections' ground and anything solid.
- `box`, `beam`, `prop`, `loot` all count against the section's budget (`DecorContext`).

## Rules that keep the game playable

- People are 0.6 m wide, 1.8 m tall (1.22 crouched). They step up 0.46 m without jumping, jump about 1 m, and
  mantle or climb onto ledges up to about 3 m. A gap narrower than 0.7 m is a wall to them.
- Inside, keep a walkway of at least 1 m from every door to the stairs, to both doorways of the dividing wall, and to
  every loot spot. `--decor-check` measures this and must show **0 blocked** for your section.
- Cover should be worth having: chest-high pieces (1.0 to 1.3 m) to crouch behind, a few taller ones to break lines
  of sight. Don't fill open ground solid; leave lanes to move through.
- Indoors, don't put anything solid in front of windows above about 1 m (people shoot out of them), or under the stair
  hole.
- Budget per section: 110 000 boxes and 8 000 props (`DecorContext.boxBudget`, `propBudget`). Prefer a few large
  boxes to many tiny ones; skip pieces under 5 cm unless they matter.
- Same seed, same city: use `ctx.rng` (a `SplitMix`) for randomness, never `Float.random`.

## Tools (none opens a window)

The app's binary is `build/dd/Build/Products/Release/Slipstream.app/Contents/MacOS/Slipstream`; build with
`./build.sh`. In a decorating worktree the assets aren't checked out: run with
`SLIPSTREAM_ASSETS="/Users/spencerlinz/Xcode Projects/Slipstream/Assets"`.

- `--decor-gallery <kit|all> <dir>`: puts a kit's showcase on a platform off the map and saves a picture of each row
  and each slot. Look at them (they're PNGs).
- `--section-shots <1-14|name> <dir>`: pictures of a section: from the air, its `ctx.showcase(...)` spots, inside some
  furnished buildings, and down in its streets.
- `--decor-check [section] [--bots seconds]`: per section, buildings and how many are furnished, boxes/props/loot
  added against the budget, floors checked and **blocked** targets (each listed with where it is). With `--bots`, a
  bot match on the decorated map and where bots got stuck, by section.
