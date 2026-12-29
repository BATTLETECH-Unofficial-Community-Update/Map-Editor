# UCU Map Kit

The UCU Map Kit lets you make new BATTLETECH maps and play contracts on them. It runs inside the Unity Editor: you shape terrain, place art from the game, set up lances and objectives, and click **Build Mod** to export a mod folder. Drop that folder into your UCU install and the map shows up in game.

You do not need to be a 3D artist. You can start from a blank template (flat ground, sky, lighting, and encounter layers already wired up) or clone and edit an existing retail map.

![A new map made from the template, with three buildings placed on it, at the first turn of a fight in UCU](Documentation~/images/new-map-buildings-in-ucu.jpg)

*A new map made from the template, with three buildings placed on it, played in UCU.*

![Terrain types painted on a new map, in the Unity Editor with the UCU Map Kit panel open](Documentation~/images/terrain-types-overlay.png)

*Painting terrain types (forest and water) on a new map in the Unity Editor.*

## Why the kit needs UCU (and why there is no kit for retail BATTLETECH)

Maps made with the kit require [**BATTLETECH: Unofficial Community Update (UCU)**](https://btucu.org), a free community update of the game.

Retail BATTLETECH never shipped level-design tools. Harebrained Schemes built the game's maps in the Unity Editor with internal tools they never released. Moving BATTLETECH to a current Unity version forced UCU to reconstruct parts of the game, recover its shaders, and make its art load under URP. That work is what makes this kit possible:

- Setup decompiles your UCU install's game code into your Unity project so HBS's own map exporter, encounter layers, and mood system run directly in the Editor.
- Your map's art and shaders build on the same Unity 7 + URP pipeline UCU runs.
- Your map loads through ModTek 5 and a small shared mod, `MapKitLoader`, which registers the map and streams retail art from the player's own install at mission load.

Supporting retail BATTLETECH would mean rebuilding and maintaining the entire game a second time on Unity 2018.4, because Unity bundles built on a newer engine do not load in an older one. See [this post](https://www.reddit.com/r/Battletechgame/comments/fbgs1c/player_created_maps/) from CWolf, who has done by far the most work on BATTLETECH maps — he is right about the effort involved, and we do not have the resources to build or support a retail-engine version.

## A community effort: your help required

The UCU team does not have experience in 3D level design or environmental art. Unlike UCU itself, we are not day-to-day users of a map editor, so we rely on map makers to tell us what works and what gets in the way. Pull requests and issues are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md).

## Documentation

| Guide | When to read it |
|---|---|
| [Your first map, step by step](Documentation~/walkthrough.md) | You are new to the kit or to Unity. Walks from an empty folder to playing your map in UCU, both from a template and by cloning a retail map. |
| [Map Atlas](Documentation~/atlas.html) | You want to pick a retail map to clone or study. Filter every shipped map by biome, kind, DLC, and contract type (download and open in a browser). |
| [Mission layouts, foliage and building cover](Documentation~/mission-layouts.md) | You want reusable spawn/patrol/zone presets for MissionControl, AI map features for UCP-CombatAI, scattered foliage, or custom buildings that block sight and fire. |
| [Using an AI assistant (MCP server)](Documentation~/mcp.md) | You want Claude Desktop, Claude Code, or another MCP client to inspect your project, edit mission layouts, read logs, or drive the open Editor. |
| [DEVELOPING.md](DEVELOPING.md) | You are contributing to the kit itself. |

## What a kit-built map can and cannot do

- **Requires UCU** (built maps do not load in retail BATTLETECH).
- **Adds new maps** without altering the maps that ship with the game.
- **Uses retail art in the Editor without bloating your mod.** You extract art from your retail install to edit with full visuals (no grayboxes). During **Build Mod**, unmodified retail shaders, textures, and static meshes are temporarily replaced with tiny stubs and rehydrated automatically from the player's local `BattleTech_Data` at mission load. Only your scene, terrain, custom or edited art, and metadata ship in the mod.
- **Supports retail contract layers.** New template maps include `SimpleBattle` (career) and `ArenaSkirmish` (Skirmish list). **Add Contract Layer…** copies other contract types from retail maps you have extracted.
- **Map names cannot contain `"template"` or spaces.** The game skips any asset whose ID contains `"template"`, so the kit refuses those names.
- **Editor look vs. in-game look.** Some water, foliage, and sky lighting only runs in the game, so check final lighting in UCU.

## Prerequisites

Run the read-only **doctor** script in PowerShell to check your machine. It installs nothing, changes nothing, and prints the exact fix for anything missing:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<kit folder>\setup\doctor.ps1" -Ucu "<UCU install>" -Retail "<retail BATTLETECH install>" -Project "<project folder>"
```

Exit code `0` (`DOCTOR OK`) means everything is ready; `1` means setup cannot run yet; `2` means setup can run, but an optional tool (such as retail extraction) is missing a dependency.

| Requirement | Details |
|---|---|
| **Windows** | Only Windows 64-bit is supported. |
| **Unity Hub + Unity Editor `7000.0.0b2`** | Exact version required by UCU 3.x. Free from [unity.com](https://unity.com/download). No extra build modules needed. |
| **UCU 3.x with Mod support enabled** | Minimum `3.1.12-2B`. Keep *Mod support* checked in UCU's launcher so ModTek 5 is installed (do not replace it with ModTek 4.x). |
| **Retail BATTLETECH install** (Steam or GOG) | Used locally to extract retail biomes, props, and maps into your Unity project. |
| **.NET 10 SDK, .NET 8 runtime, and `ilspycmd` `9.0.0.7889`** | Install both the .NET 10 SDK (builds `MapKitLoader` and Mapkit Asset Manager) and the .NET 8 runtime (required by `ilspycmd`). Then run `dotnet tool install -g ilspycmd --version 9.0.0.7889`. |
| **Python 3** | Required by setup (3.12 or 3.13). Extracting retail maps also needs `pip install UnityPy==1.25.0 numpy imagecodecs OpenEXR Pillow`. |
| **git** | Only needed once to build Mapkit Asset Manager (`assetripper-patches/build.ps1`). |
| **ffmpeg** (with `libvpx` and `libvorbis`) | Only needed for urban maps with billboard video (`winget install Gyan.FFmpeg`). Converts retail H.264 clips to VP8 `.webm` so they play cleanly under Proton. |
| **Mapkit Asset Manager** | Only needed to extract retail maps. Built once from `assetripper-patches/` (see [Extract a retail map](#extract-a-retail-map)). |
| **Disk space** | Setup requires at least 5 GB free (~1.2 GB used). Extracting retail maps needs ~30 GB free (peak staging is up to 2.75× a map's input size; each extracted map adds 1–3 GB to the project). |

You do not need the UCU source repository.

## Setup

### One-command setup (recommended)

With Unity installed, licensed in Unity Hub, and closed, run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<kit folder>\setup\new-project.ps1" -Project "<new project folder>" -Ucu "<UCU install>" -Retail "<retail BATTLETECH install>"
```

Keep the project path short (for example `C:\MapKit\my_map`) to avoid Windows path-length limits. Pass `-Unity "<path to Unity.exe>"` if Unity is outside the default Unity Hub folder, or `-Name "<name>"` to override the project name.

When it prints `SETUP OK`, open the project in Unity Hub (the first import takes several minutes; the Console should show no red errors), then extract at least one retail map for the biome you want.

### Manual setup

If you prefer to create the project yourself:

1. Create an empty Unity `7000.0.0b2` project from PowerShell (wait until `<project>\Packages\manifest.json` appears):
   ```powershell
   & "$env:ProgramFiles\Unity\Hub\Editor\7000.0.0b2\Editor\Unity.exe" -batchmode -quit -createProject "<project folder>"
   ```
2. Download the kit outside the project folder from <https://github.com/BATTLETECH-Unofficial-Community-Update/Map-Editor>.
3. With Unity closed, run setup:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<kit folder>\setup\setup-project.ps1" -Ucu "<UCU install>" -Retail "<retail BATTLETECH install>" -Project "<project folder>"
   ```

Setup installs the required Unity packages (UGUI, Mathematics, Newtonsoft.Json, URP 17.7, Terrain Tools, Splines), copies UCU's layers, tags, URP assets, and kit scripts, decompiles UCU's `Assembly-CSharp` into `Assets/HBS-Decompiled`, builds `MapKitLoader` into `MapKitOutput/_loader/MapKitLoader`, and verifies a clean compile. Nothing is written to your UCU or retail installs.

### Updating the kit or refreshing after a UCU update

Close Unity and run `update-project.ps1` from the **new** kit folder:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<new kit folder>\setup\update-project.ps1" -Project "<project folder>"
```

Add `-Ucu "<UCU install>"` after a UCU release updates the game code: this re-decompiles `Assembly-CSharp` while preserving every script's GUID (so existing scenes keep all component links), refreshes the game database and DLLs, and rebuilds `MapKitLoader`. Pass `-NoCompile` to skip the batch compile check. Your maps, moods, and `MapKitOutput` folders are left alone.

## Making your first map

See [Your first map, step by step](Documentation~/walkthrough.md) for the full illustrated walkthrough.

1. Choose **UCU Map Kit → New Map from Template…**. Pick a map ID (no spaces, no `"template"`), display name, biome (must match an extracted retail map), terrain size (`2048` is standard), height mode (`Flat`, `Noise`, `Hills`, `Valley`, `Ridges`, `Basin`, or a 16-bit `Heightmap`), and mood.
2. Shape terrain with Unity's brushes and Terrain Tools (noise, erosion, stamp).
3. Paint terrain types, place objects from the palette, and position lances and boundaries with [The editing tools](#the-editing-tools).
4. Run **UCU Map Kit → Map Check** and fix any errors.
5. Preview mood lighting with **UCU Map Kit → Preview → Open Game-View Preview**. You do not need to bake lightmaps; UCU lights maps at runtime from their mood.
6. Run **UCU Map Kit → Build Mod…** or **Test Map in UCU**.

## Extract a retail map

Extracting retail maps gives your project biomes, terrain textures, moods, and placeable props, and lets you study or clone shipped maps (including DLC maps).

1. Build **Mapkit Asset Manager** once (needs `git`, .NET 10 SDK, and internet for the initial NuGet restore):
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<kit folder>\assetripper-patches\build.ps1" -Src "<work folder>" -Out "<tool folder>"
   ```
2. In Unity, open **UCU Map Kit → Setup → Extract Retail Maps…**, verify your retail BATTLETECH folder, point **Mapkit Asset Manager** at `<tool folder>\AssetRipper.CLI.dll`, and press **List the retail maps**.
3. Save or close the open scene, tick the maps you want, and press **Extract**.

Each extracted map lands in `Assets/Level Design/Maps/<map>/<map>.unity` with its combined static batches already split into individual objects, its prefabs added to the **Objects** palette, its meshes upgraded to Unity 7 format, its biome moods copied to `Assets/MapKitRetailMoods`, and its unmodified retail texture/mesh hashes recorded in `Assets/MapKitLibrary/retail-hashes.tsv` (used by Build Mod to strip unmodified retail art safely).

On urban maps, extraction converts billboard videos to VP8 `.webm` using `ffmpeg`. If you have an older project with `.m4v` or unlinked `.asset` video clips, run `setup/to_webm.py` or `setup/repair_videoclips.py` with Unity closed.

## Edit a retail map

1. Open an extracted map under `Assets/Level Design/Maps/` and save a copy into `Assets/MapKitMaps/<your map id>/` with **File → Save As**. The kit duplicates the terrain (and any masks) beside your copy so the original stays untouched.
2. Give your copy its own display name in **UCU Map Kit → Map Settings**.
3. If you want the map in **Skirmish** and the source map lacks an `ArenaSkirmish` layer, extract an arena map (such as Split River, `mapArena_splitRiver_iTnd`) and copy its layer with **UCU Map Kit → Add Contract Layer…**.
4. Run **UCU Map Kit → Setup → Rebuild Terrain-Type Masks from Retail** to restore the water, forest, rough, and road masks before painting your own changes.
5. Run **Map Check**, then **Build Mod…** or **Test Map in UCU**.

## The editing tools

Every tool is under the **UCU Map Kit** menu, in the **Map Kit** window, and on the Scene view overlay (**Alt+Shift+1** through **Alt+Shift+5** switch between **Terrain**, **Terrain Types**, **Objects**, **Encounter**, and **Check**). Every edit is an Undo step. Shortcuts can be remapped in **Edit → Shortcuts…**.

| Tool | What it does |
|---|---|
| **Map Check** | Runs HBS's layer validation plus kit checks (lances outside play area or in the 50 m edge band, markers inside objects, buildings missing cover or `Combatant` target colliders, null `linkedSpawners`, bad mission layouts, facility visual bindings, or AI markers). Errors block Build Mod; warnings do not. Entries with **Fix** repair the issue in one Undo step. |
| **Encounter mode** | Edit lances, spawn points, facing, play-area boundary, objectives, and regions in the active layer. Handles snap to hexes and ground. Turret spawns display sight (300 m) and sensor (400 m) rings. |
| **Terrain Types & Paint Terrain Type** | Shows the 4 m cell grid (water, deep water, forest, rough, road, impassable, custom) plus the 50 m edge band and hex overlay. **Alt+Shift+T** opens the brush (**Shift+1**–**Shift+8** pick types). |
| **Import Heightmap…** | Loads a 16-bit greyscale PNG or headerless RAW (`.raw`, `.r16`) onto the terrain with configurable base height and elevation range. |
| **Map Settings** | Sets display name, biome, map weight, tags, and an optional custom Skirmish preview PNG. |
| **Objects…** | Searchable palette of extracted rocks, structures, water, decals, and lights with optional random rotation and scale. **Save selection as group** stores multi-object clusters in `Assets/MapKitLibrary/Groups` for reuse. |
| **Add Contract Layer…** | Copies an encounter layer of any contract type from an extracted retail map, recentred on your play area and snapped to your ground. |
| **Plot variants** | Switches active urban plot variants directly from the Inspector. |
| **Roads…** | Draw roads with Unity Splines and **Bake** them into road meshes, dirt-road terrain splats, and Road terrain cells. On a blank template, paint the ground with a non-road texture layer first so the road contrasts with the ground. |
| **New Mood…** | Clones a retail mood into `Moods/` beside your scene so you can tune sun, sky, fog, and weather without touching retail moods. Packed into `<map id>_moods` and registered via `mapkit-moods.json`. |
| **Add Ambush / Add Dialogue** | Copies a working retail ambush (requires an extracted map with a `DestroyBase` layer, such as Taiga River) or adds mission/objective dialogue lines. |
| **Mission Layouts…** | Reusable spawn, patrol, and trigger-zone presets for MissionControl, with walked-path preview (`Mech`, `Vehicle`, and `Infantry` profiles), a night-light overlay, and **Send to game** hot-push. See [Mission layouts](Documentation~/mission-layouts.md). |
| **New Contract…** | Builds a custom `ContractOverride` wired to one encounter layer, a mission layout, and scenario modules. |
| **Add Map Feature** | Places AI markers (explosive props, hazards, bridges, consoles, hint points) exported for UCP-CombatAI. |
| **Add Camp Props** | Drops ready-to-target portable camp generators, power-linked tripod floodlights (`FacilityNodeVisual`), and runtime prefab prop markers (`RuntimePrefabProp`). |
| **Foliage…** | Seeded grass and shrub scatter merged into combined meshes, respecting clearance around spawns, buildings, roads, and water. |
| **Send Encounter & Data to Game** | Exports terrain, encounter layers, contracts, layouts, facilities, and scene extras straight into an installed map mod without rebuilding the AssetBundle. |
| **AI Assistant Bridge** | Optional local-only bridge (`127.0.0.1`, off on startup) so an MCP client or the direct CLI (`Mcp~/mapkit-cli.ps1`) can inspect and edit the open map. See [Using an AI assistant](Documentation~/mcp.md). |

## Build Mod

Save your scene and choose **UCU Map Kit → Build Mod…**. The kit runs six steps and writes the finished mod to `MapKitOutput/<map id>/`:

1. **Map id:** validates the saved scene name.
2. **Check and export:** runs Map Check and exports terrain/layer `.bin` files and any contract overrides.
3. **Icon:** uses your custom preview PNG or renders a 542×305 overhead icon.
4. **Bundle:** compresses the scene bundle with LZ4 (`ChunkBasedCompression`). During this step, unmodified retail shaders, retail textures (`Texture2D`, `Texture2DArray`, `Cubemap`, `Resources/textures`), and unmodified non-skinned static retail meshes are temporarily swapped to tiny stubs in your scene's YAML referrers (backed up atomically and restored byte-for-byte right after the build), and `mapkit-hydration.json` is written beside the bundle.
5. **`mapkit-map.json`:** writes the map and encounter-layer metadata (plus `mapkit-moods.json` if the map defines moods).
6. **`mod.json`:** writes the ModTek manifest (plus mission layouts and AI map features if present).

| Output path | Purpose |
|---|---|
| `mod.json` | ModTek metadata, `MapKitUnity: 7`, `MapKitLoaderVersion`, and file manifest. |
| `mapkit-map.json` | Map and encounter-layer entries read by `MapKitLoader`. |
| `mapkit-hydration.json` | Manifest of stripped retail shaders, textures, and static meshes rehydrated at runtime by `MapKitLoader 0.8.0+`. |
| `mapkit-scene-extras.json` | Runtime facility-visual bindings and `RuntimePrefabProp` mounts hydrated at mission load (if any). |
| `bundle/` | LZ4-compressed scene bundle (and `<map id>_moods` if the map has custom moods). |
| `data/` | Exported terrain/layer binaries, Skirmish icon, and any generated `ContractOverride` JSON files. |
| `facilities/<map id>.json` | Facility power/comms graph registered as `UcpFacilityMap` (if any). |
| `mcData/missionLayouts/` | Mission layouts (if any). |
| `combatAiFeatures/<map id>.json` | AI map features (if any). |

### How bundle size stays small (runtime rehydration)

In the Editor you work with full retail textures, meshes, and shaders (never grayboxes). During **Build Mod**, the kit checks each retail texture and static mesh against `Assets/MapKitLibrary/retail-hashes.tsv` (recorded during extraction). Only **unmodified** retail assets are stripped; anything you created or edited stays inside your bundle. (In projects extracted before `retail-hashes.tsv` existed, the kit fails closed: it still strips kit shaders and keeps textures/meshes bundled safely until you re-extract.)

At mission load, **`MapKitLoader 0.8.0`** automatically:
- Rebinds stripped shader stubs to UCU's shipped `shaders` bundle.
- Streams raw GPU-ready retail textures and static meshes straight from the player's local `BattleTech_Data` serialized files and `.resS` streams using a small header index cached once per UCU release (~70 ms warm load).
- Hydrates `mapkit-scene-extras.json` (facility-linked lights/visuals and read-only `DataManager` prop prefabs) and exposes mission-layout zones through `MapKitLoader.RuntimeZones`.
- Frees all hydrated runtime textures, meshes, and spawned props when the mission unloads.

On a full retail-derived map (Desert Dam), this shrinks the built mod from **508.5 MiB** down to **39.1 MiB** (92% smaller) with no visual loss.

### Release zip (distributing to players)

Players need your map mod **and** `MapKitLoader`. In the **Map Kit** window's **Build** tab, pick a built map or package under **Release zip** and press **Make release zip**. This creates `MapKitOutput/_release/<name>.zip` containing your mod folder, `MapKitLoader/`, and an `INSTALL.txt`. Players unzip it into `<UCU>/Mods` and keep the newer `MapKitLoader` if they already have one.

### Map package (multi-map mods)

To ship several maps in one mod, run **Build Mod** on each map, then tick them under **Map package** in the **Build** tab and press **Build package**.

When all selected scenes exist in your project, the kit rebuilds them together in one pass so assets shared by two or more maps live once in `bundle/<package>_shared`, writes per-map `mapkit-hydration.json` and `mapkit-scene-extras.json` manifests, and configures `MapKitLoader 0.8.0` to load and ref-count the shared bundle automatically. Remove any individual single-map copies from `<UCU>/Mods` when installing a package that contains them.

## Test in UCU

Set your **UCU install folder** in the **Map Kit** window's **Build** tab and press **Test Map in UCU**. It builds the mod, copies it and `MapKitLoader` (`0.8.0`) into `<UCU>/Mods`, and launches UCU with `-ucuMap <map id>` so the game skips the intro and first-run notices (for that test session only) and loads straight into Skirmish on your map.

Under **What the test starts**, you can override the Skirmish layer, mood, and player/enemy lances. After you quit UCU, **After the game** summarizes `MapKitLoader.log` and MissionControl's `output.log` and gives buttons to open both.

To install or launch by hand:

1. Copy `MapKitOutput/_loader/MapKitLoader/` (or rebuild `Loader~` with `dotnet build -c Release "-p:ManagedDir=<UCU>\Managed" "-p:HarmonyDll=<UCU>\Mods\ModTek\lib\0Harmony.dll" -o "<out>\MapKitLoader"`) into `<UCU>\Mods\MapKitLoader\`.
2. Copy `MapKitOutput/<map id>/` into `<UCU>\Mods\`.
3. Launch UCU and pick the map in **Skirmish**, or pass `-ucuMap <map id>` (plus optional `-ucuContract`, `-ucuMood`, `-ucuPlayerLance`, `-ucuEnemyLance`).

## Shaders

`Shaders/` holds UCU's recovered BATTLETECH URP shaders (synced from UCU `3.2.4-3B`) plus URP shims for Unity's built-in `Standard`, `VertexLit`, and legacy particle shaders so extracted retail materials render in the Editor instead of turning pink.

If an older extracted project still has pink materials on built-in shaders, close Unity and run once:

```powershell
py -3 "<project>\Packages\com.ucu.mapkit\setup\import_closure.py" bind shaders "<project>\Assets"
```

Under the template's `DefaultMood`, the sky light is strongly blue, which tints grey rocks blue in the Editor preview. Check final colours in UCU under the mood the map will actually use.

## Authoring notes

- `MapKitLoader 0.8.0` is required for hydrated maps, shared pack bundles, and `mapkit-scene-extras.json` (older loaders ignore those files).
- Contract types beyond `SimpleBattle` and `ArenaSkirmish` come from extracted retail maps via **Add Contract Layer…**.
- Re-baking a moved road does not restore the old terrain texture under its previous path (use Undo before moving).
- **New Mood…** starts from a mood already in the project; extract a map of a biome to get that biome's retail moods.
- Cloning a custom kit map (as opposed to a retail map) is not supported by **Save As**'s retail mask tools.

## Rights and licensing

The code and documentation in this repository were written for UCU and are licensed under **GPL-3.0** ([LICENSE](LICENSE)). That license does not cover BATTLETECH game code, art, shaders, data, or trademarks, or the documentation screenshots; see [NOTICE.md](NOTICE.md).

- **Mapkit Asset Manager** (patched AssetRipper 1.3.14): **GPL-3.0**, run as a separate external tool and never linked.
- Upstream tools keep their own licenses: `ilspycmd` (MIT), AssetRipper (GPL-3.0), UnityPy (MIT), and the third-party libraries copied from your UCU install.

This repository contains no game code, meshes, textures, or maps. It ships 68 overhead preview PNGs in `previews/`, five documentation screenshots in `Documentation~/images/`, and UCU's recovered URP shaders in `Shaders/`. Because unmodified retail assets are stripped at build time and rehydrated from the player's own install at runtime, built mods carry only your map's scene, exported data, and any custom or modified assets.

BATTLETECH and its content belong to Harebrained Schemes and Paradox Interactive. UCU is a non-commercial community project operated under Paradox Interactive's user-generated-content terms and requires a retail copy of BATTLETECH; see Paradox's [User Agreement](https://legal.paradoxplaza.com/eula?locale=en).
