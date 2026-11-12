# Strike

A 5v5 round-based tactical first-person shooter for macOS, written in Swift with a custom Metal
renderer. Attackers plant a charge at site A or B; defenders stop them. First team to 8 rounds wins.
You choose one of eight characters, four on each team, and play for that character's team with four bots
against five. Two more maps, the village of Zarichne and the forest of Timberfall, are played as territory matches
instead: see below.

## Build and run

```bash
./build.sh
open build/dd/Build/Products/Release/Strike.app
```

Needs Xcode (for the macOS SDK and `xcodebuild`) and `xcodegen` (`brew install xcodegen`). Or run
`xcodegen generate`, open `Strike.xcodeproj`, and press Run. `build.sh` also stamps the build with the time and
signs it so that it can be handed to friends from inside the game: see "Updating a friend's game" below.

## Controls

Everything can be changed under Settings and Controls, on both keyboard and controller.

| Action | Keyboard / mouse | Controller |
| --- | --- | --- |
| Move / aim | WASD / mouse | Left stick / right stick |
| Fire | Left click | RT |
| Scope (marksman rifle) | F | LT |
| Reload | R | X |
| Jump / crouch / walk | Space / Ctrl or C / Shift | A / B / L3 |
| Plant, defuse, pick up a gun | E | RB |
| Drop weapon | G | D-pad down |
| Sidearm / main gun in hand | 1 / 2 | D-pad right / left |
| Frag grenade / flashbang in hand, thrown with the trigger | 3 / 4 | - |
| Swap to whatever you held last, grenades included | Q | Y |
| Throw a frag at once, without taking it in hand | T | R3 |
| Throw a flashbang at once | X | R3, once there is no frag left |
| Buy menu, near your spawn early in a round | B, then 1-8 | D-pad up, then d-pad and A |
| Scoreboard | Tab | View |
| Pause | Esc | Menu |
| Change spectate view, while dead | V | LB |

The game opens full screen. Cmd+F or the button in Settings puts it in a window, and it remembers which you chose.

While you're dead, the spectate view cycles through first person (their eyes and their gun), third person (over the
shoulder) and a free camera that flies through walls. In the first two, Fire and Scope move to the next and previous
teammate, and against bots they carry on to the other team once they've been through your teammates. Online you stay
with your team while any of them are alive. The free camera uses your movement keys, with Jump
and Crouch for up and down and Walk to go faster.

Field of view is in Settings, measured top to bottom the way Battlefield does it, from 50 to 90 degrees (64 by default,
about 96 across a widescreen). The gun in your hands is drawn with its own fixed field of view, so it stays the same
size whatever you pick.

Mouse sensitivity is also on `[` and `]` during play. Controllers get aim assist
(off, low, normal or strong in Settings). It only ever applies to controller input: the stick slows over an enemy,
the view partly follows an enemy who moves, and it drifts toward a nearby target while you are aiming or firing.
It does nothing with your hands off the controller, never helps through walls, and never helps on teammates.

## First person

Each character has their own pair of first-person arms, far more detailed than the bodies seen across the map: smooth
fingers, gloves with a knit back, a leather palm and fingertips, a moulded knuckle guard, seams, stitching and a wrist
strap, or bare skin at full resolution, and sleeves with folds and a ripstop weave that end in a fastened cuff or a
rolled band. Every gun is held up toward the shoulder, the shoulders where a real body's are and turned as in a rifle
stance, the off hand under the handguard, fitted to the gun's real shape, with each finger closed up its far side
until it touches, so none sinks in and none sticks out. Pistols are held
in both hands: the right wrist straight, the gun carrying on the line of the forearm, and the left hand directly under
the middle of the right fist, palm up, its fingers closed round the outside of the right hand's lower fingers, so from
behind the gun it is mostly hidden. The gun trails the view when you turn, cants as you strafe, breathes when you stand still, and
each shot shoves it back and throws the muzzle up. The gun and arms shade each other from the sun and darken where they
touch. `Strike --fp-shots <dir> [--as <character>] [--guns ak,m4,pistol] [--fov <degrees>]` renders the view with every
gun, in sun and shade, walking, firing and reloading, and prints how close each finger comes to the gun, how far each
wrist bends and whether the two hands overlap.

## How the soldiers move and look

Soldiers are athletes: a jump lifts the feet a metre, so they can get up onto a table, Foundry's timber cases and
Cloister's market counters (0.92 m), though a 1.1 m crate still needs a step up. The jump is the same height at any
frame rate.

The idle, walk, jog, crouch, jump, landing, flinch and death clips come from Quaternius's Universal Animation Library,
retargeted onto the characters' skeleton. Running is quick, low steps rather than the library's bounding jog: about
1.6 m a step at three and a half steps a second, the feet lifted less and the hips bobbing a quarter as much. The jog
swings the chest through 75° of twist every stride, as a runner does with the arms free; a soldier holding a rifle
keeps the shoulders square to it, so the run keeps 15% of that swing and the walk 40% of its own. Where a foot would
be out of reach, the hips come down to it, so a knee never locks straight with the foot hanging above the ground.
With a long gun a soldier stands as in a rifle stance, chest turned, the stock in the right shoulder and the
left hand on the handguard; a pistol is held out at shoulder height in both hands. The legs walk where a soldier is going, not just where they face: the pelvis turns part of the way toward it and each
foot's stride turns the rest, so strafing and diagonals no longer skate. Walk and run play at the speed their own planted
feet move, measured from the clips when the game starts. Soldiers lean into speeding up, stopping and turning, and
forward when running, and each foot finds the step under it on stairs. In the air the legs tuck while rising and reach
for the ground while falling, and a landing bends the knees, deeper after a longer fall. `Strike --anim-shots <dir>
[--map foundry]` renders a soldier through each kind of movement (stairs on Foundry) and prints how far a planted foot
slides.

All skinned meshes use dual-quaternion skinning, so a turning forearm or shoulder stays round instead of pinching.
Every character has ambient occlusion baked into its vertices, from rays cast against the whole dressed body: under the
vest, in the armpits, where straps and pouches sit. Gear is textured by box projection with tileable nylon, webbing
and painted-shell textures; shirts hang in folds that gather at the elbows, cuffs and waist; trousers hang loose and
blouse over laced boots; cloth reflects less than hard surfaces; and skin lets a little sunlight through past the
shadow line.

Varga, the attackers' raider, is the same build in umber and coyote with a tan helmet, a full beard and no headset
(`build_operator.py --id varga`).

Reyes, the defenders' point man, is built at many times the others' detail by `Tools/blender/build_operator.py`:
about 280,000 triangles against their 35,000, with everything he carries modelled rather than suggested. A high-cut
helmet fitted to his own scalp with rails, a shroud, goggles pushed up, a liner and a chin strap; a headset with a
boom microphone and its lead down to a push-to-talk; a plate carrier with magazines, patches, a radio and pouches; a
belt with a holster and a tourniquet; a zip-neck combat shirt whose collar bends with his neck; cargo pockets, knee
pads, stitched gloves, a watch and laced boots. Three pictures of his own (head, uniform, gear) are painted at 4096
pixels, about 0.4 mm to a texel, from where each point is on him: seams, weave, stitching, wear, stubble hair by
hair. Two lighter versions (62,000 and 15,000 triangles) take over from 7 and 20 metres, nearer than that through a
scope. `Strike --character-shots <dir> --as <character> [--beside <character>]` saves close-ups of anyone from every
side, and for a character with lighter versions each of those at the distance it takes over.
![Reyes beside Hale](Screenshots/reyes_beside_hale.jpg)

Each face is the character's own copy of their skin at its full 2048 pixels, with their brows and lashes painted into
it (as cards cut out of a texture they broke into dashes and spikes) and a day or two of stubble on Hale and Kade.
Skin in shade stays warm instead of taking the sky's blue, has a second, tighter highlight for its oily sheen, and
mirrors only a little grey; eyes are wet, with off-white whites; tight curls are matte. Hats are fitted to each
character's own scalp. Hair under a hat is pressed flat against the head rather than cut away, with a ponytail coming
out of the back. The skin stays on well up inside the hat, so the head meets the rim with no gap; the build fails if
any hair pokes through a hat or there is anywhere to see through between the two. `Strike --face-shots <dir>
[--as <character>]` renders each face up close from the front, three-quarters and the side, in sun and in shade, and
at the distance of a highlight card.

## Round highlights

After the winner is announced, cards come in for the round's most kills, most damage and most headshots, each with the
player's character, name and how their round went. A round with no headshots has no headshot card, and one where nobody
was hit skips them. Everyone stands still and holds fire while they're up. The host works them out and sends them to
everyone, so all players see the same cards.

At the end of a match the cards are for the whole match: most kills, most damage and most headshots. When they've gone,
one more comes in on its own for the worst kills-to-deaths ratio, among those who died at least once. The screen goes cold
and it rains. The card drifts down under a little cloud of its own, swings on the pin it hangs from and is left crooked,
the character looking at the floor with the gun hanging down, while the ratio counts down from 1.00 and a sad trombone
plays. Then it drops off the pin and the final scoreboard comes up.

## Headshots and hits

A headshot from the AKM, the Desert Eagle or the M62 marksman rifle kills, through a helmet and at any range. One from
the M4 or the M249 comes close: through a helmet it leaves about 8 health up close and about 20 at 60 m, and with no
armor it kills up close. The pistol and the MP5 are unchanged.

Bullets hit the soldier as drawn. Every frame the animation's pose gives each soldier a ball round the skull, the trunk,
a bar across the shoulders, and each arm and leg in three pieces down to the fingertips and toes. A running soldier's
head, the arms out to the gun and the legs mid-stride all count. The arms take the same damage as the body, the legs
three quarters, and bots aim at the head and chest where they're drawn. The fixed figure used before covered 27% of a
running soldier, and only 7% of the head, since the drawn head is 20 cm lower and 28 cm further forward than it
assumed. The pieces now cover 94 to 96% of the body in every movement and all of the head. With nothing drawing the
soldiers, as in the headless tests, they fall back to a simple figure whose body stops at the base of the neck, so a
shot at the face is still a headshot from any side.

If the shot that kills you is a headshot you hear it: the crack on the helmet, a thump, and a ringing that fades.
Dead, you go on looking out of your own eyes for two seconds: the view goes down with your head as your body falls,
turning and tipping over with it, and you have no control of it and no gun in front of you. Nothing you press cuts
it short, since whoever dies shooting is still clicking. Then it moves on to a teammate. In a territory match the map of where to come back waits for that, and so does coming back: someone
killed just as the dead return follows them when their two seconds are up.

## The lobby

PLAY and HOST A GAME both open the lobby, and every match ends back in it. There you choose your character, which also
chooses your team, and whoever is hosting sets up the match:

- **Map:** any map, or RANDOM, which picks a different one when the match starts. Everyone else can click a map to
  nominate it. Nominations show on the map with who made them, but only the host's choice counts.
- **Points to win:** how many rounds a team must win, 1 to 30.
- **Uneven Distribution Allowance:** the most people one team can have over the other. At 10, 5 people can play 15.
  Only people count, not bots. A team that's too far ahead is shown as full, someone joining goes to the other side, and
  if the host lowers the allowance below the teams as they stand, they can't start until someone switches or they raise it.
- **Bots:** how many on each team, and how good.

The final scoreboard stays up for 8 seconds (the host can press Enter to go sooner), then everyone goes back to the
lobby. The host can also call a match off from the pause menu with BACK TO THE LOBBY.

## Chat

When playing with other people, chat shows at the bottom left, in the lobby and during a match. Press Y (rebindable) or
Return to type, Return to send and Esc to cancel. Your soldier stands still while you type, and lines fade after ten seconds
unless you're typing. Everyone hears everything; there's no team-only chat. To turn it off, use HIDE CHAT in the lobby or
CHAT under Settings and Controls. That only affects your own screen, and you can't send while it's off.

## Money

Everyone starts a match with $800 and can hold up to $16,000. What you earn pops up above your money, with the reason.

| What happened | Who is paid | How much |
|---|---|---|
| A kill | The killer | $300; SMG $600, machine gun $200, marksman rifle $150 |
| Charge planted | The planter | $500 |
| Charge goes off | The planter, even if dead | $500 more |
| Charge goes off | Every other attacker | $250 |
| Charge defused | The defuser | $1000 |
| Charge defused | Every other defender | $250 |
| Round won | The winning team | $3250 |
| Round lost | The losing team | $1400, up $500 for each loss in a row, to $3400 |

A gun can be made better for money. 9 in the armory upgrades the gun in your hand, up to five times: each adds 5%
of its damage and a tenth of its magazine, and each costs more than the last (a quarter of the gun's price, at
least $300, times the step: $700, $1350, $2000, $2700 and $3400 for an AKM). The work is done on the gun
(`Strike/Game/Upgrades.swift`): drop it and whoever picks it up has it, live through the round and you keep it,
die and it is on the ground for the rest of that round and gone at the next. So an attacker standing by a charge
about to go off has a choice to make: the blast kills within reach of it, and takes the gun with them. Bots spend
spare money on their main gun too.

Buying a gun when you already have one of that kind (a main gun, or a sidearm) puts the old one on the ground in
front of you, with its ammunition and its upgrades, for a teammate to take or for you to come back to.

The host can turn on an underdog bonus in the lobby. A team that then loses three rounds in a row has $16000 each
to spend in the next one. It is theirs for that round only: their own money is put by while it lasts, what they earn
in the round joins it, and it comes back when the round ends. After that they need three more losses in a row to
have it again, and a round won in between starts the count over.

## Flashbangs

A flashbang hurts nobody. It blinds everyone who can see it go off, on either side, the thrower included: five
seconds of white for someone looking straight at it from within ten metres, less the further off they are and
nothing past thirty, and about a fifth as long for someone with their back to it, who still gets the light off
everything round them. A wall between you and it stops it altogether. Within sixteen metres it also deafens: the
world goes all but silent and comes back as the ringing fades. A blinded bot sees nobody until the worst has passed.
Its fuse is shorter than a frag's (1.5 seconds), and one in the air is not something bots run from.

It is dear. In a match with money it costs $2000 (8 in the buy menu), and you can carry one. In a territory match
nothing is bought: you are given one for every ten enemies you kill without dying, up to two, and keep what you have
earned if you die, though the count starts again. 4 takes it in hand and the trigger throws it, as 3 does for a
frag; X throws one at once, and so does the grenade button once you have no frag left.
The host decides who a flashbang caught and tells each joiner how long their own screen stays white. It is a long,
slender steel tube with vent holes where the frag is round, in the hand, in the air and on the ground
(`python3 -I Tools/build_flashbang.py "$PWD"` makes it).

## Weapons on the ground

A dying soldier drops their best gun with its remaining ammunition. Press the drop key to throw down the gun in your
hand (as long as you have another), and the use key near any gun, from either team, to take it; what you held in that
slot takes its place on the ground. Walking over a gun fills an empty slot. Bots holding only a sidearm go and get one.

## Bots and maps

Choose up to 32 bots per team and each one's difficulty on the Bots screen, in addition to any human players. There
are three maps with a charge to plant, Saltline, Foundry and Cloister, and two territory maps, Zarichne and
Timberfall. Each is one file in `Strike/Game/Maps`; `Strike --map-report <dir> --map <id>` checks a map and renders
it from above, from each corner, from inside each area and from every place up high. It plays two bot matches and
lists what stands at the places bots got stuck most.

Timberfall's ground isn't level. A map can set `terrain` (`Strike/Game/Terrain.swift`): a height for every metre of
it, drawn as two triangles a square and walked on exactly as drawn. Soldiers walk up anything gentler than about 44
degrees and are stopped by anything steeper, whichever way they come at it; set down on a bank steeper than about 50
they slide off, so jumping at one gets nobody up. Shots, sight and grenades stop at the ground, and the bots' map of
where they can walk follows it and leaves the rock faces out. Buildings stand on level pads the map leaves in the
hills (`lift` raises what is built on one); `road` and `clearing` lay tracks and yards over the slopes. Only a
tree's trunk is solid: its leaves are seen and shot through. The light bake can't see leaves either, so a map says
how dark the ground is under them (`groundShade`). The world keeps its solids in a grid of 8 m squares, so 700
trunks cost a shot or a step no more than a yard's worth. `python3 -I Tools/build_forest_models.py "$PWD"` makes the
forest's trees, bushes, boulders, logs and ground pictures from textures already in the project.

The buildings are boxes, and each is solid exactly where it's drawn. Props (barrels, crates, road barriers, cars and the
rest) are solid where their model is. Each model is cut into 5 cm slices, each piece of a slice wrapped in a
convex outline, and slices that agree within 2 cm become one prism. A barrel is round, a road barrier steps in toward
its narrow top, and a crate turned at any angle is turned with it. Before, every prop was one box square to the map,
which stood up to a metre off a covered car and 14 to 94 cm off barrels, crates and barriers.
`Strike --collision-report` sweeps every prop on every map and prints how far its collision stands off the model
anywhere, measured in three dimensions, as it was and as it is now, and how far the model sticks out of it.
Now nothing sticks out by more than 3.5 cm. Most props stand off by a few centimetres. The largest gaps left are the open
tops of the planters and bins, where the collision closes the opening like a lid, and the space under a covered car.
`--collision-dump <dir>` also writes each model's slices and prisms as JSON.

Surfaces that share a plane flicker as the depth buffer picks between them. Each box is drawn a few millimetres larger
than its collider, by an amount chosen so that faces of touching boxes never end up in one plane, and
`Strike --zfight-report --map <id> [--strict]` finds any pair of surfaces, in the boxes, the props and the stencils,
that still could. It exits with an error if it finds one. The only one left is a 2 cm² sliver inside the scanned
statue on Cloister's fountain.

## Multiplayer

Choose MULTIPLAYER on the main menu. One person hosts and everyone else joins from the list of games on
the network, or by typing the address shown in the host's lobby. Up to 32 people can play alongside however many bots the host sets,
and a bot takes over for anyone who leaves. Everyone waits in the lobby, described above, until the host starts the match.

To play with someone who isn't on your network, the host forwards UDP port 27777 on their router to their Mac
(or both Macs join the same Tailscale or ZeroTier network, which needs no router change), presses SHOW MY INTERNET
ADDRESS in the lobby and sends that address to the friend, who types it under "OR TYPE THE HOST'S ADDRESS". A name
works there as well as numbers, and `address:port` for another port.

INVITE BY MESSAGE in the host's lobby opens a message with an invitation attached: a small `.strikeinvite` file
holding a `strike://join/address` link. Opening it on a Mac with Strike installed starts the game and joins. It
carries the internet address if the host has looked it up, the local one otherwise. The message says what to do in
the order it is needed (`GameView.inviteText`): open the invitation if you have the game; press UPDATE FROM HOST if
it says the host's is newer; and for someone new, where to download it (`GameView.downloadLink`, or `defaults write
com.spencerlinz.Strike downloadLink <url>`), to put it in Applications, and how to get past the first refusal.

Hold the talk key (C unless you change it in Settings) to speak: to everyone in the lobby, and to your own team
once a match is on. The microphone is open only while the key is held, and for a quarter of a second after. Your
voice is compressed with Opus (20 ms to a packet, about 24 kilobits a second) and goes to the host, who passes it on
and stamps it with who said it. A green dot marks whoever is talking, under the radar in a match and beside their
name in the lobby. VOICE: OFF in Settings neither sends nor plays anything. macOS asks once for the microphone;
`Strike/Net/Voice.swift` holds all of it.

Every Mac must allow Strike under System Settings > Privacy & Security > Local Network. A host and a player on
different network versions (now 22) can't play together, but the one behind can take the host's build on the spot:
see the next section. The host runs the real match; other players predict their own movement and fire locally. It
uses UDP port 27777 (the host's lobby shows the port if that one was taken).

Everyone else is shown moving evenly however unevenly the network delivers them. On the host, a remote player's
input used to be played the moment it arrived, and over the internet it arrives in bunches: their soldier stood
still for a frame or two, then jumped. It is now played at the pace it was made (`Game.playRemoteInput`), which
keeps about one command in hand against the next being late, and their body is drawn between steps
(`Presenter.followRemote`), so someone playing at 60 frames a second moves smoothly on a screen drawing 120. On a
joiner's Mac, every snapshot carries the host's own time, and the others are shown by that clock and not by when
each snapshot happened to arrive (`Strike/Net/Playback.swift`). The joiner measures how late snapshots run and plays
that much further behind: 55 ms on a steady connection, about 100 ms on one that wanders by 18 ms either way. When
a snapshot is late or lost the others are carried on at the speed they were going for up to 120 ms. Timed by
arrival and held at a fixed 70 ms, the same uneven connection froze them five times in five seconds and ran them
at anything up to three times their speed; `--net-test` measures both.

## Updating a friend's game from the host's

Someone who joins with an older build is told so on the spot, with UPDATE FROM HOST. Their game asks the host for a
list of every file in its app, fetches only the ones that differ over the connection it already has (no extra port),
puts the new app together beside the old one, checks it, swaps the two, starts again and rejoins. Most of the app
is pictures and models that rarely change, so an update is usually a few megabytes of the 500. If the two builds
speak the same network version the update is offered but can wait.

Nothing is taken on the host's word. `build.sh` signs every build with a key that stays on the Mac that makes them
(`~/Library/Application Support/Strike/update-signing.key`, made by `Tools/update_key.swift` the first time and
never replaced), and the game carries the public half (`Strike/Net/UpdatePublicKey.swift`). What is signed is the
build's number and one hash of every file's path, size and contents. A joiner takes an update only if the host's
list adds up to a signed hash for a newer build, and only swaps it in once the finished app adds up to it too and
macOS finds its seal whole. An older build, or one signed by another key, is refused. Keep a copy of the key:
without it your builds can no longer be signed for the games already out there, and friends would have to install
by hand once more.

What this does and doesn't cover. A host can't send anything but one of your builds, can't send an older one, and
can't slip a file in or out: every file's contents, name and whether it can be run are in the one signed hash, and
paths that would land outside the app are refused before anything is fetched. Nothing happens without the player
pressing UPDATE FROM HOST. What it rests on is the key file on your Mac (anyone who had it could sign builds) and
on each friend's first copy being the real one, since that is where the public half comes from. Settings shows the
build number and a short name for the key the game trusts (`BuildInfo.keyFingerprint`); every real copy shows the
same one, so reading it out is a quick check on a first install. None of this stops someone running a changed copy
of the game on their own Mac to cheat: the host decides hits and kills, but it can't prove what a joiner is running.

Any host with the newer build can hand it on, not only the Mac that made it. Every app carries the signature of
its own listing inside it, in `Contents/Resources/en.lproj/locversion.plist`. An app's seal covers every other file
in it, so a signature of the finished app could not be one of them; that name in a language folder is the one the
seal's own rules leave out, and the listing leaves it out too. So a copy installed from the zip, or one that has
itself been updated, has what it needs to update the next person, and nobody can pass on anything but what was
signed: a host whose app has been changed no longer adds up to the signature it carries, and doesn't offer it.
(A copy is also kept in `~/Library/Application Support/Strike/Builds`.) The first install is still by hand (the
zip, then Open Anyway), and the app has to be somewhere it can be replaced: run straight from Downloads, macOS
keeps it in a read-only place, and the game says to move it to Applications. The old app is kept in `~/Library/Application Support/Strike/Previous` until the
next update. `Strike --update-test` runs real updates over a lossy local connection, tries what an untrustworthy
host might send, and updates a spoiled copy of the built app back to itself. All of it is in
`Strike/Net/Update.swift`.



- `Strike/Engine` - Metal renderer, glTF loader, skeletal rig with IK, UI batcher, audio synthesis
- `Strike/Game` - rules, movement, bullets, bots, map, HUD, and turning state into frames
- `Strike/App` - window, input, menus, headless test modes
- `Shaders/Shaders.msl` - all shaders, compiled at launch so builds need no Metal toolchain download
- `Tools` - scripts that fetch and convert the CC0 assets, `Tools/blender/build_soldiers.py`, the
  recipe for the soldiers, `Tools/blender/build_fp_arms.py`, the recipe for their first-person arms (run it after
  the soldiers), `Tools/blender/convert_ual.py`, which turns the Universal Animation Library into clips for the
  soldiers' recipe, and `Tools/blender/build_weapons.py`, the recipe for the modern guns
- `Assets` - the converted game assets (see `CREDITS.md`)

## Territory matches

Zarichne, an invented Ukrainian village, has no charge and no sites. Seven areas are fought over: the attackers'
grain depot and the defenders' apartment blocks at either end of the main street, the farmsteads, the crossroads and
the school along it, and the mill and the water tower out in the fields north and south. Stand in an area with no
enemy in it and it becomes your team's (12 seconds alone, faster with up to three).

Each team starts with a hundred points for every point the lobby's POINTS TO WIN is set to (800 as it comes, 500 at
5, 1000 at 10; the lobby shows the figure when a territory map is picked) and loses some every 10 seconds for the areas the other side holds: 1, 2 or 3 for
that many areas, 8 for four, 50 for five or more. A team with no points left, or no area, has lost. There is no clock.

The dead come back together every 10 seconds. While dead you see the map: press an area's number to come back there
if your team holds it; otherwise it is the one nearest the fighting.

Nobody buys anything. The class list opens when the match starts and with the buy key after that. You begin with one
class of your choice, but not the machine gunner, carrying its gun and a pistol and nothing else. Kills earn 1 point
and taking an area 3; an advance costs 3 points, then 5, then 7 and so on, and is spent either on opening another
class or on the next upgrade for yours: kevlar, a grenade, the Desert Eagle, a second grenade. Each upgrade also
adds a tenth to the magazine, and for the submachine gun a third (40, 50, 60 and then 70 rounds), with as many spare
magazines as before. The machine gunner can be opened once you have made one upgrade. Progress lasts the match.

Pistols never run out of spare rounds here. The main gun does, and every kill hands you another magazine for it,
up to twice what you set out with.

Guns aren't dropped or picked up. Two houses, the shop, the mill's barn, the pump house, four huts and the church
(which the north lane runs through) can be gone into and shot out of. Three towers (on the square, at the mill and
at the water tower) have three floors each, reached by stairs winding up inside their walls, each floor looking a
different way; a hayloft, a classroom, a walkway on the apartments and a loading dock are lower places to shoot
from. Bots can walk up all of them (`--map-report` checks), though they fight in the streets. A map becomes a
territory map by giving it `areas` (see `Strike/Game/Maps/ZarichneMap.swift`); the rules are in
`Strike/Game/Territory.swift`.

Timberfall is a forest valley twice Zarichne's size, about 250 m by 176 m, under some 540 trees. A dry creek winds
through the middle of it. The attackers start at a lodge in the west and the defenders at a farm in the east, and
between them are a sawmill, two cabins on a ridge, a camp at the ford, a fire tower on top of the highest hill and
a ranger station on a knoll, joined by dirt tracks. The tower has three floors; the sawmill's loft, the farm's
hayloft, a log blockhouse and the ranger station's deck are lower places to shoot from, and most of the cabins can
be gone into. Five steps of rock, each a storey high, can only be got round at their ends, and boulders, fallen
trunks and log piles lie among the trees to fight from behind.

## Levels, packs and finishes

What you do in any match, alone or with others, earns experience toward your level: 10 for a kill and 5 more for a
headshot, 25 for taking an area or planting the charge, 40 for defusing it, 15 for a round won, and at the end of a
match 40 for having played it and 60 more for winning. The level and how far through it you are show on the main
menu and in the locker, everyone's level shows beside their name in the lobby, and what you just earned comes up
the right-hand side of the screen as you play. Each level takes 50 more than the last: 100 to reach level 2, 150
more for level 3, and 700 in all for level 5.

Every level you reach brings a common pack. A pack holds one finish for one gun, picked from the ones you haven't
got. There are seven camouflages (Woodland, Desert, Night, Tiger Stripe, Arctic, Digital, Copperhead), each made
for every one of the seven guns: 49 common finishes, so the packs stop once you have them all. Levels 10, 20, 50,
75 and 100 bring a gold pack as well, with a gold gun in it; there are seven, one for each gun. Open packs in the
LOCKER on the main menu, which also shows every gun turning in whichever finish you choose, locked ones included,
and puts a finish on or takes it off. What you carry is what everyone you play with sees you carrying, in first
person and in their view of you.

Level 100 is the top, and takes 252450 experience. Reaching it fills your screen and is announced to everyone in
the match. It gives you a red bandana to give to one character, for good: choose them on the CHARACTER screen and
press GIVE, twice. You wear it, tied round whatever that character has on their head, whenever you play as them.
Each further time at level 100 is a bandana for another character. From the first time on you also reload in nine
tenths of the time, whoever you play as (`Career.veteranReload`). You get a star by your name and start again at level 1, where
every level takes twice the experience. Packs and gold packs keep coming the second time through, so twice
through is every gun in gold. `python3 -I Tools/build_bandana.py "$PWD"` fits a bandana to each character's head.

All of it is kept on your own Mac, in `~/Library/Application Support/Strike/career.json`: beside the app and not in
it, so updating the game leaves it alone. A career saved under the earlier rules (one camouflage a gun, a pack every
three levels) starts again from level 1. Nothing checks it but the game itself, which drops finishes a level
hasn't earned. In a match the host says who earned what (`Game.award`), and tells each joiner by an event; a
joiner's game adds it to their own file. `Strike/Game/Career.swift` has the rules.

A finish is a second set of pictures for the same model: `Assets/models/<gun>/skins/<finish>/` holds files with the
names of the gun's own colour and shine pictures, and the game draws the gun with those in their place
(`ModelLibrary.model(_:skin:)`). `python3 -I Tools/build_weapon_skins.py "$PWD"` paints all 56. The pattern
is made in the space the gun is in, not on its picture: every point of the picture is traced back to where it is
on the gun and painted from a pattern that fills space, so the camouflage runs unbroken across the gun however its
picture is cut up. It goes over the gun's own picture, which keeps the panel lines and grime, and it comes off
where that shows worn edges and stamped markings. Painted parts stop being bare metal. Gold is one coat of polished metal. To add a
finish, add it to `FINISHES` in the tool and to `WeaponSkin.finishes`. `Strike --skin-shots <dir>` renders a sheet
for each gun, plain and in every finish, and the level 100 screen; `--face-shots <dir> --bandana` shows the bandana
on each character.

## Automated checks

`--feature-test` checks weapon pickups, aim assist, bindings, big teams, how high a soldier jumps, headshots and hit
zones, props' collision and the cards at the end of a match. `--ui-test <dir>` drives the real menus,
rebinding and a simulated controller. `--net-test` checks the network protocol and sockets, `--net-match` plays a whole match between two game
instances through a simulated bad network, and `--net-window host|join <dir>` makes the real app click through
the real menus (run one copy of each, adding `--no-advertise` to the host and `--name`/`--character` to both).

`--fp-shots <dir>`, `--anim-shots <dir>` and `--face-shots <dir>` render the first-person view, the soldiers' movement
and their faces (see above). For each kind of movement, `--anim-shots` also prints:
- how far the off hand falls short of the gun;
- how far the shoulders turn and tilt, and the chest and head move;
- the range the knees bend through, and how often one locks straight;
- how far a planted foot slides;
- how much of the body as drawn is inside a hit zone, part by part, against the old fixed figure, and how far the
  fixed figure's head is from the drawn head.

It also renders a whole run and walk cycle as 16 frames from two sides (`run_cycle_side_00.png` and on).

`--selftest <dir>` opens the game and drives its input handlers with synthetic events (it does not
touch the real cursor). `--bench` prints frame timings for the run-up to the first fight; `--bench-fight --map <id> --bots 32 32` times whole
rounds of real fighting phase by phase, sound included, so use that one for anything about lag. `--duel-report` times bots of each difficulty against a strafing target, `--spread-report --map <id> --bots 32 32` measures how crowded they get and whether rounds still finish, `--audio-report` renders the mix silently and prints how loud things are, and `--spectate-shots <dir>`
saves the two seconds of falling after a death and then a fight through each spectator camera, `--highlight-shots <dir>` saves the cards between rounds at each stage and the end of a match (its best, then the worst card falling, swinging, hanging and leaving), and `--fullscreen-test` opens the real game full screen and checks it
draws there (it takes over the screen for a couple of seconds). Two more modes run without a window:

```bash
build/dd/Build/Products/Release/Strike.app/Contents/MacOS/Strike --sim 10
```

plays 10 rounds of bots against bots at full speed and prints results and pathing diagnostics.

```bash
build/dd/Build/Products/Release/Strike.app/Contents/MacOS/Strike --capture /tmp/strike-shots
```

writes PNGs of map vantage points, characters, a weapon alignment gallery and live gameplay.
