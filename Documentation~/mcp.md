# The Map Kit for AI assistants (MCP server)

The kit has an MCP server: a small program that lets an AI assistant, such as Claude Desktop or Claude Code, use the kit for
you. You ask in plain words ("is my map installed?", "move the enemy lance to the hill north of the river", "why didn't my
patrol start?") and the assistant calls the kit's own functions, reads the results and the game's logs, and tells you what
it found.

It works in two layers:

- **Without Unity.** The assistant can check your machine and project, list your maps, built mods and what is installed in
  UCU, read, check, save and send mission layouts, list the scenario modules your UCU install has, check facility maps and
  contracts, start UCU on your map and read the loader's and MissionControl's logs for it. Unity can be closed.
- **With the Unity Editor (the bridge).** With your kit project open and the bridge turned on, the assistant can also
  describe the open map, run Map Check and its fixes, move lances, resize the play area, place objects, build the mod and
  run Test Map in UCU. Each change is one Undo step, so Ctrl+Z takes it back.

The assistant asks before it calls a tool, unless you told your client to allow it. Read what it is about to do.

## What you need

- The kit's usual prerequisites ([README](../README.md#prerequisites)). The server needs only the **.NET SDK 10 or later**,
  which the kit already asks for. It needs no Node, no Python and no internet after it is built once.
- An MCP client: Claude Desktop, Claude Code, or another client that runs local (stdio) MCP servers.
- For the bridge: your kit project, set up for Unity 7000.0.0b2 and UCU 3.1.12-2B.

## Install it

1. Build the server once. In PowerShell (it downloads the server's packages from NuGet the first time):

   ```
   powershell -NoProfile -ExecutionPolicy Bypass -File "<kit folder>\Mcp~\install.ps1" -Project "<your kit project>" -Ucu "<UCU install>" -Retail "<retail BATTLETECH install>"
   ```

   `<kit folder>` is the kit you downloaded, or `<your kit project>\Packages\com.ucu.mapkit`. `-Retail` is optional; the
   doctor uses it. The script builds `Mcp~\MapKitMcp\bin\Release\net10.0\MapKitMcp.dll` and prints the two snippets below
   with your paths filled in. It changes no client's settings itself.

2. Add it to your client.

   **Claude Code**, in a terminal:

   ```
   claude mcp add mapkit -- dotnet "<kit folder>\Mcp~\MapKitMcp\bin\Release\net10.0\MapKitMcp.dll" --project "<your kit project>" --ucu "<UCU install>"
   ```

   **Claude Desktop**: open *Settings → Developer → Edit Config*, add this to `claude_desktop_config.json` (keep anything
   already there, and write every `\` in a path as `\\`), save, and restart Claude Desktop:

   ```json
   {
     "mcpServers": {
       "mapkit": {
         "command": "dotnet",
         "args": ["C:\\path\\to\\kit\\Mcp~\\MapKitMcp\\bin\\Release\\net10.0\\MapKitMcp.dll",
                  "--project", "C:\\path\\to\\your\\project",
                  "--ucu", "C:\\path\\to\\UCU"]
       }
     }
   }
   ```

   Another client: run `dotnet <that dll>` with the same arguments over stdio.

3. Ask the assistant to "run the Map Kit doctor". It checks the server's settings, your project, your UCU install,
   `MapKitLoader`, MissionControl, the .NET SDK and Python, and runs the kit's own doctor (`setup/doctor.ps1`) too.

The server's settings are its arguments: `--project` (your kit project), `--ucu` (your UCU install), `--retail` (your retail
install, for the doctor only) and `--kit` (the kit folder; by default the one the server was built in). The environment
variables `MAPKIT_PROJECT`, `MAPKIT_UCU`, `MAPKIT_RETAIL` and `MAPKIT_KIT` work too. Without `--project`, a server built
inside `<project>\Packages\com.ucu.mapkit` uses that project. Without `--ucu`, it uses the UCU install set in the Map Kit
window's *Build* tab, if Unity saved one on this machine. The assistant cannot change these settings: they are yours.

To update, update the kit and run `install.ps1` again.

## Turn on the bridge

The bridge is off until you turn it on, and it turns itself off when Unity closes.

1. Open your kit project in Unity and open your map scene.
2. Choose **UCU Map Kit → AI Assistant Bridge → Turn On**. The Console says which local port it listens on.
3. Ask the assistant for the "editor status": it should name your project and the open scene.

**Turn Off** in the same menu stops it at once. While a tool runs, the Editor is busy, as when you press the button
yourself; Build Mod and Test Map can take many minutes.

## Tools

Every tool returns its result as JSON (the MCP `structuredContent`), and a failure as an error result whose message says
what to do. Inputs named `map` are a map id: the scene's file name, such as `mapKit_depot`.

### Without Unity

| Tool | Inputs | What it returns | Writes |
|---|---|---|---|
| `doctor` | none | The server's settings and where each came from; checks of the project, the Unity version, the UCU install (`BattleTech.exe`, `Managed`, ModTek 5), `MapKitLoader` and its version against the kit's, MissionControl, the .NET SDK, Python and the bridge; the text and exit code of the kit's `setup/doctor.ps1`. | nothing |
| `list_maps` | none | Each map scene under `Assets/MapKitMaps`: id, scene path, its mission layouts, whether Build Mod has built it, and whether and where it is installed in UCU. | nothing |
| `list_built_mods` | none | Each folder in `MapKitOutput`: a map, a map package or the loader; its maps, `mapkit-map.json` (name, biome, layers with contract types), the kit line (`MapKitUnity`), file count and time. | nothing |
| `list_installed_mods` | none | Each folder in `<UCU>\Mods`: name, enabled, kit maps in it, `mcData` contents; plus ModTek, `MapKitLoader` (installed version, and the kit's) and MissionControl. | nothing |
| `list_mission_layouts` | `map` | Each layout of the map: id, name, counts of spawns, patrols, zones and modules, a read error if any, and how many backups it has. | nothing |
| `read_mission_layout` | `map`, `id` | The layout as the kit reads it, its file, and its backups. | nothing |
| `validate_mission_layout` | `map`, and `id` or `layout` (the layout's JSON) | `problems`: the kit's own checks (`MissionLayouts.Problems`), word for word. `notChecked`: the checks that need the open scene, which are the lance spawner GUIDs and the one-encounter-layer rule; run `map_check` with the Editor for those. `moduleProblems`: with a UCU install, what MissionControl would refuse in the layout's modules (an unknown module or parameter, a missing value, a reference to an item the layout lacks). | nothing |
| `write_mission_layout` | `map`, `layout` (JSON) | The file written, and the backup made. It saves as the Mission Layouts window's **Save** does: the map name is set from the scene, the old file is copied to `missionLayouts/backups~` when it changes, and ten backups are kept. It refuses an id other than letters, numbers, `-` and `_`, and a layout the kit could not read back. Unity can be open: it imports the changed file. If the Mission Layouts window is showing that layout, press **New** there and pick the layout again before you edit it, or the window's next **Save** puts its older copy back. | `<map folder>/missionLayouts/` |
| `send_mission_layout` | `map`, `id` | The file written. It copies the saved layout into the installed map's mod, as **Send to game** does: `Mods\<map>\mcData\missionLayouts\`, or a package's `mcData\missionLayouts\<map>\`. Restart the game to use it. | `<UCU>\Mods` |
| `list_scenario_modules` | none | Every scenario module MissionControl would load from your install, in its order: key, file, mod, description, each parameter with its default (and whether a contract must set it), and duplicates or files it could not read. | nothing |
| `list_facility_maps` | `map` (optional) | The facility maps (UCP-Maps) installed mods list as `UcpFacilityMap`, each checked, and node ids used twice on one map. | nothing |
| `validate_facility_map` | `path` or `json` | The facility map's summary and every problem against [UCP-Maps' format](https://github.com/BATTLETECH-Unofficial-Community-Update/UCP-Maps/blob/main/docs/facilities.md): unknown or missing fields, duplicate ids, links to no node, and the rules for jamming, fire, overheating, sabotage, lights and IFF windows. | nothing |
| `list_contract_overrides` | `map` | The contract files of the map's built mod and installed mod: id, contract type, the map tag it requires, and its MissionControl block. | nothing |
| `validate_contract_override` | `path` or `json`, `map` (optional) | The contract's id and type, the map it is bound to, and the problems MissionControl would find in its `MissionControl` block: a layout the map lacks, an unknown module or parameter, a missing value, two modules with one `Id`, a reference to an item the layout lacks. | nothing |
| `start_game` | `map`, `contract` (optional), `skip_first_run_notices` (default true) | Starts `<UCU>\BattleTech.exe -ucuMap <map> [-ucuContract <contract>]`, as Test Map in UCU does, and returns its process id. It refuses when the map is not installed, `MapKitLoader` is missing or older than the kit's, or the game is already running. It does not pick a mood or lances; `test_map` does, from the *Build* tab's choices. | starts the game |
| `read_loader_log` | `map` (optional), `max_lines` (default 200) | `MapKitLoader.log`: the lines about that map and the loader's own lines (patch, scan, launch), the last `max_lines` of them, and a summary: map registered, layers registered, skipped and why, launch stopped and why. | nothing |
| `read_missioncontrol_log` | `map` (optional), `max_lines` (default 200), `scenario_lines` (default true) | MissionControl's `output.log`: lines naming the map, its contracts or its mod, plus every scenario-module and layout-loading line when `scenario_lines` is on, with their stack traces; and how many of them look like errors. That count matches words in the line (`ERROR`, `Exception`, `Could not`), so it is approximate. | nothing |

### With the Editor (bridge)

These need the bridge on. Without it, each returns an error that says so, and `editor_status` lists them as disabled.

| Tool | Inputs | What it returns |
|---|---|---|
| `editor_status` | none | Whether an Editor is connected, its Unity version, project and open scene, the bridge's commands, and the tools that are disabled without it. |
| `describe_map` | none | The open map: scene, terrain size, encounter layers (active, contract type), each layer's lances (GUID, team, position, facing, unit spawn points), regions (position, radius), objectives (title, required), contract objectives and play area (centre, size, edges); the terrain-type cell counts. |
| `map_check` | none | Map Check's entries, numbered: severity, check, message, detail, target and, where one exists, what its Fix does. |
| `map_check_fix` | `index`, `check` | Runs Map Check, then the Fix of entry `index` if it still is the `check` the assistant saw; returns the new entries. One Undo step. |
| `list_objects` | `kind` (`All`, `Rocks`, `Structures`, `Water`, `Decals`, `Lights`, `Groups`), `filter` (optional), `max` (default 50) | The Objects palette's entries: prefab path, name, kind. `Groups` are the groups you saved in the palette. |
| `move_lance` | `lance` (GUID or name), `x`, `z`, `facing` (optional, degrees) | Moves the lance and its spawn points as a typed position does in Encounter mode, snapped to the hex grid and the ground; returns where it ended up. One Undo step. |
| `set_play_area` | `west`, `east`, `south`, `north` (each optional, world metres), `layer` (optional) | Moves those edges of the layer's play area as the Encounter-mode handles do: the centre lands on HBS's 4 m step, so an edge can end up to 4 m from the number given; returns the new edges. One Undo step. |
| `place_object` | `prefab` (path from `list_objects`), `x`, `z`, `yaw` (default 0), `scale` (default 1) | Places the prefab on the surface below x, z, as the Objects palette does, with new encounter GUIDs; returns its name, path and position. A group places all its objects and returns the first. One Undo step. |
| `build_mod` | `save_scene_first` (default false) | Build Mod's result: the map, the output folder, each step, the files, or the step it stopped at and why. |
| `test_map` | `save_scene_first` (default false) | Test Map in UCU's result: each of its seven steps, or the one it stopped at and why. It uses the UCU install set in the Map Kit window's *Build* tab, and the layer, mood and lances chosen there under **What the test starts**. |

### Planned bridge tools

Designed, not built yet:

| Tool | Inputs | Kit function it calls |
|---|---|---|
| `overhead_picture` | `grid` (bool), `size` (pixels) | A top-down render of the play area like Build Mod's icon, with the hex grid and the lances drawn, returned as an image. |
| `terrain_at` | `x`, `z` | The height (`Terrain.SampleHeight`) and the terrain type of the game's cell there (`TerrainTypesView.CellAt`). |
| `paint_terrain_type` | `type`, `shape` (`circle`, `rect`, `polygon`), its points, `erase` (bool) | `TerrainTypePaint.Apply` on the cells inside the shape. |
| `add_road` | `points`, `width` | `Roads.AddRoad`, then the knots, then `Roads.Bake`. |
| `add_contract_layer` | `contract_type`, `source_map` (optional) | `ContractLayers.Index` and `ContractLayers.Add`. |
| `add_ambush` | `x`, `z` | `EncounterScripting.AddAmbush`. |
| `add_dialogue` | `play` (when it plays), `lines`, `objective` (optional) | `EncounterScripting.AddDialogue`. |
| `rebuild_foliage` | `seed` (optional) | `Foliage.Read` and `Foliage.Rebuild`. |
| `new_map_from_template` | `id`, `biome`, `size`, `mood` | `TemplateGenerator.Generate`. |
| `extract_retail_map` | `map` | `RetailExtraction.Start`; long, so it returns at once and `extraction_status` reads `RetailExtraction.Current`. |

## What has been tried

- The server's 34 tests pass (`dotnet test Mcp~/MapKitMcp.Tests`). They run the tools against made-up projects, installs
  and logs, with no Unity and no game.
- The bridge compiled in a Unity 7000.0.0b2 kit project and ran in a batch-mode Editor, on a test scene with flat
  terrain and the template's encounter layers. The server drove it through the MCP C# SDK's own client: `editor_status`,
  `describe_map`, `move_lance` (one Undo put back the position and the facing), `set_play_area`, `map_check`,
  `build_mod` (it stopped at Map Check, as it should on that scene) and `list_objects` on an empty palette. A stale
  `map_check_fix` entry, an unknown lance and an unknown prefab were each refused with a message. Quitting the Editor
  deleted `bridge.json`.
- Not tried yet: the server in Claude Desktop, Claude Code or any other chat client; `test_map`; `map_check_fix` on a
  real Fix; `place_object` with a real prefab or a group; `list_objects` on a filled palette; and `start_game` and the
  two log readers against a real UCU install.

## Security

- **Local only.** The server talks to its client over stdio. The bridge listens on `127.0.0.1` only, on a port the system
  picks, and only while you have it turned on. Neither makes any other network connection, and neither sends anything
  anywhere: no analytics, no telemetry. The kit's rule is that it makes no network call; this loopback listener is the one
  exception, approved by Sam on 2026-12-23.
- **The bridge needs a token.** Each Unity session makes a new random token and writes it, with the port, to
  `<project>\Library\MapKitBridge\bridge.json`; Turn Off and quitting Unity delete that file. A program that cannot read
  your project folder cannot use the bridge. A program that runs as you can, as it could already open and change your
  project; the bridge adds no access beyond that.
- **Typed tools only.** Every tool has fixed inputs and calls one of the kit's own functions. There is no tool that runs
  code, a script or a shell command, so the assistant can do only what the tables above list.
- **Where it writes.** Mission layouts under your maps' `missionLayouts` folders (with backups); the installed map's mod
  under `<UCU>\Mods`; and, through the bridge, what the kit's own buttons write (the open scene, with Undo, and
  `MapKitOutput`, and `<UCU>\Mods` for Test Map). It never writes to your retail install or to UCU outside `Mods`.
- **Where it reads.** Your project, the kit, your UCU install's `Mods` folder and the two logs. `validate_facility_map` and
  `validate_contract_override` read a `path` only inside your project or `<UCU>\Mods`.
- **What it starts.** `BattleTech.exe` from your UCU install (`start_game`), `dotnet --list-sdks`, Python's version check
  and the kit's `setup/doctor.ps1` (`doctor`). Nothing else.
- **Ids are checked.** A map id or layout id must be letters, numbers, `-` and `_`, so no input can point a write outside
  those folders.
- **Your client decides.** MCP clients ask you before a tool runs unless you allowed it. The read-only tools say so in their
  annotations; `write_mission_layout`, `send_mission_layout`, `start_game` and the bridge's editing tools do not.

## When something fails

Ask the assistant. It can run `doctor`, read the logs for your map, and check your layouts, modules and contracts. A few
things it cannot see: what is on screen in the game, and anything the bridge has no tool for yet. For those, tell it what
you see.

## For kit developers

The server is `Mcp~/MapKitMcp` (C#, .NET 10, the official MCP C# SDK `ModelContextProtocol` 2.5.0, which speaks MCP
2026-07-28 and 2025-11-25). It reads and writes mission layouts with Newtonsoft.Json and the same classes and settings as
`Editor~/MissionLayout.cs`, so its files are byte for byte the kit's. When you change that file, change
`Mcp~/MapKitMcp/Core/MissionLayoutFile.cs` with it. Its tests are `Mcp~/MapKitMcp.Tests` (`dotnet test Mcp~/MapKitMcp.Tests`);
they need no Unity, UCU install or network after the first restore. The bridge is `Editor~/McpBridge.cs` (listener, menu,
main-thread queue) and `Editor~/McpBridgeCommands.cs` (the commands); the wire format is one JSON line each way:
`{"protocol", "token", "command", "args"}` and `{"ok", "result"}` or `{"ok": false, "error"}`. `protocol` is 1 on both
sides (`McpBridge.Protocol`, `BridgeClient.Protocol`); change both when a command's inputs or outputs change.

A new bridge tool is three pieces: a command in `McpBridgeCommands.cs` that calls the kit's function inside one Undo
group, a method in `Mcp~/MapKitMcp/Tools/EditorTools.cs`, and its name in `BridgeClient.EditorTools`. The planned tools
above name the function each one calls.

The server is for modders' assistants. It does not replace the team's Hera harness, and it has no tool that runs code.
