// UCU Map Kit: the scenario modules a UCU install offers, read from the install set in the Map Kit window's Build tab, so the
// Mission Layouts and New Contract forms can show each module's parameters and Map Check can name a module that is not there.
// - Where: as MissionControl's DataManager loads them. Its own mod folder's scenarioModules, then <mod>/mcData/scenarioModules of
//   every top-level mod in Mods (CustomData.SearchType "Shallow", MissionControl's default), or of every mcData folder under Mods
//   when the install's MissionControl settings.json says "Deep". Every *.json* file, in subfolders too, keyed by its "Key".
// - What: a module file's "Parameters" object. A null value is a required parameter; any other value is its default and gives its
//   type. The // comment after a parameter is shown as its tip, and one that names "@spawns/", "@patrols/" or "@zones/" (or the
//   parameter names LanceSpawnerGuid, Patrol and Zone) makes the field a picker of the layout's items. The comment before the
//   opening brace describes the module.
// Nothing is written to the install. The stored layout and contract format is MissionControl's, unchanged.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

namespace UCU.MapKit
{
    public enum ModuleParamKind { Text, Integer, Number, Bool, TextList, Json, Spawn, Patrol, Zone }

    public class ModuleParam
    {
        public string name, tip = "";
        /// <summary>The module's default; null for a required parameter.</summary>
        public JToken defaultValue;
        public ModuleParamKind kind;
        public bool Required => defaultValue == null;
        /// <summary>The layout list a reference picker offers ("spawns", "patrols", "zones"); null for other kinds.</summary>
        public string RefList => kind == ModuleParamKind.Spawn ? "spawns" : kind == ModuleParamKind.Patrol ? "patrols" : kind == ModuleParamKind.Zone ? "zones" : null;
    }

    public class ModuleDef
    {
        public string key, description = "", file;
        public List<ModuleParam> parameters = new List<ModuleParam>();
        public ModuleParam Param(string name) => parameters.FirstOrDefault(p => p.name == name);
    }

    public class ModuleCatalogue
    {
        public string install;
        public readonly Dictionary<string, ModuleDef> modules = new Dictionary<string, ModuleDef>(StringComparer.Ordinal);
        public readonly List<string> folders = new List<string>();
        /// <summary>Files that did not parse, as "file: why".</summary>
        public readonly List<string> unreadable = new List<string>();
        public string why = "";
        /// <summary>True when the install offered at least one module: only then does Map Check judge module names.</summary>
        public bool Available => modules.Count > 0;
        public IEnumerable<string> Keys => modules.Keys.OrderBy(k => k, StringComparer.OrdinalIgnoreCase);
        public ModuleDef Get(string key) => key != null && modules.TryGetValue(key, out var d) ? d : null;
    }

    public static class ScenarioModules
    {
        public const string ModuleField = "Module", IdField = "Id", WithField = "With";
        static ModuleCatalogue cached;

        /// <summary>The catalogue of the install set in the Build tab, read once and kept until Refresh or another install.</summary>
        public static ModuleCatalogue Current => For(TestMap.InstallFolder);

        public static ModuleCatalogue For(string install, bool refresh = false)
        {
            if (!refresh && cached != null && cached.install == (install ?? "")) return cached;
            return cached = Read(install);
        }

        public static void Refresh() => cached = null;

        /// <summary>Reads every module file of the install. Never throws: what went wrong is in why and unreadable.</summary>
        public static ModuleCatalogue Read(string install)
        {
            var cat = new ModuleCatalogue { install = install ?? "" };
            if (string.IsNullOrEmpty(install)) { cat.why = "Set the UCU install folder in the Map Kit window's Build tab to list its scenario modules."; return cat; }
            var mods = Path.Combine(install, "Mods");
            if (!Directory.Exists(mods)) { cat.why = $"{install} has no Mods folder."; return cat; }
            try
            {
                cat.folders.AddRange(Folders(mods));
                foreach (var folder in cat.folders)
                    foreach (var file in Directory.EnumerateFiles(folder, "*.json*", SearchOption.AllDirectories).OrderBy(f => f, StringComparer.Ordinal))
                    {
                        try
                        {
                            var def = Parse(File.ReadAllText(file), file);
                            if (def != null) cat.modules[def.key] = def; // a later folder wins, as in MissionControl's dictionary
                        }
                        catch (Exception e) when (e is JsonException || e is IOException || e is UnauthorizedAccessException) { cat.unreadable.Add($"{file}: {e.Message}"); }
                    }
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { cat.why = $"Could not read {mods}: {e.Message}"; return cat; }
            if (!cat.Available) cat.why = cat.folders.Count == 0
                ? $"No scenario modules in {mods}: MissionControl is not installed there, or is a version without them."
                : $"The scenario module folders of {install} hold no module files.";
            return cat;
        }

        /// <summary>The folders MissionControl reads modules from: its own scenarioModules, then each mod's mcData/scenarioModules.</summary>
        public static List<string> Folders(string mods)
        {
            var found = new List<string>();
            bool deep = false;
            foreach (var mod in Directory.GetDirectories(mods).OrderBy(d => d, StringComparer.Ordinal))
            {
                var own = Path.Combine(mod, "scenarioModules");
                if (!IsMissionControl(mod)) continue;
                if (Directory.Exists(own)) found.Add(own);
                deep |= SearchesDeep(mod);
            }
            IEnumerable<string> mcData = deep
                ? Directory.EnumerateDirectories(mods, "mcData", SearchOption.AllDirectories)
                : Directory.GetDirectories(mods).Select(m => Path.Combine(m, "mcData")).Where(Directory.Exists);
            found.AddRange(mcData.Select(d => Path.Combine(d, "scenarioModules")).Where(Directory.Exists).OrderBy(d => d, StringComparer.Ordinal));
            return found.Distinct(StringComparer.OrdinalIgnoreCase).ToList();
        }

        /// <summary>The mod folders in Mods whose mod.json names MissionControl, whatever the folder is called.</summary>
        public static List<string> MissionControlFolders(string mods)
        {
            try { return Directory.GetDirectories(mods).Where(IsMissionControl).OrderBy(d => d, StringComparer.Ordinal).ToList(); }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException) { return new List<string>(); }
        }

        static bool IsMissionControl(string mod)
        {
            var json = Path.Combine(mod, "mod.json");
            if (!File.Exists(json)) return false;
            try { return (string)JObject.Parse(File.ReadAllText(json))["Name"] == "MissionControl"; }
            catch (Exception e) when (e is JsonException || e is IOException) { return false; }
        }

        static bool SearchesDeep(string mod)
        {
            var settings = Path.Combine(mod, "settings.json");
            if (!File.Exists(settings)) return false;
            try { return ((string)JObject.Parse(File.ReadAllText(settings)).SelectToken("CustomData.SearchType") ?? "").StartsWith("Deep", StringComparison.OrdinalIgnoreCase); }
            catch (Exception e) when (e is JsonException || e is IOException) { return false; }
        }

        /// <summary>One module file: its key, description and parameters. Null when it has no "Key" (MissionControl skips it too).</summary>
        public static ModuleDef Parse(string text, string file)
        {
            var root = JObject.Parse(text);
            var key = (string)root["Key"];
            if (string.IsNullOrEmpty(key)) return null;
            var def = new ModuleDef { key = key, file = file };
            var tips = Comments(text, out def.description);
            if (root["Parameters"] is JObject parameters)
                foreach (var p in parameters.Properties())
                {
                    tips.TryGetValue(p.Name, out var tip);
                    var value = p.Value.Type == JTokenType.Null ? null : p.Value;
                    def.parameters.Add(new ModuleParam { name = p.Name, tip = tip ?? "", defaultValue = value, kind = KindOf(p.Name, value, tip ?? "") });
                }
            return def;
        }

        // The comments of a module file: the one before the root object describes the module; one inside "Parameters" belongs to the
        // parameter written before it (the comment follows its value on the same line).
        static Dictionary<string, string> Comments(string text, out string description)
        {
            var tips = new Dictionary<string, string>(StringComparer.Ordinal);
            var head = new List<string>();
            using (var r = new JsonTextReader(new StringReader(text)))
            {
                int depth = 0;
                string section = null, last = null;
                while (r.Read())
                    switch (r.TokenType)
                    {
                        case JsonToken.Comment:
                            var c = ((string)r.Value ?? "").Trim();
                            if (depth == 0) head.Add(c);
                            else if (depth == 2 && section == "Parameters" && last != null) tips[last] = tips.TryGetValue(last, out var had) ? had + " " + c : c;
                            break;
                        case JsonToken.StartObject: case JsonToken.StartArray: depth++; break;
                        case JsonToken.EndObject: case JsonToken.EndArray: depth--; if (depth == 1) section = null; break;
                        case JsonToken.PropertyName:
                            if (depth == 1) { section = (string)r.Value; last = null; }
                            else if (depth == 2 && section == "Parameters") last = (string)r.Value;
                            break;
                    }
            }
            description = string.Join(" ", head);
            return tips;
        }

        static ModuleParamKind KindOf(string name, JToken value, string tip)
        {
            if (tip.Contains("@spawns/") || name.EndsWith("LanceSpawnerGuid", StringComparison.Ordinal)) return ModuleParamKind.Spawn;
            if (tip.Contains("@patrols/") || name == "Patrol") return ModuleParamKind.Patrol;
            if (tip.Contains("@zones/") || name == "Zone") return ModuleParamKind.Zone;
            switch (value?.Type)
            {
                case JTokenType.Boolean: return ModuleParamKind.Bool;
                case JTokenType.Integer: return ModuleParamKind.Integer;
                case JTokenType.Float: return ModuleParamKind.Number;
                case JTokenType.Array: return value.All(v => v.Type == JTokenType.String) ? ModuleParamKind.TextList : ModuleParamKind.Json;
                case JTokenType.Object: return ModuleParamKind.Json;
                default: return ModuleParamKind.Text;
            }
        }

        /// <summary>What MissionControl would refuse in a list of modules, by this catalogue (ScenarioCompiler.Compile and
        /// BindParameters there): an unknown module, a parameter the module does not have, a required one with no value, and two
        /// modules with the same id. Empty when the catalogue has no modules: then nothing is known.</summary>
        public static List<string> Problems(JArray modules, ModuleCatalogue cat)
        {
            var problems = new List<string>();
            if (modules == null || cat == null || !cat.Available) return problems;
            var ids = new HashSet<string>(StringComparer.Ordinal);
            for (int i = 0; i < modules.Count; i++)
            {
                if (!(modules[i] is JObject m)) { problems.Add($"module {i + 1} is not an object."); continue; }
                var key = m.Value<string>(ModuleField);
                if (string.IsNullOrEmpty(key)) { problems.Add($"module {i + 1} names no \"{ModuleField}\"."); continue; }
                var id = m.Value<string>(IdField) ?? key;
                if (!ids.Add(id)) problems.Add($"two modules have the id \"{id}\". Give one an Id of its own.");
                var def = cat.Get(key);
                if (def == null) { problems.Add($"module \"{key}\" is not installed in {cat.install} (it has {string.Join(", ", cat.Keys)})."); continue; }
                var with = m[WithField] as JObject;
                foreach (var p in with?.Properties() ?? Enumerable.Empty<JProperty>())
                    if (def.Param(p.Name) == null) problems.Add($"module \"{id}\" ({key}) has no parameter \"{p.Name}\".");
                foreach (var p in def.parameters.Where(p => p.Required))
                    if (with?[p.name] == null || with[p.name].Type == JTokenType.Null || (with[p.name].Type == JTokenType.String && (string)with[p.name] == ""))
                        problems.Add($"module \"{id}\" ({key}) needs a value for \"{p.name}\".");
            }
            return problems;
        }
    }
}
