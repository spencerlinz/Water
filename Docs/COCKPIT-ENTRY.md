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

`--seeker-cockpit-shots <dir>` films all of it. `SEEKER_SHOTS` can pick `eye`, `out`, `cab`, `pilot` or `marks`, and
`leave` for the way out or `seat` for the hatch shutting seen from the seat (only when asked for).
