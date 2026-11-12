# Austin wall art — brief

Pictures for the city's walls: big **murals** on the sides of buildings, **gig posters** pasted by bars and venues,
**billboards** above the streets, and picture **signs** over shop doors. Players see them while running and fighting,
from 10 to 50 metres away, so every picture needs one big, clear subject, strong shapes and bold colour. Fine detail
is wasted. The feel is Austin: live music, hot sun, bats over the river, Hill Country, food trucks, Tex-Mex, warm
weird fun. Everything is original: nothing copied from real murals, brands, people or emblems, and no text at all.

All pictures are **full-bleed**: the artwork fills the whole frame edge to edge, flat-on, with no border or frame and
no photo of a wall around it.

## Step 1 — style anchor (3 candidates) → then STOP

The same subject in three different styles:

| File | Prompt |
|---|---|
| `out/anchor_A.png` | A wide street mural, bold flat colours like a screen print: a cloud of bats pouring out from under a long concrete river bridge at sunset, a huge orange sun, violet and pink sky, the river reflecting it. Simple graphic shapes, thick clean outlines, limited palette of about six colours. Full-bleed artwork filling the entire frame edge to edge, seen flat-on, no text, no letters, no numbers, no logos, no signature, no border, no frame. |
| `out/anchor_B.png` | A wide hand-painted street mural with visible brush strokes and spray-paint texture: a cloud of bats pouring out from under a long concrete river bridge at sunset, a huge orange sun, violet and pink sky, the river reflecting it. Loose, lively, saturated colour. Full-bleed artwork filling the entire frame edge to edge, seen flat-on, no text, no letters, no numbers, no logos, no signature, no border, no frame. |
| `out/anchor_C.png` | A wide retro 1970s travel-poster style mural with sunburst rays and smooth gradients: a cloud of bats pouring out from under a long concrete river bridge at sunset, a huge orange sun, violet and pink sky, the river reflecting it. Warm vintage palette, slightly grainy print texture. Full-bleed artwork filling the entire frame edge to edge, seen flat-on, no text, no letters, no numbers, no logos, no signature, no border, no frame. |

**STOP.** The human picks one. It is copied to `reference/style_anchor.png`.

## Step 2 — pilot (only after `reference/style_anchor.png` exists) → then STOP

Attach `reference/style_anchor.png` to every prompt from here on and begin every prompt with, word for word:

> Using the exact same art style, colour palette, brushwork and level of detail as the reference image — a full-bleed
> artwork filling the entire frame edge to edge, seen flat-on, one big clear subject with bold shapes that read from far
> away, no text, no letters, no numbers, no logos, no signature, no border, no frame —

then the subject from the tables below. Make these ten first, in this order:

`murals/mural_01_bats_bridge.png`, `murals/mural_02_guitar_sun.png`, `murals/mural_03_bluebonnets.png`,
`murals/mural_04_grackles.png`, `posters/poster_01_lightning_guitar.png`, `posters/poster_02_starry_microphone.png`,
`billboards/billboard_01_iced_tea.png`, `billboards/billboard_02_burger.png`, `signs/sign_01_coffee.png`,
`signs/sign_02_taco.png`

**STOP.** The human looks at the pilot before the rest.

## Step 3 — the rest of the set, in table order

### Murals — `out/murals/`, wide 16:9

| File | Subject (after the preface) |
|---|---|
| `mural_01_bats_bridge.png` | a wide mural: a cloud of bats pouring out from under a long concrete river bridge at sunset, huge orange sun, the river reflecting it |
| `mural_02_guitar_sun.png` | a wide mural: a giant acoustic guitar standing upright like a monument against an enormous setting sun, rays fanning out across the sky |
| `mural_03_bluebonnets.png` | a wide mural: a sweeping field of blue wildflowers (bluebonnets) rolling to the horizon under a big sky with a few puffy clouds |
| `mural_04_grackles.png` | a wide mural: three glossy black birds with a blue-purple sheen (grackles) perched on a power line, bright turquoise sky behind |
| `mural_05_armadillo.png` | a wide mural: a cheerful cartoon armadillo wearing a cowboy hat, standing in dry grass beside a prickly pear cactus |
| `mural_06_spring_pool.png` | a wide mural: swimmers floating in a clear turquoise spring-fed pool, big green trees round it, sunlight dappling the water |
| `mural_07_hill_country.png` | a wide mural: a two-lane road winding over rolling green hills dotted with round live oak trees, under a sunset sky |
| `mural_08_food_trucks.png` | a wide mural: a row of brightly painted food trucks under strings of lights at dusk, a few small people in silhouette |
| `mural_09_longhorn.png` | a wide mural: the head of a longhorn steer seen front-on, enormous curved horns spanning the width, a bold geometric pattern behind |
| `mural_10_kayaks.png` | a wide mural: kayaks and paddleboards on a calm lake in morning light, a simple city skyline silhouette far behind |
| `mural_11_jalapenos.png` | a wide pop-art food mural: giant green jalapeño peppers and a taco, bright red background, comic-style dots |
| `mural_12_prickly_pear_moon.png` | a wide mural: a prickly pear cactus with pink fruit under an enormous full moon, deep blue desert night |
| `mural_13_hummingbird.png` | a wide mural: a huge hummingbird hovering by bright red and orange trumpet flowers |
| `mural_14_vinyl_record.png` | a wide mural: a spinning vinyl record bursting into colourful waves of sound and musical notes |
| `mural_15_pink_dome.png` | a wide mural: a stately pink stone dome of a government building, simplified into bold shapes against a stylized striped sky |
| `mural_16_boots_flowers.png` | a wide mural: a pair of decorated cowboy boots with wildflowers growing out of them |
| `mural_17_skyline_river.png` | a wide mural: an abstract city skyline of geometric towers reflected in a river at sunset |
| `mural_18_monarchs.png` | a wide mural: orange monarch butterflies flying in a swirl over a meadow of wildflowers |
| `mural_19_flower_bicycle.png` | a wide mural: an old bicycle covered in flowers leaning against a picket fence |
| `mural_20_tile_pattern.png` | a wide mural: a bold abstract pattern of zigzags, suns and circles in turquoise, orange and pink, inspired by Mexican tiles |

### Posters — `out/posters/`, tall 2:3 (portrait)

| File | Subject (after the preface) |
|---|---|
| `poster_01_lightning_guitar.png` | a tall gig poster: an electric guitar struck by lightning |
| `poster_02_starry_microphone.png` | a tall gig poster: an old-fashioned microphone in a spotlight, surrounded by stars |
| `poster_03_neon_drums.png` | a tall gig poster: a drum kit glowing in neon colours on a dark background |
| `poster_04_fiddle.png` | a tall gig poster: a fiddle and bow crossed over a golden wheat field |
| `poster_05_saxophone.png` | a tall gig poster: a saxophone with swirling smoke curling out of its bell |
| `poster_06_flower_skull.png` | a tall gig poster: a friendly decorated sugar skull covered in bright flowers |
| `poster_07_desert_rocket.png` | a tall gig poster: a retro rocket ship blasting off over a desert mesa |
| `poster_08_octopus_band.png` | a tall gig poster: an octopus playing a guitar, a trumpet and drums at once |
| `poster_09_two_step.png` | a tall gig poster: two dancers in silhouette doing a country two-step |
| `poster_10_accordion.png` | a tall gig poster: an accordion wrapped in red roses |
| `poster_11_melting_tape.png` | a tall gig poster: a cassette tape melting in the hot sun |
| `poster_12_neon_cactus.png` | a tall gig poster: a cactus drawn in glowing neon lines on black |
| `poster_13_hot_sauce.png` | a tall gig poster: an unlabeled hot sauce bottle wrapped in flames |
| `poster_14_bat_headphones.png` | a tall gig poster: a cute bat wearing big headphones |

### Billboards — `out/billboards/`, wide 16:9 (keep the subject in the middle band: they'll be cropped to 3:1)

| File | Subject (after the preface) |
|---|---|
| `billboard_01_iced_tea.png` | a billboard: a tall glass of iced tea with lemon and ice, on a sunny yellow background |
| `billboard_02_burger.png` | a billboard: a giant juicy burger, on a red background |
| `billboard_03_sunglasses.png` | a billboard: a pair of sunglasses reflecting a beach and sea |
| `billboard_04_pickup.png` | a billboard: a plain unbadged pickup truck driving down an empty desert highway |
| `billboard_05_soda_splash.png` | a billboard: an unlabeled glass soda bottle bursting with splashing fizz |
| `billboard_06_balloon.png` | a billboard: a striped hot air balloon floating over green hills |
| `billboard_07_running_shoe.png` | a billboard: a plain unbranded running shoe in mid-stride with speed lines |
| `billboard_08_watermelon.png` | a billboard: a big slice of watermelon on a bright teal background |

### Signs — `out/signs/`, square 1:1 (a single emblem filling the frame, on a solid coloured background)

| File | Subject (after the preface) |
|---|---|
| `sign_01_coffee.png` | a shop sign emblem: a steaming coffee cup |
| `sign_02_taco.png` | a shop sign emblem: a taco |
| `sign_03_guitar.png` | a shop sign emblem: an electric guitar |
| `sign_04_boot.png` | a shop sign emblem: a cowboy boot |
| `sign_05_beer.png` | a shop sign emblem: a foaming mug of beer |
| `sign_06_barber.png` | a shop sign emblem: scissors and a comb |
| `sign_07_book.png` | a shop sign emblem: an open book |
| `sign_08_record.png` | a shop sign emblem: a vinyl record |
| `sign_09_ice_cream.png` | a shop sign emblem: an ice cream cone |
| `sign_10_pizza.png` | a shop sign emblem: a slice of pizza |
| `sign_11_donut.png` | a shop sign emblem: a donut with sprinkles |
| `sign_12_bicycle.png` | a shop sign emblem: a bicycle |
| `sign_13_tools.png` | a shop sign emblem: a wrench and a hammer crossed |
| `sign_14_flowers.png` | a shop sign emblem: a bouquet of flowers |
| `sign_15_shirt.png` | a shop sign emblem: a shirt on a hanger |
| `sign_16_plant.png` | a shop sign emblem: a potted green plant |

## Done

Write `out/DONE.md` listing every file and which attempt you think is best. Don't resize, crop, recolour or edit the
images yourself. If you hit a daily limit, note where you stopped in `out/PROGRESS.md`.
