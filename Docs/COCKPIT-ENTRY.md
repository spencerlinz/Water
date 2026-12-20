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
