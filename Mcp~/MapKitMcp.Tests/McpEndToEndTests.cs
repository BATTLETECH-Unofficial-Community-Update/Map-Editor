// The built server, driven over stdio by the official SDK's client, as Claude Desktop or Claude Code would; and the bridge's wire
// format against a stand-in Editor listener. Each run writes its transcript to mcp-transcript.txt beside the test assembly.
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using ModelContextProtocol.Client;
using ModelContextProtocol.Protocol;
using UCU.MapKit.Mcp.Core;
using Xunit;

namespace UCU.MapKit.Mcp.Tests;

public class McpEndToEndTests
{
    // Relaxed escaping only for the human-readable transcript; the server's own output is unchanged.
    static readonly JsonSerializerOptions Pretty = new() { WriteIndented = true, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    static async Task<McpClient> Start(World w)
    {
        var dll = Path.Combine(AppContext.BaseDirectory, "MapKitMcp.dll");
        var transport = new StdioClientTransport(new StdioClientTransportOptions
        {
            Name = "mapkit",
            Command = "dotnet",
            Arguments = [dll, "--project", w.Project, "--ucu", w.Ucu, "--kit", w.Kit],
            ShutdownTimeout = TimeSpan.FromSeconds(5),
        });
        return await McpClient.CreateAsync(transport);
    }

    static string Text(CallToolResult r) => r.StructuredContent is { } s ? JsonSerializer.Serialize(s, Pretty) : string.Join("\n", r.Content.OfType<TextContentBlock>().Select(t => t.Text));

    [Fact]
    public async Task Lists_tools_and_calls_two_of_them()
    {
        using var w = new World();
        var scene = w.Map("mapKit_test");
        MissionLayouts.Write(scene, World.Layout());
        w.InstallMissionControl();
        var log = new StringBuilder();

        await using var client = await Start(w);
        var tools = await client.ListToolsAsync();
        log.AppendLine($"> tools/list ({client.NegotiatedProtocolVersion})");
        foreach (var t in tools) log.AppendLine($"  {t.Name}: {t.Title}" + (t.ProtocolTool.Annotations?.ReadOnlyHint == true ? " [read-only]" : ""));
        string[] expected = { "doctor", "list_maps", "list_built_mods", "list_installed_mods", "list_mission_layouts", "read_mission_layout", "validate_mission_layout",
            "write_mission_layout", "send_mission_layout", "list_scenario_modules", "list_facility_maps", "validate_facility_map", "list_contract_overrides",
            "validate_contract_override", "start_game", "read_loader_log", "read_missioncontrol_log", "editor_status", "describe_map", "map_check", "map_check_fix",
            "list_objects", "move_lance", "set_play_area", "place_object", "move_object", "delete_object", "set_obstruction", "edit_region", "sample_terrain",
            "export_recon_config", "send_data_only", "build_mod", "test_map" };
        Assert.Equal(expected.OrderBy(x => x), tools.Select(t => t.Name).OrderBy(x => x));
        Assert.True(tools.Single(t => t.Name == "list_maps").ProtocolTool.Annotations?.ReadOnlyHint);
        Assert.NotEqual(true, tools.Single(t => t.Name == "write_mission_layout").ProtocolTool.Annotations?.ReadOnlyHint);

        var maps = await client.CallToolAsync("list_maps", new Dictionary<string, object?>());
        log.AppendLine("> tools/call list_maps {}").AppendLine(Text(maps));
        Assert.NotEqual(true, maps.IsError);
        Assert.Contains("mapKit_test", Text(maps));

        var broken = JsonNode.Parse(MissionLayouts.Text(World.Layout()))!;
        broken["Zones"]![0]!["Radius"] = 0;
        broken["Modules"] = JsonNode.Parse("""[{"Module":"PatrolRoute","With":{"LanceSpawnerGuid":"@spawns/garrison","Patrol":"@patrols/nowhere"}}]""");
        var args = new Dictionary<string, object?> { ["map"] = "mapKit_test", ["layout"] = JsonSerializer.SerializeToElement(broken) };
        var check = await client.CallToolAsync("validate_mission_layout", args);
        log.AppendLine("> tools/call validate_mission_layout {map: mapKit_test, layout: <standard with zone radius 0 and @patrols/nowhere>}").AppendLine(Text(check));
        var s = Text(check);
        Assert.Contains("zone \\\"gate\\\" needs a radius above 0.", s);
        Assert.Contains("its modules refer to @patrols/nowhere", s);
        Assert.Contains("refers to '@patrols/nowhere'", s);

        var refused = await client.CallToolAsync("write_mission_layout", new Dictionary<string, object?> { ["map"] = "mapKit_test", ["layout"] = JsonSerializer.SerializeToElement(new { Version = 1, Id = "../../escape" }) });
        log.AppendLine("> tools/call write_mission_layout {map: mapKit_test, layout: {Version: 1, Id: ../../escape}}").AppendLine($"isError={refused.IsError}: {Text(refused)}");
        Assert.True(refused.IsError);

        var editor = await client.CallToolAsync("describe_map", new Dictionary<string, object?>());
        log.AppendLine("> tools/call describe_map {} (no Editor)").AppendLine($"isError={editor.IsError}: {Text(editor)}");
        Assert.True(editor.IsError);
        Assert.Contains("AI Assistant Bridge > Turn On", Text(editor));

        File.WriteAllText(Path.Combine(AppContext.BaseDirectory, "mcp-transcript.txt"), log.ToString());
    }

    /// <summary>A stand-in for Editor~/McpBridge.cs: one JSON line in, one out, token checked.</summary>
    sealed class FakeEditor : IDisposable
    {
        readonly TcpListener listener = new(IPAddress.Loopback, 0);
        public readonly List<JsonNode> Requests = new();
        public string Token = Convert.ToHexString(Guid.NewGuid().ToByteArray());

        public FakeEditor(string project, int protocol = 1)
        {
            listener.Start();
            var port = ((IPEndPoint)listener.LocalEndpoint).Port;
            World.Write(Path.Combine(project, "Library", "MapKitBridge", "bridge.json"),
                new JsonObject { ["protocol"] = protocol, ["port"] = port, ["token"] = Token, ["pid"] = Environment.ProcessId, ["project"] = project }.ToJsonString());
            _ = Task.Run(Serve);
        }

        async Task Serve()
        {
            while (true)
            {
                TcpClient c;
                try { c = await listener.AcceptTcpClientAsync(); } catch (Exception) { return; }
                using (c)
                {
                    var reader = new StreamReader(c.GetStream());
                    var req = JsonNode.Parse(await reader.ReadLineAsync() ?? "{}")!;
                    lock (Requests) Requests.Add(req);
                    JsonObject reply = (string?)req["token"] != Token ? new JsonObject { ["ok"] = false, ["error"] = "The bridge token does not match." }
                        : (string?)req["command"] switch
                        {
                            "hello" => new JsonObject { ["ok"] = true, ["result"] = new JsonObject { ["unity"] = "7000.0.0b2", ["scene"] = "mapKit_test" } },
                            "move_lance" => new JsonObject { ["ok"] = true, ["result"] = new JsonObject { ["lance"] = (string?)req["args"]!["lance"], ["x"] = 120, ["z"] = -72 } },
                            "sample_terrain" => new JsonObject { ["ok"] = true, ["result"] = new JsonObject { ["x"] = (double?)req["args"]!["x"], ["z"] = (double?)req["args"]!["z"], ["inBounds"] = true, ["height"] = 142.5, ["steepnessDeg"] = 6.2 } },
                            "set_obstruction" => new JsonObject { ["ok"] = true, ["result"] = new JsonObject { ["name"] = (string?)req["args"]!["target"], ["structureHp"] = (int?)req["args"]!["structure_hp"], ["losPoints"] = 6 } },
                            "send_data_only" => new JsonObject { ["ok"] = true, ["result"] = new JsonObject { ["map"] = "mapKit_test", ["failedStep"] = "2/4 Map Check", ["error"] = "1 error" } },
                            _ => new JsonObject { ["ok"] = false, ["error"] = "Unknown command " + req["command"] },
                        };
                    var bytes = Encoding.UTF8.GetBytes(reply.ToJsonString() + "\n");
                    await c.GetStream().WriteAsync(bytes);
                }
            }
        }

        public void Dispose() => listener.Stop();
    }

    [Fact]
    public async Task Bridge_wire_format_token_and_errors()
    {
        using var w = new World();
        var bridge = new BridgeClient(w.Config());
        Assert.Contains("the bridge is off", (await bridge.StatusAsync(default)).Reason);

        using (var fake = new FakeEditor(w.Project))
        {
            var status = await bridge.StatusAsync(default);
            Assert.True(status.Connected);
            Assert.Equal("7000.0.0b2", (string?)status.Editor!["unity"]);

            var moved = await bridge.CallAsync("move_lance", new JsonObject { ["lance"] = "Lance_Enemy", ["x"] = 118.5, ["z"] = -70 }, TimeSpan.FromSeconds(10), null, default);
            Assert.Equal(-72, (int?)moved!["z"]);
            var sent = fake.Requests.Last();
            Assert.Equal(1, (int?)sent["protocol"]);
            Assert.Equal(118.5, (double?)sent["args"]!["x"]);

            var e = await Assert.ThrowsAsync<KitException>(() => bridge.CallAsync("rm -rf", null, TimeSpan.FromSeconds(10), null, default));
            Assert.Contains("Unknown command", e.Message);

            fake.Token = "changed";
            Assert.Contains("token does not match", (await Assert.ThrowsAsync<KitException>(() => bridge.CallAsync("hello", null, TimeSpan.FromSeconds(10), null, default))).Message);
        }
        using (new FakeEditor(w.Project, protocol: 2))
            Assert.Contains("protocol 2", (await bridge.StatusAsync(default)).Reason);
    }

    [Fact]
    public async Task Editor_tools_go_through_the_bridge()
    {
        using var w = new World();
        using var fake = new FakeEditor(w.Project);
        await using var client = await Start(w);
        var status = await client.CallToolAsync("editor_status", new Dictionary<string, object?>());
        Assert.Contains("\"connected\": true", Text(status));
        var moved = await client.CallToolAsync("move_lance", new Dictionary<string, object?> { ["lance"] = "Lance_Enemy", ["x"] = 118.5, ["z"] = -70, ["facing"] = 90 });
        Assert.NotEqual(true, moved.IsError);
        Assert.Contains("Lance_Enemy", Text(moved));
        Assert.Equal(90, (double?)fake.Requests.Last()["args"]!["facing"]);
    }

    [Fact]
    public async Task Cli_runner_lists_status_and_calls_offline_and_editor_tools()
    {
        Assert.True(CliRunner.IsCliInvocation(new[] { "list" }));
        Assert.True(CliRunner.IsCliInvocation(new[] { "--project", "p", "call", "list_maps" }));
        Assert.False(CliRunner.IsCliInvocation(new[] { "--project", "p", "--ucu", "u" }));

        using var w = new World();
        w.Map("mapKit_test");
        using var fake = new FakeEditor(w.Project);
        var cfg = w.Config();

        var listOut = new StringWriter();
        Assert.Equal(0, await CliRunner.RunAsync(new[] { "list" }, cfg, listOut, new StringWriter()));
        var listJson = JsonNode.Parse(listOut.ToString())!;
        Assert.True((bool?)listJson["ok"]);
        Assert.Equal(34, (int?)listJson["count"]);
        Assert.Contains("sample_terrain", listOut.ToString());
        Assert.Contains("send_data_only", listOut.ToString());

        var statusOut = new StringWriter();
        Assert.Equal(0, await CliRunner.RunAsync(new[] { "status" }, cfg, statusOut, new StringWriter()));
        Assert.Contains("\"Connected\":true", statusOut.ToString(), StringComparison.OrdinalIgnoreCase);

        var mapsOut = new StringWriter();
        Assert.Equal(0, await CliRunner.RunAsync(new[] { "call", "list_maps" }, cfg, mapsOut, new StringWriter()));
        Assert.Contains("mapKit_test", mapsOut.ToString());

        var sampleOut = new StringWriter();
        Assert.Equal(0, await CliRunner.RunAsync(new[] { "call", "sample_terrain", "--json", "{\"x\":10,\"z\":-20,\"radius\":24}" }, cfg, sampleOut, new StringWriter()));
        Assert.Contains("142.5", sampleOut.ToString());
        Assert.Equal(24, (double?)fake.Requests.Last()["args"]!["radius"]);

        var obsOut = new StringWriter();
        Assert.Equal(0, await CliRunner.RunAsync(new[] { "call", "set_obstruction", "--json", "{\"target\":\"CampGen\",\"structure_hp\":45,\"fix_targetable\":true}" }, cfg, obsOut, new StringWriter()));
        Assert.Contains("CampGen", obsOut.ToString());
        Assert.Equal(45, (int?)fake.Requests.Last()["args"]!["structure_hp"]);

        var unknownOut = new StringWriter();
        Assert.Equal(1, await CliRunner.RunAsync(new[] { "call", "no_such_tool" }, cfg, unknownOut, new StringWriter()));
        Assert.Contains("Unknown tool", unknownOut.ToString());

        var missingOut = new StringWriter();
        Assert.Equal(1, await CliRunner.RunAsync(new[] { "call", "move_object", "--json", "{\"target\":\"Rock\"}" }, cfg, missingOut, new StringWriter()));
        Assert.Contains("Missing required parameter", missingOut.ToString());

        var unknownParamOut = new StringWriter();
        Assert.Equal(1, await CliRunner.RunAsync(new[] { "call", "set_obstruction", "--json", "{\"target\":\"CampGen\",\"structureHp\":45}" }, cfg, unknownParamOut, new StringWriter()));
        Assert.Contains("Unknown parameter", unknownParamOut.ToString());

        var nullParamOut = new StringWriter();
        Assert.Equal(1, await CliRunner.RunAsync(new[] { "call", "move_object", "--json", "{\"target\":\"Rock\",\"x\":null,\"z\":0}" }, cfg, nullParamOut, new StringWriter()));
        Assert.Contains("cannot be null", nullParamOut.ToString());

        var danglingFlagOut = new StringWriter();
        Assert.Equal(1, await CliRunner.RunAsync(new[] { "call", "list_maps", "--json" }, cfg, danglingFlagOut, new StringWriter()));
        Assert.Contains("--json requires", danglingFlagOut.ToString());

        var failedStepOut = new StringWriter();
        Assert.Equal(1, await CliRunner.RunAsync(new[] { "call", "send_data_only" }, cfg, failedStepOut, new StringWriter()));
        Assert.Contains("2/4 Map Check", failedStepOut.ToString());
    }
}
