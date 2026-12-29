# Developing the UCU Map Kit

For contributors working on the kit itself. Map makers only need [README.md](README.md).

## Repository layout

| Path | What it is |
|---|---|
| `Editor~/` | Unity Editor C# scripts (`BuildMod.cs`, `MapHydrationBuild.cs`, `MapPackage.cs`, `MapCheck.cs`, `RetailExtraction.cs`, `McpBridge.cs`, etc.). `setup/install_editor_code.py` copies them into `<project>/Assets/MapKit/Editor` during setup and update because Unity 7 does not compile package scripts without an assembly definition. Edit files here, never in the project copy. |
| `Runtime~/` | Runtime MonoBehaviours placed on scene objects (`MapFeature.cs`, `FacilityNodeVisual.cs`, `RuntimePrefabProp.cs`), copied into `<project>/Assets/MapKit/Runtime` and stripped from bundles during Build Mod. |
| `Editor/` | `TerrainTypesOverlay.shader` only. |
| `Loader~/` | `MapKitLoader` (`0.8.0`, `net10.0`) source: MDD map/mood registration, `-ucuMap` quick launch, Unity 7 serialized asset index (`MapKitLoader.Assets.cs`), runtime rehydration (`MapKitLoader.Hydration.cs`), isolated static mesh rehydration (`MapKitLoader.Hydration.Meshes.cs`), and runtime scene extras/zones (`MapKitLoader.Extras.cs`). Built by setup into `<project>/MapKitOutput/_loader/MapKitLoader` against `<UCU>\Managed` and ModTek 5's `0Harmony.dll`. No compiled DLL is checked into the repo. |
| `LoaderCheck~/` | Static API verifier (`System.Reflection.Metadata`) that checks every type, member, and reflected target in a built `MapKitLoader.dll` against a UCU install without loading the game. |
| `setup/` | Setup, doctor, update, decompilation (`decompile.ps1`, `fix-artefacts.py`, `block-ns.py`), URP asset wiring (`urp-assets.py`), and retail extraction (`import_closure.py`, etc.). `mapkit-common.ps1` holds the single source of truth for pinned versions (`$MapKitUnityVersion`, `$MapKitUcuRelease`, `$MapKitIlspyVersion`, pip pins) and must stay ASCII-only for Windows PowerShell 5.1. |
| `Shaders/` | UCU's recovered HBS URP shaders, URP feature shaders, bundle shims, and `BTUrp*.hlsl` includes. Synced one-way from UCU (`UCU-SYNC.tsv`). |
| `Mcp~/` | .NET 10 MCP server (`MapKitMcp`), unit tests (`MapKitMcp.Tests`, `dotnet test`, needs no Unity or UCU), and `install.ps1`. Keep `Mcp~/MapKitMcp/Core/MissionLayoutFile.cs` and `ScenarioModules.cs` in sync with `Editor~/MissionLayout.cs` and `Editor~/ScenarioModules.cs`. |
| `assetripper-patches/` | Patches against AssetRipper 1.3.14 for deterministic GUIDs and CLI export, built by the user via `build.ps1`. |

## Runtime rehydration architecture

1. **Hash baseline (`setup/import_closure.py` + `Editor~/RetailExtraction.cs`):** copies of extracted retail textures and meshes (plus their `.meta` files, updated after step 6's v9 mesh re-save via `MapHydrationBuild.RecordRetailHashes`) are SHA-256 hashed into `Assets/MapKitLibrary/retail-hashes.tsv`.
2. **Build-time stripping (`Editor~/MapHydrationBuild.cs`):** inside `BuildMod.RunWithStrippedScenes`, `Prepare` creates `buildId`-scoped stubs (`Hidden/MapKitStub/<id>/*`, `__mk_<id>_t_*`, `__mk_<id>_ta_*`, `__mk_<id>_c_*`, `__mk_<id>_m_*`) with each stub `.asset` named after its `stubName` so Unity preserves `m_Name`, and each stub `.shader` declaring the original shader's full `Properties { ... }` block so `BuildAssetBundles` retains all material `m_TexEnvs`/`m_Floats`/`m_Colors`. Only unmodified retail files matching `retail-hashes.tsv` are stripped (fail-closed); YAML references rewrite only exact `(guid, fileID)` pairs so Sprite references (`fileID: 21300000`) are never touched. All mutated referrers are backed up atomically and restored via `File.Replace` on `Dispose()` or next Editor startup (`RestoreInterrupted()`).
3. **Runtime rehydration (`Loader~/MapKitLoader.Assets.cs`, `MapKitLoader.Hydration.cs`, `MapKitLoader.Hydration.Meshes.cs`):**
   - `UnityAssetsIndex` scans `globalgamemanagers.assets`, natural-sorted `sharedassets*.assets`, `resources.assets`, and `level*` headers once per UCU release and writes a versioned cache (`asset-index-<sha16>.bin`, keyed on `globalgamemanagers` SHA-256) beside `MapKitLoader.dll`.
   - `Hydration` ref-counts `<pack>_shared` bundles by name, rebinds stub shaders from UCU's loaded `shaders` bundle (never calling `LoadFromFile` on `shaders` directly), hydrates `Material`, `TerrainLayer`, `TerrainData.detailPrototypes`, `TerrainMaterialSetup`, `TerrainEdge`, all 15 `Biome.SplatTextures` fields, `MoodSettings.reflectionMap`, `Light`, `ReflectionProbe`, `RawImage`, and `RenderSettings`, and destroys scene-owned assets on `SceneManager.sceneUnloaded`.
   - **Option 4b isolation (static meshes):** `MapKitLoader.Hydration.Meshes.cs` is self-contained with canonical vertex-layout offset validation and bounds/count matching. Flip `MapHydrationBuild.HydrateMeshes = false` to walk back static mesh stripping cleanly without affecting LZ4 compression, shared pack bundles, shader rebinding, or texture hydration.

## Synced files from UCU

Files listed in `UCU-SYNC.tsv` (`Shaders/`, `setup/shader-set.tsv`, `setup/URP~/`, `setup/urp-script-guids.tsv`, `setup/ProjectSettings~/TagManager.asset`) are synced one-way from UCU releases (currently `3.2.4-3B`). Edit those upstream in UCU rather than here so the next sync does not overwrite changes.

## Add-ons

External Editor scripts outside `Assets/MapKit` can extend the kit from an `[InitializeOnLoadMethod]`:
- `MapCheck.AddOnChecks` — receives the terrain and check list; exceptions become error entries without blocking other checks.
- `BuildMod.AddOnSteps` — receives the output mod folder and `ModJson` before `mod.json` is written; can copy files and add `Manifest` / `DependsOn` entries (preserved by `MapPackage`). Exceptions stop the build.

## Verifying changes

Checks that need no Unity Editor:
- `setup/doctor.ps1`
- `dotnet test Mcp~/MapKitMcp.Tests -c Release`
- `dotnet build Loader~/MapKitLoader.csproj -c Release -p:ManagedDir=<UCU>\Managed -p:HarmonyDll=<UCU>\Mods\ModTek\lib\coreclr10\0Harmony.dll -o <out>`
- `dotnet run -c Release --project LoaderCheck~ -- <out>\MapKitLoader.dll <UCU>` (keep `Reflected` in `LoaderCheck~/Program.cs` in sync with Harmony/reflection targets in `Loader~`)

Editor and live player verification:
- `setup/update-project.ps1 -Project <test project>` runs a headless Unity `7000.0.0b2` compile check (`errorCS=0`).
- Build a map with `BuildMod.Build()`, install it with `MapKitLoader` into a UCU 3.x install, load a mission on it, and check `MapKitLoader.log` for zero `HYDRATE_MISSING`/`HYDRATE_ERROR` lines plus clean `HYDRATE_UNLOAD` teardown.

## Bridge and security rules

- Keep the AI Assistant Bridge (`Editor~/McpBridge.cs`) off by default, bound strictly to `127.0.0.1`, protected by a fresh per-session random token, and limited to typed Undo-backed commands.
- When changing `Editor~/McpBridgeCommands.cs`, update `Mcp~/MapKitMcp/Tools/EditorTools.cs` (and bump `Protocol` on both sides if breaking).
