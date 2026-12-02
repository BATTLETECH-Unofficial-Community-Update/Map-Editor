// D3-visual-fix-7 URP 17.7 Render Graph deferred BTLight evaluation pass.
// Evaluates all active HBS BTLights (Point, Spot, Area, Linear) over URP's Deferred+ GBuffer
// using exact retail bt-drawlights.shader attenuation (1 / (r * attenuationOffset + max(0.1, d^2))),
// exact retail spotlight NDC cones, contributeSpecular, Skin wrap/SSS, Linear tube lights,
// URP soft spot shadows (honoring retail BTLight.layerMask), and retail's 8.0x output scale.
Shader "Hidden/BT-DeferredLights"
{
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" }

        Pass
        {
            Name "BTDeferredLights"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend One One

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
            #pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
            #pragma multi_compile_fragment _ _SHADOWS_SOFT _SHADOWS_SOFT_LOW _SHADOWS_SOFT_MEDIUM _SHADOWS_SOFT_HIGH

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferCommon.hlsl"
            #include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpLightsEval.hlsl"

            TEXTURE2D_X(_BT_GBuffer0);
            TEXTURE2D_X(_BT_GBuffer1);
            TEXTURE2D_X(_BT_GBuffer2);
            TEXTURE2D_X(_BT_DepthTex);

            struct Attributes
            {
                uint vertexID : SV_VertexID;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv         : TEXCOORD0;
                UNITY_VERTEX_OUTPUT_STEREO
            };

            Varyings Vert(Attributes input)
            {
                Varyings o;
                UNITY_SETUP_INSTANCE_ID(input);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
                o.positionCS = GetFullScreenTriangleVertexPosition(input.vertexID);
                o.uv = GetFullScreenTriangleTexCoord(input.vertexID);
                return o;
            }

            // d3-visual-fix-47 (D-45-2 option A): retail's material id 1/3 (bt-planetrings.shader writes G2.a = 0.333333343) has no URP slot;
            // the ring writer stores it as this G0.a material-flag bit and keeps retail's G0/G1/G2 values unchanged (bt-planetrings.shader
            // fragGBuffer). Its pixels are tagged Unlit, so URP's Deferred+ lighting skips them and only the branch below lights them.
            #define BT_GBUFFER_CLASS_RING 0x40u
            float4 _BT_SunlightColor;
            float _BT_SunlightIntensity;
            float4 _BT_SunlightDirection;

            // Retail Hidden/BT-DeferredShading, directional pass with _BT_SIM_GAME + _BT_SUNLIGHT_CONTROL + _SPACE (U6 bt-deferredshading.shader,
            // ps_2704ca6b20c9fe53, lines 33331-33332 and the `r1.w == 0.333333343` branch lines 33475-33494): a two-lobe Henyey-Greenstein phase
            // (G1.x, G1.y, blended by G1.z) times 0.25 * _BT_SunlightColor * _BT_SunlightIntensity, albedo (G0) and transmission (G2), x10.
            // Body verbatim; only the inputs are bound: r10 = the view ray, r3 = G0, r4 = G1, r1 = G2,
            // _LightDir = _BT_SunlightDirection.xyz (published by BTUrpLightBridge.SyncSun).
            // Retail's point/spot _SPACE passes write 0 for id 1/3, so no BTLight term is added.
            float4 BTRingId13(float3 r10In, float4 g0, float4 g1, float4 g2)
            {
                float4 r0, r1, r2, r3, r4, r5, r10, r11;
                r0 = 0; r2 = 0; r5 = 0; r11 = 0;
                r10 = float4(r10In, 0); r3 = g0; r4 = g1; r1 = g2;
                float3 _LightDir = _BT_SunlightDirection.xyz;
                // BEGIN retail body (bt-deferredshading.shader, ps_2704ca6b20c9fe53, lines 33331-33332 + 33475-33494)
  r5.xyz = _BT_SunlightColor.xyz * _BT_SunlightIntensity.xxx;
  r5.xyz = float3(0.25,0.25,0.25) * r5.xyz;
      r0.y = saturate(dot(-_LightDir.xyz, r10.xyz));
      r0.zw = r4.xy * float2(2,2) + float2(-1,-1);
      r4.xy = -r0.zw * r0.zw + float2(1,1);
      r4.xy = r4.xy * r4.xy;
      r11.xy = r0.zw * r0.zw + float2(1,1);
      r0.zw = r0.zw + r0.zw;
      r0.yz = -r0.zw * -r0.yy + r11.xy;
      r0.yz = log2(r0.yz);
      r0.yz = float2(1.5,1.5) * r0.yz;
      r0.yz = exp2(r0.yz);
      r0.yz = float2(12.566371,12.566371) * r0.yz;
      r0.yz = r4.xy / r0.yz;
      r0.z = r0.z + -r0.y;
      r0.y = r4.z * r0.z + r0.y;
      r0.yzw = r5.xyz * r0.yyy;
      r0.yzw = r0.yzw * r3.xyz;
      r0.yzw = r0.yzw * r1.xyz;
      r2.xyz = float3(10,10,10) * r0.yzw;
      r2.w = 10;
      r2.xyzw = abs(r2.xyzw);
                // END retail body
                return max(float4(0,0,0,0), r2.xyzw);
            }

            half4 Frag(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);

                int2 coord = int2(input.positionCS.xy);
                float rawDepth = LOAD_TEXTURE2D_X(_BT_DepthTex, coord).r;
                #if UNITY_REVERSED_Z
                if (rawDepth <= 1e-6)
                    return half4(0, 0, 0, 0);
                #else
                if (rawDepth >= 1.0 - 1e-6)
                    return half4(0, 0, 0, 0);
                #endif

                half4 g0 = LOAD_TEXTURE2D_X(_BT_GBuffer0, coord);
                uint materialFlags = UnpackGBufferMaterialFlags(g0.a);
                if ((materialFlags & BT_GBUFFER_CLASS_RING) != 0)
                {
                    float2 ringUV = GetNormalizedScreenSpaceUV(input.positionCS);
                    float3 ringPos = ComputeWorldSpacePosition(ringUV, rawDepth, UNITY_MATRIX_I_VP);
                    float3 ringRay = normalize(ringPos - _WorldSpaceCameraPos.xyz);
                    float4 ring = BTRingId13(ringRay, g0, LOAD_TEXTURE2D_X(_BT_GBuffer1, coord), LOAD_TEXTURE2D_X(_BT_GBuffer2, coord));
                    return half4(ring.rgb, 0.0);
                }
                if (_BT_UrpLightCount <= 0)
                    return half4(0, 0, 0, 0);

                half4 g1 = LOAD_TEXTURE2D_X(_BT_GBuffer1, coord);
                half4 g2 = LOAD_TEXTURE2D_X(_BT_GBuffer2, coord);

                float3 albedo = g0.rgb;
                bool isSpecular = (materialFlags & kMaterialFlagSpecularSetup) != 0;
                // In URP metallic workflow, g1.r = reflectivity = lerp(0.04, 1.0, metallic)
                // and g1.b carries our optional Skin subsurface mask (written by BTGBufferFragmentSkin).
                float metallic = isSpecular ? 0.0 : saturate((g1.r - 0.04) / 0.96);
                float skinMask = isSpecular ? 0.0 : g1.b;
                float3 normalWS = normalize(UnpackGBufferNormal(g2.rgb));
                float smoothness = g2.a;

                float2 screenUV = GetNormalizedScreenSpaceUV(input.positionCS);
                float3 posWS = ComputeWorldSpacePosition(screenUV, rawDepth, UNITY_MATRIX_I_VP);
                float3 viewDir = GetWorldSpaceNormalizeViewDir(posWS);

                float3 lighting = EvaluateBTUrpLights(
                    posWS, normalWS, viewDir, albedo, metallic, smoothness, skinMask, true);
                lighting = clamp(lighting, 0.0, 65000.0);
                return half4(lighting, 0.0);
            }
            ENDHLSL
        }
    }
    Fallback Off
}
