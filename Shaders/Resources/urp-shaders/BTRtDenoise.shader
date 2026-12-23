// Lightweight depth/normal edge-stopping bilateral denoiser for BTRayTracingFeature:
//   Pass 0: 3x3 shadow penumbra filter (R8_UNorm -> _ScreenSpaceShadowmapTexture)
//   Pass 1: 5x5 roughness-weighted glossy reflection filter (RGBAHalf -> _BT_RtReflTex)
Shader "Hidden/BT-RtDenoise"
{
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" }

        Pass
        {
            Name "DenoiseShadows"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend One Zero

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment FragShadowDenoise
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            TEXTURE2D(_RtDepthTex);
            TEXTURE2D(_RtGBuffer2);
            float4 _RtScreenSize;

            half4 FragShadowDenoise(Varyings input) : SV_Target
            {
                int2 c = int2(input.positionCS.xy);
                int2 maxC = int2(_RtScreenSize.xy) - 1;
                float centerDepth = LOAD_TEXTURE2D(_RtDepthTex, c).r;
                if (abs(centerDepth - UNITY_RAW_FAR_CLIP_VALUE) < 1e-6)
                    return half4(1, 1, 1, 1);

                float centerLinZ = LinearEyeDepth(centerDepth, _ZBufferParams);
                float3 centerN = normalize(LOAD_TEXTURE2D(_RtGBuffer2, c).xyz + 1e-6);

                static const float kKernel[3] = { 0.25, 0.5, 0.25 };
                float sum = 0.0;
                float wSum = 0.0;

                [unroll]
                for (int dy = -1; dy <= 1; dy++)
                {
                    [unroll]
                    for (int dx = -1; dx <= 1; dx++)
                    {
                        int2 p = clamp(c + int2(dx, dy), int2(0, 0), maxC);
                        float d = LOAD_TEXTURE2D(_RtDepthTex, p).r;
                        float linZ = LinearEyeDepth(d, _ZBufferParams);
                        float zDiff = abs(linZ - centerLinZ) / max(centerLinZ * 0.02, 0.05);
                        float3 n = normalize(LOAD_TEXTURE2D(_RtGBuffer2, p).xyz + 1e-6);
                        float nW = pow(saturate(dot(centerN, n)), 8.0);
                        float w = kKernel[dx + 1] * kKernel[dy + 1] * exp(-zDiff * zDiff) * nW;
                        float s = LOAD_TEXTURE2D(_BlitTexture, p).r;
                        sum += s * w;
                        wSum += w;
                    }
                }
                float res = wSum > 1e-5 ? (sum / wSum) : LOAD_TEXTURE2D(_BlitTexture, c).r;
                return half4(res, res, res, 1.0);
            }
            ENDHLSL
        }

        Pass
        {
            Name "DenoiseReflections"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend One Zero

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment FragReflDenoise
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            TEXTURE2D(_RtDepthTex);
            TEXTURE2D(_RtGBuffer2);
            float4 _RtScreenSize;

            half4 FragReflDenoise(Varyings input) : SV_Target
            {
                int2 c = int2(input.positionCS.xy);
                int2 maxC = int2(_RtScreenSize.xy) - 1;
                float4 center = LOAD_TEXTURE2D(_BlitTexture, c);
                float4 g2c = LOAD_TEXTURE2D(_RtGBuffer2, c);
                float smoothness = g2c.w;
                // Mirror-like surfaces keep sharp 1-pixel reflections.
                if (smoothness > 0.92 || smoothness < 0.25)
                    return half4(center);

                float centerDepth = LOAD_TEXTURE2D(_RtDepthTex, c).r;
                if (abs(centerDepth - UNITY_RAW_FAR_CLIP_VALUE) < 1e-6)
                    return half4(0, 0, 0, 0);

                float centerLinZ = LinearEyeDepth(centerDepth, _ZBufferParams);
                float3 centerN = normalize(g2c.xyz + 1e-6);

                static const float kKernel[5] = { 0.0625, 0.25, 0.375, 0.25, 0.0625 };
                float4 sum = 0.0;
                float wSum = 0.0;

                [unroll]
                for (int dy = -2; dy <= 2; dy++)
                {
                    [unroll]
                    for (int dx = -2; dx <= 2; dx++)
                    {
                        int2 p = clamp(c + int2(dx, dy), int2(0, 0), maxC);
                        float d = LOAD_TEXTURE2D(_RtDepthTex, p).r;
                        float linZ = LinearEyeDepth(d, _ZBufferParams);
                        float zDiff = abs(linZ - centerLinZ) / max(centerLinZ * 0.025, 0.05);
                        float4 g2 = LOAD_TEXTURE2D(_RtGBuffer2, p);
                        float3 n = normalize(g2.xyz + 1e-6);
                        float nW = pow(saturate(dot(centerN, n)), 12.0);
                        float sW = exp(-abs(g2.w - smoothness) * 10.0);
                        float w = kKernel[dx + 2] * kKernel[dy + 2] * exp(-zDiff * zDiff) * nW * sW;
                        float4 s = LOAD_TEXTURE2D(_BlitTexture, p);
                        // One ray per pixel: a lone hit on a bright emitter (an Argo light strip is ~34) would average to a white
                        // speck. Weighting by 1 / (1 + brightness) fades lone hits and leaves evenly lit reflections unchanged.
                        w /= 1.0 + max(s.r, max(s.g, s.b));
                        sum += s * w;
                        wSum += w;
                    }
                }
                return half4(wSum > 1e-5 ? (sum / wSum) : center);
            }
            ENDHLSL
        }
    }
    Fallback Off
}
