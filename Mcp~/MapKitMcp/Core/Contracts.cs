// Contract overrides (HBS's ContractOverride JSON, as the kit's ContractWriter and retail-shaped mods write them) and the
// "MissionControl" block a contract uses to pick a mission layout and scenario modules (MissionControl's
// scenarioModules/README.md). Read only.
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

namespace UCU.MapKit.Mcp.Core;

public sealed class ContractInfo
{
    public string? File { get; set; }
    public string? Where { get; set; }
    public string? Id { get; set; }
    public string? ContractType { get; set; }
    public string? Name { get; set; }
    /// <summary>The tags a Map-scoped requirement needs: a kit contract requires its map's id.</summary>
    public List<string> RequiresMapTags { get; set; } = new();
    public string? MissionLayout { get; set; }
    public int ScenarioModules { get; set; }
    public string? Error { get; set; }
}

public sealed class ContractCheck
{
    public ContractInfo Contract { get; set; } = new();
    public string? Map { get; set; }
    public string? LayoutFrom { get; set; }
    public List<string> Problems { get; set; } = new();
    public List<string> NotChecked { get; set; } = new();
}

public sealed class InstalledLayout
{
    public string Map { get; set; } = "";
    public string Id { get; set; } = "";
    public string File { get; set; } = "";
    public string Mod { get; set; } = "";
    public string? Skipped { get; set; }
}

public static class Contracts
{
    public static ContractInfo Read(string text, string? file = null)
    {
        var c = new ContractInfo { File = file };
        try
        {
            var j = JObject.Parse(text);
            c.Id = (string?)j["ID"];
            c.ContractType = (string?)j["contractTypeID"];
            c.Name = (string?)j["contractName"];
            foreach (var r in (j["requirementList"] as JArray ?? new JArray()).OfType<JObject>())
                if ((string?)r["Scope"] == "Map" && r["RequirementTags"]?["items"] is JArray items)
                    c.RequiresMapTags.AddRange(items.Values<string>().Where(s => !string.IsNullOrEmpty(s))!);
            if (j["MissionControl"] is JObject mc)
            {
                c.MissionLayout = mc["MissionLayout"]?.Type == JTokenType.String ? (string?)mc["MissionLayout"] : null;
                c.ScenarioModules = (mc["ScenarioModules"] as JArray)?.Count ?? 0;
            }
        }
        catch (JsonException e) { c.Error = "the file is not JSON: " + e.Message; }
        return c;
    }

    /// <summary>The checks MissionControl makes on the contract's MissionControl block, with the layout it would find.</summary>
    public static ContractCheck Check(string text, string? file, string? map, Func<string, string, (JObject? Layout, string? From)> findLayout, ModuleCatalog? modules)
    {
        var r = new ContractCheck { Contract = Read(text, file) };
        if (r.Contract.Error != null) { r.Problems.Add(r.Contract.Error); return r; }
        var j = JObject.Parse(text);
        if (string.IsNullOrEmpty(r.Contract.Id)) r.Problems.Add("it has no \"ID\": the game cannot list it");
        if (string.IsNullOrEmpty(r.Contract.ContractType)) r.Problems.Add("it has no \"contractTypeID\"");
        r.Map = map ?? (r.Contract.RequiresMapTags.Count == 1 ? r.Contract.RequiresMapTags[0] : null);
        if (map != null && r.Contract.RequiresMapTags.Count > 0 && !r.Contract.RequiresMapTags.Contains(map))
            r.Problems.Add($"its Map requirement needs the tag(s) {string.Join(", ", r.Contract.RequiresMapTags)}, so the game never offers it on {map}");

        var block = j["MissionControl"];
        if (block == null) return r;
        if (block is not JObject mc) { r.Problems.Add("\"MissionControl\" must be an object"); return r; }
        var layoutToken = mc["MissionLayout"];
        string? layoutId = null;
        if (layoutToken != null && layoutToken.Type != JTokenType.Null)
        {
            if (layoutToken.Type != JTokenType.String) r.Problems.Add("\"MissionLayout\" must be a layout id (text)");
            else layoutId = (string?)layoutToken;
        }
        JArray? contractModules;
        try { contractModules = ScenarioModules.Array(mc, "ScenarioModules"); }
        catch (FormatException e) { r.Problems.Add(e.Message); return r; }
        if (string.IsNullOrEmpty(layoutId) && contractModules == null) return r;

        JObject? layout = null;
        if (!string.IsNullOrEmpty(layoutId))
        {
            if (r.Map == null) { r.NotChecked.Add($"the layout \"{layoutId}\": say which map the contract is for (map)"); }
            else
            {
                (layout, r.LayoutFrom) = findLayout(r.Map, layoutId);
                if (layout == null) { r.Problems.Add($"Map '{r.Map}' has no mission layout '{layoutId}'"); return r; }
            }
        }
        if (modules == null) { r.NotChecked.Add("the scenario modules: no UCU install with MissionControl is set"); return r; }
        if (layout == null && !string.IsNullOrEmpty(layoutId)) return r;
        r.Problems.AddRange(ScenarioModules.Check(layout, contractModules, modules.Find));
        return r;
    }

    /// <summary>Every mission layout MissionControl would load from this Mods folder, keyed Map/Id, the first of a key winning.</summary>
    public static List<InstalledLayout> InstalledLayouts(string mods, ModuleCatalog catalog)
    {
        var list = new List<InstalledLayout>();
        var keys = new HashSet<string>(StringComparer.Ordinal);
        void Load(string folder, string mod)
        {
            if (!Directory.Exists(folder)) return;
            foreach (var f in Directory.GetFiles(folder, "*.json*", SearchOption.AllDirectories))
            {
                var l = new InstalledLayout { File = f, Mod = mod };
                try
                {
                    var j = JObject.Parse(File.ReadAllText(f));
                    l.Map = (string?)j["Map"] ?? ""; l.Id = (string?)j["Id"] ?? "";
                    if (l.Map == "" || l.Id == "") l.Skipped = "it has no Map or no Id";
                    else if (!keys.Add(l.Map + "/" + l.Id)) l.Skipped = $"another file already has {l.Map}/{l.Id}; MissionControl keeps the first";
                }
                catch (Exception e) { l.Skipped = "it does not read: " + e.Message; }
                list.Add(l);
            }
        }
        if (catalog.MissionControlDir != null) Load(Path.Combine(catalog.MissionControlDir, "missionLayouts"), Path.GetFileName(catalog.MissionControlDir));
        if (catalog.SearchesOtherMods)
            foreach (var mc in ScenarioModules.McDataFolders(mods, catalog.SearchType))
                Load(Path.Combine(mc, MissionLayouts.FolderName), Path.GetFileName(Path.GetDirectoryName(mc))!);
        return list;
    }

    /// <summary>The contract files a mod folder lists (manifest Type ContractOverride), optionally only those of one map.</summary>
    public static List<string> ListedIn(string modDir, string? mapSubfolder = null)
    {
        var modJson = Path.Combine(modDir, "mod.json");
        if (!File.Exists(modJson)) return new();
        JArray? manifest;
        try { manifest = JObject.Parse(File.ReadAllText(modJson))["Manifest"] as JArray; }
        catch (Exception) { return new(); }
        var files = new List<string>();
        foreach (var e in manifest?.OfType<JObject>() ?? Enumerable.Empty<JObject>())
        {
            if ((string?)e["Type"] != KitFiles.ContractManifestType || (string?)e["Path"] is not { } rel) continue;
            var norm = rel.Replace('\\', '/');
            if (mapSubfolder != null && !norm.StartsWith(mapSubfolder + "/", StringComparison.Ordinal)) continue;
            var path = Path.GetFullPath(Path.Combine(modDir, rel));
            if (File.Exists(path)) files.Add(path);
            else if (Directory.Exists(path)) files.AddRange(Directory.GetFiles(path, "*.json", SearchOption.AllDirectories).OrderBy(f => f, StringComparer.Ordinal));
        }
        return files;
    }
}
