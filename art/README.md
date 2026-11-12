# Art for Slipstream — instructions for an image-generating agent

You are making pictures for **Slipstream**, a fast, colourful battle royale game set in a stylized version of Austin,
Texas. The pictures go onto walls, billboards and shop fronts in the game's city, seen by players running past and
fighting: they must read from 10 to 50 metres away. Each subfolder here is one art job with its own `BRIEF.md`. The
human will tell you which job to work on.

## Rules (read first)

1. **Only write inside `/Users/spencerlinz/Xcode Projects/Slipstream/art/`.** Never create, edit, move or delete
   anything outside it — the rest of this folder is the game's source code.
2. Put every generated image in the job's `out/` folder (or the subfolder the brief names), using the **exact
   filename** the brief gives. Extra attempts get a suffix: `<name>_v2.png`, `_v3`, …
3. PNG (or high-quality JPG), at least **1024 px** on the long side.
4. Unlike most art jobs: these pictures are **full-bleed**. The picture fills the whole frame, edge to edge, like a
   painted wall or a printed poster. No white background, no border, no frame, no drop shadow, no photo of a wall:
   just the artwork itself, flat-on.
5. **No text anywhere**: no letters, numbers, words, signatures, logos or watermarks, not even made-up ones. Signs and
   posters are told by pictures alone.
6. **Nothing real**: no real brands or logos, no real people or celebrities, no copies of real artworks or of Austin's
   well-known murals, no sports team or university emblems. Original pictures in the spirit of the place.
7. After each image, append one line to the job's `out/LOG.md`: `filename | prompt you used | anything notable`.
8. When a brief says **STOP**, stop and wait for the human to choose before continuing.
