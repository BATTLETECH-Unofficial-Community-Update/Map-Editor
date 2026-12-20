// UCU Map Kit: Map Check's building cover checks. In the game a building blocks line of sight and fire through the heights Export
// writes for the 4 m cells it stands on. Export casts rays straight down and counts a hit only when the collider has an
// ObstructionGameLogic on it or above it (MapMetaDataExporter.GenerateEncounterLayerDataList). A building that misses out is
// drawn, but units see, shoot and walk through it on every contract type that uses the map.
using System.Collections.Generic;
using System.Linq;
using BattleTech;
using UnityEngine;

namespace UCU.MapKit
{
    public static class BuildingCover
    {
        public const string CheckNoHeight = "building-no-cover";
        public const string CheckNotObstruction = "building-not-obstruction";
        // Smaller than this, a prop could not hide a 'Mech in any case.
        const float MinHeight = 8f, MinWidth = 4f;
        // Longer than this is a backdrop or a skirt around the map, not a wall.
        const float MaxLength = 300f;
        const string Structures = "Parent_Structures";

        public static void AddCheckEntries(Terrain terrain, List<MapCheckEntry> entries)
        {
            Physics.SyncTransforms(); // the kit project keeps autoSyncTransforms off
            foreach (var o in Object.FindObjectsByType<ObstructionGameLogic>(FindObjectsInactive.Exclude).OrderBy(o => MapCheck.PathOf(o.transform), System.StringComparer.Ordinal))
            {
                var renderers = o.GetComponentsInChildren<Renderer>();
                if (renderers.Length == 0 || o.GetComponent<RoadManager>() != null) continue; // CheckObstructions and Roads report those
                var bounds = Bounds(renderers);
                if (!IsTall(terrain, bounds) || GivesCover(terrain, o, bounds)) continue;
                entries.Add(new MapCheckEntry { severity = MapCheckSeverity.Warning, check = CheckNoHeight, target = o,
                    message = $"{o.name} is {bounds.size.y:0} m tall but gives no cover: Export finds no collider that fills half of any 4 m square. Add a MeshCollider or BoxCollider to its solid parts, on a layer other than Ignore Raycast.",
                    detail = $"In every export cell, fewer than {MapEncounterLayerDataCell.minBuildingHits} of the 16 rays straight down hit a collider of this ObstructionGameLogic above the ground." });
            }

            // A wall is tall and long but can be thin. One entry per building, or per group of them, on its tallest part.
            var loose = Object.FindObjectsByType<MeshRenderer>(FindObjectsInactive.Exclude)
                .Where(r => r.enabled && IsWall(terrain, r.bounds) && !IsScenery(r.transform) && r.GetComponentInParent<ObstructionGameLogic>(true) == null)
                .GroupBy(r => Group(r.transform)).OrderBy(g => MapCheck.PathOf(g.Key), System.StringComparer.Ordinal);
            foreach (var building in loose)
                entries.Add(new MapCheckEntry { severity = MapCheckSeverity.Warning, check = CheckNotObstruction, target = building.OrderByDescending(r => r.bounds.size.y).First(),
                    message = $"{building.Key.name} has {building.Count()} tall part(s) that are not a building to the game: units see, shoot and walk through them. Add an ObstructionGameLogic with a building def above them, and colliders to the solid ones.",
                    detail = $"MeshRenderers at least {MinHeight:0} m above the ground and {MinWidth:0} m long with no ObstructionGameLogic on them or above them." });
        }

        static float Above(Terrain terrain, Bounds b) => b.max.y - terrain.SampleHeight(b.center) - terrain.transform.position.y;

        static bool IsTall(Terrain terrain, Bounds b) => b.size.x >= MinWidth && b.size.z >= MinWidth && Above(terrain, b) >= MinHeight;

        static bool IsWall(Terrain terrain, Bounds b)
        {
            float length = Mathf.Max(b.size.x, b.size.z);
            return length >= MinWidth && length <= MaxLength && Above(terrain, b) >= MinHeight;
        }

        static Bounds Bounds(Renderer[] renderers)
        {
            var b = renderers[0].bounds;
            foreach (var r in renderers) b.Encapsulate(r.bounds);
            return b;
        }

        // The exporter's own test: 16 rays a cell, and a building counts where enough of them hit it above the cell's ground height.
        // That height is an average over the cell there and the cell's centre here.
        static bool GivesCover(Terrain terrain, ObstructionGameLogic building, Bounds b)
        {
            int cell = MapMetaDataExporter.cellSize;
            var corner = terrain.transform.position;
            for (float z = Snap(b.min.z, corner.z, cell); z < b.max.z; z += cell)
                for (float x = Snap(b.min.x, corner.x, cell); x < b.max.x; x += cell)
                {
                    float ground = terrain.SampleHeight(new Vector3(x + cell / 2f, 0f, z + cell / 2f)) + corner.y;
                    int hits = 0;
                    for (int i = 0; i < cell * cell; i++)
                        if (Physics.RaycastAll(new Vector3(x + i % cell, 1000f, z + i / cell), Vector3.down)
                            .Any(hit => hit.point.y > ground && hit.transform.GetComponentInParent<ObstructionGameLogic>() == building)) hits++;
                    if (hits >= MapEncounterLayerDataCell.minBuildingHits) return true;
                }
            return false;
        }

        static float Snap(float at, float origin, int cell) => origin + Mathf.Floor((at - origin) / cell) * cell;

        // Retail maps keep rocks, water, lights and the rest in GAME/Parent_* containers of their own, and their districts and plots
        // (OBJECTS, PlotParent) hold dressing that is meant to block nothing.
        static bool IsScenery(Transform t)
        {
            for (; t != null; t = t.parent)
                if (t.name == "OBJECTS" || t.name == "PlotParent" || t.name.StartsWith("Parent_") && t.name != Structures) return true;
            return false;
        }

        // The object directly under the structures container, or the scene's root object
        static Transform Group(Transform t)
        {
            while (t.parent != null && t.parent.name != Structures) t = t.parent;
            return t;
        }
    }
}
