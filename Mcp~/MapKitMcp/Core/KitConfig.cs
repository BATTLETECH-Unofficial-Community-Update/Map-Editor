// The server's settings: the kit project, the UCU install, the retail install and the kit folder. They come from the command
// line or the environment, which the user sets in the client's config; no tool can change them. Each one says where it came from.
using System.Runtime.Versioning;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.Win32;

namespace UCU.MapKit.Mcp.Core;

public sealed class Setting
{
    public string? Value { get; init; }
    public string Source { get; init; } = "not set";
    public bool IsSet => !string.IsNullOrEmpty(Value);
}

public sealed class KitConfig
{
    /// <summary>The Unity Editor and UCU release the kit targets (Sam, 2026-12-23: the kit moves to 7000.0.0b2 and UCU 3.1.12-2B).</summary>
    public const string TargetUnity = "7000.0.0b2";
    public const string TargetUcu = "3.1.12-2B";
    public const string PackageName = "com.ucu.mapkit";
    /// <summary>The Editor's EditorPrefs key for the UCU install (Editor~/TestMap.cs InstallPref).</summary>
    public const string InstallPref = "UCU.MapKit.InstallFolder";

    public Setting Project { get; init; } = new();
    public Setting Ucu { get; init; } = new();
    public Setting Retail { get; init; } = new();
    public Setting Kit { get; init; } = new();

    public string? ProjectDir => Project.Value;
    public string? UcuDir => Ucu.Value;
    public string? KitDir => Kit.Value;

    public string RequireProject()
    {
        if (!Project.IsSet) throw new KitException("No kit project is set. Add --project \"<your kit project>\" to the server's arguments in your MCP client's settings (Documentation~/mcp.md).");
        if (!Directory.Exists(Path.Combine(Project.Value!, "Assets"))) throw new KitException($"The kit project {Project.Value} has no Assets folder. Check --project in the server's arguments.");
        return Project.Value!;
    }

    public string RequireUcu()
    {
        if (!Ucu.IsSet) throw new KitException("No UCU install is set. Add --ucu \"<UCU install>\" to the server's arguments, or set it in the Map Kit window's Build tab.");
        if (!Directory.Exists(Ucu.Value)) throw new KitException($"The UCU install folder {Ucu.Value} does not exist. Check --ucu in the server's arguments.");
        return Ucu.Value!;
    }

    public string RequireMods()
    {
        var mods = Path.Combine(RequireUcu(), "Mods");
        if (!Directory.Exists(mods)) throw new KitException($"{Ucu.Value} has no Mods folder. Turn on Mod support in UCU's launcher.");
        return mods;
    }

    public static KitConfig FromArgs(string[] args, Func<string, string?>? env = null, Func<string?>? editorInstall = null)
    {
        env ??= Environment.GetEnvironmentVariable;
        string? Arg(string name)
        {
            for (int i = 0; i < args.Length; i++)
            {
                if (args[i].Equals("--" + name, StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length) return args[i + 1];
                if (args[i].StartsWith("--" + name + "=", StringComparison.OrdinalIgnoreCase)) return args[i][(name.Length + 3)..];
            }
            return null;
        }
        Setting Pick(string name, string variable, Func<Setting>? fallback = null)
        {
            var a = Arg(name);
            if (!string.IsNullOrWhiteSpace(a)) return new Setting { Value = Full(a), Source = "--" + name };
            var e = env(variable);
            if (!string.IsNullOrWhiteSpace(e)) return new Setting { Value = Full(e), Source = variable };
            return fallback?.Invoke() ?? new Setting();
        }

        var kit = Pick("kit", "MAPKIT_KIT", () => FindKit(AppContext.BaseDirectory) is { } k ? new Setting { Value = k, Source = "the kit folder the server was built in" } : new Setting());
        var project = Pick("project", "MAPKIT_PROJECT", () => kit.IsSet && ProjectOfPackage(kit.Value!) is { } p ? new Setting { Value = p, Source = "the project whose Packages folder holds the kit" } : new Setting());
        var ucu = Pick("ucu", "MAPKIT_UCU", () =>
        {
            var fromEditor = (editorInstall ?? ReadEditorInstall)();
            return string.IsNullOrWhiteSpace(fromEditor) ? new Setting() : new Setting { Value = Full(fromEditor), Source = "the Map Kit window's Build tab (Unity's EditorPrefs)" };
        });
        var retail = Pick("retail", "MAPKIT_RETAIL");
        return new KitConfig { Project = project, Ucu = ucu, Retail = retail, Kit = kit };
    }

    static string Full(string p) => Path.GetFullPath(p.Trim().Trim('"')).TrimEnd('\\', '/');

    /// <summary>The kit folder: the nearest folder at or above <paramref name="start"/> whose package.json names com.ucu.mapkit.</summary>
    public static string? FindKit(string start)
    {
        for (var d = new DirectoryInfo(start); d != null; d = d.Parent)
        {
            var pj = Path.Combine(d.FullName, "package.json");
            if (File.Exists(pj) && File.ReadAllText(pj).Contains($"\"{PackageName}\"")) return d.FullName;
        }
        return null;
    }

    /// <summary>&lt;project&gt; when the kit is &lt;project&gt;/Packages/com.ucu.mapkit.</summary>
    public static string? ProjectOfPackage(string kit)
    {
        var d = new DirectoryInfo(kit);
        if (d.Parent?.Name.Equals("Packages", StringComparison.OrdinalIgnoreCase) == true && d.Parent.Parent is { } p
            && Directory.Exists(Path.Combine(p.FullName, "Assets"))) return p.FullName;
        return null;
    }

    /// <summary>The UCU install the Editor saved (EditorPrefs, HKCU\Software\Unity Technologies\Unity Editor 5.x, a value named
    /// UCU.MapKit.InstallFolder_h&lt;hash&gt; holding UTF-8 text). Read only; null when there is none.</summary>
    public static string? ReadEditorInstall() => OperatingSystem.IsWindows() ? ReadEditorInstallWindows() : null;

    [SupportedOSPlatform("windows")]
    static string? ReadEditorInstallWindows()
    {
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Unity Technologies\Unity Editor 5.x");
            if (key == null) return null;
            foreach (var name in key.GetValueNames().Where(n => Regex.IsMatch(n, "^" + Regex.Escape(InstallPref) + @"_h\d+$")))
            {
                var v = key.GetValue(name);
                var text = v is byte[] b ? Encoding.UTF8.GetString(b).TrimEnd('\0') : v as string;
                if (!string.IsNullOrWhiteSpace(text)) return text;
            }
        }
        catch (Exception) { }
        return null;
    }
}

/// <summary>A failure the user can act on; its message goes to the assistant as the tool's error result.</summary>
public sealed class KitException(string message) : Exception(message);
