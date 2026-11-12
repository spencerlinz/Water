# Slipstream

A squad battle royale for macOS, written in Swift with a custom Metal renderer — the sister game to **Strike**. It
reuses Strike's engine (renderer, GLTF asset loader, skinned characters and animation, guns, bots, networking) and adds
three things of its own:

1. **Movement built around momentum** — sprint, crouch-slides that gain speed downhill, slide-jumps, air strafing,
   wall kicks, mantles and wall climbs, zip lines, jump towers and a skydive, with no fall damage.
2. **One huge map: Austin, Texas** — a stylized, scaled-down Austin about 4 km × 4 km, from the Capitol and downtown
   to Lady Bird Lake, Zilker, Barton Springs, Mount Bonnell, UT, I-35, East Austin and Mueller.
3. **A world renderer that streams** — the city is cut into chunks that are built off the main thread, drawn at a
   level of detail that suits their distance, frustum-culled and evicted under a memory budget, so frame time stays
   flat from the street to the dropship.

Strike's own 5v5 maps (Saltline, Foundry, Cloister, Zarichne, Timberfall) are still in the game and play as they do in
Strike.

## Build and run

```bash
./build.sh
open build/dd/Build/Products/Release/Slipstream.app
```

Needs Xcode and `xcodegen` (`brew install xcodegen`). Unlike Strike, builds are not signed for in-game updates and the
in-game updater trusts no key: Slipstream has no update channel. Settings and career are stored under Slipstream's own
bundle id (`com.spencerlinz.Slipstream`), separate from Strike's. LAN games use UDP port 27787 and the Bonjour type
`_slipstream._udp`, so Slipstream and Strike never see each other's games.

## Controls

MOVEMENT_CONTROLS

| Action | Keyboard / mouse |
| --- | --- |
| Fire / scope | Left click / F |
| Reload | R |
| Pick up (guns, plates), ride a zip line, use a jump tower | E |
| Main gun / sidearm / frag | 2 / 1 / 3 |
| Patch kit / med pack / shield cell / shield pack | 5 / 6 / 7 / 8 |
| Map (hold) | Tab |
| Jump out of the dropship | Space |
| Pause | Esc |

Everything can be rebound under Settings and Controls, on keyboard and controller.

## A match

Pick **Austin** as the map and press Play. Twelve squads of three (you lead squad one, with two bots) board a dropship
that crosses the city on a random line at 420 m. Press Space to jump; your squadmates jump with you and follow you down.
Look down to dive, level to glide.

Everyone lands with a sidearm and one magazine. Loot lies on floors, rooftops, streets and yards — more of it, and
better, at the hot places (Downtown, the Capitol, UT, Mueller): guns with a box of their rounds beside them, three kinds
of ammunition (light, heavy, marksman), shield plates I–III (25 / 50 / 75 / 100 shield), patch kits (+25 health),
med packs (full health), shield cells (+25 shield) and shield packs (full shield), and frag grenades. Walking over
ammo, heals and grenades picks them up; guns and plates need E, so nobody swaps by accident. Healing takes a few
seconds, slows you, and stops if you shoot, reload or switch weapons. Damage comes off the shield before health. A
fallen soldier's kit spills on the ground where they fell.

The ring starts around the whole city and closes seven times. Each ring waits (its next circle shown on the map and
minimap), then shrinks to it; outside it you lose health every second, straight through shields, faster each ring
(2, 4, 6, 10, 15, 22 and 30 a second). The last squad with anyone standing wins.

Bots drop on a place the ship passes within gliding reach of, weighted toward hot places; loot what they land on
(guns first, then plates, ammo for their guns, heals); heal between fights; stay near their squad; and head for the
next circle with room to spare before it closes.

## Movement

MOVEMENT_SECTION

## The map: Austin

MAP_SECTION

## Rendering at city scale

RENDER_SECTION

## Headless checks

None of these opens a window.

| Command | What it does |
| --- | --- |
| `Slipstream --move-test` | Scripted movement on the Proving Ground: measures speeds, distances and heights for every move at 30, 60 and 144 Hz, and fails if any is out of range |
| `Slipstream --move-shots <dir>` | First-person frame strips of each move, and third-person strips of the body poses |
| `Slipstream --royale-sim [--map austin] [--squads N] [--size N] [--pace x] [--seed n]` | A whole match between bots, printed every 30 s: ring, squads and soldiers left, how many are armed and plated, kills; then the winner and the simulation cost per step |
| `Slipstream --royale-shots <dir> [--map austin]` | Pictures of a match with the HUD: on the ship, skydiving, landed, looting, the full map, first contact, the end |
| `Slipstream --frame-bench` | Frame times on the full Austin map along a scripted path: the dropship line, a skydive into downtown, street level, rooftops |
| `Slipstream --austin-shots <dir>` | The city from a dozen vantage points |

The Strike checks (`--feature-test`, `--sim`, `--bench`, `--fp-shots`, …) still work on Strike's maps.

## Not done yet

- Battle royale is offline (you and bots). LAN and online play still work for Strike's 5v5 modes on Strike's maps.
- Bots don't climb stairs to loot upper floors, and on the big map they steer with feelers rather than a navigation
  grid.
