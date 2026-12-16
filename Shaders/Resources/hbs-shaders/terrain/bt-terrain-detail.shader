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
		TEXTURE2D(_BT_DetailAlbedo); SAMPLER(sampler_BT_DetailAlbedo);
		TEXTURE2D(_BT_DetailMetallic); SAMPLER(sampler_BT_DetailMetallic);
		TEXTURE2D(_BT_DetailNormal); SAMPLER(sampler_BT_DetailNormal);
		TEXTURE2D(_BT_TerrainRadiance); SAMPLER(sampler_BT_TerrainRadiance);
		float4 _Color; half _Glossiness, _Metallic, _BumpScale; float _BT_DetailDistance; float _BT_BakedRadianceOn;

		// Retail bt-terrain-detail.shader vs_c4c6c668c2bf3725:113-133 distance sink in object Y.
		float3 BTDetailSinkPositionOS(float3 posOS)
		{
			if (_BT_DetailDistance > 1e-4)
			{
				float3 posWS0 = TransformObjectToWorld(posOS);
				float dist = length(posWS0 - _WorldSpaceCameraPos.xyz);
				float t = saturate((dist - _BT_DetailDistance * 0.899999976) / (0.100000024 * _BT_DetailDistance));
				t = sqrt(t * t * (-2.0 * t + 3.0));
				posOS.y -= t * 2.0;
			}
			return posOS;
		}

		BTVaryings BTDetailVertex(BTAttributes input)
		{
			BTVaryings output = (BTVaryings)0;
			UNITY_SETUP_INSTANCE_ID(input);
			UNITY_TRANSFER_INSTANCE_ID(input, output);
			UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);

			float3 sunkOS = BTDetailSinkPositionOS(input.positionOS.xyz);
			VertexPositionInputs pos = GetVertexPositionInputs(sunkOS);
			VertexNormalInputs nrm = GetVertexNormalInputs(input.normalOS, input.tangentOS);

			output.positionCS = pos.positionCS;
			output.positionWS = pos.positionWS;
			output.normalWS = nrm.normalWS;
			output.tangentWS = float4(nrm.tangentWS, input.tangentOS.w * GetOddNegativeScale());
			output.uv0 = input.uv0;
			output.uv1 = input.uv1;
			output.uv2 = input.uv2;
			output.color = input.color;
			return output;
		}

		void BTDetailSurface(BTVaryings input, out SurfaceData s, out half3 n)
		{
			s = (SurfaceData)0;
			float2 uv = TRANSFORM_TEX(input.uv0, _MainTex);
			s.alpha = 1;
			s.occlusion = 1;
			s.emission = 0;
			#if defined(_PLACED)
			// Retail ps_c2285afd6a8dfece: _MainTex, _MetallicGlossMap.ra, _BumpMap.
			s.albedo = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv).rgb;
			half4 mg = SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, uv);
			s.metallic = mg.r;
			s.smoothness = mg.a;
			s.normalTS = UnpackNormalScale(SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uv), 1.0);
			n = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
			#elif defined(_DETAIL_BIOME)
			// Retail ps_2ac0eba03ab0e7e7: _BT_DetailAlbedo, _BT_DetailMetallic.ra, _BT_DetailNormal.
			s.albedo = SAMPLE_TEXTURE2D(_BT_DetailAlbedo, sampler_BT_DetailAlbedo, uv).rgb;
			half4 mg = SAMPLE_TEXTURE2D(_BT_DetailMetallic, sampler_BT_DetailMetallic, uv);
			s.metallic = mg.r;
			s.smoothness = mg.a;
			s.normalTS = UnpackNormalScale(SAMPLE_TEXTURE2D(_BT_DetailNormal, sampler_BT_DetailNormal, uv), 1.0);
			n = BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS);
			#else
			// Retail ps_67d3108c6f0c052c: _MainTex unmodified (no _Color), metallic 0, smoothness 0.1, vertex normal (no _BumpMap).
			s.albedo = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv).rgb;
			s.metallic = 0;
			s.smoothness = 0.1;
			s.normalTS = half3(0, 0, 1);
			n = SafeNormalize(input.normalWS);
			#endif
		}

		InputData BTDetailInputData(BTVaryings input, half3 normalWS)
		{
			InputData inputData;
			BTInitializeInputData(input, normalWS, inputData);
			#if !defined(_SCREEN_SPACE_IRRADIANCE)
			// Retail o3.rgb = _BT_TerrainRadiance at (posWS.xz + 1024) / 2048 directly (no SampleSH, no * 0.02).
			// Matches BTUrpTerrain.hlsl:341-344: use baked radiance when bound, fall back to SampleSH otherwise.
			[branch] if (_BT_BakedRadianceOn > 0.5)
			{
				float2 radUV = (input.positionWS.xz + 1024.0) * 0.00048828125;
				inputData.bakedGI = SAMPLE_TEXTURE2D(_BT_TerrainRadiance, sampler_BT_TerrainRadiance, radUV).rgb * PI;
			}
			#endif
			return inputData;
		}
		ENDHLSL
		Pass
		{
			Name "UniversalGBuffer"
			Tags { "LightMode"="UniversalGBuffer" }
			ZWrite On Cull Back
			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex BTDetailVertex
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
				SurfaceData s;
				half3 n;
				BTDetailSurface(input, s, n);
				InputData inputData = BTDetailInputData(input, n);
				BRDFData brdf = InitializeBRDFData(s, false, false);
				Light mainLight = GetMainLight(inputData.shadowCoord, inputData.positionWS, inputData.shadowMask, true, false);
				MixRealtimeAndBakedGI(mainLight, inputData.normalWS, inputData.bakedGI);
				half3 gi;
				if (_BT_DeferredReflectionsOn > 1.5)
					gi = inputData.bakedGI * INV_PI;
				else if (_BT_DeferredReflectionsOn > 0.5)
					gi = inputData.bakedGI * brdf.diffuse * s.occlusion;
				else
					gi = GlobalIllumination(brdf, (BRDFData)0, 0, inputData.bakedGI, s.occlusion,
						inputData.positionWS, inputData.normalWS, inputData.viewDirectionWS,
						inputData.normalizedScreenSpaceUV, false, true);
				half3 lighting = s.emission + gi;
				GBufferFragOutput output = PackGBuffersBRDFData(brdf, inputData, s.smoothness, lighting,
					s.occlusion, true, false, true);
				uint flags = UnpackGBufferMaterialFlags(output.gBuffer0.a);
				output.gBuffer0.a = PackGBufferMaterialFlags(flags | BT_GBUFFER_CLASS_STANDARD);
				return output;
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
			#pragma vertex BTDetailVertex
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
				UNITY_SETUP_INSTANCE_ID(input);
				SurfaceData s;
				half3 n;
				BTDetailSurface(input, s, n);
				InputData inputData = BTDetailInputData(input, n);
				#if defined(_DBUFFER)
				ApplyDecalToSurfaceData(input.positionCS, s, inputData, false);
				#endif
				half4 color = UniversalFragmentPBR(inputData, s, false, true, false, false, true, false, true);
				#if SHADER_TARGET >= 45
				if (_BT_UrpLightCount > 0)
				{
					float3 btLit = EvaluateBTUrpLights(
						inputData.positionWS, inputData.normalWS, inputData.viewDirectionWS,
						s.albedo, s.metallic, s.smoothness, 0.0, true);
					color.rgb += half3(btLit);
				}
				#endif
				return color;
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
				UNITY_SETUP_INSTANCE_ID(input);
				float3 positionWS = TransformObjectToWorld(BTDetailSinkPositionOS(input.positionOS.xyz));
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
			#pragma vertex vertDepth
			#pragma fragment fragDepth
			#pragma multi_compile_instancing
			float4 vertDepth(BTAttributes input) : SV_POSITION
			{
				UNITY_SETUP_INSTANCE_ID(input);
				return TransformObjectToHClip(BTDetailSinkPositionOS(input.positionOS.xyz));
			}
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
			#pragma vertex BTDetailVertex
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
				meta.Albedo = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv).rgb;
				meta.Emission = 0;
				return UnityMetaFragment(meta);
			}
			ENDHLSL
		}
	}
}
