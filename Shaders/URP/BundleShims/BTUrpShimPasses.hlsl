#ifndef BT_URP_SHIM_PASSES_INCLUDED
#define BT_URP_SHIM_PASSES_INCLUDED

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/MotionVectorsCommon.hlsl"

// Shared ShadowCaster, DepthOnly, and DepthNormals helpers for BundleShims opaque/cutout shaders.
// Including shaders may define BT_SHIM_ALPHA_CLIP(positionCS, uv) and BT_SHIM_HAS_BUMPMAP before this include.
#ifndef BT_SHIM_ALPHA_CLIP
#define BT_SHIM_ALPHA_CLIP(positionCS, uv)
#endif

float3 _LightDirection;
float3 _LightPosition;

struct BTShimShadowVaryings
{
    float4 positionCS : SV_POSITION;
    float2 uv         : TEXCOORD0;
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

BTShimShadowVaryings BTShimShadowVertex(BTAttributes input)
{
    BTShimShadowVaryings o = (BTShimShadowVaryings)0;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, o);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

    float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
    float3 normalWS = TransformObjectToWorldNormal(input.normalOS);
#if defined(_CASTING_PUNCTUAL_LIGHT_SHADOW)
    float3 lightDir = normalize(_LightPosition - positionWS);
#else
    float3 lightDir = _LightDirection;
#endif
    o.positionCS = TransformWorldToHClip(ApplyShadowBias(positionWS, normalWS, lightDir));
#if UNITY_REVERSED_Z
    o.positionCS.z = min(o.positionCS.z, UNITY_NEAR_CLIP_VALUE);
#else
    o.positionCS.z = max(o.positionCS.z, UNITY_NEAR_CLIP_VALUE);
#endif
    o.uv = TRANSFORM_TEX(input.uv0, _MainTex);
    return o;
}

half4 BTShimShadowFragment(BTShimShadowVaryings input) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
    BT_SHIM_ALPHA_CLIP(input.positionCS, input.uv);
    return 0;
}

half4 BTShimDepthFragment(BTVaryings input) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(input);
    BT_SHIM_ALPHA_CLIP(input.positionCS, TRANSFORM_TEX(input.uv0, _MainTex));
    return 0;
}

half4 BTShimDepthNormalsFragment(BTVaryings input) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(input);
    BT_SHIM_ALPHA_CLIP(input.positionCS, TRANSFORM_TEX(input.uv0, _MainTex));
#if defined(BT_SHIM_HAS_BUMPMAP)
    half4 nm = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, TRANSFORM_TEX(input.uv0, _BumpMap));
    half3 normalTS = BTUnpackNormal(nm, _BumpScale);
#else
    half3 normalTS = half3(0, 0, 1);
#endif
    return half4(BTTransformNormal(normalTS, input.normalWS, input.tangentWS), 0);
}

// Per-object motion (URP Shaders/Utils/ObjectMotionVectors.hlsl, whose own pass needs LitInput's _BaseMap). Without this pass URP gives a moving mesh the
// camera's motion only, and everything that reuses earlier frames (STP, TAA, DLAA, object motion blur) smears it.
struct BTShimMotionAttributes
{
    float4 positionOS  : POSITION;
    float2 uv0         : TEXCOORD0;
    float3 positionOld : TEXCOORD4;   // last frame's skinned position, when unity_MotionVectorsParams.x is 1
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

struct BTShimMotionVaryings
{
    float4 positionCS                 : SV_POSITION;
    float4 positionCSNoJitter         : POSITION_CS_NO_JITTER;
    float4 previousPositionCSNoJitter : PREV_POSITION_CS_NO_JITTER;
    float2 uv                         : TEXCOORD0;
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

BTShimMotionVaryings BTShimMotionVertex(BTShimMotionAttributes input)
{
    BTShimMotionVaryings o = (BTShimMotionVaryings)0;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, o);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

    // Static-batched meshes (world-space vertices, identity matrix) are left out: Unity draws them here but leaves another object's previous matrix
    // in the draw, so they got 1,500 px of false motion. URP's camera pass has already written the right motion under them.
    float4x4 m = UNITY_MATRIX_M;
    if (all(m[0] == float4(1, 0, 0, 0)) && all(m[1] == float4(0, 1, 0, 0)) && all(m[2] == float4(0, 0, 1, 0)))
    {
        o.positionCS = float4(2, 2, 2, 1);   // outside the view: the triangle is clipped
        return o;
    }

    o.positionCS = GetVertexPositionInputs(input.positionOS.xyz).positionCS;   // as BTVertex, so the depth test against DepthOnly passes
    o.positionCSNoJitter = mul(_NonJitteredViewProjMatrix, mul(UNITY_MATRIX_M, input.positionOS));
    float4 previous = unity_MotionVectorsParams.x == 1 ? float4(input.positionOld, 1) : input.positionOS;
    o.previousPositionCSNoJitter = mul(_PrevViewProjMatrix, mul(UNITY_PREV_MATRIX_M, previous));
    o.uv = TRANSFORM_TEX(input.uv0, _MainTex);
    return o;
}

float4 BTShimMotionFragment(BTShimMotionVaryings input) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
    BT_SHIM_ALPHA_CLIP(input.positionCS, input.uv);
    return float4(CalcNdcMotionVectorFromCsPositions(input.positionCSNoJitter, input.previousPositionCSNoJitter), 0, 0);
}

#endif
