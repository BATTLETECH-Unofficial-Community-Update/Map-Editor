Shader "Hidden/BT-ExplosionFlare"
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
			Name "SphereFlare"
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

			TEXTURE2D(_DepthDownsampleVFX); SAMPLER(sampler_DepthDownsampleVFX);

			float4 _ExplosionColor;

			struct Attributes
			{
				float4 positionOS : POSITION;
				float3 normalOS   : NORMAL;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float4 screenPos  : TEXCOORD0;
				float3 positionWS : TEXCOORD1;
				float3 viewNormal : TEXCOORD2;
			};

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				VertexPositionInputs pos = GetVertexPositionInputs(input.positionOS.xyz);
				output.positionCS = pos.positionCS;
				output.screenPos = ComputeScreenPos(pos.positionCS);
				output.positionWS = pos.positionWS;
				output.viewNormal = TransformWorldToViewDir(TransformObjectToWorldNormal(input.normalOS));
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
				float2 uv = input.screenPos.xy / max(input.screenPos.w, 1e-5);
				// The downsample is read as a 2x2 gather: x/w hold the near and far taps used
				// by retail to reject the back half of the flare sphere.
				float4 depthTap = _DepthDownsampleVFX.Gather(sampler_DepthDownsampleVFX, uv);
				float d0 = BTSpaceLinearEyeDepth(depthTap.x);
				float d1 = BTSpaceLinearEyeDepth(depthTap.z);
				if (d0 < d1)
					discard;

				float soft = saturate(0.02 * abs(d0 - d1));
				soft = (3.0 - 2.0 * soft) * soft * soft;

				float nz = input.viewNormal.z;
				float normalTerm = nz * nz;
				normalTerm *= normalTerm;

				float dist = distance(input.positionWS, GetCameraPositionWS());
				float falloff = saturate(0.025 * (dist - 10.0));
				falloff = (3.0 - 2.0 * falloff) * falloff * falloff;

				return _ExplosionColor * (normalTerm * soft * falloff);
			}
			ENDHLSL
		}
		Pass
		{
			Name "FlareBlur"
			Tags { "LightMode"="UniversalForward" }
			ZWrite Off
			ZTest Always
			Cull Off

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag
			#pragma multi_compile _ _LIGHTQUAL_HIGH
			#pragma multi_compile _ _LIGHTQUAL_LOW
			#pragma multi_compile _ _LIGHTQUAL_MED

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_FlareRT0); SAMPLER(sampler_FlareRT0);

			float4 _ExplosionPos;

			struct Attributes
			{
				float4 positionOS : POSITION;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float2 uv         : TEXCOORD0;
				float2 center     : TEXCOORD1;
			};

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				output.positionCS = TransformObjectToHClip(input.positionOS.xyz);
				output.uv = float2(input.uv.x, 1.0 - input.uv.y);
				float4 centerCS = TransformWorldToHClip(_ExplosionPos.xyz);
				float4 centerSS = ComputeScreenPos(centerCS);
				output.center = centerSS.xy / max(centerSS.w, 1e-5);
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

				float2 delta = input.center - input.uv;
				float len = length(delta);
				float2 dir = delta / max(len, 1e-5);
				float2 p = input.uv;
				float3 acc = 0.0;
				float count = 0.0;

				[loop]
				for (int i = 0; i < steps; i++)
				{
					if (dot(dir, input.center - p) < 0.0)
						break;
					float w = (float)(steps - i) / (float)steps;
					w = w * w * w * w;
					acc += SAMPLE_TEXTURE2D(_FlareRT0, sampler_FlareRT0, p).rgb * w;
					p += dir * (0.064 / (float)steps);
					count += 1.0;
				}

				return half4(acc * ((float)steps / max(count, 1.0)), 1.0);
			}
			ENDHLSL
		}
		Pass
		{
			Name "FlareComposite"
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

			TEXTURE2D(_FlareRT1); SAMPLER(sampler_FlareRT1);
			TEXTURE2D(_DepthDownsampleVFX); SAMPLER(sampler_DepthDownsampleVFX);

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
				float4 tapDepth = _DepthDownsampleVFX.Gather(sampler_DepthDownsampleVFX, uv);
				float centerDepth = Linear01Depth(SampleSceneDepth(uv), _ZBufferParams);
				float4 tap01 = float4(
					Linear01Depth(tapDepth.x, _ZBufferParams),
					Linear01Depth(tapDepth.y, _ZBufferParams),
					Linear01Depth(tapDepth.z, _ZBufferParams),
					Linear01Depth(tapDepth.w, _ZBufferParams)) - centerDepth;

				if (all(abs(tap01) < 0.05))
					return SAMPLE_TEXTURE2D(_FlareRT1, sampler_FlareRT1, uv);

				float4 r = _FlareRT1.Gather(sampler_FlareRT1, uv);
				float4 g = _FlareRT1.GatherGreen(sampler_FlareRT1, uv);
				float4 b = _FlareRT1.GatherBlue(sampler_FlareRT1, uv);

				int pick = 0;
				float best = abs(tap01.x);
				if (abs(tap01.y) < best) { best = abs(tap01.y); pick = 1; }
				if (abs(tap01.z) < best) { best = abs(tap01.z); pick = 2; }
				if (abs(tap01.w) < best) { pick = 3; }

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
