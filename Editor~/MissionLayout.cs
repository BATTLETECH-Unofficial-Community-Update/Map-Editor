// UCU Map Kit: mission layouts. A layout is a preset for one map: where lance spawners stand, patrol routes, trigger zones and
// the scenario modules that use them. Several presets can share one map, and changing one needs no new bundle.
// - In the project: <map scene's folder>/missionLayouts/<id>.json. Build Mod copies them to <mod>/mcData/missionLayouts.
// - In the game: MissionControl reads them (ScenarioCompiler.cs there defines the format) when a contract names the preset.
// Heights are not stored: the game takes them from the terrain.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using BattleTech;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    [Serializable]
    public class LayoutPoint
    {
        public float x, z;
        public LayoutPoint() { }
        public LayoutPoint(Vector3 p) { x = p.x; z = p.z; }
        public Vector3 World() => new Vector3(x, 0f, z);
    }

    [Serializable]
    public class LayoutSpawn
    {
        public string Id = "", LanceSpawnerGuid = "";
        public LayoutPoint Position = new LayoutPoint();
        public float Heading;
    }

    [Serializable]
    public class LayoutPatrol
    {
        public string Id = "";
        /// <summary>HBS's RouteTransitType: Circuit, PingPong or OneWay.</summary>
        public string Transit = nameof(RouteTransitType.Circuit);
        public List<LayoutPoint> Points = new List<LayoutPoint>();
    }

    [Serializable]
    public class LayoutZone
    {
        public string Id = "";
        public LayoutPoint Position = new LayoutPoint();
        public float Radius = 72f;
        public bool Visible;
    }

    [Serializable]
    public class MissionLayout
    {
        public const int CurrentVersion = 1;
        public int Version = CurrentVersion;
        public string Map = "", Id = "standard", Name = "";
        public List<LayoutSpawn> Spawns = new List<LayoutSpawn>();
        public List<LayoutPatrol> Patrols = new List<LayoutPatrol>();
        public List<LayoutZone> Zones = new List<LayoutZone>();
        /// <summary>The Modules array as text: each module has parameters of its own, which Unity's Undo can only keep as a string.</summary>
        [JsonIgnore] public string modulesText = "[]";
        public JArray Modules { get => JArray.Parse(modulesText); set => modulesText = value.ToString(); }
    }

    public static class MissionLayouts
    {
        public const string FolderName = "missionLayouts";
        // Unity imports no folder whose name ends in ~, and Files, which Map Check and Build Mod use, does not look in subfolders.
        public const string BackupFolder = "backups~";
        public const int BackupsKept = 10;
        public const string CheckLayout = "mission-layout";
        static readonly JsonSerializerSettings Settings = new JsonSerializerSettings { MissingMemberHandling = MissingMemberHandling.Error };
        static readonly Regex Reference = new Regex(@"^@(\w+)/(.+)$");
        static readonly Regex FileSafeId = new Regex(@"^[A-Za-z0-9_-]+$");

        public static string Folder(Scene scene) => Folder(scene.path);
        static string Folder(string scenePath) => Path.GetDirectoryName(scenePath).Replace('\\', '/') + "/" + FolderName;
        public static string FileOf(string scenePath, MissionLayout layout) => $"{Folder(scenePath)}/{layout.Id}.json";

        public static string[] Files(Scene scene) =>
            string.IsNullOrEmpty(scene.path) || !Directory.Exists(Folder(scene)) ? new string[0] : Directory.GetFiles(Folder(scene), "*.json").OrderBy(f => f, StringComparer.Ordinal).ToArray();

        public static MissionLayout Read(string file)
        {
            var layout = JsonConvert.DeserializeObject<MissionLayout>(File.ReadAllText(file), Settings) ?? throw new JsonException("The file is empty.");
            if (layout.Version != MissionLayout.CurrentVersion) throw new JsonException($"Layout version {layout.Version} is not supported; this kit writes version {MissionLayout.CurrentVersion}.");
            return layout;
        }

        public static string Write(Scene scene, MissionLayout layout)
        {
            layout.Map = scene.name;
            Directory.CreateDirectory(Folder(scene));
            var file = FileOf(scene.path, layout);
            var text = Text(layout);
            if (File.Exists(file) && File.ReadAllText(file) != text) Backup(file);
            File.WriteAllText(file, text);
            return file;
        }

        static void Backup(string file)
        {
            var folder = $"{Path.GetDirectoryName(file)}/{BackupFolder}";
            var id = Path.GetFileNameWithoutExtension(file);
            Directory.CreateDirectory(folder);
            File.Copy(file, $"{folder}/{id}.{DateTime.Now:yyyyMMdd-HHmmss-fff}.json");
            foreach (var old in Directory.GetFiles(folder, id + ".*.json").OrderByDescending(f => f, StringComparer.Ordinal).Skip(BackupsKept)) File.Delete(old);
        }

        static string Text(MissionLayout layout) => JsonConvert.SerializeObject(layout, Formatting.Indented) + "\n";

        /// <summary>True when the file the layout would be saved to already says the same.</summary>
        public static bool IsSaved(string scenePath, MissionLayout layout)
        {
            var file = FileOf(scenePath, layout);
            try { return File.Exists(file) && Text(Read(file)) == Text(layout); }
            catch (JsonException) { return false; } // either side has modules or other text that is not valid JSON yet
        }

        /// <summary>What would make MissionControl refuse the layout, as sentences.</summary>
        public static List<string> Problems(Scene scene, MissionLayout layout)
        {
            var problems = new List<string>();
            if (layout.Map != scene.name) problems.Add($"it is for map \"{layout.Map}\", not \"{scene.name}\". Open it in Mission Layouts and save it.");
            if (!FileSafeId.IsMatch(layout.Id ?? "")) problems.Add("its id needs letters, numbers, - or _ only.");

            var ids = new HashSet<string>();
            void Add(string kind, string id)
            {
                if (string.IsNullOrWhiteSpace(id)) problems.Add($"one of its {kind} has no id.");
                else if (!ids.Add($"{kind}/{id}")) problems.Add($"two of its {kind} are called \"{id}\".");
            }
            var spawners = UnityEngine.Object.FindObjectsByType<LanceSpawnerGameLogic>(FindObjectsInactive.Include).ToLookup(l => l.encounterObjectGuid);
            foreach (var s in layout.Spawns)
            {
                Add("spawns", s.Id);
                if (!spawners.Contains(s.LanceSpawnerGuid)) problems.Add($"spawn \"{s.Id}\" names a lance spawner the map does not have. Pick one.");
            }
            var layers = layout.Spawns.SelectMany(s => spawners[s.LanceSpawnerGuid]).Select(l => l.GetComponentInParent<EncounterLayerData>(true)).Where(l => l != null).Distinct().ToArray();
            if (layers.Length > 1) problems.Add($"its spawns are on {layers.Length} encounter layers ({string.Join(", ", layers.Select(l => l.name))}). A contract uses one layer, so make a layout for each.");
            foreach (var p in layout.Patrols)
            {
                Add("patrols", p.Id);
                if (p.Points.Count < 2) problems.Add($"patrol \"{p.Id}\" needs at least two points.");
            }
            foreach (var z in layout.Zones)
            {
                Add("zones", z.Id);
                if (!(z.Radius > 0f)) problems.Add($"zone \"{z.Id}\" needs a radius above 0.");
            }

            try
            {
                foreach (var text in layout.Modules.DescendantsAndSelf().OfType<JValue>().Where(v => v.Type == JTokenType.String).Select(v => (string)v))
                {
                    var m = Reference.Match(text);
                    if (m.Success && m.Groups[1].Value != "self" && !ids.Contains($"{m.Groups[1].Value}/{m.Groups[2].Value}")) problems.Add($"its modules refer to {text}, which the layout does not have.");
                }
            }
            catch (JsonException e) { problems.Add("its modules are not a JSON array: " + e.Message); }
            return problems;
        }

        public static void AddCheckEntries(Scene scene, List<MapCheckEntry> entries)
        {
            ModuleCatalogue modules = null;
            foreach (var file in Files(scene))
            {
                var asset = UnityEditor.AssetDatabase.LoadMainAssetAtPath(file);
                MapCheckEntry Entry(MapCheckSeverity severity, string problem) => new MapCheckEntry { severity = severity, check = CheckLayout, target = asset,
                    message = $"Mission layout {Path.GetFileName(file)}: {problem}", detail = file };
                MissionLayout layout;
                try { layout = Read(file); }
                catch (JsonException e) { entries.Add(Entry(MapCheckSeverity.Error, e.Message)); continue; }
                entries.AddRange(Problems(scene, layout).Select(p => Entry(MapCheckSeverity.Error, p)));
                // Judged only when the install's module list is known (ScenarioModules.cs): MissionControl refuses these too.
                try { entries.AddRange(ScenarioModules.Problems(layout.Modules, modules = modules ?? ScenarioModules.For(TestMap.InstallFolder, refresh: true)).Select(p => Entry(MapCheckSeverity.Error, p))); }
                catch (JsonException) { } // Problems already said the modules are not an array
            }
        }

        /// <summary>Copies the map's layouts into the mod folder, where MissionControl looks for other mods' data.</summary>
        public static int CopyTo(Scene scene, string modFolder)
        {
            var files = Files(scene);
            if (files.Length == 0) return 0;
            var target = Path.Combine(modFolder, "mcData", FolderName);
            Directory.CreateDirectory(target);
            foreach (var f in files)
            {
                var dst = Path.Combine(target, Path.GetFileName(f));
                File.Delete(dst);
                File.Copy(f, dst);
            }
            return files.Length;
        }

        /// <summary>Puts the saved layout into the map's mod in a UCU install, over the one there. Returns the file it wrote.</summary>
        public static string SendTo(string install, string scenePath, MissionLayout layout)
        {
            if (!IsSaved(scenePath, layout)) throw new InvalidOperationException("Save the layout first.");
            if (string.IsNullOrEmpty(install)) throw new InvalidOperationException("Set the UCU install folder in the Map Kit window's Build tab first.");
            var map = Path.GetFileNameWithoutExtension(scenePath);
            var mods = Path.Combine(install, "Mods");
            var folder = File.Exists(Path.Combine(mods, map, BuildMod.MapFile)) ? Path.Combine(mods, map, "mcData", FolderName)
                : !Directory.Exists(mods) ? null
                : Directory.GetDirectories(mods).Where(mod => File.Exists(Path.Combine(mod, MapPackage.MapsFolder, map, BuildMod.MapFile))).Select(mod => Path.Combine(mod, "mcData", FolderName, map)).FirstOrDefault();
            if (folder == null) throw new InvalidOperationException($"{map} is not installed in {mods}. Use Test Map in UCU, or Build Mod and copy its folder there.");
            var target = Path.Combine(folder, layout.Id + ".json");
            Directory.CreateDirectory(folder);
            File.Delete(target); // delete, then copy: never write through a link
            File.Copy(FileOf(scenePath, layout), target);
            return target;
        }
    }
}
