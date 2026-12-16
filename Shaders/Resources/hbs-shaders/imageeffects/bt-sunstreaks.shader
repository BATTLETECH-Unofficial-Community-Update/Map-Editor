Shader "Hidden/BT-SunStreaks"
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
			Name "Scattering"
			Tags { "LightMode"="UniversalForward" }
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

			TEXTURE2D(_TransmittanceLUT); SAMPLER(sampler_TransmittanceLUT);
			TEXTURE2D(_ScatteringDepth); SAMPLER(sampler_ScatteringDepth);
			TEXTURE2D(_ScatteringTex); SAMPLER(sampler_ScatteringTex);

			float4 _ScatteringProps;

			struct Attributes
			{
				float4 positionOS : POSITION;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float4 uv         : TEXCOORD0;
				float4 tint       : TEXCOORD1;
				float4 screenPos  : TEXCOORD2;
			};

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;

				float3 sunDir = BTSpaceSunDirection();
				float3 sunWorld = GetCameraPositionWS() + sunDir * (_ProjectionParams.z * 0.9);
				float4 clip = TransformWorldToHClip(sunWorld);
				float3 ndc = clip.xyz / max(clip.w, 1e-5);
				float aspect = _ScreenParams.x / max(_ScreenParams.y, 1e-5);

				float3 local = float3(input.positionOS.x, input.positionOS.y * aspect, input.positionOS.z);
				output.positionCS = float4(ndc + local * _ScatteringProps.x, 1.0);
				output.uv = float4(input.uv, 0.0, 0.0);
				output.screenPos = ComputeScreenPos(output.positionCS);

				half3 tint = BTSpaceSunColor() * 0.25;
			#ifdef _BT_SUNLIGHT_CONTROL
				tint = _BT_SunlightColor.rgb * _BT_SunlightIntensity * 0.25;
				#ifndef _SPACE
					half4 lut = SAMPLE_TEXTURE2D_LOD(_TransmittanceLUT, sampler_TransmittanceLUT, float2(sunDir.y * 0.5 + 0.5, 0.5), 0.0);
					tint *= lut.rgb * lut.a;
				#endif
			#endif
				output.tint = float4(tint, 1.0);
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
				float2 uv = input.screenPos.xy / max(input.screenPos.w, 1e-5);
				float raw = SAMPLE_TEXTURE2D(_ScatteringDepth, sampler_ScatteringDepth, uv).r;
				if (Linear01Depth(raw, _ZBufferParams) < 0.25)
					return half4(0.0, 0.0, 0.0, 1.0);
				half3 scattering = SAMPLE_TEXTURE2D(_ScatteringTex, sampler_ScatteringTex, input.uv.xy).rgb;
				return half4(scattering * input.tint.rgb, 1.0);
			}
			ENDHLSL
		}
		Pass
		{
			Name "StreakBlur"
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
			#pragma multi_compile _ _LIGHTQUAL_HIGH
			#pragma multi_compile _ _LIGHTQUAL_LOW
			#pragma multi_compile _ _LIGHTQUAL_MED

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_ScatteringRT0); SAMPLER(sampler_ScatteringRT0);

			float4 _ScatteringColor;
			float4 _ScatteringProps;

			struct Attributes
			{
				float4 positionOS : POSITION;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float4 uv         : TEXCOORD0;
			};

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				output.positionCS = TransformObjectToHClip(input.positionOS.xyz);
				float4 clip = TransformWorldToHClip(GetCameraPositionWS() + BTSpaceSunDirection() * (_ProjectionParams.z * 0.9));
				float4 sunScreen = ComputeScreenPos(clip);
				output.uv = float4(input.uv.x, 1.0 - input.uv.y, sunScreen.xy / max(sunScreen.w, 1e-5));
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
			#if defined(_LIGHTQUAL_LOW)
				const int steps = 16;
			#elif defined(_LIGHTQUAL_MED)
				const int steps = 24;
			#else
				const int steps = 32;
			#endif

				float2 delta = input.uv.zw - input.uv.xy;
				float dist = length(delta);
				float2 dir = delta / max(dist, 1e-5);
				float2 p = input.uv.xy;
				float4 sum = 0.0;
				float count = 0.0;

				[loop]
				for (int i = 0; i < steps; i++)
				{
					if (dist < _ScatteringProps.y * (float)i)
						break;
					float w = (float)(steps - i) / (float)steps;
					sum += SAMPLE_TEXTURE2D(_ScatteringRT0, sampler_ScatteringRT0, p) * w;
					p += dir * _ScatteringProps.y;
					count += 1.0;
				}

				float4 average = sum * ((float)steps / max(count, 1.0));
				float4 center = SAMPLE_TEXTURE2D(_ScatteringRT0, sampler_ScatteringRT0, input.uv.xy);
				float4 result = average * _ScatteringProps.z + center;
				return half4(_ScatteringColor.rgb * result.rgb, result.a);
			}
			ENDHLSL
		}
		Pass
		{
			Name "StreakComposite"
			Tags { "LightMode"="UniversalForward" }
			Blend One One
			ZWrite Off
			ZTest Always
			Cull Off

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex);
			TEXTURE2D(_ScatteringDepth); SAMPLER(sampler_ScatteringDepth);

			struct Attributes
			{
				float4 positionOS : POSITION;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float2 uv         : TEXCOORD0;
			};

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				output.positionCS = TransformObjectToHClip(input.positionOS.xyz);
				output.uv = input.uv;
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
				float2 uv = input.uv;
				float4 tapDepth = _ScatteringDepth.Gather(sampler_ScatteringDepth, uv);
				float centerDepth = Linear01Depth(SampleSceneDepth(uv), _ZBufferParams);
				float4 diff = float4(
					Linear01Depth(tapDepth.x, _ZBufferParams),
					Linear01Depth(tapDepth.y, _ZBufferParams),
					Linear01Depth(tapDepth.z, _ZBufferParams),
					Linear01Depth(tapDepth.w, _ZBufferParams)) - centerDepth;

				if (all(abs(diff) < 0.25))
					return SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);

				float4 r = _MainTex.Gather(sampler_MainTex, uv);
				float4 g = _MainTex.GatherGreen(sampler_MainTex, uv);
				float4 b = _MainTex.GatherBlue(sampler_MainTex, uv);

				int pick = 0;
				float best = abs(diff.x);
				if (abs(diff.y) < best) { best = abs(diff.y); pick = 1; }
				if (abs(diff.z) < best) { best = abs(diff.z); pick = 2; }
				if (abs(diff.w) < best) { pick = 3; }

				float3 color;
				if (pick == 0) color = float3(r.x, g.x, b.x);
				else if (pick == 1) color = float3(r.y, g.y, b.y);
				else if (pick == 2) color = float3(r.z, g.z, b.z);
				else color = float3(r.w, g.w, b.w);
				return half4(color, 1.0);
			}
			ENDHLSL
		}
	}
}
