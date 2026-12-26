// UCU Map Kit: map features (Runtime~/MapFeature.cs). A marker on a game object that has a GUID (a building, a region) is bound to
// that object, so the game takes its position and whether it still stands from there; any other marker is written with its world
// position, which is the game's own. Build Mod writes combatAiFeatures/<map id>.json, in the format of the UCP-CombatAI mod
// (docs/modding.md there), with only the fields the marker's type uses. A map without markers gets no file.
// Map Check names each marker that is wrong, and the inspector shows the same text on the marker.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using Newtonsoft.Json.Linq;
using UnityEditor;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    public static class MapFeatures
    {
        public const string FolderName = "combatAiFeatures";
        public const string CheckName = "map-feature";

        /// <summary>The markers of a scene, those of inactive encounter layers too; one on an object that is itself switched off is left out.</summary>
        public static MapFeature[] InScene(Scene scene) => UnityEngine.Object.FindObjectsByType<MapFeature>(FindObjectsInactive.Include)
            .Where(m => m.gameObject.scene == scene && m.gameObject.activeSelf).OrderBy(m => MapCheck.PathOf(m.transform), StringComparer.Ordinal).ToArray();

        public static string IdOf(MapFeature m) => string.IsNullOrWhiteSpace(m.id) ? m.name : m.id.Trim();

        /// <summary>The fields a type uses, in the inspector's order.</summary>
        public static string[] FieldsOf(MapFeatureType type)
        {
            switch (type)
            {
                case MapFeatureType.VolatileProp:
                    return new[] { nameof(MapFeature.radius), nameof(MapFeature.damage), nameof(MapFeature.heat), nameof(MapFeature.stability), nameof(MapFeature.importance), nameof(MapFeature.neverEnter) };
                case MapFeatureType.HazardOrBuffZone:
                    return new[] { nameof(MapFeature.radius), nameof(MapFeature.damage), nameof(MapFeature.heat), nameof(MapFeature.stability), nameof(MapFeature.damageSaved), nameof(MapFeature.importance), nameof(MapFeature.neverEnter), nameof(MapFeature.neededTags) };
                case MapFeatureType.DestructibleBarrier:
                    return new[] { nameof(MapFeature.radius), nameof(MapFeature.damage), nameof(MapFeature.importance) };
                case MapFeatureType.InteractableNode:
                    return new[] { nameof(MapFeature.radius), nameof(MapFeature.useCost), nameof(MapFeature.users), nameof(MapFeature.damage), nameof(MapFeature.heat), nameof(MapFeature.stability), nameof(MapFeature.damageSaved), nameof(MapFeature.importance), nameof(MapFeature.neededTags) };
                default:
                    return new[] { nameof(MapFeature.radius), nameof(MapFeature.damageSaved), nameof(MapFeature.importance), nameof(MapFeature.roles) };
            }
        }

        /// <summary>The explosion the marker's building makes in the game (ObstructionGameLogic.explodeBuildingSettings), or null.</summary>
        public static ExplodeBuildingSettings Explosion(MapFeature m)
        {
            var building = m.type == MapFeatureType.VolatileProp ? m.GetComponent<ObstructionGameLogic>() : null;
            return building != null && building.explodeBuildingSettings.explode ? building.explodeBuildingSettings : null;
        }

        public static float RadiusOf(MapFeature m) => Explosion(m)?.radius ?? m.radius;

        /// <summary>One entry of the file.</summary>
        public static JObject Entry(MapFeature m, string mapId)
        {
            var o = new JObject { ["Id"] = IdOf(m), ["Archetype"] = m.type.ToString(), ["MapId"] = mapId };
            var host = m.GetComponent<EncounterObjectGameLogic>();
            if (host != null) o["BindEncounterGuid"] = host.encounterObjectGuid;
            else
            {
                var p = m.transform.position;
                o["PositionX"] = p.x;
                o["PositionY"] = p.y;
                o["PositionZ"] = p.z;
            }
            o["RadiusMeters"] = RadiusOf(m);
            if (m.hiddenUntilDetected) o["Visibility"] = "SensorDetectable";

            // A value the game's file would read as its default is left out.
            var used = FieldsOf(m.type);
            var boom = Explosion(m);
            void Number(string field, string key, float value) { if (value != 0f && used.Contains(field)) o[key] = value; }
            void List(string field, string key, string[] values)
            {
                var given = values.Where(v => !string.IsNullOrWhiteSpace(v)).Select(v => v.Trim()).ToArray();
                if (given.Length > 0 && used.Contains(field)) o[key] = new JArray(given);
            }
            Number(nameof(MapFeature.damage), "BlastOrZoneDamage", boom?.damage ?? m.damage);
            Number(nameof(MapFeature.heat), "BlastOrZoneHeatDelta", boom?.heatDamage ?? m.heat);
            Number(nameof(MapFeature.stability), "BlastOrZoneStability", boom?.stabilityDamage ?? m.stability);
            Number(nameof(MapFeature.damageSaved), "DamageAvoidedBonus", m.damageSaved);
            Number(nameof(MapFeature.importance), "ObjectiveUtility01", m.importance);
            if (m.neverEnter && used.Contains(nameof(MapFeature.neverEnter))) o["HardVetoInsideRadius"] = true;
            if (m.type == MapFeatureType.InteractableNode)
            {
                o["EconomyCost"] = m.useCost.ToString();
                o["MaxConcurrentUsers"] = m.users;
            }
            List(nameof(MapFeature.neededTags), "RequiredCapabilitiesOrTags", m.neededTags);
            List(nameof(MapFeature.roles), "PreferredRoles", m.roles);
            return o;
        }

        static readonly string[] Effects = { "BlastOrZoneDamage", "BlastOrZoneHeatDelta", "BlastOrZoneStability", "DamageAvoidedBonus", "ObjectiveUtility01", "HardVetoInsideRadius" };

        static MapCheckEntry Problem(MapFeature m, MapCheckSeverity severity, string message, Action fix = null, string fixTip = null) =>
            new MapCheckEntry { severity = severity, check = CheckName, message = $"Map feature \"{IdOf(m)}\" {message}", detail = MapCheck.PathOf(m.transform), target = m, fix = fix, fixTip = fixTip };

        /// <summary>What is wrong with one marker by itself; Map Check adds what only the whole map shows.</summary>
        public static List<MapCheckEntry> Check(MapFeature m)
        {
            var found = new List<MapCheckEntry>();
            void Add(MapCheckSeverity severity, string message, Action fix = null, string fixTip = null) => found.Add(Problem(m, severity, message, fix, fixTip));

            var host = m.GetComponent<EncounterObjectGameLogic>();
            var building = host as ObstructionGameLogic;
            if (m.type == MapFeatureType.VolatileProp || m.type == MapFeatureType.DestructibleBarrier)
            {
                var what = m.type == MapFeatureType.VolatileProp ? "is an explosive prop" : "is a barrier or bridge";
                if (building == null)
                    Add(MapCheckSeverity.Error, $"{what}, but {m.name} is not a building the game can destroy. Put the marker on the object that has the ObstructionGameLogic.");
                else if (!building.IsRealBuilding || building.GetComponent<BuildingRepresentation>() == null)
                    Add(MapCheckSeverity.Error, $"{what}, but the game cannot destroy {m.name}: its ObstructionGameLogic needs a building def (now {building.buildingDefId}) and a BuildingRepresentation beside it.");
                else if (m.type == MapFeatureType.VolatileProp && Explosion(m) == null)
                    Add(MapCheckSeverity.Warning, $"does not explode in the game: Explode is off in the Explode Building Settings of {m.name}. Turn it on, unless a mod makes the explosion.");
            }
            if (host != null && string.IsNullOrEmpty(host.encounterObjectGuid))
                Add(MapCheckSeverity.Error, $"is on {m.name}, which has no GUID, so the game cannot find it.",
                    () => { Undo.RecordObject(host, "Give a GUID"); host.EnsureGuid(); }, $"Give {m.name} a GUID.");
            var layer = m.GetComponentInParent<EncounterLayerData>(true);
            if (host == null && layer != null)
                Add(MapCheckSeverity.Warning, $"is under the encounter layer {layer.name}, but it counts in every contract on this map. For this layer only, put the marker on an object of the layer that has a GUID, such as a region.");
            // A barrier's damage of 0 counts as 75.
            if (m.type != MapFeatureType.DestructibleBarrier && !Entry(m, "").Properties().Any(p => Effects.Contains(p.Name)))
                Add(MapCheckSeverity.Error, "has no effect: every value is 0. Give it at least one, such as Damage or Importance.");
            return found;
        }

        public static void AddCheckEntries(Terrain terrain, Scene scene, List<MapCheckEntry> entries)
        {
            var markers = InScene(scene);
            if (markers.Length == 0) return;
            var ids = markers.Where(m => m.GetComponent<EncounterObjectGameLogic>() == null).ToLookup(IdOf);
            var guids = UnityEngine.Object.FindObjectsByType<ObstructionGameLogic>(FindObjectsInactive.Include).ToLookup(b => b.encounterObjectGuid);
            var ground = new Rect(terrain.transform.position.x, terrain.transform.position.z, terrain.terrainData.size.x, terrain.terrainData.size.z);
            foreach (var m in markers)
            {
                entries.AddRange(Check(m));

                var building = m.GetComponent<ObstructionGameLogic>();
                if (building != null && !string.IsNullOrEmpty(building.encounterObjectGuid) && guids[building.encounterObjectGuid].FirstOrDefault(b => b != building) is ObstructionGameLogic other)
                    entries.Add(Problem(m, MapCheckSeverity.Error, $"is on {m.name}, which has the same GUID as {other.name}, so the game may take the other one. A copy made with Ctrl+D keeps the GUID.",
                        () => { Undo.RecordObject(building, "New GUID"); building.GenerateNewGuid(); }, $"Give {m.name} a GUID of its own."));
                var same = ids[IdOf(m)].ToArray();
                if (same.Length > 1 && same.Contains(m))
                    entries.Add(Problem(m, MapCheckSeverity.Error, $"shares its Id with {string.Join(", ", same.Where(o => o != m).Select(o => MapCheck.PathOf(o.transform)))}, so the game would keep only one of them. Give each its own Id."));
                var p = m.transform.position;
                if (!ground.Contains(new Vector2(p.x, p.z)))
                    entries.Add(Problem(m, MapCheckSeverity.Warning, "is outside the map's terrain, where no unit goes."));
            }
        }

        /// <summary>Writes the scene's markers into a mod folder, when it has any, and returns how many.</summary>
        public static int WriteTo(Scene scene, string modDir)
        {
            var markers = InScene(scene);
            if (markers.Length == 0) return 0;
            var folder = Path.Combine(modDir, FolderName);
            Directory.CreateDirectory(folder);
            File.WriteAllText(Path.Combine(folder, scene.name + ".json"), new JArray(markers.Select(m => Entry(m, scene.name))) + "\n");
            return markers.Length;
        }

        [MenuItem("UCU Map Kit/Add Map Feature")]
        static void AddMenu()
        {
            var selected = Selection.activeGameObject;
            if (selected != null && selected.GetComponent<EncounterObjectGameLogic>() != null)
            {
                if (selected.GetComponent<MapFeature>() == null) Undo.AddComponent<MapFeature>(selected);
                return;
            }
            var view = SceneView.lastActiveSceneView;
            ObjectPalette.Ground(view != null ? view.pivot : Vector3.zero, out var at);
            var go = new GameObject(GameObjectUtility.GetUniqueNameForSibling(null, "MapFeature"), typeof(MapFeature));
            go.transform.position = at;
            Undo.RegisterCreatedObjectUndo(go, "Add map feature");
            Selection.activeGameObject = go;
        }

        [DrawGizmo(GizmoType.Selected | GizmoType.NonSelected | GizmoType.Pickable)]
        static void Draw(MapFeature m, GizmoType state)
        {
            var at = m.transform.position;
            Handles.color = Gizmos.color = ColourOf(m.type);
            Gizmos.DrawSphere(at, 2f);
            Handles.DrawWireDisc(at, Vector3.up, RadiusOf(m), (state & GizmoType.Selected) != 0 ? 3f : 1f);
            Handles.Label(at + Vector3.up * 4f, IdOf(m));
        }

        static Color ColourOf(MapFeatureType type)
        {
            switch (type)
            {
                case MapFeatureType.VolatileProp: return new Color(1f, 0.35f, 0.2f);
                case MapFeatureType.HazardOrBuffZone: return new Color(1f, 0.8f, 0.2f);
                case MapFeatureType.DestructibleBarrier: return new Color(0.75f, 0.55f, 0.35f);
                case MapFeatureType.InteractableNode: return new Color(0.3f, 0.8f, 1f);
                default: return new Color(0.5f, 1f, 0.5f);
            }
        }
    }

    [CustomEditor(typeof(MapFeature))]
    public class MapFeatureInspector : Editor
    {
        public override void OnInspectorGUI()
        {
            var m = (MapFeature)target;
            serializedObject.Update();
            void Field(string name) => EditorGUILayout.PropertyField(serializedObject.FindProperty(name), true);
            Field(nameof(MapFeature.type));
            Field(nameof(MapFeature.id));
            var boom = MapFeatures.Explosion(m);
            if (boom != null) EditorGUILayout.HelpBox($"From the building's Explode Building Settings: radius {boom.radius} m, damage {boom.damage}, heat {boom.heatDamage}, stability {boom.stabilityDamage}.", MessageType.Info);
            foreach (var name in MapFeatures.FieldsOf(m.type))
                if (boom == null || name == nameof(MapFeature.importance) || name == nameof(MapFeature.neverEnter)) Field(name);
            Field(nameof(MapFeature.hiddenUntilDetected));
            serializedObject.ApplyModifiedProperties();

            if (m.type == MapFeatureType.InteractableNode)
                EditorGUILayout.HelpBox("The game does nothing when a unit uses a console, unless a mod handles this Id. With Use Cost at Nothing and Damage Saved above 0, the AI takes it for a repair bay.", MessageType.Info);
            foreach (var e in MapFeatures.Check(m))
                EditorGUILayout.HelpBox(e.message, e.severity == MapCheckSeverity.Error ? MessageType.Error : MessageType.Warning);
        }
    }
}
