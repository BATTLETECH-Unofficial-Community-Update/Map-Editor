// u7-irradiance-1 (item unity7-coreclr-srp, SCOPE 13 parity; design .hermes/reports/u7-irradiance-1/design.md): retail's urban irradiance volume
// (Hidden/BT-IrradianceVolume, BTCustomRenderer.DrawIrradiance at CameraEvent.BeforeReflections) for URP Deferred+, driven by
// BTIrradianceVolumePass on the combat camera after the G-buffer and BT's G-buffer decals, before BT Deferred Reflections (retail: decals,
// irradiance, reflections, lights). Both programs are retail's, verbatim between BEGIN/END markers; only their input reads are substituted:
// Pass 0 = retail pass 0, ps_87a291cb2a30d708 (bt-irradiancevolume.shader:80-95): the receive mask into _BT_IrradianceMask (R8). Retail reads the
//          lighting target's alpha (> 1.5 where a writer ran under _BT_IRRADIANCE: Urban Building o3.w = 2 + self-shadow, Urban Prop and BT_Vegetation
//          _LOD0 o3.w = 3); U7's lighting buffer has no alpha, so the writers mark the class value 0xC0 in _GBuffer0.a (BTUrpCommon.hlsl
//          BT_GBUFFER_CLASS_IRRADIANCE) and the read returns alpha 2 there, 0 elsewhere.
// Pass 1 = retail pass 1, ps_6f05175960692fc7 (:221-276), Blend One One into the lighting buffer: the six-axis ambient cube from _Irradiance0..5
//          (IrradianceVolume.FillTextures, 128x32x128 RGB9e5, trilinear clamp), weighted by n^2. Substituted reads: the mask, the depth and retail's
//          unorm G-buffer normal (from URP's signed normal, as BTDeferredReflections pass 3 builds it); v2 (retail: _GlobalProjection.xy x ndc, z 1,
//          the view ray in z-forward camera space) from the pixel's position, which the body rescales by far / v2.z x Linear01 depth back to P.
Shader "Hidden/BT-IrradianceVolume-URP"
{
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" }

        HLSLINCLUDE
        #pragma target 4.5
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferCommon.hlsl"
        ENDHLSL

        Pass
        {
            Name "BTIrradianceVolumeMask"
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment FragMask
            #include "Packages/com.ucu.mapkit/Shaders/URP/BTIrradianceVolume.hlsl"
            ENDHLSL
        }

        Pass
        {
            Name "BTIrradianceVolumeApply"
            Blend One One
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment FragApply
            #include "Packages/com.ucu.mapkit/Shaders/URP/BTIrradianceVolume.hlsl"
            ENDHLSL
        }
    }
    Fallback Off
}
