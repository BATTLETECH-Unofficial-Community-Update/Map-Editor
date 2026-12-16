Shader "Hidden/BT-TerrainAmbient"
{
	Properties
	{
		_MainTex ("Texture", 2D) = "white" {}
	}
	SubShader
	{
		Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" }
		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			ZWrite On

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex);

			CBUFFER_START(UnityPerMaterial)
				float4 _MainTex_ST;
				float _TilingFactor;
			CBUFFER_END

			struct Attributes
			{
				float4 positionOS : POSITION;
				float3 normalOS   : NORMAL;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float3 normalWS   : TEXCOORD0;
			};

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				output.positionCS = TransformObjectToHClip(input.positionOS.xyz);
				output.normalWS = TransformObjectToWorldNormal(input.normalOS);
				return output;
			}

			// Ambient-only bake. The retail body evaluates L2 SH from the vertex normal (BT_SHA/B/C)
			// and writes (0, 1, 0, 1) to the second target; URP's per-probe SH replaces the globals.
			struct FragOut
			{
				half4 ambient : SV_Target0;
				half4 mask    : SV_Target1;
			};

			FragOut frag(Varyings input)
			{
				FragOut output = (FragOut)0;
				output.ambient = half4(SampleSH(normalize(input.normalWS)), 1.0);
				output.mask = half4(0.0, 1.0, 0.0, 1.0);
				return output;
			}
			ENDHLSL
		}
	}
}
