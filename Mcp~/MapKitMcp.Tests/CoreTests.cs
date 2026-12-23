using System.Diagnostics;
using Newtonsoft.Json.Linq;
using UCU.MapKit.Mcp.Core;
using Xunit;

namespace UCU.MapKit.Mcp.Tests;

public class DiscoveryTests
{
    [Fact]
    public void Maps_built_mods_and_installs()
    {
        using var w = new World();
        var scene = w.Map("mapKit_test");
        w.Map("mapKit_two");
        MissionLayouts.Write(scene, World.Layout());
        w.Built("mapKit_test");
        w.InstallPackage("myMaps", "mapKit_two");
        w.InstallMap("mapKit_test");
        World.Write(Path.Combine(w.Mods, "mapKit_test", "modstate.json"), "{ \"Enabled\": false }");

        var maps = Discovery.Maps(w.Project, w.Mods);
        Assert.Equal(new[] { "mapKit_test", "mapKit_two" }, maps.Select(m => m.Id));
        Assert.Equal(new[] { "standard" }, maps[0].Layouts);
        Assert.True(maps[0].Built);
        Assert.False(maps[1].Built);
        Assert.Equal(new[] { "mapKit_test" }, maps[0].InstalledIn);
        Assert.Equal(new[] { "myMaps" }, maps[1].InstalledIn);

        var built = Discovery.BuiltMods(w.Project).Single();
        Assert.Equal("map", built.Kind);
        Assert.Equal("SimpleBattle", built.MapRows[0].Layers[0].ContractType);
        Assert.Equal(7, built.MapKitUnity);

        var installed = Discovery.InstalledMods(w.Mods);
        var own = installed.Single(m => m.Folder == "mapKit_test");
        Assert.False(own.Enabled);
        Assert.Equal("modstate.json", own.EnabledFrom);
        Assert.Equal(new[] { "mapKit_two" }, installed.Single(m => m.Folder == "myMaps").KitMaps);
    }

    [Fact]
    public void SceneOf_names_the_maps_it_has()
    {
        using var w = new World();
        w.Map("mapKit_test");
        Assert.Contains("mapKit_test", Assert.Throws<KitException>(() => Discovery.SceneOf(w.Project, "nope")).Message);
        Assert.Throws<KitException>(() => Discovery.SceneOf(w.Project, "../x"));
    }

    [Theory]
    [InlineData("0.4.0", "0.10.0", -1)]
    [InlineData("0.4.0", "0.4.0", 0)]
    [InlineData("1.0", "0.9.9", 1)]
    public void Versions_compare_by_number(string a, string b, int sign) => Assert.Equal(sign, Math.Sign(Discovery.CompareVersions(a, b)));

    [Fact]
    public void Config_takes_args_then_environment_then_the_package_project()
    {
        using var w = new World();
        var env = new Dictionary<string, string?> { ["MAPKIT_UCU"] = w.Ucu, ["MAPKIT_PROJECT"] = "C:\\elsewhere" };
        var c = KitConfig.FromArgs(new[] { "--project", w.Project, "--kit=" + w.Kit }, k => env.GetValueOrDefault(k), () => null);
        Assert.Equal(w.Project, c.Project.Value);
        Assert.Equal("--project", c.Project.Source);
        Assert.Equal(w.Ucu, c.Ucu.Value);
        Assert.Equal("MAPKIT_UCU", c.Ucu.Source);
        Assert.Equal(w.Kit, c.Kit.Value);

        var inPackage = Path.Combine(w.Project, "Packages", "com.ucu.mapkit");
        var d = KitConfig.FromArgs(new[] { "--kit", inPackage }, _ => null, () => "D:\\UCU");
        Assert.Equal(w.Project, d.Project.Value);
        Assert.Equal("D:\\UCU", d.Ucu.Value);
        Assert.Contains("EditorPrefs", d.Ucu.Source);
    }
}

public class ScenarioModuleTests
{
    static ModuleCatalog Catalog(World w)
    {
        w.InstallMissionControl();
        var other = Path.Combine(w.Mods, "Extras", "mcData", "scenarioModules");
        Directory.CreateDirectory(other);
        File.Copy(World.Fixture("Alarm.jsonc"), Path.Combine(other, "Alarm.jsonc"));
        File.Copy(World.Fixture("PatrolRoute.jsonc"), Path.Combine(other, "PatrolRoute-copy.jsonc"));
        World.Write(Path.Combine(other, "broken.json"), "{ not json");
        return ScenarioModules.Load(w.Mods);
    }

    [Fact]
    public void Load_reads_modules_in_MissionControls_order()
    {
        using var w = new World();
        var cat = Catalog(w);
        Assert.Equal("PatrolRoute", cat.Modules[0].Key);
        Assert.Equal("MissionControl", cat.Modules[0].Mod);
        Assert.Equal("Test module: sends a lance along a patrol.", cat.Modules[0].Description);
        var p = cat.Modules[0].Parameters;
        Assert.True(p.Single(x => x.Name == "Patrol").Required);
        Assert.Equal("Required. \"@patrols/<id>\"", p.Single(x => x.Name == "Patrol").Note);
        Assert.Equal("false", p.Single(x => x.Name == "Sprint").Default);
        Assert.Contains("keeps the first", cat.Modules.Single(m => m.File.EndsWith("PatrolRoute-copy.jsonc")).Skipped);
        Assert.Contains("does not read", cat.Modules.Single(m => m.File.EndsWith("broken.json")).Skipped);
        Assert.NotNull(cat.Find("Alarm"));
    }

    [Fact]
    public void Load_obeys_MissionControls_search_setting()
    {
        using var w = new World();
        var mc = w.InstallMissionControl();
        World.Write(Path.Combine(w.Mods, "Extras", "mcData", "scenarioModules", "Alarm.jsonc"), World.FixtureText("Alarm.jsonc"));
        World.Write(Path.Combine(mc, "settings.json"), "{ // comments are allowed\n \"CustomData\": { \"Search\": false } }");
        Assert.Null(ScenarioModules.Load(w.Mods).Find("Alarm"));
    }

    [Fact]
    public void Check_finds_what_MissionControl_refuses()
    {
        using var w = new World();
        var cat = Catalog(w);
        var layout = JObject.Parse(MissionLayouts.Text(World.Layout()));
        Assert.Empty(ScenarioModules.Check(layout, null, cat.Find));

        var contract = JArray.Parse("""
            [ { "Module": "PatrolRoute", "With": { "LanceSpawnerGuid": "@spawns/nobody", "Patrol": "@patrols/perimeter", "Speed": 3 } },
              { "Module": "Teleporter" },
              { "Module": "Alarm" },
              { "Module": "Alarm", "Id": "second", "With": { "Zone": "@zones/gate", "Rounds": 0 } } ]
            """);
        var problems = ScenarioModules.Check(layout, contract, cat.Find);
        Assert.Equal(new[]
        {
            "Scenario module 'PatrolRoute' has no parameter 'Speed'",
            "Scenario module 'Teleporter' is not installed",
            "Scenario module 'Alarm' needs a value for 'Zone'",
            "Delay 'wait' needs a Time or Rounds or Phases above 0, or it never ends",
        }, problems);

        var refs = JArray.Parse("""[ { "Module": "PatrolRoute", "With": { "LanceSpawnerGuid": "@spawns/nobody", "Patrol": "@patrols/perimeter" } } ]""");
        Assert.Equal(new[] { "Scenario module 'PatrolRoute' refers to '@spawns/nobody', which the layout does not define" }, ScenarioModules.Check(layout, refs, cat.Find));

        var dup = JArray.Parse("""[ { "Module": "Alarm" }, { "Module": "Alarm" } ]""");
        Assert.Equal(new[] { "Duplicate scenario module Id 'Alarm'" }, ScenarioModules.Check(null, dup, cat.Find));
    }
}

public class FacilityTests
{
    [Fact]
    public void A_good_map_passes()
    {
        var c = FacilityMaps.Check(World.FixtureText("facility-good.json"));
        Assert.Empty(c.Problems);
        Assert.Equal("mapKit_test", c.MapId);
        Assert.Equal(4, c.Nodes.Count);
    }

    [Fact]
    public void Every_problem_is_listed()
    {
        var p = FacilityMaps.Check(World.FixtureText("facility-bad.json")).Problems;
        string[] expected =
        {
            "the map has an unknown field 'MapID' (did you mean 'MapId'?)",
            "the map is missing 'MapId'",
            "two nodes share the Id 'a'",
            "link 'l' (To) names node 'nowhere', which the file does not have",
            "node 'a' can't have both OverheatRounds and WhenUnsupplied, which acts at once",
            "node 'a' needs a Service other than power, and a link that supplies it, to overheat",
            "node 'a' needs an ObjectGuid to be jammed, sabotaged or set on fire",
            "node 'a' needs FireRounds above 0",
            "node 'b': WhenUnsupplied is 'Explode'; it is one of None, Shutdown, LightsOut, Open",
            "node 'b' needs an ObjectGuid to be jammed, sabotaged or set on fire",
            "sabotage 's' does nothing: give it CutsLinks or DisablesNode",
            "sabotage 's' needs Rounds and RadiusMeters above 0",
            "light 'dark' needs a RadiusMeters above 0",
            "IFF window 1 needs Rounds above 0",
            "IFF window 1 lists no LanceSpawnerGuids",
        };
        foreach (var e in expected) Assert.Contains(e, p);
    }

    [Fact]
    public void Installed_maps_come_from_the_manifest()
    {
        using var w = new World();
        var mod = Path.Combine(w.Mods, "MyFacilities");
        World.Write(Path.Combine(mod, "mod.json"), "{ \"Name\": \"MyFacilities\", \"Manifest\": [ { \"Type\": \"UcpFacilityMap\", \"Path\": \"facilities\" }, { \"Type\": \"UcpFacilityMap\", \"Path\": \"../escape\" } ] }");
        World.Write(Path.Combine(mod, "facilities", "a.json"), World.FixtureText("facility-good.json"));
        var found = FacilityMaps.Installed(w.Mods);
        Assert.Single(found);
        Assert.Equal("MyFacilities", found[0].Mod);
    }
}

public class ContractTests
{
    static (JObject?, string?) Layouts(string map, string id) =>
        map == "mapKit_test" && id == "standard" ? (JObject.Parse(MissionLayouts.Text(World.Layout())), "test") : (null, null);

    [Fact]
    public void Read_finds_the_map_tag_and_the_block()
    {
        var c = Contracts.Read(World.FixtureText("contract-good.json"));
        Assert.Equal("mapKit_test_SimpleBattle_Patrol", c.Id);
        Assert.Equal(new[] { "mapKit_test" }, c.RequiresMapTags);
        Assert.Equal("standard", c.MissionLayout);
        Assert.Equal(1, c.ScenarioModules);
    }

    [Fact]
    public void Check_passes_a_good_contract_and_lists_a_bad_ones_problems()
    {
        using var w = new World();
        w.InstallMissionControl();
        var cat = ScenarioModules.Load(w.Mods);
        var good = Contracts.Check(World.FixtureText("contract-good.json"), null, null, Layouts, cat);
        Assert.Equal("mapKit_test", good.Map);
        Assert.Empty(good.Problems);

        var bad = Contracts.Check(World.FixtureText("contract-bad.json"), null, null, Layouts, cat);
        Assert.Contains("Scenario module 'PatrolRoute' has no parameter 'Speed'", bad.Problems);
        Assert.Contains("Scenario module 'Teleporter' is not installed", bad.Problems);
        Assert.Contains("Scenario module 'Alarm' is not installed", bad.Problems);

        var other = Contracts.Check(World.FixtureText("contract-good.json"), null, "mapKit_two", Layouts, cat);
        Assert.Contains("Map 'mapKit_two' has no mission layout 'standard'", other.Problems);
        Assert.Contains(other.Problems, p => p.Contains("never offers it on mapKit_two"));

        var noInstall = Contracts.Check(World.FixtureText("contract-good.json"), null, null, Layouts, null);
        Assert.Contains(noInstall.NotChecked, n => n.Contains("scenario modules"));
    }
}

public class LogTests
{
    [Fact]
    public void Loader_log_for_one_map()
    {
        using var w = new World();
        File.Copy(World.Fixture("MapKitLoader.log"), Path.Combine(Directory.CreateDirectory(Path.Combine(w.Mods, "MapKitLoader")).FullName, "MapKitLoader.log"));
        var r = Logs.Loader(w.Mods, "mapKit_test", 200);
        Assert.DoesNotContain(r.Lines, l => l.Contains("mapKit_test_two"));
        Assert.Contains(r.Lines, l => l.StartsWith("PATCH"));
        Assert.Contains(r.Lines, l => l.StartsWith("LAUNCH_STOP"));
        Assert.Equal(true, r.Summary["registered"]);
        Assert.Equal(2, r.Summary["layers"]);
        Assert.Equal(2, r.Errors); // one skip, one launch stop
        Assert.Equal(3, Logs.Loader(w.Mods, "mapKit_test", 3).Lines.Count);
    }

    [Fact]
    public void MissionControl_log_keeps_stack_traces_of_matching_lines()
    {
        using var w = new World();
        var mc = w.InstallMissionControl();
        File.Copy(World.Fixture("output.log"), Path.Combine(mc, "output.log"));
        var r = Logs.MissionControl(mc, new[] { "mapKit_test_SimpleBattle_Patrol" }, scenarioLines: false, 200);
        Assert.Equal(4, r.Lines.Count); // the error, its two stack lines, the built line
        Assert.Equal(1, r.Errors);
        var all = Logs.MissionControl(mc, new[] { "nothing-matches" }, scenarioLines: true, 200);
        Assert.Contains(all.Lines, l => l.StartsWith("[DataManager.LoadScenarioFiles]"));
        Assert.DoesNotContain(all.Lines, l => l.Contains("unrelated"));
    }
}

public class GameTests
{
    [Fact]
    public void Start_runs_the_installed_game_with_the_kits_arguments()
    {
        using var w = new World();
        w.InstallGame();
        w.InstallLoader();
        w.InstallMap("mapKit_test");
        ProcessStartInfo? seen = null;
        var r = Game.Start(w.Ucu, "mapKit_test", "Simple Battle", true, "0.4.0", i => { seen = i; return 42; }, () => false);
        Assert.Equal(42, r.ProcessId);
        Assert.Equal(new[] { "-ucuMap", "mapKit_test", "-ucuContract", "Simple Battle" }, seen!.ArgumentList);
        Assert.Equal(w.Ucu, seen.WorkingDirectory);
        Assert.Equal("1", seen.Environment["UCU_MAPKIT_TESTMAP"]);
        Assert.False(seen.UseShellExecute);
    }

    [Fact]
    public void Start_refuses_what_would_fail()
    {
        using var w = new World();
        w.InstallGame();
        Func<ProcessStartInfo, int?> never = _ => throw new Exception("must not start");
        Assert.Contains("not installed", Assert.Throws<KitException>(() => Game.Start(w.Ucu, "mapKit_test", null, true, "0.4.0", never, () => false)).Message);
        w.InstallMap("mapKit_test");
        Assert.Contains("MapKitLoader is not installed", Assert.Throws<KitException>(() => Game.Start(w.Ucu, "mapKit_test", null, true, "0.4.0", never, () => false)).Message);
        w.InstallLoader("0.3.0");
        Assert.Contains("older than the kit's 0.4.0", Assert.Throws<KitException>(() => Game.Start(w.Ucu, "mapKit_test", null, true, "0.4.0", never, () => false)).Message);
        w.InstallLoader("0.4.0");
        Assert.Contains("already running", Assert.Throws<KitException>(() => Game.Start(w.Ucu, "mapKit_test", null, true, "0.4.0", never, () => true)).Message);
        Assert.Throws<KitException>(() => Game.Start(w.Ucu, "mapKit_test", "x\" -evil", true, "0.4.0", never, () => false));
        Assert.Throws<KitException>(() => Game.Start(w.Ucu, "../x", null, true, "0.4.0", never, () => false));
    }
}

public class DoctorTests
{
    [Fact]
    public void Doctor_reports_each_check_and_runs_the_kits_doctor()
    {
        using var w = new World();
        w.InstallGame();
        w.InstallLoader("0.3.0");
        World.Write(Path.Combine(w.Kit, "setup", "doctor.ps1"), "# test");
        var ran = new List<string>();
        var saved = Doctor.Run;
        Doctor.Run = (exe, args, _) =>
        {
            ran.Add(exe + " " + string.Join(" ", args));
            return exe switch { "dotnet" => (0, "10.0.405 [C:\\sdk]\n8.0.428 [C:\\sdk]\n"), "py" => (0, "Python 3.13.14"), _ => (1, "Setup: 1 check failed") };
        };
        try
        {
            var r = Doctor.Check(w.Config());
            Assert.Equal("ok", r.Checks.Single(c => c.Name == "project Unity version").Status);
            Assert.Equal("problem", r.Checks.Single(c => c.Name == "MapKitLoader").Status);
            Assert.Equal("warning", r.Checks.Single(c => c.Name == "MissionControl").Status);
            Assert.Equal("ok", r.Checks.Single(c => c.Name == ".NET SDK").Status);
            Assert.Equal(1, r.KitDoctorExitCode);
            Assert.Contains(ran, x => x.StartsWith("powershell") && x.Contains("-Ucu " + w.Ucu) && x.Contains("-Project " + w.Project));
        }
        finally { Doctor.Run = saved; }
    }
}
