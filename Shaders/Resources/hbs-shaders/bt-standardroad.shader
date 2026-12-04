Shader "BattleTech Road"
{
	Properties
	{
		_Color ("Color", Color) = (1,1,1,1)
		_MainTex ("Albedo", 2D) = "white" {}
		_Cutoff ("Alpha Cutoff", Range(0,1)) = 0.5
		_Glossiness ("Smoothness", Range(0,1)) = 0.5
		[Gamma] _Metallic ("Metallic", Range(0,1)) = 0
		_MetallicGlossMap ("Metallic", 2D) = "white" {}
		_Gradient ("Gradient", 2D) = "white" {}
		_BumpScale ("Scale", Float) = 1
		_BumpMap ("Normal Map", 2D) = "bump" {}
		_Parallax ("Height Scale", Range(0.005,0.08)) = 0.02
		_ParallaxMap ("Height Map", 2D) = "black" {}
		_OcclusionStrength ("Strength", Range(0,1)) = 1
		_OcclusionMap ("Occlusion", 2D) = "white" {}
		_EmissionColor ("Color", Color) = (0,0,0,1)
		_EmissionMap ("Emission", 2D) = "white" {}
		_DetailMask ("Detail Mask", 2D) = "white" {}
		_DetailAlbedoMap ("Detail Albedo x2", 2D) = "grey" {}
		_DetailNormalMapScale ("Scale", Float) = 1
		_DetailNormalMap ("Normal Map", 2D) = "bump" {}
		_BlendMainTex ("Blend Albedo", 2D) = "white" {}
		_BlendMetallicGlossMap ("Blend Metallic", 2D) = "bump" {}
		_BlendNormalMap ("Blend Normal Map", 2D) = "bump" {}
		_BlendOcclusionMap ("Blend Occlusion", 2D) = "white" {}
		[MaterialToggle(_VERTEX_BLEND)] _UseBlend ("__blend", Float) = 0
		[Enum(UV0,0,UV1,1)] _UVSec ("UV Set for secondary textures", Float) = 0
		[Enum(UV0,0,UV1,1)] _UVSecMask ("UV Set for detail mask texture", Float) = 0
		[HideInInspector] _Mode ("__mode", Float) = 0
		[HideInInspector] _SrcBlend ("__src", Float) = 1
		[HideInInspector] _DstBlend ("__dst", Float) = 0
		[HideInInspector] _ZWrite ("__zw", Float) = 1
		[MaterialToggle(_OVERLAY_DOWNMOSS)] _Downmoss ("___moss", Float) = 0
		[MaterialToggle(_OVERLAY_UPMOSS)] _Upmoss ("___moss", Float) = 0
		_MatID ("Material Type", Float) = 1
		_PaintScheme ("Paint Scheme", 2D) = "black" {}
		_PaintColor1 ("Color 1", Color) = (1,1,1,1)
		_PaintColor2 ("Color 2", Color) = (1,1,1,1)
		_PaintColor3 ("Color 3", Color) = (1,1,1,1)
		_PaintSmoothness1 ("P1S", Range(0,1)) = 0.5
		_PaintSmoothness2 ("P2S", Range(0,1)) = 0.5
		_PaintSmoothness3 ("P3S", Range(0,1)) = 0.5
		_PaintMetal1 ("P1M", Range(0,1)) = 0
		_PaintMetal2 ("P2M", Range(0,1)) = 0
		_PaintMetal3 ("P3M", Range(0,1)) = 0
		_PaintWear ("Paint Wear", Range(0,1)) = 0.5
		[HideInInspector] _SelectedID ("selected", Float) = 1
		[HideInInspector] _SelectedIntensity ("highlight intensity", Float) = 0
		[HideInInspector] _StippleAlpha ("Stipple Alpha", Float) = 1
		[MaterialToggle(_RUBBLE)] _Rubble ("___rubble", Float) = 0
		[MaterialToggle(_BLINKING)] _Blinking ("___blinking", Float) = 0
		[MaterialToggle(_TERRAIN_BLEND)] _TerrainBlend ("_____", Float) = 0
		_BlinkingProps ("BlinkingProperties", Vector) = (0,0,0,0)
		_BlinkingTex ("Blinking Texture", 2D) = "black" {}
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
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile _ _VERTEX_BLEND
			#pragma multi_compile _ _STIPPLE_FADE
			#pragma multi_compile _ _NORMALMAP
			#pragma multi_compile _ _METALLICGLOSSMAP
			#pragma multi_compile _ _EMISSION
			// u7-drefl-combat-2: retail's combat G3 carries no occlusion factor here (bt-standardroad ps_0bb682e8: o3 = _BT_TerrainRadiance decode; g3occ.tsv).
			#define BT_RETAIL_G3_NO_OCCLUSION
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap); float4 _BumpMap_ST;
			TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
			TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
			TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);
			TEXTURE2D(_PaintScheme); SAMPLER(sampler_PaintScheme);
			TEXTURE2D(_BlendMainTex); SAMPLER(sampler_BlendMainTex);
			TEXTURE2D(_BlendNormalMap); SAMPLER(sampler_BlendNormalMap);
			float4 _Color;
			float4 _EmissionColor;
			float4 _PaintColor1, _PaintColor2, _PaintColor3;
			half _Cutoff, _Glossiness, _Metallic, _BumpScale, _OcclusionStrength;
			half _PaintSmoothness1, _PaintSmoothness2, _PaintSmoothness3;
			half _PaintMetal1, _PaintMetal2, _PaintMetal3, _PaintWear, _UseBlend, _StippleAlpha;

			void SampleSurface(BTVaryings i, out SurfaceData s)
			{
				s = (SurfaceData)0;
				half2 uv = TRANSFORM_TEX(i.uv0, _MainTex);
				half2 uvB = TRANSFORM_TEX(i.uv0, _BumpMap);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
				half3 albedo = tex.rgb * _Color.rgb;
				half alpha = tex.a * _Color.a;
				half smoothness = _Glossiness;
				half metallic = _Metallic;
				half occlusion = 1.0;
				half3 normalTS = half3(0, 0, 1);
				#if defined(_METALLICGLOSSMAP)
				half4 mg = SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, uv);
				metallic = mg.r;
				smoothness = mg.a;
				#endif
				occlusion = lerp(1.0, SAMPLE_TEXTURE2D(_OcclusionMap, sampler_OcclusionMap, uv).g, _OcclusionStrength);

				#if defined(_VERTEX_BLEND)
				half blendMask = saturate(i.color.a) * saturate(_UseBlend);
				half4 blendTex = SAMPLE_TEXTURE2D(_BlendMainTex, sampler_BlendMainTex, uv);
				albedo = lerp(albedo, blendTex.rgb * _Color.rgb, blendMask);
				#endif

				half4 ps = SAMPLE_TEXTURE2D(_PaintScheme, sampler_PaintScheme, uv);
				half paintMask = saturate(ps.r + ps.g + ps.b);
				half3 paint = _PaintColor1.rgb * ps.r + _PaintColor2.rgb * ps.g + _PaintColor3.rgb * ps.b;
				paint = lerp(paint, _PaintColor1.rgb, saturate(1.0 - paintMask));
				albedo = lerp(albedo, albedo * paint * 2.0, paintMask * (1.0 - _PaintWear));
				half paintSmooth = ps.r * _PaintSmoothness1 + ps.g * _PaintSmoothness2 + ps.b * _PaintSmoothness3;
				half paintMetal = ps.r * _PaintMetal1 + ps.g * _PaintMetal2 + ps.b * _PaintMetal3;
				smoothness = lerp(smoothness, paintSmooth, paintMask);
				metallic = lerp(metallic, paintMetal, paintMask);

				#if defined(_NORMALMAP)
				half4 n = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uvB);
				normalTS = BTUnpackNormal(n, _BumpScale);
				#if defined(_VERTEX_BLEND)
				half4 nb = SAMPLE_TEXTURE2D(_BlendNormalMap, sampler_BlendNormalMap, uvB);
				normalTS = normalize(lerp(normalTS, BTUnpackNormal(nb, _BumpScale), blendMask));
				#endif
				#endif

				#if defined(_STIPPLE_FADE)
				float noise = frac(52.9829189 * frac(dot(i.positionCS.xy, float2(0.06711056, 0.00583715))));
				clip(_StippleAlpha - noise);
				#endif
				BTAlphaClip(alpha, _Cutoff);

				s.albedo = albedo;
				s.alpha = alpha;
				s.metallic = metallic;
				s.smoothness = smoothness;
				s.occlusion = occlusion;
				s.normalTS = normalTS;
				#if defined(_EMISSION)
				s.emission = SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, uv).rgb * _EmissionColor.rgb;
				#endif
			}

			GBufferFragOutput fragGBuffer(BTVaryings input)
			{
				UNITY_SETUP_INSTANCE_ID(input);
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
			#pragma multi_compile_fragment _ _SCREEN_SPACE_OCCLUSION
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_instancing
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile _ _VERTEX_BLEND
			#pragma multi_compile _ _STIPPLE_FADE
			#pragma multi_compile _ _NORMALMAP
			#pragma multi_compile _ _METALLICGLOSSMAP
			#pragma multi_compile _ _EMISSION
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap); float4 _BumpMap_ST;
			TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
			TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
			TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);
			TEXTURE2D(_PaintScheme); SAMPLER(sampler_PaintScheme);
			TEXTURE2D(_BlendMainTex); SAMPLER(sampler_BlendMainTex);
			TEXTURE2D(_BlendNormalMap); SAMPLER(sampler_BlendNormalMap);
			float4 _Color;
			float4 _EmissionColor;
			float4 _PaintColor1, _PaintColor2, _PaintColor3;
			half _Cutoff, _Glossiness, _Metallic, _BumpScale, _OcclusionStrength;
			half _PaintSmoothness1, _PaintSmoothness2, _PaintSmoothness3;
			half _PaintMetal1, _PaintMetal2, _PaintMetal3, _PaintWear, _UseBlend, _StippleAlpha;

			void SampleSurface(BTVaryings i, out SurfaceData s)
			{
				s = (SurfaceData)0;
				half2 uv = TRANSFORM_TEX(i.uv0, _MainTex);
				half2 uvB = TRANSFORM_TEX(i.uv0, _BumpMap);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
				half3 albedo = tex.rgb * _Color.rgb;
				half alpha = tex.a * _Color.a;
				half smoothness = _Glossiness;
				half metallic = _Metallic;
				half occlusion = 1.0;
				half3 normalTS = half3(0, 0, 1);
				#if defined(_METALLICGLOSSMAP)
				half4 mg = SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, uv);
				metallic = mg.r;
				smoothness = mg.a;
				#endif
				occlusion = lerp(1.0, SAMPLE_TEXTURE2D(_OcclusionMap, sampler_OcclusionMap, uv).g, _OcclusionStrength);

				#if defined(_VERTEX_BLEND)
				half blendMask = saturate(i.color.a) * saturate(_UseBlend);
				half4 blendTex = SAMPLE_TEXTURE2D(_BlendMainTex, sampler_BlendMainTex, uv);
				albedo = lerp(albedo, blendTex.rgb * _Color.rgb, blendMask);
				#endif

				half4 ps = SAMPLE_TEXTURE2D(_PaintScheme, sampler_PaintScheme, uv);
				half paintMask = saturate(ps.r + ps.g + ps.b);
				half3 paint = _PaintColor1.rgb * ps.r + _PaintColor2.rgb * ps.g + _PaintColor3.rgb * ps.b;
				paint = lerp(paint, _PaintColor1.rgb, saturate(1.0 - paintMask));
				albedo = lerp(albedo, albedo * paint * 2.0, paintMask * (1.0 - _PaintWear));
				half paintSmooth = ps.r * _PaintSmoothness1 + ps.g * _PaintSmoothness2 + ps.b * _PaintSmoothness3;
				half paintMetal = ps.r * _PaintMetal1 + ps.g * _PaintMetal2 + ps.b * _PaintMetal3;
				smoothness = lerp(smoothness, paintSmooth, paintMask);
				metallic = lerp(metallic, paintMetal, paintMask);

				#if defined(_NORMALMAP)
				half4 n = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uvB);
				normalTS = BTUnpackNormal(n, _BumpScale);
				#if defined(_VERTEX_BLEND)
				half4 nb = SAMPLE_TEXTURE2D(_BlendNormalMap, sampler_BlendNormalMap, uvB);
				normalTS = normalize(lerp(normalTS, BTUnpackNormal(nb, _BumpScale), blendMask));
				#endif
				#endif

				#if defined(_STIPPLE_FADE)
				float noise = frac(52.9829189 * frac(dot(i.positionCS.xy, float2(0.06711056, 0.00583715))));
				clip(_StippleAlpha - noise);
				#endif
				BTAlphaClip(alpha, _Cutoff);

				s.albedo = albedo;
				s.alpha = alpha;
				s.metallic = metallic;
				s.smoothness = smoothness;
				s.occlusion = occlusion;
				s.normalTS = normalTS;
				#if defined(_EMISSION)
				s.emission = SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, uv).rgb * _EmissionColor.rgb;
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
			#pragma multi_compile _ _ALPHATEST_ON
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			float4 _Color;
			half _Cutoff;

			struct ShadowVaryings { float4 positionCS : SV_POSITION; float2 uv : TEXCOORD0; };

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
			#pragma multi_compile _ _ALPHATEST_ON
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			float4 _Color;
			half _Cutoff;
			half4 fragDepth(BTVaryings input) : SV_Target
			{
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
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile _ _NORMALMAP
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap); float4 _BumpMap_ST;
			float4 _Color;
			half _Cutoff, _BumpScale;
			half4 fragNormals(BTVaryings input) : SV_Target
			{
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				BTAlphaClip(tex.a * _Color.a, _Cutoff);
				half3 n = normalize(input.normalWS);
				#if defined(_NORMALMAP)
				half4 nm = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, TRANSFORM_TEX(input.uv0, _BumpMap));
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
