// The tools that need no Unity (Documentation~/mcp.md, "Without Unity"). Each calls Core and returns its result as structured
// content; a KitException becomes the tool's error result with a message that says what to do.
using System.ComponentModel;
using System.Text.Json;
using ModelContextProtocol;
using ModelContextProtocol.Server;
using Newtonsoft.Json.Linq;
using UCU.MapKit.Mcp.Core;

namespace UCU.MapKit.Mcp.Tools;

[McpServerToolType]
public sealed class KitTools(KitConfig cfg, BridgeClient bridge)
{
    internal static T Guard<T>(Func<T> body)
    {
        try { return body(); }
        catch (KitException e) { throw new McpException(e.Message); }
        catch (Newtonsoft.Json.JsonException e) { throw new McpException("The JSON does not read: " + e.Message); }
        catch (IOException e) { throw new McpException(e.Message); }
        catch (UnauthorizedAccessException e) { throw new McpException(e.Message); }
    }

    string? Mods => cfg.Ucu.IsSet && Directory.Exists(Path.Combine(cfg.UcuDir!, "Mods")) ? Path.Combine(cfg.UcuDir!, "Mods") : null;
    string? KitLoaderVersion => cfg.Kit.IsSet ? Discovery.ModVersion(Path.Combine(cfg.KitDir!, "Loader~", "mod.json")) : null;

    // ---- Doctor and discovery ----

    [McpServerTool(Name = "doctor", Title = "Check the machine and the project", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Checks the server's settings, the kit project (Unity version, kit code, maps), the UCU install (BattleTech.exe, Managed, ModTek 5, MapKitLoader and its version, MissionControl), the .NET SDK, Python and the Editor bridge, and runs the kit's setup/doctor.ps1 when the kit has it. Read only. Run it first when something does not work.")]
    public async Task<DoctorReport> Doctor(CancellationToken ct)
    {
        var status = await bridge.StatusAsync(ct);
        return Guard(() => Core.Doctor.Check(cfg, () => status.Connected ? "connected" : status.Reason));
    }

    [McpServerTool(Name = "list_maps", Title = "List the project's maps", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Lists the map scenes under Assets/MapKitMaps of the kit project: each map's id (the scene's file name), scene path, mission layouts, whether Build Mod has built it (and when), and which mods of the UCU install hold it.")]
    public List<MapInfo> ListMaps() => Guard(() => Discovery.Maps(cfg.RequireProject(), Mods));

    [McpServerTool(Name = "list_built_mods", Title = "List what Build Mod made", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Lists the folders in the project's MapKitOutput: built maps, map packages and the MapKitLoader build, with each map's mapkit-map.json (name, biome, tags, encounter layers and their contract types), the kit line (MapKitUnity), mission layouts, file count and last change.")]
    public List<BuiltMod> ListBuiltMods() => Guard(() => Discovery.BuiltMods(cfg.RequireProject()));

    public sealed class InstallReport
    {
        public string Mods { get; set; } = "";
        public bool ModTek5 { get; set; }
        public string? MapKitLoader { get; set; }
        public string? KitMapKitLoader { get; set; }
        public string? MissionControl { get; set; }
        public List<InstalledMod> Installed { get; set; } = new();
    }

    [McpServerTool(Name = "list_installed_mods", Title = "List the UCU install's mods", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Lists every folder in <UCU>\\Mods: its name, version, whether it is turned on (modstate.json or mod.json), the kit maps in it, its mcData folders; and whether ModTek 5, MapKitLoader (installed version and the kit's) and MissionControl are there.")]
    public InstallReport ListInstalledMods() => Guard(() =>
    {
        var mods = cfg.RequireMods();
        return new InstallReport
        {
            Mods = mods,
            ModTek5 = File.Exists(Path.Combine(mods, "ModTek", "lib", "coreclr10", "0Harmony.dll")) ||
                      File.Exists(Path.Combine(mods, "ModTek", "lib", "0Harmony.dll")),
            MapKitLoader = Discovery.ModVersion(Path.Combine(mods, KitFiles.LoaderMod, "mod.json")),
            KitMapKitLoader = KitLoaderVersion,
            MissionControl = Discovery.MissionControlDir(mods) is { } mc ? Path.GetFileName(mc) : null,
            Installed = Discovery.InstalledMods(mods),
        };
    });

    // ---- Mission layouts ----

    public sealed class LayoutSummary
    {
        public string Id { get; set; } = "";
        public string File { get; set; } = "";
        public string? Name { get; set; }
        public int Spawns { get; set; }
        public int Patrols { get; set; }
        public int Zones { get; set; }
        public int Modules { get; set; }
        public int Backups { get; set; }
        public string? Error { get; set; }
    }

    [McpServerTool(Name = "list_mission_layouts", Title = "List a map's mission layouts", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Lists the mission layouts saved beside a map's scene (missionLayouts/<id>.json): id, name, how many spawns, patrols, zones and modules, how many backups it has, and the error when a file does not read.")]
    public List<LayoutSummary> ListMissionLayouts([Description("The map id: the scene's file name, such as mapKit_depot.")] string map) => Guard(() =>
    {
        var project = cfg.RequireProject();
        var scene = Discovery.SceneOf(project, map);
        return MissionLayouts.Files(scene).Select(f =>
        {
            var id = Path.GetFileNameWithoutExtension(f);
            var s = new LayoutSummary { Id = id, File = Discovery.Rel(project, f), Backups = MissionLayouts.Backups(scene, id).Length };
            try
            {
                var l = MissionLayouts.Read(f);
                s.Name = l.Name; s.Spawns = l.Spawns.Count; s.Patrols = l.Patrols.Count; s.Zones = l.Zones.Count; s.Modules = l.Modules.Count;
            }
            catch (Newtonsoft.Json.JsonException e) { s.Error = e.Message; }
            return s;
        }).ToList();
    });

    public sealed class LayoutRead
    {
        public string File { get; set; } = "";
        public JsonElement Layout { get; set; }
        public List<string> Backups { get; set; } = new();
    }

    [McpServerTool(Name = "read_mission_layout", Title = "Read a mission layout", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Reads one mission layout as the kit reads it (version 1: Map, Id, Name, Spawns, Patrols, Zones, Modules; positions are world metres x and z, Heading in degrees with 0 = +z and 90 = +x), with its file and its backups, newest first.")]
    public LayoutRead ReadMissionLayout([Description("The map id.")] string map, [Description("The layout id: its file name without .json.")] string id) => Guard(() =>
    {
        var project = cfg.RequireProject();
        var scene = Discovery.SceneOf(project, map);
        if (!MissionLayouts.FileSafeId.IsMatch(id ?? "")) throw new KitException("A layout id has letters, numbers, - and _ only.");
        var file = Path.Combine(MissionLayouts.Folder(scene), id + ".json");
        if (!File.Exists(file)) throw new KitException($"{map} has no layout \"{id}\". Its layouts: {string.Join(", ", MissionLayouts.Files(scene).Select(Path.GetFileNameWithoutExtension))}.");
        var layout = MissionLayouts.Read(file);
        return new LayoutRead { File = Discovery.Rel(project, file), Layout = JsonDocument.Parse(MissionLayouts.Text(layout)).RootElement.Clone(), Backups = MissionLayouts.Backups(scene, id!).Select(b => Discovery.Rel(project, b)).ToList() };
    });

    public sealed class LayoutValidation
    {
        public bool Valid { get; set; }
        public List<string> Problems { get; set; } = new();
        public List<string> NotChecked { get; set; } = new();
        public List<string> ModuleProblems { get; set; } = new();
        public string Note { get; set; } = "";
    }

    static MissionLayout ParseLayout(JsonElement layout)
    {
        var text = layout.ValueKind == JsonValueKind.String ? layout.GetString() ?? "" : layout.GetRawText();
        try { return MissionLayouts.Parse(text); }
        catch (Newtonsoft.Json.JsonException e) { throw new KitException("The kit cannot read this layout: " + e.Message); }
    }

    [McpServerTool(Name = "validate_mission_layout", Title = "Check a mission layout", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Checks a saved layout (map and id) or a layout you pass (map and layout) the way the kit's Map Check does, word for word. The two checks that need the open scene (each spawn's lance spawner exists; all spawns on one encounter layer) are listed as not_checked: run map_check with the Editor bridge for them. With a UCU install, module_problems lists what MissionControl would refuse in the layout's own modules.")]
    public LayoutValidation ValidateMissionLayout([Description("The map id.")] string map,
        [Description("A saved layout's id. Give this or layout.")] string? id = null,
        [Description("A layout's JSON (an object, as read_mission_layout returns it). Give this or id.")] JsonElement? layout = null) => Guard(() =>
    {
        var project = cfg.RequireProject();
        var scene = Discovery.SceneOf(project, map);
        MissionLayout l;
        if (layout is { ValueKind: not JsonValueKind.Undefined and not JsonValueKind.Null } given) l = ParseLayout(given);
        else
        {
            if (!MissionLayouts.FileSafeId.IsMatch(id ?? "")) throw new KitException("Give a layout id (letters, numbers, - and _), or the layout itself.");
            var file = Path.Combine(MissionLayouts.Folder(scene), id + ".json");
            if (!File.Exists(file)) throw new KitException($"{map} has no layout \"{id}\".");
            try { l = MissionLayouts.Read(file); }
            catch (Newtonsoft.Json.JsonException e) { return new LayoutValidation { Problems = { e.Message }, Note = "Map Check reports this as an error." }; }
        }
        var check = MissionLayouts.Problems(map, l);
        var r = new LayoutValidation { Problems = check.Problems, NotChecked = check.NotChecked };
        if (Mods != null && Discovery.MissionControlDir(Mods) != null)
        {
            var catalog = ScenarioModules.Load(Mods);
            r.ModuleProblems = ScenarioModules.Check(JObject.Parse(MissionLayouts.Text(l)), null, catalog.Find);
        }
        else r.NotChecked.Add("the layout's modules against MissionControl: no UCU install with MissionControl is set");
        r.Valid = r.Problems.Count == 0 && r.ModuleProblems.Count == 0;
        r.Note = "problems are the kit's Map Check errors; moduleProblems are what MissionControl would log and refuse when a contract uses this layout.";
        return r;
    });

    public sealed class LayoutWritten
    {
        public string File { get; set; } = "";
        public bool Changed { get; set; }
        public string? Backup { get; set; }
        public List<string> Problems { get; set; } = new();
        public List<string> NotChecked { get; set; } = new();
        public string Next { get; set; } = "";
    }

    [McpServerTool(Name = "write_mission_layout", Title = "Save a mission layout", Destructive = false, Idempotent = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Saves a layout as the Mission Layouts window's Save does: to <map folder>/missionLayouts/<Id>.json, with Map set to the map id; a file it changes is first copied to missionLayouts/backups~ (the last ten are kept). Refuses an Id other than letters, numbers, - and _, and a layout the kit could not read back. Returns the kit's checks of the saved layout. If the Mission Layouts window has this layout open, press New there and pick it again to see the change.")]
    public LayoutWritten WriteMissionLayout([Description("The map id.")] string map,
        [Description("The layout: {\"Version\":1,\"Id\":...,\"Name\":...,\"Spawns\":[{\"Id\",\"LanceSpawnerGuid\",\"Position\":{\"x\",\"z\"},\"Heading\"}],\"Patrols\":[{\"Id\",\"Transit\":\"Circuit|PingPong|OneWay\",\"Points\":[{\"x\",\"z\"}]}],\"Zones\":[{\"Id\",\"Position\",\"Radius\",\"Visible\"}],\"Modules\":[...]}. No other fields.")] JsonElement layout) => Guard(() =>
    {
        var project = cfg.RequireProject();
        var scene = Discovery.SceneOf(project, map);
        var l = ParseLayout(layout);
        var w = MissionLayouts.Write(scene, l);
        var check = MissionLayouts.Problems(map, MissionLayouts.Read(w.File));
        return new LayoutWritten
        {
            File = Discovery.Rel(project, w.File), Changed = w.Changed, Backup = w.Backup == null ? null : Discovery.Rel(project, w.Backup),
            Problems = check.Problems, NotChecked = check.NotChecked,
            Next = "To try it in the game without a new build: send_mission_layout, then restart the game. Build Mod also packs it.",
        };
    });

    public sealed class LayoutSent
    {
        public string File { get; set; } = "";
        public string Next { get; set; } = "";
    }

    [McpServerTool(Name = "send_mission_layout", Title = "Send a layout to the game", Destructive = true, Idempotent = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Copies a saved layout into the installed map's mod, over the copy there, as Send to game in Mission Layouts does: <UCU>\\Mods\\<map>\\mcData\\missionLayouts\\<id>.json, or a map package's mcData\\missionLayouts\\<map>\\<id>.json. The map must already be installed. Restart the game to use it.")]
    public LayoutSent SendMissionLayout([Description("The map id.")] string map, [Description("The saved layout's id.")] string id) => Guard(() =>
    {
        var scene = Discovery.SceneOf(cfg.RequireProject(), map);
        var target = MissionLayouts.SendTo(cfg.RequireUcu(), scene, id);
        return new LayoutSent { File = target, Next = "Restart the game: MissionControl reads layouts when it starts." };
    });

    // ---- Scenario modules ----

    public sealed class ModuleReport
    {
        public string? MissionControl { get; set; }
        public bool SearchesOtherMods { get; set; }
        public string SearchType { get; set; } = "";
        public List<ModuleRow> Modules { get; set; } = new();
    }

    public sealed class ModuleRow
    {
        public string? Key { get; set; }
        public string Mod { get; set; } = "";
        public string File { get; set; } = "";
        public string? Description { get; set; }
        public List<ModuleParameter> Parameters { get; set; } = new();
        public string? Skipped { get; set; }
    }

    [McpServerTool(Name = "list_scenario_modules", Title = "List the scenario modules", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Lists every scenario module MissionControl would load from the UCU install, in its order (its own scenarioModules folder, then each mod's mcData/scenarioModules): key, mod, file, description, each parameter with its default and whether a contract must set it, and files it skips (does not read, no key, a key another file has first). A layout or contract uses a module as {\"Module\": key, \"Id\": optional, \"With\": {parameters}}.")]
    public ModuleReport ListScenarioModules() => Guard(() =>
    {
        var mods = cfg.RequireMods();
        var cat = ScenarioModules.Load(mods);
        if (cat.MissionControlDir == null) throw new KitException($"MissionControl is not installed in {mods}, so no scenario module loads.");
        return new ModuleReport
        {
            MissionControl = Path.GetFileName(cat.MissionControlDir), SearchesOtherMods = cat.SearchesOtherMods, SearchType = cat.SearchType,
            Modules = cat.Modules.Select(m => new ModuleRow { Key = m.Key, Mod = m.Mod, File = Discovery.Rel(mods, m.File), Description = m.Description, Parameters = m.Parameters, Skipped = m.Skipped }).ToList(),
        };
    });

    // ---- Facility maps and contracts ----

    /// <summary>A path the assistant gave, allowed only inside the project or the UCU install's Mods folder.</summary>
    string AllowedFile(string path)
    {
        var roots = new List<string>();
        if (cfg.Project.IsSet) roots.Add(Path.GetFullPath(cfg.ProjectDir!));
        if (Mods != null) roots.Add(Path.GetFullPath(Mods));
        var full = Path.GetFullPath(cfg.Project.IsSet && !Path.IsPathRooted(path) ? Path.Combine(cfg.ProjectDir!, path) : path);
        bool Inside(string p) => roots.Any(r => p.StartsWith(r.TrimEnd('\\', '/') + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase));
        if (!Inside(full)) throw new KitException($"The server reads files only inside the kit project or <UCU>\\Mods. Pass the file's JSON instead, or a path under {string.Join(" or ", roots)}.");
        if (!File.Exists(full)) throw new KitException($"There is no file {full}.");
        var target = new FileInfo(full).ResolveLinkTarget(true);
        if (target != null && !Inside(target.FullName)) throw new KitException($"{full} is a link to a file outside the project and Mods; pass its JSON instead.");
        return full;
    }

    string TextOf(string? path, JsonElement? json)
    {
        if (json is { ValueKind: not JsonValueKind.Undefined and not JsonValueKind.Null } j) return j.ValueKind == JsonValueKind.String ? j.GetString() ?? "" : j.GetRawText();
        if (string.IsNullOrWhiteSpace(path)) throw new KitException("Give a path or the JSON itself.");
        return File.ReadAllText(AllowedFile(path));
    }

    [McpServerTool(Name = "validate_facility_map", Title = "Check a facility map", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Checks a UCP-Maps facility map (linked facilities: nodes, links, sabotage, lights, IFF windows, losses) against its documented format and lists every problem: unknown or missing fields, duplicate ids, links or references to no node, and the rules for jamming, fire, overheating, sabotage, lights and IFF windows. UCP-Maps rejects the whole file at the first of them.")]
    public FacilityCheck ValidateFacilityMap([Description("A facility map file inside the kit project or <UCU>\\Mods. Give this or json.")] string? path = null,
        [Description("The facility map's JSON. Give this or path.")] JsonElement? json = null) => Guard(() =>
    {
        var text = TextOf(path, json);
        return FacilityMaps.Check(text, path);
    });

    public sealed class FacilityList
    {
        public List<FacilityCheck> Maps { get; set; } = new();
        public List<string> SharedNodeIds { get; set; } = new();
    }

    [McpServerTool(Name = "list_facility_maps", Title = "List installed facility maps", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Lists the facility maps the installed mods list in mod.json (Type UcpFacilityMap), each checked, optionally only those for one map; and node ids that two files for the same map share (ids must be unique across every facility map on a mission).")]
    public FacilityList ListFacilityMaps([Description("Only facility maps whose MapId is this map id.")] string? map = null) => Guard(() =>
    {
        var mods = cfg.RequireMods();
        var all = FacilityMaps.Installed(mods).Select(f => { var c = FacilityMaps.Check(File.ReadAllText(f.File), Discovery.Rel(mods, f.File)); c.Mod = f.Mod; return c; }).ToList();
        if (map != null) all = all.Where(c => c.MapId == map).ToList();
        var shared = all.GroupBy(c => c.MapId).SelectMany(g => g.SelectMany(c => c.Nodes.Distinct().Select(n => (n, c.File))).GroupBy(x => x.n).Where(x => x.Count() > 1)
            .Select(x => $"{g.Key}: node '{x.Key}' is in {string.Join(" and ", x.Select(y => y.File))}")).ToList();
        return new FacilityList { Maps = all, SharedNodeIds = shared };
    });

    [McpServerTool(Name = "list_contract_overrides", Title = "List a map's contracts", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Lists the contract files (ContractOverride) of a map's built mod in MapKitOutput and of the installed mods that hold it: id, contract type, the map tag it requires, and the mission layout and module count of its MissionControl block.")]
    public List<ContractInfo> ListContractOverrides([Description("The map id.")] string map) => Guard(() =>
    {
        var project = cfg.RequireProject();
        Discovery.SceneOf(project, map);
        var list = new List<ContractInfo>();
        var built = Path.Combine(project, KitFiles.Output, map);
        foreach (var f in Contracts.ListedIn(built)) { var c = Contracts.Read(File.ReadAllText(f), Discovery.Rel(project, f)); c.Where = "built"; list.Add(c); }
        if (Mods != null)
            foreach (var mod in Discovery.ModsHolding(Mods, map))
                foreach (var f in Contracts.ListedIn(mod, Path.GetFileName(mod) == map ? null : $"{KitFiles.MapsFolder}/{map}"))
                { var c = Contracts.Read(File.ReadAllText(f), Discovery.Rel(Mods, f)); c.Where = "installed in " + Path.GetFileName(mod); list.Add(c); }
        return list;
    });

    [McpServerTool(Name = "validate_contract_override", Title = "Check a contract", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Checks a contract override and its MissionControl block the way MissionControl does before it builds a mission: the mission layout exists for the map (installed copy first, else the project's), every module is installed and gets only parameters it has and every value it needs, no two modules share an Id, and every @spawns/@patrols/@zones reference names an item of the layout. The map is taken from the contract's Map requirement (the kit binds each contract to its map) unless you give it.")]
    public ContractCheck ValidateContractOverride([Description("A contract file inside the kit project or <UCU>\\Mods. Give this or json.")] string? path = null,
        [Description("The contract's JSON. Give this or path.")] JsonElement? json = null,
        [Description("The map id the contract is for.")] string? map = null) => Guard(() =>
    {
        var text = TextOf(path, json);
        var catalog = Mods != null && Discovery.MissionControlDir(Mods) != null ? ScenarioModules.Load(Mods) : null;
        var installed = catalog != null ? Contracts.InstalledLayouts(Mods!, catalog) : new List<InstalledLayout>();
        (JObject?, string?) Find(string m, string id)
        {
            var hit = installed.FirstOrDefault(l => l.Skipped == null && l.Map == m && l.Id == id);
            if (hit != null) return (JObject.Parse(File.ReadAllText(hit.File)), "installed: " + Discovery.Rel(Mods!, hit.File));
            if (cfg.Project.IsSet && MissionLayouts.FileSafeId.IsMatch(m) && MissionLayouts.FileSafeId.IsMatch(id))
            {
                var scene = Discovery.MapScenes(cfg.ProjectDir!).FirstOrDefault(s => s.Id == m).Scene;
                var file = scene == null ? null : Path.Combine(MissionLayouts.Folder(scene), id + ".json");
                if (file != null && File.Exists(file)) return (JObject.Parse(File.ReadAllText(file)), "project (not installed yet): " + Discovery.Rel(cfg.ProjectDir!, file));
            }
            return (null, null);
        }
        return Contracts.Check(text, path, map, Find, catalog);
    });

    // ---- The game ----

    [McpServerTool(Name = "start_game", Title = "Start UCU on a map", Destructive = false, OpenWorld = false, UseStructuredContent = true)]
    [Description("Starts UCU on an installed kit map, as Test Map in UCU's last step does: BattleTech.exe -ucuMap <map> [-ucuContract <layer>]. MapKitLoader then skips the intro, opens Skirmish, picks the map and starts the mission. Refuses when the map is not installed, MapKitLoader is missing or older than the kit's, or the game is already running. Builds nothing: run build_mod or test_map (Editor) after changing the scene.")]
    public StartResult StartGame([Description("The map id.")] string map,
        [Description("One of the map's Skirmish layers, by id, name or GUID; the first when not given.")] string? contract = null,
        [Description("Skip the first-run notices (Paradox welcome, GDPR) for this session only, as Test Map does. Nothing is written to the game's settings.")] bool skip_first_run_notices = true) =>
        Guard(() => Game.Start(cfg.RequireUcu(), map, string.IsNullOrWhiteSpace(contract) ? null : contract.Trim(), skip_first_run_notices, KitLoaderVersion));

    [McpServerTool(Name = "read_loader_log", Title = "Read MapKitLoader.log", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Reads <UCU>\\Mods\\MapKitLoader\\MapKitLoader.log, which the loader rewrites at each game start: one line per map and encounter layer it registers (MAPKIT_ROW, MAPKIT_READBACK), each map it skips and why (MAPKIT_SKIP), and each -ucuMap launch step (LAUNCH, LAUNCH_STOP). With a map, only that map's lines and the loader's own, plus a summary.")]
    public LogResult ReadLoaderLog([Description("Only this map's lines (and the loader's own).")] string? map = null,
        [Description("The most lines to return, the last ones.")] int max_lines = 200) =>
        Guard(() => Logs.Loader(cfg.RequireMods(), string.IsNullOrWhiteSpace(map) ? null : map, Math.Clamp(max_lines, 1, 5000)));

    [McpServerTool(Name = "read_missioncontrol_log", Title = "Read MissionControl's log", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Reads MissionControl's output.log: with a map, the lines that name the map, its contracts (from its installed mod) or its mod folders, and with scenario_lines every scenario-module and layout-loading line, with the stack traces that follow them. Returns the last max_lines and how many are errors.")]
    public LogResult ReadMissionControlLog([Description("Only lines about this map.")] string? map = null,
        [Description("The most lines to return, the last ones.")] int max_lines = 200,
        [Description("Also every [ScenarioModuleRunner] and [DataManager.LoadScenarioFiles] line.")] bool scenario_lines = true) => Guard(() =>
    {
        var mods = cfg.RequireMods();
        var mc = Discovery.MissionControlDir(mods) ?? throw new KitException($"MissionControl is not installed in {mods}.");
        var tokens = new List<string>();
        if (!string.IsNullOrWhiteSpace(map))
        {
            tokens.Add(map);
            foreach (var mod in Discovery.ModsHolding(mods, map))
            {
                tokens.Add(Path.GetFileName(mod));
                foreach (var f in Contracts.ListedIn(mod)) if (Contracts.Read(File.ReadAllText(f)).Id is { } id) tokens.Add(id);
            }
        }
        return Logs.MissionControl(mc, tokens, scenario_lines || tokens.Count == 0, Math.Clamp(max_lines, 1, 5000));
    });
}
