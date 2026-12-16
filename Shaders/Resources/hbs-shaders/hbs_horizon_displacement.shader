Shader "HBS/Horizon Displacement"
{
	Properties
	{
		[BlockInfo(1.0,1.0,1.0,1.0)] dummy_begin ("Features", Float) = 1
		[KeywordEnum(One, Two, Three, Four)] _LayerCount ("   Layer count", Float) = 3
		[KeywordEnum(Ambient, Cubemap, SkyshopSH, UnitySH)] [HideInInspector] _IBLDiff ("   Diffuse Ambient Lighting Mode", Float) = 3
		[PropBlockKeyword(_DETAIL)] _Detail ("    Enable Detail Textures", Float) = 0
		[BlockInfo(1.0,0.5,0.5,0.8, 1, indent)] dummy_main ("Main settings", Float) = 1
		[HideByProp(dummy_main)] _MapScaleOffset ("Mask Scale (XY), Offset (ZW) [m]", Vector) = (1000,1000,0,0)
		[HideByProp(dummy_main)] _Anchor ("World Shift (XYZ) [m]", Vector) = (0,0,0,0)
		[HideByProp(dummy_main, _LayerCount.1.2.3, 0)] _MaskRBlend1GBlend2BBlend3AWater ("   Mask (R)Blend 1 (G)Blend 2 (B)Blend 3 (A)Water", 2D) = "white" {}
		[HideByProp(dummy_main)] _Tint ("         Color Tint", Color) = (0.5,0.5,0.5,1)
		[HideByProp(_Emissiveness, dummy_main)] _EmissionColor ("         Emission color (RGB)", Color) = (0,0,0,0)
		[HideByProp(dummy_main)] _AmbientOverrideAAmount ("         Ambient Override/Amount", Color) = (0.5086505,0.5635247,0.6176471,0)
		[HideByProp(_IBLDiff.1.2.3, dummy_main)] _AmbientIBL ("         Ambient > diff IBL", Range(0,1)) = 1
		[HideByProp(_Normalmaps, dummy_main)] _GlobalNormalmapIntensity ("         Normalmap intensity from Layers (set below)", Range(0,1)) = 1
		[BlockInfo(0.5,1.0,0.5,1.0, 1, indent)] dummy_layer1 ("Layer 1 properties", Float) = 0
		[HideByProp(dummy_layer1)] _BaseColormap ("   Colormap (RGB) + A", 2D) = "white" {}
		[HideByProp(dummy_layer1)] _TintSaturation ("   Tint / Saturation", Color) = (0.5,0.5,0.5,0.5)
		[PropBlock(dummy_layer1)] _BaseGloss ("       A = Gloss", Float) = 0
		[PropBlock(dummy_layer1)] _BaseEmission ("       A = Emission", Float) = 0
		[HideByProp(dummy_layer1,_Normalmaps, 0)] _BaseNormalmap ("   Normalmap", 2D) = "bump" {}
		[HideByProp(dummy_layer1)] _SpecGloss ("   Spec / Gloss", Color) = (0.1,0.1,0.1,0.2)
		[HideByProp(dummy_layer1)] _BaseDetailIntensity ("   detail intensity", Range(0,1)) = 1
		[BlockInfo(0.5,1.0,0.5,1.0, 1, _Detail)] dummy_detail ("Detail settings", Float) = 1
		[HideByProp(dummy_detail, _Detail)] _DetailColormap ("   Detail colormap", 2D) = "gray" {}
		[HideByProp(dummy_detail, _Detail)] _DetailColormapIntensity ("   Detail colormap intensity", Range(0,1)) = 1
		[HideByProp(dummy_detail, _Detail)] _DetailNormalmap ("   Detail normalmap", 2D) = "bump" {}
		[HideByProp(dummy_detail, _Detail)] _DetailNormalmapIntensity ("   Detail normalmap intensity", Range(0,1)) = 1
		[BlockInfo(0.9,0.9,1.0,1.0, 1, _IBLDiff.1.2.3)] dummy_ambient ("Diffuse Ambient Lighting", Float) = 1
		[HideByProp(dummy_ambient, _IBLDiff.1.2.3)] _DiffIBLMulti ("   Exposure", Float) = 1
		[BlockInfo(0.9,0.9,1.0,1.0, 1, _IBLSpec)] dummy_specular ("Specular Ambient Lighting", Float) = 1
		[HideByProp(dummy_specular, _IBLSpec)] _IBLSpecRoughMIP ("     Rough MIP Level", Float) = 5
		[HideByProp(dummy_specular, _IBLSpec)] _IBLMIPDim_Rough ("     Rough Multi", Float) = 1
		[HideByProp(dummy_specular, _IBLSpec)] _IBLSpecGlossMIP ("     Glossy MIP Level", Float) = 0
		[HideByProp(dummy_specular, _IBLSpec)] _IBLMIPDim_Gloss ("     Glossy Multi", Float) = 1
		[BlockInfo(1.0,1.0,1.0,1.0, 1, indent)] dummy_displacement ("Displacement", Float) = 1
		[HideByProp(dummy_displacement)] _Parallax ("   Height [m]", Float) = 100
		[HideByProp(dummy_displacement,0)] _ParallaxMap ("   Heightmap (A/R/G/B)", 2D) = "black" {}
		[PropBlock(dummy_displacement)] _ReduceByVertexAlpha ("       Flatten by Vertex Color (A)", Float) = 0
		[PropBlock(dummy_displacement)] _ReduceByUVBorder ("       Flatten by UVs (near 0 and 1)", Float) = 0
		[HideByProp(dummy_displacement, _ReduceByUVBorder)] _ReduceByUVBorderLength ("       Flatten Strength", Range(0,0.95)) = 0.5
	}
	SubShader
	{
		Tags { "IgnoreProjector"="true" "Queue"="Geometry" "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" }
		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" "ShadowSupport"="true" }
			ZWrite On

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag
			#pragma multi_compile _ _DETAIL
			#pragma multi_compile _ _WATER_OFF
			#pragma multi_compile_fragment _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
			#pragma multi_compile_fragment _ _SHADOWS_SOFT
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS_VERTEX _ADDITIONAL_LIGHTS
			#pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
			#pragma multi_compile _ _FORWARD_PLUS
			#pragma multi_compile_fragment _ _DBUFFER
			#pragma multi_compile_fog

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_ParallaxMap); SAMPLER(sampler_ParallaxMap);
			TEXTURE2D(_BaseColormap); SAMPLER(sampler_BaseColormap);
			TEXTURE2D(_DetailColormap); SAMPLER(sampler_DetailColormap);

			CBUFFER_START(UnityPerMaterial)
				float4 _BaseColormap_ST;
				float4 _MapScaleOffset;
				float4 _Anchor;
				float4 _TintSaturation;
				float4 _DetailColormap_ST;
				float _Parallax;
				float _ReduceByVertexAlpha;
				float _ReduceByUVBorder;
				float _ReduceByUVBorderLength;
			CBUFFER_END

			struct Attributes
			{
				float4 positionOS : POSITION;
				float3 normalOS   : NORMAL;
				float4 color      : COLOR;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float3 positionWS : TEXCOORD0;
				float3 normalWS   : TEXCOORD1;
				float3 parallax   : TEXCOORD2;
				float2 mapUV      : TEXCOORD3;
			};

			// _MapScaleOffset / _Anchor map world XZ onto the heightmap and colormap.
			float2 BTMapUV(float3 positionWS)
			{
				float2 p = (positionWS.xz - _Anchor.xz + _MapScaleOffset.zw) / _MapScaleOffset.xy;
				return p * _BaseColormap_ST.xy + _BaseColormap_ST.zw;
			}

			// _Parallax metres of the heightmap alpha, converted to object units, flattened by vertex
			// alpha and near the UV border.
			float BTDisplacement(float height, float2 uv, float vertexAlpha)
			{
				float4x4 worldToObject = GetWorldToObjectMatrix();
				float d = _Parallax * height * worldToObject[1][1];
				d *= 1.0 + _ReduceByVertexAlpha * (vertexAlpha - 1.0);
				float border = saturate((2.0 * max(abs(uv.x - 0.5), abs(uv.y - 0.5)) - _ReduceByUVBorderLength)
					/ max(1.0 - _ReduceByUVBorderLength, 1e-4));
				return d * (1.0 - _ReduceByUVBorder * border);
			}

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				float3 positionWS0 = TransformObjectToWorld(input.positionOS.xyz);
				float4 par = SAMPLE_TEXTURE2D_LOD(_ParallaxMap, sampler_ParallaxMap, BTMapUV(positionWS0), 0);
				float3 positionOS = input.positionOS.xyz + input.normalOS * BTDisplacement(par.w, input.uv, input.color.a);
				float3 positionWS = TransformObjectToWorld(positionOS);

				output.positionWS = positionWS;
				output.positionCS = TransformWorldToHClip(positionWS);
				output.normalWS = TransformObjectToWorldNormal(input.normalOS);
				output.parallax = par.rgb;
				output.mapUV = BTMapUV(positionWS);
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
				half4 base = SAMPLE_TEXTURE2D(_BaseColormap, sampler_BaseColormap, input.mapUV);
				half4 tint = _TintSaturation;
				half4 inverted = 1.0 - base;
				half4 tinted = 1.0 - (inverted + inverted) * (1.0 - tint);
				half4 saturated = (tint + tint) * base;
				half luma = dot(base.rgb, half3(0.2126, 0.7152, 0.0722));
				half3 albedo = (luma < 0.5 ? saturated : tinted).rgb;
			#ifdef _DETAIL
				albedo *= SAMPLE_TEXTURE2D(_DetailColormap, sampler_DetailColormap, input.mapUV * 12.0).rgb;
			#endif

				// The layer-1 normal comes from the heightmap's RGB channels, packed (x, z, height).
				float2 bumped = float2(1.0 - 2.0 * input.parallax.x, 2.0 * input.parallax.y - 1.0);
				half3 normalTS = normalize(half3(bumped.x, bumped.y, 1.0 - length(bumped)));

				half3 normalWS = normalize(input.normalWS);
				half3 tangent = normalize(cross(abs(normalWS.y) < 0.99 ? half3(0, 1, 0) : half3(1, 0, 0), normalWS));
				half3 bitangent = cross(normalWS, tangent);
				half3 nWS = normalize(tangent * normalTS.x + bitangent * normalTS.y + normalWS * normalTS.z);

				SurfaceData surface = (SurfaceData)0;
				surface.albedo = albedo;
				surface.alpha = 1.0;
				surface.specular = 0.0;
				surface.metallic = 0.0;
				surface.smoothness = 0.0;
				surface.occlusion = 1.0;
				surface.normalTS = half3(0, 0, 1);
				surface.emission = 0.0;

				InputData inputData = (InputData)0;
				inputData.positionWS = input.positionWS;
				inputData.positionCS = input.positionCS;
				inputData.normalWS = nWS;
				inputData.geometricNormalWS = nWS;
				inputData.viewDirectionWS = GetWorldSpaceNormalizeViewDir(input.positionWS);
				inputData.shadowCoord = TransformWorldToShadowCoord(input.positionWS);
				inputData.fogCoord = ComputeFogFactor(input.positionCS.z);
				inputData.vertexLighting = half3(0, 0, 0);
				// x PI: a23's GlobalIllumination multiplies by brdfData.diffuse, which now carries 1/pi; the ambient probe
				// keeps a22's scale (BTUrpLightBridge restores divideBakedOutputByPI), as in BTUrpCommon.hlsl.
				inputData.bakedGI = SampleSH(nWS) * PI;
				inputData.normalizedScreenSpaceUV = GetNormalizedScreenSpaceUV(input.positionCS);
				inputData.shadowMask = half4(1, 1, 1, 1);
				inputData.preExposureMultiplier = 1.0;
				return UniversalFragmentPBR(inputData, surface, false, true, false, false, true, false, true);
			}
			ENDHLSL
		}

		Pass
		{
			Name "ShadowCaster"
			Tags { "LightMode"="ShadowCaster" "ShadowSupport"="true" }
			ZWrite On

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vertShadow
			#pragma fragment fragShadow
			#pragma multi_compile _ _WATER_OFF
			#pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_ParallaxMap); SAMPLER(sampler_ParallaxMap);

			// Set per shadow-caster draw by URP's ShadowUtils.
			float3 _LightDirection;
			float3 _LightPosition;

			CBUFFER_START(UnityPerMaterial)
				float4 _BaseColormap_ST;
				float4 _MapScaleOffset;
				float4 _Anchor;
				float4 _TintSaturation;
				float4 _DetailColormap_ST;
				float _Parallax;
				float _ReduceByVertexAlpha;
				float _ReduceByUVBorder;
				float _ReduceByUVBorderLength;
			CBUFFER_END

			struct Attributes
			{
				float4 positionOS : POSITION;
				float3 normalOS   : NORMAL;
				float4 color      : COLOR;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
			};

			float2 BTMapUV(float3 positionWS)
			{
				float2 p = (positionWS.xz - _Anchor.xz + _MapScaleOffset.zw) / _MapScaleOffset.xy;
				return p * _BaseColormap_ST.xy + _BaseColormap_ST.zw;
			}

			float BTDisplacement(float height, float2 uv, float vertexAlpha)
			{
				float4x4 worldToObject = GetWorldToObjectMatrix();
				float d = _Parallax * height * worldToObject[1][1];
				d *= 1.0 + _ReduceByVertexAlpha * (vertexAlpha - 1.0);
				float border = saturate((2.0 * max(abs(uv.x - 0.5), abs(uv.y - 0.5)) - _ReduceByUVBorderLength)
					/ max(1.0 - _ReduceByUVBorderLength, 1e-4));
				return d * (1.0 - _ReduceByUVBorder * border);
			}

			// The retail shadow pass displaces object-space Y before the light bias is applied.
			Varyings vertShadow(Attributes input)
			{
				Varyings output = (Varyings)0;
				float3 positionOS = input.positionOS.xyz;
				float h = SAMPLE_TEXTURE2D_LOD(_ParallaxMap, sampler_ParallaxMap, BTMapUV(TransformObjectToWorld(positionOS)), 0).w;
				positionOS.y += BTDisplacement(h, input.uv, input.color.a);

				float3 positionWS = TransformObjectToWorld(positionOS);
				float3 normalWS = normalize(TransformObjectToWorldNormal(input.normalOS));
				float3 lightDir = _LightDirection;
				#if defined(_CASTING_PUNCTUAL_LIGHT_SHADOW)
				lightDir = normalize(_LightPosition - positionWS);
				#endif
				float3 biased = ApplyShadowBias(positionWS, normalWS, lightDir);
				output.positionCS = TransformWorldToHClip(biased);
				#if UNITY_REVERSED_Z
				output.positionCS.z = min(output.positionCS.z, UNITY_NEAR_CLIP_VALUE);
				#else
				output.positionCS.z = max(output.positionCS.z, UNITY_NEAR_CLIP_VALUE);
				#endif
				return output;
			}

			half4 fragShadow(Varyings input) : SV_Target
			{
				return 0;
			}
			ENDHLSL
		}
	}
}
