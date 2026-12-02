// Upgrade NOTE: replaced 'glstate_matrix_projection' with 'UNITY_MATRIX_P'

Shader "Hidden/BT-LensFlare"
{
	Properties
	{
	}
	SubShader
	{
		Tags { "RenderPipeline"="UniversalPipeline" }
		Pass
		{
			Name "Ghost"
			Tags { "LightMode"="UniversalForward" }
			Blend One One
			ZWrite Off
			ZTest Off
			Cull Off

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_FlareTex); SAMPLER(sampler_FlareTex);

			float2 _FlareScale;
			float4 _FlareShape;
			float4 _FlareProps;

			struct Attributes
			{
				float4 positionOS : POSITION;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float2 uv         : TEXCOORD0;
				float4 tint       : TEXCOORD1;
				float3 occlPos    : TEXCOORD2;
			};

			// 1 when the point 5 cm in front of the flare is nearer than opaque geometry.
			half DepthVisible(float3 positionWS)
			{
				float4 clip = TransformWorldToHClip(positionWS);
				float4 screen = ComputeScreenPos(clip);
				float2 uv = screen.xy / max(screen.w, 1e-5);
				float sceneDepth = BTSpaceLinearEyeDepth(SampleSceneDepth(uv));
				if (sceneDepth <= 0.0)
					return 1.0;
				return (-TransformWorldToView(positionWS).z) <= sceneDepth ? 1.0 : 0.0;
			}

			half FlareShape(float4 shape)
			{
				float3 forward = normalize(TransformObjectToWorldDir(float3(0.0, 0.0, 1.0)));
				float3 toCamera = normalize(GetCameraPositionWS() - TransformObjectToWorld(float3(0.0, 0.0, 0.0)));
				float d = saturate((dot(forward, -toCamera) - shape.z) / max(shape.y - shape.z, 1e-5));
				d = (3.0 - 2.0 * d) * d * d;
				return shape.x > 0.5 ? d : 2.0;
			}

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				float3 worldPos = TransformObjectToWorld(float3(0.0, 0.0, 0.0));
				float3 viewOS = float3(input.positionOS.x * 2.0 * _FlareScale.x, input.positionOS.y * 2.0 * _FlareScale.y, input.positionOS.z);
				float3 viewPos = TransformWorldToView(worldPos) + viewOS;
				output.positionCS = TransformWViewToHClip(viewPos);
				output.uv = input.uv;

				output.occlPos = worldPos + normalize(TransformObjectToWorldDir(float3(0.0, 0.0, 1.0))) * 0.05;
				float shape = FlareShape(_FlareShape);
				output.tint = float4(_FlareProps.xyz * _FlareProps.w * shape, _FlareProps.w);
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
				half tex = SAMPLE_TEXTURE2D(_FlareTex, sampler_FlareTex, input.uv).r;
				half power = tex * tex * 0.05;
				half visibility = DepthVisible(input.occlPos);
				return half4(input.tint.rgb * (input.tint.w * visibility) * power, 0.0);
			}
			ENDHLSL
		}
		Pass
		{
			Name "MainFlare"
			Tags { "LightMode"="UniversalForward" }
			Blend One One
			ZWrite Off
			ZTest Off
			Cull Off

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex vert
			#pragma fragment frag

			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpSpace.hlsl"

			TEXTURE2D(_FlareTex); SAMPLER(sampler_FlareTex);

			float4 _FlareProps;
			float4 _FlareShape;

			struct Attributes
			{
				float4 positionOS : POSITION;
				float2 uv         : TEXCOORD0;
			};

			struct Varyings
			{
				float4 positionCS : SV_POSITION;
				float2 uv         : TEXCOORD0;
				float4 tint       : TEXCOORD1;
				float3 occlPos    : TEXCOORD2;
			};

			half DepthVisible(float3 positionWS)
			{
				float4 clip = TransformWorldToHClip(positionWS);
				float4 screen = ComputeScreenPos(clip);
				float2 uv = screen.xy / max(screen.w, 1e-5);
				float sceneDepth = BTSpaceLinearEyeDepth(SampleSceneDepth(uv));
				if (sceneDepth <= 0.0)
					return 1.0;
				return (-TransformWorldToView(positionWS).z) <= sceneDepth ? 1.0 : 0.0;
			}

			half FlareShape(float4 shape)
			{
				float3 forward = normalize(TransformObjectToWorldDir(float3(0.0, 0.0, 1.0)));
				float3 toCamera = normalize(GetCameraPositionWS() - TransformObjectToWorld(float3(0.0, 0.0, 0.0)));
				float d = saturate((dot(forward, -toCamera) - shape.z) / max(shape.y - shape.z, 1e-5));
				d = (3.0 - 2.0 * d) * d * d;
				return shape.x > 0.5 ? d : 1.0;
			}

			Varyings vert(Attributes input)
			{
				Varyings output = (Varyings)0;
				float3 worldPos = TransformObjectToWorld(float3(0.0, 0.0, 0.0));
				float4 sunClip = TransformWorldToHClip(worldPos);
				float3 ndc = sunClip.xyz / max(sunClip.w, 1e-5);

				float dist = distance(GetCameraPositionWS(), worldPos);
				float size = min(1.0, 0.00133333332 * dist);
				size = 1.0 - size;
				size = size * size;
				float scale = (size * size * size) * 3.5 + 0.5;

				float2 quad = float2(input.uv.x * 2.0 - 1.0, (input.uv.y * 2.0 - 1.0) * scale * 0.05);
				output.positionCS = float4(ndc.xy + quad, ndc.z, 1.0);
				output.uv = input.uv;

				output.occlPos = worldPos + normalize(TransformObjectToWorldDir(float3(0.0, 0.0, 1.0))) * 0.05;
				float shape = FlareShape(_FlareShape);
				float3 tint = float3(0.2, 1.0, 0.01) * _FlareProps.w * 0.25 * shape * step(max(abs(ndc.x), abs(ndc.y)), 1.0);
				output.tint = float4(tint, _FlareProps.w);
				return output;
			}

			half4 frag(Varyings input) : SV_Target
			{
				half tex = SAMPLE_TEXTURE2D(_FlareTex, sampler_FlareTex, input.uv).r * 0.2;
				half visibility = DepthVisible(input.occlPos);
				return half4(input.tint.rgb * (input.tint.w * visibility) * tex, 0.0);
			}
			ENDHLSL
		}
	}
}
