#ifndef BT_URP_TERRAIN_INCLUDED
#define BT_URP_TERRAIN_INCLUDED

// NewTerrain/TerrainHigh|HighTess|Medium|Low shared path, ported from the retail
// decompile (Project/Assets/Resources/hbs-shaders/bt-newterrain-high.shader). Retail:
//  - reads _BT_TerrainSplat0/_Splat1 (falling back to _ControlA/_ControlB only when the
//    splat weights sum to ~0),
//  - displaces positionWS.y from _BT_TerrainHeight using the mirrored (pos.xz+1024)/2048 UV,
//  - takes the world normal from _BT_TerrainNormalTex,
//  - uses uv = -positionWS.xz * _TilingFactor * (1/512) for albedo/height,
//  - unpacks the 2-slice height array (layers 0-3 / 4-7),
//  - has NO normal texture array, and takes smoothness from the albedo alpha.
// The previous URP port sampled _ControlA/B, divided by _TilingFactor, read 8 height
// slices, sampled a non-existent _NormalArray and hardcoded smoothness 0.15.
#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

TEXTURE2D(_MainTex);              SAMPLER(sampler_MainTex);              float4 _MainTex_ST;
TEXTURE2D(_ControlA);             SAMPLER(sampler_ControlA);
TEXTURE2D(_ControlB);             SAMPLER(sampler_ControlB);
TEXTURE2D(_Control);              SAMPLER(sampler_Control);
TEXTURE2D(_HSV);                  SAMPLER(sampler_HSV);
TEXTURE2D_ARRAY(_AlbedoArray);    SAMPLER(sampler_AlbedoArray);
TEXTURE2D_ARRAY(_HeightArray);    SAMPLER(sampler_HeightArray);
TEXTURE2D_ARRAY(_NormalArray);    SAMPLER(sampler_NormalArray);
TEXTURE2D(_GlobalColor);          SAMPLER(sampler_GlobalColor);
TEXTURE2D(_BT_TerrainRadiance);   SAMPLER(sampler_BT_TerrainRadiance);
TEXTURE2D(_BT_TerrainDirectionality);
TEXTURE2D(_BT_TerrainSky);        SAMPLER(sampler_BT_TerrainSky);
TEXTURE2D(_BT_TerrainSplat0);     SAMPLER(sampler_BT_TerrainSplat0);
TEXTURE2D(_BT_TerrainSplat1);     SAMPLER(sampler_BT_TerrainSplat1);
TEXTURE2D(_BT_TerrainHeight);     SAMPLER(sampler_BT_TerrainHeight);
TEXTURE2D(_BT_TerrainNormalTex);  SAMPLER(sampler_BT_TerrainNormalTex);

float _TilingFactor;
float _HeightBlend;
float _TerrainBias;
// 1 while TerrainTextures holds retail's baked radiance pair for this map and mood (BTUrpTerrainRadiance, d3-visual-fix-32), 0 for the SampleSH ambient.
float _BT_BakedRadianceOn;
float4 _HeightRange0;
float4 _HeightRange1;

struct BTTerrainAttributes
{
    float4 positionOS : POSITION;
    float2 uv0        : TEXCOORD0;
    float4 color      : COLOR;
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

struct BTTerrainVaryings
{
    float4 positionCS : SV_POSITION;
    float3 positionWS : TEXCOORD0;
    float3 normalWS   : TEXCOORD1;
    float4 color      : COLOR;
    float2 controlUV  : TEXCOORD2;
    float2 albedoUV   : TEXCOORD3;
    float4 screenUV   : TEXCOORD4;
    float2 uv0        : TEXCOORD5;
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

// Retail's mirrored height texture UV: (pos.xz + 1024) / 2048, then the decompiled
// frac/flip dance. `flip` is the flag retail uses to negate the X/Z world normal.
void BTTerrainHeightUV(float3 positionWS, out float2 uv, out float2 flip)
{
    float2 q = (positionWS.xz + 1024.0) / 2048.0 + 9.99999046;
    float2 base = frac(q);
    float2 tr = trunc(q);
    // Retail parity check: even tiles (e.g. main tile 10) keep `base`, odd tiles mirror `1 - base`.
    float2 parity = frac(abs(tr) * 0.5) * 2.0;
    flip = (parity < 0.5) ? 1.0 : 0.0;
    uv = lerp(1.0 - base, base, flip);
}

float2 BTTerrainHeightUV(float3 positionWS)
{
    float2 uv, flip;
    BTTerrainHeightUV(positionWS, uv, flip);
    return uv;
}

float BTTerrainHeightAt(float2 uv)
{
    return SAMPLE_TEXTURE2D_LOD(_BT_TerrainHeight, sampler_BT_TerrainHeight, uv, 0).r;
}

float3 BTTerrainWorldNormal(float2 uv, float2 flip, float3 fallback)
{
    half3 packed = SAMPLE_TEXTURE2D_LOD(_BT_TerrainNormalTex, sampler_BT_TerrainNormalTex, uv, 0).xyz;
    half3 n = packed * 2.0 - 1.0;
    if (dot(n, n) < 0.0001) return fallback;
    n.x = flip.x > 0.5 ? n.x : -n.x;
    n.z = flip.y > 0.5 ? n.z : -n.z;
    return normalize(n);
}

void BTTerrainSplatWeights(float2 controlUV, float2 fallbackUV, out float4 w0, out float4 w1)
{
    w0 = SAMPLE_TEXTURE2D(_BT_TerrainSplat0, sampler_BT_TerrainSplat0, controlUV);
    w1 = SAMPLE_TEXTURE2D(_BT_TerrainSplat1, sampler_BT_TerrainSplat1, controlUV);
    float sum = w0.x + w0.y + w0.z + w0.w + w1.x + w1.y + w1.z + w1.w;
    if (sum < 0.001)
    {
        w0 = SAMPLE_TEXTURE2D(_ControlA, sampler_ControlA, fallbackUV);
        w1 = SAMPLE_TEXTURE2D(_ControlB, sampler_ControlB, fallbackUV);
    }
}

void BTTerrainSplatWeightsLOD(float2 controlUV, float2 fallbackUV, out float4 w0, out float4 w1)
{
    w0 = SAMPLE_TEXTURE2D_LOD(_BT_TerrainSplat0, sampler_BT_TerrainSplat0, controlUV, 0);
    w1 = SAMPLE_TEXTURE2D_LOD(_BT_TerrainSplat1, sampler_BT_TerrainSplat1, controlUV, 0);
    float sum = w0.x + w0.y + w0.z + w0.w + w1.x + w1.y + w1.z + w1.w;
    if (sum < 0.001)
    {
        w0 = SAMPLE_TEXTURE2D_LOD(_ControlA, sampler_ControlA, fallbackUV, 0);
        w1 = SAMPLE_TEXTURE2D_LOD(_ControlB, sampler_ControlB, fallbackUV, 0);
    }
}

// Same sequential height blend as the legacy terrain, over the 2-slice retail packing.
void BTTerrainBlendWeights(float4 w0, float4 w1, float4 h0, float4 h1, out float4 outW0, out float4 outW1)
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

// The blended layer height used by the domain/tessellation displacement.
float BTTerrainDisplacedHeight(float2 controlUV, float2 fallbackUV, float2 albedoUV)
{
    float4 w0, w1;
    BTTerrainSplatWeightsLOD(controlUV, fallbackUV, w0, w1);
    float4 hs0 = SAMPLE_TEXTURE2D_ARRAY_LOD(_HeightArray, sampler_HeightArray, albedoUV, 0, 0);
    float4 hs1 = SAMPLE_TEXTURE2D_ARRAY_LOD(_HeightArray, sampler_HeightArray, albedoUV, 1, 0);
    float4 h0 = _HeightRange0 * (hs0 - 0.5) + 0.5;
    float4 h1 = _HeightRange1 * (hs1 - 0.5) + 0.5;
    float4 ow0, ow1;
    BTTerrainBlendWeights(w0, w1, h0, h1, ow0, ow1);
    return dot(ow0, h0) + dot(ow1, h1);
}

BTTerrainVaryings BTTerrainVertex(BTTerrainAttributes input, bool displace)
{
    BTTerrainVaryings output = (BTTerrainVaryings)0;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);

    float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
    float2 heightUV, flip;
    BTTerrainHeightUV(positionWS, heightUV, flip);
    if (displace)
    {
        float h = BTTerrainHeightAt(heightUV);
        if (h > 0.00001)
            positionWS.y = h;
    }

    output.positionWS = positionWS;
    output.positionCS = TransformWorldToHClip(positionWS);
    output.normalWS = BTTerrainWorldNormal(heightUV, flip, TransformObjectToWorldNormal(float3(0, 1, 0)));
    output.color = input.color;
    output.controlUV = heightUV;
    // Retail: uv = -_TilingFactor * positionWS.xz * (1/512).
    output.albedoUV = -positionWS.xz * max(_TilingFactor, 0.0) * 0.001953125;
    output.uv0 = input.uv0;
    output.screenUV = ComputeScreenPos(output.positionCS);
    return output;
}

// Unpacks retail's 4-slice packed normal array (2 layers per slice: RG = even, BA = odd)
// matching bt-newterrain-high.shader ps_b147e7030726ac02 using explicit gradients so triplanar
// branches never suffer divergent-derivative mip artifacts.
void BTTerrainSampleLayerGrad(float2 uv, float2 dx, float2 dy, float4 ow0, float4 ow1, out half4 alb, out half2 normXY)
{
    float w[8] = { ow0.x, ow0.y, ow0.z, ow0.w, ow1.x, ow1.y, ow1.z, ow1.w };
    alb = 0;
    [unroll]
    for (int i = 0; i < 8; i++)
        alb += SAMPLE_TEXTURE2D_ARRAY_GRAD(_AlbedoArray, sampler_AlbedoArray, uv, i, dx, dy) * w[i];

    half4 n01 = SAMPLE_TEXTURE2D_ARRAY_GRAD(_NormalArray, sampler_NormalArray, uv, 0, dx, dy);
    half4 n23 = SAMPLE_TEXTURE2D_ARRAY_GRAD(_NormalArray, sampler_NormalArray, uv, 1, dx, dy);
    half4 n45 = SAMPLE_TEXTURE2D_ARRAY_GRAD(_NormalArray, sampler_NormalArray, uv, 2, dx, dy);
    half4 n67 = SAMPLE_TEXTURE2D_ARRAY_GRAD(_NormalArray, sampler_NormalArray, uv, 3, dx, dy);
    normXY = n01.xy * ow0.x + n01.zw * ow0.y + n23.xy * ow0.z + n23.zw * ow0.w
           + n45.xy * ow1.x + n45.zw * ow1.y + n67.xy * ow1.z + n67.zw * ow1.w;
}

void BTTerrainSplat(BTTerrainVaryings input, out half3 albedo, out half3 normalWS, out half height, out half skyAO)
{
    float4 w0, w1;
    BTTerrainSplatWeights(input.controlUV, input.uv0, w0, w1);

    float4 hs0 = SAMPLE_TEXTURE2D_ARRAY(_HeightArray, sampler_HeightArray, input.albedoUV, 0);
    float4 hs1 = SAMPLE_TEXTURE2D_ARRAY(_HeightArray, sampler_HeightArray, input.albedoUV, 1);
    float4 h0 = _HeightRange0 * (hs0 - 0.5) + 0.5;
    float4 h1 = _HeightRange1 * (hs1 - 0.5) + 0.5;

    float4 ow0, ow1;
    BTTerrainBlendWeights(w0, w1, h0, h1, ow0, ow1);

    // Precompute screen-space derivatives outside the triplanar branch (retail ps_b147e7030726ac02).
    float scale = max(_TilingFactor, 0.0) * 0.001953125;
    float2 uvY = input.albedoUV;
    float2 dxY = ddx(uvY);
    float2 dyY = ddy(uvY);
    float3 baseN = SafeNormalize(input.normalWS);
    float2 uvX = float2(input.positionWS.z * (baseN.x < 0.0 ? 1.0 : -1.0), input.positionWS.y) * scale;
    float2 uvZ = float2(input.positionWS.x * (baseN.z < 0.0 ? -1.0 : 1.0), input.positionWS.y) * scale;
    float2 dxX = ddx(uvX);
    float2 dyX = ddy(uvX);
    float2 dxZ = ddx(uvZ);
    float2 dyZ = ddy(uvZ);

    float3 triW = max(abs(baseN) - 0.5, 1e-4);
    triW /= (triW.x + triW.y + triW.z);

    half4 alb;
    half2 normXY;
    if (triW.y >= 0.75)
    {
        BTTerrainSampleLayerGrad(uvY, dxY, dyY, ow0, ow1, alb, normXY);
    }
    else
    {
        half4 albY, albX, albZ;
        half2 nY, nX, nZ;
        BTTerrainSampleLayerGrad(uvY, dxY, dyY, ow0, ow1, albY, nY);
        BTTerrainSampleLayerGrad(uvX, dxX, dyX, ow0, ow1, albX, nX);
        BTTerrainSampleLayerGrad(uvZ, dxZ, dyZ, ow0, ow1, albZ, nZ);
        alb = albY * triW.y + albX * triW.x + albZ * triW.z;
        normXY = nY * triW.y + nX * triW.x + nZ * triW.z;
    }

    albedo = alb.rgb;
    height = alb.a;

    // Perturb terrain world normal with blended _NormalArray detail (fallback if unbound = 0.5,0.5).
    half2 nTS = normXY * 2.0 - 1.0;
    if (dot(normXY, normXY) > 1e-4)
    {
        half nz = sqrt(max(0.01, 1.0 - dot(nTS, nTS)));
        half3 refUp = abs(baseN.y) < 0.99 ? half3(0, 1, 0) : half3(0, 0, 1);
        half3 tangent = SafeNormalize(cross(refUp, baseN));
        half3 bitangent = cross(baseN, tangent);
        normalWS = SafeNormalize(tangent * nTS.x + bitangent * nTS.y + baseN * nz);
    }
    else
    {
        normalWS = baseN;
    }

    // Retail o0.w = _BT_TerrainSky.r (ambient sky-visibility occlusion); fallback to 1 when unbound.
    half rawSky = SAMPLE_TEXTURE2D(_BT_TerrainSky, sampler_BT_TerrainSky, input.controlUV).r;
    skyAO = (rawSky > 0.001) ? saturate(rawSky) : 1.0;
}

half3 BTTerrainNormalToWorld(half3 normalTS, half3 normalWS)
{
    half3 up = abs(normalWS.y) < 0.99 ? half3(0, 1, 0) : half3(1, 0, 0);
    half3 tangent = normalize(cross(up, normalWS));
    half3 bitangent = cross(normalWS, tangent);
    return normalize(tangent * normalTS.x + bitangent * normalTS.y + normalWS * normalTS.z);
}

void BTTerrainSurface(BTTerrainVaryings input, out SurfaceData s, out half3 normalWS)
{
    s = (SurfaceData)0;
    half3 albedo;
    half height;
    half skyAO;
    BTTerrainSplat(input, albedo, normalWS, height, skyAO);
    s.albedo = albedo;
    s.alpha = 1;
    s.metallic = 0;
    s.smoothness = saturate(height);
    s.occlusion = skyAO;
    s.normalTS = half3(0, 0, 1);
    s.emission = 0;
}

// Retail's terrain irradiance E (bt-newterrain-high.shader:3528-3536, o3): _BT_TerrainRadiance x (0.5 + n . (dir.xyz - 0.5)) / max(1e-4, dir.w), both read at the terrain control UV
// (v2.xy) through the radiance texture's own sampler (sampler_BT_TerrainRadiance, as retail's three terrain textures). Retail decodes the radiance texel with unity_DynamicLightmap_HDR
// (pow(HDR.x * a * rgb, HDR.y)); it reads (1, 1, 0, 0) in U6 (u6-radiance-*.tsv, "unity_DynamicLightmap_HDR(global)") and the radiance texture's alpha reads 1, so the decode is the identity.
half3 BTBakedTerrainIrradiance(float2 controlUV, half3 normalWS)
{
    float3 radiance = SAMPLE_TEXTURE2D(_BT_TerrainRadiance, sampler_BT_TerrainRadiance, controlUV).rgb;
    float4 dir = SAMPLE_TEXTURE2D(_BT_TerrainDirectionality, sampler_BT_TerrainRadiance, controlUV);
    float k = 0.5 + dot(normalWS, dir.xyz - 0.5);
    return (half3)(radiance * k / max(1e-4, dir.w));
}

InputData BTTerrainInputData(BTTerrainVaryings input, half3 normalWS)
{
    InputData inputData = (InputData)0;
    inputData.positionWS = input.positionWS;
    inputData.positionCS = input.positionCS;
    inputData.normalWS = normalize(normalWS);
    inputData.geometricNormalWS = inputData.normalWS;
    inputData.viewDirectionWS = GetWorldSpaceNormalizeViewDir(input.positionWS);
    inputData.shadowCoord = TransformWorldToShadowCoord(input.positionWS);
    inputData.fogCoord = ComputeFogFactor(input.positionCS.z);
    inputData.vertexLighting = half3(0, 0, 0);
#if defined(_SCREEN_SPACE_IRRADIANCE)
    inputData.bakedGI = SampleScreenSpaceGI(input.positionCS.xy, GetInvPreExposureMultiplier());
#else
    // Retail's own radiance pair when TerrainTextures bound one for this map and mood, else URP's SampleSH of the ambient probe (map-kit and modded maps, modded moods).
    // x PI on both: a23's GlobalIllumination multiplies by brdfData.diffuse, which now carries 1/pi; the radiance pair is
    // retail data and the ambient probe keeps a22's scale (BTUrpLightBridge restores divideBakedOutputByPI).
    [branch] if (_BT_BakedRadianceOn > 0.5)
        inputData.bakedGI = BTBakedTerrainIrradiance(input.controlUV, inputData.normalWS) * PI;
    else
        inputData.bakedGI = SampleSH(inputData.normalWS) * PI;
#endif
    inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(input.positionCS);
    inputData.shadowMask = half4(1, 1, 1, 1);
    inputData.preExposureMultiplier = 1.0;
    return inputData;
}

half4 BTTerrainForward(BTTerrainVaryings input, SurfaceData surfaceData, half3 normalWS)
{
    InputData inputData = BTTerrainInputData(input, normalWS);
#if defined(_DBUFFER)
    ApplyDecalToSurfaceData(input.positionCS, surfaceData, inputData, false);
#endif
    return UniversalFragmentPBR(inputData, surfaceData, false, true, false, false, true, false, true);
}

GBufferFragOutput BTTerrainGBuffer(BTTerrainVaryings input, SurfaceData surfaceData, half3 normalWS)
{
    InputData inputData = BTTerrainInputData(input, normalWS);
    BRDFData brdf = InitializeBRDFData(surfaceData, false, false);
    Light mainLight = GetMainLight(inputData.shadowCoord, inputData.positionWS, inputData.shadowMask, true, false);
    MixRealtimeAndBakedGI(mainLight, inputData.normalWS, inputData.bakedGI);
    // u7-drefl-combat-2: the three-way branch of BTUrpCommon.hlsl BTGBufferFragmentSkin (contract there). Retail terrain o3 carries no
    // sky-AO factor (bt-newterrain-high/-medium/-low/-hightess DEFERRED: _BT_TerrainSky feeds o0.w only; g3occ.tsv), so the combat G3 is
    // the irradiance alone.
    half3 gi;
    if (_BT_DeferredReflectionsOn > 1.5)
        gi = inputData.bakedGI * INV_PI;
    else if (_BT_DeferredReflectionsOn > 0.5)
        gi = inputData.bakedGI * brdf.diffuse * surfaceData.occlusion;
    else
        gi = GlobalIllumination(brdf, (BRDFData)0, 0, inputData.bakedGI, surfaceData.occlusion,
            inputData.positionWS, inputData.normalWS, inputData.viewDirectionWS,
            inputData.normalizedScreenSpaceUV, false, true);
    half3 lighting = surfaceData.emission + gi;
    return PackGBuffersBRDFData(brdf, inputData, surfaceData.smoothness, lighting,
        surfaceData.occlusion, true, false, true);
}

// ── BTVaryings bridge for NewTerrain/TerrainHigh and TerrainHighTess ──────────────
// Those shaders keep the generic BTAttributes/BTVaryings stream, so build the terrain
// varyings here instead of duplicating the retail logic in each .shader.
BTVaryings BTNewTerrainVertex(BTAttributes input)
{
    BTVaryings output = (BTVaryings)0;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);

    float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
    float2 heightUV, flip;
    BTTerrainHeightUV(positionWS, heightUV, flip);
    float h = BTTerrainHeightAt(heightUV);
    if (h > 0.00001) positionWS.y = h;

    output.positionCS = TransformWorldToHClip(positionWS);
    output.positionWS = positionWS;
    output.normalWS = BTTerrainWorldNormal(heightUV, flip, TransformObjectToWorldNormal(float3(0, 1, 0)));
    output.tangentWS = float4(1, 0, 0, 1);
    output.uv0 = heightUV;
    output.uv1 = input.uv1;
    output.uv2 = input.uv2;
    output.color = input.color;
    return output;
}

void BTNewTerrainSurface(BTVaryings input, out SurfaceData surfaceData, out half3 normalWS)
{
    BTTerrainVaryings t = (BTTerrainVaryings)0;
    t.positionWS = input.positionWS;
    t.normalWS = input.normalWS;
    t.controlUV = input.uv0;
    t.albedoUV = -input.positionWS.xz * max(_TilingFactor, 0.0) * 0.001953125;
    t.uv0 = input.uv0;
    BTTerrainSurface(t, surfaceData, normalWS);
}

#endif
