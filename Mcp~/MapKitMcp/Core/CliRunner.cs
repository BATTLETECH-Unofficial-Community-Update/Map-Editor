// Direct CLI front end over the same typed offline KitTools and Unity EditorTools that MapKitMcp serves over MCP.
// Lets terminal agents and scripts run any tool directly without MCP schema overhead or an external Unity package:
//   dotnet MapKitMcp.dll list [--project ...] [--ucu ...]
//   dotnet MapKitMcp.dll status [--project ...] [--ucu ...]
//   dotnet MapKitMcp.dll call <tool> [--json '<obj>' | --file <path>] [--project ...] [--ucu ...]
using System.ComponentModel;
using System.Reflection;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using ModelContextProtocol;
using ModelContextProtocol.Server;
using UCU.MapKit.Mcp.Tools;

namespace UCU.MapKit.Mcp.Core;

public static class CliRunner
{
    static readonly JsonSerializerOptions JsonOut = new() { WriteIndented = false };
    static readonly JsonSerializerOptions JsonPretty = new() { WriteIndented = true };

    public static bool IsCliInvocation(string[] args)
    {
        var cmd = FirstPositional(args);
        return cmd != null && (
            cmd.Equals("list", StringComparison.OrdinalIgnoreCase) ||
            cmd.Equals("status", StringComparison.OrdinalIgnoreCase) ||
            cmd.Equals("call", StringComparison.OrdinalIgnoreCase) ||
            cmd.Equals("help", StringComparison.OrdinalIgnoreCase));
    }

    public static async Task<int> RunAsync(string[] args, KitConfig cfg, TextWriter? stdout = null, TextWriter? stderr = null, CancellationToken ct = default)
    {
        stdout ??= Console.Out;
        stderr ??= Console.Error;
        var pos = Positionals(args);
        if (pos.Count == 0 || pos[0].Equals("help", StringComparison.OrdinalIgnoreCase))
        {
            stdout.WriteLine("Usage: MapKitMcp <list|status|call <tool>> [--json '<obj>' | --file <path>] [--pretty] [--project <dir>] [--ucu <dir>] [--retail <dir>] [--kit <dir>]");
            return 0;
        }

        var bridge = new BridgeClient(cfg);
        var kitTools = new KitTools(cfg, bridge);
        var editorTools = new EditorTools(bridge);
        var registry = DiscoverTools(kitTools, editorTools);
        bool pretty = args.Any(a => a.Equals("--pretty", StringComparison.OrdinalIgnoreCase));
        var fmt = pretty ? JsonPretty : JsonOut;

        if (pos[0].Equals("list", StringComparison.OrdinalIgnoreCase))
        {
            var items = registry.Values.OrderBy(t => t.Scope, StringComparer.Ordinal).ThenBy(t => t.Name, StringComparer.Ordinal)
                .Select(t => new
                {
                    name = t.Name,
                    scope = t.Scope,
                    readOnly = t.ReadOnly,
                    parameters = t.Parameters.Select(p => new { name = p.Name, type = FriendlyType(p.ParameterType), required = !p.HasDefaultValue }).ToArray(),
                    description = t.Description,
                }).ToArray();
            stdout.WriteLine(JsonSerializer.Serialize(new { ok = true, count = items.Length, tools = items }, fmt));
            return 0;
        }

        if (pos[0].Equals("status", StringComparison.OrdinalIgnoreCase))
        {
            var status = await bridge.StatusAsync(ct);
            stdout.WriteLine(JsonSerializer.Serialize(new
            {
                ok = true,
                project = cfg.Project.Value,
                ucu = cfg.Ucu.Value,
                kit = cfg.Kit.Value,
                editor = status,
            }, fmt));
            return 0;
        }

        if (pos[0].Equals("call", StringComparison.OrdinalIgnoreCase))
        {
            if (pos.Count < 2)
            {
                stdout.WriteLine(JsonSerializer.Serialize(new { ok = false, error = "Missing tool name. Run `list` to see available tools." }, fmt));
                return 1;
            }
            var toolName = pos[1];
            if (!registry.TryGetValue(toolName, out var entry))
            {
                stdout.WriteLine(JsonSerializer.Serialize(new { ok = false, error = $"Unknown tool \"{toolName}\". Available: {string.Join(", ", registry.Keys.OrderBy(k => k))}" }, fmt));
                return 1;
            }

            JsonObject payload;
            try { payload = ReadPayload(args); }
            catch (Exception e)
            {
                stdout.WriteLine(JsonSerializer.Serialize(new { ok = false, error = "Invalid JSON input: " + e.Message }, fmt));
                return 1;
            }

            try
            {
                var result = await InvokeAsync(entry, payload, ct);
                var json = JsonSerializer.Serialize(result, fmt);
                stdout.WriteLine(json);
                return ResultHasFailedStep(result) ? 1 : 0;
            }
            catch (Exception e)
            {
                var root = e is TargetInvocationException tie && tie.InnerException != null ? tie.InnerException : e;
                stdout.WriteLine(JsonSerializer.Serialize(new { ok = false, error = root.Message }, fmt));
                stderr.WriteLine($"MAPKIT_CLI_ERROR tool={toolName} type={root.GetType().Name}: {root.Message}");
                return 1;
            }
        }

        stdout.WriteLine(JsonSerializer.Serialize(new { ok = false, error = $"Unknown subcommand \"{pos[0]}\"." }, fmt));
        return 1;
    }

    static bool ResultHasFailedStep(object? result)
    {
        if (result is JsonElement el && el.ValueKind == JsonValueKind.Object)
        {
            if (el.TryGetProperty("failedStep", out var fs) && fs.ValueKind == JsonValueKind.String && !string.IsNullOrEmpty(fs.GetString()))
                return true;
            if (el.TryGetProperty("ok", out var okProp) && okProp.ValueKind == JsonValueKind.False)
                return true;
        }
        return false;
    }

    sealed class ToolEntry
    {
        public required string Name { get; init; }
        public required string Scope { get; init; }
        public required bool ReadOnly { get; init; }
        public required string Description { get; init; }
        public required object Target { get; init; }
        public required MethodInfo Method { get; init; }
        public required ParameterInfo[] Parameters { get; init; }
    }

    static Dictionary<string, ToolEntry> DiscoverTools(KitTools kitTools, EditorTools editorTools)
    {
        var map = new Dictionary<string, ToolEntry>(StringComparer.OrdinalIgnoreCase);
        void Scan(object target, string scope)
        {
            foreach (var m in target.GetType().GetMethods(BindingFlags.Public | BindingFlags.Instance))
            {
                var attr = m.GetCustomAttribute<McpServerToolAttribute>();
                if (attr == null) continue;
                var name = attr.Name ?? m.Name;
                var desc = m.GetCustomAttribute<DescriptionAttribute>()?.Description ?? "";
                var userParams = m.GetParameters()
                    .Where(p => p.ParameterType != typeof(CancellationToken) &&
                                !(p.ParameterType.IsGenericType && p.ParameterType.GetGenericTypeDefinition() == typeof(IProgress<>)))
                    .ToArray();
                map[name] = new ToolEntry
                {
                    Name = name,
                    Scope = scope,
                    ReadOnly = attr.ReadOnly,
                    Description = desc,
                    Target = target,
                    Method = m,
                    Parameters = userParams,
                };
            }
        }
        Scan(kitTools, "offline");
        Scan(editorTools, "editor");
        return map;
    }

    static async Task<object?> InvokeAsync(ToolEntry entry, JsonObject payload, CancellationToken ct)
    {
        var validNames = new HashSet<string>(entry.Parameters.Select(p => p.Name ?? ""), StringComparer.OrdinalIgnoreCase);
        var unknown = payload.Select(kv => kv.Key).Where(k => !validNames.Contains(k)).ToList();
        if (unknown.Count > 0)
        {
            var validList = entry.Parameters.Length == 0 ? "(none)" : string.Join(", ", entry.Parameters.Select(p => p.Name));
            throw new KitException($"Unknown parameter(s) for tool \"{entry.Name}\": {string.Join(", ", unknown)}. Valid parameters: {validList}.");
        }

        var allParams = entry.Method.GetParameters();
        var invokeArgs = new object?[allParams.Length];
        for (int i = 0; i < allParams.Length; i++)
        {
            var p = allParams[i];
            if (p.ParameterType == typeof(CancellationToken)) { invokeArgs[i] = ct; continue; }
            if (p.ParameterType.IsGenericType && p.ParameterType.GetGenericTypeDefinition() == typeof(IProgress<>)) { invokeArgs[i] = null; continue; }

            var propName = p.Name ?? "";
            JsonNode? node = null;
            bool found = false;
            foreach (var kv in payload)
            {
                if (kv.Key.Equals(propName, StringComparison.OrdinalIgnoreCase))
                {
                    node = kv.Value;
                    found = true;
                    break;
                }
            }

            if (found)
            {
                if (node == null)
                {
                    bool allowsNull = Nullable.GetUnderlyingType(p.ParameterType) != null || (!p.ParameterType.IsValueType && p.HasDefaultValue && p.DefaultValue == null);
                    if (!allowsNull)
                        throw new KitException($"Parameter \"{propName}\" ({FriendlyType(p.ParameterType)}) for tool \"{entry.Name}\" cannot be null.");
                    invokeArgs[i] = null;
                }
                else
                {
                    invokeArgs[i] = node.Deserialize(p.ParameterType);
                }
            }
            else if (p.HasDefaultValue)
            {
                invokeArgs[i] = p.DefaultValue;
            }
            else
            {
                throw new KitException($"Missing required parameter \"{propName}\" ({FriendlyType(p.ParameterType)}) for tool \"{entry.Name}\".");
            }
        }

        var ret = entry.Method.Invoke(entry.Target, invokeArgs);
        if (ret is Task task)
        {
            await task.ConfigureAwait(false);
            var prop = task.GetType().GetProperty("Result");
            return prop?.GetValue(task);
        }
        return ret;
    }

    static JsonObject ReadPayload(string[] args)
    {
        string? jsonText = null;
        for (int i = 0; i < args.Length; i++)
        {
            if (args[i].Equals("--file", StringComparison.OrdinalIgnoreCase))
            {
                if (i + 1 >= args.Length) throw new InvalidOperationException("--file requires a file path.");
                jsonText = File.ReadAllText(args[++i], Encoding.UTF8);
            }
            else if (args[i].StartsWith("--file=", StringComparison.OrdinalIgnoreCase))
            {
                jsonText = File.ReadAllText(args[i][7..], Encoding.UTF8);
            }
            else if (args[i].Equals("--json", StringComparison.OrdinalIgnoreCase))
            {
                if (i + 1 >= args.Length) throw new InvalidOperationException("--json requires a JSON object argument.");
                jsonText = args[++i];
            }
            else if (args[i].StartsWith("--json=", StringComparison.OrdinalIgnoreCase))
            {
                jsonText = args[i][7..];
            }
        }
        if (string.IsNullOrWhiteSpace(jsonText)) return new JsonObject();
        var node = JsonNode.Parse(jsonText);
        if (node is not JsonObject obj) throw new InvalidOperationException("Root JSON payload must be an object ({...}).");
        return obj;
    }

    static readonly HashSet<string> ValueFlags = new(StringComparer.OrdinalIgnoreCase)
    {
        "--project", "--ucu", "--retail", "--kit", "--json", "--file",
    };

    static List<string> Positionals(string[] args)
    {
        var list = new List<string>();
        for (int i = 0; i < args.Length; i++)
        {
            var a = args[i];
            if (a.StartsWith("--", StringComparison.Ordinal))
            {
                if (!a.Contains('=') && ValueFlags.Contains(a) && i + 1 < args.Length) i++;
                continue;
            }
            list.Add(a);
        }
        return list;
    }

    static string? FirstPositional(string[] args) => Positionals(args).FirstOrDefault();

    static string FriendlyType(Type t)
    {
        var u = Nullable.GetUnderlyingType(t);
        if (u != null) return FriendlyType(u) + "?";
        return t == typeof(string) ? "string" : t == typeof(int) ? "int" : t == typeof(float) ? "float" : t == typeof(bool) ? "bool" : t.Name;
    }
}
