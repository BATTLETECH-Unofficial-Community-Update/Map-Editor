Shader "Hidden/BT-ConvertToSDF"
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
			Name "JumpFloodSeed"
			Tags { "LightMode"="UniversalForward" }
			ZWrite Off
			ZTest Always
			Cull Off

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex);
			float4 _MainTex_TexelSize;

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
				float4 center = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
				bool inside = center.a >= 0.5;
				float2 texel = _MainTex_TexelSize.xy;

				float nearest = 1e9;
				half3 seed = inside ? half3(0.0, 0.0, 0.0) : half3(1.0, 1.0, 1.0);

				[loop]
				for (int y = -16; y <= 16; y++)
				{
					[loop]
					for (int x = -16; x <= 16; x++)
					{
						if (x == 0 && y == 0)
							continue;
						float2 offset = float2(x, y);
						float4 tap = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv + offset * texel);
						float tapInside = tap.a >= 0.5 ? 1.0 : 0.0;
						if (tapInside == (inside ? 1.0 : 0.0))
							continue;
						float dist = length(offset * texel);
						if (dist < nearest)
						{
							nearest = dist;
							seed = tap.rgb;
						}
					}
				}

				// Alpha encodes the signed distance: 0.5 at the boundary, rising inward and
				// falling outward. The 16-texel reach is the search radius above.
				float reach = 16.0 * max(abs(texel.x), 1e-6);
				float normalized = nearest < 1e8 ? nearest / reach : 2.0;
				float alpha = inside
					? saturate(0.5 + 0.5 * (normalized - 0.0625))
					: saturate(0.5 - 0.5 * normalized);
				return half4(seed, alpha);
			}
			ENDHLSL
		}
		Pass
		{
			Name "ResolveDistance"
			Tags { "LightMode"="UniversalForward" }
			ZWrite Off
			ZTest Always
			Cull Off

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex);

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
				return SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv);
			}
			ENDHLSL
		}
	}
}
