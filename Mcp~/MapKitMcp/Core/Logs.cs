// The two logs a kit map leaves in a UCU install: MapKitLoader.log (one line per map, layer and launch step; Loader~) and
// MissionControl's output.log. Read only, streamed, the last lines kept.
using System.Text.RegularExpressions;

namespace UCU.MapKit.Mcp.Core;

public sealed class LogResult
{
    public string File { get; set; } = "";
    public bool Exists { get; set; }
    public DateTime? Modified { get; set; }
    public int TotalLines { get; set; }
    public int MatchedLines { get; set; }
    public List<string> Lines { get; set; } = new();
    public int Errors { get; set; }
    public Dictionary<string, object?> Summary { get; set; } = new();
}

public static class Logs
{
    /// <summary>The loader's own lines, kept with any map filter: patching, scanning, the end count, the launch driver.</summary>
    static readonly string[] LoaderGlobal = { "PATCH", "SCAN_ERROR", "MAPKIT_DONE", "TESTMAP", "LAUNCH_STOP", "LAUNCH -ucuMap has no value" };

    /// <summary>A map id as a whole word: not inside a longer id.</summary>
    public static Regex Word(string token) => new("(?<![A-Za-z0-9_-])" + Regex.Escape(token) + "(?![A-Za-z0-9_-])");

    public static LogResult Loader(string mods, string? map, int maxLines)
    {
        var file = Path.Combine(mods, KitFiles.LoaderMod, "MapKitLoader.log");
        var word = map == null ? null : Word(map);
        var r = Tail(file, maxLines, line => word == null || word.IsMatch(line) || LoaderGlobal.Any(g => line.StartsWith(g, StringComparison.Ordinal)), _ => false);
        if (!r.Exists) return r;
        var all = ReadShared(file);
        r.Errors = all.Count(l => l.Contains("_ERROR") || l.StartsWith("MAPKIT_SKIP") || l.StartsWith("LAUNCH_STOP"));
        if (map != null)
        {
            r.Summary["registered"] = all.Any(l => l.StartsWith("MAPKIT_ROW Map id=" + map + " "));
            r.Summary["layers"] = all.Count(l => l.StartsWith("MAPKIT_ROW EncounterLayer id=" + map + "."));
            r.Summary["readback"] = all.LastOrDefault(l => l.StartsWith("MAPKIT_READBACK map=" + map + " "));
            r.Summary["skipped"] = all.Where(l => l.StartsWith("MAPKIT_SKIP") && word!.IsMatch(l)).ToList();
            r.Summary["launch"] = all.Where(l => l.StartsWith("LAUNCH")).ToList();
        }
        r.Summary["done"] = all.LastOrDefault(l => l.StartsWith("MAPKIT_DONE"));
        return r;
    }

    static readonly Regex ErrorLine = new(@"\bERROR\b|\[Error\]|\bError:|Exception\b|\bCould not\b");

    public static LogResult MissionControl(string mcDir, IEnumerable<string> tokens, bool scenarioLines, int maxLines)
    {
        var file = Path.Combine(mcDir, "output.log");
        var words = tokens.Where(t => !string.IsNullOrEmpty(t)).Distinct().Select(Word).ToList();
        bool any = words.Count > 0;
        var r = Tail(file, maxLines,
            line => !any || words.Any(w => w.IsMatch(line)) || (scenarioLines && (line.Contains("[ScenarioModuleRunner]") || line.Contains("[DataManager.LoadScenarioFiles]"))),
            line => line.Length > 0 && (char.IsWhiteSpace(line[0]) || line.StartsWith("---") || line.StartsWith("at ")));
        // A heuristic: HBS's log appender marks levels its own way, so a line counts as an error when it says ERROR, names an
        // exception or says it could not do something; stack-trace lines are not counted.
        r.Errors = r.Lines.Count(l => ErrorLine.IsMatch(l) && !char.IsWhiteSpace(l.FirstOrDefault()));
        return r;
    }

    /// <summary>All lines, read while the game may still be writing the file.</summary>
    public static List<string> ReadShared(string file)
    {
        using var stream = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        using var reader = new StreamReader(stream);
        var lines = new List<string>();
        for (string? line; (line = reader.ReadLine()) != null;) lines.Add(line);
        return lines;
    }

    /// <summary>Streams the file and keeps the last <paramref name="max"/> matching lines, with the continuation lines (stack
    /// traces) that follow a matching line.</summary>
    static LogResult Tail(string file, int max, Func<string, bool> match, Func<string, bool> continuation)
    {
        var r = new LogResult { File = file, Exists = File.Exists(file) };
        if (!r.Exists) return r;
        r.Modified = File.GetLastWriteTime(file);
        var keep = new Queue<string>();
        bool inMatch = false;
        using var stream = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        using var reader = new StreamReader(stream);
        for (string? line; (line = reader.ReadLine()) != null;)
        {
            r.TotalLines++;
            bool take = match(line) || (inMatch && continuation(line));
            inMatch = take;
            if (!take) continue;
            r.MatchedLines++;
            keep.Enqueue(line);
            if (keep.Count > max) keep.Dequeue();
        }
        r.Lines = keep.ToList();
        return r;
    }
}
