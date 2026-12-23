// What is where: the kit project's maps, the mods Build Mod made, and what a UCU install's Mods folder holds. Read only.
using Newtonsoft.Json.Linq;

namespace UCU.MapKit.Mcp.Core;

public sealed class MapInfo
{
    public string Id { get; set; } = "";
    public string Scene { get; set; } = "";
    public List<string> Layouts { get; set; } = new();
    public bool Built { get; set; }
    public DateTime? BuiltAt { get; set; }
    public List<string> InstalledIn { get; set; } = new();
}

public sealed class LayerRow
{
    public string? Guid { get; set; }
    public string? Name { get; set; }
    public string? FriendlyName { get; set; }
    public string? ContractType { get; set; }
    public int? ContractTypeId { get; set; }
}

public sealed class MapRow
{
    public string? Id { get; set; }
    public string? DisplayName { get; set; }
    public string? Biome { get; set; }
    public List<string> Tags { get; set; } = new();
    public List<LayerRow> Layers { get; set; } = new();
    public string? Error { get; set; }
}

public sealed class BuiltMod
{
    public string Name { get; set; } = "";
    public string Folder { get; set; } = "";
    /// <summary>map, package, loader or other.</summary>
    public string Kind { get; set; } = "other";
    public int? MapKitUnity { get; set; }
    public List<string> Maps { get; set; } = new();
    public List<MapRow> MapRows { get; set; } = new();
    public int Files { get; set; }
    public DateTime Modified { get; set; }
    public List<string> MissionLayouts { get; set; } = new();
}

public sealed class InstalledMod
{
    public string Folder { get; set; } = "";
    public string? Name { get; set; }
    public string? Version { get; set; }
    public bool Enabled { get; set; } = true;
    public string? EnabledFrom { get; set; }
    public int? MapKitUnity { get; set; }
    public List<string> KitMaps { get; set; } = new();
    public List<string> McData { get; set; } = new();
    public string? Error { get; set; }
}

public static class Discovery
{
    /// <summary>Every map scene under Assets/MapKitMaps, ordered by id.</summary>
    public static List<(string Id, string Scene)> MapScenes(string project)
    {
        var root = Path.Combine(project, KitFiles.MapsRoot);
        if (!Directory.Exists(root)) return new();
        return Directory.GetFiles(root, "*.unity", SearchOption.AllDirectories)
            .Where(f => !f.Split(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar).Any(p => p.EndsWith('~')))
            .Select(f => (Path.GetFileNameWithoutExtension(f), f)).OrderBy(m => m.Item1, StringComparer.Ordinal).ToList();
    }

    /// <summary>The scene file of map <paramref name="map"/>; a clear error when the id is not a map of this project.</summary>
    public static string SceneOf(string project, string map)
    {
        if (!MissionLayouts.FileSafeId.IsMatch(map ?? "")) throw new KitException("A map id is the scene's file name: letters, numbers, - and _ only.");
        var found = MapScenes(project).Where(m => m.Id == map).ToList();
        if (found.Count == 0)
        {
            var all = MapScenes(project).Select(m => m.Id).ToList();
            throw new KitException($"The project has no map \"{map}\" under {KitFiles.MapsRoot}. " + (all.Count == 0 ? "It has no maps yet." : "Its maps: " + string.Join(", ", all) + "."));
        }
        if (found.Count > 1) throw new KitException($"The project has {found.Count} scenes named {map}.unity: {string.Join(", ", found.Select(f => Rel(project, f.Scene)))}. Rename one: a map id must be unique.");
        return found[0].Scene;
    }

    public static string Rel(string root, string path) => Path.GetRelativePath(root, path).Replace('\\', '/');

    public static List<MapInfo> Maps(string project, string? mods)
    {
        var output = Path.Combine(project, KitFiles.Output);
        var installed = mods != null && Directory.Exists(mods) ? InstalledMods(mods) : new List<InstalledMod>();
        return MapScenes(project).Select(m =>
        {
            var builtFile = Path.Combine(output, m.Id, KitFiles.MapFile);
            return new MapInfo
            {
                Id = m.Id,
                Scene = Rel(project, m.Scene),
                Layouts = MissionLayouts.Files(m.Scene).Select(Path.GetFileNameWithoutExtension).ToList()!,
                Built = File.Exists(builtFile) && File.Exists(Path.Combine(output, m.Id, "mod.json")),
                BuiltAt = File.Exists(builtFile) ? File.GetLastWriteTime(builtFile) : null,
                InstalledIn = installed.Where(i => i.KitMaps.Contains(m.Id)).Select(i => i.Folder).ToList(),
            };
        }).ToList();
    }

    public static MapRow ReadMapRow(string file)
    {
        try
        {
            var j = JObject.Parse(File.ReadAllText(file));
            return new MapRow
            {
                Id = (string?)j["id"],
                DisplayName = (string?)j["displayName"],
                Biome = (string?)j["biome"],
                Tags = j["tags"] is JArray t ? t.Values<string>().Where(s => s != null).Select(s => s!).ToList() : new(),
                Layers = j["layers"] is JArray l ? l.OfType<JObject>().Select(r => new LayerRow
                {
                    Guid = (string?)r["guid"], Name = (string?)r["name"], FriendlyName = (string?)r["friendlyName"],
                    ContractType = (string?)r["contractType"], ContractTypeId = (int?)r["contractTypeId"],
                }).ToList() : new(),
            };
        }
        catch (Exception e) { return new MapRow { Error = $"{file} does not read: {e.Message}" }; }
    }

    static int? ReadInt(string file, string field)
    {
        try { return File.Exists(file) ? (int?)JObject.Parse(File.ReadAllText(file))[field] : null; }
        catch (Exception) { return null; }
    }

    public static List<BuiltMod> BuiltMods(string project)
    {
        var output = Path.Combine(project, KitFiles.Output);
        if (!Directory.Exists(output)) return new();
        var list = new List<BuiltMod>();
        foreach (var dir in Directory.GetDirectories(output).OrderBy(d => d, StringComparer.Ordinal))
        {
            var name = Path.GetFileName(dir);
            var b = new BuiltMod { Name = name, Folder = Rel(project, dir), MapKitUnity = ReadInt(Path.Combine(dir, "mod.json"), "MapKitUnity") };
            if (name == "_loader") { b.Kind = "loader"; b.Maps.Clear(); }
            else if (name == "retail-maps") b.Kind = "retail extraction work";
            else if (File.Exists(Path.Combine(dir, KitFiles.MapFile)))
            {
                b.Kind = "map";
                b.Maps.Add(name);
                b.MapRows.Add(ReadMapRow(Path.Combine(dir, KitFiles.MapFile)));
            }
            else if (Directory.Exists(Path.Combine(dir, KitFiles.MapsFolder)))
            {
                b.Kind = "package";
                foreach (var m in Directory.GetDirectories(Path.Combine(dir, KitFiles.MapsFolder)).OrderBy(d => d, StringComparer.Ordinal))
                {
                    b.Maps.Add(Path.GetFileName(m));
                    if (File.Exists(Path.Combine(m, KitFiles.MapFile))) b.MapRows.Add(ReadMapRow(Path.Combine(m, KitFiles.MapFile)));
                }
            }
            if (b.Kind is "map" or "package" or "loader")
            {
                var files = Directory.GetFiles(dir, "*", SearchOption.AllDirectories);
                b.Files = files.Length;
                b.Modified = files.Length == 0 ? Directory.GetLastWriteTime(dir) : files.Max(File.GetLastWriteTime);
                var layouts = Path.Combine(dir, "mcData", MissionLayouts.FolderName);
                if (Directory.Exists(layouts)) b.MissionLayouts = Directory.GetFiles(layouts, "*.json", SearchOption.AllDirectories).Select(f => Rel(layouts, f)).OrderBy(f => f, StringComparer.Ordinal).ToList();
            }
            else b.Modified = Directory.GetLastWriteTime(dir);
            list.Add(b);
        }
        return list;
    }

    /// <summary>The mods in a Mods folder, in the order the loader scans them (by folder name, case ignored).</summary>
    public static List<InstalledMod> InstalledMods(string mods)
    {
        var dirs = Directory.GetDirectories(mods);
        Array.Sort(dirs, StringComparer.OrdinalIgnoreCase);
        return dirs.Select(ReadInstalled).ToList();
    }

    public static InstalledMod ReadInstalled(string dir)
    {
        var m = new InstalledMod { Folder = Path.GetFileName(dir) };
        try
        {
            var modJson = Path.Combine(dir, "mod.json");
            if (File.Exists(modJson))
            {
                var j = JObject.Parse(File.ReadAllText(modJson));
                m.Name = (string?)j["Name"];
                m.Version = (string?)j["Version"];
                m.MapKitUnity = (int?)j["MapKitUnity"];
            }
            // MapKitLoader's ModEnabled: modstate.json first, then mod.json; default on.
            foreach (var name in new[] { "modstate.json", "mod.json" })
            {
                var path = Path.Combine(dir, name);
                if (!File.Exists(path)) continue;
                var token = JObject.Parse(File.ReadAllText(path))["Enabled"];
                if (token != null) { m.Enabled = (bool)token; m.EnabledFrom = name; break; }
            }
        }
        catch (Exception e) { m.Error = e.Message; }
        if (File.Exists(Path.Combine(dir, KitFiles.MapFile))) m.KitMaps.Add(Path.GetFileName(dir));
        var maps = Path.Combine(dir, KitFiles.MapsFolder);
        if (Directory.Exists(maps))
            foreach (var d in Directory.GetDirectories(maps).OrderBy(d => d, StringComparer.OrdinalIgnoreCase))
                if (File.Exists(Path.Combine(d, KitFiles.MapFile))) m.KitMaps.Add(Path.GetFileName(d));
        var mc = Path.Combine(dir, "mcData");
        if (Directory.Exists(mc)) m.McData = Directory.GetDirectories(mc).Select(Path.GetFileName).OrderBy(n => n, StringComparer.Ordinal).ToList()!;
        return m;
    }

    /// <summary>The installed mod folders that hold map <paramref name="map"/> (its own mod, or packages).</summary>
    public static List<string> ModsHolding(string mods, string map) =>
        !Directory.Exists(mods) ? new() : InstalledMods(mods).Where(m => m.KitMaps.Contains(map)).Select(m => Path.Combine(mods, m.Folder)).ToList();

    /// <summary>The folder of a map inside an installed mod: the mod itself, or its maps/&lt;map&gt;.</summary>
    public static string MapFolderIn(string modDir, string map) =>
        File.Exists(Path.Combine(modDir, KitFiles.MapFile)) && Path.GetFileName(modDir) == map ? modDir : Path.Combine(modDir, KitFiles.MapsFolder, map);

    /// <summary>The MissionControl mod's folder: the mod whose mod.json is named MissionControl.</summary>
    public static string? MissionControlDir(string mods)
    {
        if (!Directory.Exists(mods)) return null;
        foreach (var d in Directory.GetDirectories(mods).OrderBy(d => d, StringComparer.OrdinalIgnoreCase))
        {
            var f = Path.Combine(d, "mod.json");
            try { if (File.Exists(f) && string.Equals((string?)JObject.Parse(File.ReadAllText(f))["Name"], "MissionControl", StringComparison.OrdinalIgnoreCase)) return d; }
            catch (Exception) { }
        }
        var byName = Path.Combine(mods, "MissionControl");
        return Directory.Exists(byName) ? byName : null;
    }

    /// <summary>The version in a mod.json, or null.</summary>
    public static string? ModVersion(string modJson)
    {
        try { return File.Exists(modJson) ? (string?)JObject.Parse(File.ReadAllText(modJson))["Version"] : null; }
        catch (Exception) { return null; }
    }

    /// <summary>Compares dotted versions (0.4.0 &lt; 0.10.0); unparsable parts compare as text.</summary>
    public static int CompareVersions(string a, string b)
    {
        var x = a.Split('.', '-'); var y = b.Split('.', '-');
        for (int i = 0; i < Math.Max(x.Length, y.Length); i++)
        {
            var p = i < x.Length ? x[i] : "0"; var q = i < y.Length ? y[i] : "0";
            int c = int.TryParse(p, out var pi) && int.TryParse(q, out var qi) ? pi.CompareTo(qi) : string.CompareOrdinal(p, q);
            if (c != 0) return c;
        }
        return 0;
    }
}
