#ifndef BT_URP_SHIM_PASSES_INCLUDED
#define BT_URP_SHIM_PASSES_INCLUDED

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

#endif
