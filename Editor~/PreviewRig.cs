// UCU Map Kit: Game-view preview. Runs the game's own render setup on the open map, as UCU's Unity 7 (URP) player runs it:
// the player's camera (Resources/Internal/GameCamera) with HBS's camera components, the map's own MoodController and
// TerrainMaterialSetup. Call list: .hermes/reports/map-kit-p1-20261120/setup-calls.md §4.2 (steps 1, 3, 4, 5, 8, 10-12, 15);
// steps 13 (HBS vegetation) and 14 (TerrainTextures) are not run in edit mode.
// Under URP the built-in camera events HBS's components use (OnPreCull, OnPreRender, OnRenderImage) are never raised. The player
// drives them from UCU's own code, compiled into the game (and into this project's decompile): BTUrpCameraBridge hooks
// RenderPipelineManager (exposure, bloom, colour grading, sky globals through SkyScattering.ApplyUrpGlobals, the renderer per
// camera), BTUrpLightBridge sets the sun's URP intensity, colour and cloud cookie from the mood and keeps the ambient scale the
// shaders expect, the renderer features in the URP asset do the lighting, fog and final composite, and BTUrpScgiHelper sets Surface
// Cache GI per map (off on terrain maps). BTUrpQualityBridge is left out: it writes the player's quality settings into the
// project's URP asset. Those hooks subscribe at Play start only, so the preview subscribes the same
// methods while it is open and takes them off again on Close. The mood is the game's MoodController.ApplyMood, which under
// URP refreshes the sky ambient (DynamicGI.UpdateEnvironment from the mood skybox) and re-renders the reflection probe there
// and then (UCU patch 903). Nothing is baked (map-kit-u7 D1).
// Nothing the rig adds is saved: every object it creates is HideFlags.DontSave and is destroyed on Close, on a scene
// change and before a domain reload. HBS's mood code also writes the open scene in memory without dirtying it (sun,
// probe and weather objects under the MoodController, its current mood, terrain distances, RenderSettings), so the
// preview opens only on a saved scene with no unsaved edits, and Close reopens that scene from disk. EditorJsonUtility
// is not a safe snapshot (on 6000.6 it wrote every object reference as instanceID 0, so a write-back nulled them).
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Text.RegularExpressions;
using BattleTech.Data;
using BattleTech.Rendering;
using BattleTech.Rendering.Mood;
using HBS.Collections;
using UnityEditor;
using UnityEditor.SceneManagement;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.SceneManagement;

namespace UCU.MapKit
{
    [Serializable]
    public struct PreviewPose
    {
        public Vector3 position;
        public Vector3 euler;
        public float fov;

        // Reads a LoadProbe "CAMPTS <tag> pose pos=(x,y,z) euler=(p,y,r) ... fov=f" line (tools/build-probe/LoadProbe/CamPoints.cs).
        public static bool TryParse(string line, out PreviewPose pose)
        {
            pose = default;
            var pos = Regex.Match(line ?? "", @"pos=\(([^)]*)\)");
            var eul = Regex.Match(line ?? "", @"euler=\(([^)]*)\)");
            var fov = Regex.Match(line ?? "", @"fov=([-\d.]+)");
            if (!pos.Success || !eul.Success || !fov.Success) return false;
            pose = new PreviewPose { position = V3(pos.Groups[1].Value), euler = V3(eul.Groups[1].Value), fov = float.Parse(fov.Groups[1].Value, CultureInfo.InvariantCulture) };
            return true;
        }

        static Vector3 V3(string s)
        {
            var p = s.Split(',').Select(x => float.Parse(x.Trim(), CultureInfo.InvariantCulture)).ToArray();
            return new Vector3(p[0], p[1], p[2]);
        }
    }

    [InitializeOnLoad]
    public static class PreviewRig
    {
        const string CameraPrefab = "Internal/GameCamera";
        const string RigName = "UCU Map Kit Preview (not saved)";
        // Camera-prefab components that are input, audio, screenshots or HBS vegetation (§4.2 step 13): off in the preview.
        static readonly HashSet<string> Disabled = new HashSet<string> { "CameraControl", "DebugFlyCameraControl", "PhysicsRaycaster", "CameraShake", "AkAudioListener", "BTScreenShot", "RenderTrees" };

        static GameObject rig;
        static Camera camera;
        static string scenePath;
        static bool reopening;
        const string PendingReopen = "UCU.MapKit.Preview.ReopenScene";

        public static bool IsOpen => rig != null;
        public static Camera Camera => camera;
        /// <summary>What lights the preview: the pipeline, the mood, and Surface Cache GI as the game set it for this map.</summary>
        public static string LightingPath { get; private set; }

        // The player's URP hooks, subscribed only while the preview is open.
        static readonly Type Bridge = typeof(UCU.URP.BTUrpCameraBridge);
        static readonly Type Lights = typeof(UCU.URP.BTUrpLightBridge);
        const BindingFlags PrivStatic = BindingFlags.Static | BindingFlags.NonPublic;
        static bool hooked;
        // The Editor's ambient scale before BTUrpLightBridge changed it (it is global, so the Scene view uses it too). Noted at the
        // first render, just before the bridge's handler: URP sets its own value only when the pipeline is created.
        static bool? divideByPiBefore;
        static void NoteAmbientScale(ScriptableRenderContext context, List<Camera> cameras) => divideByPiBefore ??= SupportedRenderingFeatures.active.divideBakedOutputByPI;
        // Surface Cache GI's feature state before the preview set it for the map (restored on Close; the URP asset is shared).
        static readonly Dictionary<UnityEngine.Rendering.Universal.ScriptableRendererFeature, bool> scgiBefore = new Dictionary<UnityEngine.Rendering.Universal.ScriptableRendererFeature, bool>();

        static PreviewRig()
        {
            // A domain reload drops the managed references but not DontSave objects: remove any left from before it.
            foreach (var go in Resources.FindObjectsOfTypeAll<GameObject>().Where(g => g.name == RigName && g.hideFlags.HasFlag(HideFlags.DontSave)))
                UnityEngine.Object.DestroyImmediate(go);
            // A domain reload or entering Play cannot reopen a scene there and then: the reopen waits for edit mode.
            AssemblyReloadEvents.beforeAssemblyReload += () => Close(defer: true);
            EditorApplication.playModeStateChanged += s =>
            {
                if (s == PlayModeStateChange.ExitingEditMode) Close(defer: true);
                else if (s == PlayModeStateChange.EnteredEditMode) NextTick.Run(ReopenPending); // not delayCall: see NextTick.cs
            };
            // The scene is going away: nothing of it is kept, so there is nothing to reopen.
            EditorSceneManager.sceneClosing += (s, removing) => { if (!reopening) Close(reopen: false); };
            EditorSceneManager.activeSceneChangedInEditMode += (a, b) => { if (!reopening) Close(); };
            if (!EditorApplication.isPlayingOrWillChangePlaymode) NextTick.Run(ReopenPending);
            // The player's per-map Surface Cache GI rule (BTUrpScgiHelper.SyncScgiForActiveScene, which the player runs at every scene
            // load) for the Scene view too: off on a terrain map. Left on, its surface-cache world takes in BTDecal's index-less
            // "Decal Mesh" and the Scene view's first render of the map logs a Render Graph error. Applied before the first render of
            // each newly active scene, as the player's own beginContextRendering handler does (sceneOpened misses the scene the Editor
            // restores at startup); in Play the player's handlers do it.
            RenderPipelineManager.beginContextRendering += (context, cameras) =>
            {
                if (EditorApplication.isPlayingOrWillChangePlaymode) { scgiScene = default; return; }
                var active = SceneManager.GetActiveScene();
                if (active == scgiScene) return;
                scgiScene = active;
                UCU.URP.BTUrpScgiHelper.SyncScgiForActiveScene();
            };
        }

        static Scene scgiScene;

        [MenuItem("UCU Map Kit/Preview/Open Game-View Preview")]
        static void OpenMenu() => EditorWindow.GetWindow<PreviewWindow>(false, "Map Preview");

        [MenuItem("UCU Map Kit/Preview/Close Preview")]
        static void CloseMenu() => Close();

        /// <summary>Supported moods of the open map's biome, from the MetadataDatabase (Mood rows for the biome's required tags).</summary>
        public static string[] SupportedMoods()
        {
            var generator = Terrain.activeTerrain ? Terrain.activeTerrain.GetComponent<TerrainGenerator>() : null;
            if (generator == null || generator.biome == null) return new string[0];
            return MetadataDatabase.Instance.GetSupportedMoodsForBiome(generator.biome.biomeSkin, new TagSet()).Select(m => m.Name).OrderBy(n => n, StringComparer.Ordinal).ToArray();
        }

        public static void Open(string moodName, PreviewPose pose)
        {
            Close();
            var scene = EditorSceneManager.GetActiveScene();
            if (EditorSceneManager.sceneCount != 1 || string.IsNullOrEmpty(scene.path) || scene.isDirty)
                throw new InvalidOperationException("Save the scene, with no other scene open, before opening the preview: Close reopens it from disk.");
            var terrain = Terrain.activeTerrain ?? throw new InvalidOperationException("The open scene has no active terrain.");
            var generator = terrain.GetComponent<TerrainGenerator>();
            // §4.2 step 1: TerrainMaterialSetup.OnEnable dereferences the biome (TerrainMaterialSetup.cs:861). Assigning it would
            // change the scene, so the preview refuses instead.
            if (generator == null || generator.biome == null)
                throw new InvalidOperationException("The terrain needs a TerrainGenerator with a biome.");
            var mood = UnityEngine.Object.FindAnyObjectByType<MoodController>()
                ?? throw new InvalidOperationException("The map has no MoodController (§4.2 step 9 creates one, which would change the scene).");
            var prefab = Resources.Load<GameObject>(CameraPrefab) ?? throw new InvalidOperationException($"Resources/{CameraPrefab} is not in this project.");
            if (!(UnityEngine.Rendering.GraphicsSettings.currentRenderPipeline is UnityEngine.Rendering.Universal.UniversalRenderPipelineAsset))
                throw new InvalidOperationException("The project renders with no URP pipeline asset; the preview needs UCU_URP_Asset on Graphics and Quality (kit setup).");

            scenePath = scene.path;

            // §4.2 step 3: re-push HBS's terrain material and globals (no GI update).
            terrain.GetComponent<TerrainMaterialSetup>()?.UpdateMaterial(false);

            // §4.2 step 4: the player's camera, built under an inactive holder so nothing enables before it is set up.
            rig = EditorUtility.CreateGameObjectWithHideFlags(RigName, HideFlags.DontSave);
            rig.SetActive(false);
            var cam = UnityEngine.Object.Instantiate(prefab, rig.transform);
            foreach (var t in rig.GetComponentsInChildren<Transform>(true))
            {
                t.gameObject.hideFlags = HideFlags.DontSave;
                foreach (var c in t.GetComponents<Component>().Where(c => c != null)) c.hideFlags = HideFlags.DontSave;
            }
            foreach (var b in cam.GetComponentsInChildren<Behaviour>(true).Where(b => Disabled.Contains(b.GetType().Name)))
                b.enabled = false;
            camera = cam.GetComponentsInChildren<Camera>(true).First(c => c.CompareTag("MainCamera"));

            // §4.2 step 6 (the compute shaders the built-in path took from the DataManager) has no URP counterpart here: the
            // clustered-lights and volumetric-fog renderer features carry their own compute shaders in the URP renderer asset.
            SetPose(pose);
            rig.SetActive(true);
            Hook(true);
            // The game's per-map Surface Cache GI: off on a terrain map (BTUrpScgiHelper.TerrainScgi), on elsewhere, with the
            // decal meshes and terrain clip quads it must not see taken out of its rendering layers (in memory only).
            scgiBefore.Clear();
            foreach (var f in Resources.FindObjectsOfTypeAll<UnityEngine.Rendering.Universal.ScriptableRendererFeature>().Where(f => f != null && f.GetType().Name == "SurfaceCacheGIRendererFeature"))
                scgiBefore[f] = f.isActive;
            UCU.URP.BTUrpScgiHelper.SweepScene(scene);
            var scgi = UCU.URP.BTUrpScgiHelper.SyncScgiForActiveScene();
            UCU.URP.BTUrpCameraBridge.InvalidateMoodCache();
            // §4.2 steps 8 and 10: the map's own MoodController applies the mood to the camera stack.
            SetMood(moodName);
            LightingPath = $"URP ({UnityEngine.Rendering.GraphicsSettings.currentRenderPipeline.name}); Surface Cache GI {(scgi ? "on" : "off")}; terrain ambient: URP SampleSH of the mood's sky";
        }

        // Each bridge's Init is the player's [RuntimeInitializeOnLoadMethod]: it subscribes the bridge's RenderPipelineManager and
        // sceneLoaded handlers (each removed first, so it is safe to call twice). Close takes the same handlers off.
        static void Hook(bool on)
        {
            if (on == hooked) return;
            if (on)
            {
                divideByPiBefore = null;
                RenderPipelineManager.beginContextRendering += NoteAmbientScale;
                Bridge.GetMethod("Init", PrivStatic).Invoke(null, null);
                Lights.GetMethod("Init", PrivStatic).Invoke(null, null);
            }
            else
            {
                RenderPipelineManager.beginCameraRendering -= Handler<Action<ScriptableRenderContext, Camera>>(Bridge, "OnBeginCameraRendering");
                RenderPipelineManager.endCameraRendering -= Handler<Action<ScriptableRenderContext, Camera>>(Bridge, "OnEndCameraRendering");
                RenderPipelineManager.beginContextRendering -= Handler<Action<ScriptableRenderContext, List<Camera>>>(Bridge, "OnBeginContextRendering");
                RenderPipelineManager.endContextRendering -= Handler<Action<ScriptableRenderContext, List<Camera>>>(Bridge, "OnEndContextRendering");
                SceneManager.sceneLoaded -= Handler<UnityEngine.Events.UnityAction<Scene, LoadSceneMode>>(Bridge, "OnSceneLoaded");
                RenderPipelineManager.beginContextRendering -= Handler<Action<ScriptableRenderContext, List<Camera>>>(Lights, "OnBeginContext");
                SceneManager.sceneLoaded -= Handler<UnityEngine.Events.UnityAction<Scene, LoadSceneMode>>(Lights, "OnSceneLoaded");
                UCU.URP.BTUrpLightBridge.ResetLightCache();
                RenderPipelineManager.beginContextRendering -= NoteAmbientScale;
                if (divideByPiBefore.HasValue) SupportedRenderingFeatures.active.divideBakedOutputByPI = divideByPiBefore.Value;
            }
            hooked = on;
        }

        static T Handler<T>(Type bridge, string method) where T : Delegate =>
            (T)Delegate.CreateDelegate(typeof(T), bridge.GetMethod(method, PrivStatic) ?? throw new MissingMethodException(bridge.Name, method));

        public static void SetMood(string moodName)
        {
            if (!IsOpen) return;
            var mood = UnityEngine.Object.FindAnyObjectByType<MoodController>();
            // With a pipeline active, ApplyMood does the whole refresh at once in edit mode too (no Update countdown): sun, sky LUTs,
            // fog, post settings, then the URP tail of patch 903 (sky ambient with the sun disk off, reflection probe re-render). A
            // second RefreshGI here would redo the ambient with the sun disk in it, which the player never does.
            // The game finds a mood in Resources/Moods (SetMoodByName) or, for a kit map, in its mood bundle; the extraction keeps the
            // retail moods in Assets/MapKitRetailMoods instead (never a Resources folder), so a mood not in Resources is taken from
            // the project and given to the same ApplyMood SetMoodByName calls.
            var settings = Resources.Load<MoodSettings>("Moods/" + moodName) != null ? null
                : FindMood(moodName) ?? throw new InvalidOperationException($"Mood [{moodName}] is neither in Resources/Moods nor a mood asset in this project (extract a retail map of its biome).");
            void Apply()
            {
                if (settings == null) { mood.SetMoodByName(moodName); return; }
                mood.currentMood = settings;
                settings.CheckVersion();
                mood.ApplyMood(refreshSky: true, refreshMusic: false);
            }
            // ApplyMood's DynamicGI.UpdateEnvironment reads BT-Sky as the camera hooks last set it up, which happens only when a camera
            // renders: applied once, the ambient came from the previous sky (the first preview of an Editor session: one that never
            // rendered, SH all 0; a mood switch: the previous mood's). So: apply, render the preview camera once with the new mood,
            // apply again (mapkit-urp P2 X7-X9).
            Apply();
            var warm = RenderTexture.GetTemporary(64, 64, 24);
            var target = camera.targetTexture;
            camera.targetTexture = warm;
            camera.Render();
            camera.targetTexture = target;
            RenderTexture.ReleaseTemporary(warm);
            Apply();
            if (mood.currentMood == null || mood.currentMood.name != moodName)
                throw new InvalidOperationException($"Mood [{moodName}] did not apply.");
            SceneView.RepaintAll();
        }

        /// <summary>A MoodSettings asset of this name in the project: the retail moods' folder first, then anywhere.</summary>
        static MoodSettings FindMood(string name) => AssetDatabase.FindAssets($"{name} t:MoodSettings")
            .Select(AssetDatabase.GUIDToAssetPath).Where(p => Path.GetFileNameWithoutExtension(p) == name)
            .OrderBy(p => p.StartsWith(Moods.RetailFolder + "/") ? 0 : 1).Select(AssetDatabase.LoadAssetAtPath<MoodSettings>).FirstOrDefault(m => m != null);

        public static void SetPose(PreviewPose pose)
        {
            if (camera == null) return;
            camera.transform.SetPositionAndRotation(pose.position, Quaternion.Euler(pose.euler));
            if (pose.fov > 0f) camera.fieldOfView = pose.fov;
        }

        /// <summary>A pose looking at the open map's terrain centre from above, for a first look.</summary>
        public static PreviewPose DefaultPose()
        {
            var t = Terrain.activeTerrain;
            var c = t ? t.transform.position + t.terrainData.size / 2f : Vector3.zero;
            return new PreviewPose { position = new Vector3(c.x, (t ? t.SampleHeight(c) : 0f) + 400f, c.z - 400f), euler = new Vector3(45f, 0f, 0f), fov = 35f };
        }

        public static void Close() => Close(reopen: true);

        static void Close(bool reopen = true, bool defer = false)
        {
            Hook(false);
            foreach (var kv in scgiBefore) if (kv.Key != null && kv.Key.isActive != kv.Value) kv.Key.SetActive(kv.Value);
            scgiBefore.Clear();
            if (rig != null) UnityEngine.Object.DestroyImmediate(rig);
            rig = null;
            camera = null;
            var path = scenePath;
            scenePath = null;
            if (path == null || !reopen) return;
            if (defer) SessionState.SetString(PendingReopen, path);
            else Reopen(path);
        }

        static void ReopenPending()
        {
            var path = SessionState.GetString(PendingReopen, "");
            SessionState.EraseString(PendingReopen);
            if (path != "") Reopen(path);
        }

        // Discards what HBS wrote to the scene in memory. A scene that was edited meanwhile is left alone, with a warning.
        static void Reopen(string path)
        {
            var scene = EditorSceneManager.GetSceneByPath(path);
            if (!scene.IsValid() || !scene.isLoaded) return;
            if (scene.isDirty)
            {
                Debug.LogWarning($"UCU Map Kit preview: {path} was edited while the preview was open; it was not reopened, so it still holds the preview's mood. Reopen it without saving to discard that.");
                return;
            }
            reopening = true;
            try { EditorSceneManager.OpenScene(path, OpenSceneMode.Single); }
            finally { reopening = false; }
        }
    }
}
