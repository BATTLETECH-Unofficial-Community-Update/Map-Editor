// UCU Map Kit: a release zip, so a map's download is complete. Takes a mod Build Mod or Map package made in <project>/MapKitOutput
// and writes MapKitOutput/_release/<mod>.zip holding two folders and a note: <mod>/ (the mod as built) and MapKitLoader/ (the
// loader this project built from the kit's Loader~, MapKitLoader.dll and mod.json only), and INSTALL.txt. A player unzips it into
// <UCU>/Mods. The loader is the kit's own code; it carries none of the game's. Nothing in MapKitOutput/<mod> changes.
// Why a zip and not a loader inside each map's folder: ModTek 5 searches Mods recursively and loads one mod per name, the one
// nearest the Mods folder and then the first by path, whatever its version, and marks every other copy a failed duplicate. A copy
// per map would put a failed mod in the player's list for every map after the first (DEVELOPING.md, Shipping MapKitLoader).
using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text.RegularExpressions;
using UnityEngine;

namespace UCU.MapKit
{
    public static class ReleaseZip
    {
        public const string Folder = "_release";
        public const string Note = "INSTALL.txt";

        static string Output => Path.Combine(Path.GetDirectoryName(Application.dataPath), "MapKitOutput");

        /// <summary>The version in the kit's Loader~/mod.json: the loader this kit builds.</summary>
        public static string KitLoaderVersion() => ModVersion(Path.Combine(RetailMaps.PackageRoot(), "Loader~", "mod.json"));

        /// <summary>The folder Test Map and setup build the loader into: MapKitOutput/_loader/MapKitLoader.</summary>
        public static string BuiltLoader => Path.Combine(Output, "_loader", BuildMod.LoaderMod);

        public static string ModVersion(string modJson)
        {
            if (!File.Exists(modJson)) return null;
            var m = Regex.Match(File.ReadAllText(modJson), "\"Version\"\\s*:\\s*\"([^\"]+)\"");
            return m.Success ? m.Groups[1].Value : null;
        }

        /// <summary>-1, 0 or 1 by System.Version; a missing or unreadable version counts as the oldest.</summary>
        public static int CompareVersions(string a, string b)
        {
            Version.TryParse(a ?? "", out var va);
            Version.TryParse(b ?? "", out var vb);
            return (va ?? new Version(0, 0)).CompareTo(vb ?? new Version(0, 0));
        }

        /// <summary>What a mod folder in MapKitOutput can be zipped as: a map Build Mod made, or a package.</summary>
        public static string[] Releasable() => !Directory.Exists(Output) ? new string[0] : Directory.GetDirectories(Output)
            .Where(d => !Path.GetFileName(d).StartsWith("_") && File.Exists(Path.Combine(d, "mod.json")))
            .Select(Path.GetFileName).OrderBy(m => m, StringComparer.Ordinal).ToArray();

        /// <summary>Writes MapKitOutput/_release/<mod>.zip and returns its path. Refuses when the project's built loader is missing or
        /// older than the kit's, so a zip never carries a loader the map was not built for.</summary>
        public static string Build(string mod)
        {
            var src = Path.Combine(Output, mod ?? "");
            if (string.IsNullOrEmpty(mod) || !File.Exists(Path.Combine(src, "mod.json")))
                throw new InvalidOperationException($"{src} has no mod.json: run Build Mod (or Build package) first.");
            var want = KitLoaderVersion();
            var have = ModVersion(Path.Combine(BuiltLoader, "mod.json"));
            if (!File.Exists(Path.Combine(BuiltLoader, BuildMod.LoaderMod + ".dll")) || have == null)
                throw new InvalidOperationException($"This project has no built {BuildMod.LoaderMod} in {BuiltLoader}. Press Test map in UCU once (it builds it), or run the kit's setup\\update-project.ps1 with -Ucu.");
            if (CompareVersions(have, want) < 0)
                throw new InvalidOperationException($"The project's built {BuildMod.LoaderMod} is {have}; this kit's is {want}. Press Test map in UCU once to build it again.");
            var dir = Path.Combine(Output, Folder);
            Directory.CreateDirectory(dir);
            var zip = Path.Combine(dir, mod + ".zip");
            if (File.Exists(zip)) File.Delete(zip);
            int files = 0;
            using (var archive = ZipFile.Open(zip, ZipArchiveMode.Create))
            {
                foreach (var f in Directory.GetFiles(src, "*", SearchOption.AllDirectories).OrderBy(f => f, StringComparer.Ordinal))
                {
                    archive.CreateEntryFromFile(f, mod + "/" + f.Substring(src.Length + 1).Replace('\\', '/'), System.IO.Compression.CompressionLevel.Optimal);
                    files++;
                }
                foreach (var f in new[] { BuildMod.LoaderMod + ".dll", "mod.json" })
                {
                    archive.CreateEntryFromFile(Path.Combine(BuiltLoader, f), BuildMod.LoaderMod + "/" + f, System.IO.Compression.CompressionLevel.Optimal);
                    files++;
                }
                var note = archive.CreateEntry(Note);
                using (var w = new StreamWriter(note.Open())) w.Write(InstallText(mod, have));
            }
            Debug.Log($"UCU Map Kit: release zip {zip}: {mod} ({files - 2} files), {BuildMod.LoaderMod} {have} and {Note}, {new FileInfo(zip).Length:N0} B.");
            return zip;
        }

        static string InstallText(string mod, string loader) =>
$@"{mod}: a map for BattleTech: Unofficial Community Update (UCU) 3.x, made with the UCU Map Kit.

Install
1. Unzip this into your UCU install's Mods folder (the folder beside BattleTech.exe), so you have
   Mods\{mod}\mod.json and Mods\{BuildMod.LoaderMod}\mod.json.
2. Keep Mod support on in UCU's launcher.
3. Start UCU. The map is in Skirmish's map list.

{BuildMod.LoaderMod} ({loader} in this zip) is the one small mod every kit map needs, and one copy serves them all. If your Mods
folder already has a {BuildMod.LoaderMod} folder, keep whichever is newer: compare the ""Version"" line in the two mod.json files,
and do not let the unzip replace a newer one. Keep only one {BuildMod.LoaderMod} folder: UCU's mod loader runs a single copy.
{BuildMod.LoaderMod}.log, in its folder, says which maps it added.

Kit maps do not load in retail BATTLETECH or in UCU 2.x.
";
    }
}
