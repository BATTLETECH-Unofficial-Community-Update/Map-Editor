Shader "Legacy Shaders/VertexLit"
{
	// URP shim for Unity's built-in "Legacy Shaders/VertexLit" (retail's envMatRock_roughTerrain_* and envMatRock_detailStones_* bind it).
	// shortcut: the built-in is per-vertex lit with a _SpecColor/_Shininess highlight; here it is a diffuse G-buffer surface (albedo = _MainTex * _Color,
	// emission = _Emission, smoothness from _Shininess and _SpecColor), lit by UCU's Deferred+ like the other opaque shims. Upgrade only if a frame shows
	// the rock highlight missing against retail.
	Properties
	{
		_Color ("Main Color", Color) = (1,1,1,1)
		_SpecColor ("Spec Color", Color) = (0.5,0.5,0.5,1)
		_Emission ("Emissive Color", Color) = (0,0,0,0)
		[PowerSlider(5.0)] _Shininess ("Shininess", Range(0.01, 1)) = 0.7
		_MainTex ("Base (RGB)", 2D) = "white" {}
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" }
		LOD 100

		HLSLINCLUDE
		#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

		TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;

		float4 _Color;
		float4 _SpecColor;
		float4 _Emission;
		half _Shininess;

		void SampleVertexLitSurface(BTVaryings i, out SurfaceData s)
		{
			s = (SurfaceData)0;
			float2 uv = TRANSFORM_TEX(i.uv0, _MainTex);
			half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
			s.albedo = tex.rgb * _Color.rgb;
			s.alpha = 1.0;
			s.metallic = 0.0;
			s.smoothness = saturate(_Shininess * dot(_SpecColor.rgb, half3(0.3333, 0.3333, 0.3333)));
			s.occlusion = 1.0;
			s.normalTS = half3(0, 0, 1);
			s.emission = _Emission.rgb;
		}

		#include "Packages/com.ucu.mapkit/Shaders/URP/BundleShims/BTUrpShimPasses.hlsl"
		ENDHLSL

		Pass
		{
			Name "UniversalGBuffer"
			Tags { "LightMode"="UniversalGBuffer" }
			ZWrite On
			ZTest LEqual
			Cull Back

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex BTVertex
			#pragma fragment fragGBuffer
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _RENDER_PASS_ENABLED
			#include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutputFormat.hlsl"
			#pragma multi_compile_instancing

			GBufferFragOutput fragGBuffer(BTVaryings input)
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s;
				SampleVertexLitSurface(input, s);
				half3 normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				return BTGBufferFragment(input, s, normalWS);
			}
			ENDHLSL
		}

		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			ZWrite On
			ZTest LEqual
			Cull Back

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex BTVertex
			#pragma fragment fragForward
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
			#pragma multi_compile_fragment _ _SHADOWS_SOFT _SHADOWS_SOFT_LOW _SHADOWS_SOFT_MEDIUM _SHADOWS_SOFT_HIGH
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_instancing

			half4 fragForward(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s;
				SampleVertexLitSurface(input, s);
				half3 normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				half4 col = BTForwardFragment(input, s, normalWS);
				col.a = 1.0;
				return col;
			}
			ENDHLSL
		}

		Pass
		{
			Name "ShadowCaster"
			Tags { "LightMode"="ShadowCaster" }
			ZWrite On
			ZTest LEqual
			ColorMask 0
			Cull Back

			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex BTShimShadowVertex
			#pragma fragment BTShimShadowFragment
			#pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW
			#pragma multi_compile_instancing
			ENDHLSL
		}

		Pass
		{
			Name "DepthOnly"
			Tags { "LightMode"="DepthOnly" }
			ZWrite On
			ColorMask 0
			Cull Back

			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex BTVertex
			#pragma fragment BTShimDepthFragment
			#pragma multi_compile_instancing
			ENDHLSL
		}

		Pass
		{
			Name "DepthNormals"
			Tags { "LightMode"="DepthNormals" }
			ZWrite On
			Cull Back

			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex BTVertex
			#pragma fragment BTShimDepthNormalsFragment
			#pragma multi_compile_instancing
			ENDHLSL
		}
	}
}
