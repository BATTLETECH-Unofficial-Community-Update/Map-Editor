// Mission layouts without Unity: the kit's Editor~/MissionLayout.cs, ported line for line where no scene is needed. The classes,
// the serializer settings and the text are the kit's, so a file written here is byte for byte what the Mission Layouts window
// writes, and the kit reads it back unchanged. Change this file with Editor~/MissionLayout.cs.
// Not ported: the checks that need the open scene (a spawn's lance spawner exists; all spawns on one encounter layer). They are
// reported as not checked; with the Editor bridge on, map_check runs the kit's own.
using System.Text.RegularExpressions;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;

namespace UCU.MapKit.Mcp.Core;

// ---- The kit's classes (Editor~/MissionLayout.cs), without Unity's Vector3 ----

[Serializable]
public class LayoutPoint
{
    public float x, z;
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
    public string Transit = "Circuit";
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
    [JsonIgnore] public string modulesText = "[]";
    public JArray Modules { get => JArray.Parse(modulesText); set => modulesText = value.ToString(); }
}

public sealed class LayoutCheck
{
    public List<string> Problems { get; } = new();
    public List<string> NotChecked { get; } = new();
}

public static class MissionLayouts
{
    public const string FolderName = "missionLayouts";
    public const string BackupFolder = "backups~";
    public const int BackupsKept = 10;
    static readonly JsonSerializerSettings Settings = new JsonSerializerSettings { MissingMemberHandling = MissingMemberHandling.Error };
    static readonly Regex Reference = new Regex(@"^@(\w+)/(.+)$");
    public static readonly Regex FileSafeId = new Regex(@"^[A-Za-z0-9_-]+$");

    /// <summary>&lt;scene folder&gt;/missionLayouts.</summary>
    public static string Folder(string sceneFile) => Path.Combine(Path.GetDirectoryName(sceneFile)!, FolderName);
    public static string FileOf(string sceneFile, MissionLayout layout) => Path.Combine(Folder(sceneFile), layout.Id + ".json");

    /// <summary>The map's layout files, in the kit's order (ordinal), backups~ not included.</summary>
    public static string[] Files(string sceneFile) =>
        !Directory.Exists(Folder(sceneFile)) ? new string[0] : Directory.GetFiles(Folder(sceneFile), "*.json").OrderBy(f => f, StringComparer.Ordinal).ToArray();

    public static MissionLayout Read(string file) => Parse(File.ReadAllText(file));

    public static MissionLayout Parse(string text)
    {
        var layout = JsonConvert.DeserializeObject<MissionLayout>(text, Settings) ?? throw new JsonException("The file is empty.");
        if (layout.Version != MissionLayout.CurrentVersion) throw new JsonException($"Layout version {layout.Version} is not supported; this kit writes version {MissionLayout.CurrentVersion}.");
        return layout;
    }

    public static string Text(MissionLayout layout) => JsonConvert.SerializeObject(layout, Formatting.Indented) + "\n";

    public sealed class WriteResult
    {
        public string File = "";
        public string? Backup;
        public bool Changed;
    }

    /// <summary>The kit's Write: the map is the scene's name; a changed file is backed up first. The id must be file-safe here
    /// (the window checks it before Save; the server takes ids from an assistant, so it refuses one that could leave the folder).</summary>
    public static WriteResult Write(string sceneFile, MissionLayout layout, Func<DateTime>? now = null)
    {
        if (!FileSafeId.IsMatch(layout.Id ?? "")) throw new KitException("The layout's Id needs letters, numbers, - or _ only.");
        layout.Map = Path.GetFileNameWithoutExtension(sceneFile);
        Directory.CreateDirectory(Folder(sceneFile));
        var file = FileOf(sceneFile, layout);
        var text = Text(layout);
        var r = new WriteResult { File = file, Changed = !File.Exists(file) || File.ReadAllText(file) != text };
        if (File.Exists(file) && File.ReadAllText(file) != text) r.Backup = Backup(file, (now ?? (() => DateTime.Now))());
        File.WriteAllText(file, text);
        return r;
    }

    static string Backup(string file, DateTime now)
    {
        var folder = Path.Combine(Path.GetDirectoryName(file)!, BackupFolder);
        var id = Path.GetFileNameWithoutExtension(file);
        Directory.CreateDirectory(folder);
        var backup = Path.Combine(folder, $"{id}.{now:yyyyMMdd-HHmmss-fff}.json");
        File.Copy(file, backup);
        foreach (var old in Directory.GetFiles(folder, id + ".*.json").OrderByDescending(f => f, StringComparer.Ordinal).Skip(BackupsKept)) File.Delete(old);
        return backup;
    }

    public static string[] Backups(string sceneFile, string id)
    {
        var folder = Path.Combine(Folder(sceneFile), BackupFolder);
        return !Directory.Exists(folder) ? new string[0] : Directory.GetFiles(folder, id + ".*.json").OrderByDescending(f => f, StringComparer.Ordinal).ToArray();
    }

    /// <summary>The kit's Problems, word for word, without the open scene: the lance-spawner and encounter-layer checks are listed
    /// in NotChecked instead.</summary>
    public static LayoutCheck Problems(string mapName, MissionLayout layout)
    {
        var c = new LayoutCheck();
        var problems = c.Problems;
        if (layout.Map != mapName) problems.Add($"it is for map \"{layout.Map}\", not \"{mapName}\". Open it in Mission Layouts and save it.");
        if (!FileSafeId.IsMatch(layout.Id ?? "")) problems.Add("its id needs letters, numbers, - or _ only.");

        var ids = new HashSet<string>();
        void Add(string kind, string id)
        {
            if (string.IsNullOrWhiteSpace(id)) problems.Add($"one of its {kind} has no id.");
            else if (!ids.Add($"{kind}/{id}")) problems.Add($"two of its {kind} are called \"{id}\".");
        }
        foreach (var s in layout.Spawns)
        {
            Add("spawns", s.Id);
            c.NotChecked.Add($"spawn \"{s.Id}\": that the map has lance spawner {s.LanceSpawnerGuid} (needs the open scene)");
        }
        if (layout.Spawns.Count > 1) c.NotChecked.Add("that all its spawns are on one encounter layer (needs the open scene)");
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
            foreach (var text in layout.Modules.DescendantsAndSelf().OfType<JValue>().Where(v => v.Type == JTokenType.String).Select(v => (string)v!))
            {
                var m = Reference.Match(text);
                if (m.Success && m.Groups[1].Value != "self" && !ids.Contains($"{m.Groups[1].Value}/{m.Groups[2].Value}")) problems.Add($"its modules refer to {text}, which the layout does not have.");
            }
        }
        catch (JsonException e) { problems.Add("its modules are not a JSON array: " + e.Message); }
        return c;
    }

    /// <summary>The kit's SendTo, for a layout already saved in the project: copies its file into the map's mod in a UCU install,
    /// over the one there (delete, then copy). Returns the file it wrote.</summary>
    public static string SendTo(string install, string sceneFile, string id)
    {
        if (!FileSafeId.IsMatch(id ?? "")) throw new KitException("A layout id has letters, numbers, - or _ only.");
        var source = Path.Combine(Folder(sceneFile), id + ".json");
        if (!File.Exists(source)) throw new KitException($"The map has no saved layout \"{id}\" ({source}). Save it first.");
        try { Read(source); }
        catch (JsonException e) { throw new KitException($"The saved layout {source} does not read: {e.Message} Fix it before sending it."); }
        var map = Path.GetFileNameWithoutExtension(sceneFile);
        var mods = Path.Combine(install, "Mods");
        var folder = InstalledLayoutFolder(mods, map);
        if (folder == null) throw new KitException($"{map} is not installed in {mods}. Use Test Map in UCU, or Build Mod and copy its folder there.");
        var target = Path.Combine(folder, id + ".json");
        Directory.CreateDirectory(folder);
        File.Delete(target); // delete, then copy: never write through a link
        File.Copy(source, target);
        return target;
    }

    /// <summary>Where Send to game puts a map's layouts: &lt;Mods&gt;/&lt;map&gt;/mcData/missionLayouts for the map's own mod, else
    /// &lt;package&gt;/mcData/missionLayouts/&lt;map&gt; for the first package that holds it; null when it is not installed.</summary>
    public static string? InstalledLayoutFolder(string mods, string map) =>
        File.Exists(Path.Combine(mods, map, KitFiles.MapFile)) ? Path.Combine(mods, map, "mcData", FolderName)
        : !Directory.Exists(mods) ? null
        : Directory.GetDirectories(mods).Where(mod => File.Exists(Path.Combine(mod, KitFiles.MapsFolder, map, KitFiles.MapFile))).Select(mod => Path.Combine(mod, "mcData", FolderName, map)).FirstOrDefault();
}

/// <summary>File and folder names the kit's Build Mod, Map package and MapKitLoader share.</summary>
public static class KitFiles
{
    public const string MapFile = "mapkit-map.json";       // BuildMod.MapFile
    public const string MapsFolder = "maps";                // MapPackage.MapsFolder
    public const string LoaderMod = "MapKitLoader";         // BuildMod.LoaderMod
    public const string Output = "MapKitOutput";
    public const string MapsRoot = "Assets/MapKitMaps";     // TemplateGenerator's folder
    public const string ContractManifestType = "ContractOverride"; // ContractWriter.ManifestType
    public const string FacilityManifestType = "UcpFacilityMap";   // UCP-Maps docs/facilities.md
}
