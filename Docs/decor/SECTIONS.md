# Decorating a section

The map is split into fourteen sections (`Slipstream/Game/Decor/DecorSections.swift`: nearest anchor, with the river
and its banks as a section of their own). Each section's plan is one file, `Slipstream/Game/Decor/Sections/S<nn><Name>.swift`,
whose `decorate(_ ctx: DecorContext)` furnishes the section's buildings and decorates its ground.

| # | Section | What's there |
| --- | --- | --- |
| 1 | Downtown | Towers and office blocks between the river and the Capitol |
| 2 | Sixth Street | Bars and music venues, Rainey's north end, the I-35 decks |
| 3 | Capitol | The Capitol on its hill and the state office blocks round it |
| 4 | Campus | The University of Texas: the Tower, the quad, halls, the stadium |
| 5 | Hyde Park | Bungalows, the north end |
| 6 | Mueller | The old airfield: hangars, the runway, new apartments |
| 7 | East Side | Warehouses, small shops, homes, the railway |
| 8 | Tarrytown | Big houses and Mount Bonnell's cedar hill, north-west |
| 9 | Zilker | Zilker Park's lawn, Barton Springs pool, the creek |
| 10 | Lady Bird Lake | The river and both banks: Auditorium Shores, trails, docks, bridges |
| 11 | South Congress | South Congress Avenue's shops |
| 12 | Travis Heights | Travis Heights and Riverside, south-east of the river (many houses) |
| 13 | West Lake Hills | Houses on steep cedar hills, south-west |
| 14 | Greenbelt | The Barton Creek greenbelt and the wild far south |

## What a section does

- **Every building** in `ctx.buildings` gets furnished in a way that suits it and where it is: use `record.purpose`
  (shop, office, apartment, house, warehouse, civic), `record.spec.tag`, its size, its floors, and its position (a
  shop on Sixth Street is a bar; a stone building by the Capitol is a state office). Set `record.furnished = true`
  for each one you furnish; anything left gets the old plain blocks.
- **Roofs**: flat roofs with access (`record.hasFlatRoofAccess`, `DecorRoof(record:)`) are fought over: give them
  cover and character.
- **Outdoors**: streets, sidewalks, plazas, parks, yards, the water's edge: the section's own ground only
  (`ctx.outdoors`, `ctx.inSection`, `ctx.space.cover(x, z)` to tell sidewalk from lawn).
- **Playability**: places to take cover, lines of sight broken but not closed, lanes left open, rooms you can fight
  through. Think about where squads land, loot, and fight, and make each POI distinct.
- Note a few spots worth a picture with `ctx.showcase(eye, looking: target, "label")`.

## Rules

- Edit only your own section file. Don't change kits, the framework or the map: if a kit lacks something, write a
  small private helper inside your section file.
- `./build.sh` must succeed and `--decor-check <your section>` must show **0 blocked** and stay within budget.
- Use `ctx.rng` for randomness. Keep `decorate` quick (well under a second for the section).
