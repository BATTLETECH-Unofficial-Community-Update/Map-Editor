Shader "Hidden/BT-DecalBake"
{
	Properties
	{
		_MainTex ("Texture", 2D) = "white" {}
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" }
		Pass
		{
			Name "DecalBake"
			Tags { "LightMode"="UniversalForward" }
			ColorMask RGBA
			ZWrite Off
			ZTest Always
			Cull Off
			Blend One Zero

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_MainTex); SAMPLER(sampler_MainTex);
			float4x4 _WorldToDecal;

			struct Attributes
			{
				float4 positionOS : POSITION;
				float3 normalOS   : NORMAL;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float2 uv         : TEXCOORD0;
				float3 positionWS : TEXCOORD1;
				float3 normalWS   : TEXCOORD2;
			};

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				// The bake rasterises the mesh in its own UV space: clip xy comes from the
				// vertex UV (with the retail Y flip), not from the object transform.
				output.positionCS = float4(input.uv.x * 2.0 - 1.0, 1.0 - input.uv.y * 2.0, 0.0, 1.0);
				output.uv = input.uv;
				output.positionWS = TransformObjectToWorld(input.positionOS.xyz);
				output.normalWS = TransformObjectToWorldNormal(input.normalOS);
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
				float3 localNormal = mul((float3x3)_WorldToDecal, input.normalWS);
				float plane = localNormal.y * rsqrt(max(dot(localNormal, localNormal), 1e-8));
				// Discard like retail: every decal redraws the whole mech, so writing 0 here erases the logos already baked.
				if (plane < 0.5)
					discard;

				float3 localPos = mul(_WorldToDecal, float4(input.positionWS, 1.0)).xyz + 0.5;
				if (any(localPos < 0.0) || any(localPos > 1.0))
					discard;

				half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, localPos.xz);
				clip(tex.a - 0.1);
				half3 rgb = tex.a >= 0.01 ? tex.rgb : half3(0.0, 0.0, 0.0);
				return half4(rgb, tex.a);
			}
			ENDHLSL
		}
	}
}
