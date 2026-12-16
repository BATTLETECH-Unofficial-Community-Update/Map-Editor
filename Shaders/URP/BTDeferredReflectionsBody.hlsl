#ifndef BT_DEFERRED_REFLECTIONS_BODY_INCLUDED
#define BT_DEFERRED_REFLECTIONS_BODY_INCLUDED

// u7-deferred-reflections-1: retail Hidden/BT-DeferredReflections pass 0, SimGame room program ps_bb5bf3d7d84ec2d1
// (bt-deferredreflections.shader:7448-7565, dispatch :14526 = _BT_SIM_GAME, no _SPACE/_BT_CUSTOM_REFLECTION/_BT_ONLYLIT/_OVERLAY_RAIN/
// _PORTRAITCAM/_LOADINGSCREEN) and its _SPACE twin ps_ae91d8af7ad5e47a (:10817-10939, dispatch :14682), which adds only the material-id
// 1/3 early out (:10868-10871). Ported operation by operation in retail's order; the comments name the retail registers.
// What the engine bound as unity_SpecCube0 / _HDR / _BoxMin / _BoxMax / _ProbePosition and unity_SpecCube1_ProbePosition.w (the
// probe's blend distance) arrives as BTReflProbe from BTDeferredReflectionsFeature, one draw per probe.
// Inputs the caller decodes from URP's G-buffer (BTDeferredReflections.shader): P world position, lin01 = Linear01Depth (retail r0.w),
// N unit world normal (retail normalize(G2.xyz * 2 - 1)), albedo (G0.rgb), occlusion (G0.a), metallic (G1.x), smoothness (G1.z),
// materialId (G2.w), G3 (the emission/lighting buffer before lighting).

struct BTReflProbe
{
    float4 hdr;            // unity_SpecCube0_HDR
    float4 probePosition;  // unity_SpecCube0_ProbePosition (w > 0: box projection)
    float3 boxMin;         // unity_SpecCube0_BoxMin.xyz
    float3 boxMax;         // unity_SpecCube0_BoxMax.xyz
    float blendDistance;   // unity_SpecCube1_ProbePosition.w
};

float4 BTRetailDeferredReflection(float3 P, float lin01, float3 N, float3 camPos,
    float3 albedo, float occlusion, float metallic, float smoothness, float materialId, float3 G3,
    TEXTURECUBE_PARAM(cube, cubeSampler), BTReflProbe probe)
{
    float3 V = -camPos + P;                                   // r3.xyz = -_WorldSpaceCameraPos + r0.xyz       :7474
    float k = dot(V, V);                                      // :7475
    k = rsqrt(k);                                             // :7476
    V = V * k;                                                // :7477
    k = dot(V, N);                                            // :7478
    k = k + k;                                                // :7479
    float3 R = N * -k + V;                                    // r4.xyz = r2.xyz * -r1.zzz + r3.xyz            :7480
    [branch] if (0 < probe.probePosition.w)                   // :7481-7482
    {
        float3 bmin = -probe.blendDistance + probe.boxMin;    // r5 :7483
        float3 bmax = probe.blendDistance + probe.boxMax;     // r6 :7484
        float rl = dot(R, R);                                 // :7485
        rl = rsqrt(rl);                                       // :7486
        float3 Rn = R * rl;                                   // r7 :7487
        bmax = bmax + -P;                                     // :7488
        bmax = bmax / Rn;                                     // :7489
        bmin = bmin + -P;                                     // :7490
        bmin = bmin / Rn;                                     // :7491
        float3 t = (float3(0, 0, 0) < Rn) ? bmax : bmin;      // r8 / r5 :7492-7493
        float f = min(t.x, t.y);                              // :7494
        f = min(f, t.z);                                      // :7495
        float3 o = -probe.probePosition.xyz + P;              // :7496
        R = Rn * f + o;                                       // :7497
    }
#if defined(_SPACE)
    [branch] if (materialId == 0.333333343)                   // ps_ae91d8af :10868-10871
        return float4(0, 0, 0, 0);
#endif
    [branch] if (0.999000013 < lin01)                         // sky: G3 unchanged, alpha 1  :7499-7505
        return float4(G3, 1);
    bool veg = materialId == 0.666666687;                     // r0.w :7508
    float3 vegKd = float3(0.980400026, 0.980400026, 0.980400026) * albedo;              // r7 :7509
    float4 r8 = float4(-0.0399999991, -0.0399999991, -0.0399999991, -0.25) + float4(albedo, occlusion);   // :7510
    float4 r9;
    r9.yzw = metallic * r8.xyz + float3(0.0399999991, 0.0399999991, 0.0399999991);     // F0 :7511
    r9.x = -metallic * 0.959999979 + 0.959999979;             // oneMinusReflectivity :7512
    float3 kd = r9.xxx * albedo;                              // :7513
    kd = veg ? vegKd : kd;                                    // :7514
    float4 lobe = veg ? float4(0.980400026, 0.0195999984, 0.0195999984, 0.0195999984) : r9;   // r7 :7515
    float pr = 1 + -smoothness;                               // r0.w :7516
    float so = saturate(r8.w + r8.w);                         // :7517
    float so3 = so * -2 + 3;                                  // :7518
    so = so * so;                                             // :7519
    so = so3 * so;                                            // smoothstep spec occlusion :7520
    float mip = -pr * 0.699999988 + 1.70000005;               // :7521
    mip = mip * pr;                                           // :7522
    mip = 6 * mip;                                            // :7523
    float4 c = SAMPLE_TEXTURECUBE_LOD(cube, cubeSampler, R, mip);   // :7524
    float s = -1 + c.w;                                       // DecodeHDR :7525-7530
    s = probe.hdr.w * s + 1;
    s = log2(s);
    s = probe.hdr.y * s;
    s = exp2(s);
    s = probe.hdr.x * s;
    float3 refl = s * c.xyz;                                  // :7531
    refl = refl * so;                                         // :7532
    bool above = 0 < materialId;                              // :7533
    bool below = materialId < 0.5;                            // :7534
    bool gate = below ? above : false;                        // :7535
    refl = gate ? float3(0, 0, 0) : refl;                     // terrain/rings id 1/3: no reflection :7536
    float nov = saturate(dot(N, -V));                         // :7537
    float q = pr * pr;                                        // :7538
    q = q * q + 1;                                            // :7539
    q = 1 / q;                                                // surface reduction 1/(1+pr^4) :7540
    float graz = -lobe.x + smoothness;                        // :7541
    graz = saturate(1 + graz);                                // saturate(S + reflectivity) :7542
    float3 rs = q * refl;                                     // r2.yzw :7543
    float fr = 1 + -nov;                                      // :7544
    float f2 = fr * fr;                                       // :7545
    f2 = f2 * f2;                                             // :7546
    fr = f2 * fr;                                             // Pow5 :7547
    float3 F = graz + -lobe.yzw;                              // :7548
    F = fr * F + lobe.yzw;                                    // :7549
    float3 d1 = -probe.boxMax + P;                            // :7550
    float3 d0 = probe.boxMin + -P;                            // :7551
    float3 d = max(d1, d0);                                   // :7552
    d = max(float3(0, 0, 0), d);                              // :7553
    float dist = dot(d, d);                                   // :7554
    dist = sqrt(dist);                                        // :7555
    dist = dist / probe.blendDistance;                        // :7556
    float fade = saturate(1 + -dist);                         // box fade :7557
    float3 e = G3 * kd;                                       // r0.yzw = r5.xyz * r1.xyw :7558
    e = e * occlusion;                                        // :7559
    e = rs * F + e;                                           // :7560
    e = e * fade;                                             // :7561
    return float4(max(float3(0, 0, 0), e), 1);                // :7562-7563
}

// Which pixels one probe draw writes: the surface must lie inside the probe box widened by its blend distance (an axis-aligned box,
// bounds +- blendDistance). U6 measured (attrib-1 section 18.3, CMD_CENTER): a box covering a surface only on screen leaves it as it
// was (50 of 50), and the blend zone takes the probe's faded value (RD = Dn), so the draw is volume-bounded, not the screen raster.
bool BTReflInsideWidenedBox(float3 p, float3 bmin, float3 bmax)
{
    return all(p >= bmin) && all(p <= bmax);
}

#endif
