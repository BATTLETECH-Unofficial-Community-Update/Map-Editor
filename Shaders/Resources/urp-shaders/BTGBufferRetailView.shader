// d3-visual-fix-41 (Sam D-20261201-2 "A"): rebuild retail's _CameraGBufferTexture1/2 from URP
// Deferred+ _GBuffer0..2. The retail readers (Blip, Ice9, firing arc) sample those two globals with
// their retail channel meanings:
//   retail G1 = (metallic, 0.5 on Standard/Character, smoothness, 1 on Standard/Character)
//   retail G2 = (normal*0.5+0.5, material ID: 1 on Character; terrain/vegetation collapse to 0 here,
//               which is functionally identical for Blip's >=0.9 and the firing arc's ==1.0)
// URP: G0.a material flags (bits 4-5 = BT class, BTUrpCommon.hlsl), G1.r reflectivity, G1.a occlusion,
// G2.rgb SNorm normal, G2.a smoothness.
Shader "Hidden/BT-GBufferRetailView"
{
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" }

        Pass
        {
            Name "BTGBufferRetailView"
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferCommon.hlsl"

            TEXTURE2D_X(_BT_GBuffer0);
            TEXTURE2D_X(_BT_GBuffer1);
            TEXTURE2D_X(_BT_GBuffer2);

            // Must match BTUrpCommon.hlsl's BT_GBUFFER_CLASS_* values.
            #define BT_GBUFFER_CLASS_STANDARD  0x10u
            #define BT_GBUFFER_CLASS_CHARACTER 0x20u

            struct Attributes
            {
                uint vertexID : SV_VertexID;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                UNITY_VERTEX_OUTPUT_STEREO
            };

            struct FragOut
            {
                half4 g1 : SV_Target0; // _CameraGBufferTexture1, retail layout
                half4 g2 : SV_Target1; // _CameraGBufferTexture2, retail layout
            };

            Varyings Vert(Attributes input)
            {
                Varyings o;
                UNITY_SETUP_INSTANCE_ID(input);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
                o.positionCS = GetFullScreenTriangleVertexPosition(input.vertexID);
                return o;
            }

            FragOut Frag(Varyings input)
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
                int2 coord = int2(input.positionCS.xy);

                half4 g0 = LOAD_TEXTURE2D_X(_BT_GBuffer0, coord);
                half4 g1 = LOAD_TEXTURE2D_X(_BT_GBuffer1, coord);
                half4 g2 = LOAD_TEXTURE2D_X(_BT_GBuffer2, coord);

                uint flags = UnpackGBufferMaterialFlags(g0.a);
                bool standard = (flags & BT_GBUFFER_CLASS_STANDARD) != 0;
                bool character = (flags & BT_GBUFFER_CLASS_CHARACTER) != 0;
                bool classActive = standard || character;

                // URP metallic workflow: g1.r = reflectivity = lerp(0.04, 1, metallic)
                // (BTDeferredLights.shader:83-85 already inverts it this way).
                half metallic = saturate((g1.r - 0.04h) / 0.96h);
                half3 normalWS = UnpackGBufferNormal(g2.rgb);
                half3 normal01 = normalWS * 0.5h + 0.5h;

                FragOut o;
                o.g1 = half4(metallic,
                             classActive ? 0.5h : 0.0h,
                             g2.a,
                             classActive ? 1.0h : 0.0h);
                o.g2 = half4(normal01, character ? 1.0h : 0.0h);
                return o;
            }
            ENDHLSL
        }
    }
    Fallback Off
}
