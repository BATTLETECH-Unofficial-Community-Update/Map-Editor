// u7-ao-port-1: retail PostProcessing v1 ambient occlusion (Hidden/Post FX/Ambient Occlusion, GBuffer source, full-colour composite) for
// URP Deferred+, driven by BTAmbientOcclusionFeature at AfterRenderingSkybox: after the G-buffer, BT Deferred Reflections, Deferred+ and BT
// deferred lights, forward opaques and the sky, before the opaque-texture copy and transparents (retail: BeforeImageEffectsOpaque).
// Pass i here = retail pass: 0 = 2 (occlusion), 1 = 4 (horizontal blur), 2 = 5 (vertical blur), 3 = 6 (composite). Retail's passes are
// ZWrite Off, ZTest Always, Cull Off with no Blend line (replace); so are these. The pixel programs are retail's, verbatim
// (BTAmbientOcclusionBody.hlsl); the vertex stage is a full-screen triangle whose texcoord is retail's v1 = w1 = v2 (the
// _MainTex_TexelSize.y < 0 flip of vs_8dfe92c42a2981fd is not taken: every source here is an intermediate render texture).
Shader "Hidden/BT-AmbientOcclusion-URP"
{
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" }

        HLSLINCLUDE
        #pragma target 4.5
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferCommon.hlsl"
        #include "Packages/com.ucu.mapkit/Shaders/URP/BTAmbientOcclusionBody.hlsl"

        struct Attributes
        {
            uint vertexID : SV_VertexID;
        };

        struct Varyings
        {
            float4 positionCS : SV_POSITION;
            float2 uv : TEXCOORD0;
        };

        Varyings Vert(Attributes input)
        {
            Varyings o;
            o.positionCS = GetFullScreenTriangleVertexPosition(input.vertexID);
            o.uv = GetFullScreenTriangleTexCoord(input.vertexID);
            return o;
        }
        ENDHLSL

        Pass
        {
            Name "BTAmbientOcclusion2Occlusion"
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT

            float4 Frag(Varyings i) : SV_Target
            {
                float4 o0 = 0;
                ps_ae5eccfdb2060c4e_impl(i.positionCS, i.uv, i.uv, i.uv, o0);
                return o0;
            }
            ENDHLSL
        }

        Pass
        {
            Name "BTAmbientOcclusion4BlurGBuffer"
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT

            float4 Frag(Varyings i) : SV_Target
            {
                float4 o0 = 0;
                ps_cb9d856e2a8a92a6_impl(i.positionCS, i.uv, i.uv, i.uv, o0);
                return o0;
            }
            ENDHLSL
        }

        Pass
        {
            Name "BTAmbientOcclusion5BlurFinal"
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag

            float4 Frag(Varyings i) : SV_Target
            {
                float4 o0 = 0;
                ps_8a9fb2cf5eee039e_impl(i.positionCS, i.uv, i.uv, i.uv, o0);
                return o0;
            }
            ENDHLSL
        }

        Pass
        {
            Name "BTAmbientOcclusion6Composite"
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag

            float4 Frag(Varyings i) : SV_Target
            {
                float4 o0 = 0;
                ps_0a223cdf5d5f22c9_impl(i.positionCS, i.uv, i.uv, i.uv, o0);
                return o0;
            }
            ENDHLSL
        }

        Pass
        {
            // u7-ao-combat-ambient: retail PPv1 pass 7 at BeforeReflections (AmbientOcclusionComponent.cs:191-192).
            // Multiplies GBuffer1.a (URP occlusion) and G3 (activeColorTexture ambient/irradiance) by (1 - ao).
            Name "BTAmbientOcclusion7AmbientOnly"
            ZWrite Off
            ZTest Always
            Cull Off
            ColorMask A 0
            ColorMask RGB 1
            Blend 0 DstColor Zero
            Blend 1 DstColor Zero

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment FragAmbientOnly

            struct AmbientOnlyOut
            {
                float4 gbuffer1 : SV_Target0;
                float4 lighting : SV_Target1;
            };

            AmbientOnlyOut FragAmbientOnly(Varyings i)
            {
                float ao = _OcclusionTexture.Sample(sampler_OcclusionTexture, i.uv).r;
                float keep = saturate(1.0 - ao);
                AmbientOnlyOut o;
                o.gbuffer1 = keep.xxxx;
                o.lighting = keep.xxxx;
                return o;
            }
            ENDHLSL
        }
    }
    Fallback Off
}
