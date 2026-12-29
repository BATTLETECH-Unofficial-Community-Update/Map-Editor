// UCU Map Kit: serializes FacilityNodeVisual and RuntimePrefabProp markers into mapkit-scene-extras.json for MapKitLoader,
// validates them in Map Check, and provides lightweight field-camp prop builders under UCU Map Kit > Add Camp Props.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using UnityEditor;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    [Serializable]
    public class SceneExtrasFile
    {
        public int version = 1;
        public List<FacilityVisualEntry> facilityVisuals = new List<FacilityVisualEntry>();
        public List<RuntimePrefabEntry> runtimePrefabs = new List<RuntimePrefabEntry>();
    }

    [Serializable]
    public class FacilityVisualEntry
    {
        public string hierarchyPath;
        public string objectName;
        public string nodeId;
        public string service;
        public bool toggleLights;
        public bool toggleBeamChildren;
        public bool toggleGameObject;
    }

    [Serializable]
    public class RuntimePrefabEntry
    {
        public string hierarchyPath;
        public string objectName;
        public string prefabId;
        public bool hideExistingRenderers;
        public bool disableRuntimeBehaviours;
        public float offsetX, offsetY, offsetZ;
        public float eulerX, eulerY, eulerZ;
        public float scaleX = 1f, scaleY = 1f, scaleZ = 1f;
        public bool attachCrashBeacon;
    }

    public static class MapRuntimeExtensions
    {
        public const string ExtrasFileName = "mapkit-scene-extras.json";
        public const string FacilitiesManifestType = "UcpFacilityMap";
        public const string CheckFacilityVisual = "facility-node-visual";
        public const string CheckRuntimePrefab = "runtime-prefab-prop";

        public static SceneExtrasFile Collect(Scene scene)
        {
            var data = new SceneExtrasFile();
            if (!scene.IsValid()) return data;

            foreach (var v in UnityEngine.Object.FindObjectsByType<FacilityNodeVisual>(FindObjectsInactive.Include)
                .Where(c => c != null && c.gameObject.scene == scene)
                .OrderBy(c => MapCheck.PathOf(c.transform), StringComparer.Ordinal))
            {
                if (string.IsNullOrWhiteSpace(v.nodeId)) continue;
                data.facilityVisuals.Add(new FacilityVisualEntry
                {
                    hierarchyPath = MapCheck.PathOf(v.transform),
                    objectName = v.gameObject.name,
                    nodeId = v.nodeId.Trim(),
                    service = string.IsNullOrWhiteSpace(v.service) ? "power" : v.service.Trim(),
                    toggleLights = v.toggleLights,
                    toggleBeamChildren = v.toggleBeamChildren,
                    toggleGameObject = v.toggleGameObject,
                });
            }

            foreach (var p in UnityEngine.Object.FindObjectsByType<RuntimePrefabProp>(FindObjectsInactive.Include)
                .Where(c => c != null && c.gameObject.scene == scene)
                .OrderBy(c => MapCheck.PathOf(c.transform), StringComparer.Ordinal))
            {
                if (string.IsNullOrWhiteSpace(p.prefabId)) continue;
                data.runtimePrefabs.Add(new RuntimePrefabEntry
                {
                    hierarchyPath = MapCheck.PathOf(p.transform),
                    objectName = p.gameObject.name,
                    prefabId = p.prefabId.Trim(),
                    hideExistingRenderers = p.hideExistingRenderers,
                    disableRuntimeBehaviours = p.disableRuntimeBehaviours,
                    offsetX = p.localOffset.x, offsetY = p.localOffset.y, offsetZ = p.localOffset.z,
                    eulerX = p.localEulerAngles.x, eulerY = p.localEulerAngles.y, eulerZ = p.localEulerAngles.z,
                    scaleX = p.localScale.x, scaleY = p.localScale.y, scaleZ = p.localScale.z,
                    attachCrashBeacon = p.attachCrashBeacon,
                });
            }

            return data;
        }

        public static int WriteDataTo(SceneExtrasFile data, string outputModDir)
        {
            var outPath = Path.Combine(outputModDir, ExtrasFileName);
            int count = data == null ? 0 : data.facilityVisuals.Count + data.runtimePrefabs.Count;
            if (count == 0)
            {
                if (File.Exists(outPath)) File.Delete(outPath);
                return 0;
            }
            if (File.Exists(outPath)) File.Delete(outPath);
            File.WriteAllText(outPath, JsonConvert.SerializeObject(data, Formatting.Indented) + "\n");
            return count;
        }

        public static int WriteTo(Scene scene, string outputModDir) => WriteDataTo(Collect(scene), outputModDir);

        /// <summary>Copies facilities/&lt;map&gt;.json beside the scene into &lt;outputModDir&gt;/facilities/&lt;map&gt;.json if present; deletes stale copies when removed.</summary>
        public static bool CopyFacilitiesTo(string scenePath, string mapName, string outputModDir)
        {
            if (string.IsNullOrEmpty(scenePath) || string.IsNullOrEmpty(mapName)) return false;
            var src = Path.Combine(Path.GetDirectoryName(scenePath), "facilities", mapName + ".json");
            var dstDir = Path.Combine(outputModDir, "facilities");
            var dst = Path.Combine(dstDir, mapName + ".json");
            if (!File.Exists(src))
            {
                if (File.Exists(dst)) File.Delete(dst);
                if (Directory.Exists(dstDir) && Directory.GetFiles(dstDir).Length == 0) Directory.Delete(dstDir);
                return false;
            }
            Directory.CreateDirectory(dstDir);
            if (File.Exists(dst)) File.Delete(dst);
            File.Copy(src, dst);
            return true;
        }

        public static bool CopyFacilitiesTo(Scene scene, string outputModDir) =>
            scene.IsValid() && CopyFacilitiesTo(scene.path, scene.name, outputModDir);

        public static void StripEditorComponents()
        {
            foreach (var v in UnityEngine.Object.FindObjectsByType<FacilityNodeVisual>(FindObjectsInactive.Include))
                DestroyStripComponent(v);
            foreach (var p in UnityEngine.Object.FindObjectsByType<RuntimePrefabProp>(FindObjectsInactive.Include))
                DestroyStripComponent(p);
        }

        static void DestroyStripComponent(Component comp)
        {
            if (comp == null) return;
            // Components authored inside a prefab asset cannot be DestroyImmediate'd on a prefab instance without unpacking first;
            // this only runs on the disposable backed-up scene copy during bundle builds.
            if (PrefabUtility.IsPartOfPrefabInstance(comp) && !PrefabUtility.IsAddedComponentOverride(comp))
            {
                var root = PrefabUtility.GetOutermostPrefabInstanceRoot(comp.gameObject);
                if (root != null)
                    PrefabUtility.UnpackPrefabInstance(root, PrefabUnpackMode.Completely, InteractionMode.AutomatedAction);
            }
            UnityEngine.Object.DestroyImmediate(comp);
        }

        public static void AddCheckEntries(Scene scene, List<MapCheckEntry> entries)
        {
            var facilityNodeIds = ReadFacilityNodeIds(scene);

            foreach (var v in UnityEngine.Object.FindObjectsByType<FacilityNodeVisual>(FindObjectsInactive.Include)
                .Where(c => c != null && c.gameObject.scene == scene)
                .OrderBy(c => MapCheck.PathOf(c.transform), StringComparer.Ordinal))
            {
                if (string.IsNullOrWhiteSpace(v.nodeId))
                {
                    entries.Add(new MapCheckEntry
                    {
                        severity = MapCheckSeverity.Error,
                        check = CheckFacilityVisual,
                        target = v,
                        message = $"{v.name} has a FacilityNodeVisual with no nodeId. Set nodeId to a node in facilities/{scene.name}.json.",
                    });
                }
                else if (facilityNodeIds.Count > 0 && !facilityNodeIds.Contains(v.nodeId.Trim()))
                {
                    entries.Add(new MapCheckEntry
                    {
                        severity = MapCheckSeverity.Warning,
                        check = CheckFacilityVisual,
                        target = v,
                        message = $"{v.name} binds to facility node \"{v.nodeId}\", which is not listed in facilities/{scene.name}.json.",
                    });
                }
            }

            foreach (var p in UnityEngine.Object.FindObjectsByType<RuntimePrefabProp>(FindObjectsInactive.Include)
                .Where(c => c != null && c.gameObject.scene == scene)
                .OrderBy(c => MapCheck.PathOf(c.transform), StringComparer.Ordinal))
            {
                if (string.IsNullOrWhiteSpace(p.prefabId))
                {
                    entries.Add(new MapCheckEntry
                    {
                        severity = MapCheckSeverity.Error,
                        check = CheckRuntimePrefab,
                        target = p,
                        message = $"{p.name} has a RuntimePrefabProp with no prefabId. Set prefabId (for example chrprfvhcl_aero_shilone).",
                    });
                }
            }
        }

        public static HashSet<string> ReadFacilityNodeIds(Scene scene)
        {
            var ids = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            if (!scene.IsValid() || string.IsNullOrEmpty(scene.path)) return ids;
            var file = Path.Combine(Path.GetDirectoryName(scene.path), "facilities", scene.name + ".json");
            if (!File.Exists(file)) return ids;
            try
            {
                var doc = JObject.Parse(File.ReadAllText(file));
                // UCP-Maps facility schema uses PascalCase Nodes[].Id; accept case-insensitively.
                if (BuildingTargetability.GetPropertyIgnoreCase(doc, "Nodes") is JArray nodes)
                {
                    foreach (var n in nodes.OfType<JObject>())
                    {
                        var id = BuildingTargetability.GetPropertyIgnoreCase(n, "Id")?.Value<string>();
                        if (!string.IsNullOrWhiteSpace(id)) ids.Add(id.Trim());
                    }
                }
            }
            catch (Exception e)
            {
                Debug.LogWarning($"UCU Map Kit: Could not parse {file} for facility node ids: {e.Message}");
            }
            return ids;
        }

        // ---- Small camp prop builders (UCU Map Kit > Add Camp Props) ----

        [MenuItem("UCU Map Kit/Add Camp Props/Portable Camp Generator")]
        static void AddPortableGeneratorMenu() => CreatePortableGenerator(SceneViewTargetPosition());

        [MenuItem("UCU Map Kit/Add Camp Props/Portable Tripod Floodlight")]
        static void AddPortableFloodlightMenu() => CreatePortableFloodlight(SceneViewTargetPosition());

        [MenuItem("UCU Map Kit/Add Camp Props/Runtime Prefab Prop Marker")]
        static void AddRuntimePrefabMarkerMenu() => CreateRuntimePrefabMarker(SceneViewTargetPosition(), "chrprfvhcl_aero_shilone");

        static Vector3 SceneViewTargetPosition()
        {
            Vector3 p = SceneView.lastActiveSceneView != null ? SceneView.lastActiveSceneView.pivot : Vector3.zero;
            var terrain = Terrain.activeTerrain;
            if (terrain != null) p.y = terrain.SampleHeight(p) + terrain.transform.position.y;
            return p;
        }

        public static GameObject CreatePortableGenerator(Vector3 worldPos, string name = "Camp_PortableGenerator", int hp = 90)
        {
            Undo.IncrementCurrentGroup();
            int group = Undo.GetCurrentGroup();
            Undo.SetCurrentGroupName("Add Portable Camp Generator");

            var root = new GameObject(name);
            root.transform.position = worldPos;
            Undo.RegisterCreatedObjectUndo(root, "Add Portable Camp Generator");

            var obs = root.AddComponent<ObstructionGameLogic>();
            obs.overrideBuildingName = "Camp Power Generator";
            obs.overrideStructurePoints = hp;
            obs.isObjectiveTarget = true;
            obs.buildingDefId = "buildingdef_Military_Medium";
            obs.encounterObjectGuid = Guid.NewGuid().ToString();
            root.AddComponent<BuildingRepresentation>();

            AddPrimitive(root.transform, "TrailerFrame", PrimitiveType.Cube, new Vector3(0f, 0.55f, 0f), new Vector3(5.0f, 0.35f, 2.8f));
            AddPrimitive(root.transform, "GenHousing", PrimitiveType.Cube, new Vector3(-0.15f, 1.65f, 0f), new Vector3(4.2f, 1.9f, 2.2f));
            AddPrimitive(root.transform, "GenTopCap", PrimitiveType.Cube, new Vector3(-0.15f, 2.68f, 0f), new Vector3(3.8f, 0.24f, 1.9f));
            AddPrimitive(root.transform, "ExhaustLeft", PrimitiveType.Cylinder, new Vector3(-1.35f, 3.15f, -0.55f), new Vector3(0.22f, 0.65f, 0.22f));
            AddPrimitive(root.transform, "ExhaustRight", PrimitiveType.Cylinder, new Vector3(-1.35f, 3.15f, 0.55f), new Vector3(0.22f, 0.65f, 0.22f));

            var glowGo = new GameObject("Generator_StatusGlow");
            glowGo.transform.SetParent(root.transform, false);
            glowGo.transform.localPosition = new Vector3(0f, 2.4f, 0f);
            var light = glowGo.AddComponent<Light>();
            light.type = LightType.Point;
            light.color = new Color(1f, 0.68f, 0.20f, 1f);
            light.range = 10f;
            light.intensity = 1.6f;

            BuildingTargetability.FixAll(obs, Terrain.activeTerrain);
            Undo.CollapseUndoOperations(group);
            Selection.activeGameObject = root;
            return root;
        }

        public static GameObject CreatePortableFloodlight(Vector3 worldPos, string name = "Camp_PortableFloodlight", string nodeId = "floodlight-1")
        {
            Undo.IncrementCurrentGroup();
            int group = Undo.GetCurrentGroup();
            Undo.SetCurrentGroupName("Add Portable Tripod Floodlight");

            var root = new GameObject(name);
            root.transform.position = worldPos;
            Undo.RegisterCreatedObjectUndo(root, "Add Portable Tripod Floodlight");

            var obs = root.AddComponent<ObstructionGameLogic>();
            obs.overrideBuildingName = "Portable Floodlight";
            obs.overrideStructurePoints = 35;
            obs.buildingDefId = "buildingdef_Military_Light";
            obs.encounterObjectGuid = Guid.NewGuid().ToString();
            root.AddComponent<BuildingRepresentation>();

            AddPrimitive(root.transform, "SkidBase", PrimitiveType.Cube, new Vector3(0f, 0.45f, 0f), new Vector3(1.4f, 0.8f, 1.0f));
            AddPrimitive(root.transform, "LowerMast", PrimitiveType.Cylinder, new Vector3(0f, 2.2f, 0f), new Vector3(0.24f, 1.9f, 0.24f));
            AddPrimitive(root.transform, "UpperMast", PrimitiveType.Cylinder, new Vector3(0f, 4.9f, 0f), new Vector3(0.15f, 1.5f, 0.15f));
            AddPrimitive(root.transform, "Crossbar", PrimitiveType.Cube, new Vector3(0f, 6.4f, 0f), new Vector3(1.9f, 0.14f, 0.14f));

            var spotGo = new GameObject("FloodlightBeam");
            spotGo.transform.SetParent(root.transform, false);
            spotGo.transform.localPosition = new Vector3(0f, 6.4f, 0.3f);
            spotGo.transform.localRotation = Quaternion.Euler(14f, 0f, 0f);
            var spot = spotGo.AddComponent<Light>();
            spot.type = LightType.Spot;
            spot.color = new Color(1f, 0.92f, 0.74f, 1f);
            spot.range = 140f;
            spot.spotAngle = 72f;
            spot.intensity = 4.2f;

            var vis = root.AddComponent<FacilityNodeVisual>();
            vis.nodeId = nodeId;
            vis.service = "power";
            vis.toggleLights = true;
            vis.toggleBeamChildren = true;

            BuildingTargetability.FixAll(obs, Terrain.activeTerrain);
            Undo.CollapseUndoOperations(group);
            Selection.activeGameObject = root;
            return root;
        }

        public static GameObject CreateRuntimePrefabMarker(Vector3 worldPos, string prefabId, string name = "RuntimePrefab_Prop")
        {
            var root = new GameObject(name);
            root.transform.position = worldPos;
            Undo.RegisterCreatedObjectUndo(root, "Add Runtime Prefab Prop");
            var marker = root.AddComponent<RuntimePrefabProp>();
            marker.prefabId = prefabId ?? "";
            marker.attachCrashBeacon = true;
            Selection.activeGameObject = root;
            return root;
        }

        static void AddPrimitive(Transform parent, string name, PrimitiveType type, Vector3 localPos, Vector3 localScale)
        {
            var go = GameObject.CreatePrimitive(type);
            go.name = name;
            var col = go.GetComponent<Collider>();
            if (col != null) UnityEngine.Object.DestroyImmediate(col);
            go.transform.SetParent(parent, false);
            go.transform.localPosition = localPos;
            go.transform.localScale = localScale;
        }
    }
}
