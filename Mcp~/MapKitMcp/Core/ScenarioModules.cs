// Scenario modules as MissionControl loads them (its DataManager: its own scenarioModules folder first, then every other mod's
// mcData/scenarioModules, keyed by "Key", the first of a key wins), and the checks MissionControl makes before it builds a
// contract's layout and modules (its ScenarioCompiler, scenarioModules/README.md). Written from those rules for the kit; it runs
// no MissionControl code. Read only.
using System.Globalization;
using System.Text.RegularExpressions;
using Newtonsoft.Json.Linq;

namespace UCU.MapKit.Mcp.Core;

public sealed class ModuleParameter
{
    public string Name { get; set; } = "";
    /// <summary>The default as JSON text; null when a contract must set it.</summary>
    public string? Default { get; set; }
    public bool Required { get; set; }
    public string? Note { get; set; }
}

public sealed class ScenarioModuleInfo
{
    public string? Key { get; set; }
    public string File { get; set; } = "";
    public string Mod { get; set; } = "";
    public string? Description { get; set; }
    public List<ModuleParameter> Parameters { get; set; } = new();
    /// <summary>Set when MissionControl skips the file: it does not read, has no key, or another file has the key first.</summary>
    public string? Skipped { get; set; }
    public JObject? Template { get; set; }
}

public sealed class ModuleCatalog
{
    public string? MissionControlDir { get; set; }
    public bool SearchesOtherMods { get; set; } = true;
    public string SearchType { get; set; } = "ShallowFromModsFolder";
    public List<ScenarioModuleInfo> Modules { get; set; } = new();
    public JObject? Find(string key) => Modules.FirstOrDefault(m => m.Skipped == null && m.Key == key)?.Template;
}

public static class ScenarioModules
{
    /// <summary>Every module file MissionControl would read from this Mods folder, in its order.</summary>
    public static ModuleCatalog Load(string mods)
    {
        var cat = new ModuleCatalog { MissionControlDir = Discovery.MissionControlDir(mods) };
        if (cat.MissionControlDir == null) return cat;
        ReadSettings(cat);
        var keys = new HashSet<string>(StringComparer.Ordinal);
        void LoadFolder(string folder, string mod)
        {
            if (!Directory.Exists(folder)) return;
            foreach (var file in Directory.GetFiles(folder, "*.json*", SearchOption.AllDirectories))
            {
                var info = new ScenarioModuleInfo { File = file, Mod = mod };
                try
                {
                    var text = File.ReadAllText(file);
                    var json = JObject.Parse(text);
                    info.Key = (string?)json["Key"];
                    info.Template = json;
                    info.Description = LeadingComment(text);
                    info.Parameters = Parameters(json, text);
                    if (string.IsNullOrEmpty(info.Key)) info.Skipped = "it has no \"Key\"";
                    else if (!keys.Add(info.Key)) info.Skipped = $"another file already has the key \"{info.Key}\"; MissionControl keeps the first";
                }
                catch (Exception e) { info.Skipped = "it does not read: " + e.Message; }
                cat.Modules.Add(info);
            }
        }
        LoadFolder(Path.Combine(cat.MissionControlDir, "scenarioModules"), Path.GetFileName(cat.MissionControlDir));
        if (cat.SearchesOtherMods)
            foreach (var mcData in McDataFolders(mods, cat.SearchType))
                LoadFolder(Path.Combine(mcData, "scenarioModules"), Path.GetFileName(Path.GetDirectoryName(mcData))!);
        return cat;
    }

    /// <summary>MissionControl's settings.json CustomData.Search and SearchType, when the file says.</summary>
    static void ReadSettings(ModuleCatalog cat)
    {
        var f = Path.Combine(cat.MissionControlDir!, "settings.json");
        try
        {
            if (!File.Exists(f)) return;
            var custom = JObject.Parse(File.ReadAllText(f))["CustomData"];
            if (custom?["Search"] is JValue s && s.Type == JTokenType.Boolean) cat.SearchesOtherMods = (bool)s;
            if (custom?["SearchType"] is JValue t && t.Type == JTokenType.String) cat.SearchType = (string)t!;
        }
        catch (Exception) { }
    }

    /// <summary>The mcData folders MissionControl searches: one level down (Shallow, its default) or anywhere below (Deep).</summary>
    public static IEnumerable<string> McDataFolders(string mods, string searchType = "ShallowFromModsFolder")
    {
        if (!Directory.Exists(mods)) yield break;
        if (searchType.StartsWith("Deep", StringComparison.OrdinalIgnoreCase))
        {
            foreach (var d in Directory.EnumerateDirectories(mods, "*", SearchOption.AllDirectories))
                if (string.Equals(Path.GetFileName(d), "mcData", StringComparison.OrdinalIgnoreCase)) yield return d;
            yield break;
        }
        foreach (var mod in Directory.EnumerateDirectories(mods))
            foreach (var sub in Directory.EnumerateDirectories(mod))
                if (string.Equals(Path.GetFileName(sub), "mcData", StringComparison.OrdinalIgnoreCase)) yield return sub;
    }

    static string? LeadingComment(string text)
    {
        var lines = text.Split('\n').Select(l => l.Trim()).TakeWhile(l => l.StartsWith("//")).Select(l => l.TrimStart('/').Trim()).ToList();
        return lines.Count == 0 ? null : string.Join(" ", lines);
    }

    static List<ModuleParameter> Parameters(JObject json, string text)
    {
        if (json["Parameters"] is not JObject p) return new();
        var lines = text.Split('\n');
        return p.Properties().Select(prop =>
        {
            // The comment after a parameter's line, as the shipped modules write them ("// Required. ...").
            var line = lines.FirstOrDefault(l => Regex.IsMatch(l, "^\\s*\"" + Regex.Escape(prop.Name) + "\"\\s*:"));
            var idx = line?.IndexOf("//", StringComparison.Ordinal) ?? -1;
            return new ModuleParameter
            {
                Name = prop.Name,
                Required = prop.Value.Type == JTokenType.Null,
                Default = prop.Value.Type == JTokenType.Null ? null : prop.Value.ToString(Newtonsoft.Json.Formatting.None),
                Note = idx >= 0 ? line![(idx + 2)..].Trim() : null,
            };
        }).ToList();
    }

    // ---- What MissionControl refuses (its ScenarioCompiler's rules) ----

    static readonly Regex WholeParameter = new(@"^\$([A-Za-z_]\w*)$");
    static readonly Regex InlineParameter = new(@"\$\{([A-Za-z_]\w*)\}");
    static readonly Regex Reference = new(@"^@(\w+)/(.+)$");
    static readonly string[] TypedLists = { "Children", "Conditionals", "Results", "ResultsIfSkipped" };
    static readonly string[] DelayLengths = { "Time", "Rounds", "Phases" };

    /// <summary>The problems MissionControl would log for this layout and these contract modules, one per mistake it stops at
    /// (MissionControl stops at the first and builds none of them; this goes on, module by module, so all are listed).</summary>
    public static List<string> Check(JObject? layout, JArray? contractModules, Func<string, JObject?> findTemplate)
    {
        var problems = new List<string>();
        var refs = new HashSet<string>(StringComparer.Ordinal);
        if (layout != null)
        {
            int version = layout.Value<int?>("Version") ?? 0;
            if (version != 1) problems.Add($"Layout version {version} is not supported (expected 1)");
            Collect(problems, () => LayoutItems(layout, refs));
        }

        List<JObject> merged;
        try { merged = Merge(Array(layout, "Modules"), contractModules); }
        catch (FormatException e) { problems.Add(e.Message); return problems; }

        foreach (var module in merged)
        {
            Collect(problems, () =>
            {
                var name = Required(module, "Module", "scenario module");
                var id = ModuleId(module);
                var template = findTemplate(name) ?? throw new FormatException($"Scenario module '{name}' is not installed");
                var parameters = Bind(name, template["Parameters"] as JObject, module["With"] as JObject);
                var built = new JObject { ["Chunks"] = new JArray(Children(template, "Chunks").Select(c => Expand(c, parameters, refs, id))),
                                          ["Triggers"] = new JArray(Children(template, "Triggers").Select(t => Expand(t, parameters, refs, id))) };
                Buildable(built);
            });
        }
        return problems;
    }

    static void Collect(List<string> problems, Action a)
    {
        try { a(); }
        catch (FormatException e) { problems.Add(e.Message); }
        catch (Exception e) when (e is ArgumentException or InvalidCastException or Newtonsoft.Json.JsonException) { problems.Add(e.Message); }
    }

    static void LayoutItems(JObject layout, HashSet<string> refs)
    {
        void Add(string kind, string id) { if (!refs.Add($"{kind}/{id}")) throw new FormatException($"Duplicate id '{id}' in {kind}"); }
        foreach (var s in Children(layout, "Spawns")) { Add("spawns", Required(s, "Id", "spawn")); Required(s, "LanceSpawnerGuid", "spawn"); Position(s["Position"], "spawn"); }
        foreach (var p in Children(layout, "Patrols"))
        {
            var id = Required(p, "Id", "patrol");
            Add("patrols", id);
            if (p["Points"] is not JArray pts || pts.Count < 2) throw new FormatException($"Patrol '{id}' needs at least two points");
            foreach (var pt in pts) Position(pt, $"patrol '{id}'");
        }
        foreach (var z in Children(layout, "Zones"))
        {
            var id = Required(z, "Id", "zone");
            Add("zones", id);
            if (!((z.Value<float?>("Radius") ?? 0f) > 0f)) throw new FormatException($"Zone '{id}' needs a Radius above 0");
            Position(z["Position"], $"zone '{id}'");
        }
    }

    static void Position(JToken? point, string owner)
    {
        if (point?.Value<float?>("x") == null || point.Value<float?>("z") == null) throw new FormatException($"A position of {owner} needs x and z");
    }

    public static JArray? Array(JObject? parent, string name)
    {
        var t = parent?[name];
        if (t == null || t.Type == JTokenType.Null) return null;
        return t as JArray ?? throw new FormatException($"'{name}' must be a list");
    }

    static IEnumerable<JToken> Children(JObject parent, string name) => Array(parent, name) ?? Enumerable.Empty<JToken>();

    static List<JObject> Merge(JArray? layoutModules, JArray? contractModules)
    {
        var merged = Read(layoutModules);
        foreach (var m in Read(contractModules))
        {
            int i = merged.FindIndex(x => ModuleId(x) == ModuleId(m));
            if (i >= 0) merged[i] = m; else merged.Add(m);
        }
        return merged;
    }

    static List<JObject> Read(JArray? modules)
    {
        var read = new List<JObject>();
        var ids = new HashSet<string>(StringComparer.Ordinal);
        foreach (var t in modules ?? new JArray())
        {
            var m = t as JObject ?? throw new FormatException("A scenario module entry must be an object");
            if (!ids.Add(ModuleId(m))) throw new FormatException($"Duplicate scenario module Id '{ModuleId(m)}'");
            read.Add(m);
        }
        return read;
    }

    static string ModuleId(JObject m) => m.Value<string>("Id") ?? Required(m, "Module", "scenario module");

    static JObject Bind(string module, JObject? declared, JObject? supplied)
    {
        var bound = declared != null ? (JObject)declared.DeepClone() : new JObject();
        foreach (var p in supplied?.Properties() ?? Enumerable.Empty<JProperty>())
        {
            if (!bound.ContainsKey(p.Name)) throw new FormatException($"Scenario module '{module}' has no parameter '{p.Name}'");
            bound[p.Name] = p.Value.DeepClone();
        }
        var missing = bound.Properties().FirstOrDefault(p => p.Value.Type == JTokenType.Null);
        if (missing != null) throw new FormatException($"Scenario module '{module}' needs a value for '{missing.Name}'");
        return bound;
    }

    static JToken Expand(JToken token, JObject parameters, HashSet<string> refs, string moduleId)
    {
        switch (token)
        {
            case JObject obj:
                var o = new JObject();
                foreach (var p in obj.Properties()) o[Expand(new JValue(p.Name), parameters, refs, moduleId).ToString()] = Expand(p.Value, parameters, refs, moduleId);
                return o;
            case JArray arr:
                return new JArray(arr.Select(i => Expand(i, parameters, refs, moduleId)));
        }
        if (token.Type != JTokenType.String) return token.DeepClone();
        var text = token.ToString();
        var whole = WholeParameter.Match(text);
        if (whole.Success) return Expand(Parameter(parameters, whole.Groups[1].Value), new JObject(), refs, moduleId);
        text = InlineParameter.Replace(text, m => Parameter(parameters, m.Groups[1].Value).ToString());
        var r = Reference.Match(text);
        if (!r.Success) return new JValue(text);
        var kind = r.Groups[1].Value;
        if (kind == "self") return new JValue("self-guid");
        if (refs.Contains($"{kind}/{r.Groups[2].Value}")) return new JValue("layout-guid");
        throw new FormatException($"Scenario module '{moduleId}' refers to '{text}', which the layout does not define");
    }

    static JToken Parameter(JObject parameters, string name) => parameters[name] ?? throw new FormatException($"Unknown scenario module parameter '${name}'");

    static void Buildable(JObject build)
    {
        foreach (var chunk in build["Chunks"]!)
        {
            foreach (var f in new[] { "Name", "Type", "SubType", "Guid" }) Required(chunk, f, "module chunk");
            if (chunk["Children"] is not JArray) throw new FormatException($"Module chunk '{chunk["Name"]}' needs a 'Children' list");
        }
        foreach (var trigger in build["Triggers"]!)
            foreach (var f in new[] { "Name", "TriggerOn" }) Required(trigger, f, "module trigger");
        foreach (var entry in build.Descendants().OfType<JObject>())
        {
            var list = (entry.Parent?.Parent as JProperty)?.Name;
            if (list == null || !TypedLists.Contains(list)) continue;
            if (Required(entry, "Type", $"'{list}' entry") == "Delay" && !DelayLengths.Any(f => entry.Value<float?>(f) > 0f))
                throw new FormatException($"Delay '{entry["Name"]}' needs a {string.Join(" or ", DelayLengths)} above 0, or it never ends");
        }
    }

    static string Required(JToken owner, string name, string what)
    {
        var v = owner.Value<string>(name);
        if (string.IsNullOrWhiteSpace(v)) throw new FormatException($"A {what} is missing '{name}'");
        return v;
    }

}
