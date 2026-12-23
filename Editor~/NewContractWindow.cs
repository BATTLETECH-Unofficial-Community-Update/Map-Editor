// UCU Map Kit: "New Contract…". A form for the open map's contract definitions (ContractDefinitions.cs): which encounter layer the
// contract plays, the retail contract it starts from, its name and descriptions, and what MissionControl builds for it (a mission
// layout of this map and scenario modules, ScenarioModuleForm.cs). Save writes the definition beside the scene; Export and
// Build Mod write the contract from it (ContractWriter.cs). Preview shows what the contract will hold without writing anything.
// Nothing in the scene changes. The window keeps unsaved edits, and each edit is one Undo step.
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
    public class NewContractWindow : EditorWindow
    {
        const string BestFit = "Best fitting (automatic)";

        [SerializeField] ContractDefinition def;
        [SerializeField] string map;
        [SerializeField] string savedId = "";
        [SerializeField] bool modulesAsJson;
        Vector2 scroll;
        string status = "";
        List<string> preview;
        readonly Dictionary<string, List<string>> retail = new Dictionary<string, List<string>>();
        MissionLayout layoutCache;
        string layoutKey;

        [MenuItem("UCU Map Kit/New Contract…")]
        public static NewContractWindow Open() => GetWindow<NewContractWindow>("Contracts");

        public ContractDefinition Definition => def;
        public string Status => status;
        public IReadOnlyList<string> PreviewLines => preview;

        void OnEnable() => Undo.undoRedoPerformed += Repaint;
        void OnDisable() => Undo.undoRedoPerformed -= Repaint;

        static Scene Map => SceneManager.GetActiveScene();
        bool HasDef => def != null && !string.IsNullOrEmpty(map) && map == Map.path;

        void Edit(string label, Action change)
        {
            Undo.RecordObject(this, label);
            change();
            preview = null;
            Repaint();
        }

        bool MayDiscard() => def == null || string.IsNullOrEmpty(map) || map != Map.path || ContractDefinitions.IsSaved(Map, def)
            || EditorUtility.DisplayDialog("Contracts", $"Discard the unsaved changes to contract \"{def.Id}\"?", "Discard", "Cancel");

        public void Load(string file)
        {
            try { Show(ContractDefinitions.Read(file), Path.GetFileNameWithoutExtension(file)); status = ""; }
            catch (JsonException e) { status = $"{Path.GetFileName(file)}: {e.Message}"; }
        }

        void Show(ContractDefinition next, string fileId)
        {
            Undo.RecordObject(this, "Open contract");
            def = next;
            map = Map.path;
            savedId = fileId;
            preview = null;
            Repaint();
        }

        /// <summary>The New button: a definition for the active encounter layer, with an id no other definition has.</summary>
        public void New()
        {
            var parent = EncounterEdit.Parent();
            var layer = parent == null ? null : EncounterEdit.ActiveLayer(parent);
            var taken = new HashSet<string>(ContractDefinitions.Files(Map).Select(Path.GetFileNameWithoutExtension));
            int n = 1;
            while (taken.Contains("contract" + n)) n++;
            Show(new ContractDefinition { Id = "contract" + n, Layer = layer != null ? layer.encounterObjectGuid : "", Name = layer != null ? layer.encounterName : "" }, "");
        }

        public bool Save()
        {
            var parent = EncounterEdit.Parent();
            var problems = new List<string>();
            if (string.IsNullOrEmpty(def.Id) || def.Id.Any(c => !(char.IsLetterOrDigit(c) || c == '_' || c == '-'))) problems.Add("Its id needs letters, numbers, - or _ only.");
            if (ContractDefinitions.LayerOf(parent, def) == null) problems.Add("Pick its encounter layer.");
            try { def.Modules.ToString(); }
            catch (JsonException e) { problems.Add("Its modules are not a JSON array: " + e.Message); }
            if (problems.Count > 0) { status = "Not saved: " + string.Join(" ", problems); return false; }
            if (def.Id != savedId && File.Exists(ContractDefinitions.FileOf(Map, def))
                && !EditorUtility.DisplayDialog("Contracts", $"This map already has a contract called \"{def.Id}\". Replace it?", "Replace", "Cancel")) return false;
            var file = ContractDefinitions.Write(Map, def);
            AssetDatabase.ImportAsset(file);
            savedId = def.Id;
            var later = ContractDefinitions.Problems(Map, parent, def, ScenarioModules.Current);
            status = later.Count == 0 ? $"Saved {file}. Export and Build Mod write it as {Map.name}_{def.Id}.json."
                : $"Saved {file}, but Build Mod will refuse it until this is fixed: " + string.Join(" ", later);
            return true;
        }

        /// <summary>The Preview button: the contract Export would write, as the list of what the kit adds to its base.</summary>
        public bool Preview()
        {
            var parent = EncounterEdit.Parent();
            var layer = ContractDefinitions.LayerOf(parent, def);
            if (layer == null) { status = "Pick the contract's encounter layer first."; return false; }
            try
            {
                var plan = ContractWriter.Plan(layer, Map.name, def);
                preview = new List<string> { $"{plan.FileName}: from {plan.baseId} ({plan.baseFile}), {plan.baseMissing} of its objects not in the layer" }.Concat(plan.added).ToList();
                var problems = ContractDefinitions.Problems(Map, parent, def, ScenarioModules.Current);
                status = problems.Count == 0 ? "" : "Build Mod will refuse it until this is fixed: " + string.Join(" ", problems);
                return true;
            }
            catch (Exception e) when (e is InvalidOperationException || e is JsonException || e is IOException)
            {
                status = "No preview: " + e.Message;
                return false;
            }
        }

        void OnGUI()
        {
            if (string.IsNullOrEmpty(Map.path)) { EditorGUILayout.HelpBox("Open a saved map scene first.", MessageType.Info); return; }
            var parent = EncounterEdit.Parent();
            if (parent == null) { EditorGUILayout.HelpBox("The open map has no encounter layers. Make it with New Map from Template, or add a layer with Add Contract Layer.", MessageType.Info); return; }

            var files = ContractDefinitions.Files(Map);
            using (new EditorGUILayout.HorizontalScope(EditorStyles.toolbar))
            {
                int current = HasDef ? Array.FindIndex(files, f => Path.GetFileNameWithoutExtension(f) == def.Id) : -1;
                int pick = EditorGUILayout.Popup(current, files.Select(Path.GetFileNameWithoutExtension).ToArray(), EditorStyles.toolbarPopup);
                if (pick != current && pick >= 0 && MayDiscard()) Load(files[pick]);
                if (GUILayout.Button("New", EditorStyles.toolbarButton) && MayDiscard()) New();
                using (new EditorGUI.DisabledScope(!HasDef))
                {
                    if (GUILayout.Button(new GUIContent("Save", "Writes the definition named after the id, beside the map scene."), EditorStyles.toolbarButton)) Save();
                    if (GUILayout.Button(new GUIContent("Preview", "Shows what the contract will hold: its base and what the kit adds. Writes nothing."), EditorStyles.toolbarButton)) Preview();
                }
            }
            if (status.Length > 0) EditorGUILayout.HelpBox(status, MessageType.None);
            if (!HasDef)
            {
                EditorGUILayout.HelpBox("Pick a contract or make a new one. Each is a contract for one encounter layer of this map: Export and Build Mod write it, " +
                    "starting from the retail contract of the layer's type that fits it best, with what you set here.", MessageType.Info);
                return;
            }

            scroll = EditorGUILayout.BeginScrollView(scroll);
            Text("Id", "The file name. The contract's id is <map>_<id>.", def.Id, v => def.Id = v);

            var layers = EncounterEdit.Layers(parent);
            int li = Array.FindIndex(layers, l => l.encounterObjectGuid == def.Layer);
            int lp = EditorGUILayout.Popup(new GUIContent("Encounter layer", "The layer the contract plays. Its contract type decides the retail base and the game's rules."), li,
                layers.Select(l => new GUIContent($"{l.name} ({TypeName(l)})")).ToArray());
            if (lp != li && lp >= 0) Edit("Contract layer", () => { def.Layer = layers[lp].encounterObjectGuid; def.Base = ""; });
            var layer = li >= 0 ? layers[li] : null;

            var bases = new List<string> { BestFit };
            if (layer != null) bases.AddRange(Retail(layer.SupportedContractTypeValue));
            int bi = string.IsNullOrEmpty(def.Base) ? 0 : bases.IndexOf(def.Base);
            int bp = EditorGUILayout.Popup(new GUIContent("Start from", "The retail contract whose objectives, lances and text the contract starts from. Best fitting: the one of the layer's type that names fewest objects the layer lacks. The list comes from the retail install (Extract Retail Maps)."),
                bi, bases.Select(b => new GUIContent(b)).ToArray());
            if (bp != bi && bp >= 0) Edit("Contract base", () => def.Base = bp == 0 ? "" : bases[bp]);
            if (layer != null && bases.Count == 1) EditorGUILayout.HelpBox("No retail install was found, so the contract starts from the layer's own objectives and player lance. Set it in Extract Retail Maps to start from a retail contract.", MessageType.None);

            Text("Name", "The contract's name in the game. Empty: the base contract's.", def.Name, v => def.Name = v);
            Text("Short description", "Empty: the base contract's.", def.ShortDescription, v => def.ShortDescription = v);
            EditorGUILayout.LabelField(new GUIContent("Long description", "Empty: the base contract's."));
            EditorGUI.BeginChangeCheck();
            var longText = EditorGUILayout.TextArea(def.LongDescription, EditorStyles.textArea, GUILayout.MinHeight(48f));
            if (EditorGUI.EndChangeCheck()) Edit("Long description", () => def.LongDescription = longText);

            EditorGUILayout.Space();
            var layoutIds = new List<string> { "(none)" };
            layoutIds.AddRange(MissionLayouts.Files(Map).Select(Path.GetFileNameWithoutExtension));
            int mi = string.IsNullOrEmpty(def.LayoutId) ? 0 : layoutIds.IndexOf(def.LayoutId);
            int mp = EditorGUILayout.Popup(new GUIContent("Mission layout", "A layout of this map (Mission Layouts): where its lances start, its patrols and zones, and the layout's own modules."), mi,
                layoutIds.Select(i => new GUIContent(i)).ToArray());
            if (mp != mi && mp >= 0) Edit("Contract layout", () => def.LayoutId = mp == 0 ? "" : layoutIds[mp]);
            if (mi < 0) EditorGUILayout.HelpBox($"This map has no saved layout \"{def.LayoutId}\".", MessageType.Error);

            ScenarioModuleForm.Draw("Scenario modules", "Modules MissionControl runs for this contract, after the layout's own. Pickers offer the chosen layout's spawns, patrols and zones.",
                def.modulesText, ScenarioModules.Current, ScenarioModuleForm.RefsOf(Layout(def.LayoutId)), ref modulesAsJson, (label, text) => Edit(label, () => def.modulesText = text));

            if (preview != null)
            {
                EditorGUILayout.Space();
                EditorGUILayout.LabelField("Preview", EditorStyles.boldLabel);
                foreach (var line in preview) EditorGUILayout.LabelField(line, EditorStyles.wordWrappedMiniLabel);
            }
            EditorGUILayout.EndScrollView();
        }

        static string TypeName(EncounterLayerData l) => l.SupportedContractTypeValue == null || l.SupportedContractTypeValue.IsInvalidUnsetRow ? "no contract type" : l.SupportedContractTypeValue.Name;

        List<string> Retail(ContractTypeValue type)
        {
            if (type == null || type.IsInvalidUnsetRow) return new List<string>();
            if (!retail.TryGetValue(type.Name, out var list)) retail[type.Name] = list = ContractWriter.RetailContracts(type);
            return list;
        }

        // The named layout, read again only when its file changes.
        MissionLayout Layout(string id)
        {
            if (string.IsNullOrEmpty(id)) return null;
            var file = MissionLayouts.Files(Map).FirstOrDefault(f => Path.GetFileNameWithoutExtension(f) == id);
            var key = file == null ? null : file + "|" + File.GetLastWriteTimeUtc(file).Ticks;
            if (key != layoutKey) { layoutKey = key; layoutCache = file == null ? null : ContractDefinitions.LayoutOf(Map, id); }
            return layoutCache;
        }

        void Text(string label, string tip, string value, Action<string> set)
        {
            EditorGUI.BeginChangeCheck();
            var v = EditorGUILayout.DelayedTextField(new GUIContent(label, tip), value);
            if (EditorGUI.EndChangeCheck()) Edit(label, () => set(v.Trim()));
        }
    }
}
