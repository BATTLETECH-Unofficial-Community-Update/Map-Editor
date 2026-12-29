// UCU Map Kit: runtime rehydration (Options 2, 3, 4a) and lifecycle management.
// - Option 2: preloads a MapPackage's shared AssetBundle (ref-counted by shared bundle name) before LevelLoadRequestListener
//   loads the map scene, and releases its ref on teardown or aborted load.
// - Option 3: rebinds Hidden/MapKitStub/<id>/* shader stubs on loaded materials to UCU's shipped shaders bundle (owned by
//   AssetBundleManager, never double-loaded), restoring render queues and keywords keyed by (material, shader).
// - Option 4a: hydrates __mk_<id>_t_* (Texture2D), __mk_<id>_ta_* (Texture2DArray), and __mk_<id>_c_* (Cubemap) stubs from
//   Resources.Load or local BattleTech_Data serialized files + .resS, allocating only stubs actually present in memory and
//   disambiguating duplicate names by dimensions/format.
// - Option 4b (static meshes): delegated to the isolated MapKitLoader.Hydration.Meshes.cs module so 4b can be walked back independently.
using System;
using System.Collections.Generic;
using System.IO;
using System.Reflection;
using BattleTech;
using BattleTech.Rendering;
using BattleTech.Rendering.Mood;
using HarmonyLib;
using Newtonsoft.Json;
using UnityEngine;
using UnityEngine.Experimental.Rendering;
using UnityEngine.Rendering;
using UnityEngine.SceneManagement;
using UnityEngine.UI;

namespace MapKitLoader
{
    public sealed class HydrationManifest
    {
        public int version;
        public HydrationShader[] shaders;
        public HydrationMaterial[] materials;
        public HydrationTexture[] textures;
        public HydrationMesh[] meshes;
    }

    public sealed class HydrationShader
    {
        public string stub;
        public string shader;
    }

    public sealed class HydrationMaterial
    {
        public string material;
        public string shader;
        public int renderQueue;
        public string[] keywords;
    }

    public sealed class HydrationTexture
    {
        public string stub;
        public string name;
        public string kind;
        public string resourcePath;
        public int width;
        public int height;
        public int depth;
        public int format;
    }

    public sealed class HydrationMesh
    {
        public string stub;
        public string name;
        public int vertexCount;
        public int indexCount;
        public int subMeshCount;
        public float boundsCenterX;
        public float boundsCenterY;
        public float boundsCenterZ;
        public float boundsExtentsX;
        public float boundsExtentsY;
        public float boundsExtentsZ;
    }

    public static class Hydration
    {
        public const string ManifestFile = "mapkit-hydration.json";
        static readonly ShaderTagId LightModeTag = new ShaderTagId("LightMode");

        sealed class MapRecord
        {
            public string MapId;
            public string MapDir;
            public string SharedBundle;
            public string SharedBundlePath;
            public string ManifestPath;
        }

        sealed class SharedBundleHandle
        {
            public AssetBundle Bundle;
            public bool OwnedByLoader;
            public readonly HashSet<string> Owners = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        }

        static readonly Dictionary<string, MapRecord> maps = new Dictionary<string, MapRecord>(StringComparer.OrdinalIgnoreCase);
        static readonly HashSet<string> hydratedScenes = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        static readonly HashSet<string> loadedKitScenes = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        static readonly Dictionary<string, List<UnityEngine.Object>> ownedByScene = new Dictionary<string, List<UnityEngine.Object>>(StringComparer.OrdinalIgnoreCase);
        static readonly Dictionary<string, SharedBundleHandle> openSharedBundles = new Dictionary<string, SharedBundleHandle>(StringComparer.OrdinalIgnoreCase);
        static readonly Dictionary<string, Shader> shaderCache = new Dictionary<string, Shader>(StringComparer.Ordinal);
        static readonly List<UnityEngine.Object> ownedMoodAssets = new List<UnityEngine.Object>();

        static UnityAssetsIndex assetIndex;
        static bool sceneEventsHooked;
        static string pendingMapId;

        internal static void ClearMaps()
        {
            maps.Clear();
            RuntimeZones.Clear();
            EnsureSceneHooks();
        }

        internal static void RegisterMap(string mapId, string mapDir, string sharedBundle)
        {
            EnsureSceneHooks();
            if (string.IsNullOrEmpty(mapId) || string.IsNullOrEmpty(mapDir)) return;
            RuntimeZones.RegisterMapDir(mapId, mapDir);
            var rec = new MapRecord
            {
                MapId = mapId,
                MapDir = mapDir,
                SharedBundle = sharedBundle,
                ManifestPath = Path.Combine(mapDir, ManifestFile),
            };
            if (!string.IsNullOrEmpty(sharedBundle))
            {
                // In a MapPackage, mapDir is <pack>/maps/<mapId> and the shared bundle lives at <pack>/bundle/<sharedBundle>.
                var p1 = Path.GetFullPath(Path.Combine(mapDir, "..", "..", "bundle", sharedBundle));
                var p2 = Path.Combine(mapDir, "bundle", sharedBundle);
                rec.SharedBundlePath = File.Exists(p1) ? p1 : (File.Exists(p2) ? p2 : p1);
            }
            maps[mapId] = rec;
        }

        static void EnsureSceneHooks()
        {
            if (sceneEventsHooked) return;
            sceneEventsHooked = true;
            SceneManager.sceneLoaded += OnSceneLoaded;
            SceneManager.sceneUnloaded += OnSceneUnloaded;
        }

        internal static void OnRequestLevelLoad(string mapName)
        {
            // Release any previously pending kit map whose load aborted before reaching OnSceneLoaded.
            if (!string.IsNullOrEmpty(pendingMapId) && !loadedKitScenes.Contains(pendingMapId) &&
                !string.Equals(pendingMapId, mapName, StringComparison.OrdinalIgnoreCase))
            {
                ReleaseSharedBundle(pendingMapId);
            }

            if (string.IsNullOrEmpty(mapName) || !maps.TryGetValue(mapName, out var rec))
            {
                pendingMapId = null;
                return;
            }
            pendingMapId = mapName;

            // Option 2: preload and ref-count the MapPackage's shared AssetBundle keyed by sharedBundle name.
            if (!string.IsNullOrEmpty(rec.SharedBundle))
                AcquireSharedBundle(rec.SharedBundle, rec.SharedBundlePath, mapName);
        }

        static void AcquireSharedBundle(string bundleName, string bundlePath, string ownerMap)
        {
            if (openSharedBundles.TryGetValue(bundleName, out var handle) && handle.Bundle != null)
            {
                handle.Owners.Add(ownerMap);
                Entry.Log($"HYDRATE_SHARED reused {bundleName} for {ownerMap} (refs={handle.Owners.Count})");
                return;
            }

            var existing = FindLoadedBundle(bundleName);
            if (existing != null)
            {
                handle = new SharedBundleHandle { Bundle = existing, OwnedByLoader = false };
                handle.Owners.Add(ownerMap);
                openSharedBundles[bundleName] = handle;
                Entry.Log($"HYDRATE_SHARED attached existing {bundleName} for {ownerMap}");
                return;
            }

            if (!string.IsNullOrEmpty(bundlePath) && File.Exists(bundlePath))
            {
                var ab = AssetBundle.LoadFromFile(bundlePath);
                if (ab != null)
                {
                    handle = new SharedBundleHandle { Bundle = ab, OwnedByLoader = true };
                    handle.Owners.Add(ownerMap);
                    openSharedBundles[bundleName] = handle;
                    Entry.Log($"HYDRATE_SHARED loaded {bundleName} for {ownerMap}");
                }
                else
                {
                    Entry.Log("HYDRATE_SHARED_ERROR failed to load " + bundlePath);
                }
            }
            else
            {
                Entry.Log("HYDRATE_SHARED_MISSING " + bundleName + " at " + bundlePath);
            }
        }

        static void ReleaseSharedBundle(string ownerMap)
        {
            if (string.IsNullOrEmpty(ownerMap)) return;
            List<string> toRemove = null;
            foreach (var kv in openSharedBundles)
            {
                if (!kv.Value.Owners.Remove(ownerMap)) continue;
                if (kv.Value.Owners.Count == 0)
                {
                    if (kv.Value.OwnedByLoader && kv.Value.Bundle != null)
                    {
                        kv.Value.Bundle.Unload(false);
                        Entry.Log($"HYDRATE_SHARED unloaded {kv.Key} after {ownerMap}");
                    }
                    toRemove ??= new List<string>(1);
                    toRemove.Add(kv.Key);
                }
            }
            if (toRemove != null)
                foreach (var k in toRemove) openSharedBundles.Remove(k);
        }

        static void OnSceneLoaded(Scene scene, LoadSceneMode mode)
        {
            if (!scene.IsValid() || !maps.TryGetValue(scene.name, out var rec)) return;
            loadedKitScenes.Add(scene.name);
            if (string.Equals(pendingMapId, scene.name, StringComparison.OrdinalIgnoreCase))
                pendingMapId = null;
            HydrateSceneIfNeeded(scene.name);
            SceneExtrasRuntime.ApplyOnSceneLoaded(scene, rec.MapDir);
        }

        static void OnSceneUnloaded(Scene scene)
        {
            if (!scene.IsValid()) return;
            var name = scene.name;
            SceneExtrasRuntime.CleanupOnSceneUnloaded(name);
            hydratedScenes.Remove(name);
            loadedKitScenes.Remove(name);
            if (ownedByScene.TryGetValue(name, out var owned))
            {
                for (int i = 0; i < owned.Count; i++)
                {
                    if (owned[i] != null) UnityEngine.Object.Destroy(owned[i]);
                }
                ownedByScene.Remove(name);
                Entry.Log($"HYDRATE_UNLOAD destroyed {owned.Count} runtime asset(s) for {name}");
            }
            ReleaseSharedBundle(name);
        }

        internal static void HydrateBeforeTerrainEnable(TerrainMaterialSetup setup)
        {
            if (setup == null) return;
            var sceneName = setup.gameObject.scene.name;
            if (string.IsNullOrEmpty(sceneName)) sceneName = pendingMapId;
            if (!string.IsNullOrEmpty(sceneName) && maps.ContainsKey(sceneName))
                HydrateSceneIfNeeded(sceneName);
        }

        /// <summary>Hydrates a lazy-loaded MoodSettings (for example from a map's &lt;map&gt;_moods AssetBundle).</summary>
        internal static void HydrateMood(string mapDir, MoodSettings settings)
        {
            if (string.IsNullOrEmpty(mapDir) || settings == null || settings.reflectionMap == null) return;
            var manifestPath = Path.Combine(mapDir, ManifestFile);
            if (!File.Exists(manifestPath)) return;
            HydrationManifest manifest;
            try { manifest = JsonConvert.DeserializeObject<HydrationManifest>(File.ReadAllText(manifestPath)); }
            catch (Exception e) { Entry.Log($"HYDRATE_MOOD_ERROR {settings.name}: bad {ManifestFile}: {e.Message}"); return; }
            if (manifest?.textures == null || manifest.textures.Length == 0) return;

            var stubName = settings.reflectionMap.name;
            for (int i = 0; i < manifest.textures.Length; i++)
            {
                var entry = manifest.textures[i];
                if (!string.Equals(entry.stub, stubName, StringComparison.Ordinal)) continue;
                EnsureIndexIfNeeded(entry);
                var tex = LoadTextureForEntry(entry, ownedMoodAssets);
                if (tex is Cubemap cm)
                {
                    settings.reflectionMap = cm;
                    Entry.Log($"HYDRATE_MOOD bound reflectionMap {cm.name} on {settings.name}");
                }
                return;
            }
        }

        internal static void HydrateSceneIfNeeded(string sceneName)
        {
            if (string.IsNullOrEmpty(sceneName) || hydratedScenes.Contains(sceneName)) return;
            if (!maps.TryGetValue(sceneName, out var rec)) return;
            hydratedScenes.Add(sceneName);

            if (!File.Exists(rec.ManifestPath)) return;

            HydrationManifest manifest;
            try
            {
                manifest = JsonConvert.DeserializeObject<HydrationManifest>(File.ReadAllText(rec.ManifestPath));
            }
            catch (Exception e)
            {
                Entry.Log($"HYDRATE_ERROR {sceneName}: bad {ManifestFile}: {e.Message}");
                return;
            }
            if (manifest == null) return;

            if (!ownedByScene.TryGetValue(sceneName, out var owned))
                ownedByScene[sceneName] = owned = new List<UnityEngine.Object>();

            bool needsIndex = (manifest.textures != null && Array.Exists(manifest.textures, t => string.IsNullOrEmpty(t.resourcePath))) ||
                              (manifest.meshes != null && manifest.meshes.Length > 0);
            if (needsIndex && assetIndex == null)
                assetIndex = UnityAssetsIndex.LoadOrBuild(Application.dataPath, Entry.ownDir, Entry.Log);

            int shadersBound = HydrateShaders(manifest);
            int texturesBound = HydrateTextures(manifest, owned);
            int meshesBound = MeshHydration.Hydrate(manifest.meshes, assetIndex, owned);

            Entry.Log($"HYDRATE_DONE scene={sceneName} shaders={shadersBound} textures={texturesBound} meshes={meshesBound} owned={owned.Count}");
        }

        static void EnsureIndexIfNeeded(HydrationTexture entry)
        {
            if (string.IsNullOrEmpty(entry.resourcePath) && assetIndex == null)
                assetIndex = UnityAssetsIndex.LoadOrBuild(Application.dataPath, Entry.ownDir, Entry.Log);
        }

        // ---- Option 3: Shader stub rebinding ----
        static int HydrateShaders(HydrationManifest manifest)
        {
            if (manifest.shaders == null || manifest.shaders.Length == 0) return 0;
            var stubToTarget = new Dictionary<string, string>(StringComparer.Ordinal);
            foreach (var s in manifest.shaders)
            {
                if (!string.IsNullOrEmpty(s.stub) && !string.IsNullOrEmpty(s.shader))
                    stubToTarget[s.stub] = s.shader;
            }
            if (stubToTarget.Count == 0) return 0;

            var matOverrides = new Dictionary<string, HydrationMaterial>(StringComparer.Ordinal);
            if (manifest.materials != null)
            {
                foreach (var m in manifest.materials)
                {
                    if (!string.IsNullOrEmpty(m.material) && !string.IsNullOrEmpty(m.shader))
                        matOverrides[m.material + "\0" + m.shader] = m;
                }
            }

            bool refreshedThisPass = false;
            int rebound = 0;
            foreach (var mat in Resources.FindObjectsOfTypeAll<Material>())
            {
                if (mat == null || mat.shader == null) continue;
                if (!stubToTarget.TryGetValue(mat.shader.name, out var targetName)) continue;
                if (!TryResolveShader(targetName, ref refreshedThisPass, out var realShader))
                {
                    Entry.Log($"HYDRATE_MISSING shader={targetName} material={mat.name}");
                    continue;
                }
                int rq = mat.rawRenderQueue;
                mat.shader = realShader;
                if (matOverrides.TryGetValue(mat.name + "\0" + targetName, out var ov))
                {
                    if (ov.keywords != null && ov.keywords.Length > 0)
                        mat.shaderKeywords = ov.keywords;
                    if (ov.renderQueue != -1)
                        rq = ov.renderQueue;
                }
                mat.renderQueue = rq;
                rebound++;
            }
            return rebound;
        }

        // Never calls AssetBundle.LoadFromFile on "shaders" directly — UCU's AssetBundleManager / RetailShaderBinder
        // owns the shipped shaders bundle, and double-loading the same file makes AssetBundleManager's load fail.
        static void RefreshShaderCache()
        {
            foreach (var s in Resources.FindObjectsOfTypeAll<Shader>())
            {
                if (s != null && DrawsInUrp(s))
                    shaderCache[s.name] = s;
            }
            var bundle = FindLoadedBundle("shaders");
            if (bundle != null)
            {
                foreach (var s in bundle.LoadAllAssets<Shader>())
                {
                    if (s != null && DrawsInUrp(s))
                        shaderCache[s.name] = s;
                }
            }
        }

        static bool TryResolveShader(string name, ref bool refreshedThisPass, out Shader shader)
        {
            if (shaderCache.TryGetValue(name, out shader) && shader != null)
                return true;
            if (!refreshedThisPass)
            {
                refreshedThisPass = true;
                RefreshShaderCache();
                if (shaderCache.TryGetValue(name, out shader) && shader != null)
                    return true;
            }
            shader = Shader.Find(name);
            if (shader != null && DrawsInUrp(shader))
            {
                shaderCache[name] = shader;
                return true;
            }
            shader = null;
            return false;
        }

        static bool DrawsInUrp(Shader shader)
        {
            if (shader == null || !shader.isSupported) return false;
            for (int i = 0; i < shader.passCount; i++)
            {
                var mode = shader.FindPassTagValue(i, LightModeTag).name;
                if (string.IsNullOrEmpty(mode) || mode == "SRPDefaultUnlit" || mode.StartsWith("Universal", StringComparison.OrdinalIgnoreCase))
                    return true;
            }
            return false;
        }

        // ---- Option 4a: Texture2D, Texture2DArray, Cubemap, and Resources/* hydration ----
        static int HydrateTextures(HydrationManifest manifest, List<UnityEngine.Object> owned)
        {
            if (manifest.textures == null || manifest.textures.Length == 0) return 0;

            // Only allocate textures for stubs actually loaded in memory (avoids wasted VRAM and repeat allocation).
            var presentStubs = new HashSet<string>(StringComparer.Ordinal);
            foreach (var t in Resources.FindObjectsOfTypeAll<Texture>())
            {
                if (t != null && !string.IsNullOrEmpty(t.name) && t.name.StartsWith("__mk_", StringComparison.Ordinal))
                    presentStubs.Add(t.name);
            }
            if (presentStubs.Count == 0) return 0;

            var stubMap = new Dictionary<string, Texture>(StringComparer.Ordinal);
            foreach (var entry in manifest.textures)
            {
                if (string.IsNullOrEmpty(entry.stub) || !presentStubs.Contains(entry.stub)) continue;
                Texture tex = LoadTextureForEntry(entry, owned);
                if (tex != null)
                    stubMap[entry.stub] = tex;
                else
                    Entry.Log($"HYDRATE_MISSING texture={entry.name} kind={entry.kind} resource={entry.resourcePath}");
            }

            if (stubMap.Count == 0) return 0;

            int swaps = 0;

            // 1. All loaded Materials (active scene + inactive/destructible prefabs)
            foreach (var mat in Resources.FindObjectsOfTypeAll<Material>())
            {
                if (mat == null) continue;
                var propIds = mat.GetTexturePropertyNameIDs();
                for (int i = 0; i < propIds.Length; i++)
                {
                    var cur = mat.GetTexture(propIds[i]);
                    if (cur != null && stubMap.TryGetValue(cur.name, out var real))
                    {
                        mat.SetTexture(propIds[i], real);
                        swaps++;
                    }
                }
            }

            // 2. TerrainLayers & TerrainData detail prototypes
            foreach (var layer in Resources.FindObjectsOfTypeAll<TerrainLayer>())
            {
                if (layer == null) continue;
                if (TrySwapTex2D(layer.diffuseTexture, stubMap, out var d2)) { layer.diffuseTexture = d2; swaps++; }
                if (TrySwapTex2D(layer.normalMapTexture, stubMap, out var n2)) { layer.normalMapTexture = n2; swaps++; }
                if (TrySwapTex2D(layer.maskMapTexture, stubMap, out var m2)) { layer.maskMapTexture = m2; swaps++; }
            }
            foreach (var td in Resources.FindObjectsOfTypeAll<TerrainData>())
            {
                if (td == null) continue;
                var dps = td.detailPrototypes;
                if (dps == null || dps.Length == 0) continue;
                bool dirty = false;
                for (int i = 0; i < dps.Length; i++)
                {
                    if (dps[i] != null && TrySwapTex2D(dps[i].prototypeTexture, stubMap, out var pt2))
                    { dps[i].prototypeTexture = pt2; dirty = true; swaps++; }
                }
                if (dirty) { td.detailPrototypes = dps; td.RefreshPrototypes(); }
            }

            // 3. TerrainMaterialSetup & TerrainEdge
            foreach (var tms in Resources.FindObjectsOfTypeAll<TerrainMaterialSetup>())
            {
                if (tms == null) continue;
                if (TrySwapTex2D(tms.globalColorMap, stubMap, out var gc2)) { tms.globalColorMap = gc2; swaps++; }
                if (TrySwapTex2D(tms.mossAlbedo, stubMap, out var ma2)) { tms.mossAlbedo = ma2; swaps++; }
                if (TrySwapTex2D(tms.mossNormal, stubMap, out var mn2)) { tms.mossNormal = mn2; swaps++; }
                swaps += SwapTex2DArray(tms.terrainAlbedo, stubMap);
                swaps += SwapTex2DArray(tms.terrainNormal, stubMap);
                swaps += SwapTex2DArray(tms.terrainHeights, stubMap);
            }
            foreach (var te in Resources.FindObjectsOfTypeAll<TerrainEdge>())
            {
                if (te == null) continue;
                if (TrySwapTex2D(te.terrainAlbedo, stubMap, out var ea2)) { te.terrainAlbedo = ea2; swaps++; }
                if (TrySwapTex2D(te.terrainNormal, stubMap, out var en2)) { te.terrainNormal = en2; swaps++; }
                if (TrySwapTex2D(te.terrainHeight, stubMap, out var eh2)) { te.terrainHeight = eh2; swaps++; }
            }

            // 4. Biome ScriptableObjects — all 15 Texture/Texture2DArray fields on Biome.SplatTextures
            foreach (var biome in Resources.FindObjectsOfTypeAll<Biome>())
            {
                if (biome == null) continue;
                var st = biome.splatTextures;
                bool stDirty = false;
                swaps += SwapTex2DArray(st.albedoTextures, stubMap);
                swaps += SwapTex2DArray(st.normalTextures, stubMap);
                swaps += SwapTex2DArray(st.heightTextures, stubMap);
                if (TrySwapTexArray(st.albedoArray, stubMap, out var aa)) { st.albedoArray = aa; stDirty = true; swaps++; }
                if (TrySwapTexArray(st.normalArray, stubMap, out var na)) { st.normalArray = na; stDirty = true; swaps++; }
                if (TrySwapTexArray(st.heightArray, stubMap, out var ha)) { st.heightArray = ha; stDirty = true; swaps++; }
                if (TrySwapTexArray(st.normalArrayDXT5, stubMap, out var nad)) { st.normalArrayDXT5 = nad; stDirty = true; swaps++; }
                if (TrySwapTexArray(st.heightArrayDXT5, stubMap, out var had)) { st.heightArrayDXT5 = had; stDirty = true; swaps++; }
                if (TrySwapTex2D(st.detailAlbedo, stubMap, out var da)) { st.detailAlbedo = da; stDirty = true; swaps++; }
                if (TrySwapTex2D(st.detailMetallic, stubMap, out var dm)) { st.detailMetallic = dm; stDirty = true; swaps++; }
                if (TrySwapTex2D(st.detailNormal, stubMap, out var dn)) { st.detailNormal = dn; stDirty = true; swaps++; }
                if (TrySwapTex2D(st.windTexture, stubMap, out var wt)) { st.windTexture = wt; stDirty = true; swaps++; }
                if (TrySwapTex2D(st.emissiveTexture, stubMap, out var et)) { st.emissiveTexture = et; stDirty = true; swaps++; }
                if (TrySwapTex2D(st.mossAlbedo, stubMap, out var bma)) { st.mossAlbedo = bma; stDirty = true; swaps++; }
                if (TrySwapTex2D(st.mossNormal, stubMap, out var bmn)) { st.mossNormal = bmn; stDirty = true; swaps++; }
                if (stDirty) biome.splatTextures = st;
            }

            // 5. Lights, ReflectionProbes, MoodSettings, RawImages, RenderSettings
            foreach (var light in Resources.FindObjectsOfTypeAll<Light>())
            {
                if (light != null && light.cookie != null && stubMap.TryGetValue(light.cookie.name, out var c))
                { light.cookie = c; swaps++; }
            }
            foreach (var probe in Resources.FindObjectsOfTypeAll<ReflectionProbe>())
            {
                if (probe != null && probe.customBakedTexture != null && stubMap.TryGetValue(probe.customBakedTexture.name, out var pt))
                { probe.customBakedTexture = pt; swaps++; }
            }
            foreach (var mood in Resources.FindObjectsOfTypeAll<MoodSettings>())
            {
                if (mood != null && mood.reflectionMap != null && stubMap.TryGetValue(mood.reflectionMap.name, out var rm) && rm is Cubemap cm)
                {
                    mood.reflectionMap = cm;
                    // MoodSettings instances are cached across scene loads in Moods.loaded; transfer Cubemap ownership out of ownedByScene.
                    if (owned.Remove(cm)) ownedMoodAssets.Add(cm);
                    swaps++;
                }
            }
            foreach (var rawImg in Resources.FindObjectsOfTypeAll<RawImage>())
            {
                if (rawImg != null && rawImg.texture != null && stubMap.TryGetValue(rawImg.texture.name, out var rt))
                { rawImg.texture = rt; swaps++; }
            }
            if (RenderSettings.customReflectionTexture != null && stubMap.TryGetValue(RenderSettings.customReflectionTexture.name, out var cr))
            {
                RenderSettings.customReflectionTexture = cr;
                swaps++;
            }

            return swaps;
        }

        static Texture LoadTextureForEntry(HydrationTexture entry, List<UnityEngine.Object> owned)
        {
            try
            {
                if (!string.IsNullOrEmpty(entry.resourcePath))
                    return Resources.Load<Texture>(entry.resourcePath);
                if (assetIndex != null)
                    return LoadTextureFromIndex(entry, owned);
            }
            catch (Exception e)
            {
                Entry.Log($"HYDRATE_TEX_ERROR {entry.name} ({entry.kind}): {e.Message}");
            }
            return null;
        }

        static Texture LoadTextureFromIndex(HydrationTexture entry, List<UnityEngine.Object> owned)
        {
            if (entry.kind == "Texture2D")
            {
                var p = FindMatchingTexture2D(entry);
                if (p == null || p.Width <= 0 || p.Height <= 0 || p.MipCount <= 0) return null;
                var tex = new Texture2D(p.Width, p.Height, (TextureFormat)p.TextureFormat, p.MipCount, p.ColorSpace == 0)
                {
                    name = p.Name,
                    filterMode = (FilterMode)p.FilterMode,
                    anisoLevel = p.Aniso,
                    mipMapBias = p.MipBias,
                    wrapModeU = (TextureWrapMode)p.WrapU,
                    wrapModeV = (TextureWrapMode)p.WrapV,
                    wrapModeW = (TextureWrapMode)p.WrapW,
                };
                try
                {
                    tex.LoadRawTextureData(p.RawData);
                    tex.Apply(updateMipmaps: false, makeNoLongerReadable: true);
                }
                catch
                {
                    UnityEngine.Object.Destroy(tex);
                    throw;
                }
                owned.Add(tex);
                return tex;
            }
            if (entry.kind == "Texture2DArray")
            {
                var p = FindMatchingTexture2DArray(entry);
                if (p == null || p.Width <= 0 || p.Height <= 0 || p.Depth <= 0 || p.MipCount <= 0) return null;
                var gf = (GraphicsFormat)p.GraphicsFormat;
                if (gf == GraphicsFormat.None) return null;
                var flags = p.MipCount > 1 ? TextureCreationFlags.MipChain : TextureCreationFlags.None;
                var arr = new Texture2DArray(p.Width, p.Height, p.Depth, gf, flags, p.MipCount)
                {
                    name = p.Name,
                    filterMode = (FilterMode)p.FilterMode,
                    anisoLevel = p.Aniso,
                    mipMapBias = p.MipBias,
                    wrapModeU = (TextureWrapMode)p.WrapU,
                    wrapModeV = (TextureWrapMode)p.WrapV,
                    wrapModeW = (TextureWrapMode)p.WrapW,
                };
                try
                {
                    if (!UploadLayeredTexture(p.RawData, p.Width, p.Height, p.Depth, p.MipCount, gf,
                        (chunk, mip, slice) => arr.SetPixelData(chunk, mip, slice)))
                    {
                        Entry.Log($"HYDRATE_TEX_TRUNCATED {p.Name} (Texture2DArray {p.Width}x{p.Height}x{p.Depth})");
                        UnityEngine.Object.Destroy(arr);
                        return null;
                    }
                    arr.Apply(updateMipmaps: false, makeNoLongerReadable: true);
                }
                catch
                {
                    UnityEngine.Object.Destroy(arr);
                    throw;
                }
                owned.Add(arr);
                return arr;
            }
            if (entry.kind == "Cubemap")
            {
                var p = FindMatchingCubemap(entry);
                if (p == null || p.Width <= 0 || p.MipCount <= 0) return null;
                var gf = GraphicsFormatUtility.GetGraphicsFormat((TextureFormat)p.TextureFormat, isSRGB: p.ColorSpace != 0);
                if (gf == GraphicsFormat.None) return null;
                var flags = p.MipCount > 1 ? TextureCreationFlags.MipChain : TextureCreationFlags.None;
                var cube = new Cubemap(p.Width, gf, flags, p.MipCount)
                {
                    name = p.Name,
                    filterMode = (FilterMode)p.FilterMode,
                    anisoLevel = p.Aniso,
                    mipMapBias = p.MipBias,
                    wrapModeU = (TextureWrapMode)p.WrapU,
                    wrapModeV = (TextureWrapMode)p.WrapV,
                    wrapModeW = (TextureWrapMode)p.WrapW,
                };
                try
                {
                    if (!UploadLayeredTexture(p.RawData, p.Width, p.Width, 6, p.MipCount, gf,
                        (chunk, mip, face) => cube.SetPixelData(chunk, mip, (CubemapFace)face)))
                    {
                        Entry.Log($"HYDRATE_TEX_TRUNCATED {p.Name} (Cubemap {p.Width})");
                        UnityEngine.Object.Destroy(cube);
                        return null;
                    }
                    cube.Apply(updateMipmaps: false, makeNoLongerReadable: true);
                }
                catch
                {
                    UnityEngine.Object.Destroy(cube);
                    throw;
                }
                owned.Add(cube);
                return cube;
            }
            return null;
        }

        static UnityAssetsIndex.ParsedTexture2D FindMatchingTexture2D(HydrationTexture entry)
        {
            if (!assetIndex.TryGetTextures2D(entry.name, out var locs) || locs.Count == 0) return null;
            UnityAssetsIndex.ParsedTexture2D dimMatch = null;
            for (int i = 0; i < locs.Count; i++)
            {
                var p = assetIndex.ReadTexture2D(locs[i]);
                if (p == null) continue;
                if (entry.width > 0 && entry.height > 0 && (p.Width != entry.width || p.Height != entry.height)) continue;
                if (entry.format > 0 && p.TextureFormat == entry.format) return p;
                dimMatch ??= p;
            }
            if (dimMatch != null && entry.format > 0 && dimMatch.TextureFormat != entry.format)
                Entry.Log($"HYDRATE_TEX_FORMAT_FALLBACK {entry.name} wantFormat={entry.format} gotFormat={dimMatch.TextureFormat}");
            return dimMatch;
        }

        static UnityAssetsIndex.ParsedTexture2DArray FindMatchingTexture2DArray(HydrationTexture entry)
        {
            if (!assetIndex.TryGetTexture2DArrays(entry.name, out var locs) || locs.Count == 0) return null;
            UnityAssetsIndex.ParsedTexture2DArray dimMatch = null;
            for (int i = 0; i < locs.Count; i++)
            {
                var p = assetIndex.ReadTexture2DArray(locs[i]);
                if (p == null) continue;
                if (entry.width > 0 && entry.height > 0 && (p.Width != entry.width || p.Height != entry.height)) continue;
                if (entry.depth > 0 && p.Depth != entry.depth) continue;
                if (entry.format > 0 && p.GraphicsFormat == entry.format) return p;
                dimMatch ??= p;
            }
            if (dimMatch != null && entry.format > 0 && dimMatch.GraphicsFormat != entry.format)
                Entry.Log($"HYDRATE_TEX_FORMAT_FALLBACK {entry.name} wantGraphicsFormat={entry.format} gotGraphicsFormat={dimMatch.GraphicsFormat}");
            return dimMatch;
        }

        static UnityAssetsIndex.ParsedTexture2D FindMatchingCubemap(HydrationTexture entry)
        {
            if (!assetIndex.TryGetCubemaps(entry.name, out var locs) || locs.Count == 0) return null;
            UnityAssetsIndex.ParsedTexture2D dimMatch = null;
            for (int i = 0; i < locs.Count; i++)
            {
                var p = assetIndex.ReadCubemap(locs[i]);
                if (p == null) continue;
                if (entry.width > 0 && p.Width != entry.width) continue;
                if (entry.format > 0 && p.TextureFormat == entry.format) return p;
                dimMatch ??= p;
            }
            if (dimMatch != null && entry.format > 0 && dimMatch.TextureFormat != entry.format)
                Entry.Log($"HYDRATE_TEX_FORMAT_FALLBACK {entry.name} wantFormat={entry.format} gotFormat={dimMatch.TextureFormat}");
            return dimMatch;
        }

        static bool UploadLayeredTexture(byte[] raw, int width, int height, int layers, int mipCount, GraphicsFormat gf, Action<byte[], int, int> uploadLayer)
        {
            int offset = 0;
            for (int layer = 0; layer < layers; layer++)
            {
                for (int mip = 0; mip < mipCount; mip++)
                {
                    int mw = Math.Max(1, width >> mip);
                    int mh = Math.Max(1, height >> mip);
                    long szL = GraphicsFormatUtility.ComputeMipmapSize(mw, mh, gf);
                    if (szL <= 0 || szL > raw.Length - offset) return false;
                    int sz = (int)szL;
                    var chunk = new byte[sz];
                    Buffer.BlockCopy(raw, offset, chunk, 0, sz);
                    uploadLayer(chunk, mip, layer);
                    offset += sz;
                }
            }
            return true;
        }

        static bool TrySwapTex2D(Texture2D cur, Dictionary<string, Texture> stubMap, out Texture2D replacement)
        {
            if (cur != null && stubMap.TryGetValue(cur.name, out var real) && real is Texture2D t2)
            {
                replacement = t2;
                return true;
            }
            replacement = null;
            return false;
        }

        static bool TrySwapTexArray(Texture2DArray cur, Dictionary<string, Texture> stubMap, out Texture2DArray replacement)
        {
            if (cur != null && stubMap.TryGetValue(cur.name, out var real) && real is Texture2DArray ta)
            {
                replacement = ta;
                return true;
            }
            replacement = null;
            return false;
        }

        static int SwapTex2DArray(Texture2D[] arr, Dictionary<string, Texture> stubMap)
        {
            if (arr == null) return 0;
            int swaps = 0;
            for (int i = 0; i < arr.Length; i++)
            {
                if (TrySwapTex2D(arr[i], stubMap, out var t2))
                {
                    arr[i] = t2;
                    swaps++;
                }
            }
            return swaps;
        }

        static AssetBundle FindLoadedBundle(string name)
        {
            foreach (var b in AssetBundle.GetAllLoadedAssetBundles())
                if (b != null && string.Equals(b.name, name, StringComparison.OrdinalIgnoreCase))
                    return b;
            return null;
        }
    }

    [HarmonyPatch(typeof(TerrainMaterialSetup), "OnEnable")]
    static class TerrainMaterialSetupOnEnablePatch
    {
        static void Prefix(TerrainMaterialSetup __instance) => Hydration.HydrateBeforeTerrainEnable(__instance);
    }

    [HarmonyPatch(typeof(LevelLoadRequestListener), "OnRequestLevelLoad")]
    static class LevelLoadRequestListenerPatch
    {
        static readonly FieldInfo RequestField = AccessTools.Field(typeof(LevelLoadRequestListener), "request");

        static void Prefix(LevelLoadRequestListener __instance, MessageCenterMessage message)
        {
            // Skip if LevelLoadRequestListener already has an active request (its own guard will reject this call).
            if (__instance != null && RequestField != null && RequestField.GetValue(__instance) != null)
                return;
            if (message is LevelLoadRequestMessage req)
                Hydration.OnRequestLevelLoad(req.MapName);
        }
    }
}
