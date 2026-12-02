#ifndef BT_URP_SPACE_INCLUDED
#define BT_URP_SPACE_INCLUDED

// Shared plumbing for the Tier 2 BattleTech URP 17.7.0 space, planet, starmap and
// flare shaders. Every helper is portable URP HLSL: texture macros, SRP matrices and
// URP light/fog accessors only. BiRP CG globals are never referenced here.
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"

// HBS runtime globals. These are set by Shader.SetGlobal* from the space / atmosphere /
// mood controllers; unbound reads return zero, which each consumer treats as "no override".
float4 _BT_SunlightColor;
float3 _BT_SunlightDirection;
float4 _BT_SunlightFlare;
float _BT_SunlightIntensity;
float _BT_JumpSpaceGlow;
float4 _BT_GlobalWind;
float4 _BT_Exposure;          // x = exposure value, w = enabled

// Direction from the shaded point toward the sun. Retail used _WorldSpaceLightPos0 in the
// BiRP path and the negative mood sun vector under _BT_SUNLIGHT_CONTROL.
float3 BTSpaceSunDirection()
{
#ifdef _BT_SUNLIGHT_CONTROL
    return normalize(-_BT_SunlightDirection.xyz);
#else
    return normalize(_MainLightPosition.xyz);
#endif
}

half3 BTSpaceSunColor()
{
#ifdef _BT_SUNLIGHT_CONTROL
    return _BT_SunlightColor.rgb;
#else
    // Retail radiance: the URP sun carries x pi for a23's 1/pi BRDF (BTUrpLightBridge.SunCompensation).
    return _MainLightColor.rgb * INV_PI;
#endif
}

// Mood/HDR sun colour with the intensity scalar applied where a shader needs it.
half3 BTSpaceSunColorScaled()
{
    half3 c = BTSpaceSunColor();
#ifdef _BT_SUNLIGHT_CONTROL
    c *= max(_BT_SunlightIntensity, 1.0);
#endif
    return c;
}

// Shared full-screen / quad vertex for starmap, flare, bake and utility passes.
struct BTSpaceQuadAttributes
{
    float4 positionOS : POSITION;
    float2 uv         : TEXCOORD0;
};

struct BTSpaceQuadVaryings
{
    float4 positionCS : SV_POSITION;
    float2 uv         : TEXCOORD0;
};

BTSpaceQuadVaryings BTSpaceQuadVertex(BTSpaceQuadAttributes input)
{
    BTSpaceQuadVaryings output = (BTSpaceQuadVaryings)0;
    output.positionCS = TransformObjectToHClip(input.positionOS.xyz);
    output.uv = input.uv;
    return output;
}

half3 BTSpaceApplyFog(half3 color, float4 positionCS)
{
#ifdef _FOG_ON
    return MixFog(color, ComputeFogFactor(positionCS.z));
#else
    return color;
#endif
}

float BTSpaceLinearEyeDepth(float rawDepth)
{
    return LinearEyeDepth(rawDepth, _ZBufferParams);
}

float BTSpaceFragmentEyeDepth(float3 positionWS)
{
    return -TransformWorldToView(positionWS).z;
}

// 1 = visible, 0 = hidden behind opaque geometry. An unbound depth texture reads 0 and the
// fragment is treated as visible so a bake with no depth bound still draws.
half BTSpaceDepthVisible(float2 screenUV, float3 positionWS, float bias)
{
    float sceneDepth = BTSpaceLinearEyeDepth(SampleSceneDepth(screenUV));
    if (sceneDepth <= 0.0)
        return 1.0;
    return sceneDepth + bias < BTSpaceFragmentEyeDepth(positionWS) ? 0.0 : 1.0;
}

// Henyey-Greenstein phase function used by atmosphere, ice and sun-scattering passes.
float BTSpaceHGPhase(float cosTheta, float g)
{
    float g2 = g * g;
    float denom = max(1.0 + g2 - 2.0 * g * cosTheta, 1e-4);
    return (1.0 - g2) / (4.0 * PI * pow(denom, 1.5));
}

// Rayleigh-style phase blend used by the planet atmosphere shells (matches the retail
// two-lobe G/G2 blend with a Rayleigh limit at 3/(16 pi)).
float BTSpaceAtmospherePhase(float cosTheta, float g, float g2, float blend)
{
    float mie = BTSpaceHGPhase(cosTheta, g);
    float mie2 = BTSpaceHGPhase(cosTheta, g2);
    float rayleigh = 3.0 / (16.0 * PI) * (1.0 + cosTheta * cosTheta);
    return lerp(mie, mie2, saturate(blend)) + rayleigh;
}

// Wrapped diffuse term: retail planet surfaces mix the night side up from zero so a
// terminator does not cut to black.
half3 BTSpaceWrappedDiffuse(half3 normalWS, half3 sunDir, half3 sunColor, half wrap)
{
    half ndl = dot(normalWS, sunDir);
    half lit = saturate((ndl + wrap) / (1.0 + wrap));
    return sunColor * lit;
}

// Value noise / fbm used by the procedural planet surfaces when a 3D noise texture is
// unbound, and by the starmap backgrounds.
float BTSpaceHash12(float2 p)
{
    float3 p3 = frac(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return frac((p3.x + p3.y) * p3.z);
}

float BTSpaceHash13(float3 p)
{
    p = frac(p * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return frac((p.x + p.y) * p.z);
}

float BTSpaceValueNoise3(float3 p)
{
    float3 i = floor(p);
    float3 f = frac(p);
    f = f * f * (3.0 - 2.0 * f);
    float n000 = BTSpaceHash13(i + float3(0, 0, 0));
    float n100 = BTSpaceHash13(i + float3(1, 0, 0));
    float n010 = BTSpaceHash13(i + float3(0, 1, 0));
    float n110 = BTSpaceHash13(i + float3(1, 1, 0));
    float n001 = BTSpaceHash13(i + float3(0, 0, 1));
    float n101 = BTSpaceHash13(i + float3(1, 0, 1));
    float n011 = BTSpaceHash13(i + float3(0, 1, 1));
    float n111 = BTSpaceHash13(i + float3(1, 1, 1));
    float nx00 = lerp(n000, n100, f.x);
    float nx10 = lerp(n010, n110, f.x);
    float nx01 = lerp(n001, n101, f.x);
    float nx11 = lerp(n011, n111, f.x);
    float nxy0 = lerp(nx00, nx10, f.y);
    float nxy1 = lerp(nx01, nx11, f.y);
    return lerp(nxy0, nxy1, f.z);
}

float BTSpaceFbm3(float3 p, int octaves)
{
    float sum = 0.0;
    float amp = 0.5;
    for (int i = 0; i < 5; i++)
    {
        if (i >= octaves)
            break;
        sum += BTSpaceValueNoise3(p) * amp;
        p *= 2.03;
        amp *= 0.5;
    }
    return sum;
}

// Triplanar 2D sample. Weighted by the fourth power of the normal so the dominant axis
// wins; the retail planet shaders used the same projection.
half4 BTSpaceTriplanar(TEXTURE2D_PARAM(tex, samp), float3 positionWS, float3 normalWS, float scale)
{
    float3 weights = pow(abs(normalWS), 4.0);
    weights /= max(weights.x + weights.y + weights.z, 1e-4);
    half4 cx = SAMPLE_TEXTURE2D(tex, samp, positionWS.zy * scale);
    half4 cy = SAMPLE_TEXTURE2D(tex, samp, positionWS.xz * scale);
    half4 cz = SAMPLE_TEXTURE2D(tex, samp, positionWS.xy * scale);
    return cx * weights.x + cy * weights.y + cz * weights.z;
}

half3 BTSpaceTriplanarNormal(TEXTURE2D_PARAM(tex, samp), float3 positionWS, float3 normalWS, float scale, half strength)
{
    float3 weights = pow(abs(normalWS), 4.0);
    weights /= max(weights.x + weights.y + weights.z, 1e-4);
    half3 nx = UnpackNormalScale(SAMPLE_TEXTURE2D(tex, samp, positionWS.zy * scale), strength);
    half3 ny = UnpackNormalScale(SAMPLE_TEXTURE2D(tex, samp, positionWS.xz * scale), strength);
    half3 nz = UnpackNormalScale(SAMPLE_TEXTURE2D(tex, samp, positionWS.xy * scale), strength);
    half3 blended = nx * weights.x + ny * weights.y + nz * weights.z;
    return normalize(normalWS + half3(blended.xy, 0.0) * 0.5);
}

// Ray/sphere test in world space. Returns true when the ray hits and writes the two
// parametric distances; t0 may be negative for a ray that starts inside the sphere.
bool BTSpaceRaySphere(float3 origin, float3 dir, float3 center, float radius, out float t0, out float t1)
{
    float3 oc = origin - center;
    float b = dot(oc, dir);
    float c = dot(oc, oc) - radius * radius;
    float h = b * b - c;
    if (h < 0.0)
    {
        t0 = 0.0;
        t1 = 0.0;
        return false;
    }
    h = sqrt(h);
    t0 = -b - h;
    t1 = -b + h;
    return true;
}

// Single star layer for the space backgrounds and star-vertex shaders. uv is in 0..1;
// density is stars per unit cell edge, size is the core radius in cell units.
half3 BTSpaceStarLayer(float2 uv, float density, float size, float seed, float time)
{
    float2 p = uv * density + seed;
    float2 cell = floor(p);
    float2 f = frac(p);
    float best = 0.0;
    for (int y = -1; y <= 1; y++)
    {
        for (int x = -1; x <= 1; x++)
        {
            float2 c = cell + float2(x, y);
            float h = BTSpaceHash12(c + seed * 17.13);
            float2 centre = float2(BTSpaceHash12(c + 3.7 + seed), BTSpaceHash12(c + 11.1 - seed));
            float2 delta = float2(x, y) + centre - f;
            float d = length(delta);
            float twinkle = 0.75 + 0.25 * sin(time * 2.0 + h * 31.0);
            float core = saturate(1.0 - d / max(size, 1e-4));
            best = max(best, core * core * h * twinkle);
        }
    }
    half3 tint = lerp(half3(0.7, 0.8, 1.0), half3(1.0, 0.85, 0.6), BTSpaceHash12(cell + seed));
    return tint * best;
}

// Soft round flare falloff shared by the sun/lens/explosion flare family.
half BTSpaceFlareFalloff(float2 delta, float radius)
{
    float d = length(delta) / max(radius, 1e-4);
    return saturate(1.0 - d * d) * saturate(1.0 - d * d);
}
#endif
