// UCU Map Kit: several built maps in one mod. Takes the folders Build Mod made in <project>/MapKitOutput and writes
// MapKitOutput/<package>/: each map in maps/<map id>/, where MapKitLoader looks for it, one mod.json that lists the files of all of
// them, and their mission layouts in mcData/missionLayouts/<map id>/, because MissionControl reads only the mod's own mcData folder.
// Their map features go to combatAiFeatures/<map id>.json for the same reason: UCP-CombatAI reads only the mod's own folder.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using Newtonsoft.Json.Linq;
using UnityEngine;

namespace UCU.MapKit
{
    public static class MapPackage
    {
        public const string MapsFolder = "maps";

        static string Output => Path.Combine(Path.GetDirectoryName(Application.dataPath), "MapKitOutput");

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
            var built = maps.ToDictionary(m => m, m => JObject.Parse(File.ReadAllText(Path.Combine(Output, m, "mod.json"))));
            var old = built.Where(b => (int?)b.Value[nameof(ModJson.MapKitUnity)] != new ModJson().MapKitUnity).Select(b => b.Key).ToArray();
            if (old.Length > 0) throw new InvalidOperationException($"Built with an older kit: {string.Join(", ", old)}. Run Build Mod on it again.");

            if (Directory.Exists(target)) Directory.Delete(target, true);
            var entries = new List<ModManifestEntry>();
            foreach (var map in maps)
            {
                var folder = Path.Combine(target, MapsFolder, map);
                TestMap.CopyFolder(Path.Combine(Output, map), folder);
                File.Delete(Path.Combine(folder, "mod.json"));
                var layouts = Path.Combine(folder, "mcData", MissionLayouts.FolderName);
                if (Directory.Exists(layouts))
                {
                    var shared = Path.Combine(target, "mcData", MissionLayouts.FolderName);
                    Directory.CreateDirectory(shared);
                    Directory.Move(layouts, Path.Combine(shared, map));
                    Directory.Delete(Path.Combine(folder, "mcData"), true);
                }
                var features = Path.Combine(folder, MapFeatures.FolderName);
                if (Directory.Exists(features))
                {
                    Directory.CreateDirectory(Path.Combine(target, MapFeatures.FolderName));
                    File.Move(Path.Combine(features, map + ".json"), Path.Combine(target, MapFeatures.FolderName, map + ".json"));
                    Directory.Delete(features);
                }
                foreach (var e in built[map]["Manifest"]) entries.Add(new ModManifestEntry((string)e["Type"], (string)e["Id"], $"{MapsFolder}/{map}/{(string)e["Path"]}"));
            }
            var mod = new ModJson
            {
                Name = name,
                Description = $"UCU Map Kit maps: {string.Join(", ", maps)}. Needs the {BuildMod.LoaderMod} mod.",
                DependsOn = built.Values.SelectMany(m => m["DependsOn"].Values<string>()).Distinct().ToArray(),
                Manifest = entries.ToArray(),
                MapKitLoaderVersion = ReleaseZip.KitLoaderVersion(),
            };
            File.WriteAllText(Path.Combine(target, "mod.json"), JsonUtility.ToJson(mod, true));
            Debug.Log($"UCU Map Kit: {maps.Count} maps bundled in {target}. Copy that folder into <UCU>/Mods/, and take the same maps' own folders out of it.");
            return target;
        }
    }
}
