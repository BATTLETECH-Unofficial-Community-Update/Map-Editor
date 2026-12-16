#ifndef BT_AMBIENT_OCCLUSION_BODY_INCLUDED
#define BT_AMBIENT_OCCLUSION_BODY_INCLUDED

// u7-ao-port-1: retail PostProcessing v1 "Hidden/Post FX/Ambient Occlusion" pixel programs (U6
// Project/Assets/Resources/hbs-shaders/postfx/postfx-ambientocclusion.shader, recovered; retail runs them from
// AmbientOcclusionComponent.PopulateCommandBuffer on the GBuffer source, full-colour composite): pass 2 ps_ae5eccfdb2060c4e
// (occlusion from G2 normal and depth, o = (R*I*sum/N)^0.6, no _HEIGHT_AO), pass 4 ps_cb9d856e2a8a92a6 (horizontal blur, G2 reference
// normal), pass 5 ps_8a9fb2cf5eee039e (vertical blur), pass 6 ps_0a223cdf5d5f22c9 (composite rgb * (1 - o), alpha kept).
// Generated line for line by aoport-1/gen_body.py. The one substitution is the G2 shim: the two _CameraGBufferTexture2 reads call
// BTAO_SampleG2, which turns URP's gBuffer[2] into retail's encoding (below). Uniform names are retail's; BTAmbientOcclusionFeature
// sets them per draw as AmbientOcclusionComponent.cs:158-161 and CommandBuffer.Blit do.

#define cmp -

Texture2D _CameraDepthTexture;
SamplerState sampler_CameraDepthTexture;
Texture2D _MainTex;
SamplerState sampler_MainTex;
Texture2D _OcclusionTexture;
SamplerState sampler_OcclusionTexture;
Texture2D _BT_AO_GBuffer2;        // URP resources.gBuffer[2]: normal (signed, or octahedral under _GBUFFER_NORMALS_OCT), smoothness
float4 _BT_AO_GBuffer2Clear;      // the clear value URP gave that texture (its TextureDesc.clearColor)

float4 _MainTex_TexelSize;
float4 _CameraDepthTexture_ST;
int _SampleCount;
float _Intensity;
float _Radius;
float _Downsample;

// Squared distance under which a G2 texel still holds URP's clear value. URP clears gBuffer[2] with the camera colour target's
// clear value (DeferredLights.cs:441-449 copies cameraColor's TextureDesc; UniversalRendererRenderGraph.cs:443, 482-515 = the camera
// background colour), stored in the G2 format (R8G8B8A8_SNorm here: error <= 0.5/127 per channel, squared sum <= 4.7e-5). A written unit
// normal is at least ~1 away from a black clear.
#define BTAO_G2_CLEAR_EPS 1e-4

// G2 shim: retail G2 = n * 0.5 + 0.5 (ARGB2101010), 0 where no deferred surface wrote; the retail programs test dot(G2, G2) != 0 and
// decode G2 * 2 - 1. URP stores n raw (m_AccurateGbufferNormals 0: PackNormalsTexture.hlsl PackNormalWSToTexture) and leaves its clear
// value where nothing wrote, so: still the clear value -> retail's 0 (empty), else n * 0.5 + 0.5. Point sampling: URP's gBuffer[2]
// inherits the camera colour's Bilinear filter (UniversalRendererRenderGraph.cs:2018); retail's G2 filter is not known here (final.md).
float4 BTAO_SampleG2(float2 uv)
{
    float4 g = _BT_AO_GBuffer2.Sample(sampler_PointClamp, uv);
    float3 d = g.xyz - _BT_AO_GBuffer2Clear.xyz;
    if (dot(d, d) < BTAO_G2_CLEAR_EPS)
        return float4(0, 0, 0, g.w);
#if defined(_GBUFFER_NORMALS_OCT)
    float3 n = UnpackGBufferNormal(g.xyz);
#else
    float3 n = g.xyz;
#endif
    return float4(n * 0.5 + 0.5, g.w);
}

// ---- retail pass 2: postfx-ambientocclusion.shader:620-761, verbatim except the G2 shim line
void ps_ae5eccfdb2060c4e_impl(
  float4 v0 : SV_POSITION0,
  float2 v1 : TEXCOORD0,
  float2 w1 : TEXCOORD1,
  float2 v2 : TEXCOORD2,
  inout float4 o0 : SV_Target0)
{
  float4 r0,r1,r2,r3,r4,r5,r6,r7;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.xy = v1.xy * _CameraDepthTexture_ST.xy + _CameraDepthTexture_ST.zw;
  r1.xyzw = BTAO_SampleG2(r0.xy).xyzw; // G2 shim (retail: _CameraGBufferTexture2.Sample(sampler_CameraGBufferTexture2, r0.xy))
  r0.z = dot(r1.xyz, r1.xyz);
  r0.z = cmp(r0.z != 0.000000);
  r0.z = r0.z ? -1 : -0;
  r1.xyz = r1.xyz * float3(2,2,2) + r0.zzz;
  r2.xyz = float3(unity_WorldToCamera[0][1], unity_WorldToCamera[1][1], unity_WorldToCamera[2][1]) * r1.yyy;
  r1.xyw = float3(unity_WorldToCamera[0][0], unity_WorldToCamera[1][0], unity_WorldToCamera[2][0]) * r1.xxx + r2.xyz;
  r1.xyz = float3(unity_WorldToCamera[0][2], unity_WorldToCamera[1][2], unity_WorldToCamera[2][2]) * r1.zzz + r1.xyw;
  r2.xyzw = _CameraDepthTexture.Sample(sampler_CameraDepthTexture, r0.xy).xyzw;
  r0.z = 1 + -unity_OrthoParams.w;
  r0.w = _ZBufferParams.x * r2.x;
  r1.w = -unity_OrthoParams.w * r0.w + 1;
  r0.w = r0.z * r0.w + _ZBufferParams.y;
  r0.w = r1.w / r0.w;
  r2.xy = cmp(r0.xy < float2(0,0));
  r1.w = (int)r2.y | (int)r2.x;
  r1.w = (int)r1.w & 1;
  r0.xy = cmp(float2(1,1) < r0.xy);
  r0.x = (int)r0.y | (int)r0.x;
  r0.x = r0.x ? 1 : 0;
  r0.x = (int)r0.x + (int)r1.w;
  r0.x = (int)r0.x;
  r0.y = cmp(9.99999975e-006 >= r0.w);
  r0.y = r0.y ? 1.000000 : 0;
  r0.x = r0.x + r0.y;
  r0.x = 100000000 * r0.x;
  r2.z = r0.w * _ProjectionParams.z + r0.x;
  r0.xy = w1.xy * float2(2,2) + float2(-1,-1);
  r0.xy = -float2(unity_CameraProjection[0][2], unity_CameraProjection[1][2]) + r0.xy;
  r3.x = unity_CameraProjection[0][0];
  r3.y = unity_CameraProjection[1][1];
  r0.xy = r0.xy / r3.xy;
  r0.w = 1 + -r2.z;
  r0.w = unity_OrthoParams.w * r0.w + r2.z;
  r2.xy = r0.xy * r0.ww;
  r0.xy = _Downsample.xx * v1.xy;
  r0.xy = _ScreenParams.xy * r0.xy;
  r0.xy = floor(r0.xy);
  r0.x = dot(float2(0.0671105608,0.00583714992), r0.xy);
  r0.x = frac(r0.x);
  r0.x = 52.9829178 * r0.x;
  r0.x = frac(r0.x);
  r0.y = asint(_SampleCount);
  r4.x = 12.9898005;
  r0.w = 0;
  r1.w = 0;
  [loop] while (true) {
    r2.w = cmp((int)r1.w >= asint(_SampleCount));
    [branch] if (r2.w != 0) break;
    r2.w = (int)r1.w;
    r2.w = 1.00010002 * r2.w;
    r4.y = floor(r2.w);
    r2.w = 78.2330017 * r4.y;
    r2.w = sin(r2.w);
    r2.w = 43758.5469 * r2.w;
    r2.w = frac(r2.w);
    r2.w = r2.w + r0.x;
    r2.w = frac(r2.w);
    r5.z = r2.w * 2 + -1;
    r2.w = dot(r4.xy, float2(1,78.2330017));
    r2.w = sin(r2.w);
    r2.w = 43758.5469 * r2.w;
    r2.w = frac(r2.w);
    r2.w = r2.w + r0.x;
    r2.w = 6.28318548 * r2.w;
    sincos(r2.w, r6.x, r7.x);
    r2.w = -r5.z * r5.z + 1;
    r2.w = sqrt(r2.w);
    r7.y = r6.x;
    r5.xy = r7.xy * r2.ww;
    r2.w = 1 + r4.y;
    r2.w = r2.w / r0.y;
    r2.w = sqrt(r2.w);
    r2.w = _Radius * r2.w;
    r4.yzw = r5.xyz * r2.www;
    r2.w = dot(-r1.xyz, r4.yzw);
    r2.w = cmp(r2.w >= 0);
    r4.yzw = r2.www ? -r4.yzw : r4.yzw;
    r4.yzw = r4.yzw + r2.xyz;
    r3.zw = float2(unity_CameraProjection[0][1], unity_CameraProjection[1][1]) * r4.zz;
    r3.zw = float2(unity_CameraProjection[0][0], unity_CameraProjection[1][0]) * r4.yy + r3.zw;
    r3.zw = float2(unity_CameraProjection[0][2], unity_CameraProjection[1][2]) * r4.ww + r3.zw;
    r2.w = 1 + -r4.w;
    r2.w = unity_OrthoParams.w * r2.w + r4.w;
    r3.zw = r3.zw / r2.ww;
    r3.zw = float2(1,1) + r3.zw;
    r4.yz = float2(0.5,0.5) * r3.zw;
    r4.yz = r4.yz * _CameraDepthTexture_ST.xy + _CameraDepthTexture_ST.zw;
    r5.xyzw = _CameraDepthTexture.Sample(sampler_CameraDepthTexture, r4.yz).xyzw;
    r2.w = _ZBufferParams.x * r5.x;
    r4.w = -unity_OrthoParams.w * r2.w + 1;
    r2.w = r0.z * r2.w + _ZBufferParams.y;
    r2.w = r4.w / r2.w;
    r5.xy = cmp(r4.yz < float2(0,0));
    r4.w = (int)r5.y | (int)r5.x;
    r4.yz = cmp(float2(1,1) < r4.yz);
    r4.y = (int)r4.z | (int)r4.y;
    r4.yw = r4.yw ? float2(1,1) : 0;
    r4.y = (int)r4.y + (int)r4.w;
    r4.y = (int)r4.y;
    r4.z = cmp(9.99999975e-006 >= r2.w);
    r4.z = r4.z ? 1.000000 : 0;
    r4.y = r4.y + r4.z;
    r4.y = 100000000 * r4.y;
    r5.z = r2.w * _ProjectionParams.z + r4.y;
    r3.zw = -float2(unity_CameraProjection[0][2], unity_CameraProjection[1][2]) + r3.zw;
    r3.zw = float2(-1,-1) + r3.zw;
    r3.zw = r3.zw / r3.xy;
    r2.w = 1 + -r5.z;
    r2.w = unity_OrthoParams.w * r2.w + r5.z;
    r5.xy = r3.zw * r2.ww;
    r4.yzw = r5.xyz + -r2.xyz;
    r2.w = dot(r4.yzw, r1.xyz);
    r2.w = -r2.z * 0.00200000009 + r2.w;
    r2.w = max(0, r2.w);
    r3.z = dot(r4.yzw, r4.yzw);
    r3.z = 9.99999975e-005 + r3.z;
    r2.w = r2.w / r3.z;
    r0.w = r2.w + r0.w;
    r1.w = (int)r1.w + 1;
  }
  r0.x = _Radius * r0.w;
  r0.x = _Intensity * r0.x;
  r0.x = r0.x / r0.y;
  r0.x = log2(r0.x);
  r0.x = 0.600000024 * r0.x;
  o0.x = exp2(r0.x);
  o0.yzw = r1.xyz * float3(0.5,0.5,0.5) + float3(0.5,0.5,0.5);
  return;
}

// ---- retail pass 4: postfx-ambientocclusion.shader:1242-1314, verbatim except the G2 shim line
void ps_cb9d856e2a8a92a6_impl(
  float4 v0 : SV_POSITION0,
  float2 v1 : TEXCOORD0,
  float2 w1 : TEXCOORD1,
  float2 v2 : TEXCOORD2,
  inout float4 o0 : SV_Target0)
{
  float4 r0,r1,r2,r3,r4;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.xyzw = BTAO_SampleG2(v2.xy).xyzw; // G2 shim (retail: _CameraGBufferTexture2.Sample(sampler_CameraGBufferTexture2, v2.xy))
  r0.w = dot(r0.xyz, r0.xyz);
  r0.w = cmp(r0.w != 0.000000);
  r0.w = r0.w ? -1 : -0;
  r0.xyz = r0.xyz * float3(2,2,2) + r0.www;
  r1.xyz = float3(unity_WorldToCamera[0][1], unity_WorldToCamera[1][1], unity_WorldToCamera[2][1]) * r0.yyy;
  r0.xyw = float3(unity_WorldToCamera[0][0], unity_WorldToCamera[1][0], unity_WorldToCamera[2][0]) * r0.xxx + r1.xyz;
  r0.xyz = float3(unity_WorldToCamera[0][2], unity_WorldToCamera[1][2], unity_WorldToCamera[2][2]) * r0.zzz + r0.xyw;
  r1.x = _MainTex_TexelSize.x;
  r1.y = 0;
  r2.xyzw = -r1.xyxy * float4(2.76923084,1.38461542,6.46153831,3.23076916) + v2.xyxy;
  r1.xyzw = r1.xyxy * float4(2.76923084,1.38461542,6.46153831,3.23076916) + v2.xyxy;
  r3.xyzw = _MainTex.Sample(sampler_MainTex, r2.xy).xyzw;
  r2.xyzw = _MainTex.Sample(sampler_MainTex, r2.zw).xyzw;
  r3.yzw = r3.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r0.w = dot(r0.xyz, r3.yzw);
  r0.w = -0.800000012 + r0.w;
  r0.w = saturate(5.00000048 * r0.w);
  r3.y = r0.w * -2 + 3;
  r0.w = r0.w * r0.w;
  r0.w = r3.y * r0.w;
  r0.w = 0.31621623 * r0.w;
  r3.x = r3.x * r0.w;
  r4.xyzw = _MainTex.Sample(sampler_MainTex, v2.xy).xyzw;
  r3.x = r4.x * 0.227027029 + r3.x;
  r4.xyzw = _MainTex.Sample(sampler_MainTex, r1.xy).xyzw;
  r1.xyzw = _MainTex.Sample(sampler_MainTex, r1.zw).xyzw;
  r3.yzw = r4.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r3.y = dot(r0.xyz, r3.yzw);
  r3.y = -0.800000012 + r3.y;
  r3.y = saturate(5.00000048 * r3.y);
  r3.z = r3.y * -2 + 3;
  r3.y = r3.y * r3.y;
  r3.y = r3.z * r3.y;
  r3.z = 0.31621623 * r3.y;
  r0.w = r3.y * 0.31621623 + r0.w;
  r3.x = r4.x * r3.z + r3.x;
  r2.yzw = r2.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r2.y = dot(r0.xyz, r2.yzw);
  r2.y = -0.800000012 + r2.y;
  r2.y = saturate(5.00000048 * r2.y);
  r2.z = r2.y * -2 + 3;
  r2.y = r2.y * r2.y;
  r2.y = r2.z * r2.y;
  r2.z = 0.0702702701 * r2.y;
  r0.w = r2.y * 0.0702702701 + r0.w;
  r2.x = r2.x * r2.z + r3.x;
  r1.yzw = r1.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r1.y = dot(r0.xyz, r1.yzw);
  o0.yzw = r0.xyz * float3(0.5,0.5,0.5) + float3(0.5,0.5,0.5);
  r0.x = -0.800000012 + r1.y;
  r0.x = saturate(5.00000048 * r0.x);
  r0.y = r0.x * -2 + 3;
  r0.x = r0.x * r0.x;
  r0.x = r0.y * r0.x;
  r0.y = 0.0702702701 * r0.x;
  r0.x = r0.x * 0.0702702701 + r0.w;
  r0.x = 0.227027029 + r0.x;
  r0.y = r1.x * r0.y + r2.x;
  o0.x = r0.y / r0.x;
  return;
}

// ---- retail pass 5: postfx-ambientocclusion.shader:1434-1499, verbatim except the G2 shim line
void ps_8a9fb2cf5eee039e_impl(
  float4 v0 : SV_POSITION0,
  float2 v1 : TEXCOORD0,
  float2 w1 : TEXCOORD1,
  float2 v2 : TEXCOORD2,
  inout float4 o0 : SV_Target0)
{
  float4 r0,r1,r2,r3,r4;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.x = _MainTex_TexelSize.y / _Downsample;
  r0.yz = float2(1.38461542,3.23076916);
  r1.xyzw = float4(-0,-2.76923084,-0,-6.46153831) * r0.yxzx + v2.xyxy;
  r0.xyzw = float4(0,2.76923084,0,6.46153831) * r0.yxzx + v2.xyxy;
  r2.xyzw = _MainTex.Sample(sampler_MainTex, r1.xy).xyzw;
  r1.xyzw = _MainTex.Sample(sampler_MainTex, r1.zw).xyzw;
  r2.yzw = r2.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r3.xyzw = _MainTex.Sample(sampler_MainTex, v2.xy).xyzw;
  r3.yzw = r3.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r2.y = dot(r3.yzw, r2.yzw);
  r2.y = -0.800000012 + r2.y;
  r2.y = saturate(5.00000048 * r2.y);
  r2.z = r2.y * -2 + 3;
  r2.y = r2.y * r2.y;
  r2.y = r2.z * r2.y;
  r2.y = 0.31621623 * r2.y;
  r2.x = r2.x * r2.y;
  r2.x = r3.x * 0.227027029 + r2.x;
  r4.xyzw = _MainTex.Sample(sampler_MainTex, r0.xy).xyzw;
  r0.xyzw = _MainTex.Sample(sampler_MainTex, r0.zw).xyzw;
  r4.yzw = r4.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r2.z = dot(r3.yzw, r4.yzw);
  r2.z = -0.800000012 + r2.z;
  r2.z = saturate(5.00000048 * r2.z);
  r2.w = r2.z * -2 + 3;
  r2.z = r2.z * r2.z;
  r2.z = r2.w * r2.z;
  r2.w = 0.31621623 * r2.z;
  r2.y = r2.z * 0.31621623 + r2.y;
  r2.x = r4.x * r2.w + r2.x;
  r1.yzw = r1.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r1.y = dot(r3.yzw, r1.yzw);
  r1.y = -0.800000012 + r1.y;
  r1.y = saturate(5.00000048 * r1.y);
  r1.z = r1.y * -2 + 3;
  r1.y = r1.y * r1.y;
  r1.y = r1.z * r1.y;
  r1.z = 0.0702702701 * r1.y;
  r1.y = r1.y * 0.0702702701 + r2.y;
  r1.x = r1.x * r1.z + r2.x;
  r0.yzw = r0.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r0.y = dot(r3.yzw, r0.yzw);
  o0.yzw = r3.yzw * float3(0.5,0.5,0.5) + float3(0.5,0.5,0.5);
  r0.y = -0.800000012 + r0.y;
  r0.y = saturate(5.00000048 * r0.y);
  r0.z = r0.y * -2 + 3;
  r0.y = r0.y * r0.y;
  r0.y = r0.z * r0.y;
  r0.z = 0.0702702701 * r0.y;
  r0.y = r0.y * 0.0702702701 + r1.y;
  r0.y = 0.227027029 + r0.y;
  r0.x = r0.x * r0.z + r1.x;
  o0.x = r0.x / r0.y;
  return;
}

// ---- retail pass 6: postfx-ambientocclusion.shader:1621-1685, verbatim except the G2 shim line
void ps_0a223cdf5d5f22c9_impl(
  float4 v0 : SV_POSITION0,
  float2 v1 : TEXCOORD0,
  float2 w1 : TEXCOORD1,
  float2 v2 : TEXCOORD2,
  inout float4 o0 : SV_Target0)
{
  float4 r0,r1,r2,r3,r4;
  uint4 bitmask, uiDest;
  float4 fDest;

  r0.xy = _MainTex_TexelSize.xy / _Downsample.xx;
  r1.xy = v2.xy + -r0.xy;
  r1.xyzw = _OcclusionTexture.Sample(sampler_OcclusionTexture, r1.xy).xyzw;
  r1.yzw = r1.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r2.xyzw = _OcclusionTexture.Sample(sampler_OcclusionTexture, v2.xy).xyzw;
  r2.yzw = r2.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r1.y = dot(r2.yzw, r1.yzw);
  r1.y = -0.800000012 + r1.y;
  r1.y = saturate(5.00000048 * r1.y);
  r1.z = r1.y * -2 + 3;
  r1.y = r1.y * r1.y;
  r1.y = r1.z * r1.y;
  r1.x = r1.x * r1.y + r2.x;
  r0.zw = -r0.yx;
  r3.xyzw = v2.xyxy + r0.xzwy;
  r0.xy = v2.xy + r0.xy;
  r0.xyzw = _OcclusionTexture.Sample(sampler_OcclusionTexture, r0.xy).xyzw;
  r4.xyzw = _OcclusionTexture.Sample(sampler_OcclusionTexture, r3.xy).xyzw;
  r3.xyzw = _OcclusionTexture.Sample(sampler_OcclusionTexture, r3.zw).xyzw;
  r4.yzw = r4.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r1.z = dot(r2.yzw, r4.yzw);
  r1.z = -0.800000012 + r1.z;
  r1.z = saturate(5.00000048 * r1.z);
  r1.w = r1.z * -2 + 3;
  r1.z = r1.z * r1.z;
  r2.x = r1.w * r1.z;
  r1.y = r1.w * r1.z + r1.y;
  r1.x = r4.x * r2.x + r1.x;
  r3.yzw = r3.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r1.z = dot(r2.yzw, r3.yzw);
  r1.z = -0.800000012 + r1.z;
  r1.z = saturate(5.00000048 * r1.z);
  r1.w = r1.z * -2 + 3;
  r1.z = r1.z * r1.z;
  r2.x = r1.w * r1.z;
  r1.y = r1.w * r1.z + r1.y;
  r1.x = r3.x * r2.x + r1.x;
  r0.yzw = r0.yzw * float3(2,2,2) + float3(-1,-1,-1);
  r0.y = dot(r2.yzw, r0.yzw);
  r0.y = -0.800000012 + r0.y;
  r0.y = saturate(5.00000048 * r0.y);
  r0.z = r0.y * -2 + 3;
  r0.y = r0.y * r0.y;
  r0.w = r0.z * r0.y;
  r0.y = r0.z * r0.y + r1.y;
  r0.y = 1 + r0.y;
  r0.x = r0.x * r0.w + r1.x;
  r0.x = r0.x / r0.y;
  r0.x = 1 + -r0.x;
  r1.xyzw = _MainTex.Sample(sampler_MainTex, v2.xy).xyzw;
  o0.xyz = r1.xyz * r0.xxx;
  o0.w = r1.w;
  return;
}

#undef cmp

#endif // BT_AMBIENT_OCCLUSION_BODY_INCLUDED
