// UCU Map Kit: the preview's window. Mood dropdown from the map's supported moods; pose fields that take a pasted
// LoadProbe "CAMPTS ... pose ..." line; Open, Close, and a PNG capture of the preview camera.
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using BattleTech;
using Newtonsoft.Json;
using Newtonsoft.Json.Linq;
using UnityEditor;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    public class PreviewWindow : EditorWindow
    {
        string[] moods = new string[0];
        int moodIndex;
        PreviewPose pose;
        string pasted = "";
        string reconContractId = "";
        float reconZoom = 3f;
        bool reconNightVision = true;
        string status = "";

        void OnEnable()
        {
            minSize = new Vector2(420, 260);
            Refresh();
            pose = PreviewRig.DefaultPose();
        }

        void Refresh()
        {
            try { moods = PreviewRig.SupportedMoods(); status = moods.Length == 0 ? "No supported moods: the terrain needs a TerrainGenerator with a biome." : ""; }
            catch (Exception e) { moods = new string[0]; status = e.Message; }
            moodIndex = Mathf.Clamp(moodIndex, 0, Math.Max(0, moods.Length - 1));
        }

        void OnGUI()
        {
            EditorGUIUtility.labelWidth = 120;
            using (new EditorGUILayout.HorizontalScope())
            {
                var next = EditorGUILayout.Popup("Mood", moodIndex, moods);
                if (GUILayout.Button("Reload", GUILayout.Width(60))) Refresh();
                if (next != moodIndex && moods.Length > 0)
                {
                    moodIndex = next;
                    Try(() => PreviewRig.SetMood(moods[moodIndex]));
                }
            }

            EditorGUILayout.Space();
            EditorGUI.BeginChangeCheck();
            pose.position = EditorGUILayout.Vector3Field("Position", pose.position);
            pose.euler = EditorGUILayout.Vector3Field("Euler", pose.euler);
            pose.fov = EditorGUILayout.FloatField("FOV", pose.fov);
            if (EditorGUI.EndChangeCheck()) PreviewRig.SetPose(pose);
            using (new EditorGUILayout.HorizontalScope())
            {
                pasted = EditorGUILayout.TextField("CAMPTS pose", pasted);
                if (GUILayout.Button("Apply", GUILayout.Width(60)))
                {
                    if (PreviewPose.TryParse(pasted, out var p)) { pose = p; PreviewRig.SetPose(pose); status = ""; }
                    else status = "Not a CAMPTS pose line: it needs pos=(x,y,z) euler=(p,y,r) fov=f.";
                }
            }

            EditorGUILayout.Space();
            using (new EditorGUILayout.HorizontalScope())
            {
                GUI.enabled = moods.Length > 0;
                if (GUILayout.Button(PreviewRig.IsOpen ? "Reopen" : "Open")) Try(() => PreviewRig.Open(moods[moodIndex], pose));
                GUI.enabled = PreviewRig.IsOpen;
                if (GUILayout.Button("Close")) PreviewRig.Close();
                if (GUILayout.Button("Save PNG…"))
                {
                    var path = EditorUtility.SaveFilePanel("Save preview", "", "preview.png", "png");
                    if (!string.IsNullOrEmpty(path)) Try(() => Capture(path, 1920, 1080));
                }
                GUI.enabled = true;
            }
            EditorGUILayout.Space();
            reconContractId = EditorGUILayout.TextField("Recon Contract ID", reconContractId);
            using (new EditorGUILayout.HorizontalScope())
            {
                reconZoom = EditorGUILayout.FloatField("Recon Zoom", reconZoom);
                reconNightVision = EditorGUILayout.ToggleLeft("NV", reconNightVision, GUILayout.Width(42f));
                if (GUILayout.Button("Export Recon…", GUILayout.Width(108f)))
                {
                    string cid = string.IsNullOrWhiteSpace(reconContractId) ? SceneManager.GetActiveScene().name : reconContractId.Trim();
                    var path = EditorUtility.SaveFilePanel("Export Recon Config", "", cid + "_recon.json", "json");
                    if (!string.IsNullOrEmpty(path))
                    {
                        Try(() =>
                        {
                            var json = BuildReconConfigJson(cid, pose, SceneManager.GetActiveScene(), reconZoom, reconNightVision);
                            File.WriteAllText(path, json);
                            status = $"Wrote recon config to {path}";
                            statusIsError = false;
                        });
                    }
                }
            }
            if (PreviewRig.IsOpen) EditorGUILayout.LabelField("Lighting", PreviewRig.LightingPath, EditorStyles.wordWrappedLabel);
            if (!string.IsNullOrEmpty(status)) EditorGUILayout.HelpBox(status, statusIsError ? MessageType.Warning : MessageType.Info);
            EditorGUILayout.HelpBox("The preview camera renders to the Game view through UCU's URP pipeline, lit by the mood at runtime " +
                "as the game lights it (nothing is baked). Not shown: HBS vegetation, the game's combat terrain (TerrainTextures, so " +
                "no retail baked terrain radiance: the terrain takes the mood's sky ambient), weather effects, UI.", MessageType.Info);
        }

        bool statusIsError;

        void Try(Action a)
        {
            status = "";
            statusIsError = false;
            try { a(); }
            catch (Exception e) { status = e.Message; statusIsError = true; Debug.LogException(e); }
        }

        /// <summary>Builds a UCU/mod recon-optics JSON config from a PreviewPose and scene objectives/zones/props.</summary>
        public static string BuildReconConfigJson(string contractId, PreviewPose pose, Scene scene, float zoomFactor = 3f, bool nightVision = true, bool allowVehiclePerspective = false)
        {
            var callouts = new JArray();
            var seenCallouts = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            var emittedObjects = new HashSet<GameObject>();
            var terrain = Terrain.activeTerrain;
            float SampleY(float x, float z, float fallbackY) =>
                terrain != null ? terrain.SampleHeight(new Vector3(x, 0f, z)) + terrain.transform.position.y + 3f : fallbackY;
            void AddCallout(string label, float x, float y, float z, string category)
            {
                string upper = label.ToUpperInvariant();
                string key = $"{upper}|{Math.Round(x, 0)}|{Math.Round(z, 0)}";
                if (!seenCallouts.Add(key)) return;
                callouts.Add(new JObject
                {
                    ["label"] = upper,
                    ["worldPosition"] = new JArray(Math.Round(x, 1), Math.Round(y, 1), Math.Round(z, 1)),
                    ["category"] = category,
                });
            }

            // Include objective buildings (generators, relays, etc.)
            foreach (var o in UnityEngine.Object.FindObjectsByType<ObstructionGameLogic>(FindObjectsInactive.Exclude)
                .Where(c => c != null && c.isObjectiveTarget && c.gameObject.scene == scene)
                .OrderBy(c => c.name, StringComparer.Ordinal))
            {
                emittedObjects.Add(o.gameObject);
                var p = o.transform.position;
                string label = string.IsNullOrWhiteSpace(o.overrideBuildingName) ? o.name : o.overrideBuildingName;
                AddCallout(label, p.x, SampleY(p.x, p.z, p.y + 3f), p.z, "infrastructure");
            }

            // Include RuntimePrefabProp markers (skip any GameObject already added as an objective building)
            foreach (var prop in UnityEngine.Object.FindObjectsByType<RuntimePrefabProp>(FindObjectsInactive.Exclude)
                .Where(c => c != null && c.gameObject.scene == scene && !emittedObjects.Contains(c.gameObject))
                .OrderBy(c => c.name, StringComparer.Ordinal))
            {
                var p = prop.transform.position;
                AddCallout(prop.name.Replace('_', ' '), p.x, SampleY(p.x, p.z, p.y + 3f), p.z, "objective");
            }

            // Include zones from saved mission layouts beside the scene (deduplicated by zone id)
            var seenZoneIds = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var file in MissionLayouts.Files(scene))
            {
                try
                {
                    var layout = MissionLayouts.Read(file);
                    foreach (var z in layout.Zones)
                    {
                        if (!seenZoneIds.Add(z.Id)) continue;
                        string cat = z.Id.IndexOf("extract", StringComparison.OrdinalIgnoreCase) >= 0 || z.Id.IndexOf("exit", StringComparison.OrdinalIgnoreCase) >= 0 ? "extract" : "objective";
                        AddCallout(z.Id.Replace('_', ' '), z.Position.x, SampleY(z.Position.x, z.Position.z, 0f), z.Position.z, cat);
                    }
                }
                catch (Exception) { }
            }

            float pitch = Mathf.DeltaAngle(0f, pose.euler.x);
            var doc = new JObject
            {
                ["contractId"] = contractId,
                ["vantagePosition"] = new JArray(Math.Round(pose.position.x, 1), Math.Round(pose.position.y, 1), Math.Round(pose.position.z, 1)),
                ["initialYaw"] = Math.Round(pose.euler.y, 1),
                ["initialPitch"] = Math.Round(pitch, 1),
                ["baseFov"] = Math.Round(pose.fov > 1f ? pose.fov : 56f, 1),
                ["zoomFactor"] = Math.Round(Mathf.Clamp(zoomFactor, 1f, 8f), 1),
                ["allowVehiclePerspective"] = allowVehiclePerspective,
                ["startZoomed"] = true,
                ["nightVision"] = nightVision,
                ["callouts"] = callouts,
            };
            return doc.ToString(Formatting.Indented) + "\n";
        }

        /// <summary>Renders the preview camera into a width x height sRGB target and writes it as a PNG (a check copy; the Game view is the preview).</summary>
        public static void Capture(string path, int width, int height)
        {
            var cam = PreviewRig.Camera ?? throw new InvalidOperationException("The preview is not open.");
            // URP gives its scene colour the format of the camera's target: an 8-bit target clips the scene at 1 before the final
            // composite applies the mood's exposure (flat sunlit snow). So render to half floats, then copy to the sRGB target.
            var hdr = RenderTexture.GetTemporary(width, height, 24, RenderTextureFormat.ARGBHalf, RenderTextureReadWrite.Linear);
            var rt = RenderTexture.GetTemporary(width, height, 0, RenderTextureFormat.ARGB32, RenderTextureReadWrite.sRGB);
            var before = cam.targetTexture;
            var active = RenderTexture.active;
            try
            {
                cam.targetTexture = hdr;
                // The Game view renders this camera at its own size between captures; re-enabling the camera clears its
                // previous-frame history, as a still frame should be (map-kit-preview-20261120).
                cam.enabled = false;
                cam.enabled = true;
                cam.Render();
                Graphics.Blit(hdr, rt);
                RenderTexture.active = rt;
                var tex = new Texture2D(width, height, TextureFormat.RGB24, false);
                tex.ReadPixels(new Rect(0, 0, width, height), 0, 0);
                tex.Apply();
                File.WriteAllBytes(path, tex.EncodeToPNG());
                DestroyImmediate(tex);
            }
            finally
            {
                cam.targetTexture = before;
                RenderTexture.active = active;
                RenderTexture.ReleaseTemporary(rt);
                RenderTexture.ReleaseTemporary(hdr);
            }
        }
    }
}
