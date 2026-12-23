Shader "Urban/Urban Prop"
{
	Properties
	{
		_Color ("Color", Color) = (1,1,1,1)
		_ColorTint ("Color Overlay", Color) = (1,1,1,1)
		_MainTex ("Texture", 2D) = "white" {}
		_Cutoff ("Alpha Cutoff", Range(0,1)) = 0.5
		_Glossiness ("Smoothness", Range(0,1)) = 0.5
		[Gamma] _Metallic ("Metallic", Range(0,1)) = 0
		_MetallicGlossMap ("Metallic", 2D) = "black" {}
		_BumpScale ("Scale", Float) = 1
		_BumpMap ("Normal Map", 2D) = "bump" {}
		_EmissionColor ("Color", Color) = (0,0,0,1)
		_EmissionMap ("Emission", 2D) = "white" {}
		_OcclusionStrength ("Strength", Range(0,1)) = 1
		_OcclusionMap ("Occlusion", 2D) = "white" {}
		_Parallax ("Height Scale", Range(0.001,0.1)) = 0.2
		_ParallaxMap ("Height Map", 2D) = "black" {}
		[HideInInspector] _Mode ("__mode", Float) = 0
		[HideInInspector] _SrcBlend ("__src", Float) = 1
		[HideInInspector] _DstBlend ("__dst", Float) = 0
		[HideInInspector] _ZWrite ("__zw", Float) = 1
		[HideInInspector] _StippleAlpha ("Stipple Alpha", Float) = 1
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" }
		LOD 300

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
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_fragment _ _RENDER_PASS_ENABLED
			#pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
			#include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutputFormat.hlsl"
			#pragma multi_compile_instancing
			#pragma multi_compile _ LOD_FADE_CROSSFADE
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile _ _NORMALMAP
			#pragma multi_compile _ _METALLICGLOSSMAP
			#pragma multi_compile _ _EMISSION
			// u7-irradiance-1: a receiver of retail's irradiance volume. Retail's 262 DEFERRED programs under _BT_IRRADIANCE write no ambient (o3.rgb =
			// emission or 0) and mark the lighting alpha 3 (U6 bt-urbanprop.shader ps_f0a1a7b0cb2b7a2f :74901); BTUrpCommon.hlsl
			// BT_RETAIL_IRRADIANCE_WRITER does the same at flag 2 (G3 = emission, class 0xC0) and BTIrradianceVolumePass adds the volume.
			#pragma multi_compile_fragment _ _BT_IRRADIANCE
			#define BT_RETAIL_IRRADIANCE_WRITER
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/LODCrossFade.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap);
			TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
			TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
			TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);
			float4 _Color;
			// Retail declares _ColorTint in an instancing buffer (UnityInstancing_MyProperties, the recovered DXBC cbuffer in the U6 shader),
			// so each instanced car/prop keeps its own MaterialPropertyBlock tint (ColorTint.cs); a plain uniform would give one batch one tint.
			UNITY_INSTANCING_BUFFER_START(MyProperties)
				UNITY_DEFINE_INSTANCED_PROP(float4, _ColorTint)
			UNITY_INSTANCING_BUFFER_END(MyProperties)
			float4 _EmissionColor;
			half _Cutoff, _Glossiness, _Metallic, _BumpScale, _OcclusionStrength;
			half _LightingIntensity, _ScreenIntensity, _LEDIntensity;

			void SampleSurface(BTVaryings i, out SurfaceData s)
			{
				s = (SurfaceData)0;
				half2 uv = TRANSFORM_TEX(i.uv0, _MainTex);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
				// Retail ps (U6 bt-urbanprop.shader, ps_cad2168252882fbe): albedo = _Color * tex * (1 + tex.a * (_ColorTint - 1)); tex.a is the tint mask.
				half3 albedo = tex.rgb * _Color.rgb * (1.0 + tex.a * (UNITY_ACCESS_INSTANCED_PROP(MyProperties, _ColorTint).rgb - 1.0));
				half alpha = tex.a * _Color.a;
				half smoothness = _Glossiness;
				half metallic = _Metallic;
				half3 normalTS = half3(0, 0, 1);
				#if defined(_METALLICGLOSSMAP)
				half4 mg = SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, uv);
				metallic = mg.r;
				smoothness = mg.a;
				#endif
				half occlusion = lerp(1.0, SAMPLE_TEXTURE2D(_OcclusionMap, sampler_OcclusionMap, uv).g, _OcclusionStrength);
				#if defined(_NORMALMAP)
				half4 n = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uv);
				normalTS = BTUnpackNormal(n, _BumpScale);
				#endif
				BTAlphaClip(alpha, _Cutoff);
				s.albedo = albedo;
				s.alpha = alpha;
				s.metallic = metallic;
				s.smoothness = smoothness;
				s.occlusion = occlusion;
				s.normalTS = normalTS;
				#if defined(_EMISSION)
				s.emission = SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, uv).rgb * _EmissionColor.rgb
					* max(_LightingIntensity, max(_ScreenIntensity, _LEDIntensity));
				#endif
			}

			GBufferFragOutput fragGBuffer(BTVaryings input)
			{
				UNITY_SETUP_INSTANCE_ID(input);
				LODFadeCrossFade(input.positionCS);
				SurfaceData s;
				SampleSurface(input, s);
				half3 normalWS = input.normalWS;
				#if defined(_NORMALMAP)
				normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				#endif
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
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
			#pragma multi_compile_fragment _ _SHADOWS_SOFT
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_instancing
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile _ _NORMALMAP
			#pragma multi_compile _ _METALLICGLOSSMAP
			#pragma multi_compile _ _EMISSION
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap);
			TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
			TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
			TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);
			float4 _Color;
			// Retail declares _ColorTint in an instancing buffer (UnityInstancing_MyProperties, the recovered DXBC cbuffer in the U6 shader),
			// so each instanced car/prop keeps its own MaterialPropertyBlock tint (ColorTint.cs); a plain uniform would give one batch one tint.
			UNITY_INSTANCING_BUFFER_START(MyProperties)
				UNITY_DEFINE_INSTANCED_PROP(float4, _ColorTint)
			UNITY_INSTANCING_BUFFER_END(MyProperties)
			float4 _EmissionColor;
			half _Cutoff, _Glossiness, _Metallic, _BumpScale, _OcclusionStrength;
			half _LightingIntensity, _ScreenIntensity, _LEDIntensity;

			void SampleSurface(BTVaryings i, out SurfaceData s)
			{
				s = (SurfaceData)0;
				half2 uv = TRANSFORM_TEX(i.uv0, _MainTex);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
				// Retail ps (U6 bt-urbanprop.shader, ps_cad2168252882fbe): albedo = _Color * tex * (1 + tex.a * (_ColorTint - 1)); tex.a is the tint mask.
				half3 albedo = tex.rgb * _Color.rgb * (1.0 + tex.a * (UNITY_ACCESS_INSTANCED_PROP(MyProperties, _ColorTint).rgb - 1.0));
				half alpha = tex.a * _Color.a;
				half smoothness = _Glossiness;
				half metallic = _Metallic;
				half3 normalTS = half3(0, 0, 1);
				#if defined(_METALLICGLOSSMAP)
				half4 mg = SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, uv);
				metallic = mg.r;
				smoothness = mg.a;
				#endif
				half occlusion = lerp(1.0, SAMPLE_TEXTURE2D(_OcclusionMap, sampler_OcclusionMap, uv).g, _OcclusionStrength);
				#if defined(_NORMALMAP)
				half4 n = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uv);
				normalTS = BTUnpackNormal(n, _BumpScale);
				#endif
				BTAlphaClip(alpha, _Cutoff);
				s.albedo = albedo;
				s.alpha = alpha;
				s.metallic = metallic;
				s.smoothness = smoothness;
				s.occlusion = occlusion;
				s.normalTS = normalTS;
				#if defined(_EMISSION)
				s.emission = SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, uv).rgb * _EmissionColor.rgb
					* max(_LightingIntensity, max(_ScreenIntensity, _LEDIntensity));
				#endif
			}

			half4 fragForward(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s;
				SampleSurface(input, s);
				half3 normalWS = input.normalWS;
				#if defined(_NORMALMAP)
				normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				#endif
				return BTForwardFragment(input, s, normalWS);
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
			#pragma multi_compile _ LOD_FADE_CROSSFADE
			#pragma multi_compile _ _ALPHATEST_ON
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/LODCrossFade.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			float4 _Color;
			half _Cutoff;
			struct ShadowVaryings { float4 positionCS : SV_POSITION; float2 uv : TEXCOORD0; UNITY_VERTEX_INPUT_INSTANCE_ID };
			ShadowVaryings vertShadow(BTAttributes input)
			{
				ShadowVaryings o;
				UNITY_SETUP_INSTANCE_ID(input);
				UNITY_TRANSFER_INSTANCE_ID(input, o);
				float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
				float3 normalWS = TransformObjectToWorldNormal(input.normalOS);
				o.positionCS = TransformWorldToHClip(ApplyShadowBias(positionWS, normalWS, GetMainLight().direction));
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
				UNITY_SETUP_INSTANCE_ID(input);
				LODFadeCrossFade(input.positionCS);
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
			#pragma multi_compile _ LOD_FADE_CROSSFADE
			#pragma multi_compile _ _ALPHATEST_ON
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/LODCrossFade.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			float4 _Color;
			half _Cutoff;
			half4 fragDepth(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				LODFadeCrossFade(input.positionCS);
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
			#pragma multi_compile _ LOD_FADE_CROSSFADE
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile _ _NORMALMAP
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/LODCrossFade.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap);
			float4 _Color;
			half _Cutoff, _BumpScale;
			half4 fragNormals(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				LODFadeCrossFade(input.positionCS);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				BTAlphaClip(tex.a * _Color.a, _Cutoff);
				half3 n = normalize(input.normalWS);
				#if defined(_NORMALMAP)
				half4 nm = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, TRANSFORM_TEX(input.uv0, _MainTex));
				n = BTTransformNormal(BTUnpackNormal(nm, _BumpScale), input.normalWS, input.tangentWS);
				#endif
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
			#pragma multi_compile _ _ALPHATEST_ON
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);
			float4 _Color, _EmissionColor;
			half _Cutoff;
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
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv);
				BTAlphaClip(tex.a * _Color.a, _Cutoff);
				UnityMetaInput meta;
				meta.Albedo = tex.rgb * _Color.rgb;
				meta.Emission = SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, input.uv).rgb * _EmissionColor.rgb;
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
