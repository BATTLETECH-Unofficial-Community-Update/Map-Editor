#ifndef BT_URP_LEGACY_PARTICLE_INCLUDED
#define BT_URP_LEGACY_PARTICLE_INCLUDED

#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVfx.hlsl"

TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
half4 _TintColor;
float _InvFade;

half4 BTParticleFrag(BTVfxVaryings input) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(input);
    half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
    half4 col = 2.0h * input.color * _TintColor * tex;
#if defined(SOFTPARTICLES_ON)
    half fade = BTVfxDepthFade(input.screenUV, input.positionWS, 1.0 / max(_InvFade, 1e-4));
#if defined(BT_PARTICLE_PREMUL)
    col *= fade;
#else
    col.a *= fade;
#endif
#endif
#if defined(BT_PARTICLE_SOFT_ADD)
    col.rgb *= col.a;
#else
    col.a = saturate(col.a);
#endif
    return col;
}

#endif
