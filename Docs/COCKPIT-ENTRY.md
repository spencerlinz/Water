# Getting into the cab

The `claude/first-person` branch has no third-person view while you're alive. On foot, in the anti-mech suit and in a
mech, you see through your own eyes. Spectators can still watch from behind. Climbing into a mech is part of that: you
don't blink into the seat. The mech lifts you in, and from then on you look out through its visor.

This note covers the first mech (the standard one). The numbers are in the parts' units, which are ×3 in the world, in
the torso's frame: +Y up, −Z forward, +X to its right. They match `Tools/build_mech.py` and `Game/MechBoarding.swift`.

## The cab

The cab is a box in the top of the torso. Its front is raked back, and the visor fills most of that front.

- **Seat.** The pilot sits upright, with their eyes at (0, 1.55, −0.36), about 1.5 m behind the glass. There are side
  consoles with a stick each, and a dash with three tilted screens. The floor is a plate over the torso's frame.
- **Sill.** The bottom edge of the opening is a fixed strip, painted in hazard stripes, with a tread on top. It is the
  step you take over the threshold, and the visor closes onto it.
- **Fascia.** Fixed strips run beside the visor out to the side walls. They carry the lamps, so they don't move.

## The visor and its hinge

The visor is one rigid frame: a rim, two mullions, a lower bar with a rubber seal lip, and three panes of glass. It is
**hinged at the top**, along the front edge of the cab roof at (0, 1.875, −0.535). It opens like a car's tailgate: the
bottom swings out and up, and the top stays on the roof.

- **Why the top.** A side hinge would need a clear arc beside the cab, where the shoulders and the gun are. A bottom
  hinge would make the sill a moving ramp under the pilot's feet. With a top hinge the visor shades the opening when
  it's up, and its own weight helps hold it shut.
- **Knuckles.** Three fixed knuckles on the roof (outer pair and middle) alternate with two on the visor. A chrome pin
  runs through all five, like a piano hinge cut into blocks, so the load spreads across the width.
- **Travel.** It opens 80°. The lower edge then ends up 2.6 m above the sill, enough to walk under.

## Rams

Two hydraulic rams inside the cab push the visor open. Each sleeve is pinned to a clevis on the cab's side wall, low
and behind the seat, at (±0.69, 1.28, −0.3). Each rod's eye is pinned to a lug braced to the back of the visor's rim.

- **Stroke.** Shut, each ram is about 0.47 long; at 80° it's about 0.8. The sleeve is 0.40 and the rod 0.44, so the
  rod is still well inside the sleeve at full stroke.
- **Leverage.** The lugs sit well below the hinge, so the rams have leverage from the start. They're mounted where the
  pilot's elbows aren't.
- **Hoses.** The hoses run from each clevis back to the rear wall.
- **Pairs.** Two rams, not one: if one fails, the other can still hold the visor open.

## Latches

Two latch tongues on the visor's lower bar, at x ±0.45, drop into two latch blocks bolted to the sill. The visor shuts
in the last stretch of its travel, and the boarding treats it as locked at about 95% of the way through.

## The hand that lifts you

The first mech's arms are a chaingun and a rocket pod, so neither can hold a person. Instead, a small hand hangs from
a hoist under the gun arm's front collar, at (0.42, −0.85, −0.92) in the arm's frame.

- **Why a hoist.** Even kneeling, the mech's shoulder is about 9 m up, and the gun arm reaches only about 4 m. Without
  a hoist it would have to bow almost flat to reach someone on the ground. So the arm swings down only partway (about
  57° below level), and a winch in the collar pays out up to 3 m of steel cable for the rest. The winch reels the
  cable in again as the arm lifts, the way a rescue hoist works.
- **Hand.** It has a wrist block with its own small ram, and a broad palm with a rubber pad that goes against the
  pilot's back. Two jointed fingers on its outer side and a thumb on its inner side wrap round the pilot's chest from
  behind. The pads are on the inside of every link. Hanging on its cable, it stays upright.
- **Stowed.** With the cable reeled in, the hand folds forward flat under the barrels, palm down and fingers closed.
- **No new joints in the arm.** The arm only uses the turn and lift it already has at the shoulder. The mech also
  leans forward a little and sinks lower to bring the shoulder down.

## Getting in, step by step

The whole thing takes 4.2 s of `embarkT`, which every machine shares:

| Part of 4.2 s | What happens |
|---|---|
| 0–20% | It kneels, turns toward you and leans forward (hull about 18°, hips 6°, hips down 0.65 m). The arm swings down, the hand unfolds and opens, and the cable pays out to chest height. You walk to the spot in front of its right shoulder. |
| 20–27% | The fingers close round your chest. |
| 28–56% | The winch reels you up while it straightens and the arm lifts you, up first and then across to the cab. The visor swings up on its rams (30–50%). |
| 56–61% | It holds you in front of the opening, at the sill's right end, and the fingers open. |
| 60–74% | You stride onto the sill and sit down into the seat. |
| 64–84% | The arm swings back and the hand folds away under the barrels. |
| 76–92% | The visor comes down onto the sill and latches. |
| 72–100% | It stands up and turns to where you're looking. |

The whole time you're climbing in, you look around freely. Others see your body walking up, hanging in the hand and
stepping over the sill. In this version you can't be shot while climbing in.

## From the seat

Once you're in, the camera is at the seat's eye point and moves with the hull's sway and the guns' kick. The visor's
glass isn't drawn for the person inside it, so you see out past the rim and the two mullions, with the instrument desk at the
bottom of the view. The armour marks that cover the visor (the hood from Mk II and the shutters from Mk III) are mounted on
the visor, so they swing up with it. The cheeks stay on the cab's side walls. Aiming starts from the cockpit too, so
what's in the middle of your view is what you hit.

## Inside the cab

From the seat, the view is 16 degrees wider (up and down) than on foot (`Presenter.cockpitWiden`), and the visor's two
mullions sit thin and well out to each side, so the middle pane is wide.

- **The instrument desk rides on the visor.** It hangs from the visor's lower bar on two brackets, just under the
  glass's lower edge as you see it, and leans back to face your eye. When the visor opens, the desk swings up and out
  with it, so the way in over the sill is clear. When the visor shuts, the two connectors at the desk's foot dock onto
  two sockets in the floor, which is where its power and data come from. On the desk, from the top:
  - a glare shield up to the glass, with a rubber lip;
  - a row of warning lamps, with the two master caution lamps either side;
  - three displays in bezels with soft keys: attitude on the left, radar in the middle, map on the right;
  - two pairs of dials between the displays;
  - the arming switches under their hazard-striped guards at the left end ("MASTER ARM": GUN, RKT, JET);
  - a keypad and knobs at the right end.
- **What stays put** (`cockpit`):
  - the seat, on two rails: split cushions, bolsters, a back in three pads, and a winged headrest. The lap belt lies
    unbuckled, and the striped pull-ring under the seat's front edge blows the visor off and fires the seat;
  - a console either side of the seat. Each has a small display at its front, angled at your eye (engine on the left,
    weapons on the right), with switches and knobs behind;
  - the stick on the right: a rubber boot, and a hand-sized grip with a hat switch, a button and a red trigger;
  - the throttle on the left: two levers in a slotted quadrant;
  - overhead, behind the hinge: rows of circuit breakers, a dome lamp, and the visor's manual release handle.
- The displays and lamps carry their own light: a "glow" tag on a face in `Tools/build_mech.py` (`glow_map`) draws
  their picture into the part's emissive texture. Other mechs' cockpits use the same helpers (`_mfd`, `_lamp`,
  `_dial_model`, `_toggle`, `_knob`, `_keypad`, `_label`).

## The other mechs

Each mech gets in its own way:

- **If it has arms, it picks you up** and puts you in, with its own hands, or with a hand like the first mech's where
  its arms are guns. ANVIL, the cleric, RAIJIN, THE SEEKER and PHASM are this kind. Each needs a cab and visor of its
  own first.
- **If it has no arms, it lowers itself** all the way down, with its cab open, so you can step or jump in.
- Until a mech has its own way in, it keeps the old quick climb, and you see out from its cockpit point with its hull
  drawn around you.

## Getting out

Use in the seat plays the way in backward (`startLeaving`, `MechBoarding.swift`). `Mech.leaving` is set, and `embarkT`
runs from 1 back down to 0 over `spec.embarkTime * Mech.leaveTimeScale`. Everything drawn from `embarkT` (the bow, the
visor, the hand, the pilot's eye, the kneel) reverses with it. At 0, `finishLeaving` stands the pilot where
`leavingFeet` says (for the first mech, where its hand sets them down), or beside the mech if that spot is blocked.
`leaving` goes to clients as bit 4 of the mech's flags. Ejection, being downed, wrecks and the killstreak modes still
leave at once.

## The panel from the seat

Each mech's own panel takes its look from its cab: `MechHUDStyle` in `HUDMechStyle.swift`, chosen by `HUD.mechStyle`.
The first mech has phosphor-green labels and ready bars like its screens, the amber of its status pod for its armour,
corner brackets, and hazard stripes like its visor release. From a mech's seat or the anti-mech suit, the panels round
the edges (the banner, the compass, the minimap, the mech's own panel) are fainter, so the view comes through
(`HUD.seeThrough`).

## GABRIEL

GABRIEL (the cleric) has arms, so it picks you up. Its cab is its helm: the face is a door. It takes 5.2 s from the
moment you press to the moment it stands (`MechBoardingCleric.swift`, models in `Tools/build_mech_cleric.py`: `cab`,
`visor`, `ram_body`, `ram_rod`, `hand_part`). Lengths below are in metres on the mech (three times the model's units).

### The cab in the helm

- The helm is a shell 7 cm thick round a cab about 0.8 m tall at the door: the top of the collar is its
  floor. Its face, from the chin (6.24 m above the waist) to the brow (7.0 m), and 45° round each side of the front,
  is cut out: that is the door.
- Inside (`cockpit` in `Tools/build_mech_cleric.py`, fixed in the helm), see "Inside GABRIEL's cab" below.

### The visor (the door) and its hinge

- The visor is the whole face: the mask, the eye slit, the cheek plates and a window band 0.47 m tall. It is hinged
  along the **chin**, across the helm, on three fixed knuckles on the bevor with two knuckles on the visor between
  them and a chrome pin through all five.
- It swings **out and down**, like a drawbridge, 82°. On a kneeling GABRIEL (tipped forward about 15°) that leaves it
  lying about level, with tread strips on its inside face: it is the step you walk in on.
- Shut, it sits 1 cm proud of the helm all round, on a rubber seal strip.

### Rams

- Two rams, one each side, inside the helm's cheeks. The sleeve's eye is on a clevis on the side wall behind the
  opening (0.77 m out from the middle, 6.7 m up, 0.18 m back); the rod's eye is on a lug inside the visor near its top.
- 0.94 m long shut, 1.33 m open. Sleeve and rod are 0.81 m each, so the rod never leaves the sleeve. They push the
  visor open and pull it shut, and hold it at any angle between.

### Latches

- Two bolts on the visor's top edge slide up into keepers under the brow. They are drawn back before it opens and
  shot again once it is shut and sealed.

### The hand that lifts you

- The right hand holds the spear, so it has to let go of it first. The fist is a palm on a wrist, four fingers in two
  links (knuckles and middle joints, each on a pin through all four) and a thumb. The gold-edged guard over the back
  of the hand rides on the fingers' first links.
- **The wrist bends** (a drum on a pin across the end of the gauntlet, up to 75° either way). Without it, a fist round
  something upright needs its forearm level, and GABRIEL's elbow can't come within 5 m of the ground. With it, the
  forearm comes down steeply and the palm turns, so the fist closes round you level, at your hips, with your head
  clear above it.

### Getting in, step by step

| When (share of 5.2 s) | What happens |
|---|---|
| 0 – 0.13 | It kneels, its hull turned to you, and plants its spear upright in the ground to its right, butt first. Its shield stands on its point at its left. |
| 0.12 – 0.17 | Its fingers open and let go of the spear. |
| 0.10 – 0.30 | It bows deep, its hand coming over and down to you. You walk to where it comes down, in front of its right knee. |
| 0.30 – 0.35 | The fingers close round your hips. |
| 0.34 – 0.54 | The latches draw back and the rams swing the visor out and down, flat. |
| 0.36 – 0.60 | It straightens, lifting you up and across to its face, and holds you just past the end of the open visor, at its height. |
| 0.60 – 0.64 | The fingers open part way and let you go. |
| 0.63 – 0.79 | You stride onto the visor, duck under the brow (the opening is under a metre high) and sit down. |
| 0.65 – 0.84 | Its hand goes back to the spear and closes on the haft. |
| 0.80 – 0.93 | The visor swings up shut and latches. |
| 0.80 – 1 | Its hull turns to where you look; it lifts the spear and stands. |

If its spear is out (thrown or stuck) there is nothing to plant: its hand comes from its side and goes back to it.
A hijacker, already up on it, starts at 0.92: in, the visor shutting, the spear coming up, in about 0.4 s.

### Inside GABRIEL's cab

The helm is low (the cab is about 1 m from floor to headliner), so its pilot doesn't sit: they ride it like a racing
motorcycle. Their knees are down on two pads, their hips on a saddle and their chest on a pad, and they lean well
forward. Their eyes are at the window's middle, 40 cm behind the glass, so the window has a frame round it. Their
hands are on two grips ahead of their knees.

- **Nothing rides on the visor.** Its inside is the step you walk in on, so every instrument is fixed to the helm.
  From the seat the hull turns with the pilot's look, so the side walls never come round into view. The instruments
  are where looking up or down finds them:
  - **Under the brow, over the window:** a panel in three faces following the helm's curve, each turned to the eye. It
    hangs low enough that its row of warning lamps frames the top of the view. In the middle is the attitude display,
    between two stacks of lamps. The wings sit out past the visor's latch keepers, which you see between the faces:
    on the left, the master caution (amber) under the shield's display; on the right, the master warning (red) under
    the spear's. The panel is clear of the visor as it swings, and 9 cm over the pilot's head as they duck in.
  - **The grips:** each is on a column through a rubber boot, from a small console on the floor with two switches, their
    lamps, a knob and a label.
    - The right grip is the spear: a hat switch, the throw button under the thumb, and the red jab trigger under the
      forefinger.
    - The left grip is the shield: a paddle along its front that the fingers pull to raise it, and the bubble's button
      on top under a hinged guard. Its console has the bubble's arming switch under a striped guard.
    - The grips are 24 cm apart at the columns, so you climb in between them.
  - **Overhead, on the headliner:** rows of circuit breakers, a dome lamp, and the visor's manual release, striped. If
    the rams lose pressure, pulling it unpins the latches and the visor falls open under its own weight.
- **The harness and escape:** two straps over the chest pad with the buckle on the right, and a striped pull-ring at
  the saddle's nose that blows the visor off and throws the rider out.
- **The headliner** closes the cab under the crown, and a lining runs round the upper walls. The crest's foot stands
  on the headliner, the wings' roots now start at the helm's outside, and the gold brow plate has fine enough facets
  that none cuts in through the shell. Before, all three came through into the cab, which the old seat, close to the
  glass, never showed.
- Displays and lamps glow from build_mech.py's "glow" tag (blue for GABRIEL, amber and red for the cautions), so this
  part is written by build_mech.py's `write`.

### From the seat

The pilot rides with their face close to the glass (eye at z −0.39, 7 cm of the parts' size behind it), leaning in
over the chest pad; the saddle and pads moved forward under them. The window's frame is then past the edges of the
view: up 48°, down 52°, and 86° to each side, outside the 80° × 112° seat view looking ahead. At rest GABRIEL carries
its shield low, the forearm 43° down and the shield tipped forward along it (`clericRestDrop`), so its crest is under
the line of sight. The spear leans a little out to the right. Measured with `--seat-views`, looking ahead: 0% of the
top two-thirds and 0% of the centre is cab, down from 31% and 28%. The brow panel and grips are now over and behind
the pilot's head, so they're seen on the way in rather than from the seat. Looking up shows the brow's edge, and
looking down the white chest below the window. The glass is not drawn for its own pilot. Spear, jab, shield and bubble all work from the
seat as before.

Its window is a slit with the eye close behind it, so the helm moving against the eye moves its frame a long way
across the view. With the shield up the torso turns 17° into its guard and leans 6° behind it, and the brace drops the
hips, which the eye follows a little of. The view stays on the aim, so the visor's sill rose over the view and
jumped with every step (from the seat, the cab covered 26–79% of the screen while walking behind the shield). So for its
own pilot the helm is drawn kept round their eye (`Game.gabrielSeatTorso`): turned back by the guard about the seat's
eye, and moved with the eye as it rides the steps. The cab stays still and the world moves past; held up, the shield's
back fills the lower middle of the view, steady. That blocked view is deliberate, the price of holding the shield
up (the user's call, 2026-12-21): leave it unless they ask. Others see the helm as posed. `--gabriel-shield-shots <dir>` films
every frame from the seat with the shield up (held, turning, walking, rounds striking it; `SHIELD_DOWN=1` for the same
with it down, `SHIELD_OUTSIDE=1` from outside).

Its panel (`MechHUDStyle.cleric`, `HUDMechStyle.swift`) matches the cab. The labels and ready bars are the cyan of
its displays, and the backing is its dark steel with a little blue in it. The armour bar and the corner brackets are
the gold of its trim. It has no stripes, because the overhead release handle is the only striped thing in the cab.
The shield slot's label and bar use the same cyan, and so does the hint line. Red still means damage, and mint still
means the overshield.

### Getting out

Use in the seat plays the way in backward. It kneels and sets its spear down; the visor swings open on its rams. The
pilot comes up out of the seat, over the sill and back onto the visor lying open, and steps off it into the open hand.
The hand carries them down from its face, past the planted spear, and sets them on their feet about 8 m in front of it
(`leavingFeet`, through the hand-boarding case: where its hand comes down for a pilot). It takes its spear back, the visor closes, and it stands up empty.
Kneeling while leaving follows GABRIEL's own rise point (`boardRiseAt`, 0.84), not the first mech's. Its reach to climb
in is 1.4 × 3 + 4.5 m, so a pilot it has just set down can climb straight back in.

### Upgrades

Every mark (Mk 0 to IV, and the tide) was filmed shut, open and with the pilot going in (`--gabriel-cockpit-shots`):

- The gorgets (Mk I to IV) are cut down under the chin (front edge 5.85 m up) so the visor swings down past them.
- The Mk III/IV brow plate sits closer and thinner over the brow (3 cm out, 6 cm thick), so it stays clear of the hand
  holding you in front of the visor.
- The Mk II–IV back-of-hand plate is moved off the forearm onto the fingers (`fingers_r_N`), so it turns with them.
- Pauldrons, the halo, the reliquary and the spear marks don't touch the visor, the rams or the hand's path.

### Kneeling with the shield

When GABRIEL kneels (to be boarded, or standing empty), its shield, which is taller than the kneel is deep, is stood on
its point on the ground at its left. It tips out only as far as the arm needs to keep hold of the handle, and the arm
is put to it (`Game.clericShieldDown`). Carried down with the hull, it would go into the ground.
