# Changelog

## 2026-12-29 — MapKitLoader 0.8.0

### Added

- **Targetable building checks and `ObstructionGameLogic` inspector (`BuildingTargetability`):** Map Check detects nested `BuildingRepresentation` components, missing or buried `Combatant` (layer 12) colliders, and underground LOS points on objective and facility buildings, with atomic one-click Undo fixes. The `ObstructionGameLogic` inspector exposes display name, structure HP, objective-target flag, `BuildingDef` id, and a `Fix target collider & LOS` action.
- **Declarative runtime props, facility visuals, and shared zone registry (`MapKitLoader 0.8.0`):** `FacilityNodeVisual` (power-gated lights, beams, and objects bound to `facilities/<map>.json` nodes) and `RuntimePrefabProp` (instantiate base-game or mod prefabs at mission load without firing combat `MonoBehaviour` lifecycle hooks) serialize into `mapkit-scene-extras.json` and hydrate automatically in `MapKitLoader`. `MapKitLoader.RuntimeZones` reads `mcData/missionLayouts/*.json` for standalone and packaged maps. Added `UCU Map Kit → Add Camp Props` builders for portable camp generators, tripod floodlights, and prefab prop markers, and registered `facilities/<map>.json` as `UcpFacilityMap` in `mod.json`.
- **Recon optics export, vehicle/infantry patrol pathing, and night light overlay:** **Game-View Preview** exports recon-optics JSON (`recon/<contractId>_recon.json`) with vantage pose and deduplicated callouts from objective buildings, runtime prefab props, and mission layout zones. **Mission Layouts…** adds `Mech`, `Vehicle`, and `Infantry` pathing profiles and a `Night overlay` toggle showing scene light pools and 180 m night sight radii.
- **Fast data-only send (`UCU Map Kit → Send Encounter & Data to Game`):** runs Map Check and `MapExport` and syncs terrain, encounter layers, contracts, layouts, facilities, AI features, and scene extras into an installed map mod (standalone or `MapPackage`) without rebuilding the AssetBundle.
- **Expanded Editor bridge commands and direct CLI mode (`Mcp~/mapkit-cli.ps1`):** added `move_object`, `delete_object`, `set_obstruction`, `edit_region`, `sample_terrain`, `export_recon_config`, and `send_data_only` bridge commands with strict input validation and core-object guards, plus a zero-schema CLI front end (`list`, `status`, `call <tool>`) over all 34 offline and Editor tools.

### Fixed

- **ModTek 5 `0Harmony.dll` lookup:** Editor, `LoaderCheck~`, setup scripts, and MCP doctor/game checks now accept `Mods/ModTek/lib/0Harmony.dll` alongside `Mods/ModTek/lib/coreclr10/0Harmony.dll`, and `doctor` checks that `Assets/MapKit/Runtime` stays in sync with `Runtime~/`.

## 2026-12-27 — Unity 7 kit (MapKitLoader 0.7.0)

Current Unity 7 (`7000.0.0b2`) and URP 17.7 line for UCU 3.x (minimum UCU `3.1.12-2B`; shaders synced from UCU `3.2.4-3B`, setup updated for `3.2.5-3B`).

### Changed

- **Unity `7000.0.0b2` with URP 17.7 and Direct3D 12** and UCU 3.x's ModTek 5.
- **Kit scripts install into `Assets/MapKit/Editor` and `Assets/MapKit/Runtime`** because Unity 7 does not compile package scripts without an assembly definition. Run `setup/update-project.ps1` with Unity closed to update an existing project.
- **No lighting bake.** UCU 3.x lights every map at runtime from its mood; new maps need no bake and cloned retail maps keep their existing lighting data.
- **LZ4 AssetBundle compression.** Build Mod and Map Package build bundles with `ChunkBasedCompression` (128 KiB LZ4 chunks) instead of uncompressed bundles.
- **Shaders synced from UCU `3.2.4-3B`**, including renderer effect shaders (ambient occlusion, deferred/screen-space reflections, urban irradiance volume, ray tracing) and URP shims for Unity's built-in Standard, VertexLit, and legacy particle shaders.

### Added

- **Runtime asset rehydration (`MapHydrationBuild` + `MapKitLoader 0.7.0`):**
  - During **Build Mod** and **Map Package**, unmodified retail shaders, retail textures (`Texture2D`, `Texture2DArray`, `Cubemap`, `Resources/textures`), and unmodified non-skinned static retail meshes are temporarily replaced with tiny stubs inside an atomic backup/restore window, writing `mapkit-hydration.json`. Full extracted art remains untouched in the Unity Editor.
  - Fails closed against SHA-256 hashes recorded in `Assets/MapKitLibrary/retail-hashes.tsv` (asset + `.meta`) during extraction and v9 mesh re-save, so custom or modified assets stay bundled.
  - At mission load, **`MapKitLoader 0.7.0`** rebinds shader stubs to UCU's shipped `shaders` bundle and streams raw GPU-ready retail textures and static meshes from the player's local `BattleTech_Data` files and `.resS` streams via a cached header index, destroying hydrated runtime assets when the mission unloads (Desert Dam: **508.5 MiB → 39.1 MiB**, -92%).
- **Shared pack bundles (`MapPackage` + `MapKitLoader 0.7.0`):** when all selected maps' scenes exist in the project, **Build package** rebuilds them in one pass so assets shared by two or more maps live once in `bundle/<package>_shared`, writes per-map `mapkit-hydration.json` files, and ref-counts the shared bundle at runtime.
- **Setup doctor, one-command setup, and update scripts:** `setup/doctor.ps1`, `setup/new-project.ps1`, and `setup/update-project.ps1` (with `-Ucu` to refresh decompiled game code while preserving script GUIDs and rebuild `MapKitLoader`).
- **Release zip:** builds `MapKitOutput/_release/<name>.zip` containing the map or package, `MapKitLoader`, and `INSTALL.txt`. `MapKitLoader 0.5.0+` warns on duplicate or outdated loader installs.
- **Import Heightmap… and seeded terrain shapes:** import 16-bit PNG or RAW heightmaps, or generate `Hills`, `Valley`, `Ridges`, or `Basin` shapes in **New Map from Template…**.
- **Object groups:** save multi-object selections as reusable groups in `Assets/MapKitLibrary/Groups`.
- **Test Map options and log summary (`MapKitLoader 0.6.0+`):** pick Skirmish layer (`-ucuContract`), mood (`-ucuMood`), and player/enemy lances (`-ucuPlayerLance`, `-ucuEnemyLance`) per map, and inspect `MapKitLoader.log` and MissionControl's `output.log` in **After the game**.
- **Mission Layouts…, New Contract…, and scenario module forms:** edit reusable MissionControl spawns, patrols (with walked-path preview and automatic backups), trigger zones, and typed scenario module parameters, plus **Send to game** hot-push.
- **Add Map Feature:** place tactical AI markers exported to `combatAiFeatures/<map id>.json` for UCP-CombatAI.
- **Foliage…:** seeded grass/shrub scatter merged into combined meshes.
- **Building cover and marker-inside-object checks** in Map Check, plus turret sight/sensor rings in Encounter mode.
- **MCP server (`Mcp~/`) and optional AI Assistant Bridge:** local stdio MCP server for offline project/layout/log inspection plus an opt-in `127.0.0.1` Editor bridge (`UCU Map Kit → AI Assistant Bridge → Turn On`) with per-session tokens and typed Undo-backed commands.
- **Add-on hooks:** `MapCheck.AddOnChecks` and `BuildMod.AddOnSteps` for third-party Editor extensions.
- **VFX shader variant stripping:** trims unused effect-shader variants to the keywords the map's materials actually enable.

### Fixed

- **UCU 3.1 / 3.2.5-3B decompilation fixes** in `setup/fix-artefacts.py` (init-only object initializers, `InputSystem`/AMD modules, and `UcuPadFocus` tuple decompilation).
- **Game-View Preview lighting and PNG capture:** restores full UCU 3.x mood sun/ambient scaling and preserves bright highlights when saving PNGs or icons.
- **Crash recovery on interrupted Build Mod:** automatically restores stripped scenes and hydration backups when the Editor reopens or before the next build, including when Unity is backgrounded or minimized.
- **No more "Mesh object at version 9" warnings:** retail extraction upgrades extracted meshes to Unity 7 format while preserving skinned dropship bone-name hashes.
- **Scene/mask saving and extraction hygiene:** **File → Save Project** re-imports painted terrain masks, and extraction ignores stray scripts in `%TEMP%` and project `global.json` SDK pins.
- **Prefab `linkedSpawners` hygiene and check:** `Build Object Library` strips scene-bound `ObstructionGameLogic` references (`linkedSpawners`, `placedOnBuildingGuid`, `isObjectiveTarget`, `overrideBuildingName`) from extracted building prefabs, and `Map Check` flags null `linkedSpawners` slots (which crash combat saves in `Building.Dehydrate`) with a one-click fix.

## 0.1.0 (2026-11-25) — Unity 6 kit

Initial release on Unity 6 (superseded by the Unity 7 kit above).
