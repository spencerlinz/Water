/// The prop renderer's shaders (`PropField`). They are compiled with `Shaders.msl`, appended to it at launch, so they
/// light props with the same `shadeWorld` as the city's boxes and use its normal mapping.
enum PropShaders {
    static let source = """

// ---------------------------------------------------------------- model props (PropField)

// One copy of a prop: the rows of its 3x4 transform, then x: fade, y: sky visibility, z: paint (RGBA8 bits), w: 1 if
// it stands on the ground, plus 2 if it is a burnt-out wreck.
// A fade of 1 is fully drawn; 0 < f < 1 keeps that share of the pixels (fading out), -1 < f < 0 keeps the other share
// (fading in), so two levels of detail cross-fading at f and f - 1 cover each pixel exactly once.
struct PropInstance {
    float4 r0, r1, r2;
    float4 extra;
};

struct PropDraw {
    float metallic, roughness, normalStrength, alphaCut;
    float specular, paint, pad0, pad1;
};

struct PropOut {
    float4 position [[position]];
    float3 world;
    float3 normal;
    float2 uv;
    float fade [[flat]];
    float skyVis [[flat]];
    float3 paint [[flat]];
    float burnt [[flat]];
};

vertex PropOut prop_vs(uint vid [[vertex_id]], uint iid [[instance_id]],
                       constant Vertex *verts [[buffer(0)]],
                       constant FrameUniforms &frame [[buffer(1)]],
                       constant PropInstance *inst [[buffer(4)]],
                       constant GroundLOD &gl [[buffer(7)]],
                       texture2d<float> lodSizes [[texture(10)]],
                       texture2d<float> lodHeights [[texture(11)]]) {
    constant Vertex &v = verts[vid];
    PropInstance m = inst[iid];
    float4 p = float4(v.px, v.py, v.pz, 1.0);
    float3 world = float3(dot(m.r0, p), dot(m.r1, p), dot(m.r2, p));
    // A prop standing on the ground (extra.w) stands on it as drawn.
    if ((int(m.extra.w + 0.5) & 1) != 0) world.y += groundShift(float2(m.r0.w, m.r2.w), gl, lodSizes, lodHeights);
    // Mech Royale: brought down and burnt where the bombers have been.
    float ruin = hexRuin(world, frame);
    world = hexCollapse(world, frame);
    float3 n = float3(v.nx, v.ny, v.nz);
    // Rows of the inverse transpose for a scale that differs by axis (a stretched fence panel).
    float3 c0 = float3(m.r0.x, m.r1.x, m.r2.x), c1 = float3(m.r0.y, m.r1.y, m.r2.y), c2 = float3(m.r0.z, m.r1.z, m.r2.z);
    float3 nw = c0 * (n.x / max(dot(c0, c0), 1e-8)) + c1 * (n.y / max(dot(c1, c1), 1e-8)) + c2 * (n.z / max(dot(c2, c2), 1e-8));
    PropOut o;
    o.position = frame.viewProj * float4(world, 1.0);
    o.world = world;
    o.normal = nw;
    o.uv = float2(v.u, v.v);
    o.fade = m.extra.x;
    o.skyVis = m.extra.y * v.ao;
    uchar4 c = as_type<uchar4>(m.extra.z);
    o.paint = c.a > 0 ? pow(float3(c.rgb) / 255.0, 2.2) : float3(1.0);
    o.burnt = m.extra.w > 1.5 || ruin > 0.5 ? 1.0 : 0.0;
    return o;
}

// A 4 x 4 ordered dither, from the pixel's position.
static float propDither(float2 px) {
    const float bayer[16] = {0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5};
    uint2 q = uint2(px) & 3u;
    return (bayer[q.y * 4u + q.x] + 0.5) / 16.0;
}

static float4 propShade(PropOut in, constant FrameUniforms &frame, constant PropDraw &draw,
                        texture2d<float> albedoTex, texture2d<float> normalTex, texture2d<float> armTex,
                        texture2d<float> sky, depth2d_array<float> shadowMap, bool front) {
    float4 base = albedoTex.sample(linearRepeat, in.uv);
    if (draw.paint > 0.5) base.rgb *= in.paint;
    float3 arm = armTex.sample(linearRepeat, in.uv).rgb;
    float rough = clamp(arm.g * draw.roughness, 0.06, 1.0);
    float metal = clamp(arm.b * draw.metallic, 0.0, 1.0);
    float specular = draw.specular;
    if (in.burnt > 0.5) {
        // Burnt out: soot black, with rust and grey ash where the paint has burnt off, and nothing shines.
        float l = dot(base.rgb, float3(0.3, 0.6, 0.1));
        float n = facadeNoise2(in.world.xz * 2.1 + in.world.y * 1.7);
        float n2 = facadeNoise2(in.world.xz * 7.0 + in.world.y * 5.0 + 7.0);
        float3 soot = float3(0.028, 0.026, 0.024) * (0.7 + 0.9 * l);
        float3 rust = float3(0.16, 0.07, 0.035) * (0.6 + 0.6 * n2);
        float3 ash = float3(0.2, 0.19, 0.18) * (0.6 + 0.4 * n2);
        base.rgb = mix(soot, rust, smoothstep(0.62, 0.9, n) * 0.85);
        base.rgb = mix(base.rgb, ash, smoothstep(0.86, 0.97, n2) * 0.6);
        rough = 0.95;
        metal = 0.0;
        specular = 0.35;
    }
    float3 Ng = normalize(in.normal);
    if (!front) Ng = -Ng;
    float3 N = Ng;
    if (draw.normalStrength > 0.0) {
        // Two channels stored (BC5): z rebuilt.
        float2 xy = normalTex.sample(linearRepeat, in.uv).xy * 2.0 - 1.0;
        float3 ts = float3(xy, sqrt(saturate(1.0 - dot(xy, xy))));
        N = perturb(Ng, in.world, in.uv, ts, draw.normalStrength);
    }
    return float4(shadeWorld(base.rgb, rough, metal, specular, arm.r, in.skyVis, N, Ng, in.world, frame, sky, shadowMap), 1.0);
}

fragment float4 prop_fs(PropOut in [[stage_in]], bool front [[front_facing]],
                        constant FrameUniforms &frame [[buffer(1)]],
                        constant PropDraw &draw [[buffer(2)]],
                        texture2d<float> albedoTex [[texture(0)]],
                        texture2d<float> normalTex [[texture(1)]],
                        texture2d<float> armTex [[texture(2)]],
                        texture2d<float> sky [[texture(3)]],
                        depth2d_array<float> shadowMap [[texture(4)]]) {
    return propShade(in, frame, draw, albedoTex, normalTex, armTex, sky, shadowMap, front);
}

// The same, for props fading in or out and for alpha-tested materials (wire mesh): pixels are dropped.
fragment float4 prop_fade_fs(PropOut in [[stage_in]], bool front [[front_facing]],
                             constant FrameUniforms &frame [[buffer(1)]],
                             constant PropDraw &draw [[buffer(2)]],
                             texture2d<float> albedoTex [[texture(0)]],
                             texture2d<float> normalTex [[texture(1)]],
                             texture2d<float> armTex [[texture(2)]],
                             texture2d<float> sky [[texture(3)]],
                             depth2d_array<float> shadowMap [[texture(4)]]) {
    float n = propDither(in.position.xy);
    if (in.fade >= 0.0 ? n >= in.fade : n < 1.0 + in.fade) discard_fragment();
    if (draw.alphaCut > 0.0 && albedoTex.sample(linearRepeat, in.uv).a < draw.alphaCut) discard_fragment();
    return propShade(in, frame, draw, albedoTex, normalTex, armTex, sky, shadowMap, front);
}

struct PropShadowOut {
    float4 position [[position]];
    float2 uv;
};

vertex PropShadowOut prop_shadow_vs(uint vid [[vertex_id]], uint iid [[instance_id]],
                                    constant Vertex *verts [[buffer(0)]],
                                    constant matrix_float4x4 &lightVP [[buffer(1)]],
                                    constant PropInstance *inst [[buffer(4)]],
                                    constant GroundLOD &gl [[buffer(7)]],
                                    constant HexRuinUniforms &ruin [[buffer(9)]],
                                    texture2d<float> lodSizes [[texture(10)]],
                                    texture2d<float> lodHeights [[texture(11)]]) {
    constant Vertex &v = verts[vid];
    PropInstance m = inst[iid];
    float4 p = float4(v.px, v.py, v.pz, 1.0);
    float3 world = float3(dot(m.r0, p), dot(m.r1, p), dot(m.r2, p));
    if ((int(m.extra.w + 0.5) & 1) != 0) world.y += groundShift(float2(m.r0.w, m.r2.w), gl, lodSizes, lodHeights);
    world = hexCollapse(world, ruin);
    PropShadowOut o;
    o.position = lightVP * float4(world, 1.0);
    o.uv = float2(v.u, v.v);
    return o;
}

// Wire mesh casts the shadow of its wires, not of a sheet.
fragment void prop_shadow_cut_fs(PropShadowOut in [[stage_in]],
                                 constant PropDraw &draw [[buffer(2)]],
                                 texture2d<float> albedoTex [[texture(0)]]) {
    if (albedoTex.sample(linearRepeat, in.uv).a < draw.alphaCut) discard_fragment();
}
"""
}
