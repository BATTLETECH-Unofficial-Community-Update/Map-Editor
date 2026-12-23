Shader "Battletech Decal"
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
		[ToggleOff] _SpecularHighlights ("Specular Highlights", Float) = 1
		[ToggleOff] _GlossyReflections ("Glossy Reflections", Float) = 1
		_BumpScale ("Scale", Float) = 1
		_BumpMap ("Normal Map", 2D) = "bump" {}
		_Parallax ("Height Scale", Range(0.005,0.08)) = 0.02
		_ParallaxMap ("Height Map", 2D) = "black" {}
		_OcclusionStrength ("Strength", Range(0,1)) = 1
		_OcclusionMap ("Occlusion", 2D) = "white" {}
		_EmissionColor ("Color", Color) = (0,0,0,1)
		_EmissionMap ("Emission", 2D) = "white" {}
		[Enum(UV0,0,UV1,1)] _UVSec ("UV Set for secondary textures", Float) = 0
		[Enum(UV0,0,UV1,1)] _UVSecMask ("UV Set for detail mask texture", Float) = 0
		[HideInInspector] _Mode ("__mode", Float) = 0
		[HideInInspector] _SrcBlend ("__src", Float) = 5
		[HideInInspector] _DstBlend ("__dst", Float) = 10
		[HideInInspector] _ZWrite ("__zw", Float) = 0
		_DecalClip ("Decal Clip", Range(0,1)) = 0.5
		_DecalFade ("Decal Fade", Range(0,1)) = 0
		[HideInInspector] _AffectTerrain ("___terain", Float) = 1
		[HideInInspector] _AffectWorld ("___world", Float) = 1
		[HideInInspector] _AffectMech ("___mech", Float) = 1
		[HideInInspector] _AffectTree ("___mech", Float) = 1
		_DecalAffects ("Decal Affection", Vector) = (1,1,1,1)
		_DecalSheetProperties ("Decal Texture Sheet Properties", Vector) = (1,1,0,0)
		[HideInInspector] _DecalSheet ("_DecalSheet", Float) = 0
		[ToggleOff] _FlipAlpha ("Flipped Alpha", Float) = 0
		_DetailAlbedoMap ("Detail Albedo Map", 2D) = "white" {}
		_DetailNormalMap ("Detail Normal Map", 2D) = "white" {}
		[ToggleOff] _NightLight ("Night Light", Float) = 0
		[ToggleOff] _EmissiveOnly ("Emissive Only", Float) = 0
		_Priority ("Priority", Float) = 100
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Transparent" "Queue"="Transparent-1" }

		// Pass 0: Deferred decal projection into URP gBuffer0..2. gBuffer0 RGB receives the albedo
		// (gBuffer0.a materialFlags preserved), gBuffer1.R the decal metallic and gBuffer2 the
		// smoothness (a) and SNorm normal (rgb). Driven by BTDecalFeature after GBuffer laydown.
		// Mirrors retail bt-deferreddecal.shader: unit cube backfaces (Cull Front, ZTest GEqual),
		// reconstruct posWS from scene depth -> posOS in [-0.5, 0.5]^3, normal clip via _DecalClip,
		// sprite-sheet tiling via _DecalSheetProperties + _BT_DecalSheet[unity_InstanceID].
		Pass
		{
			Name "BTDeferredDecal"
			Blend 0 [_SrcBlend] [_DstBlend]
			Blend 1 [_SrcBlend] [_DstBlend]
			Blend 2 One Zero
			ZWrite Off
			ZTest GEqual
			Cull Front
			ColorMask RGB 0
			ColorMask R 1
			ColorMask RGBA 2

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vertDecal
			#pragma fragment fragDecal
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
			#pragma multi_compile _ _ALPHATEST_ON
			#pragma multi_compile _ _ALPHABLEND_ON
			#pragma multi_compile _ _FLIPALPHA
			#pragma multi_compile _ _TEXTURE_SHEET
			#pragma multi_compile _ _DYNAMIC
			#pragma multi_compile _ _NIGHTLIGHT
			#pragma multi_compile _ _EMISSIVEONLY
			#pragma multi_compile _ _METALLICGLOSSMAP
			#pragma multi_compile _ _NORMALMAP

			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferCommon.hlsl"
			#include "Packages/com.unity.render-pipelines.core/ShaderLibrary/UnityInstancing.hlsl"

			TEXTURE2D_X(_BT_DecalDepthTex);
			TEXTURE2D_X(_BT_DecalGBuffer2);
			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap);
			TEXTURE2D(_MetallicGlossMap); SAMPLER(sampler_MetallicGlossMap);
			TEXTURE2D(_OcclusionMap); SAMPLER(sampler_OcclusionMap);
			TEXTURE2D(_EmissionMap); SAMPLER(sampler_EmissionMap);
			TEXTURE2D(_DetailAlbedoMap); SAMPLER(sampler_DetailAlbedoMap);
			TEXTURE2D(_DetailNormalMap); SAMPLER(sampler_DetailNormalMap);

			float4 _Color, _EmissionColor, _DecalAffects, _DecalSheetProperties, _DetailAlbedoMap_ST;
			float _Cutoff, _Glossiness, _GlossMapScale, _Metallic, _BumpScale, _OcclusionStrength;
			float _DecalClip, _DecalFade, _FlipAlpha, _Priority, _DecalSheet, _AffectTerrain, _AffectWorld, _AffectMech, _AffectTree;
			float _SheetXCoord, _SheetYCoord, _BT_DecalUseAlpha;
			float _BT_ScorchAlpha[125];
			float4 _BT_DecalSheet[500];

			struct Attributes
			{
				float4 positionOS : POSITION;
				UNITY_VERTEX_INPUT_INSTANCE_ID
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float3 decalUpWS  : TEXCOORD0;
				nointerpolation uint decalInstance : TEXCOORD1;
				float3 decalRightWS : TEXCOORD2;
				UNITY_VERTEX_INPUT_INSTANCE_ID
				UNITY_VERTEX_OUTPUT_STEREO
			};

			Varyings vertDecal(Attributes input)
			{
				Varyings o = (Varyings)0;
				UNITY_SETUP_INSTANCE_ID(input);
				UNITY_TRANSFER_INSTANCE_ID(input, o);
				UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

				o.positionCS = TransformObjectToHClip(input.positionOS.xyz);
				o.decalUpWS = SafeNormalize(TransformObjectToWorldDir(float3(0.0, 1.0, 0.0)));
				o.decalRightWS = SafeNormalize(TransformObjectToWorldDir(float3(1.0, 0.0, 0.0)));
			#if UNITY_ANY_INSTANCING_ENABLED
				o.decalInstance = unity_InstanceID;
			#else
				o.decalInstance = 0u;
			#endif
				return o;
			}

			struct DecalFragOutput
			{
				half4 t0 : SV_Target0;
				half4 t1 : SV_Target1;
				half4 t2 : SV_Target2;
			};

			DecalFragOutput fragDecal(Varyings input)
			{
				UNITY_SETUP_INSTANCE_ID(input);
				UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);

				int2 coord = int2(input.positionCS.xy);
				float rawDepth = LOAD_TEXTURE2D_X(_BT_DecalDepthTex, coord).r;
			#if UNITY_REVERSED_Z
				if (rawDepth <= 1e-6) discard;
			#else
				if (rawDepth >= 1.0 - 1e-6) discard;
			#endif

				float2 screenUV = GetNormalizedScreenSpaceUV(input.positionCS);
				float3 posWS = ComputeWorldSpacePosition(screenUV, rawDepth, UNITY_MATRIX_I_VP);
				float3 posOS = TransformWorldToObject(posWS);
				clip(0.5 - abs(posOS));

				half4 g2 = LOAD_TEXTURE2D_X(_BT_DecalGBuffer2, coord);
				float3 surfNormalWS = SafeNormalize(UnpackGBufferNormal(g2.rgb));
				float normalDot = dot(surfNormalWS, SafeNormalize(input.decalUpWS));
				clip(normalDot - (_DecalClip * 2.0 - 1.0));

				float2 uv = (posOS.xz + 0.5) * _MainTex_ST.xy + _MainTex_ST.zw;
			#if UNITY_ANY_INSTANCING_ENABLED
				float4 sheetData = _BT_DecalSheet[min(input.decalInstance, 499u)];
				float instAlpha = sheetData.z;
			#else
				float4 sheetData = float4(_SheetXCoord, _SheetYCoord, 1.0, 0.0);
				float instAlpha = 1.0;
			#endif

			#if defined(_TEXTURE_SHEET)
				float2 invSheet = 1.0 / max(_DecalSheetProperties.xy, float2(1.0, 1.0));
				uv = uv * invSheet + sheetData.xy * invSheet;
			#endif

				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
				half alpha = saturate(tex.a * _Color.a * instAlpha);
			#if defined(_DYNAMIC)
				alpha *= saturate(_BT_ScorchAlpha[min(input.decalInstance, 124u)]);
			#endif
			#if defined(_ALPHATEST_ON)
				clip(alpha - _Cutoff);
			#else
				clip(alpha - 0.001);
			#endif
				if (_FlipAlpha > 0.5)
					alpha = 1.0 - alpha;

				// Retail's coverage writes go to G0.a / G1.w / G2.a, which are material flags /
				// occlusion / smoothness in URP. Coverage is the blend factor here; the decal's own
				// metallic, smoothness and normal go to their URP slots (phase1.md §3 W1).
				half coverage = _BT_DecalUseAlpha > 0.5 ? alpha : 1.0;

				half metallic = _Metallic;
				half smoothness = _Glossiness;
			#if defined(_METALLICGLOSSMAP)
				half4 mg = SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, uv);
				metallic *= mg.r;
				smoothness = _GlossMapScale * mg.a;
			#endif

				half3 finalNormal = surfNormalWS;
			#if defined(_NORMALMAP)
				half4 bump = SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uv);
				// Retail: x is r * a (DXT5nm keeps x in alpha, r = 1) and the tangent is the decal's x axis. Reading r alone gives x = 1 everywhere, which
				// replaced the surface normal with the tangent and lit steep rock as flat ground.
				half2 b = (half2(bump.r * bump.a, bump.g) * 2.0h - 1.0h) * _BumpScale;
				half3 tangent = SafeNormalize(input.decalRightWS);
				half3 n = tangent * b.x + cross(surfNormalWS, tangent) * b.y + surfNormalWS * sqrt(saturate(1.0h - dot(b, b)));
				finalNormal = SafeNormalize(n);
			#endif
				finalNormal = SafeNormalize(lerp(surfNormalWS, finalNormal, coverage));

				half3 albedo = tex.rgb * _Color.rgb;
				DecalFragOutput o;
				o.t0 = half4(albedo, alpha);
				o.t1 = half4(saturate(0.04h + 0.96h * saturate(metallic)), 0.0h, 0.0h, 0.0h);
				o.t2 = half4(finalNormal, lerp(g2.a, saturate(smoothness), coverage));
				return o;
			}
			ENDHLSL
		}
	}
}
