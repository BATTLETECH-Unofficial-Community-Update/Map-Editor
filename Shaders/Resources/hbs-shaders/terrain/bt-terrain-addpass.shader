Shader "Terrain/BT-Terrain-AddPass"
{
	Properties
	{
		[HideInInspector] _Control ("Control (RGBA)", 2D) = "red" {}
		[HideInInspector] _ControlA ("Control A(RGBA)", 2D) = "red" {}
		[HideInInspector] _ControlB ("Control B(RGBA)", 2D) = "red" {}
		[HideInInspector] _HSV ("HSV", 2D) = "gray" {}
		[HideInInspector] _AlbedoArray ("Albedo Array", 2DArray) = "white" {}
		[HideInInspector] _NormalArray ("Normal Array", 2DArray) = "white" {}
		[HideInInspector] _TilingFactor ("Tiling Factor", Float) = 16
		_MainTex ("Main Tex", 2D) = "white" {}
		_WindColor ("Wind Color", Color) = (0,0,0,0)
		_WindTexture ("Wind Texture", 2D) = "black" {}
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Transparent" "Queue"="Transparent-2" }
		Pass
		{
			Name "UniversalForward"
			Tags { "LightMode"="UniversalForward" }
			Blend SrcAlpha OneMinusSrcAlpha
			ZWrite Off ColorMask RGB Cull Back
			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag
			#pragma multi_compile_instancing
			#pragma multi_compile_fog
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpTerrain.hlsl"

			TEXTURE2D(_WindTexture); SAMPLER(sampler_WindTexture);
			float4 _WindColor;
			float4 _BT_GlobalWind;
			float4 _BT_GlobalWind_Properties;

			struct Attributes
			{
				float4 positionOS : POSITION;
				float3 normalOS : NORMAL;
				float4 uv0 : TEXCOORD0;
				float2 uv1 : TEXCOORD1;
				float4 color : COLOR;
				UNITY_VERTEX_INPUT_INSTANCE_ID
			};
			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float3 positionWS : TEXCOORD0;
				float3 normalWS : TEXCOORD1;
				float2 uv0 : TEXCOORD2;
				float2 uv1 : TEXCOORD3;
				float4 color : COLOR;
				UNITY_VERTEX_INPUT_INSTANCE_ID
				UNITY_VERTEX_OUTPUT_STEREO
			};

			Varyings vert(Attributes input)
			{
				Varyings o = (Varyings)0;
				UNITY_SETUP_INSTANCE_ID(input);
				UNITY_TRANSFER_INSTANCE_ID(input, o);
				UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
				float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
				float2 windUV = positionWS.xz * 0.02 + _Time.y * _BT_GlobalWind.xz * 0.03;
				half wind = SAMPLE_TEXTURE2D_LOD(_WindTexture, sampler_WindTexture, windUV, 0).r;
				positionWS.xz += _BT_GlobalWind.xz * wind * saturate(_BT_GlobalWind_Properties.x) * 0.08;
				o.positionWS = positionWS;
				o.positionCS = TransformWorldToHClip(positionWS);
				o.normalWS = TransformObjectToWorldNormal(input.normalOS);
				o.uv0 = input.uv0.xy;
				o.uv1 = input.uv1;
				o.color = input.color;
				return o;
			}

			half4 frag(Varyings input) : SV_Target
			{
				float2 worldUV = -input.positionWS.xz * max(_TilingFactor, 0.001) * 0.001953125;
				half4 a = SAMPLE_TEXTURE2D(_ControlA, sampler_ControlA, input.uv0);
				half4 b = SAMPLE_TEXTURE2D(_ControlB, sampler_ControlB, input.uv0);
				half3 albedo = a.x * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, worldUV, 0).rgb
					+ a.y * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, worldUV, 1).rgb
					+ a.z * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, worldUV, 2).rgb
					+ a.w * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, worldUV, 3).rgb
					+ b.x * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, worldUV, 4).rgb
					+ b.y * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, worldUV, 5).rgb
					+ b.z * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, worldUV, 6).rgb
					+ b.w * SAMPLE_TEXTURE2D_ARRAY(_AlbedoArray, sampler_AlbedoArray, worldUV, 7).rgb;
				half coverage = saturate(dot(a, 1) + dot(b, 1));
				half3 col = albedo * _WindColor.rgb * saturate(input.color.rgb);
				return half4(MixFog(col, ComputeFogFactor(input.positionCS.z)), coverage * saturate(_WindColor.a));
			}
			ENDHLSL
		}
	}
}
