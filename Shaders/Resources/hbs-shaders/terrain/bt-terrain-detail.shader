Shader "Hidden/TerrainEngine/Details/Vertexlit"
{
	Properties
	{
		_Color ("Color", Color) = (1,1,1,1)
		_MainTex ("Texture", 2D) = "white" {}
		_Glossiness ("Smoothness", Range(0,1)) = 0.5
		[Gamma] _Metallic ("Metallic", Range(0,1)) = 0
		_MetallicGlossMap ("Metallic", 2D) = "white" {}
		_BumpScale ("Scale", Float) = 1
		_BumpMap ("Normal Map", 2D) = "bump" {}
		[MaterialToggle(_PLACED)] _PlacedObject ("PlacedObject", Float) = 0
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" }
		HLSLINCLUDE
		#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
		TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
		TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
		TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap);
		TEXTURE2D(_BT_TerrainRadiance); SAMPLER(sampler_BT_TerrainRadiance);
		float4 _Color; half _Glossiness, _Metallic, _BumpScale; float _BT_DetailDistance;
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
			#pragma multi_compile_fragment _ _RENDER_PASS_ENABLED
			#pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutputFormat.hlsl"
			#pragma multi_compile_instancing
			#pragma multi_compile _ _PLACED _DETAIL_BIOME
			GBufferFragOutput fragGBuffer(BTVaryings input)
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s = (SurfaceData)0;
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				s.albedo = tex.rgb * _Color.rgb;
				s.alpha = tex.a * _Color.a;
				s.metallic = _Metallic;
				s.smoothness = _Glossiness;
				s.occlusion = 1;
				s.normalTS = UnpackNormalScale(SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, input.uv0), _BumpScale);
				#if defined(_PLACED)
				half4 mg = SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, input.uv0);
				s.metallic *= mg.r; s.smoothness *= mg.a;
				#endif
				half3 n = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				float2 radUV = (input.positionWS.xz + 1024.0) / 2048.0;
				s.emission = SAMPLE_TEXTURE2D(_BT_TerrainRadiance, sampler_BT_TerrainRadiance, radUV).rgb * 0.02;
				return BTGBufferFragment(input, s, n);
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
			#pragma fragment frag
			#pragma multi_compile_instancing
			#pragma multi_compile _ _PLACED _DETAIL_BIOME
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
			#pragma multi_compile_fragment _ _SHADOWS_SOFT
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_fog
			half4 frag(BTVaryings input) : SV_Target
			{
				SurfaceData s = (SurfaceData)0;
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				s.albedo = tex.rgb * _Color.rgb;
				s.alpha = tex.a * _Color.a;
				s.metallic = _Metallic;
				s.smoothness = _Glossiness;
				s.occlusion = 1;
				s.normalTS = UnpackNormalScale(SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, input.uv0), _BumpScale);
				#if defined(_PLACED)
				half4 mg = SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, input.uv0);
				s.metallic *= mg.r; s.smoothness *= mg.a;
				#endif
				half3 n = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				float2 radUV = (input.positionWS.xz + 1024.0) / 2048.0;
				s.emission = SAMPLE_TEXTURE2D(_BT_TerrainRadiance, sampler_BT_TerrainRadiance, radUV).rgb * 0.02;
				return BTForwardFragment(input, s, n);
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
		Pass
		{
			Name "Meta"
			Tags { "LightMode"="Meta" }
			Cull Off
			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex vertMeta
			#pragma fragment fragMeta
			#pragma multi_compile_instancing
			struct MetaVaryings { float4 positionCS : SV_POSITION; float2 uv : TEXCOORD0; };
			MetaVaryings vertMeta(BTAttributes input)
			{
				MetaVaryings o;
				o.positionCS = BTMetaVertex(input);
				o.uv = input.uv0;
				return o;
			}
			half4 fragMeta(MetaVaryings input) : SV_Target
			{
				UnityMetaInput meta;
				meta.Albedo = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv).rgb * _Color.rgb;
				meta.Emission = 0;
				return UnityMetaFragment(meta);
			}
			ENDHLSL
		}
	}
}
