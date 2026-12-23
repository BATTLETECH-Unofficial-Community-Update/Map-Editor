// UCU Map Kit: what Test Map asks MapKitLoader to start, and what the game's logs said afterwards.
// - Options, per map and per machine (EditorPrefs, like the install folder): the Skirmish layer (-ucuContract, by the layer's
//   GUID), the mood (-ucuMood) and the two lances (-ucuPlayerLance, -ucuEnemyLance). Empty is the lobby's own choice. The loader
//   picks them in the lobby's own lists and logs one it cannot find (MapKitLoader.Launch.cs); the mood and lances need loader 0.6.0.
// - Report: once the game Test Map started has exited (or on Read the logs), the lines of <install>/Mods/MapKitLoader/
//   MapKitLoader.log and of MissionControl's output.log that concern the map, with a verdict and counts of errors and warnings.
//   Both logs are rewritten by each game start, so they hold the last run only. Nothing is written to the install.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using UnityEditor;
using UnityEngine;

namespace UCU.MapKit
{
    public static class TestMapOptions
    {
        static string Key(string map, string what) => $"UCU.MapKit.Test.{what}.{map}";
        static string Get(string map, string what) => EditorPrefs.GetString(Key(map, what), "");
        static void Set(string map, string what, string value) { if (string.IsNullOrWhiteSpace(value)) EditorPrefs.DeleteKey(Key(map, what)); else EditorPrefs.SetString(Key(map, what), value.Trim()); }

        public static string Layer(string map) => Get(map, "Layer");
        public static void SetLayer(string map, string guid) => Set(map, "Layer", guid);
        public static string Mood(string map) => Get(map, "Mood");
        public static void SetMood(string map, string mood) => Set(map, "Mood", mood);
        public static string PlayerLance(string map) => Get(map, "PlayerLance");
        public static void SetPlayerLance(string map, string id) => Set(map, "PlayerLance", id);
        public static string EnemyLance(string map) => Get(map, "EnemyLance");
        public static void SetEnemyLance(string map, string id) => Set(map, "EnemyLance", id);

        /// <summary>The game's command line for a map: -ucuMap and each option that is set.</summary>
        public static string Arguments(string map)
        {
            var args = new List<string> { "-ucuMap", Quote(map) };
            void Add(string name, string value) { if (value.Length > 0) { args.Add(name); args.Add(Quote(value)); } }
            Add("-ucuContract", Layer(map));
            Add("-ucuMood", Mood(map));
            Add("-ucuPlayerLance", PlayerLance(map));
            Add("-ucuEnemyLance", EnemyLance(map));
            return string.Join(" ", args);
        }

        static string Quote(string s) => s.IndexOfAny(new[] { ' ', '\t', '"' }) < 0 ? s : "\"" + s.Replace("\"", "") + "\"";

        /// <summary>The open map's Skirmish layers: the ones Test Map can start (the lobby only plays a skirmish layer).</summary>
        public static EncounterLayerData[] SkirmishLayers()
        {
            var parent = EncounterEdit.Parent();
            return parent == null ? new EncounterLayerData[0] : EncounterEdit.Layers(parent)
                .Where(l => l.SupportedContractTypeValue != null && !l.SupportedContractTypeValue.IsInvalidUnsetRow && l.SupportedContractTypeValue.IsSkirmish).ToArray();
        }

        /// <summary>The moods the lobby offers for the open map: the game's moods of its biome, then the map's own (New Mood).</summary>
        public static string[] Moods(string scenePath) =>
            PreviewRig.SupportedMoods().Concat(UCU.MapKit.Moods.MapMoods(scenePath).Select(Path.GetFileNameWithoutExtension)).Distinct().ToArray();

        /// <summary>The install's Skirmish lance files (data/lance/lancedef_arena_*), by id. The lobby offers those its budget
        /// allows, and the player's own lances.</summary>
        public static string[] Lances(string install)
        {
            var dir = string.IsNullOrEmpty(install) ? null : Path.Combine(install, "BattleTech_Data", "StreamingAssets", "data", "lance");
            if (dir == null || !Directory.Exists(dir)) return new string[0];
            return Directory.GetFiles(dir, "lancedef_arena_*.json").Select(Path.GetFileNameWithoutExtension).OrderBy(n => n, StringComparer.Ordinal).ToArray();
        }
    }

    public class TestMapReport
    {
        public string map, loaderLog, missionControlLog, verdict = "";
        public bool loaded, started;
        public int errors, warnings;
        public readonly List<string> loaderLines = new List<string>(), missionControlLines = new List<string>();
        public DateTime read = DateTime.Now;

        public const int MaxLines = 60;

        /// <summary>Reads both logs of the install for the map. A missing log is said, never an error.</summary>
        public static TestMapReport Read(string install, string map)
        {
            var r = new TestMapReport { map = map, loaderLog = Path.Combine(install ?? "", "Mods", BuildMod.LoaderMod, BuildMod.LoaderMod + ".log") };
            var mods = Path.Combine(install ?? "", "Mods");
            var mc = Directory.Exists(mods) ? ScenarioModules.MissionControlFolders(mods).FirstOrDefault() : null;
            r.missionControlLog = mc == null ? null : Path.Combine(mc, "output.log");

            var loader = ReadLines(r.loaderLog);
            if (loader == null) r.verdict = $"No {BuildMod.LoaderMod}.log in the install: the loader did not run (ModTek off, or the mod is missing).";
            else
            {
                foreach (var line in loader.Where(l => Concerns(l, map)))
                {
                    bool error = line.Contains("_ERROR") || line.StartsWith("LAUNCH_STOP", StringComparison.Ordinal) || line.StartsWith("MAPKIT_NEEDS_NEWER_LOADER", StringComparison.Ordinal);
                    bool warning = !error && (line.StartsWith("MAPKIT_SKIP", StringComparison.Ordinal) || line.StartsWith("MOOD_SKIP", StringComparison.Ordinal) || line.Contains(" is not ") || line.Contains(" matches no ") || line.StartsWith("MAPKIT_LOADER_OLDER", StringComparison.Ordinal) || line.Contains("READBACK map=" + map + " null"));
                    if (error) r.errors++;
                    if (warning) r.warnings++;
                    r.loaderLines.Add((error ? "ERROR  " : warning ? "WARN   " : "       ") + line);
                }
                r.loaded = loader.Any(l => l.StartsWith("MAPKIT_READBACK map=" + map + " path=", StringComparison.Ordinal));
                // Started for this map: the launch was for it (LAUNCH -ucuMap <map> ...) and reached BEGIN MISSION.
                r.started = loader.Any(l => l.StartsWith("LAUNCH -ucuMap " + map + " ", StringComparison.OrdinalIgnoreCase) || l.StartsWith("LAUNCH -ucuMap " + map + ":", StringComparison.OrdinalIgnoreCase))
                    && loader.Any(l => l.StartsWith("LAUNCH pressed BEGIN MISSION", StringComparison.Ordinal));
                var stop = loader.FirstOrDefault(l => l.StartsWith("LAUNCH_STOP", StringComparison.Ordinal));
                r.verdict = !r.loaded ? $"The game did not register {map}: see the loader's lines below."
                    : stop != null ? $"{map} was registered, but the start stopped: {stop}"
                    : r.started ? $"{map} was registered and the mission began."
                    : $"{map} was registered; the loader did not reach BEGIN MISSION (the game was closed first, or was not started by Test Map).";
            }

            var mcLines = r.missionControlLog == null ? null : ReadLines(r.missionControlLog);
            if (mcLines != null)
                foreach (var line in mcLines)
                {
                    var lower = line.ToLowerInvariant();
                    bool error = lower.Contains("[error]") || lower.Contains("exception");
                    bool warning = !error && (lower.Contains("[warning]") || lower.Contains("[warn]"));
                    if (!error && !warning && line.IndexOf(map, StringComparison.OrdinalIgnoreCase) < 0 && !line.Contains("ScenarioModule") && !line.Contains("MissionLayout")) continue;
                    if (error) r.errors++;
                    if (warning) r.warnings++;
                    r.missionControlLines.Add((error ? "ERROR  " : warning ? "WARN   " : "       ") + line);
                }
            Trim(r.loaderLines);
            Trim(r.missionControlLines);
            return r;
        }

        static bool Concerns(string line, string map) =>
            line.IndexOf(map, StringComparison.OrdinalIgnoreCase) >= 0 || line.StartsWith("LAUNCH", StringComparison.Ordinal) || line.StartsWith("MAPKIT_LOADER", StringComparison.Ordinal)
            || line.StartsWith("MAPKIT_DONE", StringComparison.Ordinal) || line.StartsWith("MOOD_DONE", StringComparison.Ordinal) || line.Contains("_ERROR") || line.StartsWith("MAPKIT_NEEDS_NEWER_LOADER", StringComparison.Ordinal)
            || line.StartsWith("MAPKIT_SKIP", StringComparison.Ordinal) || line.StartsWith("MOOD_SKIP", StringComparison.Ordinal);

        // The game may still hold the file open; read it shared.
        static List<string> ReadLines(string path)
        {
            if (string.IsNullOrEmpty(path) || !File.Exists(path)) return null;
            try
            {
                using (var s = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (var reader = new StreamReader(s))
                    return reader.ReadToEnd().Split('\n').Select(l => l.TrimEnd('\r')).Where(l => l.Length > 0).ToList();
            }
            catch (IOException) { return null; }
            catch (UnauthorizedAccessException) { return null; }
        }

        static void Trim(List<string> lines)
        {
            if (lines.Count <= MaxLines) return;
            int cut = lines.Count - MaxLines;
            // Errors and warnings are kept first; plain lines are dropped from the end.
            var keep = lines.Where(l => !l.StartsWith("       ", StringComparison.Ordinal)).Take(MaxLines).ToList();
            keep.AddRange(lines.Where(l => l.StartsWith("       ", StringComparison.Ordinal)).Take(MaxLines - keep.Count));
            var order = lines.Where(keep.Contains).ToList();
            lines.Clear();
            lines.AddRange(order);
            lines.Add($"       ({cut} more lines: open the log)");
        }
    }
}
