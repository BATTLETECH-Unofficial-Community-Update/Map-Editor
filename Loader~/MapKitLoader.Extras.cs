// UCU Map Kit: runtime support for mapkit-scene-extras.json (FacilityNodeVisual power bindings and read-only
// DataManager RuntimePrefabProp hydration) plus a single-source runtime zone registry reading mcData/missionLayouts/*.json.
using System;
using System.Collections.Generic;
using System.IO;
using BattleTech;
using BattleTech.Data;
using BattleTech.Rendering;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace MapKitLoader
{
    public sealed class SceneExtrasManifest
    {
        public int version;
        public FacilityVisualSpec[] facilityVisuals;
        public RuntimePrefabSpec[] runtimePrefabs;
    }

    public sealed class FacilityVisualSpec
    {
        public string hierarchyPath;
        public string objectName;
        public string nodeId;
        public string service;
        public bool toggleLights;
        public bool toggleBeamChildren;
        public bool toggleGameObject;
    }

    public sealed class RuntimePrefabSpec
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

    /// <summary>Single-source runtime lookup for MissionLayout zones (mcData/missionLayouts/*.json) on installed kit maps.</summary>
    public readonly struct RuntimeZoneInfo
    {
        public string LayoutId { get; }
        public string ZoneId { get; }
        public float X { get; }
        public float Z { get; }
        public float Radius { get; }
        public bool Visible { get; }

        public RuntimeZoneInfo(string layoutId, string zoneId, float x, float z, float radius, bool visible)
        {
            LayoutId = layoutId;
            ZoneId = zoneId;
            X = x;
            Z = z;
            Radius = radius;
            Visible = visible;
        }
    }

    public static class RuntimeZones
    {
        static readonly Dictionary<string, List<RuntimeZoneInfo>> byMap =
            new Dictionary<string, List<RuntimeZoneInfo>>(StringComparer.OrdinalIgnoreCase);

        internal static void Clear() => byMap.Clear();

        internal static void RegisterMapDir(string mapId, string mapDir)
        {
            if (string.IsNullOrEmpty(mapId) || string.IsNullOrEmpty(mapDir)) return;
            // Standalone map mods store layouts under <mapDir>/mcData/missionLayouts; MapPackages store them under <packRoot>/mcData/missionLayouts/<mapId>.
            var dir = Path.Combine(mapDir, "mcData", "missionLayouts");
            if (!Directory.Exists(dir))
            {
                var packDir = Path.GetFullPath(Path.Combine(mapDir, "..", "..", "mcData", "missionLayouts", mapId));
                if (Directory.Exists(packDir)) dir = packDir;
                else return;
            }

            var list = new List<RuntimeZoneInfo>();
            foreach (var file in Directory.GetFiles(dir, "*.json"))
            {
                try
                {
                    var doc = JObject.Parse(File.ReadAllText(file));
                    string layoutId = (string)doc["Id"] ?? Path.GetFileNameWithoutExtension(file);
                    if (doc["Zones"] is not JArray zones) continue;
                    foreach (var z in zones)
                    {
                        string id = (string)z?["Id"];
                        if (string.IsNullOrWhiteSpace(id)) continue;
                        float x = (float?)z["Position"]?["x"] ?? 0f;
                        float zv = (float?)z["Position"]?["z"] ?? 0f;
                        float r = (float?)z["Radius"] ?? 0f;
                        bool vis = (bool?)z["Visible"] ?? false;
                        list.Add(new RuntimeZoneInfo(layoutId, id.Trim(), x, zv, r, vis));
                    }
                }
                catch (Exception e)
                {
                    Entry.Log($"ZONES_READ_ERROR {file}: {e.Message}");
                }
            }
            if (list.Count > 0) byMap[mapId] = list;
        }

        public static IReadOnlyList<RuntimeZoneInfo> GetZones(string mapId) =>
            !string.IsNullOrEmpty(mapId) && byMap.TryGetValue(mapId, out var list) ? list : Array.Empty<RuntimeZoneInfo>();

        public static bool TryGetZone(string mapId, string zoneId, out RuntimeZoneInfo zone, string layoutId = null)
        {
            zone = default;
            if (string.IsNullOrEmpty(mapId) || string.IsNullOrEmpty(zoneId) || !byMap.TryGetValue(mapId, out var list))
                return false;
            for (int i = 0; i < list.Count; i++)
            {
                var item = list[i];
                if (!string.Equals(item.ZoneId, zoneId, StringComparison.OrdinalIgnoreCase)) continue;
                if (!string.IsNullOrEmpty(layoutId) && !string.Equals(item.LayoutId, layoutId, StringComparison.OrdinalIgnoreCase)) continue;
                zone = item;
                return true;
            }
            return false;
        }
    }

    internal static class SceneExtrasRuntime
    {
        public const string ExtrasFileName = "mapkit-scene-extras.json";
        static readonly HashSet<string> appliedScenes = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        static readonly Dictionary<string, List<GameObject>> spawnedByScene =
            new Dictionary<string, List<GameObject>>(StringComparer.OrdinalIgnoreCase);

        internal static void ApplyOnSceneLoaded(Scene scene, string mapDir)
        {
            if (!scene.IsValid() || string.IsNullOrEmpty(mapDir)) return;
            if (!appliedScenes.Add(scene.name)) return;
            var path = Path.Combine(mapDir, ExtrasFileName);
            if (!File.Exists(path)) return;

            SceneExtrasManifest manifest;
            try { manifest = JsonConvert.DeserializeObject<SceneExtrasManifest>(File.ReadAllText(path)); }
            catch (Exception e) { Entry.Log($"EXTRAS_ERROR {scene.name}: {e.Message}"); return; }
            if (manifest == null) return;

            if (!spawnedByScene.TryGetValue(scene.name, out var spawned))
                spawnedByScene[scene.name] = spawned = new List<GameObject>();

            int boundVisuals = 0;
            if (manifest.facilityVisuals != null)
            {
                for (int i = 0; i < manifest.facilityVisuals.Length; i++)
                {
                    var spec = manifest.facilityVisuals[i];
                    if (spec == null || string.IsNullOrWhiteSpace(spec.nodeId)) continue;
                    var go = FindInScene(scene, spec.hierarchyPath, spec.objectName);
                    if (go == null) { Entry.Log($"EXTRAS_MISSING_VISUAL {scene.name}: {spec.hierarchyPath}"); continue; }

                    // When toggleGameObject is set, host the watcher on a separate always-active helper object so deactivating
                    // the target never stops Update() or prevents recovery when supply returns.
                    GameObject hostGo = go;
                    if (spec.toggleGameObject)
                    {
                        hostGo = new GameObject("MapKit_FacilityVisualHost_" + go.name);
                        SceneManager.MoveGameObjectToScene(hostGo, scene);
                        spawned.Add(hostGo);
                    }
                    var binder = hostGo.AddComponent<MapKitFacilityVisualBinder>();
                    binder.Init(go, spec);
                    boundVisuals++;
                }
            }

            int queuedPrefabs = 0;
            if (manifest.runtimePrefabs != null)
            {
                for (int i = 0; i < manifest.runtimePrefabs.Length; i++)
                {
                    var spec = manifest.runtimePrefabs[i];
                    if (spec == null || string.IsNullOrWhiteSpace(spec.prefabId)) continue;
                    var host = FindInScene(scene, spec.hierarchyPath, spec.objectName);
                    if (host == null) { Entry.Log($"EXTRAS_MISSING_PROP {scene.name}: {spec.hierarchyPath}"); continue; }
                    if (MountRuntimePrefab(host, spec, spawned)) queuedPrefabs++;
                }
            }

            Entry.Log($"EXTRAS_DONE scene={scene.name} facilityVisuals={boundVisuals} runtimePrefabsRequested={queuedPrefabs}");
        }

        internal static void CleanupOnSceneUnloaded(string sceneName)
        {
            if (string.IsNullOrEmpty(sceneName)) return;
            appliedScenes.Remove(sceneName);
            if (!spawnedByScene.TryGetValue(sceneName, out var list)) return;
            for (int i = 0; i < list.Count; i++)
            {
                if (list[i] != null) UnityEngine.Object.Destroy(list[i]);
            }
            spawnedByScene.Remove(sceneName);
        }

        static GameObject FindInScene(Scene scene, string hierarchyPath, string objectName)
        {
            var roots = scene.GetRootGameObjects();
            if (!string.IsNullOrEmpty(hierarchyPath))
            {
                var parts = hierarchyPath.Split('/');
                for (int i = 0; i < roots.Length; i++)
                {
                    if (!string.Equals(roots[i].name, parts[0], StringComparison.Ordinal)) continue;
                    Transform cur = roots[i].transform;
                    for (int p = 1; p < parts.Length && cur != null; p++)
                        cur = cur.Find(parts[p]);
                    if (cur != null) return cur.gameObject;
                }
            }
            // Fall back to objectName only when it is unique in the scene so duplicate names never bind the wrong object.
            if (!string.IsNullOrEmpty(objectName))
            {
                Transform unique = null;
                int count = 0;
                for (int i = 0; i < roots.Length; i++)
                    CountByNameRecursive(roots[i].transform, objectName, ref unique, ref count);
                if (count == 1 && unique != null) return unique.gameObject;
                if (count > 1) Entry.Log($"EXTRAS_AMBIGUOUS_NAME {scene.name}: path '{hierarchyPath}' missing and {count} objects share name '{objectName}'");
            }
            return null;
        }

        static void CountByNameRecursive(Transform t, string name, ref Transform first, ref int count)
        {
            if (string.Equals(t.name, name, StringComparison.Ordinal))
            {
                if (first == null) first = t;
                count++;
                if (count > 1) return;
            }
            for (int i = 0; i < t.childCount; i++)
            {
                CountByNameRecursive(t.GetChild(i), name, ref first, ref count);
                if (count > 1) return;
            }
        }

        static bool MountRuntimePrefab(GameObject host, RuntimePrefabSpec spec, List<GameObject> spawned)
        {
            DataManager dm = UnityGameInstance.BattleTechGame?.DataManager;
            if (dm == null) return false;
            if (dm.ResourceLocator?.EntryByID(spec.prefabId, BattleTechResourceType.Prefab) == null)
            {
                Entry.Log($"EXTRAS_PREFAB_NOT_IN_MANIFEST {spec.prefabId}");
                return false;
            }

            if (dm.Exists(BattleTechResourceType.Prefab, spec.prefabId))
            {
                AttachPrefabInstance(dm, host, spec, spawned);
                return true;
            }

            LoadRequest req = dm.CreateLoadRequest(_ =>
            {
                if (host != null) AttachPrefabInstance(dm, host, spec, spawned);
            });
            req.AddBlindLoadRequest(BattleTechResourceType.Prefab, spec.prefabId);
            req.ProcessRequests(1000u);
            return true;
        }

        static void AttachPrefabInstance(DataManager dm, GameObject host, RuntimePrefabSpec spec, List<GameObject> spawned)
        {
            if (host == null) return;
            if (!dm.Exists(BattleTechResourceType.Prefab, spec.prefabId))
            {
                Entry.Log($"EXTRAS_PREFAB_LOAD_FAILED {spec.prefabId} for {host.name}");
                return;
            }

            GameObject instance = null;
            GameObject tempInactiveParent = null;
            try
            {
                if (spec.disableRuntimeBehaviours)
                {
                    // Instantiate under an inactive temporary parent when available so combat MonoBehaviours/BTLights never run Awake/OnEnable before being disabled.
                    GameObject prefab = dm.GetObjectOfType<GameObject>(spec.prefabId, BattleTechResourceType.Prefab);
                    if (prefab != null)
                    {
                        tempInactiveParent = new GameObject("MapKit_TempPrefabStage");
                        tempInactiveParent.SetActive(false);
                        instance = UnityEngine.Object.Instantiate(prefab, tempInactiveParent.transform);
                    }
                }
                if (instance == null)
                    instance = dm.PooledInstantiate(spec.prefabId, BattleTechResourceType.Prefab);
                if (instance == null)
                {
                    Entry.Log($"EXTRAS_PREFAB_INSTANTIATE_FAILED {spec.prefabId} for {host.name}");
                    return;
                }

                if (spec.disableRuntimeBehaviours)
                {
                    foreach (var mb in instance.GetComponentsInChildren<MonoBehaviour>(true))
                        if (mb != null) mb.enabled = false;
                    foreach (var col in instance.GetComponentsInChildren<Collider>(true))
                        if (col != null) col.enabled = false;
                    foreach (var l in instance.GetComponentsInChildren<Light>(true))
                        if (l != null) l.enabled = false;
                    foreach (var bl in instance.GetComponentsInChildren<BTLight>(true))
                        if (bl != null) bl.enabled = false;
                }

                if (spec.hideExistingRenderers)
                {
                    foreach (var r in host.GetComponentsInChildren<Renderer>(true))
                        if (r != null) r.enabled = false;
                }

                instance.name = "MapKit_Mounted_" + spec.prefabId;
                instance.transform.SetParent(host.transform, false);
                instance.transform.localPosition = new Vector3(spec.offsetX, spec.offsetY, spec.offsetZ);
                instance.transform.localRotation = Quaternion.Euler(spec.eulerX, spec.eulerY, spec.eulerZ);
                instance.transform.localScale = new Vector3(spec.scaleX, spec.scaleY, spec.scaleZ);
                instance.SetActive(true);
                spawned.Add(instance);

                if (spec.attachCrashBeacon)
                {
                    var beaconGo = new GameObject("MapKit_CrashBeacon");
                    beaconGo.transform.SetParent(host.transform, false);
                    beaconGo.transform.localPosition = new Vector3(0f, 2.5f, 1.5f);
                    var light = beaconGo.AddComponent<Light>();
                    light.type = LightType.Point;
                    light.color = new Color(1f, 0.48f, 0.14f, 1f);
                    light.range = 14f;
                    light.intensity = 2.4f;
                    light.shadows = LightShadows.None;
                    beaconGo.AddComponent<MapKitBeaconPulse>().Init(light);
                    spawned.Add(beaconGo);
                }

                Entry.Log($"EXTRAS_PREFAB_MOUNTED {spec.prefabId} on {host.name}");
            }
            finally
            {
                if (tempInactiveParent != null) UnityEngine.Object.Destroy(tempInactiveParent);
            }
        }
    }

    internal sealed class MapKitFacilityVisualBinder : MonoBehaviour
    {
        GameObject targetGo;
        FacilityVisualSpec spec;
        List<Light> managedLights;
        List<BTLight> managedBtLights;
        List<GameObject> managedBeams;
        bool lastSupplied = true;
        bool hasState;
        float nextPoll;

        internal void Init(GameObject target, FacilityVisualSpec spec)
        {
            this.targetGo = target;
            this.spec = spec;
            CacheInitiallyActiveVisuals();
            UcuFacilities.SupplyChanged += OnSupplyChanged;
            if (TryReadSupplied(out bool supplied)) Apply(supplied);
        }

        void CacheInitiallyActiveVisuals()
        {
            if (targetGo == null || spec == null || spec.toggleGameObject) return;
            if (spec.toggleLights)
            {
                managedLights = new List<Light>();
                foreach (var l in targetGo.GetComponentsInChildren<Light>(true))
                    if (l != null && l.enabled) managedLights.Add(l);
                managedBtLights = new List<BTLight>();
                foreach (var bl in targetGo.GetComponentsInChildren<BTLight>(true))
                    if (bl != null && bl.enabled) managedBtLights.Add(bl);
            }
            if (spec.toggleBeamChildren)
            {
                managedBeams = new List<GameObject>();
                foreach (Transform child in targetGo.GetComponentsInChildren<Transform>(true))
                {
                    if (child == null || child == targetGo.transform || !child.gameObject.activeSelf) continue;
                    string n = child.name;
                    if (n.IndexOf("Beam", StringComparison.OrdinalIgnoreCase) >= 0 ||
                        n.IndexOf("Cone", StringComparison.OrdinalIgnoreCase) >= 0)
                    {
                        managedBeams.Add(child.gameObject);
                    }
                }
            }
        }

        void OnDestroy() => UcuFacilities.SupplyChanged -= OnSupplyChanged;

        void OnSupplyChanged(string nodeId, string service, bool supplied)
        {
            if (spec == null || targetGo == null) return;
            if (string.Equals(nodeId, spec.nodeId, StringComparison.OrdinalIgnoreCase) &&
                string.Equals(service, spec.service, StringComparison.OrdinalIgnoreCase))
            {
                bool current = TryReadSupplied(out bool live) ? (supplied && live) : supplied;
                Apply(current);
            }
        }

        void Update()
        {
            if (spec == null || targetGo == null || Time.unscaledTime < nextPoll) return;
            nextPoll = Time.unscaledTime + 0.35f;
            if (TryReadSupplied(out bool supplied) && (!hasState || supplied != lastSupplied))
                Apply(supplied);
        }

        bool TryReadSupplied(out bool supplied)
        {
            supplied = true;
            var nodes = UcuFacilities.Nodes;
            if (nodes == null || nodes.Count == 0) return false;
            string canonicalId = null;
            for (int i = 0; i < nodes.Count; i++)
            {
                var n = nodes[i];
                if (n != null && string.Equals(n.Id, spec.nodeId, StringComparison.OrdinalIgnoreCase))
                {
                    canonicalId = n.Id;
                    break;
                }
            }
            if (canonicalId == null) return false;
            supplied = UcuFacilities.IsOperational(canonicalId) && UcuFacilities.IsSupplied(canonicalId, spec.service);
            return true;
        }

        void Apply(bool active)
        {
            hasState = true;
            lastSupplied = active;
            if (targetGo == null) return;
            if (spec.toggleGameObject)
            {
                targetGo.SetActive(active);
                return;
            }
            if (managedLights != null)
                for (int i = 0; i < managedLights.Count; i++)
                    if (managedLights[i] != null) managedLights[i].enabled = active;
            if (managedBtLights != null)
                for (int i = 0; i < managedBtLights.Count; i++)
                    if (managedBtLights[i] != null) managedBtLights[i].enabled = active;
            if (managedBeams != null)
                for (int i = 0; i < managedBeams.Count; i++)
                    if (managedBeams[i] != null) managedBeams[i].SetActive(active);
        }
    }

    internal sealed class MapKitBeaconPulse : MonoBehaviour
    {
        Light beacon;
        internal void Init(Light light) => beacon = light;
        void Update()
        {
            if (beacon == null) return;
            float phase = Mathf.Repeat(Time.time * 0.85f, 1f);
            beacon.intensity = phase < 0.18f ? 3.2f : 0.45f;
        }
    }
}
