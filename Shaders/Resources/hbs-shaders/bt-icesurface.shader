Shader "Unlit/BT-IceSurface"
{
	Properties
	{
		_MainTex ("Texture", 2D) = "white" {}
		_Color ("Color", Color) = (1,1,1,1)
		_NormalTex ("Normal", 2D) = "bump" {}
		_MaskTex ("Mask Texture", 2D) = "black" {}
		_SnowTex ("Snow Texture", 2D) = "white" {}
		_SnowNormalTex ("Snow Normal", 2D) = "bump" {}
		_SmoothnessTex ("Smoothness Texture", 2D) = "white" {}
	}
	SubShader
	{
		Tags { "Queue"="AlphaTest+4" "RenderPipeline"="UniversalPipeline" }
		Pass
		{
			Name "UniversalForward"
			// Material queue 2460 is opaque: Deferred+ skips UniversalForward there, so the ice never drew (u7-iceplane-forward-opaque; the bt-water mapping).
			Tags { "LightMode"="UniversalForwardOnly" }
			ZWrite On
			Cull Back

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex);
			TEXTURE2D(_NormalTex); SAMPLER(sampler_NormalTex);
			TEXTURE2D(_MaskTex); SAMPLER(sampler_MaskTex);
			TEXTURE2D(_SnowTex); SAMPLER(sampler_SnowTex);
			TEXTURE2D(_SnowNormalTex); SAMPLER(sampler_SnowNormalTex);
			TEXTURE2D(_SmoothnessTex); SAMPLER(sampler_SmoothnessTex);

			CBUFFER_START(UnityPerMaterial)
				float4 _MainTex_ST;
				float4 _SnowTex_ST;
				float4 _MaskTex_ST;
				float4 _NormalTex_ST;
				float4 _SnowNormalTex_ST;
				float4 _SmoothnessTex_ST;
				float4 _Color;
			CBUFFER_END

			struct Attributes
			{
				float4 positionOS : POSITION;
				float3 normalOS   : NORMAL;
				float4 tangentOS  : TANGENT;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float2 uv         : TEXCOORD0;
				float3 positionWS : TEXCOORD1;
				float3 normalWS   : TEXCOORD2;
				float3 tangentWS  : TEXCOORD3;
				float3 bitangentWS: TEXCOORD4;
			};

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				VertexPositionInputs pos = GetVertexPositionInputs(input.positionOS.xyz);
				VertexNormalInputs nrm = GetVertexNormalInputs(input.normalOS, input.tangentOS);
				output.positionCS = pos.positionCS;
				output.positionWS = pos.positionWS;
				output.uv = input.uv;
				output.normalWS = nrm.normalWS;
				output.tangentWS = nrm.tangentWS;
				output.bitangentWS = nrm.bitangentWS;
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
				float2 uv = input.uv;
				half4 snowAlbedo = SAMPLE_TEXTURE2D(_SnowTex, sampler_SnowTex, uv);
				half4 baseAlbedo = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv);
				half mask = SAMPLE_TEXTURE2D(_MaskTex, sampler_MaskTex, uv * 0.5).r;
				half smoothness = SAMPLE_TEXTURE2D(_SmoothnessTex, sampler_SmoothnessTex, uv).r;

				half3 albedo = lerp(_Color.rgb, snowAlbedo.rgb, mask) * baseAlbedo.rgb;

				half3 snowNormal = UnpackNormalScale(SAMPLE_TEXTURE2D(_SnowNormalTex, sampler_SnowNormalTex, uv), 1.0);
				half3 iceNormal = UnpackNormalScale(SAMPLE_TEXTURE2D(_NormalTex, sampler_NormalTex, uv), 1.0);
				half3 normalTS = normalize(lerp(iceNormal, snowNormal, mask));
				float3x3 tangentToWorld = float3x3(input.tangentWS, input.bitangentWS, input.normalWS);
				half3 normalWS = normalize(TransformTangentToWorld(normalTS, tangentToWorld));

				half3 sunDir = BTSpaceSunDirection();
				half3 sunColor = BTSpaceSunColor();
				half diffuse = saturate(dot(normalWS, sunDir));
				half3 ambient = SampleSH(normalWS);

				half3 viewDir = normalize(GetWorldSpaceViewDir(input.positionWS));
				half3 halfDir = normalize(sunDir + viewDir);
				half specPower = exp2(smoothness * 10.0 + 1.0);
				half specular = pow(saturate(dot(normalWS, halfDir)), specPower) * smoothness;

				half3 color = albedo * (ambient + sunColor * diffuse) + sunColor * specular * 0.5;
				return half4(color, 1.0);
			}
			ENDHLSL
		}
	}
}
