#if MAPKIT_SETUP
// UCU Map Kit setup: the project settings the game code and a map scene need, set through the Editor API.
// Not compiled inside the package (the #if above): setup-project.ps1 stages a copy with `#define MAPKIT_SETUP` into the new project's
// Assets, runs it once in batch mode (-executeMethod MapKitSetup.ApplySettings) after the game code and the URP assets are in the
// project (the kit's Editor scripts only compile once the game code is there), then deletes the copy. The settings stay in
// ProjectSettings.
using System;
using System.IO;
using UnityEditor;
using UnityEditor.Rendering;
using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;

public static class MapKitSetup
{
    // Copied from the kit by setup/urp-assets.py: UCU's Unity 7 URP pipeline asset (Deferred+ world renderer, portrait forward
    // renderer), the same asset UCU's game project assigns.
    const string PipelineAssetPath = "Assets/URP/UCU_URP_Asset.asset";

    public static void ApplySettings()
    {
        PlayerSettings.colorSpace = ColorSpace.Linear;
        PlayerSettings.allowUnsafeCode = true; // firstpass SVGImporter.Native uses unsafe (UCU: allowUnsafeCode 1)
        // The Unity 7 game project's own setting (BattleTech-Unity7 ProjectSettings apiCompatibilityLevel: 3 = NET_Unity_4_8):
        // the decompiled game code compiles against it.
        PlayerSettings.SetApiCompatibilityLevel(UnityEditor.Build.NamedBuildTarget.Standalone, ApiCompatibilityLevel.NET_Unity_4_8);
        // URP (BattleTech-Unity7 Assets/URP/Editor/UcuUrpSetup.cs SetupPipelineAssets): the game's pipeline asset on
        // GraphicsSettings and on every quality level; standalone static batching off, because Surface Cache GI forbids it; and raw
        // mesh buffers, which Surface Cache GI needs.
        foreach (BuildTarget t in new[] { BuildTarget.StandaloneWindows64, BuildTarget.StandaloneOSX, BuildTarget.StandaloneLinux64 })
            PlayerSettings.SetStaticBatchingForPlatform(t, false);
        EditorGraphicsSettings.defaultMeshBufferTarget = DefaultMeshBufferTarget.Raw;
        var pipeline = AssetDatabase.LoadAssetAtPath<UniversalRenderPipelineAsset>(PipelineAssetPath);
        if (pipeline == null)
        {
            Debug.LogError($"MAPKIT_SETUP pipeline=missing path={PipelineAssetPath}");
            throw new FileNotFoundException($"The URP pipeline asset is missing: {Path.Combine(Directory.GetCurrentDirectory(), PipelineAssetPath)} (setup/urp-assets.py copies it from the kit's setup/URP~).");
        }
        GraphicsSettings.defaultRenderPipeline = pipeline;
        int levels = QualitySettings.names.Length, previous = QualitySettings.GetQualityLevel();
        try
        {
            for (int i = 0; i < levels; i++)
            {
                QualitySettings.SetQualityLevel(i, false);
                QualitySettings.renderPipeline = pipeline;
            }
        }
        finally { QualitySettings.SetQualityLevel(previous, false); }
        AssetDatabase.SaveAssets();
        int onPipeline = 0;
        for (int i = 0; i < levels; i++) if (QualitySettings.GetRenderPipelineAssetAt(i) == pipeline) onPipeline++;
        // D3D12 first, D3D11 second. The Editor starts on the first API in this list.
        PlayerSettings.SetUseDefaultGraphicsAPIs(BuildTarget.StandaloneWindows64, false);
        PlayerSettings.SetGraphicsAPIs(BuildTarget.StandaloneWindows64, new[] { GraphicsDeviceType.Direct3D12, GraphicsDeviceType.Direct3D11 });
        var args = Environment.GetCommandLineArgs();
        // The project's name (-mapkitName, default: the project folder's name, or its parent's when the folder is called
        // Project) and company (-mapkitCompany). Unity Hub titles a project from ProjectSettings/ProjectName.txt before
        // productName (which it shows only when its "Default project name" preference says product name) and the folder name.
        var dir = new DirectoryInfo(Directory.GetCurrentDirectory());
        var name = Arg(args, "-mapkitName") ?? (dir.Name == "Project" && dir.Parent != null ? dir.Parent.Name : dir.Name);
        PlayerSettings.productName = name;
        PlayerSettings.companyName = Arg(args, "-mapkitCompany") ?? "UCU Map Kit";
        File.WriteAllText(Path.Combine("ProjectSettings", "ProjectName.txt"), name);
        // The retail install, when setup is given one (-mapkitRetail <folder>): the Extract Retail Maps window's folder
        // (RetailMaps.RetailPref, a per-machine EditorPrefs value, never in the project).
        var retail = Arg(args, "-mapkitRetail");
        if (retail != null)
            EditorPrefs.SetString("UCU.MapKit.RetailInstall", retail);
        AssetDatabase.SaveAssets();
        Debug.Log($"MAPKIT_SETUP colorSpace={PlayerSettings.colorSpace} api={PlayerSettings.GetApiCompatibilityLevel(UnityEditor.Build.NamedBuildTarget.Standalone)} " +
                  $"unsafe={PlayerSettings.allowUnsafeCode} pipeline={pipeline.name} qualityPipelines={onPipeline}/{levels} " +
                  $"defaultPipeline={GraphicsSettings.defaultRenderPipeline == pipeline} " +
                  $"batching={(PlayerSettings.GetStaticBatchingForPlatform(BuildTarget.StandaloneWindows64) ? "on" : "off")} " +
                  $"meshBufferTarget={EditorGraphicsSettings.defaultMeshBufferTarget} " +
                  $"defaultApis={PlayerSettings.GetUseDefaultGraphicsAPIs(BuildTarget.StandaloneWindows64)} " +
                  $"apis={string.Join(",", PlayerSettings.GetGraphicsAPIs(BuildTarget.StandaloneWindows64))} " +
                  $"retail={EditorPrefs.GetString("UCU.MapKit.RetailInstall", "")} " +
                  $"product={PlayerSettings.productName} company={PlayerSettings.companyName} " +
                  $"hubName={File.ReadAllText(Path.Combine("ProjectSettings", "ProjectName.txt"))}");
    }

    static string Arg(string[] args, string key)
    {
        var i = Array.IndexOf(args, key);
        return i >= 0 && i + 1 < args.Length && args[i + 1].Trim().Length > 0 ? args[i + 1] : null;
    }
}
#endif
