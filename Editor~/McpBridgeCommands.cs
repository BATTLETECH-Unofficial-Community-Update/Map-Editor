// UCU Map Kit: the typed commands of the AI assistant bridge (McpBridge.cs). Each one calls the kit's own functions, as its button
// or handle does, and returns the kit's result as JSON. A command that changes the scene is one Undo step. There is no command
// that runs code; an unknown command is refused. Documentation~/mcp.md lists them and the planned ones.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using BattleTech.Framework;
using Newtonsoft.Json.Linq;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    public static class McpBridgeCommands
    {
        /// <summary>A refusal the user can act on; its message goes back to the assistant as is.</summary>
        public sealed class Refused : Exception { public Refused(string message) : base(message) { } }

        static readonly Dictionary<string, Func<JObject, JToken>> Commands = new Dictionary<string, Func<JObject, JToken>>
        {
            ["hello"] = Hello,
            ["describe_map"] = DescribeMap,
            ["map_check"] = _ => Entries(MapCheck.Run()),
            ["map_check_fix"] = MapCheckFix,
            ["list_objects"] = ListObjects,
            ["move_lance"] = MoveLance,
            ["set_play_area"] = SetPlayArea,
            ["place_object"] = PlaceObject,
            ["build_mod"] = BuildModCommand,
            ["test_map"] = TestMapCommand,
        };

        static readonly HashSet<string> Edits = new HashSet<string> { "map_check_fix", "move_lance", "set_play_area", "place_object", "build_mod", "test_map" };

        public static JToken Run(string command, JObject args)
        {
            if (!Commands.TryGetValue(command ?? "", out var run)) throw new Refused($"The bridge has no command \"{command}\". It has: {string.Join(", ", Commands.Keys)}.");
            if (command != "hello")
            {
                if (EditorApplication.isCompiling) throw new Refused("Unity is compiling scripts. Ask again when it has finished.");
                if (Edits.Contains(command) && (EditorApplication.isPlayingOrWillChangePlaymode)) throw new Refused("Unity is in Play mode. Stop it first.");
                if (EncounterEdit.Dragging || TerrainTypePaint.InStroke) throw new Refused("A drag or a paint stroke is in progress in the Scene view. Finish it first.");
            }
            return run(args);
        }

        // ---- Helpers ----

        static JObject V(Vector3 p) => new JObject { ["x"] = Math.Round(p.x, 2), ["y"] = Math.Round(p.y, 2), ["z"] = Math.Round(p.z, 2) };

        static float Num(JObject a, string name)
        {
            var t = a[name];
            if (t == null || (t.Type != JTokenType.Float && t.Type != JTokenType.Integer)) throw new Refused($"{name} must be a number.");
            var v = (float)t;
            if (float.IsNaN(v) || float.IsInfinity(v) || Math.Abs(v) > 100000f) throw new Refused($"{name} is out of range.");
            return v;
        }

        static float? OptNum(JObject a, string name) => a[name] == null || a[name].Type == JTokenType.Null ? (float?)null : Num(a, name);

        static Scene OpenMap()
        {
            var scene = SceneManager.GetActiveScene();
            if (!scene.IsValid() || string.IsNullOrEmpty(scene.path)) throw new Refused("No saved map scene is open. Open your map's scene in Unity.");
            return scene;
        }

        static EncounterLayerParent Parent()
        {
            OpenMap();
            return EncounterEdit.Parent() ?? throw new Refused("The open scene has no encounter layers (EncounterLayerParent). Open a map scene.");
        }

        /// <summary>One Undo step named for the assistant, around everything <paramref name="body"/> records.</summary>
        static T OneUndoStep<T>(string label, Func<T> body)
        {
            Undo.IncrementCurrentGroup();
            int group = Undo.GetCurrentGroup();
            Undo.SetCurrentGroupName("AI assistant: " + label);
            try { return body(); }
            finally { Undo.CollapseUndoOperations(group); Undo.IncrementCurrentGroup(); }
        }

        // ---- Commands ----

        static JToken Hello(JObject _)
        {
            var scene = SceneManager.GetActiveScene();
            string kitVersion = null;
            try { kitVersion = (string)JObject.Parse(File.ReadAllText(Path.Combine(RetailMaps.PackageRoot(), "package.json")))["version"]; } catch (Exception) { }
            return new JObject
            {
                ["protocol"] = McpBridge.Protocol, ["unity"] = Application.unityVersion, ["kit"] = kitVersion,
                ["project"] = Path.GetDirectoryName(Application.dataPath),
                ["scene"] = scene.IsValid() ? scene.name : null, ["scenePath"] = scene.IsValid() ? scene.path : null, ["unsavedChanges"] = scene.IsValid() && scene.isDirty,
                ["playing"] = EditorApplication.isPlaying, ["compiling"] = EditorApplication.isCompiling,
                ["commands"] = new JArray(Commands.Keys.Where(k => k != "hello")),
            };
        }

        static JToken DescribeMap(JObject _)
        {
            var scene = OpenMap();
            var j = new JObject { ["map"] = scene.name, ["scene"] = scene.path, ["unsavedChanges"] = scene.isDirty };
            var terrain = Terrain.activeTerrain;
            if (terrain != null) j["terrain"] = new JObject { ["position"] = V(terrain.transform.position), ["size"] = V(terrain.terrainData.size) };
            var parent = EncounterEdit.Parent();
            var layers = new JArray();
            if (parent != null)
            {
                var active = EncounterEdit.ActiveLayer(parent);
                foreach (var layer in EncounterEdit.Layers(parent))
                {
                    var type = layer.SupportedContractTypeValue;
                    var l = new JObject
                    {
                        ["name"] = layer.name, ["guid"] = layer.encounterObjectGuid, ["friendlyName"] = layer.encounterName, ["active"] = layer == active,
                        ["contractType"] = type == null || type.IsInvalidUnsetRow ? null : type.Name,
                    };
                    l["lances"] = new JArray(layer.GetComponentsInChildren<LanceSpawnerGameLogic>(true).Select(s => new JObject
                    {
                        ["name"] = s.name, ["guid"] = s.encounterObjectGuid, ["team"] = s.teamDefinitionGuid, ["player"] = s is PlayerLanceSpawnerGameLogic,
                        ["position"] = V(s.transform.position), ["facing"] = Math.Round(EncounterEdit.Facing(s), 1),
                        ["spawnPoints"] = new JArray(s.unitSpawnPointGameLogicList.Where(p => p != null).Select(p => new JObject { ["name"] = p.name, ["guid"] = p.encounterObjectGuid, ["position"] = V(p.transform.position) })),
                    }));
                    l["regions"] = new JArray(layer.GetComponentsInChildren<RegionGameLogic>(true).Select(r => new JObject
                    {
                        ["name"] = r.name, ["guid"] = r.encounterObjectGuid, ["position"] = V(r.transform.position), ["radius"] = r.radius,
                    }));
                    l["objectives"] = new JArray(layer.GetComponentsInChildren<ObjectiveGameLogic>(true).Select(o => new JObject
                    {
                        ["name"] = o.name, ["guid"] = o.encounterObjectGuid, ["kind"] = o.GetType().Name, ["title"] = o.title, ["required"] = o.IsRequiredForContractObjective,
                    }));
                    l["contractObjectives"] = new JArray(layer.GetComponentsInChildren<ContractObjectiveGameLogic>(true).Select(o => new JObject { ["name"] = o.name, ["title"] = o.title }));
                    var rect = layer.GetComponentInChildren<EncounterBoundaryRectGameLogic>(true);
                    if (rect != null) l["playArea"] = PlayArea(rect);
                    layers.Add(l);
                }
            }
            j["layers"] = layers;
            TerrainTypesView.Refresh(force: true);
            if (TerrainTypesView.Error != null) j["terrainTypesError"] = TerrainTypesView.Error;
            else
            {
                var counts = new JObject { [TerrainTypesView.Name(TerrainMaskFlags.None)] = TerrainTypesView.Count(TerrainMaskFlags.None) };
                foreach (var s in TerrainTypesView.Styles) counts[s.name] = TerrainTypesView.Count(s.flag);
                j["terrainTypeCells"] = counts;
            }
            return j;
        }

        static JObject PlayArea(EncounterBoundaryRectGameLogic rect) => new JObject
        {
            ["name"] = rect.name, ["centre"] = V(rect.transform.position), ["width"] = rect.width, ["height"] = rect.height,
            ["west"] = EncounterEdit.Edge(rect, BoundaryEdge.West), ["east"] = EncounterEdit.Edge(rect, BoundaryEdge.East),
            ["south"] = EncounterEdit.Edge(rect, BoundaryEdge.South), ["north"] = EncounterEdit.Edge(rect, BoundaryEdge.North),
        };

        static JArray Entries(List<MapCheckEntry> entries) => new JArray(entries.Select((e, i) => new JObject
        {
            ["index"] = i, ["severity"] = e.severity.ToString(), ["check"] = e.check, ["message"] = e.message, ["detail"] = e.detail,
            ["target"] = e.TargetName, ["fixTip"] = e.fix != null ? (e.fixTip ?? "Fix") : null,
        }));

        static JToken MapCheckFix(JObject a)
        {
            OpenMap();
            int index = (int?)a["index"] ?? -1;
            var check = (string)a["check"];
            var entries = MapCheck.Run();
            if (index < 0 || index >= entries.Count || entries[index].check != check)
                throw new Refused($"Map Check's list changed: entry {index} is no longer \"{check}\". Run map_check again and pick the entry from the new list.");
            var e = entries[index];
            if (e.fix == null) throw new Refused($"Entry {index} ({e.check}) has no Fix: {e.message}");
            OneUndoStep("Fix " + e.check, () => { e.fix(); return 0; });
            return new JObject { ["fixed"] = new JObject { ["check"] = e.check, ["target"] = e.TargetName, ["did"] = e.fixTip }, ["entries"] = Entries(MapCheck.Run()) };
        }

        static JToken ListObjects(JObject a)
        {
            var kindText = (string)a["kind"] ?? "All";
            if (!Enum.TryParse<ObjectKind>(kindText, true, out var kind)) throw new Refused($"kind is one of {string.Join(", ", Enum.GetNames(typeof(ObjectKind)))}.");
            var filter = (string)a["filter"];
            int max = Math.Max(1, Math.Min(1000, (int?)a["max"] ?? 50));
            var all = ObjectPalette.LoadEntries();
            var hits = all.Where(e => kind == ObjectKind.All || ObjectPalette.KindOf(e.container) == kind)
                .Where(e => string.IsNullOrEmpty(filter) || (e.name ?? "").IndexOf(filter, StringComparison.OrdinalIgnoreCase) >= 0 || (e.path ?? "").IndexOf(filter, StringComparison.OrdinalIgnoreCase) >= 0).ToList();
            return new JObject
            {
                ["total"] = hits.Count, ["library"] = all.Count,
                ["entries"] = new JArray(hits.Take(max).Select(e => new JObject { ["prefab"] = e.path, ["name"] = e.name, ["kind"] = ObjectPalette.KindOf(e.container).ToString() })),
                ["note"] = all.Count == 0 ? "The Objects palette is empty: extract a retail map, or run UCU Map Kit > Objects… > Build library." : null,
            };
        }

        static LanceSpawnerGameLogic FindLance(EncounterLayerParent parent, string key)
        {
            var all = EncounterEdit.Layers(parent).SelectMany(l => l.GetComponentsInChildren<LanceSpawnerGameLogic>(true)).ToList();
            var hits = all.Where(s => s.encounterObjectGuid == key).ToList();
            if (hits.Count == 0) hits = all.Where(s => s.name == key).ToList();
            if (hits.Count == 0) throw new Refused($"No lance spawner has the GUID or name \"{key}\". describe_map lists them.");
            if (hits.Count > 1) throw new Refused($"{hits.Count} lance spawners are named \"{key}\" (on layers {string.Join(", ", hits.Select(h => h.GetComponentInParent<EncounterLayerData>(true)?.name))}). Use its GUID.");
            return hits[0];
        }

        static JToken MoveLance(JObject a)
        {
            var parent = Parent();
            var lance = FindLance(parent, (string)a["lance"] ?? "");
            float x = Num(a, "x"), z = Num(a, "z");
            var facing = OptNum(a, "facing");
            OneUndoStep("move " + lance.name, () =>
            {
                // As Encounter mode's typed position and facing do (EncounterEdit.PlaceLance, TurnLance), in one step.
                EncounterEdit.MoveLance(lance, new Vector3(x, 0f, z));
                if (facing != null)
                {
                    EncounterEdit.SetFacing(lance, facing.Value);
                    EncounterEdit.ReleaseFacing(lance);
                }
                else EncounterEdit.SnapLance(lance);
                return 0;
            });
            return new JObject
            {
                ["lance"] = lance.name, ["guid"] = lance.encounterObjectGuid, ["position"] = V(lance.transform.position), ["facing"] = Math.Round(EncounterEdit.Facing(lance), 1),
                ["spawnPoints"] = new JArray(lance.unitSpawnPointGameLogicList.Where(p => p != null).Select(p => V(p.transform.position))),
                ["note"] = "Snapped to the hex grid and the ground. Save the scene to keep it; Ctrl+Z undoes it.",
            };
        }

        static JToken SetPlayArea(JObject a)
        {
            var parent = Parent();
            var key = (string)a["layer"];
            var layer = string.IsNullOrEmpty(key) ? EncounterEdit.ActiveLayer(parent)
                : EncounterEdit.Layers(parent).FirstOrDefault(l => l.encounterObjectGuid == key || l.name == key) ?? throw new Refused($"No encounter layer has the name or GUID \"{key}\".");
            if (layer == null) throw new Refused("No encounter layer is active. Name one with layer.");
            var rect = layer.GetComponentInChildren<EncounterBoundaryRectGameLogic>(true) ?? throw new Refused($"Layer {layer.name} has no play area (EncounterBoundaryRectGameLogic).");
            var edges = new[] { (BoundaryEdge.West, OptNum(a, "west")), (BoundaryEdge.East, OptNum(a, "east")), (BoundaryEdge.South, OptNum(a, "south")), (BoundaryEdge.North, OptNum(a, "north")) }
                .Where(e => e.Item2 != null).ToList();
            if (edges.Count == 0) throw new Refused("Give at least one of west, east, south, north.");
            OneUndoStep("resize " + rect.name, () =>
            {
                // As dragging a handle and letting go does (EncounterEdit.PlaceBoundaryEdge): the edge, then the snap.
                foreach (var (edge, value) in edges)
                {
                    EncounterEdit.SetBoundaryEdge(rect, edge, value.Value, false);
                    EncounterEdit.SnapBoundary(rect, edge);
                }
                return 0;
            });
            var r = PlayArea(rect);
            r["layer"] = layer.name;
            r["note"] = "The centre snaps to HBS's 4 m step and the opposite edge stays, so a moved edge can land up to 4 m from the number given. Map Check warns if a lance is now outside.";
            return r;
        }

        static JToken PlaceObject(JObject a)
        {
            OpenMap();
            var prefab = (string)a["prefab"] ?? "";
            float x = Num(a, "x"), z = Num(a, "z"), yaw = OptNum(a, "yaw") ?? 0f, scale = OptNum(a, "scale") ?? 1f;
            if (scale < 0.1f || scale > 10f) throw new Refused("scale must be between 0.1 and 10.");
            var entry = ObjectPalette.LoadEntries().FirstOrDefault(e => e.path == prefab) ?? throw new Refused($"The Objects palette has no prefab \"{prefab}\". list_objects lists them.");
            if (!ObjectPalette.Ground(new Vector3(x, 0f, z), out var at)) throw new Refused("There is no ground there (no collider and no active terrain).");
            var go = ObjectPalette.Place(entry, at, yaw, scale) ?? throw new Refused($"The prefab {prefab} could not be loaded.");
            return new JObject { ["name"] = go.name, ["path"] = MapCheck.PathOf(go.transform), ["position"] = V(go.transform.position), ["note"] = "Save the scene to keep it; Ctrl+Z undoes it." };
        }

        static void SaveFirst(JObject a)
        {
            var scene = OpenMap();
            if ((bool?)a["save_scene_first"] == true && scene.isDirty && !EditorSceneManager.SaveScene(scene)) throw new Refused("Saving the scene failed; the Console says why.");
        }

        static JToken BuildModCommand(JObject a)
        {
            SaveFirst(a);
            return JObject.FromObject(BuildMod.Build());
        }

        static JToken TestMapCommand(JObject a)
        {
            SaveFirst(a);
            if (string.IsNullOrEmpty(TestMap.InstallFolder)) throw new Refused("Set the UCU install folder in the Map Kit window's Build tab first.");
            try { return JObject.FromObject(TestMap.Run()); }
            catch (InvalidOperationException e) { throw new Refused(e.Message); }
        }
    }
}
