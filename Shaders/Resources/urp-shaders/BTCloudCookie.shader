// Retail BTSunlight cloud-shadow cookie pre-pass (bt-deferredshading.shader:1421-1428).
// Remaps envTxrLght_sunspots_msk alpha at mip _BT_CloudSoftness through retail's exact
// smoothstep(_BT_CloudCover - 0.25, _BT_CloudCover + 0.25, alpha) and _BT_CloudOpacity
// into RGB so URP's native directional light cookie applies identical sweeping cloud shadows.
Shader "Hidden/BT-CloudCookie"
{
    Properties
    {
        _MainTex ("Source Cookie", 2D) = "white" {}
    }
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" }
        Pass
        {
            Name "BTCloudCookie"
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            TEXTURE2D(_MainTex);
            SAMPLER(sampler_MainTex);

            float _BT_CloudCover;
            float _BT_CloudOpacity;
            float _BT_CloudSoftness;

            struct Attributes
            {
                float4 positionOS : POSITION;
                float2 uv         : TEXCOORD0;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv         : TEXCOORD0;
            };

            Varyings Vert(Attributes input)
            {
                Varyings o;
                o.positionCS = TransformObjectToHClip(input.positionOS.xyz);
                o.uv = input.uv;
                return o;
            }

            half4 Frag(Varyings input) : SV_Target
            {
                float c = SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, input.uv, _BT_CloudSoftness).a;
                float t = saturate((c - (_BT_CloudCover - 0.25)) * 2.0);
                float s = t * t * (3.0 - 2.0 * t);
                float atten = saturate(1.0 + _BT_CloudOpacity * (s - 1.0));
                return half4(atten, atten, atten, 1.0);
            }
            ENDHLSL
        }
    }
    Fallback Off
}
