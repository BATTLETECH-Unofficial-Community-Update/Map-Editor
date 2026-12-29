// The doctor: read-only checks of the server's settings, the kit project, the UCU install and the tools the kit needs, plus the
// kit's own setup/doctor.ps1 when the kit has it (it checks what setup needs: Unity, ilspycmd, the .NET 8 runtime and more).
// It installs nothing, writes nothing and makes no network call.
using System.Diagnostics;
using System.Text.RegularExpressions;

namespace UCU.MapKit.Mcp.Core;

public sealed class DoctorCheck
{
    public string Name { get; set; } = "";
    /// <summary>ok, problem, warning or skipped.</summary>
    public string Status { get; set; } = "ok";
    public string Detail { get; set; } = "";
    public string? Fix { get; set; }
}

public sealed class DoctorReport
{
    public Dictionary<string, string> Settings { get; set; } = new();
    public List<DoctorCheck> Checks { get; set; } = new();
    public string? KitDoctorScript { get; set; }
    public int? KitDoctorExitCode { get; set; }
    public string? KitDoctorOutput { get; set; }
    public int Problems => Checks.Count(c => c.Status == "problem");
}

public static class Doctor
{
    /// <summary>Runs a program and returns its exit code and output, or null when it cannot start. Replaceable in tests.</summary>
    public static Func<string, IEnumerable<string>, TimeSpan, (int Code, string Output)?> Run = RunProcess;

    public static DoctorReport Check(KitConfig cfg, Func<string>? bridgeStatus = null)
    {
        var r = new DoctorReport();
        foreach (var (name, s) in new[] { ("project", cfg.Project), ("ucu", cfg.Ucu), ("retail", cfg.Retail), ("kit", cfg.Kit) })
            r.Settings[name] = s.IsSet ? $"{s.Value} (from {s.Source})" : "not set";
        void Add(string name, string status, string detail, string? fix = null) => r.Checks.Add(new DoctorCheck { Name = name, Status = status, Detail = detail, Fix = fix });

        // The kit
        string? kitLoader = null;
        if (cfg.Kit.IsSet && File.Exists(Path.Combine(cfg.KitDir!, "package.json")))
        {
            kitLoader = Discovery.ModVersion(Path.Combine(cfg.KitDir!, "Loader~", "mod.json"));
            Add("kit", "ok", $"{cfg.KitDir}; its MapKitLoader source is {kitLoader ?? "missing"}");
        }
        else Add("kit", "warning", "The kit folder is not known, so the doctor cannot run setup/doctor.ps1 or compare MapKitLoader versions.", "Add --kit \"<kit folder>\" to the server's arguments.");

        // The project
        if (!cfg.Project.IsSet) Add("project", "problem", "No kit project is set.", "Add --project \"<your kit project>\" to the server's arguments in your MCP client's settings.");
        else if (!Directory.Exists(Path.Combine(cfg.ProjectDir!, "Assets"))) Add("project", "problem", $"{cfg.ProjectDir} is not a Unity project (no Assets folder).", "Point --project at the folder that holds Assets, Packages and ProjectSettings.");
        else
        {
            var p = cfg.ProjectDir!;
            var version = ReadUnityVersion(p);
            Add("project", "ok", p);
            Add("project Unity version", version == KitConfig.TargetUnity ? "ok" : version == null ? "warning" : "problem",
                version == null ? "ProjectSettings/ProjectVersion.txt is missing: the project has never been opened." : $"{version}; the kit needs {KitConfig.TargetUnity}",
                version != null && version != KitConfig.TargetUnity ? $"Make a new project with Unity {KitConfig.TargetUnity} and run setup into it (README, Setup)." : null);
            var package = Path.Combine(p, "Packages", KitConfig.PackageName, "package.json");
            Add("kit in project", File.Exists(package) ? "ok" : "problem", File.Exists(package) ? "Packages/com.ucu.mapkit" : "Packages/com.ucu.mapkit is missing.", File.Exists(package) ? null : "Run setup/setup-project.ps1 into the project (README, Setup).");
            var editorCode = Path.Combine(p, "Assets", "MapKit", "Editor");
            Add("kit Editor code", Directory.Exists(editorCode) ? "ok" : "problem", Directory.Exists(editorCode) ? "Assets/MapKit/Editor" : "Assets/MapKit/Editor is missing, so the kit's menus do not exist.", Directory.Exists(editorCode) ? null : "Run setup/install_editor_code.py with Unity closed (README, Updating the kit).");
            if (Directory.Exists(editorCode) && cfg.Kit.IsSet)
            {
                var missing = Directory.GetFiles(Path.Combine(cfg.KitDir!, "Editor~"), "*.cs").Select(Path.GetFileName).Where(f => !File.Exists(Path.Combine(editorCode, f!))).ToList();
                if (missing.Count > 0) Add("kit Editor code up to date", "warning", $"The project lacks {missing.Count} of the kit's Editor files ({string.Join(", ", missing.Take(5))}{(missing.Count > 5 ? ", ..." : "")}).", "Close Unity and run py -3 \"<project>\\Packages\\com.ucu.mapkit\\setup\\install_editor_code.py\" \"<project>\".");
                var runtimeSrc = Path.Combine(cfg.KitDir!, "Runtime~");
                var runtimeCode = Path.Combine(p, "Assets", "MapKit", "Runtime");
                if (Directory.Exists(runtimeSrc))
                {
                    var missingRuntime = Directory.GetFiles(runtimeSrc, "*.cs").Select(Path.GetFileName).Where(f => !File.Exists(Path.Combine(runtimeCode, f!))).ToList();
                    if (missingRuntime.Count > 0) Add("kit Runtime code up to date", "warning", $"The project lacks {missingRuntime.Count} of the kit's Runtime files ({string.Join(", ", missingRuntime.Take(5))}).", "Close Unity and run setup/update-project.ps1.");
                }
            }
            var maps = Discovery.MapScenes(p);
            Add("maps", maps.Count > 0 ? "ok" : "warning", maps.Count > 0 ? $"{maps.Count}: {string.Join(", ", maps.Take(10).Select(m => m.Id))}" : $"No map scenes under {KitFiles.MapsRoot} yet.", maps.Count > 0 ? null : "Make one: UCU Map Kit > New Map from Template, or Extract Retail Maps.");
            var lockFile = Path.Combine(p, "Temp", "UnityLockfile");
            Add("Unity Editor", "ok", File.Exists(lockFile) ? "the project looks open in a Unity Editor (Temp/UnityLockfile)" : "the project is not open in Unity");
        }

        // UCU
        if (!cfg.Ucu.IsSet) Add("UCU install", "problem", "No UCU install is set.", "Add --ucu \"<UCU install>\" to the server's arguments.");
        else
        {
            var u = cfg.UcuDir!;
            var exe = File.Exists(Path.Combine(u, Game.Exe));
            Add("UCU install", exe ? "ok" : "problem", exe ? u : $"{u} has no {Game.Exe}.", exe ? null : "Point --ucu at the folder UCU is installed in.");
            if (exe)
            {
                Add("UCU Managed", Directory.Exists(Path.Combine(u, "Managed")) ? "ok" : "problem", Directory.Exists(Path.Combine(u, "Managed")) ? "Managed beside BattleTech.exe (a Unity 7 player)" : "There is no Managed folder beside BattleTech.exe: this looks like a UCU 2.x (Unity 6) or retail install, which the kit does not support.", $"Install UCU {KitConfig.TargetUcu} or later.");
                var harmonyCore = Path.Combine(u, "Mods", "ModTek", "lib", "coreclr10", "0Harmony.dll");
                var harmonyLib = Path.Combine(u, "Mods", "ModTek", "lib", "0Harmony.dll");
                bool hasCore = File.Exists(harmonyCore);
                bool harmony = hasCore || File.Exists(harmonyLib);
                var harmonyRel = hasCore ? "Mods/ModTek/lib/coreclr10/0Harmony.dll" : "Mods/ModTek/lib/0Harmony.dll";
                Add("ModTek 5", harmony ? "ok" : "problem", harmony ? harmonyRel : "ModTek 5 is missing (0Harmony.dll under Mods\\ModTek\\lib).", harmony ? null : "Turn on Mod support in UCU's launcher, which installs it. ModTek 4.x does not run on UCU 3.x.");
                var mods = Path.Combine(u, "Mods");
                var loader = Discovery.ModVersion(Path.Combine(mods, KitFiles.LoaderMod, "mod.json"));
                if (loader == null) Add("MapKitLoader", "warning", "MapKitLoader is not installed yet.", "Test Map in UCU installs it.");
                else if (kitLoader != null && Discovery.CompareVersions(loader, kitLoader) < 0) Add("MapKitLoader", "problem", $"{loader} is installed, older than the kit's {kitLoader}.", "Run Test Map in UCU once: it replaces an older loader.");
                else Add("MapKitLoader", "ok", loader + (kitLoader != null ? $" (the kit's is {kitLoader})" : ""));
                var mc = Discovery.MissionControlDir(mods);
                Add("MissionControl", mc != null ? "ok" : "warning", mc != null ? Path.GetFileName(mc) + (Discovery.ReadInstalled(mc).Enabled ? "" : " (turned off)") : "MissionControl is not installed: mission layouts and scenario modules do nothing without it.", mc != null ? null : "Install UCU's MissionControl if your maps use mission layouts.");
            }
        }
        if (cfg.Retail.IsSet) Add("retail install", File.Exists(Path.Combine(cfg.Retail.Value!, Game.Exe)) ? "ok" : "warning", cfg.Retail.Value!);

        // Tools
        var sdks = Run("dotnet", new[] { "--list-sdks" }, TimeSpan.FromSeconds(30));
        var majors = sdks == null ? new List<int>() : Regex.Matches(sdks.Value.Output, @"^(\d+)\.", RegexOptions.Multiline).Select(m => int.Parse(m.Groups[1].Value)).ToList();
        Add(".NET SDK", majors.Any(m => m >= 10) ? "ok" : "problem", sdks == null ? "dotnet is not on PATH." : majors.Count == 0 ? "No .NET SDK is installed." : "SDKs: " + string.Join(", ", majors.Distinct()), majors.Any(m => m >= 10) ? null : "Install the .NET SDK 10 or later from dot.net.");
        var py = Run("py", new[] { "-3", "--version" }, TimeSpan.FromSeconds(30)) ?? Run("python", new[] { "--version" }, TimeSpan.FromSeconds(30));
        Add("Python 3", py is { Code: 0 } && py.Value.Output.Contains("Python 3") ? "ok" : "problem", py == null ? "Neither py nor python is on PATH." : py.Value.Output.Trim(), py is { Code: 0 } ? null : "Install Python 3 (python.org) with the py launcher.");

        if (bridgeStatus != null) Add("Editor bridge", "ok", bridgeStatus());

        // The kit's own doctor
        var script = cfg.Kit.IsSet ? Path.Combine(cfg.KitDir!, "setup", "doctor.ps1") : null;
        if (script != null && File.Exists(script))
        {
            r.KitDoctorScript = script;
            var args = new List<string> { "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", script };
            if (cfg.Ucu.IsSet) { args.Add("-Ucu"); args.Add(cfg.UcuDir!); }
            if (cfg.Retail.IsSet) { args.Add("-Retail"); args.Add(cfg.Retail.Value!); }
            if (cfg.Project.IsSet) { args.Add("-Project"); args.Add(cfg.ProjectDir!); }
            var run = Run("powershell", args, TimeSpan.FromMinutes(3));
            r.KitDoctorExitCode = run?.Code;
            r.KitDoctorOutput = run?.Output ?? "powershell could not be started.";
        }
        else Add("kit doctor (setup/doctor.ps1)", "skipped", "This kit has no setup/doctor.ps1; the checks above are the server's own.");
        return r;
    }

    public static string? ReadUnityVersion(string project)
    {
        var f = Path.Combine(project, "ProjectSettings", "ProjectVersion.txt");
        if (!File.Exists(f)) return null;
        var m = Regex.Match(File.ReadAllText(f), @"m_EditorVersion:\s*(\S+)");
        return m.Success ? m.Groups[1].Value : null;
    }

    static (int, string)? RunProcess(string exe, IEnumerable<string> args, TimeSpan timeout)
    {
        try
        {
            var info = new ProcessStartInfo(exe) { UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true, RedirectStandardInput = true, CreateNoWindow = true };
            foreach (var a in args) info.ArgumentList.Add(a);
            using var p = Process.Start(info);
            if (p == null) return null;
            p.StandardInput.Close();
            var stdout = p.StandardOutput.ReadToEndAsync();
            var stderr = p.StandardError.ReadToEndAsync();
            if (!p.WaitForExit(timeout)) { try { p.Kill(true); } catch (Exception) { } return (-1, $"stopped after {timeout.TotalSeconds:0} s"); }
            return (p.ExitCode, stdout.Result + stderr.Result);
        }
        catch (System.ComponentModel.Win32Exception) { return null; }
    }
}
