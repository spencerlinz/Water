// Types shared between Swift and the Metal shaders.
#pragma once
#include <simd/simd.h>

#define MAX_DYNAMIC_LIGHTS 6
// The street lights nearest the eye that light the city at night (Game/Weather.swift, `Renderer.cityLamps`).
#define CITY_LAMPS 24
#define TORCHES 4
// Every light of the city's night, and the grid that says which reach where (Engine/NightLights.swift, Shaders/Gfx/Night.msl).
// Buffers named by their address on the GPU, so that any shader handed the frame's uniforms can light by them.
#ifdef __METAL_VERSION__
#define NIGHT_LIST(T) constant T *
#else
#define NIGHT_LIST(T) uint64_t
#endif
#define NIGHT_WALLS 128
#define HAIR_SEGMENTS 6

typedef struct {
    float px, py, pz;
    float nx, ny, nz;
    float u, v;
    float lr, lg, lb; // baked lamp light
    float ao;         // baked sky visibility
} Vertex;

typedef struct {
    float j0, j1, j2, j3;
    float w0, w1, w2, w3;
} SkinVertex;

typedef struct {
    float px, py, pz;
    float u, v;
    float mode; // 0 radial mask, 1 streak mask, 2 textured, 3 solid, 4 a hex wall's honeycomb (uv in metres)
    float r, g, b, a; // premultiplied; a == 0 is purely additive
} ParticleVertex;

typedef struct {
    float x, y;
    float u, v;
    float r, g, b, a;
} UIVertex;

// Mech Royale (Game/HexRoyale.swift), what the bombers have brought down: x, y the board's middle (world x, z), z its
// hexes' size (centre to corner), w 1 if they have begun on any hex. By each hex's slot (its axial place on the board,
// (q + 2) * 5 + (r + 2), 25 in all): when they began on it (`time`'s clock, or -1 if they haven't), and the lowest
// ground in it, which its ruins sink toward. `time.x` is the frame's time. The frame's uniforms carry it, and the
// shadow passes get it on its own (vertex buffer 9).
typedef struct {
    vector_float4 board;
    vector_float4 struck[7];
    vector_float4 base[7];
    vector_float4 time;
} HexRuinUniforms;

// One light of the night: a street lamp, a shop's window, a car's headlights, a signal.
typedef struct {
    vector_float4 pos;     // xyz where; w how far it reaches, metres
    vector_float4 color;   // rgb how bright; w how much of it is on now, 0..1
    vector_float4 dir;     // xyz the way it shines; w the cosine of its edge
    vector_float4 shape;   // x the cosine inside which it is whole; y the share that goes every other way; z its row in
                           // `nightWalls`, or -1; w how soft it is close up, square metres
    vector_float4 look;    // x the ground under it (well below that, nothing of it); y its kind (`NightLights.Kind`); z a
                           // signal's state (0 red, 1 yellow, 2 green), else a number of its own; w its lens's radius
} NightLightGPU;

// The insides of buildings (Engine/InteriorField.swift, read by Shaders/Gfx/Interiors.msl): what a point in a room needs to
// know to be lit and finished as part of it. Heights and widths in metres; "local" is a along the building, b across it.
typedef struct {
    vector_float4 inner;    // the floor inside the outer walls: x0, z0, x1, z1
    vector_float4 height;   // the ground floor, floor to floor, the top of the top floor's ceiling slab, storeys
    vector_float4 window;   // spacing, width, sill, head
    vector_float4 divider;  // the wall down the middle, local: its b, where it starts and ends, 1 if there is one
    vector_float4 stairs;   // the stairwell, local: a0, a1, b0, b1 (a1 < a0 without one)
    vector_float4 flight;   // a flight: where it starts along a, how long a tread, how high a step, 1 if against the b1 wall
    vector_float4 doors;    // each wall's door (north, south, west, east): where along it, -1e6 for none
    vector_float4 rows;     // windows either side of the middle one, in the north and south walls, then west and east (-1: no
                            // windows); how much of the building has come down; how many floors have windows
    vector_uint4 info;      // its first floor's place in the list; its dice; 1 if a runs along x; unused
} RoomBuilding;

typedef struct {
    uint32_t cells;         // its first cell
    uint32_t grid;          // cells along a, and across b << 16
    uint32_t lamps;         // lamps along a, across b << 8, and which are on << 16: by day in the first half (b under the
                            // divider's) and the second, then by night (a bit each)
    uint32_t kind;          // `RoomKind`
} RoomFloor;

// About a square metre of a floor. Square roots, 0..255: how much of the light outside comes in to it by the windows of
// each wall; what comes back off the room; the lamps of each half of the floor; and the sky down the stairwell.
typedef struct { uint8_t north, south, west, east, bounce, lampsA, lampsB, well; } RoomCell;
// The buildings over a square of the map, each one's place in the list and 1, 0 for none.
typedef struct { uint16_t a, b, c, d; } RoomSquare;

#ifdef __METAL_VERSION__
#define ROOM_LIST(T) device const T *
#define ROOM_PICTURES metal::texture2d_array<float>
#else
#define ROOM_LIST(T) uint64_t
#define ROOM_PICTURES uint64_t
#endif

typedef struct {
    matrix_float4x4 viewProj;
    matrix_float4x4 view;
    matrix_float4x4 invViewProj;
    matrix_float4x4 shadow[2];
    matrix_float4x4 vmShadow;   // the first-person gun and arms' own shadow map, from the sun
    vector_float4 lightPos[MAX_DYNAMIC_LIGHTS];   // xyz, radius
    vector_float4 lightColor[MAX_DYNAMIC_LIGHTS];
    vector_float3 cameraPos;
    vector_float3 sunDir;
    vector_float3 sunColor;
    vector_float3 fogColor;
    float time;
    float ambient;
    float fogDensity;
    int lightCount;
    // x: the distance from the eye where the wide shadow cascade takes over from the close one; y, z: how far each
    // cascade pushes a point out along its normal before looking it up; w: unused.
    vector_float4 shadowParams;
    // How much nearer the sun a surface must be than the shadow map says, per cascade, in the map's depth units.
    vector_float2 shadowDepthBias;
    // Height fog for big maps: x density at sea level, y how fast it thins with height (per metre), z: 1 if used.
    vector_float4 heightFog;
    // Mech Royale: what the bombers have brought down (`HexRuinUniforms`).
    HexRuinUniforms hexRuin;
    // The weather (Game/Weather.swift): x how wet everything out in the open is, y how hard it rains, z how much of the
    // city's own light is on (windows from a little, street lights from a half), w lightning this frame (0..1).
    vector_float4 weather;
    // The lit street lights nearest the eye, for the night: xyz the lamp, w how far its light reaches; rgb its colour.
    // `lampInfo.x` is how many.
    vector_float4 lampPos[CITY_LAMPS];
    vector_float4 lampColor[CITY_LAMPS];
    vector_float4 lampInfo;
    // Gun lights (Game/Attachments.swift), nearest the eye first: a cone with no shadow. torchPos: xyz the lens, w how far
    // it reaches; torchDir: xyz where it points, w the cosine of the cone's edge; torchColor: rgb, w the cosine inside
    // which it is at full strength. `torchInfo.x` is how many.
    vector_float4 torchPos[TORCHES];
    vector_float4 torchDir[TORCHES];
    vector_float4 torchColor[TORCHES];
    vector_float4 torchInfo;
    // The graphics slider's step in x, 0 (faster) to 4 (the full picture): shaders skip their costliest work under a step
    // (`GraphicsQuality.swift`). y, z, w: unused.
    vector_float4 gfx;
    // Light (Engine/LightField.swift, Shaders/Gfx/Light*.msl). The middle shadow cascade (the shadow map's slice 2, drawn
    // at the top two steps): its matrix, and x how far from the eye it serves, y its push along the normal, z its depth
    // bias, w 1 if there is one.
    matrix_float4x4 shadowMid;
    vector_float4 shadowMidParams;
    // The sky's light by direction, and what the ground gives back of it (`skyLight`): nine harmonics folded into seven.
    vector_float4 skySH[7];
    // Sunlight off open ground, as a radiance; w how much of what is round a point is taken to be sunlit where it isn't known.
    vector_float4 groundSun;
    // The volume of sunlight off what is round the eye (`bounceAt`): its middle, w 1 if there is one; half its size, w the
    // size of a cell. And x, y the picture's size in pixels.
    vector_float4 bounceBox;
    vector_float4 bounceSize;
    vector_float4 lightInfo;
#ifdef __METAL_VERSION__
    metal::texture3d<float> bounceWay;
    metal::texture3d<float> bounceTint;
    metal::texture3d<float> skyOpen;
#else
    uint64_t bounceWay;
    uint64_t bounceTint;
    uint64_t skyOpen;
#endif
    // The sky and the air (Engine/SkyDome.swift, Shaders/Gfx/Haze.msl). skySun: xyz toward the sun (by night the moon) as
    // it stands in the sky, whatever lightning does to `sunDir`; w how bright its disc is. skyDisc: rgb the disc's colour,
    // w 1 for a moon.
    vector_float4 skySun;
    vector_float4 skyDisc;
    // The light the haze gives: hazeAway rgb looking away from the sun, w how much sooner blue is lost than red; hazeSun rgb
    // what is added toward the sun, w how tightly round it.
    vector_float4 hazeAway;
    vector_float4 hazeSun;
    // The clouds over the land: x, z how far the wind has carried them (metres), y the height of their bases, w how much of
    // the sun one takes (0: none do); cloudCover x where the noise turns to cloud, y how softly, z its size (metres), w seed.
    vector_float4 cloudWind;
    vector_float4 cloudCover;
    // The city's night (`NightLights.swift`): every light; for each square of the grid where its list starts and how many
    // are in it (start << 8 | count); the lists; and how far each light gets, 128 ways round it, before a wall.
    NIGHT_LIST(NightLightGPU) nightLights;
    NIGHT_LIST(uint) nightCells;
    NIGHT_LIST(ushort) nightIndex;
    NIGHT_LIST(ushort) nightWalls;
    vector_float4 nightGrid;   // x, y its corner (world x, z), z 1 / a square's side, w squares a side (0: no grid)
    vector_float4 nightInfo;   // x how much of the street lights is on, y of the rest (windows, signs, cars), z how much
                               // light the air scatters, w the most lights a point is lit by
    vector_float4 nightArt;    // the wall art lit from behind (signs), first to last, and from below (billboards)
    // The insides of buildings (Shaders/Gfx/Interiors.msl): x how many squares of the map across, 0 for none; y one over a
    // square's size; z the map's corner; w unused.
    vector_float4 rooms;
    ROOM_LIST(RoomSquare) roomSquares;
    ROOM_LIST(RoomBuilding) roomBuildings;
    ROOM_LIST(RoomFloor) roomFloors;
    ROOM_LIST(RoomCell) roomCells;
    ROOM_PICTURES roomColour;   // the finishes (Assets/textures/rooms), and their slope and roughness
    ROOM_PICTURES roomRelief;
} FrameUniforms;

// What works out that volume (Shaders/Gfx/LightBounce.msl).
typedef struct {
    matrix_float4x4 wide;     // the wide shadow cascade
    vector_float4 centre;     // the middle of the small picture of what is sunlit; w the volume's cell, metres
    vector_float4 side;       // across that picture; w metres to a texel of it
    vector_float4 up;         // up it; w how far to the side the lie of a surface is told from, metres
    vector_float4 sunDir;     // w turns the taps from one time to the next
    vector_int4 cell;         // the volume's lowest cell; w which eighth of it is worked out this frame
    matrix_float4x4 overhead; // what stands round the eye, seen from straight above
    vector_float4 city;       // x 1 on a streamed map (the ground's own colours), z how much of the last answer is kept
} BounceUniforms;

// Ambient occlusion and contact shadows over the finished scene (Shaders/Gfx/LightPass.msl).
typedef struct {
    vector_float4 lens;       // x the near plane, y and z the projection's scale across and up
    vector_float4 size;       // the picture's size in pixels, and one over it
    vector_float4 sun;        // toward the sun as the eye sees it; w how strong contact shadows are
    vector_float4 look;       // x slices, y steps, z how far occlusion reaches (m), w how strong it is
} LightPassUniforms;

// What a sky is made from (Shaders/Gfx/SkyBake.msl), once when a match's light is set and then a tile at a time as the
// clouds drift.
typedef struct {
    vector_float4 sunDir;       // xyz toward the sun or moon, w the ground's albedo
    vector_float4 sunLight;     // rgb its light above the air, w unused
    vector_float4 air;          // x Rayleigh, y Mie, z how forward the Mie scatters, w ozone: 1 for a clean day's
    vector_float4 airGlow;      // rgb the air's own light at night, w unused
    vector_float4 cityGlow;     // rgb the city's light on the haze from below, w how fast it falls going up the sky
    vector_float4 layer;        // the clouds: x their base and y their top (metres), z how thick (per metre), w 0 a sheet to 1 heaps
    vector_float4 cover;        // as FrameUniforms.cloudCover
    vector_float4 shape;        // x metres to a repeat of the billows, y of the fine detail, z how much that eats, w cirrus
    vector_float4 origin;       // xz where it is seen from (metres), with the wind's drift taken off; y how far they have changed; w how much
                                // brighter the dome is than the sky seen (0 as it is)
    vector_float4 cloudSky;     // rgb the sky's light on their tops, w how fast it is lost going down into them
    vector_float4 cloudGround;  // rgb the light on their undersides, w how much of the sun's light they pass about inside
    vector_float4 hazeAway;     // as FrameUniforms
    vector_float4 hazeSun;
    vector_float4 far;          // x how much of a cloud's light the air takes per metre, y curl of the cirrus, z how far to the clear sky's instead, w a mackerel sky
    vector_uint4 tile;          // x, y the corner of the tile being made, z texels across the whole, w steps along a ray
    vector_float4 overhead;     // rgb what the dome is straight up, which lights the level ground; w how far it goes over to that
} SkyBakeParams;

// What the sky's own pass is given besides (`sky_fs`): the two pictures of the clouds, each made a while ago from a place a
// way off, and how far it has gone from the one to the other.
typedef struct {
    vector_float4 shiftA;       // xz how far the eye has gone from where picture A was made, the drift taken off; y the clouds' height
    vector_float4 shiftB;
    vector_float4 look;         // x how much of B, y stars, z the far land's height (metres), w 1 where there is far land
    vector_float4 hills;        // x how high the far hills are (metres), yz the map's middle, w how far from it the land drawn ends
    vector_float4 glow;         // rgb the light of far towns at night, w how deep the haze is looking straight up through it
} SkyDrawUniforms;

// What the passes that draw light in the air need besides the frame's (Shaders/Gfx/NightAir.msl).
typedef struct {
    vector_float4 size;     // the picture's width and height, and one over them
    vector_float4 lens;     // x the near plane, y half the picture's height over the tangent of half its field, z how much the
                            // air scatters, w how large the haloes are
    vector_float4 forward;  // xyz the way the eye looks; w rain, 0..1
} NightAirUniforms;

// ---------------------------------------------------------------- streamed world (WorldStream)

// A vertex of a streamed chunk of the big map. Positions are in world metres. `u, v` are metres too: the material's
// scale is applied in the shader, and on a facade face they are the distance from the middle of the wall and the
// height above its foot, which the window pattern is worked out from.
typedef struct {
    float px, py, pz;
    float nx, ny, nz;
    float u, v;
    float ao;            // sky visibility, 0..1
    uint32_t info;       // material | tint << 8 | facade << 16 | which of its chunk's street lights it is of << 24 (0 none)
    float fw, fh;        // facade: half the wall's width and the wall's height, metres (fw -1: a street light's lamp)
} CityVertex;

// A street light that isn't standing as it was built (GameStreetLights.swift): how the shaders bend it from there.
typedef struct {
    vector_float4 foot;  // xyz where it gives, as built; w the length of pole that bends, metres
    vector_float4 at;    // xyz where that is now; w how far over it leans, radians (0: as built)
    vector_float4 way;   // xy the way it leans, across (x and z); zw cosine and sine of how far it has turned about itself
    vector_float4 look;  // x 1 with its lamp out, y what its lamp's glass then looks like (a vertex's info)
} StreetLightGPU;

// One square of ground drawn from the height map: its corner and size in metres.
typedef struct {
    float ox, oz;
    float size;
    float skirt;
} TerrainNode;

// One copy of a model: the rows of its 3x4 transform and its light.
typedef struct {
    vector_float4 r0, r1, r2;
    vector_float4 light;   // rgb unused (0), a sky visibility
} ModelInstance;

#define CITY_MATERIALS 32
#define CITY_TINTS 64
#define GROUND_TYPES 16

typedef struct {
    vector_float4 mat[CITY_MATERIALS];     // x 1/metres per repeat, y roughness scale, z normal strength, w specular
    vector_float4 tint[CITY_TINTS];        // rgb multiply, a unused
    vector_float4 ground[GROUND_TYPES];    // x material, y tint, z 1 if natural (rock on steep slopes), w unused
    vector_float2 heightOrigin;            // world x, z of height texel (0, 0)
    float heightCell;                      // metres between height texels
    float waterLevel;
    vector_float2 coverOrigin;             // world x, z of the cover map's corner
    float coverCell;
    float rockMaterial;                    // material used where the ground is too steep to hold soil
    vector_float4 waterColor;              // rgb deep colour, a unused
    vector_float4 facadeA[16];             // per facade style: floor height, window spacing, window width, sill
    vector_float4 facadeB[16];             // head, kind (1 reflective glass), corner margin, top margin
    vector_float4 waterGrid;               // the water's height map (WaterMesh): x, z of its corner, 1 / its spacing, 1 if there is one
} CityUniforms;

// A hole blown through a wall (Game/Destruction.swift `HoleShape`): what the city's, the facades' and the shadows'
// shaders leave out. Its outline is a polygon of 24 corners round its middle, in the wall's plane: x across the wall to
// the right as seen from outside (out.z, 0, -out.x), y up. A point is in it when it is inside that outline, between its
// heights and between its inner and outer ends.
#define HOLE_CORNERS 24
#define HOLE_DARKEN 0x10000u   // in the list's first word: darken what is in a hole (a building's outside from afar)
#define HOLE_SLAB 0x20000u     // and keep what faces out toward the wall from its inner half (a floor's edge)

typedef struct {
    vector_float4 c;       // xyz the middle of the hole on the wall's outer face; w how far its outline reaches at most
    vector_float4 n;       // xyz out of the wall; w how far in its inner end is (negative)
    vector_float4 lim;     // x how far out in front of the wall it cuts; y, z the heights it is cut between; w how much
                           // taller than wide it is (its corners are evenly round it before that stretch)
    vector_float4 p[12];   // the outline's corners counter-clockwise from the right: xy one, zw the next
} WallHoleGPU;

// A point of the water (WaterMesh): its surface, or a sheet of water falling down a face.
typedef struct {
    float px, py, pz;
    float fx, fz;       // the current, m/s; on a falling sheet, metres across it and metres down it
    float white;        // white water, 0..1
    float trail;        // foam carried down from white water upstream, 0..1
    float clarity;      // 0 a silty lake, 1 a spring
    float kind;         // 0 the surface, 1 a falling sheet
    float along;        // a falling sheet: seconds the water has taken to fall this far
} WaterVertex;

typedef struct {
    matrix_float4x4 model;
    vector_float4 tint;
    vector_float4 baked;  // rgb lamp light, a sky visibility; used when useBaked != 0
    float metallic;
    float roughness;
    float useBaked;
    float normalStrength;
    float alphaCut;       // discard below this alpha (hair, brows, lashes); 0 disables
    float specular;       // scales a non-metal's reflection: 1 for most things, less for cloth
    float viewModel;      // 1 for the first-person gun and arms, which also take their own shadow map
    float subsurface;     // 1 for skin: light bleeds a little past the shadow line, reddened by the blood under it
    vector_float4 rim;    // rgb light round the silhouette (a squadmate's faint outline); zero for none
    vector_float4 hair;   // a made character's head: rgb the colour of the hair and beard painted over the skin by the
                          // masks at textures 6 and 7; a 1 to draw them, 0 for everything else
    vector_float4 hairChain;  // x 1 to bend a made character's longer hair by the chain at vertex buffer 5
                              // (`HAIR_SEGMENTS` segments, three float4 each: where it starts at rest, where it is
                              // now, and how it is turned). Each vertex's `lr` is how far down the chain it is, 0..1,
                              // and `lg` how much it follows it; skinned meshes don't otherwise use them.
    vector_float4 zombie;     // one of the dead (Game/ZombieLook.swift): x how far gone, 0..1 (0 for anyone else), y where
                              // on it its wounds fall, z how torn and bloodied it is, w which part this is: 0 clothes,
                              // 1 skin, 2 eyes, 3 hair, 4 boots, 5 the kit (vest, pouches, helmet)
    vector_float4 zombieShirt; // rgb the shirt it died in; a 1 to keep the uniform's own print (a dead soldier's)
    vector_float4 zombieLegs; // rgb its trousers; a the shirt's pattern: 0 plain, 1 checked, 2 striped
    vector_uint4 zombieCut;   // x, y the joints left off it, a bit each (a missing hand or arm); z, w unused
    vector_float4 cloak;      // PHASM cloaked (`cloak_fs`): x how hidden, 0..1; y 1 if whoever looks is on its side (a
                              // ghost of it shows); z, w unused
    vector_float4 mech;       // a part of a mech (Shaders/Gfx/Mech.msl, `Presenter.dressMech`): x which one's livery, from
                              // 1 (0 for anything else); y its own seed, 0..1; z how hurt it is, 0..1; w how muddy it gets
    vector_float4 mechSoot;   // where something hot blows out of it, in the model's own frame; w how far its soot reaches,
                              // metres (0 for none)
} DrawUniforms;

// A smoke grenade's cloud as the picture draws it (Shaders/Smoke.msl, Game/Smoke.swift `SmokeCloud`), the same shape the
// game judges seeing by: soft lobes, cut where a wall or ceiling stands, billowed with noise.
#define SMOKE_LOBES 6
#define SMOKE_LAMPS 4
typedef struct {
    vector_float4 bounds;                 // xyz the middle of a sphere it all lies in, w its radius
    vector_float4 lobes[SMOKE_LOBES];     // xyz the middle, w the radius across (`squash` of that up and down)
    vector_float4 pool;                   // the low layer along the ground: the same, `poolSquash` of it up and down
    vector_float4 origin;                 // xyz the canister, w how high above it a ceiling stops it
    vector_float4 reachLow[3];            // how far it is clear 12 ways round (from +x toward +z), at knee height
    vector_float4 reachHigh[3];           // and at head height
    vector_float4 look;                   // x how thick it is (0..1), y its age, z its seed (0..1), w how many lamps
    vector_float4 drift;                  // xyz how far its billows have been carried by the wind, w how big it is
    vector_float4 lampPos[SMOKE_LAMPS];   // the map's lamps near it: xyz, radius
    vector_float4 lampColor[SMOKE_LAMPS]; // rgb
} SmokeGPU;

typedef struct {
    matrix_float4x4 proj;
    matrix_float4x4 invProj;
    matrix_float4x4 vmProj;      // the first-person gun's projection, to find its pixels' positions for AO
    matrix_float4x4 vmInvProj;
    vector_float2 texel;
    vector_float4 flash; // rgb colour, a amount (full-screen tint)
    float aoStrength;
    float damage;  // red edge amount
    float voidLook; // seen from a RAIJIN's void (Game/MechRaijin.swift): 0 not, 1 wholly
    // A digital sight's screen (Game/Upgrades.swift `Sight.digital`), where the people in it are picked out: its corners
    // on the picture (0..1, y down), in order round it, two to a vector; and x how far it is on (0 off), y, z, w unused.
    vector_float4 sightA;
    vector_float4 sightB;
    vector_float4 sight;
    // The picture's own chain (`PostChain`, Shaders/Gfx/Post.msl). `reproject`: from a point on the picture and its depth
    // to where it was in the last frame. `jitter`: xy how far this frame is shifted, pixels right and down; z the least
    // share of it in the gathered picture; w 1 if there is a last frame. `lens`: x which of `pictureLooks` it is taken
    // with, y the seed of this frame's dither, z, w unused.
    matrix_float4x4 reproject;
    vector_float4 jitter;
    vector_float4 lens;
} PostUniforms;

// ---------------------------------------------------------------- effects (Shaders/Gfx/Effects.msl, EffectsRenderer.swift)

// One card of an effect: a puff of smoke, a fireball, a flame, a spark, a flash.
typedef struct {
    vector_float4 pos;     // xyz where (a spark's head, a flame's foot); w half its size, metres
    vector_float4 axis;    // a card: x how far it is turned, y its height over its width, z 1 if it keeps upright;
                           // a spark or a jet: xyz from its tail to its head; a ring: xyz the way it faces
    vector_float4 color;   // smoke: rgb what it scatters, a how thick; light: rgb
    vector_float4 look;    // x what it is (FX_...), y how far through its life 0..1, z how hot its fire is, w its seed 0..1
} EffectSprite;

// A solid bit of something: rubble, a splinter, a shard, a spent case.
typedef struct {
    vector_float4 pos;     // xyz
    vector_float4 size;    // xyz half its size each way; w how it shines
    vector_float4 turn;    // a quaternion
    vector_float4 color;   // rgb; a how hot it still is
} EffectChip;

// A mark on a surface.
typedef struct {
    vector_float4 center;  // xyz; w what it is (MARK_...)
    vector_float4 right;   // xyz to its right edge; w its seed
    vector_float4 up;      // xyz to its top edge; w how hot it still is
    vector_float4 color;   // rgb the inside of what it is in; a how dark
} EffectMark;
