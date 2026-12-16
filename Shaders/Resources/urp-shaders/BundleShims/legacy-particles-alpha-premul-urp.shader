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
			#pragma fragment BTParticleFrag
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ SOFTPARTICLES_ON
			#define BT_PARTICLE_PREMUL
			#include "Packages/com.ucu.mapkit/Shaders/URP/BundleShims/BTUrpLegacyParticle.hlsl"
			ENDHLSL
		}
	}
}
