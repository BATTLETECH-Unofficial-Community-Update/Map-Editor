#ifndef BT_URP_LIGHTS_EVAL_INCLUDED
#define BT_URP_LIGHTS_EVAL_INCLUDED

#if SHADER_TARGET >= 45
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Shadows.hlsl"

// Exact retail BTLight GPU record (128 bytes = 8 float4s), populated by BTDeferredLightsFeature /
// BTUrpLightBridge and evaluated with retail bt-drawlights.shader math (Point, Spot, Area, Linear).
struct BTUrpLightGpu
{
    float4 posRadius;    // xyz = world pos (or Linear segment start p0), w = radius
    float4 colorSpec;    // rgb = linearColor * (I / norm) / 3000, w = contributeSpecular (1 or 0)
    float4 params;       // x = attenuationOffset, y = lightType (0=Point,1=Spot,2=Area,3=Linear), z = spotInnerRatio, w = length
                         // y = 4: authored Unity Spot Light, no BTLight (x = 1 / range^2; colorSpec = authored radiance; worldToLight = BiRP spot unity_WorldToLight)
    float4 dirShadow;    // xyz = world forward (Linear/Spot), w = URP additional light index for shadow (-1 if none)
    float4x4 worldToLight; // Spot GL.GetGPUProjectionMatrix(proj, false) * worldToCamera
};

StructuredBuffer<BTUrpLightGpu> _BT_UrpLights;
// Retail's default spot cookie, "Soft" (128x128 Alpha8, bilinear, clamp) = URP Textures/SpotConeFalloff.png byte for byte, assigned on
// BTDeferredLightsFeature.spotCone. Whatever format the importer gives it, the alpha is read as dot(sample, _BT_SpotConeMask): C# sets
// (0,0,0,1) for Alpha8 and (1,0,0,0) for R8 or grey RGB(A). The sampler is inline linear-clamp, not the texture's own settings.
TEXTURE2D(_BT_SpotCone);
SAMPLER(sampler_BT_SpotConeLinearClamp);
float4 _BT_SpotConeMask;
int _BT_UrpLightCount;

inline float BTPow5(float x)
{
    float x2 = x * x;
    return x2 * x2 * x;
}

// Exact retail Disney diffuse + GGX specular + Skin wrap/SSS (bt-drawlights.shader:256-322).
float3 BTUrpEvaluatePointSpotBRDF(
    float3 N,
    float3 V,
    float3 L,
    float3 diffAlbedo,
    float3 F0,
    float perceptualRoughness,
    float skinMask,
    float3 radiance,
    float specEnable)
{
    float NdotV_raw = dot(N, V);
    float NdotV = saturate(NdotV_raw);
    float3 Nspec = (NdotV_raw < 0.0) ? (N + V * (1e-5 - NdotV_raw)) : N;

    float roughness = perceptualRoughness * perceptualRoughness;
    float a2 = roughness * roughness;
    float NdotL_raw = dot(N, L);
    float NdotL = max(0.0, NdotL_raw);

    float3 sssBack = 0.0;
    if (skinMask > 0.001)
    {
        float wrap = saturate((NdotL_raw + 0.8) * 0.555555582);
        wrap = wrap * wrap;
        wrap = wrap * wrap * 1.38888896;
        NdotL = lerp(NdotL, wrap, skinMask);
        float backNdotL = saturate(dot(N, -L));
        sssBack = 0.25 * backNdotL * diffAlbedo * radiance * skinMask;
    }

    float3 H = L + V;
    float hLen2 = max(0.001, dot(H, H));
    H *= rsqrt(hLen2);

    float NdotH = max(0.0, dot(Nspec, H));
    float LdotH = max(0.0, dot(L, H));

    // Smith GGX visibility (bt-drawlights.shader:286-290)
    float oneMinusR = 1.0 - roughness;
    float visV = NdotV * oneMinusR + roughness;
    float visL = NdotL * oneMinusR + roughness;
    float Vterm = 0.5 / (NdotL * visV + NdotV * visL + 1e-5);

    // GGX NDF (bt-drawlights.shader:291-294)
    float dDenom = (NdotH * a2 - NdotH) * NdotH + 1.0;
    float Dterm = (0.318309873 * a2) / (dDenom * dDenom + 1e-7);

    // Disney diffuse with Frostbite energy term (bt-drawlights.shader:295-306)
    float fd90Minus1 = (2.0 * LdotH * LdotH * roughness + 0.5 * roughness) - 1.0;
    float fl5 = BTPow5(1.0 - NdotL);
    float fv5 = BTPow5(1.0 - NdotV);
    float diffFactor = (1.0 + fd90Minus1 * fl5) * (1.0 + fd90Minus1 * fv5) * (1.0 - 0.337748349 * roughness);

    float specTerm = max(0.0, 3.14159274 * Vterm * Dterm * NdotL);
    float f5 = BTPow5(1.0 - LdotH);
    float3 fresnel = lerp(F0, 1.0.xxx, f5);

    float3 diffuse = diffAlbedo * (radiance * (diffFactor * NdotL));
    float3 specular = fresnel * (radiance * specTerm) * specEnable;
    return diffuse + specular + sssBack;
}

// Exact retail Linear tube light (bt-drawlights.shader:462-601).
float3 BTUrpEvaluateLinearLight(
    BTUrpLightGpu light,
    float3 posWS,
    float3 N,
    float3 V,
    float3 diffAlbedo,
    float3 F0,
    float perceptualRoughness)
{
    float radius = max(0.01, light.posRadius.w);
    float invR2 = 1.0 / (radius * radius);
    float3 p0 = light.posRadius.xyz;
    float3 p1 = p0 + light.dirShadow.xyz * light.params.w;

    float3 L0 = p0 - posWS;
    float3 L1 = p1 - posWS;
    float len0 = length(L0);
    float len1 = length(L1);
    float distFactor = sqrt(max(0.0, 0.5 * (len0 * len1 + dot(L0, L1)) * invR2));
    if (distFactor >= 1.0)
        return 0.0;

    float atten = 1.04166675 * (1.0 / ((4.0 * distFactor + 1.0) * (4.0 * distFactor + 1.0)) - 0.04);
    float3 radiance = light.colorSpec.rgb * max(0.0, atten);

    // Tube irradiance NdotL (bt-drawlights.shader:500-506)
    float NdotL = saturate(dot(L0, N) / max(2.0 * len0, 1e-4) + dot(L1, N) / max(2.0 * len1, 1e-4));

    // Representative point along segment for specular (bt-drawlights.shader:507-537)
    float3 R = reflect(-V, N);
    float3 Ld = L1 - L0;
    float RdotL0 = dot(R, L0);
    float RdotLd = dot(R, Ld);
    float L0dotLd = dot(L0, Ld);
    float LddotLd = dot(Ld, Ld);
    float num = L0dotLd * RdotL0 - RdotLd * dot(L0, L0);
    float den = L0dotLd * RdotLd - LddotLd * RdotL0;
    float t = (abs(den) > 1e-6) ? saturate(num / den) : 0.5;
    float side = dot(cross(L0, Ld), cross(Ld, R));
    if (side < 0.0) t = 1.0 - t;
    float3 closest = L0 + Ld * t;
    float3 centerToRay = dot(closest, R) * R - closest;
    float ctrLen = max(length(centerToRay), 1e-4);
    closest += centerToRay * min(1.0, 0.1 / ctrLen);
    float closestLen = max(length(closest), 1e-4);
    float3 Lspec = closest / closestLen;

    float roughness = perceptualRoughness * perceptualRoughness;
    float a2 = roughness * roughness;
    float NdotV = saturate(dot(N, V));
    float3 H = normalize(V + Lspec);
    float NdotH = max(0.0, dot(N, H));
    float LdotH = max(0.0, dot(Lspec, H));

    float k = 0.5 * roughness;
    float oneMinusK = 1.0 - k;
    float Vterm = 1.0 / ((NdotL * oneMinusK + k) * (NdotV * oneMinusK + k) + 1e-5);

    float alphaPrime = min(1.0, roughness + 0.1 / max(2.0 * closestLen, 1e-4));
    float dDenom = max(1e-6, NdotH * NdotH * (a2 - 1.0) + 1.0);
    float Dterm = (a2 * a2) / (3.14159274 * dDenom * dDenom * alphaPrime * alphaPrime);

    float fd90Minus1 = LdotH * LdotH * perceptualRoughness - 0.5;
    float diffFactor = (1.0 + fd90Minus1 * BTPow5(1.0 - NdotL)) * (1.0 + fd90Minus1 * BTPow5(1.0 - NdotV));

    float specTerm = max(0.0, 0.785398185 * Vterm * Dterm * NdotL);
    float3 fresnel = lerp(F0, 1.0.xxx, BTPow5(1.0 - LdotH));

    // Retail scales Linear diffuse albedo by 25.0 (bt-drawlights.shader:463)
    float3 diffuse = (25.0 * diffAlbedo) * (radiance * (diffFactor * NdotL));
    float3 specular = fresnel * (radiance * specTerm) * light.colorSpec.w;
    return diffuse + specular;
}

// Retail's authored Unity Spot Light, as lit by the BiRP deferred replacement Hidden/BT-DeferredShading
// (bt-deferredshading.shader:9002-9017, no-shadow _SPACE twin; the ground twin :763 and the shadowed twins :9766/:10034 carry the
// same term, the shadowed ones times the shadow product):
//   x   = d^2 * _LightPos.w                       (_LightPos.w = 1 / range^2)
//   att = _LightTextureB0.Sample(x).r * _LightTexture0.SampleBias(lc.xy / lc.z, -8).a * (lc.z < 0)   // lc.z < 0 = in front of the light
//   rad = _LightColor.rgb * att                   (_LightColor = GammaToLinear(light.color * authored intensity): retail runs
//                                                  m_LightsUseLinearIntensity = False, U6 ProjectSettings/GraphicsSettings.asset:149)
// No 1/3000, no pi, no 8x: those belong to BTLight records and the URP sun. The Lambert/GGX body that consumes rad is
// BTUrpEvaluatePointSpotBRDF, the same constants as bt-deferredshading.shader:9166-9227.

// _LightTextureB0: Unity's engine-generated range LUT. URP records the same curve as its Built-in compatible Quadratic falloff
// (RealtimeLights.hlsl:56-60, 1 / (1 + 25 x) * saturate((1 - x) * 2.7777778)); the BiRP texture's bytes are not in the repo.
float BTUrpSpotRangeLut(float x)
{
    return (1.0 / (1.0 + 25.0 * x)) * saturate((1.0 - x) * 2.7777778);
}

float3 BTUrpEvaluateAuthoredSpot(
    BTUrpLightGpu light,
    float3 posWS,
    float3 N,
    float3 V,
    float3 diffAlbedo,
    float3 F0,
    float perceptualRoughness,
    float skinMask,
    bool sampleShadows)
{
    float3 toPixel = posWS - light.posRadius.xyz;
    float d2 = dot(toPixel, toPixel);
    float x = d2 * light.params.x;
    if (x >= 1.0)
        return 0.0;

    // BiRP's spot unity_WorldToLight (light.worldToLight, built by UploadLightsForCamera): w = -(distance along the light axis), and the
    // engine library keeps the term where w < 0 (UnityDeferredLibrary.cginc:168, retail SH:9012-9014 cmp(r5.z < 0)), i.e. in front of the
    // light; uv = xy / w is the _LightTexture0 coordinate (retail SH:9006-9010 read rows 0, 1 and 3 only). SampleBias(uv, -8) on a 128x128
    // texture (retail has the full 8-level chain) reads mip 0 unless one pixel spans more than 256 texels (the whole cone smaller than a pixel).
    // LOD 0 with an inline linear-clamp sampler is the same fetch whatever mips or sampler settings the imported texture has.
    float4 lc = mul(light.worldToLight, float4(posWS, 1.0));
    if (lc.w >= 0.0)
        return 0.0;
    float cone = dot(SAMPLE_TEXTURE2D_LOD(_BT_SpotCone, sampler_BT_SpotConeLinearClamp, lc.xy / lc.w, 0), _BT_SpotConeMask);
    float att = BTUrpSpotRangeLut(x) * cone;
    if (att <= 1e-6)
        return 0.0;

    float3 L = -toPixel * rsqrt(max(d2, 1e-6));
    int urpLightIdx = (int)(light.dirShadow.w + (light.dirShadow.w >= 0.0 ? 0.5 : -0.5));
    if (sampleShadows && urpLightIdx >= 0)
    {
        att *= SampleAdditionalLightRealtimeShadow(urpLightIdx, posWS, L, N);
        if (att <= 1e-6)
            return 0.0;
    }

    float3 radiance = light.colorSpec.rgb * att;
    return BTUrpEvaluatePointSpotBRDF(N, V, L, diffAlbedo, F0, perceptualRoughness, skinMask, radiance, light.colorSpec.w);
}

float3 EvaluateBTUrpLights(
    float3 posWS,
    float3 N,
    float3 V,
    float3 albedo,
    float metallic,
    float smoothness,
    float skinMask,
    bool sampleShadows)
{
    int count = min(_BT_UrpLightCount, 256);
    if (count <= 0)
        return 0.0;

    float3 F0 = lerp(float3(0.04, 0.04, 0.04), albedo, metallic);
    // Retail's diffuse albedo: albedo * (0.96 - 0.96 * metallic) (bt-deferredshading.shader:9023-9024, bt-drawlights.shader:187).
    float3 diffAlbedo = albedo * (0.96 - 0.96 * metallic);
    float perceptualRoughness = clamp(1.0 - smoothness, 0.04, 1.0);

    float3 accum = 0.0;
    float3 accumAuthored = 0.0; // retail deferred-shading radiance: outside the bt-drawlights 8x below
    [loop]
    for (int i = 0; i < count; i++)
    {
        BTUrpLightGpu light = _BT_UrpLights[i];
        int ltype = (int)(light.params.y + 0.5);

        if (ltype == 3)
        {
            accum += BTUrpEvaluateLinearLight(light, posWS, N, V, diffAlbedo, F0, perceptualRoughness);
            continue;
        }

        if (ltype == 4)
        {
            accumAuthored += BTUrpEvaluateAuthoredSpot(light, posWS, N, V, diffAlbedo, F0, perceptualRoughness, skinMask, sampleShadows);
            continue;
        }

        float radius = max(0.01, light.posRadius.w);
        float3 toPixel = posWS - light.posRadius.xyz;
        float d2 = dot(toPixel, toPixel);
        float r2 = radius * radius;
        if (d2 >= r2)
            continue;

        // Exact retail attenuation (bt-drawlights.shader:246-253):
        //   win = saturate(1 - (max(0.1, d^2) / r^2)^2)^2
        //   atten = win / (r * attenuationOffset + max(0.1, d^2))
        float d2c = max(0.1, d2);
        float ratio = d2c / r2;
        float win = max(0.0, 1.0 - ratio * ratio);
        win *= win;
        float atten = win / (radius * light.params.x + d2c);

        if (ltype == 1)
        {
            // Exact retail Spotlight NDC cone (bt-drawlights.shader:349-384)
            float4 clip = mul(light.worldToLight, float4(posWS, 1.0));
            if (clip.w <= 1e-5)
                continue;
            float3 ndc = clip.xyz / clip.w;
            if (ndc.z <= 0.0 || abs(ndc.x) > 1.0 || abs(ndc.y) > 1.0)
                continue;
            float radial = min(1.0, length(ndc.xy));
            float innerRatio = min(0.99, light.params.z);
            float t = saturate((1.0 - radial) / max(1e-4, 1.0 - innerRatio));
            float spot = t * t * (3.0 - 2.0 * t);
            atten *= spot;
            if (atten <= 1e-6)
                continue;

            int urpLightIdx = (int)(light.dirShadow.w + (light.dirShadow.w >= 0.0 ? 0.5 : -0.5));
            if (sampleShadows && urpLightIdx >= 0)
            {
                float3 Ldir = -toPixel * rsqrt(max(d2, 1e-6));
                half sh = SampleAdditionalLightRealtimeShadow(urpLightIdx, posWS, Ldir, N);
                atten *= sh;
                if (atten <= 1e-6)
                    continue;
            }
        }

        if (atten <= 1e-6)
            continue;

        float3 L = -toPixel * rsqrt(max(d2, 1e-6));
        float3 radiance = light.colorSpec.rgb * atten;
        accum += BTUrpEvaluatePointSpotBRDF(N, V, L, diffAlbedo, F0, perceptualRoughness, skinMask, radiance, light.colorSpec.w);
    }

    // Exact retail 8.0x output multiplier (bt-drawlights.shader:602)
    return max(0.0, 8.0 * accum + accumAuthored);
}
#else
float3 EvaluateBTUrpLights(
    float3 posWS, float3 N, float3 V, float3 albedo,
    float metallic, float smoothness, float skinMask, bool sampleShadows)
{
    return 0.0;
}
#endif

#endif
