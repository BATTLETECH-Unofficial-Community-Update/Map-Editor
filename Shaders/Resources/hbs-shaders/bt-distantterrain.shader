Shader "Hidden/BT-DistantTerrain"
{
	Properties
	{
		_MainTex ("Texture", 2D) = "white" {}
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" }
		LOD 200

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
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			GBufferFragOutput fragGBuffer(BTVaryings input)
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s = (SurfaceData)0;
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				s.albedo = tex.rgb;
				s.alpha = 1;
				s.metallic = 0;
				s.smoothness = 0.15;
				s.occlusion = 1;
				s.normalTS = half3(0, 0, 1);
				return BTGBufferFragment(input, s, input.normalWS);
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
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			half4 fragForward(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s = (SurfaceData)0;
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				s.albedo = tex.rgb;
				s.alpha = 1;
				s.metallic = 0;
				s.smoothness = 0.15;
				s.occlusion = 1;
				s.normalTS = half3(0, 0, 1);
				return BTForwardFragment(input, s, input.normalWS);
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
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex);
			half4 vertShadow(BTAttributes input) : SV_POSITION
			{
				UNITY_SETUP_INSTANCE_ID(input);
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
			#pragma multi_compile_instancing
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			float4 vertDepth(BTAttributes input) : SV_POSITION
			{
				UNITY_SETUP_INSTANCE_ID(input);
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
			#pragma multi_compile_instancing
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			half4 fragNormals(BTVaryings input) : SV_Target
			{
				return half4(normalize(input.normalWS), 0);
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
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			struct MetaVaryings { float4 positionCS : SV_POSITION; float2 uv : TEXCOORD0; };
			MetaVaryings vertMeta(BTAttributes input)
			{
				MetaVaryings o;
				o.positionCS = BTMetaVertex(input);
				o.uv = TRANSFORM_TEX(input.uv0, _MainTex);
				return o;
			}
			half4 fragMeta(MetaVaryings input) : SV_Target
			{
				UnityMetaInput meta;
				meta.Albedo = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv).rgb;
				meta.Emission = 0;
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
