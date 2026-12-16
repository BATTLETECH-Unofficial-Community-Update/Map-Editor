Shader "Unlit/Transparent"
{
	Properties
	{
		_MainTex ("Base (RGB) Trans (A)", 2D) = "white" {}
		_Color ("Color", Color) = (1,1,1,1)
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "Queue"="Transparent" "IgnoreProjector"="True" "RenderType"="Transparent" }
		LOD 100
		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			Blend SrcAlpha OneMinusSrcAlpha
			ZWrite Off
			Cull Off

			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex BTVfxVertex
			#pragma fragment frag
			#pragma multi_compile_instancing
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVfx.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			half4 _Color;

			half4 frag(BTVfxVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				return tex * _Color;
			}
			ENDHLSL
		}
	}
}
