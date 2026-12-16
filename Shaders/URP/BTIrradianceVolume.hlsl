#ifndef BT_IRRADIANCE_VOLUME_INCLUDED
#define BT_IRRADIANCE_VOLUME_INCLUDED

// u7-irradiance-1: retail's Hidden/BT-IrradianceVolume programs for BTIrradianceVolume.shader. Written by
// .hermes/reports/u7-irradiance-1/scripts/irr_port.py from the U6 recovered text (bt-irradiancevolume.shader, 2903c74eab); body identity: its `check`.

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

// BEGIN harness-extract (the offline differential compiles everything from here to END with URP's helpers inlined)
TEXTURE2D_X(_BT_GBuffer0);
TEXTURE2D_X(_BT_GBuffer2);
TEXTURE2D_X(_BT_DepthTex);
TEXTURE2D_X(_BT_IrradianceMask);
// IrradianceVolume.FillTextures: Shader.SetGlobalTexture("_Irradiance" + m), Texture3D 128x32x128 RGB9e5Float, Clamp, Trilinear (the textures' own samplers)
TEXTURE3D(_Irradiance0); SAMPLER(sampler_Irradiance0);
TEXTURE3D(_Irradiance1); SAMPLER(sampler_Irradiance1);
TEXTURE3D(_Irradiance2); SAMPLER(sampler_Irradiance2);
TEXTURE3D(_Irradiance3); SAMPLER(sampler_Irradiance3);
TEXTURE3D(_Irradiance4); SAMPLER(sampler_Irradiance4);
TEXTURE3D(_Irradiance5); SAMPLER(sampler_Irradiance5);

// BTUrpCommon.hlsl BT_GBUFFER_CLASS_IRRADIANCE: a writer ran under _BT_IRRADIANCE on the combat camera (retail lighting alpha 2 or 3).
#define BT_IRR_CLASS_MASK        0xC0u
#define BT_IRR_CLASS_IRRADIANCE  0xC0u

#define cmp -


void BTIrradianceMask_87a291cb(float4 BT_LIGHTING, inout float o0)
{
// BEGIN retail body (U6 bt-irradiancevolume.shader ps_87a291cb2a30d708_impl, lines 87-94)
  float4 r0;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.xyzw = BT_LIGHTING.xyzw;
  r0.x = cmp(1.5 < r0.w);
  o0.x = r0.x ? 1.000000 : 0;
  return;
// END retail body
}


void BTIrradianceApply_6f051759(float3 v2, float4 BT_MASK, float4 BT_DEPTH, float4 BT_G2, inout float4 o0)
{
// BEGIN retail body (U6 bt-irradiancevolume.shader ps_6f05175960692fc7_impl, lines 228-275)
  float4 r0,r1,r2;
  uint4 bitmask, uiDest;
  float4 fDest;

  float4 x0[6];
  r0.xyzw = BT_MASK.xyzw;
  r0.x = cmp(r0.x < 0.5);
  [branch] if (r0.x != 0) {
    o0.xyzw = float4(0,0,0,0);
    return;
  }
  r0.xyzw = BT_DEPTH.xyzw;
  r0.x = _ZBufferParams.x * r0.x + _ZBufferParams.y;
  r0.x = 1 / r0.x;
  r0.y = _ProjectionParams.z / v2.z;
  r0.yzw = v2.xyz * r0.yyy;
  r0.xyz = r0.yzw * r0.xxx;
  r1.xyz = float3(unity_CameraToWorld[0][1], unity_CameraToWorld[1][1], unity_CameraToWorld[2][1]) * r0.yyy;
  r0.xyw = float3(unity_CameraToWorld[0][0], unity_CameraToWorld[1][0], unity_CameraToWorld[2][0]) * r0.xxx + r1.xyz;
  r0.xyz = float3(unity_CameraToWorld[0][2], unity_CameraToWorld[1][2], unity_CameraToWorld[2][2]) * r0.zzz + r0.xyw;
  r0.xyz = float3(unity_CameraToWorld[0][3], unity_CameraToWorld[1][3], unity_CameraToWorld[2][3]) + r0.xyz;
  r1.xyzw = BT_G2.xyzw;
  r1.xyz = r1.xyz * float3(2,2,2) + float3(-1,-1,-1);
  r0.xyz = r0.xyz * float3(0.00048828125,0.00390625,0.00048828125) + float3(0.5,0,0.5);
  r2.xyzw = _Irradiance0.SampleLevel(sampler_Irradiance0, r0.xyz, 0).xyzw;
  x0[0].xyz = r2.xyz;
  r2.xyzw = _Irradiance1.SampleLevel(sampler_Irradiance1, r0.xyz, 0).xyzw;
  x0[1].xyz = r2.xyz;
  r2.xyzw = _Irradiance2.SampleLevel(sampler_Irradiance2, r0.xyz, 0).xyzw;
  x0[2].xyz = r2.xyz;
  r2.xyzw = _Irradiance3.SampleLevel(sampler_Irradiance3, r0.xyz, 0).xyzw;
  x0[3].xyz = r2.xyz;
  r2.xyzw = _Irradiance4.SampleLevel(sampler_Irradiance4, r0.xyz, 0).xyzw;
  x0[4].xyz = r2.xyz;
  r0.xyzw = _Irradiance5.SampleLevel(sampler_Irradiance5, r0.xyz, 0).xyzw;
  x0[5].xyz = r0.xyz;
  r0.xyz = cmp(r1.xyz < float3(0,0,0));
  r0.x = r0.x ? 1 : 0;
  r1.xyz = r1.xyz * r1.xyz;
  r2.xyz = x0[r0.x+0].xyz;
  r0.xy = r0.yz ? float2(3,5) : float2(2,4);
  r0.xzw = x0[r0.x+0].xyz;
  r0.xzw = r1.yyy * r0.xzw;
  r0.xzw = r1.xxx * r2.xyz + r0.xzw;
  r1.xyw = x0[r0.y+0].xyz;
  o0.xyz = r1.zzz * r1.xyw + r0.xzw;
  o0.w = 0;
  return;
// END retail body
}


float FragMask(Varyings input) : SV_Target
{
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
    int2 coord = int2(input.positionCS.xy);
    uint flags = UnpackGBufferMaterialFlags(LOAD_TEXTURE2D_X(_BT_GBuffer0, coord).a);
    // retail reads the lighting target's alpha: 2 + self-shadow / 3 on an irradiance writer, at most 1 on every other writer
    float4 BT_LIGHTING = float4(0.0, 0.0, 0.0, (flags & BT_IRR_CLASS_MASK) == BT_IRR_CLASS_IRRADIANCE ? 2.0 : 0.0);
    float o0 = 0;
    BTIrradianceMask_87a291cb(BT_LIGHTING, o0);
    return o0;
}

float4 FragApply(Varyings input) : SV_Target
{
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);
    int2 coord = int2(input.positionCS.xy);
    float rawDepth = LOAD_TEXTURE2D_X(_BT_DepthTex, coord).r;
    float2 uv = GetNormalizedScreenSpaceUV(input.positionCS);
    float3 P = ComputeWorldSpacePosition(uv, rawDepth, UNITY_MATRIX_I_VP);
    float4 BT_MASK = LOAD_TEXTURE2D_X(_BT_IrradianceMask, coord);
    float4 BT_DEPTH = rawDepth.xxxx;
    float4 BT_G2 = float4(UnpackGBufferNormal(LOAD_TEXTURE2D_X(_BT_GBuffer2, coord).rgb) * 0.5 + 0.5, 0.0);   // retail's unorm normal
    float3 v2 = mul(unity_WorldToCamera, float4(P, 1.0)).xyz;   // retail: the view ray in z-forward camera space (rescaled by depth)
    float4 o0 = 0;
    BTIrradianceApply_6f051759(v2, BT_MASK, BT_DEPTH, BT_G2, o0);
    return o0;
}

#undef cmp
// END harness-extract

#endif
