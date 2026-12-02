#ifndef BT_URP_DECAL_INCLUDED
#define BT_URP_DECAL_INCLUDED

// Shared projected-decal plumbing for the Tier 1 BattleTech URP 17.7.0 shaders.
// The retail decals wrote BiRP G-buffer MRTs directly; URP 17.7 renders them as
// transparent projected quads over the opaque scene, soft-clipped against depth.
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"
#include "Packages/com.unity.render-pipelines.core/ShaderLibrary/UnityInstancing.hlsl"

struct BTDecalAttributes
{
    float4 positionOS : POSITION;
    float3 normalOS   : NORMAL;
    float2 uv0        : TEXCOORD0;
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

struct BTDecalVaryings
{
    float4 positionCS : SV_POSITION;
    float3 positionWS : TEXCOORD0;
    float3 normalWS   : TEXCOORD1;
    float2 uv0        : TEXCOORD2;
    float4 screenUV   : TEXCOORD3;
    nointerpolation uint decalInstance : TEXCOORD4;
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

BTDecalVaryings BTDecalVertex(BTDecalAttributes input)
{
    BTDecalVaryings output = (BTDecalVaryings)0;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);

    VertexPositionInputs pos = GetVertexPositionInputs(input.positionOS.xyz);
    output.positionCS = pos.positionCS;
    output.positionWS = pos.positionWS;
    output.normalWS = TransformObjectToWorldNormal(input.normalOS);
    output.uv0 = input.uv0;
    output.screenUV = ComputeScreenPos(pos.positionCS);
#if UNITY_ANY_INSTANCING_ENABLED
    output.decalInstance = unity_InstanceID;
#else
    output.decalInstance = 0;
#endif
    return output;
}

float2 BTDecalSheetUV(float2 uv, float4 sheet)
{
    return sheet.x > 0.0001 ? uv * sheet.xy + sheet.zw : uv;
}

float BTDecalSceneEyeDepth(float2 screenUV)
{
    return LinearEyeDepth(SampleSceneDepth(screenUV), _ZBufferParams);
}

// A decal clipped by the surface it is projected onto. The small positive bias keeps
// the decal visible on the surface it was authored for without bleeding through walls.
half BTDecalSurfaceMask(float4 screenUV, float3 positionWS, float bias)
{
    float2 uv = screenUV.xy / max(screenUV.w, 1e-5);
    float sceneDepth = BTDecalSceneEyeDepth(uv);
    float fragDepth = -TransformWorldToView(positionWS).z;
    return sceneDepth <= 0.0 ? 1.0 : saturate((fragDepth - sceneDepth) / max(bias, 1e-4) + 1.0);
}

half BTDecalEdgeFade(float2 uv, float fade)
{
    float2 edge = saturate(min(uv, 1.0 - uv) * 16.0);
    return lerp(1.0, edge.x * edge.y, saturate(fade));
}

half4 BTDecalTint(half4 tex, half4 color, half clipValue, half fade)
{
    half alpha = saturate(tex.a * color.a * clipValue) * fade;
    return half4(tex.rgb * color.rgb, alpha);
}

#endif
