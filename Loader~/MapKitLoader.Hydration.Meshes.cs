// UCU Map Kit: Option 4b — isolated static retail Mesh rehydration module.
// Kept self-contained in this single file so Option 4b can be walked back cleanly by flipping
// MapHydrationBuild.HydrateMeshes = false (and optionally removing this file + its one call in MapKitLoader.Hydration.cs)
// without affecting Options 1, 2, 3, or 4a.
using System;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

namespace MapKitLoader
{
    public static class MeshHydration
    {
        public sealed class ParsedStaticMesh
        {
            public string Name;
            public bool IsReadable;
            public int VertexCount;
            public int IndexFormat; // 0 = UInt16, 1 = UInt32
            public byte[] IndexBuffer;
            public byte[] VertexBuffer;
            public (byte Stream, byte Offset, byte Format, byte Dimension)[] Channels;
            public (uint FirstByte, uint IndexCount, uint Topology, uint BaseVertex, uint FirstVertex, uint VertexCount)[] SubMeshes;
            public Vector3 BoundsCenter;
            public Vector3 BoundsExtents;

            public int TotalIndexCount
            {
                get
                {
                    long total = 0;
                    for (int i = 0; i < SubMeshes.Length; i++) total += SubMeshes[i].IndexCount;
                    return total > int.MaxValue ? int.MaxValue : (int)total;
                }
            }
        }

        // VertexAttribute enum in Unity 7 spans 0..13 (Position through BlendIndices); max 4 vertex streams (0..3).
        const int MaxVertexAttributes = 14;
        const int MaxVertexStreams = 4;
        static readonly int[] FormatByteSize = { 4, 2, 1, 1, 2, 2, 1, 1, 2, 2, 4, 4 };

        internal static int Hydrate(HydrationMesh[] entries, UnityAssetsIndex index, List<UnityEngine.Object> owned)
        {
            if (entries == null || entries.Length == 0 || index == null) return 0;

            // Only build meshes for stubs actually present in memory (avoids wasted memory and repeat allocation).
            var presentStubs = new HashSet<string>(StringComparer.Ordinal);
            foreach (var m in Resources.FindObjectsOfTypeAll<Mesh>())
            {
                if (m != null && !string.IsNullOrEmpty(m.name) && m.name.StartsWith("__mk_", StringComparison.Ordinal))
                    presentStubs.Add(m.name);
            }
            if (presentStubs.Count == 0) return 0;

            // Identify stub meshes referenced by MeshColliders so they stay readable for PhysX cooking.
            var colliderStubs = new HashSet<string>(StringComparer.Ordinal);
            var colliders = Resources.FindObjectsOfTypeAll<MeshCollider>();
            for (int i = 0; i < colliders.Length; i++)
            {
                if (colliders[i] != null && colliders[i].sharedMesh != null)
                    colliderStubs.Add(colliders[i].sharedMesh.name);
            }

            var stubMap = new Dictionary<string, Mesh>(StringComparer.Ordinal);
            for (int i = 0; i < entries.Length; i++)
            {
                var entry = entries[i];
                if (string.IsNullOrEmpty(entry.stub) || string.IsNullOrEmpty(entry.name) || !presentStubs.Contains(entry.stub))
                    continue;
                try
                {
                    var parsed = FindMatchingStaticMesh(entry, index);
                    if (parsed == null)
                    {
                        Entry.Log($"HYDRATE_MISSING mesh={entry.name} verts={entry.vertexCount} indices={entry.indexCount} submeshes={entry.subMeshCount}");
                        continue;
                    }
                    bool keepReadable = parsed.IsReadable || colliderStubs.Contains(entry.stub);
                    var mesh = BuildUnityMesh(parsed, keepReadable);
                    if (mesh != null)
                    {
                        owned.Add(mesh);
                        stubMap[entry.stub] = mesh;
                    }
                    else
                    {
                        Entry.Log($"HYDRATE_MESH_REJECTED {entry.name} (non-canonical vertex layout or invalid buffers)");
                    }
                }
                catch (Exception e)
                {
                    Entry.Log($"HYDRATE_MESH_ERROR {entry.name}: {e.Message}");
                }
            }

            if (stubMap.Count == 0) return 0;

            int swaps = 0;
            foreach (var mf in Resources.FindObjectsOfTypeAll<MeshFilter>())
            {
                if (mf != null && mf.sharedMesh != null && stubMap.TryGetValue(mf.sharedMesh.name, out var real))
                { mf.sharedMesh = real; swaps++; }
            }
            for (int i = 0; i < colliders.Length; i++)
            {
                var mc = colliders[i];
                if (mc != null && mc.sharedMesh != null && stubMap.TryGetValue(mc.sharedMesh.name, out var real))
                { mc.sharedMesh = real; swaps++; }
            }
            foreach (var psr in Resources.FindObjectsOfTypeAll<ParticleSystemRenderer>())
            {
                if (psr == null) continue;
                int mcCount = psr.meshCount;
                if (mcCount > 0)
                {
                    var slotMeshes = new Mesh[mcCount];
                    int got = psr.GetMeshes(slotMeshes);
                    bool changed = false;
                    for (int s = 0; s < got; s++)
                    {
                        if (slotMeshes[s] != null && stubMap.TryGetValue(slotMeshes[s].name, out var real))
                        { slotMeshes[s] = real; changed = true; swaps++; }
                    }
                    if (changed) psr.SetMeshes(slotMeshes, got);
                }
            }
            foreach (var ps in Resources.FindObjectsOfTypeAll<ParticleSystem>())
            {
                if (ps == null) continue;
                var shape = ps.shape;
                if (shape.mesh != null && stubMap.TryGetValue(shape.mesh.name, out var real))
                { shape.mesh = real; swaps++; }
            }
            return swaps;
        }

        public static ParsedStaticMesh FindMatchingStaticMesh(HydrationMesh entry, UnityAssetsIndex index)
        {
            if (!index.TryGetMeshes(entry.name, out var locs) || locs.Count == 0)
                return null;

            bool hasBounds = entry.boundsExtentsX > 0f || entry.boundsExtentsY > 0f || entry.boundsExtentsZ > 0f;
            var wantCenter = new Vector3(entry.boundsCenterX, entry.boundsCenterY, entry.boundsCenterZ);
            var wantExtents = new Vector3(entry.boundsExtentsX, entry.boundsExtentsY, entry.boundsExtentsZ);

            ParsedStaticMesh best = null;
            float bestDistSq = float.MaxValue;
            for (int i = 0; i < locs.Count; i++)
            {
                var raw = index.ReadRawObjectBytes(locs[i]);
                if (raw == null) continue;
                var parsed = ParseStaticMesh(raw, index);
                if (parsed == null) continue;
                if (parsed.VertexCount != entry.vertexCount ||
                    parsed.SubMeshes.Length != entry.subMeshCount ||
                    parsed.TotalIndexCount != entry.indexCount)
                    continue;

                if (!hasBounds) return parsed;
                float distSq = (parsed.BoundsCenter - wantCenter).sqrMagnitude + (parsed.BoundsExtents - wantExtents).sqrMagnitude;
                if (distSq < 1e-4f) return parsed;
                if (distSq < bestDistSq)
                {
                    bestDistSq = distSq;
                    best = parsed;
                }
            }
            return best;
        }

        public static ParsedStaticMesh ParseStaticMesh(byte[] buf, UnityAssetsIndex index)
        {
            if (buf == null || buf.Length < 64) return null;
            int o = 0;
            if (!UnityAssetsIndex.TryReadString(buf, ref o, out string name)) return null;

            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int smCount) || smCount <= 0 || smCount > 4096) return null;
            var subMeshes = new (uint FirstByte, uint IndexCount, uint Topology, uint BaseVertex, uint FirstVertex, uint VertexCount)[smCount];
            for (int i = 0; i < smCount; i++)
            {
                if (!UnityAssetsIndex.TryReadU32(buf, ref o, out uint fb) ||
                    !UnityAssetsIndex.TryReadU32(buf, ref o, out uint ic) ||
                    !UnityAssetsIndex.TryReadU32(buf, ref o, out uint topo) ||
                    !UnityAssetsIndex.TryReadU32(buf, ref o, out uint bv) ||
                    !UnityAssetsIndex.TryReadU32(buf, ref o, out uint fv) ||
                    !UnityAssetsIndex.TryReadU32(buf, ref o, out uint vc) ||
                    !UnityAssetsIndex.TrySkip(buf, ref o, 24)) // localAABB
                    return null;
                subMeshes[i] = (fb, ic, topo, bv, fv, vc);
            }

            // BlendShapeData: skip any mesh with blendshapes
            for (int i = 0; i < 4; i++)
            {
                if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int bs) || bs != 0) return null;
            }

            // BindPose (skinned meshes excluded)
            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int bindPoseCount) || bindPoseCount != 0) return null;
            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int boneHashCount) || boneHashCount < 0 || boneHashCount > 65536) return null;
            if (!UnityAssetsIndex.TrySkip(buf, ref o, checked(boneHashCount * 4 + 4))) return null; // m_BoneNameHashes + m_RootBoneNameHash
            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int bonesAabbCount) || bonesAabbCount < 0 || bonesAabbCount > 65536) return null;
            if (!UnityAssetsIndex.TrySkip(buf, ref o, checked(bonesAabbCount * 24))) return null;
            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int varBoneWeights) || varBoneWeights != 0) return null;

            if (o + 4 > buf.Length) return null;
            byte meshCompression = buf[o];
            bool isReadable = buf[o + 1] != 0;
            o += 4; // m_MeshCompression, m_IsReadable, m_KeepVertices, m_KeepIndices
            if (meshCompression != 0) return null;

            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int indexFormat) || (indexFormat != 0 && indexFormat != 1)) return null;
            int idxElemSize = indexFormat == 1 ? 4 : 2;
            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int ibLen) || ibLen <= 0 || ibLen % idxElemSize != 0 || ibLen > buf.Length - o)
                return null;
            var ib = new byte[ibLen];
            Buffer.BlockCopy(buf, o, ib, 0, ibLen);
            if (!UnityAssetsIndex.TrySkipAlign4(buf, ref o, ibLen)) return null;

            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int vertexCount) || vertexCount <= 0 || vertexCount > 10_000_000) return null;
            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int chCount) || chCount <= 0 || chCount > MaxVertexAttributes) return null;
            if (chCount * 4 > buf.Length - o) return null;
            var channels = new (byte, byte, byte, byte)[chCount];
            for (int i = 0; i < chCount; i++)
            {
                channels[i] = (buf[o], buf[o + 1], buf[o + 2], buf[o + 3]);
                o += 4;
            }
            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int vdLen) || vdLen < 0) return null;
            int vdOff = o;
            if (!UnityAssetsIndex.TrySkipAlign4(buf, ref o, vdLen)) return null;

            // Skip CompressedMesh (10 PackedBitVectors + m_UVInfo)
            if (!SkipPackedBitVectorFloat(buf, ref o) || // Vertices
                !SkipPackedBitVectorFloat(buf, ref o) || // UV
                !SkipPackedBitVectorFloat(buf, ref o) || // Normals
                !SkipPackedBitVectorFloat(buf, ref o) || // Tangents
                !SkipPackedBitVectorInt(buf, ref o) ||   // Weights
                !SkipPackedBitVectorInt(buf, ref o) ||   // NormalSigns
                !SkipPackedBitVectorInt(buf, ref o) ||   // TangentSigns
                !SkipPackedBitVectorFloat(buf, ref o) || // FloatColors
                !SkipPackedBitVectorInt(buf, ref o) ||   // BoneIndices
                !SkipPackedBitVectorInt(buf, ref o) ||   // Triangles
                !UnityAssetsIndex.TrySkip(buf, ref o, 4)) // m_UVInfo
                return null;

            if (!UnityAssetsIndex.TryReadF32(buf, ref o, out float cx) ||
                !UnityAssetsIndex.TryReadF32(buf, ref o, out float cy) ||
                !UnityAssetsIndex.TryReadF32(buf, ref o, out float cz) ||
                !UnityAssetsIndex.TryReadF32(buf, ref o, out float ex) ||
                !UnityAssetsIndex.TryReadF32(buf, ref o, out float ey) ||
                !UnityAssetsIndex.TryReadF32(buf, ref o, out float ez))
                return null;

            if (!UnityAssetsIndex.TrySkip(buf, ref o, 4)) return null; // m_CookingOptions
            if (!UnityAssetsIndex.TrySkipAlign4(buf, ref o, 2)) return null; // m_PreBakeConvexCollisionMesh, m_PreBakeTriangleCollisionMesh
            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int bcLen) || bcLen < 0 || !UnityAssetsIndex.TrySkipAlign4(buf, ref o, bcLen)) return null;
            if (!UnityAssetsIndex.TryReadI32(buf, ref o, out int btLen) || btLen < 0 || !UnityAssetsIndex.TrySkipAlign4(buf, ref o, btLen)) return null;
            if (!UnityAssetsIndex.TrySkip(buf, ref o, 8)) return null; // m_MeshMetrics[0..1]

            if (!UnityAssetsIndex.TryReadU64(buf, ref o, out ulong stOff) ||
                !UnityAssetsIndex.TryReadU32(buf, ref o, out uint stSz) ||
                !UnityAssetsIndex.TryReadString(buf, ref o, out string stPath))
                return null;

            byte[] vb;
            if (vdLen > 0)
            {
                vb = new byte[vdLen];
                Buffer.BlockCopy(buf, vdOff, vb, 0, vdLen);
            }
            else if (stSz > 0)
            {
                vb = index.ReadStreamBytes(stPath, stOff, stSz);
            }
            else
            {
                return null;
            }
            if (vb == null || vb.Length == 0) return null;

            // Validate submesh index byte offsets against index element alignment and buffer length.
            for (int i = 0; i < subMeshes.Length; i++)
            {
                var sm = subMeshes[i];
                if (sm.FirstByte % (uint)idxElemSize != 0) return null;
                if ((ulong)sm.FirstByte + (ulong)sm.IndexCount * (ulong)idxElemSize > (ulong)ib.Length) return null;
            }

            return new ParsedStaticMesh
            {
                Name = name,
                IsReadable = isReadable,
                VertexCount = vertexCount,
                IndexFormat = indexFormat,
                IndexBuffer = ib,
                VertexBuffer = vb,
                Channels = channels,
                SubMeshes = subMeshes,
                BoundsCenter = new Vector3(cx, cy, cz),
                BoundsExtents = new Vector3(ex, ey, ez),
            };
        }

        public static bool ValidateCanonicalLayout(ParsedStaticMesh p, out List<VertexAttributeDescriptor> attrs, out SortedDictionary<int, int> streamStrides)
        {
            attrs = new List<VertexAttributeDescriptor>(p.Channels.Length);
            streamStrides = new SortedDictionary<int, int>();
            if (p.Channels.Length > MaxVertexAttributes) return false;

            // VertexAttributeDescriptor has no explicit offset; Unity lays out attributes packed in ascending channel order per stream.
            // Verify every active channel's serialized byte offset matches that packed layout rather than silently scrambling vertices.
            for (int ch = 0; ch < p.Channels.Length; ch++)
            {
                var c = p.Channels[ch];
                int dim = c.Dimension & 0x0F;
                if (dim == 0) continue;
                if (dim > 4 || c.Stream >= MaxVertexStreams || c.Format >= FormatByteSize.Length) return false;
                int expectedOffset = streamStrides.TryGetValue(c.Stream, out int cur) ? cur : 0;
                if (c.Offset != expectedOffset) return false;
                attrs.Add(new VertexAttributeDescriptor((VertexAttribute)ch, (VertexAttributeFormat)c.Format, dim, c.Stream));
                streamStrides[c.Stream] = expectedOffset + dim * FormatByteSize[c.Format];
            }
            return attrs.Count > 0;
        }

        static Mesh BuildUnityMesh(ParsedStaticMesh p, bool keepReadable)
        {
            if (!ValidateCanonicalLayout(p, out var attrs, out var streamStrides))
                return null;

            var mesh = new Mesh { name = p.Name };
            try
            {
                mesh.SetVertexBufferParams(p.VertexCount, attrs.ToArray());

                long bufOff = 0;
                foreach (var kv in streamStrides)
                {
                    if ((bufOff & 15) != 0) bufOff = (bufOff + 15) & ~15L;
                    long streamBytesL = (long)p.VertexCount * kv.Value;
                    if (streamBytesL <= 0 || streamBytesL > int.MaxValue || bufOff + streamBytesL > p.VertexBuffer.Length)
                    {
                        UnityEngine.Object.Destroy(mesh);
                        return null;
                    }
                    int streamBytes = (int)streamBytesL;
                    var slice = new byte[streamBytes];
                    Buffer.BlockCopy(p.VertexBuffer, (int)bufOff, slice, 0, streamBytes);
                    mesh.SetVertexBufferData(slice, 0, 0, streamBytes, kv.Key, MeshUpdateFlags.DontValidateIndices | MeshUpdateFlags.DontRecalculateBounds);
                    bufOff += streamBytes;
                }

                var idxFmt = p.IndexFormat == 1 ? IndexFormat.UInt32 : IndexFormat.UInt16;
                int idxElemSize = p.IndexFormat == 1 ? 4 : 2;
                mesh.SetIndexBufferParams(p.IndexBuffer.Length / idxElemSize, idxFmt);
                mesh.SetIndexBufferData(p.IndexBuffer, 0, 0, p.IndexBuffer.Length, MeshUpdateFlags.DontValidateIndices | MeshUpdateFlags.DontRecalculateBounds);

                mesh.subMeshCount = p.SubMeshes.Length;
                for (int i = 0; i < p.SubMeshes.Length; i++)
                {
                    var sm = p.SubMeshes[i];
                    var desc = new SubMeshDescriptor((int)(sm.FirstByte / (uint)idxElemSize), (int)sm.IndexCount, (MeshTopology)sm.Topology)
                    {
                        baseVertex = (int)sm.BaseVertex,
                        firstVertex = (int)sm.FirstVertex,
                        vertexCount = (int)sm.VertexCount,
                    };
                    mesh.SetSubMesh(i, desc, MeshUpdateFlags.DontValidateIndices | MeshUpdateFlags.DontRecalculateBounds);
                }

                mesh.bounds = new Bounds(p.BoundsCenter, p.BoundsExtents * 2f);
                mesh.UploadMeshData(markNoLongerReadable: !keepReadable);
                return mesh;
            }
            catch
            {
                UnityEngine.Object.Destroy(mesh);
                throw;
            }
        }

        static bool SkipPackedBitVectorFloat(byte[] b, ref int o)
        {
            if (!UnityAssetsIndex.TrySkip(b, ref o, 12)) return false; // numItems, range, start
            if (!UnityAssetsIndex.TryReadI32(b, ref o, out int len) || len < 0) return false;
            if (!UnityAssetsIndex.TrySkipAlign4(b, ref o, len)) return false;
            return UnityAssetsIndex.TrySkipAlign4(b, ref o, 1); // bitSize
        }

        static bool SkipPackedBitVectorInt(byte[] b, ref int o)
        {
            if (!UnityAssetsIndex.TrySkip(b, ref o, 4)) return false; // numItems
            if (!UnityAssetsIndex.TryReadI32(b, ref o, out int len) || len < 0) return false;
            if (!UnityAssetsIndex.TrySkipAlign4(b, ref o, len)) return false;
            return UnityAssetsIndex.TrySkipAlign4(b, ref o, 1); // bitSize
        }
    }
}
