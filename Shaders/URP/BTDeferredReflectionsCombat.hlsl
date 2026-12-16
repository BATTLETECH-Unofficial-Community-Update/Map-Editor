#ifndef BT_DEFERRED_REFLECTIONS_COMBAT_INCLUDED
#define BT_DEFERRED_REFLECTIONS_COMBAT_INCLUDED

// u7-drefl-combat-2 (item unity7-coreclr-srp, work item u7-deferred-reflections-combat, parity; Sam D-20261203-7 B; design
// .hermes/specs/2026-12-03-u7-drefl-combat-design.md): retail's combat deferred reflection programs, the six bodies verbatim, for
// BTDeferredReflections.shader pass 3 (BTDeferredReflectionsProbeCombat). Retail dispatch (bt-deferredreflections.shader frag :14208-14280, no
// _BT_SIM_GAME/_PORTRAITCAM/_SPACE/_LOADINGSCREEN/_BT_ONLYLIT): ps_3bec7143 base (URBAN either), ps_d19fba7f CUST, ps_f674a6af CUST URBAN,
// ps_089266b4 RAIN (URBAN either), ps_5670ab94 CUST RAIN, ps_3bbad507 CUST RAIN URBAN. The bodies are the U6 recovered text, byte-identical to its
// regeneration from retail DXBC, which passes gfuzz HW and WARP (u7-drefl-combat-2 hop1). Mechanical substitutions only: the five input reads at the
// pixel bound to BT_DEPTH / BT_G0..BT_G3 (retail's G-buffer rebuilt from URP's slots by the pass), the probe's unity_SpecCube* renamed BT_SpecCube*
// and SAMPLE_TEXTURECUBE_LOD. Generator and body identity: u7-drefl-combat-2 tools/refl_combat_port.py.

TEXTURE2D(_ColorTempLUT); SAMPLER(sampler_ColorTempLUT);          // BTUrpCameraBridge.ApplyBtCameraGlobals (BTCustomRenderer.tempLUT)
float _EV;                                                        // BTUrpCameraBridge.ApplyExposure (retail BTPostProcess.SetMaterialParams)
TEXTURECUBE(_BT_Reflection); SAMPLER(sampler_BT_Reflection);      // MoodController.RefreshReflection (CUST)
float _BT_ReflectionIntensity;                                    // MoodController.RefreshReflection (CUST)
TEXTURE2D(_GroundHeightTex); SAMPLER(sampler_GroundHeightTex);    // GroundPlateHeightTexture.OnEnable (URBAN)

#define cmp -

void BTCombatReflection_3bec7143(float4 v1, float3 v2, float4 BT_G0, float4 BT_G1, float4 BT_G2, float4 BT_G3, float4 BT_DEPTH,
    TEXTURECUBE_PARAM(BT_SpecCube0, samplerBT_SpecCube0), float4 BT_SpecCube0_HDR, float4 BT_SpecCube0_ProbePosition,
    float4 BT_SpecCube0_BoxMin, float4 BT_SpecCube0_BoxMax, float4 BT_SpecCube1_ProbePosition, inout float4 o0)
{
// BEGIN retail body (U6 bt-deferredreflections.shader ps_3bec7143ebca6f05_impl, lines 123-244; base: no CUST, no RAIN (URBAN either))
  float4 r0,r1,r2,r3,r4,r5,r6,r7,r8;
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
  r7.xyzw = float4(-0.0399999991,-0.0399999991,-0.0399999991,-0.25) + r6.xyzw;
  r7.xyz = r1.xxx * r7.xyz + float3(0.0399999991,0.0399999991,0.0399999991);
  r8.x = 0.263157904 * r1.y;
  r0.w = -r1.x * 0.959999979 + 0.959999979;
  r6.xyz = r6.xyz * r0.www;
  r1.x = 1 + -r1.z;
  r1.w = saturate(r7.w + r7.w);
  r3.w = r1.w * -2 + 3;
  r1.w = r1.w * r1.w;
  r1.w = r3.w * r1.w;
  r3.w = -r1.x * 0.699999988 + 1.70000005;
  r3.w = r3.w * r1.x;
  r3.w = 6 * r3.w;
  r4.xyzw = SAMPLE_TEXTURECUBE_LOD(BT_SpecCube0, samplerBT_SpecCube0, r4.xyz, r3.w).xyzw;
  r3.w = -1 + r4.w;
  r3.w = BT_SpecCube0_HDR.w * r3.w + 1;
  r3.w = log2(r3.w);
  r3.w = BT_SpecCube0_HDR.y * r3.w;
  r3.w = exp2(r3.w);
  r3.w = BT_SpecCube0_HDR.x * r3.w;
  r4.xyz = r3.www * r4.xyz;
  r4.xyz = r4.xyz * r1.www;
  r1.w = saturate(dot(r2.xyz, -r3.xyz));
  r1.x = r1.x * r1.x;
  r1.x = r1.x * r1.x + 1;
  r1.x = 1 / r1.x;
  r0.w = 1 + -r0.w;
  r0.w = saturate(r1.z + r0.w);
  r2.xyz = r1.xxx * r4.xyz;
  r1.x = 1 + -r1.w;
  r1.z = r1.x * r1.x;
  r1.z = r1.z * r1.z;
  r1.x = r1.z * r1.x;
  r3.xyz = r0.www + -r7.xyz;
  r1.xzw = r1.xxx * r3.xyz + r7.xyz;
  r3.xyz = -BT_SpecCube0_BoxMax.xyz + r0.xyz;
  r0.xyz = BT_SpecCube0_BoxMin.xyz + -r0.xyz;
  r0.xyz = max(r3.xyz, r0.xyz);
  r0.xyz = max(float3(0,0,0), r0.xyz);
  r0.x = dot(r0.xyz, r0.xyz);
  r0.x = sqrt(r0.x);
  r0.x = r0.x / BT_SpecCube1_ProbePosition.w;
  r0.x = saturate(1 + -r0.x);
  r0.yzw = r6.xyz * r5.xyz;
  r0.yzw = r0.yzw * r6.www;
  r0.yzw = r2.xyz * r1.xzw + r0.yzw;
  r1.x = r1.y * 5000 + 1000;
  r8.x = saturate(r8.x);
  r8.y = 0;
  r3.xyzw = _ColorTempLUT.Sample(sampler_ColorTempLUT, r8.xy).xyzw;
  r1.z = r8.x * 10 + 5;
  r2.xyz = r3.xyz * r1.zzz;
  r1.x = saturate(0.00100000005 * r1.x);
  r1.z = r1.x * -2 + 3;
  r1.x = r1.x * r1.x;
  r1.x = r1.z * r1.x;
  r1.xzw = r2.xyz * r1.xxx;
  r2.x = cmp(r2.w >= 0.899999976);
  r2.x = r2.x ? 1.000000 : 0;
  r1.xzw = r2.xxx * r1.xzw;
  r1.xyz = r1.xzw * r1.yyy;
  r1.w = -13 + _EV;
  r1.w = exp2(r1.w);
  r0.yzw = r1.xyz * r1.www + r0.yzw;
  r0.xyz = r0.yzw * r0.xxx;
  o0.xyz = max(float3(0,0,0), r0.xyz);
  o0.w = 1;
  return;
// END retail body
}

void BTCombatReflection_d19fba7f(float4 v1, float3 v2, float4 BT_G0, float4 BT_G1, float4 BT_G2, float4 BT_G3, float4 BT_DEPTH,
    TEXTURECUBE_PARAM(BT_SpecCube0, samplerBT_SpecCube0), float4 BT_SpecCube0_HDR, float4 BT_SpecCube0_ProbePosition,
    float4 BT_SpecCube0_BoxMin, float4 BT_SpecCube0_BoxMax, float4 BT_SpecCube1_ProbePosition, inout float4 o0)
{
// BEGIN retail body (U6 bt-deferredreflections.shader ps_d19fba7fc9d6a5c9_impl, lines 519-641; _BT_CUSTOM_REFLECTION)
  float4 r0,r1,r2,r3,r4,r5,r6,r7,r8;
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
  r7.xyzw = float4(-0.0399999991,-0.0399999991,-0.0399999991,-0.25) + r6.xyzw;
  r7.xyz = r1.xxx * r7.xyz + float3(0.0399999991,0.0399999991,0.0399999991);
  r8.x = 0.263157904 * r1.y;
  r0.w = -r1.x * 0.959999979 + 0.959999979;
  r6.xyz = r6.xyz * r0.www;
  r1.x = 1 + -r1.z;
  r1.w = saturate(r7.w + r7.w);
  r3.w = r1.w * -2 + 3;
  r1.w = r1.w * r1.w;
  r1.w = r3.w * r1.w;
  r3.w = -r1.x * 0.699999988 + 1.70000005;
  r3.w = r3.w * r1.x;
  r3.w = 6 * r3.w;
  r4.xyzw = _BT_Reflection.SampleLevel(sampler_BT_Reflection, r4.xyz, r3.w).xyzw;
  r3.w = -1 + r4.w;
  r3.w = BT_SpecCube0_HDR.w * r3.w + 1;
  r3.w = log2(r3.w);
  r3.w = BT_SpecCube0_HDR.y * r3.w;
  r3.w = exp2(r3.w);
  r3.w = BT_SpecCube0_HDR.x * r3.w;
  r4.xyz = r3.www * r4.xyz;
  r4.xyz = _BT_ReflectionIntensity.xxx * r4.xyz;
  r4.xyz = r4.xyz * r1.www;
  r1.w = saturate(dot(r2.xyz, -r3.xyz));
  r1.x = r1.x * r1.x;
  r1.x = r1.x * r1.x + 1;
  r1.x = 1 / r1.x;
  r0.w = r1.z + -r0.w;
  r0.w = saturate(1 + r0.w);
  r2.xyz = r1.xxx * r4.xyz;
  r1.x = 1 + -r1.w;
  r1.z = r1.x * r1.x;
  r1.z = r1.z * r1.z;
  r1.x = r1.z * r1.x;
  r3.xyz = r0.www + -r7.xyz;
  r1.xzw = r1.xxx * r3.xyz + r7.xyz;
  r3.xyz = -BT_SpecCube0_BoxMax.xyz + r0.xyz;
  r0.xyz = BT_SpecCube0_BoxMin.xyz + -r0.xyz;
  r0.xyz = max(r3.xyz, r0.xyz);
  r0.xyz = max(float3(0,0,0), r0.xyz);
  r0.x = dot(r0.xyz, r0.xyz);
  r0.x = sqrt(r0.x);
  r0.x = r0.x / BT_SpecCube1_ProbePosition.w;
  r0.x = saturate(1 + -r0.x);
  r0.yzw = r6.xyz * r5.xyz;
  r0.yzw = r0.yzw * r6.www;
  r0.yzw = r2.xyz * r1.xzw + r0.yzw;
  r1.x = r1.y * 5000 + 1000;
  r8.x = saturate(r8.x);
  r8.y = 0;
  r3.xyzw = _ColorTempLUT.Sample(sampler_ColorTempLUT, r8.xy).xyzw;
  r1.z = r8.x * 10 + 5;
  r2.xyz = r3.xyz * r1.zzz;
  r1.x = saturate(0.00100000005 * r1.x);
  r1.z = r1.x * -2 + 3;
  r1.x = r1.x * r1.x;
  r1.x = r1.z * r1.x;
  r1.xzw = r2.xyz * r1.xxx;
  r2.x = cmp(r2.w >= 0.899999976);
  r2.x = r2.x ? 1.000000 : 0;
  r1.xzw = r2.xxx * r1.xzw;
  r1.xyz = r1.xzw * r1.yyy;
  r1.w = -13 + _EV;
  r1.w = exp2(r1.w);
  r0.yzw = r1.xyz * r1.www + r0.yzw;
  r0.xyz = r0.yzw * r0.xxx;
  o0.xyz = max(float3(0,0,0), r0.xyz);
  o0.w = 1;
  return;
// END retail body
}

void BTCombatReflection_f674a6af(float4 v1, float3 v2, float4 BT_G0, float4 BT_G1, float4 BT_G2, float4 BT_G3, float4 BT_DEPTH,
    TEXTURECUBE_PARAM(BT_SpecCube0, samplerBT_SpecCube0), float4 BT_SpecCube0_HDR, float4 BT_SpecCube0_ProbePosition,
    float4 BT_SpecCube0_BoxMin, float4 BT_SpecCube0_BoxMax, float4 BT_SpecCube1_ProbePosition, inout float4 o0)
{
// BEGIN retail body (U6 bt-deferredreflections.shader ps_f674a6afcdaa735c_impl, lines 785-921; _BT_CUSTOM_REFLECTION _URBAN)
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
  r7.xyzw = float4(-0.0399999991,-0.0399999991,-0.0399999991,-0.25) + r6.xyzw;
  r7.xyz = r1.xxx * r7.xyz + float3(0.0399999991,0.0399999991,0.0399999991);
  r8.x = 0.263157904 * r1.y;
  r0.w = -r1.x * 0.959999979 + 0.959999979;
  r6.xyz = r6.xyz * r0.www;
  r8.zw = float2(1024,1024) + r0.xz;
  r8.zw = float2(0.00048828125,0.00048828125) * r8.zw;
  r9.xyzw = _GroundHeightTex.Sample(sampler_GroundHeightTex, r8.zw).xyzw;
  r1.w = 50 + r9.x;
  r3.w = r9.x + -r1.w;
  r1.w = -r1.w + r0.y;
  r3.w = 1 / r3.w;
  r1.w = saturate(r3.w * r1.w);
  r3.w = r1.w * -2 + 3;
  r1.w = r1.w * r1.w;
  r1.w = r3.w * r1.w;
  r1.w = 0.5 * r1.w;
  r1.w = min(1, r1.w);
  r1.xw = float2(1,1) + -r1.zw;
  r3.w = saturate(r7.w + r7.w);
  r4.w = r3.w * -2 + 3;
  r3.w = r3.w * r3.w;
  r3.w = r4.w * r3.w;
  r4.w = -r1.x * 0.699999988 + 1.70000005;
  r4.w = r4.w * r1.x;
  r4.w = 6 * r4.w;
  r4.xyzw = _BT_Reflection.SampleLevel(sampler_BT_Reflection, r4.xyz, r4.w).xyzw;
  r4.w = -1 + r4.w;
  r4.w = BT_SpecCube0_HDR.w * r4.w + 1;
  r4.w = log2(r4.w);
  r4.w = BT_SpecCube0_HDR.y * r4.w;
  r4.w = exp2(r4.w);
  r4.w = BT_SpecCube0_HDR.x * r4.w;
  r4.xyz = r4.www * r4.xyz;
  r4.xyz = _BT_ReflectionIntensity.xxx * r4.xyz;
  r4.xyz = r4.xyz * r1.www;
  r4.xyz = r4.xyz * r3.www;
  r1.w = saturate(dot(r2.xyz, -r3.xyz));
  r1.x = r1.x * r1.x;
  r1.x = r1.x * r1.x + 1;
  r1.x = 1 / r1.x;
  r0.w = 1 + -r0.w;
  r0.w = saturate(r1.z + r0.w);
  r2.xyz = r1.xxx * r4.xyz;
  r1.x = 1 + -r1.w;
  r1.z = r1.x * r1.x;
  r1.z = r1.z * r1.z;
  r1.x = r1.z * r1.x;
  r3.xyz = r0.www + -r7.xyz;
  r1.xzw = r1.xxx * r3.xyz + r7.xyz;
  r3.xyz = -BT_SpecCube0_BoxMax.xyz + r0.xyz;
  r0.xyz = BT_SpecCube0_BoxMin.xyz + -r0.xyz;
  r0.xyz = max(r3.xyz, r0.xyz);
  r0.xyz = max(float3(0,0,0), r0.xyz);
  r0.x = dot(r0.xyz, r0.xyz);
  r0.x = sqrt(r0.x);
  r0.x = r0.x / BT_SpecCube1_ProbePosition.w;
  r0.x = saturate(1 + -r0.x);
  r0.yzw = r6.xyz * r5.xyz;
  r0.yzw = r0.yzw * r6.www;
  r0.yzw = r2.xyz * r1.xzw + r0.yzw;
  r1.x = r1.y * 5000 + 1000;
  r8.x = saturate(r8.x);
  r8.y = 0;
  r3.xyzw = _ColorTempLUT.Sample(sampler_ColorTempLUT, r8.xy).xyzw;
  r1.z = r8.x * 10 + 5;
  r2.xyz = r3.xyz * r1.zzz;
  r1.x = saturate(0.00100000005 * r1.x);
  r1.z = r1.x * -2 + 3;
  r1.x = r1.x * r1.x;
  r1.x = r1.z * r1.x;
  r1.xzw = r2.xyz * r1.xxx;
  r2.x = cmp(r2.w >= 0.899999976);
  r2.x = r2.x ? 1.000000 : 0;
  r1.xzw = r2.xxx * r1.xzw;
  r1.xyz = r1.xzw * r1.yyy;
  r1.w = -13 + _EV;
  r1.w = exp2(r1.w);
  r0.yzw = r1.xyz * r1.www + r0.yzw;
  r0.xyz = r0.yzw * r0.xxx;
  o0.xyz = max(float3(0,0,0), r0.xyz);
  o0.w = 1;
  return;
// END retail body
}

void BTCombatReflection_089266b4(float4 v1, float3 v2, float4 BT_G0, float4 BT_G1, float4 BT_G2, float4 BT_G3, float4 BT_DEPTH,
    TEXTURECUBE_PARAM(BT_SpecCube0, samplerBT_SpecCube0), float4 BT_SpecCube0_HDR, float4 BT_SpecCube0_ProbePosition,
    float4 BT_SpecCube0_BoxMin, float4 BT_SpecCube0_BoxMax, float4 BT_SpecCube1_ProbePosition, inout float4 o0)
{
// BEGIN retail body (U6 bt-deferredreflections.shader ps_089266b46e4b4323_impl, lines 1080-1206; _OVERLAY_RAIN (URBAN either))
  float4 r0,r1,r2,r3,r4,r5,r6,r7,r8;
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
  r7.xyzw = float4(-0.0399999991,-0.0399999991,-0.0399999991,-0.25) + r6.xyzw;
  r7.xyz = r1.xxx * r7.xyz + float3(0.0399999991,0.0399999991,0.0399999991);
  r8.x = 0.263157904 * r1.y;
  r0.w = -r1.x * 0.959999979 + 0.959999979;
  r6.xyz = r6.xyz * r0.www;
  r1.x = 1 + -r1.z;
  r1.w = saturate(r7.w + r7.w);
  r3.w = r1.w * -2 + 3;
  r1.w = r1.w * r1.w;
  r1.w = r3.w * r1.w;
  r3.w = -r1.x * 0.699999988 + 1.70000005;
  r3.w = r3.w * r1.x;
  r3.w = 6 * r3.w;
  r4.xyzw = SAMPLE_TEXTURECUBE_LOD(BT_SpecCube0, samplerBT_SpecCube0, r4.xyz, r3.w).xyzw;
  r3.w = -1 + r4.w;
  r3.w = BT_SpecCube0_HDR.w * r3.w + 1;
  r3.w = log2(r3.w);
  r3.w = BT_SpecCube0_HDR.y * r3.w;
  r3.w = exp2(r3.w);
  r3.w = BT_SpecCube0_HDR.x * r3.w;
  r4.xyz = r3.www * r4.xyz;
  r4.xyz = r4.xyz * r1.www;
  r1.w = saturate(dot(r2.xyz, -r3.xyz));
  r1.x = r1.x * r1.x;
  r1.x = r1.x * r1.x + 1;
  r1.x = 1 / r1.x;
  r0.w = r1.z + -r0.w;
  r0.w = saturate(1 + r0.w);
  r2.xyz = r1.xxx * r4.xyz;
  r1.x = 1 + -r1.w;
  r1.z = r1.x * r1.x;
  r1.z = r1.z * r1.z;
  r1.x = r1.z * r1.x;
  r3.xyz = r0.www + -r7.xyz;
  r3.xyz = r1.xxx * r3.xyz + r7.xyz;
  r2.xyz = r3.xyz * r2.xyz;
  r3.xyz = float3(0.996108949,0.996108949,0.996108949) * r4.xyz;
  r0.w = r1.x * 0.75 + 0.00999999978;
  r1.xzw = r3.xyz * r0.www;
  r1.xzw = float3(0.25,0.25,0.25) * r1.xzw;
  r1.xzw = r2.xyz * float3(0.75,0.75,0.75) + r1.xzw;
  r2.xyz = -BT_SpecCube0_BoxMax.xyz + r0.xyz;
  r0.xyz = BT_SpecCube0_BoxMin.xyz + -r0.xyz;
  r0.xyz = max(r2.xyz, r0.xyz);
  r0.xyz = max(float3(0,0,0), r0.xyz);
  r0.x = dot(r0.xyz, r0.xyz);
  r0.x = sqrt(r0.x);
  r0.x = r0.x / BT_SpecCube1_ProbePosition.w;
  r0.x = saturate(1 + -r0.x);
  r0.yzw = r6.xyz * r5.xyz;
  r0.yzw = r0.yzw * r6.www + r1.xzw;
  r1.x = r1.y * 5000 + 1000;
  r8.x = saturate(r8.x);
  r8.y = 0;
  r3.xyzw = _ColorTempLUT.Sample(sampler_ColorTempLUT, r8.xy).xyzw;
  r1.z = r8.x * 10 + 5;
  r2.xyz = r3.xyz * r1.zzz;
  r1.x = saturate(0.00100000005 * r1.x);
  r1.z = r1.x * -2 + 3;
  r1.x = r1.x * r1.x;
  r1.x = r1.z * r1.x;
  r1.xzw = r2.xyz * r1.xxx;
  r2.x = cmp(r2.w >= 0.899999976);
  r2.x = r2.x ? 1.000000 : 0;
  r1.xzw = r2.xxx * r1.xzw;
  r1.xyz = r1.xzw * r1.yyy;
  r1.w = -13 + _EV;
  r1.w = exp2(r1.w);
  r0.yzw = r1.xyz * r1.www + r0.yzw;
  r0.xyz = r0.yzw * r0.xxx;
  o0.xyz = max(float3(0,0,0), r0.xyz);
  o0.w = 1;
  return;
// END retail body
}

void BTCombatReflection_5670ab94(float4 v1, float3 v2, float4 BT_G0, float4 BT_G1, float4 BT_G2, float4 BT_G3, float4 BT_DEPTH,
    TEXTURECUBE_PARAM(BT_SpecCube0, samplerBT_SpecCube0), float4 BT_SpecCube0_HDR, float4 BT_SpecCube0_ProbePosition,
    float4 BT_SpecCube0_BoxMin, float4 BT_SpecCube0_BoxMax, float4 BT_SpecCube1_ProbePosition, inout float4 o0)
{
// BEGIN retail body (U6 bt-deferredreflections.shader ps_5670ab94e2a93369_impl, lines 1354-1481; _BT_CUSTOM_REFLECTION _OVERLAY_RAIN)
  float4 r0,r1,r2,r3,r4,r5,r6,r7,r8;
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
  r7.xyzw = float4(-0.0399999991,-0.0399999991,-0.0399999991,-0.25) + r6.xyzw;
  r7.xyz = r1.xxx * r7.xyz + float3(0.0399999991,0.0399999991,0.0399999991);
  r8.x = 0.263157904 * r1.y;
  r0.w = -r1.x * 0.959999979 + 0.959999979;
  r6.xyz = r6.xyz * r0.www;
  r1.x = 1 + -r1.z;
  r1.w = saturate(r7.w + r7.w);
  r3.w = r1.w * -2 + 3;
  r1.w = r1.w * r1.w;
  r1.w = r3.w * r1.w;
  r3.w = -r1.x * 0.699999988 + 1.70000005;
  r3.w = r3.w * r1.x;
  r3.w = 6 * r3.w;
  r4.xyzw = _BT_Reflection.SampleLevel(sampler_BT_Reflection, r4.xyz, r3.w).xyzw;
  r3.w = -1 + r4.w;
  r3.w = BT_SpecCube0_HDR.w * r3.w + 1;
  r3.w = log2(r3.w);
  r3.w = BT_SpecCube0_HDR.y * r3.w;
  r3.w = exp2(r3.w);
  r3.w = BT_SpecCube0_HDR.x * r3.w;
  r4.xyz = r3.www * r4.xyz;
  r4.xyz = _BT_ReflectionIntensity.xxx * r4.xyz;
  r4.xyz = r4.xyz * r1.www;
  r1.w = saturate(dot(r2.xyz, -r3.xyz));
  r1.x = r1.x * r1.x;
  r1.x = r1.x * r1.x + 1;
  r1.x = 1 / r1.x;
  r0.w = r1.z + -r0.w;
  r0.w = saturate(1 + r0.w);
  r2.xyz = r1.xxx * r4.xyz;
  r1.x = 1 + -r1.w;
  r1.z = r1.x * r1.x;
  r1.z = r1.z * r1.z;
  r1.x = r1.z * r1.x;
  r3.xyz = r0.www + -r7.xyz;
  r3.xyz = r1.xxx * r3.xyz + r7.xyz;
  r2.xyz = r3.xyz * r2.xyz;
  r3.xyz = float3(0.996108949,0.996108949,0.996108949) * r4.xyz;
  r0.w = r1.x * 0.75 + 0.00999999978;
  r1.xzw = r3.xyz * r0.www;
  r1.xzw = float3(0.25,0.25,0.25) * r1.xzw;
  r1.xzw = r2.xyz * float3(0.75,0.75,0.75) + r1.xzw;
  r2.xyz = -BT_SpecCube0_BoxMax.xyz + r0.xyz;
  r0.xyz = BT_SpecCube0_BoxMin.xyz + -r0.xyz;
  r0.xyz = max(r2.xyz, r0.xyz);
  r0.xyz = max(float3(0,0,0), r0.xyz);
  r0.x = dot(r0.xyz, r0.xyz);
  r0.x = sqrt(r0.x);
  r0.x = r0.x / BT_SpecCube1_ProbePosition.w;
  r0.x = saturate(1 + -r0.x);
  r0.yzw = r6.xyz * r5.xyz;
  r0.yzw = r0.yzw * r6.www + r1.xzw;
  r1.x = r1.y * 5000 + 1000;
  r8.x = saturate(r8.x);
  r8.y = 0;
  r3.xyzw = _ColorTempLUT.Sample(sampler_ColorTempLUT, r8.xy).xyzw;
  r1.z = r8.x * 10 + 5;
  r2.xyz = r3.xyz * r1.zzz;
  r1.x = saturate(0.00100000005 * r1.x);
  r1.z = r1.x * -2 + 3;
  r1.x = r1.x * r1.x;
  r1.x = r1.z * r1.x;
  r1.xzw = r2.xyz * r1.xxx;
  r2.x = cmp(r2.w >= 0.899999976);
  r2.x = r2.x ? 1.000000 : 0;
  r1.xzw = r2.xxx * r1.xzw;
  r1.xyz = r1.xzw * r1.yyy;
  r1.w = -13 + _EV;
  r1.w = exp2(r1.w);
  r0.yzw = r1.xyz * r1.www + r0.yzw;
  r0.xyz = r0.yzw * r0.xxx;
  o0.xyz = max(float3(0,0,0), r0.xyz);
  o0.w = 1;
  return;
// END retail body
}

void BTCombatReflection_3bbad507(float4 v1, float3 v2, float4 BT_G0, float4 BT_G1, float4 BT_G2, float4 BT_G3, float4 BT_DEPTH,
    TEXTURECUBE_PARAM(BT_SpecCube0, samplerBT_SpecCube0), float4 BT_SpecCube0_HDR, float4 BT_SpecCube0_ProbePosition,
    float4 BT_SpecCube0_BoxMin, float4 BT_SpecCube0_BoxMax, float4 BT_SpecCube1_ProbePosition, inout float4 o0)
{
// BEGIN retail body (U6 bt-deferredreflections.shader ps_3bbad50732791a26_impl, lines 1630-1771; _BT_CUSTOM_REFLECTION _OVERLAY_RAIN _URBAN)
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
  r7.xyzw = float4(-0.0399999991,-0.0399999991,-0.0399999991,-0.25) + r6.xyzw;
  r7.xyz = r1.xxx * r7.xyz + float3(0.0399999991,0.0399999991,0.0399999991);
  r8.x = 0.263157904 * r1.y;
  r0.w = -r1.x * 0.959999979 + 0.959999979;
  r6.xyz = r6.xyz * r0.www;
  r8.zw = float2(1024,1024) + r0.xz;
  r8.zw = float2(0.00048828125,0.00048828125) * r8.zw;
  r9.xyzw = _GroundHeightTex.Sample(sampler_GroundHeightTex, r8.zw).xyzw;
  r1.w = 50 + r9.x;
  r3.w = r9.x + -r1.w;
  r1.w = -r1.w + r0.y;
  r3.w = 1 / r3.w;
  r1.w = saturate(r3.w * r1.w);
  r3.w = r1.w * -2 + 3;
  r1.w = r1.w * r1.w;
  r1.w = r3.w * r1.w;
  r1.w = 0.5 * r1.w;
  r1.w = min(1, r1.w);
  r1.xw = float2(1,1) + -r1.zw;
  r3.w = saturate(r7.w + r7.w);
  r4.w = r3.w * -2 + 3;
  r3.w = r3.w * r3.w;
  r3.w = r4.w * r3.w;
  r4.w = -r1.x * 0.699999988 + 1.70000005;
  r4.w = r4.w * r1.x;
  r4.w = 6 * r4.w;
  r4.xyzw = _BT_Reflection.SampleLevel(sampler_BT_Reflection, r4.xyz, r4.w).xyzw;
  r4.w = -1 + r4.w;
  r4.w = BT_SpecCube0_HDR.w * r4.w + 1;
  r4.w = log2(r4.w);
  r4.w = BT_SpecCube0_HDR.y * r4.w;
  r4.w = exp2(r4.w);
  r4.w = BT_SpecCube0_HDR.x * r4.w;
  r4.xyz = r4.www * r4.xyz;
  r4.xyz = _BT_ReflectionIntensity.xxx * r4.xyz;
  r4.xyz = r4.xyz * r1.www;
  r4.xyz = r4.xyz * r3.www;
  r1.w = saturate(dot(r2.xyz, -r3.xyz));
  r1.x = r1.x * r1.x;
  r1.x = r1.x * r1.x + 1;
  r1.x = 1 / r1.x;
  r0.w = r1.z + -r0.w;
  r0.w = saturate(1 + r0.w);
  r2.xyz = r1.xxx * r4.xyz;
  r1.x = 1 + -r1.w;
  r1.z = r1.x * r1.x;
  r1.z = r1.z * r1.z;
  r1.x = r1.z * r1.x;
  r3.xyz = r0.www + -r7.xyz;
  r3.xyz = r1.xxx * r3.xyz + r7.xyz;
  r2.xyz = r3.xyz * r2.xyz;
  r3.xyz = float3(0.996108949,0.996108949,0.996108949) * r4.xyz;
  r0.w = r1.x * 0.75 + 0.00999999978;
  r1.xzw = r3.xyz * r0.www;
  r1.xzw = float3(0.25,0.25,0.25) * r1.xzw;
  r1.xzw = r2.xyz * float3(0.75,0.75,0.75) + r1.xzw;
  r2.xyz = -BT_SpecCube0_BoxMax.xyz + r0.xyz;
  r0.xyz = BT_SpecCube0_BoxMin.xyz + -r0.xyz;
  r0.xyz = max(r2.xyz, r0.xyz);
  r0.xyz = max(float3(0,0,0), r0.xyz);
  r0.x = dot(r0.xyz, r0.xyz);
  r0.x = sqrt(r0.x);
  r0.x = r0.x / BT_SpecCube1_ProbePosition.w;
  r0.x = saturate(1 + -r0.x);
  r0.yzw = r6.xyz * r5.xyz;
  r0.yzw = r0.yzw * r6.www + r1.xzw;
  r1.x = r1.y * 5000 + 1000;
  r8.x = saturate(r8.x);
  r8.y = 0;
  r3.xyzw = _ColorTempLUT.Sample(sampler_ColorTempLUT, r8.xy).xyzw;
  r1.z = r8.x * 10 + 5;
  r2.xyz = r3.xyz * r1.zzz;
  r1.x = saturate(0.00100000005 * r1.x);
  r1.z = r1.x * -2 + 3;
  r1.x = r1.x * r1.x;
  r1.x = r1.z * r1.x;
  r1.xzw = r2.xyz * r1.xxx;
  r2.x = cmp(r2.w >= 0.899999976);
  r2.x = r2.x ? 1.000000 : 0;
  r1.xzw = r2.xxx * r1.xzw;
  r1.xyz = r1.xzw * r1.yyy;
  r1.w = -13 + _EV;
  r1.w = exp2(r1.w);
  r0.yzw = r1.xyz * r1.www + r0.yzw;
  r0.xyz = r0.yzw * r0.xxx;
  o0.xyz = max(float3(0,0,0), r0.xyz);
  o0.w = 1;
  return;
// END retail body
}

#undef cmp

#endif
