// D3-1 URP 17.7 Render Graph final composite for BTFinalCompositeFeature.
//
// Retail's Hidden/BT-ToneMapping (Assets/Resources/hbs-shaders/imageeffects/bt-tonemapping.shader)
// resolves the frame in this order: exposure (2^(_EV-13) in the EV-13 retail domain), then the world
// UI / selection layer (_BT_ElementUI) alpha-over, then the HUD layer (_BT_MainUI) alpha-over, then
// screen fade. The first pass reads an HDR copy, followed by the two UI layers and fade:
//   pass 0  bloom combine, vignette, exposure, white balance and filmic tone mapping
//   pass 1  one UI layer        (Blend SrcAlpha OneMinusSrcAlpha)
//   pass 2  screen fade         (Blend SrcAlpha OneMinusSrcAlpha)
//   pass 3  internal 32^3 color-grading LUT bake (exact port of bt-tonemapping.shader pass 5)
//   pass 4  retail HDR bloom prefilter (bt-tonemapping.shader pass 0 ANTI_FLICKER)
//   pass 5  retail HDR bloom downsample (bt-tonemapping.shader pass 1/2)
//   pass 6  retail HDR bloom upsample + additive combine (bt-tonemapping.shader pass 3)
Shader "Hidden/BT-FinalComposite"
{
    Properties
    {
        _MainTex ("Source", 2D) = "white" {}
        _LayerTex ("UI Layer", 2D) = "black" {}
    }
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" }

        Pass
        {
            Name "ToneMapping"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend One Zero

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment FragToneMapping
            #pragma multi_compile_fragment _ _PORTRAITCAM
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"
            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/Color.hlsl"
            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/ACES.hlsl"

            float _EV;
            float3 _WhiteBalance;
            float4 _InternalLutParams;
            float _BT_UseInternalLut;
            float4 _BT_VignetteColor;
            float4 _BT_VignetteSettings;
            float _BT_BloomIntensity;
            float _BT_BloomSampleScale;
            float4 _BT_BloomTex_TexelSize;
            float _BT_PortraitAlphaFromDepth;
            TEXTURE2D(_InternalLutTex); SAMPLER(sampler_InternalLutTex);
            TEXTURE2D(_BT_BloomTex);    SAMPLER(sampler_BT_BloomTex);
            TEXTURE2D_X(_BT_PortraitDepthTex);

            float3 RetailTone(float3 color)
            {
                color = max(color, 0.0) * exp2(13.0 - _EV);
                float3 lms = float3(dot(color, float3(0.390405, 0.549941, 0.00892632)),
                    dot(color, float3(0.0708416, 0.963172, 0.00135775)),
                    dot(color, float3(0.0231082, 0.128021, 0.936245))) * _WhiteBalance;
                color = float3(dot(lms, float3(2.85847, -1.62879, -0.024891)),
                    dot(lms, float3(-0.210182, 1.1582, 0.000324281)),
                    dot(lms, float3(-0.041812, -0.118169, 1.06867)));
                float3 aces = mul(sRGB_2_AP0, color);
                float lo = max(min(aces.r, min(aces.g, aces.b)), 1e-10);
                float hi = max(aces.r, max(aces.g, aces.b));
                float saturation = (max(hi, 1e-10) - lo) / max(hi, 0.01);
                float yc = (aces.r + aces.g + aces.b + 1.75 * sqrt(max(0.0,
                    aces.b * (aces.b - aces.g) + aces.g * (aces.g - aces.r) + aces.r * (aces.r - aces.b)))) / 3.0;
                float x = (saturation - 0.4) / 0.2;
                float s = 0.5 * (1.0 + sign(x) * (1.0 - pow(max(1.0 - abs(x * 0.5), 0.0), 2.0)));
                float glow = yc <= 0.0533333333 ? 0.05 * s : (yc >= 0.16 ? 0.0 : 0.05 * s * (0.08 / max(yc, 1e-10) - 0.5));
                aces *= 1.0 + glow;
                float hue = (aces.r == aces.g && aces.g == aces.b) ? 0.0 : degrees(atan2(1.7320508 * (aces.g - aces.b), 2.0 * aces.r - aces.g - aces.b));
                hue = hue > 180.0 ? hue - 360.0 : (hue < -180.0 ? hue + 360.0 : hue);
                float h = saturate(1.0 - abs(hue / 67.5));
                h = h * h * (3.0 - 2.0 * h);
                aces.r += h * h * saturation * (0.03 - aces.r) * 0.18;
                float3 rgb = max(mul(AP0_2_AP1_MAT, aces), 0.0);
                rgb = lerp(dot(rgb, AP1_RGB2Y).xxx, rgb, 0.96);
                rgb = (rgb * (2.51 * rgb + 0.03)) / (rgb * (2.43 * rgb + 0.59) + 0.14);
                float3 xyz = mul(AP1_2_XYZ_MAT, rgb);
                float sum = max(dot(xyz, 1.0.xxx), 1e-10);
                float2 xy = xyz.xy / sum;
                float y = pow(clamp(xyz.y, 0.0, 65504.0), 0.9811);
                xyz = float3(xy.x, xy.y, 1.0 - xy.x - xy.y) * (y / max(xy.y, 1e-10));
                rgb = mul(XYZ_2_AP1_MAT, xyz);
                rgb = lerp(dot(rgb, AP1_RGB2Y).xxx, rgb, 0.93);
                return saturate(mul(AP1_2_sRGB, rgb));
            }

            half4 FragToneMapping(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
                float4 frame = SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, input.texcoord);
                frame.rgb = clamp(frame.rgb, 0.0, 65000.0);
                // Exact retail bt-tonemapping.shader:12130-12143 HDR bloom combine (applied in
                // linear HDR before vignette, exposure and ACES).
                if (_BT_BloomIntensity > 0.0001)
                {
                    float4 d = float4(-1.0, -1.0, 1.0, 1.0) * _BT_BloomTex_TexelSize.xyxy * (0.5 * _BT_BloomSampleScale);
                    float3 bSum = SAMPLE_TEXTURE2D(_BT_BloomTex, sampler_BT_BloomTex, input.texcoord + d.xy).rgb
                                + SAMPLE_TEXTURE2D(_BT_BloomTex, sampler_BT_BloomTex, input.texcoord + d.zy).rgb
                                + SAMPLE_TEXTURE2D(_BT_BloomTex, sampler_BT_BloomTex, input.texcoord + d.xw).rgb
                                + SAMPLE_TEXTURE2D(_BT_BloomTex, sampler_BT_BloomTex, input.texcoord + d.zw).rgb;
                    frame.rgb += bSum * (0.25 * _BT_BloomIntensity);
                }
                // Exact retail bt-tonemapping.shader:12118-12146 vignette (applied in linear HDR
                // before exposure and ACES). _BT_VignetteSettings = (intensity, smoothness, roundness, 0).
                if (_BT_VignetteSettings.x > 0.0001 && _BT_VignetteSettings.y > 0.0001)
                {
                    float2 vd = abs(input.texcoord - 0.5) * _BT_VignetteSettings.x;
                    vd = pow(max(vd, 1e-6), max(_BT_VignetteSettings.z, 1e-4));
                    float vfactor = saturate(pow(saturate(1.0 - dot(vd, vd)), _BT_VignetteSettings.y));
                    frame.rgb = lerp(_BT_VignetteColor.rgb, frame.rgb, vfactor);
                }
                float3 color = RetailTone(frame.rgb);
                if (_BT_UseInternalLut > 0.5)
                {
                    float3 lutIn = saturate(color);
                    float slice = lutIn.b * _InternalLutParams.z;
                    float index = floor(slice);
                    float2 uv = float2(index * _InternalLutParams.y + lutIn.r * _InternalLutParams.z * _InternalLutParams.x + 0.5 * _InternalLutParams.x,
                        lutIn.g * _InternalLutParams.z * _InternalLutParams.y + 0.5 * _InternalLutParams.y);
                    float3 a = _InternalLutTex.SampleLevel(sampler_InternalLutTex, uv, 0).rgb;
                    float3 b = _InternalLutTex.SampleLevel(sampler_InternalLutTex, uv + float2(_InternalLutParams.y, 0), 0).rgb;
                    color = lerp(a, b, frac(slice));
                }
                #if defined(_PORTRAITCAM)
                // u7-portrait-light-port-1: retail renders portraits into Linear ARGB32 RTs and reads them back as sRGB bytes
                // (PortraitManager.cs:808-813, 869), so its _PORTRAITCAM tone-map program ends in a linear -> sRGB encode where the world
                // program applies 1/(1+_BT_Gamma) (bt-tonemapping.shader:3462-3466). BTUrpCameraBridge sets _PORTRAITCAM for the portrait
                // render only. Retail lines verbatim; the only binding is r0.xyz = color, in and out.
                {
                float4 r0 = float4(color, 0.0);
                // BEGIN retail tail (U6 imageeffects/bt-tonemapping.shader frag_da9992a6f68ec4fe, lines 3646-3651)
  r0.xyz = max(float3(0,0,0), r0.xyz);
  r0.xyz = log2(r0.xyz);
  r0.xyz = float3(0.416666657,0.416666657,0.416666657) * r0.xyz;
  r0.xyz = exp2(r0.xyz);
  r0.xyz = r0.xyz * float3(1.05499995,1.05499995,1.05499995) + float3(-0.0549999997,-0.0549999997,-0.0549999997);
  r0.xyz = max(float3(0,0,0), r0.xyz);
                // END retail tail
                color = r0.xyz;
                }
                #endif
                half outAlpha = frame.a;
                if (_BT_PortraitAlphaFromDepth > 0.5)
                {
                    float rawDepth = LOAD_TEXTURE2D_X(_BT_PortraitDepthTex, int2(input.positionCS.xy)).r;
                    #if UNITY_REVERSED_Z
                    outAlpha = rawDepth > 1e-6 ? 1.0h : 0.0h;
                    #else
                    outAlpha = rawDepth < 1.0 - 1e-6 ? 1.0h : 0.0h;
                    #endif
                }
                return half4(color, outAlpha);
            }
            ENDHLSL
        }

        Pass
        {
            Name "UILayer"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend SrcAlpha OneMinusSrcAlpha

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment FragLayer
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/Color.hlsl"
            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/ACES.hlsl"

            TEXTURE2D(_LayerTex); SAMPLER(sampler_LayerTex);
            float4 _UITint;
            float _BT_ScreenFade;

            struct Attributes { uint vertexID : SV_VertexID; };
            struct Varyings { float4 positionCS : SV_POSITION; float2 uv : TEXCOORD0; };

            Varyings Vert(Attributes input)
            {
                Varyings output;
                output.positionCS = GetFullScreenTriangleVertexPosition(input.vertexID);
                output.uv = GetFullScreenTriangleTexCoord(input.vertexID);
                return output;
            }

            half4 FragLayer(Varyings input) : SV_Target
            {
                half4 layer = SAMPLE_TEXTURE2D(_LayerTex, sampler_LayerTex, input.uv);
                half3 tint = max(_UITint.rgb, 1e-5);
                layer.rgb *= tint;
                layer *= saturate(_BT_ScreenFade <= 0.0 ? 1.0 : _BT_ScreenFade);
                return layer;
            }
            ENDHLSL
        }

        Pass
        {
            Name "Fade"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend SrcAlpha OneMinusSrcAlpha

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment FragFade
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/Color.hlsl"
            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/ACES.hlsl"

            float4 _FadeColor;
            float _FadeAmount;

            struct Attributes { uint vertexID : SV_VertexID; };
            struct Varyings { float4 positionCS : SV_POSITION; };

            Varyings Vert(Attributes input)
            {
                Varyings output;
                output.positionCS = GetFullScreenTriangleVertexPosition(input.vertexID);
                return output;
            }

            half4 FragFade(Varyings input) : SV_Target
            {
                return half4(_FadeColor.rgb, saturate(_FadeAmount));
            }
            ENDHLSL
        }

        Pass
        {
            Name "BakeInternalLut"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend One Zero

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex VertLut
            #pragma fragment FragBakeLut
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            TEXTURE2D(_MainTex);  SAMPLER(sampler_MainTex);
            TEXTURE2D(_CurveTex); SAMPLER(sampler_CurveTex);

            float3 _Lift;
            float3 _Gamma;
            float3 _Gain;
            float3 _ContrastGainGamma;
            float  _Vibrance;
            float4 _HSV;
            float3 _ChannelMixerRed;
            float3 _ChannelMixerGreen;
            float3 _ChannelMixerBlue;

            struct LutAttributes
            {
                float4 positionOS : POSITION;
                float2 uv         : TEXCOORD0;
            };

            struct LutVaryings
            {
                float4 positionCS : SV_POSITION;
                float2 uv         : TEXCOORD0;
            };

            LutVaryings VertLut(LutAttributes input)
            {
                LutVaryings o;
                o.positionCS = TransformObjectToHClip(input.positionOS.xyz);
                o.uv = input.uv;
                return o;
            }

            float3 RgbToHsvRetail(float3 c)
            {
                float4 K = float4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
                float4 p = (c.g < c.b) ? float4(c.bg, K.wz) : float4(c.gb, K.xy);
                float4 q = (c.r < p.x) ? float4(p.xyw, c.r) : float4(c.r, p.yzx);
                float d = q.x - min(q.w, q.y);
                float e = 1e-4;
                return float3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
            }

            float3 HsvToRgbRetail(float3 c)
            {
                float3 p = abs(frac(c.xxx + float3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
                return c.z * lerp(1.0.xxx, saturate(p - 1.0), c.y);
            }

            float4 FragBakeLut(LutVaryings input) : SV_Target
            {
                // Exact port of retail bt-tonemapping.shader:41325-41419 (Pass 5).
                float3 c = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv).rgb;

                // 1. Lift / Gamma / Gain
                float3 gPow = exp2(_Gamma * log2(max(c, 1e-6)));
                c = max(0.0, _Gain * (_Lift * (1.0 - c) + gPow));

                // 2. HSV adjustment
                float3 hsv = RgbToHsvRetail(c);
                hsv.x = frac(hsv.x + _HSV.x);
                hsv.yz *= _HSV.yz;
                c = saturate(HsvToRgbRetail(hsv));

                // 3. Vibrance (exact retail luma weights)
                float cMax = max(c.r, max(c.g, c.b));
                float cMin = min(c.r, min(c.g, c.b));
                float sat = cMax - cMin;
                float vibSign = (_Vibrance > 0.0) ? 1.0 : ((_Vibrance < 0.0) ? -1.0 : 0.0);
                float vibScale = _Vibrance * (1.0 - vibSign * sat) + 1.0;
                float luma = dot(c, float3(0.0396819152, 0.45802179, 0.00609653955));
                c = lerp(luma.xxx, c, vibScale);

                // 4. Contrast / Gain / Gamma
                c = saturate((c - 0.5) * _ContrastGainGamma.x + 0.5);
                float halfPow = 0.5 * exp2(_ContrastGainGamma.y);
                float3 gainLo = exp2(_ContrastGainGamma.y * log2(max(c, 1e-6))) * halfPow;
                float3 gainHi = 1.0 - exp2(_ContrastGainGamma.y * log2(max(1.0 - c, 1e-6))) * halfPow;
                c = (c < 0.5) ? gainLo : gainHi;
                c = exp2(_ContrastGainGamma.z * log2(max(c, 1e-6)));

                // 5. Channel mixer + RGB/Master curves
                float r = saturate(dot(c, _ChannelMixerRed));
                float g = saturate(dot(c, _ChannelMixerGreen));
                float b = saturate(dot(c, _ChannelMixerBlue));
                float mr = SAMPLE_TEXTURE2D(_CurveTex, sampler_CurveTex, float2(r, 0.5)).a;
                float mg = SAMPLE_TEXTURE2D(_CurveTex, sampler_CurveTex, float2(g, 0.5)).a;
                float mb = SAMPLE_TEXTURE2D(_CurveTex, sampler_CurveTex, float2(b, 0.5)).a;
                float outR = SAMPLE_TEXTURE2D(_CurveTex, sampler_CurveTex, float2(mr, 0.5)).r;
                float outG = SAMPLE_TEXTURE2D(_CurveTex, sampler_CurveTex, float2(mg, 0.5)).g;
                float outB = SAMPLE_TEXTURE2D(_CurveTex, sampler_CurveTex, float2(mb, 0.5)).b;
                return float4(outR, outG, outB, 1.0);
            }
            ENDHLSL
        }

        Pass
        {
            Name "BloomPrefilter"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend One Zero

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment FragBloomPrefilter
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            float4 _BT_BloomCurve;      // (threshold - knee, knee * 2, 0.25 / knee, threshold)
            float4 _BT_SrcTexelSize;

            float3 SafeHdr(float3 c)
            {
                return clamp(c, 0.0, 65000.0);
            }

            float3 Median3(float3 a, float3 b, float3 c)
            {
                return a + b + c - min(min(a, b), c) - max(max(a, b), c);
            }

            half4 FragBloomPrefilter(Varyings input) : SV_Target
            {
                // Exact retail bt-tonemapping.shader:105-156 (Pass 0 ANTI_FLICKER).
                float2 uv = input.texcoord;
                float2 tx = _BT_SrcTexelSize.xy;
                float3 s0 = SafeHdr(SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv).rgb);
                float3 s1 = SafeHdr(SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv - float2(tx.x, 0.0)).rgb);
                float3 s2 = SafeHdr(SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv + float2(tx.x, 0.0)).rgb);
                float3 s3 = SafeHdr(SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv - float2(0.0, tx.y)).rgb);
                float3 s4 = SafeHdr(SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv + float2(0.0, tx.y)).rgb);
                float3 m = Median3(Median3(s0, s1, s2), s3, s4);

                float br = max(m.r, max(m.g, m.b));
                float rq = clamp(br - _BT_BloomCurve.x, 0.0, _BT_BloomCurve.y);
                rq = _BT_BloomCurve.z * rq * rq;
                float w = max(rq, br - _BT_BloomCurve.w) / (br + 1e-5);
                return half4(m * w, 0.0);
            }
            ENDHLSL
        }

        Pass
        {
            Name "BloomDownsample"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend One Zero

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment FragBloomDownsample
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            float4 _BT_SrcTexelSize;
            float  _BT_UseKaris;

            half4 FragBloomDownsample(Varyings input) : SV_Target
            {
                // Exact retail bt-tonemapping.shader:212-270 (Pass 1 ANTI_FLICKER / Pass 2 box).
                float2 uv = input.texcoord;
                float2 tx = _BT_SrcTexelSize.xy;
                float3 s0 = SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv + float2(-tx.x, -tx.y)).rgb;
                float3 s1 = SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv + float2( tx.x, -tx.y)).rgb;
                float3 s2 = SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv + float2(-tx.x,  tx.y)).rgb;
                float3 s3 = SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv + float2( tx.x,  tx.y)).rgb;
                if (_BT_UseKaris > 0.5)
                {
                    float w0 = 1.0 / (1.0 + max(s0.r, max(s0.g, s0.b)));
                    float w1 = 1.0 / (1.0 + max(s1.r, max(s1.g, s1.b)));
                    float w2 = 1.0 / (1.0 + max(s2.r, max(s2.g, s2.b)));
                    float w3 = 1.0 / (1.0 + max(s3.r, max(s3.g, s3.b)));
                    return half4((s0 * w0 + s1 * w1 + s2 * w2 + s3 * w3) / max(w0 + w1 + w2 + w3, 1e-5), 0.0);
                }
                return half4((s0 + s1 + s2 + s3) * 0.25, 0.0);
            }
            ENDHLSL
        }

        Pass
        {
            Name "BloomUpsample"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend One Zero

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment FragBloomUpsample
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"

            TEXTURE2D(_BT_BloomBaseTex); SAMPLER(sampler_BT_BloomBaseTex);
            float4 _BT_SrcTexelSize;
            float  _BT_BloomSampleScale;

            half4 FragBloomUpsample(Varyings input) : SV_Target
            {
                // Exact retail bt-tonemapping.shader:414-439 (Pass 3 tent upsample + additive combine).
                float2 uv = input.texcoord;
                float4 d = float4(-1.0, -1.0, 1.0, 1.0) * _BT_SrcTexelSize.xyxy * (0.5 * _BT_BloomSampleScale);
                float3 s = SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv + d.xy).rgb
                         + SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv + d.zy).rgb
                         + SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv + d.xw).rgb
                         + SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_LinearClamp, uv + d.zw).rgb;
                float3 baseCol = SAMPLE_TEXTURE2D(_BT_BloomBaseTex, sampler_BT_BloomBaseTex, uv).rgb;
                return half4(s * 0.25 + baseCol, 0.0);
            }
            ENDHLSL
        }
    }
    Fallback Off
}
