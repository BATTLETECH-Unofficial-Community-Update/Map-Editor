// The tools that need the Unity Editor (Documentation~/mcp.md, "With the Editor"). Each is one typed bridge command; the Editor
// runs it on its main thread as one Undo step (Editor~/McpBridgeCommands.cs) and returns the kit's own result object as JSON.
using System.ComponentModel;
using System.Text.Json;
using System.Text.Json.Nodes;
using ModelContextProtocol;
using ModelContextProtocol.Server;
using UCU.MapKit.Mcp.Core;

namespace UCU.MapKit.Mcp.Tools;

[McpServerToolType]
public sealed class EditorTools(BridgeClient bridge)
{
    static readonly TimeSpan Quick = TimeSpan.FromMinutes(5), Long = TimeSpan.FromHours(3);

    async Task<JsonElement> Call(string command, JsonObject? args, TimeSpan timeout, IProgress<ProgressNotificationValue>? progress, CancellationToken ct)
    {
        try
        {
            var result = await bridge.CallAsync(command, args, timeout,
                progress == null ? null : elapsed => { progress.Report(new ProgressNotificationValue { Progress = (float)elapsed.TotalSeconds, Message = $"Unity is running {command}: {elapsed:h\\:mm\\:ss}" }); return Task.CompletedTask; }, ct);
            return JsonSerializer.SerializeToElement(result ?? new JsonObject());
        }
        catch (KitException e) { throw new McpException(e.Message); }
    }

    [McpServerTool(Name = "editor_status", Title = "Is a Unity Editor connected?", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Says whether a Unity Editor is connected through the kit's bridge: its Unity version, project, open scene and commands; or why not, and which tools are off until it is.")]
    public Task<BridgeStatus> EditorStatus(CancellationToken ct) => bridge.StatusAsync(ct);

    [McpServerTool(Name = "describe_map", Title = "Describe the open map", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Describes the map open in the Editor: scene (and unsaved changes), terrain position and size, the encounter layers (which is active, contract type), each layer's lances (GUID, team, position, facing, unit spawn points), regions (position, radius), objectives (title, required), contract objectives and play area (centre, size, west/east/south/north edges), and how many terrain cells of each terrain type it has. World metres: x east, z north.")]
    public Task<JsonElement> DescribeMap(IProgress<ProgressNotificationValue>? progress, CancellationToken ct) => Call("describe_map", null, Quick, progress, ct);

    [McpServerTool(Name = "map_check", Title = "Run Map Check", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Runs the kit's Map Check on the open map, as the Check tab does, and returns its entries numbered from 0: severity (Error stops Build Mod; Warning does not), check id, message, detail, the object it is about, and fixTip when the entry has a one-click Fix (map_check_fix). Its mission-layout entries include the checks validate_mission_layout cannot make without the scene.")]
    public Task<JsonElement> MapCheck(IProgress<ProgressNotificationValue>? progress, CancellationToken ct) => Call("map_check", null, Quick, progress, ct);

    [McpServerTool(Name = "map_check_fix", Title = "Apply a Map Check fix", Destructive = false, OpenWorld = false, UseStructuredContent = true)]
    [Description("Runs Map Check again, then the Fix of entry `index` if that entry still has check id `check` (else it refuses: the list changed), as one Undo step; returns the entries after it. Save the scene afterwards to keep the change.")]
    public Task<JsonElement> MapCheckFix([Description("The entry's number from map_check.")] int index,
        [Description("The entry's check id from map_check, to be sure it is the same entry.")] string check,
        IProgress<ProgressNotificationValue>? progress, CancellationToken ct) =>
        Call("map_check_fix", new JsonObject { ["index"] = index, ["check"] = check }, Quick, progress, ct);

    [McpServerTool(Name = "list_objects", Title = "List placeable objects", ReadOnly = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Lists the Objects palette's entries (the prefabs the kit extracted from retail maps): prefab path (for place_object), name and kind.")]
    public Task<JsonElement> ListObjects([Description("All, Rocks, Structures, Water, Decals, Lights or Groups (a saved group of objects).")] string kind = "All",
        [Description("Only entries whose name or path contains this text (case ignored).")] string? filter = null,
        [Description("The most entries to return.")] int max = 50,
        IProgress<ProgressNotificationValue>? progress = null, CancellationToken ct = default) =>
        Call("list_objects", new JsonObject { ["kind"] = kind, ["filter"] = filter, ["max"] = Math.Clamp(max, 1, 1000) }, Quick, progress, ct);

    [McpServerTool(Name = "move_lance", Title = "Move a lance", Destructive = false, Idempotent = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Moves a lance spawner and its unit spawn points to world x, z, and optionally turns it, as typing a position in Encounter mode does: snapped to the hex grid and the ground, one Undo step. Returns where it ended up. Save the scene to keep it.")]
    public Task<JsonElement> MoveLance([Description("The lance spawner's GUID or its object name, from describe_map.")] string lance,
        [Description("World x (east), metres.")] float x, [Description("World z (north), metres.")] float z,
        [Description("Facing in degrees: 0 faces +z (north), 90 faces +x (east).")] float? facing = null,
        IProgress<ProgressNotificationValue>? progress = null, CancellationToken ct = default)
    {
        var args = new JsonObject { ["lance"] = lance, ["x"] = x, ["z"] = z };
        if (facing != null) args["facing"] = facing;
        return Call("move_lance", args, Quick, progress, ct);
    }

    [McpServerTool(Name = "set_play_area", Title = "Resize the play area", Destructive = false, Idempotent = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Moves edges of an encounter layer's play area (its EncounterBoundaryRect) to world coordinates, as dragging the Encounter-mode handles does: the opposite edge stays and the centre lands on HBS's 4 m step, so an edge can land up to 4 m from the number given. One Undo step. Returns the new edges.")]
    public Task<JsonElement> SetPlayArea([Description("West edge, world x.")] float? west = null, [Description("East edge, world x.")] float? east = null,
        [Description("South edge, world z.")] float? south = null, [Description("North edge, world z.")] float? north = null,
        [Description("The encounter layer's name or GUID; the active layer when not given.")] string? layer = null,
        IProgress<ProgressNotificationValue>? progress = null, CancellationToken ct = default)
    {
        var args = new JsonObject { ["layer"] = layer };
        if (west != null) args["west"] = west;
        if (east != null) args["east"] = east;
        if (south != null) args["south"] = south;
        if (north != null) args["north"] = north;
        return Call("set_play_area", args, Quick, progress, ct);
    }

    [McpServerTool(Name = "place_object", Title = "Place an object", Destructive = false, OpenWorld = false, UseStructuredContent = true)]
    [Description("Places a prefab from the Objects palette on the surface below world x, z, as the palette does: under its kind's container, upright, turned by yaw, with new encounter GUIDs; one Undo step. Returns its name, hierarchy path and position.")]
    public Task<JsonElement> PlaceObject([Description("The prefab path, from list_objects.")] string prefab,
        [Description("World x, metres.")] float x, [Description("World z, metres.")] float z,
        [Description("Turn in degrees.")] float yaw = 0, [Description("Uniform scale, 0.1 to 10.")] float scale = 1,
        IProgress<ProgressNotificationValue>? progress = null, CancellationToken ct = default) =>
        Call("place_object", new JsonObject { ["prefab"] = prefab, ["x"] = x, ["z"] = z, ["yaw"] = yaw, ["scale"] = scale }, Quick, progress, ct);

    [McpServerTool(Name = "build_mod", Title = "Build Mod", Destructive = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Runs the kit's Build Mod on the open map, as UCU Map Kit > Build Mod... does: Map Check, Export, icon, bundle, mapkit-map.json, mod.json, into MapKitOutput/<map> (replaced whole). Returns each step, the files, or the step it stopped at and why. The scene must be saved (or set save_scene_first). It can take many minutes, the first build of a map much longer; Unity is busy meanwhile.")]
    public Task<JsonElement> BuildMod([Description("Save the open scene first, as Ctrl+S would.")] bool save_scene_first = false,
        IProgress<ProgressNotificationValue>? progress = null, CancellationToken ct = default) =>
        Call("build_mod", new JsonObject { ["save_scene_first"] = save_scene_first }, Long, progress, ct);

    [McpServerTool(Name = "test_map", Title = "Test Map in UCU", Destructive = true, OpenWorld = false, UseStructuredContent = true)]
    [Description("Runs the kit's Test Map in UCU: Map Check, Export, Build Mod, install into <UCU>\\Mods\\<map> (replaced), install or update MapKitLoader, start UCU with -ucuMap. Uses the UCU install set in the Map Kit window's Build tab. Returns its seven steps, or the one it stopped at and why. Afterwards read_loader_log shows how the launch went.")]
    public Task<JsonElement> TestMap([Description("Save the open scene first, as Ctrl+S would.")] bool save_scene_first = false,
        IProgress<ProgressNotificationValue>? progress = null, CancellationToken ct = default) =>
        Call("test_map", new JsonObject { ["save_scene_first"] = save_scene_first }, Long, progress, ct);
}
