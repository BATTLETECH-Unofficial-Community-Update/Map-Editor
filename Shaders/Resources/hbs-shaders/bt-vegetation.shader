Shader "BT_Vegetation"
{
	Properties
	{
		_Color ("Color", Color) = (1,1,1,1)
		_MainTex ("Albedo", 2D) = "white" {}
		_Cutoff ("Alpha Cutoff", Range(0,1)) = 0.5
		_Glossiness ("Smoothness", Range(0,1)) = 0.5
		[Gamma] _Metallic ("Metallic", Range(0,1)) = 0
		_MetallicGlossMap ("Metallic", 2D) = "white" {}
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
		_Transmission ("Transmission", 2D) = "black" {}
		[Enum(UV0,0,UV1,1)] _UVSec ("UV Set for secondary textures", Float) = 0
		[Enum(UV0,0,UV1,1)] _UVSecMask ("UV Set for detail mask texture", Float) = 0
		[HideInInspector] _Mode ("__mode", Float) = 0
		[HideInInspector] _SrcBlend ("__src", Float) = 1
		[HideInInspector] _DstBlend ("__dst", Float) = 0
		[HideInInspector] _ZWrite ("__zw", Float) = 1
		[MaterialToggle(_OVERLAY_DOWNMOSS)] _Downmoss ("___moss", Float) = 0
		[MaterialToggle(_OVERLAY_UPMOSS)] _Upmoss ("___moss", Float) = 0
		_MatID ("Material Type", Float) = 1
		_TrunkStiffness ("Trunk Stiffness", Range(0,1)) = 0.5
		_FrondStiffness ("Frond Stiffness", Range(0,1)) = 0
		windSpeed ("Wind Speed", Range(0,5)) = 1
		_pivot ("Pivot Offset", Vector) = (0,0,0,1)
		_mainBendFalloff ("Main Bending Falloff", Range(0,0.1)) = 0.1
		_mainBendSpeed ("Main Bending Speed", Range(0,10)) = 0.25
		_mainBendStrength ("Main Bending Strength", Range(0,1)) = 0.25
		_branchBendSpeed ("Branch Bending Speed", Range(0,10)) = 0.5
		_branchBendStrength ("Branch Bending Strength", Range(0,10)) = 0.2
		_branchBendSize ("Branch Bending Size", Range(0,100)) = 2.5
		_branchBendVariation ("Branch Bending Variation", Range(0,100)) = 0.5
		_edgeBendSpeed ("Edge Bending Speed", Range(0,5)) = 1.5
		_edgeBendStrength ("Edge Bending Strength", Range(0,5)) = 0.25
		_edgeBendSize ("Edge Bending Size", Range(0,10)) = 5
		[HideInInspector] _TreeInstanceColor ("TreeInstanceColor", Vector) = (1,1,1,1)
		[HideInInspector] _TreeInstanceScale ("TreeInstanceScale", Vector) = (1,1,1,1)
		[HideInInspector] _SquashAmount ("Squash", Float) = 1
		_Debug ("Debug?", Float) = 0
		_DebugMain ("Debug Main Bending?", Float) = 0
		_DebugBranch ("Debug Branch Bending?", Float) = 0
		_DebugEdge ("Debug Edge Bending?", Float) = 0
		_LOD ("LOD", Float) = -1
		_Size ("Size", Float) = 0
		[HideInInspector] _StippleAlpha ("Stipple Alpha", Float) = 1
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" "DisableBatching"="True" }
		LOD 300

		HLSLINCLUDE
		#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
		#ifdef UNITY_PROCEDURAL_INSTANCING_ENABLED
		StructuredBuffer<float4x4> _TreeBuffer;
		#endif
		void BTSetupTreeInstance()
		{
		#ifdef UNITY_PROCEDURAL_INSTANCING_ENABLED
			float4x4 m = _TreeBuffer[unity_InstanceID];
			unity_ObjectToWorld = m;
			float3 c0 = m._m00_m10_m20;
			float3 c1 = m._m01_m11_m21;
			float3 c2 = m._m02_m12_m22;
			float3 invS2 = 1.0 / max(float3(dot(c0, c0), dot(c1, c1), dot(c2, c2)), 1e-6);
			float3 r0 = c0 * invS2.x;
			float3 r1 = c1 * invS2.y;
			float3 r2 = c2 * invS2.z;
			float3 t = m._m03_m13_m23;
			unity_WorldToObject = float4x4(
				r0.x, r0.y, r0.z, -dot(r0, t),
				r1.x, r1.y, r1.z, -dot(r1, t),
				r2.x, r2.y, r2.z, -dot(r2, t),
				0.0,  0.0,  0.0,   1.0);
		#endif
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
			#pragma vertex BTVegetationVertex
			#pragma fragment fragGBuffer
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_fragment _ _RENDER_PASS_ENABLED
			#pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
			#include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutputFormat.hlsl"
			#pragma multi_compile_instancing
			#pragma instancing_options procedural:BTSetupTreeInstance
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
			#pragma multi_compile_fragment _ _SHADOWS_SOFT
			#pragma multi_compile_fragment _ _LIGHT_COOKIES
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile _ _VERTEX_BLEND
			#pragma multi_compile _ _STIPPLE_FADE
			#pragma multi_compile _ _NORMALMAP
			#pragma multi_compile _ _METALLICGLOSSMAP
			#pragma multi_compile _ _EMISSION
			// u7-drefl-combat-2: retail's combat G3 carries no occlusion factor here (bt-vegetation ps_dcd52863: o3 = SH; g3occ.tsv).
			#define BT_RETAIL_G3_NO_OCCLUSION
			// u7-irradiance-1: retail's DEFERRED pass declares _BT_IRRADIANCE and _LOD0 (multi_compile; QuadTreePrototype enables _LOD0 on the LOD0
			// material); its 6 _BT_IRRADIANCE programs are all _LOD0 ones and write o3 = (0,0,0,3) (ps_250b95488b394cc4 bt-vegetation.shader:33218):
			// a receiver of the irradiance volume (BTUrpCommon.hlsl BT_RETAIL_IRRADIANCE_WRITER). Other LODs keep the SH.
			#pragma multi_compile _ _LOD0
			#pragma multi_compile_fragment _ _BT_IRRADIANCE
			#if defined(_LOD0)
			#define BT_RETAIL_IRRADIANCE_WRITER
			#endif
			#pragma dynamic_branch _ _LOD1
			#pragma dynamic_branch _ _NO_IMPOSTER
			#pragma dynamic_branch _ _TREE_WIND
			#pragma dynamic_branch _ _TREE_LOWQUAL
			#define BT_SHRUB_SINK
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVegetation.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST; float4 _MainTex_TexelSize;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap); float4 _BumpMap_ST;
			TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
			TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
			TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);
			TEXTURE2D(_Transmission); SAMPLER(sampler_Transmission);
			TEXTURE2D(_BlendMainTex); SAMPLER(sampler_BlendMainTex);
			TEXTURE2D(_BlendNormalMap); SAMPLER(sampler_BlendNormalMap);
			float4 _Color;
			float4 _EmissionColor;
			half _Cutoff, _Glossiness, _Metallic, _BumpScale, _OcclusionStrength;
			half _UseBlend, _StippleAlpha;

			void SampleSurface(BTVaryings i, out SurfaceData s, out half transmission)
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
				transmission = SAMPLE_TEXTURE2D(_Transmission, sampler_Transmission, uv).r;

				#if defined(_VERTEX_BLEND)
				half blendMask = saturate(i.color.a) * saturate(_UseBlend);
				half4 blendTex = SAMPLE_TEXTURE2D(_BlendMainTex, sampler_BlendMainTex, uv);
				albedo = lerp(albedo, blendTex.rgb * _Color.rgb, blendMask);
				#endif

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
				BTAlphaClipFoliage(alpha, _Cutoff, uv, _MainTex_TexelSize);

				half foliageMask = BTFoliageMask(i.color.r, transmission);
				albedo = BTApplyTreeInstanceTint(albedo, BTTreeOriginWS(i), foliageMask);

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
				half transmission;
				SampleSurface(input, s, transmission);
				half3 normalWS = SafeNormalize(input.normalWS);
				#if defined(_NORMALMAP)
				normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				#endif
				half foliageMask = BTFoliageMask(input.color.r, transmission);
				normalWS = BTSoftenCanopyNormal(normalWS, input.positionWS, BTTreeOriginWS(input), foliageMask, 0.38h);
				s.emission += BTFoliageTransmissionEnhanced(input.positionWS, normalWS, s.albedo, transmission);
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
			#pragma vertex BTVegetationVertex
			#pragma fragment fragForward
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
			#pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
			#pragma multi_compile_fragment _ _SHADOWS_SOFT
			#pragma multi_compile_fragment _ _LIGHT_COOKIES
			#pragma multi_compile_fragment _ _SCREEN_SPACE_OCCLUSION
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_instancing
			#pragma instancing_options procedural:BTSetupTreeInstance
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile _ _VERTEX_BLEND
			#pragma multi_compile _ _STIPPLE_FADE
			#pragma multi_compile _ _NORMALMAP
			#pragma multi_compile _ _METALLICGLOSSMAP
			#pragma multi_compile _ _EMISSION
			#pragma dynamic_branch _ _LOD1
			#pragma dynamic_branch _ _NO_IMPOSTER
			#pragma dynamic_branch _ _TREE_WIND
			#pragma dynamic_branch _ _TREE_LOWQUAL
			#define BT_SHRUB_SINK
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVegetation.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST; float4 _MainTex_TexelSize;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap); float4 _BumpMap_ST;
			TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
			TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
			TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);
			TEXTURE2D(_Transmission); SAMPLER(sampler_Transmission);
			TEXTURE2D(_BlendMainTex); SAMPLER(sampler_BlendMainTex);
			TEXTURE2D(_BlendNormalMap); SAMPLER(sampler_BlendNormalMap);
			float4 _Color;
			float4 _EmissionColor;
			half _Cutoff, _Glossiness, _Metallic, _BumpScale, _OcclusionStrength;
			half _UseBlend, _StippleAlpha;

			void SampleSurface(BTVaryings i, out SurfaceData s, out half transmission)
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
				transmission = SAMPLE_TEXTURE2D(_Transmission, sampler_Transmission, uv).r;

				#if defined(_VERTEX_BLEND)
				half blendMask = saturate(i.color.a) * saturate(_UseBlend);
				half4 blendTex = SAMPLE_TEXTURE2D(_BlendMainTex, sampler_BlendMainTex, uv);
				albedo = lerp(albedo, blendTex.rgb * _Color.rgb, blendMask);
				#endif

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
				BTAlphaClipFoliage(alpha, _Cutoff, uv, _MainTex_TexelSize);

				half foliageMask = BTFoliageMask(i.color.r, transmission);
				albedo = BTApplyTreeInstanceTint(albedo, BTTreeOriginWS(i), foliageMask);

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
				half transmission;
				SampleSurface(input, s, transmission);
				half3 normalWS = SafeNormalize(input.normalWS);
				#if defined(_NORMALMAP)
				normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
				#endif
				half foliageMask = BTFoliageMask(input.color.r, transmission);
				normalWS = BTSoftenCanopyNormal(normalWS, input.positionWS, BTTreeOriginWS(input), foliageMask, 0.38h);
				s.emission += BTFoliageTransmissionEnhanced(input.positionWS, normalWS, s.albedo, transmission);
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
			#pragma target 4.5
			#pragma vertex vertShadow
			#pragma fragment fragShadow
			#pragma multi_compile_instancing
			#pragma instancing_options procedural:BTSetupTreeInstance
			#pragma multi_compile _ LOD_FADE_CROSSFADE
			#pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma dynamic_branch _ _LOD1
			#pragma dynamic_branch _ _NO_IMPOSTER
			#pragma dynamic_branch _ _TREE_WIND
			#pragma dynamic_branch _ _TREE_LOWQUAL
			#define BT_SHRUB_SINK
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVegetation.hlsl"
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/LODCrossFade.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST; float4 _MainTex_TexelSize;
			float4 _Color;
			half _Cutoff;
			float3 _LightDirection;
			float3 _LightPosition;

			struct ShadowVaryings { float4 positionCS : SV_POSITION; float2 uv : TEXCOORD0; UNITY_VERTEX_INPUT_INSTANCE_ID };

			ShadowVaryings vertShadow(BTAttributes input)
			{
				ShadowVaryings o;
				UNITY_SETUP_INSTANCE_ID(input);
				UNITY_TRANSFER_INSTANCE_ID(input, o);
				BTVegetationPrepareVertex(input);
				float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
				float3 normalWS = TransformObjectToWorldNormal(input.normalOS);
				#if defined(_CASTING_PUNCTUAL_LIGHT_SHADOW)
				float3 lightDir = normalize(_LightPosition - positionWS);
				#else
				float3 lightDir = _LightDirection;
				#endif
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
				UNITY_SETUP_INSTANCE_ID(input);
				LODFadeCrossFade(input.positionCS);
				BTClipFoliageShadowFade(input.positionCS);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv);
				BTAlphaClipFoliage(tex.a * _Color.a, _Cutoff, input.uv, _MainTex_TexelSize);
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
			#pragma target 4.5
			#pragma vertex BTVegetationVertex
			#pragma fragment fragDepth
			#pragma multi_compile_instancing
			#pragma instancing_options procedural:BTSetupTreeInstance
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma dynamic_branch _ _LOD1
			#pragma dynamic_branch _ _NO_IMPOSTER
			#pragma dynamic_branch _ _TREE_WIND
			#pragma dynamic_branch _ _TREE_LOWQUAL
			#define BT_SHRUB_SINK
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVegetation.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST; float4 _MainTex_TexelSize;
			float4 _Color;
			half _Cutoff;
			half4 fragDepth(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				float2 uv = TRANSFORM_TEX(input.uv0, _MainTex);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
				BTAlphaClipFoliage(tex.a * _Color.a, _Cutoff, uv, _MainTex_TexelSize);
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
			#pragma target 4.5
			#pragma vertex BTVegetationVertex
			#pragma fragment fragNormals
			#pragma multi_compile_instancing
			#pragma instancing_options procedural:BTSetupTreeInstance
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile _ _NORMALMAP
			#pragma dynamic_branch _ _LOD1
			#pragma dynamic_branch _ _NO_IMPOSTER
			#pragma dynamic_branch _ _TREE_WIND
			#pragma dynamic_branch _ _TREE_LOWQUAL
			#define BT_SHRUB_SINK
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVegetation.hlsl"
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST; float4 _MainTex_TexelSize;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap); float4 _BumpMap_ST;
			float4 _Color;
			half _Cutoff, _BumpScale;
			half4 fragNormals(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				float2 uv = TRANSFORM_TEX(input.uv0, _MainTex);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
				BTAlphaClipFoliage(tex.a * _Color.a, _Cutoff, uv, _MainTex_TexelSize);
				half3 n = SafeNormalize(input.normalWS);
				#if defined(_NORMALMAP)
				half4 nm = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, TRANSFORM_TEX(input.uv0, _BumpMap));
				n = BTTransformNormal(BTUnpackNormal(nm, _BumpScale), input.normalWS, input.tangentWS);
				#endif
				n = BTSoftenCanopyNormal(n, input.positionWS, BTTreeOriginWS(input), input.color.r, 0.25h);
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
