// UCU Map Kit: object groups. A selection of placed objects saved under a name (a prefab in Assets/MapKitLibrary/Groups, made in
// the user's own project from objects already in it), placed again from the Objects palette's Groups kind.
// - Saving copies the objects into a preview scene and saves that copy; the open map is not touched. Inside the group each
//   object sits under a child named for the GAME container it stood in (Parent_Rocks, ...), so a placed group puts each object
//   back into that container of the map it lands on. A library prefab stays a prefab instance in the group, its property
//   overrides kept; one with added or removed parts is saved as a plain copy.
// - The group's pivot is the middle of the objects, on the ground below them: a placed group stands where the click lands.
// - Placing (ObjectPalette.Place) is one Undo step: the objects land in their containers with new encounter GUIDs, the group
//   prefab is unpacked, and nothing of the group itself stays in the map.
// - Not grouped: the terrain, the GAME root and its containers, encounter layer objects (spawns, regions, ...: they belong to
//   one contract layer), and a part of a prefab instance (select the whole object).
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    public static class ObjectGroups
    {
        public const string Root = ObjectLibrary.LibraryRoot + "/Groups";
        /// <summary>The child of a group that holds the objects which stood outside any GAME container.</summary>
        public const string NoContainer = "(no container)";

        public static string PathOf(string name) => $"{Root}/{name}.prefab";

        public static List<PaletteEntry> Entries()
        {
            if (!AssetDatabase.IsValidFolder(Root)) return new List<PaletteEntry>();
            return AssetDatabase.FindAssets("t:Prefab", new[] { Root }).Select(AssetDatabase.GUIDToAssetPath)
                .Select(p => new PaletteEntry { path = p, name = Path.GetFileNameWithoutExtension(p), kind = ObjectKind.Groups })
                .OrderBy(e => e.name, StringComparer.OrdinalIgnoreCase).ToList();
        }

        /// <summary>Why an object cannot be in a group, or null.</summary>
        public static string Refusal(GameObject go)
        {
            if (go.GetComponent<Terrain>() != null) return "the terrain";
            if (go.transform.parent == null && go.name == ObjectPalette.GameRoot) return "the GAME root";
            if (go.transform.parent != null && go.transform.parent.parent == null && go.transform.parent.name == ObjectPalette.GameRoot
                && (go.name.StartsWith("Parent_", StringComparison.Ordinal) || go.name == "PlotParent"))
                return "a GAME container";
            if (go.GetComponentInParent<EncounterLayerParent>(true) != null) return "an encounter layer object";
            if (PrefabUtility.IsPartOfPrefabInstance(go) && !PrefabUtility.IsOutermostPrefabInstanceRoot(go)) return "a part of a placed object (select the whole object)";
            return null;
        }

        /// <summary>The GAME container an object stands in (the child of GAME above it), or null.</summary>
        public static string ContainerOf(Transform t)
        {
            for (var p = t.parent; p != null; p = p.parent)
                if (p.parent != null && p.parent.parent == null && p.parent.name == ObjectPalette.GameRoot) return p.name;
            return null;
        }

        /// <summary>Saves the objects as a group and returns its path. Objects inside another selected object count once.</summary>
        public static string Save(string name, IEnumerable<GameObject> selection, bool overwrite = false)
        {
            if (string.IsNullOrWhiteSpace(name) || name.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0)
                throw new ArgumentException($"Group name [{name}] must be a file name.");
            name = name.Trim();
            var picked = selection.Where(g => g != null && g.scene.IsValid()).Distinct().ToList();
            var refused = picked.Select(g => (g, why: Refusal(g))).Where(x => x.why != null).ToList();
            if (refused.Count > 0)
                throw new ArgumentException("Not grouped: " + string.Join("; ", refused.Take(5).Select(x => $"{x.g.name} is {x.why}")) + (refused.Count > 5 ? $"; and {refused.Count - 5} more" : "") + ".");
            var objects = picked.Where(g => !picked.Any(o => o != g && g.transform.IsChildOf(o.transform))).ToList();
            if (objects.Count == 0) throw new ArgumentException("Select the objects to group in the Scene view or the Hierarchy first.");
            var path = PathOf(name);
            if (!overwrite && AssetDatabase.LoadAssetAtPath<GameObject>(path) != null)
                throw new InvalidOperationException($"A group named {name} exists: delete it in {Root}, or choose another name.");

            var pivot = Pivot(objects);
            var preview = EditorSceneManager.NewPreviewScene();
            try
            {
                var root = new GameObject(name);
                SceneManager.MoveGameObjectToScene(root, preview);
                var holders = new Dictionary<string, Transform>();
                foreach (var src in objects)
                {
                    var c = ContainerOf(src.transform) ?? NoContainer;
                    if (!holders.TryGetValue(c, out var holder))
                    {
                        holder = new GameObject(c).transform;
                        holder.SetParent(root.transform, false);
                        holders[c] = holder;
                    }
                    var copy = Copy(src, holder);
                    copy.transform.SetPositionAndRotation(src.transform.position - pivot, src.transform.rotation);
                    copy.transform.localScale = src.transform.lossyScale;
                    if (PrefabUtility.IsPartOfPrefabInstance(copy)) PrefabUtility.RecordPrefabInstancePropertyModifications(copy.transform);
                }
                Folder(Root);
                var saved = PrefabUtility.SaveAsPrefabAsset(root, path, out bool ok);
                if (!ok || saved == null) throw new IOException($"Unity could not save {path}.");
                return path;
            }
            finally { EditorSceneManager.ClosePreviewScene(preview); }
        }

        // A library prefab instance stays an instance, with its property overrides; anything else is a plain copy.
        static GameObject Copy(GameObject src, Transform parent)
        {
            if (PrefabUtility.IsOutermostPrefabInstanceRoot(src)
                && PrefabUtility.GetAddedComponents(src).Count == 0 && PrefabUtility.GetRemovedComponents(src).Count == 0
                && PrefabUtility.GetAddedGameObjects(src).Count == 0)
            {
                var asset = PrefabUtility.GetCorrespondingObjectFromSource(src);
                if (asset != null)
                {
                    var copy = (GameObject)PrefabUtility.InstantiatePrefab(asset, parent);
                    var mods = PrefabUtility.GetPropertyModifications(src);
                    if (mods != null) PrefabUtility.SetPropertyModifications(copy, mods);
                    copy.name = src.name;
                    return copy;
                }
            }
            var plain = UnityEngine.Object.Instantiate(src, parent);
            plain.name = src.name;
            return plain;
        }

        // The middle of the objects' positions, at the ground below it (the terrain; without one, the lowest object).
        static Vector3 Pivot(List<GameObject> objects)
        {
            var b = new Bounds(objects[0].transform.position, Vector3.zero);
            foreach (var o in objects) b.Encapsulate(o.transform.position);
            var p = new Vector3(b.center.x, b.min.y, b.center.z);
            var t = Terrain.activeTerrain;
            if (t != null) p.y = t.SampleHeight(p) + t.transform.position.y;
            return p;
        }

        static void Folder(string path)
        {
            var parts = path.Split('/');
            for (int i = 1; i < parts.Length; i++)
            {
                var parent = string.Join("/", parts.Take(i));
                if (!AssetDatabase.IsValidFolder(parent + "/" + parts[i])) AssetDatabase.CreateFolder(parent, parts[i]);
            }
        }

        /// <summary>Within an open Undo group: unpacks a placed group and moves each object into its container of the map.</summary>
        public static void Unpack(GameObject placed, Func<string, Transform> container)
        {
            PrefabUtility.UnpackPrefabInstance(placed, PrefabUnpackMode.OutermostRoot, InteractionMode.UserAction);
            foreach (var holder in placed.transform.Cast<Transform>().ToList())
            {
                var target = container(holder.name == NoContainer ? null : holder.name);
                foreach (var child in holder.Cast<Transform>().ToList())
                    Undo.SetTransformParent(child, target, "Place group");
            }
            Undo.DestroyObjectImmediate(placed);
        }
    }
}
