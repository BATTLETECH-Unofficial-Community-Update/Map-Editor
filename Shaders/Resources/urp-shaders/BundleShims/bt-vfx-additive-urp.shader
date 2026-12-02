Shader "BattleTech/VFX/Additive"
{
	Properties
	{
		_MainTex ("Texture", 2D) = "white" {}
		[HDR] _ColorBB ("Black Body Tint", Color) = (0,0,0,1)
		[MaterialToggle(_ANIMATE)] _UseBiome ("Animate", Float) = 0
		_Speed ("Speed", Float) = 1
		[MaterialToggle(_VISFOW)] _VisFOW ("Visible in Fog of War", Float) = 0
		[MaterialToggle(_VERTCOLOR)] _VertColor ("Use Particle Color", Float) = 0
		[MaterialToggle(_STROBE)] _Strobe ("Use Strobe", Float) = 0
		_StrobeFrequency ("Strobe Frequency", Float) = 1
		_StrobeCap ("Strobe Cap", Float) = 0
		_DepthFade ("Depth Fade Factor", Float) = 1
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Transparent" "Queue"="Transparent+1" "IgnoreProjector"="true" "PreviewType"="Plane" }
		LOD 100
		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			Blend One One
			ZWrite Off
			Cull Off

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex BTVfxVertex
			#pragma fragment frag
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ANIMATE
			#pragma multi_compile_fragment _ _STROBE
			#pragma multi_compile_fragment _ _VISFOW
			#pragma multi_compile_fragment _ _VERTCOLOR
			#pragma multi_compile_fragment _ SOFTPARTICLES_ON
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVfx.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			float4 _ColorBB;
			float _UseBiome, _Speed, _VisFOW, _VertColor, _Strobe;
			float _StrobeFrequency, _StrobeCap, _DepthFade;

			half4 frag(BTVfxVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				float2 uv = TRANSFORM_TEX(input.uv0, _MainTex);
				#if defined(_ANIMATE)
				uv.y += _Time.y * _Speed;
				#endif

				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
				half4 vc = half4(1, 1, 1, 1);
				#if defined(_VERTCOLOR)
				vc = input.color;
				#else
				vc = lerp(half4(1, 1, 1, 1), input.color, saturate(_VertColor));
				#endif

				half3 col = tex.rgb * _ColorBB.rgb * vc.rgb;
				half alpha = tex.a * _ColorBB.a * vc.a;

				#if defined(_STROBE)
				col *= BTVfxStrobe(_StrobeFrequency, _StrobeCap);
				#endif

				#if defined(_VISFOW)
				alpha *= BTVfxFogOfWarVisibility(input.positionWS);
				#endif

				#if defined(SOFTPARTICLES_ON)
				alpha *= BTVfxDepthFade(input.screenUV, input.positionWS, _DepthFade);
				#endif

				col *= saturate(alpha);
				return half4(col, saturate(alpha));
			}
			ENDHLSL
		}
	}
}
