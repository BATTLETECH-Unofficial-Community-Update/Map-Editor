// UCU Map Kit: "Build Mod…". Turns the open map scene into a mod folder under <project>/MapKitOutput/<map>/: the map data
// (Export Map Data), a Skirmish icon, the scene AssetBundle, mapkit-map.json (the rows the shared MapKitLoader mod writes
// into the game's map database), the map's moods with mapkit-moods.json when it has any (Moods.cs), the map's contracts
// (data/<map>_<contract>.json, ContractWriter.cs), its mission layouts (MissionLayout.cs), its map features
// (combatAiFeatures/<map>.json, MapFeatures.cs) and mod.json. Writes nothing to the scene. Each step is named in the Console;
// the first failure stops the build and names its step.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    /// <summary>mapkit-map.json: the Map row and its EncounterLayer rows. MapKitLoader reads the same field names.</summary>
    [Serializable]
    public class MapKitMapFile
    {
        public string id;
        public string displayName;
        public string scenePath;
        public string biome;
        public string[] tags;
        public int weight;
        public string sharedBundle;
        public MapKitLayerRow[] layers;
    }

    [Serializable]
    public class MapKitLayerRow
    {
        public string guid;
        public string name;
        public string friendlyName;
        public int contractTypeId;
        public string contractType;
    }

    [Serializable]
    public class ModManifestEntry
    {
        public string Type;
        public string Id;
        public string Path;
        public ModManifestEntry(string type, string id, string path) { Type = type; Id = id; Path = path; }
    }

    /// <summary>The ModTek mod.json fields a kit map uses. No DLL: MapKitLoader registers the map.</summary>
    [Serializable]
    public class ModJson
    {
        public string Name;
        public bool Enabled = true;
        public string Description;
        public string[] DependsOn;
        public ModManifestEntry[] Manifest;
        // Unity 7 line marker: the Unity 7 MapKitLoader skips a map without it (Unity 6 kit maps do not load in Unity 7 players).
        public int MapKitUnity = 7;
        // The MapKitLoader version of the kit that built the mod (Loader~/mod.json). MapKitLoader 0.5.0 and later log when a mod was
        // built for a newer loader than the one running (ReleaseZip.cs, DEVELOPING.md Shipping MapKitLoader).
        public string MapKitLoaderVersion;
    }

    public class BuildModResult
    {
        public string map;
        public string outputDir;
        public string failedStep;
        public string error;
        public List<string> steps = new List<string>();
        public List<string> files = new List<string>();
    }

    public static class BuildMod
    {
        public const string LoaderMod = "MapKitLoader";
        public const string MapFile = "mapkit-map.json";
        // Retail's Skirmish icons (the staged *_icon.dds) are all 542x305.
        public const int IconWidth = 542, IconHeight = 305;

        /// <summary>What an add-on puts in the mod, given the mod's folder and its mod.json before that is written. Register from an
        /// [InitializeOnLoadMethod]. An exception stops the build at its last step.</summary>
        public static readonly List<Action<string, ModJson>> AddOnSteps = new List<Action<string, ModJson>>();

        [MenuItem("UCU Map Kit/Build Mod…")]
        static void BuildMenu() => Build();

        [MenuItem("UCU Map Kit/Send Encounter & Data to Game")]
        static void SendDataOnlyMenu() => ExportAndSendDataOnly(TestMap.InstallFolder);

        /// <summary>
        /// Fast data-only iteration: runs Map Check and MapExport, then syncs TerrainData, LayerData, RaycastInfo,
        /// InclineMesh, mapkit-map.json, mapkit-scene-extras.json, facilities, combatAiFeatures, and missionLayouts
        /// directly into the already-installed map mod under &lt;UCU&gt;\Mods without rebuilding the AssetBundle.
        /// </summary>
        public static BuildModResult ExportAndSendDataOnly(string installFolder)
        {
            var r = new BuildModResult();
            string step = null;
            try
            {
                step = "1/4 Scene & install";
                var scene = SceneManager.GetActiveScene();
                if (!scene.IsValid() || string.IsNullOrEmpty(scene.path))
                    throw new InvalidOperationException("The open scene has never been saved. Save the map scene first.");
                if (scene.isDirty)
                    throw new InvalidOperationException("The scene has unsaved changes. Save it first so the exported data matches the saved scene.");
                if (RestoreInterruptedBuilds() > 0) scene = SceneManager.GetActiveScene();
                r.map = scene.name;
                if (string.IsNullOrEmpty(installFolder))
                    throw new InvalidOperationException("Set the UCU install folder in the Map Kit window's Build tab first.");
                var mods = Path.Combine(installFolder, "Mods");
                bool isPackage = false;
                string targetModDir = null;
                string packRoot = null;
                if (File.Exists(Path.Combine(mods, r.map, MapFile)))
                {
                    targetModDir = Path.Combine(mods, r.map);
                    packRoot = targetModDir;
                }
                else if (Directory.Exists(mods))
                {
                    foreach (var m in Directory.GetDirectories(mods))
                    {
                        var candidate = Path.Combine(m, MapPackage.MapsFolder, r.map);
                        if (File.Exists(Path.Combine(candidate, MapFile)))
                        {
                            targetModDir = candidate;
                            packRoot = m;
                            isPackage = true;
                            break;
                        }
                    }
                }
                if (targetModDir == null)
                    throw new InvalidOperationException($"{r.map} is not installed in {mods}. Run Build Mod / Test Map once first to install the AssetBundle.");

                var bundleFile = r.map.ToLowerInvariant();
                var expectedBundle = Path.Combine(packRoot, "bundle", bundleFile);
                if (!File.Exists(expectedBundle))
                    throw new InvalidOperationException($"Installed bundle is missing ({expectedBundle}). Run Build Mod / Test Map to build the AssetBundle first.");

                var installedLoaderJson = Path.Combine(mods, LoaderMod, "mod.json");
                var kitLoaderVer = ReleaseZip.KitLoaderVersion();
                if (File.Exists(installedLoaderJson))
                {
                    var m = System.Text.RegularExpressions.Regex.Match(File.ReadAllText(installedLoaderJson), "\"Version\"\\s*:\\s*\"([^\"]+)\"");
                    if (m.Success && ReleaseZip.CompareVersions(m.Groups[1].Value, kitLoaderVer) < 0)
                        Debug.LogWarning($"UCU Map Kit: Installed {LoaderMod} is {m.Groups[1].Value}, older than this kit's {kitLoaderVer}. Run Test Map once to update it so scene extras load.");
                }
                r.outputDir = targetModDir;
                Done(r, step, isPackage ? $"{targetModDir} (package {Path.GetFileName(packRoot)})" : targetModDir);

                step = "2/4 Map Check";
                var check = MapCheck.Run();
                var errors = check.Where(e => e.severity == MapCheckSeverity.Error).ToList();
                if (errors.Count > 0)
                    throw new InvalidOperationException($"Map Check found {errors.Count} error(s): {string.Join(" ", errors.Select(e => e.ToString()))}");
                Done(r, step, $"0 errors, {check.Count} warnings");

                step = "3/4 Export encounter & terrain data";
                var export = MapExport.Export(validate: true);
                if (export.validation.Count > 0)
                    throw new InvalidOperationException($"{export.validation.Count} validation error(s): {string.Join("; ", export.validation)}");

                var modJsonPath = Path.Combine(packRoot, "mod.json");
                if (!File.Exists(modJsonPath))
                    throw new InvalidOperationException($"{modJsonPath} is missing. Run Build Mod / Test Map first.");
                var modJsonObj = Newtonsoft.Json.Linq.JObject.Parse(File.ReadAllText(modJsonPath));
                var manifestArr = modJsonObj["Manifest"] as Newtonsoft.Json.Linq.JArray ?? new Newtonsoft.Json.Linq.JArray();
                string dataPrefix = isPackage ? $"{MapPackage.MapsFolder}/{r.map}/data/" : "data/";
                var existingDataPaths = new HashSet<string>(
                    manifestArr.OfType<Newtonsoft.Json.Linq.JObject>()
                        .Where(e => (string)e["Type"] == "TerrainData" || (string)e["Type"] == "LayerData" || (string)e["Type"] == ContractWriter.ManifestType)
                        .Select(e => ((string)e["Path"] ?? "").Replace('\\', '/'))
                        .Where(p => p.StartsWith(dataPrefix, StringComparison.OrdinalIgnoreCase)),
                    StringComparer.OrdinalIgnoreCase);
                var newDataPaths = new HashSet<string>(export.files.Select(f => dataPrefix + f), StringComparer.OrdinalIgnoreCase);
                bool dataSetChanged = !existingDataPaths.SetEquals(newDataPaths);
                if (isPackage && dataSetChanged)
                    throw new InvalidOperationException($"Encounter layers or contracts for {r.map} changed since this MapPackage was built. Rebuild the MapPackage so mod.json stays in sync.");

                var dataDir = Path.Combine(targetModDir, "data");
                Directory.CreateDirectory(dataDir);
                // Remove stale exported data files in standalone mods when layers/contracts were deleted.
                if (!isPackage)
                {
                    foreach (var oldPath in existingDataPaths.Except(newDataPaths, StringComparer.OrdinalIgnoreCase))
                    {
                        var stale = Path.Combine(targetModDir, oldPath.Replace('/', Path.DirectorySeparatorChar));
                        if (File.Exists(stale)) File.Delete(stale);
                    }
                }
                foreach (var f in export.files)
                {
                    var dst = Path.Combine(dataDir, f);
                    if (File.Exists(dst)) File.Delete(dst);
                    File.Copy(Path.Combine(export.outputDir, f), dst);
                    r.files.Add("data/" + f);
                }
                Done(r, step, $"{export.files.Count} exported data file(s)");

                step = "4/4 Sync metadata, layouts, facilities & extras";
                var rows = ReadRows(scene);
                var mapFilePath = Path.Combine(targetModDir, MapFile);
                if (File.Exists(mapFilePath))
                {
                    try
                    {
                        var prevMap = Newtonsoft.Json.Linq.JObject.Parse(File.ReadAllText(mapFilePath));
                        var prevShared = (string)prevMap["sharedBundle"];
                        if (!string.IsNullOrEmpty(prevShared)) rows.sharedBundle = prevShared;
                    }
                    catch (Exception) { }
                    File.Delete(mapFilePath);
                }
                File.WriteAllText(mapFilePath, JsonUtility.ToJson(rows, true));
                r.files.Add(MapFile);

                // Sync mission layouts to the correct root (standalone: <mod>/mcData/missionLayouts; package: <pack>/mcData/missionLayouts/<map>), removing stale files.
                var layoutDst = isPackage
                    ? Path.Combine(packRoot, "mcData", MissionLayouts.FolderName, r.map)
                    : Path.Combine(targetModDir, "mcData", MissionLayouts.FolderName);
                var layoutSrcFiles = MissionLayouts.Files(scene);
                if (Directory.Exists(layoutDst))
                {
                    var keep = new HashSet<string>(layoutSrcFiles.Select(Path.GetFileName), StringComparer.OrdinalIgnoreCase);
                    foreach (var old in Directory.GetFiles(layoutDst, "*.json"))
                        if (!keep.Contains(Path.GetFileName(old))) File.Delete(old);
                }
                int layouts = 0;
                if (layoutSrcFiles.Length > 0)
                {
                    Directory.CreateDirectory(layoutDst);
                    foreach (var f in layoutSrcFiles)
                    {
                        var dst = Path.Combine(layoutDst, Path.GetFileName(f));
                        if (File.Exists(dst)) File.Delete(dst);
                        File.Copy(f, dst);
                        layouts++;
                    }
                }

                // Sync combatAiFeatures to packRoot (both standalone and package), removing stale file when 0 markers remain.
                int features = MapFeatures.WriteTo(scene, packRoot);
                if (features == 0)
                {
                    var staleFeat = Path.Combine(packRoot, MapFeatures.FolderName, r.map + ".json");
                    if (File.Exists(staleFeat)) File.Delete(staleFeat);
                }

                int extras = MapRuntimeExtensions.WriteTo(scene, targetModDir);
                bool fac = MapRuntimeExtensions.CopyFacilitiesTo(scene, targetModDir);
                if (extras > 0) r.files.Add(MapRuntimeExtensions.ExtrasFileName);
                if (fac) r.files.Add($"facilities/{r.map}.json");

                // Update standalone mod.json manifest if data files or facilities changed.
                string facRelPath = isPackage ? $"{MapPackage.MapsFolder}/{r.map}/facilities/{r.map}.json" : $"facilities/{r.map}.json";
                bool hadFacEntry = manifestArr.OfType<Newtonsoft.Json.Linq.JObject>()
                    .Any(e => (string)e["Type"] == MapRuntimeExtensions.FacilitiesManifestType && string.Equals(((string)e["Path"] ?? "").Replace('\\', '/'), facRelPath, StringComparison.OrdinalIgnoreCase));
                if (!isPackage && (dataSetChanged || fac != hadFacEntry))
                {
                    for (int i = manifestArr.Count - 1; i >= 0; i--)
                    {
                        var e = manifestArr[i] as Newtonsoft.Json.Linq.JObject;
                        var t = (string)e?["Type"];
                        if (t == "TerrainData" || t == "LayerData" || t == ContractWriter.ManifestType || t == MapRuntimeExtensions.FacilitiesManifestType)
                            manifestArr.RemoveAt(i);
                    }
                    foreach (var f in export.files.Where(f => f.EndsWith("_TerrainData.bin")))
                        manifestArr.Add(Newtonsoft.Json.Linq.JObject.FromObject(new ModManifestEntry("TerrainData", Path.GetFileNameWithoutExtension(f), "data/" + f)));
                    foreach (var f in export.files.Where(f => f.EndsWith("_LayerData.bin")))
                        manifestArr.Add(Newtonsoft.Json.Linq.JObject.FromObject(new ModManifestEntry("LayerData", Path.GetFileNameWithoutExtension(f), "data/" + f)));
                    foreach (var f in export.files.Where(f => f.EndsWith(".json")))
                        manifestArr.Add(Newtonsoft.Json.Linq.JObject.FromObject(new ModManifestEntry(ContractWriter.ManifestType, Path.GetFileNameWithoutExtension(f), "data/" + f)));
                    if (fac)
                        manifestArr.Add(Newtonsoft.Json.Linq.JObject.FromObject(new ModManifestEntry(MapRuntimeExtensions.FacilitiesManifestType, r.map + "_facilities", facRelPath)));
                    modJsonObj["Manifest"] = manifestArr;
                    File.Delete(modJsonPath);
                    File.WriteAllText(modJsonPath, modJsonObj.ToString(Newtonsoft.Json.Formatting.Indented) + "\n");
                    r.files.Add("mod.json");
                }
                else if (isPackage && fac != hadFacEntry)
                {
                    Debug.LogWarning($"UCU Map Kit: facilities/{r.map}.json presence changed in package {Path.GetFileName(packRoot)}. Rebuild the MapPackage to update its mod.json UcpFacilityMap entry.");
                }

                Done(r, step, $"{layouts} layouts, {features} features, {extras} extras" + (fac ? ", facilities" : "") + " (bundle untouched)");
                Debug.Log($"UCU Map Kit: Send Encounter & Data updated {r.files.Count} file(s) in {targetModDir} without rebuilding the bundle.");
            }
            catch (Exception e)
            {
                r.failedStep = step;
                r.error = e.Message;
                Debug.LogError($"UCU Map Kit: Send Encounter & Data stopped at step {step}: {e.Message}");
            }
            return r;
        }

        public static BuildModResult Build()
        {
            var r = new BuildModResult();
            string step = null;
            try
            {
                step = "1/6 Map id";
                var scene = SceneManager.GetActiveScene();
                if (string.IsNullOrEmpty(scene.path))
                    throw new InvalidOperationException("The open scene has never been saved. Save the map scene first.");
                // The bundle is built from the scene file, the map data from the open scene: they must be the same.
                if (scene.isDirty)
                    throw new InvalidOperationException("The scene has unsaved changes. Save it first, so the bundle and the map data come from the same scene.");
                r.map = scene.name;
                var scenePath = scene.path;
                if (r.map.Contains(" "))
                    throw new InvalidOperationException($"Map id [{r.map}] contains a space. Rename the scene file.");
                // HBS marks every manifest entry whose id contains "template" as a template and never loads it
                // (VersionManifestEntry.cs:152, LoadRequest.TryCreateAndAddLoadRequest).
                if (r.map.IndexOf("template", StringComparison.OrdinalIgnoreCase) >= 0)
                    throw new InvalidOperationException($"Map id [{r.map}] contains \"template\": the game skips any file whose id contains it, so the map would not load. Rename the scene file.");
                r.outputDir = Path.Combine(Path.GetDirectoryName(Application.dataPath), "MapKitOutput", r.map);
                Done(r, step, r.map);

                // A scene an interrupted Build Mod left stripped is put back before Map Check reads it: the stripped scene has no SplatMapInfo and
                // fails Map Check.
                var legacyBackup = Path.Combine(Path.GetDirectoryName(Application.dataPath), "MapKitOutput", r.map + ".scene-backup");
                bool reloaded = false;
                if (File.Exists(legacyBackup) && !File.Exists(legacyBackup + ".path")) { Restore(legacyBackup, scenePath); reloaded = true; }
                if (RestoreInterruptedBuilds() > 0) reloaded = true;
                if (reloaded) scene = SceneManager.GetActiveScene();

                step = "2/6 Check and export";
                // Map Check (UCU Map Kit/Map Check) first: its errors stop the build, its warnings are listed and pass.
                var check = MapCheck.Run();
                var errors = check.Where(e => e.severity == MapCheckSeverity.Error).ToList();
                if (errors.Count > 0)
                    throw new InvalidOperationException($"Map Check found {errors.Count} error(s); open UCU Map Kit/Map Check to fix them. {string.Join(" ", errors.Select(e => e.ToString()))}");
                foreach (var w in check.Where(e => e.severity == MapCheckSeverity.Warning))
                    Debug.LogWarning($"UCU Map Kit: Build Mod: Map Check {w}");
                // The folder is the kit's own output; it is replaced whole, so no file is written through an old link.
                if (Directory.Exists(r.outputDir))
                    Directory.Delete(r.outputDir, true);
                var export = MapExport.Export(validate: true);
                if (export.validation.Count > 0)
                    throw new InvalidOperationException($"{export.validation.Count} validation error(s): {string.Join("; ", export.validation)}");
                var dataDir = Path.Combine(r.outputDir, "data");
                Directory.CreateDirectory(dataDir);
                foreach (var f in export.files)
                    File.Move(Path.Combine(export.outputDir, f), Path.Combine(dataDir, f));
                var rows = ReadRows(scene);
                Done(r, step, $"Map Check 0 errors, {check.Count} warnings; {export.files.Count} files, {rows.layers.Length} layers");

                step = "3/6 Icon";
                var icon = $"{r.map}_icon.png";
                var preview = MapSettings.PreviewPath(scene);
                if (preview != null && File.Exists(preview))
                    Done(r, step, $"{IconWidth}x{IconHeight} from the Map tab's preview picture {preview} ({IconFromPicture(preview, Path.Combine(dataDir, icon))})");
                else
                {
                    RenderIcon(scenePath, Path.Combine(dataDir, icon));
                    Done(r, step, $"{IconWidth}x{IconHeight}, rendered from above (no preview picture)");
                }

                step = "4/6 Bundle";
                var bundleDir = Path.Combine(r.outputDir, "bundle");
                Directory.CreateDirectory(bundleDir);
                var bundleFile = r.map.ToLowerInvariant();
                int stripped = BuildBundleWithoutDesignMasks(scenePath, r.map, bundleDir, out var hydrationManifest);
                if (!File.Exists(Path.Combine(bundleDir, bundleFile)))
                    throw new InvalidOperationException("BuildPipeline.BuildAssetBundles built no bundle; the Console lines above it say why.");
                var moods = Moods.MapMoods(scenePath);
                var moodBundle = Moods.BundleName(r.map);
                if (moods.Length > 0 && !File.Exists(Path.Combine(bundleDir, moodBundle)))
                    throw new InvalidOperationException($"BuildPipeline.BuildAssetBundles built no mood bundle {moodBundle}; the Console lines above it say why.");
                if (hydrationManifest != null && hydrationManifest.HasEntries)
                    File.WriteAllText(Path.Combine(r.outputDir, MapHydrationBuild.ManifestFile), JsonUtility.ToJson(hydrationManifest, true));
                var hydrationNote = hydrationManifest != null && hydrationManifest.HasEntries
                    ? $"; hydrated {hydrationManifest.shaders.Length} shaders, {hydrationManifest.textures.Length} textures, {hydrationManifest.meshes.Length} meshes"
                    : "";
                Done(r, step, $"bundle/{bundleFile} ({stripped} SplatMapInfo removed from the bundled scene{hydrationNote})" + (moods.Length > 0 ? $"; bundle/{moodBundle} ({moods.Length} moods)" : ""));

                step = "5/6 " + MapFile;
                File.WriteAllText(Path.Combine(r.outputDir, MapFile), JsonUtility.ToJson(rows, true));
                var registry = Moods.WriteRegistry(r.outputDir, scenePath, r.map);
                Done(r, step, $"{rows.id}, {rows.biome}, {rows.layers.Length} layers" + (registry != null ? $"; {Moods.RegistryFile}, {moods.Length} moods" : ""));

                step = "6/6 mod.json";
                var entries = new List<ModManifestEntry> { new ModManifestEntry("AssetBundle", r.map, "bundle/" + bundleFile) };
                if (moods.Length > 0)
                    entries.Add(new ModManifestEntry("AssetBundle", moodBundle, "bundle/" + moodBundle));
                foreach (var f in export.files.Where(f => f.EndsWith("_TerrainData.bin")))
                    entries.Add(new ModManifestEntry("TerrainData", Path.GetFileNameWithoutExtension(f), "data/" + f));
                foreach (var f in export.files.Where(f => f.EndsWith("_LayerData.bin")))
                    entries.Add(new ModManifestEntry("LayerData", Path.GetFileNameWithoutExtension(f), "data/" + f));
                entries.Add(new ModManifestEntry("Sprite", Path.GetFileNameWithoutExtension(icon), "data/" + icon));
                // The kit's contracts (ContractWriter.cs), under the type ModTek and retail-shaped mods use for contract files.
                foreach (var f in export.files.Where(f => f.EndsWith(".json")))
                    entries.Add(new ModManifestEntry(ContractWriter.ManifestType, Path.GetFileNameWithoutExtension(f), "data/" + f));
                var activeScene = SceneManager.GetActiveScene();
                var mod = new ModJson
                {
                    Name = r.map,
                    Description = $"UCU Map Kit map \"{rows.displayName}\". Needs the {LoaderMod} mod.",
                    DependsOn = new[] { LoaderMod },
                    Manifest = entries.ToArray(),
                    MapKitLoaderVersion = ReleaseZip.KitLoaderVersion(),
                };
                foreach (var addOn in AddOnSteps) addOn(r.outputDir, mod);
                // Fallback when no add-on (such as UCP-Maps' MapKitFacilities) already copied and registered facilities/<map>.json.
                string facPath = "facilities/" + r.map + ".json";
                bool alreadyRegisteredFac = mod.Manifest != null && mod.Manifest.Any(e =>
                    e != null && string.Equals(e.Type, MapRuntimeExtensions.FacilitiesManifestType, StringComparison.OrdinalIgnoreCase) &&
                    string.Equals((e.Path ?? "").Replace('\\', '/'), facPath, StringComparison.OrdinalIgnoreCase));
                bool copiedFacilities = alreadyRegisteredFac;
                if (!alreadyRegisteredFac && MapRuntimeExtensions.CopyFacilitiesTo(activeScene, r.outputDir))
                {
                    copiedFacilities = true;
                    var updated = (mod.Manifest ?? Array.Empty<ModManifestEntry>()).ToList();
                    updated.Add(new ModManifestEntry(MapRuntimeExtensions.FacilitiesManifestType, r.map + "_facilities", facPath));
                    mod.Manifest = updated.ToArray();
                }
                File.WriteAllText(Path.Combine(r.outputDir, "mod.json"), JsonUtility.ToJson(mod, true));
                int layouts = MissionLayouts.CopyTo(activeScene, r.outputDir);
                int features = MapFeatures.WriteTo(activeScene, r.outputDir);
                int extras = MapRuntimeExtensions.WriteTo(activeScene, r.outputDir);
                Done(r, step, $"{mod.Manifest.Length} manifest entries" + (layouts > 0 ? $"; {layouts} mission layouts" : "") + (features > 0 ? $"; {features} map features" : "") + (extras > 0 ? $"; {extras} scene extras" : "") + (copiedFacilities ? "; facilities" : ""));

                r.files = Directory.GetFiles(r.outputDir, "*", SearchOption.AllDirectories)
                    .Select(p => p.Substring(r.outputDir.Length + 1).Replace('\\', '/')).OrderBy(p => p, StringComparer.Ordinal).ToList();
                Debug.Log($"UCU Map Kit: Build Mod wrote {r.files.Count} files to {r.outputDir}. Copy that folder into <UCU>/Mods/, with {LoaderMod}; or make a release zip that holds both (Map Kit window, Build tab).");
            }
            catch (Exception e)
            {
                r.failedStep = step;
                r.error = e.Message;
                Debug.LogError($"UCU Map Kit: Build Mod stopped at step {step}: {e.Message}");
            }
            return r;
        }

        static void Done(BuildModResult r, string step, string detail)
        {
            r.steps.Add($"{step}: {detail}");
            Debug.Log($"UCU Map Kit: Build Mod step {step}: done ({detail})");
        }

        // The bundle leaves out the SplatMapInfo design masks. They are editor-only
        // design data (read by MapMetaDataExporter and TerrainRayCastHitTester), no retail scene carries
        // them, and seven blank 2048 RGB24 masks add ~88 MB to an uncompressed bundle. The map data was exported at step 2 from the scene with its masks, so it is unchanged.
        // The scene file is copied aside, the component is removed and saved only for the build, and the original bytes
        // are put back in finally: the bundled scene keeps its path and name, and the modder's scene is untouched.
        // When the Editor dies during the build (killed, crashed), finally never runs and the stripped scene stays on disk.
        // The backup and a .path file beside it then restore the scene on the next
        // Editor load, and before the next Build Mod takes a new backup, so a second run never backs up the stripped scene.
        static readonly HashSet<string> NonBundleableExtensions = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            ".cs", ".dll", ".asmdef", ".asmref", ".hlsl", ".cginc", ".glslinc",
            ".shadergraph", ".shadersubgraph", ".compute", ".meta", ".rsp", ".md",
        };

        // Shared scene backup/strip/hydrate/restore driver used by both single-map Build Mod and multi-map MapPackage so
        // crash recovery, KitShaderVariantStripper keyword discovery, and MapHydrationBuild stay on one code path.
        static int RunWithStrippedScenes(
            string buildId, string[] maps, string[] scenePaths, string bundleDir,
            Func<MapHydrationBuild.HydrationScope, MapKitHydrationFile, AssetBundleBuild[]> prepareBuilds,
            Action<string, Scene> beforeStrip = null)
        {
            RestoreInterruptedBuilds();
            var root = Path.GetDirectoryName(Application.dataPath);
            var activeBefore = SceneManager.GetActiveScene().path;
            var backups = new List<(string scenePath, string full, string backup)>();
            int removed = 0;

            try
            {
                for (int i = 0; i < maps.Length; i++)
                {
                    var sp = scenePaths[i];
                    var full = Path.Combine(root, sp.Replace('/', Path.DirectorySeparatorChar));
                    var backup = Path.Combine(root, "MapKitOutput", maps[i] + ".scene-backup");
                    // A backup still here with no .path (legacy kit) holds the intact scene; restore it before taking a new backup.
                    if (File.Exists(backup)) Restore(backup, sp);
                    // .path first, then the backup under a temporary name moved into place: a kill at any point leaves either no backup or
                    // a complete one that names its scene.
                    File.WriteAllText(backup + ".path", sp);
                    File.Delete(backup + ".tmp"); File.Copy(full, backup + ".tmp"); // delete, then copy: never write through a hard link
                    File.Move(backup + ".tmp", backup);
                    backups.Add((sp, full, backup));

                    var scene = EditorSceneManager.OpenScene(sp, OpenSceneMode.Single);
                    beforeStrip?.Invoke(maps[i], scene);
                    foreach (var splat in UnityEngine.Object.FindObjectsByType<SplatMapInfo>(FindObjectsInactive.Include))
                    {
                        UnityEngine.Object.DestroyImmediate(splat);
                        removed++;
                    }
                    // The game has no MapFeature / FacilityNodeVisual / RuntimePrefabProp script, so markers left in the scene would load as missing ones.
                    foreach (var feature in UnityEngine.Object.FindObjectsByType<MapFeature>(FindObjectsInactive.Include))
                        UnityEngine.Object.DestroyImmediate(feature);
                    MapRuntimeExtensions.StripEditorComponents();
                    EditorSceneManager.SaveScene(scene);
                }

                // Collect every root asset (scenes + their moods) and record VFX material keywords BEFORE shader stubbing.
                var allRoots = new List<string>(scenePaths);
                for (int i = 0; i < maps.Length; i++)
                    allRoots.AddRange(Moods.MapMoods(scenePaths[i]));
                var matsBeforeStrip = AssetDatabase.GetDependencies(allRoots.ToArray(), true)
                    .Where(p => p.EndsWith(".mat", StringComparison.OrdinalIgnoreCase)).Select(AssetDatabase.LoadAssetAtPath<Material>);
                KitShaderVariantStripper.BundleMaterialKeywords = KitShaderVariantStripper.MaterialOnlyKeywordsIn(matsBeforeStrip);
                Debug.Log($"[KitVariants] {buildId}: bundle materials enable [{string.Join(", ", KitShaderVariantStripper.BundleMaterialKeywords.OrderBy(k => k))}] of the material-only VFX keywords");

                // Options 3, 4a, 4b: replace unmodified retail shaders, textures, and static meshes with tiny stubs before
                // BuildAssetBundles; the scope restores every modified referrer byte-for-byte on exit before scene backups restore.
                using (var scope = MapHydrationBuild.Prepare(allRoots.ToArray(), buildId, out var hydrationManifest))
                {
                    var builds = prepareBuilds(scope, hydrationManifest);
                    Directory.CreateDirectory(bundleDir);
                    // LZ4 chunk-based compression: Unity streams 128 KiB chunks on demand through AssetBundle.LoadFromFile(Async)
                    // (same format as UCU's own shaders bundle), shrinking a ~500 MiB map bundle by ~42% on disk with no loader change.
                    if (BuildPipeline.BuildAssetBundles(bundleDir, builds, BuildAssetBundleOptions.ChunkBasedCompression, BuildTarget.StandaloneWindows64) == null)
                        throw new InvalidOperationException($"BuildPipeline.BuildAssetBundles returned no manifest for {buildId}; the Console lines above it say why.");
                }
            }
            finally
            {
                KitShaderVariantStripper.BundleMaterialKeywords = null;
                foreach (var b in backups)
                {
                    if (File.Exists(b.backup))
                    {
                        RestoreFileAtomic(b.backup, b.full);
                        File.Delete(b.backup); File.Delete(b.backup + ".path");
                        AssetDatabase.ImportAsset(b.scenePath, ImportAssetOptions.ForceSynchronousImport);
                    }
                }
                if (!string.IsNullOrEmpty(activeBefore) && File.Exists(Path.Combine(root, activeBefore.Replace('/', Path.DirectorySeparatorChar))))
                    EditorSceneManager.OpenScene(activeBefore, OpenSceneMode.Single);
            }
            return removed;
        }

        static int BuildBundleWithoutDesignMasks(string scenePath, string map, string bundleDir, out MapKitHydrationFile hydrationManifest)
        {
            MapKitHydrationFile captured = null;
            int removed = RunWithStrippedScenes(map, new[] { map }, new[] { scenePath }, bundleDir, (scope, manifest) =>
            {
                captured = manifest;
                return BundleBuilds(scenePath, map);
            });
            hydrationManifest = captured;
            return removed;
        }

        /// <summary>Option 2: builds all scenes of a multi-map MapPackage in one BuildAssetBundles call so non-scene assets
        /// shared by two or more maps land once in a dedicated <c>&lt;pack&gt;_shared</c> bundle (with Options 1, 3, 4a, 4b applied).</summary>
        internal static void BuildPackBundles(
            string packName, string[] maps, string[] scenePaths, string bundleDir,
            out string sharedBundleName, out Dictionary<string, MapKitHydrationFile> hydrationByMap, out Dictionary<string, string> moodBundleByMap,
            out Dictionary<string, SceneExtrasFile> extrasByMap)
        {
            string sharedOut = null;
            var perMapHydration = new Dictionary<string, MapKitHydrationFile>(StringComparer.OrdinalIgnoreCase);
            var perMapMood = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            var perMapExtras = new Dictionary<string, SceneExtrasFile>(StringComparer.OrdinalIgnoreCase);

            RunWithStrippedScenes(packName, maps, scenePaths, bundleDir, (scope, packManifest) =>
            {
                var builds = new List<AssetBundleBuild>();
                var depCounts = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
                var sceneSet = new HashSet<string>(scenePaths, StringComparer.OrdinalIgnoreCase);
                var moodAssetSet = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

                for (int i = 0; i < maps.Length; i++)
                {
                    builds.Add(new AssetBundleBuild { assetBundleName = maps[i].ToLowerInvariant(), assetNames = new[] { scenePaths[i] } });
                    var mapMoods = Moods.MapMoods(scenePaths[i]);
                    var mood = Moods.Bundle(scenePaths[i], maps[i]);
                    if (mood != null)
                    {
                        builds.Add(mood.Value);
                        perMapMood[maps[i]] = mood.Value.assetBundleName;
                        foreach (var ma in mapMoods) moodAssetSet.Add(ma);
                    }

                    var mapRoots = new string[1 + mapMoods.Length];
                    mapRoots[0] = scenePaths[i];
                    Array.Copy(mapMoods, 0, mapRoots, 1, mapMoods.Length);

                    if (scope != null && packManifest != null && packManifest.HasEntries)
                    {
                        var filtered = scope.FilterForRoots(packManifest, mapRoots);
                        if (filtered != null && filtered.HasEntries)
                            perMapHydration[maps[i]] = filtered;
                    }

                    var mapDeps = new HashSet<string>(AssetDatabase.GetDependencies(mapRoots, true), StringComparer.OrdinalIgnoreCase);
                    foreach (var dep in mapDeps)
                    {
                        if (sceneSet.Contains(dep) || moodAssetSet.Contains(dep)) continue;
                        if (dep.StartsWith(MapHydrationBuild.StubRoot + "/", StringComparison.OrdinalIgnoreCase)) continue;
                        if (NonBundleableExtensions.Contains(Path.GetExtension(dep))) continue;
                        if (!dep.StartsWith("Assets/", StringComparison.OrdinalIgnoreCase) &&
                            !dep.StartsWith("Packages/com.ucu.mapkit/", StringComparison.OrdinalIgnoreCase)) continue;
                        depCounts[dep] = depCounts.TryGetValue(dep, out int c) ? c + 1 : 1;
                    }
                }

                var sharedAssets = depCounts.Where(kv => kv.Value >= 2).Select(kv => kv.Key).OrderBy(p => p, StringComparer.Ordinal).ToArray();
                if (sharedAssets.Length > 0)
                {
                    sharedOut = packName.ToLowerInvariant() + "_shared";
                    builds.Insert(0, new AssetBundleBuild { assetBundleName = sharedOut, assetNames = sharedAssets });
                }

                Debug.Log($"UCU Map Kit: MapPackage {packName}: building {maps.Length} map bundle(s)" + (sharedOut != null ? $" with shared bundle {sharedOut} ({sharedAssets.Length} shared assets)" : "") + ".");
                return builds.ToArray();
            }, (mapId, openedScene) => perMapExtras[mapId] = MapRuntimeExtensions.Collect(openedScene));

            sharedBundleName = sharedOut;
            hydrationByMap = perMapHydration;
            moodBundleByMap = perMapMood;
            extrasByMap = perMapExtras;
        }

        [InitializeOnLoadMethod]
        // An update callback, not delayCall: a backgrounded or minimized Editor never pumps delayCall,
        // so the restore would not run after a crash until focused. It runs on the first update tick.
        static void RestoreOnLoad()
        {
            EditorApplication.CallbackFunction once = null;
            once = () => { EditorApplication.update -= once; if (!BuildPipeline.isBuildingPlayer) RestoreInterruptedBuilds(); };
            EditorApplication.update += once;
        }

        /// <summary>Puts back every scene a Build Mod left stripped because the Editor died before its finally ran.</summary>
        public static int RestoreInterruptedBuilds()
        {
            int n = MapHydrationBuild.RestoreInterrupted();
            var root = Path.GetDirectoryName(Application.dataPath);
            var dir = Path.Combine(root, "MapKitOutput");
            if (!Directory.Exists(dir)) return n;
            foreach (var backup in Directory.GetFiles(dir, "*.scene-backup"))
            {
                var pathFile = backup + ".path";
                if (!File.Exists(pathFile)) { Debug.LogWarning($"UCU Map Kit: {backup} is left from an interrupted Build Mod but names no scene; copy it over the map's scene by hand."); continue; }
                Restore(backup, File.ReadAllText(pathFile).Trim());
                n++;
            }
            return n;
        }

        static void RestoreFileAtomic(string backup, string dst)
        {
            var tmp = dst + ".restore.tmp";
            File.Copy(backup, tmp, true);
            if (File.Exists(dst)) File.Replace(tmp, dst, null);
            else File.Move(tmp, dst);
        }

        static void Restore(string backup, string scenePath)
        {
            var full = Path.Combine(Path.GetDirectoryName(Application.dataPath), scenePath);
            RestoreFileAtomic(backup, full);
            File.Delete(backup); File.Delete(backup + ".path");
            AssetDatabase.ImportAsset(scenePath, ImportAssetOptions.ForceSynchronousImport);
            // The Editor may have reopened the stripped scene at launch; reload it so a later save cannot write the stripped copy back.
            if (SceneManager.GetActiveScene().path == scenePath) EditorSceneManager.OpenScene(scenePath, OpenSceneMode.Single);
            Debug.LogWarning($"UCU Map Kit: restored {scenePath} with its design masks: a Build Mod was interrupted before it could put the scene back.");
        }

        /// <summary>What step 4 builds: the scene bundle, plus the map's mood bundle when it has moods (Moods.cs). Unity refuses a
        /// scene and other assets in one bundle, so the moods have their own.</summary>
        public static AssetBundleBuild[] BundleBuilds(string scenePath, string map)
        {
            var builds = new List<AssetBundleBuild> { new AssetBundleBuild { assetBundleName = map, assetNames = new[] { scenePath } } };
            var moods = Moods.Bundle(scenePath, map);
            if (moods != null) builds.Add(moods.Value);
            return builds.ToArray();
        }

        static MapKitMapFile ReadRows(Scene scene)
        {
            var exporter = UnityEngine.Object.FindAnyObjectByType<MapMetaDataExporter>(FindObjectsInactive.Include);
            var generator = Terrain.activeTerrain.GetComponent<TerrainGenerator>();
            var parent = exporter.GetComponent<EncounterLayerParent>();
            var layers = new List<MapKitLayerRow>();
            foreach (var layer in parent.EncounterLayerList)
            {
                var type = layer.SupportedContractTypeValue;
                if (type == null || type.IsInvalidUnsetRow)
                    throw new InvalidOperationException($"Encounter layer {layer.name} has no contract type.");
                layers.Add(new MapKitLayerRow { guid = layer.encounterObjectGuid, name = layer.name, friendlyName = layer.encounterName, contractTypeId = type.ID, contractType = type.Name });
            }
            return new MapKitMapFile
            {
                id = scene.name,
                displayName = string.IsNullOrEmpty(exporter.mapName) ? scene.name : exporter.mapName,
                scenePath = scene.path,
                biome = generator.biome.biomeSkin.ToString(),
                // The map's own tag, which its kit contracts require (ContractWriter.MapTag): written to the row only, the scene is unchanged.
                tags = (exporter.mapTags == null ? new string[0] : exporter.mapTags.ToArray()).Concat(new[] { ContractWriter.MapTag(scene.name) }).Distinct().ToArray(),
                weight = exporter.weight,
                layers = layers.ToArray(),
            };
        }

        // The Map tab's preview picture as the icon: copied byte for byte when it is already 542x305, else scaled to it.
        static string IconFromPicture(string picture, string outPath)
        {
            var bytes = File.ReadAllBytes(picture);
            var src = new Texture2D(2, 2);
            try
            {
                if (!src.LoadImage(bytes))
                    throw new InvalidOperationException($"{picture} is not a PNG the kit can read.");
                if (src.width == IconWidth && src.height == IconHeight)
                {
                    File.WriteAllBytes(outPath, bytes);
                    return "copied";
                }
                var rt = RenderTexture.GetTemporary(IconWidth, IconHeight, 0, RenderTextureFormat.ARGB32, RenderTextureReadWrite.sRGB);
                var active = RenderTexture.active;
                var tex = new Texture2D(IconWidth, IconHeight, TextureFormat.RGB24, false);
                try
                {
                    Graphics.Blit(src, rt);
                    RenderTexture.active = rt;
                    tex.ReadPixels(new Rect(0, 0, IconWidth, IconHeight), 0, 0);
                    tex.Apply();
                    File.WriteAllBytes(outPath, tex.EncodeToPNG());
                }
                finally
                {
                    RenderTexture.active = active;
                    RenderTexture.ReleaseTemporary(rt);
                    UnityEngine.Object.DestroyImmediate(tex);
                }
                return $"scaled from {src.width}x{src.height}";
            }
            finally { UnityEngine.Object.DestroyImmediate(src); }
        }

        // A temporary orthographic camera straight down over the largest encounter boundary, the icon's width across it
        // (the K1d-2 icon recipe). The camera is never saved; if creating it marked the scene dirty, the scene (clean at
        // step 1) is reopened from disk.
        static void RenderIcon(string scenePath, string outPath)
        {
            var rect = UnityEngine.Object.FindObjectsByType<EncounterBoundaryRectGameLogic>(FindObjectsInactive.Include)
                .OrderByDescending(b => (long)b.width * b.height).FirstOrDefault();
            if (rect == null)
                throw new InvalidOperationException("The map has no encounter boundary (EncounterBoundaryRectGameLogic) to frame the icon.");
            var centre = rect.transform.position;
            var go = new GameObject("UCU Map Kit icon camera") { hideFlags = HideFlags.HideAndDontSave };
            var rt = new RenderTexture(IconWidth, IconHeight, 24, RenderTextureFormat.ARGB32);
            Texture2D tex = null;
            try
            {
                var cam = go.AddComponent<Camera>();
                cam.orthographic = true;
                cam.orthographicSize = rect.width / 2f * IconHeight / IconWidth;
                cam.transform.position = new Vector3(centre.x, 1500, centre.z);
                cam.transform.rotation = Quaternion.Euler(90, 0, 0);
                cam.nearClipPlane = 1;
                cam.farClipPlane = 3000;
                cam.clearFlags = CameraClearFlags.SolidColor;
                cam.backgroundColor = Color.black;
                cam.targetTexture = rt;
                cam.Render();
                RenderTexture.active = rt;
                tex = new Texture2D(IconWidth, IconHeight, TextureFormat.RGB24, false);
                tex.ReadPixels(new Rect(0, 0, IconWidth, IconHeight), 0, 0);
                tex.Apply();
                File.WriteAllBytes(outPath, tex.EncodeToPNG());
                cam.targetTexture = null;
            }
            finally
            {
                RenderTexture.active = null;
                rt.Release();
                UnityEngine.Object.DestroyImmediate(rt);
                if (tex != null)
                    UnityEngine.Object.DestroyImmediate(tex);
                UnityEngine.Object.DestroyImmediate(go);
            }
            if (SceneManager.GetActiveScene().isDirty)
                EditorSceneManager.OpenScene(scenePath, OpenSceneMode.Single);
        }
    }
}
