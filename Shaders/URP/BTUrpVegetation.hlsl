#ifndef BT_URP_VEGETATION_INCLUDED
#define BT_URP_VEGETATION_INCLUDED

// Shared Unity 7 URP vegetation helpers for BT_Vegetation, BT_Vegetation_Combine, and BT_Vegetation_LOD:
//   - Retail-parity vertex wind animation (_TREE_WIND / !_TREE_LOWQUAL): global trunk sway, spherical
//     BTWindZone blast waves (footsteps/explosions on trees with _Size > 3 m), and frond/leaf flutter.
//   - Coverage-preserving mipmap alpha clipping so distant pine needles do not erode into bare sticks.
//   - Gentle canopy-dome normal softening on foliage cards (preserving crisp cylindrical trunk bark).
//   - Deterministic per-tree world-root color & luminance variation.
//   - View-dependent sun forward-scattering layered onto retail BTFoliageTransmission.
//
// Shaders include BTUrpCommon.hlsl first, optionally define BT_SHRUB_SINK and/or BT_VEGETATION_COMBINE,
// and declare `#pragma dynamic_branch _ _TREE_WIND` and `#pragma dynamic_branch _ _TREE_LOWQUAL`.

float4 _BT_GlobalWind;
float4 _BT_GlobalWind_Properties;
#if !defined(BT_VEGETATION_COMBINE)
float4 _BT_WindZonePos[64];
float4 _BT_WindZoneProps[64];
float _BT_WindZoneCount;
#endif

half _TrunkStiffness;
half _FrondStiffness;
float _Size;

// Exact retail gust wave: cos(pi/10 * x)^2 * cos(3*pi/10 * x) * cos(pi/2 * x) + 0.02 * sin(5*pi/2 * x).
float BTWindWave(float phase)
{
    float4 w = float4(0.314159274, 0.942477822, 1.57079637, 7.85398197) * phase;
    float3 cw = cos(w.xyz);
    return cw.x * cw.x * cw.y * cw.z + 0.02 * sin(w.w);
}

// Rodrigues rotation around a unit horizontal axis u = (axisXZ.x, 0, axisXZ.y).
void BTRotateXZAxis(float2 axisXZ, float angle, inout float3 pos, inout float3 nrm, inout float3 tan)
{
    float s, c;
    sincos(angle, s, c);
    float omc = 1.0 - c;
    float ux = axisXZ.x;
    float uz = axisXZ.y;
    float3 r0 = float3(omc * ux * ux + c, -s * uz, omc * ux * uz);
    float3 r1 = float3(s * uz, c, -s * ux);
    float3 r2 = float3(omc * ux * uz, s * ux, omc * uz * uz + c);
    pos = float3(dot(r0, pos), dot(r1, pos), dot(r2, pos));
    nrm = float3(dot(r0, nrm), dot(r1, nrm), dot(r2, nrm));
    tan = float3(dot(r0, tan), dot(r1, tan), dot(r2, tan));
}

void BTApplyVegetationWind(inout BTAttributes input)
{
    if (!_TREE_WIND || _TREE_LOWQUAL)
        return;

    float wProp = max(_BT_GlobalWind_Properties.x, 0.0);
    float windMag = (wProp > 1.0) ? exp2(0.25 * log2(wProp)) : wProp;
    float3 globalWind = _BT_GlobalWind.xyz;
    float gwLenSq = dot(globalWind, globalWind);
    bool hasGlobalWind = (wProp > 1e-5) && (gwLenSq > 1e-6);

#if defined(BT_VEGETATION_COMBINE)
    // Combined shrubs bake world space into positionOS and carry each plant's world root in (uv1.x, uv1.y, uv2.x).
    if (hasGlobalWind && input.color.r > 0.0)
    {
        float3 windDirWS = globalWind * rsqrt(gwLenSq);
        float fPhase = (_Time.z + input.color.r + input.uv1.x + input.uv1.y + input.color.g * 50.0) * wProp;
        float flutter = BTWindWave(fPhase) * input.color.r * windMag * (1.0 - _FrondStiffness);
        input.positionOS.xyz += flutter * windDirWS;
    }
#else
    float3 treeOriginWS = unity_ObjectToWorld._m03_m13_m23;
    float tBase = _Time.z - input.color.r * 0.5;
    float heightFactor = saturate(input.positionOS.y * 0.0370370373);
    float3 windDirOS = float3(0.0, 0.0, 0.0);

    if (hasGlobalWind)
    {
        windDirOS = mul((float3x3)unity_WorldToObject, globalWind);
        float wdLenSq = dot(windDirOS, windDirOS);
        if (wdLenSq > 1e-8)
        {
            windDirOS *= rsqrt(wdLenSq);

            // 1. Global trunk sway along wind direction (retail bt-vegetation vs_94c5dab9699cd292).
            float swayPhase = tBase + (treeOriginWS.x + treeOriginWS.z) * 0.05;
            float swayMod = BTWindWave(swayPhase) * 0.2 + 0.9;
            float swayAngle = clamp(1.57079601 * windMag * heightFactor * swayMod * (1.0 - _TrunkStiffness), -0.55, 0.55);
            float2 swayAxisXZ = float2(windDirOS.z, -windDirOS.x);
            float axisLenSq = dot(swayAxisXZ, swayAxisXZ);
            if (axisLenSq > 1e-6 && abs(swayAngle) > 1e-5)
            {
                swayAxisXZ *= rsqrt(axisLenSq);
                BTRotateXZAxis(swayAxisXZ, swayAngle, input.positionOS.xyz, input.normalOS, input.tangentOS.xyz);
            }
        }
        else
        {
            hasGlobalWind = false;
        }
    }

    // 2. Spherical BTWindZone blast waves (footsteps, explosions, missiles) on trees taller than 3 m.
    int zoneCount = (_Size > 3.0) ? min((int)_BT_WindZoneCount, 64) : 0;
    if (zoneCount > 0)
    {
        float treeJitter = (sin(treeOriginWS.x + treeOriginWS.z) * 0.5 + 0.5) * 0.2 + 0.9;
        float blastHeight = 0.785398006 * heightFactor;
        float frondFlex = 1.0 - _FrondStiffness;
        [loop]
        for (int k = 0; k < zoneCount; k++)
        {
            float4 zPos = _BT_WindZonePos[k];
            float radius = zPos.w;
            if (radius <= 1e-4) continue;
            float3 relWS = zPos.xyz - treeOriginWS;
            float distSq = dot(relWS, relWS);
            float dist = sqrt(distSq);
            if (dist >= radius) continue;

            float3 relOS = mul((float3x3)unity_WorldToObject, relWS);
            float relOsLenSq = dot(relOS, relOS);
            float4 zProps = _BT_WindZoneProps[k];
            float u = saturate(dist / radius);
            float uSmooth = u * u * (3.0 - 2.0 * u);
            float intensity = zProps.x;
            if (uSmooth >= 0.25) intensity = zProps.y * 0.5;
            if (uSmooth >= 0.50) intensity = zProps.z * 0.333333343;
            if (uSmooth >= 0.75) intensity = zProps.w * 0.25;

            float edgeU = saturate((dist - radius * 0.75) / (radius * 0.25));
            float edgeFade = 1.0 - edgeU * edgeU * (3.0 - 2.0 * edgeU);
            float wave = BTWindWave(5.0 * (zPos.x + zPos.z + tBase)) * 0.25 + 0.75;
            float zAngle = clamp(-0.25 * intensity * edgeFade * treeJitter * blastHeight * wave, -0.52359879, 0.52359879);
            float xzLenSq = dot(relOS.xz, relOS.xz);
            if (xzLenSq > 1e-6)
            {
                float2 dirXZ = relOS.xz * rsqrt(xzLenSq);
                float2 zAxisXZ = float2(-dirXZ.y, dirXZ.x);
                BTRotateXZAxis(zAxisXZ, zAngle, input.positionOS.xyz, input.normalOS, input.tangentOS.xyz);
            }
            if (input.color.r > 0.0 && relOsLenSq > 1e-6)
            {
                float absX = abs(zProps.x);
                float fMag = (absX > 0.25) ? exp2(0.25 * log2(absX * 4.0)) : (absX * 4.0);
                float fPhase = 20.0 * (input.positionOS.x + input.positionOS.y + input.positionOS.z + tBase + input.color.g * 50.0);
                float fWave = BTWindWave(fPhase);
                float fFall = saturate((radius - dist) / radius);
                fFall = fFall * fFall * (3.0 - 2.0 * fFall);
                float fDisp = fWave * input.color.r * (0.25 * fMag) * frondFlex * fFall;
                input.positionOS.xyz += fDisp * (relOS * rsqrt(relOsLenSq));
            }
        }
    }

    // 3. Global frond/leaf flutter (foliage vertices where color.r > 0; trunks stay anchored).
    if (hasGlobalWind && input.color.r > 0.0)
    {
        float fPhase = (_Time.z + input.color.r + treeOriginWS.x + treeOriginWS.y + input.color.g * 50.0) * wProp;
        float flutter = BTWindWave(fPhase) * input.color.r * windMag * (1.0 - _FrondStiffness);
        input.positionOS.xyz += flutter * windDirOS;
    }
#endif
}

// Shared object-space pre-transform used by UniversalGBuffer, UniversalForward, ShadowCaster, DepthOnly, and DepthNormals
// so depth, shadows, and GBuffer vertices match to 0 ULP during wind motion and shrub LOD sinking.
void BTVegetationPrepareVertex(inout BTAttributes input)
{
    BTSinkShrub(input);
    BTApplyVegetationWind(input);
}

BTVaryings BTVegetationVertex(BTAttributes input)
{
    BTVaryings output = (BTVaryings)0;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);

    BTVegetationPrepareVertex(input);
    VertexPositionInputs pos = GetVertexPositionInputs(input.positionOS.xyz);
    VertexNormalInputs nrm = GetVertexNormalInputs(input.normalOS, input.tangentOS);

    output.positionCS = pos.positionCS;
    output.positionWS = pos.positionWS;
    output.normalWS = nrm.normalWS;
    output.tangentWS = float4(nrm.tangentWS, input.tangentOS.w * GetOddNegativeScale());
    output.uv0 = input.uv0;
#if defined(BT_VEGETATION_COMBINE)
    output.uv1 = input.uv1;
    output.uv2 = input.uv2;
#else
    // Carry world-space tree root position for fragment canopy softening and per-tree variation
    // without re-indexing _TreeBuffer in fragment shaders.
    float3 treeOriginWS = unity_ObjectToWorld._m03_m13_m23;
    output.uv1 = treeOriginWS.xy;
    output.uv2 = float2(treeOriginWS.z, 1.0);
#endif
    output.color = input.color;
    return output;
}

float3 BTTreeOriginWS(BTVaryings input)
{
    return float3(input.uv1.x, input.uv1.y, input.uv2.x);
}

// Mipmap coverage-preserving alpha clip: untouched at mip 0 (close-up), conservatively boosts alpha across
// higher mips so pine needles and fine leaf cards keep silhouette volume at tactical camera zoom.
void BTAlphaClipFoliage(half alpha, half cutoff, float2 uv, float4 texelSize)
{
#if defined(_ALPHATEST_ON)
    float2 dx = ddx(uv * texelSize.zw);
    float2 dy = ddy(uv * texelSize.zw);
    float deltaMaxSqr = max(dot(dx, dx), dot(dy, dy));
    float mip = max(0.0, 0.5 * log2(max(deltaMaxSqr, 1e-8)));
    half mipScale = (half)(1.0 + min(mip, 4.0) * 0.16);
    clip(alpha * mipScale - cutoff);
#endif
}

// Foliage mask separating leaf/needle cards from solid trunk bark.
// HBS tree meshes paint color.r == 0 on trunks and > 0 on foliage cards; weighting by transmission keeps
// leafless/burned branches closer to bark shading while giving live canopies full softening and tinting.
half BTFoliageMask(half vertexFlex, half transmission)
{
    return saturate(vertexFlex) * saturate(0.25h + 0.75h * transmission);
}

// Blend flat-card leaf normals gently toward a spherical canopy dome centered above the tree root.
// Trunks (foliageMask == 0) retain 100% of their crisp cylindrical normals; Low Tree Quality (_TREE_LOWQUAL) keeps retail shading.
half3 BTSoftenCanopyNormal(half3 normalWS, float3 positionWS, float3 treeOriginWS, half foliageMask, half strength)
{
    if (_TREE_LOWQUAL)
        return normalWS;
    half w = saturate(foliageMask) * strength;
    if (w <= 0.001h)
        return normalWS;
    float canopyCenterY = (_Size > 0.5) ? (_Size * 0.55) : 3.0;
    float3 canopyCenterWS = treeOriginWS + float3(0.0, canopyCenterY, 0.0);
    half3 outwardWS = SafeNormalize(half3(positionWS - canopyCenterWS + float3(0.0, 1.5, 0.0)));
    return SafeNormalize(lerp(normalWS, outwardWS, w));
}

// Deterministic 2D -> 2D hash (Dave Hoskins) free of sin() precision drift across large terrain coordinates.
float2 BTTreeHash2(float2 p)
{
    float3 p3 = frac(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return frac((p3.xx + p3.yz) * p3.zy);
}

// Subtle per-tree luminance (+-10% foliage, +-4% bark) and warm/cool hue tilt (+-5% R/B on foliage only).
// Disabled on Low Tree Quality (_TREE_LOWQUAL) to preserve retail look.
half3 BTApplyTreeInstanceTint(half3 albedo, float3 treeOriginWS, half foliageMask)
{
    if (_TREE_LOWQUAL)
        return albedo;
    float2 h = BTTreeHash2(treeOriginWS.xz);
    half lumAmt = lerp(0.04h, 0.10h, foliageMask);
    half lumScale = 1.0h + (half(h.x) * 2.0h - 1.0h) * lumAmt;
    half3 hueTilt = lerp(half3(0.95h, 1.00h, 1.04h), half3(1.05h, 1.02h, 0.94h), half(h.y));
    half3 tint = lerp(half3(1.0h, 1.0h, 1.0h), hueTilt, foliageMask) * lumScale;
    return albedo * tint;
}

// Retail foliage wrap-diffuse + backlit transmission, enhanced with a subtle view-dependent sun
// forward-scattering lobe so backlit pine needles and oak crowns glow naturally when looking toward the sun.
half3 BTFoliageTransmissionEnhanced(float3 positionWS, half3 normalWS, half3 albedo, half transmission)
{
    if (transmission <= 0.001h)
        return half3(0.0h, 0.0h, 0.0h);

    float4 shadowCoord = TransformWorldToShadowCoord(positionWS);
    Light mainLight = GetMainLight(shadowCoord, positionWS, half4(1, 1, 1, 1), true, false);
    half3 N = SafeNormalize(normalWS);
    half3 L = mainLight.direction;
    half ndlRaw = dot(N, L);
    half ndl = max(0.0h, ndlRaw);
    half wrap = saturate((ndlRaw + 0.8h) * 0.555555582h);
    half wrap2 = wrap * wrap;
    half wrapNdotL = lerp(ndl, wrap2 * wrap2 * 1.38888896h, transmission);
    half extraWrap = max(0.0h, wrapNdotL - ndl);
    half backNdotL = saturate(-ndlRaw);
    half shadow = mainLight.shadowAttenuation;

    mainLight.color *= INV_PI;
    half3 wrapTerm = albedo * mainLight.color * (extraWrap * shadow * (1.0h - 0.25h * transmission));
    half3 backTerm = albedo * mainLight.color * (backNdotL * transmission * 0.5h * lerp(0.25h, 1.0h, shadow));
    if (_TREE_LOWQUAL)
        return wrapTerm + backTerm;

    // View-dependent sun forward-scattering (tight pow4 lobe around -normalize(L + N * 0.35)).
    half3 V = GetWorldSpaceNormalizeViewDir(positionWS);
    half3 H = SafeNormalize(L + N * 0.35h);
    half vdh = saturate(dot(V, -H));
    half sss2 = vdh * vdh;
    half sss4 = sss2 * sss2;
    half3 scatterTint = lerp(albedo, albedo * half3(1.15h, 1.22h, 0.75h), 0.35h);
    half3 forwardScatter = scatterTint * mainLight.color * (sss4 * transmission * 0.42h * lerp(0.22h, 1.0h, shadow));

    return wrapTerm + backTerm + forwardScatter;
}
#endif
