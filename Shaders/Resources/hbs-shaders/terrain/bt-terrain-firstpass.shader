Shader "Terrain/BT-Terrain"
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
		_WindColor ("Wind Color", Color) = (0,0,0,0)
		_WindTexture ("Wind Texture", 2D) = "black" {}
		_EmissiveTex ("Emissive Texture", 2D) = "black" {}
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" }
		LOD 300

		HLSLINCLUDE
		// Retail triplanar UVs, 2-slice height array, 4-slice normal array and sequential
		// height blend live in the shared URP include so the legacy, high/medium/low terrain
		// paths cannot drift apart again.
		#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpTerrainLegacy.hlsl"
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
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_fragment _ _RENDER_PASS_ENABLED
			#pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
			#include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutputFormat.hlsl"
			#pragma multi_compile_instancing
			#pragma multi_compile _ _OVERLAY_MOSS _OVERLAY_SAND
			#pragma multi_compile _ _DETAIL_BIOME
			GBufferFragOutput fragGBuffer(BTVaryings input)
			{
				SurfaceData s;
				half3 n;
				BTSurface(input, s, n);
				return BTGBufferFragment(input, s, n);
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
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
			#pragma multi_compile_fragment _ _SHADOWS_SOFT
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_instancing
			#pragma multi_compile _ _OVERLAY_MOSS _OVERLAY_SAND
			#pragma multi_compile _ _DETAIL_BIOME
			half4 fragForward(BTVaryings input) : SV_Target
			{
				SurfaceData s;
				half3 n;
				BTSurface(input, s, n);
				return BTForwardFragment(input, s, n);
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
			#pragma multi_compile _ _OVERLAY_MOSS _OVERLAY_SAND
			#pragma multi_compile _ _DETAIL_BIOME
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
			ZWrite On
			ColorMask 0
			Cull Back
			HLSLPROGRAM
			#pragma target 3.5
			#pragma vertex vertDepth
			#pragma fragment fragDepth
			float4 vertDepth(BTAttributes input) : SV_POSITION
			{
				return TransformObjectToHClip(input.positionOS.xyz);
			}
			half4 fragDepth() : SV_Target { return 0; }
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
			#pragma multi_compile _ _OVERLAY_MOSS _OVERLAY_SAND
			#pragma multi_compile _ _DETAIL_BIOME
			half4 fragNormals(BTVaryings input) : SV_Target
			{
				SurfaceData s;
				half3 n;
				BTSurface(input, s, n);
				return half4(n, 0);
			}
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
			#pragma multi_compile _ _OVERLAY_MOSS _OVERLAY_SAND
			#pragma multi_compile _ _DETAIL_BIOME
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
				half4 w0, w1;
				BTControlWeights(input.uv, w0, w1);
				half3 albedo = w0.r * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv * 4, 0).rgb
					+ w0.g * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv * 4, 1).rgb
					+ w0.b * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv * 4, 2).rgb
					+ w0.a * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv * 4, 3).rgb
					+ w1.r * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv * 4, 4).rgb
					+ w1.g * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv * 4, 5).rgb
					+ w1.b * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv * 4, 6).rgb
					+ w1.a * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, input.uv * 4, 7).rgb;
				UnityMetaInput meta;
				meta.Albedo = albedo;
				meta.Emission = SAMPLE_TEXTURE2D(_EmissiveTex, sampler_EmissiveTex, input.uv).rgb;
			#ifdef EDITOR_VISUALIZATION
				meta.VizUV = 0;
				meta.LightCoord = 0;
			#endif
				return UnityMetaFragment(meta);
			}
			ENDHLSL
		}
	}
}
