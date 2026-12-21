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
  its arms are guns. ANVIL (below), the cleric, RAIJIN, THE SEEKER and PHASM are this kind. Each needs a cab and visor
  of its own first.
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
