// UCU Map Kit: contracts the modder defines with "New Contract…" (NewContractWindow.cs). A definition names an encounter layer
// of the open map, a name and descriptions, and what MissionControl builds for it: a mission layout of the map and scenario
// modules (the contract's "MissionControl" block; MissionControl's ScenarioModuleRunner reads it).
// - In the project: <map scene's folder>/contracts/<id>.json, beside the scene, as missionLayouts/ is.
// - Export (ContractWriter.WriteAll) writes <map>_<id>.json for each definition, from the best-fitting retail contract of the
//   layer's type (or the one the definition names) with the layer's ambushes and dialogues added as for the kit's other contracts,
//   the definition's text, the Map requirement that binds it to this map, and the MissionControl block. Build Mod packs it under
//   data/ like the kit's other contracts. A layer with a definition gets no other kit contract: the definitions replace it.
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
    public class ContractDefinition
    {
        public const int CurrentVersion = 1;
        public int Version = CurrentVersion;
        /// <summary>The file name; the contract's id is <map>_<Id>.</summary>
        public string Id = "contract1";
        /// <summary>The encounter layer's GUID (EncounterLayerData.encounterObjectGuid).</summary>
        public string Layer = "";
        /// <summary>A retail contract of the layer's type to start from, by id; empty for the best-fitting one.</summary>
        public string Base = "";
        public string Name = "", ShortDescription = "", LongDescription = "";
        [JsonProperty("MissionLayout")] public string LayoutId = "";
        /// <summary>The ScenarioModules array as text, for Undo (as MissionLayout.modulesText).</summary>
        [JsonIgnore] public string modulesText = "[]";
        [JsonProperty("ScenarioModules")] public JArray Modules { get => JArray.Parse(modulesText); set => modulesText = (value ?? new JArray()).ToString(); }
    }

    public static class ContractDefinitions
    {
        public const string FolderName = "contracts";
        public const string MissionControlKey = "MissionControl";
        public const string CheckDefinition = "contract-definition";
        static readonly JsonSerializerSettings Settings = new JsonSerializerSettings { MissingMemberHandling = MissingMemberHandling.Error };
        static readonly Regex FileSafeId = new Regex(@"^[A-Za-z0-9_-]+$");
        static readonly Regex Reference = new Regex(@"^@(\w+)/(.+)$");

        public static string Folder(Scene scene) => Path.GetDirectoryName(scene.path).Replace('\\', '/') + "/" + FolderName;
        public static string FileOf(Scene scene, ContractDefinition def) => $"{Folder(scene)}/{def.Id}.json";

        public static string[] Files(Scene scene) =>
            string.IsNullOrEmpty(scene.path) || !Directory.Exists(Folder(scene)) ? new string[0] : Directory.GetFiles(Folder(scene), "*.json").OrderBy(f => f, StringComparer.Ordinal).ToArray();

        public static ContractDefinition Read(string file)
        {
            var def = JsonConvert.DeserializeObject<ContractDefinition>(File.ReadAllText(file), Settings) ?? throw new JsonException("The file is empty.");
            if (def.Version != ContractDefinition.CurrentVersion) throw new JsonException($"Contract definition version {def.Version} is not supported; this kit writes version {ContractDefinition.CurrentVersion}.");
            return def;
        }

        static string Text(ContractDefinition def) => JsonConvert.SerializeObject(def, Formatting.Indented) + "\n";

        public static string Write(Scene scene, ContractDefinition def)
        {
            Directory.CreateDirectory(Folder(scene));
            var file = FileOf(scene, def);
            File.WriteAllText(file, Text(def));
            return file;
        }

        public static bool IsSaved(Scene scene, ContractDefinition def)
        {
            var file = FileOf(scene, def);
            try { return File.Exists(file) && Text(Read(file)) == Text(def); }
            catch (JsonException) { return false; }
        }

        /// <summary>Every definition beside the scene; one that does not read is a problem.</summary>
        public static List<ContractDefinition> ReadAll(Scene scene, List<string> problems)
        {
            var defs = new List<ContractDefinition>();
            foreach (var file in Files(scene))
                try { defs.Add(Read(file)); }
                catch (JsonException e) { problems.Add($"Contract definition {Path.GetFileName(file)}: {e.Message}"); }
            return defs;
        }

        public static EncounterLayerData LayerOf(EncounterLayerParent parent, ContractDefinition def) =>
            parent == null ? null : EncounterEdit.Layers(parent).FirstOrDefault(l => l.encounterObjectGuid == def.Layer);

        /// <summary>The contract's "MissionControl" block, or null when the definition names no layout and no module.</summary>
        public static JObject MissionControlBlock(ContractDefinition def)
        {
            var modules = def.Modules;
            if (string.IsNullOrEmpty(def.LayoutId) && modules.Count == 0) return null;
            var block = new JObject();
            if (!string.IsNullOrEmpty(def.LayoutId)) block["MissionLayout"] = def.LayoutId;
            if (modules.Count > 0) block["ScenarioModules"] = modules;
            return block;
        }

        /// <summary>The map's saved layout with this id, or null.</summary>
        public static MissionLayout LayoutOf(Scene scene, string id)
        {
            var file = MissionLayouts.Files(scene).FirstOrDefault(f => Path.GetFileNameWithoutExtension(f) == id);
            try { return file == null ? null : MissionLayouts.Read(file); }
            catch (JsonException) { return null; }
        }

        /// <summary>What would stop the contract from being written, or MissionControl from building it, as sentences.</summary>
        public static List<string> Problems(Scene scene, EncounterLayerParent parent, ContractDefinition def, ModuleCatalogue modules)
        {
            var problems = new List<string>();
            if (!FileSafeId.IsMatch(def.Id ?? "")) problems.Add("its id needs letters, numbers, - or _ only.");
            var layer = LayerOf(parent, def);
            if (layer == null) problems.Add("it names an encounter layer the map does not have. Pick one.");

            MissionLayout layout = null;
            if (!string.IsNullOrEmpty(def.LayoutId))
            {
                layout = LayoutOf(scene, def.LayoutId);
                if (layout == null) problems.Add($"it names mission layout \"{def.LayoutId}\", which the map has not saved (Mission Layouts).");
                else if (layer != null)
                {
                    var spawners = UnityEngine.Object.FindObjectsByType<LanceSpawnerGameLogic>(FindObjectsInactive.Include).ToLookup(l => l.encounterObjectGuid);
                    var others = layout.Spawns.SelectMany(s => spawners[s.LanceSpawnerGuid]).Select(l => l.GetComponentInParent<EncounterLayerData>(true)).Where(l => l != null && l != layer).Distinct().ToList();
                    if (others.Count > 0) problems.Add($"its layout \"{def.LayoutId}\" moves lances of layer {string.Join(", ", others.Select(l => l.name))}, and the contract plays layer {layer.name}.");
                }
            }

            JArray list;
            try { list = def.Modules; }
            catch (JsonException e) { problems.Add("its modules are not a JSON array: " + e.Message); return problems; }
            var ids = new HashSet<string>();
            if (layout != null)
            {
                ids.UnionWith(layout.Spawns.Select(s => "spawns/" + s.Id));
                ids.UnionWith(layout.Patrols.Select(p => "patrols/" + p.Id));
                ids.UnionWith(layout.Zones.Select(z => "zones/" + z.Id));
            }
            foreach (var text in list.DescendantsAndSelf().OfType<JValue>().Where(v => v.Type == JTokenType.String).Select(v => (string)v))
            {
                var m = Reference.Match(text);
                if (m.Success && m.Groups[1].Value != "self" && !ids.Contains($"{m.Groups[1].Value}/{m.Groups[2].Value}"))
                    problems.Add(layout == null ? $"its modules refer to {text}, but it names no mission layout." : $"its modules refer to {text}, which layout \"{def.LayoutId}\" does not have.");
            }
            problems.AddRange(ScenarioModules.Problems(list, modules));
            return problems;
        }

        public static void AddCheckEntries(Scene scene, EncounterLayerParent parent, List<MapCheckEntry> entries)
        {
            ModuleCatalogue modules = null;
            foreach (var file in Files(scene))
            {
                var asset = UnityEditor.AssetDatabase.LoadMainAssetAtPath(file);
                MapCheckEntry Entry(string problem) => new MapCheckEntry { severity = MapCheckSeverity.Error, check = CheckDefinition, target = asset,
                    message = $"Contract {Path.GetFileName(file)}: {problem}", detail = file };
                ContractDefinition def;
                try { def = Read(file); }
                catch (JsonException e) { entries.Add(Entry(e.Message)); continue; }
                entries.AddRange(Problems(scene, parent, def, modules = modules ?? ScenarioModules.For(TestMap.InstallFolder, refresh: true)).Select(Entry));
            }
        }
    }
}
