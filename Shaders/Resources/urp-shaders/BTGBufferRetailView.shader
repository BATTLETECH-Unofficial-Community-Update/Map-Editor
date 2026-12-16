// d3-visual-fix-41 (Sam D-20261201-2 "A"): rebuild retail's _CameraGBufferTexture1/2 from URP
// Deferred+ _GBuffer0..2. The retail readers (Blip, Ice9, firing arc) sample those two globals with
// their retail channel meanings:
//   retail G1 = (metallic, 0.5 on Standard/Character, smoothness, 1 on Standard/Character)
//   retail G2 = (normal*0.5+0.5, material ID: 1 on Character and Mech; terrain/vegetation collapse to 0 here,
//               which is functionally identical for Blip's >=0.9 and the firing arc's ==1.0)
//   Mech (u7-classbit-1/-2): G1 = (metallic, heat mask, smoothness, vertexColor.g), G2.w = 1 (URP G1.g heat sRGB, G1.b vertex colour g).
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
            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/Color.hlsl"

            TEXTURE2D_X(_BT_GBuffer0);
            TEXTURE2D_X(_BT_GBuffer1);
            TEXTURE2D_X(_BT_GBuffer2);

            // Must match BTUrpCommon.hlsl's BT_GBUFFER_CLASS_* values.
            #define BT_GBUFFER_CLASS_STANDARD  0x10u
            #define BT_GBUFFER_CLASS_CHARACTER 0x20u
            #define BT_GBUFFER_CLASS_MECH      0x30u   // STANDARD | CHARACTER (u7-classbit-1)
            #define BT_GBUFFER_CLASS_HIGH      0xF0u   // bits 4-7: the BT class, RING 0x40, PORTRAIT 0x80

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
                bool mech = (flags & BT_GBUFFER_CLASS_HIGH) == BT_GBUFFER_CLASS_MECH;

                // URP metallic workflow: g1.r = reflectivity = lerp(0.04, 1, metallic)
                // (BTDeferredLights.shader:83-85 already inverts it this way).
                half metallic = saturate((g1.r - 0.04h) / 0.96h);
                half3 normalWS = UnpackGBufferNormal(g2.rgb);
                half3 normal01 = normalWS * 0.5h + 0.5h;

                // u7-classbit-1, mech pixels: retail Mech Standard G1.y = the heat mask, which the shim stores sRGB-encoded in G1.g (BTUrpCommon.hlsl
                // contract; decoded as BTDeferredReflections pass 3 does). Retail G1.w = vertex colour g, which the shim stores linear in G1.b on mech
                // pixels (u7-classbit-2, Sam D-20261203-13 A); the firing arc reads it as arc * (1 - G1.w) where G2.w == 1.
                FragOut o;
                o.g1 = half4(metallic,
                             mech ? half(SRGBToLinear(g1.g)) : (classActive ? 0.5h : 0.0h),
                             g2.a,
                             mech ? g1.b : (classActive ? 1.0h : 0.0h));
                o.g2 = half4(normal01, character ? 1.0h : 0.0h);
                return o;
            }
            ENDHLSL
        }

        // Pass 1, u7-portrait-tattoo-1: retail's _NormalsCopy for the decals Camera_Portrait draws (BTDecalFeature portrait pass). Retail blits
        // GBuffer2 into an ARGB2101010 copy at BeforeReflections, before its decals (BTCustomRenderer.cs:192-193); retail G2 = (normal * 0.5 + 0.5,
        // material id), and the portrait decal programs read both (the id picks the _DecalAffects channel). Portrait pixels carry retail's G2 in
        // the W1 slots (BTUrpCommon.hlsl BTPortraitGBufferOutput: G2.rgb the signed normal, G0.a flag bits 4-5 the id), read back exactly as
        // BTDeferredLights.shader BTPortraitLights reads them. Any other pixel gets pass 0's retail G2.
        Pass
        {
            Name "BTPortraitNormalsCopy"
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
            TEXTURE2D_X(_BT_GBuffer2);

            // Must match BTUrpCommon.hlsl's BT_GBUFFER_CLASS_* values.
            #define BT_GBUFFER_CLASS_CHARACTER 0x20u
            #define BT_GBUFFER_CLASS_PORTRAIT  0x80u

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

            Varyings Vert(Attributes input)
            {
                Varyings o;
                UNITY_SETUP_INSTANCE_ID(input);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
                o.positionCS = GetFullScreenTriangleVertexPosition(input.vertexID);
                return o;
            }

            float4 Frag(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
                static const float kRetailId[4] = { 0.0, 1.0 / 3.0, 2.0 / 3.0, 1.0 };  // RGB10A2's 2-bit alpha
                int2 coord = int2(input.positionCS.xy);
                half4 g0 = LOAD_TEXTURE2D_X(_BT_GBuffer0, coord);
                half4 g2 = LOAD_TEXTURE2D_X(_BT_GBuffer2, coord);
                uint flags = UnpackGBufferMaterialFlags(g0.a);
                if ((flags & BT_GBUFFER_CLASS_PORTRAIT) != 0)
                    return float4(g2.xyz * 0.5 + 0.5, kRetailId[(flags >> 4) & 3u]);
                return float4(UnpackGBufferNormal(g2.rgb) * 0.5 + 0.5, (flags & BT_GBUFFER_CLASS_CHARACTER) != 0 ? 1.0 : 0.0);
            }
            ENDHLSL
        }
    }
    Fallback Off
}
