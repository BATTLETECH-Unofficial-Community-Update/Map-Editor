// u7-deferred-reflections-1: retail's BiRP deferred reflection pass (Hidden/BT-DeferredReflections, GraphicsSettings m_DeferredReflections
// mode 2 in retail globalgamemanagers) for URP Deferred+, driven by BTDeferredReflectionsFeature after URP's G-buffer and BT's G-buffer
// decals, before Deferred+ lighting and BT Deferred Lights (retail: BeforeReflections decals, reflections, lights).
// Pass 0 = retail pass 0: one draw per probe (default reflection first, then visible probes), retail's program body
// (BTDeferredReflectionsBody.hlsl) into _BT_CameraReflectionsTexture (retail _CameraReflectionsTexture, cleared to 0).
// Pass 1 = retail pass 1 (bt-deferredreflections.shader:14839-14851, HDR program ps_76e5e517 :14929-14935): the reflections texture over the
// lighting buffer with Blend SrcAlpha OneMinusSrcAlpha, ColorMask RGB.
// Pass 2 = retail pass 0 for Camera_Portrait (u7-portrait-refl-1): retail's _PORTRAITCAM programs on portrait-class pixels.
// Pass 3 = retail pass 0 on the combat camera (u7-drefl-combat-2): retail's combat programs (BTDeferredReflectionsCombat.hlsl).
Shader "Hidden/BT-DeferredReflections-URP"
{
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" }

        HLSLINCLUDE
        #pragma target 4.5
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
        #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferCommon.hlsl"
        #define BT_URP_CLASS_BITS_ONLY
        #include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"

        struct Attributes
        {
            uint vertexID : SV_VertexID;
            UNITY_VERTEX_INPUT_INSTANCE_ID
        };

        struct Varyings
        {
            float4 positionCS : SV_POSITION;
            UNITY_VERTEX_OUTPUT_STEREO
        };

        Varyings Vert(Attributes input)
        {
            Varyings o;
            UNITY_SETUP_INSTANCE_ID(input);
            UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
            o.positionCS = GetFullScreenTriangleVertexPosition(input.vertexID);
            return o;
        }
        ENDHLSL

        Pass
        {
            Name "BTDeferredReflectionsProbe"
            // Retail pass 0 is Blend [_SrcBlend] [_DstBlend] with engine-set factors (unknown here). Its programs write alpha 1, or
            // (0,0,0,0) for the _SPACE ring id in every draw, so One Zero and SrcAlpha OneMinusSrcAlpha give the same texture; this pass uses
            // the latter so a discarded or alpha-0 pixel keeps the earlier draw (final.md section 1).
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment FragProbe
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
            #pragma multi_compile_fragment _ _SPACE

            #include "Packages/com.ucu.mapkit/Shaders/URP/BTDeferredReflectionsBody.hlsl"

            TEXTURE2D_X(_BT_GBuffer0);
            TEXTURE2D_X(_BT_GBuffer1);
            TEXTURE2D_X(_BT_GBuffer2);
            TEXTURE2D_X(_BT_DepthTex);
            TEXTURE2D_X(_BT_ReflLightingTex);
            TEXTURECUBE(_BT_ReflCube);
            SAMPLER(sampler_BT_ReflCube);
            float4 _BT_ReflDecode;    // unity_SpecCube0_HDR (not named <tex>_HDR, which Unity fills from the texture itself)
            float4 _BT_ReflProbePosition;
            float4 _BT_ReflBoxMin;    // xyz unity_SpecCube0_BoxMin, w blend distance (unity_SpecCube1_ProbePosition.w)
            float4 _BT_ReflBoxMax;    // xyz unity_SpecCube0_BoxMax

            float4 FragProbe(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
                int2 coord = int2(input.positionCS.xy);
                float rawDepth = LOAD_TEXTURE2D_X(_BT_DepthTex, coord).r;
                float2 uv = GetNormalizedScreenSpaceUV(input.positionCS);
                float3 P = ComputeWorldSpacePosition(uv, rawDepth, UNITY_MATRIX_I_VP);

                BTReflProbe probe;
                probe.hdr = _BT_ReflDecode;
                probe.probePosition = _BT_ReflProbePosition;
                probe.boxMin = _BT_ReflBoxMin.xyz;
                probe.boxMax = _BT_ReflBoxMax.xyz;
                probe.blendDistance = _BT_ReflBoxMin.w;
                // The engine's probe draw is volume-bounded (U6 measured, attrib-1 section 18.3): only a surface inside the box widened by
                // the blend distance is written; a box covering a surface only on screen leaves it as it was. The default draw's box is
                // unbounded (+-1e30), so it writes every pixel.
                if (!BTReflInsideWidenedBox(P, probe.boxMin - probe.blendDistance, probe.boxMax + probe.blendDistance))
                    discard;

                half4 g0 = LOAD_TEXTURE2D_X(_BT_GBuffer0, coord);
                half4 g1 = LOAD_TEXTURE2D_X(_BT_GBuffer1, coord);
                half4 g2 = LOAD_TEXTURE2D_X(_BT_GBuffer2, coord);
                float3 G3 = LOAD_TEXTURE2D_X(_BT_ReflLightingTex, coord).rgb;
                uint flags = UnpackGBufferMaterialFlags(g0.a);
                // URP metallic workflow: G1.r = reflectivity = 0.04 + 0.96 * metallic (GBufferOutput.hlsl PackGBuffersBRDFData), G1.a =
                // occlusion, G2.a = smoothness. A specular-setup material carries specular colour there; it is read as metallic 0.
                float metallic = (flags & kMaterialFlagSpecularSetup) != 0 ? 0.0 : saturate((g1.r - 0.04) / 0.96);
                // Retail's G2.w: 1/3 (rings and hair) takes no environment reflection, 2/3 (skin) its own dielectric lobe.
                uint surface = flags & BT_GBUFFER_CLASS_HIGH;
                float materialId = surface == BT_GBUFFER_CLASS_RING || surface == BT_GBUFFER_CLASS_HAIR ? 0.333333343
                    : surface == BT_GBUFFER_CLASS_SKIN ? 0.666666687 : (flags & BT_GBUFFER_CLASS_CHARACTER) != 0 ? 1.0 : 0.0;
                float3 N = normalize(UnpackGBufferNormal(g2.rgb));
                float lin01 = Linear01Depth(rawDepth, _ZBufferParams);
                return BTRetailDeferredReflection(P, lin01, N, _WorldSpaceCameraPos.xyz, g0.rgb, g1.a, metallic, g2.a, materialId, G3,
                    TEXTURECUBE_ARGS(_BT_ReflCube, sampler_BT_ReflCube), probe);
            }
            ENDHLSL
        }

        Pass
        {
            Name "BTDeferredReflectionsComposite"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest Always
            Cull Off
            ColorMask RGB

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment FragComposite
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT

            TEXTURE2D_X(_BT_CameraReflectionsTexture);
            TEXTURE2D_X(_BT_DepthTex);
            TEXTURE2D_X(_BT_GBuffer0);
            TEXTURE2D_X(_BT_GBuffer1);
            TEXTURE2D_X(_BT_GBuffer2);
            TEXTURE2D_X(_BT_ReflLightingTex);
            TEXTURE2D(_BT_RtReflTex);
            float _BT_RtReflOn;

            float4 FragComposite(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
                int2 coord = int2(input.positionCS.xy);
                float4 refl = LOAD_TEXTURE2D_X(_BT_CameraReflectionsTexture, coord);
                if (_BT_RtReflOn > 0.5 && refl.a > 0.001)
                {
                    float4 rt = LOAD_TEXTURE2D(_BT_RtReflTex, coord);
                    if (rt.a > 0.001)
                    {
                        float rawDepth = LOAD_TEXTURE2D_X(_BT_DepthTex, coord).r;
                        if (abs(rawDepth - UNITY_RAW_FAR_CLIP_VALUE) > 1e-6)
                        {
                            half4 g0 = LOAD_TEXTURE2D_X(_BT_GBuffer0, coord);
                            half4 g1 = LOAD_TEXTURE2D_X(_BT_GBuffer1, coord);
                            half4 g2 = LOAD_TEXTURE2D_X(_BT_GBuffer2, coord);
                            float3 G3 = LOAD_TEXTURE2D_X(_BT_ReflLightingTex, coord).rgb;
                            uint flags = UnpackGBufferMaterialFlags(g0.a);
                            if ((flags & BT_GBUFFER_CLASS_HIGH) == BT_GBUFFER_CLASS_HAIR) return refl;   // UCU #100: no environment reflection on hair
                            float metallic = (flags & kMaterialFlagSpecularSetup) != 0 ? 0.0 : saturate((g1.r - 0.04) / 0.96);
                            float smoothness = g2.a;
                            float occ = g1.a;
                            float3 N = normalize(UnpackGBufferNormal(g2.rgb));
                            float2 uv = GetNormalizedScreenSpaceUV(input.positionCS);
                            float3 P = ComputeWorldSpacePosition(uv, rawDepth, UNITY_MATRIX_I_VP);
                            float3 V = normalize(_WorldSpaceCameraPos.xyz - P);
                            float NdotV = saturate(dot(N, V));
                            float perceptualRoughness = 1.0 - smoothness;
                            float roughness = perceptualRoughness * perceptualRoughness;
                            float surfaceReduction = 1.0 / (roughness * roughness + 1.0);
                            float3 F0 = (flags & kMaterialFlagSpecularSetup) != 0 ? g1.rgb : lerp(float3(0.04, 0.04, 0.04), g0.rgb, metallic);
                            float3 grazing = saturate(smoothness + max(F0.r, max(F0.g, F0.b))).xxx;
                            float3 fresnel = F0 + (grazing - F0) * pow(1.0 - NdotV, 5.0);
                            float smoothFade = smoothstep(0.25, 0.50, smoothness) * smoothness;
                            float3 rtSpec = rt.rgb * fresnel * surfaceReduction * occ;
                            float fMax = saturate(max(fresnel.r, max(fresnel.g, fresnel.b)));
                            float3 replaced = max(refl.rgb - refl.rgb * (0.35 * fMax), 0.0) + rtSpec;
                            refl.rgb = lerp(refl.rgb, replaced, saturate(rt.a) * smoothFade);
                        }
                    }
                }
                return refl;
            }
            ENDHLSL
        }

        Pass
        {
            // u7-portrait-refl-1: retail pass 0 under _BT_SIM_GAME + _PORTRAITCAM, for Camera_Portrait only (BTDeferredReflectionsFeature
            // portrait mode). Same draws, blend and volume-bounded coverage as BTDeferredReflectionsProbe; the program is retail's portrait one:
            // ps_6fc79c276050b53a (bt-deferredreflections.shader:9126-9244, dispatch :14604) and with _SPACE ps_5e917d5498c19dec (:12559-12682,
            // dispatch :14760), verbatim. They are the room programs plus one line, the probe sample x3 (:9211, :12649), and the _SPACE one orders
            // its grazing term differently. Only portrait-class pixels (BTPortraitGBufferOutput) are written; retail's G-buffer is rebuilt from URP's slots as
            // BTDeferredLights.shader BTPortraitLights rebuilds it for the portrait light programs.
            Name "BTDeferredReflectionsProbePortrait"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment FragProbePortrait
            #pragma multi_compile_fragment _ _SPACE

            #include "Packages/com.ucu.mapkit/Shaders/URP/BTDeferredReflectionsBody.hlsl"

            TEXTURE2D_X(_BT_GBuffer0);
            TEXTURE2D_X(_BT_GBuffer1);
            TEXTURE2D_X(_BT_GBuffer2);
            TEXTURE2D_X(_BT_DepthTex);
            TEXTURE2D_X(_BT_ReflLightingTex);
            TEXTURECUBE(_BT_ReflCube);
            SAMPLER(sampler_BT_ReflCube);
            float4 _BT_ReflDecode;    // unity_SpecCube0_HDR
            float4 _BT_ReflProbePosition;
            float4 _BT_ReflBoxMin;    // xyz unity_SpecCube0_BoxMin, w blend distance (unity_SpecCube1_ProbePosition.w)
            float4 _BT_ReflBoxMax;    // xyz unity_SpecCube0_BoxMax

            #define cmp -

            void BTPortraitReflectionLegacy(float4 v1, float3 v2, float4 BT_G0, float4 BT_G1, float4 BT_G2, float4 BT_G3, float4 BT_DEPTH,
                TEXTURECUBE_PARAM(BT_SpecCube0, samplerBT_SpecCube0), float4 BT_SpecCube0_HDR, float4 BT_SpecCube0_ProbePosition,
                float4 BT_SpecCube0_BoxMin, float4 BT_SpecCube0_BoxMax, float4 BT_SpecCube1_ProbePosition, inout float4 o0)
            {
// BEGIN retail body (U6 bt-deferredreflections.shader ps_6fc79c276050b53a_impl, lines 9132-9243; no _SPACE)
  float4 r0,r1,r2,r3,r4,r5,r6,r7,r8,r9;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.x = _ProjectionParams.z / v2.z;
  r0.xyz = v2.xyz * r0.xxx;
  r1.xy = v1.xy / v1.ww;
  r2.xyzw = BT_DEPTH.xyzw;
  r0.w = _ZBufferParams.x * r2.x + _ZBufferParams.y;
  r0.w = 1 / r0.w;
  r0.xyz = r0.xyz * r0.www;
  r2.xyz = float3(unity_CameraToWorld[0][1], unity_CameraToWorld[1][1], unity_CameraToWorld[2][1]) * r0.yyy;
  r2.xyz = float3(unity_CameraToWorld[0][0], unity_CameraToWorld[1][0], unity_CameraToWorld[2][0]) * r0.xxx + r2.xyz;
  r0.xyz = float3(unity_CameraToWorld[0][2], unity_CameraToWorld[1][2], unity_CameraToWorld[2][2]) * r0.zzz + r2.xyz;
  r0.xyz = float3(unity_CameraToWorld[0][3], unity_CameraToWorld[1][3], unity_CameraToWorld[2][3]) + r0.xyz;
  r2.xyzw = BT_G2.xyzw;
  r2.xyz = r2.xyz * float3(2,2,2) + float3(-1,-1,-1);
  r1.z = dot(r2.xyz, r2.xyz);
  r1.z = rsqrt(r1.z);
  r2.xyz = r2.xyz * r1.zzz;
  r3.xyz = -_WorldSpaceCameraPos.xyz + r0.xyz;
  r1.z = dot(r3.xyz, r3.xyz);
  r1.z = rsqrt(r1.z);
  r3.xyz = r3.xyz * r1.zzz;
  r1.z = dot(r3.xyz, r2.xyz);
  r1.z = r1.z + r1.z;
  r4.xyz = r2.xyz * -r1.zzz + r3.xyz;
  r1.z = cmp(0 < BT_SpecCube0_ProbePosition.w);
  [branch] if (r1.z != 0) {
    r5.xyz = -BT_SpecCube1_ProbePosition.www + BT_SpecCube0_BoxMin.xyz;
    r6.xyz = BT_SpecCube1_ProbePosition.www + BT_SpecCube0_BoxMax.xyz;
    r1.z = dot(r4.xyz, r4.xyz);
    r1.z = rsqrt(r1.z);
    r7.xyz = r4.xyz * r1.zzz;
    r6.xyz = r6.xyz + -r0.xyz;
    r6.xyz = r6.xyz / r7.xyz;
    r5.xyz = r5.xyz + -r0.xyz;
    r5.xyz = r5.xyz / r7.xyz;
    r8.xyz = cmp(float3(0,0,0) < r7.xyz);
    r5.xyz = r8.xyz ? r6.xyz : r5.xyz;
    r1.z = min(r5.x, r5.y);
    r1.z = min(r1.z, r5.z);
    r5.xyz = -BT_SpecCube0_ProbePosition.xyz + r0.xyz;
    r4.xyz = r7.xyz * r1.zzz + r5.xyz;
  }
  r5.xyzw = BT_G3.xyzw;
  r0.w = cmp(0.999000013 < r0.w);
  [branch] if (r0.w != 0) {
    o0.xyz = r5.xyz;
    o0.w = 1;
    return;
  }
  r6.xyzw = BT_G0.xyzw;
  r1.xyzw = BT_G1.xyzw;
  r0.w = cmp(r2.w == 0.666666687);
  r7.xyz = float3(0.980400026,0.980400026,0.980400026) * r6.xyz;
  r8.xyzw = float4(-0.0399999991,-0.0399999991,-0.0399999991,-0.25) + r6.xyzw;
  r9.yzw = r1.xxx * r8.xyz + float3(0.0399999991,0.0399999991,0.0399999991);
  r9.x = -r1.x * 0.959999979 + 0.959999979;
  r1.xyw = r9.xxx * r6.xyz;
  r1.xyw = r0.www ? r7.xyz : r1.xyw;
  r7.xyzw = r0.wwww ? float4(0.980400026,0.0195999984,0.0195999984,0.0195999984) : r9.xyzw;
  r0.w = 1 + -r1.z;
  r3.w = saturate(r8.w + r8.w);
  r4.w = r3.w * -2 + 3;
  r3.w = r3.w * r3.w;
  r3.w = r4.w * r3.w;
  r4.w = -r0.w * 0.699999988 + 1.70000005;
  r4.w = r4.w * r0.w;
  r4.w = 6 * r4.w;
  r4.xyzw = SAMPLE_TEXTURECUBE_LOD(BT_SpecCube0, samplerBT_SpecCube0, r4.xyz, r4.w).xyzw;
  r4.w = -1 + r4.w;
  r4.w = BT_SpecCube0_HDR.w * r4.w + 1;
  r4.w = log2(r4.w);
  r4.w = BT_SpecCube0_HDR.y * r4.w;
  r4.w = exp2(r4.w);
  r4.w = BT_SpecCube0_HDR.x * r4.w;
  r4.xyz = r4.www * r4.xyz;
  r4.xyz = r4.xyz * r3.www;
  r4.xyz = float3(3,3,3) * r4.xyz;
  r3.w = cmp(0 < r2.w);
  r2.w = cmp(r2.w < 0.5);
  r2.w = r2.w ? r3.w : 0;
  r4.xyz = r2.www ? float3(0,0,0) : r4.xyz;
  r2.x = saturate(dot(r2.xyz, -r3.xyz));
  r0.w = r0.w * r0.w;
  r0.w = r0.w * r0.w + 1;
  r0.w = 1 / r0.w;
  r1.z = -r7.x + r1.z;
  r1.z = saturate(1 + r1.z);
  r2.yzw = r0.www * r4.xyz;
  r0.w = 1 + -r2.x;
  r2.x = r0.w * r0.w;
  r2.x = r2.x * r2.x;
  r0.w = r2.x * r0.w;
  r3.xyz = r1.zzz + -r7.yzw;
  r3.xyz = r0.www * r3.xyz + r7.yzw;
  r4.xyz = -BT_SpecCube0_BoxMax.xyz + r0.xyz;
  r0.xyz = BT_SpecCube0_BoxMin.xyz + -r0.xyz;
  r0.xyz = max(r4.xyz, r0.xyz);
  r0.xyz = max(float3(0,0,0), r0.xyz);
  r0.x = dot(r0.xyz, r0.xyz);
  r0.x = sqrt(r0.x);
  r0.x = r0.x / BT_SpecCube1_ProbePosition.w;
  r0.x = saturate(1 + -r0.x);
  r0.yzw = r5.xyz * r1.xyw;
  r0.yzw = r0.yzw * r6.www;
  r0.yzw = r2.yzw * r3.xyz + r0.yzw;
  r0.xyz = r0.yzw * r0.xxx;
  o0.xyz = max(float3(0,0,0), r0.xyz);
  o0.w = 1;
  return;
// END retail body
            }

            void BTPortraitReflectionSpaceLegacy(float4 v1, float3 v2, float4 BT_G0, float4 BT_G1, float4 BT_G2, float4 BT_G3, float4 BT_DEPTH,
                TEXTURECUBE_PARAM(BT_SpecCube0, samplerBT_SpecCube0), float4 BT_SpecCube0_HDR, float4 BT_SpecCube0_ProbePosition,
                float4 BT_SpecCube0_BoxMin, float4 BT_SpecCube0_BoxMax, float4 BT_SpecCube1_ProbePosition, inout float4 o0)
            {
// BEGIN retail body (U6 bt-deferredreflections.shader ps_5e917d5498c19dec_impl, lines 12565-12681; _SPACE)
  float4 r0,r1,r2,r3,r4,r5,r6,r7,r8,r9;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.x = _ProjectionParams.z / v2.z;
  r0.xyz = v2.xyz * r0.xxx;
  r1.xy = v1.xy / v1.ww;
  r2.xyzw = BT_DEPTH.xyzw;
  r0.w = _ZBufferParams.x * r2.x + _ZBufferParams.y;
  r0.w = 1 / r0.w;
  r0.xyz = r0.xyz * r0.www;
  r2.xyz = float3(unity_CameraToWorld[0][1], unity_CameraToWorld[1][1], unity_CameraToWorld[2][1]) * r0.yyy;
  r2.xyz = float3(unity_CameraToWorld[0][0], unity_CameraToWorld[1][0], unity_CameraToWorld[2][0]) * r0.xxx + r2.xyz;
  r0.xyz = float3(unity_CameraToWorld[0][2], unity_CameraToWorld[1][2], unity_CameraToWorld[2][2]) * r0.zzz + r2.xyz;
  r0.xyz = float3(unity_CameraToWorld[0][3], unity_CameraToWorld[1][3], unity_CameraToWorld[2][3]) + r0.xyz;
  r2.xyzw = BT_G2.xyzw;
  r2.xyz = r2.xyz * float3(2,2,2) + float3(-1,-1,-1);
  r1.z = dot(r2.xyz, r2.xyz);
  r1.z = rsqrt(r1.z);
  r2.xyz = r2.xyz * r1.zzz;
  r3.xyz = -_WorldSpaceCameraPos.xyz + r0.xyz;
  r1.z = dot(r3.xyz, r3.xyz);
  r1.z = rsqrt(r1.z);
  r3.xyz = r3.xyz * r1.zzz;
  r1.z = dot(r3.xyz, r2.xyz);
  r1.z = r1.z + r1.z;
  r4.xyz = r2.xyz * -r1.zzz + r3.xyz;
  r1.z = cmp(0 < BT_SpecCube0_ProbePosition.w);
  [branch] if (r1.z != 0) {
    r5.xyz = -BT_SpecCube1_ProbePosition.www + BT_SpecCube0_BoxMin.xyz;
    r6.xyz = BT_SpecCube1_ProbePosition.www + BT_SpecCube0_BoxMax.xyz;
    r1.z = dot(r4.xyz, r4.xyz);
    r1.z = rsqrt(r1.z);
    r7.xyz = r4.xyz * r1.zzz;
    r6.xyz = r6.xyz + -r0.xyz;
    r6.xyz = r6.xyz / r7.xyz;
    r5.xyz = r5.xyz + -r0.xyz;
    r5.xyz = r5.xyz / r7.xyz;
    r8.xyz = cmp(float3(0,0,0) < r7.xyz);
    r5.xyz = r8.xyz ? r6.xyz : r5.xyz;
    r1.z = min(r5.x, r5.y);
    r1.z = min(r1.z, r5.z);
    r5.xyz = -BT_SpecCube0_ProbePosition.xyz + r0.xyz;
    r4.xyz = r7.xyz * r1.zzz + r5.xyz;
  }
  r1.z = cmp(r2.w == 0.333333343);
  [branch] if (r1.z != 0) {
    o0.xyzw = float4(0,0,0,0);
    return;
  }
  r5.xyzw = BT_G3.xyzw;
  r0.w = cmp(0.999000013 < r0.w);
  [branch] if (r0.w != 0) {
    o0.xyz = r5.xyz;
    o0.w = 1;
    return;
  }
  r6.xyzw = BT_G0.xyzw;
  r1.xyzw = BT_G1.xyzw;
  r0.w = cmp(r2.w == 0.666666687);
  r7.xyz = float3(0.980400026,0.980400026,0.980400026) * r6.xyz;
  r8.xyzw = float4(-0.0399999991,-0.0399999991,-0.0399999991,-0.25) + r6.xyzw;
  r9.yzw = r1.xxx * r8.xyz + float3(0.0399999991,0.0399999991,0.0399999991);
  r9.x = -r1.x * 0.959999979 + 0.959999979;
  r1.xyw = r9.xxx * r6.xyz;
  r1.xyw = r0.www ? r7.xyz : r1.xyw;
  r7.xyzw = r0.wwww ? float4(0.980400026,0.0195999984,0.0195999984,0.0195999984) : r9.xyzw;
  r0.w = 1 + -r1.z;
  r3.w = saturate(r8.w + r8.w);
  r4.w = r3.w * -2 + 3;
  r3.w = r3.w * r3.w;
  r3.w = r4.w * r3.w;
  r4.w = -r0.w * 0.699999988 + 1.70000005;
  r4.w = r4.w * r0.w;
  r4.w = 6 * r4.w;
  r4.xyzw = SAMPLE_TEXTURECUBE_LOD(BT_SpecCube0, samplerBT_SpecCube0, r4.xyz, r4.w).xyzw;
  r4.w = -1 + r4.w;
  r4.w = BT_SpecCube0_HDR.w * r4.w + 1;
  r4.w = log2(r4.w);
  r4.w = BT_SpecCube0_HDR.y * r4.w;
  r4.w = exp2(r4.w);
  r4.w = BT_SpecCube0_HDR.x * r4.w;
  r4.xyz = r4.www * r4.xyz;
  r4.xyz = r4.xyz * r3.www;
  r4.xyz = float3(3,3,3) * r4.xyz;
  r3.w = cmp(0 < r2.w);
  r2.w = cmp(r2.w < 0.5);
  r2.w = r2.w ? r3.w : 0;
  r4.xyz = r2.www ? float3(0,0,0) : r4.xyz;
  r2.x = saturate(dot(r2.xyz, -r3.xyz));
  r0.w = r0.w * r0.w;
  r0.w = r0.w * r0.w + 1;
  r0.w = 1 / r0.w;
  r2.y = 1 + -r7.x;
  r1.z = saturate(r2.y + r1.z);
  r2.yzw = r0.www * r4.xyz;
  r0.w = 1 + -r2.x;
  r2.x = r0.w * r0.w;
  r2.x = r2.x * r2.x;
  r0.w = r2.x * r0.w;
  r3.xyz = r1.zzz + -r7.yzw;
  r3.xyz = r0.www * r3.xyz + r7.yzw;
  r4.xyz = -BT_SpecCube0_BoxMax.xyz + r0.xyz;
  r0.xyz = BT_SpecCube0_BoxMin.xyz + -r0.xyz;
  r0.xyz = max(r4.xyz, r0.xyz);
  r0.xyz = max(float3(0,0,0), r0.xyz);
  r0.x = dot(r0.xyz, r0.xyz);
  r0.x = sqrt(r0.x);
  r0.x = r0.x / BT_SpecCube1_ProbePosition.w;
  r0.x = saturate(1 + -r0.x);
  r0.yzw = r5.xyz * r1.xyw;
  r0.yzw = r0.yzw * r6.www;
  r0.yzw = r2.yzw * r3.xyz + r0.yzw;
  r0.xyz = r0.yzw * r0.xxx;
  o0.xyz = max(float3(0,0,0), r0.xyz);
  o0.w = 1;
  return;
// END retail body
            }

            #undef cmp

            float4 FragProbePortrait(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
                int2 coord = int2(input.positionCS.xy);
                half4 g0 = LOAD_TEXTURE2D_X(_BT_GBuffer0, coord);
                uint flags = UnpackGBufferMaterialFlags(g0.a);
                if ((flags & BT_GBUFFER_CLASS_IRRADIANCE) != BT_GBUFFER_CLASS_PORTRAIT)
                    discard;                                                    // not a portrait surface: keeps the earlier draw
                float rawDepth = LOAD_TEXTURE2D_X(_BT_DepthTex, coord).r;
                float2 uv = GetNormalizedScreenSpaceUV(input.positionCS);
                float3 P = ComputeWorldSpacePosition(uv, rawDepth, UNITY_MATRIX_I_VP);
                // The engine's probe draw is volume-bounded, as in BTDeferredReflectionsProbe (default draw: unbounded box).
                if (!BTReflInsideWidenedBox(P, _BT_ReflBoxMin.xyz - _BT_ReflBoxMin.w, _BT_ReflBoxMax.xyz + _BT_ReflBoxMin.w))
                    discard;
                half4 g1 = LOAD_TEXTURE2D_X(_BT_GBuffer1, coord);
                half4 g2 = LOAD_TEXTURE2D_X(_BT_GBuffer2, coord);
                static const float kRetailId[4] = { 0.0, 1.0 / 3.0, 2.0 / 3.0, 1.0 };   // as BTPortraitLights
                float4 BT_G0 = float4(g0.rgb, g2.a);                                     // albedo, occlusion
                float4 BT_G1 = g1;                                                        // unchanged
                float4 BT_G2 = float4(g2.xyz * 0.5 + 0.5, kRetailId[(flags >> 4) & 3u]);  // retail's unorm normal, material id
                float4 BT_G3 = LOAD_TEXTURE2D_X(_BT_ReflLightingTex, coord);             // emission/ambient before lighting (portrait: 0)
                float4 BT_DEPTH = rawDepth.xxxx;
                float4 v1 = float4(uv, 0.0, 1.0);                                        // retail: r1.xy = v1.xy / v1.w, the screen uv
                float3 v2 = mul(unity_WorldToCamera, float4(P, 1.0)).xyz;                // retail: the view ray in z-forward camera space
                float4 o0 = 0.0;
            #if defined(_SPACE)
                BTPortraitReflectionSpaceLegacy(v1, v2, BT_G0, BT_G1, BT_G2, BT_G3, BT_DEPTH, TEXTURECUBE_ARGS(_BT_ReflCube, sampler_BT_ReflCube),
                    _BT_ReflDecode, _BT_ReflProbePosition, float4(_BT_ReflBoxMin.xyz, 0.0), _BT_ReflBoxMax, float4(0.0, 0.0, 0.0, _BT_ReflBoxMin.w), o0);
            #else
                BTPortraitReflectionLegacy(v1, v2, BT_G0, BT_G1, BT_G2, BT_G3, BT_DEPTH, TEXTURECUBE_ARGS(_BT_ReflCube, sampler_BT_ReflCube),
                    _BT_ReflDecode, _BT_ReflProbePosition, float4(_BT_ReflBoxMin.xyz, 0.0), _BT_ReflBoxMax, float4(0.0, 0.0, 0.0, _BT_ReflBoxMin.w), o0);
            #endif
                return o0;
            }
            ENDHLSL
        }

        Pass
        {
            // u7-drefl-combat-2: retail pass 0 on the combat camera (BTDeferredReflectionsFeature Combat mode, G-buffer flag 2): retail's combat
            // programs (BTDeferredReflectionsCombat.hlsl) dispatched as retail's frag (bt-deferredreflections.shader:14208-14280). Same draws, blend and
            // volume-bounded coverage as BTDeferredReflectionsProbe. Retail's G-buffer is rebuilt from URP's slots under the combat contract of
            // BTUrpCommon.hlsl: G0 = (albedo, occlusion), G1 = (metallic, G1.y, smoothness, 0) with G1.y = SRGBToLinear(G1.g) (retail RT1 is sRGB),
            // G2 = (N * 0.5 + 0.5, material id 1 by the invariant: a URP-layout pixel with G1.g != 0), G3 = the lighting buffer at laydown. The
            // combat programs read G2.w only as `>= 0.9`, so 1 or 0 is the whole id.
            Name "BTDeferredReflectionsProbeCombat"
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off
            ZTest Always
            Cull Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment FragProbeCombat
            #pragma multi_compile_fragment _ _BT_CUSTOM_REFLECTION
            #pragma multi_compile_fragment _ _OVERLAY_RAIN
            #pragma multi_compile_fragment _ _URBAN

            #include "Packages/com.unity.render-pipelines.core/ShaderLibrary/Color.hlsl"   // SRGBToLinear (retail RT1 is sRGB)
            #include "Packages/com.ucu.mapkit/Shaders/URP/BTDeferredReflectionsBody.hlsl"
            #include "Packages/com.ucu.mapkit/Shaders/URP/BTDeferredReflectionsCombat.hlsl"

            TEXTURE2D_X(_BT_GBuffer0);
            TEXTURE2D_X(_BT_GBuffer1);
            TEXTURE2D_X(_BT_GBuffer2);
            TEXTURE2D_X(_BT_DepthTex);
            TEXTURE2D_X(_BT_ReflLightingTex);
            TEXTURECUBE(_BT_ReflCube);
            SAMPLER(sampler_BT_ReflCube);
            float4 _BT_ReflDecode;    // unity_SpecCube0_HDR
            float4 _BT_ReflProbePosition;
            float4 _BT_ReflBoxMin;    // xyz unity_SpecCube0_BoxMin, w blend distance (unity_SpecCube1_ProbePosition.w)
            float4 _BT_ReflBoxMax;    // xyz unity_SpecCube0_BoxMax

            float4 FragProbeCombat(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
                int2 coord = int2(input.positionCS.xy);
                float rawDepth = LOAD_TEXTURE2D_X(_BT_DepthTex, coord).r;
                float2 uv = GetNormalizedScreenSpaceUV(input.positionCS);
                float3 P = ComputeWorldSpacePosition(uv, rawDepth, UNITY_MATRIX_I_VP);
                // The engine's probe draw is volume-bounded, as in BTDeferredReflectionsProbe (default draw: unbounded box).
                if (!BTReflInsideWidenedBox(P, _BT_ReflBoxMin.xyz - _BT_ReflBoxMin.w, _BT_ReflBoxMax.xyz + _BT_ReflBoxMin.w))
                    discard;
                half4 g0 = LOAD_TEXTURE2D_X(_BT_GBuffer0, coord);
                half4 g1 = LOAD_TEXTURE2D_X(_BT_GBuffer1, coord);
                half4 g2 = LOAD_TEXTURE2D_X(_BT_GBuffer2, coord);
                uint flags = UnpackGBufferMaterialFlags(g0.a);
                bool specularSetup = (flags & kMaterialFlagSpecularSetup) != 0;
                // URP metallic workflow: G1.r = 0.04 + 0.96 * metallic, G1.a = occlusion, G2.a = smoothness (as BTDeferredReflectionsProbe).
                float metallic = specularSetup ? 0.0 : saturate((g1.r - 0.04) / 0.96);
                // u7-irradiance-1: the irradiance class 0xC0 (BTUrpCommon.hlsl) also leaves urpLayout false; its writers are retail id 0 (Urban Building,
                // Urban Prop) or 2/3 (BT_Vegetation, read here only as >= 0.9) with G1.g 0, so materialId1 = 0 is their retail value.
                bool urpLayout = (flags & (BT_GBUFFER_CLASS_RING | BT_GBUFFER_CLASS_PORTRAIT)) == 0u && !specularSetup;
                // BT-IceSurface (retail id 0) also writes G1.g, without a class bit; retail reads G1.y here on id 1 only.
                float materialId1 = (urpLayout && g1.g > 0.0 && (flags & BT_GBUFFER_CLASS_CHARACTER) != 0) ? 1.0 : 0.0;
                float4 BT_G0 = float4(g0.rgb, g1.a);                                           // albedo, occlusion
                float4 BT_G1 = float4(metallic, SRGBToLinear(g1.g), g2.a, 0.0);                // metallic, G1.y, smoothness
                float4 BT_G2 = float4(UnpackGBufferNormal(g2.rgb) * 0.5 + 0.5, materialId1);   // retail's unorm normal, the id-1 gate
                float4 BT_G3 = LOAD_TEXTURE2D_X(_BT_ReflLightingTex, coord);                   // retail's G3 at flag 2 (BTUrpCommon.hlsl)
                float4 BT_DEPTH = rawDepth.xxxx;
                float4 v1 = float4(uv, 0.0, 1.0);                                              // retail: r1.xy = v1.xy / v1.w, the screen uv
                float3 v2 = mul(unity_WorldToCamera, float4(P, 1.0)).xyz;                      // retail: the view ray in z-forward camera space
                float4 o0 = 0.0;
            #if defined(_BT_CUSTOM_REFLECTION) && defined(_OVERLAY_RAIN) && defined(_URBAN)
                BTCombatReflection_3bbad507(v1, v2, BT_G0, BT_G1, BT_G2, BT_G3, BT_DEPTH, TEXTURECUBE_ARGS(_BT_ReflCube, sampler_BT_ReflCube),
                    _BT_ReflDecode, _BT_ReflProbePosition, float4(_BT_ReflBoxMin.xyz, 0.0), _BT_ReflBoxMax, float4(0.0, 0.0, 0.0, _BT_ReflBoxMin.w), o0);
            #elif defined(_BT_CUSTOM_REFLECTION) && defined(_OVERLAY_RAIN)
                BTCombatReflection_5670ab94(v1, v2, BT_G0, BT_G1, BT_G2, BT_G3, BT_DEPTH, TEXTURECUBE_ARGS(_BT_ReflCube, sampler_BT_ReflCube),
                    _BT_ReflDecode, _BT_ReflProbePosition, float4(_BT_ReflBoxMin.xyz, 0.0), _BT_ReflBoxMax, float4(0.0, 0.0, 0.0, _BT_ReflBoxMin.w), o0);
            #elif defined(_OVERLAY_RAIN)
                BTCombatReflection_089266b4(v1, v2, BT_G0, BT_G1, BT_G2, BT_G3, BT_DEPTH, TEXTURECUBE_ARGS(_BT_ReflCube, sampler_BT_ReflCube),
                    _BT_ReflDecode, _BT_ReflProbePosition, float4(_BT_ReflBoxMin.xyz, 0.0), _BT_ReflBoxMax, float4(0.0, 0.0, 0.0, _BT_ReflBoxMin.w), o0);
            #elif defined(_BT_CUSTOM_REFLECTION) && defined(_URBAN)
                BTCombatReflection_f674a6af(v1, v2, BT_G0, BT_G1, BT_G2, BT_G3, BT_DEPTH, TEXTURECUBE_ARGS(_BT_ReflCube, sampler_BT_ReflCube),
                    _BT_ReflDecode, _BT_ReflProbePosition, float4(_BT_ReflBoxMin.xyz, 0.0), _BT_ReflBoxMax, float4(0.0, 0.0, 0.0, _BT_ReflBoxMin.w), o0);
            #elif defined(_BT_CUSTOM_REFLECTION)
                BTCombatReflection_d19fba7f(v1, v2, BT_G0, BT_G1, BT_G2, BT_G3, BT_DEPTH, TEXTURECUBE_ARGS(_BT_ReflCube, sampler_BT_ReflCube),
                    _BT_ReflDecode, _BT_ReflProbePosition, float4(_BT_ReflBoxMin.xyz, 0.0), _BT_ReflBoxMax, float4(0.0, 0.0, 0.0, _BT_ReflBoxMin.w), o0);
            #else
                BTCombatReflection_3bec7143(v1, v2, BT_G0, BT_G1, BT_G2, BT_G3, BT_DEPTH, TEXTURECUBE_ARGS(_BT_ReflCube, sampler_BT_ReflCube),
                    _BT_ReflDecode, _BT_ReflProbePosition, float4(_BT_ReflBoxMin.xyz, 0.0), _BT_ReflBoxMax, float4(0.0, 0.0, 0.0, _BT_ReflBoxMin.w), o0);
            #endif
                return o0;
            }
            ENDHLSL
        }
    }
    Fallback Off
}
