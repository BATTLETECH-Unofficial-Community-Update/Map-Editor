// A made-up kit project and UCU install in a temporary folder: scenes are empty files, mods are small JSON files. No game data.
using UCU.MapKit.Mcp.Core;

namespace UCU.MapKit.Mcp.Tests;

public sealed class World : IDisposable
{
    public string Root { get; } = Path.Combine(Path.GetTempPath(), "mapkit-mcp-tests", Guid.NewGuid().ToString("N"));
    public string Project => Path.Combine(Root, "project");
    public string Ucu => Path.Combine(Root, "ucu");
    public string Mods => Path.Combine(Ucu, "Mods");
    public string Kit => Path.Combine(Root, "kit");

    public static string Fixture(string name) => Path.Combine(AppContext.BaseDirectory, "Fixtures", name);
    public static string FixtureText(string name) => File.ReadAllText(Fixture(name));

    public World()
    {
        Directory.CreateDirectory(Path.Combine(Project, "Assets"));
        Write(Path.Combine(Project, "ProjectSettings", "ProjectVersion.txt"), "m_EditorVersion: 7000.0.0b2\nm_EditorVersionWithRevision: 7000.0.0b2 (x)\n");
        Write(Path.Combine(Project, "Packages", "com.ucu.mapkit", "package.json"), "{ \"name\": \"com.ucu.mapkit\" }");
        Directory.CreateDirectory(Path.Combine(Project, "Assets", "MapKit", "Editor"));
        Directory.CreateDirectory(Mods);
        Write(Path.Combine(Kit, "package.json"), "{ \"name\": \"com.ucu.mapkit\" }");
        Write(Path.Combine(Kit, "Loader~", "mod.json"), "{ \"Name\": \"MapKitLoader\", \"Version\": \"0.4.0\" }");
        Directory.CreateDirectory(Path.Combine(Kit, "Editor~"));
    }

    public static void Write(string path, string text)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path, text);
    }

    /// <summary>Assets/MapKitMaps/&lt;id&gt;/&lt;id&gt;.unity; returns the scene file.</summary>
    public string Map(string id)
    {
        var scene = Path.Combine(Project, "Assets", "MapKitMaps", id, id + ".unity");
        Write(scene, "%YAML 1.1\n");
        return scene;
    }

    public string Built(string map)
    {
        var dir = Path.Combine(Project, "MapKitOutput", map);
        Write(Path.Combine(dir, "mod.json"), $"{{ \"Name\": \"{map}\", \"Enabled\": true, \"DependsOn\": [\"MapKitLoader\"], \"Manifest\": [{{\"Type\":\"ContractOverride\",\"Id\":\"c\",\"Path\":\"data/{map}_SimpleBattle_Patrol.json\"}}], \"MapKitUnity\": 7 }}");
        Write(Path.Combine(dir, KitFiles.MapFile), $"{{ \"id\": \"{map}\", \"displayName\": \"Test\", \"biome\": \"tundraFrozen\", \"tags\": [\"{map}\"], \"weight\": 1, \"layers\": [{{\"guid\":\"l1\",\"name\":\"SimpleBattle\",\"friendlyName\":\"Simple\",\"contractTypeId\":1,\"contractType\":\"SimpleBattle\"}}] }}");
        Write(Path.Combine(dir, "data", $"{map}_SimpleBattle_Patrol.json"), FixtureText("contract-good.json"));
        return dir;
    }

    public string InstallMap(string map)
    {
        var dir = Path.Combine(Mods, map);
        Write(Path.Combine(dir, "mod.json"), $"{{ \"Name\": \"{map}\", \"Enabled\": true, \"Manifest\": [{{\"Type\":\"ContractOverride\",\"Id\":\"c\",\"Path\":\"data/c.json\"}}], \"MapKitUnity\": 7 }}");
        Write(Path.Combine(dir, KitFiles.MapFile), $"{{ \"id\": \"{map}\" }}");
        Write(Path.Combine(dir, "data", "c.json"), FixtureText("contract-good.json"));
        return dir;
    }

    public string InstallPackage(string name, params string[] maps)
    {
        var dir = Path.Combine(Mods, name);
        Write(Path.Combine(dir, "mod.json"), $"{{ \"Name\": \"{name}\", \"MapKitUnity\": 7, \"Manifest\": [] }}");
        foreach (var m in maps) Write(Path.Combine(dir, "maps", m, KitFiles.MapFile), $"{{ \"id\": \"{m}\" }}");
        return dir;
    }

    public void InstallLoader(string version = "0.4.0")
    {
        Write(Path.Combine(Mods, "MapKitLoader", "mod.json"), $"{{ \"Name\": \"MapKitLoader\", \"Version\": \"{version}\" }}");
        Write(Path.Combine(Mods, "MapKitLoader", "MapKitLoader.dll"), "not a dll");
    }

    public void InstallGame()
    {
        Write(Path.Combine(Ucu, "BattleTech.exe"), "not an exe");
        Directory.CreateDirectory(Path.Combine(Ucu, "Managed"));
        Write(Path.Combine(Mods, "ModTek", "lib", "coreclr10", "0Harmony.dll"), "not a dll");
    }

    public string InstallMissionControl()
    {
        var mc = Path.Combine(Mods, "MissionControl");
        Write(Path.Combine(mc, "mod.json"), "{ \"Name\": \"MissionControl\", \"Version\": \"2.0.0\" }");
        File.Copy(Fixture("PatrolRoute.jsonc"), Path.Combine(Directory.CreateDirectory(Path.Combine(mc, "scenarioModules")).FullName, "PatrolRoute.jsonc"));
        return mc;
    }

    public KitConfig Config(bool ucu = true) => new()
    {
        Project = new Setting { Value = Project, Source = "test" },
        Ucu = ucu ? new Setting { Value = Ucu, Source = "test" } : new Setting(),
        Kit = new Setting { Value = Kit, Source = "test" },
    };

    /// <summary>A layout in the kit's own words.</summary>
    public static MissionLayout Layout(string map = "mapKit_test", string id = "standard")
    {
        var l = new MissionLayout { Map = map, Id = id, Name = "Standard route" };
        l.Spawns.Add(new LayoutSpawn { Id = "garrison", LanceSpawnerGuid = "guid-1", Position = new LayoutPoint { x = 120, z = -80 }, Heading = 180 });
        l.Patrols.Add(new LayoutPatrol { Id = "perimeter", Points = { new LayoutPoint { x = 0, z = 0 }, new LayoutPoint { x = 96, z = 0.5f } } });
        l.Zones.Add(new LayoutZone { Id = "gate", Position = new LayoutPoint { x = 48, z = -48 } });
        l.modulesText = "[{\"Module\":\"PatrolRoute\",\"With\":{\"LanceSpawnerGuid\":\"@spawns/garrison\",\"Patrol\":\"@patrols/perimeter\"}}]";
        return l;
    }

    public void Dispose()
    {
        try { Directory.Delete(Root, true); } catch (Exception) { }
    }
}
