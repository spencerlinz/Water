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
## SYLVARA

SYLVARA (`Game/MechBoardingSylvara.swift`, the cab in `Tools/build_mech_sylvara.py`) is the sniper: slim, a third
shorter than the first mech, with its rifle held in front of its right chest. Its head is too small for a person, so the
pilot rides in its chest. The numbers are in the parts' units (×3 in the world), in the torso's frame, as above.

### The cab

- **Seat.** The pilot rides leaning forward, the way you ride a racing motorbike: chest on a padded rest, knees on two
  pads, feet on rests behind, a grip in each hand on a stalk out of the side consoles. Their eyes are at (0, 0.76, −0.1),
  about 0.45 m behind the glass. The floor is a plate across the chest at y 0.33, with rubber treads.
- **View.** From the seat, as for the first mech, the view is 16° wider up and down. You can look almost straight up,
  and about 65° to each side before the canopy's frame. Looking level, the glass runs down to about 39° below your
  line of sight. Looking ahead, the binnacle's top is about 77% of the way down the screen, in its bottom quarter, and
  the rest of the view is clear.
- **The rifle, carried low.** Held up on its aim, SYLVARA's rifle has its scope beside its head and its barrel running
  out just right of your crosshair. A rifle held along your line of sight always runs into the middle of the view, so
  lowering it a little doesn't help. So with a pilot aboard, SYLVARA carries it low (`SylvaraCarry.swift`):
  - Both arms turn 52° down at the shoulders (`Mech.sylvaraCarryDown`), so the muzzle points at the ground ahead, below
    your view.
  - Both shoulders sit on one sideways line, so turning both arms about it keeps the left hand on the rifle's fore-end.
  - It brings the rifle up to its shoulder in 0.2 s to shoot: through a charge, for the MK-Ultra Shot, and for 0.5 s
    after a shot.
  - When you look through the scope, the rifle comes up at once, because the scope's eyepiece is on the rifle.
  - It goes back down over 0.6 s.
  - Empty, or while you climb in or out, it holds the rifle as before.
  - The shot always flies from the muzzle to where you aim, so the carry changes nothing it hits.
  - `MechState.rifleUp` is worked out on every Mac from what each already knows (the charge, the reload, the scope).
- **Measured** with `--seat-views`, looking ahead, as a share of the screen that is cab, before and after:

  | | whole screen | centre box (20–80%) | top two-thirds | top of the dash |
  |---|---|---|---|---|
  | before | 43% | 47% | 22% | about 61% of the way down |
  | after | 18.9% | 2.2% | 0.0% | 77% |

  Looking down, the whole binnacle and both side displays are in view.

### Inside the cab

What you see from the seat (`dash` rides on the canopy, `cockpit` stays put; both in `Tools/build_mech_sylvara.py`):

- **The binnacle**, as on a motorbike. It hangs from the canopy's lower bar on two struts, under the glass and between
  the grips, and is turned to face your eye. Its centre is at (0, 0.640, −0.222). It is set low and forward, and its
  top stops just above the gauges, so that looking ahead its top is in the bottom quarter of the view. The cowl it used
  to have over its top, and the lamps along its top edge, stood up into the view, so the cowl is gone and the lamps are
  along the bottom.

  When the canopy swings up, the binnacle goes with it, out of the way in: as you stoop in under it, it clears you by
  about 0.3 m. Shut, it is about 6 cm in front of the grips (0.018 units, at the closest through the canopy's whole
  swing). On its face:
  - the main display, with soft keys round it, showing the ground ahead as radar;
  - two round gauges on each side of it;
  - along the bottom, a row of nine warning lamps, the end ones the master cautions (amber left, red right).
- **A display either side of the binnacle**, on struts from the canopy's lower bar, turned to you: the drive on the
  left (green), the rifle on the right (amber), three lamps under each. SYLVARA turns its whole body to aim, so you
  can't look sideways inside the cab, and its side pillars are outside the view. These sit at the view's lower corners
  instead, and come into view as you look down.
- **The grips**, handlebar style, about 13 cm long and 4 cm across (in parts units, 0.044 by 0.013):
  - The right grip is the stick. It has a gimbal in a rubber boot at the stalk's end, a hat switch under your thumb, a
    button beside it, and the trigger, a red lever in front of the grip under your forefinger.
  - The left grip is the throttle, a twist grip. Its collar carries two thumb buttons (boost and jump), and a lever in
    front of it works the jets.
- **The side consoles** (down by your knees): each has a small screen on a pod at its front, raked up toward you
  (engine on the left, weapons status on the right), with three switches, two knobs and a label behind it. The arming
  switches, on the right, sit under hazard-striped guards.
- **Overhead**, under the canopy's top frame by its hinge: the canopy's manual release, a hazard-striped T-handle.
- The screens, lamps and gauges glow by the first mech's method (build_mech.py's `glow` tag and `glow_map`), added to
  SYLVARA's own glow map at the first mech's strength. SYLVARA draws its gauges with its own `_dial`, because
  build_mech.py's `_dial_model` closes its bezel over the face (`lathe`'s caps).
- **Head.** The head still sits on top of the cab. It holds the sensors, so it's still where SYLVARA is weak
  (`Mech.sylvaraWeakSpot`), not the pilot below it. That keeps the game's weak spot where it always was.

### The beak: two leaves

The front of the chest opens like a beak, in two leaves that meet across the chest at y 0.6:

- **Canopy (upper leaf).** The glass, in a frame with fluted side plates and running lights. It is **hinged at the top**,
  across the throat at (0, 0.908, −0.118), and swings up and forward 100°, so it ends up as a brow over the opening. Two
  fixed knuckles on blocks off the chest's top, a third in the middle, and two on the canopy between them, all on one
  chrome pin.
- **Deck (lower leaf).** The armour over the ribs. It is **hinged at the bottom**, across the foot of the opening at
  (0, 0.372, −0.234), and drops forward 90° until it lies flat. Its inside is a tread with rubber strips and a hazard-
  striped lip, so open it is a step to stand on, its top at y 0.474. Fixed knuckles at the middle and each end, two on the
  deck between them, one pin.
- **Why two leaves.** One leaf hinged at the top would have to swing far out to clear the pilot's knees, right where the
  rifle is. One hinged at the bottom would leave no roof over the seat. Two short leaves each swing a small arc, and
  together they give a step and a brow.

### Rams

Each leaf has two short rams, one each side:

- **Canopy rams.** Pinned to clevises on the wing mounts' frames, above and behind the pilot's shoulders, at
  (±0.1, 0.8, 0.105); the rods' eyes go to lugs on the back of the canopy's frame. Shut, each is 0.232 long; open, 0.307.
  The sleeve is 0.2 and the rod 0.17, so at full stroke 0.06 of rod is still in the sleeve.
- **Deck rams.** Pinned in the jambs of the opening at (±0.18, 0.6, −0.12), the rods to lugs on the deck's sides. Shut,
  0.183; open, 0.255. Sleeve 0.16, rod 0.15, 0.055 still in the sleeve at full stroke. Open, they also hold the deck
  level as a step.
- **Pairs.** Two on each leaf, so one failing still holds it.

### Latches

Two latch tongues hang behind the canopy's lower bar at x ±0.12. They hook down into two keepers on the deck's top
edge, so the leaves lock to each other, not to the hull. Strike plates on the jambs take the load. The deck closes
first, then the canopy comes down onto it and latches.

### The hand that lifts you

SYLVARA's right hand holds the rifle, but its left hand only steadies it, so that is the hand that lifts you.

- **A jointed arm.** Its left arm bends at an elbow and a wrist (upper arm 0.667, forearm 0.72). Holding the rifle, the
  whole arm is as it was: the hand under the receiver, the fingers curled up its side.
- **The palm.** Broad enough to stand on (0.28 × 0.25, about 0.84 × 0.75 m), its top a rubber tread, with three fingers
  on its outer edge that turn about one hinge line: curled 1.6 rad round the receiver, flat on the ground to take you
  on, up 1.2 rad as a rail behind you. The wrist is on the palm's inner edge, so the hand lies on along the forearm
  the way it does under the rifle.
- **Reach.** Even kneeling, its shoulder is nearly 5 m up and the arm reaches about 4 m, so it sinks lower than it kneels
  and bows right over (hips and hull together, about 50° more) to lay the palm on the ground. Where the ground is lower
  than it can reach, the palm stops short and you step up onto it.

### Getting in, step by step

The whole thing takes 5 s of `embarkT`:

| Part of 5 s | What happens |
|---|---|
| 0–18% | It turns to you, sinks and bows right over. The rifle swings out to its right, muzzle down, out of the way. The left hand lets go of the rifle, reaches down and lies flat on the ground in front of its left knee, fingers open. You walk to the fingertips. |
| 20–27% | You step over the fingers onto the palm. |
| 26–31% | The fingers come up behind you as a rail. |
| 31–58% | It straightens and lifts you: up first, then across to the front of its chest. The canopy swings up (34–50%), then the deck drops flat (44–57%). The palm stops level with the deck, its edge against the deck's. |
| 60–67% | You step across onto the deck, stooping under the canopy. |
| 67–78% | You duck in and settle into the seat. |
| 68–86% | The arm goes back and the hand takes hold of the rifle again. The rifle swings back to where it aims (72–86%). |
| 79–88% | The deck comes up. |
| 84–94% | The canopy comes down onto it and latches. |
| 80–100% | It stands up and turns to where you're looking. |

The rifle isn't used while it has you in hand. A hijacker (`Commandeer.swift`) skips most of this and starts at 90%.

### Getting out

Use in the seat (on the ground) plays the table above backward over 4 s (`Mech.leaveTimeScale` of its 5 s):

1. It kneels (100–80%), and the canopy and deck open (94–79%).
2. The hand comes off the rifle to the deck's edge (86–68%) as you climb out of the seat onto the deck (78–67%).
3. You step across onto the palm (67–60%), and it bows and lowers you to the ground (58–31%).
4. The fingers fold down flat, and you step off the side of the palm (27–20%).
5. The hand goes back to the rifle, and it straightens (18–0%).

Played backward, the pilot's facing reads better than on the way in. You face the way it does throughout, so going out
you walk forward: out of the seat and onto the palm.

The last step is the one change from a straight reverse. Stepping back over the fingertips to where the way in began
would put you 5.9 m from it, past its 5.6 m reach, so Use couldn't climb straight back in. You step off the palm's side
instead, the side away from its knee, 0.9 m from where you stood on the palm (`Mech.sylvaraStepOff`). That keeps you
about as close as the palm is.

The kneel follows SYLVARA's own late rise (`m.boardRiseAt`, 80%, in `MechStates.kneelOn`). It is fully down before the
cab opens, so the hand and deck meet where they did on the way in.

`leavingFeet` gives that spot, and the pilot is left standing there.

`MechTestSylvara` checks all of this:
- the cab opens;
- you are on the deck and the palm level with it;
- it kneels throughout;
- the palm comes down to the ground;
- your feet never jump (the palm lifting you moves you about 0.3 m in a frame at its quickest; the check allows 0.45 m);
- you stand on the ground where the last frame left you, within its reach;
- Use climbs back in.

### Upgrades

The upgrade marks that cover the chest hang on the part they cover, so they move with it:

- **The torso's plate** (Mk II up) now covers only the lower ribs, below the deck's hinge. It used to cover the whole
  chest, where the beak is.
- **The deck's plate** (Mk II up) is a fluted plate on the deck's outside, with a glow boss (`deck_2`–`deck_4`, on
  `deck`). It drops with the deck.
- **The canopy's lames** (Mk II up) run down each side of its frame, beside the glass, and Mk III up adds a beaked brow
  over its top (`canopy_2`–`canopy_4`, on `canopy`). They swing up with it. None cross the glass.
- The gorget, wings, pinions and rifle marks don't touch the leaves, their rams or the hand at any mark, open or shut.

### Its panel

SYLVARA's panel (`MechHUDStyle.sylvara`, with its own pieces in `HUDSylvara.swift`) takes its colours from the binnacle:
- **Cyan**, from its radar display, its scope and the glow along its hull: the name, the slot labels and the ready bars.
- **Night blue**: the backing.
- **Amber**, from its rifle's display and gauges: the armour bar. It still turns red when low.
- **Corner brackets** in cyan.
- **A range scale** along the top edge, ticked every 10 points and longer every 50, like the rim of its scope.
- **The zoom slot** gets a four-step bar (1x to 4x) that lights up when scoped.
- **The hints above the panel** and the reload bar under the crosshair are cyan too.

The mint mend shield, the red of damage and the rounds' own colours are unchanged.

## The other mechs

Each mech gets in its own way:

- **If it has arms, it picks you up** and puts you in, with its own hands, or with a hand like the first mech's where
  its arms are guns. On this combined branch all six do: SYLVARA (above), then PHASM, RAIJIN, GABRIEL, THE SEEKER
  and ANVIL (below), each with its own cab and visor.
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

## PHASM

PHASM is a thin insect about 9 m tall. Its head is a sensor pod, too small to hold a person. Its thorax is about 1.05 m
wide, 0.8 m deep and 1.6 m tall, so that is where the cab goes (`Tools/build_mech_phasm.py`, under "the cab";
`Slipstream/Game/MechBoardingPhasm.swift`).

### The cab

- **The pilot kneels.** They kneel on a rubber mat, sit back on a small saddle between their heels, and lean a little
  forward. Their hands rest on two grips standing out of the side consoles, and a padded bar behind their shoulders
  takes their weight in a hard turn. Their eye (`CAB_EYE`, the game's `spec.cockpit`) is about 20 cm behind the glass,
  with 7 cm of headroom under the neck's collar.
- **The front of the thorax is the hatch.** It is the two front facets either side of the keel, from the ring at y 0.42
  up to the lid. The lower band is armour and carries the two V plates. The upper three bands are glass. The glass
  wraps round to about 77° either side of straight ahead and to 60° below it. There is no frame bar down the keel's
  crease, so nothing blocks the middle of the view.
- **The hinge** runs across the bottom of the hatch. That ring of the thorax is flat in front so the hinge line is
  straight. There are two knuckles on the hatch and three on the body, alternating.
- **How it opens.** The hatch drops 96° forward and down, like an airstair. Open, it is a tray in front of the opening.
  The opening is about 0.75 m wide and 1.1 m tall.
- **Drive.** Each end of the hatch has a short horn reaching back under the hinge, inside the side walls. Each horn has
  a ram pushing on it from a lug lower on the wall, beside the pilot's knees. Closed, each ram is 0.111 parts long; open,
  0.175 (sleeve 0.085 and rod 0.105, so 15 mm of rod stays in the sleeve). The rams push to open.
- **Latches.** There are two chrome tongues on the top edge of the hatch. They slide up into keepers under the lid's
  front edge as it shuts.
- **Its own pilot doesn't see the glass** (`glassHidden`): it isn't drawn for the person looking out through it.

### The claw

The upper right arm lifts the pilot in. Its claw is drawn as a bare forearm plus three talons (`forearm_bare`, `talon`,
`talon_left`, `talon_thumb`), each turning on its own knuckle on the palm. The two front talons curl back and the thumb
curls forward, closing round a chest (0.38 rad) or opening wide (−0.32). The arm itself needs no new joints. It is the
same two-bone arm PHASM always uses: elbow up and out over the pilot while it reaches down, and out in front while it
puts them in.

### Getting in, step by step

The whole thing takes 4.0 s of `embarkT`:

| Part of 4.0 s | What happens |
|---|---|
| 0–12% | The gun goes down, held out to the right with the muzzle low and back. The other lower hand hangs. |
| 0–20% | It kneels, turns toward you and bows over (hull about 24°). The claw reaches down over you and opens. You walk up in front of its right shoulder, then turn your back to it (15–22%). |
| 20–27% | The talons close round your chest. |
| 22–42% | The hatch drops open. |
| 28–52% | It straightens and lifts you, up first and then across, until you are just in front of the opening, over the open hatch. |
| 52–64% | It ducks you under the lid's edge and backs you down into the cab, facing out. You kneel. |
| 60–64% | The talons open. |
| 64–82% | The arm folds back against its back. |
| 70–86% | The hatch comes up and latches. |
| 72–100% | It stands, turns to where you're looking, and raises the gun again (80–96%). |

Hijacking (`Commandeer.swift`) starts at 90%: you're already in, the hatch is shut, and it is getting up.

### From the cab

- **Hip carry.** The revolver is held low enough that its top stays under the view ahead. The bigger the gun (by
  mark), the lower it is held.
- **Sights.** The sights key brings it up in front of the glass, with its rear sight just under your eye on the line of
  the aim. You lean in a little, and the view zooms in twice as close (`Mech.phasmZoom`), as before.
- **Low on its limbs.** The chest faces the ground, so the view comes from the head's eyes instead (the cab shows what
  they see). It eases there as PHASM drops (`Mech.pilotEye`). The weak spot (`hitZone`) stays at the cab, where you are.
- **Cloak** works as before.

### Inside the cab

The glass runs down past the pilot's knees in front, so nothing stands in the view ahead (the seat view is 16 degrees
wider here too, `Presenter.cockpitWiden`). The instruments are where a pilot glances: down, and to the sides. At human
scale, as in the first mech's (a grip is about 12 cm).

- **The desk rides on the hatch** (`hatch_dash`). It sits under the sill, against the hatch's lining, tilted up to
  face your eye, on two brackets. Its cable loom runs down the lining and through the hinge's hollow pin, so the desk
  swings down and out with the hatch and nothing crosses the way in. On it, from the front edge:
  - a rubber lip under the sill's bar, against the glare off the glass;
  - a row of warning lamps, with the master caution lamps at either end;
  - three displays in thin bezels with soft keys: attitude on the left, radar in the middle, map on the right;
  - "HATCH SEALED" stencilled along its foot.
- **What stays put** (`cab`):
  - the knee mat, ribbed, and the saddle on its post;
  - the back pad, with its harness straps;
  - a console along each wall. At its back, a display on a pod turned to your eye (drive on the left, weapons on the
    right). In front of that: two switches, a knob and a label;
  - the stick on the right: a rubber boot, and a hand-sized grip with a hat switch, a thumb button and a red trigger;
  - the drive lever on the left, in a slotted quadrant (forward to walk). Under the left thumb: the cloak button with
    its cyan lamp, and the blink button;
  - overhead, on the underside of the neck's collar (the ceiling over your head): two rows of breakers, a dome lamp,
    and the hatch's manual release. That is a striped T-handle on two rods up to the latches' keepers: pull it and
    the latches let go.
- The displays and lamps use build_mech.py's glow helpers (`_glow_quad`, `_label`; `glow_map`). PHASM's own `write`
  adds their light to the emissive texture under its own glow.

### Getting out

Use in the seat plays the way in backward: the hatch drops, it kneels and bows, and the claw takes the pilot out
over the sill and sets them down where it took them. Three things are not simply reversed (`phasmBoardingState`,
under `Mech.leaving`):
- **Facing:** they keep their back to it all the way down, instead of turning round to face it.
- **The walk:** as the talons open, they walk about 2.2 m on out (`Mech.phasmStepOff`), ahead and over to its left,
  from under its gun. They stay where they were set down if that would take them into a wall or off a ledge.
  `leavingFeet` stands them where the walk ends.
- **The gun:** it stays held down until they are clear (`Mech.phasmLeaveGunUp`). Played straight backward, it swung
  up through them where they stood under its muzzle.

### Its panel

PHASM's screens and its panel in the game share one ink: the cold blue of its cloak's lamp (`INK` in
`build_mech_phasm.py`, `MechHUDStyle.phasm`), on the blue-black of its panels. The first mech's green is not used.
- **Armour bar:** the amber of its weapons pod. Red still means damage and mint the shield.
- **Trim:** thin corner brackets like its displays' bezels. It has no stripes, being the quiet one.
- **Revolver slot and reticle:** in the same blue, with brass for the rounds.
- **Cloaked:** the cloak slot lights white-blue, like the lamp on its drive lever.

### The marks

The thorns on the shoulders, spine and flanks are all behind or beside the cab and don't move. At Mk IV (the tide):

- None of the chest thorns are on the glass any more.
- The thorns on the hatch's armour band are mounted on the hatch (`armor_hatch`, "on": hatch), so they swing down with
  it. They are raked down, under the view.
- Three pairs of thorns run up either side of the window instead, raked outward.

The shroud and the coil are on its back, and the feelers and crown are on its head, so none of them touch the hatch.

### Checking it

- `--phasm-test` checks the cab's parts, the eye, the hinge and the talons against what the game uses, and the sights;
  and climbing out: the hatch open, held high, back turned, set down and walked on out, then back in.
- `--phasm-cockpit-shots <dir>` films boarding from the eye and from outside, the views from the cab (seated, looking
  down at the desk and up, sights, cloaked, low), and every mark shut and open. It prints how close the claw holds the pilot to its grip and how long
  the rams get. It also films climbing out, from outside and from the eye (`leave_*`). `PHASM_SHOTS=eye,views,out,leave,marks` picks only some of them.
- `Tools/blender/preview_cockpit_phasm.py` shows the cab in Blender in seconds (`--mark N`, views closed, half, open,
  eye, eyedesk, eyeright, eyeup, side and others; `--size 1280 720` matches the game's view from the seat).
## RAIJIN

RAIJIN holds its katana in both hands, so it has hands to lift you with: its left lets go of the hilt and picks you up.
Its cab is its helmet. The numbers below are in the parts' units (×3 in the world), in its torso's frame, as in
`Tools/build_mech_raijin.py` and `Game/MechBoardingRaijin.swift`.

### The cab

- **Where.** Inside the kabuto, at the top of the chest. The pilot's eyes are at (0, 1.52, −0.17), the seat's cushion
  at 1.26, and their feet go into a footwell behind the gorget, the fixed collar of plate under the chin.
- **No glass.** The face is armour. Cameras behind the eye slits feed displays that line the inside of the face, the
  cheek guards and the front of the bowl. From the seat you see their picture, which the game draws by not drawing
  the face and the bowl (and the marks hung on them) for the pilot inside. The bowl's lining stays drawn, with a
  dark bezel and a thin line of light along its front edge where the displays end.
- **Inside** (`cockpit`, `lid_in`):
  - a low desk ahead, under a glare shield with a line of light along it, with lamps, three displays (radar, attitude,
    map), dials, guarded toggles, a keypad and a RAIJIN plate;
  - the seat, with bolsters, a back in pads, a headrest, a harness and a hazard-striped pull-ring;
  - a console either side (status display and WEAPON switches on the right, engine display and DRIVE switches on the
    left), the stick on the right with a red trigger, and the throttle on the left;
  - overhead, in the bowl's lining behind your head: breakers, a dome lamp, and the striped manual release for the
    bowl ("LID").

### How it opens: a clamshell

The helmet opens in two halves. The bowl tips up and back, and the face drops forward and down.

- **The bowl** (`lid`: the kabuto's bowl, its brim and the horns' holder) is hinged at the nape, at (0, 1.66, 0.25). It
  opens 50°.
  - **Knuckles.** Three fixed knuckles (x 0, ±0.085) stand on a bracket over the shikoro's top lame, and the bowl's two
    (x ±0.0425) sit between them, with a chrome pin through all five. The shikoro (the neck guard) and the
    fukigaeshi are fixed to the torso, so only the bowl moves.
  - **Rams.** Two rams inside the cab push it open. Each sleeve is pinned to a clevis on the cab's floor beside the
    seat, at (±0.14, 1.25, 0.06), and each rod's eye to a lug under the bowl's rim, at (±0.2, 1.572, −0.1) shut. Shut,
    a ram is about 0.37 long; open, about 0.63. The sleeve and the rod are 0.35 each.
- **The face** (`face`: the skull plate with its slits, ridge and slats, and the two cheek guards) is hinged under the
  chin, on the front of the gorget, at (0, 1.29, −0.36). It drops forward 105° and hangs in front of the chest.
  - **Actuators.** There's no room under the chin for rams (the footwell is behind it, the chest below). So the hinge
    turns itself: two rotary actuators (x ±0.065) are bolted to the gorget between the face's three knuckles (x 0,
    ±0.128), with their hoses running back through the gorget and a chrome pin through all five.
  - **Why it drops.** With only the bowl open, its brim still hangs over the cab. To get someone in upright, their
    feet would have to clear the face's top (1.6) while their head stayed under the brim (about 2.05): a 0.45 gap for
    a person 0.6 tall. With the face down, they come in from the front at the height of the desk.
  - **Clearing the desk.** Below the desk's top, the face plate stops short of the desk's front (`FACE_BACK`), so it
    swings clear of the desk as it drops.
- **Latches.** Two tongues under the front of the bowl's brim (x ±0.06) hook two pins in blocks on top of the face. So
  the bowl lifts off them first (30–42% of the boarding), and the face drops after it (36–50%). Shutting goes the other
  way: the face comes up first (77–86%), then the bowl comes down and its tongues hook the pins (85–95%), locking both
  halves together.

### The hand that lifts you

- **The katana.** While it boards, RAIJIN holds the katana in its right hand alone, out low to its right with the point
  up and out (`raijinBoardHold`). The left hand comes off the hilt.
- **A wrist.** RAIJIN's fists close round a handle square to the forearm. To hold a person upright, the forearm would
  have to be level, which a knelt shoulder 4 m up can't do. So the left hand (`hand_l`: palm, guard, knuckle bar) turns
  on a wrist at the fist's middle: a fork on the end of the forearm, with a pin through the palm. It turns the hand so
  you stay upright while the forearm reaches down at you.
- **Fingers.** Four fingers (`finger_l`) each turn on the knuckle bar, and the thumb (`thumb_l`) lifts on its root.
  They open wide to take you and close round your waist, 1 m up from your feet. That keeps your eyes well above its
  fist.
- **Reaching.** It kneels, then bows deep (its hull 36° further forward, its hips 16°, and its body 0.6 m lower), and reaches out to
  the left with the arm straight. The elbow goes up and out over you. Carrying you in, the elbow goes out to the left,
  forward and up, so the forearm comes in level over the cheek and under the open bowl.

### Getting in, step by step

The whole thing takes 4.6 s of `embarkT`, which every machine shares:

| Part of 4.6 s | What happens |
|---|---|
| 0–20% | It kneels, turns toward you and bows. The katana goes out to its right, and the left hand comes off the hilt and reaches down to you, opening. You walk to the spot in front of its left shoulder. |
| 20–26% | The fingers and thumb close round your waist. |
| 27–55% | It straightens, lifting you up and across to before its face. You turn to face the way it faces. The bowl lifts off its latch pins and tips back (30–42%), and the face drops forward (36–50%). |
| 55–66% | It carries you in: over the desk with your head under the brim, then down over the seat. |
| 66–70% | It lets you go, your feet a little above the cushion. |
| 69–77% | You sit down into the seat. |
| 71–86% | The arm goes back, and the hand closes on the hilt again as the katana comes back to both hands (76–90%). |
| 77–95% | The face comes up, then the bowl comes down onto it and latches. |
| 84–100% | It stands up and turns to where you're looking. |

Taking a RAIJIN by force (`Commandeer.swift`) skips the lifting: it starts at 90%, you're in the seat, and the bowl is
already coming down, so it takes about half a second.

### From the seat

- The camera is at the eye point. The face and the bowl aren't drawn for you, so you see out over the desk's glare
  shield, which takes up the bottom of the view. The bowl lining's bezel runs overhead.
- In its resting hold, the katana's blade rises thin through the middle of the view, the way a held weapon does.
- RAIJIN's eyes (the blue in its slits) go with its face, and aren't drawn for you either.

### Getting out

Use in the seat plays all of this backward, over 0.8 of the time (3.7 s):
1. It kneels, and the katana goes out to one hand again. The hand leaves the hilt and comes in over the seat.
2. The bowl lifts off its latches and the face drops. The pilot stands up out of the seat into the hand, which closes
   round their waist.
3. It carries them out over the desk, lowers them in front of its left shoulder and lets go.
4. Played straight backward, the pilot would end up standing in the hand's spot, facing the mech. Instead they turn
   their back on it (`raijinTurnAway`, 20% to 14%) and walk 2.2 m clear, out the way the hand reached
   (`raijinWalkAway`, 15% to 2%). That is where `leavingFeet` stands them.

While it climbs out, it kneels back down at RAIJIN's own moment of rising (`boardRiseAt`), not the first mech's.

### The panel

`MechHUDStyle.raijin` (`HUDMechStyle.swift`):
- a lacquer-black backing;
- its name, armour number and corner brackets in brass;
- slot labels and ready bars in the cyan its displays and lamps glow (`INK`).

It has no stripes along the top: from the seat, they ran under the hint line like an underline.

Its own slots (`drawRaijinSlots`) take the same look, with a brass line under each icon. Red still means damage, and
the void's violet and the core's bright cyan still carry their meaning.

### The marks

The armour marks are in `Tools/build_mech_raijin_marks.py`. Each hangs on the part it moves with:

- **Mk I.** The horns are on the bowl, so they tip back with it. The sode hang on the arms and the kusazuri on the
  thighs.
- **Mk II.** The menpo is on the face, and drops with it. Its mask is only as wide as the face plate under it. It has
  no throat lames: the gorget is the throat guard, and lames on the face would grind on the gorget and on Mk III's do
  as the face drops. The haidate are on the thighs.
- **Mk III.** The kabuto is split in two:
  - `kabuto_lid` (the bigger bowl, brim, tall horns and maedate) is on the bowl;
  - `kabuto` (the shikoro and fukigaeshi) stays on the torso. The shikoro's top lame sits a little under the bowl's
    rim (1.6), so the bowl's back clears it as it tips.

  The do is on the torso. The sashimono's pole stands further back (z 0.66), so the tallest horns clear the flag by
  0.08 with the bowl open.
- **Mk IV** (on the tide) is the Mk III pieces in gilt, and clears the same way.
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
## THE SEEKER

THE SEEKER has arms (a vine-wrapped right arm with three talons round the wrist, and a fist), so it **picks you up
with its talons** and puts you in through its face. The numbers below use its own parts' units, ×3 in the world, in its
torso's frame. They match `Tools/build_mech_seeker.py` (`cab_fixed`, `hatch`, `latch_bolt`, `ram_body`, `ram_rod`) and
`Game/MechBoardingSeeker.swift`.

### The cab

The cab is the old robot's head, lodged in the top of the chest: an ellipsoid with its centre at (0, 2.1, −0.4), 0.36
up, 0.3 across and 0.29 deep. Its crown, back and sides are a fixed shell, 0.035 thick and lined inside. Its face is the
hatch.

- **Seat.** The pilot sits up at the glass, with their eyes at (0, 2.11, −0.62), about 0.035 behind its inner face
  (10 cm), like a gunner's in a nose turret. There's a pan and a back with a headrest on a spine bar, and a low
  control rail at each hip. Their legs go down a footwell (a squircle tube with
  a rubber floor at y 1.52) into the chest box below the head.
- **Collar.** Below the head, a collar ring joins the shell to the chest. The hinge is on the front of the collar.

### The hatch (its face) and its hinge

The whole face is one rigid hatch: shell plates round a curved window, gunmetal visor plates, the two goggles (whose
lenses are its red eyes), and the grille. Its chin, below the window, narrows to a jaw (`jaw_grid`): its lower
corners are fixed shell, so they don't sweep through the cab as it swings. It is **hinged at the chin**, along X at (0, 1.85, −0.645), on the front of
the collar. It **drops forward 95°**, like a jaw.

- **Why the chin.** Lying open, the hatch's inside becomes the step. The chin band inside it has a rubber tread, under
  the instrument dash, about 0.3 m deep in the world, and the talons set you down on it, the dash just past your toes.
  A hinge at the top would hang the face over the opening, which the brow and the crown vines already crowd. A side
  hinge would swing the goggles into the shoulders.
- **Knuckles.** Three fixed knuckles on the collar (at x −0.17…−0.11, ±0.025 and 0.11…0.17) alternate with two on the
  hatch (±0.035…0.1), with brackets behind them. A chrome pin runs through all five.
- **Travel.** It opens 95°. Its outer face then points down and forward, and its inner face is a dish lying almost
  level, with the tread at the bottom of the dish.

### Rams

Two hydraulic rams inside the head drive the hatch. Each sleeve is pinned to a clevis on the shell behind the pilot's
shoulders, at (±0.18, 2.0, −0.32). Each rod's eye is pinned to a lug on the hatch's inner face at (±0.15, 1.93), just
inside the window's lower corners. (They were at ±0.15; out to ±0.16 to clear the rails.)

- **Stroke.** Shut, each ram is about 0.245 long; at 95° it's about 0.38. The sleeve is 0.225 and the rod 0.24, so the
  rod is still inside the sleeve at full stroke.
- **Leverage.** The lugs sit 0.08 above the pin and 0.12 behind it (inside). Each ram pushes forward and down on its
  lug, a line that passes above the pin, so it tips the hatch over its hinge from the start. Then it lets it down and
  holds it open against its own weight.
- **Room.** The rams run beside the pilot's head, outboard of the headrest, and clear of the window's view.

### Latches

Two latch bolts slide up out of guides in the hatch's top rail (at x ±0.124) into keepers behind the brow band. They're
separate parts (`latch_bolt`), so they move on their own. Each throws 0.04. They draw back before the hatch moves and
shoot home after it shuts, so the hatch never swings with a bolt out. (A swing check of the hatch's points against
the fixed shell, from 0° to 95°, shows the bolts as its only contact. That's why they slide, and why they draw back first.)

### The talons that lift you

The right arm reaches down on its own IK (`Mech.seekerArm`). Its three talons open (−0.62 at their hinge ring) and
close on the pilot's chest from in front, under the arms, to a turn of 0.24. That puts their tips 1.0 below the wrist
ring, round a chest. The hold is checked every frame: the pilot's chest sits exactly at the talons' grip (0.00 m off)
from the grip to the release.

### Getting in, step by step

The whole thing takes the same 4.2 s of `embarkT` as the first mech (it used to be a 1.3 s climb). The kneel, the hull
turn, aiming and the hijack at 0.9 are the shared ones (`boardsByHand`):

| Part of 4.2 s | What happens |
|---|---|
| 0–20% | It kneels and bows (hull 17°, hips 5°, hips down 6% of its hip height). The arm reaches down in front of its right shoulder, and the talons open. You walk to the spot. |
| 20–27% | The talons close round your chest. |
| 25–29% | The latch bolts draw back. |
| 28–56% | The arm lifts you, up first, then across to the face, while it straightens. The hatch drops open on its rams (29–48%). |
| 50–60% | You draw your knees up, and it sets you down crouching on the tread of the open hatch. |
| 56–61% | The talons open. |
| 60–74% | You duck in under the brow and drop into the seat, feet down the footwell. |
| 64–84% | The arm swings back and the talons close into their bud. |
| 76–90% | The hatch swings up shut. The bolts shoot home at 90–94%. |
| 72–100% | It stands up and turns to where you're looking. |

### Getting out

Use in the seat plays the way in backward (the shared `startLeaving`), over 0.8 of its time, about 3.4 s. The bolts
draw back and its face drops open. You rise out of the seat, duck out under the brow and crouch on the step. The talons
close round your chest, lift you off and swing you down and out to the ground in front of its right shoulder, about
11 m from its middle. The face swings shut behind you as you go down. The talons let go, and the arm goes back to its
bud as you stand. `leavingFeet` is the shared hand-mech one: where the talons first came down for you. The way in
reads as well backward, with nothing to change. It doesn't turn its hull while you leave; you face it to look back.

### Its panel

THE SEEKER's own panel at the foot of the screen takes its cab's look (`MechHUDStyle.seeker`, `HUD.mechStyle`):
- its name in the blood red of its eyes and radar;
- pale-red labels and ready bars like its dials, including the shove's slot;
- the ember of its other dial for the armour bar and the warning above the panel;
- a near-black red backing;
- for trim, two vines twisting along the panel's top edge, one near-black and one red, thorned, drooping a way down each
  end (`HUD.drawSeekerVines` in `HUDSeeker.swift`, a `vines` colour in the style).

Damage stays the house red, which pulses; its own red is darker and still. From the seat the backing is see-through,
and the labels still read over its radar and over a bright street.

### From the seat

The camera is at the seat eye, with the shared 16° wider view. The window glass isn't drawn for the person inside, and
neither are its own eyes' flashes or their light (they sit on the goggles either side of the window, and they'd fill
the view and flood the cab red).

**The view out.** The seat was moved up to the glass so the window fills the view, as a visor does, not a porthole.
Looking ahead, nothing of the cab is in view; the brow shows only when you look up, and the sill and dash when you
look down. To get there:
- the eye went forward 0.12 (−0.5 → −0.62) and up 0.02 (2.09 → 2.11), with the seat and its controls;
- the window's top went up (T 1.30 → 1.25);
- the goggles shrank to 0.85 of their size and their sockets are shallow, so their backs don't stand into the view at
  the window's upper corners;
- the side lamp panels turn to a point a hand behind the eye, not to the eye (they'd stand edge-on, so close);
- the hip consoles' displays went; the stick and throttle sit on low rails inboard of the rams' lugs.

Measured from the seat (`--seat-views`, `seat_report.py`): the cab covered 79% of the screen ahead, 74% of its top
two-thirds and 43% of its centre. Now it covers 0%, 0% and 0%, with the dash below the frame. Looking up it's 20%
(the brow), looking down 18% (the sill), left and right 0%.

### Inside the cab

THE SEEKER's cab is the old robot's head, and the creature has grown into it. Its instruments glow the red of its eyes,
with an ember orange and a pale red for the dials, not a soldier's green. Its black vines have crept in over the ends
of the dash, down the lamp panels and over the consoles, rooted in the shell. The panels are the robot's dark iron.
The head is small, so everything sits close: the dash is under your chin, seen when you look down.

- **On the hatch, going out with it** (`hatch_dash`):
  - **The dash.** Under the window, whose foot is raised to make room (T 1.704, y 2.05). It leans back to face your
    eye, with a rubber lip along its top against the glass. It holds:
    - a radar in a narrow bezel with soft keys;
    - a pale dial and an ember dial;
    - a row of warning lamps across the top on either side;
    - three switches at each end, the left-hand one under a striped guard.
  - **Its foot.** Lying open, the dash is the edge of the step, just past the tread.
  - **The lamp panels.** One either side of the window, turned to face your eye. Each has a master caution lamp over
    four lamps, and a dial below.
- **What stays put** (`cab`):
  - **The rails.** One low at each hip, inboard of the rams' lugs, each with three switches and a knob, a vine
    run down it from the shell.
  - **The stick, on the right.** A small rubber boot and a grip, wrapped in root, with a hat switch, a button and a
    red trigger.
  - **The throttle, on the left.** Two levers in a slotted quadrant, with horn T-handles.
  - **Overhead, in the brow between the latches' keepers.** Two rows of breakers, an ember dome lamp, and the hatch's
    red manual release ("HATCH"). It bleeds the rams and draws the bolts, so the hatch falls open under its own weight.
- **The glow.** The same as the first mech's: the "glow" tags drawn by `build_mech.py`'s `glow_map`, through compact
  helpers in `build_mech_seeker.py` (`small_mfd`, `small_dial`, `small_lamp`, `small_toggle`). Its own textures are
  2048 px, so the displays are sharp.
- **Clearance.** Nothing of the dash or the consoles touches anything fixed as the hatch swings. Nothing pokes through
  the shell. The rails stand behind where the hatch's jaw passes; the only touches in its swing are at the seam
in its first 8°, where the hatch's top meets the brow.

### Upgrades and growths

- **Marks.** THE SEEKER's upgrades (its grasp Mk II–IV and the tide, its claw and fist, its armour) change only numbers:
  hold time, reach, damage, health and sealing. It has no marks script and no drawn mark armour, so no mark changes its
  shape. All five (Mk I–IV and the tide) were filmed shut and open.
- **Growths.** What does change its shape is the way its vines grow, one of four per mech id (`_v1`–`_v3` beside the
  plain parts). Every growth of the torso drops any strand that would cross the hatch's swing, the opening or the view
  (`Strands.drop_inside(hatch_clear)`). All four were filmed shut, open, from the side and from the seat.
- **Kneeling.** THE SEEKER's front and back vines (`tabard`, `cape`), its talons and a held boulder now go with its hull
  when it kneels or bows (`Game.movedPose`). Before this, the back vines stood up behind its head while it knelt.

`--seeker-cockpit-shots <dir>` films all of it. `SEEKER_SHOTS` can pick `eye`, `out`, `cab`, `pilot` or `marks`.
## ANVIL

ANVIL's cab is the glass dome on top of its hull. Its fists are plasma cannons, so like the first mech it carries a
small grab for lifting its pilot. Numbers are in its parts' units (×3 in the world), in the hull's frame, and match
`Tools/build_mech_anvil.py`, `Tools/build_mech_anvil_marks.py` and `Game/MechBoardingAnvil.swift`. Film it with
`--anvil-cockpit-shots <dir>` (add `--near-only`, `--out-only`, `--marks-only` or `--no-marks` for part of it, or
`--numbers` for the pilot's clearance from the fist without pictures).

### The cab

- **Seat.** The pilot's eyes are at (0, 1.56, −0.3), above the middle of the dome, which is a sphere of radius 0.66
  round (0, 1.12, −0.15). There is a floor at 1.05 and a sill ring round the inside. An inner lining covers the
  armoured back behind the seat. What's in the cab is under "Inside the cab", below; why the eye is that high is
  under "Seeing out".
- **What stays put.** A glazed band 24° wide runs up each side of the dome from the deck (the coaming), with a rail
  along its top that the canopy closes onto. Behind, a roll bar crosses the dome, and behind that is the armoured
  back.

### Inside the cab

Everything here is at a person's scale (1 unit = 3 m, so a hand's grip is about 0.04). It uses the first mech's
helpers (see "Inside the cab" above). The dome narrows quickly toward its front, so the desk is narrower than the
first mech's: one display on the desk, and the other two on the side consoles.

- **The instrument desk rides on the canopy** (`dash`). It hangs from the canopy's hub on one bracket, and from the
  front of each bottom rail on two more. It leans back to face your eye, with its top 16° below a level gaze, just
  under the glass. When the canopy swings up and back, the desk goes with it, out of the way in. Its power and data
  come through contacts in the hub's latch tongue, which make contact as the latch closes. On the desk:
  - a glare shield with a rubber lip;
  - a row of warning lamps, with an amber and a red master caution at either end;
  - the radar, in a bezel with soft keys;
  - four dials, a white one and an amber one either side of the radar;
  - at the left end, the canopy's two switches under hazard-striped guards: seal, and jettison;
  - at the right end, two knobs.
- **What stays put** (`cockpit`):
  - the seat, on a pedestal on two rails: split cushions between bolsters, a back in two pads, and a winged headrest
    on two posts. The shoulder straps and lap belt lie open. A striped pull-ring between the knees blows the canopy
    off and fires the seat;
  - two pedals on tread strips, on a footrest raised 0.06 off the floor;
  - a console either side at armrest height. Each has a display at its front, raised and angled at your eye so it
    sits above the game's HUD (attitude on the left, map on the right). Behind each display are switches, two knobs
    and a label;
  - on the right console, behind your hand: the plasma arming switches under guards, a red vent button and a keypad;
  - on the left console: a block of breakers;
  - the stick on the right: a rubber boot, and a grip about 12 cm long with a hat switch, a button and a red trigger;
  - the throttle on the left: two levers with T-handles in a slotted quadrant.
- **Glow.** `Tools/build_mech_anvil.py` writes the tagged faces' light (`bm.glow_map`) into the same emissive texture as
  the eyes and emitters, scaled to the first mech's brightness. Its dials use their own `_dial_model`, whose bezel is
  an open ring: in `build_mech.py`'s version, `lathe` caps the bezel's outer end, and that cap covers the glowing face.
- **Clearance.** Shut, the desk's foot is 0.064 (19 cm) above the pedals' toes, its nearest to anything that stays
  put; once the canopy is 10° open, it is 0.19 clear. It stays inside the glass (0.655 from the dome's centre, against
  0.66).

### Seeing out

The seat, its consoles and everything on them stand 0.12 (36 cm) up off the floor on risers (`CAB_LIFT`), and the
footrest 0.06 (`FOOT_LIFT`). This is the design eye point: the pilot sits high in the dome, so the sill, the
canopy's bottom rails and the desk all drop into the bottom of the view. The consoles and their displays rise with
the seat, so they stay at the same height for the pilot's arms and eye. The pilot's eye is 0.27 above the cushion (81
cm), and the canopy and its glass are still at least 0.2 (62 cm) from their eyes; shut, its bottom rails pass 0.07
from the side displays' housings.

Looking ahead, measured with `--seat-views` (the cab's pixels against the same frame without the mech):

| | whole screen | centre box (20–80%) | top two-thirds | the desk's top, across the middle third |
|---|---|---|---|---|
| before (eye at 1.44) | 33.5% | 25% | 4.4% | 39% up the screen |
| now (eye at 1.56) | 25.5% | 6.1% | 1.3% | 22% up the screen |

Looking ahead, the desk's lamp row shows just above the HUD's panel. The radar, dials and switches are under it, and
looking down shows the whole desk. The side displays stay beside the view's lower corners, at the pilot's eye
height relative to the seat as before.

### The canopy and its hinge

The canopy is the dome's front and top: everything between the two coaming rails, from the front of the sill back to
the roll bar. It is **hinged at the top of the roll bar**, at (0, 1.885, −0.04), across the mech, and it opens **150°
up and back over the top**, coming to rest lying on the armoured back.

- **Why there.** A front hinge would leave the canopy standing where the arm brings the pilot in. Side hinges would
  swing it into the rocket boxes on the shoulders. Hinged behind, it clears the whole front of the dome for the step
  in, and at 150° it sits behind the hinge (z −0.26 to 0.35), out of the way of the fist working in front of the
  cab. Even half open, nothing it carries touches the coaming, the cheeks or the shoulder collars: it is 1.27 wide and
  the cheeks start outside it.
- **A frameless bubble.** The glass is one blown piece between the two bottom rails; laminated polycarbonate needs no
  ribs at this size. So nothing crosses the pilot's view ahead: only the rails low on each side, meeting at a small hub
  in front, low in the view.
- **Frame.** The two rails meet at the hub in front. A rear bow ties them together behind and seals against the roll
  bar. A knuckle on the hinge pin carries two arms down to the bow, at x ±0.18.

### Rotary actuators

Rams can't drive a 150° swing: a ram would go over centre before 120°, and there's no room for one under a bubble.
So the hinge's fixed half on the roll bar has two **helical rotary actuators**, one in each outer hinge block (x
±0.29 to ±0.43), turning the pin directly. Hydraulic hoses run from each block down into the deck. A rotary actuator
gives the same torque all the way round, and either one alone can hold the canopy open.

### Latches

- **Front.** A tongue under the hub drops into a keeper bolted to the front of the deck, at (0, 1.0–1.075,
  −0.87 to −0.76).
- **Sides.** A tongue under each bottom rail, part way back, hooks into a latch block on the coaming.

The canopy is down and latched by 93% of the way through.

### The grab

The grab rides on the right fist's lower outer face, folded flat between the cannon's cooling coils, clear of its
armour plates.

- **Mount.** A swivel at (0.369, −0.144, −1.05) in the fist's frame.
- **Link.** A link 0.15 long hangs from the swivel to the hand's wrist pin, with a small ram.
- **Hand.** A padded palm with a striped back. Two fingers and a thumb wrap round the pilot's chest from behind.
- **How it hangs.** Swung down, it hangs plumb from the swivel whichever way the fist faces, so the arm only has to
  put the swivel in the right place.
- **No new joints in the arm.** The arm reaches with what it already has: the shoulder's ball and the elbow. The
  whole arm also swings round the line from its shoulder to the swivel (which leaves the swivel where it is). That
  turns the fist so the face the grab hangs from points down and a little toward the hull. The fist then rides above
  the pilot and out past them, and they step back into the cab away from it. Their body stays clear of the fist the whole
  way: about 0.4 m for most of the lift, and 0.17 m at closest, held at the sill. Stepping in, they duck under it.
- **Stowed.** It folds back flat on the face, fingers closed.

### Getting in, step by step

The whole thing takes 4.2 s of `embarkT`, the same moments as the first mech:

| Part of 4.2 s | What happens |
|---|---|
| 0–20% | It kneels, turns toward you and bows: hull about 22°, hips 6°, hips down 0.76 m. The right arm reaches out ahead of its right shoulder. The grab swings off the fist and hangs, opens (6–16%), and comes down onto you from 1.5 m above. You walk to the spot, about 6.7 m in front of its middle. |
| 20–27% | The fingers close round your chest. |
| 24–50% | The canopy swings up and back on its actuators. |
| 28–56% | It straightens as the arm lifts you, up first and then across to the front of the dome. You end up held over the sill at its right, 8 m up. |
| 56–61% | The fingers open. |
| 60–74% | You step down over the sill into the cab, ducking under the fist, and sit down into the seat. |
| 61–70% | The arm backs the fist up and away (2 m up and 2.2 m out). |
| 70–88% | The arm swings home. The grab folds back onto the fist by 78%. |
| 76–93% | The canopy comes down and latches. |
| 72–100% | It stands up and turns to where you're looking. |

A hijack (`Commandeer.swift`) starts at 90%, so it takes 0.42 s, as before.

### Getting out

Use in the seat plays the table above backward over 3.4 s (`Mech.leaveTimeScale`):
- its hull stays facing as it is while it kneels and bows, and the canopy swings up;
- the arm comes out from home and down from above and in front;
- you stand up out of the seat and step up onto the sill, ducking under the fist as it settles beside you;
- the fingers close round your chest, and it lifts you out and down to the ground in front of its right shoulder;
- the fingers open, and the grab rises away and folds back onto the fist.

You stand where it set you down: about 4.5 m ahead of it and 5.6 m from its middle (`leavingFeet`, the hand-mech case,
at the first moment of the way in). Being let down is as clear of the fist as being lifted in, since it is the same
path. Nothing needed changing for it to read right backward. The walk to where the grab comes down is left out (there
is nowhere to walk back to), so you are let down where you stand.

### The panel from the seat

`MechHUDStyle.anvil` (`HUDMechStyle.swift`) takes its colours from the cab and the ANVIL's own glow:
- a warm charcoal backing, like its plates;
- its name and lit labels in the amber of its eyes and its desk's caution lamps;
- the armour bar in the amber of the desk's lower dials;
- the ready bars in the electric blue of its plasma emitters;
- corner brackets in its oxide-red livery.

It has no stripes along the top, because the shared trim puts them right under the hint line. Beside the crosshair, the
heat gauge runs from emitter blue through amber to red, and the rocket pips are amber, with labels to match.

### Marks

The upgrades hang on the hull and arms as before. What changed for the cab:

- **Mk 0.** No change: no armour on the cab.
- **Mk I.** The brow over the eyes (on every mark from here) now stops at 1.06, not 1.09, under the canopy's hub,
  which lifts off it.
- **Mk II.** The roll cage moved onto the canopy (`canopy_2`). It swings up and over with it: two hoops and a spine
  down the crown. The hoops end above the bottom rails, inside the cheeks (x ±0.54), so they pass between the collar
  plates. They start at 1.2 rad from the front (70° up from the pilot's eyes), above and behind their head even when
  they look up. Behind the hinge, the spine carries on down the armoured back, on the hull.
- **Mk III.** Three hoops, and the crest split in two: one blade on the canopy's spine, one on the back's. The
  collar plates stay at x ±0.7; the canopy (±0.63) swings between them.
- **Mk IV / the tide.** As Mk III, with a taller crest.

Every mark clears the canopy, the hinge and the grab, shut, open and at every angle between: the whole sweep was
checked against the hull's fixed parts and the marks in 10° steps. From the seat, nothing any mark carries is in the
view ahead or looking up.
`--seeker-cockpit-shots <dir>` films all of it. `SEEKER_SHOTS` can pick `eye`, `out`, `cab`, `pilot` or `marks`, and
`leave` for the way out or `seat` for the hatch shutting seen from the seat (only when asked for).
