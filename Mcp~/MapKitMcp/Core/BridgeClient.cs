// The server's side of the Editor bridge (Editor~/McpBridge.cs): the Editor writes its port and a per-session token to
// <project>/Library/MapKitBridge/bridge.json while the bridge is on; each call opens a TCP connection to 127.0.0.1:<port>, sends
// one JSON line {"protocol","token","command","args"} and reads one JSON line back {"ok","result"} or {"ok":false,"error"}.
using System.Diagnostics;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace UCU.MapKit.Mcp.Core;

public sealed class BridgeStatus
{
    public bool Connected { get; set; }
    public string Reason { get; set; } = "";
    public string? DiscoveryFile { get; set; }
    public JsonNode? Editor { get; set; }
    public List<string> DisabledTools { get; set; } = new();
}

public sealed class BridgeClient(KitConfig cfg)
{
    public const int Protocol = 1;
    const int MaxLine = 64 * 1024 * 1024;

    /// <summary>The tools that need the bridge (Tools/EditorTools.cs).</summary>
    public static readonly string[] EditorTools = { "describe_map", "map_check", "map_check_fix", "list_objects", "move_lance", "set_play_area", "place_object", "move_object", "delete_object", "set_obstruction", "edit_region", "sample_terrain", "export_recon_config", "send_data_only", "build_mod", "test_map" };

    public string? DiscoveryFile => cfg.ProjectDir == null ? null : Path.Combine(cfg.ProjectDir, "Library", "MapKitBridge", "bridge.json");

    sealed record Endpoint(int Port, string Token, int? Pid);

    Endpoint Find()
    {
        var off = $"Open {cfg.ProjectDir} in Unity 7, open your map, then choose UCU Map Kit > AI Assistant Bridge > Turn On. Until then these tools are off: {string.Join(", ", EditorTools)}.";
        if (DiscoveryFile == null) throw new KitException("No kit project is set (--project), so the server cannot find its Editor. " + "Until then these tools are off: " + string.Join(", ", EditorTools) + ".");
        if (!File.Exists(DiscoveryFile)) throw new KitException("No Unity Editor is connected: the bridge is off. " + off);
        JsonNode? j;
        try { j = JsonNode.Parse(File.ReadAllText(DiscoveryFile)); }
        catch (Exception e) when (e is JsonException or IOException) { throw new KitException($"The bridge file {DiscoveryFile} does not read ({e.Message}). Turn the bridge off and on again."); }
        var port = (int?)j?["port"]; var token = (string?)j?["token"]; var pid = (int?)j?["pid"]; var protocol = (int?)j?["protocol"];
        if (port is not > 0 || string.IsNullOrEmpty(token)) throw new KitException($"The bridge file {DiscoveryFile} has no port or token. Turn the bridge off and on again.");
        if (protocol != Protocol) throw new KitException($"The Editor's bridge speaks protocol {protocol}, this server {Protocol}: update the kit in the project (install_editor_code.py) and rebuild the server (Mcp~/install.ps1) from the same kit.");
        if (pid is int p && !Alive(p)) throw new KitException("No Unity Editor is connected: the Editor that turned the bridge on has closed. " + off);
        return new Endpoint(port.Value, token!, pid);
    }

    static bool Alive(int pid)
    {
        try { using var p = Process.GetProcessById(pid); return !p.HasExited; }
        catch (Exception) { return false; }
    }

    /// <summary>Runs one bridge command. <paramref name="waiting"/> is called every 15 s while the Editor works (for progress).</summary>
    public async Task<JsonNode?> CallAsync(string command, JsonObject? args, TimeSpan timeout, Func<TimeSpan, Task>? waiting, CancellationToken ct)
    {
        var ep = Find();
        using var client = new TcpClient();
        using (var connect = CancellationTokenSource.CreateLinkedTokenSource(ct))
        {
            connect.CancelAfter(TimeSpan.FromSeconds(5));
            try { await client.ConnectAsync(IPAddress.Loopback, ep.Port, connect.Token); }
            catch (Exception e) when (e is SocketException or OperationCanceledException && !ct.IsCancellationRequested)
            {
                throw new KitException($"The bridge file names port {ep.Port}, but nothing answers there ({e.Message}). Is Unity still compiling or busy? If it stays so, turn the bridge off and on again.");
            }
        }
        var stream = client.GetStream();
        var request = new JsonObject { ["protocol"] = Protocol, ["token"] = ep.Token, ["command"] = command, ["args"] = args ?? new JsonObject() };
        var bytes = Encoding.UTF8.GetBytes(request.ToJsonString() + "\n");
        await stream.WriteAsync(bytes, ct);

        using var limit = CancellationTokenSource.CreateLinkedTokenSource(ct);
        limit.CancelAfter(timeout);
        var read = ReadLineAsync(stream, limit.Token);
        var clock = Stopwatch.StartNew();
        while (!read.IsCompleted)
        {
            var tick = Task.Delay(TimeSpan.FromSeconds(15), limit.Token);
            await Task.WhenAny(read, tick);
            if (!read.IsCompleted && waiting != null && !limit.IsCancellationRequested) await waiting(clock.Elapsed);
            if (limit.IsCancellationRequested && !read.IsCompleted) break;
        }
        string? line;
        try { line = await read; }
        catch (OperationCanceledException) when (!ct.IsCancellationRequested)
        {
            throw new KitException($"The Editor did not answer {command} within {timeout.TotalMinutes:0} minutes. It may still be working: look at Unity before you ask again.");
        }
        if (line == null) throw new KitException($"The Editor closed the connection during {command}. Look at Unity's Console: a compile or a domain reload stops the bridge until it starts again by itself.");
        var reply = JsonNode.Parse(line) ?? throw new KitException("The Editor sent an empty reply.");
        if ((bool?)reply["ok"] != true) throw new KitException((string?)reply["error"] ?? "The Editor refused the command and said nothing more.");
        return reply["result"];
    }

    static async Task<string?> ReadLineAsync(NetworkStream stream, CancellationToken ct)
    {
        var buffer = new MemoryStream();
        var one = new byte[8192];
        while (true)
        {
            int n = await stream.ReadAsync(one, ct);
            if (n == 0) return buffer.Length == 0 ? null : Encoding.UTF8.GetString(buffer.ToArray());
            int nl = Array.IndexOf(one, (byte)'\n', 0, n);
            buffer.Write(one, 0, nl >= 0 ? nl : n);
            if (nl >= 0) return Encoding.UTF8.GetString(buffer.ToArray());
            if (buffer.Length > MaxLine) throw new KitException("The Editor's reply is too large.");
        }
    }

    public async Task<BridgeStatus> StatusAsync(CancellationToken ct)
    {
        var s = new BridgeStatus { DiscoveryFile = DiscoveryFile };
        try
        {
            s.Editor = await CallAsync("hello", null, TimeSpan.FromSeconds(30), null, ct);
            s.Connected = true;
            s.Reason = "connected";
        }
        catch (KitException e)
        {
            s.Reason = e.Message;
            s.DisabledTools = EditorTools.ToList();
        }
        return s;
    }
}
