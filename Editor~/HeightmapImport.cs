// UCU Map Kit: Import Heightmap. Menu UCU Map Kit/Import Heightmap…. Puts a heightmap file (HeightmapFile.cs: 16-bit PNG or
// RAW) on the open map's terrain, stretched over the whole terrain, in one Undo step. The author says how many metres the
// file's range spans (black to white) and where its black sits; the file alone cannot say either. New Map from Template uses
// the same code for its Heightmap ground.
// Objects, spawns and markers keep their heights: import before placing them, or move them onto the new ground afterwards.
using System;
using System.IO;
using UnityEditor;
using UnityEngine;

namespace UCU.MapKit
{
    public static class HeightmapImport
    {
        public const string UndoName = "Import Heightmap";
        /// <summary>The template's flat ground (TemplateGenerator.GroundHeight): the default for the file's black.</summary>
        public const float DefaultBottom = 190f;
        public const float DefaultSpan = 100f;

        /// <summary>Heights for a TerrainData, 0..1 of its size.y: bottom + value x span metres, resampled to its grid.</summary>
        public static float[,] Heights(HeightmapFile file, int resolution, float rangeMetres, float bottom, float span, bool topIsNorth)
        {
            Check(file, rangeMetres, bottom, span);
            var v = file.Resample(resolution, topIsNorth);
            for (int z = 0; z < resolution; z++)
                for (int x = 0; x < resolution; x++)
                    v[z, x] = (bottom + v[z, x] * span) / rangeMetres;
            return v;
        }

        public static void Check(HeightmapFile file, float rangeMetres, float bottom, float span)
        {
            if (span <= 0f) throw new ArgumentException("The heightmap must span more than 0 m.");
            if (bottom < 0f) throw new ArgumentException($"The heightmap's black at {bottom} m would be below the terrain's floor (0 m).");
            float top = bottom + file.Max * span;
            if (top > rangeMetres)
                throw new ArgumentException($"The heightmap's highest point would be at {top:F0} m, above the terrain's {rangeMetres:F0} m ceiling: lower its black or its span.");
        }

        /// <summary>One Undo step: the file on the terrain.</summary>
        public static void Apply(Terrain terrain, HeightmapFile file, float bottom, float span, bool topIsNorth)
        {
            var data = terrain.terrainData;
            var heights = Heights(file, data.heightmapResolution, data.size.y, bottom, span, topIsNorth);
            Undo.RegisterCompleteObjectUndo(data, UndoName);
            data.SetHeights(0, 0, heights);
            EditorUtility.SetDirty(data);
        }

        [MenuItem("UCU Map Kit/Import Heightmap…")]
        static void Open() => EditorWindow.GetWindow<HeightmapImportWindow>(true, UndoName);
    }

    class HeightmapImportWindow : EditorWindow
    {
        [SerializeField] string file = "";
        [SerializeField] float bottom = HeightmapImport.DefaultBottom, span = HeightmapImport.DefaultSpan;
        [SerializeField] bool topIsNorth = true, bigEndian;
        HeightmapFile read;
        string readPath, error;
        bool readBigEndian;

        void OnEnable() => minSize = new Vector2(460f, 250f);

        void OnGUI()
        {
            EditorGUIUtility.labelWidth = 170f;
            var terrain = Terrain.activeTerrain;
            EditorGUILayout.LabelField("A 16-bit greyscale PNG, or a 16-bit RAW (.raw, .r16) with no header. It covers the whole terrain; " +
                "black is its lowest point and white its highest.", EditorStyles.wordWrappedMiniLabel);
            using (new EditorGUILayout.HorizontalScope())
            {
                file = EditorGUILayout.TextField("Heightmap file", file);
                if (GUILayout.Button("Browse…", GUILayout.Width(70)))
                {
                    var picked = EditorUtility.OpenFilePanelWithFilters("Heightmap", string.IsNullOrEmpty(file) ? "" : Path.GetDirectoryName(file), new[] { "Heightmaps", "png,raw,r16" });
                    if (!string.IsNullOrEmpty(picked)) { file = picked; GUI.FocusControl(null); }
                }
            }
            if (Path.GetExtension(file ?? "").ToLowerInvariant() != ".png")
                bigEndian = EditorGUILayout.Toggle(new GUIContent("Big-endian (Mac)", "RAW byte order. Unity, World Machine and Gaea write little-endian (\"Windows\") by default."), bigEndian);
            ReadFile();
            if (error != null) EditorGUILayout.HelpBox(error, MessageType.Error);
            else if (read != null) EditorGUILayout.LabelField(" ", $"{read.format}, {read.width} x {read.height}; values {read.Min:P0} to {read.Max:P0} of the range", EditorStyles.miniLabel);

            span = EditorGUILayout.FloatField(new GUIContent("Black to white (m)", "How many metres the file's full range spans: what the program that made it called its height or vertical scale."), span);
            bottom = EditorGUILayout.FloatField(new GUIContent("Black at (m)", $"The height of the file's black above the terrain's floor. The template's flat ground is at {HeightmapImport.DefaultBottom} m, and retail maps dig about 100 m below their typical ground."), bottom);
            topIsNorth = EditorGUILayout.Toggle(new GUIContent("Top of the image is north", "On: the image's top edge is the terrain's +Z edge, as a map seen from above. Off: its first row is the -Z edge."), topIsNorth);

            if (terrain == null) { EditorGUILayout.HelpBox("Open a map: the scene has no active terrain.", MessageType.Info); return; }
            var data = terrain.terrainData;
            if (read != null)
            {
                float low = bottom + read.Min * span, high = bottom + read.Max * span;
                EditorGUILayout.LabelField(" ", $"The ground will run from {low:F1} m to {high:F1} m of the terrain's {data.size.y:F0} m; {data.size.x:F0} x {data.size.z:F0} m across, " +
                    $"{data.heightmapResolution} samples a side ({data.size.x / (data.heightmapResolution - 1):F1} m apart).", EditorStyles.wordWrappedMiniLabel);
            }
            EditorGUILayout.HelpBox("Objects, spawns and markers keep their heights. Import before placing them, or move them onto the new ground afterwards. Undo restores the terrain.", MessageType.None);
            using (new EditorGUI.DisabledScope(read == null))
                if (GUILayout.Button("Import onto " + terrain.name))
                {
                    try
                    {
                        HeightmapImport.Apply(terrain, read, bottom, span, topIsNorth);
                        Debug.Log($"UCU Map Kit: imported {file} onto {terrain.name}: black at {bottom} m, white at {bottom + span} m.");
                    }
                    catch (ArgumentException e) { EditorUtility.DisplayDialog(HeightmapImport.UndoName, e.Message, "OK"); }
                }
        }

        void ReadFile()
        {
            if (file == readPath && bigEndian == readBigEndian) return;
            readPath = file; readBigEndian = bigEndian; read = null; error = null;
            if (string.IsNullOrWhiteSpace(file)) return;
            try { read = HeightmapFile.Read(file, bigEndian); }
            catch (Exception e) when (e is ArgumentException || e is IOException || e is InvalidDataException || e is UnauthorizedAccessException) { error = e.Message; }
        }
    }
}
