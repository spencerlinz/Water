# Kit: <name>

One paragraph: what the kit is for and where it belongs on the map.

## Room furnishers (indoor kits) / arrangements (outdoor kits)

| Function | What it does | Good for |
| --- | --- | --- |
| `KitX.furnishOpenOffice(_ room: DecorRoom, _ ctx: DecorContext)` | Rows of desks with partitions, a meeting table at one end | Office floors 8 m and wider |

## Pieces

Every piece is `@discardableResult static func <piece>(_ p: Placer, ...) -> Bool`: it reserves its own footprint and
builds only if it fits, returning whether it did.

| Function | Footprint u × v, height | Cover | Notes |
| --- | --- | --- | --- |
| `KitX.desk(_ p: Placer)` | -0.8...0.8 × 0...0.8, 0.76 m | low, see-through under | back against v = 0 |

## Pictures

`--decor-gallery <name> <dir>`: list the slot names and what each shows.
