// UCU Map Kit: "Test map in UCU". One chain, each step named; the first failure stops it and says which step and why:
// install folder → Map Check → Export → Build Mod → copy the mod into <UCU>/Mods/<map> (delete, then copy) → install the
// shared MapKitLoader if it is missing → start UCU with -ucuMap and the Build tab's test options (TestMapOptions.cs). Once that
// game exits, the Build tab shows what MapKitLoader's and MissionControl's logs said about the map (TestMapReport). The kit
// bakes no lighting (map-kit-u7 D1): the game lights the map at runtime from its mood. The UCU install folder is per machine
// (EditorPrefs), never in the project.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEngine;
using UnityEngine.SceneManagement;
using Debug = UnityEngine.Debug;

namespace UCU.MapKit
{
    public class TestMapRun
    {
        public string map;
        public string install;
        public List<string> steps = new List<string>();
        public string failedStep;
        public string error;
        public bool running;
        /// <summary>The game's command line, from -ucuMap on.</summary>
        public string arguments;
        public bool Succeeded => !running && failedStep == null && steps.Count == TestMap.StepCount;
    }

    public static class TestMap
    {
        public const string InstallPref = "UCU.MapKit.InstallFolder";
        public const int StepCount = 7;
        public const string Exe = "BattleTech.exe";

        public static string InstallFolder
        {
            get => EditorPrefs.GetString(InstallPref, "");
            set => EditorPrefs.SetString(InstallPref, value ?? "");
        }

        /// <summary>Starts UCU: (exe, arguments, working folder) → what was started. Replaceable so a check can record the
        /// command instead of starting the game.</summary>
        /// <summary>Environment variable Test map sets on the UCU process it starts; MapKitLoader then skips the game's
        /// first-run notices (the Paradox welcome and the GDPR notice) for that session only. Nothing is written to the
        /// install's settings, and analytics are never touched.</summary>
        public const string TestMapVariable = "UCU_MAPKIT_TESTMAP";

        public static Func<string, string, string, string> Starter = (exe, args, dir) =>
        {
            var info = new ProcessStartInfo(exe, args) { WorkingDirectory = dir, UseShellExecute = false };
            info.EnvironmentVariables[TestMapVariable] = "1";
            var p = Process.Start(info);
            Watch(p.Id, dir, Current?.map);
            return $"started {exe} {args} (pid {p.Id}) in {dir} with {TestMapVariable}=1";
        };

        public static TestMapRun Current { get; private set; }
        public static event Action<TestMapRun> Ended;

        // ---- After the game exits ----

        const string WatchPid = "UCU.MapKit.TestMap.Pid", WatchInstall = "UCU.MapKit.TestMap.Install", WatchMap = "UCU.MapKit.TestMap.Map";

        /// <summary>What the logs said after the last test, or after Read the logs.</summary>
        public static TestMapReport LastReport { get; private set; }
        public static event Action<TestMapReport> ReportRead;
        /// <summary>True while a game Test Map started is still running.</summary>
        public static bool GameRunning => SessionState.GetInt(WatchPid, 0) != 0;

        /// <summary>Reads the install's logs for the map now (the Build tab's Read the logs).</summary>
        public static TestMapReport ReadReport(string install, string map)
        {
            LastReport = TestMapReport.Read(install, map);
            ReportRead?.Invoke(LastReport);
            return LastReport;
        }

        // The pid is kept in SessionState, so a script reload while the game runs still reads the logs when it exits.
        static void Watch(int pid, string install, string map)
        {
            if (string.IsNullOrEmpty(map)) return;
            SessionState.SetInt(WatchPid, pid);
            SessionState.SetString(WatchInstall, install);
            SessionState.SetString(WatchMap, map);
            EditorApplication.update -= Poll;
            EditorApplication.update += Poll;
        }

        [InitializeOnLoadMethod]
        static void Resume()
        {
            if (SessionState.GetInt(WatchPid, 0) != 0) EditorApplication.update += Poll;
        }

        static double nextPoll;

        static void Poll()
        {
            if (EditorApplication.timeSinceStartup < nextPoll) return;
            nextPoll = EditorApplication.timeSinceStartup + 2.0;
            int pid = SessionState.GetInt(WatchPid, 0);
            bool exited = true;
            try { using (var p = Process.GetProcessById(pid)) exited = p.HasExited; }
            catch (ArgumentException) { } // no such process: it has exited
            catch (InvalidOperationException) { }
            catch (System.ComponentModel.Win32Exception) { exited = false; } // there, but not ours to ask: ask again later
            if (!exited) return;
            EditorApplication.update -= Poll;
            var install = SessionState.GetString(WatchInstall, "");
            var map = SessionState.GetString(WatchMap, "");
            SessionState.EraseInt(WatchPid);
            var report = ReadReport(install, map);
            Debug.Log($"UCU Map Kit: Test map: the game has exited. {report.verdict} {report.errors} error(s), {report.warnings} warning(s) in the logs; the Build tab lists them.");
        }

        [MenuItem("UCU Map Kit/Test Map in UCU")]
        static void Menu()
        {
            var w = MapKitWindow.OpenTab(MapKitWindow.Tab.Build);
            if (string.IsNullOrEmpty(InstallFolder)) { Debug.LogWarning("UCU Map Kit: set the UCU install folder in the Map Kit window's Build tab first."); return; }
            Run();
            w.Repaint();
        }

        /// <summary>Runs the chain on the open map; Current and Ended report the end.</summary>
        public static TestMapRun Run(string install = null)
        {
            if (Current != null && Current.running) throw new InvalidOperationException("Test map is already running.");
            var r = Current = new TestMapRun { install = install ?? InstallFolder, running = true, map = SceneManager.GetActiveScene().name };
            if (!Step(r, "1/7 Install folder", () => CheckInstall(r.install))) return r;
            if (!Step(r, "2/7 Map Check", () =>
            {
                var errors = MapCheck.Run().Where(e => e.severity == MapCheckSeverity.Error).ToList();
                if (errors.Count > 0) throw new InvalidOperationException($"{errors.Count} error(s); open the Check tab to fix them. {string.Join(" ", errors.Select(e => e.ToString()))}");
                return "0 errors";
            })) return r;
            if (!Step(r, "3/7 Export", () =>
            {
                if (SceneManager.GetActiveScene().isDirty) throw new InvalidOperationException("The scene has unsaved changes. Save it first.");
                var x = MapExport.Export(validate: true);
                if (x.validation.Count > 0) throw new InvalidOperationException($"{x.validation.Count} validation error(s): {string.Join("; ", x.validation)}");
                return $"{x.files.Count} files";
            })) return r;
            return Continue(r);
        }

        static TestMapRun Continue(TestMapRun r)
        {
            BuildModResult built = null;
            if (!Step(r, "4/7 Build Mod", () =>
            {
                built = BuildMod.Build();
                if (built.failedStep != null) throw new InvalidOperationException($"Build Mod stopped at its step {built.failedStep}: {built.error}");
                return $"{built.files.Count} files in {built.outputDir}";
            })) return r;
            if (!Step(r, "5/7 Install the map", () => CopyFolder(built.outputDir, Path.Combine(r.install, "Mods", built.map)))) return r;
            if (!Step(r, "6/7 MapKitLoader", () => InstallLoader(r.install))) return r;
            r.arguments = TestMapOptions.Arguments(built.map);
            if (!Step(r, "7/7 Start UCU", () => Starter(Path.Combine(r.install, Exe), r.arguments, r.install))) return r;
            r.running = false;
            Debug.Log($"UCU Map Kit: Test map: {r.map} is installed in {r.install}\\Mods and UCU was started with {r.arguments}: the map starts by itself (MapKitLoader presses Skirmish, selects the map, then Play and BEGIN MISSION). The same arguments work by hand: BattleTech.exe {r.arguments}.");
            Ended?.Invoke(r);
            return r;
        }

        static bool Step(TestMapRun r, string name, Func<string> body, bool record = true)
        {
            try
            {
                var detail = body();
                if (record) r.steps.Add($"{name}: {detail}");
                Debug.Log($"UCU Map Kit: Test map step {name}: {detail}");
                return true;
            }
            catch (Exception e)
            {
                r.failedStep = name.Replace(" (started)", "");
                r.error = e.Message;
                r.running = false;
                Debug.LogError($"UCU Map Kit: Test map stopped at step {r.failedStep}: {e.Message}");
                Ended?.Invoke(r);
                return false;
            }
        }

        internal static string FindHarmonyDll(string install)
        {
            var coreclr = Path.Combine(install, "Mods", "ModTek", "lib", "coreclr10", "0Harmony.dll");
            if (File.Exists(coreclr)) return coreclr;
            var lib = Path.Combine(install, "Mods", "ModTek", "lib", "0Harmony.dll");
            return File.Exists(lib) ? lib : null;
        }

        static string CheckInstall(string dir)
        {
            if (string.IsNullOrEmpty(dir)) throw new InvalidOperationException("No UCU install folder is set. Choose it in the Build tab.");
            if (!Directory.Exists(dir)) throw new InvalidOperationException($"The UCU install folder {dir} does not exist.");
            if (!File.Exists(Path.Combine(dir, Exe))) throw new InvalidOperationException($"{dir} has no {Exe}: choose the folder UCU is installed in.");
            if (FindHarmonyDll(dir) == null) throw new InvalidOperationException($"{dir} has no ModTek 5 in Mods\\ModTek (0Harmony.dll is missing under Mods\\ModTek\\lib): kit maps load through it. Turn on Mod support in UCU's launcher, which installs it. ModTek 4.x does not run on UCU 3.x.");
            return dir;
        }

        // Delete, then copy, file by file: nothing is written through an old file or a link left in the target.
        internal static string CopyFolder(string from, string to)
        {
            if (Directory.Exists(to)) Directory.Delete(to, true);
            int n = 0; long bytes = 0;
            foreach (var f in Directory.GetFiles(from, "*", SearchOption.AllDirectories))
            {
                var dst = Path.Combine(to, f.Substring(from.Length + 1));
                Directory.CreateDirectory(Path.GetDirectoryName(dst));
                File.Copy(f, dst);
                n++; bytes += new FileInfo(dst).Length;
            }
            return $"{n} files, {bytes:N0} B in {to}";
        }

        static string LoaderVersion(string modJson)
        {
            if (!File.Exists(modJson)) return null;
            var m = System.Text.RegularExpressions.Regex.Match(File.ReadAllText(modJson), "\"Version\"\\s*:\\s*\"([^\"]+)\"");
            return m.Success ? m.Groups[1].Value : null;
        }

        // One MapKitLoader serves every kit map. When it is missing or older than the kit's, it is built from the kit's Loader~ source
        // against this install's game code and ModTek's Harmony (the README's dotnet command), outside the package, then copied in.
        // A newer one (from a map's release zip, or a newer kit) is kept: it reads every map an older one does.
        static string InstallLoader(string install)
        {
            var target = Path.Combine(install, "Mods", BuildMod.LoaderMod);
            // An older loader lacks what this kit's maps and Test Map use (-ucuMap, packages), so the version is the test, not the DLL alone.
            var installedVersion = LoaderVersion(Path.Combine(target, "mod.json"));
            // The kit's scripts run from the copy in Assets/MapKit/Editor (map-kit-u7 D2), so Loader~ is found in the installed
            // package, not beside this script.
            var root = RetailMaps.PackageRoot();
            var src = Path.Combine(root, "Loader~");
            if (!File.Exists(Path.Combine(src, BuildMod.LoaderMod + ".csproj")))
                throw new InvalidOperationException($"The kit's loader source is not at {src}.");
            var kitVersion = LoaderVersion(Path.Combine(src, "mod.json"));
            if (File.Exists(Path.Combine(target, BuildMod.LoaderMod + ".dll")) && installedVersion != null && ReleaseZip.CompareVersions(installedVersion, kitVersion) >= 0)
                return installedVersion == kitVersion ? $"{installedVersion} already installed in {target}" : $"kept the installed {installedVersion}, newer than this kit's {kitVersion}, in {target}";
            var work = Path.Combine(Path.GetDirectoryName(Application.dataPath), "MapKitOutput", "_loader");
            if (Directory.Exists(work)) Directory.Delete(work, true);
            var srcCopy = Path.Combine(work, "src");
            CopyFolder(src, srcCopy);
            var outDir = Path.Combine(work, BuildMod.LoaderMod);
            // A Unity 7 (CoreCLR) player keeps its managed assemblies beside BattleTech.exe, not under BattleTech_Data.
            var managed = Path.Combine(install, "Managed");
            var harmony = FindHarmonyDll(install) ?? Path.Combine(install, "Mods", "ModTek", "lib", "0Harmony.dll");
            var args = $"build \"{Path.Combine(srcCopy, BuildMod.LoaderMod + ".csproj")}\" -c Release -nologo \"-p:ManagedDir={managed}\" \"-p:HarmonyDll={harmony}\" -o \"{outDir}\"";
            string output;
            int code;
            try
            {
                var p = Process.Start(new ProcessStartInfo("dotnet", args) { UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true, CreateNoWindow = true, WorkingDirectory = srcCopy });
                output = p.StandardOutput.ReadToEnd() + p.StandardError.ReadToEnd();
                p.WaitForExit();
                code = p.ExitCode;
            }
            catch (System.ComponentModel.Win32Exception)
            {
                throw new InvalidOperationException($"{BuildMod.LoaderMod} is not installed and the .NET SDK (dotnet) is not on this machine to build it. Install the .NET SDK, or build the loader as the kit README says and put it in {target}.");
            }
            File.WriteAllText(Path.Combine(work, "build.log"), output);
            if (code != 0 || !File.Exists(Path.Combine(outDir, BuildMod.LoaderMod + ".dll")))
                throw new InvalidOperationException($"Building {BuildMod.LoaderMod} failed (dotnet exit {code}); the log is {Path.Combine(work, "build.log")}.");
            foreach (var f in Directory.GetFiles(outDir).Where(f => !f.EndsWith(".dll") && !f.EndsWith("mod.json")))
                File.Delete(f);
            return "built and installed: " + CopyFolder(outDir, target);
        }
    }
}
