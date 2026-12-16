Shader "BattleTech/VFX/VFX-Deferred"
{
	Properties
	{
		_TintColor ("Base Color", Color) = (0,0,0,1)
		_MainTex ("Base", 2D) = "white" {}
		[HDR] _ColorBB ("Emissive", Color) = (0,0,0,1)
		_Glossiness ("Smoothness", Range(0,1)) = 0.5
		[Gamma] _Metallic ("Metallic", Range(0,1)) = 0
		_Cutoff ("Alpha Cutoff", Range(0,1)) = 0.5
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" }
		HLSLINCLUDE
		#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
		TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
		float4 _TintColor, _ColorBB; half _Glossiness, _Metallic, _Cutoff;
		ENDHLSL
		Pass
		{
			Name "UniversalGBuffer"
			Tags { "LightMode"="UniversalGBuffer" }
			ZWrite On Cull Back
			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex BTVertex
			#pragma fragment fragGBuffer
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
			#pragma multi_compile_fragment _ _RENDER_PASS_ENABLED
			#pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
			#include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutputFormat.hlsl"
			#pragma multi_compile_instancing
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
			#pragma multi_compile_fragment _ _SHADOWS_SOFT
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			GBufferFragOutput fragGBuffer(BTVaryings input)
			{
				SurfaceData s = (SurfaceData)0;
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				s.albedo = tex.rgb * _TintColor.rgb; s.alpha = tex.a * _TintColor.a;
				s.metallic = _Metallic; s.smoothness = _Glossiness; s.occlusion = 1;
				s.normalTS = half3(0,0,1); s.emission = _ColorBB.rgb;
				BTAlphaClip(s.alpha, _Cutoff);
				return BTGBufferFragment(input, s, input.normalWS);
			}
			ENDHLSL
		}
		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			ZWrite On Cull Back
			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex BTVertex
			#pragma fragment fragForward
			#pragma multi_compile_instancing
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
			#pragma multi_compile_fragment _ _SHADOWS_SOFT
			#pragma multi_compile_fog
			half4 fragForward(BTVaryings input) : SV_Target
			{
				SurfaceData s = (SurfaceData)0;
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				s.albedo = tex.rgb * _TintColor.rgb; s.alpha = tex.a * _TintColor.a;
				s.metallic = _Metallic; s.smoothness = _Glossiness; s.occlusion = 1;
				s.normalTS = half3(0,0,1); s.emission = _ColorBB.rgb;
				BTAlphaClip(s.alpha, _Cutoff);
				return BTForwardFragment(input, s, input.normalWS);
			}
			ENDHLSL
		}
		Pass
		{
			Name "ShadowCaster"
			Tags { "LightMode"="ShadowCaster" }
			ZWrite On ColorMask 0 Cull Back
			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex vertShadow
			#pragma fragment fragShadow
			#pragma multi_compile_instancing
			float4 vertShadow(BTAttributes input) : SV_POSITION
			{
				float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
				float3 normalWS = TransformObjectToWorldNormal(input.normalOS);
				float4 cs = TransformWorldToHClip(ApplyShadowBias(positionWS, normalWS, GetMainLight().direction));
				#if UNITY_REVERSED_Z
				cs.z = min(cs.z, UNITY_NEAR_CLIP_VALUE);
				#else
				cs.z = max(cs.z, UNITY_NEAR_CLIP_VALUE);
				#endif
				return cs;
			}
			half4 fragShadow() : SV_Target { return 0; }
			ENDHLSL
		}
		Pass
		{
			Name "DepthOnly"
			Tags { "LightMode"="DepthOnly" }
			ZWrite On ColorMask 0 Cull Back
			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex BTDepthVertex
			#pragma fragment fragDepth
			#pragma multi_compile_instancing
			half4 fragDepth() : SV_Target { return 0; }
			ENDHLSL
		}
		Pass
		{
			Name "DepthNormals"
			Tags { "LightMode"="DepthNormals" }
			ZWrite On Cull Back
			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex BTVertex
			#pragma fragment fragNormals
			#pragma multi_compile_instancing
			half4 fragNormals(BTVaryings input) : SV_Target { return half4(normalize(input.normalWS), 0); }
			ENDHLSL
		}
	}
}
