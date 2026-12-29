# Using an AI assistant (MCP server)

The Map Kit includes a local MCP server so Claude Desktop, Claude Code, or any stdio MCP client can inspect your project, validate layouts and contracts, read game logs, and (optionally) edit the open map in Unity.

It works in two layers:
- **Without Unity:** run the doctor, list maps and mods, read/validate/save/send mission layouts, inspect scenario modules, facility maps, and contract overrides, launch UCU on a map, and read `MapKitLoader.log` and MissionControl's log.
- **With Unity (AI Assistant Bridge):** when you turn the bridge on inside Unity, the assistant can also describe the open map, run Map Check and its fixes, move lances, resize the play area, place objects, run Build Mod, and run Test Map in UCU. Every edit is one Undo step (**Ctrl+Z** reverts it).

## Requirements

- **.NET 10 SDK** (already required by the kit). No Node or Python needed, and no internet after the first build.
- An MCP client that supports local stdio servers (such as Claude Desktop or Claude Code).
- For the Editor bridge: a Unity `7000.0.0b2` kit project.

## Install

1. Build the server once in PowerShell (downloads NuGet packages on first run):

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File "<kit folder>\Mcp~\install.ps1" -Project "<your kit project>" -Ucu "<UCU install>" -Retail "<retail BATTLETECH install>"
   ```

   `-Retail` is optional (used by `doctor`). The script builds `Mcp~\MapKitMcp\bin\Release\net10.0\MapKitMcp.dll` and prints ready-to-paste client snippets without modifying any client config.

2. Add the server to your client:

   **Claude Code:**
   ```powershell
   claude mcp add mapkit -- dotnet "<kit folder>\Mcp~\MapKitMcp\bin\Release\net10.0\MapKitMcp.dll" --project "<your kit project>" --ucu "<UCU install>"
   ```

   **Claude Desktop** (*Settings → Developer → Edit Config*, escape backslashes as `\\`, then restart):
   ```json
   {
     "mcpServers": {
       "mapkit": {
         "command": "dotnet",
         "args": [
           "C:\\path\\to\\kit\\Mcp~\\MapKitMcp\\bin\\Release\\net10.0\\MapKitMcp.dll",
           "--project", "C:\\path\\to\\your\\project",
           "--ucu", "C:\\path\\to\\UCU"
         ]
       }
     }
   }
   ```

3. Ask your assistant to run the Map Kit doctor to confirm everything connects.

You can also pass settings via `MAPKIT_PROJECT`, `MAPKIT_UCU`, `MAPKIT_RETAIL`, and `MAPKIT_KIT`. To update after pulling a newer kit, run `install.ps1` again.

## Turn on the Editor bridge

The bridge is off whenever Unity starts and shuts down when Unity closes.

1. Open your kit project and map scene in Unity.
2. Choose **UCU Map Kit → AI Assistant Bridge → Turn On** (the Console logs the local port).
3. Ask the assistant for `editor_status` to confirm it sees your open scene.

Choose **Turn Off** in the same menu to stop it immediately. While a bridge tool runs, the Editor is busy just as when you click a button yourself.

## Available tools

All tools return structured JSON. Map inputs take a map ID (the scene filename without `.unity`).

### Offline tools (Unity can be closed)

| Tool | Inputs | What it does | Writes |
|---|---|---|---|
| `doctor` | none | Checks server config, project, Unity version, UCU + ModTek 5, `MapKitLoader`, MissionControl, .NET SDK, Python, bridge status, and `setup/doctor.ps1`. | nothing |
| `list_maps` | none | Lists map scenes under `Assets/MapKitMaps`, their layouts, and build/install status. | nothing |
| `list_built_mods` | none | Lists built maps, packages, and loader under `MapKitOutput`. | nothing |
| `list_installed_mods` | none | Lists mods in `<UCU>\Mods` with enabled state, kit maps, `MapKitLoader` version, and MissionControl status. | nothing |
| `list_mission_layouts` | `map` | Lists a map's layouts, item counts, and backup counts. | nothing |
| `read_mission_layout` | `map`, `id` | Reads a mission layout JSON and lists its backups. | nothing |
| `validate_mission_layout` | `map`, `id` or `layout` | Runs layout and scenario-module validation (run `map_check` in Unity for scene spawner GUID checks). | nothing |
| `write_mission_layout` | `map`, `layout` | Saves a validated layout with automatic backup (keeps last 10). If the layout is open in Unity's Mission Layouts window, reselect it before editing there. | `<map>/missionLayouts/` |
| `send_mission_layout` | `map`, `id` | Copies a saved layout into `<UCU>\Mods` (same as **Send to game**). Restart UCU to load it. | `<UCU>\Mods` |
| `list_scenario_modules` | none | Lists every MissionControl scenario module, parameter, default, and load error in `<UCU>\Mods`. | nothing |
| `list_facility_maps` | `map` (optional) | Lists and validates `UcpFacilityMap` files in installed mods. | nothing |
| `validate_facility_map` | `path` or `json` | Validates a facility map against [UCP-Maps' format](https://github.com/BATTLETECH-Unofficial-Community-Update/UCP-Maps/blob/main/docs/facilities.md). | nothing |
| `list_contract_overrides` | `map` | Lists a map's built and installed contract files and their `MissionControl` blocks. | nothing |
| `validate_contract_override` | `path` or `json`, `map` (optional) | Checks a contract override's map tag, layout reference, and scenario modules. | nothing |
| `start_game` | `map`, `contract` (optional), `skip_first_run_notices` (default `true`) | Launches `<UCU>\BattleTech.exe -ucuMap <map>`. Refuses if the map or an up-to-date `MapKitLoader` is missing, or if the game is already running. | launches UCU |
| `read_loader_log` | `map` (optional), `max_lines` (default `200`) | Reads and summarizes `MapKitLoader.log` (registration, hydration, errors). | nothing |
| `read_missioncontrol_log` | `map` (optional), `max_lines` (default `200`), `scenario_lines` (default `true`) | Reads MissionControl's `output.log` filtered to the map and scenario modules. | nothing |

### Editor bridge tools (requires bridge on)

| Tool | Inputs | What it does |
|---|---|---|
| `editor_status` | none | Reports connection state, Unity version, project, open scene, and available bridge commands. |
| `describe_map` | none | Summarizes terrain size, encounter layers, lances, spawns, regions, objectives, play area, and terrain-type counts. |
| `map_check` | none | Runs Map Check and returns numbered entries with fix descriptions. |
| `map_check_fix` | `index`, `check` | Applies a Map Check **Fix** (one Undo step) if the entry still matches, then rechecks. |
| `list_objects` | `kind`, `filter` (optional), `max` (default `50`) | Lists **Objects** palette prefabs (`All`, `Rocks`, `Structures`, `Water`, `Decals`, `Lights`, `Groups`). |
| `move_lance` | `lance`, `x`, `z`, `facing` (optional) | Moves a lance and its spawn points, snapped to hexes and ground (one Undo step). |
| `set_play_area` | `west`, `east`, `south`, `north` (optional), `layer` (optional) | Moves play-area edges (snapped to HBS's 4 m grid, one Undo step). |
| `place_object` | `prefab`, `x`, `z`, `yaw` (default `0`), `scale` (default `1`) | Places a palette prefab or saved group on the surface below `(x, z)` (one Undo step). |
| `move_object` | `target`, `x`, `z`, `y` (optional), `yaw` (optional), `scale` (optional), `snap_to_ground` (default `true`) | Moves, turns, or scales an existing scene object by path or unique name (one Undo step). |
| `delete_object` | `target` | Deletes a scene object by path or unique name (one Undo step); refuses core map objects. |
| `set_obstruction` | `target`, `override_name`, `structure_hp`, `is_objective_target`, `building_def_id`, `fix_targetable` | Configures an `ObstructionGameLogic` and optionally adds a `Combatant`-layer (12) collider and terrain-cleared LOS points (one Undo step). |
| `edit_region` | `region`, `x`, `z`, `radius` | Moves and/or resizes a `RegionGameLogic`, snapped to HBS's hex grid and terrain (one Undo step). |
| `sample_terrain` | `x`, `z`, `radius` (default `0`) | Samples height, steepness, splat mask flags, and optional disk passability at `(x, z)`. |
| `export_recon_config` | `contract_id`, `x`, `y`, `z`, `yaw`, `pitch`, `fov`, `zoom`, `night_vision`, `allow_vehicle_perspective` | Writes `<map>/recon/<contract_id>_recon.json` with auto-populated callouts from scene objectives, runtime prefab props, and mission layout zones. |
| `send_data_only` | `save_scene_first` (default `false`) | Fast data-only update: exports encounter/terrain data, `mapkit-scene-extras.json`, facilities, map features, and mission layouts directly into `<UCU>\Mods` without rebuilding the AssetBundle. |
| `build_mod` | `save_scene_first` (default `false`) | Runs Build Mod and returns step output and generated files. |
| `test_map` | `save_scene_first` (default `false`) | Runs Test Map in UCU using the **Build** tab's install path and test options. |

## CLI-first mode (Hera-style terminal invocation)

`MapKitMcp` also runs directly as a CLI (no MCP client configuration or schema overhead) over the same offline tools and safe Unity Editor bridge:

```powershell
# List all offline + Editor tools and parameter signatures
powershell -File "<kit folder>\Mcp~\mapkit-cli.ps1" -List

# Check project config and Unity bridge connection
powershell -File "<kit folder>\Mcp~\mapkit-cli.ps1" -Status -Project "<your kit project>" -Ucu "<UCU install>"

# Invoke any offline or Editor tool directly (BOM-less JSON temp file)
powershell -File "<kit folder>\Mcp~\mapkit-cli.ps1" -Tool sample_terrain -Json '{"x":-435,"z":425,"radius":55}' -Project "<your kit project>" -Ucu "<UCU install>"
powershell -File "<kit folder>\Mcp~\mapkit-cli.ps1" -Tool send_data_only -Json '{"save_scene_first":true}' -Project "<your kit project>" -Ucu "<UCU install>"
```

Why CLI mode inside `MapKitMcp` instead of bundling `hera-agent-unity`: MapKit ships to community map makers on Unity `7000.0.0b2` with an opt-in, typed, Undo-backed bridge (no arbitrary `exec`) and 17 offline tools that run with Unity closed. Running CLI mode inside `MapKitMcp` gives terminal agents Hera's low-token direct-CLI workflow with zero extra Go binaries or Unity-version-pinned UPM packages while keeping full stdio MCP compatibility.

## Security

- **Local only:** the server communicates over stdio, and the Editor bridge binds only to `127.0.0.1` while explicitly turned on. Neither makes outgoing network calls or sends telemetry.
- **Per-session token:** Unity writes a fresh random token and port to `<project>\Library\MapKitBridge\bridge.json` when you turn the bridge on, and deletes it on **Turn Off** or quit.
- **Typed tools only:** there is no shell execution or arbitrary code-running tool. Every ID is validated (`A-Z`, `a-z`, `0-9`, `-`, `_`) so writes stay inside your project's layout folders, `MapKitOutput`, and `<UCU>\Mods`. Your retail install is never written to.
- **Client confirmation:** MCP clients prompt before write/action tools unless you explicitly approve them.
