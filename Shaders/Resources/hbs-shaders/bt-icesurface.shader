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
			// Retail draws the ice LightMode=Deferred, textured by world position. UCU's forward version sampled the plane's mesh UVs, which stretched
			// one texel neighbourhood over a whole lake, and took no decals.
			Name "UniversalGBuffer"
			Tags { "LightMode"="UniversalGBuffer" }
			ZWrite On
			Cull Back

			HLSLPROGRAM
			#pragma target 4.5
			#pragma vertex BTVertex
			#pragma fragment frag
			#pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
			#pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
			#pragma multi_compile_fragment _ _RENDER_PASS_ENABLED
			#pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
			#include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutputFormat.hlsl"
			#pragma multi_compile_instancing
			#define BT_RETAIL_G3_NO_OCCLUSION
			#include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

			TEXTURE2D(_NormalTex); SAMPLER(sampler_NormalTex);
			TEXTURE2D(_MaskTex); SAMPLER(sampler_MaskTex);
			TEXTURE2D(_SnowTex); SAMPLER(sampler_SnowTex);
			TEXTURE2D(_SnowNormalTex); SAMPLER(sampler_SnowNormalTex);
			TEXTURE2D(_SmoothnessTex); SAMPLER(sampler_SmoothnessTex);
			float4 _Color;

			// Retail ps_9f5fdce3f958658d. Its o1.y = 1 - mask scales BT-Ice9, the glow drawn over this surface; BTGBufferRetailView hands it on from G1.g.
			GBufferFragOutput frag(BTVaryings input)
			{
				UNITY_SETUP_INSTANCE_ID(input);
				float2 uv = input.positionWS.xz * 0.01;
				half4 snow = SAMPLE_TEXTURE2D(_SnowTex, sampler_SnowTex, uv);
				half mask = SAMPLE_TEXTURE2D(_MaskTex, sampler_MaskTex, uv * 0.5).r;

				SurfaceData s = (SurfaceData)0;
				s.albedo = lerp(_Color.rgb, snow.rgb, mask);
				s.alpha = 1;
				s.smoothness = lerp(SAMPLE_TEXTURE2D(_SmoothnessTex, sampler_SmoothnessTex, uv).r, snow.a, mask);
				s.occlusion = 1;
				half3 ice = BTUnpackNormal(SAMPLE_TEXTURE2D(_NormalTex, sampler_NormalTex, uv), 1);
				half3 snowN = BTUnpackNormal(SAMPLE_TEXTURE2D(_SnowNormalTex, sampler_SnowNormalTex, uv), 1);
				s.normalTS = normalize(lerp(ice, snowN, mask));
				GBufferFragOutput o = BTGBufferFragment(input, s, BTTransformNormal(s.normalTS, input.normalWS, input.tangentWS));
				o.gBuffer1.g = 1 - mask;
				return o;
			}
			ENDHLSL
		}
	}
}
