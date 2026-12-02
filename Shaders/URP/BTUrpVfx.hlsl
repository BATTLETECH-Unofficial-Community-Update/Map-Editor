#ifndef BT_URP_VFX_INCLUDED
#define BT_URP_VFX_INCLUDED

// Shared transparent-VFX plumbing for the Tier 1 BattleTech URP 17.7.0 shaders.
// Soft-particle depth fade, scene depth, fog and blackbody helpers are kept here so
// every BattleTech/VFX shader uses portable URP macros rather than BiRP CG globals.
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareOpaqueTexture.hlsl"

struct BTVfxAttributes
{
    float4 positionOS : POSITION;
    float3 normalOS   : NORMAL;
    float4 color      : COLOR;
    float2 uv0        : TEXCOORD0;
    float2 uv1        : TEXCOORD1;
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

struct BTVfxVaryings
{
    float4 positionCS : SV_POSITION;
    float3 positionWS : TEXCOORD0;
    float3 normalWS   : TEXCOORD1;
    float4 color      : COLOR;
    float2 uv0        : TEXCOORD2;
    float2 uv1        : TEXCOORD3;
    float4 screenUV   : TEXCOORD4;
    float4 fogCoord   : TEXCOORD5; // retail forward fog (_BT_FORWARD_FOG): screen position xy, eye depth over far, clip w
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

BTVfxVaryings BTVfxVertex(BTVfxAttributes input)
{
    BTVfxVaryings output = (BTVfxVaryings)0;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);

    VertexPositionInputs pos = GetVertexPositionInputs(input.positionOS.xyz);
    output.positionCS = pos.positionCS;
    output.positionWS = pos.positionWS;
    output.normalWS = TransformObjectToWorldNormal(input.normalOS);
    output.color = input.color;
    output.uv0 = input.uv0;
    output.uv1 = input.uv1;
    output.screenUV = ComputeScreenPos(pos.positionCS);
#if defined(_BT_FORWARD_FOG)
    // The forward-fog variants of retail's BattleTech/VFX vertex and domain programs (bt-vfx-alpha ds o3): ComputeScreenPos xy, eye depth times _ProjectionParams.w (1 / far), clip w.
    output.fogCoord = float4(output.screenUV.xy, -(TransformWorldToView(pos.positionWS).z * _ProjectionParams.w), pos.positionCS.w);
#endif
    return output;
}

float BTVfxFragEyeDepth(float3 positionWS)
{
    return -TransformWorldToView(positionWS).z;
}

float BTVfxSceneEyeDepth(float2 screenUV)
{
    return LinearEyeDepth(SampleSceneDepth(screenUV), _ZBufferParams);
}

// Retail soft particles fade against the opaque depth buffer. URP's depth texture is
// always declared; an unbound texture reads 0, in which case the fade is disabled.
half BTVfxDepthFade(float4 screenUV, float3 positionWS, float fadeDistance)
{
    float2 uv = screenUV.xy / max(screenUV.w, 1e-5);
    float sceneDepth = BTVfxSceneEyeDepth(uv);
    float fragDepth = BTVfxFragEyeDepth(positionWS);
    float denom = max(abs(fadeDistance), 1e-4);
    half fade = saturate((sceneDepth - fragDepth) / denom);
    return sceneDepth <= 0.0 ? 1.0 : fade;
}

half BTVfxSceneOccluded(float4 screenUV, float3 positionWS)
{
    float2 uv = screenUV.xy / max(screenUV.w, 1e-5);
    return BTVfxSceneEyeDepth(uv) + 0.01 < BTVfxFragEyeDepth(positionWS) ? 1.0 : 0.0;
}

half3 BTVfxApplyFog(half3 color, float clipZ)
{
    return MixFog(color, ComputeFogFactor(clipZ));
}

// Retail's forward fog on transparents (FogScattering enables _BT_FORWARD_FOG for the fogged camera's render, OnPreRender to OnPostRender, and binds _FogIntegration3D in
// OnRenderImage): the pixel program samples the integrated volume at its own screen uv and slice and replaces colour with colour * transmittance + inscatter.
// d3-visual-fix-35: the block between the markers is retail's operation sequence (bt-vfx-alpha ps e30ffcc450370031) with the URP spelling of the Sample; check it with
// tools/scgi-parity/forward_fog_tail.py (dataflow identity against every retail ps that samples _FogIntegration3D).
TEXTURE3D(_FogIntegration3D); SAMPLER(sampler_FogIntegration3D);
float3 _VolumeSize;

#define cmp -
half3 BTVfxForwardFog3D(half3 colour, float4 v3)
{
    // BEGIN retail-fog-tail
    float4 r1, r2, r3;
    r1.xy = v3.xy / v3.ww;
    r1.w = 8 * v3.z;
    r2.xy = cmp(v3.zz < float2(0.0625,0.1875));
    r2.z = 0.5 / _VolumeSize.z;
    r2.zw = float2(0.5,0.75) + r2.zz;
    r3.xy = float2(-0.0625,-0.1875) + v3.zz;
    r3.zw = float2(0.75,1) + -r2.zw;
    r3.xy = r3.xy * r3.zw;
    r2.zw = r3.xy * float2(8,1.23076928) + r2.zw;
    r2.y = r2.y ? r2.z : r2.w;
    r1.z = r2.x ? r1.w : r2.y;
    r1.xyzw = SAMPLE_TEXTURE3D(_FogIntegration3D, sampler_FogIntegration3D, r1.xyz).xyzw;
    return colour * r1.www + r1.xyz;
    // END retail-fog-tail
}
#undef cmp

half3 BTVfxApplyForwardFog(half3 color, BTVfxVaryings input)
{
#if defined(_BT_FORWARD_FOG) && defined(_FOG_3D)
    return BTVfxForwardFog3D(color, input.fogCoord);
#else
    return BTVfxApplyFog(color, input.positionCS.z);
#endif
}

half3 BTVfxApplyFogWS(half3 color, float3 positionWS)
{
    return MixFog(color, ComputeFogFactor(TransformWorldToHClip(positionWS).z));
}

// Tanner Helland's blackbody approximation, used by fire, explosion and muzzle VFX.
half3 BTVfxBlackbody(float kelvin)
{
    float t = clamp(kelvin, 1000.0, 40000.0) / 100.0;
    float r, g, b;
    if (t <= 66.0) r = 255.0;
    else r = 329.698727446 * pow(max(t - 60.0, 1e-3), -0.1332047592);
    if (t <= 66.0) g = 99.4708025861 * log(max(t, 1.0)) - 161.1195681661;
    else g = 288.1221695283 * pow(max(t - 60.0, 1e-3), -0.0755148492);
    if (t >= 66.0) b = 255.0;
    else if (t <= 19.0) b = 0.0;
    else b = 138.5177312231 * log(max(t - 10.0, 1e-3)) - 305.0447927307;
    return saturate(half3(r, g, b) / 255.0);
}

half BTVfxStrobe(float frequency, float cap)
{
    float strobe = sin(_Time.y * max(frequency, 0.001) * 6.2831853) * 0.5 + 0.5;
    return lerp(1.0, lerp(1.0 - saturate(cap), 1.0, strobe), step(0.0001, frequency));
}

// VisualFogOfWar mask shared with BTFogScatteringFeature. Undeclared/unbound in a
// capture without the feature, in which case the mask is fully visible.
TEXTURE2D(_BT_FogOfWar); SAMPLER(sampler_BT_FogOfWar);
float4 _FogOfWarParams;
float4 _FogOfWarSettings;
float4 _SurveyedSettings;
float4 _RevealedSettings;

half BTVfxFogOfWarVisibility(float3 positionWS)
{
    if (_FogOfWarParams.w < 0.5)
        return 1.0;
    float2 uv = (positionWS.xz - _FogOfWarParams.xy) / max(_FogOfWarParams.z, 1.0) + 0.5;
    if (any(uv < 0.0) || any(uv > 1.0))
        return saturate(_FogOfWarSettings.z);
    float revealed = saturate(SAMPLE_TEXTURE2D(_BT_FogOfWar, sampler_BT_FogOfWar, uv).r);
    return saturate(lerp(_FogOfWarSettings.z, _FogOfWarSettings.w, revealed));
}

#endif
