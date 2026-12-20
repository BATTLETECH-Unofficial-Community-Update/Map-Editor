// UCU Map Kit: "Foliage…". Scatters small plants (grass, shrubs) over the open map and merges them into a few meshes, so a map can
// hold thousands of plants without thousands of objects. Plants are scenery only: the game gives forest cover where the Forest
// mask is painted, so paint that for real woods.
// - The settings are <map>_foliage.json beside the scene. The merged meshes are stored in <map>_foliage.asset and can be left out
//   of a map's repository: Rebuild makes the same ones again from the settings, the scene and the project's own plant prefabs.
// - Plants keep clear of lance spawns, regions, dropships and buildings, and of water, roads, impassable ground and steep slopes.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    [Serializable]
    public class FoliagePlant
    {
        public GameObject prefab;
        public string prefabPath = "";
        public float weight = 1f, minHeight = 0.3f, maxHeight = 0.8f;
    }

    [Serializable]
    public class FoliageSettings
    {
        public int seed = 1, patches = 1500, plantsPerPatch = 8;
        public float patchRadius = 10f, clearance = 15f, maxSlope = 30f;
        public List<FoliagePlant> plants = new List<FoliagePlant>();
    }

    public class FoliageResult
    {
        public int plants, meshes;
        public long vertices;
        public override string ToString() => $"{plants} plants in {meshes} meshes, {vertices:N0} vertices";
    }

    public static class Foliage
    {
        const string GameRoot = "GAME", ContainerName = "Parent_Foliage";
        const float CellSize = 96f; // one mesh per square this wide and material, so the camera can skip those out of view

        static string Beside(Scene scene, string suffix) => $"{Path.GetDirectoryName(scene.path).Replace('\\', '/')}/{scene.name}_foliage{suffix}";
        public static string SettingsPath(Scene scene) => Beside(scene, ".json");
        public static string MeshPath(Scene scene) => Beside(scene, ".asset");

        public static FoliageSettings Read(Scene scene)
        {
            var file = SettingsPath(scene);
            if (!File.Exists(file)) return new FoliageSettings();
            var settings = JsonUtility.FromJson<FoliageSettings>(File.ReadAllText(file));
            // The object reference does not outlive an Editor session; the path does.
            foreach (var p in settings.plants) p.prefab = AssetDatabase.LoadAssetAtPath<GameObject>(p.prefabPath);
            return settings;
        }

        static void Write(Scene scene, FoliageSettings settings)
        {
            foreach (var p in settings.plants) p.prefabPath = AssetDatabase.GetAssetPath(p.prefab);
            File.WriteAllText(SettingsPath(scene), JsonUtility.ToJson(settings, true) + "\n");
            AssetDatabase.ImportAsset(SettingsPath(scene));
        }

        struct Part { public Mesh mesh; public int subMesh; public Material material; public Matrix4x4 matrix; }
        class Source { public List<Part> parts = new List<Part>(); public Bounds bounds; public FoliagePlant plant; }

        /// <summary>Replaces the map's foliage with a new scatter. The same settings and scene give the same plants.</summary>
        public static FoliageResult Rebuild(Scene scene, FoliageSettings settings)
        {
            var terrain = Terrain.activeTerrain;
            if (terrain == null) throw new InvalidOperationException(MapPreconditions.NoTerrain);
            var splat = terrain.GetComponent<SplatMapInfo>();
            if (splat == null) throw new InvalidOperationException(MapPreconditions.NoSplat);
            var sources = settings.plants.Select(ReadPlant).ToArray();
            float totalWeight = sources.Sum(s => s.plant.weight);
            if (!(totalWeight > 0f)) throw new InvalidOperationException("Add at least one plant with a weight above 0.");
            splat.LoadSplatData();

            var area = PlayArea();
            var clear = ClearAreas(settings.clearance);
            var random = new System.Random(settings.seed);
            float Next() => (float)random.NextDouble();
            var data = terrain.terrainData;
            var origin = terrain.transform.position;
            var batches = new Dictionary<(int x, int z, Material material), List<CombineInstance>>();
            var result = new FoliageResult();

            for (int i = 0; i < settings.patches; i++)
            {
                var centre = new Vector2(Mathf.Lerp(area.xMin, area.xMax, Next()), Mathf.Lerp(area.yMin, area.yMax, Next()));
                for (int j = 0; j < settings.plantsPerPatch; j++)
                {
                    // Every draw happens before any test, so moving one building only changes the plants near it.
                    float angle = Next() * 2f * Mathf.PI, distance = Mathf.Sqrt(Next()) * settings.patchRadius;
                    var source = Pick(sources, Next() * totalWeight);
                    float height = Mathf.Lerp(source.plant.minHeight, source.plant.maxHeight, Next()), yaw = Next() * 360f;

                    var at = new Vector3(centre.x + Mathf.Cos(angle) * distance, 0f, centre.y + Mathf.Sin(angle) * distance);
                    if (!area.Contains(new Vector2(at.x, at.z)) || clear.Any(r => r.Contains(new Vector2(at.x, at.z)))) continue;
                    var flags = splat.GetTerrainDataAtCoords(at);
                    if (SplatMapInfo.IsWater(flags) || SplatMapInfo.IsDeepWater(flags) || SplatMapInfo.IsRoad(flags) || SplatMapInfo.IsImpassable(flags)) continue;
                    float u = (at.x - origin.x) / data.size.x, v = (at.z - origin.z) / data.size.z;
                    if (data.GetSteepness(u, v) > settings.maxSlope) continue;

                    at.y = terrain.SampleHeight(at) + origin.y;
                    float scale = height / source.bounds.size.y;
                    var turn = Quaternion.FromToRotation(Vector3.up, data.GetInterpolatedNormal(u, v)) * Quaternion.Euler(0f, yaw, 0f);
                    var place = Matrix4x4.TRS(at - turn * Vector3.up * (source.bounds.min.y * scale), turn, Vector3.one * scale);
                    foreach (var part in source.parts)
                    {
                        var key = (Mathf.FloorToInt(at.x / CellSize), Mathf.FloorToInt(at.z / CellSize), part.material);
                        if (!batches.TryGetValue(key, out var batch)) batches[key] = batch = new List<CombineInstance>();
                        batch.Add(new CombineInstance { mesh = part.mesh, subMeshIndex = part.subMesh, transform = place * part.matrix });
                    }
                    result.plants++;
                }
            }
            if (batches.Count == 0) throw new InvalidOperationException("No plant found a free spot. Lower the clearance, raise the slope limit or check the masks.");

            Remove(scene);
            var parent = new GameObject(ContainerName).transform;
            parent.SetParent(Game(scene), false);
            foreach (var pair in batches)
            {
                var mesh = new Mesh { name = $"foliage_{pair.Key.x}_{pair.Key.z}_{pair.Key.material.name}", indexFormat = IndexFormat.UInt32 };
                mesh.CombineMeshes(pair.Value.ToArray());
                if (result.meshes++ == 0) AssetDatabase.CreateAsset(mesh, MeshPath(scene)); else AssetDatabase.AddObjectToAsset(mesh, MeshPath(scene));
                result.vertices += mesh.vertexCount;
                var go = new GameObject(mesh.name, typeof(MeshFilter), typeof(MeshRenderer));
                go.transform.SetParent(parent, false);
                go.GetComponent<MeshFilter>().sharedMesh = mesh;
                go.GetComponent<MeshRenderer>().sharedMaterial = pair.Key.material;
            }
            AssetDatabase.SaveAssets();
            Write(scene, settings);
            EditorSceneManager.MarkSceneDirty(scene);
            return result;
        }

        /// <summary>Takes the foliage out of the scene and deletes its meshes. The settings stay.</summary>
        public static void Remove(Scene scene)
        {
            var old = scene.GetRootGameObjects().FirstOrDefault(g => g.name == GameRoot)?.transform.Find(ContainerName);
            if (old != null) { UnityEngine.Object.DestroyImmediate(old.gameObject); EditorSceneManager.MarkSceneDirty(scene); }
            AssetDatabase.DeleteAsset(MeshPath(scene));
        }

        static Transform Game(Scene scene)
        {
            var game = scene.GetRootGameObjects().FirstOrDefault(g => g.name == GameRoot);
            return (game != null ? game : new GameObject(GameRoot)).transform;
        }

        static Source ReadPlant(FoliagePlant plant)
        {
            if (plant.prefab == null) throw new InvalidOperationException($"Plant \"{plant.prefabPath}\" is not in this project. Extract a map that has it, or pick another.");
            // The first LOD is the most detailed one.
            var group = plant.prefab.GetComponentInChildren<LODGroup>(true);
            var lods = group != null ? group.GetLODs() : new LOD[0];
            var renderers = lods.Length > 0 ? lods[0].renderers.OfType<MeshRenderer>() : plant.prefab.GetComponentsInChildren<MeshRenderer>(true);
            // Everything but the prefab's own position counts: models are often stood upright by a rotation, on the root or below it.
            var toPlant = Matrix4x4.Translate(-plant.prefab.transform.position);
            var source = new Source { plant = plant };
            foreach (var renderer in renderers)
            {
                var filter = renderer != null ? renderer.GetComponent<MeshFilter>() : null;
                var mesh = filter != null ? filter.sharedMesh : null;
                if (mesh == null) continue;
                var matrix = toPlant * renderer.transform.localToWorldMatrix;
                var materials = renderer.sharedMaterials;
                for (int i = 0; i < Mathf.Min(mesh.subMeshCount, materials.Length); i++)
                {
                    if (materials[i] == null) continue;
                    var bounds = GeometryUtility.CalculateBounds(Corners(mesh.GetSubMesh(i).bounds), matrix);
                    if (source.parts.Count == 0) source.bounds = bounds; else source.bounds.Encapsulate(bounds);
                    source.parts.Add(new Part { mesh = mesh, subMesh = i, material = materials[i], matrix = matrix });
                }
            }
            if (source.parts.Count == 0 || !(source.bounds.size.y > 0f)) throw new InvalidOperationException($"{plant.prefab.name} has no mesh with a material, or is flat.");
            return source;
        }

        static Vector3[] Corners(Bounds b) =>
            Enumerable.Range(0, 8).Select(i => b.min + Vector3.Scale(b.size, new Vector3(i & 1, i >> 1 & 1, i >> 2))).ToArray();

        static Source Pick(Source[] sources, float roll)
        {
            foreach (var s in sources) if ((roll -= s.plant.weight) < 0f) return s;
            return sources[sources.Length - 1];
        }

        static Rect PlayArea()
        {
            var areas = UnityEngine.Object.FindObjectsByType<EncounterBoundaryRectGameLogic>(FindObjectsInactive.Include).Select(b => b.GetRect()).ToArray();
            if (areas.Length == 0) throw new InvalidOperationException("The map has no encounter boundary to scatter plants in.");
            return Rect.MinMaxRect(areas.Min(r => r.xMin), areas.Min(r => r.yMin), areas.Max(r => r.xMax), areas.Max(r => r.yMax));
        }

        static List<Rect> ClearAreas(float clearance)
        {
            var clear = new List<Rect>();
            void Add(Vector3 min, Vector3 max) => clear.Add(Rect.MinMaxRect(min.x - clearance, min.z - clearance, max.x + clearance, max.z + clearance));
            foreach (var p in UnityEngine.Object.FindObjectsByType<WorldPointGameLogic>(FindObjectsInactive.Include)) Add(p.transform.position, p.transform.position);
            foreach (var r in UnityEngine.Object.FindObjectsByType<RegionGameLogic>(FindObjectsInactive.Include))
            {
                var reach = new Vector3(r.radius, 0f, r.radius);
                Add(r.transform.position - reach, r.transform.position + reach);
            }
            foreach (var o in UnityEngine.Object.FindObjectsByType<ObstructionGameLogic>(FindObjectsInactive.Include))
            {
                if (o.GetComponent<RoadManager>() != null) continue; // one object for every road on the map; the road mask covers them
                foreach (var renderer in o.GetComponentsInChildren<Renderer>(true)) Add(renderer.bounds.min, renderer.bounds.max);
            }
            return clear;
        }
    }

    public class FoliageWindow : EditorWindow
    {
        [SerializeField] FoliageSettings settings;
        [SerializeField] string map;
        string status = "";
        Vector2 scroll;

        [MenuItem("UCU Map Kit/Foliage…")]
        public static void Open() => GetWindow<FoliageWindow>("Foliage");

        void OnGUI()
        {
            var scene = SceneManager.GetActiveScene();
            if (string.IsNullOrEmpty(scene.path)) { EditorGUILayout.HelpBox("Open a saved map scene first.", MessageType.Info); return; }
            if (settings == null || map != scene.path) { settings = Foliage.Read(scene); map = scene.path; status = ""; }

            scroll = EditorGUILayout.BeginScrollView(scroll);
            var self = new SerializedObject(this);
            var property = self.FindProperty(nameof(settings));
            foreach (var name in new[] { "seed", "patches", "plantsPerPatch", "patchRadius", "clearance", "maxSlope", "plants" })
                EditorGUILayout.PropertyField(property.FindPropertyRelative(name), true);
            self.ApplyModifiedProperties();
            EditorGUILayout.HelpBox("Heights, radius and clearance are in metres, the slope in degrees. Plants are scenery: paint Forest with Paint Terrain Type where woods should give cover.", MessageType.None);

            using (new EditorGUILayout.HorizontalScope())
            {
                if (GUILayout.Button(new GUIContent("Rebuild", "Replaces the map's foliage and writes the settings beside the scene. Save the scene afterwards.")))
                {
                    try { status = "Built " + Foliage.Rebuild(scene, settings) + ". Save the scene to keep it."; }
                    catch (InvalidOperationException e) { status = e.Message; }
                }
                if (GUILayout.Button("Remove", GUILayout.Width(80f))) { Foliage.Remove(scene); status = "Removed. Save the scene to keep it that way."; }
            }
            if (status.Length > 0) EditorGUILayout.HelpBox(status, MessageType.Info);
            EditorGUILayout.EndScrollView();
        }
    }
}
