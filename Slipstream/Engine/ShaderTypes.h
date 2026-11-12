// Types shared between Swift and the Metal shaders.
#pragma once
#include <simd/simd.h>

#define MAX_DYNAMIC_LIGHTS 6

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
    float mode; // 0 radial mask, 1 streak mask, 2 textured, 3 solid
    float r, g, b, a; // premultiplied; a == 0 is purely additive
} ParticleVertex;

typedef struct {
    float x, y;
    float u, v;
    float r, g, b, a;
} UIVertex;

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
} FrameUniforms;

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
} DrawUniforms;

typedef struct {
    matrix_float4x4 proj;
    matrix_float4x4 invProj;
    matrix_float4x4 vmProj;      // the first-person gun's projection, to find its pixels' positions for AO
    matrix_float4x4 vmInvProj;
    vector_float2 texel;
    float exposure;
    float vignette;
    vector_float4 flash; // rgb colour, a amount (full-screen tint)
    float bloomStrength;
    float aoStrength;
    float damage;  // red edge amount
    float pad;
} PostUniforms;
