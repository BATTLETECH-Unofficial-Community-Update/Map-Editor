# Developing the UCU Map Kit

For people who work on the kit itself. A modder needs only [README.md](README.md).

## Where things are

| Path | What it is | Who runs it |
|---|---|---|
| `Editor~/` | The kit's Editor scripts, C# source. `setup/install_editor_code.py` copies them to `<project>/Assets/MapKit/Editor` on setup and on update, where they compile into the project's `Assembly-CSharp-Editor` (Unity 7 compiles no asmdef-less package script); never edit the copy. | setup, Unity |
| `Runtime~/` | The components a modder puts on scene objects (`MapFeature.cs`). The same script copies them to `<project>/Assets/MapKit/Runtime`, where they compile into `Assembly-CSharp`: Unity attaches no component from an Editor folder. The game has none of these scripts, so Build Mod removes them from the bundled scene. | setup, Unity |
| `Editor/` | `TerrainTypesOverlay.shader` only. | Unity |
| `setup/setup-project.ps1` | The setup step a modder runs: packages, layer table, `csc.rsp`, `decompile.ps1`, `fix-artefacts.py`, `block-ns.py`, `urp-assets.py`, `MapKitSetup.cs`, the kit copy, the `MapKitLoader` build, the first compile. | modder |
| `setup/mapkit-common.ps1` | What the setup scripts share: the versions the kit is built for (`$MapKitUnityVersion` 7000.0.0b2, `$MapKitUcuRelease` 3.1.12-2B, `$MapKitIlspyVersion`, the pip pins), the doctor's checks, the `MapKitLoader` build and `ProjectSettings/MapKitGameCode.json`. Change a version here, not in the scripts that dot-source it. Setup's free-disk check is `$MapKitSetupFreeGB`, 5 GB: a new project measured 1.2 GB (Sam, 2026-12-23). ASCII only: Windows PowerShell 5.1 reads a `.ps1` without a BOM as ANSI. | setup scripts |
| `setup/doctor.ps1` | Read-only check of a machine (and, with `-Project`, of a set-up project) against the README's Prerequisites: one line per check with its fix. Exit 1: setup cannot run; exit 2: another group failed. Runs its programs from `%SystemRoot%`, never from the temp or project folder (a stray `inspect.py` in `%TEMP%` broke Python's `importlib.metadata`, and Unity 7 writes a `global.json` into a project that pins a .NET SDK). | modder |
| `setup/new-project.ps1` | The doctor's required checks, `Unity.exe -batchmode -quit -createProject`, a wait for `Packages\manifest.json`, then `setup-project.ps1`. | modder |
| `setup/update-project.ps1`, `setup/refresh_game_code.py` | Moves a set-up project to the kit folder the script is run from (setup steps 1, 2, 3, 5 and 7 again, then a batch compile); with `-Ucu`, also the game code (decompiled into the work folder, then copied in keeping each script's `.meta`, so scene references to game components survive) and `MapKitLoader`. Never step 6, which would reset the project's name. | modder |
| `setup/ucu-releases.tsv` | Each UCU release's `Managed/Assembly-CSharp.dll` SHA-512, from its public `ucu-manifest-u7.tsv`; names an install's release for the doctor and `MapKitGameCode.json`. Add a row for each UCU release the kit should name. | kit developer |
| `setup/fix-artefacts.py` | Repairs decompiler artefacts in the decompiled game code, one numbered rule per artefact with its `file:line` and reason (rule 7: puts back the `(int)` cast that the Unity 7 player assembly loses in an interpolated string, so the MetadataDatabase tag-set query names a number, not `Mood`; rule 8: puts back an object initializer on a type with init-only properties, which the decompiler prints as separate assignments that do not compile, `CS8852`, first seen in UCU 3.1's `AIAttackEvaluator.cs`). Idempotent. | setup |
| `setup/urp-assets.py` | Copies the synced URP assets (`setup/URP~/*.asset` + `.meta`: `UCU_URP_Asset`, the Deferred+ and portrait renderers, the default volume profile and URP's global settings) into the project's `Assets/URP`, then writes each decompiled `UCU.URP.*` script's `.meta` GUID from `setup/urp-script-guids.tsv`, so the renderer asset's feature list resolves. The data is synced from UCU's Unity 7 game project; the kit needs it synced. Stops when either file is missing. | setup |
| `setup/MapKitSetup.cs` | Project settings, D3D12 first; the project's name and company (`-Name`, `-Company`; `ProjectSettings/ProjectName.txt` is the title Unity Hub shows). Wrapped in `#if MAPKIT_SETUP` so it never compiles inside the package; setup stages a copy with the define. | setup |
| `setup/ProjectSettings~/TagManager.asset` | A copy of UCU's `Project/ProjectSettings/TagManager.asset`, kept current by the UCU sync (below). The `~` keeps Unity from importing it inside the package. | setup |
| `setup/URP~/`, `setup/urp-script-guids.tsv` | UCU's URP pipeline asset, both renderers, `DefaultVolumeProfile` and the URP global settings, with their `.meta`; and the namespace, class and GUID of each UCU URP runtime script. Synced from UCU (below). | setup |
| `setup/*.py`, `setup/*.ps1` called by `Editor~/RetailExtraction.cs` | The extraction chain (stage, export, embed, cut, import, delete). | Extract Retail Maps |
| `setup/to_webm.py`, `setup/repair_videoclips.py` | Old-project repairs a modder runs by hand with the Editor closed: `.m4v` billboard clips to VP8 `.webm` keeping each GUID; and clips extracted before the media-staging fix (KFIX5), whose media is put back under the clip's GUID, the urban scenes repointed, then converted. Both are idempotent. | modder |
| `setup/shader-set.tsv` | The kit's HBS shader set (77 rows: path, size, sha256, GUID, shader name, reason). The set is the kit's; sizes, hashes and names are rewritten by the UCU sync. | kit developer |
| `Shaders/Resources/hbs-shaders/`, `Shaders/Resources/urp-shaders/`, `Shaders/URP/` | UCU's recovered HBS shaders (URP versions), the URP feature shaders and bundle shims, the `BTUrp*.hlsl` includes and the feature computes. Synced from UCU (below), includes pointing at `Packages/com.ucu.mapkit/Shaders/URP/`. | Unity |
| `UCU-SYNC.tsv` | The UCU commit the synced files came from, and each synced file's size and sha256. | UCU sync |
| `Loader~/` | `MapKitLoader` source, built for `net10.0` with the .NET SDK's own reference pack (no Developer Pack). It references the Unity 7 UCU install's `Managed\Assembly-CSharp.dll`, `UnityEngine.CoreModule`, `UnityEngine.AssetBundleModule`, `UnityEngine.UI` and `Newtonsoft.Json` (`Managed` sits beside `BattleTech.exe`), and ModTek's `Mods/ModTek/lib/coreclr10/0Harmony.dll`. It skips a map whose `mod.json` lacks `"MapKitUnity": 7`. Setup step 8 builds it with `dotnet` into `<project>/MapKitOutput/_loader/MapKitLoader`; Test Map in UCU builds it the same way when the install has none or an older one, and keeps a newer one. The repository holds no built copy (P1c, still true for the repository: the .NET SDK is already required for `ilspycmd`, so an author's build step adds no prerequisite). Players get the author's build: the Build tab's **Release zip** (`ReleaseZip.cs`) puts it beside the map ([Shipping MapKitLoader](#shipping-mapkitloader)). | setup, Test map |
| `LoaderCheck~/` | A developer's check that a built `MapKitLoader.dll` resolves every type and member it uses in a UCU install (System.Reflection.Metadata; loads nothing): `dotnet run -c Release --project LoaderCheck~ -- <MapKitLoader.dll> <UCU install>`. Keep its `Reflected` list in step with the loader's `AccessTools`/`Field` calls. | kit developer |
| `assetripper-patches/` | Mapkit Asset Manager: AssetRipper 1.3.14 plus the kit's patches (stable GUIDs). Built by the user; the kit makes no network call. | user, once |
| `Mcp~/` | The MCP server for AI assistants (`MapKitMcp`, .NET 10, the official `ModelContextProtocol` SDK), its tests (`MapKitMcp.Tests`, `dotnet test`, no Unity or UCU install) and `install.ps1`, which builds it and prints the client settings. `Core/MissionLayoutFile.cs` mirrors `Editor~/MissionLayout.cs`: change them together. [Documentation~/mcp.md](Documentation~/mcp.md). | user, once |
| `Editor~/McpBridge.cs`, `Editor~/McpBridgeCommands.cs` | The AI assistant bridge: a loopback listener, off until its menu item turns it on, token-protected, running each typed command on the main thread as one Undo step. Copied into `Assets/MapKit/Editor` with the rest of `Editor~`. | Unity |

## Shipping MapKitLoader

Every kit map needs the `MapKitLoader` mod, and only one copy may run. A map's own folder does not hold it, so before the
release zip (which came with loader 0.5.0) a player who downloaded a map had no loader unless the author handed one over.

**What ModTek 5 does with several copies** (ModTek `ModDefsDatabase.InitModsLoop`, `LoadOrder.SortPaths`): it searches
`Mods` recursively for `mod.json` (`SearchModsInSubDirectories`, on by default), sorts the paths by depth and then
ordinally, keeps the first mod of each name and marks every later one `{duplicate n}`, disabled, with a load failure. So
`Mods\MapKitLoader` always wins over a copy nested in a map's folder; among copies at the same depth the first by folder
name wins, whatever its version.

| Option | For | Against | State |
|---|---|---|---|
| **Release zip**: Build tab, *Release zip* writes `MapKitOutput/_release/<mod>.zip` with `<mod>/`, `MapKitLoader/` (the project's build: `.dll` and `mod.json`) and `INSTALL.txt` | One download; nothing else changes; works with every UCU 3.x | Unzipping can replace a newer installed loader with an older one: Windows asks first, `INSTALL.txt` says to keep the newer, and loader 0.5.0+ logs it (below) | **Done** (`ReleaseZip.cs`) |
| Loader inside each map's folder (`Mods/<map>/MapKitLoader/`) | Unzip needs no care | Every map after the first adds a failed duplicate to the player's mod list; the copy that runs is the first by map name, not the newest; never seen when `SearchModsInSubDirectories` is off | Rejected |
| Versioned folder names (`Mods/MapKitLoader-0.5.0/`) | Copies never overwrite each other | Ordinal order runs the oldest (and `0.10` sorts before `0.9`); duplicates still listed as failures | Rejected |
| A built loader on the kit's release page, built by the kit developer against `$MapKitUcuRelease` | Players get it from one place; authors need no SDK for it | A binary per kit release to build and check; changes P1c; authors still need the SDK for setup | Not done |
| **UCU's launcher offers `MapKitLoader`** as an option the player turns on | One copy, updated with UCU, so a player who turned it on needs only the map | Needs a change in UCU, and a UCU release per loader change; the player has to turn it on, and the release zip still serves installs without it | Decided, not built (Sam, 2026-12-23: "an option on the launcher but not installed by default"). UCU work, not this repository |

**Loader 0.5.0 makes a mismatch visible.** Build Mod and Map package write `"MapKitLoaderVersion"` (the kit's
`Loader~/mod.json` version) into the mod's `mod.json`. At start the loader logs its own version
(`MAPKIT_LOADER`), every other `MapKitLoader` it finds under `Mods` (`MAPKIT_LOADER_OTHER`), a newer one that ModTek
passed over (`MAPKIT_LOADER_OLDER`, with what to delete), and each mod built for a newer loader than itself
(`MAPKIT_NEEDS_NEWER_LOADER`). Loaders before 0.5.0 ignore the field. Test Map keeps an installed loader that is newer than
the kit's, and builds one only when the installed one is missing or older.

**Loader 0.6.0 picks the test's mood and lances** in the lobby's own lists (`-ucuMood`, `-ucuPlayerLance`,
`-ucuEnemyLance`) and writes no setting itself. The lobby's Play then stores those lances as the player's last-used
Skirmish lances, as any Skirmish Play does. The loader does not put the earlier ones back (Sam, 2026-12-23).

**Is a loader built against one UCU 3.x build safe on another?** It binds by name and signature, on first use, to 124
types and members in `Assembly-CSharp`, `UnityEngine.CoreModule`, `UnityEngine.AssetBundleModule`, `Newtonsoft.Json`
(13.0.0.0) and ModTek's `0Harmony` (2.16.1.0 or later), plus 14 game members it reaches by name (12 until 0.6.0 added
the lobby's lance list and dropdown). Evidence, 2026-12-23: `LoaderCheck~` resolved all of them in UCU 3.1.10-2B, and 0.6.0
built there resolved all but `0Harmony` in a 3.1.12-2B player (`builds\win-3112-2B`, which has no ModTek; 139 references,
14 members). 0.5.0's 12 game members also resolved in
retail BATTLETECH's own `Assembly-CSharp` (only its older Newtonsoft failed), so the loader uses HBS's long-standing API, not
UCU's additions. In UCU's source, the 12 files that define that API changed between `v3.0.0-1B` and `v3.1.12-2B` only in
`MoodController.cs` (23 lines added, none removed). The check finds a real gap: run on Abilifier's DLL against retail it
reported the field UCU's build adds. So a build from any UCU 3.x release is expected to run on the others up to 3.1.12-2B;
not shown by running one build in another release's game. Run `LoaderCheck~` against each new UCU release (and add the
release to `setup/ucu-releases.tsv`); a Unity engine or .NET major change is the likeliest break.

## Add-ons

A mod with map data of its own can add to the kit without changing it. Its Editor scripts go in their own folder of the project, outside
`Assets/MapKit`, and register from an `[InitializeOnLoadMethod]`:

- `MapCheck.AddOnChecks`: a check, given the terrain and the list to add `MapCheckEntry` items to. An exception
  becomes an error entry, and the other checks still run.
- `BuildMod.AddOnSteps`: a build step, given the mod's folder and its `ModJson` before `mod.json` is written. It can copy files in
  and add to `Manifest` and `DependsOn`. A map package keeps both. An exception stops the build.

## Files synced from UCU

The kit draws its shaders and render settings from UCU (BTUCU-Internal, a private repository). They arrive one way, UCU →
this repository's `main` branch, through UCU's `tools/map-kit-dev/sync-map-editor.ps1`; `UCU-SYNC.tsv` lists every synced
file and the UCU commit it came from.

- **Edit them in UCU, not here.** The next sync overwrites a synced file and deletes one it no longer writes. Everything
  else here (Editor code, `Loader~`, setup, docs) is the kit's own and is edited here.
- **What syncs:** the paths in `UCU-SYNC.tsv`: `Shaders/Resources/hbs-shaders/` with `setup/shader-set.tsv`,
  `Shaders/Resources/urp-shaders/`, `Shaders/URP/`, `setup/URP~/`,
  `setup/urp-script-guids.tsv` and `setup/ProjectSettings~/TagManager.asset`. Adding a file is a request to the UCU side.
- **Which UCU commit:** the one the kit's target player release was built from, currently 3.1.12-2B (`UCU-SYNC.tsv` names
  both). The kit decompiles that player's `Assembly-CSharp`, so files from a newer UCU commit can name a renderer feature or
  script the player lacks, and it loads as a missing script.
- **Check what the sync leaves out.** After a sync, every `#include` in `Shaders/` and every shader named by the assets in
  `setup/URP~/` must resolve inside the kit or a Unity package. A new UCU renderer feature usually needs new rows in UCU's
  `tools/map-kit-dev/sync-list.tsv` (the 3.0.0-1B sync needed 13; the 3.1.12-2B sync needed none).
- **When:** when the kit moves to a new target player release, and when the kit asks for a new file. A sync is one commit
  on `main`, "Sync from UCU <sha>".
- **Pull requests:** a pull request here is reviewed and merged here. One that changes a synced file is copied back into UCU
  first (the contributor is credited there), or the next sync undoes it.

The kit's developer tooling that needs a UCU checkout (batch and Hera helpers, the KR chain, `refresh-kit-package.ps1`,
`install_shaders.py`) lives in UCU's `tools/map-kit-dev/` and is not part of this repository.

## Driving a kit Editor from an agent

- The MCP server (`Mcp~/`) and its bridge are for modders' assistants. The harness keeps using Hera; the bridge has no
  command that runs code, so it cannot stand in for `hera-call.ps1`.
- The bridge's `127.0.0.1` listener is the one exception to the kit's no-network rule (Sam, 2026-12-23): off until the
  user turns it on, loopback only, a new token each Unity session. Keep it that way; any other listener or outgoing
  connection needs a new ruling.
- `Editor~/McpBridgeCommands.cs` calls kit functions directly (`EncounterEdit`, `MapCheck`, `ObjectPalette`, `BuildMod`,
  `TestMap`, `TerrainTypesView`). When you change the signature or result of one of them, update the bridge command in
  the same change: `Editor~` is one assembly, so a bridge that no longer compiles stops every kit script. A change to a
  command's inputs or outputs also changes `Mcp~/MapKitMcp/Tools/EditorTools.cs` and, if it breaks old servers, the
  protocol number on both sides.
- MissionControl's scenario-module rules have two copies: `Editor~/ScenarioModules.cs` (Map Check, in Unity) and
  `Mcp~/MapKitMcp/Core/ScenarioModules.cs` (the server, no Unity). Change them together; a fixture test both run is
  planned.
- The Hera connector is a harness step, not part of the kit: `py -3 tools/build-probe/add-hera-connector.py <project>`
  adds it at the main project's pin. Add it only after setup's compile gate: the connector depends on
  `com.unity.nuget.newtonsoft-json`, and that dependency hid the kit's own missing Newtonsoft package until P1b's
  archive control ran without it (2,043 `error CS`).
- Capturing the Inspector through the internal `GUIView.GrabPixels` crashes a D3D12 Editor in
  `GfxDeviceD3D12Base::GrabIntoRenderTexture` (reproduced twice; the kit's own windows captured without a crash). The kit itself
  never calls it: launch the Editor with `-force-d3d11` for an Inspector capture only. A D3D11 capture needs its colours corrected.
- With two Editors open, name the kit one: `tools/hera-call.ps1 -Project <kit project> -Lease <slot> -Run <run>`.
- `RetailExtraction.Current` can read null after the import's domain reload; the end marker of a run is `done.json` in
  `MapKitOutput/retail-maps/`.
- Extraction step 4 failed on MAX_PATH once (a 263-character path with a 36-character project path, `LongPathsEnabled` 0);
  keep kit test projects on short paths.

## Testing a package change

The package is tested from a `git archive` of a commit of this repository, outside any checkout, so nothing can lean on a
repo (for uncommitted work, commit it in a scratch clone and archive that): a fresh 7000.0.0b2 project
(`Unity.exe -batchmode -quit -createProject <folder>`), `setup/setup-project.ps1` against a UCU install with `Mods\ModTek`
and a retail install, the batch compile (0 `error CS`, exit 0), the read-backs (graphics APIs D3D12 first; `ProjectName.txt`;
the URP pipeline asset on `GraphicsSettings` and on every quality level; standalone static batching off; the mesh buffer
target Raw; the Deferred+ renderer's feature list with no missing script), `MapKitLoader` built and its Init in a player's
ModTek log, one extraction of a `tundraFrozen` map, then **New Map from Template** and Map Check 0. The agents' harness for it is
`tools/build-probe/map-kit-package-leg.ps1` (in the UCU repository, not in the kit).

`setup/new-project.ps1` does the project creation and setup in one command, and `setup/update-project.ps1` brings an
existing test project to the kit folder it is run from, with a batch compile (about half a minute). Three checks need no
Unity: `setup/doctor.ps1`, the server's tests (`dotnet test Mcp~/MapKitMcp.Tests`), and `LoaderCheck~` for a loader
change.

## Shader coverage (from the SHD0 census)

`BattleTech Mech Standard` (dropships; 58 of the game's 94 scenes reach it) and `BattleTech/VFX/Additive` (4
map scenes) ship as UCU's URP bundle shims in `Shaders/Resources/urp-shaders/BundleShims/` (the Unity 6 kit carried its own
build-only copies). `BattleTech/VFX/VFX-Deferred` (14
materials in 7 Flashpoint maps; `vfx/bt-vfx-deferred.shader`) and `HBS/Horizon Displacement` (Power Structure;
`hbs_horizon_displacement.shader`) ship in `Shaders/Resources/hbs-shaders/` and `setup/shader-set.tsv` (added in a3e544be0).
The other 33 shaders the kit does not carry belong to the SimGame, space, starmap and portrait scenes. `setup/import_closure.py` points each extracted material at the kit's shaders
through `setup/shader-map.tsv`.
