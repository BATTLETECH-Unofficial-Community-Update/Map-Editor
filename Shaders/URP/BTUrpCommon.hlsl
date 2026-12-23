#ifndef BT_URP_CLASS_BITS_INCLUDED
#define BT_URP_CLASS_BITS_INCLUDED
// d3-visual-fix-41 / u7-classbit-1 / u7-irradiance-1 / u7-portrait-light-port-1:
// Per-pixel retail surface class bits carried in the high nibble (bits 4-7) of URP _GBuffer0.a.
#define BT_GBUFFER_CLASS_STANDARD   0x10u
#define BT_GBUFFER_CLASS_CHARACTER  0x20u
#define BT_GBUFFER_CLASS_MECH       (BT_GBUFFER_CLASS_STANDARD | BT_GBUFFER_CLASS_CHARACTER)
#define BT_GBUFFER_CLASS_RING       0x40u
#define BT_GBUFFER_CLASS_PORTRAIT   0x80u
#define BT_GBUFFER_CLASS_IRRADIANCE 0xC0u
#define BT_GBUFFER_CLASS_HIGH       0xF0u
// UCU #100: retail's hair (G2.a 1/3) and skin (2/3, the eyes included) material ids on world pixels. Both keep the CHARACTER bit; both
// carry the RING bit, so a ring reader compares the whole high nibble.
#define BT_GBUFFER_CLASS_HAIR       (BT_GBUFFER_CLASS_CHARACTER | BT_GBUFFER_CLASS_RING)
#define BT_GBUFFER_CLASS_SKIN       (BT_GBUFFER_CLASS_STANDARD | BT_GBUFFER_CLASS_CHARACTER | BT_GBUFFER_CLASS_RING)
#endif

#if !defined(BT_URP_CLASS_BITS_ONLY) && !defined(BT_URP_COMMON_INCLUDED)
#define BT_URP_COMMON_INCLUDED

// Shared vertex/lighting plumbing for the Tier 0 BattleTech URP 17.7.0 shaders.
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutput.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Shadows.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/MetaInput.hlsl"
#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpLightsEval.hlsl"

struct BTAttributes
{
    float4 positionOS : POSITION;
    float3 normalOS   : NORMAL;
    float4 tangentOS  : TANGENT;
    float2 uv0        : TEXCOORD0;
    float2 uv1        : TEXCOORD1;
    float2 uv2        : TEXCOORD2;
    float4 color      : COLOR;
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

struct BTVaryings
{
    float4 positionCS : SV_POSITION;
    float3 positionWS : TEXCOORD0;
    float3 normalWS   : TEXCOORD1;
    float4 tangentWS  : TEXCOORD2;
    float2 uv0        : TEXCOORD3;
    float2 uv1        : TEXCOORD4;
    float2 uv2        : TEXCOORD5;
    float4 color      : TEXCOORD6;
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

// Retail's BT_Vegetation and BT_Vegetation_Combine vertex programs for _LOD1 + _NO_IMPOSTER (shrubs, too small for a distant imposter) lower the
// plant by 3 * _LodFade. QuadTreeNode raises _LodFade to 1 at two thirds of the tree distance, where QuadTreeData stops drawing the whole cell,
// so the plants are in the ground before they go. Without it whole cells of shrubs pop while the camera pans.
#if defined(BT_SHRUB_SINK)
float _LodFade;
#endif
void BTSinkShrub(inout BTAttributes input)
{
#if defined(BT_SHRUB_SINK)
    if (_LOD1 && _NO_IMPOSTER) input.positionOS.y -= 3.0 * _LodFade;
#endif
}

// Retail's BT_Vegetation and BT_Vegetation_Combine shadow pixel programs for _LOD1 clip against the 4x4 LOD dither mask by _LodFade, for trees
// and shrubs alike. QuadTreeData stops casting a whole cell's shadows at two thirds of the tree distance, where _LodFade reaches 1, so the shadows
// have dissolved before they go. Without it a cell's tree shadows switch on and off in one frame while the camera pans.
void BTClipFoliageShadowFade(float4 positionCS)
{
#if defined(BT_SHRUB_SINK)
    static const float bayer[16] = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 };
    if (_LOD1)
    {
        uint2 p = uint2(positionCS.xy) & 3u;
        clip(16.0 * (1.0 - _LodFade) - bayer[p.y * 4u + p.x] - 0.5);
    }
#endif
}

BTVaryings BTVertex(BTAttributes input)
{
    BTVaryings output = (BTVaryings)0;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);

    BTSinkShrub(input);
    VertexPositionInputs pos = GetVertexPositionInputs(input.positionOS.xyz);
    VertexNormalInputs nrm = GetVertexNormalInputs(input.normalOS, input.tangentOS);

    output.positionCS = pos.positionCS;
    output.positionWS = pos.positionWS;
    output.normalWS = nrm.normalWS;
    output.tangentWS = float4(nrm.tangentWS, input.tangentOS.w * GetOddNegativeScale());
    output.uv0 = input.uv0;
    output.uv1 = input.uv1;
    output.uv2 = input.uv2;
    output.color = input.color;
    return output;
}

half3 BTUnpackNormal(half4 packed, half scale)
{
    // Retail scales xy first and rebuilds z from the result; URP's UnpackNormalScale does it the other way round, which flattens every map whose scale is not 1.
    half2 b = (half2(packed.r * packed.a, packed.g) * 2.0h - 1.0h) * scale;
    return half3(b, sqrt(saturate(1.0h - dot(b, b))));
}

half3 BTTransformNormal(half3 normalTS, float3 normalWS, float4 tangentWS)
{
    float3 nWS = SafeNormalize(normalWS);
    float3 tangent = tangentWS.xyz;
    float tLen2 = dot(tangent, tangent);
    if (tLen2 < 1e-5)
        return nWS;
    tangent *= rsqrt(tLen2);
    float3 bitangent = tangentWS.w * cross(nWS, tangent);
    float bLen2 = dot(bitangent, bitangent);
    if (bLen2 < 1e-5)
        return nWS;
    bitangent *= rsqrt(bLen2);
    return SafeNormalize(TransformTangentToWorld(normalTS, half3x3(tangent, bitangent, nWS)));
}

void BTInitializeInputData(BTVaryings input, half3 normalWS, out InputData inputData)
{
    inputData = (InputData)0;
    inputData.positionWS = input.positionWS;
    inputData.positionCS = input.positionCS;
    inputData.normalWS = normalize(normalWS);
    inputData.geometricNormalWS = inputData.normalWS;
    inputData.viewDirectionWS = GetWorldSpaceNormalizeViewDir(input.positionWS);
    inputData.shadowCoord = TransformWorldToShadowCoord(input.positionWS);
    inputData.fogCoord = 0;
    inputData.vertexLighting = half3(0, 0, 0);
#if defined(_SCREEN_SPACE_IRRADIANCE)
    inputData.bakedGI = SampleScreenSpaceGI(input.positionCS.xy, GetInvPreExposureMultiplier());
#else
    // x PI: a23's GlobalIllumination multiplies by brdfData.diffuse, which now carries 1/pi; the ambient probe keeps a22's
    // scale (BTUrpLightBridge restores divideBakedOutputByPI for the retail bodies that read unity_SHAr directly).
    inputData.bakedGI = SampleSH(inputData.normalWS) * PI;
#endif
    inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(input.positionCS);
    inputData.shadowMask = half4(1, 1, 1, 1);
    inputData.preExposureMultiplier = 1.0;
}

half4 BTForwardFragmentSkin(BTVaryings input, SurfaceData surfaceData, half3 normalWS, half skinMask)
{
    InputData inputData;
    BTInitializeInputData(input, normalWS, inputData);
#if defined(_DBUFFER)
    ApplyDecalToSurfaceData(input.positionCS, surfaceData, inputData, false);
#endif
    half4 color = UniversalFragmentPBR(inputData, surfaceData, false, true, false, false, true, false, true);
#if SHADER_TARGET >= 45
    if (_BT_UrpLightCount > 0)
    {
        float3 btLit = EvaluateBTUrpLights(
            inputData.positionWS, inputData.normalWS, inputData.viewDirectionWS,
            surfaceData.albedo, surfaceData.metallic, surfaceData.smoothness, skinMask, true);
        color.rgb += half3(btLit);
    }
#endif
    return color;
}

half4 BTForwardFragment(BTVaryings input, SurfaceData surfaceData, half3 normalWS)
{
    return BTForwardFragmentSkin(input, surfaceData, normalWS, 0.0);
}

// u7-deferred-reflections-1: 1 while BTDeferredReflectionsFeature runs for the camera (set before the G-buffer, cleared after its
// composite). Retail's G-buffer carries no environment reflection; its deferred reflection pass adds it, so URP's must not be here too.
// u7-drefl-combat-2: 2 on the combat camera (the feature's Combat mode), where retail's combat reflection programs read the G-buffer
// (design .hermes/specs/2026-12-03-u7-drefl-combat-design.md, contract A'). The contract on that camera:
//   G3 (the lighting buffer at laydown) holds retail's meaning: irradiance x the writer's own retail occlusion factor + emission, never x
//   albedo (retail Standard o3 = SH x occlusion + emission; Mech = dynamic lightmap x occlusion; vegetation, road, scatter, terrain: no
//   occlusion factor, read from each writer's DEFERRED o3 in u7-drefl-combat-2 g3occ.tsv).
//   G1.g holds retail G1.y on URP-layout world pixels; only id-1 writers may write it (the mech shim: Mech Standard's heat mask). URP's
//   metallic pack leaves it 0 (GBufferOutput.hlsl), so on a pixel with no PORTRAIT/RING flag and no specular setup, G1.g != 0 only where
//   retail's material id is 1.
// A writer whose retail o3 carries no occlusion factor defines BT_RETAIL_G3_NO_OCCLUSION before including this file; Unity's built-in
// Standard (standard-urp-shim) defines BT_RETAIL_G3_UNITY_STANDARD: its retail deferred G3 is diffColor x SH x occlusion + emission.
float _BT_DeferredReflectionsOn;

// u7-irradiance-1 (design .hermes/reports/u7-irradiance-1/design.md): retail's urban irradiance writers. Under the global _BT_IRRADIANCE
// (IrradianceVolume), retail's Urban Building, Urban Prop and BT_Vegetation (_LOD0) DEFERRED programs write no ambient into G3 (o3.rgb = emission or
// 0) and mark the lighting target's alpha 2 or 3, the receive mask of Hidden/BT-IrradianceVolume, whose pass 1 then adds the volume's ambient cube.
// A writer that defines BT_RETAIL_IRRADIANCE_WRITER (and declares _BT_IRRADIANCE) does the same on the combat camera (flag 2): G3 = emission only,
// and the class value 0xC0 in _GBuffer0.a stands for the alpha (U7's lighting buffer has none; every single flag bit is taken). 0xC0 is the RING and
// PORTRAIT bits together, a value no other writer produces: readers test RING and PORTRAIT as exact values ((flags & 0xC0) == 0x40 / 0x80).
#if defined(BT_RETAIL_IRRADIANCE_WRITER) && defined(_BT_IRRADIANCE)
#define BT_IRRADIANCE_RECEIVER 1
#endif

GBufferFragOutput BTGBufferFragmentSkin(BTVaryings input, SurfaceData surfaceData, half3 normalWS, half skinMask)
{
    InputData inputData;
    BTInitializeInputData(input, normalWS, inputData);

    BRDFData brdf = InitializeBRDFData(surfaceData, false, false);
    Light mainLight = GetMainLight(inputData.shadowCoord, inputData.positionWS, inputData.shadowMask, true, false);
    MixRealtimeAndBakedGI(mainLight, inputData.normalWS, inputData.bakedGI);

    half3 gi;
    if (_BT_DeferredReflectionsOn > 1.5)
    {
        // Combat: retail's G3. bakedGI carries x PI for the 1/pi BRDF (BTInitializeInputData), so bakedGI / PI is retail's irradiance.
#if defined(BT_IRRADIANCE_RECEIVER)
        gi = 0;   // u7-irradiance-1: retail's _BT_IRRADIANCE o3.rgb carries no ambient; BTIrradianceVolumePass adds the volume's ambient
#elif defined(BT_RETAIL_G3_UNITY_STANDARD)
        gi = inputData.bakedGI * brdf.diffuse * surfaceData.occlusion;
#elif defined(BT_RETAIL_G3_NO_OCCLUSION)
        gi = inputData.bakedGI * INV_PI;
#else
        gi = inputData.bakedGI * INV_PI * surfaceData.occlusion;
#endif
    }
    else if (_BT_DeferredReflectionsOn > 0.5)
        // URP GlobalIllumination's indirect-diffuse term alone: EnvironmentBRDF's indirectDiffuse * brdf.diffuse (BRDF.hlsl:157), times
        // occlusion (GlobalIllumination.hlsl, return color * occlusion); the indirectSpecular term is dropped.
        gi = inputData.bakedGI * brdf.diffuse * surfaceData.occlusion;
    else
        gi = GlobalIllumination(brdf, (BRDFData)0, 0, inputData.bakedGI, surfaceData.occlusion,
            inputData.positionWS, inputData.normalWS, inputData.viewDirectionWS,
            inputData.normalizedScreenSpaceUV, false, true);

    half3 lighting = surfaceData.emission + gi;
    GBufferFragOutput output = PackGBuffersBRDFData(brdf, inputData, surfaceData.smoothness, lighting,
        surfaceData.occlusion, true, false, true);
    // In metallic workflow gBuffer1.b is unused by URP (0.0); carry retail's skin subsurface mask
    // to BTDeferredLights.shader without adding an extra MRT.
    output.gBuffer1.b = saturate(skinMask);
#if defined(BT_IRRADIANCE_RECEIVER)
    if (_BT_DeferredReflectionsOn > 1.5)
        output.gBuffer0.a = PackGBufferMaterialFlags(UnpackGBufferMaterialFlags(output.gBuffer0.a) | BT_GBUFFER_CLASS_IRRADIANCE);
#endif
    return output;
}

GBufferFragOutput BTGBufferFragment(BTVaryings input, SurfaceData surfaceData, half3 normalWS)
{
    return BTGBufferFragmentSkin(input, surfaceData, normalWS, 0.0);
}

// d3-visual-fix-41 (Sam D-20261201-2 "A"): retail's per-pixel G-buffer surface class (see BT_GBUFFER_CLASS_* above).
GBufferFragOutput BTGBufferFragmentSkinClass(BTVaryings input, SurfaceData surfaceData, half3 normalWS, half skinMask, uint btClass)
{
    GBufferFragOutput output = BTGBufferFragmentSkin(input, surfaceData, normalWS, skinMask);
    uint flags = UnpackGBufferMaterialFlags(output.gBuffer0.a);
    output.gBuffer0.a = PackGBufferMaterialFlags(flags | btClass);
    return output;
}

GBufferFragOutput BTGBufferFragmentClass(BTVaryings input, SurfaceData surfaceData, half3 normalWS, uint btClass)
{
    return BTGBufferFragmentSkinClass(input, surfaceData, normalWS, 0.0, btClass);
}

// u7-portrait-light-port-1 (Sam D-20261202-7 "B"; the W1 mapping of d3-visual-fix-47's ring writer). Under _PORTRAITCAM, bt-portrait and
// bt-characterstandard run retail's DEFERRED programs, which write retail's SimGame G-buffer (U6 bt-portrait.shader ps_6dc575f59c015af1,
// bt-characterstandard.shader ps_9371d5d3df35ba16 / ps_5af8138bb5f7a24e). BTDeferredLights.shader reads them back into retail's layout for
// retail's portrait light programs (bt-lightlegacy.shader ps_db289bf17859c2fa, ps_bcaca3a68e5494e2). Retail channel -> URP slot:
//   t0.rgb albedo            -> G0.rgb (sRGB 8-bit in both)
//   t2.w material id          -> G0.a flag bits 4-5, with BT_GBUFFER_CLASS_PORTRAIT. Retail's G2.a is the 2-bit alpha of RGB10A2, so the id is one of
//                                0, 1/3, 2/3, 1 (u7-portrait-light-port-1 final.md); URP's G2 is R8G8B8A8_SNorm here (m_AccurateGbufferNormals 0;
//                                DeferredLights.cs:172-173, DepthNormalOnlyPass.cs:56-57), which stores 2/3 as 85/127 and fails retail's
//                                `== 0.666666687`. The id rides in flag bits, as d3-visual-fix-41/-47 carry retail's id (BT_GBUFFER_CLASS_RING).
//                                URP reads flag bits 0-3 only (GBufferCommon.hlsl); on a portrait pixel bits 4-5 are the id, not STANDARD/CHARACTER.
//   t1 (second normal, smoothness, curvature) -> G1 unchanged (RGBA8 UNorm in both)
//   t2.xyz normal * 0.5 + 0.5 -> G2.rgb as the signed normal (URP's own SNorm form; retail RGB10 unorm, so 8 bits here)
//   t0.w occlusion            -> G2.a (URP's G0.a holds the flags)
//   t3 emission/ambient       -> colour target (retail writes 0 on the portrait programs)

GBufferFragOutput BTPortraitGBufferOutput(float4 t0, float4 t1, float4 t2, float4 t3, float depth)
{
    GBufferFragOutput o = (GBufferFragOutput)0;
    uint id = (uint)round(saturate(t2.w) * 3.0);
    o.gBuffer0 = half4(t0.rgb, PackGBufferMaterialFlags(BT_GBUFFER_CLASS_PORTRAIT | (id << 4)));
    o.gBuffer1 = half4(t1);
    o.gBuffer2 = half4(t2.xyz * 2.0 - 1.0, t0.w);
    o.color = half4(t3.rgb, 1.0h);
#if defined(GBUFFER_FEATURE_DEPTH)
    o.depth = depth;
#endif
    return o;
}

// Exact retail bt-deferredshading.shader (o2.w == 0.666666687, lines 20226-20339) foliage
// wrap-diffuse + backlit sunlight transmission. Added into surfaceData.emission so Deferred+
// trees receive retail's bright sunlit green needle translucency instead of dark Lambert shadows.
half3 BTFoliageTransmission(float3 positionWS, half3 normalWS, half3 albedo, half transmission)
{
    if (transmission <= 0.001) return half3(0, 0, 0);
    float4 shadowCoord = TransformWorldToShadowCoord(positionWS);
    Light mainLight = GetMainLight(shadowCoord, positionWS, half4(1, 1, 1, 1), true, false);
    half3 N = SafeNormalize(normalWS);
    half3 L = mainLight.direction;
    half ndlRaw = dot(N, L);
    half ndl = max(0.0, ndlRaw);
    half wrap = saturate((ndlRaw + 0.8) * 0.555555582);
    half wrap2 = wrap * wrap;
    half wrapNdotL = lerp(ndl, wrap2 * wrap2 * 1.38888896, transmission);
    half extraWrap = max(0.0, wrapNdotL - ndl);
    half backNdotL = saturate(-ndlRaw);
    half shadow = mainLight.shadowAttenuation;
    // Retail applies shadow attenuation to direct wrap and backlit transmission; keep 0.25 floor
    // on backlit fill to emulate retail's filtered exponential shadow map softness through canopies.
    // Retail math on retail radiance: the URP sun carries x pi for a23's 1/pi BRDF (BTUrpLightBridge.SunCompensation).
    mainLight.color *= INV_PI;
    half3 wrapTerm = albedo * mainLight.color * (extraWrap * shadow * (1.0 - 0.25 * transmission));
    half3 backTerm = albedo * mainLight.color * (backNdotL * transmission * 0.5 * lerp(0.25, 1.0, shadow));
    return wrapTerm + backTerm;
}

// Depth-only / shadow caster helpers.
void BTAlphaClip(half alpha, half cutoff)
{
#if defined(_ALPHATEST_ON)
    clip(alpha - cutoff);
#endif
}

float4 BTDepthVertex(BTAttributes input) : SV_POSITION
{
    UNITY_SETUP_INSTANCE_ID(input);
    return TransformObjectToHClip(input.positionOS.xyz);
}

// Meta (GI / Surface Cache GI) vertex position.
float4 BTMetaVertex(BTAttributes input) : SV_POSITION
{
    return UnityMetaVertexPosition(input.positionOS.xyz, input.uv1, input.uv2, unity_LightmapST);
}

// Sequential 8-layer terrain height blend shared by BTUrpTerrain.hlsl and BTUrpTerrainLegacy.hlsl.
void BTTerrainBlendWeightsWith(float4 w0, float4 w1, float4 h0, float4 h1, float heightBlend, out float4 outW0, out float4 outW1)
{
    float wv[8] = { w0.x, w0.y, w0.z, w0.w, w1.x, w1.y, w1.z, w1.w };
    float hv[8] = { h0.x, h0.y, h0.z, h0.w, h1.x, h1.y, h1.z, h1.w };
    float ow[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };

    float blend = max(abs(heightBlend), 0.001);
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
#endif
