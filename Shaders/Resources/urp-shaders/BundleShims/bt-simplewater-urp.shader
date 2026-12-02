Shader "VFX/BT-SimpleWater"
{
	Properties
	{
		_MainTex ("Texture", 2D) = "white" {}
		_MainTex2 ("Texture2", 2D) = "white" {}
		_Glossiness ("Smoothness", Range(0,1)) = 0.5
		_BumpMap ("Normal Map", 2D) = "bump" {}
		_BumpMap2 ("Normal Map", 2D) = "bump" {}
		_FlowDirection ("Flow Direction", Vector) = (1,0,1,1)
		_NormalScale ("Normal Scale", Float) = 1
		_NormalScale2 ("Normal Scale 2", Float) = 1
		_DepthFade ("Depth Fade", Float) = 1
		_Color ("Color", Color) = (1,1,1,1)
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Transparent" "Queue"="Transparent" }
		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			Blend SrcAlpha OneMinusSrcAlpha
			ZWrite Off
			Cull Back

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vertWater
			#pragma fragment fragWater
			#pragma multi_compile_instancing
			#pragma multi_compile_fragment _ _BT_FOGOFWAR
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
			#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpVfx.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex); float4 _MainTex_ST;
			TEXTURE2D(_MainTex2); SAMPLER(sampler_MainTex2); float4 _MainTex2_ST;
			TEXTURE2D(_BumpMap); SAMPLER(sampler_BumpMap);
			TEXTURE2D(_BumpMap2); SAMPLER(sampler_BumpMap2);

			float4 _FlowDirection;
			float4 _Color;
			half _Glossiness, _NormalScale, _NormalScale2, _DepthFade;

			struct WaterAttributes
			{
				float4 positionOS : POSITION;
				float3 normalOS   : NORMAL;
				float4 tangentOS  : TANGENT;
				float2 uv0        : TEXCOORD0;
				float4 color      : COLOR;
				UNITY_VERTEX_INPUT_INSTANCE_ID
			};

			struct WaterVaryings
			{
				float4 positionCS : SV_POSITION;
				float3 positionWS : TEXCOORD0;
				float3 normalWS   : TEXCOORD1;
				float4 tangentWS  : TEXCOORD2;
				float2 uv0        : TEXCOORD3;
				float4 screenUV   : TEXCOORD4;
				float4 color      : COLOR;
				UNITY_VERTEX_INPUT_INSTANCE_ID
				UNITY_VERTEX_OUTPUT_STEREO
			};

			WaterVaryings vertWater(WaterAttributes input)
			{
				WaterVaryings o = (WaterVaryings)0;
				UNITY_SETUP_INSTANCE_ID(input);
				UNITY_TRANSFER_INSTANCE_ID(input, o);
				UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

				VertexPositionInputs pos = GetVertexPositionInputs(input.positionOS.xyz);
				VertexNormalInputs nrm = GetVertexNormalInputs(input.normalOS, input.tangentOS);
				o.positionCS = pos.positionCS;
				o.positionWS = pos.positionWS;
				o.normalWS = nrm.normalWS;
				o.tangentWS = float4(nrm.tangentWS, input.tangentOS.w * GetOddNegativeScale());
				o.uv0 = input.uv0;
				o.screenUV = ComputeScreenPos(pos.positionCS);
				o.color = input.color;
				return o;
			}

			half4 fragWater(WaterVaryings input) : SV_Target
			{
				UNITY_SETUP_INSTANCE_ID(input);
				float2 flow1 = _FlowDirection.xy * (_Time.y * 0.1);
				float2 flow2 = _FlowDirection.zw * (_Time.y * 0.08);
				float2 uv1 = TRANSFORM_TEX(input.uv0, _MainTex) + flow1;
				float2 uv2 = TRANSFORM_TEX(input.uv0, _MainTex2) + flow2;

				half4 t1 = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, uv1);
				half4 t2 = SAMPLE_TEXTURE2D(_MainTex2, sampler_MainTex2, uv2);
				half3 albedo = lerp(t1.rgb, t2.rgb, 0.5) * _Color.rgb * input.color.rgb;

				half3 n1 = UnpackNormalScale(SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uv1), _NormalScale);
				half3 n2 = UnpackNormalScale(SAMPLE_TEXTURE2D(_BumpMap2, sampler_BumpMap2, uv2), _NormalScale2);
				half3 normalTS = SafeNormalize(half3(n1.xy + n2.xy, max(n1.z * n2.z, 0.001)));

				float3 nWS = SafeNormalize(input.normalWS);
				float3 tWS = SafeNormalize(input.tangentWS.xyz);
				float3 bWS = input.tangentWS.w * cross(nWS, tWS);
				half3 normalWS = SafeNormalize(TransformTangentToWorld(normalTS, half3x3(tWS, bWS, nWS)));

				half3 viewDirWS = GetWorldSpaceNormalizeViewDir(input.positionWS);
				Light mainLight = GetMainLight();
				// Un-normalized shim lighting: the URP sun carries x pi for a23's 1/pi BRDF (BTUrpLightBridge.SunCompensation).
				mainLight.color *= INV_PI;
				half ndl = saturate(dot(normalWS, mainLight.direction));
				half3 halfDir = SafeNormalize(mainLight.direction + viewDirWS);
				half specPow = exp2(lerp(2.0, 9.0, saturate(_Glossiness)));
				half spec = pow(saturate(dot(normalWS, halfDir)), specPow) * saturate(_Glossiness);
				half fresnel = pow(1.0 - saturate(dot(normalWS, viewDirWS)), 4.0);

				half3 ambient = SampleSH(normalWS);
				half3 col = albedo * (ambient + mainLight.color * ndl) + mainLight.color * (spec + fresnel * 0.25);

				float2 screenUV = input.screenUV.xy / max(input.screenUV.w, 1e-5);
				float rawDepth = SampleSceneDepth(screenUV);
				float sceneEye = LinearEyeDepth(rawDepth, _ZBufferParams);
				float fragEye = -TransformWorldToView(input.positionWS).z;
				half depthAlpha = sceneEye <= 0.0 ? 1.0 : saturate((sceneEye - fragEye) / max(abs(_DepthFade), 1e-4));

				half alpha = saturate(lerp(t1.a, t2.a, 0.5) * _Color.a * input.color.a * depthAlpha);
				#if defined(_BT_FOGOFWAR)
				col *= BTVfxFogOfWarVisibility(input.positionWS);
				#endif

				return half4(col, alpha);
			}
			ENDHLSL
		}
	}
}
