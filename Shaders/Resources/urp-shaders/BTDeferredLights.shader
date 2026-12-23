// D3-visual-fix-7 URP 17.7 Render Graph deferred BTLight evaluation pass.
// Evaluates all active HBS BTLights (Point, Spot, Area, Linear) over URP's Deferred+ GBuffer
// using exact retail bt-drawlights.shader attenuation (1 / (r * attenuationOffset + max(0.1, d^2))),
// exact retail spotlight NDC cones, contributeSpecular, Skin wrap/SSS, Linear tube lights,
// URP soft spot shadows (honoring retail BTLight.layerMask), and retail's 8.0x output scale.
// u7-portrait-light-port-1: Camera_Portrait pixels run retail bt-lightlegacy portrait programs instead (BTPortraitLights).
Shader "Hidden/BT-DeferredLights"
{
    SubShader
    {
        Tags { "RenderPipeline"="UniversalPipeline" "RenderType"="Opaque" }

        Pass
        {
            Name "BTDeferredLights"
            ZWrite Off
            ZTest Always
            Cull Off
            Blend One One

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
            #pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
            #pragma multi_compile_fragment _ _SHADOWS_SOFT _SHADOWS_SOFT_LOW _SHADOWS_SOFT_MEDIUM _SHADOWS_SOFT_HIGH

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferCommon.hlsl"
            #include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpLightsEval.hlsl"

            TEXTURE2D_X(_BT_GBuffer0);
            TEXTURE2D_X(_BT_GBuffer1);
            TEXTURE2D_X(_BT_GBuffer2);
            TEXTURE2D_X(_BT_DepthTex);

            struct Attributes
            {
                uint vertexID : SV_VertexID;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv         : TEXCOORD0;
                UNITY_VERTEX_OUTPUT_STEREO
            };

            Varyings Vert(Attributes input)
            {
                Varyings o;
                UNITY_SETUP_INSTANCE_ID(input);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
                o.positionCS = GetFullScreenTriangleVertexPosition(input.vertexID);
                o.uv = GetFullScreenTriangleTexCoord(input.vertexID);
                return o;
            }

            // d3-visual-fix-47 (D-45-2 option A): retail's material id 1/3 (bt-planetrings.shader writes G2.a = 0.333333343) has no URP slot;
            // the ring writer stores it as this G0.a material-flag bit and keeps retail's G0/G1/G2 values unchanged (bt-planetrings.shader
            // fragGBuffer). Its pixels are tagged Unlit, so URP's Deferred+ lighting skips them and only the branch below lights them.
            #define BT_URP_CLASS_BITS_ONLY
            #include "Packages/com.ucu.mapkit/Shaders/URP/BTUrpCommon.hlsl"
            float4 _BT_SunlightColor;
            float _BT_SunlightIntensity;
            float4 _BT_SunlightDirection;

            // Retail Hidden/BT-DeferredShading, directional pass with _BT_SIM_GAME + _BT_SUNLIGHT_CONTROL + _SPACE (U6 bt-deferredshading.shader,
            // ps_2704ca6b20c9fe53, lines 33331-33332 and the `r1.w == 0.333333343` branch lines 33475-33494): a two-lobe Henyey-Greenstein phase
            // (G1.x, G1.y, blended by G1.z) times 0.25 * _BT_SunlightColor * _BT_SunlightIntensity, albedo (G0) and transmission (G2), x10.
            // Body verbatim; only the inputs are bound: r10 = the view ray, r3 = G0, r4 = G1, r1 = G2,
            // _LightDir = _BT_SunlightDirection.xyz (published by BTUrpLightBridge.SyncSun).
            // Retail's point/spot _SPACE passes write 0 for id 1/3, so no BTLight term is added.
            float4 BTRingId13(float3 r10In, float4 g0, float4 g1, float4 g2)
            {
                float4 r0, r1, r2, r3, r4, r5, r10, r11;
                r0 = 0; r2 = 0; r5 = 0; r11 = 0;
                r10 = float4(r10In, 0); r3 = g0; r4 = g1; r1 = g2;
                float3 _LightDir = _BT_SunlightDirection.xyz;
                // BEGIN retail body (bt-deferredshading.shader, ps_2704ca6b20c9fe53, lines 33331-33332 + 33475-33494)
  r5.xyz = _BT_SunlightColor.xyz * _BT_SunlightIntensity.xxx;
  r5.xyz = float3(0.25,0.25,0.25) * r5.xyz;
      r0.y = saturate(dot(-_LightDir.xyz, r10.xyz));
      r0.zw = r4.xy * float2(2,2) + float2(-1,-1);
      r4.xy = -r0.zw * r0.zw + float2(1,1);
      r4.xy = r4.xy * r4.xy;
      r11.xy = r0.zw * r0.zw + float2(1,1);
      r0.zw = r0.zw + r0.zw;
      r0.yz = -r0.zw * -r0.yy + r11.xy;
      r0.yz = log2(r0.yz);
      r0.yz = float2(1.5,1.5) * r0.yz;
      r0.yz = exp2(r0.yz);
      r0.yz = float2(12.566371,12.566371) * r0.yz;
      r0.yz = r4.xy / r0.yz;
      r0.z = r0.z + -r0.y;
      r0.y = r4.z * r0.z + r0.y;
      r0.yzw = r5.xyz * r0.yyy;
      r0.yzw = r0.yzw * r3.xyz;
      r0.yzw = r0.yzw * r1.xyz;
      r2.xyz = float3(10,10,10) * r0.yzw;
      r2.w = 10;
      r2.xyzw = abs(r2.xyzw);
                // END retail body
                return max(float4(0,0,0,0), r2.xyzw);
            }


            // u7-portrait-light-port-1 (Sam D-20261202-7 "B"): retail's portrait light model. Retail's portrait camera lights its rig with
            // Hidden/BT-LightLegacy under _BT_SIM_GAME + _PORTRAITCAM + _BT_SHADOWS (BTPostProcess.cs:1248-1250 on the portrait rig's simGame
            // post block; BTCustomRenderer.cs:981, 1206-1214; BTLightController.cs:572): spots draw pass 1, ps_db289bf17859c2fa (bt-lightlegacy.shader
            // :8277), every other type pass 2, ps_bcaca3a68e5494e2 (:10686; BTLightController.cs:654, 687). Both bodies run verbatim; the only
            // changes are the bound inputs: the four G-buffer/depth reads at the pixel (BT_G0/BT_G1/BT_G2/BT_DEPTH, retail's layout rebuilt from
            // URP's slots by BTPortraitLights below), retail's per-light uniforms passed as parameters of the same names, and SAMPLE_TEXTURE2D_LOD.
            struct BTPortraitLightGpu
            {
                float4 color;        // retail _LightColor       (BTLight.cs:426-428)
                float4 otherParams;  // retail _LightOtherParams (:429)
                float4 shapeParams;  // retail _LightShapeParams (:430-436); z = shadow index (the light's cell in BT's spot shadow atlas), -1: none
                float4 position;     // retail _LightPosition    (:424)
                float4x4 lightMatrix; // retail _LightMatrix (spots; :421, 459-461)
            };
            StructuredBuffer<BTPortraitLightGpu> _BT_PortraitLights;
            int _BT_PortraitLightCount;
            int _BT_HairLightCount;   // UCU #100: the same records for any camera, indexed like _BT_UrpLights
            // Retail textures, published from the portrait camera's BTCustomRenderer (BTCustomRenderer.cs:1262-1269; BTUrpCameraBridge.ApplyBtCameraGlobals).
            TEXTURE2D(_BT_PreIntegratedSSS); SAMPLER(sampler_BT_PreIntegratedSSS);
            TEXTURE2D(_BT_SkinTransmission); SAMPLER(sampler_BT_SkinTransmission);
            // Read only where _LightShapeParams.z > -1 (a light in BT's spot shadow atlas). u7-portrait-shadow-1: BTPortraitShadowAtlas produces the
            // atlas for the portrait camera and publishes these as retail does (BTLightController.cs:213-214, 533; BTCustomRenderer.cs:1159).
            TEXTURE2D(_ShadowDummyTex); SAMPLER(sampler_ShadowDummyTex);
            TEXTURE2D_SHADOW(_BT_ShadowMap); SAMPLER_CMP(sampler_BT_ShadowMap);
            float4 _BT_ShadowMap_TexelSize;
            float4 _BT_ShadowMapParams;
            float _BT_MaxShadowDist;
            #define cmp -

            void BTPortraitSpotLegacy(float4 v1, float3 v2, float4 BT_G0, float4 BT_G1, float4 BT_G2, float BT_DEPTH,
                float4 _LightColor, float4 _LightOtherParams, float4 _LightShapeParams, float4 _LightPosition, float4x4 _LightMatrix, inout float4 o0)
            {
// BEGIN retail body (U6 lighting/bt-lightlegacy.shader ps_db289bf17859c2fa_impl, lines 6571-7404)
  float4 r0,r1,r2,r3,r4,r5,r6,r7,r8,r9,r10,r11,r12,r13,r14,r15,r16;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.x = _ProjectionParams.z / v2.z;
  r0.xyz = v2.xyz * r0.xxx;
  r1.xy = v1.xy / v1.ww;
  r2.xyzw = BT_G0.xyzw;
  r3.xyzw = BT_G1.xwyz;
  r4.xyzw = BT_G2.xyzw;
  r1.zw = cmp(r4.ww == float2(0.666666687,0.333333343));
  r0.w = (int)r1.w | (int)r1.z;
  r5.xy = r3.xz * float2(2,2) + float2(-1,-1);
  r6.xyz = float3(1,1,1) + -abs(r5.xyx);
  r7.z = r6.x + -abs(r5.y);
  r3.z = cmp(r7.z >= 0);
  r5.zw = cmp(r5.xy >= float2(0,0));
  r5.zw = r5.zw ? float2(1,1) : float2(-1,-1);
  r5.zw = r6.yz * r5.zw;
  r7.xy = r3.zz ? r5.xy : r5.zw;
  r3.z = dot(r7.xyz, r7.xyz);
  r3.z = rsqrt(r3.z);
  r5.xyz = r7.xyz * r3.zzz;
  r6.xyz = float3(0.959999979,0.959999979,0.959999979) * r2.xyz;
  r7.xyz = float3(-0.0399999991,-0.0399999991,-0.0399999991) + r2.xyz;
  r7.xyz = r3.xxx * r7.xyz + float3(0.0399999991,0.0399999991,0.0399999991);
  r3.z = -r3.x * 0.959999979 + 0.959999979;
  r2.xyz = r3.zzz * r2.xyz;
  r2.xyz = r0.www ? r6.xyz : r2.xyz;
  r6.xyz = r0.www ? float3(0.0399999991,0.0399999991,0.0399999991) : r7.xyz;
  r5.xyz = asfloat((int3)r0.www & asint(r5.xyz));
  r4.xyz = r4.xyz * float3(2,2,2) + float3(-1,-1,-1);
  r0.w = BT_DEPTH.x;
  r0.w = _ZBufferParams.x * r0.w + _ZBufferParams.y;
  r0.w = 1 / r0.w;
  r0.xyz = r0.xyz * r0.www;
  r7.xyzw = float4(unity_CameraToWorld[0][1], unity_CameraToWorld[1][1], unity_CameraToWorld[2][1], unity_CameraToWorld[3][1]) * r0.yyyy;
  r7.xyzw = float4(unity_CameraToWorld[0][0], unity_CameraToWorld[1][0], unity_CameraToWorld[2][0], unity_CameraToWorld[3][0]) * r0.xxxx + r7.xyzw;
  r0.xyzw = float4(unity_CameraToWorld[0][2], unity_CameraToWorld[1][2], unity_CameraToWorld[2][2], unity_CameraToWorld[3][2]) * r0.zzzz + r7.xyzw;
  r0.xyzw = float4(unity_CameraToWorld[0][3], unity_CameraToWorld[1][3], unity_CameraToWorld[2][3], unity_CameraToWorld[3][3]) + r0.xyzw;
  r7.xyz = -_WorldSpaceCameraPos.xyz + r0.xyz;
  r1.x = dot(r7.xyz, r7.xyz);
  r1.x = rsqrt(r1.x);
  r8.xyz = r7.xyz * r1.xxx;
  r1.y = dot(r4.xyz, -r8.xyz);
  r3.z = max(0, r1.y);
  r4.w = min(1, r3.z);
  r5.w = cmp(_LightOtherParams.y == 1.000000);
  [branch] if (r5.w != 0) {
    r5.w = frac(_LightOtherParams.x);
    r9.xyz = -_LightPosition.xyz + r0.xyz;
    r6.w = dot(r9.xyz, r9.xyz);
    r7.w = _LightPosition.w * _LightPosition.w;
    r10.xyzw = float4(_LightMatrix[0][1], _LightMatrix[1][1], _LightMatrix[2][1], _LightMatrix[3][1]) * r0.yyyy;
    r10.xyzw = float4(_LightMatrix[0][0], _LightMatrix[1][0], _LightMatrix[2][0], _LightMatrix[3][0]) * r0.xxxx + r10.xyzw;
    r10.xyzw = float4(_LightMatrix[0][2], _LightMatrix[1][2], _LightMatrix[2][2], _LightMatrix[3][2]) * r0.zzzz + r10.xyzw;
    r10.xyzw = float4(_LightMatrix[0][3], _LightMatrix[1][3], _LightMatrix[2][3], _LightMatrix[3][3]) * r0.wwww + r10.xyzw;
    r0.w = max(0.100000001, r6.w);
    r7.w = r0.w / r7.w;
    r7.w = -r7.w * r7.w + 1;
    r7.w = max(0, r7.w);
    r7.w = r7.w * r7.w;
    r0.w = _LightPosition.w * r5.w + r0.w;
    r0.w = 1 / r0.w;
    r0.w = r0.w * r7.w;
    r10.xyz = r10.xyz / r10.www;
    r5.w = cmp(0 >= r10.z);
    r11.xy = cmp(float2(1,1) < r10.xy);
    r5.w = (int)r5.w | (int)r11.x;
    r11.xz = cmp(r10.xy < float2(-1,-1));
    r5.w = (int)r5.w | (int)r11.x;
    r5.w = (int)r11.y | (int)r5.w;
    r5.w = (int)r11.z | (int)r5.w;
    [branch] if (r5.w == 0) {
      r7.w = _LightShapeParams.x / _LightShapeParams.y;
      r7.w = min(0.99000001, r7.w);
      r8.w = dot(r10.xy, r10.xy);
      r8.w = sqrt(r8.w);
      r8.w = min(1, r8.w);
      r7.w = -1 + r7.w;
      r8.w = -1 + r8.w;
      r7.w = 1 / r7.w;
      r7.w = r8.w * r7.w;
      r7.w = min(1, r7.w);
      r8.w = r7.w * -2 + 3;
      r7.w = r7.w * r7.w;
      r7.w = r8.w * r7.w;
      r8.w = cmp(r7.w != 0.000000);
      [branch] if (r8.w != 0) {
        r8.w = cmp(-1 < _LightShapeParams.z);
        [branch] if (r8.w != 0) {
          r11.xy = r10.xy * float2(0.5,0.5) + float2(0.5,0.5);
          r12.xyz = _WorldSpaceCameraPos.xyz + -_LightPosition.xyz;
          r8.w = dot(r12.xyz, r12.xyz);
          r9.w = sqrt(_BT_ShadowMapParams.z);
          r10.w = _LightShapeParams.z / r9.w;
          r11.z = cmp(r10.w >= -r10.w);
          r11.w = frac(abs(r10.w));
          r11.z = r11.z ? r11.w : -r11.w;
          r11.z = r11.z * r9.w;
          r12.x = r11.z / r9.w;
          r10.w = floor(r10.w);
          r12.y = r10.w / r9.w;
          r11.xy = r11.xy / r9.ww;
          r11.xy = r11.xy + r12.xy;
          r9.w = abs(_LightShapeParams.w) + r10.z;
          r11.xy = r11.xy * _BT_ShadowMap_TexelSize.zw + float2(0.5,0.5);
          r11.zw = floor(r11.xy);
          r11.xy = frac(r11.xy);
          r10.w = 3 * r11.x;
          r12.xy = -r11.xy * float2(3,3) + float2(4,4);
          r12.zw = r11.xy * float2(3,3) + float2(1,1);
          r13.xy = -r11.xy * float2(2,2) + float2(3,3);
          r13.xy = r13.xy / r12.xy;
          r13.xy = float2(-2,-2) + r13.xy;
          r14.xy = float2(3,3) + r11.xy;
          r14.xy = _BT_ShadowMap_TexelSize.xy * r14.xy;
          r11.xy = r11.xy / r12.zw;
          r11.xyzw = float4(2,2,-0.5,-0.5) + r11.xyzw;
          r13.z = r14.x;
          r13.w = r11.x;
          r15.xz = _BT_ShadowMap_TexelSize.xx;
          r15.y = 0.142857149;
          r15.xyz = r15.xyz * r13.xzw;
          r14.z = r13.y;
          r14.w = r11.y;
          r13.xz = _BT_ShadowMap_TexelSize.yy;
          r13.y = 0.142857149;
          r13.xyw = r14.zyw * r13.xyz;
          r14.xz = r10.ww * float2(-1,1) + float2(4,1);
          r14.y = 7;
          r12.xyz = r14.xyz * r12.yyy;
          r15.w = r13.x;
          r16.xyzw = r11.zwzw * _BT_ShadowMap_TexelSize.xyxy + r15.xwyw;
          r10.w = _BT_ShadowMap.SampleCmpLevelZero(sampler_BT_ShadowMap, r16.xy, r9.w).x;
          r11.x = _BT_ShadowMap.SampleCmpLevelZero(sampler_BT_ShadowMap, r16.zw, r9.w).x;
          r11.x = r12.y * r11.x;
          r10.w = r12.x * r10.w + r11.x;
          r11.xy = r11.zw * _BT_ShadowMap_TexelSize.xy + r15.zw;
          r11.x = _BT_ShadowMap.SampleCmpLevelZero(sampler_BT_ShadowMap, r11.xy, r9.w).x;
          r10.w = r12.z * r11.x + r10.w;
          r11.xy = float2(7,7) * r14.xz;
          r13.z = r15.x;
          r16.xyzw = r11.zwzw * _BT_ShadowMap_TexelSize.xyxy + r13.zyzw;
          r12.x = _BT_ShadowMap.SampleCmpLevelZero(sampler_BT_ShadowMap, r16.xy, r9.w).x;
          r10.w = r11.x * r12.x + r10.w;
          r13.xz = r15.yz;
          r15.xyzw = r11.zwzw * _BT_ShadowMap_TexelSize.xyxy + r13.xyzy;
          r11.x = _BT_ShadowMap.SampleCmpLevelZero(sampler_BT_ShadowMap, r15.xy, r9.w).x;
          r10.w = r11.x * 49 + r10.w;
          r11.x = _BT_ShadowMap.SampleCmpLevelZero(sampler_BT_ShadowMap, r15.zw, r9.w).x;
          r10.w = r11.y * r11.x + r10.w;
          r12.xyz = r14.xyz * r12.www;
          r11.x = _BT_ShadowMap.SampleCmpLevelZero(sampler_BT_ShadowMap, r16.zw, r9.w).x;
          r10.w = r12.x * r11.x + r10.w;
          r11.xyzw = r11.zwzw * _BT_ShadowMap_TexelSize.xyxy + r13.xwzw;
          r11.x = _BT_ShadowMap.SampleCmpLevelZero(sampler_BT_ShadowMap, r11.xy, r9.w).x;
          r10.w = r12.y * r11.x + r10.w;
          r9.w = _BT_ShadowMap.SampleCmpLevelZero(sampler_BT_ShadowMap, r11.zw, r9.w).x;
          r9.w = r12.z * r9.w + r10.w;
          r10.w = 0.0069444445 * r9.w;
          r11.x = _BT_MaxShadowDist * _BT_MaxShadowDist;
          r11.y = 0.5 * r11.x;
          r8.w = -r11.x * 0.5 + r8.w;
          r11.x = 1 / r11.y;
          r8.w = saturate(r11.x * r8.w);
          r11.x = r8.w * -2 + 3;
          r8.w = r8.w * r8.w;
          r8.w = r11.x * r8.w;
          r9.w = -r9.w * 0.0069444445 + 1;
          r8.w = r8.w * r9.w + r10.w;
          r7.w = r8.w * r7.w;
        }
      } else {
        r7.w = 0;
      }
    } else {
      r7.w = 0;
    }
    r7.w = r7.w * r0.w;
    r8.w = cmp(r7.w != 0.000000);
    [branch] if (r8.w != 0) {
      r6.w = rsqrt(r6.w);
      r11.xyz = r9.xyz * r6.www;
      r12.xyz = _LightColor.xyz * r7.www;
      r7.w = dot(r4.xyz, -r11.xyz);
      r7.w = max(0, r7.w);
      r8.w = r2.w * r2.w;
      r8.w = r8.w * r8.w;
      r8.w = r8.w * r8.w;
      r13.xyz = r8.www * r6.xyz;
      [branch] if (r1.z != 0) {
        r9.w = cmp(_LightShapeParams.w >= 0);
        r10.w = 1 + -r3.w;
        r11.w = r10.w * r10.w;
        r12.w = cmp(r1.y < 0);
        r13.w = 9.99999975e-006 + -r1.y;
        r14.xyz = -r8.xyz * r13.www + r4.xyz;
        r14.xyz = r12.www ? r14.xyz : r4.xyz;
        r15.xyz = -r9.xyz * r6.www + -r8.xyz;
        r12.w = dot(r15.xyz, r15.xyz);
        r12.w = max(0.00100000005, r12.w);
        r12.w = rsqrt(r12.w);
        r15.xyz = r15.xyz * r12.www;
        r12.w = dot(r14.xyz, r15.xyz);
        r12.w = max(0, r12.w);
        r13.w = dot(-r11.xyz, r15.xyz);
        r13.w = max(0, r13.w);
        r10.w = -r10.w * r10.w + 1;
        r14.x = r4.w * r10.w + r11.w;
        r10.w = r7.w * r10.w + r11.w;
        r10.w = r10.w * r4.w;
        r10.w = r7.w * r14.x + r10.w;
        r10.w = 9.99999975e-006 + r10.w;
        r10.w = 0.5 / r10.w;
        r11.w = r11.w * r11.w;
        r14.x = r12.w * r11.w + -r12.w;
        r12.w = r14.x * r12.w + 1;
        r11.w = 0.318309873 * r11.w;
        r12.w = r12.w * r12.w + 1.00000001e-007;
        r11.w = r11.w / r12.w;
        r10.w = r11.w * r10.w;
        r10.w = r10.w * r7.w;
        r10.w = 3.14159274 * r10.w;
        r10.w = max(0, r10.w);
        r14.xyz = r10.www * r12.xyz;
        r10.w = 1 + -r13.w;
        r11.w = r10.w * r10.w;
        r11.w = r11.w * r11.w;
        r10.w = r11.w * r10.w;
        r15.xyz = -r6.xyz * r8.www + float3(1,1,1);
        r15.xyz = r15.xyz * r10.www + r13.xyz;
        r14.xyz = r15.xyz * r14.xyz;
        r9.w = r9.w ? 1.000000 : 0;
        r10.w = dot(r5.xyz, -r8.xyz);
        r11.w = cmp(r10.w < 0);
        r10.w = 9.99999975e-006 + -r10.w;
        r15.xyz = -r8.xyz * r10.www + r5.xyz;
        r15.xyz = r11.www ? r15.xyz : r5.xyz;
        r10.w = dot(r15.xyz, -r11.xyz);
        r3.x = r10.w * 0.5 + 0.5;
        r15.xyz = SAMPLE_TEXTURE2D_LOD(_BT_PreIntegratedSSS, sampler_BT_PreIntegratedSSS, r3.xy, 0).xyz;
        r15.xyz = r15.xyz * r12.xyz;
        r15.xyz = r15.xyz * r2.xyz;
        r14.xyz = r14.xyz * r9.www + r15.xyz;
        [branch] if (r5.w == 0) {
          r5.w = _LightShapeParams.x / _LightShapeParams.y;
          r5.w = min(0.99000001, r5.w);
          r9.w = dot(r10.xy, r10.xy);
          r9.w = sqrt(r9.w);
          r9.w = min(1, r9.w);
          r5.w = -1 + r5.w;
          r9.w = -1 + r9.w;
          r5.w = 1 / r5.w;
          r5.w = r9.w * r5.w;
          r5.w = min(1, r5.w);
          r9.w = r5.w * -2 + 3;
          r5.w = r5.w * r5.w;
          r5.w = r9.w * r5.w;
          r9.w = cmp(-1 < _LightShapeParams.z);
          [branch] if (r9.w != 0) {
            r10.xy = r10.xy * float2(0.5,0.5) + float2(0.5,0.5);
            r9.w = sqrt(_BT_ShadowMapParams.z);
            r10.w = _LightShapeParams.z / r9.w;
            r11.w = cmp(r10.w >= -r10.w);
            r12.w = frac(abs(r10.w));
            r11.w = r11.w ? r12.w : -r12.w;
            r11.w = r11.w * r9.w;
            r15.x = r11.w / r9.w;
            r10.w = floor(r10.w);
            r15.y = r10.w / r9.w;
            r10.xy = r10.xy / r9.ww;
            r10.xy = r10.xy + r15.xy;
            r9.w = 1 + -r10.z;
            r10.z = 0.5 * _LightPosition.w;
            r10.w = -0.5 + _LightPosition.w;
            r9.w = -r9.w * r10.w + _LightPosition.w;
            r9.w = r10.z / r9.w;
            r11.w = _ShadowDummyTex.SampleLevel(sampler_ShadowDummyTex, float2(0,0), 0).x;
            r15.xyzw = _BT_ShadowMap.Gather(sampler_ShadowDummyTex, r10.xy, int2(-1, -1)).xyzw;
            r15.xyzw = float4(1,1,1,1) + -r15.xyzw;
            r15.xyzw = -r15.xyzw * r10.wwww + _LightPosition.wwww;
            r15.xyzw = r10.zzzz / r15.xyzw;
            r15.xyzw = -r15.xyzw + r9.wwww;
            r15.xyzw = float4(40,40,40,40) * abs(r15.xyzw);
            r15.xyzw = min(float4(1,1,1,1), r15.xyzw);
            r12.w = dot(r15.xyzw, float4(1,1,1,1));
            r11.w = r12.w + r11.w;
            r15.xyzw = _BT_ShadowMap.Gather(sampler_ShadowDummyTex, r10.xy, int2(1, -1)).xyzw;
            r15.xyzw = float4(1,1,1,1) + -r15.xyzw;
            r15.xyzw = -r15.xyzw * r10.wwww + _LightPosition.wwww;
            r15.xyzw = r10.zzzz / r15.xyzw;
            r15.xyzw = -r15.xyzw + r9.wwww;
            r15.xyzw = float4(40,40,40,40) * abs(r15.xyzw);
            r15.xyzw = min(float4(1,1,1,1), r15.xyzw);
            r12.w = dot(r15.xyzw, float4(1,1,1,1));
            r11.w = r12.w + r11.w;
            r15.xyzw = _BT_ShadowMap.Gather(sampler_ShadowDummyTex, r10.xy, int2(-1, 1)).xyzw;
            r15.xyzw = float4(1,1,1,1) + -r15.xyzw;
            r15.xyzw = -r15.xyzw * r10.wwww + _LightPosition.wwww;
            r15.xyzw = r10.zzzz / r15.xyzw;
            r15.xyzw = -r15.xyzw + r9.wwww;
            r15.xyzw = float4(40,40,40,40) * abs(r15.xyzw);
            r15.xyzw = min(float4(1,1,1,1), r15.xyzw);
            r12.w = dot(r15.xyzw, float4(1,1,1,1));
            r11.w = r12.w + r11.w;
            r15.xyzw = _BT_ShadowMap.Gather(sampler_ShadowDummyTex, r10.xy, int2(1, 1)).xyzw;
            r15.xyzw = float4(1,1,1,1) + -r15.xyzw;
            r15.xyzw = -r15.xyzw * r10.wwww + _LightPosition.wwww;
            r10.xyzw = r10.zzzz / r15.xyzw;
            r10.xyzw = -r10.xyzw + r9.wwww;
            r10.xyzw = float4(40,40,40,40) * abs(r10.xyzw);
            r10.xyzw = min(float4(1,1,1,1), r10.xyzw);
            r9.w = dot(r10.xyzw, float4(1,1,1,1));
            r9.w = r11.w + r9.w;
            r10.x = saturate(0.0625 * r9.w);
            r10.y = 0.5;
            r10.xyz = SAMPLE_TEXTURE2D_LOD(_BT_SkinTransmission, sampler_BT_SkinTransmission, r10.xy, 0).xyz;
          } else {
            r10.xyz = float3(0,0,0);
          }
          r10.xyz = r10.xyz * r5.www;
        } else {
          r10.xyz = float3(0,0,0);
        }
        r5.w = dot(-r5.xyz, -r11.xyz);
        r5.w = 0.300000012 + r5.w;
        r5.w = max(0, r5.w);
        r10.xyz = r10.xyz * r0.www;
        r10.xyz = _LightColor.xyz * r10.xyz;
        r10.xyz = r10.xyz * r5.www;
        r10.xyz = r10.xyz * r2.xyz;
        r10.xyz = r10.xyz * r3.yyy + r14.xyz;
      } else {
        [branch] if (r1.w != 0) {
          r0.w = r3.y * 10 + 5;
          r5.w = dot(r5.xyz, -r11.xyz);
          r9.w = -r5.w * r5.w + 1;
          r9.w = sqrt(r9.w);
          r10.w = dot(r5.xyz, -r8.xyz);
          r11.w = -r10.w * r10.w + 1;
          r11.w = sqrt(r11.w);
          r14.xy = float2(0.0349065885,-0.052359879) * r0.ww;
          sincos(r14.x, r14.x, r15.x);
          r0.w = r14.x * r9.w;
          r0.w = -r5.w * r15.x + -r0.w;
          r12.w = -r0.w * r0.w + 1;
          r12.w = sqrt(r12.w);
          r12.w = r12.w * r11.w;
          r0.w = r0.w * r10.w + r12.w;
          r0.w = max(0, r0.w);
          sincos(r14.y, r14.x, r15.x);
          r12.w = r14.x * r9.w;
          r5.w = -r5.w * r15.x + -r12.w;
          r12.w = -r5.w * r5.w + 1;
          r12.w = sqrt(r12.w);
          r11.w = r12.w * r11.w;
          r5.w = r5.w * r10.w + r11.w;
          r5.w = max(0, r5.w);
          r9.w = 0.00999999978 * r9.w;
          r0.w = log2(r0.w);
          r0.w = 30.3999996 * r0.w;
          r0.w = exp2(r0.w);
          r0.w = 0.0500000007 * r0.w;
          r5.w = log2(r5.w);
          r5.w = 15.8000002 * r5.w;
          r5.w = exp2(r5.w);
          r5.w = 0.100000001 * r5.w;
          r14.xyz = r9.www * r12.xyz;
          r15.xyz = r0.www * r12.xyz;
          r15.xyz = r15.xyz * r3.www;
          r14.xyz = r14.xyz * r2.xyz + r15.xyz;
          r15.xyz = r5.www * r12.xyz;
          r15.xyz = r15.xyz * r2.xyz;
          r14.xyz = r15.xyz * r3.www + r14.xyz;
          r0.w = 1 + -r3.w;
          r0.w = r0.w * r0.w;
          r15.xyz = -r9.xyz * r6.www + -r8.xyz;
          r5.w = dot(r15.xyz, r15.xyz);
          r5.w = max(0.00100000005, r5.w);
          r5.w = rsqrt(r5.w);
          r15.xyz = r15.xyz * r5.www;
          r5.w = dot(-r11.xyz, r15.xyz);
          r5.w = max(0, r5.w);
          r9.w = 0.5 * r0.w;
          r10.w = r0.w * -0.337748349 + 1;
          r11.w = 1 + -r7.w;
          r12.w = r11.w * r11.w;
          r12.w = r12.w * r12.w;
          r11.w = r12.w * r11.w;
          r12.w = 1 + -r4.w;
          r13.w = r12.w * r12.w;
          r13.w = r13.w * r13.w;
          r12.w = r13.w * r12.w;
          r13.w = r5.w + r5.w;
          r5.w = r13.w * r5.w;
          r0.w = r5.w * r0.w + r9.w;
          r0.w = -1 + r0.w;
          r5.w = r0.w * r11.w + 1;
          r0.w = r0.w * r12.w + 1;
          r0.w = r5.w * r0.w;
          r0.w = r0.w * r10.w;
          r0.w = r0.w * r7.w;
          r15.xyz = r12.xyz * r0.www;
          r15.xyz = r15.xyz * r2.xyz;
          r14.xyz = r15.xyz * float3(0.25,0.25,0.25) + r14.xyz;
          r0.w = r2.w * 2.75 + 0.25;
          r10.xyz = r14.xyz * r0.www;
        } else {
          r0.w = cmp(_LightShapeParams.w >= 0);
          r5.w = 1 + -r3.w;
          r9.w = r5.w * r5.w;
          r10.w = cmp(r1.y < 0);
          r11.w = 9.99999975e-006 + -r1.y;
          r14.xyz = -r8.xyz * r11.www + r4.xyz;
          r14.xyz = r10.www ? r14.xyz : r4.xyz;
          r9.xyz = -r9.xyz * r6.www + -r8.xyz;
          r6.w = dot(r9.xyz, r9.xyz);
          r6.w = max(0.00100000005, r6.w);
          r6.w = rsqrt(r6.w);
          r9.xyz = r9.xyz * r6.www;
          r6.w = dot(r14.xyz, r9.xyz);
          r6.w = max(0, r6.w);
          r9.x = dot(-r11.xyz, r9.xyz);
          r9.x = max(0, r9.x);
          r5.w = -r5.w * r5.w + 1;
          r9.y = r4.w * r5.w + r9.w;
          r5.w = r7.w * r5.w + r9.w;
          r5.w = r5.w * r4.w;
          r5.w = r7.w * r9.y + r5.w;
          r5.w = 9.99999975e-006 + r5.w;
          r5.w = 0.5 / r5.w;
          r9.y = r9.w * r9.w;
          r9.z = r6.w * r9.y + -r6.w;
          r6.w = r9.z * r6.w + 1;
          r9.y = 0.318309873 * r9.y;
          r6.w = r6.w * r6.w + 1.00000001e-007;
          r6.w = r9.y / r6.w;
          r9.y = 0.5 * r9.w;
          r9.z = r9.w * -0.337748349 + 1;
          r10.w = 1 + -r7.w;
          r11.x = r10.w * r10.w;
          r11.x = r11.x * r11.x;
          r10.w = r11.x * r10.w;
          r11.x = 1 + -r4.w;
          r11.y = r11.x * r11.x;
          r11.y = r11.y * r11.y;
          r11.x = r11.y * r11.x;
          r11.y = r9.x + r9.x;
          r11.y = r11.y * r9.x;
          r9.y = r11.y * r9.w + r9.y;
          r9.y = -1 + r9.y;
          r9.w = r9.y * r10.w + 1;
          r9.y = r9.y * r11.x + 1;
          r9.y = r9.w * r9.y;
          r9.y = r9.y * r9.z;
          r5.w = r6.w * r5.w;
          r5.w = r5.w * r7.w;
          r5.w = 3.14159274 * r5.w;
          r5.w = max(0, r5.w);
          r6.w = r9.y * r7.w;
          r9.yzw = r12.xyz * r6.www;
          r11.xyz = r5.www * r12.xyz;
          r5.w = 1 + -r9.x;
          r6.w = r5.w * r5.w;
          r6.w = r6.w * r6.w;
          r5.w = r6.w * r5.w;
          r12.xyz = -r6.xyz * r8.www + float3(1,1,1);
          r12.xyz = r12.xyz * r5.www + r13.xyz;
          r11.xyz = r12.xyz * r11.xyz;
          r0.w = r0.w ? 1.000000 : 0;
          r11.xyz = r11.xyz * r0.www;
          r10.xyz = r2.xyz * r9.yzw + r11.xyz;
        }
      }
    } else {
      r10.xyz = float3(0,0,0);
    }
    o0.xyz = float3(8,8,8) * r10.xyz;
    o0.w = 0;
    return;
  } else {
    r0.w = cmp(_LightOtherParams.y == 3.000000);
    [branch] if (r0.w != 0) {
      r0.w = _LightPosition.w * _LightPosition.w;
      r0.w = 1 / r0.w;
      r9.xyz = float3(25,25,25) * r2.xyz;
      r10.xyz = _LightShapeParams.xyz * _LightOtherParams.xxx + _LightPosition.xyz;
      r5.w = r1.y + r1.y;
      r11.xyz = r4.xyz * -r5.www + -r8.xyz;
      r12.xyz = _LightPosition.xyz + -r0.xyz;
      r10.xyz = r10.xyz + -r0.xyz;
      r5.w = dot(r12.xyz, r12.xyz);
      r6.w = sqrt(r5.w);
      r7.w = dot(r10.xyz, r10.xyz);
      r7.w = sqrt(r7.w);
      r8.w = dot(r12.xyz, r4.xyz);
      r9.w = r6.w + r6.w;
      r8.w = r8.w / r9.w;
      r9.w = dot(r10.xyz, r4.xyz);
      r10.w = r7.w + r7.w;
      r9.w = r9.w / r10.w;
      r8.w = saturate(r9.w + r8.w);
      r13.xyz = r10.xyz + -r12.xyz;
      r9.w = dot(r11.xyz, r12.xyz);
      r10.w = dot(r11.xyz, r13.xyz);
      r11.w = dot(r12.xyz, r13.xyz);
      r12.w = dot(r13.xyz, r13.xyz);
      r5.w = r10.w * r5.w;
      r5.w = r11.w * r9.w + -r5.w;
      r9.w = r12.w * r9.w;
      r9.w = r11.w * r10.w + -r9.w;
      r5.w = saturate(r5.w / r9.w);
      r14.xyz = r13.yzx * r12.zxy;
      r14.xyz = r12.yzx * r13.zxy + -r14.xyz;
      r15.xyz = r13.zxy * r11.yzx;
      r15.xyz = r13.yzx * r11.zxy + -r15.xyz;
      r9.w = dot(r14.xyz, r15.xyz);
      r10.w = 1 + -r5.w;
      r9.w = cmp(r9.w >= 0);
      r9.w = r9.w ? 1.000000 : 0;
      r5.w = -r10.w + r5.w;
      r5.w = r9.w * r5.w + r10.w;
      r13.xyz = r13.xyz * r5.www + r12.xyz;
      r5.w = dot(r13.xyz, r11.xyz);
      r11.xyz = r5.www * r11.xyz + -r13.xyz;
      r5.w = dot(r11.xyz, r11.xyz);
      r5.w = sqrt(r5.w);
      r5.w = 0.100000001 / r5.w;
      r5.w = min(1, r5.w);
      r11.xyz = r11.xyz * r5.www + r13.xyz;
      r5.w = dot(r11.xyz, r11.xyz);
      r5.w = sqrt(r5.w);
      r11.xyz = r11.xyz / r5.www;
      r9.w = dot(r12.xyz, r10.xyz);
      r6.w = r6.w * r7.w + r9.w;
      r6.w = 0.5 * r6.w;
      r0.w = r6.w * r0.w;
      r0.w = sqrt(r0.w);
      r6.w = r0.w * 4 + 1;
      r6.w = r6.w * r6.w;
      r6.w = 1 / r6.w;
      r6.w = -0.0399999991 + r6.w;
      r6.w = 1.04166675 * r6.w;
      r0.w = cmp(r0.w >= 1);
      r10.xyz = _LightColor.xyz * r6.www;
      r10.xyz = r0.www ? float3(0,0,0) : r10.xyz;
      r0.w = 1 + -r3.w;
      r7.xyz = -r7.xyz * r1.xxx + r11.xyz;
      r1.x = dot(r7.xyz, r7.xyz);
      r1.x = max(0.00100000005, r1.x);
      r1.x = rsqrt(r1.x);
      r7.xyz = r7.xyz * r1.xxx;
      r1.x = dot(r4.xyz, r7.xyz);
      r1.x = max(0, r1.x);
      r6.w = dot(r11.xyz, r7.xyz);
      r6.w = max(0, r6.w);
      r7.x = r0.w * r0.w;
      r7.y = 0.5 * r7.x;
      r7.z = -r7.x * 0.5 + 1;
      r7.w = r8.w * r7.z + r7.y;
      r7.y = r3.z * r7.z + r7.y;
      r7.y = r7.w * r7.y + 9.99999975e-006;
      r7.y = 1 / r7.y;
      r7.z = r7.x * r7.x;
      r1.x = r1.x * r1.x;
      r7.x = r7.x * r7.x + -1;
      r1.x = r1.x * r7.x + 1;
      r1.x = max(9.99999997e-007, r1.x);
      r5.w = r5.w + r5.w;
      r5.w = 0.100000001 / r5.w;
      r5.w = r0.w * r0.w + r5.w;
      r5.w = min(1, r5.w);
      r5.w = r5.w * r5.w;
      r7.x = r7.z * r7.z;
      r7.z = 3.14159274 * r1.x;
      r1.x = r7.z * r1.x;
      r1.x = r1.x * r5.w;
      r1.x = r7.x / r1.x;
      r5.w = 1 + -r8.w;
      r7.x = r5.w * r5.w;
      r7.x = r7.x * r7.x;
      r5.w = r7.x * r5.w;
      r3.z = 1 + -r3.z;
      r7.x = r3.z * r3.z;
      r7.x = r7.x * r7.x;
      r3.z = r7.x * r3.z;
      r7.x = r6.w + r6.w;
      r7.x = r7.x * r6.w;
      r0.w = r7.x * r0.w + -0.5;
      r5.w = r0.w * r5.w + 1;
      r0.w = r0.w * r3.z + 1;
      r0.w = r5.w * r0.w;
      r1.x = r7.y * r1.x;
      r1.x = 0.785398185 * r1.x;
      r1.x = r1.x * r8.w;
      r1.x = max(0, r1.x);
      r0.w = r0.w * r8.w;
      r7.xyz = r10.xyz * r0.www;
      r10.xyz = r1.xxx * r10.xyz;
      r0.w = 1 + -r6.w;
      r1.x = r0.w * r0.w;
      r1.x = r1.x * r1.x;
      r0.w = r1.x * r0.w;
      r11.xyz = float3(1,1,1) + -r6.xyz;
      r11.xyz = r11.xyz * r0.www + r6.xyz;
      r10.xyz = r11.xyz * r10.xyz;
      r7.xyz = r9.xyz * r7.xyz + r10.xyz;
      o0.xyz = float3(8,8,8) * r7.xyz;
      o0.w = 0;
      return;
    } else {
      r0.xyz = -_LightPosition.xyz + r0.xyz;
      r0.w = dot(r0.xyz, r0.xyz);
      r1.x = _LightPosition.w * _LightPosition.w;
      r3.z = max(0.100000001, r0.w);
      r1.x = r3.z / r1.x;
      r1.x = -r1.x * r1.x + 1;
      r1.x = max(0, r1.x);
      r1.x = r1.x * r1.x;
      r3.z = _LightPosition.w * _LightOtherParams.x + r3.z;
      r3.z = 1 / r3.z;
      r1.x = r3.z * r1.x;
      r3.z = cmp(r1.x != 0.000000);
      [branch] if (r3.z != 0) {
        r0.w = rsqrt(r0.w);
        r7.xyz = r0.xyz * r0.www;
        r9.xyz = _LightColor.xyz * r1.xxx;
        r1.x = dot(r4.xyz, -r7.xyz);
        r1.x = max(0, r1.x);
        r3.z = r2.w * r2.w;
        r3.z = r3.z * r3.z;
        r3.z = r3.z * r3.z;
        r10.xyz = r6.xyz * r3.zzz;
        [branch] if (r1.z != 0) {
          r1.z = cmp(_LightShapeParams.w >= 0);
          r5.w = 1 + -r3.w;
          r6.w = r5.w * r5.w;
          r7.w = cmp(r1.y < 0);
          r8.w = 9.99999975e-006 + -r1.y;
          r11.xyz = -r8.xyz * r8.www + r4.xyz;
          r11.xyz = r7.www ? r11.xyz : r4.xyz;
          r12.xyz = -r0.xyz * r0.www + -r8.xyz;
          r7.w = dot(r12.xyz, r12.xyz);
          r7.w = max(0.00100000005, r7.w);
          r7.w = rsqrt(r7.w);
          r12.xyz = r12.xyz * r7.www;
          r7.w = dot(r11.xyz, r12.xyz);
          r7.w = max(0, r7.w);
          r8.w = dot(-r7.xyz, r12.xyz);
          r8.w = max(0, r8.w);
          r5.w = -r5.w * r5.w + 1;
          r9.w = r4.w * r5.w + r6.w;
          r5.w = r1.x * r5.w + r6.w;
          r5.w = r5.w * r4.w;
          r5.w = r1.x * r9.w + r5.w;
          r5.w = 9.99999975e-006 + r5.w;
          r5.w = 0.5 / r5.w;
          r6.w = r6.w * r6.w;
          r9.w = r7.w * r6.w + -r7.w;
          r7.w = r9.w * r7.w + 1;
          r6.w = 0.318309873 * r6.w;
          r7.w = r7.w * r7.w + 1.00000001e-007;
          r6.w = r6.w / r7.w;
          r5.w = r6.w * r5.w;
          r5.w = r5.w * r1.x;
          r5.w = 3.14159274 * r5.w;
          r5.w = max(0, r5.w);
          r11.xyz = r5.www * r9.xyz;
          r5.w = 1 + -r8.w;
          r6.w = r5.w * r5.w;
          r6.w = r6.w * r6.w;
          r5.w = r6.w * r5.w;
          r12.xyz = -r6.xyz * r3.zzz + float3(1,1,1);
          r12.xyz = r12.xyz * r5.www + r10.xyz;
          r11.xyz = r12.xyz * r11.xyz;
          r1.z = r1.z ? 1.000000 : 0;
          r5.w = dot(r5.xyz, -r8.xyz);
          r6.w = cmp(r5.w < 0);
          r5.w = 9.99999975e-006 + -r5.w;
          r12.xyz = -r8.xyz * r5.www + r5.xyz;
          r12.xyz = r6.www ? r12.xyz : r5.xyz;
          r5.w = dot(r12.xyz, -r7.xyz);
          r3.x = r5.w * 0.5 + 0.5;
          r12.xyz = SAMPLE_TEXTURE2D_LOD(_BT_PreIntegratedSSS, sampler_BT_PreIntegratedSSS, r3.xy, 0).xyz;
          r12.xyz = r12.xyz * r9.xyz;
          r12.xyz = r12.xyz * r2.xyz;
          r11.xyz = r11.xyz * r1.zzz + r12.xyz;
        } else {
          [branch] if (r1.w != 0) {
            r1.z = r3.y * 10 + 5;
            r1.w = dot(r5.xyz, -r7.xyz);
            r3.x = -r1.w * r1.w + 1;
            r3.x = sqrt(r3.x);
            r3.y = dot(r5.xyz, -r8.xyz);
            r5.x = -r3.y * r3.y + 1;
            r5.yz = float2(0.0349065885,-0.052359879) * r1.zz;
            sincos(r5.y, r12.x, r13.x);
            r1.z = r12.x * r3.x;
            r1.z = -r1.w * r13.x + -r1.z;
            r5.y = -r1.z * r1.z + 1;
            r5.xy = sqrt(r5.xy);
            r5.y = r5.y * r5.x;
            r1.z = r1.z * r3.y + r5.y;
            sincos(r5.z, r12.x, r13.x);
            r5.y = r12.x * r3.x;
            r1.w = -r1.w * r13.x + -r5.y;
            r5.y = -r1.w * r1.w + 1;
            r5.y = sqrt(r5.y);
            r5.x = r5.y * r5.x;
            r1.w = r1.w * r3.y + r5.x;
            r1.zw = max(float2(0,0), r1.zw);
            r3.x = 0.00999999978 * r3.x;
            r1.z = log2(r1.z);
            r1.z = 30.3999996 * r1.z;
            r1.z = exp2(r1.z);
            r1.w = log2(r1.w);
            r1.zw = float2(0.0500000007,15.8000002) * r1.zw;
            r1.w = exp2(r1.w);
            r1.w = 0.100000001 * r1.w;
            r5.xyz = r3.xxx * r9.xyz;
            r12.xyz = r1.zzz * r9.xyz;
            r12.xyz = r12.xyz * r3.www;
            r5.xyz = r5.xyz * r2.xyz + r12.xyz;
            r12.xyz = r1.www * r9.xyz;
            r12.xyz = r12.xyz * r2.xyz;
            r5.xyz = r12.xyz * r3.www + r5.xyz;
            r1.z = 1 + -r3.w;
            r1.z = r1.z * r1.z;
            r12.xyz = -r0.xyz * r0.www + -r8.xyz;
            r1.w = dot(r12.xyz, r12.xyz);
            r1.w = max(0.00100000005, r1.w);
            r1.w = rsqrt(r1.w);
            r12.xyz = r12.xyz * r1.www;
            r1.w = dot(-r7.xyz, r12.xyz);
            r1.w = max(0, r1.w);
            r3.x = 0.5 * r1.z;
            r3.y = r1.z * -0.337748349 + 1;
            r5.w = 1 + -r1.x;
            r6.w = r5.w * r5.w;
            r6.w = r6.w * r6.w;
            r5.w = r6.w * r5.w;
            r6.w = 1 + -r4.w;
            r7.w = r6.w * r6.w;
            r7.w = r7.w * r7.w;
            r6.w = r7.w * r6.w;
            r7.w = r1.w + r1.w;
            r1.w = r7.w * r1.w;
            r1.z = r1.w * r1.z + r3.x;
            r1.z = -1 + r1.z;
            r1.w = r1.z * r5.w + 1;
            r1.z = r1.z * r6.w + 1;
            r1.z = r1.w * r1.z;
            r1.z = r1.z * r3.y;
            r1.z = r1.z * r1.x;
            r12.xyz = r9.xyz * r1.zzz;
            r12.xyz = r12.xyz * r2.xyz;
            r5.xyz = r12.xyz * float3(0.25,0.25,0.25) + r5.xyz;
            r1.z = r2.w * 2.75 + 0.25;
            r11.xyz = r5.xyz * r1.zzz;
          } else {
            r1.z = cmp(_LightShapeParams.w >= 0);
            r1.w = 1 + -r3.w;
            r2.w = r1.w * r1.w;
            r3.x = cmp(r1.y < 0);
            r1.y = 9.99999975e-006 + -r1.y;
            r5.xyz = -r8.xyz * r1.yyy + r4.xyz;
            r3.xyw = r3.xxx ? r5.xyz : r4.xyz;
            r0.xyz = -r0.xyz * r0.www + -r8.xyz;
            r0.w = dot(r0.xyz, r0.xyz);
            r0.w = max(0.00100000005, r0.w);
            r0.w = rsqrt(r0.w);
            r0.xyz = r0.xyz * r0.www;
            r0.w = dot(r3.xyw, r0.xyz);
            r0.x = dot(-r7.xyz, r0.xyz);
            r0.xw = max(float2(0,0), r0.xw);
            r0.y = -r1.w * r1.w + 1;
            r0.z = r4.w * r0.y + r2.w;
            r0.y = r1.x * r0.y + r2.w;
            r0.y = r4.w * r0.y;
            r0.y = r1.x * r0.z + r0.y;
            r0.y = 9.99999975e-006 + r0.y;
            r0.y = 0.5 / r0.y;
            r0.z = r2.w * r2.w;
            r1.y = r0.w * r0.z + -r0.w;
            r0.w = r1.y * r0.w + 1;
            r0.z = 0.318309873 * r0.z;
            r0.w = r0.w * r0.w + 1.00000001e-007;
            r0.z = r0.z / r0.w;
            r0.w = 0.5 * r2.w;
            r1.y = r2.w * -0.337748349 + 1;
            r1.w = 1 + -r1.x;
            r3.x = r1.w * r1.w;
            r3.x = r3.x * r3.x;
            r1.w = r3.x * r1.w;
            r3.x = 1 + -r4.w;
            r3.y = r3.x * r3.x;
            r3.y = r3.y * r3.y;
            r3.x = r3.y * r3.x;
            r3.y = r0.x + r0.x;
            r3.y = r3.y * r0.x;
            r0.w = r3.y * r2.w + r0.w;
            r0.w = -1 + r0.w;
            r1.w = r0.w * r1.w + 1;
            r0.w = r0.w * r3.x + 1;
            r0.w = r1.w * r0.w;
            r0.w = r0.w * r1.y;
            r0.y = r0.y * r0.z;
            r0.yz = r0.yw * r1.xx;
            r0.y = 3.14159274 * r0.y;
            r0.y = max(0, r0.y);
            r1.xyw = r9.xyz * r0.zzz;
            r0.yzw = r0.yyy * r9.xyz;
            r0.x = 1 + -r0.x;
            r2.w = r0.x * r0.x;
            r2.w = r2.w * r2.w;
            r0.x = r2.w * r0.x;
            r3.xyz = -r6.xyz * r3.zzz + float3(1,1,1);
            r3.xyz = r3.xyz * r0.xxx + r10.xyz;
            r0.xyz = r3.xyz * r0.yzw;
            r0.w = r1.z ? 1.000000 : 0;
            r0.xyz = r0.xyz * r0.www;
            r11.xyz = r2.xyz * r1.xyw + r0.xyz;
          }
        }
      } else {
        r11.xyz = float3(0,0,0);
      }
      o0.xyz = float3(8,8,8) * r11.xyz;
      o0.w = 0;
      return;
    }
  }
  return;
// END retail body
            }

            void BTPortraitPointLegacy(float4 v1, float3 v2, float4 BT_G0, float4 BT_G1, float4 BT_G2, float BT_DEPTH,
                float4 _LightColor, float4 _LightOtherParams, float4 _LightShapeParams, float4 _LightPosition, float4x4 _LightMatrix, inout float4 o0)
            {
// BEGIN retail body (U6 lighting/bt-lightlegacy.shader ps_bcaca3a68e5494e2_impl, lines 2262-2921)
  float4 r0,r1,r2,r3,r4,r5,r6,r7,r8,r9,r10,r11,r12,r13,r14,r15;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.x = _ProjectionParams.z / v2.z;
  r0.xyz = v2.xyz * r0.xxx;
  r1.xy = v1.xy / v1.ww;
  r2.xyzw = BT_G0.xyzw;
  r3.xyzw = BT_G1.xwyz;
  r4.xyzw = BT_G2.xyzw;
  r1.zw = cmp(r4.ww == float2(0.666666687,0.333333343));
  r0.w = (int)r1.w | (int)r1.z;
  r5.xy = r3.xz * float2(2,2) + float2(-1,-1);
  r6.xyz = float3(1,1,1) + -abs(r5.xyx);
  r7.z = r6.x + -abs(r5.y);
  r3.z = cmp(r7.z >= 0);
  r5.zw = cmp(r5.xy >= float2(0,0));
  r5.zw = r5.zw ? float2(1,1) : float2(-1,-1);
  r5.zw = r6.yz * r5.zw;
  r7.xy = r3.zz ? r5.xy : r5.zw;
  r3.z = dot(r7.xyz, r7.xyz);
  r3.z = rsqrt(r3.z);
  r5.xyz = r7.xyz * r3.zzz;
  r6.xyz = float3(0.980400026,0.980400026,0.980400026) * r2.xyz;
  r7.xyz = float3(-0.0399999991,-0.0399999991,-0.0399999991) + r2.xyz;
  r7.xyz = r3.xxx * r7.xyz + float3(0.0399999991,0.0399999991,0.0399999991);
  r3.z = -r3.x * 0.959999979 + 0.959999979;
  r2.xyz = r3.zzz * r2.xyz;
  r2.xyz = r0.www ? r6.xyz : r2.xyz;
  r6.xyz = r0.www ? float3(0.0195999984,0.0195999984,0.0195999984) : r7.xyz;
  r5.xyz = asfloat((int3)r0.www & asint(r5.xyz));
  r4.xyz = r4.xyz * float3(2,2,2) + float3(-1,-1,-1);
  r0.w = BT_DEPTH.x;
  r0.w = _ZBufferParams.x * r0.w + _ZBufferParams.y;
  r0.w = 1 / r0.w;
  r0.xyz = r0.xyz * r0.www;
  r7.xyzw = float4(unity_CameraToWorld[0][1], unity_CameraToWorld[1][1], unity_CameraToWorld[2][1], unity_CameraToWorld[3][1]) * r0.yyyy;
  r7.xyzw = float4(unity_CameraToWorld[0][0], unity_CameraToWorld[1][0], unity_CameraToWorld[2][0], unity_CameraToWorld[3][0]) * r0.xxxx + r7.xyzw;
  r0.xyzw = float4(unity_CameraToWorld[0][2], unity_CameraToWorld[1][2], unity_CameraToWorld[2][2], unity_CameraToWorld[3][2]) * r0.zzzz + r7.xyzw;
  r0.xyzw = float4(unity_CameraToWorld[0][3], unity_CameraToWorld[1][3], unity_CameraToWorld[2][3], unity_CameraToWorld[3][3]) + r0.xyzw;
  r7.xyz = -_WorldSpaceCameraPos.xyz + r0.xyz;
  r1.x = dot(r7.xyz, r7.xyz);
  r1.x = rsqrt(r1.x);
  r8.xyz = r7.xyz * r1.xxx;
  r1.y = dot(r4.xyz, -r8.xyz);
  r3.z = max(0, r1.y);
  r4.w = min(1, r3.z);
  r5.w = cmp(_LightOtherParams.y == 1.000000);
  [branch] if (r5.w != 0) {
    r5.w = frac(_LightOtherParams.x);
    r9.xyz = -_LightPosition.xyz + r0.xyz;
    r6.w = dot(r9.xyz, r9.xyz);
    r7.w = _LightPosition.w * _LightPosition.w;
    r10.xyzw = float4(_LightMatrix[0][1], _LightMatrix[1][1], _LightMatrix[2][1], _LightMatrix[3][1]) * r0.yyyy;
    r10.xyzw = float4(_LightMatrix[0][0], _LightMatrix[1][0], _LightMatrix[2][0], _LightMatrix[3][0]) * r0.xxxx + r10.xyzw;
    r10.xyzw = float4(_LightMatrix[0][2], _LightMatrix[1][2], _LightMatrix[2][2], _LightMatrix[3][2]) * r0.zzzz + r10.xyzw;
    r10.xyzw = float4(_LightMatrix[0][3], _LightMatrix[1][3], _LightMatrix[2][3], _LightMatrix[3][3]) * r0.wwww + r10.xyzw;
    r0.w = max(0.100000001, r6.w);
    r7.w = r0.w / r7.w;
    r7.w = -r7.w * r7.w + 1;
    r7.w = max(0, r7.w);
    r7.w = r7.w * r7.w;
    r0.w = _LightPosition.w * r5.w + r0.w;
    r0.w = 1 / r0.w;
    r0.w = r0.w * r7.w;
    r10.xyz = r10.xyz / r10.www;
    r5.w = cmp(0 >= r10.z);
    r10.zw = cmp(float2(1,1) < r10.xy);
    r5.w = (int)r5.w | (int)r10.z;
    r11.xy = cmp(r10.xy < float2(-1,-1));
    r5.w = (int)r5.w | (int)r11.x;
    r5.w = (int)r10.w | (int)r5.w;
    r5.w = (int)r11.y | (int)r5.w;
    r7.w = _LightShapeParams.x / _LightShapeParams.y;
    r7.w = min(0.99000001, r7.w);
    r8.w = dot(r10.xy, r10.xy);
    r8.w = sqrt(r8.w);
    r8.w = min(1, r8.w);
    r7.w = -1 + r7.w;
    r8.w = -1 + r8.w;
    r7.w = 1 / r7.w;
    r7.w = r8.w * r7.w;
    r7.w = min(1, r7.w);
    r8.w = r7.w * -2 + 3;
    r7.w = r7.w * r7.w;
    r7.w = r8.w * r7.w;
    r8.w = cmp(r7.w != 0.000000);
    r7.w = r8.w ? r7.w : 0;
    r5.w = r5.w ? 0 : r7.w;
    r0.w = r5.w * r0.w;
    r5.w = cmp(r0.w != 0.000000);
    [branch] if (r5.w != 0) {
      r5.w = rsqrt(r6.w);
      r10.xyz = r9.xyz * r5.www;
      r11.xyz = _LightColor.xyz * r0.www;
      r0.w = dot(r4.xyz, -r10.xyz);
      r0.w = max(0, r0.w);
      r6.w = r2.w * r2.w;
      r6.w = r6.w * r6.w;
      r6.w = r6.w * r6.w;
      r12.xyz = r6.xyz * r6.www;
      [branch] if (r1.z != 0) {
        r7.w = cmp(_LightShapeParams.w >= 0);
        r8.w = 1 + -r3.w;
        r9.w = r8.w * r8.w;
        r10.w = cmp(r1.y < 0);
        r11.w = 9.99999975e-006 + -r1.y;
        r13.xyz = -r8.xyz * r11.www + r4.xyz;
        r13.xyz = r10.www ? r13.xyz : r4.xyz;
        r14.xyz = -r9.xyz * r5.www + -r8.xyz;
        r10.w = dot(r14.xyz, r14.xyz);
        r10.w = max(0.00100000005, r10.w);
        r10.w = rsqrt(r10.w);
        r14.xyz = r14.xyz * r10.www;
        r10.w = dot(r13.xyz, r14.xyz);
        r10.w = max(0, r10.w);
        r11.w = dot(-r10.xyz, r14.xyz);
        r11.w = max(0, r11.w);
        r8.w = -r8.w * r8.w + 1;
        r12.w = r4.w * r8.w + r9.w;
        r8.w = r0.w * r8.w + r9.w;
        r8.w = r8.w * r4.w;
        r8.w = r0.w * r12.w + r8.w;
        r8.w = 9.99999975e-006 + r8.w;
        r8.w = 0.5 / r8.w;
        r9.w = r9.w * r9.w;
        r12.w = r10.w * r9.w + -r10.w;
        r10.w = r12.w * r10.w + 1;
        r9.w = 0.318309873 * r9.w;
        r10.w = r10.w * r10.w + 1.00000001e-007;
        r9.w = r9.w / r10.w;
        r8.w = r9.w * r8.w;
        r8.w = 3.14159274 * r8.w;
        r8.w = r8.w * r0.w;
        r8.w = max(0, r8.w);
        r13.xyz = r8.www * r11.xyz;
        r8.w = 1 + -r11.w;
        r9.w = r8.w * r8.w;
        r9.w = r9.w * r9.w;
        r8.w = r9.w * r8.w;
        r14.xyz = -r6.xyz * r6.www + float3(1,1,1);
        r14.xyz = r14.xyz * r8.www + r12.xyz;
        r13.xyz = r14.xyz * r13.xyz;
        r7.w = r7.w ? 1.000000 : 0;
        r8.w = dot(r5.xyz, -r8.xyz);
        r9.w = cmp(r8.w < 0);
        r8.w = 9.99999975e-006 + -r8.w;
        r14.xyz = -r8.xyz * r8.www + r5.xyz;
        r14.xyz = r9.www ? r14.xyz : r5.xyz;
        r8.w = dot(r14.xyz, -r10.xyz);
        r3.x = r8.w * 0.5 + 0.5;
        r14.xyz = SAMPLE_TEXTURE2D_LOD(_BT_PreIntegratedSSS, sampler_BT_PreIntegratedSSS, r3.xy, 0).xyz;
        r14.xyz = r14.xyz * r11.xyz;
        r14.xyz = r14.xyz * r2.xyz;
        r13.xyz = r13.xyz * r7.www + r14.xyz;
      } else {
        [branch] if (r1.w != 0) {
          r7.w = r3.y * 10 + 5;
          r8.w = dot(r5.xyz, -r10.xyz);
          r9.w = -r8.w * r8.w + 1;
          r9.w = sqrt(r9.w);
          r10.w = dot(r5.xyz, -r8.xyz);
          r11.w = -r10.w * r10.w + 1;
          r11.w = sqrt(r11.w);
          r14.xy = float2(0.0349065885,-0.052359879) * r7.ww;
          sincos(r14.x, r14.x, r15.x);
          r7.w = r14.x * r9.w;
          r7.w = -r8.w * r15.x + -r7.w;
          r12.w = -r7.w * r7.w + 1;
          r12.w = sqrt(r12.w);
          r12.w = r12.w * r11.w;
          r7.w = r7.w * r10.w + r12.w;
          r7.w = max(0, r7.w);
          sincos(r14.y, r14.x, r15.x);
          r12.w = r14.x * r9.w;
          r8.w = -r8.w * r15.x + -r12.w;
          r12.w = -r8.w * r8.w + 1;
          r12.w = sqrt(r12.w);
          r11.w = r12.w * r11.w;
          r8.w = r8.w * r10.w + r11.w;
          r8.w = max(0, r8.w);
          r9.w = 0.00999999978 * r9.w;
          r7.w = log2(r7.w);
          r7.w = 30.3999996 * r7.w;
          r7.w = exp2(r7.w);
          r7.w = 0.0500000007 * r7.w;
          r8.w = log2(r8.w);
          r8.w = 15.8000002 * r8.w;
          r8.w = exp2(r8.w);
          r8.w = 0.100000001 * r8.w;
          r14.xyz = r9.www * r11.xyz;
          r15.xyz = r7.www * r11.xyz;
          r15.xyz = r15.xyz * r3.www;
          r15.xyz = float3(1.5,1.5,1.5) * r15.xyz;
          r14.xyz = r14.xyz * r2.xyz + r15.xyz;
          r15.xyz = r8.www * r11.xyz;
          r15.xyz = r15.xyz * r2.xyz;
          r15.xyz = r15.xyz * r3.www;
          r14.xyz = r15.xyz * float3(1.5,1.5,1.5) + r14.xyz;
          r7.w = 1 + -r3.w;
          r7.w = r7.w * r7.w;
          r15.xyz = -r9.xyz * r5.www + -r8.xyz;
          r8.w = dot(r15.xyz, r15.xyz);
          r8.w = max(0.00100000005, r8.w);
          r8.w = rsqrt(r8.w);
          r15.xyz = r15.xyz * r8.www;
          r8.w = dot(-r10.xyz, r15.xyz);
          r8.w = max(0, r8.w);
          r9.w = 0.5 * r7.w;
          r10.w = r7.w * -0.337748349 + 1;
          r11.w = 1 + -r0.w;
          r12.w = r11.w * r11.w;
          r12.w = r12.w * r12.w;
          r11.w = r12.w * r11.w;
          r12.w = 1 + -r4.w;
          r13.w = r12.w * r12.w;
          r13.w = r13.w * r13.w;
          r12.w = r13.w * r12.w;
          r13.w = r8.w + r8.w;
          r8.w = r13.w * r8.w;
          r7.w = r8.w * r7.w + r9.w;
          r7.w = -1 + r7.w;
          r8.w = r7.w * r11.w + 1;
          r7.w = r7.w * r12.w + 1;
          r7.w = r8.w * r7.w;
          r7.w = r7.w * r10.w;
          r7.w = r7.w * r0.w;
          r15.xyz = r11.xyz * r7.www;
          r15.xyz = r15.xyz * r2.xyz;
          r14.xyz = r15.xyz * float3(0.25,0.25,0.25) + r14.xyz;
          r7.w = r2.w * 0.75 + 0.25;
          r13.xyz = r14.xyz * r7.www;
        } else {
          r7.w = cmp(_LightShapeParams.w >= 0);
          r8.w = 1 + -r3.w;
          r9.w = r8.w * r8.w;
          r10.w = cmp(r1.y < 0);
          r11.w = 9.99999975e-006 + -r1.y;
          r14.xyz = -r8.xyz * r11.www + r4.xyz;
          r14.xyz = r10.www ? r14.xyz : r4.xyz;
          r9.xyz = -r9.xyz * r5.www + -r8.xyz;
          r5.w = dot(r9.xyz, r9.xyz);
          r5.w = max(0.00100000005, r5.w);
          r5.w = rsqrt(r5.w);
          r9.xyz = r9.xyz * r5.www;
          r5.w = dot(r14.xyz, r9.xyz);
          r5.w = max(0, r5.w);
          r9.x = dot(-r10.xyz, r9.xyz);
          r9.x = max(0, r9.x);
          r8.w = -r8.w * r8.w + 1;
          r9.y = r4.w * r8.w + r9.w;
          r8.w = r0.w * r8.w + r9.w;
          r8.w = r8.w * r4.w;
          r8.w = r0.w * r9.y + r8.w;
          r8.w = 9.99999975e-006 + r8.w;
          r8.w = 0.5 / r8.w;
          r9.y = r9.w * r9.w;
          r9.z = r5.w * r9.y + -r5.w;
          r5.w = r9.z * r5.w + 1;
          r9.y = 0.318309873 * r9.y;
          r5.w = r5.w * r5.w + 1.00000001e-007;
          r5.w = r9.y / r5.w;
          r9.y = 0.5 * r9.w;
          r9.z = r9.w * -0.337748349 + 1;
          r10.x = 1 + -r0.w;
          r10.y = r10.x * r10.x;
          r10.y = r10.y * r10.y;
          r10.x = r10.y * r10.x;
          r10.y = 1 + -r4.w;
          r10.z = r10.y * r10.y;
          r10.z = r10.z * r10.z;
          r10.y = r10.z * r10.y;
          r10.z = r9.x + r9.x;
          r10.z = r10.z * r9.x;
          r9.y = r10.z * r9.w + r9.y;
          r9.y = -1 + r9.y;
          r9.w = r9.y * r10.x + 1;
          r9.y = r9.y * r10.y + 1;
          r9.y = r9.w * r9.y;
          r9.y = r9.y * r9.z;
          r5.w = r8.w * r5.w;
          r5.w = 3.14159274 * r5.w;
          r5.w = r5.w * r0.w;
          r5.w = max(0, r5.w);
          r0.w = r9.y * r0.w;
          r9.yzw = r11.xyz * r0.www;
          r10.xyz = r5.www * r11.xyz;
          r0.w = 1 + -r9.x;
          r5.w = r0.w * r0.w;
          r5.w = r5.w * r5.w;
          r0.w = r5.w * r0.w;
          r11.xyz = -r6.xyz * r6.www + float3(1,1,1);
          r11.xyz = r11.xyz * r0.www + r12.xyz;
          r10.xyz = r11.xyz * r10.xyz;
          r0.w = r7.w ? 1.000000 : 0;
          r10.xyz = r10.xyz * r0.www;
          r13.xyz = r2.xyz * r9.yzw + r10.xyz;
        }
      }
    } else {
      r13.xyz = float3(0,0,0);
    }
    o0.xyz = float3(8,8,8) * r13.xyz;
    o0.w = 0;
    return;
  } else {
    r0.w = cmp(_LightOtherParams.y == 3.000000);
    [branch] if (r0.w != 0) {
      r0.w = _LightPosition.w * _LightPosition.w;
      r0.w = 1 / r0.w;
      r9.xyz = float3(25,25,25) * r2.xyz;
      r10.xyz = _LightShapeParams.xyz * _LightOtherParams.xxx + _LightPosition.xyz;
      r5.w = r1.y + r1.y;
      r11.xyz = r4.xyz * -r5.www + -r8.xyz;
      r12.xyz = _LightPosition.xyz + -r0.xyz;
      r10.xyz = r10.xyz + -r0.xyz;
      r5.w = dot(r12.xyz, r12.xyz);
      r6.w = sqrt(r5.w);
      r7.w = dot(r10.xyz, r10.xyz);
      r7.w = sqrt(r7.w);
      r8.w = dot(r12.xyz, r4.xyz);
      r9.w = r6.w + r6.w;
      r8.w = r8.w / r9.w;
      r9.w = dot(r10.xyz, r4.xyz);
      r10.w = r7.w + r7.w;
      r9.w = r9.w / r10.w;
      r8.w = saturate(r9.w + r8.w);
      r13.xyz = r10.xyz + -r12.xyz;
      r9.w = dot(r11.xyz, r12.xyz);
      r10.w = dot(r11.xyz, r13.xyz);
      r11.w = dot(r12.xyz, r13.xyz);
      r12.w = dot(r13.xyz, r13.xyz);
      r5.w = r10.w * r5.w;
      r5.w = r11.w * r9.w + -r5.w;
      r9.w = r12.w * r9.w;
      r9.w = r11.w * r10.w + -r9.w;
      r5.w = saturate(r5.w / r9.w);
      r14.xyz = r13.yzx * r12.zxy;
      r14.xyz = r12.yzx * r13.zxy + -r14.xyz;
      r15.xyz = r13.zxy * r11.yzx;
      r15.xyz = r13.yzx * r11.zxy + -r15.xyz;
      r9.w = dot(r14.xyz, r15.xyz);
      r10.w = 1 + -r5.w;
      r9.w = cmp(r9.w >= 0);
      r9.w = r9.w ? 1.000000 : 0;
      r5.w = -r10.w + r5.w;
      r5.w = r9.w * r5.w + r10.w;
      r13.xyz = r13.xyz * r5.www + r12.xyz;
      r5.w = dot(r13.xyz, r11.xyz);
      r11.xyz = r5.www * r11.xyz + -r13.xyz;
      r5.w = dot(r11.xyz, r11.xyz);
      r5.w = sqrt(r5.w);
      r5.w = 0.100000001 / r5.w;
      r5.w = min(1, r5.w);
      r11.xyz = r11.xyz * r5.www + r13.xyz;
      r5.w = dot(r11.xyz, r11.xyz);
      r5.w = sqrt(r5.w);
      r11.xyz = r11.xyz / r5.www;
      r9.w = dot(r12.xyz, r10.xyz);
      r6.w = r6.w * r7.w + r9.w;
      r6.w = 0.5 * r6.w;
      r0.w = r6.w * r0.w;
      r0.w = sqrt(r0.w);
      r6.w = r0.w * 4 + 1;
      r6.w = r6.w * r6.w;
      r6.w = 1 / r6.w;
      r6.w = -0.0399999991 + r6.w;
      r6.w = 1.04166675 * r6.w;
      r0.w = cmp(r0.w >= 1);
      r10.xyz = _LightColor.xyz * r6.www;
      r10.xyz = r0.www ? float3(0,0,0) : r10.xyz;
      r0.w = 1 + -r3.w;
      r7.xyz = -r7.xyz * r1.xxx + r11.xyz;
      r1.x = dot(r7.xyz, r7.xyz);
      r1.x = max(0.00100000005, r1.x);
      r1.x = rsqrt(r1.x);
      r7.xyz = r7.xyz * r1.xxx;
      r1.x = dot(r4.xyz, r7.xyz);
      r1.x = max(0, r1.x);
      r6.w = dot(r11.xyz, r7.xyz);
      r6.w = max(0, r6.w);
      r7.x = r0.w * r0.w;
      r7.y = 0.5 * r7.x;
      r7.z = -r7.x * 0.5 + 1;
      r7.w = r8.w * r7.z + r7.y;
      r7.y = r3.z * r7.z + r7.y;
      r7.y = r7.w * r7.y + 9.99999975e-006;
      r7.y = 1 / r7.y;
      r7.z = r7.x * r7.x;
      r1.x = r1.x * r1.x;
      r7.x = r7.x * r7.x + -1;
      r1.x = r1.x * r7.x + 1;
      r1.x = max(9.99999997e-007, r1.x);
      r5.w = r5.w + r5.w;
      r5.w = 0.100000001 / r5.w;
      r5.w = r0.w * r0.w + r5.w;
      r5.w = min(1, r5.w);
      r5.w = r5.w * r5.w;
      r7.x = r7.z * r7.z;
      r7.z = 3.14159274 * r1.x;
      r1.x = r7.z * r1.x;
      r1.x = r1.x * r5.w;
      r1.x = r7.x / r1.x;
      r5.w = 1 + -r8.w;
      r7.x = r5.w * r5.w;
      r7.x = r7.x * r7.x;
      r5.w = r7.x * r5.w;
      r3.z = 1 + -r3.z;
      r7.x = r3.z * r3.z;
      r7.x = r7.x * r7.x;
      r3.z = r7.x * r3.z;
      r7.x = r6.w + r6.w;
      r7.x = r7.x * r6.w;
      r0.w = r7.x * r0.w + -0.5;
      r5.w = r0.w * r5.w + 1;
      r0.w = r0.w * r3.z + 1;
      r0.w = r5.w * r0.w;
      r1.x = r7.y * r1.x;
      r1.x = 0.785398185 * r1.x;
      r1.x = r1.x * r8.w;
      r1.x = max(0, r1.x);
      r0.w = r0.w * r8.w;
      r7.xyz = r10.xyz * r0.www;
      r10.xyz = r1.xxx * r10.xyz;
      r0.w = 1 + -r6.w;
      r1.x = r0.w * r0.w;
      r1.x = r1.x * r1.x;
      r0.w = r1.x * r0.w;
      r11.xyz = float3(1,1,1) + -r6.xyz;
      r11.xyz = r11.xyz * r0.www + r6.xyz;
      r10.xyz = r11.xyz * r10.xyz;
      r7.xyz = r9.xyz * r7.xyz + r10.xyz;
      o0.xyz = float3(8,8,8) * r7.xyz;
      o0.w = 0;
      return;
    } else {
      r0.xyz = -_LightPosition.xyz + r0.xyz;
      r0.w = dot(r0.xyz, r0.xyz);
      r1.x = _LightPosition.w * _LightPosition.w;
      r3.z = max(0.100000001, r0.w);
      r1.x = r3.z / r1.x;
      r1.x = -r1.x * r1.x + 1;
      r1.x = max(0, r1.x);
      r1.x = r1.x * r1.x;
      r3.z = _LightPosition.w * _LightOtherParams.x + r3.z;
      r3.z = 1 / r3.z;
      r1.x = r3.z * r1.x;
      r3.z = cmp(r1.x != 0.000000);
      [branch] if (r3.z != 0) {
        r0.w = rsqrt(r0.w);
        r7.xyz = r0.xyz * r0.www;
        r9.xyz = _LightColor.xyz * r1.xxx;
        r1.x = dot(r4.xyz, -r7.xyz);
        r1.x = max(0, r1.x);
        r3.z = r2.w * r2.w;
        r3.z = r3.z * r3.z;
        r3.z = r3.z * r3.z;
        r10.xyz = r6.xyz * r3.zzz;
        [branch] if (r1.z != 0) {
          r1.z = cmp(_LightShapeParams.w >= 0);
          r5.w = 1 + -r3.w;
          r6.w = r5.w * r5.w;
          r7.w = cmp(r1.y < 0);
          r8.w = 9.99999975e-006 + -r1.y;
          r11.xyz = -r8.xyz * r8.www + r4.xyz;
          r11.xyz = r7.www ? r11.xyz : r4.xyz;
          r12.xyz = -r0.xyz * r0.www + -r8.xyz;
          r7.w = dot(r12.xyz, r12.xyz);
          r7.w = max(0.00100000005, r7.w);
          r7.w = rsqrt(r7.w);
          r12.xyz = r12.xyz * r7.www;
          r7.w = dot(r11.xyz, r12.xyz);
          r7.w = max(0, r7.w);
          r8.w = dot(-r7.xyz, r12.xyz);
          r8.w = max(0, r8.w);
          r5.w = -r5.w * r5.w + 1;
          r9.w = r4.w * r5.w + r6.w;
          r5.w = r1.x * r5.w + r6.w;
          r5.w = r5.w * r4.w;
          r5.w = r1.x * r9.w + r5.w;
          r5.w = 9.99999975e-006 + r5.w;
          r5.w = 0.5 / r5.w;
          r6.w = r6.w * r6.w;
          r9.w = r7.w * r6.w + -r7.w;
          r7.w = r9.w * r7.w + 1;
          r6.w = 0.318309873 * r6.w;
          r7.w = r7.w * r7.w + 1.00000001e-007;
          r6.w = r6.w / r7.w;
          r5.w = r6.w * r5.w;
          r5.w = 3.14159274 * r5.w;
          r5.w = r5.w * r1.x;
          r5.w = max(0, r5.w);
          r11.xyz = r5.www * r9.xyz;
          r5.w = 1 + -r8.w;
          r6.w = r5.w * r5.w;
          r6.w = r6.w * r6.w;
          r5.w = r6.w * r5.w;
          r12.xyz = -r6.xyz * r3.zzz + float3(1,1,1);
          r12.xyz = r12.xyz * r5.www + r10.xyz;
          r11.xyz = r12.xyz * r11.xyz;
          r1.z = r1.z ? 1.000000 : 0;
          r5.w = dot(r5.xyz, -r8.xyz);
          r6.w = cmp(r5.w < 0);
          r5.w = 9.99999975e-006 + -r5.w;
          r12.xyz = -r8.xyz * r5.www + r5.xyz;
          r12.xyz = r6.www ? r12.xyz : r5.xyz;
          r5.w = dot(r12.xyz, -r7.xyz);
          r3.x = r5.w * 0.5 + 0.5;
          r12.xyz = SAMPLE_TEXTURE2D_LOD(_BT_PreIntegratedSSS, sampler_BT_PreIntegratedSSS, r3.xy, 0).xyz;
          r12.xyz = r12.xyz * r9.xyz;
          r12.xyz = r12.xyz * r2.xyz;
          r11.xyz = r11.xyz * r1.zzz + r12.xyz;
        } else {
          [branch] if (r1.w != 0) {
            r1.z = r3.y * 10 + 5;
            r1.w = dot(r5.xyz, -r7.xyz);
            r3.x = -r1.w * r1.w + 1;
            r3.x = sqrt(r3.x);
            r3.y = dot(r5.xyz, -r8.xyz);
            r5.x = -r3.y * r3.y + 1;
            r5.yz = float2(0.0349065885,-0.052359879) * r1.zz;
            sincos(r5.y, r12.x, r13.x);
            r1.z = r12.x * r3.x;
            r1.z = -r1.w * r13.x + -r1.z;
            r5.y = -r1.z * r1.z + 1;
            r5.xy = sqrt(r5.xy);
            r5.y = r5.y * r5.x;
            r1.z = r1.z * r3.y + r5.y;
            sincos(r5.z, r12.x, r13.x);
            r5.y = r12.x * r3.x;
            r1.w = -r1.w * r13.x + -r5.y;
            r5.y = -r1.w * r1.w + 1;
            r5.y = sqrt(r5.y);
            r5.x = r5.y * r5.x;
            r1.w = r1.w * r3.y + r5.x;
            r1.zw = max(float2(0,0), r1.zw);
            r3.x = 0.00999999978 * r3.x;
            r1.z = log2(r1.z);
            r1.z = 30.3999996 * r1.z;
            r1.z = exp2(r1.z);
            r1.w = log2(r1.w);
            r1.zw = float2(0.0500000007,15.8000002) * r1.zw;
            r1.w = exp2(r1.w);
            r1.w = 0.100000001 * r1.w;
            r5.xyz = r3.xxx * r9.xyz;
            r12.xyz = r1.zzz * r9.xyz;
            r12.xyz = r12.xyz * r3.www;
            r12.xyz = float3(1.5,1.5,1.5) * r12.xyz;
            r5.xyz = r5.xyz * r2.xyz + r12.xyz;
            r12.xyz = r1.www * r9.xyz;
            r12.xyz = r12.xyz * r2.xyz;
            r12.xyz = r12.xyz * r3.www;
            r5.xyz = r12.xyz * float3(1.5,1.5,1.5) + r5.xyz;
            r1.z = 1 + -r3.w;
            r1.z = r1.z * r1.z;
            r12.xyz = -r0.xyz * r0.www + -r8.xyz;
            r1.w = dot(r12.xyz, r12.xyz);
            r1.w = max(0.00100000005, r1.w);
            r1.w = rsqrt(r1.w);
            r12.xyz = r12.xyz * r1.www;
            r1.w = dot(-r7.xyz, r12.xyz);
            r1.w = max(0, r1.w);
            r3.x = 0.5 * r1.z;
            r3.y = r1.z * -0.337748349 + 1;
            r5.w = 1 + -r1.x;
            r6.w = r5.w * r5.w;
            r6.w = r6.w * r6.w;
            r5.w = r6.w * r5.w;
            r6.w = 1 + -r4.w;
            r7.w = r6.w * r6.w;
            r7.w = r7.w * r7.w;
            r6.w = r7.w * r6.w;
            r7.w = r1.w + r1.w;
            r1.w = r7.w * r1.w;
            r1.z = r1.w * r1.z + r3.x;
            r1.z = -1 + r1.z;
            r1.w = r1.z * r5.w + 1;
            r1.z = r1.z * r6.w + 1;
            r1.z = r1.w * r1.z;
            r1.z = r1.z * r3.y;
            r1.z = r1.z * r1.x;
            r12.xyz = r9.xyz * r1.zzz;
            r12.xyz = r12.xyz * r2.xyz;
            r5.xyz = r12.xyz * float3(0.25,0.25,0.25) + r5.xyz;
            r1.z = r2.w * 0.75 + 0.25;
            r11.xyz = r5.xyz * r1.zzz;
          } else {
            r1.z = cmp(_LightShapeParams.w >= 0);
            r1.w = 1 + -r3.w;
            r2.w = r1.w * r1.w;
            r3.x = cmp(r1.y < 0);
            r1.y = 9.99999975e-006 + -r1.y;
            r5.xyz = -r8.xyz * r1.yyy + r4.xyz;
            r3.xyw = r3.xxx ? r5.xyz : r4.xyz;
            r0.xyz = -r0.xyz * r0.www + -r8.xyz;
            r0.w = dot(r0.xyz, r0.xyz);
            r0.w = max(0.00100000005, r0.w);
            r0.w = rsqrt(r0.w);
            r0.xyz = r0.xyz * r0.www;
            r0.w = dot(r3.xyw, r0.xyz);
            r0.x = dot(-r7.xyz, r0.xyz);
            r0.xw = max(float2(0,0), r0.xw);
            r0.y = -r1.w * r1.w + 1;
            r0.z = r4.w * r0.y + r2.w;
            r0.y = r1.x * r0.y + r2.w;
            r0.y = r4.w * r0.y;
            r0.y = r1.x * r0.z + r0.y;
            r0.y = 9.99999975e-006 + r0.y;
            r0.y = 0.5 / r0.y;
            r0.z = r2.w * r2.w;
            r1.y = r0.w * r0.z + -r0.w;
            r0.w = r1.y * r0.w + 1;
            r0.z = 0.318309873 * r0.z;
            r0.w = r0.w * r0.w + 1.00000001e-007;
            r0.z = r0.z / r0.w;
            r0.w = 0.5 * r2.w;
            r1.y = r2.w * -0.337748349 + 1;
            r1.w = 1 + -r1.x;
            r3.x = r1.w * r1.w;
            r3.x = r3.x * r3.x;
            r1.w = r3.x * r1.w;
            r3.x = 1 + -r4.w;
            r3.y = r3.x * r3.x;
            r3.y = r3.y * r3.y;
            r3.x = r3.y * r3.x;
            r3.y = r0.x + r0.x;
            r3.y = r3.y * r0.x;
            r0.w = r3.y * r2.w + r0.w;
            r0.w = -1 + r0.w;
            r1.w = r0.w * r1.w + 1;
            r0.w = r0.w * r3.x + 1;
            r0.w = r1.w * r0.w;
            r0.w = r0.w * r1.y;
            r0.y = r0.y * r0.z;
            r0.y = 3.14159274 * r0.y;
            r0.yz = r0.yw * r1.xx;
            r0.y = max(0, r0.y);
            r1.xyw = r9.xyz * r0.zzz;
            r0.yzw = r0.yyy * r9.xyz;
            r0.x = 1 + -r0.x;
            r2.w = r0.x * r0.x;
            r2.w = r2.w * r2.w;
            r0.x = r2.w * r0.x;
            r3.xyz = -r6.xyz * r3.zzz + float3(1,1,1);
            r3.xyz = r3.xyz * r0.xxx + r10.xyz;
            r0.xyz = r3.xyz * r0.yzw;
            r0.w = r1.z ? 1.000000 : 0;
            r0.xyz = r0.xyz * r0.www;
            r11.xyz = r2.xyz * r1.xyw + r0.xyz;
          }
        }
      } else {
        r11.xyz = float3(0,0,0);
      }
      o0.xyz = float3(8,8,8) * r11.xyz;
      o0.w = 0;
      return;
    }
  }
  return;
// END retail body
            }

            #undef cmp

            // Retail's G-buffer from URP's slots (BTUrpCommon.hlsl BTPortraitGBufferOutput), then every portrait light through its retail program.
            float3 BTPortraitLights(float2 uv, float3 posWS, float rawDepth, half4 g0, half4 g1, half4 g2)
            {
                static const float kRetailId[4] = { 0.0, 1.0 / 3.0, 2.0 / 3.0, 1.0 };  // RGB10A2's 2-bit alpha, read back as retail read it
                uint flags = UnpackGBufferMaterialFlags(g0.a);
                float4 BT_G0 = float4(g0.rgb, g2.a);                                       // albedo, occlusion
                float4 BT_G1 = g1;                                                          // unchanged
                float4 BT_G2 = float4(g2.xyz * 0.5 + 0.5, kRetailId[(flags >> 4) & 3u]);    // retail's unorm normal, material id
                float BT_DEPTH = rawDepth;
                float4 v1 = float4(uv, 0.0, 1.0);                                // retail: r1.xy = v1.xy / v1.w, the screen uv
                float3 v2 = mul(unity_WorldToCamera, float4(posWS, 1.0)).xyz;    // retail: the view ray in z-forward camera space (rescaled by depth)
                float3 sum = 0.0;
                int count = min(_BT_PortraitLightCount, 256);
                [loop]
                for (int i = 0; i < count; i++)
                {
                    BTPortraitLightGpu L = _BT_PortraitLights[i];
                    float4 o0 = 0.0;
                    if (L.otherParams.y == 1.0)
                        BTPortraitSpotLegacy(v1, v2, BT_G0, BT_G1, BT_G2, BT_DEPTH, L.color, L.otherParams, L.shapeParams, L.position, L.lightMatrix, o0);
                    else
                        BTPortraitPointLegacy(v1, v2, BT_G0, BT_G1, BT_G2, BT_DEPTH, L.color, L.otherParams, L.shapeParams, L.position, L.lightMatrix, o0);
                    sum += o0.xyz;
                }
                return clamp(sum, 0.0, 65000.0);
            }

            // UCU #100: a world hair pixel through the same retail programs, whose hair branch is DrawLights' own. The URP slots
            // (bt-characterstandard.shader fragGBuffer): G1.r = shift, G1.gb = the tangent, G1.a = occlusion, G2.a = smoothness.
            // Shadows are the port's (URP's atlas, by the light's _BT_UrpLights record). Authored Unity spots do not light hair.
            float3 BTWorldHairLights(float2 uv, float3 posWS, float rawDepth, half4 g0, half4 g1, half4 g2)
            {
                float4 BT_G0 = float4(g0.rgb, g1.a);
                float4 BT_G1 = float4(g1.g, g1.b, g2.a, g1.r);
                float4 BT_G2 = float4(g2.xyz * 0.5 + 0.5, 1.0 / 3.0);
                // The one difference on hair: the portrait spot weights occlusion 2.75 occ + 0.25, DrawLights' world programs
                // 0.75 occ + 0.25 for every light (ps_8c02cf530ae4e32a, ps_3d473d880ff170ab).
                float4 spotG0 = float4(BT_G0.rgb, BT_G0.a * (0.75 / 2.75));
                float3 N = normalize(UnpackGBufferNormal(g2.rgb));
                float4 v1 = float4(uv, 0.0, 1.0);
                float3 v2 = mul(unity_WorldToCamera, float4(posWS, 1.0)).xyz;
                float3 sum = 0.0;
                int count = min(_BT_HairLightCount, 256);
                [loop]
                for (int i = 0; i < count; i++)
                {
                    BTPortraitLightGpu L = _BT_PortraitLights[i];
                    float4 o0 = 0.0;
                    if (L.otherParams.y == 1.0)
                        BTPortraitSpotLegacy(v1, v2, spotG0, BT_G1, BT_G2, rawDepth, L.color, L.otherParams, L.shapeParams, L.position, L.lightMatrix, o0);
                    else
                        BTPortraitPointLegacy(v1, v2, BT_G0, BT_G1, BT_G2, rawDepth, L.color, L.otherParams, L.shapeParams, L.position, L.lightMatrix, o0);
                    int shadowIndex = (int)floor(_BT_UrpLights[i].dirShadow.w + 0.5);
                    if (shadowIndex >= 0 && any(o0.xyz > 0.0))
                        o0.xyz *= SampleAdditionalLightRealtimeShadow(shadowIndex, posWS, SafeNormalize(L.position.xyz - posWS), N);
                    sum += o0.xyz;
                }
                return clamp(sum, 0.0, 65000.0);
            }

            half4 Frag(Varyings input) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);

                int2 coord = int2(input.positionCS.xy);
                float rawDepth = LOAD_TEXTURE2D_X(_BT_DepthTex, coord).r;
                #if UNITY_REVERSED_Z
                if (rawDepth <= 1e-6)
                    return half4(0, 0, 0, 0);
                #else
                if (rawDepth >= 1.0 - 1e-6)
                    return half4(0, 0, 0, 0);
                #endif

                half4 g0 = LOAD_TEXTURE2D_X(_BT_GBuffer0, coord);
                uint materialFlags = UnpackGBufferMaterialFlags(g0.a);
                // u7-portrait-light-port-1: portrait pixels (written only under _PORTRAITCAM) take retail's portrait light programs and nothing else.
                // u7-irradiance-1: RING and PORTRAIT are exact values in the high bits; 0xC0 (both) is BTUrpCommon.hlsl BT_GBUFFER_CLASS_IRRADIANCE.
                if ((materialFlags & BT_GBUFFER_CLASS_IRRADIANCE) == BT_GBUFFER_CLASS_PORTRAIT)
                {
                    float2 pUV = GetNormalizedScreenSpaceUV(input.positionCS);
                    float3 pPos = ComputeWorldSpacePosition(pUV, rawDepth, UNITY_MATRIX_I_VP);
                    return half4(BTPortraitLights(pUV, pPos, rawDepth, g0, LOAD_TEXTURE2D_X(_BT_GBuffer1, coord), LOAD_TEXTURE2D_X(_BT_GBuffer2, coord)), 0.0);
                }
                if ((materialFlags & BT_GBUFFER_CLASS_HIGH) == BT_GBUFFER_CLASS_RING)   // exact: hair and skin carry the RING bit too
                {
                    float2 ringUV = GetNormalizedScreenSpaceUV(input.positionCS);
                    float3 ringPos = ComputeWorldSpacePosition(ringUV, rawDepth, UNITY_MATRIX_I_VP);
                    float3 ringRay = normalize(ringPos - _WorldSpaceCameraPos.xyz);
                    float4 ring = BTRingId13(ringRay, g0, LOAD_TEXTURE2D_X(_BT_GBuffer1, coord), LOAD_TEXTURE2D_X(_BT_GBuffer2, coord));
                    return half4(ring.rgb, 0.0);
                }
                // UCU #100: hair takes retail's strand lighting (occlusion on the whole term, the narrow diffuse), not the port's
                // standard model, which lit crew hair several times too bright.
                if ((materialFlags & BT_GBUFFER_CLASS_HIGH) == BT_GBUFFER_CLASS_HAIR)
                {
                    float2 hUV = GetNormalizedScreenSpaceUV(input.positionCS);
                    float3 hPos = ComputeWorldSpacePosition(hUV, rawDepth, UNITY_MATRIX_I_VP);
                    return half4(BTWorldHairLights(hUV, hPos, rawDepth, g0, LOAD_TEXTURE2D_X(_BT_GBuffer1, coord), LOAD_TEXTURE2D_X(_BT_GBuffer2, coord)), 0.0);
                }
                if (_BT_UrpLightCount <= 0)
                    return half4(0, 0, 0, 0);

                half4 g1 = LOAD_TEXTURE2D_X(_BT_GBuffer1, coord);
                half4 g2 = LOAD_TEXTURE2D_X(_BT_GBuffer2, coord);

                float3 albedo = g0.rgb;
                bool isSpecular = (materialFlags & kMaterialFlagSpecularSetup) != 0;
                // In URP metallic workflow, g1.r = reflectivity = lerp(0.04, 1.0, metallic)
                // and g1.b carries our optional Skin subsurface mask (written by BTGBufferFragmentSkin).
                float metallic = isSpecular ? 0.0 : saturate((g1.r - 0.04) / 0.96);
                // u7-classbit-2: on a mech pixel (BTUrpCommon.hlsl BT_GBUFFER_CLASS_MECH = 0x30 in flag bits 4-7) g1.b is retail G1.w (vertex
                // colour g, for the firing arc), not a skin mask; Mech Standard has no skin term, so it reads 0 there as before.
                bool mechPixel = (materialFlags & BT_GBUFFER_CLASS_HIGH) == BT_GBUFFER_CLASS_MECH;
                float skinMask = (isSpecular || mechPixel) ? 0.0 : g1.b;
                float3 normalWS = normalize(UnpackGBufferNormal(g2.rgb));
                float smoothness = g2.a;

                float2 screenUV = GetNormalizedScreenSpaceUV(input.positionCS);
                float3 posWS = ComputeWorldSpacePosition(screenUV, rawDepth, UNITY_MATRIX_I_VP);
                float3 viewDir = GetWorldSpaceNormalizeViewDir(posWS);

                float3 lighting = EvaluateBTUrpLights(
                    posWS, normalWS, viewDir, albedo, metallic, smoothness, skinMask, true);
                lighting = clamp(lighting, 0.0, 65000.0);
                return half4(lighting, 0.0);
            }
            ENDHLSL
        }
    }
    Fallback Off
}
