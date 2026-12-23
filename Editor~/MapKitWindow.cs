// UCU Map Kit: the Map Kit window, three tabs.
// - Map: the map's settings (MapSettings.cs: display name, biome, weight, tags, preview picture, the biome's moods).
// - Check: runs MapCheck on the open map and lists each entry with a severity icon and word, a plain sentence, the object,
//   a Select button and, where the kit can repair it, a Fix button (one Undo step, then the check runs again); HBS's own
//   message is the tooltip. The summary says when the scene has unsaved changes (a Fix makes some), which Build Mod refuses.
// - Build: the UCU install folder (per machine), Test map in UCU (TestMap.cs) with what it starts and what the game's logs said
//   after it (TestMapOptions.cs), Map package (MapPackage.cs) and the release zip
//   (ReleaseZip.cs: a built map or package with MapKitLoader, for players). The kit bakes no lighting: the game lights
//   a map at runtime from its mood (map-kit-u7 D1), and a retail map keeps its own lighting data.
// The window holds no map state: it reads and writes the open scene. Buttons take keyboard focus (Tab) and activate with
// Enter or Space; the window and each action have a menu item, which the Shortcut Manager lists for a key binding.
using System.Collections.Generic;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEngine;
using UnityEngine.SceneManagement;
using UnityEngine.UIElements;

namespace UCU.MapKit
{
    public class MapKitWindow : EditorWindow
    {
        public enum Tab { Map, Check, Build }

        List<MapCheckEntry> entries;
        static bool fixedSinceSave;
        string checkedScene;
        ScrollView list;
        Label summary;
        [SerializeField] Tab tab = Tab.Check;
        readonly Dictionary<Tab, VisualElement> pages = new Dictionary<Tab, VisualElement>();
        readonly Dictionary<Tab, Button> buttons = new Dictionary<Tab, Button>();
        readonly MapTab mapTab = new MapTab();

        public IReadOnlyList<MapCheckEntry> Entries => entries;
        public Tab CurrentTab => tab;

        [MenuItem("UCU Map Kit/Map Check")]
        static void OpenCheckMenu() => OpenCheck();

        [MenuItem("UCU Map Kit/Map Settings")]
        static void OpenMapMenu() => OpenTab(Tab.Map);

        [MenuItem("UCU Map Kit/Test Map Settings")]
        static void OpenBuildMenu() => OpenTab(Tab.Build);

        public static MapKitWindow OpenCheck()
        {
            var w = OpenTab(Tab.Check);
            w.RunCheck();
            return w;
        }

        public static MapKitWindow OpenTab(Tab t)
        {
            var w = GetWindow<MapKitWindow>("Map Kit");
            w.minSize = new Vector2(520f, 240f);
            w.ShowTab(t);
            return w;
        }

        public void ShowTab(Tab t)
        {
            tab = t;
            foreach (var kv in pages) kv.Value.style.display = kv.Key == t ? DisplayStyle.Flex : DisplayStyle.None;
            foreach (var kv in buttons)
            {
                kv.Value.style.unityFontStyleAndWeight = kv.Key == t ? FontStyle.Bold : FontStyle.Normal;
                kv.Value.style.borderBottomWidth = kv.Key == t ? 2 : 0;
            }
            Repaint();
        }

        public void RunCheck()
        {
            entries = MapCheck.Run();
            var scene = SceneManager.GetActiveScene();
            checkedScene = string.IsNullOrEmpty(scene.path) ? "the unsaved scene" : scene.path;
            Rebuild();
        }

        void OnEnable() { EditorApplication.update += RepaintWhileBusy; TestMap.ReportRead += RepaintReport; }
        void OnDisable() { EditorApplication.update -= RepaintWhileBusy; TestMap.ReportRead -= RepaintReport; }
        void RepaintReport(TestMapReport _) => Repaint();

        // Test map runs in the background; the Build tab shows its state as it changes.
        void RepaintWhileBusy()
        {
            if (tab == Tab.Build && TestMap.Current != null && TestMap.Current.running)
                Repaint();
        }

        void CreateGUI()
        {
            var root = rootVisualElement;
            root.style.paddingLeft = root.style.paddingRight = 6;
            root.style.paddingTop = 4;

            var tabs = new VisualElement { style = { flexDirection = FlexDirection.Row, marginBottom = 4 } };
            foreach (var (t, tip) in new[] { (Tab.Map, "The map's settings: name, biome, how often it is picked, tags, preview picture."),
                (Tab.Check, "Map Check: problems that stop the map from exporting or playing."),
                (Tab.Build, "Test the map in UCU.") })
            {
                var b = new Button(() => ShowTab(t)) { text = t.ToString(), tooltip = tip, name = "tab-" + t.ToString().ToLowerInvariant() };
                b.style.borderBottomColor = new Color(0.24f, 0.49f, 0.9f);
                tabs.Add(b);
                buttons[t] = b;
            }
            root.Add(tabs);

            pages[Tab.Map] = new IMGUIContainer(mapTab.OnGUI) { name = "page-map", style = { flexGrow = 1 } };
            pages[Tab.Build] = new IMGUIContainer(BuildGUI) { name = "page-build", style = { flexGrow = 1 } };
            var check = new VisualElement { name = "page-check", style = { flexGrow = 1 } };
            var header = new VisualElement { style = { flexDirection = FlexDirection.Row, alignItems = Align.Center } };
            var run = new Button(RunCheck) { text = "Check map", tooltip = "Run Map Check on the open scene. It changes nothing in the map." };
            run.name = "check-map";
            header.Add(run);
            summary = new Label { style = { flexGrow = 1, whiteSpace = WhiteSpace.Normal, marginLeft = 6 } };
            summary.name = "summary";
            header.Add(summary);
            check.Add(header);
            list = new ScrollView(ScrollViewMode.Vertical) { style = { flexGrow = 1, marginTop = 4 } };
            list.name = "entries";
            check.Add(list);
            pages[Tab.Check] = check;
            foreach (var t in new[] { Tab.Map, Tab.Check, Tab.Build }) root.Add(pages[t]);
            ShowTab(tab);
            Rebuild();
        }

        Vector2 buildScroll;
        string[] builtMaps = new string[0];
        readonly List<string> packed = new List<string>();
        string packageName = "", packageStatus = "";
        string[] releasable = new string[0];
        int releaseIndex;
        string releaseStatus = "";

        void BuildGUI()
        {
            if (Event.current.type == EventType.Layout) { builtMaps = MapPackage.BuiltMaps(); releasable = ReleaseZip.Releasable(); }
            buildScroll = EditorGUILayout.BeginScrollView(buildScroll);
            EditorGUIUtility.labelWidth = 150f;

            EditorGUILayout.LabelField("UCU install", EditorStyles.boldLabel);
            EditorGUILayout.BeginHorizontal();
            var folder = EditorGUILayout.DelayedTextField(new GUIContent("UCU install folder", "The folder with UCU's BattleTech.exe. Kept on this computer only (Unity's EditorPrefs), not in the project."), TestMap.InstallFolder);
            if (folder != TestMap.InstallFolder) TestMap.InstallFolder = folder;
            if (GUILayout.Button("Browse…", GUILayout.Width(80)))
            {
                var picked = EditorUtility.OpenFolderPanel("UCU install folder", TestMap.InstallFolder, "");
                if (!string.IsNullOrEmpty(picked)) TestMap.InstallFolder = picked.Replace('/', Path.DirectorySeparatorChar);
            }
            EditorGUILayout.EndHorizontal();
            var exeFound = !string.IsNullOrEmpty(TestMap.InstallFolder) && File.Exists(Path.Combine(TestMap.InstallFolder, TestMap.Exe));
            EditorGUILayout.LabelField(" ", string.IsNullOrEmpty(TestMap.InstallFolder) ? "Not set." : exeFound ? $"{TestMap.Exe} found." : $"No {TestMap.Exe} in this folder.", EditorStyles.miniLabel);

            EditorGUILayout.Space();
            EditorGUILayout.LabelField("Test map", EditorStyles.boldLabel);
            EditorGUILayout.LabelField("Checks, exports, builds the mod, installs it and the MapKitLoader mod into the UCU install, and starts UCU.", EditorStyles.wordWrappedMiniLabel);
            var r = TestMap.Current;
            using (new EditorGUI.DisabledScope(r != null && r.running))
                if (GUILayout.Button("Test map in UCU"))
                    TryRun(() => TestMap.Run());
            DrawTestOptions();
            if (r != null)
            {
                foreach (var s in r.steps) EditorGUILayout.LabelField("Done: " + s, EditorStyles.wordWrappedMiniLabel);
                if (r.running) EditorGUILayout.LabelField("… running", EditorStyles.miniLabel);
                if (r.failedStep != null) EditorGUILayout.HelpBox($"Stopped at step {r.failedStep}: {r.error}", MessageType.Error);
                else if (r.Succeeded) EditorGUILayout.HelpBox($"{r.map} is installed in {Path.Combine(r.install, "Mods", r.map)} and UCU was started with {r.arguments}: the map starts by itself (Skirmish, the map, Play, BEGIN MISSION). By hand: BattleTech.exe {r.arguments}.", MessageType.Info);
            }
            DrawTestReport();

            EditorGUILayout.Space();
            EditorGUILayout.LabelField("Map package", EditorStyles.boldLabel);
            EditorGUILayout.LabelField("Bundles maps you have built with Build Mod into one mod.", EditorStyles.wordWrappedMiniLabel);
            foreach (var map in builtMaps)
            {
                bool had = packed.Contains(map), pack = EditorGUILayout.ToggleLeft(map, had);
                if (pack && !had) packed.Add(map); else if (!pack) packed.Remove(map);
            }
            packageName = EditorGUILayout.TextField(new GUIContent("Package name", "The mod's name and its folder in MapKitOutput. Letters, numbers, - or _."), packageName);
            if (GUILayout.Button("Build package"))
                try { packageStatus = $"Built {MapPackage.Build(packageName, packed.Where(builtMaps.Contains).ToList())}. Copy that folder into UCU's Mods folder."; }
                catch (System.Exception e) when (e is System.InvalidOperationException || e is IOException || e is System.UnauthorizedAccessException) { packageStatus = "Not built: " + e.Message; }
            if (packageStatus.Length > 0) EditorGUILayout.HelpBox(packageStatus, MessageType.None);

            EditorGUILayout.Space();
            EditorGUILayout.LabelField("Release zip", EditorStyles.boldLabel);
            EditorGUILayout.LabelField($"One zip for players: a map or package you built, with the {BuildMod.LoaderMod} it needs and an INSTALL.txt. They unzip it into UCU's Mods folder.", EditorStyles.wordWrappedMiniLabel);
            if (releasable.Length == 0) EditorGUILayout.LabelField(" ", "Nothing built yet: run Build Mod or Build package first.", EditorStyles.miniLabel);
            else
            {
                releaseIndex = Mathf.Clamp(releaseIndex, 0, releasable.Length - 1);
                releaseIndex = EditorGUILayout.Popup(new GUIContent("Map or package", "A folder in MapKitOutput that Build Mod or Build package made. The zip holds it as it was last built."), releaseIndex, releasable);
                if (GUILayout.Button("Make release zip"))
                    try { releaseStatus = $"Wrote {ReleaseZip.Build(releasable[releaseIndex])}."; }
                    catch (System.Exception e) when (e is System.InvalidOperationException || e is IOException || e is System.UnauthorizedAccessException) { releaseStatus = "Not made: " + e.Message; }
            }
            if (releaseStatus.Length > 0) EditorGUILayout.HelpBox(releaseStatus, MessageType.None);
            EditorGUILayout.EndScrollView();
        }

        // ---- Test options and the logs after a test (TestMapOptions.cs) ----

        [SerializeField] bool showTestOptions;

        void DrawTestOptions()
        {
            var scene = SceneManager.GetActiveScene();
            if (string.IsNullOrEmpty(scene.path)) return;
            var map = scene.name;
            showTestOptions = EditorGUILayout.Foldout(showTestOptions, new GUIContent("What the test starts", "The Skirmish layer, mood and lances MapKitLoader picks in the lobby. Kept on this computer, per map. Empty: the lobby's own choice."), true);
            if (!showTestOptions) return;
            using (new EditorGUI.IndentLevelScope())
            {
                var layers = TestMapOptions.SkirmishLayers();
                var layerLabels = new[] { "The first, as the game does" }.Concat(layers.Select(l => l.name)).ToArray();
                int li = System.Array.FindIndex(layers, l => l.encounterObjectGuid == TestMapOptions.Layer(map)) + 1;
                int lp = EditorGUILayout.Popup(new GUIContent("Skirmish layer", "-ucuContract: the encounter layer the lobby plays. Skirmish plays a skirmish (ArenaSkirmish) layer only; Add Contract Layer can add another."), li, layerLabels);
                if (lp != li) TestMapOptions.SetLayer(map, lp == 0 ? "" : layers[lp - 1].encounterObjectGuid);
                if (layers.Length == 0) EditorGUILayout.LabelField(" ", "The map has no skirmish layer: Skirmish cannot play it.", EditorStyles.miniLabel);

                Choice("Mood", "-ucuMood: one of the moods the lobby offers for the map's biome, or one of the map's own moods (New Mood). Needs MapKitLoader 0.6.0.", TestMapOptions.Mood(map),
                    TestMapOptions.Moods(scene.path), "The lobby's pick", v => TestMapOptions.SetMood(map, v));
                var lances = TestMapOptions.Lances(TestMap.InstallFolder);
                Choice("Player lance", "-ucuPlayerLance: a lance id. The lobby offers the stock lances its budget allows and your own saved lances; one it does not offer is logged and the lobby's kept. Needs MapKitLoader 0.6.0.",
                    TestMapOptions.PlayerLance(map), lances, "The lobby's", v => TestMapOptions.SetPlayerLance(map, v));
                Choice("Enemy lance", "-ucuEnemyLance: as Player lance, for the opposing force.", TestMapOptions.EnemyLance(map), lances, "The lobby's", v => TestMapOptions.SetEnemyLance(map, v));
                EditorGUILayout.LabelField(" ", "Command line: BattleTech.exe " + TestMapOptions.Arguments(map), EditorStyles.wordWrappedMiniLabel);
            }
        }

        // A list of known values beside a text box for any other.
        static void Choice(string label, string tip, string value, string[] known, string none, System.Action<string> set)
        {
            using (new EditorGUILayout.HorizontalScope())
            {
                var options = new[] { none }.Concat(known).ToArray();
                int current = value.Length == 0 ? 0 : System.Array.IndexOf(known, value) + 1;
                int pick = EditorGUILayout.Popup(new GUIContent(label, tip), current, options);
                if (pick != current && pick >= 0) { set(pick == 0 ? "" : known[pick - 1]); return; }
                var typed = EditorGUILayout.DelayedTextField(value, GUILayout.MinWidth(90f));
                if (typed != value) set(typed);
            }
        }

        void DrawTestReport()
        {
            var scene = SceneManager.GetActiveScene();
            var report = TestMap.LastReport;
            EditorGUILayout.Space();
            using (new EditorGUILayout.HorizontalScope())
            {
                EditorGUILayout.LabelField(new GUIContent("After the game", "What MapKitLoader.log and MissionControl's output.log said about the map in the last game. Read when the game Test Map started exits."), EditorStyles.boldLabel);
                using (new EditorGUI.DisabledScope(string.IsNullOrEmpty(TestMap.InstallFolder) || string.IsNullOrEmpty(scene.path)))
                    if (GUILayout.Button(new GUIContent("Read the logs", "Reads both logs of the install now, for the open map."), GUILayout.Width(110)))
                        TestMap.ReadReport(TestMap.InstallFolder, scene.name);
            }
            if (TestMap.GameRunning) EditorGUILayout.LabelField("The game is running; its logs are read when it exits.", EditorStyles.wordWrappedMiniLabel);
            if (report == null) return;
            EditorGUILayout.HelpBox($"{report.verdict} {report.errors} error(s), {report.warnings} warning(s). Read {report.read:HH:mm}.",
                report.errors > 0 || !report.loaded ? MessageType.Error : report.warnings > 0 ? MessageType.Warning : MessageType.Info);
            using (new EditorGUILayout.HorizontalScope())
            {
                using (new EditorGUI.DisabledScope(!File.Exists(report.loaderLog ?? "")))
                    if (GUILayout.Button(new GUIContent("Open MapKitLoader.log", report.loaderLog))) EditorUtility.OpenWithDefaultApp(report.loaderLog);
                using (new EditorGUI.DisabledScope(!File.Exists(report.missionControlLog ?? "")))
                    if (GUILayout.Button(new GUIContent("Open MissionControl log", report.missionControlLog ?? "No MissionControl mod in the install."))) EditorUtility.OpenWithDefaultApp(report.missionControlLog);
            }
            reportScroll = EditorGUILayout.BeginScrollView(reportScroll, GUILayout.MaxHeight(220f));
            if (report.loaderLines.Count > 0) EditorGUILayout.LabelField(BuildMod.LoaderMod, EditorStyles.miniBoldLabel);
            foreach (var line in report.loaderLines) EditorGUILayout.SelectableLabel(line, EditorStyles.miniLabel, GUILayout.Height(EditorGUIUtility.singleLineHeight));
            if (report.missionControlLog == null) EditorGUILayout.LabelField("No MissionControl mod in the install.", EditorStyles.miniLabel);
            else if (report.missionControlLines.Count > 0)
            {
                EditorGUILayout.LabelField("MissionControl", EditorStyles.miniBoldLabel);
                foreach (var line in report.missionControlLines) EditorGUILayout.SelectableLabel(line, EditorStyles.miniLabel, GUILayout.Height(EditorGUIUtility.singleLineHeight));
            }
            else EditorGUILayout.LabelField("MissionControl: nothing about this map, no errors, no warnings.", EditorStyles.miniLabel);
            EditorGUILayout.EndScrollView();
        }

        Vector2 reportScroll;

        void TryRun(System.Action a)
        {
            try { a(); }
            catch (System.Exception e) { Debug.LogWarning("UCU Map Kit: " + e.Message); }
        }

        void Rebuild()
        {
            if (list == null) return;
            list.Clear();
            if (entries == null)
            {
                summary.text = "Not checked yet: press Check map.";
                return;
            }
            int errors = entries.Count(e => e.severity == MapCheckSeverity.Error), warnings = entries.Count - errors;
            summary.text = entries.Count == 0
                ? $"{checkedScene}: no problems found (0 entries)."
                : $"{checkedScene}: {Count(errors, "error")}, {Count(warnings, "warning")}.";
            // Map Check itself changes nothing in the scene (map-kit KFIX7 D12); a Fix does, and Build Mod refuses an unsaved scene.
            if (!SceneManager.GetActiveScene().isDirty) fixedSinceSave = false;
            else summary.text += " The scene has unsaved changes" + (fixedSinceSave ? " (a Fix changed it)" : "") + ": save it (File > Save) before Build Mod.";
            foreach (var e in entries)
                list.Add(Row(e, RunCheck));
        }

        static string Count(int n, string word) => $"{n} {word}{(n == 1 ? "" : "s")}";

        static VisualElement Row(MapCheckEntry e, System.Action recheck)
        {
            var row = new VisualElement { style = { flexDirection = FlexDirection.Row, alignItems = Align.FlexStart, paddingTop = 3, paddingBottom = 3 } };
            row.style.borderBottomWidth = 1;
            row.style.borderBottomColor = new Color(0.5f, 0.5f, 0.5f, 0.3f);
            row.tooltip = string.IsNullOrEmpty(e.detail) ? e.message : e.detail;

            var icon = new Image { image = EditorGUIUtility.IconContent(e.severity == MapCheckSeverity.Error ? "console.erroricon.sml" : "console.warnicon.sml").image };
            icon.style.width = icon.style.height = 16;
            icon.style.flexShrink = 0;
            row.Add(icon);
            var word = new Label(e.severity == MapCheckSeverity.Error ? "Error" : "Warning") { style = { width = 58, flexShrink = 0, unityFontStyleAndWeight = FontStyle.Bold } };
            row.Add(word);

            var text = new VisualElement { style = { flexGrow = 1, flexShrink = 1 } };
            text.Add(new Label(e.message) { style = { whiteSpace = WhiteSpace.Normal } });
            var obj = new Label(e.TargetName) { style = { whiteSpace = WhiteSpace.Normal, fontSize = 10, color = new Color(0.6f, 0.6f, 0.6f) } };
            text.Add(obj);
            row.Add(text);

            var select = new Button(() => Select(e.target)) { text = "Select", tooltip = e.target == null ? "This entry has no object to select." : $"Select and frame {e.TargetName}." };
            select.style.flexShrink = 0;
            select.SetEnabled(e.target != null);
            row.Add(select);
            if (e.fix != null)
            {
                var fix = new Button(() => { e.fix(); fixedSinceSave = true; recheck(); }) { text = "Fix", name = "fix", tooltip = e.fixTip + " Save the scene afterwards: Build Mod needs it saved." };
                fix.style.flexShrink = 0;
                row.Add(fix);
            }
            return row;
        }

        public static void Select(Object target)
        {
            if (target == null) return;
            var go = target is Component c ? c.gameObject : target as GameObject;
            Selection.activeObject = go != null ? go : target;
            EditorGUIUtility.PingObject(Selection.activeObject);
            if (go != null && SceneView.lastActiveSceneView != null)
                SceneView.lastActiveSceneView.FrameSelected();
        }
    }
}
