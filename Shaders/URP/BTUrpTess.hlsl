#ifndef BT_URP_TESS_INCLUDED
#define BT_URP_TESS_INCLUDED

// Hull/domain tessellation for NewTerrain/TerrainHighTess. Displaces the terrain by the
// height-blended 2-slice retail height array (same weights and height ranges as the lit
// surface) and carries the retail height/normal/albedo UVs into BTTerrainVaryings.
#define BT_TESS_DISPLACEMENT 0.75
#define BT_TESS_MAX 8.0
#define BT_TESS_DISTANCE 450.0

struct BTTessControlPoint
{
    float4 positionOS : INTERNALTESSPOS;
    float2 uv0        : TEXCOORD0;
    float4 color      : COLOR;
};

struct BTTessFactors
{
    float edge[3] : SV_TessFactor;
    float inside  : SV_InsideTessFactor;
};

BTTessControlPoint TessVertex(BTTerrainAttributes input)
{
    BTTessControlPoint o;
    o.positionOS = input.positionOS;
    o.uv0 = input.uv0;
    o.color = input.color;
    return o;
}

float BTTessFactor(float3 positionWS)
{
    float d = distance(_WorldSpaceCameraPos, positionWS);
    float f = saturate(1.0 - d / BT_TESS_DISTANCE);
    return max(1.0, f * BT_TESS_MAX);
}

BTTessFactors TessPatchConstant(InputPatch<BTTessControlPoint, 3> patch)
{
    BTTessFactors f;
    float3 p0 = TransformObjectToWorld(patch[0].positionOS.xyz);
    float3 p1 = TransformObjectToWorld(patch[1].positionOS.xyz);
    float3 p2 = TransformObjectToWorld(patch[2].positionOS.xyz);
    float h0 = BTTerrainHeightAt(BTTerrainHeightUV(p0)); if (h0 > 0.00001) p0.y = h0;
    float h1 = BTTerrainHeightAt(BTTerrainHeightUV(p1)); if (h1 > 0.00001) p1.y = h1;
    float h2 = BTTerrainHeightAt(BTTerrainHeightUV(p2)); if (h2 > 0.00001) p2.y = h2;
    f.edge[0] = BTTessFactor((p1 + p2) * 0.5);
    f.edge[1] = BTTessFactor((p2 + p0) * 0.5);
    f.edge[2] = BTTessFactor((p0 + p1) * 0.5);
    f.inside = max(f.edge[0], max(f.edge[1], f.edge[2]));
    return f;
}

[domain("tri")]
[partitioning("fractional_odd")]
[outputtopology("triangle_cw")]
[patchconstantfunc("TessPatchConstant")]
[outputcontrolpoints(3)]
BTTessControlPoint TessHull(InputPatch<BTTessControlPoint, 3> patch, uint id : SV_OutputControlPointID)
{
    return patch[id];
}

[domain("tri")]
BTTerrainVaryings TessDomain(BTTessFactors factors, OutputPatch<BTTessControlPoint, 3> patch, float3 bary : SV_DomainLocation)
{
    BTTerrainVaryings output = (BTTerrainVaryings)0;

    float4 positionOS = patch[0].positionOS * bary.x + patch[1].positionOS * bary.y + patch[2].positionOS * bary.z;

    float3 positionWS = TransformObjectToWorld(positionOS.xyz);
    float2 heightUV, flip;
    BTTerrainHeightUV(positionWS, heightUV, flip);
    // Displace clipmap chunk base Y from _BT_TerrainHeight (matching BTTerrainVertex); omitting
    // this left NewTerrain/TerrainHighTess chunks flat at Y=0 and carved square sinkholes under lakes.
    float baseHeight = BTTerrainHeightAt(heightUV);
    if (baseHeight > 0.00001)
        positionWS.y = baseHeight;
    float2 albedoUV = -positionWS.xz * max(_TilingFactor, 0.0) * 0.001953125;
    float2 controlUV = patch[0].uv0 * bary.x + patch[1].uv0 * bary.y + patch[2].uv0 * bary.z;

    // Domain shaders have no derivatives: every texture fetch is an explicit LOD 0 fetch.
    // The centre mesh's vertex colour G is HBS's edge mask: 1 on the outer border, falling to 0 four rows in. The
    // ring chunks beyond it are not tessellated and sit at the plain height, so the displacement fades to zero there.
    float4 color = patch[0].color * bary.x + patch[1].color * bary.y + patch[2].color * bary.z;
    float height = BTTerrainDisplacedHeight(heightUV, controlUV, albedoUV);
    positionWS += normalize(BTTerrainWorldNormal(heightUV, flip, float3(0, 1, 0))) * (height - 0.5) * BT_TESS_DISPLACEMENT * (1.0 - saturate(color.g));

    output.positionCS = TransformWorldToHClip(positionWS);
    output.positionWS = positionWS;
    output.normalWS = BTTerrainWorldNormal(heightUV, flip, float3(0, 1, 0));
    output.color = color;
    output.controlUV = heightUV;
    output.albedoUV = albedoUV;
    output.uv0 = controlUV;
    output.screenUV = ComputeScreenPos(output.positionCS);
    return output;
}

#if defined(BT_TESS_SHADOW_PASS)
float3 _LightDirection;
float3 _LightPosition;

[domain("tri")]
BTTerrainVaryings TessDomainShadow(BTTessFactors factors, OutputPatch<BTTessControlPoint, 3> patch, float3 bary : SV_DomainLocation)
{
    BTTerrainVaryings output = TessDomain(factors, patch, bary);
    #if defined(_CASTING_PUNCTUAL_LIGHT_SHADOW)
    float3 lightDir = normalize(_LightPosition - output.positionWS);
    #else
    float3 lightDir = _LightDirection;
    #endif
    output.positionCS = TransformWorldToHClip(ApplyShadowBias(output.positionWS, output.normalWS, lightDir));
    #if UNITY_REVERSED_Z
    output.positionCS.z = min(output.positionCS.z, UNITY_NEAR_CLIP_VALUE);
    #else
    output.positionCS.z = max(output.positionCS.z, UNITY_NEAR_CLIP_VALUE);
    #endif
    return output;
}
#endif
#endif
