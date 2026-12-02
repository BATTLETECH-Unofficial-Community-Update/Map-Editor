Shader "Particles/Standard Unlit"
{
	Properties
	{
		_MainTex ("Albedo", 2D) = "white" {}
		_Color ("Color", Color) = (1,1,1,1)
		_Cutoff ("Alpha Cutoff", Range(0.0, 1.0)) = 0.5
		_SoftParticlesNearFadeDistance ("Soft Particles Near Fade", Float) = 0.0
		_SoftParticlesFarFadeDistance ("Soft Particles Far Fade", Float) = 1.0
		_SoftParticleFadeParams ("Soft Particle Fade Params", Vector) = (0,0,0,0)
		_InvFade ("Soft Particles Factor", Range(0.01,3.0)) = 1.0
		[HideInInspector] _Mode ("__mode", Float) = 0.0
		[HideInInspector] _ColorMode ("__colormode", Float) = 0.0
		[HideInInspector] _SrcBlend ("__src", Float) = 1.0
		[HideInInspector] _DstBlend ("__dst", Float) = 0.0
		[HideInInspector] _ZWrite ("__zw", Float) = 1.0
		[HideInInspector] _Cull ("__cull", Float) = 0.0
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Transparent" "IgnoreProjector"="True" "PreviewType"="Plane" "Queue"="Transparent" }
		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			Blend [_SrcBlend] [_DstBlend]
			ZWrite [_ZWrite]
			Cull [_Cull]

			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex BTVfxVertex
			#pragma fragment frag
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ALPHATEST_ON _ALPHABLEND_ON _ALPHAPREMULTIPLY_ON
			#pragma multi_compile_fragment _ SOFTPARTICLES_ON
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVfx.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			half4 _Color;
			half _Cutoff;
			float _SoftParticlesNearFadeDistance, _SoftParticlesFarFadeDistance, _InvFade;
			float4 _SoftParticleFadeParams;

			half4 frag(BTVfxVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				half4 col = tex * _Color * input.color;

				#if defined(SOFTPARTICLES_ON)
				float fadeDist = max(_SoftParticlesFarFadeDistance - _SoftParticlesNearFadeDistance, 1e-4);
				half softFade = BTVfxDepthFade(input.screenUV, input.positionWS, fadeDist);
				col.a *= softFade;
				#endif

				#if defined(_ALPHATEST_ON)
				clip(col.a - _Cutoff);
				#elif defined(_ALPHAPREMULTIPLY_ON)
				col.rgb *= col.a;
				#elif defined(_ALPHABLEND_ON)
				col.a = saturate(col.a);
				#endif

				return col;
			}
			ENDHLSL
		}
	}
}
