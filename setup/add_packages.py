"""UCU Map Kit setup, step 1: add the Unity packages a kit project needs.

    py -3 add_packages.py <project folder>

Run it with the Unity Editor closed. It pins each package to the exact version below in
<project>/Packages/manifest.json; Unity resolves them (and writes packages-lock.json) on the next open or batch run.
"""
import json
import sys

# id -> pinned version.
PACKAGES = {
    # The game's code needs these two. uGUI 7.0.0 is the editor-bundled package of Unity 7000.0.0b2 (and the version
    # UCU's Unity 7 game project uses); it carries TextMesh Pro, which the decompiled game code uses.
    "com.unity.ugui": "7.0.0",
    # Input System 7.0.0: built-in package of Editor 7000.0.0b2, used by UCU's gamepad/controller code (UcuPadDevice,
    # UcuPadHint, UcuPointer).
    "com.unity.inputsystem": "7.0.0",
    "com.unity.mathematics": "1.4.0",
    # Newtonsoft JSON for the game code (BattleTech.ModSupport, JsonProperty on the defs). Addressables does not bring it: the
    # earlier kit projects got it only as a dependency of the agents' Hera connector, at this resolved version (map-kit P1b).
    # 3.2.2 is the version Editor 7000.0.0b2 bundles.
    "com.unity.nuget.newtonsoft-json": "3.2.2",
    # No com.unity.addressables: 3.1.0 did not compile on 7000.0.0b1 (its Editor code calls BuildHistory.TryGetMetadataPath,
    # BuildPlayerContext.AddAdditionalMetadataPathToPlayerOptions and ScriptCompilationOptions.DevelopmentBuild, which a23 made
    # obsolete-errors, and the removed ContentPipeline.BuildContentDirectories/BuildContentDirectoriesTask). Neither the kit nor
    # the decompiled game code references UnityEngine.AddressableAssets, and the player ships no Unity.Addressables.dll.
    # Editor 7000.0.0b2 bundles Addressables 5.0.0; the kit has not tried it.
    # URP 17.7.0: the render pipeline UCU's Unity 7 game project ships (BattleTech-Unity7, unity7-srp). Editor 7000.0.0b2
    # bundles it as a built-in package (Data/Resources/PackageManager/BuiltInPackages, with render-pipelines.core and
    # universal-config 17.7.0).
    "com.unity.render-pipelines.universal": "17.7.0",
    # Terrain Tools: the terrain inspector's noise, erosion and stamp brushes, and PaintTerrainType.cs's UnityEditor.TerrainTools
    # API. 5.3.4 is the version bundled with Editor 7000.0.0b2; its Hidden/Builtin_TerrainVisualization is expanded pass code.
    # 5.3.3 shipped the same shader as a `#pragma surface` shader, which a23 refuses ("Surface shaders are no longer
    # supported"), so it logged a shader error on every import.
    "com.unity.terrain-tools": "5.3.4",
    # Splines: the road tool draws a road as a Unity spline (Roads.cs, map-kit X4). 2.9.2 is the version bundled with
    # Editor 7000.0.0b2 (Data/Resources/PackageManager/Editor/com.unity.splines-2.9.2.tgz). Unity Companion License.
    "com.unity.splines": "2.9.2",
    # Built-in modules the decompiled game code uses and a new project does not enable by default. NVIDIA: the game's DLSS
    # code (Assets/HBS-Decompiled/BattleTech.Rendering/UcuDlss.cs) uses UnityEngine.NVIDIA.GraphicsDevice/DLSSContext, which
    # a23 forwards to UnityEngine.NVIDIAModule (CS1069 without it); unity7-srp enables it too. Every other module
    # unity7-srp lists (director, particlesystem, physics2d, physicscore2d, screencapture, terrain, terrainphysics, tetgen,
    # unitywebrequestwww, vectorgraphics, video, wind) is already in a new project's manifest.
    "com.unity.modules.nvidia": "1.0.0",
    # AMD: BTUrpQualityBridge uses UnityEngine.AMD.FSR3Options / FSR4Options (added in UCU 3.2.5-3B).
    "com.unity.modules.amd": "1.0.0",
}


def main(project):
    path = project.rstrip("/\\") + "/Packages/manifest.json"
    with open(path, encoding="utf-8") as f:
        manifest = json.load(f)
    manifest["dependencies"].update(PACKAGES)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(manifest, indent=2) + "\n")
    for name, version in PACKAGES.items():
        print(f"{name} {version}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
