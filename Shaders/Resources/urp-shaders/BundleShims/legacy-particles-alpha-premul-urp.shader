Shader "Legacy Shaders/Particles/Alpha Blended Premultiply"
{
	Properties
	{
		_TintColor ("Tint Color", Color) = (0.5,0.5,0.5,0.5)
		_MainTex ("Particle Texture", 2D) = "white" {}
		_InvFade ("Soft Particles Factor", Range(0.01,3.0)) = 1.0
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "Queue"="Transparent" "IgnoreProjector"="True" "RenderType"="Transparent" "PreviewType"="Plane" }
		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			Blend One OneMinusSrcAlpha
			ColorMask RGB
			Cull Off
			ZWrite Off

			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex BTVfxVertex
			#pragma fragment frag
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ SOFTPARTICLES_ON
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVfx.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			half4 _TintColor;
			float _InvFade;

			half4 frag(BTVfxVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				half4 col = 2.0h * input.color * _TintColor * tex;
				#if defined(SOFTPARTICLES_ON)
				half fade = BTVfxDepthFade(input.screenUV, input.positionWS, 1.0 / max(_InvFade, 1e-4));
				col *= fade;
				#endif
				col.a = saturate(col.a);
				return col;
			}
			ENDHLSL
		}
	}
}
