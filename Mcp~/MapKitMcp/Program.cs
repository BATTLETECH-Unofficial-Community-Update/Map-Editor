// UCU Map Kit MCP server: stdio, typed tools only (Documentation~/mcp.md).
//   dotnet MapKitMcp.dll --project <kit project> --ucu <UCU install> [--retail <retail install>] [--kit <kit folder>]
// stdout carries MCP messages only; logs go to stderr.
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Hosting;
using Microsoft.Extensions.Logging;
using UCU.MapKit.Mcp.Core;
using UCU.MapKit.Mcp.Tools;

if (args.Contains("--version")) { Console.WriteLine("MapKitMcp " + typeof(KitTools).Assembly.GetName().Version); return; }

var cfg = KitConfig.FromArgs(args);
if (CliRunner.IsCliInvocation(args))
{
    Environment.ExitCode = await CliRunner.RunAsync(args, cfg);
    return;
}
var builder = Host.CreateApplicationBuilder(new HostApplicationBuilderSettings { Args = Array.Empty<string>(), ContentRootPath = AppContext.BaseDirectory });
builder.Logging.ClearProviders();
builder.Logging.AddConsole(o => o.LogToStandardErrorThreshold = LogLevel.Trace);
builder.Logging.SetMinimumLevel(LogLevel.Warning);
builder.Services.AddSingleton(cfg);
builder.Services.AddSingleton<BridgeClient>();
builder.Services
    .AddMcpServer(o =>
    {
        o.ServerInfo = new() { Name = "ucu-mapkit", Title = "UCU Map Kit", Version = typeof(KitTools).Assembly.GetName().Version?.ToString(3) ?? "0" };
        o.ServerInstructions =
            "Tools for the UCU Map Kit, which makes BATTLETECH maps for UCU 3.x in Unity " + KitConfig.TargetUnity + ". " +
            "The user may not be a developer: explain in plain words and say what you will change before you change it. " +
            "Start with doctor when something fails. A map id is its scene's file name. World positions are metres, x east and z north. " +
            "Tools marked as needing the Editor work only while the user's Unity has UCU Map Kit > AI Assistant Bridge turned on; editor_status says whether it is.";
    })
    .WithStdioServerTransport()
    .WithTools<KitTools>()
    .WithTools<EditorTools>();
Console.Error.WriteLine($"UCU Map Kit MCP server: project {cfg.Project.Value ?? "(not set)"}, UCU {cfg.Ucu.Value ?? "(not set)"}, kit {cfg.Kit.Value ?? "(not found)"}");
await builder.Build().RunAsync();
