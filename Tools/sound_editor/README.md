# Sound editor

Every sound in Water, by category, to play, loop, turn up or down and pitch higher or lower, and to swap for a new one
made by AI.

```
Tools/sound_editor/open.sh
```

It exports every sound from this checkout's last build (`./build.sh`; `Slipstream --sound-export`, about 3 seconds) into
`build/sound-editor/export`, serves the editor at http://127.0.0.1:8737 and opens it. Ctrl-C stops it.

- **Volume and pitch** apply live while a sound plays. **Save to game** writes `Assets/audio/tweaks.json`, which the
  game applies to every take and distance band of each sound when it starts: commit it, and the next build has them.
  `--sound-tweak-test` checks the game does. 100% and 0 semitones is the sound as made. Pitch works like tape speed, so
  higher is also shorter.
- **Loop** plays a looping sound (rain, wind, the cockpit's hum) seamlessly, and anything else over and over, a fresh
  take each time, as the game does. **As made** plays it with no volume or pitch change. The take menu picks a take or
  how it sounds from far off.
- **New with AI** (once `setup_generator.sh` has run): describe the sound, generate a few takes, play them beside the
  current one with the row's volume and pitch, tick the good ones and **Use** them. They go into `Assets/audio/sfx` as
  `<sound>.<take>.caf`, matched to the old sound's loudness (a loop is crossfaded into itself), and are listed with their
  prompt in `Assets/audio/sfx/generated.json`. The old files are kept in `build/sound-editor/backup` until **Restore the
  original sound**, and git still has them. They take effect in the next build.
  The guns heard from others, and the mechs' sounds, are made only close up: the game makes how they sound far off from
  that. A mech's footsteps need 6 takes (three for each foot). ANVIL's own plasma is made from "plasma" and has none of
  its own.

### Prompting it

- **Whole seconds only** (1, 2, 3…): asked for a fraction of a second, the model makes full-scale noise. The editor and
  the generator round up to a whole second and cut the take to length.
- **Ask for one**: "giant robot footstep, one heavy metal stomp" or "single 9mm pistol gunshot" gives one clean hit;
  "footsteps" gives several. "hydraulics" turns a footstep into a steady machine drone.
- The model puts a short sound anywhere in its clip: swapping in cuts the silence before it, so it plays at once.

`autoswap.py` swaps many sounds at once from a plan of prompts, picking each sound's takes by measurement (cutting
out the one strongest hit, then comparing its frequency balance and length with the old sound's). Its swaps are marked
"by Claude": **Claude's swaps** in the editor lists them to review by ear.

## The AI generator

`setup_generator.sh` installs Stability AI's **Stable Audio 3 Small SFX** to run on this Mac, all of it outside the repo
in `~/Library/Application Support/Slipstream/sfx-gen`: its code, a Python 3.11 venv (PyTorch and friends, about 1 GB),
and the model (about 2.3 GB, plus its T5Gemma text encoder) in the Hugging Face cache. The model is gated: accept its
terms on https://huggingface.co/stabilityai/stable-audio-3-small-sfx first and sign in when the script asks.

Licence: the Stability AI Community License (free for individuals and businesses under $1M a year in revenue; you own
the sounds it makes and may use them in the game) and the Gemma Terms of Use for the text encoder. The model itself is
never shipped with the game.

Running `Tools/sfx/make.py` again writes its own files over any of the same names: swap those sounds again afterwards
(their prompts are in `generated.json`).
