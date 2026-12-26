# Your first map, step by step

This guide walks you from an empty folder to playing a match on your own map in UCU. It assumes you have never used Unity. Follow the steps in order; each step ends with **You should see** so you know it worked before moving on. If something looks different, check [If something goes wrong](#if-something-goes-wrong).

Pick one of two routes after setup:

- **Guide A ([Make a new map](#guide-a-make-a-new-map)):** start from a blank template (flat ground, sky, lighting, and two lances already placed) and build from scratch.
- **Guide B ([Clone a retail map](#guide-b-clone-a-retail-map)):** copy a map from your retail install and edit the copy while leaving the original untouched.

Both routes start with [Part 1: Set up once](#part-1-set-up-once) and finish with [Part 2: Check, build, and play](#part-2-check-build-and-play). For other tools (roads, moods, ambushes, dialogue, contract layers), see [README.md](../README.md#the-editing-tools) and [Mission layouts, foliage and building cover](mission-layouts.md).

Paths used in commands below:
- `<UCU>`: your UCU install folder (contains `BattleTech.exe`)
- `<retail>`: your retail BATTLETECH install folder (contains `BattleTech_Data`)
- `<project>`: your Unity project folder
- `<kit folder>`: where you downloaded the Map Kit (outside `<project>`)

## The five Unity panels you will use

- **Hierarchy:** every object in the open scene.
- **Inspector:** settings for whatever you selected.
- **Scene view:** 3D view of your map (hold right mouse + **W A S D** to fly, scroll to zoom, **F** to frame the selection).
- **Console:** messages from Unity and the kit; red lines are errors.
- **Project window:** your project's files and folders.

---

## Part 1: Set up once

You only need to do this once. After setup, you can build as many maps as you want in the same project.

### Step 1.1: Check prerequisites with the doctor

Review the [prerequisites](../README.md#prerequisites), then run the kit's read-only check in PowerShell (always wrap paths in double quotes):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<kit folder>\setup\doctor.ps1" -Ucu "<UCU>" -Retail "<retail>" -Project "<project>"
```

Use a short project path such as `C:\mk\mapKit_myMap`; it does not need to exist yet. The most common things people miss:
- Unity Hub installed, signed in, and licensed ([Managing licenses](https://docs.unity.com/en-us/hub/manage-license)), with **Unity Editor `7000.0.0b2`** installed.
- Both the **.NET 10 SDK** and the **.NET 8 runtime** (`ilspycmd` requires .NET 8 even when .NET 10 is installed), plus `dotnet tool install -g ilspycmd --version 9.0.0.7889`.
- **Python 3** with `pip install UnityPy==1.25.0 numpy imagecodecs OpenEXR Pillow` (needed for retail extraction in step 1.6).
- **git** (needed once to build Mapkit Asset Manager in step 1.6).

**You should see:** `DOCTOR OK` on the last line. If any line says `[FAIL]`, follow its `FIX:` line and run the doctor again.

### Step 1.2: Enable mod support in UCU

Open UCU's launcher and verify **Mod support** is turned on (this installs ModTek 5). Do not overwrite it with ModTek 4.x.

**You should see:** `<UCU>\Mods\ModTek\lib\coreclr10\0Harmony.dll` exists.

### Step 1.3: Download the kit outside your project

Download the kit from <https://github.com/BATTLETECH-Unofficial-Community-Update/Map-Editor> into a folder outside `<project>`.

**You should see:** `<kit folder>\setup\new-project.ps1` exists.

### Step 1.4: Create and set up the Unity project

Close Unity and run (all on one line):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<kit folder>\setup\new-project.ps1" -Project "<some folder>\mapKit_myMap" -Ucu "<UCU>" -Retail "<retail>"
```

Pass `-Unity "<path to Unity.exe>"` if Unity `7000.0.0b2` is outside Unity Hub's default folder. The script creates the project, installs packages and URP assets, decompiles UCU's game code, builds `MapKitLoader`, and runs a compile check. (To create the project manually instead, see [README.md](../README.md#manual-setup).)

**You should see:** steps `== 1/9 packages` through `== 9/9 first compile`, ending with `SETUP OK: <project>`. Logs go to `mapkit-work` beside your project.

### Step 1.5: Open the project in Unity

1. Add `<project>` in Unity Hub and open it. The first import takes several minutes.
2. Open **Window → General → Console** and click **Clear**.

**You should see:** no red errors in the Console, and a **UCU Map Kit** menu in the top menu bar.

### Step 1.6: Extract at least one retail map

New maps use a biome's ground textures, mood, and sky from your retail install. Extracting **Taiga River** brings in the `tundraFrozen` biome (and its props and moods). For Guide B, also extract **Split River** (`mapArena_splitRiver_iTnd`) so you have an `ArenaSkirmish` layer to copy.

1. Build **Mapkit Asset Manager** once in PowerShell (needs `git`, .NET 10 SDK, and internet for the first build):
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<kit folder>\assetripper-patches\build.ps1" -Src "<work folder>" -Out "<tool folder>"
   ```
2. In Unity, open **UCU Map Kit → Setup → Extract Retail Maps…**.
3. Check **Retail BATTLETECH folder** (your retail install, not UCU) and browse **Mapkit Asset Manager** to `<tool folder>\AssetRipper.CLI.dll`. Both paths are saved per Windows user across projects.
4. Press **List the retail maps**.
5. Tick **Taiga River** (and **Split River** if doing Guide B). Save or close any open scene, then press **Extract**.

Keep Unity open while extraction runs through its seven steps. Each map lands in `Assets/Level Design/Maps/<map>/<map>.unity` with its objects split for the **Objects** palette, its biome moods copied to `Assets/MapKitRetailMoods`, and its retail asset hashes recorded in `Assets/MapKitLibrary/retail-hashes.tsv`.

![The Extract Retail Maps window with two maps ticked](images/r2-extract-retail-maps.png)

**You should see:** each ticked map marked **Extracted** and `Done: … in the project (Assets/Level Design/Maps)`.

### Optional: preview an extracted retail map

Double-click any scene under `Assets/Level Design/Maps/` to open it, choose **UCU Map Kit → Preview → Open Game-View Preview**, pick a **Mood** (such as *ArcticDayFrozen*), and click **Open**. Adjust camera position, rotation, and FOV in the preview window, or click **Save PNG…** to save a shot. Click **Close** when finished to leave the scene untouched.

![The Map Preview window, open on a retail map](images/r1-preview-window.png)

![A retail map in the preview, close to the ground](images/r1-preview-low.jpg)

![The same map from higher up](images/r1-preview-high.jpg)

*(Note: some Foggy moods render nearly black in the Editor preview; pick another mood if that happens, and check final lighting in UCU.)*

---

## Guide A: Make a new map

### Step A1: Create a map from the template

1. Choose **UCU Map Kit → New Map from Template…**.
2. Fill in the fields:

   ![The New Map from Template window](images/02-new-map-window.png)

   | Field | What to enter |
   |---|---|
   | **Map name (id)** | Internal ID and scene filename, e.g. `mapKit_myFirstMap`. Letters, numbers, and underscores only; no spaces and no `"template"`. |
   | **Display name** | Name shown in UCU's map list (generated from the ID if left blank). |
   | **Biome** | Picks terrain textures and mood pool (must match a biome you extracted in step 1.6). |
   | **Terrain size (m)** | Width in metres (`2048` is standard; must be a power of two ≥ 256). |
   | **Heights** | `Flat`, `Noise`, a seeded shape (`Hills`, `Valley`, `Ridges`, `Basin`), or a 16-bit `Heightmap`. |
   | **Mood** | Leave blank for `DefaultMood`. |

3. Click **Create**. The scene saves to `Assets/MapKitMaps/<map name>/<map name>.unity` and opens automatically.

The template creates two encounter layers under `EncounterLayerParent`:
- `encGeneral_Battle` (`SimpleBattle`, for career contracts)
- `encArena_Skirmish` (`ArenaSkirmish`, puts the map in the Skirmish list and is what **Test Map in UCU** launches)

![The Hierarchy of a new map, with the encounter layer selected](images/02-hierarchy.png)

![The Inspector with the encounter layer selected](images/02-inspector-layer.png)

**You should see:** `UCU Map Kit: created Assets/MapKitMaps/<map name>/<map name>.unity` in the Console and no red errors (`Applying mood [NO MOOD SELECTED]` is harmless).

![The Console after Create](images/02-console-created.png)

### Step A2: Frame the map and open Encounter mode

1. Click `terrain_instance_x0_y0` in the Hierarchy, hover over the Scene view, and press **F**.
2. Choose **UCU Map Kit → Mode → Encounter** (or **Alt+Shift+4**).

**You should see:** the **UCU Map Kit** overlay in the Scene view with a **Layer** dropdown, blue and red lance circles, and a yellow play-area rectangle.

### Step A3: Shape the ground

To start from an external heightmap (World Machine, Gaea, GIS), run **UCU Map Kit → Import Heightmap…** first (16-bit greyscale PNG or headerless RAW; base height defaults to 190 m, matching typical retail elevation). Do this before moving lances or placing objects, because objects keep their existing heights.

To sculpt in Unity:

1. Select `terrain_instance_x0_y0` in the Hierarchy.
2. In the Inspector's **Terrain** component, click the second toolbar icon (mountains + brush) and choose a brush from the dropdown: **Sculpt/Noise** (hills and rough ground), **Erosion/Hydraulic** (water-worn channels), or **Stamp Terrain** (presses a brush shape directly into the ground; start at low strength).
3. Pick a brush shape and adjust **Brush Size** (metres) and **Brush Strength**. Shortcuts in the Scene view: hold **S** + drag sideways for size, **A** + drag for strength, **D** + drag for rotation.
4. Drag across the terrain to sculpt (**Ctrl+Z** undoes a stroke), then save with **Ctrl+S**.

![The Terrain component with the Sculpt/Noise brush selected: the brush list and the Stroke settings](images/03-terrain-tools.png)

**You should see:** terrain rising and falling under the brush, with **Ctrl+Z** cleanly undoing strokes.

### Step A4: Position lances and the play area

1. Open **Encounter mode** (**Alt+Shift+4**) and choose the layer to edit in the **Layer** dropdown (`encArena_Skirmish` for Skirmish testing, `encGeneral_Battle` for career).
2. Click **Frame** next to `Player1LanceSpawner`.
3. Drag the square handle at the lance's centre (all four spawn points follow and snap to the hex grid and ground on release), or drag the ring to rotate. You can also type exact **X**, **Z**, and **Facing** values in the handle box.
4. Select `EncounterBoundaryRect` and drag its side handles (or type **West/East/South/North**) to resize the play area.
5. Save with **Ctrl+S**.

**You should see:** both lances standing on the ground inside the yellow play area and outside the 50 m map-edge band.

### Step A5: Paint terrain types (optional)

Terrain types tell the game where water, forest, rough ground, roads, and impassable areas are.

1. Switch to **UCU Map Kit → Mode → Terrain Types** (**Alt+Shift+2**) to view the 4 m cell overlay, play area, and 50 m edge band.
2. Click **Paint Terrain Type** (**Alt+Shift+T**), choose a type (**Shift+1** to **Shift+8**: Water, Deep water, Forest, Rough, Road, Impassable, Custom, Clear), and drag in the Scene view.
3. Under **Derive from the map**, you can also preview and apply **Forest from trees** or **Water below height**.
4. Save with **Ctrl+S** to write the mask PNGs.

**You should see:** painted cells coloured on the overlay and updated cell counts in the legend.

### Step A6: Place objects (optional)

1. Open **UCU Map Kit → Objects…** (**Alt+Shift+3**).
2. Filter by **Rocks**, **Structures**, **Water**, **Decals**, **Lights**, or **Groups**, or type in the search box.
3. Drag an item into the Scene view (or select it and click in the scene). Tick **Random rotation** or **Random scale** for natural variation.
4. To reuse a cluster of props, select them in the Scene view, enter a **Group name**, and click **Save selection as group**.

**You should see:** objects placed on the ground in the Scene view. (If the palette is empty, extract at least one retail map in step 1.6.)

### Step A7: Name the map and pick an icon (optional)

Open **UCU Map Kit → Map Settings** (**Map** tab). Set **Display name**, **Biome**, **How often it is picked**, **Map tags**, and optionally choose a custom PNG for **Preview picture** (otherwise Build Mod renders an overhead Skirmish icon automatically).

Continue to [Part 2: Check, build, and play](#part-2-check-build-and-play).

---

## Guide B: Clone a retail map

Complete Part 1 first with both **Taiga River** and **Split River** extracted (step 1.6).

### Step B1: Save a copy under your own map ID

1. Open `Assets/Level Design/Maps/mapGeneral_taigaRiver_iTnd/mapGeneral_taigaRiver_iTnd.unity`.
2. Choose **File → Save As** and save into `Assets/MapKitMaps/<your id>/<your id>.unity` (no spaces, no `"template"`).

The kit copies `<your id>_terrain.asset` beside your scene and writes `<your id>_layer-links.json` recording the source retail map. Every static-batched rock and building was already split into movable objects during extraction.

**You should see:** `<your id>_terrain.asset` and `<your id>_layer-links.json` next to your scene in the Project window.

### Step B2: Add an ArenaSkirmish layer

Most campaign/career retail maps have no `ArenaSkirmish` layer, so they will not appear in Skirmish without one.

1. Choose **UCU Map Kit → Add Contract Layer…**.
2. Set **Contract type** to **ArenaSkirmish** and **Copy from** to **Split River**.
3. Click **Add layer**, then save (**Ctrl+S**).

**You should see:** `Added … (ArenaSkirmish) from …` in the window. Map Check will show one expected `SplatMapInfo` error until step B4 rebuilds the terrain-type masks.

### Step B3: Adjust lances, terrain, and objects

Follow [Step A4](#step-a4-position-lances-and-the-play-area) on the new `encArena_Skirmish` layer to inspect or move the copied lances, and optionally sculpt ground ([Step A3](#step-a3-shape-the-ground)) or place objects ([Step A6](#step-a6-place-objects-optional)). Wait until after step B4 before painting terrain types.

### Step B4: Rebuild terrain-type masks from retail

Extracted retail maps do not carry editable terrain-type masks until you regenerate them from retail's exported data.

1. Choose **UCU Map Kit → Setup → Rebuild Terrain-Type Masks from Retail**.
2. Save the scene (**Ctrl+S**).
3. Paint any terrain-type changes you want ([Step A5](#step-a5-paint-terrain-types-optional)).

**You should see:** `UCU Map Kit: wrote 7 masks …` in the Console, seven `<your id>_mask_*.png` files beside your scene, and the `SplatMapInfo` error gone from Map Check.

### Step B5: Rename the map

Open **UCU Map Kit → Map Settings** and change **Display name** so your copy has its own name in the map list.

Continue to [Part 2: Check, build, and play](#part-2-check-build-and-play).

---

## Part 2: Check, build, and play

Make sure your map scene is open and saved (**Ctrl+S**).

### Step 2.1: Run Map Check

Choose **UCU Map Kit → Map Check** (**Alt+Shift+5**).

- **Errors** stop Build Mod and must be fixed.
- **Warnings** are listed for review and do not stop the build. (Cloned retail maps often carry a few inherited warnings such as `source-map-link` or `trees-outside-forest`; leave `trees-outside-forest` alone on clones unless you want to repaint retail's forest mask.)
- Entries with a **Fix** button repair the problem in one Undo step; save the scene afterward.

**You should see:** zero errors (`no problems found` on a clean template map).

### Step 2.2: Export map data (optional)

Build Mod runs export automatically. To inspect the exported files by themselves, run **UCU Map Kit → Export Map Data**. Files land in `<project>\MapKitOutput\<map name>\`.

![The Console after Export Map Data](images/05-export-console.png)

### Step 2.3: Build Mod and test in UCU

1. Save the scene (**Ctrl+S**).
2. Open the **Map Kit** window's **Build** tab (**UCU Map Kit → Test Map Settings**) and set **UCU install folder** to `<UCU>` (the line below should say `BattleTech.exe found.`).
3. Click **Test Map in UCU** (or run **UCU Map Kit → Build Mod…** if you only want to build without launching the game).

Build Mod runs six steps: validates the ID, checks and exports map data, creates the 542×305 Skirmish icon, builds the LZ4-compressed asset bundle (temporarily stripping unmodified retail shaders, textures, and static meshes and writing `mapkit-hydration.json`, then restoring your project files), writes `mapkit-map.json`, and writes `mod.json`.

**Test Map in UCU** then copies your mod and `MapKitLoader` (0.7.0+) into `<UCU>\Mods` and launches UCU with `-ucuMap <map name>`. The game skips the intro and loads straight into Skirmish on your map. (To pick a specific Skirmish layer, mood, or lances, open **What the test starts** before clicking the button.)

4. Play a turn to verify spawns, cover, movement, and visuals, then quit the game.
5. Back in the **Build** tab, check **After the game** for any warnings or errors from `MapKitLoader.log` and MissionControl's log.

**You should see:** your map loaded in combat with sharp retail art, and `… was registered and the mission began.` under **After the game**.

### Step 2.4: Install by hand (optional)

To test on another machine or launch UCU manually:

1. Copy `<project>\MapKitOutput\_loader\MapKitLoader\` into `<UCU>\Mods\MapKitLoader\` (once per install).
2. Copy `<project>\MapKitOutput\<map name>\` into `<UCU>\Mods\`.
3. Launch UCU and choose your map in **Skirmish**, or start `BattleTech.exe -ucuMap <map name>`.

### Step 2.5: Share your map (Release zip)

In the **Build** tab under **Release zip**, select your built map (or map package) and click **Make release zip**. Share `<project>\MapKitOutput\_release\<name>.zip`: it packages your map, `MapKitLoader`, and `INSTALL.txt` together.

---

## If something goes wrong

Check the Unity Console first; red lines name the failing step. If you use an AI assistant with the [MCP server](mcp.md), you can ask it to run the doctor and read the logs.

### Setup stopped early

| Message | Fix |
|---|---|
| `Not a UCU install: …Assembly-CSharp.dll is missing.` | Point `-Ucu` at your UCU folder (not retail). |
| `… has no Mods\ModTek` | Enable *Mod support* in UCU's launcher (step 1.2). ModTek 4.x is not supported. |
| `The .NET SDK (dotnet) is not on PATH` | Install the .NET 10 SDK and open a new PowerShell window. |
| `Not a BATTLETECH install: …` | Point `-Retail` at your retail install (not UCU). |
| `The project is not a Unity 7000.0.0b2 project` | Recreate the project with Unity `7000.0.0b2`. |
| `Setup runs once, on a new project…` | Use a new folder, or run `setup/update-project.ps1` to update an existing project. |
| `Run setup from a kit folder outside the project` | Move the kit folder outside `<project>`. |
| `ilspycmd is not installed` / wrong version | Run `dotnet tool install -g ilspycmd --version 9.0.0.7889`. |
| `ilspycmd did not start` | Install the **.NET 8 runtime** (step 1.1). |
| `SETUP FAILED at the first compile` | Open the log printed in `mapkit-work\logs` to see the compiler error. |

### Map Check entries

| Entry | Fix |
|---|---|
| `… is outside the play area` / `in the 50 m map edge band` | Move the spawn inside the yellow play area and at least 50 m from the map edge (step A4). |
| `… is in water` / `on impassable ground or deep water` | Move the spawn or repaint the terrain type (step A5). |
| `… has N spawn points on M different hexes` | Spread the four spawn points onto distinct hexes (**Snap to hex and ground** in the lance Inspector helps). |
| `The map has no display name` | Set **Display name** in **Map Settings** (step A7). |
| `… is inside …` | Move the marker or prop (a zone centred on a base building is normal; leave it). |
| `Terrain … has no SplatMapInfo` (on a clone) | Run **Rebuild Terrain-Type Masks from Retail** (step B4) and save. |
| Shared-asset entry with **Fix** | Click **Fix** so the clone gets its own terrain/masks, then save. |

### Build Mod or Test Map stopped

- **Unsaved changes:** press **Ctrl+S** and run again (Map Check **Fix** buttons modify the scene).
- **Map Check errors:** resolve every Error in the **Check** tab and save.
- **Invalid map ID:** rename the scene file so it has no spaces and does not contain `"template"`.
- **Missing ModTek 5 or .NET SDK:** check steps 1.1 and 1.2.

### Map does not appear or load in UCU

Open `<UCU>\Mods\MapKitLoader\MapKitLoader.log`:
- **Map missing from Skirmish list:** verify `<UCU>\Mods\<map name>\mod.json` and `<UCU>\Mods\MapKitLoader\MapKitLoader.dll` both exist, and that the map has an `ArenaSkirmish` layer.
- **Missing textures/meshes or `HYDRATE_MISSING`:** verify `MapKitLoader` is version `0.7.0` or newer (older loaders cannot read `mapkit-hydration.json` or shared pack bundles).
- **UCU updated and Editor errors appear:** close Unity and run `setup/update-project.ps1 -Project "<project>" -Ucu "<UCU>"`.
- **Baked road is invisible on a template map:** paint the terrain with a non-road texture layer before baking the road.
- **Ambush never triggers:** confirm the player lance spawner has the `player_unit` encounter tag.
