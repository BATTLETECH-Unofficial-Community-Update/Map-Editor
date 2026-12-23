// u7-ssr-2: the inputs of retail's PPv1 screen-space reflections (Hidden/Post FX/Screen Space Reflection, run unchanged by
// BTScreenSpaceReflectionFeature) rebuilt in retail's layout from URP Deferred+'s G-buffer (spec .hermes/specs/2026-12-03-u7-ssr-ppv1-design.md
// section 3). One full-screen draw at AfterRenderingDeferredLights, five targets, point loads:
//   SV_Target0 G0v  R8G8B8A8_SRGB           retail _CameraGBufferTexture0 = (albedo, occlusion): URP gBuffer[0].rgb, gBuffer[1].a
//   SV_Target1 G1v  R8G8B8A8_SRGB           retail _CameraGBufferTexture1 = (metal, -, smoothness, -); SSR reads x and z only
//   SV_Target2 G2v  A2B10G10R10_UNormPack32 retail _CameraGBufferTexture2 = n * 0.5 + 0.5; SSR reads xyz only
//   SV_Target3 depth2 R32_SFloat            retail _CameraDepthTexture2 = the resolved device depth (water depth is added after, WGB pass 1)
//   SV_Target4 refl R16G16B16A16_SFloat     retail _CameraReflectionsTexture = the deferred reflection output (water term added after, WGB pass 0)
// The URP decode is BTDeferredReflections.shader's (metal from reflectivity 0.04 + 0.96 * metallic, 0 for a specular-setup material;
// occlusion G1.a; smoothness G2.a; UnpackGBufferNormal). Retail's empty G-buffer is 0 (BiRP clear); URP clears to the camera clear colour,
// so the three views are written 0 where the depth texture holds the far plane.
Shader "Hidden/BT-SSR-Inputs-URP"
{
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" }

        Pass
        {
            Name "BTSSRInputs"
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferCommon.hlsl"
            #define BT_URP_CLASS_BITS_ONLY
            #include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

            TEXTURE2D_X(_BT_SSR_GBuffer0);
            TEXTURE2D_X(_BT_SSR_GBuffer1);
            TEXTURE2D_X(_BT_SSR_GBuffer2);
            TEXTURE2D_X(_BT_SSR_Depth);
            TEXTURE2D_X(_BT_CameraReflectionsTexture);   // BT Deferred Reflections' output, a Render Graph global

            struct Attributes
            {
                uint vertexID : SV_VertexID;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
            };

            struct Views
            {
                float4 g0 : SV_Target0;
                float4 g1 : SV_Target1;
                float4 g2 : SV_Target2;
                float4 depth2 : SV_Target3;
                float4 refl : SV_Target4;
            };

            Varyings Vert(Attributes input)
            {
                Varyings o;
                o.positionCS = GetFullScreenTriangleVertexPosition(input.vertexID);
                return o;
            }

            Views Frag(Varyings input)
            {
                int2 coord = int2(input.positionCS.xy);
                float rawDepth = LOAD_TEXTURE2D_X(_BT_SSR_Depth, coord).r;
                half4 g0 = LOAD_TEXTURE2D_X(_BT_SSR_GBuffer0, coord);
                half4 g1 = LOAD_TEXTURE2D_X(_BT_SSR_GBuffer1, coord);
                half4 g2 = LOAD_TEXTURE2D_X(_BT_SSR_GBuffer2, coord);
                uint flags = UnpackGBufferMaterialFlags(g0.a);
                // UCU #100: hair's G1.rgb is its strand data (bt-characterstandard.shader), not a reflectivity.
                float metal = (flags & kMaterialFlagSpecularSetup) != 0 || (flags & BT_GBUFFER_CLASS_HIGH) == BT_GBUFFER_CLASS_HAIR
                    ? 0.0 : saturate((g1.r - 0.04) / 0.96);
                bool empty = rawDepth == UNITY_RAW_FAR_CLIP_VALUE;

                Views v;
                v.g0 = empty ? 0 : float4(g0.rgb, g1.a);
                v.g1 = empty ? 0 : float4(metal, 0.0, g2.a, 0.0);
                v.g2 = empty ? 0 : float4(UnpackGBufferNormal(g2.rgb) * 0.5 + 0.5, 0.0);
                v.depth2 = float4(rawDepth, 0.0, 0.0, 0.0);
                v.refl = LOAD_TEXTURE2D_X(_BT_CameraReflectionsTexture, coord);
                return v;
            }
            ENDHLSL
        }
    }
}
