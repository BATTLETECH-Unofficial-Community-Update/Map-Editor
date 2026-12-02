Shader "Hidden/BT-SunFlareReflections"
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
			Name "SunReflection"
			Tags { "LightMode"="UniversalForward" }
			Blend One One
			ZWrite Off
			ZTest Always
			Cull Off

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag
			#pragma multi_compile _ _BT_SUNLIGHT_CONTROL
			#pragma multi_compile _ _SPACE

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_TransmittanceLUT); SAMPLER(sampler_TransmittanceLUT);
			TEXTURE2D(_ReflectionTex); SAMPLER(sampler_ReflectionTex);

			float4 _ReflectionProp;
			float4 _ReflectionColor;

			struct Attributes
			{
				float4 positionOS : POSITION;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float4 uv         : TEXCOORD0;
				float4 tint       : TEXCOORD1;
				float2 sunUV      : TEXCOORD2;
			};

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;

				float3 sunDir = BTSpaceSunDirection();
				float3 sunWorld = GetCameraPositionWS() + sunDir * (_ProjectionParams.z * 0.9);
				float4 clip = TransformWorldToHClip(sunWorld);
				float3 ndc = clip.xyz / max(clip.w, 1e-5);
				float4 sunScreen = ComputeScreenPos(clip);
				float2 sunUV = sunScreen.xy / max(sunScreen.w, 1e-5);

				float2 fromCenter = sunUV - 0.5;
				float angle = atan2(fromCenter.y, fromCenter.x);
				float s = sin(angle);
				float c = cos(angle);

				float2 scaled = ndc.xy * (1.5 - 3.0 * _ReflectionProp.x);
				float aspect = _ScreenParams.x / max(_ScreenParams.y, 1e-5);
				float2 local;
				local.x = c * input.positionOS.x + s * input.positionOS.y;
				local.y = (-s * input.positionOS.x + c * input.positionOS.y) * aspect;
				output.positionCS = float4(local * _ReflectionProp.y + scaled, ndc.z + input.positionOS.z, 1.0);

				output.uv = float4(1.0 - input.uv.x, 1.0 - input.uv.y, 0.0, 0.0);
				output.sunUV = sunUV;

				float2 edgeA = saturate(10.0 * sunUV);
				float2 edgeB = saturate(-10.0 * (sunUV - 1.0));
				edgeA = (3.0 - 2.0 * edgeA) * edgeA * edgeA;
				edgeB = (3.0 - 2.0 * edgeB) * edgeB * edgeB;

				float radial = length(scaled);
				float fade = saturate(2.5 * (radial - 0.1));
				fade = (3.0 - 2.0 * fade) * fade * fade;
				float edgeTerm = edgeA.x * edgeA.y * edgeB.x * edgeB.y;
				float3 tint = _ReflectionColor.rgb;

			#ifdef _BT_SUNLIGHT_CONTROL
				#ifndef _SPACE
					half4 lut = SAMPLE_TEXTURE2D_LOD(_TransmittanceLUT, sampler_TransmittanceLUT, float2(sunDir.y * 0.5 + 0.5, 0.5), 0.0);
					tint *= _BT_SunlightColor.rgb * _BT_SunlightIntensity * 0.25 * lut.rgb * lut.a;
				#else
					tint *= _BT_SunlightColor.rgb * _BT_SunlightIntensity * 0.25;
				#endif
				tint *= _BT_SunlightFlare.rgb;
			#else
				tint *= BTSpaceSunColor() * _BT_SunlightFlare.rgb;
			#endif

				output.tint = float4(tint * (fade * edgeTerm), edgeTerm);
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
				float2 texel = _CameraDepthTexture_TexelSize.xy;
				float visible = 0.0;
				[loop]
				for (int y = -1; y <= 1; y++)
				{
					[loop]
					for (int x = -1; x <= 1; x++)
					{
						float raw = SampleSceneDepth(input.sunUV + texel * float2(x, y));
						visible += Linear01Depth(raw, _ZBufferParams) > 0.999 ? 1.0 : 0.0;
					}
				}

				half4 tex = SAMPLE_TEXTURE2D_LOD(_ReflectionTex, sampler_ReflectionTex, input.uv.xy, _ReflectionProp.w);
				half channel;
				if (_ReflectionProp.z < 1.0)
					channel = tex.x;
				else if (_ReflectionProp.z < 2.0)
					channel = tex.y;
				else if (_ReflectionProp.z < 3.0)
					channel = tex.z;
				else
					channel = tex.w;
				return half4(input.tint.rgb * (visible / 9.0) * channel, 1.0);
			}
			ENDHLSL
		}
	}
}
