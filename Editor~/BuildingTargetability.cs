// UCU Map Kit: Map Check's targetable-building checks. Objective and facility buildings (generators, relays, floodlights,
// turrets' bases) can only be clicked and shot in combat when:
// - the root has a single BuildingRepresentation (nested duplicate BuildingRepresentations intercept clicks and return empty targets);
// - at least one enabled Collider under it sits on Unity's Combatant layer (layer 12, which combat's PhysicsRaycaster reads;
//   fracture debris sits on VFXPhysics layer 8 and is ignored) and rises above terrain height so MapExport building raycasts
//   populate occupied cells and CalculateLOSTargets() produces valid line-of-sight points at combat start.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using Newtonsoft.Json.Linq;
using UnityEditor;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    public static class BuildingTargetability
    {
        public const string CheckNestedRep = "building-nested-rep";
        public const string CheckNoCombatantCollider = "building-no-combatant-collider";
        public const string CheckLosUnderground = "building-los-underground";
        public const string TargetColliderName = "MapKit_TargetCollider";

        public static int CombatantLayer
        {
            get
            {
                int layer = LayerMask.NameToLayer("Combatant");
                return layer >= 0 ? layer : 12;
            }
        }

        public static void AddCheckEntries(Terrain terrain, Scene scene, List<MapCheckEntry> entries)
        {
            var facilityGuids = ReadFacilityBuildingGuids(scene);
            int combatantLayer = CombatantLayer;

            foreach (var o in UnityEngine.Object.FindObjectsByType<ObstructionGameLogic>(FindObjectsInactive.Exclude)
                .OrderBy(o => MapCheck.PathOf(o.transform), StringComparer.Ordinal))
            {
                if (o.GetComponent<RoadManager>() != null || o is DropshipGameLogic) continue;
                bool isFacility = !string.IsNullOrEmpty(o.encounterObjectGuid) && facilityGuids.Contains(o.encounterObjectGuid);
                bool shouldCheck = o.isObjectiveTarget || isFacility;
                if (!shouldCheck) continue;

                var rootRep = o.GetComponent<BuildingRepresentation>();
                var allReps = o.GetComponentsInChildren<BuildingRepresentation>(true);
                var nestedReps = allReps.Where(r => r != null && r != rootRep && r.enabled).ToArray();
                if (nestedReps.Length > 0)
                {
                    var target = o;
                    entries.Add(new MapCheckEntry
                    {
                        severity = MapCheckSeverity.Error,
                        check = CheckNestedRep,
                        target = o,
                        message = $"{o.name} has {nestedReps.Length} nested BuildingRepresentation(s) inside it, which can intercept mouse clicks and block targeting. Disable the nested component(s).",
                        detail = $"Nested BuildingRepresentations: {string.Join(", ", nestedReps.Select(r => MapCheck.PathOf(r.transform)))}",
                        fix = () => FixNestedBuildingReps(target),
                        fixTip = $"Disable nested BuildingRepresentation components under {o.name} (one Undo step).",
                    });
                }

                var combatantCols = o.GetComponentsInChildren<Collider>(false)
                    .Where(c => c != null && c.enabled && c.gameObject.layer == combatantLayer)
                    .ToArray();
                if (combatantCols.Length == 0)
                {
                    var target = o;
                    entries.Add(new MapCheckEntry
                    {
                        severity = MapCheckSeverity.Error,
                        check = CheckNoCombatantCollider,
                        target = o,
                        message = $"{o.name} is a targetable building but has no active collider on layer {combatantLayer} (Combatant), so players cannot click it to fire.",
                        detail = $"Active colliders under {o.name} sit on layers [{string.Join(", ", o.GetComponentsInChildren<Collider>(false).Select(c => c.gameObject.layer).Distinct().OrderBy(l => l))}]. Combat's PhysicsRaycaster requires Combatant ({combatantLayer}).",
                        fix = () => EnsureCombatantCollider(target, terrain),
                        fixTip = $"Add a Combatant-layer BoxCollider sized to {o.name}'s rendered bounds (one Undo step).",
                    });
                }
                else if (terrain != null)
                {
                    float groundY = terrain.SampleHeight(o.transform.position) + terrain.transform.position.y;
                    Bounds colBounds = combatantCols[0].bounds;
                    for (int i = 1; i < combatantCols.Length; i++) colBounds.Encapsulate(combatantCols[i].bounds);
                    bool colliderTooLow = colBounds.max.y < groundY + 1.5f || colBounds.size.x < 2.0f || colBounds.size.z < 2.0f;

                    // Note: HBS's EncounterLayerData.CalculateBuildingCells() recalculates losTargetPositionHolderList from baked
                    // MapExport building raycasts at combat start, so an empty serialized list on a newly placed building is normal.
                    // Flag only if the Combatant collider is too low/narrow to catch 4 m building raycasts, or if explicit LOS points sit underground.
                    var losList = o.losTargetPositionHolderList;
                    int buried = losList == null ? 0 : losList.Count(h => h != null && h.vector.y < groundY + 0.5f);
                    if (colliderTooLow || buried > 0)
                    {
                        var target = o;
                        entries.Add(new MapCheckEntry
                        {
                            severity = MapCheckSeverity.Warning,
                            check = CheckLosUnderground,
                            target = o,
                            message = colliderTooLow
                                ? $"{o.name}'s Combatant collider ({colBounds.size.x:0.1}x{colBounds.size.y:0.1}x{colBounds.size.z:0.1} m, top {colBounds.max.y:0.1} m) is too low or narrow for MapExport building raycasts (ground {groundY:0.1} m)."
                                : $"{o.name} has {buried} of {losList.Count} serialized LOS target point(s) below ground height ({groundY:0.0} m).",
                            detail = $"Terrain ground height at ({o.transform.position.x:0.0}, {o.transform.position.z:0.0}) is {groundY:0.0} m.",
                            fix = () => FixAll(target, terrain),
                            fixTip = $"Resize {o.name}'s Combatant collider above terrain and refresh LOS points (one Undo step).",
                        });
                    }
                }
            }
        }

        public static HashSet<string> ReadFacilityBuildingGuids(Scene scene)
        {
            var guids = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (!scene.IsValid() || string.IsNullOrEmpty(scene.path)) return guids;
            var dir = Path.GetDirectoryName(scene.path);
            var file = Path.Combine(dir, "facilities", scene.name + ".json");
            if (!File.Exists(file)) return guids;
            try
            {
                var doc = JObject.Parse(File.ReadAllText(file));
                // UCP-Maps facility schema uses PascalCase Nodes[].ObjectGuid; also accept camelCase/legacy aliases.
                if (GetPropertyIgnoreCase(doc, "Nodes") is JArray nodes)
                {
                    foreach (var n in nodes.OfType<JObject>())
                    {
                        foreach (var key in new[] { "ObjectGuid", "buildingGuid", "obstructionGuid", "guid" })
                        {
                            var s = GetPropertyIgnoreCase(n, key)?.Value<string>();
                            if (!string.IsNullOrWhiteSpace(s)) guids.Add(s.Trim());
                        }
                    }
                }
            }
            catch (Exception e)
            {
                Debug.LogWarning($"UCU Map Kit: Could not parse {file} for facility building GUIDs: {e.Message}");
            }
            return guids;
        }

        internal static JToken GetPropertyIgnoreCase(JObject obj, string name)
        {
            if (obj == null) return null;
            foreach (var p in obj.Properties())
                if (string.Equals(p.Name, name, StringComparison.OrdinalIgnoreCase))
                    return p.Value;
            return null;
        }

        public static void FixNestedBuildingReps(ObstructionGameLogic o)
        {
            if (o == null) return;
            Undo.IncrementCurrentGroup();
            int group = Undo.GetCurrentGroup();
            Undo.SetCurrentGroupName("Disable nested BuildingRepresentations");
            var rootRep = o.GetComponent<BuildingRepresentation>();
            foreach (var r in o.GetComponentsInChildren<BuildingRepresentation>(true))
            {
                if (r == null || r == rootRep || !r.enabled) continue;
                Undo.RecordObject(r, "Disable nested BuildingRepresentation");
                r.enabled = false;
                if (PrefabUtility.IsPartOfPrefabInstance(r)) PrefabUtility.RecordPrefabInstancePropertyModifications(r);
                EditorUtility.SetDirty(r);
            }
            Undo.CollapseUndoOperations(group);
        }

        public static BoxCollider EnsureCombatantCollider(ObstructionGameLogic o, Terrain terrain = null)
        {
            if (o == null) return null;
            Undo.IncrementCurrentGroup();
            int group = Undo.GetCurrentGroup();
            Undo.SetCurrentGroupName("Fix Combatant target collider");

            int layer = CombatantLayer;
            var existing = o.transform.Find(TargetColliderName);
            GameObject go;
            if (existing != null)
            {
                go = existing.gameObject;
                Undo.RecordObject(go, "Fix target collider");
                Undo.RecordObject(go.transform, "Reset target collider transform");
                go.layer = layer;
                if (!go.activeSelf) go.SetActive(true);
            }
            else
            {
                go = new GameObject(TargetColliderName);
                go.layer = layer;
                Undo.RegisterCreatedObjectUndo(go, "Add Combatant target collider");
                Undo.SetTransformParent(go.transform, o.transform, "Parent Combatant target collider");
            }

            go.transform.localPosition = Vector3.zero;
            go.transform.localRotation = Quaternion.identity;
            go.transform.localScale = Vector3.one;

            var box = go.GetComponent<BoxCollider>() ?? Undo.AddComponent<BoxCollider>(go);
            Undo.RecordObject(box, "Size Combatant target collider");

            // Compute exact local-space AABB in go.transform space so rotated or non-uniformly scaled buildings fit cleanly.
            Bounds localBounds = ComputeLocalBounds(o, go.transform);
            Vector3 lossy = go.transform.lossyScale;
            float sx = Mathf.Max(0.01f, Mathf.Abs(lossy.x));
            float sy = Mathf.Max(0.01f, Mathf.Abs(lossy.y));
            float sz = Mathf.Max(0.01f, Mathf.Abs(lossy.z));
            float minSizeX = 4.2f / sx;
            float minSizeY = 3.2f / sy;
            float minSizeZ = 4.2f / sz;

            Vector3 size = new Vector3(
                Mathf.Max(minSizeX, localBounds.size.x),
                Mathf.Max(minSizeY, localBounds.size.y),
                Mathf.Max(minSizeZ, localBounds.size.z));
            Vector3 center = localBounds.center;

            // Ensure the collider rises at least 2.0 m above terrain at the building's position so MapExport raycasts register it.
            if (terrain != null)
            {
                float groundY = terrain.SampleHeight(o.transform.position) + terrain.transform.position.y;
                float worldTop = go.transform.TransformPoint(center + new Vector3(0f, size.y * 0.5f, 0f)).y;
                if (worldTop < groundY + 2.0f)
                {
                    float lift = (groundY + 2.0f - worldTop) / sy;
                    center.y += lift * 0.5f;
                    size.y += lift;
                }
            }

            box.center = center;
            box.size = size;
            box.enabled = true;
            if (PrefabUtility.IsPartOfPrefabInstance(go)) PrefabUtility.RecordPrefabInstancePropertyModifications(go);
            if (PrefabUtility.IsPartOfPrefabInstance(go.transform)) PrefabUtility.RecordPrefabInstancePropertyModifications(go.transform);
            if (PrefabUtility.IsPartOfPrefabInstance(box)) PrefabUtility.RecordPrefabInstancePropertyModifications(box);
            EditorUtility.SetDirty(go);
            Undo.CollapseUndoOperations(group);
            return box;
        }

        public static int RefreshLosPoints(ObstructionGameLogic o, Terrain terrain)
        {
            if (o == null) return 0;
            Undo.IncrementCurrentGroup();
            int group = Undo.GetCurrentGroup();
            Undo.SetCurrentGroupName("Refresh building LOS target points");
            Undo.RecordObject(o, "Refresh building LOS target points");
            Bounds b = WorldRenderBoundsOrDefault(o);
            float groundY = terrain != null ? terrain.SampleHeight(o.transform.position) + terrain.transform.position.y : o.transform.position.y;
            float baseY = Mathf.Max(b.min.y, groundY);
            float midY = Mathf.Max(baseY + 2.4f, b.center.y);
            float topY = Mathf.Max(baseY + 4.2f, b.max.y - 0.3f);
            float rx = Mathf.Clamp(b.extents.x * 0.75f, 1.5f, 8f);
            float rz = Mathf.Clamp(b.extents.z * 0.75f, 1.5f, 8f);
            Vector3 c = new Vector3(b.center.x, 0f, b.center.z);

            var pts = new[]
            {
                new Vector3(c.x, topY, c.z),
                new Vector3(c.x, midY, c.z),
                new Vector3(c.x + rx, midY, c.z),
                new Vector3(c.x - rx, midY, c.z),
                new Vector3(c.x, midY, c.z + rz),
                new Vector3(c.x, midY, c.z - rz),
            };
            o.losTargetPositionHolderList = pts.Select(v => new Vector3Holder { vector = v }).ToList();
            if (PrefabUtility.IsPartOfPrefabInstance(o)) PrefabUtility.RecordPrefabInstancePropertyModifications(o);
            EditorUtility.SetDirty(o);
            Undo.CollapseUndoOperations(group);
            return o.losTargetPositionHolderList.Count;
        }

        public static void FixAll(ObstructionGameLogic o, Terrain terrain)
        {
            if (o == null) return;
            Undo.IncrementCurrentGroup();
            int group = Undo.GetCurrentGroup();
            Undo.SetCurrentGroupName("Fix targetable building " + o.name);
            FixNestedBuildingReps(o);
            EnsureCombatantCollider(o, terrain);
            RefreshLosPoints(o, terrain);
            Undo.CollapseUndoOperations(group);
        }

        static Bounds ComputeLocalBounds(ObstructionGameLogic o, Transform targetSpace)
        {
            var renderers = o.GetComponentsInChildren<Renderer>(false);
            Matrix4x4 worldToTarget = targetSpace.worldToLocalMatrix;
            bool hasBounds = false;
            Bounds result = default;

            foreach (var r in renderers)
            {
                if (r == null || !r.enabled) continue;
                Bounds rb;
                Matrix4x4 localToWorld = r.transform.localToWorldMatrix;
                var mf = r.GetComponent<MeshFilter>();
                if (mf != null && mf.sharedMesh != null)
                    rb = mf.sharedMesh.bounds;
                else
                    rb = r.localBounds;

                Matrix4x4 m = worldToTarget * localToWorld;
                Vector3 c = rb.center, e = rb.extents;
                for (int ix = -1; ix <= 1; ix += 2)
                for (int iy = -1; iy <= 1; iy += 2)
                for (int iz = -1; iz <= 1; iz += 2)
                {
                    Vector3 pt = m.MultiplyPoint3x4(c + new Vector3(e.x * ix, e.y * iy, e.z * iz));
                    if (!hasBounds) { result = new Bounds(pt, Vector3.zero); hasBounds = true; }
                    else result.Encapsulate(pt);
                }
            }

            if (hasBounds) return result;
            return new Bounds(new Vector3(0f, 2.0f, 0f), new Vector3(6.0f, 4.0f, 4.5f));
        }

        static Bounds WorldRenderBoundsOrDefault(ObstructionGameLogic o)
        {
            var renderers = o.GetComponentsInChildren<Renderer>(false);
            if (renderers.Length > 0)
            {
                var b = renderers[0].bounds;
                for (int i = 1; i < renderers.Length; i++) b.Encapsulate(renderers[i].bounds);
                return b;
            }
            return new Bounds(o.transform.position + new Vector3(0f, 2.0f, 0f), new Vector3(6.0f, 4.0f, 4.5f));
        }
    }
}
