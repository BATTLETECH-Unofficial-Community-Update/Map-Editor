Shader "Terrain/BT-Terrain-FarPass"
{
	Properties
	{
		[HideInInspector] _Control ("Control (RGBA)", 2D) = "red" {}
		[HideInInspector] _ControlA ("Control A(RGBA)", 2D) = "red" {}
		[HideInInspector] _ControlB ("Control B(RGBA)", 2D) = "red" {}
		[HideInInspector] _HSV ("HSV", 2D) = "gray" {}
		[HideInInspector] _GlobalColor ("Global Color", 2D) = "white" {}
		[HideInInspector] _AlbedoArray ("Albedo Array", 2DArray) = "white" {}
		[HideInInspector] _NormalArray ("Normal Array", 2DArray) = "white" {}
		[HideInInspector] _HeightArray ("Normal Array", 2DArray) = "white" {}
		[HideInInspector] _HeightRange0 ("Height Range", Vector) = (0,0,0,0)
		[HideInInspector] _HeightRange1 ("Height Range", Vector) = (0,0,0,0)
		_TilingFactor ("Tiling Factor", Float) = 16
		_MainTex ("Main Tex", 2D) = "white" {}
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" }
		LOD 300
		HLSLINCLUDE
		#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpTerrain.hlsl"
		ENDHLSL

		Pass
		{
			Name "UniversalGBuffer"
			Tags { "LightMode"="UniversalGBuffer" }
			ZWrite On ZTest LEqual Cull Back
			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment fragGBuffer
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
			#pragma multi_compile_fragment _ _RENDER_PASS_ENABLED
			#pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
			#include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutputFormat.hlsl"
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
			#pragma multi_compile_fragment _ _SHADOWS_SOFT
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile _ _DBUFFER
			BTTerrainVaryings vert(BTTerrainAttributes input) { return BTTerrainVertex(input, false); }
			GBufferFragOutput fragGBuffer(BTTerrainVaryings input)
			{
				SurfaceData s; half3 n; BTTerrainSurface(input, s, n);
				return BTTerrainGBuffer(input, s, n);
			}
			ENDHLSL
		}

		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			ZWrite On ZTest LEqual Cull Back
			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment fragForward
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
			#pragma multi_compile_fragment _ _SHADOWS_SOFT
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_fog
			#pragma multi_compile _ _DBUFFER
			BTTerrainVaryings vert(BTTerrainAttributes input) { return BTTerrainVertex(input, false); }
			half4 fragForward(BTTerrainVaryings input) : SV_Target
			{
				SurfaceData s; half3 n; BTTerrainSurface(input, s, n);
				return BTTerrainForward(input, s, n);
			}
			ENDHLSL
		}

		Pass
		{
			Name "ShadowCaster"
			Tags { "LightMode"="ShadowCaster" }
			ZWrite On ZTest LEqual ColorMask 0 Cull Back
			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex vertShadow
			#pragma fragment fragShadow
			#pragma multi_compile_instancing
			#pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW
			float3 _LightPosition;
			BTTerrainVaryings vertShadow(BTTerrainAttributes input)
			{
				BTTerrainVaryings o = BTTerrainVertex(input, false);
				float3 lightDir = _MainLightPosition.xyz;
				#if defined(_CASTING_PUNCTUAL_LIGHT_SHADOW)
				lightDir = normalize(_LightPosition.xyz - o.positionWS);
				#endif
				o.positionCS = TransformWorldToHClip(ApplyShadowBias(o.positionWS, o.normalWS, lightDir));
				#if UNITY_REVERSED_Z
				o.positionCS.z = min(o.positionCS.z, UNITY_NEAR_CLIP_VALUE);
				#else
				o.positionCS.z = max(o.positionCS.z, UNITY_NEAR_CLIP_VALUE);
				#endif
				return o;
			}
			half4 fragShadow(BTTerrainVaryings input) : SV_Target { return 0; }
			ENDHLSL
		}

		Pass
		{
			Name "DepthOnly"
			Tags { "LightMode"="DepthOnly" }
			ZWrite On ColorMask 0 Cull Back
			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex vertDepth
			#pragma fragment fragDepth
			#pragma multi_compile_instancing
			BTTerrainVaryings vertDepth(BTTerrainAttributes input) { return BTTerrainVertex(input, false); }
			half4 fragDepth(BTTerrainVaryings input) : SV_Target { return 0; }
			ENDHLSL
		}

		Pass
		{
			Name "DepthNormals"
			Tags { "LightMode"="DepthNormals" }
			ZWrite On Cull Back
			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex vertNormals
			#pragma fragment fragNormals
			#pragma multi_compile_instancing
			BTTerrainVaryings vertNormals(BTTerrainAttributes input) { return BTTerrainVertex(input, false); }
			half4 fragNormals(BTTerrainVaryings input) : SV_Target { return half4(normalize(input.normalWS), 0); }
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
			MetaVaryings vertMeta(BTTerrainAttributes input)
			{
				MetaVaryings o;
				o.positionCS = UnityMetaVertexPosition(TransformObjectToWorld(input.positionOS.xyz), float2(0,0), float2(0,0), unity_LightmapST);
				o.uv = BTTerrainHeightUV(TransformObjectToWorld(input.positionOS.xyz));
				return o;
			}
			half4 fragMeta(MetaVaryings input) : SV_Target
			{
				half4 w0 = SAMPLE_TEXTURE2D(_ControlA, sampler_ControlA, input.uv);
				half4 w1 = SAMPLE_TEXTURE2D(_ControlB, sampler_ControlB, input.uv);
				half3 albedo = w0.x * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv, 0).rgb
					+ w0.y * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv, 1).rgb
					+ w0.z * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv, 2).rgb
					+ w0.w * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv, 3).rgb
					+ w1.x * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv, 4).rgb
					+ w1.y * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv, 5).rgb
					+ w1.z * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv, 6).rgb
					+ w1.w * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv, 7).rgb;
				UnityMetaInput meta; meta.Albedo = albedo; meta.Emission = 0;
				return UnityMetaFragment(meta);
			}
			ENDHLSL
		}
	}
}
