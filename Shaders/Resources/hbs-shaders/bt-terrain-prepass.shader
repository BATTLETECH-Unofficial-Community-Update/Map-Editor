Shader "Hidden/BT-Terrain-FarPass"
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
		Tags { "RenderPipeline"="UniversalPipeline" }
		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" "RenderType"="Opaque" }
			ZWrite On

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex);
			TEXTURE2D(_ControlA); SAMPLER(sampler_ControlA);
			TEXTURE2D(_ControlB); SAMPLER(sampler_ControlB);
			TEXTURE2D_ARRAY(_AlbedoArray); SAMPLER(sampler_AlbedoArray);
			TEXTURE2D_ARRAY(_NormalArray); SAMPLER(sampler_NormalArray);
			TEXTURE2D_ARRAY(_HeightArray); SAMPLER(sampler_HeightArray);

			CBUFFER_START(UnityPerMaterial)
				float4 _MainTex_ST;
				float _TilingFactor;
				float _HeightBlend;
				float _TerrainBias;
				float4 _HeightRange0;
				float4 _HeightRange1;
			CBUFFER_END

			struct Attributes
			{
				float4 positionOS : POSITION;
				float3 normalOS   : NORMAL;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float3 positionWS : TEXCOORD0;
				float3 normalWS   : TEXCOORD1;
				float2 controlUV  : TEXCOORD2;
				float2 albedoUV   : TEXCOORD3;
			};

			float BTLayerHeight(int i)
			{
				if (i == 0) return _HeightRange0.x;
				if (i == 1) return _HeightRange0.y;
				if (i == 2) return _HeightRange0.z;
				if (i == 3) return _HeightRange0.w;
				if (i == 4) return _HeightRange1.x;
				if (i == 5) return _HeightRange1.y;
				if (i == 6) return _HeightRange1.z;
				return _HeightRange1.w;
			}

			// Same 8-layer height-biased splat as BTUrpTerrain.hlsl, kept local so every material
			// property lives in this shader's UnityPerMaterial CBUFFER.
			void BTSplat(float2 controlUV, float2 albedoUV, out half3 albedo, out half3 normalTS, out half height)
			{
				half4 w0 = SAMPLE_TEXTURE2D(_ControlA, sampler_ControlA, controlUV);
				half4 w1 = SAMPLE_TEXTURE2D(_ControlB, sampler_ControlB, controlUV);
				float weights[8] = { w0.x, w0.y, w0.z, w0.w, w1.x, w1.y, w1.z, w1.w };
				half3 alb = 0;
				half3 nrm = 0;
				half hsum = 0;
				half total = 0;
				half hblend = saturate(_HeightBlend);
				[unroll]
				for (int i = 0; i < 8; i++)
				{
					float wi = max(0.0, weights[i]);
					if (wi <= 0.0001) continue;
					half rawH = SAMPLE_TEXTURE2D_ARRAY_LOD(_HeightArray, sampler_HeightArray, albedoUV, i, 0).r;
					half h = saturate((rawH - 0.5) * BTLayerHeight(i) + 0.5);
					wi *= lerp(1.0, saturate(h * 2.0), hblend);
					half4 tex = SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, albedoUV, i);
					half3 n = SAMPLE_TEXTURE2D_ARRAY(_NormalArray, sampler_NormalArray, albedoUV, i).xyz * 2.0 - 1.0;
					alb += tex.rgb * wi;
					nrm += n * wi;
					hsum += h * wi;
					total += wi;
				}
				total = max(total, 0.0001);
				albedo = alb / total;
				normalTS = dot(nrm, nrm) > 1e-8 ? normalize(nrm / total) : half3(0, 0, 1);
				height = hsum / total;
			}

			half3 BTNormalToWorld(half3 normalTS, half3 normalWS)
			{
				half3 up = abs(normalWS.y) < 0.99 ? half3(0, 1, 0) : half3(1, 0, 0);
				half3 tangent = normalize(cross(up, normalWS));
				half3 bitangent = cross(normalWS, tangent);
				return normalize(tangent * normalTS.x + bitangent * normalTS.y + normalWS * normalTS.z);
			}

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
				output.positionWS = positionWS;
				output.positionCS = TransformWorldToHClip(positionWS);
				output.normalWS = TransformObjectToWorldNormal(input.normalOS);
				output.controlUV = input.uv;
				output.albedoUV = -positionWS.xz * max(_TilingFactor, 0.001) * 0.001953125;
				return output;
			}

			struct FragOut
			{
				half4 albedo : SV_Target0;
				half4 normal : SV_Target1;
			};

			FragOut frag(Varyings input)
			{
				FragOut output = (FragOut)0;
				half3 albedo;
				half3 normalTS;
				half height;
				BTSplat(input.controlUV, input.albedoUV, albedo, normalTS, height);
				output.albedo = half4(albedo, 1.0);
				output.normal = half4(BTNormalToWorld(normalTS, normalize(input.normalWS)), 0.0);
				return output;
			}
			ENDHLSL
		}
	}
}
