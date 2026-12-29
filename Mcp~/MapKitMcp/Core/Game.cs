// Starting UCU on a kit map, as the kit's Test Map in UCU does at its last step (Editor~/TestMap.cs): BattleTech.exe from the
// install, in the install folder, with -ucuMap <map> [-ucuContract <layer>] and UCU_MAPKIT_TESTMAP=1, which makes MapKitLoader
// skip the first-run notices for that session only.
using System.Diagnostics;
using System.Text.RegularExpressions;

namespace UCU.MapKit.Mcp.Core;

public sealed class StartResult
{
    public string Command { get; set; } = "";
    public int? ProcessId { get; set; }
    public string Map { get; set; } = "";
    public string? Contract { get; set; }
    public List<string> InstalledIn { get; set; } = new();
    public List<string> Warnings { get; set; } = new();
    public string Next { get; set; } = "";
}

public static class Game
{
    public const string Exe = "BattleTech.exe";
    public const string TestMapVariable = "UCU_MAPKIT_TESTMAP";
    static readonly Regex ContractText = new(@"^[A-Za-z0-9 _.\-]{1,128}$");

    /// <summary>Starts the game; <paramref name="start"/> is replaceable so tests record the start instead.</summary>
    public static StartResult Start(string install, string map, string? contract, bool skipNotices, string? kitLoaderVersion,
        Func<ProcessStartInfo, int?>? start = null, Func<bool>? running = null)
    {
        if (!MissionLayouts.FileSafeId.IsMatch(map ?? "")) throw new KitException("A map id has letters, numbers, - and _ only.");
        if (contract != null && !ContractText.IsMatch(contract)) throw new KitException("-ucuContract takes a layer id, name or GUID: letters, numbers, spaces, '.', '-' and '_' only.");
        var exe = Path.Combine(install, Exe);
        if (!File.Exists(exe)) throw new KitException($"{install} has no {Exe}: --ucu must be the folder UCU is installed in.");
        var mods = Path.Combine(install, "Mods");
        if (!File.Exists(Path.Combine(mods, "ModTek", "lib", "coreclr10", "0Harmony.dll")) &&
            !File.Exists(Path.Combine(mods, "ModTek", "lib", "0Harmony.dll")))
            throw new KitException($"{install} has no ModTek 5 in Mods\\ModTek (0Harmony.dll is missing under Mods\\ModTek\\lib): kit maps load through it. Turn on Mod support in UCU's launcher.");
        var r = new StartResult { Map = map!, Contract = contract };
        var holders = Discovery.ModsHolding(mods, map!);
        r.InstalledIn = holders.Select(Path.GetFileName).ToList()!;
        if (holders.Count == 0) throw new KitException($"{map} is not installed in {mods}. Build it and install it first (Test Map in UCU does both), or copy MapKitOutput\\{map} there.");
        var disabled = holders.Select(Discovery.ReadInstalled).Where(m => !m.Enabled).Select(m => m.Folder).ToList();
        if (disabled.Count == holders.Count) throw new KitException($"{map} is installed only in mods that are turned off ({string.Join(", ", disabled)}). Turn one on in UCU's mod settings.");
        if (holders.Count > 1) r.Warnings.Add($"{map} is installed in {holders.Count} mods ({string.Join(", ", r.InstalledIn)}); keep one, or the game may load the wrong copy.");

        var loaderJson = Path.Combine(mods, KitFiles.LoaderMod, "mod.json");
        var loader = Discovery.ModVersion(loaderJson);
        if (!File.Exists(Path.Combine(mods, KitFiles.LoaderMod, KitFiles.LoaderMod + ".dll")) || loader == null)
            throw new KitException($"MapKitLoader is not installed in {mods}. Test Map in UCU installs it, or copy MapKitOutput\\_loader\\MapKitLoader from your project.");
        if (kitLoaderVersion != null && Discovery.CompareVersions(loader, kitLoaderVersion) < 0)
            throw new KitException($"The installed MapKitLoader is {loader}, older than the kit's {kitLoaderVersion}: it may not know -ucuMap or map packages. Run Test Map in UCU once, which replaces it.");

        if ((running ?? IsRunning)()) throw new KitException("BattleTech is already running. Close it first: two copies share one save folder and one mod cache.");

        var info = new ProcessStartInfo(exe) { WorkingDirectory = install, UseShellExecute = false };
        info.ArgumentList.Add("-ucuMap"); info.ArgumentList.Add(map!);
        if (contract != null) { info.ArgumentList.Add("-ucuContract"); info.ArgumentList.Add(contract); }
        if (skipNotices) info.Environment[TestMapVariable] = "1";
        r.Command = $"\"{exe}\" -ucuMap {map}" + (contract != null ? $" -ucuContract \"{contract}\"" : "") + (skipNotices ? $" ({TestMapVariable}=1)" : "");
        r.ProcessId = (start ?? (i => Process.Start(i)?.Id))(info);
        r.Next = "MapKitLoader skips the intro, opens Skirmish, picks the map and presses BEGIN MISSION. If the game stops in a menu, read_loader_log names the step that did not happen; read_missioncontrol_log shows the layout and modules once the mission loads.";
        return r;
    }

    public static bool IsRunning() => Process.GetProcessesByName(Path.GetFileNameWithoutExtension(Exe)).Length > 0;
}
