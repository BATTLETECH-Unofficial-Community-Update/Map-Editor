// UCU Map Kit: the Terrain Types view's drape (TerrainTypesView.cs). Unlit, alpha-blended, drawn over the ground whatever its
// depth: the terrain renders at a coarser LOD than its heights (heightmapPixelError), so a depth-tested drape just above the
// sampled heights is hidden wherever the rendered ground sits higher. URP HLSL, one pass, the same properties as the
// built-in version; TerrainTypesView draws it with Material.SetPass + Graphics.DrawMeshNow in the Scene view.
Shader "Hidden/UCU Map Kit/Terrain Types"
{
    Properties { _MainTex ("Cell types", 2D) = "white" {} }
    SubShader
    {
        Tags { "Queue" = "Overlay" "RenderType" = "Transparent" "RenderPipeline" = "UniversalPipeline" }
        Pass
        {
            ZTest Always
            ZWrite Off
            Cull Off
            Blend SrcAlpha OneMinusSrcAlpha
            HLSLPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            TEXTURE2D(_MainTex);
            SAMPLER(sampler_MainTex);
            struct Attributes { float4 positionOS : POSITION; float2 uv : TEXCOORD0; };
            struct Varyings { float4 positionHCS : SV_POSITION; float2 uv : TEXCOORD0; };
            Varyings vert (Attributes v)
            {
                Varyings o;
                o.positionHCS = TransformObjectToHClip(v.positionOS.xyz);
                o.uv = v.uv;
                return o;
            }
            half4 frag (Varyings i) : SV_Target
            {
                return SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, i.uv);
            }
            ENDHLSL
        }
    }
}
