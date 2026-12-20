// UCU Map Kit: Map Check's marker clearance check. Warns when a lance spawn, unit spawn point, patrol point or zone centre stands
// inside a prop or building, in the scene's encounter layers or in a mission layout (MissionLayout.cs). The test is a vertical line
// through the marker against the meshes as drawn, not against colliders: a prop without a collider hides a unit just as well.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using Newtonsoft.Json;
using UnityEditor;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    public static class MarkerClearance
    {
        public const string CheckInside = "marker-inside-object";
        // Lower than MinRise above the ground, an object is a kerb, rubble or a road. Higher than Overhead at its lowest, it is
        // something to walk under. Longer than MaxLength, it is sky, a backdrop or a skirt around the map.
        const float MinRise = 2f, Overhead = 15f, MaxLength = 300f;

        public static void AddCheckEntries(Terrain terrain, Scene scene, List<MapCheckEntry> entries)
        {
            var props = Props();
            void Check(Vector3 at, string who, UnityEngine.Object target)
            {
                var prop = PropAt(terrain, props, at);
                if (prop != null) entries.Add(new MapCheckEntry { severity = MapCheckSeverity.Warning, check = CheckInside, target = target,
                    message = $"{who} is inside {prop.name}. Move one of them.", detail = $"At ({at.x:0}, {at.z:0}), {MapCheck.PathOf(prop.transform)} is drawn over it." });
            }

            foreach (var layer in UnityEngine.Object.FindObjectsByType<EncounterLayerData>(FindObjectsInactive.Include).OrderBy(l => MapCheck.PathOf(l.transform), StringComparer.Ordinal))
                foreach (var marker in layer.GetComponentsInChildren<EncounterObjectGameLogic>(true))
                    if (marker is LanceSpawnerGameLogic || marker is UnitSpawnPointGameLogic || marker is RoutePointGameLogic || marker is RegionGameLogic)
                        Check(marker.transform.position, $"{marker.name} of {marker.transform.parent.name} (layer {layer.name})", marker);

            var spawners = UnityEngine.Object.FindObjectsByType<LanceSpawnerGameLogic>(FindObjectsInactive.Include).ToLookup(l => l.encounterObjectGuid);
            foreach (var file in MissionLayouts.Files(scene))
            {
                MissionLayout layout;
                try { layout = MissionLayouts.Read(file); }
                catch (JsonException) { continue; } // MissionLayouts.AddCheckEntries reports it
                var asset = AssetDatabase.LoadMainAssetAtPath(file);
                void CheckPoint(Vector3 at, string what) => Check(at, $"Mission layout {Path.GetFileName(file)}: {what}", asset);
                foreach (var s in layout.Spawns)
                {
                    CheckPoint(s.Position.World(), $"spawn \"{s.Id}\"");
                    foreach (var lance in spawners[s.LanceSpawnerGuid])
                        foreach (var point in lance.GetComponentsInChildren<UnitSpawnPointGameLogic>(true))
                            CheckPoint(Moved(s, lance.transform, point.transform.position), $"{point.name} of spawn \"{s.Id}\"");
                }
                foreach (var p in layout.Patrols)
                    for (int i = 0; i < p.Points.Count; i++) CheckPoint(p.Points[i].World(), $"point {i + 1} of patrol \"{p.Id}\"");
                foreach (var z in layout.Zones) CheckPoint(z.Position.World(), $"the centre of zone \"{z.Id}\"");
            }
        }

        // Where MissionControl puts a moved lance's unit point: it turns with the spawner, then goes to the nearest hex.
        static Vector3 Moved(LayoutSpawn spawn, Transform spawner, Vector3 point) =>
            EncounterEdit.OnHex(EncounterEdit.OnHex(spawn.Position.World()) + Quaternion.Euler(0f, spawn.Heading, 0f) * Quaternion.Inverse(spawner.rotation) * (point - spawner.position));

        static List<(MeshRenderer renderer, Bounds bounds)> Props() =>
            UnityEngine.Object.FindObjectsByType<MeshRenderer>(FindObjectsInactive.Exclude)
                .Where(r => r.enabled && Mathf.Max(r.bounds.size.x, r.bounds.size.z) <= MaxLength && r.GetComponentInParent<EncounterLayerData>(true) == null
                    && r.gameObject.layer != LayerMask.NameToLayer("Water") && !IsGround(r.transform) && !(r.GetComponentInParent<ObstructionGameLogic>(true) is { isBridge: true }))
                .Select(r => (r, r.bounds)).ToList();

        // Retail's city maps stand on raised plates and keep the boxes of their light bake in the scene, each under a container of its own.
        static bool IsGround(Transform t)
        {
            for (; t != null; t = t.parent)
                if (t.name == "GroundPlateSlotParent" || t.name == "GIProxies") return true;
            return false;
        }

        // The object that rises highest over the marker, or null when the marker is clear. A marker raised to the top of an object, such
        // as a turret on its mount, stands on it and not in it.
        static MeshRenderer PropAt(Terrain terrain, List<(MeshRenderer renderer, Bounds bounds)> props, Vector3 at)
        {
            float ground = terrain.SampleHeight(at) + terrain.transform.position.y, highest = ground + MinRise;
            MeshRenderer found = null;
            foreach (var (renderer, b) in props)
            {
                if (at.x < b.min.x || at.x > b.max.x || at.z < b.min.z || at.z > b.max.z || b.max.y < highest || b.min.y > ground + Overhead) continue;
                if (!(Top(renderer, at) is float top) || top < highest || at.y > top - MinRise) continue;
                highest = top;
                found = renderer;
            }
            return found;
        }

        // The highest point of the mesh on the vertical line through at. MeshUtility also reads meshes that are not Read/Write.
        static float? Top(MeshRenderer renderer, Vector3 at)
        {
            var filter = renderer.GetComponent<MeshFilter>();
            if (filter == null || filter.sharedMesh == null) return null;
            float? top = null;
            using (var data = MeshUtility.AcquireReadOnlyMeshData(filter.sharedMesh))
            using (var vertices = new Unity.Collections.NativeArray<Vector3>(data[0].vertexCount, Unity.Collections.Allocator.Temp))
            {
                data[0].GetVertices(vertices);
                var matrix = renderer.transform.localToWorldMatrix;
                var world = vertices.Select(matrix.MultiplyPoint3x4).ToArray();
                for (int s = 0; s < data[0].subMeshCount; s++)
                {
                    var sub = data[0].GetSubMesh(s);
                    if (sub.topology != MeshTopology.Triangles) continue;
                    using (var indices = new Unity.Collections.NativeArray<int>(sub.indexCount, Unity.Collections.Allocator.Temp))
                    {
                        data[0].GetIndices(indices, s);
                        for (int i = 0; i < indices.Length; i += 3)
                            if (HeightOn(world[indices[i]], world[indices[i + 1]], world[indices[i + 2]], at) is float y && !(y <= top)) top = y;
                    }
                }
            }
            return top;
        }

        // The height of triangle abc at (at.x, at.z), or null when the vertical line there misses it
        static float? HeightOn(Vector3 a, Vector3 b, Vector3 c, Vector3 at)
        {
            float Cross(Vector3 p, Vector3 q, Vector3 r) => (q.x - p.x) * (r.z - p.z) - (q.z - p.z) * (r.x - p.x);
            float area = Cross(a, b, c), u = Cross(b, c, at) / area, v = Cross(c, a, at) / area, w = 1f - u - v;
            return area != 0f && u >= 0f && v >= 0f && w >= 0f ? u * a.y + v * b.y + w * c.y : (float?)null;
        }
    }
}
