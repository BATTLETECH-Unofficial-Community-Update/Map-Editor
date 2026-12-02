Shader "BattleTech Mech Standard"
{
	Properties
	{
		_Color ("Color", Color) = (1,1,1,1)
		_MainTex ("Albedo", 2D) = "white" {}
		_Cutoff ("Alpha Cutoff", Range(0,1)) = 0.5
		_Glossiness ("Smoothness", Range(0,1)) = 0.5
		_GlossMapScale ("Smoothness Scale", Range(0,1)) = 1
		[Enum(Metallic Alpha,0,Albedo Alpha,1)] _SmoothnessTextureChannel ("Smoothness texture channel", Float) = 0
		[Gamma] _Metallic ("Metallic", Range(0,1)) = 0
		_Reflectance ("Reflectance", Range(0,1)) = 0.5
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
		_DamageAlbedoMap ("Damage Albedo", 2D) = "grey" {}
		_DamageNormalMap ("Damage Normal", 2D) = "bump" {}
		[Enum(UV0,0,UV1,1)] _UVSec ("UV Set for secondary textures", Float) = 0
		[Enum(UV0,0,UV1,1)] _UVSecMask ("UV Set for detail mask texture", Float) = 0
		[HideInInspector] _Mode ("__mode", Float) = 0
		[HideInInspector] _SrcBlend ("__src", Float) = 1
		[HideInInspector] _DstBlend ("__dst", Float) = 0
		[HideInInspector] _ZWrite ("__zw", Float) = 1
		[MaterialToggle(_OVERLAY_DOWNMOSS)] _Downmoss ("___moss", Float) = 0
		[MaterialToggle(_OVERLAY_UPMOSS)] _Upmoss ("___moss", Float) = 0
		_MatID ("Material Type", Float) = 1
		[PerRendererData] _Heat ("Mech Heat", Float) = 0
		[PerRendererData] _EmblemMap ("Emblem", 2D) = "black" {}
		[PerRendererData] _PaintScheme ("Paint Scheme", 2D) = "black" {}
		[PerRendererData] _PaintColor1 ("Color 1", Color) = (1,1,1,1)
		[PerRendererData] _PaintColor2 ("Color 2", Color) = (1,1,1,1)
		[PerRendererData] _PaintColor3 ("Color 3", Color) = (1,1,1,1)
		_PaintSchemeOverride ("Paint Scheme Override", 2D) = "black" {}
		[PerRendererData] _PaintSmoothness1 ("P1S", Range(0,1)) = 0.5
		[PerRendererData] _PaintSmoothness2 ("P2S", Range(0,1)) = 0.5
		[PerRendererData] _PaintSmoothness3 ("P3S", Range(0,1)) = 0.5
		[PerRendererData] _PaintMetal1 ("P1M", Range(0,1)) = 0
		[PerRendererData] _PaintMetal2 ("P2M", Range(0,1)) = 0
		[PerRendererData] _PaintMetal3 ("P3M", Range(0,1)) = 0
		[PerRendererData] _PaintWear ("Paint Wear", Range(0,1)) = 0.5
		[HideInInspector] _SelectedID ("selected", Float) = 1
		[HideInInspector] _SelectedIntensity ("highlight intensity", Float) = 0
		[HideInInspector] _StippleAlpha ("Stipple Alpha", Float) = 1
		[MaterialToggle(_WEAPON)] _IsWeapon ("In Weapon", Float) = 0
		[MaterialToggle(_SPECIAL)] _IsSpecial ("Is Special", Float) = 0
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" "UniversalMaterialType"="Lit" "Queue"="Geometry" }
		LOD 300

		HLSLINCLUDE
		#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

		TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
		TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap); float4 _BumpMap_ST;
		TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
		TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
		TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);
		TEXTURE2D(_PaintScheme); SAMPLER(sampler_PaintScheme);
		TEXTURE2D(_EmblemMap); SAMPLER(sampler_EmblemMap);
		TEXTURE2D(_DamageAlbedoMap); SAMPLER(sampler_DamageAlbedoMap);
		TEXTURE2D(_DamageNormalMap); SAMPLER(sampler_DamageNormalMap);

		float4 _Color;
		float4 _EmissionColor;
		float4 _PaintColor1, _PaintColor2, _PaintColor3;
		half _Cutoff, _Glossiness, _GlossMapScale, _SmoothnessTextureChannel;
		half _Metallic, _BumpScale, _OcclusionStrength, _UVSec;
		half _PaintSmoothness1, _PaintSmoothness2, _PaintSmoothness3;
		half _PaintMetal1, _PaintMetal2, _PaintMetal3, _PaintWear;
		half _Heat, _StippleAlpha, _IsWeapon;

		void ApplyMechDissolveClip(float2 positionCSxy, half alpha)
		{
			#if defined(_DISSOLVE_FADE)
			float noise = frac(52.9829189 * frac(dot(positionCSxy, float2(0.06711056, 0.00583715))));
			clip(_StippleAlpha - noise);
			#else
			if (_StippleAlpha < 0.999)
			{
				float noise = frac(52.9829189 * frac(dot(positionCSxy, float2(0.06711056, 0.00583715))));
				clip(_StippleAlpha - noise);
			}
			#endif
			BTAlphaClip(alpha, _Cutoff);
		}

		void SampleMechSurface(BTVaryings i, out SurfaceData s)
		{
			s = (SurfaceData)0;
			float2 uv = TRANSFORM_TEX(i.uv0, _MainTex);
			float2 uvB = TRANSFORM_TEX(i.uv0, _BumpMap);
			float2 uvSec = lerp(i.uv0, i.uv1, step(0.5, _UVSec));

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

			#if !defined(_WEAPON)
			if (_IsWeapon < 0.5)
			{
				half4 ps = SAMPLE_TEXTURE2D(_PaintScheme, sampler_PaintScheme, uv);
				half paintMask = saturate(ps.r + ps.g + ps.b);
				half3 paint = _PaintColor1.rgb * ps.r + _PaintColor2.rgb * ps.g + _PaintColor3.rgb * ps.b;
				paint = lerp(paint, _PaintColor1.rgb, saturate(1.0 - paintMask));
				half wearScale = saturate(1.0 - _PaintWear);
				#if defined(_MECH)
				albedo = lerp(albedo, albedo * paint * 2.0, paintMask * wearScale);
				#else
				albedo = lerp(albedo, albedo * paint * 2.0, paintMask * wearScale);
				#endif
				half paintSmooth = ps.r * _PaintSmoothness1 + ps.g * _PaintSmoothness2 + ps.b * _PaintSmoothness3;
				half paintMetal = ps.r * _PaintMetal1 + ps.g * _PaintMetal2 + ps.b * _PaintMetal3;
				smoothness = lerp(smoothness, paintSmooth, paintMask * wearScale);
				metallic = lerp(metallic, paintMetal, paintMask * wearScale);

				half4 emblem = SAMPLE_TEXTURE2D(_EmblemMap, sampler_EmblemMap, uvSec);
				albedo = lerp(albedo, emblem.rgb, saturate(emblem.a));
			}
			#endif

			half3 normalTS = BTUnpackNormal(SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uvB), _BumpScale);

			half damageMask = saturate(1.0 - i.color.a);
			if (damageMask > 0.001)
			{
				half3 dmgAlbedo = SAMPLE_TEXTURE2D(_DamageAlbedoMap, sampler_DamageAlbedoMap, uv).rgb;
				half3 dmgNormal = BTUnpackNormal(SAMPLE_TEXTURE2D(_DamageNormalMap, sampler_DamageNormalMap, uvB), _BumpScale);
				albedo = lerp(albedo, albedo * dmgAlbedo * 2.0, damageMask);
				normalTS = SafeNormalize(lerp(normalTS, dmgNormal, damageMask));
			}

			ApplyMechDissolveClip(i.positionCS.xy, alpha);

			half3 emission = half3(0, 0, 0);
			#if defined(_EMISSION)
			emission += SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, uv).rgb * _EmissionColor.rgb;
			#endif
			if (_Heat > 0.001)
			{
				half heat2 = saturate(_Heat) * saturate(_Heat);
				emission += half3(1.0, 0.28, 0.04) * (heat2 * 2.5);
			}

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
			#pragma multi_compile_fragment _ _ALPHATEST_ON _DISSOLVE_FADE
			#pragma multi_compile_fragment _ _METALLICGLOSSMAP
			#pragma multi_compile_fragment _ _EMISSION
			#pragma multi_compile_fragment _ _MECH _WEAPON

			GBufferFragOutput fragGBuffer(BTVaryings input)
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s;
				SampleMechSurface(input, s);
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
			#pragma multi_compile_fragment _ _ALPHATEST_ON _DISSOLVE_FADE
			#pragma multi_compile_fragment _ _METALLICGLOSSMAP
			#pragma multi_compile_fragment _ _EMISSION
			#pragma multi_compile_fragment _ _MECH _WEAPON

			half4 fragForward(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s;
				SampleMechSurface(input, s);
				half3 normalWS = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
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
			#pragma multi_compile_fragment _ _ALPHATEST_ON _DISSOLVE_FADE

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
				ApplyMechDissolveClip(input.positionCS.xy, tex.a * _Color.a);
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
			#pragma multi_compile_fragment _ _ALPHATEST_ON _DISSOLVE_FADE

			half4 fragDepth(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				ApplyMechDissolveClip(input.positionCS.xy, tex.a * _Color.a);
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
			#pragma multi_compile_fragment _ _ALPHATEST_ON _DISSOLVE_FADE

			half4 fragNormals(BTVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, TRANSFORM_TEX(input.uv0, _MainTex));
				ApplyMechDissolveClip(input.positionCS.xy, tex.a * _Color.a);
				half4 nm = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, TRANSFORM_TEX(input.uv0, _BumpMap));
				half3 n = BTTransformNormal(BTUnpackNormal(nm, _BumpScale), input.normalWS, input.tangentWS);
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
			#pragma multi_compile_fragment _ _ALPHATEST_ON
			#pragma multi_compile_fragment _ _EMISSION

			struct MetaVaryings
			{
				float4 positionCS : SV_POSITION;
				float2 uv : TEXCOORD0;
			};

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
				meta.Emission = 0;
				#if defined(_EMISSION)
				meta.Emission = SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, input.uv).rgb * _EmissionColor.rgb;
				#endif
				#ifdef EDITOR_VISUALIZATION
				meta.VizUV = 0;
				meta.LightCoord = 0;
				#endif
				return UnityMetaFragment(meta);
			}
			ENDHLSL
		}

		Pass
		{
			Name "OUTLINE"
			Tags { "LightMode"="BTOutline" }
			ZWrite On
			ZTest LEqual
			Cull Back

			HLSLPROGRAM
			#pragma target 4.0
			#pragma vertex vertOutline
			#pragma fragment fragOutline
			#pragma multi_compile_instancing

			float _SelectedID;
			float _SelectedIntensity;
			float4 _BT_EdgeSettings1;

			struct OutlineVaryings
			{
				float4 positionCS : SV_POSITION;
			};

			OutlineVaryings vertOutline(BTAttributes input)
			{
				OutlineVaryings o;
				UNITY_SETUP_INSTANCE_ID(input);
				o.positionCS = TransformObjectToHClip(input.positionOS.xyz);
				return o;
			}

			half4 fragOutline(OutlineVaryings input) : SV_Target
			{
				float denom = max(1e-5, _BT_EdgeSettings1.w - _BT_EdgeSettings1.z);
				float t = saturate((-_BT_EdgeSettings1.z) / denom);
				float s = 0.5 * (t * t * (3.0 - 2.0 * t));
				float intensity = max(_SelectedIntensity, s);
				clip(intensity - 0.1);
				float alpha = (_SelectedIntensity >= 0.0) ? 1.0 : 0.0;
				return half4(_SelectedID, intensity, 1.0, alpha);
			}
			ENDHLSL
		}
	}
}
