Shader "Hidden/BT-SunFlare"
{
	Properties
	{
		_MainTex ("Texture", 2D) = "white" {}
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" }
		Pass
		{
			Name "SunFlare"
			Tags { "LightMode"="UniversalForward" }
			Blend One One
			ZWrite Off
			ZTest Always
			Cull Off

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag
			#pragma multi_compile _ _BT_SUNLIGHT_CONTROL
			#pragma multi_compile _ _SPACE

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_SunburstTex); SAMPLER(sampler_SunburstTex);
			TEXTURE2D(_TransmittanceLUT); SAMPLER(sampler_TransmittanceLUT);
			TEXTURE2D(_StreakTex); SAMPLER(sampler_StreakTex);

			float4 _StreakColor;
			float4 _CoreColor;

			struct Attributes
			{
				float4 positionOS : POSITION;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float4 uv         : TEXCOORD0;
				float4 dir        : TEXCOORD1;
				float2 sunUV      : TEXCOORD2;
			};

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;

				float3 sunDir = BTSpaceSunDirection();
				float3 sunWorld = GetCameraPositionWS() + sunDir * (_ProjectionParams.z * 0.9);
				float4 clip = TransformWorldToHClip(sunWorld);
				float3 ndc = clip.xyz / max(clip.w, 1e-5);
				float4 sunScreen = ComputeScreenPos(clip);
				float2 sunUV = sunScreen.xy / max(sunScreen.w, 1e-5);

				float aspect = _ScreenParams.x / max(_ScreenParams.y, 1e-5);
				float2 fromCenter = sunUV - 0.5;
				float2 direction = fromCenter * rsqrt(max(dot(fromCenter, fromCenter), 1e-8));

				float2 edgeA = saturate(20.0 * sunUV);
				float2 edgeB = saturate(-20.0 * (sunUV - 1.0));
				edgeA = (3.0 - 2.0 * edgeA) * edgeA * edgeA;
				edgeB = (3.0 - 2.0 * edgeB) * edgeB * edgeB;
				float edgeFade = edgeA.x * edgeA.y * edgeB.x * edgeB.y;
				float quadScale = 4.0 - 2.0 * edgeFade;

				float3 local = float3(input.positionOS.x, input.positionOS.y * aspect, input.positionOS.z);
				output.positionCS = float4(ndc + float3(local.xy * quadScale, local.z), 1.0);
				output.uv = float4(input.uv, 0.0, 0.0);
				output.sunUV = sunUV;
				output.dir = float4(direction, edgeFade, edgeFade);
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
				float2 ndc = input.uv.xy * 2.0 - 1.0;
				float2 g = 2.5 * ndc;

				// The streak texture covers only the inner 40% of the quad (uv 0..1); its edge texels are 0.
				// The asset imports with Repeat, so outside that window it tiled a copy of the streak that
				// ended in a hard vertical edge at the quad border (visible as a cyan seam when the sun is
				// left of centre). Zero it outside the texture's own domain; inside is unchanged.
				float2 streakUV = g * 0.5 + 0.5;
				float2 streakIn = step(0.0, streakUV) * step(streakUV, 1.0);
				float streak = SAMPLE_TEXTURE2D(_StreakTex, sampler_StreakTex, streakUV).r * streakIn.x * streakIn.y;
				half3 color = _StreakColor.rgb * (0.5 * streak);

				float2 rotated;
				rotated.x = g.x * input.dir.x - g.y * input.dir.y;
				rotated.y = g.y * input.dir.x + g.x * input.dir.y;
				half burst = SAMPLE_TEXTURE2D(_SunburstTex, sampler_SunburstTex, rotated * 0.5 + 0.5).r;
				color += _CoreColor.rgb * burst;

				// Retail occludes the flare by counting 9 taps of near-plane depth around the
				// sun's screen position; the count also fades the quad near the screen edge.
				float2 texel = _CameraDepthTexture_TexelSize.xy;
				float visible = 0.0;
				[loop]
				for (int y = -1; y <= 1; y++)
				{
					[loop]
					for (int x = -1; x <= 1; x++)
					{
						float raw = SampleSceneDepth(input.sunUV + texel * float2(x, y));
						visible += Linear01Depth(raw, _ZBufferParams) > 0.999 ? 1.0 : 0.0;
					}
				}

			#ifdef _BT_SUNLIGHT_CONTROL
				half4 trans = 1.0;
				#ifndef _SPACE
					trans = SAMPLE_TEXTURE2D(_TransmittanceLUT, sampler_TransmittanceLUT, float2(BTSpaceSunDirection().y * 0.5 + 0.5, 0.5));
				#endif
				color *= _BT_SunlightColor.rgb * _BT_SunlightIntensity * trans.rgb * trans.a * _BT_SunlightFlare.rgb * 0.25;
			#endif

				return half4(color * (visible / 9.0) * input.dir.z, 0.0);
			}
			ENDHLSL
		}
	}
}
