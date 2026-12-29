// UCU Map Kit: "Mission Layouts…". Edits the open map's layout presets (MissionLayout.cs) with handles in the Scene view: lance
// spawns with a facing, patrol waypoints and trigger zones. Points snap to the game's hexes, as the game places them. Nothing in
// the scene changes: a preset is a JSON file beside it, written by Save. The window keeps unsaved edits, with Undo. Its scenario
// modules are a form (ScenarioModuleForm.cs) over the install's module list, or JSON text.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using Newtonsoft.Json;
using UnityEditor;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    public class MissionLayoutWindow : EditorWindow
    {
        static readonly Color SpawnColour = new Color(0.25f, 0.75f, 1f), PatrolColour = new Color(1f, 0.85f, 0.2f), ZoneColour = new Color(1f, 0.4f, 0.3f), BlockedColour = Color.red;
        static readonly Color LightPoolColour = new Color(1f, 0.82f, 0.32f, 0.9f), NightSightColour = new Color(0.35f, 0.65f, 1f, 0.55f);
        static readonly string[] Transits = { nameof(RouteTransitType.Circuit), nameof(RouteTransitType.PingPong), nameof(RouteTransitType.OneWay) };

        [SerializeField] MissionLayout layout;
        [SerializeField] string map;
        [SerializeField] string savedId = "";
        [SerializeField] bool modulesAsJson;
        [SerializeField] PatrolPathUnitMode pathMode = PatrolPathUnitMode.Mech;
        [SerializeField] bool showNightOverlay;
        Vector2 scroll;
        string status = "";
        PatrolPaths paths; // null while the walked paths are not shown

        [MenuItem("UCU Map Kit/Mission Layouts…")]
        public static MissionLayoutWindow Open() => GetWindow<MissionLayoutWindow>("Mission Layouts");

        public MissionLayout Layout => layout;

        void OnEnable() { SceneView.duringSceneGui += OnSceneGUI; Undo.undoRedoPerformed += Redraw; }
        void OnDisable() { SceneView.duringSceneGui -= OnSceneGUI; Undo.undoRedoPerformed -= Redraw; }
        void Redraw() { Repaint(); SceneView.RepaintAll(); }

        static Scene Map => SceneManager.GetActiveScene();
        bool HasLayout => layout != null && !string.IsNullOrEmpty(map) && map == Map.path;

        void Edit(string label, Action change)
        {
            Undo.RecordObject(this, label);
            change();
            Redraw();
        }

        // Compared with the file, because Undo can bring back edits from before a save. The layout can be of a map opened earlier.
        bool MayDiscard() => layout == null || string.IsNullOrEmpty(map) || MissionLayouts.IsSaved(map, layout) || EditorUtility.DisplayDialog("Mission Layouts", $"Discard the unsaved changes to \"{layout.Id}\" of {Path.GetFileNameWithoutExtension(map)}?", "Discard", "Cancel");

        public void Load(string file)
        {
            try { Show(MissionLayouts.Read(file), Path.GetFileNameWithoutExtension(file)); status = ""; }
            catch (JsonException e) { status = $"{Path.GetFileName(file)}: {e.Message}"; }
        }

        void Show(MissionLayout next, string fileId)
        {
            Undo.RecordObject(this, "Open mission layout");
            layout = next;
            map = Map.path;
            savedId = fileId;
            paths = null;
            Redraw();
        }

        public bool Save()
        {
            layout.Map = Map.name;
            var problems = MissionLayouts.Problems(Map, layout);
            if (problems.Count > 0) { status = "Not saved: " + string.Join(" ", problems); return false; }
            if (layout.Id != savedId && File.Exists(MissionLayouts.FileOf(Map.path, layout))
                && !EditorUtility.DisplayDialog("Mission Layouts", $"This map already has another layout called \"{layout.Id}\". Replace it?", "Replace", "Cancel")) return false;
            var file = MissionLayouts.Write(Map, layout);
            AssetDatabase.ImportAsset(file);
            savedId = layout.Id;
            status = $"Saved {file}";
            return true;
        }

        public bool Send()
        {
            try { status = $"Sent to {MissionLayouts.SendTo(TestMap.InstallFolder, Map.path, layout)}. Restart the game to use it."; return true; }
            catch (Exception e) when (e is InvalidOperationException || e is IOException || e is UnauthorizedAccessException) { status = "Not sent: " + e.Message; return false; }
        }

        void OnGUI()
        {
            if (string.IsNullOrEmpty(Map.path)) { EditorGUILayout.HelpBox("Open a saved map scene first.", MessageType.Info); return; }

            var files = MissionLayouts.Files(Map);
            using (new EditorGUILayout.HorizontalScope(EditorStyles.toolbar))
            {
                int current = HasLayout ? Array.FindIndex(files, f => Path.GetFileNameWithoutExtension(f) == layout.Id) : -1;
                int pick = EditorGUILayout.Popup(current, files.Select(Path.GetFileNameWithoutExtension).ToArray(), EditorStyles.toolbarPopup);
                if (pick != current && MayDiscard()) Load(files[pick]);
                if (GUILayout.Button("New", EditorStyles.toolbarButton) && MayDiscard()) Show(new MissionLayout { Map = Map.name }, "");
                using (new EditorGUI.DisabledScope(!HasLayout))
                {
                    if (GUILayout.Button(new GUIContent("Save", "Writes the file named after the id. Change the id first to save a copy as another preset."), EditorStyles.toolbarButton)) Save();
                    if (GUILayout.Button(new GUIContent("Send to game", "Copies the saved layout into this map's mod in your UCU install, so you can try it without Build Mod."), EditorStyles.toolbarButton)) Send();
                    bool show = GUILayout.Toggle(Walked, new GUIContent("Walked paths", "Shows the way a unit would walk each patrol. Turn it off and on after changing the ground, the buildings or a spawn's lance."), EditorStyles.toolbarButton);
                    if (show != Walked) ShowWalkedPaths(show);
                    var nextMode = (PatrolPathUnitMode)EditorGUILayout.EnumPopup(pathMode, EditorStyles.toolbarPopup, GUILayout.Width(76f));
                    if (nextMode != pathMode) { pathMode = nextMode; if (Walked) ShowWalkedPaths(true); }
                    bool nextNight = GUILayout.Toggle(showNightOverlay, new GUIContent("Night overlay", "Draws floodlight illumination pools and night spotting radii in the Scene view."), EditorStyles.toolbarButton);
                    if (nextNight != showNightOverlay) { showNightOverlay = nextNight; Redraw(); }
                }
            }
            if (status.Length > 0) EditorGUILayout.HelpBox(status, MessageType.None);
            if (!HasLayout) { EditorGUILayout.HelpBox("Pick a layout or make a new one. A contract chooses a layout by its id.", MessageType.Info); return; }

            scroll = EditorGUILayout.BeginScrollView(scroll);
            Text("Id", "The file name, and what a contract's MissionLayout field names.", layout.Id, v => layout.Id = v);
            Text("Name", "A name for people. The game does not read it.", layout.Name, v => layout.Name = v);

            Section("Lance spawns", layout.Spawns, () => new LayoutSpawn { Id = NextId("spawn", layout.Spawns.Select(s => s.Id)), Position = ViewCentre() }, s => s.Position, DrawSpawn);
            Section("Patrols", layout.Patrols, NewPatrol, p => p.Points.FirstOrDefault(), DrawPatrol);
            Section("Zones", layout.Zones, () => new LayoutZone { Id = NextId("zone", layout.Zones.Select(z => z.Id)), Position = ViewCentre() }, z => z.Position, DrawZone);

            ScenarioModuleForm.Draw("Scenario modules", "What the layout does in the game: the modules MissionControl runs with this layout, from the UCU install set in the Build tab. Pickers offer this layout's spawns, patrols and zones.",
                layout.modulesText, ScenarioModules.Current, ScenarioModuleForm.RefsOf(layout), ref modulesAsJson, (label, text) => Edit(label, () => layout.modulesText = text));
            EditorGUILayout.EndScrollView();
        }

        void Section<T>(string title, List<T> items, Func<T> create, Func<T, LayoutPoint> place, Action<T> draw)
        {
            using (new EditorGUILayout.HorizontalScope())
            {
                EditorGUILayout.LabelField(title, EditorStyles.boldLabel);
                if (GUILayout.Button("Add", GUILayout.Width(50f))) { var item = create(); Edit("Add to " + title, () => items.Add(item)); }
            }
            for (int i = 0; i < items.Count; i++)
            {
                var item = items[i];
                using (new EditorGUILayout.VerticalScope(EditorStyles.helpBox))
                {
                    draw(item);
                    using (new EditorGUILayout.HorizontalScope())
                    {
                        GUILayout.FlexibleSpace();
                        var at = place(item);
                        if (at != null && GUILayout.Button("Frame", GUILayout.Width(60f)) && SceneView.lastActiveSceneView != null) SceneView.lastActiveSceneView.LookAt(OnGround(at), Quaternion.Euler(60f, 0f, 0f), 120f);
                        if (GUILayout.Button("Remove", GUILayout.Width(60f))) { Edit("Remove from " + title, () => items.Remove(item)); GUIUtility.ExitGUI(); }
                    }
                }
            }
        }

        void DrawSpawn(LayoutSpawn s)
        {
            Text("Id", "Modules refer to it as @spawns/<id>.", s.Id, v => s.Id = v);
            var lances = FindObjectsByType<LanceSpawnerGameLogic>(FindObjectsInactive.Include).OrderBy(LanceLabel, StringComparer.Ordinal).ToArray();
            int current = Array.FindIndex(lances, l => l.encounterObjectGuid == s.LanceSpawnerGuid);
            int pick = EditorGUILayout.Popup(new GUIContent("Lance spawner", "The map's spawner this preset moves."), current, lances.Select(l => new GUIContent(LanceLabel(l))).ToArray());
            if (pick != current) Edit("Pick lance spawner", () => s.LanceSpawnerGuid = lances[pick].encounterObjectGuid);
            Number("Heading", "Degrees: 0 = +z, 90 = +x.", s.Heading, v => s.Heading = Mathf.Repeat(v, 360f));
        }

        bool Walked => paths != null && paths.Valid;

        public void ShowWalkedPaths(bool show)
        {
            paths = null;
            status = "";
            if (show)
            {
                var terrain = Terrain.activeTerrain;
                // A contract uses the layer its spawners are on.
                var lance = FindObjectsByType<LanceSpawnerGameLogic>(FindObjectsInactive.Include).FirstOrDefault(l => layout.Spawns.Any(s => s.LanceSpawnerGuid == l.encounterObjectGuid));
                var layer = lance != null ? lance.GetComponentInParent<EncounterLayerData>(true) : EncounterEdit.ActiveLayer(EncounterEdit.Parent());
                if (terrain == null) status = MapPreconditions.NoTerrain;
                else if (layer == null) status = "The map has no encounter layer, so there is no play area to walk in.";
                else
                    try { paths = new PatrolPaths(terrain, layer, pathMode); }
                    catch (InvalidOperationException e) { status = e.Message; }
            }
            Redraw();
        }

        static string LanceLabel(LanceSpawnerGameLogic l) => $"{l.GetComponentInParent<EncounterLayerData>(true)?.name}: {l.name}";

        LayoutPatrol NewPatrol()
        {
            var c = ViewCentre().World();
            return new LayoutPatrol { Id = NextId("patrol", layout.Patrols.Select(p => p.Id)), Points = new[] { new Vector3(-48f, 0f, -48f), new Vector3(48f, 0f, -48f), new Vector3(0f, 0f, 48f) }.Select(o => Snap(c + o)).ToList() };
        }

        void DrawPatrol(LayoutPatrol p)
        {
            Text("Id", "Modules refer to it as @patrols/<id>.", p.Id, v => p.Id = v);
            int current = Array.IndexOf(Transits, p.Transit);
            int pick = EditorGUILayout.Popup(new GUIContent("Transit", "Circuit: round and round. PingPong: back and forth. OneWay: once."), current, Transits.Select(t => new GUIContent(t)).ToArray());
            if (pick != current) Edit("Patrol transit", () => p.Transit = Transits[pick]);
            using (new EditorGUILayout.HorizontalScope())
            {
                EditorGUILayout.LabelField($"{p.Points.Count} points");
                if (GUILayout.Button(new GUIContent("Add point", "Adds one after the last point."), GUILayout.Width(80f)))
                    Edit("Add patrol point", () => p.Points.Add(Snap((p.Points.Count > 0 ? p.Points[p.Points.Count - 1].World() : ViewCentre().World()) + Vector3.right * 48f)));
                using (new EditorGUI.DisabledScope(p.Points.Count <= 2))
                    if (GUILayout.Button("Remove last", GUILayout.Width(90f))) Edit("Remove patrol point", () => p.Points.RemoveAt(p.Points.Count - 1));
            }
            if (!Walked) return;
            var walk = paths.Walk(p);
            for (int i = 0; i < walk.Count; i++)
                if (walk[i] == null) EditorGUILayout.HelpBox($"A {pathMode} unit cannot walk from point {i + 1} to point {(i + 1) % p.Points.Count + 1}.", MessageType.Warning);
        }

        void DrawZone(LayoutZone z)
        {
            Text("Id", "Modules refer to it as @zones/<id>.", z.Id, v => z.Id = v);
            Number("Radius", "Metres.", z.Radius, v => z.Radius = Mathf.Max(1f, v));
            EditorGUI.BeginChangeCheck();
            bool visible = EditorGUILayout.Toggle(new GUIContent("Visible", "Draws the zone's hexagon for the player."), z.Visible);
            if (EditorGUI.EndChangeCheck()) Edit("Zone visibility", () => z.Visible = visible);
        }

        void Text(string label, string tip, string value, Action<string> set)
        {
            EditorGUI.BeginChangeCheck();
            var v = EditorGUILayout.DelayedTextField(new GUIContent(label, tip), value);
            if (EditorGUI.EndChangeCheck()) Edit(label, () => set(v.Trim()));
        }

        void Number(string label, string tip, float value, Action<float> set)
        {
            EditorGUI.BeginChangeCheck();
            float v = EditorGUILayout.DelayedFloatField(new GUIContent(label, tip), value);
            if (EditorGUI.EndChangeCheck()) Edit(label, () => set(v));
        }

        static string NextId(string stem, IEnumerable<string> used)
        {
            var taken = new HashSet<string>(used);
            int n = 1;
            while (taken.Contains(stem + n)) n++;
            return stem + n;
        }

        // ---- Scene view ----

        static LayoutPoint Snap(Vector3 p) => new LayoutPoint(EncounterEdit.OnHex(p));

        static LayoutPoint ViewCentre() => Snap(SceneView.lastActiveSceneView != null ? SceneView.lastActiveSceneView.pivot : Vector3.zero);

        static Vector3 OnGround(LayoutPoint p)
        {
            var v = p.World();
            var t = Terrain.activeTerrain;
            if (t != null) v.y = t.SampleHeight(v) + t.transform.position.y;
            return v;
        }

        void OnSceneGUI(SceneView view)
        {
            if (!HasLayout) return;

            Handles.color = SpawnColour;
            foreach (var s in layout.Spawns)
            {
                var at = MoveHandle(s.Position, s.Id, p => s.Position = p);
                Handles.DrawLine(at, at + Quaternion.Euler(0f, s.Heading, 0f) * Vector3.forward * 40f);
                EditorGUI.BeginChangeCheck();
                var turned = Handles.Disc(Quaternion.Euler(0f, s.Heading, 0f), at, Vector3.up, 40f, false, 0f);
                if (EditorGUI.EndChangeCheck()) Edit("Turn " + s.Id, () => s.Heading = Mathf.Round(turned.eulerAngles.y));
            }

            Handles.color = PatrolColour;
            foreach (var patrol in layout.Patrols)
            {
                for (int i = 0; i < patrol.Points.Count; i++)
                {
                    int index = i;
                    MoveHandle(patrol.Points[i], i == 0 ? $"{patrol.Id} 1" : (i + 1).ToString(), p => patrol.Points[index] = p);
                }
                var line = patrol.Points.Select(OnGround).ToList();
                if (patrol.Transit == nameof(RouteTransitType.Circuit) && line.Count > 2) line.Add(line[0]);
                if (!Walked) { Handles.DrawAAPolyLine(4f, line.ToArray()); continue; }
                var walk = paths.Walk(patrol);
                for (int i = 0; i < walk.Count; i++)
                {
                    if (walk[i] != null) { Handles.DrawAAPolyLine(4f, walk[i].Select(p => OnGround(new LayoutPoint(p))).ToArray()); continue; }
                    Handles.color = BlockedColour;
                    Handles.DrawDottedLine(line[i], line[i + 1], 6f);
                    Handles.color = PatrolColour;
                }
            }

            Handles.color = ZoneColour;
            foreach (var z in layout.Zones)
            {
                var at = MoveHandle(z.Position, z.Id, p => z.Position = p);
                EditorGUI.BeginChangeCheck();
                float radius = Handles.RadiusHandle(Quaternion.identity, at, z.Radius, true);
                if (EditorGUI.EndChangeCheck()) Edit("Radius of " + z.Id, () => z.Radius = Mathf.Max(1f, Mathf.Round(radius)));
                Handles.DrawWireDisc(at, Vector3.up, z.Radius);
            }

            if (showNightOverlay) DrawNightOverlay();
        }

        Light[] cachedSceneLights;
        double nextLightScanTime;

        void DrawNightOverlay()
        {
            if (Event.current.type != EventType.Repaint) return;
            if (cachedSceneLights == null || EditorApplication.timeSinceStartup >= nextLightScanTime)
            {
                var scene = Map;
                cachedSceneLights = FindObjectsByType<Light>(FindObjectsInactive.Exclude)
                    .Where(l => l != null && l.enabled && l.gameObject.scene == scene && l.type != LightType.Directional && l.range >= 8f)
                    .ToArray();
                nextLightScanTime = EditorApplication.timeSinceStartup + 1.0;
            }
            // Draw illumination pools from enabled scene Lights (floodlights / lamps) and night-vision spotting radii from patrol spawns.
            Handles.color = LightPoolColour;
            foreach (var light in cachedSceneLights)
            {
                if (light == null || !light.enabled) continue;
                var at = OnGround(new LayoutPoint(light.transform.position));
                float r = light.type == LightType.Spot ? Mathf.Min(light.range, 160f) : light.range;
                Handles.DrawWireDisc(at, Vector3.up, r);
                Handles.Label(at + Vector3.up * 4f, $"{light.gameObject.name} ({r:0}m)");
            }
            Handles.color = NightSightColour;
            foreach (var s in layout.Spawns)
            {
                var at = OnGround(s.Position);
                Handles.DrawWireDisc(at, Vector3.up, 180f);
            }
        }

        Vector3 MoveHandle(LayoutPoint point, string label, Action<LayoutPoint> set)
        {
            var at = OnGround(point);
            float size = HandleUtility.GetHandleSize(at) * 0.15f;
            EditorGUI.BeginChangeCheck();
            var moved = Handles.Slider2D(at, Vector3.up, Vector3.right, Vector3.forward, size, Handles.RectangleHandleCap, Vector2.zero);
            if (EditorGUI.EndChangeCheck()) Edit("Move " + label, () => set(Snap(moved)));
            Handles.Label(at + Vector3.up * size * 3f, label);
            return at;
        }
    }
}
