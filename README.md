# Water

*Water was called Slipstream until December 2026. Players see Water everywhere: the app (`Water.app`), its menu bar and
window, the main menu, permission prompts, invitations. Everything inside keeps the old name, so that saves, friends'
copies and the network all carry on as they were: the project, target, scheme and source folder, the executable
(`Contents/MacOS/Slipstream`), the command-line flags, the bundle id `com.spencerlinz.Slipstream` (settings and career),
`~/Library/Application Support/Slipstream` (profiles, badges, diagnostics and the update key), the Bonjour type
`_slipstream._udp`, the `slipstream://` invitation link and `.slipinvite` files, and the update signature's wording.
The build comes out as `Slipstream.app`; a copy still called that in an Applications folder renames itself `Water.app`
the first time it quits (`UpdateClient.takeNewName`), which is how friends' copies updated from a host get the new name.

The logo and the app icon are SYLVARA side on against black, water from its feet and back turning into the solid mech
toward its rifle: what the war is over and what it is fought with. To make them again: `Slipstream --logo-pose
<dir>/pose.json` (its pose as the game stands it), `Blender -b -P Tools/blender/water_logo.py -- Assets/models
<dir>/pose.json <dir>` (the renders, about two minutes), then `swift Tools/make_logo.swift <dir>` (the icon's sizes into
the asset catalog, `Assets/logo/water_logo.png`).*

## Videos

Both are rendered by the game itself, with the new graphics. Click a picture to watch.

| [![Gameplay trailer](Docs/videos/water_trailer.jpg)](Docs/videos/water_trailer.mp4) | [![A tour of the graphics](Docs/videos/graphics_tour.jpg)](Docs/videos/graphics_tour.mp4) |
|:---:|:---:|
| **Gameplay trailer** (1 min 20 s, with sound) | **A tour of the graphics** (49 s: hills, streets, rooms, rain and night) |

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

Needs Xcode and `xcodegen` (`brew install xcodegen`). `build.sh` signs every build with Slipstream's own update key,
`~/Library/Application Support/Slipstream/update-signing.key`, made by `Tools/update_key.swift` on the first build
(Strike's key is never used); its public half is in `Slipstream/Net/UpdatePublicKey.swift`. To give a friend the game,
zip a copy renamed `Water.app` (`ditto -c -k --keepParent Water.app Water.zip`). Keep a copy of the key:
without it, friends' copies can no longer take your builds from inside the game. Settings and career are stored under Slipstream's own
bundle id (`com.spencerlinz.Slipstream`), separate from Strike's. LAN games use UDP port 27787 and the Bonjour type
`_slipstream._udp`, so Slipstream and Strike never see each other's games.

## Controls

| Move | Keyboard / mouse | Controller |
| --- | --- | --- |
| Move / look | WASD / mouse | Left stick / right stick |
| Sprint (hold, toggle or auto: Settings → SPRINT) | Shift (on auto, hold it to jog) | L3 |
| Jump | Space | A |
| Crouch; while sprinting, **slide** | Ctrl or C | B |

| Action | Keyboard / mouse |
| --- | --- |
| Fire / scope | Left click / F |
| Knife (quick melee; press again to cut back; LB on a controller) | V |
| Reload | R |
| Pick up (guns, plates), ride a zip line, use a jump tower | E |
| Knife in hand / main gun / sidearm / frag / flashbang | 1 / 2 / 3 / 4 / 5 |
| Smoke grenade in hand / thrown at once (in a royale, where 6 is a heal: 4 pressed again, or X with no flashbang) | 6 / side mouse button |
| Rocket or grenade launcher (on a controller: the main gun's button again) | H |
| Patch kit / med pack / shield cell / shield pack | 5 / 6 / 7 / 8 |
| Map (hold) | Tab |
| Chat (shows chat again if it was hidden; offline too, for the cheats) | Y or Enter |
| Mouse sensitivity, down to 0.1 | Settings, or [ and ] |
| Ping: tap for what the crosshair is on, double tap for danger, hold for the wheel | Z or middle click |
| Jump out of the dropship | Space |
| Pause | Esc |

Everything can be rebound under Settings and Controls, on keyboard and controller.

## A match

Pick **Austin** as the map and press Play. A hundred players — 32 squads of three and 2 duos (you lead squad one, with
two bots) — board a dropship
that crosses the city on a random line at 420 m. Press Space to jump; your squadmates jump with you and follow you down.
Look down to dive, level to glide.

Loot has only a faint sheen round it within about 20 m (in the colour of a gun's rounds): no beams or glowing pools,
so you have to look. Your squadmates have a faint teal outline, and with one in your crosshair their name and distance
show above it. The minimap
and the full map (M) show the city from above: roads, the river, parks, woods and every building, drawn from the
map itself (`Game/MapPicture.swift`).

Everyone lands with only the knife (and a magazine's worth of light rounds for the first handgun they find). Every floor of every building, and every roof you can get onto, has
two guns, each with a box of its rounds, and at least two more things: heals, shield cells and batteries, plates,
grenades, ammo. A floor with too few loot spots has the rest set down beside the ones it has, so a two-storey house
has at least four guns. Most spots outdoors have something too. Better gear at the hot places (Downtown, the Capitol,
UT, Mueller). Loot: guns with a box of their rounds beside them, three kinds
of ammunition (light, heavy, marksman), shield plates I–III (25 / 50 / 75 shield: one, two or all three bars; a plate is full when found, and one dropped
for a better plate keeps whatever charge it had), patch kits (+25 health),
med packs (full health), shield cells (+25 shield) and shield packs (full shield), and frag grenades. Walking over
ammo, heals and grenades picks them up; guns and plates need E, so nobody swaps by accident. Healing takes a few
seconds, slows you, and stops if you shoot, reload or switch weapons. Damage comes off the shield before health. A
fallen soldier's kit spills on the ground where they fell.

Guns hit softer than in Strike's 5v5 modes: against full health and a full shield (175) a rifle, carbine or machine
gun takes about a second of steady hits, the SMG a little more, the marksman rifle three body shots, and no gun kills
with any one headshot (heads take 1.5–1.75 times the damage).

The ring starts around the whole city and closes seven times. Each ring waits (its next circle shown on the map and
minimap), then shrinks to it; outside it you lose health every second, straight through shields, faster each ring
(2, 4, 6, 10, 15, 22 and 30 a second). The last squad with anyone standing wins.

**Knocked down, and revives.** Everyone has 100 health (plus up to 100 shield from a plate). Running out while a
squadmate is still on their feet knocks you down instead of killing you: you kneel and crawl (about 1 m/s), and can't
shoot, heal or pick anything up. Down, you have 100 health of your own that bleeds away over 90 seconds and that enemy
fire, grenades and the ring take off (shields don't help); at zero you're out. A squadmate who stands over you and
holds E (Use) for 5 seconds gets you back up with 30 health; the bleeding pauses while they do, and letting go starts
the revive over. When nobody in a squad is left standing, everyone in it who is down is out too. The kill feed shows
knocks as DOWN; the squad list shows who is down, how long they have left, which way they are and how far, and the
revive's progress. Bots revive their squadmates (you included) when they aren't in a fight, crawl toward help when
they're down, and shoot standing enemies before finishing downed ones. In a 100-player bot match about 80 soldiers
are knocked down; about 15 get revived.

**Watching once you're out.** Dead in a royale, you watch only your own squad while anyone in it is alive (down counts),
by squad and never by the colour a character wears. Once your squad is out, you watch the squad that wiped it out (whoever
made the last kill on it, or knocked that one down); once that squad is out too, the squad that wiped *them* out, and so
on. A kill nobody is credited with (the ring, a fall, your own grenade, one of the map's own people) leaves the credit
with whoever killed one of them last; a squad nobody touched hands you to the squad still in nearest where you were
looking. The fire and scope keys go round the living of that squad only, and V (or N) switches between first and third
person: there is no free camera in a royale (a free view chosen for the team modes shows as third person there). The host notes each kill
as it makes it and every client notes the same kills from their events, so it works the same online with nothing more
on the wire (`Game/RoyaleSpectate.swift`). Watching someone in a mech, first person is the view they have of it themselves
(over its shoulder, through SYLVARA's scope when they're scoped in, with its hull in the title) and third person the same line
from further back, never from their head inside the hull. `--feature-test` and `--net-royale` check it.

Bots drop on a place the ship passes within gliding reach of, weighted toward places with guns nearby, and squads
spread out over the map. They loot what they land on, upstairs and on roofs too (guns first, then plates, ammo for
their guns, heals); heal between fights; stay near their squad and join a squadmate's fight; only shoot within
their gun's range; and leave for the next circle when its closing edge would otherwise catch them.

Over Austin matches with seeds 5, 7, 11, 13, 17 and 23, about 9 in 10 bots still alive at 210 s carry a long gun and
a plate, about 1 death in 70 is to the ring, bots hit about 20% of their shots, and every match ends with a winner
(about 13 minutes).

### Money and buy stations

Everyone starts a match with $1,000. Knocking an enemy down pays $150, finishing one $350, and wiping out a squad pays
whoever did it $500 and each of their squad still alive $200. A buy station (a grey kiosk with a green screen and a
yellow top, and a green $ on the maps) stands on open ground at every named place. Stand at one and press Buy (B):

| Key | Item | Price |
| --- | --- | --- |
| 1 | Upgrade the gun in hand, up to level 5: +5% damage and a bigger magazine each | from $300, more each level |
| 2 | The next shield plate up, full | $400 / $900 / $1,600 |
| 3 | Recharge your shield | $300 |
| 4 | Med pack | $300 |
| 5 | Shield battery | $350 |
| 6 | Frag grenade | $200 |
| 7 | A box of rounds for the gun in hand | $100 |

Upgrades stay with the gun: drop it or swap it off the floor and they lie on the ground with it, for whoever picks it
up.

**Your guns in the suit** (`Game/Suit.swift`). Putting it on, you keep everything you carry. The main gun and the rocket
launcher work as they do out of it, sights and all, and the shops sell guns and rounds to someone in it as to anyone.
With the sidearm in hand you have the pair: your own sidearm in the left hand on the trigger (its own rounds, its
scatter halved), and the suit's rocket pistol in the right on the sights key, four small rockets and a short reload, on
the battery. So the sidearm has no sights in the suit. Flat, the rocket pistol is dead, but your own guns still fire.
Bots in it use the pair on mechs and their main gun on people. Online, protocol 95.
**A mobile buy station** ($2,000, `Game/RoyaleShop.swift`) folds up to carry, one at a time. Away from every station,
the HUD says B PLANT MOBILE STATION (or to find level open ground), and Buy plants it on the ground in front of you,
facing you: a station like the rest from then on, a little smaller, for anyone, to the end of the match, and on the
maps. Planted, you may buy another. (It has no collision: you walk through it.)

**Batteries are priced by what's been used.** At a station, SUIT BATTERY charges the anti-mech suit's battery full for
as much of $10,000 as it has run down (70% used, $7,000), and MECH BATTERY charges a mech's armour full, the one you
pilot or else your own, for as much of half the mech's price as it has lost (half gone on the first mech, $2,500).

**Buying a squadmate back takes their dog tag** (`Game/RoyaleBuyBack.swift`), in every royale. Someone who falls
drops their tag where they fell, with a thin gold beam over it and a gold diamond on the maps that only their squad
sees. A squadmate picks it up by walking over it (an enemy can't), and whoever carries it can buy them back at any
station for $1,500 while the ring allows. Anyone who falls carrying tags drops them too. Bots fetch a fallen
squadmate's tag (the nearest of the squad goes) and buy them back with it. In Mech Royale nobody bombed out of a hex
drops a tag.

The buy page shows everything pictured (the guns, plates, heals, ammo, the scope and the mechs as their own models; the
suit and a squadmate to buy back drawn), and beside the tiles the one pointed at large, with what it is and its numbers
as bars: a gun's damage, fire rate, magazine, bullet speed, recoil and handling; a plate's shield; a heal's healing and
use time; a mech's armour, speed and gun.

A mech's features are bought at a station on foot wherever it is parked, or from its cockpit with it standing within
16 m of the station: with a mech of your own, every station near has that ring drawn round it on the ground, green
while yours is inside it.

### The FAL, the knife and the ANVIL

**The FN FAL** (`Tools/build_fal.py`): a full-power 7.62 battle rifle in oiled wood and phosphate-black steel, an
L1A1 with a ring rear sight. Semi-automatic, one shot a pull, 20 rounds. In the team modes it is key 9 in the buy menu
($3,500): 39 a hit, so three body shots kill without armour, and a headshot kills. Fired faster than about four a
second it throws shots wide, so it doesn't beat the AK up close. In a royale it is on the floors and takes heavy
rounds (23 a hit). **Its 6x scope** (PSO-style, on a side mount) costs $1,200 at a buy station or in the gunsmith,
once you hold a FAL; the gunsmith also fits it the 2x or 3x red dot, on its dust cover as on a top-cover rail. Bots
take FALs over SMGs and buy the scope.

**The knife** (`Game/Knife.swift`): V (LB on a controller) from whatever is in hand, and again for the backhand. A
slash takes 20 in the team modes (85% of it through Kevlar) and 30 in a royale (shield first), a third of what it once
did; a cut from behind takes twice that, and in a royale one cut still finishes someone knocked down. It reaches 2 m and lunges up to 1.4 m at
someone just out of reach. A knife kill pays $1,500 in a team match. It glances off mechs and the anti-mech suit, and
in a mech V swings the sword (the ANVIL's punch). The spectate view moved to N; V still changes it while you're dead.

**The knife comes first.** It is everyone's own weapon, always on 1: in hand it puts the guns away and the trigger
cuts; 2 and 3 take the guns back. It is all anyone has until they get a gun. A team match starts
everyone with only the knife, and anyone who died starts the next round with it again: the P9 costs $200 (key 0 in
the buy menu; the other keys stay where they were), or pick one up. In a royale everyone lands with only the knife
and every gun is found; the fallen leave their P9 with the rest. A territory class still comes with its guns. With no
gun the knife is held ready in the left hand, the right up on guard; the trigger cuts, and held keeps cutting; the
crosshair is a dot. You can throw away your last gun too. Bots buy a P9 with their first $800 (or now and then the
Desert Eagle), go for a gun lying nearby, and with only the knife run at anyone within 16 m.

**Territory points.** A side loses points only while the other holds every territory: 100 every ten seconds. Holding
some of them, or most, costs nobody anything; it only gives the ground.

**Territory classes** (`Game/Territory.swift`): nobody buys in a territory match. The buy key opens the loadout, and
any of the four classes can be taken at any time: there and then during the freeze, otherwise the next time you come
back. Choosing the rifleman or the sniper is choosing its gun: the rifleman with the AKM or the M4 (whichever side you
are on), the sniper with the FN FAL or the M62 bolt-action. The submachine gunner has the MP5 and the machine gunner the
M249. Keys 1 to 6 take a class and gun, and 7 upgrades the class you are set to be. Until you choose you are a rifleman
with your side's own rifle. The M249 is a light gun everywhere: a 50-round belt with 100 rounds besides, and 27 a hit
(13.5 in a royale). Advances (a kill earns 1, taking an area 3) upgrade your class: Kevlar, a frag, the Desert Eagle, then a
second frag. Each also adds to the magazine: a tenth for most guns, a third for the MP5. For the M249 each adds a quarter
of the way to a full 100-round belt (62, 75, 87, 100), and the first upgrade also brings it to 30 a hit. A class's
two guns share its upgrades; the gunsmith's work stays on the gun it was done to. Each bot picks a class and a gun (the
machine gun too), and now and then takes up another as it comes back. Online, the host decides each pick and tells
everyone (protocol 52). `--feature-test` checks the classes, guns, belts and damage offline; `--net-match` ends with an
online territory match in which a joiner takes the FAL, then the light M249 and its first upgrade, then the M4.

**Cheats**, typed in chat (Enter or Y), in a match you play offline or host: `!god` and nothing hurts you (no death,
no knock-down, your mech takes no damage) and your money stays at $50,000; type it again to turn it off. `!all` lays
one of every gun on the ground round you (in a royale with a box of every kind of ammunition). Online, chat tells
everyone who used one; in someone else's match they do nothing.

**The ANVIL** (`Game/MechAnvil.swift`, model by `Tools/build_mech_anvil.py`), drawn from a sketch by the game's
players: a second mech beside the first, a heavier brawler, with plasma cannons in its fists, a nine-tube rocket box
on each shoulder and a punch. It is bought and called down at a buy station like the first. Every mech comes with its
main gun on the trigger (the first mech's rotary cannon, the ANVIL's plasma fists); the rest is bought a feature at a
time, on the mech itself: point at its kind in the buy center and the panel beside the supplies shows yours large,
each upgrade marked where it goes on it (armour on the body, guns on the arms, thrusters on the back), fitted or with
its price, and listed under it; click a mark or a line to buy it (`BuyCenter.drawMechDetail`). With one of your own
standing, or from its cockpit, you may still buy another of any kind: the tile asks twice, it drops in by the station
clear of yours, and the first stays where it stands, still yours. The station upgrades the one you pilot, else the one
you bought last.

| | ANVIL | First mech |
| --- | --- | --- |
| Chassis, with half armour | $12,000 | $10,000 |
| Armour | 8,000, to 16,000 for $6,000 | 6,000, to 12,000 |
| Walk / run | 9 / 15 m/s | 12 / 20 m/s |
| Comes with | plasma cannons | rotary cannon |
| Bought after | shoulder rockets $3,500, boost $2,000, punch $2,000 | rockets $3,000, boost $2,000, sword $2,500 |

The plasma cannons fire a fist at a time, a bolt every 0.17 s at 130 m/s (48 to a soldier with a 2.6 m splash, 160
to a mech), so they have to be led. Firing non-stop overheats them in about 4 s; they lock and vent for 2.4 s, and
Reload vents early. Bolts set cars alight, and three to one spot melt a hole through a wall. A salvo is six rockets,
three from each box, reloading in 9 s. A third of the bots save up for an ANVIL.

**Under fire in a mech**, the pilot sees what is coming (`HUDRoyale.watchMechHits`): a red mark round the crosshair
toward each hit, brightest when new and gone in under three seconds, the circle flashing as one lands, HULL HIT with
the armour left, and a heavy blow on the hull in the cockpit (an alarm under it when the armour is low). An enemy
SYLVARA's laser on the mech shows TARGETED - MOVE! with a pulsing mark toward it, and a rocket locking on shows ROCKET
LOCKING (then LOCKED ON) with an amber mark and a lock tone. Through SYLVARA's scope the marks sit on the scope's rim,
with the armour low in the lens. Lock-ons are known offline and to the host; someone who joined isn't told of them.

**A stuck mech** (`Game/MechStuck.swift`): wedged part way into a wall (walked off a ledge beside it, or come down out
of the air next to a building), a mech slides out by itself, the shortest way, at 6 m/s. Penned in (down in a hole it
can't climb out of, boxed in between buildings) or caught however it turns: once its pilot has pushed it for 2 s
without it getting 3 m from where it was, the HUD says STUCK? HOLD C TO BREAK FREE. Held for 1.2 s (the bar fills),
it hops out on its thrusters (SYLVARA's jets) onto the nearest open ground it couldn't have walked to, with room round
it; if it wasn't penned in after all, a few metres off where there is room to turn. The hop takes 0.8 to 1.2 s, up
straight, over in an arc high enough to clear everything big on the way, and down nearly straight, its jets braking it
to a firm landing that goes as any mech's does (its knees give, dust); the host flies it and everyone sees it where the
host has it. In Mech Royale it never leaves its hex.

**Wrecked, kneeling, smoking** (`Game/MechStates.swift`, measured by `--mech-gait`): a mech brought to no armour
throws its pilot clear and pays whoever did it at once, then collapses over 1.3 s before it blows up: its power dies
with a falling whine and a groan of its frame, its knees buckle one before the other, and its hull drops and tips away
from the killing blow (onto its knees, back onto its haunches, or over to a side; a side of its own when the blow
can't be told) until it hits the ground with a crunch, sparks and dust, never through it. Meanwhile it can't be driven,
boarded or hurt, bots and rockets don't pick it out, and it stays solid. Under 35% armour, thin dark smoke trails off
its hull, thicker as the armour runs out. Standing empty, a mech kneels, hips down, knees forward and the cockpit low;
it rises as its pilot climbs in and kneels again over a second when they climb out, on hissing hydraulics. Called down
from the sky it lands standing and kneels 1.6 s later if nobody is aboard. Every Mac works these out from what the
host sends (the armour, the pilot, the climb in, and which way it falls: protocol 62), so a joiner sees the same.

**How a mech walks** (`Game/MechStep.swift`, measured by `--mech-gait`): each foot stays planted where it came down
while it bears the weight and swings forward to land again at a fixed point in the stride (the left foot as the stride
passes each even multiple of pi, the right each odd one), the steps shorter and quicker below a walk. It gets going
with a quick first step off the foot it pushes from, and stopping it finishes the step it is in and takes another if a
foot is left out of place, so it stands square. On uneven ground each sole that is down sits on what is under it,
pitched and rolled to the land (level on a kerb, a step or a roof), and the swinging foot keeps clear of the ground
along its way; up and down a slope its steps go shorter and quicker and it leans into the climb, its hips held low
enough for the lie of the ground the whole stride through and rolled a little with a slope across them, the hull
upright. Its hips sit low enough that a leg never locks straight, lowest just after a foot comes down, swaying over the
foot that is down, the hull twisting a little against each step with the guns held on the aim. Below 35% of its armour
it limps, worse the less it has left: the bad leg's stance cut short, the hip dipping that side and the hull rolling
with it (from its health, so the same for everyone). Strafing, its legs turn at most 50° from where
it aims and it steps across; turning where it stands, they come round under it a step at a time. A dash holds its feet
and it glides low on its thrusters, leaning in. Every landing (off a ledge, out of the sky, SYLVARA out of the air)
buckles its knees as hard as it came down. Hits jolt the hull back, harder for a heavier blow, and the guns kick. The
pilot's view rides a little of all this (a dip at each footfall and on landing, dropping back behind a dash, the guns'
kick, shaking with a hit as heavy as it was) with the middle of the view always on the aim and never rolled.

**Enemy mechs' armour** (`HUDRoyale.drawMechBars`): over every other squad's mech in sight, piloted or standing EMPTY,
a red bar of the armour it has left, marked every thousand, with what a hit just took draining away in white, and its
kind over it. Smaller and fainter with distance, out to 520 m, and never through walls.

**Launchers are a weapon of their own** (`Game/Launchers.swift`): the rocket and grenade launchers go in a fourth
slot, carried as well as the knife, the sidearm and the main gun, and taken in hand with H (on a controller, the main
gun's button pressed with the main gun already in hand, and again to go back). Picking one up or buying one replaces
only the launcher carried, which goes down with its loaded rocket counted back in with the rest. The anti-mech suit
keeps it, in its own slot, as it keeps the main gun. Online, the launcher and what it has loaded go to everyone (protocol 60).
Every rocket does half against a mech what it once did, in every mode: the launcher's 1,000, a mech's own 450, the
anti-mech suit's 350 and a local's or hired gun's 300 (`Projectile.Kind.blast`).

**SYLVARA** (`Game/MechSylvara.swift`, model by `Tools/build_mech_sylvara.py`): the third mech, a slender winged sniper
about ten metres tall, a third shorter than the other two, in pearl-white armour over grey lit in small blue lights. Its
shells are swept and pointed: a tall helmet with a crest and long fins swept back from it, a chest coming to a keel,
blade-like skirts down its hips, and two wings of long angular blades fanning up and back from behind its shoulders.
It holds a long rifle at the shoulder, and flying it leans on into the flight, one knee drawn up. It is $16,000 and comes whole: nothing more to buy, and no more armour than it comes with, 3,000, half what the first
mech is dropped with. What it has instead:

- **It flies.** Jump lifts it off (it needs a quarter of its fuel to), its wings spreading; held, it climbs at 11 m/s;
  let go, it glides slowly down; Crouch dives. It flies at 22 m/s, up to 60 m over the ground under it. Seven seconds
  of being up and the fuel is gone: the thrusters cut and it drops. The fuel fills again on the ground, in 8 s from
  empty. It can't be climbed out of in the air. Its legs reach down for the ground as it comes in; landing, its knees
  give and its hips drop (up to 1.65 m, as hard as it came down), its body bowing over them and its wings drooping,
  then it stands up again in under a second, and a little dust rolls out from under it. Its jets roar softer than a
  dash (about 6 dB under as they hold it up, 3 dB as they light), no oftener than every 1.1 s.
- **Moves in the air.** Q and E (LB and RB on a controller) throw it into a barrel roll to the left or the right:
  about 29 m sideways in 0.85 s, turned right over about its hips with its knees tucked up, for a tenth of its fuel,
  to dodge a laser or rockets. Jump twice
  quickly to hover: it holds its height and hardly drifts, for a steady shot; Jump again flies on, Crouch drops out of
  it. Bots in one roll out of the way when they're hurt up there.
- **Its rifle charges for two seconds before each shot.** Fire starts the charge; a red laser runs from the rifle to
  where the shot will land, for everyone to see, pulsing faster as the charge runs out, with a ring on the ground the
  size of the blast. Anyone on foot the laser falls by sees TARGETED - MOVE! The shot lands where the laser is at the
  end: a blast 5 yards (4.6 m) across that kills anyone on foot in it, shield and all, and does 2,200 to a mech. It
  braces over the charge, and the shot kicks the rifle arm up and rocks the hull back a little, settled again within
  about a third of a second. Then 2.5 s to reload. The scope (the sights key) zooms the view 4x.

It walks at 13 m/s and runs at 21. A sixth of the bots save up for one; in it they keep their distance and put the laser
at their target's feet.

**The katana** (`Game/Katana.swift`, model by `Tools/build_katana.py`, after an officer's sword of the 1930s and 40s:
a deep curve from cap to point, brass fittings, olive cord over cream diamonds, a thin blue laser lit along its edge).
In the anti-mech suit it takes the knife's place: the knife's key (Q twice) puts your gun away and draws it two-handed,
and Q puts it back. The grapple is on V in the suit. The trigger cuts, a press a cut, and the cuts run on into combos: on the ground a cut
straight down, a sweep from high on the right across to high on the left, then a spin that cuts all the way round (a
press within half a second of a cut ending carries on, any later starts again); in the air a sweep that throws you forward with it, then a
cleave that drives you down with it and cracks the ground where you land in a little dust, and no more until you
land. A cut takes 75 in a team match and 110 in a royale (the
spin 60 and 90), each target once a cut; a mech takes 900 a cut (the spin 700), so a suit that gets in under a
mech's cannon takes it apart. It reaches 2.9 m, the ground's first two cuts dash you in at someone just out of
reach, and walls stop it. Bots in the suit draw it when someone is within 4.5 m or a mech within 7 m. Right click held with it out is the guard: the blade comes up across the front, never
quite still, and 70% of the bullets that would hit you (guns, a mech's cannon), from any side, glance
off it in a burst of sparks and a ring of steel; a cut drops the guard until it ends, and with the katana out right
click fires no rocket. Hooked onto a mech's hull, you have your footing: the ground's combo, cut after cut, and each
cut keeps you up there a while longer, for as long as you keep cutting. The suit now
runs at one and a half times anyone's speed (it was twice). The suit has its own armour, four bars of 25, in the
HUD's armour bar in the suit's cyan (SUIT ARMOR): it takes a blow (bullets, blasts, blades, a mech's guns) before your
health does, in place of the shield plate, which is set aside while the suit is on. Once you have gone 10 seconds
unhurt it comes back by itself, a bar a second, on the battery (four bars from empty use 12% of it); flat, it doesn't
come back. Health still takes health packs. `--katana-shots <dir>` renders someone in the suit
through each cut, from the side and in front.

**The suit runs on a battery.** Sprinting, jumping (the thrusters' second jump the most) and the rocket pistol run it down;
your own guns and the katana don't, though a jump with it out still does. A full one sprints for fifteen minutes, or
makes four hundred jumps, or fires five hundred rockets. Flat, the suit is dead weight: half anyone's speed, no sprint,
no jump, no rocket pistol, no grapple, until a station charges it full again (the SUIT BATTERY row while you wear one, $10,000 from flat,
less as less is used; bots in one go and charge it when it's low). G (D-pad down) steps out of it, and it stays standing where you were, down on
one knee, with whatever battery, shield and rockets it had (your own guns go with you); Use beside a suit standing empty climbs in, yours or anyone's.
One whose wearer falls stays standing where they fell. The suit's panel shows the battery, red when low.

**Every gun's magazine is changed by hand** in first person, as the FAL's was first: the gun turned to show its well,
the off hand takes the magazine out (the AK's rocked off its front lug, the M4's, the MP5's and the Desert Eagle's
straight down, the M249's ammunition box unhooked from under it, the P9's out of its grip: its own magazine, a part
laid out beside it in its model's file), down out of sight, and brings a full one up and in. The bolt-action marksman
has none to change: its bolt is drawn back, four rounds are pressed into the action one at a time, and the bolt run home.
The magazine is found in each gun's own model: the pieces of it inside a box drawn round it (`Game/PresenterReload.swift`).

**The knife is drawn**: taken in hand it comes up from the hip into the ready hold over a third of a second, rather
than appearing there. **It is in the locker** too, under the guns, with the same eight finishes (seven camouflages and
gold) from the same packs; the finish put on it is the one in your hand and the one others see. Its finishes are kept
in the frag grenade's place, which has none, so saves and the network carry them as they are.

### Barrels

On every map and in every mode (the city maps' barrels too, taken out of the city as it is built and given to the
barrels' own code), a red barrel takes three bullets, or a blast close by, and goes up like a big grenade (half as far
again as a frag, a third harder), credited to whoever set it off; the red one beside it catches a moment later. It is
gone for the rest of the match, every round of it, and back for the next match. Every other barrel (the rusty steel
drums, the wine barrels) is shoved along the ground by each bullet the way it was going, and thrown by a blast, but never
goes off. Hit high it rocks, and hit hard enough it tips over the edge of its base onto its side: one FAL, marksman or
Desert Eagle round near the top, two quick AK rounds, or a blast beside it; a pistol round only rocks it. On its side a
shot across it rolls it, turning as it goes, and one along it slides it a little. Its collision, what bullets meet and
the bullet holes in it go with it (`Game/Barrels.swift`). A red barrel's holes go when it does.

Every barrel dents where a bullet strikes it, the steel pushed in round the hole, and bullets meet it dented: its mesh
is cut finer so there is something to push in (`Game/BarrelShape.swift`), the same for what is drawn and what is shot.
The round matters: how hard it shoves or tips a barrel goes by its momentum and how deep it dents by its energy, so the
M4's light 5.56 does about half what an AK round does and the FAL's 7.62 or the Desert Eagle's .50 half as much again;
and every bullet hole is as wide as its round (`WeaponDef.round`). `--barrel-shots <dir>` renders it close up.

### Buildings coming down

Every building with insides on Austin, Austin Compact and Hill Country is made of parts (`Game/Structure.swift`): its
foundation; each stretch of outside wall between windows (a pier, the building's columns) and what is over and under
each window (a spandrel); floor and roof slabs in bays a few metres long; each flight of stairs; the inside walls; the
gable roof in sections; the units on a flat roof. Whatever else is up off the ground in or by a building (furniture,
fittings, props, the facades' dressing, out to an awning twelve metres off) goes by its weight: with the part it stands
on (of two, the one under its middle: a truck across two spans of the overpass goes with the one it is mostly on), or with what that stands on (a lamp on a desk, with the floor under the desk; a pot on a counter in the street in
front of a wall, with the wall); what stands on something on the ground stays (a bench's seat on its legs); what stands
on nothing (fixed to a wall, hung from a ceiling) with the part it touches, or with the part that what it hangs from
touches: a lamp with the ceiling, a gutter with the eaves, an awning, a billboard on its legs, a water tank on its
stilts, the Capitol's dome (and its collision) with the roof under it, a zipline (and its cable) with the roof or ledge
it is fixed over. The outside as seen from afar, which takes in the whole building, holds nothing up. Nothing is left in
the air (`--float-test`, which goes by weight too). Each part knows what it rests on, worked out from where its boxes
are, the same on every Mac: a wall on the wall under it, or bridged by the two beside it over a gap; a slab on the walls
along both its long sides (or one of them and the wall down its middle), or bridged by the bays either side; a flight
of stairs on the floor at its foot and the floor round the top of it; a roof on the top walls along both eaves; a part
those rules find nothing under on what it touches. What stands is what can be reached from the ground that way.

The towers downtown are built in sections, each three storeys high and about ten metres across: each stands on the one
under it, or is carried by those either side of it. A level of a tower with fewer than three fifths of its sections
left can't carry what is over it, and all of that comes down (`SupportGraph.towerHold`): break more than two fifths of
the sections at a tower's foot and the whole tower falls. A section is framed in steel and concrete whatever its skin,
so the 205 m tower on Austin takes about eleven of a mech's rockets. A tower's windows are laid out across its whole
face, not section by section, so the joins between sections don't show. Its rubble spreads out round it as far as a
third of its height (15 to 45 m), in fewer, bigger lumps than a smaller building's so it isn't millions of triangles.

I-35's overpass on both Austin maps is a bridge made of parts too: each deck in spans from one row of columns to the
next (`PartKind.deck`), each span resting on the two columns at either end of it (`PartKind.column`), or on the
embankment where the deck comes down to the ground. It is built to carry a highway, so it is much harder to break than a
building: a column takes about ten of a mech's rockets, a span itself twenty or so (a building's wall takes two). With
one column of a row gone the deck still stands; with both, the spans either side of the row come down. The upper deck
coming down lands on the lower one, which gives way under it. A span comes down flat, in big slabs, onto the ground
under it, and leaves a layer of rubble a metre or so deep that soldiers, bots and mechs cross like any other. Whoever is
under it takes 80, whoever was on it rides it down (a mech too). The cars parked on it lie crushed on its rubble, and
the cars it lands on go up. Online it goes as a building does.

Each part has its own health, by what it is and what it is made of (timber and render give way soonest, stone and
poured concrete last). Rockets, grenades, the ANVIL's plasma, a car going up beside a wall, a mech's punch and sword, and
SYLVARA's shot burning through all hurt the parts they reach, and .50 rounds wear a wall down (`Game/GameCollapse.swift`).
Three of the ANVIL's punches, or three cuts of the sword (where the blade meets a wall on its way down,
`Game.swordCut`), bring down a stretch of brick wall the mech stands up against.
A part that has taken more than it can stand comes down at once. Whatever it held up, with nothing else left holding
it, groans for 0.7 s (a crack and a creak, grit and dust sifting from it; bots run out from under it) and then follows.
A floor coming down lands on the one under it, which gives way a moment later if the weight and the drop are too much
for it, and carries it all on down. Whoever is under what comes down, in the way of a wall going over, or buried where
its rubble lands takes 80 damage (their shield first), a soldier or a mech alike, and then nothing more from a building
for 5 s. Whoever stood on a floor rides it down, hurt less the less it falls. A kill goes to whoever brought it down,
if they were on another side.

It comes down as it stood, all of it at once, outside walls leaning out as they drop, and breaks up where it lands:
pieces thrown out from under what follows, dust bursting out along the ground, and a crash that is bigger the more comes
down. Where it lands it leaves a heap of rubble (`Game/CollapseHeap.swift`): drawn, solid, met by
bullets, and walked up and over (no step in it taller than 0.28 m), with room to stand under any floor still over it.
Dust rolls out from it as it lands. Whoever it lands on ends up on top of it, and loot where a floor was falls with it.
Jump at the foot of the rubble or on its slope and you climb up onto it, as high as it is up to two metres ahead.
A mech walks up onto rubble, however small its pieces, and over it, never into it (`Game.mechGround`).
The bots' map of the way round is brought up to date round it (`RoyaleNav.refresh`), and the rubble is open ground to
them.

Online the host decides. Each stage goes to the others as which parts of the building are down and which are about to
go, a bit each (`NetEvent.buildingDown`, a few dozen bytes); someone joining part way is sent what is down with the
loot. Every Mac makes the same change from that: the parts gone from the collision, from what bullets meet and from
what is drawn, and the same heap. What is only seen and heard (pieces falling, dust, the crash) is each Mac's own.
Protocol 76 (75 and earlier had the cover in the open whole, 73 the overpass whole, 72 loose things going with the
part they touched, 71 the towers whole).

`--collapse-test` checks it headless and `--collapse-shots <dir>` films it (with its sound) and takes stills;
`--overpass-shots <dir>` films the overpass coming down.

**Things out in the open break too** (`Game/StructurePieces.swift`, `Game/GamePieces.swift`): the cover and clutter in
yards, lots, fields and streets (stacks of crates and pallets, jersey barriers and blocks, sandbags, low walls, dumpsters,
tyres, drums, containers, the boxcars on the siding, benches, crates and bins standing on their own). Whatever touches
makes one piece, and each piece is a building of one part, so everything that hurts a wall hurts it and it goes online
as a building does. Nothing in a building, fixed to one, a fixture of the map (ziplines, jump towers) or holding up
something left whole is a piece. What a piece can take goes by what it is made of and how much of it there is: a rocket
breaks a stack of crates, a jersey barrier takes one or two, a container two or three, a boxcar three or four. A mech
walking into one below its hips smashes it. Nothing of a piece holds a mech up or stops it (its collision is tagged
`SolidTag.piece`): a mech's feet go to the ground under it, so where they go is the same on every Mac even before word
of a break gets there, and PHASM can't cling to one. It breaks all at once into its boards, panels or lumps, which fly, tumble
and lie where they land for 30 s, with splinters or dust and the sound of wood, steel or concrete going; it leaves no
heap. What was on it or in it goes with it, whoever stood on it drops unhurt, and loot in it ends on the ground.

Every shipping container on the ground is a 40 ft high cube (12.19 x 2.44 x 2.9 m) standing open, its doors swung back
against its sides, with loot on its floor (now and then better); in a stack the bottom one is. Up on a roof, or as a
café on South Congress, they stay closed. The boxcars on the East Austin siding are 50 ft cars (16.4 m body, 3.2 m
wide, 4.75 m tall) on their trucks, their doors slid back on both sides, a two-step stair up into each doorway and loot
inside; their couplers don't touch, so each breaks on its own.
`--pieces-test` checks it headless and `--pieces-shots <dir>` films it (with its sound) and takes stills.

**What things break into** (`Game/BrokenShapes.swift`, `Shaders/Gfx/Debris.msl`): pieces of themselves. A table comes
apart into its own planks, a crate into boards, stone and concrete into uneven lumps and slabs, sheet metal into bent
sheets; a bin or a cone stays one thing, crushed. A fallen building lies in a heap of its own brick or concrete, with
slabs, boards and bits of wall that still have their face on. Only what a SEEKER digs or punches out leaves one of its
boulders (`--pieces-test`, `--debris-shots`).

### Doors

Every doorway in Austin and Hill Country, some nineteen thousand with the ones between rooms, has a pair of leaves hung in
it (`Game/Doors.swift` says which and how they look, `Game/GameDoors.swift` how they work). They hang shut. One swings open,
away from them, before anyone who walks into it, person, bot or zombie, stands open while somebody is in it and a moment
more, and shuts. Nothing of a door ever stops, pushes or catches anyone: walking is as if they weren't there, and so is
finding a way for bots. What they stop is sight and shot. Shut, one hides what is behind it but for its panes, and takes
the bullet; a rifle's round (any rifle, the machine gun, the .50) goes on through timber with 62% of its harm. A few hits
take a leaf off its hinges, many more for steel; a frag, a rocket or a mech up against it smashes it, for the rest of the
match. The host says which open, shut and break (events 83 and 84, and `LootSyncPacket` for someone joining part way); a
client swings its own player's at once and shuts one again the host hasn't opened within a second.
`SLIPSTREAM_DOORS_OPEN=1` draws them all standing open, `SLIPSTREAM_DOORS_DOWN=1` all kicked in and `SLIPSTREAM_NO_DOORS=1` none of
them, for pictures.

### Bot skills

Every bot moves, aims and plays at a level of 1 to 3 each (`BotSkills`, `Game/Bot.swift`), and its tier is what they add
up to: a **NEWB** is 1/1/1, a **NORMAL** bot anything from 4 to 7, a **HARD** one 8 and an **EVIL** one 3/3/3. In the
lobby each bot is set to a tier and rolls a set of skills that adds up to it at the start of the match; a royale's bots
roll each skill round the match's own level. Movement: a newb stands and shoots and runs only on a long way; a quick
mover never stops sidestepping in a fight, runs sooner, and hops when it is shot. Aim: the easy, normal and hard aim.
Strategy: a newb throws no grenades, doesn't turn for what it hears, forgets someone two seconds after losing sight of
them and keeps to whoever it first went for; a sharp one throws more often, hears a fight 55 m off (35 m for a normal
one), keeps after someone for eight seconds, and goes for whoever is weakest.

### Aiming down the sights

From the hip a spray climbs past the crosshair and the view settles back after. Down the sights each shot kicks the
view itself, in the gun's own pattern, five times as hard as before and with nothing pulling it back: the sights stay
where the next bullet goes, and keeping them on target is the whole of it. Held on and left alone, an AK's magazine
climbs about 40 degrees, the M4's 25, the FAL a few degrees a shot. The MP5 climbs straight up and never aside, about
10.5 degrees over a magazine, aimed and from the hip alike: all of it is pulling down. Each kick comes into the view
over a few hundredths of a second rather than all at once, from the hip too, so the sights climb rather than jump.
Bots fight it the same way, pulling most of it back down (easy 70%, normal 80%, hard 92%).

**Down the sights the rounds go where the sights point**, on every gun: of a gun's scatter, and of the heat a spray
builds, only a tenth is left aimed (a quarter of a degree at most), and moving aimed costs far less than from the hip.
What is left to you is the kick, the round's flight time and its drop. `--sight-shots <dir>` renders each gun down its
iron sights with the true middle marked. The M249 is the exception: standing, aimed, it is wild, a heavy kick never
the same twice up or aside and a degree and a half of scatter after a long burst; crouched it settles right down, a
quarter of the scatter and under half the kick, from the hip too.

**The digital sight** (`Sight.digital`, $950 in the gunsmith, on whatever takes the holographic): the holographic's
housing and wide window in flat dark earth, with a camera's lens in a taller nose, and in the window a screen. Whoever
is seen in the screen is picked out: foes filled in hot orange with a near-white edge and a glow that grows them a few
pixels, so one in the dark or a speck 120 m off still stands out; squadmates in teal; the rest of the picture greyed
and dimmed. Only what is really in view lights up (a wall, a tree or the gun in front hides them, as the scene's depth
says: `Renderer.drawSightMarks`, `composite_fs`); the smoke of a burning wreck and the night do not. Its reticle is a dot in four corner
brackets. `--digital-shots <dir>` sets it beside the holographic in zombie mode at night and by day. A handgun takes it
too, for $700 (`optic_digital_mini`): the same sight at three quarters of the size every way, screen and all, screwed
to the slide; `--digital-shots <dir> --pistol` sets that beside the handgun's small red dot and shows the grip with it on.

**The digital scope** (`Sight.digitalScope`, $1500, on the FAL and the M62 marksman rifle only): the sniper scope's 6x
and pin-point aim with the digital sight's screen. Looked through, its picture fills the view in a round field
(`HUD.drawDigitalScope`: a dot in corner brackets, holdover ticks, battery and zoom readout), and the whole picture is
the screen, so foes light orange and squadmates teal anywhere in it (`RenderFrame.sightFullView`), by day or night. On
the FAL it clamps to the sniper scope's side mount (`optic_sniper_digital`); on the M62 the rifle's own scope comes off
(`ModelLibrary.model(_:skin:without:)` drops the `_scope` node) and it stands on a rail of its own
(`optic_marksman_digital`). Both are built by `Tools/build_fal.py`. `--digital-shots <dir> --scope` sets each beside
the gun's usual scope.

**Smoke grenades** (`Smoke.swift`, `Shaders/Smoke.msl`): an olive can, thrown like the frag and the flashbang (6 takes
one in hand, the side mouse button throws one at once; in a royale the explosive slot, 4 pressed again, or X with no
flashbang). It lands, pops and hisses, and in a second and a half pours out a cloud five or six metres across that sits
on the ground, stays on its own side of a wall and under a ceiling, drifts a little, holds for about thirteen seconds
and thins away by twenty. Nobody sees through it, either way: players, bots (`World.canSee`), aim assist and pings all
count it as solid, but bullets and blasts go through. A digital sight still picks out whoever is in it or behind it, in
its screen, over the smoke. It is $400 in a 5v5 match (one carried) and $250 at a royale's buy station (one to an
inventory space), lies about with the supplies and drops from the fallen; bots buy them and throw one to cover a revive
or to break off a fight they are losing (with a softer arc than a frag's, so it lands where it is thrown). Online the
throw and the cloud go to everyone (protocol 66). The cloud is ray-marched at half the picture's size through the same
shape the game judges sight by, heaped and frayed with noise that rolls up out of it, lit by the sun and sky through
itself, by the map's lamps, torches and muzzle flashes near it, and hazed like everything else. `--smoke-test` checks it
all; `--smoke-shots <dir>` shows it.

What scatters the rounds around the sights is small aimed: the M249 SAW, which used to spread up to 1.6 degrees through
a long burst (its rounds visibly missing where it was pointed), now stays within about half a degree; what moves is
the view, and the sights with it.

### Bullets

Bullets travel, as in Apex (`Game/Bullets.swift`): each gun's leaves the muzzle at its own speed (a pistol's 450 m/s,
the AK's 650, the M4's 700, the FAL's 760, the marksman rifle's 820), loses a little to drag, and drops at 12 m/s²
once it has gone 25 m: nothing across a room or a street, about a metre at 300 m, which it takes most of half a second
to cross, so a far target is led and held over. Against people a bullet is up to 6 cm wider by 100 m, so a long shot
isn't a pixel hunt. The host decides what each one hits; your own are drawn the moment you fire, everyone else's on
their way. Bots lead a moving target and hold over a far one. Launchers, the anti-mech suit's rocket pistol and the mechs'
cannons are their own. `--feature-test` checks it: a shot at 8 m lands as it is fired, one at 200 m as long after as
its speed says, the drop at 25 m and 300 m, a head 300 m off hit only when held over, and a client's drawn bullet
hurting nobody.

### Diagnostics

Settings → **DIAGNOSTICS: ON** and every match you play is written down, a line of JSON at a time, in
`~/Library/Application Support/Slipstream/Diagnostics/`, one file a match (`App/Diagnostics.swift`): what the match was,
a sample of you each second (where, how you move, health, gun, aimed, frame rate and worst frame, shots and hits), every
kill and knock-down (who, with what, from how far, bot or person), you being hurt, dying and coming back, what you buy,
frames over 50 ms, and every time you push to move and get nowhere, with what the collision and what is drawn say is
ahead at three heights (an invisible wall shows as collision much nearer than anything drawn). The end has every
soldier's kills, deaths and damage and where bots got stuck most. Nothing leaves the Mac; it is for going over matches
to make the bots, movement and collision better.

### Hearing a fight

The sound effects are made by `Tools/sfx/make.py` (one recipe to a sound, several takes of each) and kept in
`Assets/audio/sfx/`, which `Engine/SoundBank.swift` loads; a sound with no file there is synthesized at launch as they all
once were. Never the same take twice running. `--sound-report` and the sound critic (`Tools/sound_critic/`) score them.
To change one, edit its recipe and run `python3.11 Tools/sfx/make.py <name>`; how loud it plays is in `Tools/sfx/levels.py`.

Gunfire is mixed the way the big battle royales do it, so a busy match stays readable (`Engine/Audio.swift`):

- Every gun has four sounds by distance: up close the full crack, body and a short tail; then a duller crack and
  thinner body; far off a low report with an echo off the city; very far, a distant thump. There are no long rumbling
  tails, which used to pile up into a constant roar.
- Sound travels at 343 m/s, so a fight 300 m away is heard about a second after its muzzle flashes.
- Twenty voices for other people's shots, and the quietest give way. One shooter has two at most, so a long burst
  replaces its own oldest shot rather than stacking up. A shot 30 dB under the loudest one just heard isn't played:
  far fights drop out while one is close, and come back as it dies down.
- A little reverb close, none far, and a short room rather than a concert hall: reverb has no direction.
- Shots fade with distance right across the map (they used to stop getting quieter at 160 m) and aren't heard past
  1.3 km.
- Where a shot came from is plain with your eyes shut. Each shot is placed by the head's own cues (HRTF: the near ear
  hears it about 0.7 ms sooner and its highs louder), and played again beside that, panned by the same environment
  (equal power), so the whole of it, lows and all, is louder on its side: on headphones and on speakers. Every other
  sound placed in the world (steps, blasts, impacts, the mechs) is placed the same way.
- A blast is as loud as its distance leaves it: one across the map is a far thud, not one beside you (close by, within
  40 m, it is felt all round as well).
- The mechs have their own sounds: a dash is a jet burst (an ignition crack, a roar of thrust and a deep thump), and the
  cannon a hard crack and bark over a thump, with the barrels and the arm they hang from ringing.

Measured by `--gunfire-test`, before and after:

| | Before | After |
| --- | --- | --- |
| A shot 15 m to the right, in the middle of six fights: how much louder the right ear hears its highs | +2.7 dB | +15 dB |
| A shot 12 m to the right, by itself: how much louder the right ear hears all of it | +2 dB | +7.5 dB |
| A blast 300 m off against one 10 m off | as loud | 35 dB quieter |
| A busy battle: loud moments against quiet ones | 5.3 dB | 24 dB |
| Fights 200 m to 2 km away together, against one burst 25 m away | 5 dB louder | 20 dB quieter |

### Playing together

**MULTIPLAYER → HOST A GAME** on one Mac, pick **Austin** in the lobby; on the other Mac, **MULTIPLAYER** shows the
game under **JOIN** when both are on the same network (or type the host's address). When the host presses START
MATCH, the people in the lobby take the first places in the squads, so two or three people play in squad one
together, with bots filling the rest; voice goes to your own squad. Someone who arrives after the start waits in the
lobby for the next match.

The host runs the match. Each joiner builds the same loot from the host's seed and is then kept in step by the host:
every snapshot (30 a second) carries the ring and the ship, everyone's kit and how they're moving; each change to
the loot goes as an event that's repeated until it's acknowledged. A joiner's own movement is predicted from all of
the host's movement state, so sprints, jumps, slides, wall kicks, mantles and zip lines feel immediate. A joiner's own
mech is predicted the same way: it turns the moment they aim (SYLVARA's scope with it) and walks, runs, dashes, flies
and rolls the moment they steer, and the host's word puts it right with the input since played on again. Its guns,
sword and getting out are the host's. Every packet the host sends fits one Wi-Fi frame. Both Macs need the same
build.

**Inviting friends** works as in Strike. In the host's lobby, SHOW MY INTERNET ADDRESS looks up the address to send
to a friend off your network (forward UDP port 27787 on the router, or use Tailscale or ZeroTier), and INVITE BY
MESSAGE opens a message with a `.slipinvite` invitation attached: a `slipstream://join/address` link (Slipstream's
own; Strike keeps `strike://`) that opens the game and joins. The message also says what to do if their copy is
older, and how to install it if they don't have it. Where to download it goes in that message once there is a
shared download: `defaults write com.spencerlinz.Slipstream downloadLink <url>`, or `GameView.downloadLink`. Until
then it says to ask you for the game. Someone who joins with an older build is offered **UPDATE FROM HOST**, which
fetches only what has changed from the host over the game's own connection, checks it is signed with your key,
swaps it in, restarts and rejoins (Strike's README, "Updating a friend's game from the host's", explains the safety
checks; Slipstream's are the same with its own key). Friends need one copy from this version on, installed by hand,
before updates can reach them.

**First or third person.** A mech is piloted from its cockpit and the anti-mech suit worn through its own eyes. Settings
has MECH VIEW and SUIT VIEW to see either from over the shoulder instead. From there the guns aim down that view, so the
crosshair is where they shoot. SYLVARA's scope, PHASM's sights, the suit's gun sights and the climb into a mech are still
seen from inside. `Slipstream --view-shots <dir>` checks both views of the suit and every mech.

### Pinging, the compass and name tags

A squad talks without voice the way Apex made standard. **Tap the ping key** (Z, or the middle mouse button while
nothing else is bound to it) and it pings what the crosshair is on, out to 600 m: an enemy ("Enemy!", red, for 6 s),
an enemy mech or someone in the suit ("Enemy mech!"), your side's mech ("Our mech"), loot or a gun on the ground
("M249 SAW here"), a buy station, or else the place itself: "Going here" on a floor, "Looking here" on a wall or far
off (15 s). Tap your own marker to take it down. **Tap twice** quickly for "Enemy spotted here". **Hold** for a wheel
of Going here, Enemy here, Looting here, Defending here, Watching here, Need ammo and Need healing: move the mouse
(or right stick) toward one and let go, or let go in the middle to cancel. Each person has one place pinged at a
time (a new one replaces it) and four markers at most; a burst of four pings, then one every 1.25 s.

Pings go to your squad in a royale and your team in the other modes, never to the other side: the host blanks
other sides' pings out of each player's events. Each person's pings are in their colour. Squadmates see a marker in
the world with its distance (held at the screen's edge, pointing round, when it's off it), the same marker on the
compass and on the minimap and the full map (the team modes' map too; one past the minimap's edge is held there,
fainter), a callout at the left ("Reyes: Enemy here") and a short sound, a sharper one for enemies. Bots ping the
enemies they spot when there's a person on their side, head for a person's "Going here" when they aren't fighting
(one says "On my way"), and call out a better gun or plate they pass over that you could use.

The **compass** runs across the top, under the ring box or the score: ticks every 5 degrees, the degrees every 15,
N, NE, E and so on every 45, and the bearing you face under the middle. Along it slide the pings, your squadmates, the next
safe circle while you're outside it, your own mech, and the nearest buy station, with a caret for anything well
above or below you.

**Name tags** float over every squadmate or teammate, never an enemy: their name in their colour with a thin shield
and health bar, a red cross when they're down, over the machine when they're in a mech or the suit. They get smaller
and fainter with distance and still show, faintly and without the bars, through walls.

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

Footsteps are heard on what they land on (road, metal, wood, rubble: `Game/Footing.swift`), and a step up onto
something low or down off it is a footstep too; `--move-test` checks it. Movement has its own sounds, made like the
rest: a scuff for a jump, a thump for a landing (heavier from a long fall or a skydive), grit as a slide starts, a
slap for a wall kick, hands and a scrape for a mantle, the clack of a zip line, a whoomp from a jump pad and a splash.
Other people's are heard where they are. Your own wind in free fall, the cable's whine on a zip line and the scrape
under a slide rise and fall with your speed.

**Edges.** Trees collide as their drawn trunks do (`Game/TreeTrunks.swift` reads each tree model and follows its
stems), and bullets stop at the trunk up to its height. A body stopped by something it only clips, by up to 30 cm (a
corner, a sill, a pipe, a plinth, a trunk), slides round it instead of stopping dead. Bots' sight, blasts and flashes
go by what is drawn once a big map's bullet scene is built, and grenades bounce off what is drawn. `--edge-test`
measures all of it against the drawn geometry.

The team maps' trees (Cloister's olives and cypresses, those on Zarichne, Timberfall and Hill Country, placed as props)
are met the same way: bodies bump into the outline of the drawn trunk, and bullets stop on its bark up to where it
stands on its own, so there is no wall of air round a gnarled olive where its foot's outline used to stand to two
metres. A hedge or a bush is walked and shot through as before.

**Guns that flicker.** Where two parts of a gun's model shared a face exactly (the MP5's end cap and the piece under
it, both their backs to the eye), the picture flickered between them as the view moved. `Tools/separate_coplanar.py`
finds such faces and lifts the smaller part a third of a millimetre clear; it has been run on the MP5, the AK, the M4,
the M249, the P9 and the FAL (`--check` reports without changing anything).

`--move-test` checks all of it on the **Proving Ground**, a test course (`--map proving`) that isn't in the menus:
flat ground, 20° and 30° slopes, walls from 1 to 4 m, a wall-kick corridor, a zip line, a jump tower and a pool.

## The map: Austin

`MapID.austin`, built by `Game/Maps/AustinMap.swift`, `Game/City.swift` and `Game/CityBuilder.swift` from a fixed
seed in about half a second, collision included. It is a compressed, stylized Austin about 4 km a side (6 km of
terrain including scenery beyond the play area), laid out roughly as the real city is:

- **Lady Bird Lake** runs west to east across the middle, real water you can swim, with the Congress Avenue, South
  First, Lamar, MoPac and pedestrian bridges, among others.
- **Downtown** north of the river: a grid of towers 40–200 m tall with stepped, spired and slanted crowns, Sixth
  Street, Republic Square, and **Congress Avenue** running up to the domed **Capitol** on its hill.
- **UT** north of the Capitol, with its clock tower, the South Mall and the stadium bowl; **Hyde Park** beyond.
- **I-35**, elevated and double-decked along the east side of downtown (up its embankments at the north ends);
  **East Austin**, **Rainey Street** and **Riverside**.
- **South Congress**, **Travis Heights** and **Auditorium Shores** south of the river; **Zilker Park**, **Barton
  Springs** pool and the **Barton Creek Greenbelt** canyon to the southwest.
- **Mount Bonnell**, **West Lake Hills** and **Tarrytown** to the west: the high, hilly part, up to about 120 m above
  the river.
- **Mueller** in the northeast: the old airport's apron, a hangar and the control tower.

The land is made first (`Game/Maps/AustinGround.swift`): a valley with the river along the bottom. Congress climbs 27 m
from the lake to a brow at Sixth Street, dips at Eighth, climbs 33 m more to the Capitol, and past the campus goes on up
to Hyde Park, 90 m over the lake; the cross streets fall away on both sides to Shoal Creek and Waller Creek, open draws
through the grid with a culvert under every street. The east side is a ridge over the interstate and, past the railway,
a long hillside up to 110 m; South Congress goes up over three hills to 106 m; Tarrytown and Barton Hills climb to an
escarpment by MoPac; and ranges of hills stand all round past the edge of the map. Every street is then cut and filled into that along its own line, at most 14.5% in the city (24% in the western
hills), level from kerb to kerb, and the blocks go up and down with the streets round them. Rows of lots step up the
hillsides with banks, garden walls or, where it is two storeys and more, bluffs of bare rock between them, and public
steps up those (`Game/Maps/AustinCreeks.swift`). Buildings stand on plinths, with garage doors where the plinth is a
storey tall and steps down along the wall (`Game/BuildingBase.swift`), and parked
cars lean with the street (`Game/PropLean.swift`).

Mid-rises, shops, houses, the Capitol, the UT Main Building and the Mueller hangar can be entered: floors,
switchback stairs, door and window openings, inner walls with doorways, furniture, and loot on every floor and on
roofs. Downtown towers are solid apart from their roofs, which 11 zip lines and 10 jump towers reach (tower to tower,
down from Mount Bonnell and the UT tower, across the lake, along the greenbelt). There are 20 named places for the
map screen and the bots' drop choices, and about 16,600 loot spots, more and better at the hot places; the generator
drops any spot that would be blocked, floating or under a floor. Logos and brand names are left off buildings.

### Mech Royale

**Mech Royale** is a kind of match of its own on the new-game screen (and in the game master's turn), always on big
Austin (`Game/HexRoyale.swift`, `Game/HexGame.swift`), always with the most
players a match holds (120). The playable square is cut into 19 hexes laid like a Catan board, 878 m across:

- **Where it ends** moves from match to match, never the same twice running (`HexPlan`): the final three are two
  neighbouring hexes of the ring round the middle and the outer hex touching both, six choices round the board. It
  never ends in the middle hex itself: a match that just closes in on the centre is too plain. Everything funnels
  toward them in two moves, and the plan is built so there is always a way through: every hex played second touches
  the final three (or is one of them), every hex played first touches a hex played second, and each goes to the one
  beside it with the fewest coming so far. Of the sets that work, the one that leaves the most hexes to start in and
  feeds them most evenly is chosen (every set is tried). The three hexes too far from the end to make it in two moves
  start out already bombed.
- **The drop.** No ship: every squad falls from high over one of the hexes played first or second, two or three
  squads to a hex. Land in one played second (the final three among them) and it has three rings of its own while
  the first stage plays, ending anywhere in it, and everyone else comes to you when the walls drop. You can't start
  in a mech.
- **The walls.** Glowing honeycomb walls stand between the hexes from the start. Nobody crosses them, and shots,
  blasts and sight stop at them (a hit lights the wall with a ring of light and a ping). Only the hexes next to yours
  are heard, apart from the bombers and their bombs, heard right across the city.
- **The rings.** Each hex has three rings of two minutes (`HexRules`), down to about one big building. Where that ends
  is a roll for each hex (`LastSpot`): four times in ten by the side it will be left by, a short move; a little over
  three in ten about the middle; and a quarter of the time right across from it, with the whole hex to cross.
- **The move.** Then the rings go, the walls along each hex's way out come down, and there is the time to get from
  the far edge of the furthest last circle into the next hex (the walk measured round buildings and water, at 5.5 m/s,
  a sprint with the heaviest gun) plus 10 seconds: about 40 seconds when every last circle is by its way out, two and
  a half minutes when one is across its hex. Once through you can't step back. Making it through pays $5,000.
- **The bombers.** When the walls go back up, a delta-wing jet (`Tools/blender/build_bomber.py`) comes over each hex
  left behind and drops one huge bomb on its middle, the hexes a second or so apart. It goes off in a blinding white
  flash (full from the hex next door, fading with distance), a fireball the size of a city block, a mushroom cloud
  half a kilometre high and a shockwave of dust across the hex. The whole hex is brought down under the flash (in the
  shaders: buildings, props and their shadows sink into charred heaps, the ground blackens and smoulders, trees lose
  their leaves), fires burn on in the ruins, and anyone left in it dies and can't be bought back. On the minimap and
  the full map a hex about to be bombed throbs red; as the bomb goes off it flashes white, and from then on it shows
  as it is: the ground burnt black, the buildings rubble where they stood, embers glowing (`MapPicture.makeRuined`,
  drawn in each hex bombed by `HUDHex.swift`).
- **The final three.** Their walls stay down, and one ring closes over all three until nothing is left.
- **The announcer** calls the stages: the welcome, each ring, the walls down and up, the bombers, the final three
  (see "The announcer" below).

Bots follow their own hex's ring, loot and fight only inside their hex, and cross in the move. The map's own people
are there only on the board: none in a hex bombed flat from the start, and none in the corners of the map the hexagon
leaves out (Mueller is one), where the play would only move them onto it. A client works out the same board, plan and
bombing from the match's seed; only the clock is sent (`HexNet`). A whole Mech Royale takes about 20 minutes.

### Zombies

**Zombies** is a kind of match of its own on the new-game screen (never one the game master picks), on **Timberfall at
night** (`Game/Zombies.swift`, `Game/ZombieBrain.swift`, `Game/Maps/TimberfallNight.swift`). One squad of up to 15,
people and bots together (the stepper on the new-game screen; online, everyone joins the one squad and bots fill the
rest), holds out at the lodge against waves of the dead, until the whole squad is down.

- **The night.** A dark blue sky with a low moon, stars and a faint band of the galaxy (`Shaders/Gfx/Sky.msl`), a
  dim cold moonlight, a thick dark haze. The lodge's porch lamps, the camp's fire and the old fire rings burn warm;
  each of the squad carries a torch. The ground's bounce light follows the sky's own brightness, so trees stay dark
  green at night rather than yellow (`skyAmbient` in the shaders).
- **The start.** Everyone in the lodge's yard with only a pistol (the P9, three magazines), no ship and no ring, and a
  30-second breather to loot the cabins and use the buy station before the first wave comes out of the trees. No guns
  lie about on a zombie night: the cabins and the yard have supplies (rounds, heals, shield cells and packs, plates,
  grenades), and every gun comes from the dead (or a fallen squadmate). (The loot each Mac lays out from the seed
  differs from before for this: protocol 67.)
- **The waves.** Each is bigger than the last (a squad of 15: 18, 25, 33, 40, 48 ...; a bigger squad gets more), at most
  48 about at once, and each wave's dead are faster, tougher, harder-hitting and cleverer (`Zombies.speedScale`,
  `healthScale`, `clawScale`, `smarts`). The first shamble straight at whoever is nearest; cleverer ones find their way
  round the cabins on the bots' grid, come at the squad from the sides, and go for whoever is alone, hurt or down.
  Nowhere up high is out of their reach: someone on top of a roof or a rock, the dead go round outside to a stretch
  of wall with no door in it (`zombieClimbFeet`, never in at the door to stand under them), leap at it and go on up
  it like spiders, however high, out round the eave and over it, then walk up the roof to them (`spiderSlice` in
  `Game/Movement.swift`; on a cabin, about 5 m in 5 seconds).
  A wave ends when its last one is down; a 20-second breather follows, everyone standing is paid $400 and topped up
  with ammunition, and the fallen come back at the lodge with a pistol. Each one put down pays its bounty.
- **The kinds.** Rotters (slow and many) from the start; runners (flat out) from the third wave; brutes (big, slow,
  hard to put down, a swipe that knocks you back) from the fourth; lurkers (quick and clever, round the side for
  whoever is alone) from the fifth.
- **What the dead leave** (`Zombies.grade`, `Zombies.drops`, `zombieDown`). Each of the dead has a grade from 0 to 2:
  rotters 0, runners 0.15, lurkers 0.55 and brutes 1, and every wave adds a tenth (so a brute is 1.3 when brutes first
  come in the fourth wave and 2 by the eleventh, and rotters reach 1 only in the eleventh). The higher the grade, the
  more often it leaves something (two times in five at 0, seven in ten at 1, always at 2) and the better it is. Anything
  can come from any of them, in these parts of a hundred, mixed between the columns for a grade in between:

  | Drop | Grade 0 (the first) | Grade 1 (tough) | Grade 2 (elite) |
  |---|---|---|---|
  | Desert Eagle | 20 | 6 | 1 |
  | Shield cell | 18 | 7 | 3 |
  | Patch kit | 18 | 5 | 1 |
  | A box of rounds | 23.5 | 12 | 6 |
  | Med pack | 3 | 3 | 7 |
  | Shield pack | 2 | 3 | 7 |
  | Frag grenades | 3 | 2 | 6 |
  | MP5 | 4 | 6 | 1 |
  | AKM | 2.5 | 19.5 | 8 |
  | M4 | 2.5 | 19.5 | 8 |
  | M62 marksman | 1 | 5 | 6 |
  | FN FAL | 1 | 7 | 10 |
  | M249 | 1 | 4 | 22 |
  | .50 cal | 0.5 | 1 | 14 |

  A gun comes with a box of its rounds (a .50 loaded with its own twelve). The rounds are light ones (the pistols')
  mostly at first, and heavy and marksman rounds as the grade rises. All of it goes in the inventory like anything
  found: heals and frags are walked over into the spaces while there's room, rounds are taken with Use, a gun goes
  in its slot and its box into the spaces to feed it.
- **How they look** (`Game/ZombieLook.swift`). Each of the dead is made the way the character creator makes the
  living: one of 16 made faces and builds, then how far gone it is (from someone you might pass in the street, a
  little pale and upright, to grey-green and veined with clouded eyes, blood down its front, hunched and twitching),
  how torn and bloodied, the clothes it died in (plain, checked or striped shirts; jeans, khakis, cords) or a soldier's
  uniform and helmet, a hand, forearm or whole arm it has lost (the limb cut away in the shaders with a ragged, bloody
  stump: `zombieCut`), a leg it drags, how it holds its head and arms (reaching, hanging, one out, clutching a wound,
  flailing). Each kind has its own run of them: rotters are anyone, a third missing something; runners the freshly
  dead, flailing; brutes big and far gone; lurkers nearly alive. The same on every Mac from the match's seed. Drawn by
  `zombieSurface` in the shaders and posed in `Game/PresenterZombies.swift` (the shamble, the limp, the swipe).
- **The end.** The night is over when nobody in the squad is left standing or down: "THE DEAD TOOK THE NIGHT", with
  how many waves the squad lived through and how many of the dead it put down.
- **The best night** (`Game/ZombieRecord.swift`) is on the main menu, top left: the most waves lived through (as many
  and more of the dead put down breaks a tie), and the people who played it, never the squad's bots. Each Mac keeps its
  own, in its defaults, from a night ended or left part way; a bot playing for the player, or a test, never writes it.
- **How it sounds** (`Game/ZombieNoise.swift`, `Engine/ZombieAudio.swift`). Every sound is made in code. Each kind has
  its own voice, from a throat-like source shaped by changing vowels: rotters moan, runners rasp and shriek as they are
  sent in, brutes bellow, lurkers hiss and click. Each groans every few seconds as it comes, snarls as it swipes, and
  breathes its last as it goes down; their footfalls scuff (a dragged leg scrapes), and their claws land. Under it, the
  night: wind in the pines, crickets, owls far off, the lodge's fire, a low drone while a wave is on, a horn as each
  wave comes and a tone when it is put down. The sounds come from what every Mac already knows (who of the dead is
  up, where, and swinging), timed by hashes rather than the match's random numbers, so a client hears the same night
  as the host with nothing more sent. Only the nearest are voiced: cries within 60 m, the footfalls of the nearest six
  within 26 m. Over it, the announcer calls the night on the squad radio (see "The announcer").

The dead are soldiers too (`npc`), a pool of 48 made at the start and kept down until the host sends one in. Only the
host runs them; a client sees them in the snapshots like anyone else, and the wave in `ZombieNet`.

### Downpour

`MapID.austinDownpour` (**DOWNPOUR** in the mode menu, on big Austin; `Game/Downpour.swift`, `HUDDownpour.swift`,
`BotDownpour.swift`). Two water districts fight for the storm over downtown: MIDLAND from the west (dust amber) and
BRAZOS from the east (water blue), 2 to 12 people a side (6 by default, filled with bots), and up to a dozen hired
guns a side, sent out from the stations their side pays, walking the east-west streets toward the other side's base.

- **Lives.** Each side has one count of lives, 20 for each one on it (never fewer than 40), shown big across the top.
  Each of theirs who goes down costs one; the hired guns cost none. The side out of lives, or the side with fewer
  after 15 minutes, has lost the storm. At five left the announcer says so.
- **Money.** Everyone starts with $5,000 and keeps it from life to life: a pilot down pays $2,000, an enemy hired gun
  $300, a mech wrecked $3,000, going down pays you $1,000 toward what got you (a rocket launcher for the mech that
  keeps killing you), and the storm pays everyone standing $100 every 5 s. A kill, pilot or hired gun, also hands you
  a box of rounds for each gun you carry (up to six boxes), or two rounds for the .50, up to the seven it comes with
  to load; no rockets. (In a territory match a kill gives the .50 its two as well.)
- **Buy stations.** Three in each side's half to start (one at its end, two forward either side of the middle), and
  only a side's own sell to it. Their store (`DownpourShop.swift`,
  `App/BuyCenter.swift`) has four pages: the gunsmith, weapons (every gun, the rocket launcher, rockets, ammo),
  gear (plate, healing, grenades, the anti-mech suit, and a mobile buy station at $2,000, twice the last for each
  one after) and the mech garage. It opens on the gunsmith for the gun in hand, or piloting on the mech's own marks.
  Everything bought is kept: they come back with it.
- **For a station** (`DownpourStations.swift`), sold at the station itself: a **shield**, $6,000, a dome over it that
  never comes down. Nothing harms across it either way, no enemy gets in (pushed back out, on foot or in a mech), and
  it is always clear to come back in at, however close the fight. A safe place. And **hired guns**, $3,000: the station
  sends out four of the side's, one every 2.5 s, back there 9 s after they fall, to walk the nearest street at the
  enemy. None come otherwise; three stations a side at most.
- **Where you come in** (`DownpourPick.swift`). Everyone starts with the sidearm they chose in the lobby, the P9 or
  the HOWDAH (bots by lot). As the match starts, and every time you're down, a map of downtown comes up with your
  side's stations numbered on it and listed beside it, with what each has (a shield, hired guns, an enemy close): click
  one or press its number (on a controller, the d-pad and A). At the start that brings you in; down, you come back
  there 5 s after dying, and the pick holds from life to life. **Nearest the fight** (0) leaves it to the host: your
  side's station nearest the enemy that none of them is within 50 m of. Left alone at the start, you come in there
  after 15 s. Bots start at their end and come back nearest the fight.
- **The garage.** Pick a mech kind and buy its marks while it is not out, then pay its price to call it down. It
  hangs over the tallest tower in a 100,000-point bubble no one sees until they shoot it (5 s), then falls at
  200 mph and lands with a crash and a cloud of smoke, crushing what of the other side is under it
  (`SkyDrop.swift`). "SYLVARA ENTERS THE BATTLEFIELD": everyone sees it across the top and hears it, as in every
  battle royale where a mech is bought.
- **The storm's ground** is a fixed ring over downtown (340 m about the middle); outside it burns, "OUT OF THE STORM".
- **Quick legs.** On foot everyone moves a quarter faster, jumps higher, slides further, and has one jump in the air.
  A leap onto a manned enemy mech's back (higher than its feet) reaches its hatch, to fight the pilot for it
  (`Commandeer.swift`).
- **The river.** When the storm is won, the losing side has 50 s to make Lady Bird Lake: nobody comes back, anyone
  who reaches the water gets away, and the winners hunt them. Then the result.

Host-authoritative online: the lives, clock, timers, garages, stations bought and who got away go in `DownpourNet`
with every snapshot, and each one's station picked and whether they are in yet; a client's buys, picks and sidearm
go to the host as buys (protocol 95).

### The announcer

One voice calls every kind of match (`Game/Announcer.swift`, `Assets/audio/announcer/`): a gritty, smoky woman's voice
over a squad radio. It was designed from a written description with Qwen3-TTS VoiceDesign and performed with Fish
Audio Drama 3, both run on this Mac; every line was checked with whisper, then given the radio's narrow band, crunch
and squelch. Built with Fish Audio (see `CREDITS.md`).

`Tools/announcer/make.sh <set> [line ids]` makes her lines again, the same to the byte as the game has them:
`voice.json` holds her written brief, the seeds and every line with its cue (`mech_royale`, `matches`, `zombies`, `downpour`, `sky`);
`design.py` makes her designed take, `perform.py` performs the lines from it, `heard.py` has whisper check every word,
and `radio.py` gives them the radio. `<id>@<k>` makes take k of a line beside the first. `compare.py` measures new
lines against hers (level, spectrum, pitch, pace) and writes a preview to listen to. It needs the models and their
venv in `~/Library/Application Support/LOTRGameMaker/tts` and whisper.cpp in `~/whisper.cpp`. A new line goes at the
end of a set (the others keep their seeds); zombie mode's nine, Downpour's eight and the sky drops' seven were made
this way, after the first 38.

- **Charge:** the welcome, each round going live, the charge planted (hold the site, or find it and defuse it),
  defused, rounds won and lost, match point for either side, the player the last of their side, the match won or lost.
- **Territory:** the welcome, going live, ground taken or lost (and taken by the enemy), either side's points running
  low, the match won or lost.
- **Battle royale:** the welcome aboard the ship, each ring closing and the final ring, ten, five and two squads (or
  players) left, the player's squad out, bought back (them or a squadmate), the win.
- **Mech Royale:** its own moments as they happen (`HexGame.hexAnnounce`), and the battle royale's counts, the out,
  the buy-backs and the win.
- **Zombie mode:** the night falling ("Hold the lodge. Grab what you can. They come at full dark."), each wave coming,
  runners, brutes or lurkers among them the first wave they come, a brute leading them in every fifth wave after,
  each wave put down (`Game.zombieTell`); the player the last of the squad standing in a wave, the fallen back at the
  lodge (them or a squadmate), and the night lost. None of the battle royale's or Mech Royale's.
- **Downpour:** the welcome ("Two districts. One storm. Every kill counts."), the player with the money for their
  garage's mech and none out, the player's side taking or losing the lead in lives (not more than every 20 s), five
  lives left ("Five lives left. Make them count."), the river for either side (run for it, or stop them), the player
  away down it, and the match won or lost.
- **A mech out of the sky,** in Downpour and every battle royale: "Sylvara enters the battlefield." (or Anvil,
  Gabriel, PHASM, the Seeker, Raijin, or "A mech") as it is called down.

Mech Royale's moments and zombie mode's night and waves are called as they happen; the rest come from
`AnnouncerWatch`, which compares the match with the frame before once a frame, so a host, a client and someone
playing alone hear the same. Lines wait their turn, and
one that would come more than six seconds late is dropped.

### Austin Compact

`MapID.austinCompact` (`--map austin-compact`; **Austin** in the battle royale's maps, big Austin being Mech Royale's), built by the same generator from
`Game/Maps/AustinCompactMap.swift`: the same city in about 2 km a side (x −1000…1000, z −1270…800), a quarter of the
ground, for a closer, quicker royale. Downtown and Sixth Street, the Capitol and Congress Avenue, UT and its stadium,
I-35's decks, Rainey Street, the lake's middle reach and its bridges, Auditorium Shores and the north end of South
Congress keep Austin's own coordinates and buildings. The rest is brought in and the empty ground between left out:
Zilker and Barton Springs sit between Lamar and South First; Barton Creek runs beside Lamar and turns west under the
MoPac bridge into a short greenbelt canyon; the river bends north past Mount Bonnell on the west edge, with Tarrytown
between it and Lamar; Mueller's airfield (with a shorter runway) is north-east over I-35 from the stadium; East
Austin is a strip of warehouses, the railway and bungalows east of I-35; Hyde Park, Riverside, Travis Heights and West
Lake Hills are a few streets each. 959 buildings, about 7,000 loot spots, the same 20 named places, 11 zip lines and
11 jump towers. `AustinPlan` holds what differs; the decorating sections whose places moved add the plan's shift for
them to their coordinates, so on Austin they do exactly what they did. `--map-hash [--map id]` prints a hash of a
map's city, loot and layout to check a change leaves it as it was.

### Decoration and wall art

Every one of the 5,604 buildings is furnished, and the streets, parks, lots and roofs are dressed, in two layers
(`Game/Decor/`, documented in `Docs/decor/`):

- **Kits** (`Decor/Kits/Kit*.swift`): about 480 pieces built from the city's boxes, beams and props — offices, homes,
  kitchens, shops, bars and venues, industrial, civic, street furniture, parks, rooftops, cover, vehicles, yards,
  waterfront, and wall art. `--decor-gallery <kit|all> <dir>` lays a kit out on a platform and photographs it.
- **Sections** (`Decor/Sections/S01Downtown.swift` … `S14Greenbelt.swift`): the map in fourteen parts, each
  decorating its own buildings and ground with the kits. Downtown has a grocer, the library, City Hall's council
  chamber and parking garages; Sixth Street has a different bar, venue, club or pool hall in every shop, a festival
  stage and food trucks; Zilker has Barton Springs' pool deck and bathhouse, the festival lawn and ball fields;
  and so on. Each section stays under 110,000 boxes and 8,000 props.
- **Scanned props** (`Decor/DecorModels.swift`, `Engine/PropField.swift`): where a kit has a real model for a piece,
  it stands that in the space the box piece reserved instead: Poly Haven scans of sofas, armchairs, coffee and side
  tables, nightstands, bookcases, chests of drawers, a day bed, dining tables and chairs, bar stools, bistro sets,
  steel desks, steel shelving, a cooker, microwaves, a picnic table, street benches, fire hydrants, utility poles,
  chain-link fencing, precast barriers, ducts, a drill press, a welding cart, a tool chest, planters, an A-frame
  board and life rings. From CC BY Sketchfab packs: every street vehicle (sedans, coupes, wagons, hatchbacks,
  SUVs, a pickup, a minivan, a sports car, taxi, police car, ambulance, city and school buses, post and service vans,
  fire, garbage and tow trucks, the private cars in the kit's paint colours), shipping containers in their colours,
  dumpsters, HESCO cells, a forklift, rooftop condensers, packaged units and cooling towers, a pool table, grills,
  swings and a seesaw, traffic cones, crowd barriers and stop signs. `Tools/blender/build_props.py` builds them:
  real size (packs in centimetres or odd units are measured against what they show), packs taken apart into their
  pieces (a vehicle is its body and the wheels beside it, turned nose first by where its red tail lamps are), three
  levels of detail in one glTF, block-compressed pictures. A piece with no model keeps its boxes, so a pack plugs in
  by being built. `SLIPSTREAM_BOX_PROPS=1` builds the city with the boxes only;
  `SLIPSTREAM_PLAIN_PROPS=1` leaves out the dressed pieces and the car paint (to compare or time them). Sources and
  licences: `Docs/credits/props.md`.
- **Dressed pieces** (`Decor/DecorDress.swift`): crates, the open container, wrecks, bins, post and news boxes,
  cabinets, meters, bollards, mailboxes, sheds, board fences, tyres, planters, food carts and food trucks are still
  built of their boxes (`Placer.dressed { ... }`), which are what is bumped into, shot, broken, hashed and drawn from
  afar; where a chunk is drawn in full, `PropField` draws a model in their place. The models are made by
  `Tools/build_street_props.py`, their materials by `Tools/build_street_textures.py`; wrecks are the city's own cars,
  burnt. Cars' paint, glass, cabins, lamps, dust and rain, and the wear on everything else, are in
  `Shaders/Gfx/Props.msl`.
- **Wall art** (`Decor/CityArt.swift`, `Decor/DecorArt.swift`): 58 original pictures drawn by Grok Imagine
  (`art/austin-wall-art/`, imported by `Tools/import_wall_art.py`): murals on warehouse walls, gig posters between
  shop windows, picture signs over shop doors and billboards on roofs facing the roads — about 580 placed.

Decorating adds about 1.26 million boxes to the city and 0.5 s to building it. It is checked so it never gets in the
way: from every door, people must still reach the stairs, every doorway of the dividing wall and every loot spot
(`--decor-check`: 0 blocked on all 8,400 floors), and over four 10-minute bot matches bots get stuck no more often
than on the bare city (1,033 times against 1,067). `SLIPSTREAM_NODECOR=1` builds the city without it.

The dropship is a model built in Blender by script (`Tools/blender/build_dropship.py`): a high-wing transport with four
turboprops whose propellers turn, and its rear cargo ramp lowered for the jump.

## Rendering at city scale

The big map does not go through Strike's one-mesh map path. `Engine/WorldStream.swift` and `Engine/CityMesh.swift`
stream it:

- **Props.** Every model prop (`CityModel.props`, about 54,000 on Austin) is drawn instanced by `PropField`, culled
  by 32 m cells and one by one against the view, at one of three levels of detail chosen by distance over size, out
  to a range set by its size (indoors shorter). Levels cross-fade and props fade out at the end of their range with an
  ordered dither, so nothing pops. Props within 45 m (16 m indoors) cast shadows into the close cascade.
- **Chunks.** The city is cut into 128 m chunks, each meshed at three levels of detail: **full** (interiors,
  windows, furniture) under 210 m, an exterior **shell** with painted-on windows under 1.1 km, and **far** boxes merged
  into one draw per 512 m region beyond that. The far level stays resident (about 45 MB); the rest is built by up to
  four background workers and evicted least-recently-used under a budget of an eighth of the GPU's memory, between
  768 MB and 2 GB (the decorated city needs about 1 GB round the player at street level).
- **Never waiting.** Each frame picks the level it wants for every chunk; anything not built yet is drawn at the
  coarser level that is. The render thread never waits on streaming (`--frame-bench` counts waits: always 0).
- **Terrain** is an instanced quadtree: fine near the eye, coarse far away, one draw call.
- **Trees and props** are instanced; props are drawn under 150 m. Trees, shrubs, grass and limestone are
  `Engine/Vegetation.swift` (see **Vegetation** below).
- **Culling.** Frustum culling of chunks and regions against the view planes.
- **Shadows** follow the camera: a 34 m cascade round the eye and a wide one that grows with height above the
  ground (380–1700 m). Only chunks inside the light's rectangle are drawn into them.
- **Lighting** is cheap per-vertex sky occlusion instead of Strike's raycast bake, which would take minutes for a city.
- **Bots** cross the city on a 2 m navigation grid built from the collision world in under 0.1 s and searched with
  A*, one search per simulation step. For the last stretch of each trip, indoors and up stairs, they build a finer
  map (half-metre squares, about 48 m across, one layer per floor, stair tread, sill and roof) in about 0.1 ms.

### Sky and air

Every map's sky is worked out on the GPU when its light is set (`Engine/SkyDome.swift`, `Shaders/Gfx/SkyBake.msl`), from a
recipe in `Assets/skies.json` named after the environment's `skyFile` (edit it and relaunch; no build needed).

- **The air** scatters the sun's light as real air does; the clouds are marched through in 3D, lit by the sun, the sky and
  the ground. Both are kept as pictures, so a frame only looks them up (`Shaders/Gfx/Sky.msl`). The clouds drift with the
  wind and shift as you move, and a new picture of them is made a tile at a time and faded in every minute or so. The same
  sky, as a dome, is what lights and reflects in everything (`skyAmbient`).
- **Haze** (`Shaders/Gfx/Haze.msl`) takes the sky's own colour in the direction looked. Its first 300 m count exactly as
  they always have and are as bright as the map's own fog (`fogColor`), on every graphics step, so nobody is easier or
  harder to see; past that it thins with distance.
- **The far country** past the map's edge is fields, woods, towns and ranges of hills, drawn from the same function on the
  last of the terrain (`FarGround.msl`) and in the sky's pass beyond it.
- At the top two steps clouds also cast drifting shadows (`cloudShade`) and light shafts fan out round the sun, over
  what is past 300 m only (`SunShafts.msl`). `WATER_SKY_REPORT=1` prints each sky's brightness and how long it took.

### Vegetation

Austin's 33,100 trees are its own species, in the City of Austin tree inventory's mix where people planted them (live
oak, cedar elm, pecan, crepe myrtle, Ashe juniper, and now and then a Mexican fan palm), Ashe juniper with live oak on
the wild western hills, and bald cypress with pecan along the river and the creek (`Game/Maps/AustinFlora.swift`,
`Game/Flora.swift`). Species are picked from where each tree stands, drawing nothing from the builder's random
sequence, so the rest of the city is built exactly as before.

- **Trees** are generated by `Tools/build_austin_trees.py` (space colonisation in a crown shaped for each species,
  pipe-model limbs in scanned ambientCG bark, alpha-cut cards of sprays modelled leaf by leaf and needle by needle and
  rendered by `Tools/render_tree_sprays.py`), one to three variants of each, each with a lighter far mesh. Past about
  140 m (further for big trees, less when zoomed in) a tree is an impostor: 64 views of it over the upper half of a
  sphere, drawn from its mesh at launch (`TreeImpostors`). Levels cross-fade by dithering, so nothing pops. Leaves far
  off are there or not by chance, as often as leaves cover a pixel, so a crown keeps its gaps. How leaves are lit is in
  `Shaders/Gfx/Trees.msl`, for every level: sun through them from behind, wax, a green of its own for each tree. Trees
  cast shadows at every level (impostors from the sun's view), those by the eye from their full meshes on the upper
  graphics steps.
- **In pavements and pots** the decorators' trees (`KitStreet.streetTree`, `KitRooftop.potTree`) are real ones too: their
  boxes still collide, but are marked (`CityBox.tree`) and left undrawn, and a tree of that height is drawn there.
- **On the team maps** the spruces, pines, birches, oaks, olives and Italian cypresses placed as props (`fr_*`, `cl_*`)
  are drawn the same way by `Engine/Grove.swift`, from `trees.json`'s "props".
- **What a trunk is to bump into and shoot is kept apart from how it looks**: `Assets/vegetation/collision/` holds the
  trunks as they were before the trees were made anew (`Tools/freeze_trunks.py`), and the team maps' simple models are
  still in `Assets/models/` for theirs. New trunks are wrapped round the same lines.
- **Shrubs, weeds and flowers**: Poly Haven's shrubs, weeds and dandelions (`Tools/build_veg_scans.py`, decimated
  by Blender, two levels each) and the yards' own yaupon, Texas sage, rosemary, lantana, century plants and sotol
  (`Tools/build_yard_shrubs.py`), scattered from the cover map: along house foundations, at park edges and roadsides,
  under trees and on the forest floor (about 140,000, visual only).
- **Grass**: drawn blade by blade round the camera (`Engine/Grass.swift`, `Shaders/Gfx/Grass.msl`), each blade placed
  by the GPU from its 4 m tile and its number: lawns, mown fields, meadows gone to seed and dry bunch grass, on grass
  only and never where anything is built (a mask made from the city's boxes at launch). Fewer and wider blades are
  drawn further off and on the slider's lower steps, so it hides as much on every step; it sinks into the ground by
  50 m, and the ground is painted from the same colour (`Shaders/Gfx/GrassGround.msl`), so there is no edge. Clipped
  hedges and round bushes built of boxes and domes grow leaves the same way (`Leaves.msl`, `LeafSkin.msl`).
- **Small things** (`Engine/Plants.swift`): bluebonnets, paintbrush, Indian blanket and daisies in drifts, reeds and
  sedge on the banks, weeds at the foot of walls and in the paving, fallen leaves, acorns, twigs and pebbles, worked out
  a tile at a time as the camera comes near.
- **Limestone**: Poly Haven's layered rock face, made pale, closed into whole rocks (no cut face or open back) laid on
  their flattest side, and textured by position with a tiling limestone, as ledges down Mount Bonnell's flanks, the
  greenbelt's and Hill Country's slopes, and as the boulders, drawn out to 1 km.
- **In the ground**: every trunk is set a little under the lowest ground round its foot (a bald cypress's roots reach
  3 m), and every rock is let down until the ground meets its whole base, a ledge leaned down the slope it faces
  (`RockSeat` in `Game/Flora.swift`); a rock that would have to go most of the way under isn't placed. Far off the
  ground is drawn coarser (4 m squares from about 150 m, 8 m from 300 m, 16 m from 600 m): trees, impostors, shrubs,
  rocks and props standing on the ground are moved onto the ground as drawn there, in their vertex shaders, shadows
  too (`Engine/GroundLOD.swift`). `--ground-check` measures all three.

Without `Assets/vegetation/` the old simple trees are drawn. Sources and licences: `Docs/credits/vegetation.md`.
`--veg-shots <dir>` photographs it close up.

### Frame times

Since the graphics pass a frame costs more, most of all at the top step (Apple M3 Ultra, 2560×1440, offscreen, from one
frame to the next, `--quality-bench`):

| Graphics step | Street, before | Street, now | Over the city, before | Over the city, now |
| --- | --- | --- | --- | --- |
| 4 (top) | 7.8 ms | 15.2 ms | 6.4 ms | 13.1 ms |
| 3 | 7.3 ms | 14.3 ms | 6.2 ms | 12.4 ms |
| 2 | 6.5 ms | 7.6 ms | 5.7 ms | 7.1 ms |
| 1 | 5.5 ms | 6.7 ms | 5.0 ms | 6.3 ms |
| 0 | 5.2 ms | 6.4 ms | 4.8 ms | 5.9 ms |

A Mac starts at a step to suit its chip (`GraphicsQuality.defaultStep`), until its player picks one. Nothing in the scene
may read the shadow map at a corner (a vertex shader): it makes the whole scene, and the next frame, wait for the shadows.
Grass that did cost 2 ms on every step.

The tables below are from before the pass.


Apple M3 Ultra, Release build, offscreen. `--frame-bench` flies a scripted path with no soldiers. p50 / p95 / p99 /
max, in milliseconds:

| 1920×1080, decorated city | CPU | GPU |
| --- | --- | --- |
| Dropship line at 420 m | 0.17 / 0.26 / 0.31 / 1.03 | 1.80 / 3.44 / 3.87 / 4.43 |
| Skydive into downtown | 0.18 / 0.26 / 0.31 / 0.35 | 2.07 / 3.75 / 4.22 / 4.36 |
| Street level | 0.17 / 0.20 / 0.26 / 0.32 | 1.73 / 2.33 / 2.44 / 2.55 |
| Rooftop view | 0.16 / 0.17 / 0.19 / 0.26 | 2.37 / 3.91 / 4.28 / 4.49 |

At 2560×1440 the GPU p99 is 3.0–5.0 ms. Up to 10 million triangles and 365 draw calls a frame; resident chunk
meshes peak around 2.1 GB on this machine (the bare city: 240 MB).

`--match-bench` renders a whole match on Austin, every frame, with all 100 soldiers, the HUD and the bot simulation:
the camera is the player's (on autopilot) and then whoever it spectates. Per frame, in milliseconds, at 1920×1080.
The CPU column is simulation, building the frame and encoding it.

| Stage | Frames | CPU p50 / p95 / p99 | GPU p50 / p95 / p99 | Whole frame p50 / p99 |
| --- | --- | --- | --- | --- |
| Dropship | 2797 | 1.14 / 1.84 / 3.04 | 1.78 / 2.48 / 3.11 | 3.40 / 5.73 |
| Skydive | 1962 | 1.93 / 3.62 / 4.43 | 1.32 / 1.96 / 2.13 | 3.77 / 6.83 |
| On the ground | 31874 | 1.36 / 3.07 / 4.27 | 2.01 / 2.43 / 3.05 | 3.83 / 7.44 |
| Spectating | 15113 | 0.79 / 1.50 / 2.19 | 2.03 / 2.68 / 3.26 | 3.33 / 5.55 |

All 51,746 frames of a 14-minute, 100-player match on the decorated city: p50 3.6 ms, p99 7.0 ms, p99.9 9.1 ms.
Five frames went over 16.7 ms, the worst (63 ms) in the dropship stage while the map stream warms up. With 36
players the same match ran at p50 2.9 ms, p99 5.4 ms. The process uses about 3 GB. Bot path searches cost at most about 6 ms in
one simulation step, and only a few dozen steps a match go over 4 ms.

## Headless checks

None of these opens a window.

| Command | What it does |
| --- | --- |
| `Slipstream --comms-test` | Squad comms: a ping reaches the squad and not the enemy, makes its callout and expires; pinging your own marker takes it down; a tap on an enemy marks them; the rate limit; a bot pings an enemy it sees and heads for a person's "Going here"; the compass's bearings and where markers sit on it; name tags for friendlies only; the ping key's tap, double tap and wheel. Then online, between copies in one process on loopback (port 0), in a team match and a royale: pings reach the pinger's side and never the other, are taken down again, and expire on the clients too |
| `Slipstream --diagnostics-test` | The match recorder, writing to a folder in the temporary directory: a match opened with what it is, a sample a second, a kill and the player being hurt as they happen, walking into a wall as blocked with what is ahead, and the end with every soldier |
| `Slipstream --pixel-report <dir>` | What is drawn against what is hit, pixel by pixel: from standing spots all over each map (`--map <id>` for one), the view rendered and its depth read back, and a ray through every second pixel the way a bullet goes and the way a body meets things. Bullet walls (a bullet stopped short of anything drawn), shots through drawn things, body walls (collision standing out from what is drawn, within 6 m at body height) and walk-throughs, each a share of the pixels and marked on the worst views; the worst spots listed |
| `Slipstream --comms-shots <dir>` | Stills of the same with the HUD: the compass in a team match and on Austin, a location ping, an enemy ping, loot, mech and station pings, the ping wheel, pings off the screen, name tags at a few distances, behind a wall and on a downed squadmate, the callouts, and pings on the minimap and the full map |
| `Slipstream --melee-test` | The knife: reach, the sweep, walls, damage in each mode, from behind, finishing the downed, the lunge, mechs and the suit, timing with reloads and grenades, bots knifing up close and rushing with only the knife; the knife first (a team match and a royale start everyone with only it, the trigger cuts, the $200 P9, bots buying it, the fallen leaving it); the `!god` and `!all` cheats; and a host and client over loopback (port 0) |
| `Slipstream --melee-shots <dir>` | The knife close up, and first- and third-person strips of a slash, with the hand from four sides; and with only the knife (`bare_*`), drawn from the hip (`bare_fp_draw_strip`, `bare_tp_draw_strip`), held ready and on guard, still, walking and slashing, with the HUD's knife panel and dot |
| `Slipstream --edge-test` | Walks soldiers along walls, past corners and into tree trunks on Austin, fires shots at and just beside the edges, and compares where they stop with what is drawn |
| `Slipstream --edge-shots <dir>` | The same places and runs, with the collision drawn over the picture |
| `Slipstream --reload-shots <dir>` | Every gun's magazine change in first person (`Game/PresenterReload.swift`), as a strip of frames each, and each gun by itself with the magazine it changes pulled out below it |
| `Slipstream --katana-shots <dir>` | Someone in the anti-mech suit with the katana on Saltline, from the side and in front: drawing it, on guard, and through each cut of both combos |
| `Slipstream --barrel-shots <dir>` | A plain barrel on Saltline close up, shot with real rounds: standing, dented with its holes, tipping over from a FAL round high on it, on its side, rolled by a round across it; and a red barrel with two rounds in it |
| `Slipstream --digital-shots <dir> [--seed n] [--pistol \| --scope]` | The digital sight beside the holographic, in zombie mode on Timberfall at night and again by day: the dead at 12 to 120 m and a squadmate, down each sight into the middle of them and at the far ones; one of the dead hidden behind cover (nothing should light up); the digital sight at the hip and close on the gun; a squadmate carrying and aiming it in third person. Prints each picture's count of foe-orange and friend-teal pixels. With `--pistol`, the same down a P9 with the handgun's smaller digital sight beside its small red dot, then by day the hands round the grip of the P9 and the heavy pistol from either side, hip and aimed, with each wrist's bend and where the support hand is. With `--scope`, the digital scope down the FAL beside its sniper scope and down the M62 beside its own scope, night and day, group and far; one of the dead hidden behind it; each gun from the hip; a squadmate carrying each in third person |
| `Slipstream --smoke-test` | Smoke grenades: the cloud grows to five or six metres across and stays on its side of a wall; nobody sees through it either way (bots, aim assist, pings) though bullets go through, and someone in front of it is seen; a bot across it neither sees nor shoots; it thins by 18 s and is gone by 20; through it a holographic shows nothing and a digital sight lights them up; the keys, the buy menu, the royale's loot, station and the fallen; bots throwing one to cover a retreat or a revive, and buying and throwing them in 5v5 matches; online, the throw and the same cloud on both sides |
| `Slipstream --smoke-shots <dir>` | A smoke grenade's cloud on Timberfall at night (zombie mode, among the lodge's lamps) and by day: down the iron sights, the holographic and the digital sight with people in it and behind it (and the digital sight with nobody there); from the side as it grows, holds and thins; from its edge and from inside; the canister in it; one against a wall; one in hand. Prints each picture's foe-orange and friend-teal pixels and its time on the GPU |
| `Slipstream --fal-shots <dir>` | The FAL from the hip, aimed, scoped, firing and reloading in first person, carried and aimed in third person, on the ground, and its scope at a buy station |
| `Slipstream --collapse-test` | Buildings coming down on Austin (`Game/GameCollapse.swift`): a stage crossing the network as event 42 and what is down going to someone joining part way, a datagram each; a ground-floor pier whose neighbours bridge the wall over it coming down alone; a stretch of piers bringing down what rested on them and nothing else, groaning for 0.7 s first, then gone from the collision and from what bullets meet; every ground-floor wall of a building bringing down all above it, crushing whoever is under it, carrying whoever is on it down onto the rubble and leaving whoever is beside it alone; the heap drawn, solid, met by bullets, stood on, with no step a soldier can't take, open on the bots' map and the same when made again; a bot sent across it getting there; another Mac told each stage, and someone joining part way, ending up with the same world, and a new match putting it all back; the hit (80, the shield first) and the 5 s before another; the towers in sections: one at the foot carried across by those either side, a corner bringing down the corner over it, two fifths of the foot bringing down all of it into a heap that spreads wide, burying whoever and whatever mech is beside it (80 each, on top of the rubble after), and mech rockets at its foot bringing it down (counted); jumping up onto the rubble; an ANVIL's punch and a mech's sword, piloted up against a wall, bringing a stretch of it down; SYLVARA's shot burning through three walls and no more; the overpass: every span held up at both ends, a mech's rockets bringing down one column of a row (counted) with the deck still up, then the other and the two spans of the lower deck either side coming down and nothing else, whoever was under, on and above them, its rubble on the ground and nothing left up there, the cars parked on it crushed on its rubble, the bots' map open where the columns stood, a bot and a mech getting across the rubble under it, the upper deck landing on the lower one and both coming down, and a span itself taking twenty or so mech rockets |
| `Slipstream --pieces-test` | Things out in the open breaking on Austin (`Game/GamePieces.swift`): how many pieces and props on their own there are and why things were left whole, every building still numbered within the network's 16 bits, none of them in a building; every container on the ground a 40 ft high cube standing open with loot in it, the 29 boxcars 50 ft cars with loot in each; a rocket breaking a stack of crates and what was on it going with it, its collision gone and its bits lying about; a container taking two or three, a jersey barrier one or two, a boxcar three or four (the cars either side standing, its loot on the ground after) and a soldier walking up the steps into one; whoever stood on a container dropping unhurt; a mech walking through a ring of cover smashing what it walks into, and going through a boxcar as if it weren't there (nothing of it holding the mech up or stopping it); another Mac told of each break, and someone joining part way, ending up with the same world, and a new match putting it all back |
| `Slipstream --float-test` | Nothing of a building left in the air on Austin and Hill Country (`App/FloatTest.swift`): every box, beam, prop, facade piece, trim block, pane, streak of weathering, zipline and landmark shape taken as the game leaves it with every building down to its foundation, with a third of each building's parts broken and all they held up, and with the ground floor's walls of every building three storeys or more broken; whatever then touches nothing standing on the ground, through what it touches (a loose thing only through what it stood on), that didn't with the city whole, is listed by what it is, with what it touches and how the game gave it what it goes with |
| `Slipstream --door-test` | The city's doors (`App/DoorTest.swift`): shut they hide what is behind them, they open before and away from whoever walks at them from either side, and a walk or a run through one is the same to the millimetre as with no doors there; a rifle's round goes through timber weaker and nothing through steel; hits, a frag and a mech break them; host, guest and someone joining part way have the same ones open, shut and broken; and what a step and a ray cost |
| `Slipstream --collapse-shots <dir>` | A building brought down on Austin, filmed with the game's own sound (`<dir>/collapse.mp4`, written with AVFoundation): rockets into its ground floor, the groan, all of it above coming down in a roar of dust, the heap; stills from it, the heap close up and from afar, and a stretch of wall on another building brought down alone; then the tallest tower in view (`<dir>/tower.mp4`): its windows close up, rockets into its foot, all of it coming down, and its heap from the street, from above and from afar |
| `Slipstream --pieces-shots <dir>` | Things out in the open breaking on Austin, filmed with their sound (`<dir>/pieces.mp4`): a ring of cover in the open, a rocket into a stack of crates, two into a container, then an ANVIL walking through what is left, with a still every fifth of a second as each goes (`NN_strip_*.png`); the ring after and close up; a container standing open with its loot; the boxcars on the East Austin siding from beside them, in at a door and inside, and one after rockets |
| `Slipstream --overpass-shots <dir>` | A stretch of I-35's overpass on Austin brought down, filmed with its sound (`<dir>/overpass.mp4`): rockets into the two columns under its upper deck at a row, the deck coming down onto the lower one and both to the ground in big slabs, the cars parked on them crushed on the rubble; a still every fifth of a second as it goes (`NN_overpass_strip_*.png`), and the rubble from beside it, from under the deck still standing, close up, from above and from afar |
| `Slipstream --anvil-shots <dir>` | The ANVIL dropping, beside the first mech, from all sides, walking and running (with frame strips), its plasma, rockets and punch, and a wall melted through |
| `Slipstream --sylvara-shots <dir>` | SYLVARA at a station, beside the first mech, from all sides and close, the pilot's view and scope (and both under fire), walking (a frame strip), lifting off and flying, its laser on someone from the side, the cockpit and their own eyes, and the shot landing |
| `Slipstream --mech-gait <dir>` | Each mech's moves measured as the game poses them (`<dir>/gait.txt`): walking, running and at half speed, starting and stopping, a quarter turn where it stands, strafing and swapping sides, a dash, an 8 m ledge, the drop from the sky, its sword or punch, its guns and being hit. For each: how far a planted foot slides, time at full reach, the knees' range, how low the hips go and where in the stride, steps a second, the hull's twist and sway, where each foot lands in the stride (`Mech.footfallPhase`) and the pilot's camera; with side and behind frame strips from cameras fixed to the ground, the footfalls pinned. Starting and stopping also give how fast a planted foot slides, when the first foot lifts, the steps after letting go and how square it stands at the end. On uneven ground built on the Proving Ground: up and down a 20° slope, across it, up and down a flight of steps and over a kerb, each giving how far a sole that is down goes into the ground under it or stands off it, how clear the swinging foot keeps of it, the knees, the hips over the ground and how far a planted foot slides. Limping at 25% and 10% of its armour: each foot's time down and alone, how low the hips go and how far the hull rolls with each. SYLVARA's barrel roll (how far its feet sweep, and how clear its legs keep of its arms, rifle and wings) and its rifle's kick (how far the hull's chest and the muzzle go, how far the rifle pitches up, how soon the kick is gone, and how far it braces over the charge). Then its states (`App/MechGaitStates.swift`, `<dir>/states.txt`; alone with `MECH_GAIT_ONLY=states`): each mech wrecked out of a walk (struck from ahead-left, behind, the right), kneeling empty, boarded and rising, left and kneeling again, dropped from the sky and kneeling, and breaking free of a pit walled 7 m high: hip and cockpit heights over time, the hull's lean and roll and which way it tips against the blow, foot slide, knees, the knees', hull's and arms' clearance over the ground, the cockpit's from the legs, and for the hop its peak, time in the air and frames inside a wall; with side and front strips (`<kind>_wreck_*`, `<kind>_kneel_*`, `<kind>_dropkneel_side`, `<kind>_pit_*`, the hop's path pinned) |
| `Slipstream --sound-report <dir>` | Every sound in the game as WAVs (`App/SoundReport.swift`): each take as the game holds it (`sounds/`), each sound event through the mix (`heard/`), and a few seconds of play (`scenes/`). Then `python3.11 -I Tools/sound_critic/critic.py <dir> [--before <dir>] [--sheets]` scores them, worst first, in `<dir>/report.md` |
| `Slipstream --mech-sound-report <dir>` | Every sound the mechs make rendered offline to WAVs (`App/MechSoundReport.swift`), with their levels in `levels.csv`: each alone as the pilot's own and another's at 15, 60 and 200 m, beside references (your rifle, a frag, a big blast), and scenes from the game on Big Austin, among them a mech wrecked (another's 60 m off, and your own), and another's rising as it is climbed into and kneeling as it is left |
| `Slipstream --sylvara-video <dir>` | A film of SYLVARA (`<dir>/sylvara.mp4`, 1280x720 at 30 frames a second, written with AVFoundation): standing, walking, running, lifting off, flying, a barrel roll each way, hovering, landing, then through its scope onto someone down the street (the reticle red on them, the laser, the shot) and a shot from the side |
| `Slipstream --hex-test` | Mech Royale: the board and its sides; the plan (two outer hexes to each inner one, the final three touching, each hex's rings closing toward its way out on dry ground, the same plan worked out by a client); the walls stopping shots, sight and the bots' paths, and a shot lighting one up; a whole 120-player match between bots in which nobody crosses a standing wall, nearly everyone gets through each move and is paid, the hexes left are bombed flat with nobody alive in them and nobody bombed out can be bought back, every bot getting its turn to search for a way within 2 s in each move; a lone bot crossing from 150 m out; and a lone bot from inside each hex's last circle getting through every way of both moves within the window the game gives |
| `Slipstream --net-hex` | Mech Royale online: a host and a joiner in one process over UDP on loopback (port 0), with 30 ms of delay and 5% loss each way, the joiner played by a bot brain, at three times the pace through the first move and the bombing: the same board and plan from the seed, the clock and the walls agreeing, the joiner never predicting itself through a standing wall, paid for getting through, and the same bombers and bombs; and nothing the host sends too big for one Wi-Fi frame |
| `Slipstream --net-mech` | A joiner piloting SYLVARA online, in real time, over UDP on loopback (port 0) with 40 ms of delay and 5% loss each way: their own movement crossing whole (the sprint's wind-up and every other field), sprinting on foot with sprint always on; their mech turning, moving, running, taking off, rolling, hovering and scoping the moment they ask, and the host's word moving it only a little (mean 0.003 m); climbing out with the scope up leaves them not aiming and sprinting; someone else's mech walking and stepping sideways posed on the joiner's Mac as on the host at each point of its stride, kneeling there when its pilot climbs out, and wrecked, coming down there the same way and going up on both; nothing sent too big for one Wi-Fi frame |
| `Slipstream --gfx-film <dir> --spec Tools/gfx/reel.txt` | The tour of the graphics (`<dir>/film.mov`, 1920x1080): each view in the list for 3.5 s, the camera easing forward |
| `Slipstream --hex-video <dir>` | A film of Mech Royale (`<dir>/mech_royale.mp4`, 1280x720 at 30 frames a second, written with AVFoundation, with the game's own sound and the announcer rendered offline where the camera is; `<dir>/sfx.wav` is kept): the board from the air, a wall from the ground being shot, the walls coming down and the run through, the bombers bringing down the hex left behind (at twice the speed), that hex from the air, and the map with it bombed flat |
| `Slipstream --hex-shots <dir>` | Mech Royale with the HUD: facing a wall and shooting it, the board from the air and on the map, the move, cut off, the bombers coming over frame by frame (and the map as they go), and a hex bombed flat from across the wall, from the air and on the map |
| `Slipstream --hex-maps <dir> [--games 4]` | Mech Royale played out between bots a few times, picked to end in different places: for each match `<dir>/game_<k>.json` (the board, the plan, each hex's rings, where everyone was every 3 s, a snapshot at each turn, who died where and how, who won), with the map as it is and bombed flat (`map.png`, `map_ruined.png`). `python3 Tools/hex_diagrams.py <dir>` draws `games.png` (every match on one map each) and `game_<k>_played_out.png` (one match turn by turn) |
| `Slipstream --revive-test` | Knockdowns and revives: knocked down rather than killed while a squadmate stands, crawling, no shooting, bleeding and being shot while down, a revive that takes 5 s of Use and restarts if let go, bleeding out, the squad going out with its last one standing, and the 100-player squad layout. Also that plates are full when found and a swapped-out plate keeps its charge |
| `Slipstream --gunfire-test [--wav <dir>]` | Gunfire in a busy royale, rendered offline: that a shot is heard first and louder (in its highs) by the ear nearer it, alone and in the middle of fights at 20 m to 2 km; that the battle comes in distinct shots rather than a roar; and that far fights sit well under a near one. `--wav` writes the renders to listen to |
| `Slipstream --move-test` | Scripted movement on the Proving Ground: measures speeds, distances and heights for every move at 30, 60 and 144 Hz, and fails if any is out of range |
| `Slipstream --move-shots <dir>` | First-person frame strips of each move, and third-person strips of the body poses |
| `Slipstream --pose-shots <dir> [--only a,b] [--view front,quarter,side,back] [--as id] [--close m]` | How people carry themselves in third person (`PresenterBody.swift`): twelve frames of one cycle side by side for each way of moving, each kind of gun, slopes, reloads, throws, stops and turns, with how far feet slide, wrists bend and heads sway |
| `Slipstream --royale-sim [--map austin] [--squads N] [--size N] [--pace x] [--seed n]` | A whole match between bots, printed every 30 s: ring, squads and soldiers left, how many are armed and plated, kills; then the winner and the simulation cost per step |
| `Slipstream --royale-shots <dir> [--map austin]` | Pictures of a match with the HUD: on the ship, skydiving, landed, looting, the full map, first contact, the end |
| `Slipstream --map-hash [--map austin-compact] [--verbose]` | Builds a big map and prints its counts and a hash of its city, loot and layout (with `--verbose`, its zip lines, jump towers and named places) |
| `Slipstream --match-bench [--width w --height h] [--map austin-compact]` | Renders a whole royale match on Austin (or Austin Compact), every frame, with all 100 soldiers, the HUD and the simulation, and reports frame times by stage (dropship, skydive, early and late rings, spectating) |
| `Slipstream --frame-bench [--map austin-compact]` | Frame times on the full Austin map (or Austin Compact) along a scripted path: the dropship line, a skydive into downtown, street level, rooftops |
| `Slipstream --austin-shots <dir>` | The city from a dozen vantage points |
| `Slipstream --motion-shots <dir> [--only city\|people] [--no-taa]` | Consecutive frames, 1/60 s apart, of a moving camera and a person running past, to judge edges in motion: ghost trails, crawling, sparkle. The last 8 of each as `<name>_<k>.png`; prints how much neighbours differ. `--no-taa` draws them without the anti-aliasing over time, to compare |
| `Slipstream --mech-gfx <dir> [--kinds standard,anvil,...] [--only text] [--weather key] [--quality 0-4] [--at x,z]` | Each mech from outside (front, back, up from its feet, chest, shin) and from its seat (ahead, down, left), and the GPU's time with it and without. `MARKS=n` gives it its upgrades at that mark, `HEALTH=0.2` hurts it. |
| `Slipstream --gfx-shots <dir> --spec <file> [--only <text>] [--map <id>] [--size WxH] [--quality 0-4] [--after <s>]` | Any list of views, one to a line in the file: `name \| weather or own \| eye x,y,z \| target x,y,z \| fov` (`~h` for a height is h over the ground there). `--map` takes the small maps too; `--after` draws them that many seconds later, the clouds moved on. It prints each view's GPU time. `Tools/gfx/views.txt` is the standard before-and-after list |
| `Slipstream --room-shots <dir> [gpu]` | Six rooms on Big Austin as they are fought in, by day, at sunset, by night and under cloud: your gun up and two people in the room. Prints how far each stands out from what is behind them. `gpu`: each room's GPU time at every graphics step instead, with rooms as they are and as they were. |
| `Slipstream --hill-shots <dir> [--only <name>]` | Hill Country from the air, down the canyon, off a mesa, along a zipline, and each of its twelve places from the ground (the `--map hill-country` options of the other tools work too) |
| `Slipstream --facade-shots <dir> [--map austin-compact]` | Buildings from the street, close and from 100 m: downtown towers, Sixth Street, a house street, East Side warehouses, brick apartments, offices, a stone building, and out through a window. `SLIPSTREAM_NOFACADES=1` leaves the facades bare to compare |
| `Slipstream --nav-probe <x> <z>` | The bots' navigation grid around a point, as text |
| `Slipstream --decor-check [section] [--bots secs [--seeds n] [--near]] [--map austin-compact]` | Per section: buildings furnished, boxes, props and loot against the budget, and floors where decoration blocks the way from the doors (must be 0). With `--bots`, bot matches on the decorated map and where bots got stuck, by section; `--near` lists the decoration by each worst spot. Compare with `SLIPSTREAM_NODECOR=1` |
| `Slipstream --decor-gallery <kit\|all> <dir>` | A kit's pieces on a platform off the map, photographed row by row and piece by piece |
| `Slipstream --section-shots <1-14\|name> <dir>` | Pictures of one section: from the air, its showcase spots, inside furnished buildings, its streets |
| `Slipstream --prop-shots <dir> [--views <file>] [names...]` | Close-ups of each scanned prop model where the city put it; the views go to `<dir>/views.txt`, and `SLIPSTREAM_BOX_PROPS=1 ... --views <file>` photographs the same spots with the box-built pieces (before and after) |
| `Slipstream --art-shots <dir>` | Close-ups of the wall art placed in the city |
| `Slipstream --ground-check [--map id]` | Whether what stands on the ground meets it: the gap under each trunk's foot (worst, 99th percentile, how many with air under them), the air under each rock's base, and how far the ground as drawn far off is from the exact ground at the trees' feet by distance from the eye, before and after they are moved onto it |
| `Slipstream --ground-shots <dir> [--map id]` | Pictures of the same: a tree on the steepest slope, rocks from four sides, far hillsides, and on Hill Country the ranch and the Lime Kiln draw |
| `Slipstream --veg-shots <dir> [--map austin-compact]` | The vegetation close up: a live oak in a yard and under it, lawn at a sidewalk, the cedar brakes, limestone on Mount Bonnell and in the greenbelt, cypress by the river, a street of trees, one tree at every level of detail, and from the air |
| `Slipstream --net-royale` | A whole online royale on Austin: a host and a joiner in one process over UDP on loopback (port 0), with 30 ms of delay and 5% loss each way, the joiner played by a bot brain through the normal input path. Checks the loot item for item, the ring, everyone's kit and placing, which squad wiped out which (and so whom the dead watch) on the joiner and on someone who joined late, the end, the joiner's pickups and jump, movement states and sounds arriving, prediction (mean correction about 0.01 m), a building the host brings down coming down the same for the joiner and the late one (the same parts, the same rubble) with no more upload than before, two towers brought down whole (one before the late one joins, one after) the same for both, with no more upload than in the 4 s before each, a stretch of the overpass brought down (its upper deck onto the lower) the same for both, and nothing the host sends too big for one Wi-Fi frame |
| `Slipstream --zombie-test` | Zombie mode without a window: Timberfall at night and its sky; the game master never picking it; a squad of 15 at the lodge with only a pistol each and the pool of 48 dead; no guns lying about; what the dead leave by grade (the table, then four hundred first rotters, brutes as they come and brutes late in the night put down, and what each left), and into the inventory (heals and frags walked over, rounds with Use, a gun in its slot fed by its box, a .50 loaded); their looks (the same from the same seed, each kind its own run of them, clothes, lost limbs cutting only the joints below them); the waves' numbers; then a night played out by bots: the breather, five waves each bigger than the last and its dead faster, tougher and cleverer, runners, brutes and lurkers coming in, flanking and pathing round the cabins, the dead clawing, the bots putting them down and paid for it while holding round the lodge, what the dead left and the squad taking up their guns, the fallen coming back, few of the dead stuck; with the props colliding as in the game (the cabins' pitched roofs and eaves), the dead climbing to someone up on a roof or a rock, and to someone on the top of each of six cabins' roofs: round outside to a wall with no door, up it like spiders, round the eave and over it, and up the roof; what is heard (groans, footfalls, snarls, last breaths, claws, a horn for each wave and a sign for each put down); what the radio says (the night falling, each wave and who is new in it, each put down, in order); the night ending, with no winner, when the whole squad is down; and the best night: people only, how it is ranked, kept |
| `Slipstream --net-zombies` | Zombie mode online: a host, a joiner played by a bot brain, and a third who joins in the first breather, in one process over UDP on loopback (port 0) with 30 ms of delay and 5% loss each way, a squad of 15. Checks the same night (the squad, the pool of the dead, every one of their looks), the wave and its count, who of the dead is up and where, the claws, the one joining part way taking over one of the squad, the end reaching everyone, and nothing the host sends too big for one Wi-Fi frame |
| `Slipstream --downpour-test` | Downpour without a window: the entry and settings, two sides of four and their hired guns, the lobby's sidearm, lives and pay, each side's three stations (the other side's sell nothing), waiting at the start to pick the one to come in at, the pick kept through deaths, guns, the gunsmith, plate and grenades kept through death, a kill's rounds (the .50's twelve and its two back), mobile stations doubling in price, the garage and its marks, left to itself, coming back at the station nearest the fight but clear of it, a call down: the hold over the skyline, the bubble, the 200 mph fall, the crash crushing the other side and sparing its own, the callout; boarding, a leap onto an enemy mech's back, time up, the river; then a bots match of five a side played out to the end |
| `Slipstream --net-downpour` | Downpour online: a host and a joiner (30 ms each way, 3% lost) three a side, the same grunts on both, the joiner's HOWDAH, lives reaching the client, a carbine bought at a station, a garage pick and mark, its call down out of the sky, the bubble broken, boarded on both, a respawn with the carbine kept, the river and the lake escape on both, the result banner, back to the lobby |
| `Slipstream --zombie-sound <dir> [--seconds n] [--map id] [--samples] [--levels]` | A zombie night's sound rendered offline where the player is, as the game plays it, to `<dir>/zombies.wav`, with how loud each second is and the count of each kind of sound. `--samples` writes each of zombie mode's sounds by itself to `<dir>/samples/`; `--levels` prints how loud each is at set distances beside gunfire and footsteps |
| `Slipstream --zombie-shots <dir> [--seed n] [--looks]` | Zombie mode at night with the HUD (the breather, a wave coming, up close, between waves, a later wave, the end), then the dead in rows at night and in daylight, faces close up, a lost arm, and frame strips (`strip_*`) of each kind walking, a limp, a lost arm and a swipe, a climb, and a spider climb up a cabin's wall, round its eave and onto its roof (`strip_roof_climb_*`, and close on its arms and legs, `strip_roof_climb_close_*`); each look printed. `--looks` skips the match |

The Strike checks (`--feature-test`, `--sim`, `--bench`, `--fp-shots`, …) still work on Strike's maps.

## Not done yet

- Mech Royale's ruins are drawn, not built: what is brought down still stands for collision (nobody can get into a
  bombed hex), and its shadows stay as they were.
- Someone can't join a royale already under way; they wait in the lobby for the next one.
- Leaving the dropship isn't predicted: the joiner's jump waits for the host, and the first moment of the fall
  snaps to where the host put them (a few metres on a home network).
- Strike's `--net-test` loss exchange fails some runs (two checks); it did before these changes too.
- Bots still bump at doorways and on stairs and block each other now and then (a few hundred short stuck moments a
  match, each sorted out by stepping back and trying again), and about a quarter die in pistol fights before
  finding a gun.
- Bots don't use ziplines or jump towers.
- With 100 players a snapshot to each joiner is about 11 KB (around 2.7 Mbps from the host per joiner): fine at home,
  heavy over a slow internet upload. Far-off soldiers aren't yet sent less often.
- The knocked-down pose is posed by inverse kinematics (the animation library has no crawl); the reviver just
  crouches beside them.
- Nobody has played the FAL, the knife or the ANVIL yet: their numbers are first estimates. Others reloading a FAL
  show the generic lowering (only first person has its magazine change), and a car set alight by plasma burns only on
  the host (clients see it blow up).
- A client's own ping shows after the round trip to the host; enemy pings mark where the enemy was, not where they go.
