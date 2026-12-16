Shader "Standard"
{
	Properties
	{
		_Color ("Color", Color) = (1,1,1,1)
		_MainTex ("Albedo", 2D) = "white" {}
		_Cutoff ("Alpha Cutoff", Range(0.0, 1.0)) = 0.5
		_Glossiness ("Smoothness", Range(0.0, 1.0)) = 0.5
		_GlossMapScale ("Smoothness Scale", Range(0.0, 1.0)) = 1.0
		[Enum(Metallic Alpha,0,Albedo Alpha,1)] _SmoothnessTextureChannel ("Smoothness texture channel", Float) = 0
		[Gamma] _Metallic ("Metallic", Range(0.0, 1.0)) = 0.0
		_MetallicGlossMap ("Metallic", 2D) = "white" {}
		_BumpScale ("Scale", Float) = 1.0
		_BumpMap ("Normal Map", 2D) = "bump" {}
		_Parallax ("Height Scale", Range(0.005, 0.08)) = 0.02
		_ParallaxMap ("Height Map", 2D) = "black" {}
		_OcclusionStrength ("Strength", Range(0.0, 1.0)) = 1.0
		_OcclusionMap ("Occlusion", 2D) = "white" {}
		[HDR] _EmissionColor ("Color", Color) = (0,0,0,1)
		_EmissionMap ("Emission", 2D) = "white" {}
		_DetailMask ("Detail Mask", 2D) = "white" {}
		_DetailAlbedoMap ("Detail Albedo x2", 2D) = "grey" {}
		_DetailNormalMapScale ("Scale", Float) = 1.0
		_DetailNormalMap ("Normal Map", 2D) = "bump" {}
		[Enum(UV0,0,UV1,1)] _UVSec ("UV Set for secondary textures", Float) = 0
		[HideInInspector] _Mode ("__mode", Float) = 0.0
		[HideInInspector] _SrcBlend ("__src", Float) = 1.0
		[HideInInspector] _DstBlend ("__dst", Float) = 0.0
		[HideInInspector] _ZWrite ("__zw", Float) = 1.0
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" }
		LOD 300

		HLSLINCLUDE
		// u7-drefl-combat-2: retail draws this material with Unity's built-in Standard, whose deferred G3 is diffColor x SH x occlusion +
		// emission (UnityStandardCore fragDeferred, reflection buffers on), so its combat G3 keeps that form (BTUrpCommon.hlsl contract).
		#define BT_RETAIL_G3_UNITY_STANDARD
		#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

		TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
		TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
		TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap); float4 _BumpMap_ST;
		TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
		TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);

		float4 _Color;
		float4 _EmissionColor;
		half _Cutoff, _Glossiness, _GlossMapScale, _SmoothnessTextureChannel;
		half _Metallic, _BumpScale, _OcclusionStrength, _UVSec;

		void SampleStandardSurface(BTVaryings i, out SurfaceData s)
		{
			s = (SurfaceData)0;
			float2 uv = TRANSFORM_TEX(i.uv0, _MainTex);
			float2 uvB = TRANSFORM_TEX(i.uv0, _BumpMap);

			half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
			half3 albedo = tex.rgb * _Color.rgb;
			half alpha = tex.a * _Color.a;
			half smoothness = _Glossiness;
			half metallic = _Metallic;

			#if defined(_METALLICGLOSSMAP)
			half4 mg = SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, uv);
			metallic = mg.r;
			smoothness = lerp(mg.a, tex.a, step(0.5, _SmoothnessTextureChannel)) * _GlossMapScale;
			#endif

			half occlusion = lerp(1.0, SAMPLE_TEXTURE2D(_OcclusionMap, sampler_OcclusionMap, uv).g, _OcclusionStrength);
			half3 normalTS = BTUnpackNormal(SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uvB), _BumpScale);

			BTAlphaClip(alpha, _Cutoff);

			half3 emission = half3(0, 0, 0);
			#if defined(_EMISSION)
			emission = SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, uv).rgb * _EmissionColor.rgb;
			#endif

			s.albedo = albedo;
			s.alpha = alpha;
			s.metallic = saturate(metallic);
			s.smoothness = saturate(smoothness);
			s.occlusion = occlusion;
			s.normalTS = normalTS;
			s.emission = emission;
		}
		ENDHLSL

		Pass
		{
			Name "UniversalGBuffer"
			Tags { "LightMode"="UniversalGBuffer" }
			ZWrite [_ZWrite]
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
			#pragma multi_compile_fragment _ _ALPHATEST_ON
			#pragma multi_compile_fragment _ _METALLICGLOSSMAP
			#pragma multi_compile_fragment _ _EMISSION

			GBufferFragOutput fragGBuffer(BTVaryings input)
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s;
				SampleStandardSurface(input, s);
				half3 normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				return BTGBufferFragment(input, s, normalWS);
			}
			ENDHLSL
		}

		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			Blend [_SrcBlend] [_DstBlend]
			ZWrite [_ZWrite]
			ZTest LEqual
			Cull Back

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex BTVertex
			#pragma fragment fragForward
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ALPHATEST_ON _ALPHABLEND_ON _ALPHAPREMULTIPLY_ON
			#pragma multi_compile_fragment _ _METALLICGLOSSMAP
			#pragma multi_compile_fragment _ _EMISSION

			half4 fragForward(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s;
				SampleStandardSurface(input, s);
				half3 normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				half4 col = BTForwardFragment(input, s, normalWS);
				#if defined(_ALPHAPREMULTIPLY_ON)
				col.rgb *= s.alpha;
				col.a = s.alpha;
				#elif defined(_ALPHABLEND_ON)
				col.a = s.alpha;
				#else
				col.a = 1.0;
				#endif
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
			#pragma vertex vertShadow
			#pragma fragment fragShadow
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ALPHATEST_ON

			struct ShadowVaryings
			{
				float4 positionCS : SV_POSITION;
				float2 uv : TEXCOORD0;
			};

			ShadowVaryings vertShadow(BTAttributes input)
			{
				ShadowVaryings o;
				UNITY_SETUP_INSTANCE_ID(input);
				float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
				float3 normalWS = TransformObjectToWorldNormal(input.normalOS);
				float3 lightDir = GetMainLight().direction;
				o.positionCS = TransformWorldToHClip(ApplyShadowBias(positionWS, normalWS, lightDir));
				#if UNITY_REVERSED_Z
				o.positionCS.z = min(o.positionCS.z, UNITY_NEAR_CLIP_VALUE);
				#else
				o.positionCS.z = max(o.positionCS.z, UNITY_NEAR_CLIP_VALUE);
				#endif
				o.uv = TRANSFORM_TEX(input.uv0, _MainTex);
				return o;
			}

			half4 fragShadow(ShadowVaryings input) : SV_Target
			{
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv);
				BTAlphaClip(tex.a * _Color.a, _Cutoff);
				return 0;
			}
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
			#pragma fragment fragDepth
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ALPHATEST_ON

			half4 fragDepth(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				BTAlphaClip(tex.a * _Color.a, _Cutoff);
				return 0;
			}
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
			#pragma fragment fragNormals
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _ALPHATEST_ON

			half4 fragNormals(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				BTAlphaClip(tex.a * _Color.a, _Cutoff);
				half4 nm = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, TRANSFORM_TEX(input.uv0, _BumpMap));
				half3 n = BTTransformNormal(BTUnpackNormal(nm, _BumpScale), input.normalWS, input.tangentWS);
				return half4(n, 0);
			}
			ENDHLSL
		}
	}
}
