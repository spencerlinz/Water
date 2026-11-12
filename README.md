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

| Move | Keyboard / mouse | Controller |
| --- | --- | --- |
| Move / look | WASD / mouse | Left stick / right stick |
| Sprint (hold, or toggle under Controls) | Shift | L3 |
| Jump | Space | A |
| Crouch; while sprinting, **slide** | Ctrl or C | B |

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

All movement is in `Slipstream/Game/Movement.swift` and is tuned by the numbers in its `Move` table. Every move is
the same at any frame rate: `--move-test` runs each one at 30, 60 and 144 Hz, and the results agree within 2.4%.

| Move | How | Numbers |
| --- | --- | --- |
| Jog / sprint / crouch walk | Hold Shift while moving forward to sprint | 4.6 / 7.2 / 2.2 m/s; 95% of sprint speed in 0.32 s |
| **Slide** | Crouch while sprinting (6 m/s or more) | Boost to about 9.7 m/s, then 1.1 s and 6.6 m on the flat. 2 s cooldown on the boost, so spamming it on flat ground doesn't chain speed |
| **Downhill slide** | Slide down a slope | Gravity pulls you along it: 14.2 m/s peak on a 20° slope, 15.5 m/s on 30°, capped at 17 m/s. Uphill it dies within 4 m |
| **Slide-jump** | Jump out of a slide | Keeps the slide's speed in the air |
| **Bunny slide** | Hold Crouch as you land with speed | Straight back into a slide with no friction frame; a three-hop chain stays at about 9.7 m/s |
| **Air strafing** | Steer with WASD and the mouse in the air | Momentum is kept. Air control turns you (100° in a second) but never adds speed; holding back brakes gently |
| **Wall kick** | Jump within 0.2 s of touching a wall in the air | Bounces you off at 6.6 m/s or more with an upward kick (+0.8 m); keeps 92% of your speed along the wall; up to 3 per jump, never the same wall twice |
| **Mantle** | Hold Forward into a ledge in the air | Pulls up onto ledges up to 1.5 m above your feet (a 2 m wall from a standing jump), in 0.22 + 0.14 s per metre |
| **Wall climb** | Jump at a wall and hold Forward | Climbs at 2.5 m/s for 0.42 s, then mantles: 2.6 m and 3.2 m walls can be climbed, 4 m can't |
| **Falls** | — | No fall damage, ever. A landing over 12 m/s slows you to 55% for 0.35 s, unless you hold Crouch and roll into a slide |
| **Zip lines** | E near a cable (or Jump into one in the air) | Ride at 11 m/s the way you're looking. Jump to leave with the ride's speed and a hop; Crouch drops off |
| **Jump towers** | E on a glowing pad | Launch to 140 m above it, then skydive |
| **Skydive** | Look down to dive, level (holding W) to glide; WASD steers, S brakes | Glide 24 m/s forward while sinking 8 m/s, so 1.24 km of reach from the 420 m dropship (52 s); a straight dive reaches the ground in 11 s |
| **Swimming** | Water deeper than 1.1 m | 3.5 m/s at the surface; mantle out at a bank or edge |

In first person the eye drops into a slide and eases between heights, a wall kick rolls the view a little, the field of
view widens slightly with speed, and the gun drops while sprinting and is lowered while climbing, skydiving and
swimming. Other soldiers are drawn sliding (leaning back, lead leg out), mantling, hanging from a zip line and
spread out in free fall. Bots sprint to anything more than 10 m away and mantle what's in their way.

`--move-test` checks all of it on the **Proving Ground**, a test course (`--map proving`) that isn't in the menus:
flat ground, 20° and 30° slopes, walls from 1 to 4 m, a wall-kick corridor, a zip line, a jump tower and a pool.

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
