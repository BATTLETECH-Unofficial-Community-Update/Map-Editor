#ifndef BT_RT_COMMON_INCLUDED
#define BT_RT_COMMON_INCLUDED

#define UNIFIED_RT_GROUP_SIZE_X 8
#define UNIFIED_RT_GROUP_SIZE_Y 8
#define UNIFIED_RT_GROUP_SIZE_Z 1
#define UNIFIED_RT_PAYLOAD UnifiedRT::Hit
#define UNIFIED_RT_RAYGEN_FUNC RayGenExecute
#define UNIFIED_RT_CLOSESTHIT_FUNC ClosestHitExecute
#define UNIFIED_RT_ANYHIT_FUNC AnyHitExecute

#include "Packages/com.unity.render-pipelines.core/ShaderLibrary/Common.hlsl"
#include "Packages/com.unity.render-pipelines.core/Runtime/UnifiedRayTracing/FetchGeometry.hlsl"
#include "Packages/com.unity.render-pipelines.core/Runtime/UnifiedRayTracing/TraceRay.hlsl"

struct RtMaterialEntry
{
    float4 baseColor;     // rgb = linear tint, a = alpha multiplier
    float4 emission;      // rgb = linear emission, a = alpha cutoff
    float4 mainTexST;     // xy = scale, zw = offset
    int    albedoSlice;   // >= 0 slice in _RtAlbedoArray, -1 = solid white
    int    emissionSlice; // >= 0 slice in _RtEmissionArray, -1 = none
    int    alphaCutout;   // 1 = alpha-test in AnyHit, 0 = opaque
    int    pad;
};

UNIFIED_RT_DECLARE_ACCEL_STRUCT(_RayTracingAccelerationStructure);

StructuredBuffer<RtMaterialEntry> _RtMaterials;
Texture2DArray<float4> _RtAlbedoArray;
SamplerState sampler_RtAlbedoArray;

void ClosestHitExecute(UnifiedRT::HitContext hitContext, inout UnifiedRT::Hit payload)
{
    payload.instanceID = hitContext.InstanceID();
    payload.primitiveIndex = hitContext.PrimitiveIndex();
    payload.uvBarycentrics = hitContext.UvBarycentrics();
    payload.hitDistance = hitContext.RayTCurrent();
    payload.isFrontFace = hitContext.IsFrontFace();
}

bool BTRtPassesAlphaTest(UnifiedRT::HitContext hitContext)
{
    UnifiedRT::InstanceData inst = UnifiedRT::GetInstance(hitContext.InstanceID());
    RtMaterialEntry entry = _RtMaterials[inst.userMaterialID];
    if (entry.alphaCutout != 0 && entry.albedoSlice >= 0)
    {
        UnifiedRT::HitGeomAttributes attr = UnifiedRT::FetchHitGeomAttributes(
            inst.geometryIndex, hitContext.PrimitiveIndex(), hitContext.UvBarycentrics());
        float2 uv = attr.uv0 * entry.mainTexST.xy + entry.mainTexST.zw;
        float alpha = _RtAlbedoArray.SampleLevel(sampler_RtAlbedoArray, float3(uv, (float)entry.albedoSlice), 0).a * entry.baseColor.a;
        return alpha >= entry.emission.a;
    }
    return true;
}

// The ground's mask bit (BTRayTracingFeature.GroundMask); every other instance has all bits.
#define BT_RT_GROUND_MASK 0x2u

// True where something stands between the ray's origin and the sun. The ground is traced on its own and from above only: terrain is drawn metres
// below its mesh in places, and a ray that starts there must leave through the underside. A hill in the way is still entered from above.
bool BTRtSunBlocked(UnifiedRT::DispatchInfo dispatchInfo, UnifiedRT::RayTracingAccelStruct accelStruct, UnifiedRT::Ray ray)
{
    UnifiedRT::Hit hit = UnifiedRT::Hit::Invalid();
    UnifiedRT::TraceRay(dispatchInfo, accelStruct, 0xFFFFFFFFu & ~BT_RT_GROUND_MASK, ray, UnifiedRT::kRayFlagAcceptFirstHitAndEndSearch, hit);
    if (hit.IsValid())
        return true;
    hit = UnifiedRT::Hit::Invalid();
    UnifiedRT::TraceRay(dispatchInfo, accelStruct, BT_RT_GROUND_MASK, ray, UnifiedRT::kRayFlagAcceptFirstHitAndEndSearch | UnifiedRT::kRayFlagCullBackFacingTriangles, hit);
    return hit.IsValid();
}

float BtIgn(float2 p)
{
    return frac(52.9829189f * frac(dot(p, float2(0.06711056f, 0.00583715f))));
}

#endif
