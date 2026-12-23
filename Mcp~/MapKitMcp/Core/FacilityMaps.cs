// Facility maps (UCP-Maps, docs/facilities.md): which objects on a combat map depend on which others. UCP-Maps rejects a file
// with an unknown field, a missing node or a link that goes nowhere, and stops at the first problem; this lists every problem
// the documented format names. Read only.
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

namespace UCU.MapKit.Mcp.Core;

public sealed class FacilityCheck
{
    public string? File { get; set; }
    public string? Mod { get; set; }
    public string? Id { get; set; }
    public string? MapId { get; set; }
    public string? EncounterLayerGuid { get; set; }
    public bool PlayerOwned { get; set; }
    public List<string> Nodes { get; set; } = new();
    public int Links { get; set; }
    public int Sabotage { get; set; }
    public int Lights { get; set; }
    public int IffWindows { get; set; }
    public int Losses { get; set; }
    public List<string> Problems { get; set; } = new();
    public bool Valid => Problems.Count == 0;
}

public static class FacilityMaps
{
    // Field -> required. Names as docs/facilities.md and sample-power-station.json give them.
    static readonly Dictionary<string, bool> MapFields = new() { ["Id"] = true, ["MapId"] = true, ["EncounterLayerGuid"] = false, ["PlayerOwned"] = false,
        ["Nodes"] = false, ["Links"] = false, ["Sabotage"] = false, ["Lights"] = false, ["IffWindows"] = false, ["Losses"] = false };
    static readonly Dictionary<string, bool> NodeFields = new() { ["Id"] = true, ["ObjectGuid"] = false, ["Name"] = false, ["Service"] = false, ["WhenUnsupplied"] = false,
        ["HoldRounds"] = false, ["JamRadiusMeters"] = false, ["OverheatRounds"] = false, ["FireRadiusMeters"] = false, ["FireRounds"] = false };
    static readonly Dictionary<string, bool> LinkFields = new() { ["Id"] = true, ["Service"] = false, ["From"] = true, ["To"] = true };
    static readonly Dictionary<string, bool> SabotageFields = new() { ["Id"] = true, ["NodeId"] = true, ["CutsLinks"] = false, ["DisablesNode"] = false,
        ["RadiusMeters"] = false, ["Rounds"] = false, ["UnitTags"] = false };
    static readonly Dictionary<string, bool> LightFields = new() { ["Id"] = true, ["NodeId"] = false, ["ObjectGuid"] = false, ["X"] = false, ["Z"] = false,
        ["RadiusMeters"] = false, ["ArcDegrees"] = false, ["HeadingDegrees"] = false };
    static readonly Dictionary<string, bool> IffFields = new() { ["LanceSpawnerGuids"] = true, ["Rounds"] = false, ["IdentifyRadiusMeters"] = false };
    static readonly Dictionary<string, bool> LossFields = new() { ["NodeId"] = true, ["Service"] = false, ["CBills"] = false, ["EmployerReputation"] = false };
    static readonly string[] Effects = { "None", "Shutdown", "LightsOut", "Open" };

    public static FacilityCheck Check(string text, string? file = null)
    {
        var c = new FacilityCheck { File = file };
        JObject map;
        try { map = JObject.Parse(text); }
        catch (JsonException e) { c.Problems.Add("the file is not JSON: " + e.Message); return c; }

        Fields(map, MapFields, "the map", c.Problems);
        c.Id = Str(map, "Id"); c.MapId = Str(map, "MapId"); c.EncounterLayerGuid = Str(map, "EncounterLayerGuid") ?? "";
        c.PlayerOwned = Bool(map, "PlayerOwned", false, "PlayerOwned", c.Problems);

        var nodes = List(map, "Nodes", c.Problems);
        var links = List(map, "Links", c.Problems);
        var sabotage = List(map, "Sabotage", c.Problems);
        var lights = List(map, "Lights", c.Problems);
        var iff = List(map, "IffWindows", c.Problems);
        var losses = List(map, "Losses", c.Problems);
        c.Links = links.Count; c.Sabotage = sabotage.Count; c.Lights = lights.Count; c.IffWindows = iff.Count; c.Losses = losses.Count;

        foreach (var (n, i) in nodes.Select((n, i) => (n, i))) Fields(n, NodeFields, $"node {Name(n, i)}", c.Problems);
        foreach (var (l, i) in links.Select((l, i) => (l, i))) Fields(l, LinkFields, $"link {Name(l, i)}", c.Problems);
        foreach (var (s, i) in sabotage.Select((s, i) => (s, i))) Fields(s, SabotageFields, $"sabotage {Name(s, i)}", c.Problems);
        foreach (var (l, i) in lights.Select((l, i) => (l, i))) Fields(l, LightFields, $"light {Name(l, i)}", c.Problems);
        foreach (var (w, i) in iff.Select((w, i) => (w, i))) Fields(w, IffFields, $"IFF window {i + 1}", c.Problems);
        foreach (var (l, i) in losses.Select((l, i) => (l, i))) Fields(l, LossFields, $"loss {i + 1}", c.Problems);

        var nodeIds = nodes.Select(n => Str(n, "Id")).Where(s => s != null).ToList();
        c.Nodes = nodeIds!;
        foreach (var d in nodeIds.GroupBy(s => s).Where(g => g.Count() > 1)) c.Problems.Add($"two nodes share the Id '{d.Key}'");
        var linkIds = links.Select(l => Str(l, "Id")).Where(s => s != null).ToList();
        foreach (var d in linkIds.GroupBy(s => s).Where(g => g.Count() > 1)) c.Problems.Add($"two links share the Id '{d.Key}'");
        var nodeSet = nodeIds.ToHashSet();
        var linkSet = linkIds.ToHashSet();

        void NodeRef(string? id, string where) { if (id != null && !nodeSet.Contains(id)) c.Problems.Add($"{where} names node '{id}', which the file does not have"); }
        foreach (var l in links) { NodeRef(Str(l, "From"), $"link '{Str(l, "Id")}' (From)"); NodeRef(Str(l, "To"), $"link '{Str(l, "Id")}' (To)"); }
        foreach (var s in sabotage) NodeRef(Str(s, "NodeId"), $"sabotage '{Str(s, "Id")}'");
        foreach (var l in losses) NodeRef(Str(l, "NodeId"), "a loss");
        foreach (var l in lights) { var id = Str(l, "NodeId"); if (!string.IsNullOrEmpty(id)) NodeRef(id, $"light '{Str(l, "Id")}'"); }

        foreach (var n in nodes)
        {
            var id = Str(n, "Id");
            var service = Str(n, "Service") ?? "power";
            var effect = Str(n, "WhenUnsupplied") ?? "None";
            if (n["WhenUnsupplied"] != null && !Effects.Contains(effect)) c.Problems.Add($"node '{id}': WhenUnsupplied is '{effect}'; it is one of {string.Join(", ", Effects)}");
            var jam = Num(n, "JamRadiusMeters", 0, c.Problems, id); var fire = Num(n, "FireRadiusMeters", 0, c.Problems, id);
            var sabotaged = sabotage.Any(s => Str(s, "NodeId") == id);
            if ((jam > 0 || fire > 0 || sabotaged) && string.IsNullOrEmpty(Str(n, "ObjectGuid")))
                c.Problems.Add($"node '{id}' needs an ObjectGuid to be jammed, sabotaged or set on fire");
            if (Num(n, "FireRounds", 3, c.Problems, id) <= 0) c.Problems.Add($"node '{id}' needs FireRounds above 0");
            Num(n, "HoldRounds", -1, c.Problems, id);
            if (Num(n, "OverheatRounds", 0, c.Problems, id) > 0)
            {
                if (service == "power" || !links.Any(l => Str(l, "To") == id && (Str(l, "Service") ?? "power") == service))
                    c.Problems.Add($"node '{id}' needs a Service other than power, and a link that supplies it, to overheat");
                if (effect != "None") c.Problems.Add($"node '{id}' can't have both OverheatRounds and WhenUnsupplied, which acts at once");
            }
        }

        foreach (var d in sabotage.Select(s => Str(s, "Id")).Where(s => s != null).GroupBy(s => s).Where(g => g.Count() > 1)) c.Problems.Add($"two sabotage points share the Id '{d.Key}'");
        foreach (var s in sabotage)
        {
            var id = Str(s, "Id");
            var cuts = s["CutsLinks"] is JArray a ? a.Values<string>().ToList() : new List<string?>();
            foreach (var cut in cuts.Where(x => x == null || !linkSet.Contains(x))) c.Problems.Add($"sabotage '{id}' cuts link '{cut}', which does not exist");
            if (cuts.Count == 0 && !Bool(s, "DisablesNode", false, $"sabotage '{id}' DisablesNode", c.Problems)) c.Problems.Add($"sabotage '{id}' does nothing: give it CutsLinks or DisablesNode");
            if (Num(s, "Rounds", 2, c.Problems, id) <= 0 || Num(s, "RadiusMeters", 48, c.Problems, id) <= 0) c.Problems.Add($"sabotage '{id}' needs Rounds and RadiusMeters above 0");
        }
        foreach (var l in lights) if (Num(l, "RadiusMeters", 0, c.Problems, Str(l, "Id")) <= 0) c.Problems.Add($"light '{Str(l, "Id")}' needs a RadiusMeters above 0");
        foreach (var (w, i) in iff.Select((w, i) => (w, i)))
        {
            if (Num(w, "Rounds", 3, c.Problems, $"IFF window {i + 1}") <= 0) c.Problems.Add($"IFF window {i + 1} needs Rounds above 0");
            if (w["LanceSpawnerGuids"] is JArray g && g.Count == 0) c.Problems.Add($"IFF window {i + 1} lists no LanceSpawnerGuids");
        }
        return c;
    }

    static void Fields(JObject o, Dictionary<string, bool> known, string what, List<string> problems)
    {
        foreach (var p in o.Properties().Where(p => !known.ContainsKey(p.Name)))
        {
            var near = known.Keys.FirstOrDefault(k => k.Equals(p.Name, StringComparison.OrdinalIgnoreCase));
            problems.Add($"{what} has an unknown field '{p.Name}'" + (near != null ? $" (did you mean '{near}'?)" : ""));
        }
        foreach (var r in known.Where(k => k.Value && (o[k.Key] == null || o[k.Key]!.Type == JTokenType.Null)))
            problems.Add($"{what} is missing '{r.Key}'");
    }

    static List<JObject> List(JObject map, string name, List<string> problems)
    {
        var t = map[name];
        if (t == null || t.Type == JTokenType.Null) return new();
        if (t is not JArray a) { problems.Add($"'{name}' must be a list"); return new(); }
        var list = new List<JObject>();
        foreach (var e in a) if (e is JObject o) list.Add(o); else problems.Add($"an entry of '{name}' is not an object");
        return list;
    }

    static string Name(JObject o, int i) => Str(o, "Id") is { } id ? $"'{id}'" : $"{i + 1}";
    static string? Str(JObject o, string name) => o[name] is JValue v && v.Type == JTokenType.String ? (string?)v : null;

    static bool Bool(JObject o, string name, bool fallback, string what, List<string> problems)
    {
        var t = o[name];
        if (t == null || t.Type == JTokenType.Null) return fallback;
        if (t.Type != JTokenType.Boolean) { problems.Add($"{what} must be true or false"); return fallback; }
        return (bool)t;
    }

    static double Num(JObject o, string name, double fallback, List<string> problems, string? owner)
    {
        var t = o[name];
        if (t == null || t.Type == JTokenType.Null) return fallback;
        if (t.Type is JTokenType.Integer or JTokenType.Float) return (double)t;
        problems.Add($"{owner}: {name} must be a number");
        return fallback;
    }

    /// <summary>Facility map files the installed mods list (manifest Type UcpFacilityMap; a Path is a file or a folder of them).</summary>
    public static List<(string Mod, string File)> Installed(string mods)
    {
        var list = new List<(string, string)>();
        if (!Directory.Exists(mods)) return list;
        foreach (var dir in Directory.GetDirectories(mods).OrderBy(d => d, StringComparer.OrdinalIgnoreCase))
        {
            var modJson = Path.Combine(dir, "mod.json");
            JArray? manifest;
            try { manifest = File.Exists(modJson) ? JObject.Parse(File.ReadAllText(modJson))["Manifest"] as JArray : null; }
            catch (Exception) { continue; }
            foreach (var e in manifest?.OfType<JObject>() ?? Enumerable.Empty<JObject>())
            {
                if ((string?)e["Type"] != KitFiles.FacilityManifestType || (string?)e["Path"] is not { } rel) continue;
                var path = Path.GetFullPath(Path.Combine(dir, rel));
                if (!path.StartsWith(Path.GetFullPath(dir), StringComparison.OrdinalIgnoreCase)) continue;
                if (File.Exists(path)) list.Add((Path.GetFileName(dir), path));
                else if (Directory.Exists(path))
                    foreach (var f in Directory.GetFiles(path, "*.json", SearchOption.AllDirectories).OrderBy(f => f, StringComparer.Ordinal)) list.Add((Path.GetFileName(dir), f));
            }
        }
        return list;
    }
}
