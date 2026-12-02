Shader "Hidden/BT-SkyGenerateLUT"
{
	Properties
	{
		_MainTex ("Texture", 2D) = "white" {}
		_SkyArray ("Array", 2DArray) = "white" {}
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" }
		Pass
		{
			Name "LUTSource"
			ZWrite Off ZTest Always Cull Off
			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex);
			TEXTURE2D_ARRAY(_SkyArray); SAMPLER(sampler_SkyArray);
			float _Slice, _UseArray;
			struct Attributes { float4 positionOS : POSITION; float2 uv : TEXCOORD0; };
			struct Varyings { float4 positionCS : SV_POSITION; float3 uv : TEXCOORD0; };
			Varyings vert(Attributes input)
			{
				Varyings o;
				o.uv = float3(input.uv.x, 1.0 - input.uv.y, _Slice);
				o.positionCS = float4(input.positionOS.xy * 2.0, 0.0, 1.0);
				return o;
			}
			half4 frag(Varyings input) : SV_Target
			{
				if (_UseArray < 0.5)
					return _MainTex.Sample(sampler_MainTex, input.uv.xy);
				return _SkyArray.Sample(sampler_SkyArray, input.uv);
			}
			ENDHLSL
		}
		Pass
		{
			Name "LUTCopy"
			ZWrite Off ZTest Always Cull Off
			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
			TEXTURE2D(_SampleTex); SAMPLER(sampler_SampleTex);
			float _Slice;
			struct Attributes { float4 positionOS : POSITION; float2 uv : TEXCOORD0; };
			struct Varyings { float4 positionCS : SV_POSITION; float3 uv : TEXCOORD0; };
			Varyings vert(Attributes input)
			{
				Varyings o;
				o.uv = float3(input.uv.x, 1.0 - input.uv.y, _Slice);
				o.positionCS = float4(input.positionOS.xy * 2.0, 0.0, 1.0);
				return o;
			}
			half4 frag(Varyings input) : SV_Target
			{
				return _SampleTex.Sample(sampler_SampleTex, input.uv.xy);
			}
			ENDHLSL
		}
	}
}
