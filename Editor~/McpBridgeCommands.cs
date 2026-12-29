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
            ["move_object"] = MoveObject,
            ["delete_object"] = DeleteObject,
            ["set_obstruction"] = SetObstruction,
            ["edit_region"] = EditRegion,
            ["sample_terrain"] = SampleTerrain,
            ["export_recon_config"] = ExportReconConfig,
            ["send_data_only"] = SendDataOnlyCommand,
            ["build_mod"] = BuildModCommand,
            ["test_map"] = TestMapCommand,
        };

        static readonly HashSet<string> Edits = new HashSet<string>
        {
            "map_check_fix", "move_lance", "set_play_area", "place_object",
            "move_object", "delete_object", "set_obstruction", "edit_region",
            "export_recon_config", "send_data_only", "build_mod", "test_map",
        };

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
            var hits = all.Where(e => kind == ObjectKind.All || e.kind == kind)
                .Where(e => string.IsNullOrEmpty(filter) || (e.name ?? "").IndexOf(filter, StringComparison.OrdinalIgnoreCase) >= 0 || (e.path ?? "").IndexOf(filter, StringComparison.OrdinalIgnoreCase) >= 0).ToList();
            return new JObject
            {
                ["total"] = hits.Count, ["library"] = all.Count,
                ["entries"] = new JArray(hits.Take(max).Select(e => new JObject { ["prefab"] = e.path, ["name"] = e.name, ["kind"] = e.kind.ToString() })),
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

        static GameObject FindObject(Scene scene, string key)
        {
            if (string.IsNullOrWhiteSpace(key)) throw new Refused("object path or name is required.");
            var all = scene.GetRootGameObjects().SelectMany(r => r.GetComponentsInChildren<Transform>(true)).ToList();
            var byPath = all.Where(t => string.Equals(MapCheck.PathOf(t), key, StringComparison.OrdinalIgnoreCase)).ToList();
            if (byPath.Count == 1) return byPath[0].gameObject;
            if (byPath.Count > 1) throw new Refused($"{byPath.Count} sibling objects share path \"{key}\". Rename one in the Hierarchy first.");
            var byName = all.Where(t => string.Equals(t.name, key, StringComparison.OrdinalIgnoreCase)).ToList();
            if (byName.Count == 1) return byName[0].gameObject;
            if (byName.Count > 1) throw new Refused($"{byName.Count} objects are named \"{key}\". Pass its full hierarchy path.");
            throw new Refused($"No scene object matches \"{key}\".");
        }

        static JToken MoveObject(JObject a)
        {
            var scene = OpenMap();
            var go = FindObject(scene, (string)a["target"] ?? "");
            float x = Num(a, "x"), z = Num(a, "z");
            var yOpt = OptNum(a, "y");
            var yawOpt = OptNum(a, "yaw");
            var scaleOpt = OptNum(a, "scale");
            bool snapGround = (bool?)a["snap_to_ground"] ?? (yOpt == null);
            if (scaleOpt != null && (scaleOpt.Value < 0.1f || scaleOpt.Value > 10f)) throw new Refused("scale must be between 0.1 and 10.");

            float targetY = yOpt ?? go.transform.position.y;
            if (snapGround && yOpt == null)
            {
                var terrain = Terrain.activeTerrain;
                if (terrain != null) targetY = terrain.SampleHeight(new Vector3(x, 0f, z)) + terrain.transform.position.y;
            }

            OneUndoStep("move " + go.name, () =>
            {
                Undo.RecordObject(go.transform, "Move object");
                go.transform.position = new Vector3(x, targetY, z);
                if (yawOpt != null)
                {
                    var e = go.transform.eulerAngles;
                    go.transform.eulerAngles = new Vector3(e.x, yawOpt.Value, e.z);
                }
                if (scaleOpt != null) go.transform.localScale = Vector3.one * scaleOpt.Value;
                if (PrefabUtility.IsPartOfPrefabInstance(go.transform)) PrefabUtility.RecordPrefabInstancePropertyModifications(go.transform);
                return 0;
            });
            return new JObject { ["name"] = go.name, ["path"] = MapCheck.PathOf(go.transform), ["position"] = V(go.transform.position), ["yaw"] = Math.Round(go.transform.eulerAngles.y, 1) };
        }

        static JToken DeleteObject(JObject a)
        {
            var scene = OpenMap();
            var go = FindObject(scene, (string)a["target"] ?? "");
            if (go.GetComponentInChildren<Terrain>(true) != null ||
                go.GetComponentInChildren<TerrainGenerator>(true) != null ||
                go.GetComponentInChildren<SplatMapInfo>(true) != null ||
                go.GetComponentInChildren<EncounterLayerParent>(true) != null ||
                go.GetComponentInChildren<EncounterLayerData>(true) != null ||
                go.GetComponentInChildren<EncounterBoundaryRectGameLogic>(true) != null ||
                go.GetComponentInChildren<MapMetaDataExporter>(true) != null ||
                go.GetComponentInChildren<InclineMeshBuilder>(true) != null ||
                go.GetComponentInChildren<Camera>(true) != null)
                throw new Refused($"Refusing to delete \"{go.name}\" because it is or contains a core map component.");
            if (PrefabUtility.IsPartOfPrefabInstance(go) && !PrefabUtility.IsOutermostPrefabInstanceRoot(go))
                throw new Refused($"Refusing to delete \"{go.name}\" because it is an inner child of a prefab instance. Delete the prefab root or unpack it in Unity.");
            string path = MapCheck.PathOf(go.transform);
            OneUndoStep("delete " + go.name, () => { Undo.DestroyObjectImmediate(go); return 0; });
            return new JObject { ["deleted"] = path, ["note"] = "Save the scene to keep it; Ctrl+Z restores it." };
        }

        static JToken SetObstruction(JObject a)
        {
            var scene = OpenMap();
            string key = ((string)a["target"] ?? "").Trim();
            if (string.IsNullOrEmpty(key)) throw new Refused("target GUID, hierarchy path, or object name is required.");
            var all = UnityEngine.Object.FindObjectsByType<ObstructionGameLogic>(FindObjectsInactive.Include)
                .Where(o => o.gameObject.scene == scene).ToList();
            var hits = all.Where(o => !string.IsNullOrEmpty(o.encounterObjectGuid) && string.Equals(o.encounterObjectGuid, key, StringComparison.OrdinalIgnoreCase)).ToList();
            if (hits.Count == 0) hits = all.Where(o => string.Equals(MapCheck.PathOf(o.transform), key, StringComparison.OrdinalIgnoreCase)).ToList();
            if (hits.Count == 0) hits = all.Where(o => string.Equals(o.name, key, StringComparison.OrdinalIgnoreCase)).ToList();
            if (hits.Count == 0) throw new Refused($"No ObstructionGameLogic matches \"{key}\".");
            if (hits.Count > 1) throw new Refused($"{hits.Count} obstructions match \"{key}\". Pass its GUID or full hierarchy path.");
            var obs = hits[0];

            string overrideName = null;
            bool hasOverrideName = a["override_name"] != null && a["override_name"].Type != JTokenType.Null;
            if (hasOverrideName)
            {
                if (a["override_name"].Type != JTokenType.String) throw new Refused("override_name must be a string.");
                overrideName = (string)a["override_name"];
            }
            int? structureHp = null;
            if (a["structure_hp"] != null && a["structure_hp"].Type != JTokenType.Null)
            {
                if (a["structure_hp"].Type != JTokenType.Integer && a["structure_hp"].Type != JTokenType.Float)
                    throw new Refused("structure_hp must be an integer >= 0.");
                double rawHp = (double)a["structure_hp"];
                if (double.IsNaN(rawHp) || double.IsInfinity(rawHp) || rawHp < 0 || rawHp > 1000000)
                    throw new Refused("structure_hp must be between 0 and 1,000,000.");
                structureHp = (int)Math.Round(rawHp);
            }
            bool? isObjTarget = null;
            if (a["is_objective_target"] != null && a["is_objective_target"].Type != JTokenType.Null)
            {
                if (a["is_objective_target"].Type != JTokenType.Boolean) throw new Refused("is_objective_target must be a boolean.");
                isObjTarget = (bool)a["is_objective_target"];
            }
            string buildingDefId = null;
            bool hasBuildingDef = a["building_def_id"] != null && a["building_def_id"].Type != JTokenType.Null;
            if (hasBuildingDef)
            {
                if (a["building_def_id"].Type != JTokenType.String) throw new Refused("building_def_id must be a string.");
                buildingDefId = (string)a["building_def_id"];
            }

            OneUndoStep("edit obstruction " + obs.name, () =>
            {
                Undo.RecordObject(obs, "Set obstruction properties");
                if (hasOverrideName) obs.overrideBuildingName = overrideName;
                if (structureHp.HasValue) obs.overrideStructurePoints = structureHp.Value;
                if (isObjTarget.HasValue) obs.isObjectiveTarget = isObjTarget.Value;
                if (hasBuildingDef) obs.buildingDefId = buildingDefId;
                if (PrefabUtility.IsPartOfPrefabInstance(obs)) PrefabUtility.RecordPrefabInstancePropertyModifications(obs);
                EditorUtility.SetDirty(obs);
                if ((bool?)a["fix_targetable"] == true)
                    BuildingTargetability.FixAll(obs, Terrain.activeTerrain);
                return 0;
            });

            return new JObject
            {
                ["name"] = obs.name,
                ["guid"] = obs.encounterObjectGuid,
                ["overrideName"] = obs.overrideBuildingName,
                ["structureHp"] = obs.overrideStructurePoints,
                ["isObjectiveTarget"] = obs.isObjectiveTarget,
                ["buildingDefId"] = obs.buildingDefId,
                ["losPoints"] = obs.losTargetPositionHolderList?.Count ?? 0,
            };
        }

        static JToken EditRegion(JObject a)
        {
            var parent = Parent();
            string key = ((string)a["region"] ?? "").Trim();
            if (string.IsNullOrEmpty(key)) throw new Refused("region GUID or object name is required.");
            var all = EncounterEdit.Layers(parent).SelectMany(l => l.GetComponentsInChildren<RegionGameLogic>(true)).ToList();
            var hits = all.Where(r => !string.IsNullOrEmpty(r.encounterObjectGuid) && string.Equals(r.encounterObjectGuid, key, StringComparison.OrdinalIgnoreCase)).ToList();
            if (hits.Count == 0) hits = all.Where(r => string.Equals(r.name, key, StringComparison.OrdinalIgnoreCase)).ToList();
            if (hits.Count == 0) throw new Refused($"No RegionGameLogic matches \"{key}\". describe_map lists them.");
            if (hits.Count > 1) throw new Refused($"{hits.Count} regions are named \"{key}\". Use its GUID.");
            var region = hits[0];

            var xOpt = OptNum(a, "x");
            var zOpt = OptNum(a, "z");
            var rOpt = OptNum(a, "radius");
            if (xOpt == null && zOpt == null && rOpt == null) throw new Refused("Provide x/z and/or radius.");
            if (rOpt != null && rOpt.Value <= 0f) throw new Refused("radius must be greater than 0.");

            OneUndoStep("edit region " + region.name, () =>
            {
                if (xOpt != null || zOpt != null)
                {
                    var cur = region.transform.position;
                    EncounterEdit.MoveRegion(region, new Vector3(xOpt ?? cur.x, cur.y, zOpt ?? cur.z));
                }
                if (rOpt != null) EncounterEdit.SetRegionRadius(region, rOpt.Value);
                EncounterEdit.SnapRegion(region);
                return 0;
            });

            return new JObject
            {
                ["region"] = region.name,
                ["guid"] = region.encounterObjectGuid,
                ["position"] = V(region.transform.position),
                ["radius"] = region.radius,
            };
        }

        static SplatMapInfo lastLoadedSplat;
        static string lastLoadedSplatScene;

        static bool TryEnsureSplatLoaded(SplatMapInfo splat, out string reason)
        {
            reason = null;
            if (splat == null) { reason = "Terrain has no SplatMapInfo."; return false; }
            var masks = new[] { splat.waterMask, splat.forestMask, splat.roughMask, splat.customMask, splat.roadMask, splat.deepWaterMask, splat.impassableMask };
            if (masks.Any(m => m == null)) { reason = "SplatMapInfo is missing one or more terrain masks."; return false; }
            if (masks.Any(m => !m.isReadable)) { reason = "One or more SplatMapInfo masks are not CPU-readable."; return false; }
            int w = masks[0].width, h = masks[0].height;
            if (masks.Any(m => m.width != w || m.height != h)) { reason = "SplatMapInfo masks do not share the same dimensions."; return false; }
            string scenePath = splat.gameObject.scene.path;
            if (lastLoadedSplat != splat || !string.Equals(lastLoadedSplatScene, scenePath, StringComparison.OrdinalIgnoreCase))
            {
                splat.LoadSplatData();
                lastLoadedSplat = splat;
                lastLoadedSplatScene = scenePath;
            }
            return true;
        }

        static JToken SampleTerrain(JObject a)
        {
            OpenMap();
            var terrain = Terrain.activeTerrain ?? throw new Refused(MapPreconditions.NoTerrain);
            float x = Num(a, "x"), z = Num(a, "z");
            float radius = Mathf.Clamp(OptNum(a, "radius") ?? 0f, 0f, 120f);
            var splat = terrain.GetComponent<SplatMapInfo>();
            string splatErr = null;
            bool splatOk = splat != null && TryEnsureSplatLoaded(splat, out splatErr);
            if (splat != null && !splatOk) throw new Refused(splatErr);

            Vector3 origin = terrain.transform.position;
            Vector3 size = terrain.terrainData.size;
            bool InBounds(float wx, float wz) =>
                wx >= origin.x && wx < origin.x + size.x && wz >= origin.z && wz < origin.z + size.z;
            TerrainMaskFlags ReadMask(float wx, float wy, float wz)
            {
                if (!InBounds(wx, wz)) return TerrainMaskFlags.MapBoundary;
                if (!splatOk) return TerrainMaskFlags.None;
                // Clamp strictly below upper edge so SplatMapInfo.getIndexFromCoords cannot wrap onto the next row.
                float cx = Mathf.Clamp(wx, origin.x, origin.x + size.x - 0.05f);
                float cz = Mathf.Clamp(wz, origin.z, origin.z + size.z - 0.05f);
                return splat.GetTerrainDataAtCoords(new Vector3(cx, wy, cz));
            }

            bool inBounds = InBounds(x, z);
            float height = terrain.SampleHeight(new Vector3(x, 0f, z)) + origin.y;
            float nx = Mathf.Clamp01((x - origin.x) / size.x);
            float nz = Mathf.Clamp01((z - origin.z) / size.z);
            float steepness = terrain.terrainData.GetSteepness(nx, nz);
            TerrainMaskFlags mask = ReadMask(x, height, z);

            int blocked = 0, total = 0;
            if (radius > 0f)
            {
                float step = Mathf.Max(2f, radius / 12f);
                for (float dx = -radius; dx <= radius; dx += step)
                {
                    for (float dz = -radius; dz <= radius; dz += step)
                    {
                        if (dx * dx + dz * dz > radius * radius) continue;
                        total++;
                        var f = ReadMask(x + dx, height, z + dz);
                        if ((f & (TerrainMaskFlags.Impassable | TerrainMaskFlags.DeepWater | TerrainMaskFlags.MapBoundary)) != 0)
                            blocked++;
                    }
                }
            }

            return new JObject
            {
                ["x"] = Math.Round(x, 2),
                ["z"] = Math.Round(z, 2),
                ["inBounds"] = inBounds,
                ["height"] = Math.Round(height, 2),
                ["steepnessDeg"] = Math.Round(steepness, 1),
                ["mask"] = mask.ToString(),
                ["passable"] = inBounds && (mask & (TerrainMaskFlags.Impassable | TerrainMaskFlags.DeepWater | TerrainMaskFlags.MapBoundary)) == 0,
                ["diskRadius"] = Math.Round(radius, 1),
                ["diskBlockedSamples"] = blocked,
                ["diskTotalSamples"] = total,
            };
        }

        static readonly System.Text.RegularExpressions.Regex SafeContractId = new System.Text.RegularExpressions.Regex("^[A-Za-z0-9_-]+$", System.Text.RegularExpressions.RegexOptions.Compiled);

        static JToken ExportReconConfig(JObject a)
        {
            var scene = OpenMap();
            string contractId = ((string)a["contract_id"] ?? scene.name).Trim();
            if (!SafeContractId.IsMatch(contractId))
                throw new Refused("contract_id must contain only letters, numbers, '-' and '_' (no paths or spaces).");
            float x = Num(a, "x"), y = Num(a, "y"), z = Num(a, "z");
            float yaw = OptNum(a, "yaw") ?? 0f;
            float pitch = OptNum(a, "pitch") ?? 0f;
            float fov = OptNum(a, "fov") ?? 56f;
            float zoom = OptNum(a, "zoom") ?? 3f;
            bool nv = (bool?)a["night_vision"] ?? true;
            bool veh = (bool?)a["allow_vehicle_perspective"] ?? false;

            var pose = new PreviewPose { position = new Vector3(x, y, z), euler = new Vector3(pitch, yaw, 0f), fov = fov };
            string json = PreviewWindow.BuildReconConfigJson(contractId, pose, scene, zoom, nv, veh);
            var outDir = Path.GetFullPath(Path.Combine(Path.GetDirectoryName(scene.path), "recon"));
            Directory.CreateDirectory(outDir);
            var outPath = Path.GetFullPath(Path.Combine(outDir, contractId + "_recon.json"));
            if (!outPath.StartsWith(outDir + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                throw new Refused("Resolved recon path escapes the map's recon folder.");
            File.WriteAllText(outPath, json);
            var assetRel = Path.Combine(Path.GetDirectoryName(scene.path), "recon", contractId + "_recon.json").Replace('\\', '/');
            AssetDatabase.ImportAsset(assetRel);
            return new JObject { ["written"] = assetRel, ["config"] = JObject.Parse(json) };
        }

        static JToken SendDataOnlyCommand(JObject a)
        {
            SaveFirst(a);
            if (string.IsNullOrEmpty(TestMap.InstallFolder)) throw new Refused("Set the UCU install folder in the Map Kit window's Build tab first.");
            return JObject.FromObject(BuildMod.ExportAndSendDataOnly(TestMap.InstallFolder));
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
