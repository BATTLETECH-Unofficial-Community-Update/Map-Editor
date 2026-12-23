// UCU Map Kit: the scenario-module form that Mission Layouts and New Contract share. It edits MissionControl's own "ScenarioModules"
// array ([{ "Module": ..., "Id": ..., "With": { ... } }]) through fields: a module picker filled from the install's catalogue
// (ScenarioModules.cs), a typed field for each parameter, pickers of the layout's @spawns/, @patrols/ and @zones/ items, and a
// mark on each required parameter. "Edit as JSON" shows the array as text instead. Either way the caller stores the same text,
// so the file format does not change; each change is one call of the caller's edit, which records one Undo step.
using System;
using System.Collections.Generic;
using System.Linq;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using UnityEditor;
using UnityEngine;

namespace UCU.MapKit
{
    public static class ScenarioModuleForm
    {
        /// <summary>Draws the modules of <paramref name="text"/>. <paramref name="refs"/> gives the ids of a layout list ("spawns",
        /// "patrols", "zones"); <paramref name="edit"/> stores new text under an Undo label.</summary>
        public static void Draw(string title, string tip, string text, ModuleCatalogue cat, Func<string, IEnumerable<string>> refs, ref bool asJson, Action<string, string> edit)
        {
            JArray modules = null;
            string error = null;
            try { modules = JArray.Parse(string.IsNullOrWhiteSpace(text) ? "[]" : text); }
            catch (JsonException e) { error = e.Message; }

            using (new EditorGUILayout.HorizontalScope())
            {
                EditorGUILayout.LabelField(new GUIContent(title, tip), EditorStyles.boldLabel);
                GUILayout.FlexibleSpace();
                using (new EditorGUI.DisabledScope(error != null))
                    asJson = GUILayout.Toggle(asJson || error != null, new GUIContent("Edit as JSON", "Shows the modules as MissionControl's JSON array. The form and the text store the same thing."), EditorStyles.miniButton, GUILayout.Width(90f));
                if (GUILayout.Button(new GUIContent("Reload modules", "Reads the install's scenario modules again, after you add or change one."), EditorStyles.miniButton, GUILayout.Width(100f)))
                {
                    ScenarioModules.Refresh();
                    cat = ScenarioModules.Current;
                }
            }
            if (!cat.Available) EditorGUILayout.HelpBox(cat.why + " You can still write modules as JSON.", MessageType.Info);
            foreach (var bad in cat.unreadable) EditorGUILayout.HelpBox("Not read: " + bad, MessageType.Warning);

            if (asJson || modules == null)
            {
                EditorGUI.BeginChangeCheck();
                var next = EditorGUILayout.TextArea(text, GUILayout.MinHeight(90f));
                if (EditorGUI.EndChangeCheck()) edit("Edit modules", next);
                if (error != null) EditorGUILayout.HelpBox("Not a JSON array yet: " + error, MessageType.Warning);
            }
            else
            {
                for (int i = 0; i < modules.Count; i++)
                    if (DrawModule(modules, i, cat, refs, edit)) GUIUtility.ExitGUI();
                using (new EditorGUI.DisabledScope(!cat.Available))
                    if (GUILayout.Button(new GUIContent("Add module", cat.Available ? "Adds a module from the install's list." : cat.why), GUILayout.Width(120f)))
                    {
                        var menu = new GenericMenu();
                        foreach (var key in cat.Keys)
                        {
                            var k = key;
                            menu.AddItem(new GUIContent(k), false, () => edit("Add module", Add(modules, k).ToString(Formatting.Indented)));
                        }
                        menu.ShowAsContext();
                    }
            }
            if (modules != null)
                foreach (var p in ScenarioModules.Problems(modules, cat)) EditorGUILayout.HelpBox(p, MessageType.Warning);
        }

        /// <summary>A new module entry: its key, and an Id of its own when the list already uses the key (MissionControl names a
        /// module's objects after its Id, which is the key when there is none).</summary>
        public static JArray Add(JArray modules, string key)
        {
            var copy = (JArray)modules.DeepClone();
            var used = new HashSet<string>(copy.OfType<JObject>().Select(m => m.Value<string>(ScenarioModules.IdField) ?? m.Value<string>(ScenarioModules.ModuleField)).Where(s => s != null));
            var entry = new JObject { [ScenarioModules.ModuleField] = key };
            if (used.Contains(key))
            {
                int n = 2;
                while (used.Contains(key + n)) n++;
                entry[ScenarioModules.IdField] = key + n;
            }
            copy.Add(entry);
            return copy;
        }

        // True when the module list changed shape (a removal), so the caller stops drawing this frame.
        static bool DrawModule(JArray modules, int index, ModuleCatalogue cat, Func<string, IEnumerable<string>> refs, Action<string, string> edit)
        {
            void Commit(string label) => edit(label, modules.ToString(Formatting.Indented));
            using (new EditorGUILayout.VerticalScope(EditorStyles.helpBox))
            {
                if (!(modules[index] is JObject m))
                {
                    EditorGUILayout.HelpBox($"Module {index + 1} is not an object. Edit as JSON to fix it.", MessageType.Warning);
                    return false;
                }
                var key = m.Value<string>(ScenarioModules.ModuleField) ?? "";
                var def = cat.Get(key);
                using (new EditorGUILayout.HorizontalScope())
                {
                    var keys = cat.Keys.ToList();
                    if (def == null) keys.Insert(0, key);
                    var labels = keys.Select(k => new GUIContent(k == key && def == null ? $"{(k.Length == 0 ? "(none)" : k)} (not installed)" : k)).ToArray();
                    int current = keys.IndexOf(key);
                    int pick = EditorGUILayout.Popup(new GUIContent("Module", def?.description ?? "Not in the install's list."), current, labels);
                    if (pick != current && pick >= 0)
                    {
                        m[ScenarioModules.ModuleField] = keys[pick];
                        var next = cat.Get(keys[pick]);
                        if (next != null && m[ScenarioModules.WithField] is JObject kept)
                            foreach (var p in kept.Properties().Where(p => next.Param(p.Name) == null).ToList()) p.Remove();
                        Commit("Change module");
                    }
                    if (GUILayout.Button("Remove", GUILayout.Width(60f)))
                    {
                        modules.RemoveAt(index);
                        Commit("Remove module");
                        return true;
                    }
                }
                if (!string.IsNullOrEmpty(def?.description)) EditorGUILayout.LabelField(def.description, EditorStyles.wordWrappedMiniLabel);

                EditorGUI.BeginChangeCheck();
                var id = EditorGUILayout.DelayedTextField(new GUIContent("Id", "Optional. Give each module an Id of its own when the list uses one module twice: the game names the module's objects after it."), m.Value<string>(ScenarioModules.IdField) ?? "");
                if (EditorGUI.EndChangeCheck())
                {
                    id = id.Trim();
                    if (id.Length == 0) m.Remove(ScenarioModules.IdField); else m[ScenarioModules.IdField] = id;
                    Commit("Module id");
                }

                var with = m[ScenarioModules.WithField] as JObject ?? new JObject();
                if (def == null)
                {
                    if (with.Count > 0) EditorGUILayout.LabelField("With " + with.ToString(Formatting.None), EditorStyles.wordWrappedMiniLabel);
                    EditorGUILayout.HelpBox(key.Length == 0 ? "Pick a module." : $"{key} is not installed in {(cat.install.Length > 0 ? cat.install : "the install")}, so its parameters are not known. Edit as JSON to change them.", MessageType.Warning);
                    return false;
                }
                foreach (var p in def.parameters)
                    if (DrawParam(with, p, refs))
                    {
                        if (with.Count == 0) m.Remove(ScenarioModules.WithField); else m[ScenarioModules.WithField] = with;
                        Commit(p.name);
                    }
                foreach (var extra in with.Properties().Where(p => def.Param(p.Name) == null).ToList())
                    using (new EditorGUILayout.HorizontalScope())
                    {
                        EditorGUILayout.HelpBox($"{extra.Name}: {def.key} has no such parameter, and the game refuses the module.", MessageType.Error);
                        if (GUILayout.Button("Remove", GUILayout.Width(60f)))
                        {
                            extra.Remove();
                            if (with.Count == 0) m.Remove(ScenarioModules.WithField);
                            Commit("Remove parameter");
                            return true;
                        }
                    }
            }
            return false;
        }

        static bool IsEmpty(JToken t) => t == null || t.Type == JTokenType.Null || (t.Type == JTokenType.String && (string)t == "");

        // One parameter's field. Writes into with only a value that differs from the module's default; returns true on a change.
        static bool DrawParam(JObject with, ModuleParam p, Func<string, IEnumerable<string>> refs)
        {
            var current = with[p.name];
            var shown = current ?? p.defaultValue;
            var tip = (p.tip.Length > 0 ? p.tip + " " : "") + (p.Required ? "Required." : $"Default: {p.defaultValue.ToString(Formatting.None)}.");
            var label = new GUIContent(p.Required ? p.name + " *" : p.name, tip);
            JToken next = null;
            EditorGUI.BeginChangeCheck();
            switch (p.kind)
            {
                case ModuleParamKind.Bool:
                    next = EditorGUILayout.Toggle(label, shown != null && shown.Type == JTokenType.Boolean && (bool)shown);
                    break;
                case ModuleParamKind.Integer:
                    next = EditorGUILayout.DelayedIntField(label, shown != null && shown.Type == JTokenType.Integer ? (int)shown : 0);
                    break;
                case ModuleParamKind.Number:
                    next = EditorGUILayout.DelayedDoubleField(label, shown != null && (shown.Type == JTokenType.Float || shown.Type == JTokenType.Integer) ? (double)shown : 0d);
                    break;
                case ModuleParamKind.TextList:
                    var list = EditorGUILayout.DelayedTextField(label, shown is JArray a ? string.Join(", ", a.Select(v => (string)v)) : "");
                    next = new JArray(list.Split(',').Select(s => s.Trim()).Where(s => s.Length > 0).Cast<object>().ToArray());
                    break;
                case ModuleParamKind.Json:
                    var json = EditorGUILayout.DelayedTextField(label, shown?.ToString(Formatting.None) ?? "");
                    try { next = JToken.Parse(json); }
                    catch (JsonException) { next = json; }
                    break;
                case ModuleParamKind.Spawn:
                case ModuleParamKind.Patrol:
                case ModuleParamKind.Zone:
                    next = RefField(label, shown, p.RefList, refs(p.RefList)?.ToList() ?? new List<string>());
                    break;
                default:
                    next = EditorGUILayout.DelayedTextField(label, shown == null || shown.Type == JTokenType.Null ? "" : shown.Type == JTokenType.String ? (string)shown : shown.ToString(Formatting.None)).Trim();
                    break;
            }
            bool changed = EditorGUI.EndChangeCheck() && !JToken.DeepEquals(next, shown);
            if (p.Required && IsEmpty(changed ? next : current)) EditorGUILayout.HelpBox($"{p.name} needs a value.", MessageType.Error);
            if (!changed) return false;
            if ((p.Required && IsEmpty(next)) || (!p.Required && JToken.DeepEquals(next, p.defaultValue))) with.Remove(p.name);
            else with[p.name] = next;
            return true;
        }

        // A picker of the layout's items beside the raw value, which can also be a GUID or a $parameter.
        static JToken RefField(GUIContent label, JToken shown, string list, List<string> ids)
        {
            var value = shown != null && shown.Type == JTokenType.String ? (string)shown : "";
            var options = ids.Select(i => $"@{list}/{i}").ToList();
            using (new EditorGUILayout.HorizontalScope())
            {
                int current = options.IndexOf(value);
                int pick = EditorGUILayout.Popup(label, current, options.Select(o => new GUIContent(o)).ToArray());
                var typed = EditorGUILayout.DelayedTextField(value, GUILayout.MinWidth(80f));
                if (pick != current && pick >= 0) return options[pick];
                return typed.Trim();
            }
        }

        /// <summary>The ids a layout offers for each reference list, for the pickers.</summary>
        public static Func<string, IEnumerable<string>> RefsOf(MissionLayout layout) => list =>
            layout == null ? Enumerable.Empty<string>()
            : list == "spawns" ? layout.Spawns.Select(s => s.Id)
            : list == "patrols" ? layout.Patrols.Select(p => p.Id)
            : list == "zones" ? layout.Zones.Select(z => z.Id)
            : Enumerable.Empty<string>();
    }
}
