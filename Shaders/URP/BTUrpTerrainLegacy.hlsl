#ifndef BT_URP_TERRAIN_LEGACY_INCLUDED
#define BT_URP_TERRAIN_LEGACY_INCLUDED

// Terrain/BT-Terrain splat path, ported from the retail decompile
// (Project/Assets/Resources/hbs-shaders/terrain/bt-terrain-firstpass.shader, vs/ps
// f0262321d4279790). Retail samples the terrain textures TRIplanar with world-space UVs
// scaled by _TilingFactor / 512, packs 4 height layers per RGBA slice across 2 slices and
// 2 normal layers per RGBA slice across 4 slices, and height-blends the 8 layers
// sequentially. The previous URP port sampled a single XZ UV divided by _TilingFactor,
// read 8 height slices and 8 .xyz normal slices: out-of-range array slices plus
// mis-unpacked normals produced the dark/yellow zebra shading on desertDam.
#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

TEXTURE2D(_ControlA);            SAMPLER(sampler_ControlA);
TEXTURE2D(_ControlB);            SAMPLER(sampler_ControlB);
TEXTURE2D_ARRAY(_AlbedoArray);   SAMPLER(sampler_AlbedoArray);
TEXTURE2D_ARRAY(_NormalArray);   SAMPLER(sampler_NormalArray);
TEXTURE2D_ARRAY(_HeightArray);   SAMPLER(sampler_HeightArray);
TEXTURE2D(_GlobalColor);         SAMPLER(sampler_GlobalColor);
TEXTURE2D(_EmissiveTex);         SAMPLER(sampler_EmissiveTex);
TEXTURE2D(_BT_TerrainHeight);    SAMPLER(sampler_BT_TerrainHeight);

float4 _HeightRange0;
float4 _HeightRange1;
float _TilingFactor;
float _HeightBlend;

// Retail's triplanar UV blend: weights from |normal.yzx|, then
// uv = x*uvXZ + y*(uvXY - ...) + z*(uvYZ - ...). The 0/1 stepped weights are exactly
// what the decompiled fragment does; on a 45-degree slope one axis wins.
float2 BTLegacyTriplanarUV(float3 positionWS, float3 normalWS)
{
    float3 w = max(abs(normalWS.yzx) - 0.5, 0.0) * 7.0;
    float sum = w.x + w.y + w.z;
    w = sum > 1e-5 ? w / sum : float3(1.0, 0.0, 0.0);
    w = step(0.25, w);

    const float k = 0.001953125; // 1/512
    float2 uvXZ = float2(positionWS.x, positionWS.z) * _TilingFactor * k;
    float2 uvXY = float2(positionWS.x, positionWS.y) * _TilingFactor * k;
    float2 uvYZ = float2(positionWS.y, positionWS.z) * _TilingFactor * k;

    float2 uv = uvXZ * w.x;
    uv = w.y * (uvXY - uv) + uv;
    uv = w.z * (uvYZ - uv) + uv;
    return uv;
}

void BTLegacyControlWeights(float2 uv, out float4 w0, out float4 w1)
{
    w0 = SAMPLE_TEXTURE2D(_ControlA, sampler_ControlA, uv);
    w1 = SAMPLE_TEXTURE2D(_ControlB, sampler_ControlB, uv);
}

// Sequential height blend, transcribed from the retail fragment. __acc is the running
// weighted height, `t` is the comparison height and `_HeightBlend` is the transition width.
void BTLegacyHeightBlend(float4 w0, float4 w1, float4 h0, float4 h1, out float4 outW0, out float4 outW1)
{
    float wv[8] = { w0.x, w0.y, w0.z, w0.w, w1.x, w1.y, w1.z, w1.w };
    float hv[8] = { h0.x, h0.y, h0.z, h0.w, h1.x, h1.y, h1.z, h1.w };
    float ow[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };

    float blend = max(abs(_HeightBlend), 0.001);
    float acc = 0.0;
    [unroll]
    for (int i = 0; i < 8; i++)
    {
        float t = 1.0 + acc - wv[i];
        float v = t - (hv[i] + wv[i]);
        v = saturate(v / blend);
        v = 1.0 - v;
        float a = (t < (hv[i] + wv[i])) ? 1.0 : v;
        ow[i] = a * wv[i];
        acc = ow[i] * (hv[i] - acc) + acc;
    }

    float total = 0.0;
    [unroll]
    for (int j = 0; j < 8; j++) total += ow[j];
    if (total < 0.01)
    {
        ow[0] = 1.0;
        ow[1] = ow[2] = ow[3] = ow[4] = ow[5] = ow[6] = ow[7] = 0.0;
        total = 1.0;
    }
    float inv = 1.0 / total;
    outW0 = float4(ow[0], ow[1], ow[2], ow[3]) * inv;
    outW1 = float4(ow[4], ow[5], ow[6], ow[7]) * inv;
}

float4 BTLegacySampleAlbedo(float2 uv, int slice)
{
    return SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, uv, slice);
}

void BTLegacySplat(BTVaryings input, out half3 albedo, out half4 albedoAlpha, out half3 normalWS)
{
    float3 positionWS = input.positionWS;
    float3 nWS = normalize(input.normalWS);
    float2 uv = BTLegacyTriplanarUV(positionWS, nWS);

    float4 w0, w1;
    BTLegacyControlWeights(input.uv0, w0, w1);

    // 2 height slices, RGBA = layers 0-3 / 4-7.
    float4 hs0 = SAMPLE_TEXTURE2D_ARRAY(_HeightArray, sampler_HeightArray, uv, 0);
    float4 hs1 = SAMPLE_TEXTURE2D_ARRAY(_HeightArray, sampler_HeightArray, uv, 1);
    float4 h0 = _HeightRange0 * (hs0 - 0.5) + 0.5;
    float4 h1 = _HeightRange1 * (hs1 - 0.5) + 0.5;

    float4 ow0, ow1;
    BTLegacyHeightBlend(w0, w1, h0, h1, ow0, ow1);
    float w[8] = { ow0.x, ow0.y, ow0.z, ow0.w, ow1.x, ow1.y, ow1.z, ow1.w };

    half4 alb = 0;
    [unroll]
    for (int i = 0; i < 8; i++)
        alb += BTLegacySampleAlbedo(uv, i) * w[i];

    // 4 normal slices, two layers per RGBA: layer A = (.g,.r), layer B = (.a,.b).
    float4 n0 = SAMPLE_TEXTURE2D_ARRAY(_NormalArray, sampler_NormalArray, uv, 0);
    float4 n1 = SAMPLE_TEXTURE2D_ARRAY(_NormalArray, sampler_NormalArray, uv, 1);
    float4 n2 = SAMPLE_TEXTURE2D_ARRAY(_NormalArray, sampler_NormalArray, uv, 2);
    float4 n3 = SAMPLE_TEXTURE2D_ARRAY(_NormalArray, sampler_NormalArray, uv, 3);
    float2 nXY = float2(n0.g, n0.r) * w[0] + float2(n0.a, n0.b) * w[1]
               + float2(n1.g, n1.r) * w[2] + float2(n1.a, n1.b) * w[3]
               + float2(n2.g, n2.r) * w[4] + float2(n2.a, n2.b) * w[5]
               + float2(n3.g, n3.r) * w[6] + float2(n3.a, n3.b) * w[7];

    float2 xy = (1.0 - nXY) * 2.0 - 1.0;
    float z = sqrt(saturate(1.0 - dot(xy, xy)));
    half3 normalTS = half3(xy.x, xy.y, z);

    // Retail's world-space terrain tangent/bitangent from the vertex normal.
    half3 T = normalize(half3(nWS.y, -nWS.x, 1e-5));
    half3 B = -normalize(cross(nWS, T));
    normalWS = normalize(T * normalTS.x + B * normalTS.y + nWS * normalTS.z);

    half3 global = SAMPLE_TEXTURE2D(_GlobalColor, sampler_GlobalColor, input.uv0).rgb;
    // The property defaults to white. Only tint when a real global-color map is bound
    // (the previous port multiplied every white default by 2, brightening the terrain).
    if (max(max(abs(global.r - 1.0), abs(global.g - 1.0)), abs(global.b - 1.0)) > 0.02)
        alb.rgb *= global;

    albedo = alb.rgb;
    albedoAlpha = alb.a;
}

void BTSurface(BTVaryings input, out SurfaceData s, out half3 normalWS)
{
    s = (SurfaceData)0;
    half3 albedo;
    half4 albedoAlpha;
    BTLegacySplat(input, albedo, albedoAlpha, normalWS);

    s.albedo = albedo;
    s.alpha = 1;
    s.metallic = 0;
    // Retail: roughness = 1 - blended albedo alpha, i.e. smoothness = albedo.a.
    s.smoothness = saturate(albedoAlpha.a);
    s.occlusion = 1;
    s.normalTS = half3(0, 0, 1);
    s.emission = SAMPLE_TEXTURE2D(_EmissiveTex, sampler_EmissiveTex, input.uv0).rgb;
}

void BTControlWeights(float2 uv, out half4 w0, out half4 w1)
{
    float4 a, b;
    BTLegacyControlWeights(uv, a, b);
    w0 = a;
    w1 = b;
}

#endif
