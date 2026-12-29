// UCU Map Kit: several built maps in one mod. Takes the folders Build Mod made in <project>/MapKitOutput and writes
// MapKitOutput/<package>/: each map in maps/<map id>/, where MapKitLoader looks for it, one mod.json that lists the files of all of
// them, and their mission layouts in mcData/missionLayouts/<map id>/, because MissionControl reads only the mod's own mcData folder.
// Their map features go to combatAiFeatures/<map id>.json for the same reason: UCP-CombatAI reads only the mod's own folder.
//
// Option 2 (shared pack bundle): when every selected map's scene exists in the active project, MapPackage rebuilds all selected
// map bundles together in one BuildAssetBundles pass so assets shared by >=2 maps live once in bundle/<package>_shared,
// builds into a staging folder before swapping into place, and writes per-map filtered mapkit-hydration.json files.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using Newtonsoft.Json.Linq;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    public static class MapPackage
    {
        public const string MapsFolder = "maps";

        static string ProjectRoot => Path.GetDirectoryName(Application.dataPath);
        static string Output => Path.Combine(ProjectRoot, "MapKitOutput");

        /// <summary>The ids of the maps Build Mod has built in this project.</summary>
        public static string[] BuiltMaps() => !Directory.Exists(Output) ? new string[0] : Directory.GetDirectories(Output)
            .Where(d => File.Exists(Path.Combine(d, BuildMod.MapFile)) && File.Exists(Path.Combine(d, "mod.json"))).Select(Path.GetFileName).OrderBy(m => m, StringComparer.Ordinal).ToArray();

        /// <summary>Bundles the maps, as Build Mod last built them, and returns the package's folder. It replaces an earlier package of that name.</summary>
        public static string Build(string name, IReadOnlyCollection<string> maps)
        {
            if (!Regex.IsMatch(name ?? "", "^[A-Za-z0-9_-]+$")) throw new InvalidOperationException("The package name needs letters, numbers, - or _ only.");
            if (maps.Count < 2) throw new InvalidOperationException("Choose at least two maps. Each one needs Build Mod first.");
            var target = Path.Combine(Output, name);
            if (Directory.Exists(target) && !Directory.Exists(Path.Combine(target, MapsFolder))) throw new InvalidOperationException($"{target} is there already and is not a package. Choose another name.");
            var mapList = maps.ToArray();
            var built = mapList.ToDictionary(m => m, m => JObject.Parse(File.ReadAllText(Path.Combine(Output, m, "mod.json"))));
            var old = built.Where(b => (int?)b.Value[nameof(ModJson.MapKitUnity)] != new ModJson().MapKitUnity).Select(b => b.Key).ToArray();
            if (old.Length > 0) throw new InvalidOperationException($"Built with an older kit: {string.Join(", ", old)}. Run Build Mod on it again.");

            // Check whether every map's scene exists in this project so we can build a deduplicated shared pack bundle (Option 2).
            var scenePaths = new string[mapList.Length];
            bool canDeduplicate = true;
            for (int i = 0; i < mapList.Length; i++)
            {
                var mapJsonPath = Path.Combine(Output, mapList[i], BuildMod.MapFile);
                var mapJson = JObject.Parse(File.ReadAllText(mapJsonPath));
                var sp = (string)mapJson["scenePath"];
                if (string.IsNullOrEmpty(sp) || !File.Exists(Path.Combine(ProjectRoot, sp.Replace('/', Path.DirectorySeparatorChar))))
                {
                    canDeduplicate = false;
                    break;
                }
                scenePaths[i] = sp;
            }

            if (canDeduplicate)
            {
                // BuildPackBundles opens each map scene with OpenSceneMode.Single; refuse if ANY open scene has unsaved edits.
                for (int s = 0; s < EditorSceneManager.sceneCount; s++)
                {
                    var open = EditorSceneManager.GetSceneAt(s);
                    if (open.isDirty)
                        throw new InvalidOperationException($"Open scene {(string.IsNullOrEmpty(open.path) ? open.name : open.path)} has unsaved changes. Save it before building a map package.");
                }
            }

            // Build into a staging folder so a failed build never destroys the previous good package.
            var staging = target + ".staging";
            if (Directory.Exists(staging)) Directory.Delete(staging, true);
            try
            {
                string sharedBundleName = null;
                Dictionary<string, MapKitHydrationFile> hydrationByMap = null;
                Dictionary<string, string> moodBundleByMap = null;
                Dictionary<string, SceneExtrasFile> extrasByMap = null;
                if (canDeduplicate)
                    BuildMod.BuildPackBundles(name, mapList, scenePaths, Path.Combine(staging, "bundle"), out sharedBundleName, out hydrationByMap, out moodBundleByMap, out extrasByMap);

                var entries = new List<ModManifestEntry>();
                if (!string.IsNullOrEmpty(sharedBundleName))
                    entries.Add(new ModManifestEntry("AssetBundle", sharedBundleName, "bundle/" + sharedBundleName));

                for (int i = 0; i < mapList.Length; i++)
                {
                    var map = mapList[i];
                    var folder = Path.Combine(staging, MapsFolder, map);
                    TestMap.CopyFolder(Path.Combine(Output, map), folder);
                    File.Delete(Path.Combine(folder, "mod.json"));
                    if (canDeduplicate)
                    {
                        var oldBundleDir = Path.Combine(folder, "bundle");
                        if (Directory.Exists(oldBundleDir)) Directory.Delete(oldBundleDir, true);

                        var mapFile = Path.Combine(folder, BuildMod.MapFile);
                        var row = JObject.Parse(File.ReadAllText(mapFile));
                        if (!string.IsNullOrEmpty(sharedBundleName))
                            row["sharedBundle"] = sharedBundleName;
                        else
                            row.Remove("sharedBundle");
                        File.WriteAllText(mapFile, row.ToString(Newtonsoft.Json.Formatting.Indented));

                        // Write per-map filtered hydration manifest, or remove any stale copy copied from MapKitOutput/<map>.
                        var hydPath = Path.Combine(folder, MapHydrationBuild.ManifestFile);
                        if (hydrationByMap != null && hydrationByMap.TryGetValue(map, out var mapHyd) && mapHyd != null && mapHyd.HasEntries)
                            File.WriteAllText(hydPath, JsonUtility.ToJson(mapHyd, true));
                        else if (File.Exists(hydPath))
                            File.Delete(hydPath);

                        // Refresh mapkit-moods.json from current scene moods (pointed at pack-root ../../bundle/) or delete stale copy.
                        var moodsFile = Path.Combine(folder, Moods.RegistryFile);
                        if (moodBundleByMap != null && moodBundleByMap.TryGetValue(map, out var moodBundle))
                        {
                            Moods.WriteRegistry(folder, scenePaths[i], map);
                            var moodJson = JObject.Parse(File.ReadAllText(moodsFile));
                            if (moodJson["moods"] is JArray arr)
                            {
                                foreach (JObject m in arr)
                                    m["bundlePath"] = "../../bundle/" + moodBundle;
                                File.WriteAllText(moodsFile, moodJson.ToString(Newtonsoft.Json.Formatting.Indented));
                            }
                        }
                        else if (File.Exists(moodsFile))
                        {
                            File.Delete(moodsFile);
                        }

                        // Derive AssetBundle manifest entries from the bundles just built (never stale single-map manifests).
                        entries.Add(new ModManifestEntry("AssetBundle", map, "bundle/" + map.ToLowerInvariant()));
                        if (moodBundleByMap != null && moodBundleByMap.TryGetValue(map, out var builtMood))
                            entries.Add(new ModManifestEntry("AssetBundle", builtMood, "bundle/" + builtMood));

                        // Refresh mapkit-scene-extras.json and facilities/<map>.json from the current scene.
                        MapRuntimeExtensions.WriteDataTo(extrasByMap != null && extrasByMap.TryGetValue(map, out var ex) ? ex : null, folder);
                        bool hasFacNow = MapRuntimeExtensions.CopyFacilitiesTo(scenePaths[i], map, folder);
                        if (hasFacNow)
                            entries.Add(new ModManifestEntry(MapRuntimeExtensions.FacilitiesManifestType, map + "_facilities", $"{MapsFolder}/{map}/facilities/{map}.json"));
                    }

                    var layouts = Path.Combine(folder, "mcData", MissionLayouts.FolderName);
                    if (Directory.Exists(layouts))
                    {
                        var shared = Path.Combine(staging, "mcData", MissionLayouts.FolderName);
                        Directory.CreateDirectory(shared);
                        Directory.Move(layouts, Path.Combine(shared, map));
                        Directory.Delete(Path.Combine(folder, "mcData"), true);
                    }
                    var features = Path.Combine(folder, MapFeatures.FolderName);
                    if (Directory.Exists(features))
                    {
                        Directory.CreateDirectory(Path.Combine(staging, MapFeatures.FolderName));
                        File.Move(Path.Combine(features, map + ".json"), Path.Combine(staging, MapFeatures.FolderName, map + ".json"));
                        Directory.Delete(features);
                    }
                    foreach (var e in built[map]["Manifest"])
                    {
                        var type = (string)e["Type"];
                        if (canDeduplicate && (type == "AssetBundle" || type == MapRuntimeExtensions.FacilitiesManifestType)) continue;
                        entries.Add(new ModManifestEntry(type, (string)e["Id"], $"{MapsFolder}/{map}/{(string)e["Path"]}"));
                    }
                }

                var mod = new ModJson
                {
                    Name = name,
                    Description = $"UCU Map Kit maps: {string.Join(", ", mapList)}. Needs the {BuildMod.LoaderMod} mod.",
                    DependsOn = built.Values.SelectMany(m => m["DependsOn"].Values<string>()).Distinct().ToArray(),
                    Manifest = entries.ToArray(),
                    MapKitLoaderVersion = ReleaseZip.KitLoaderVersion(),
                };
                File.WriteAllText(Path.Combine(staging, "mod.json"), JsonUtility.ToJson(mod, true));

                if (Directory.Exists(target)) Directory.Delete(target, true);
                Directory.Move(staging, target);
            }
            catch
            {
                if (Directory.Exists(staging)) Directory.Delete(staging, true);
                throw;
            }

            Debug.Log($"UCU Map Kit: {mapList.Length} maps bundled in {target}" + (Directory.Exists(Path.Combine(target, "bundle")) ? " (deduplicated pack bundles)" : "") + ". Copy that folder into <UCU>/Mods/, and take the same maps' own folders out of it.");
            return target;
        }
    }
}
