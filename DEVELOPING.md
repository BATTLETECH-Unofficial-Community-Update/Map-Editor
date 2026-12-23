# Developing the UCU Map Kit

For people who work on the kit itself. A modder needs only [README.md](README.md).

## Where things are

| Path | What it is | Who runs it |
|---|---|---|
| `Editor~/` | The kit's Editor scripts, C# source. `setup/install_editor_code.py` copies them to `<project>/Assets/MapKit/Editor` on setup and on update, where they compile into the project's `Assembly-CSharp-Editor` (Unity 7 compiles no asmdef-less package script); never edit the copy. | setup, Unity |
| `Editor/` | `TerrainTypesOverlay.shader` only. | Unity |
| `setup/setup-project.ps1` | The setup step a modder runs: packages, layer table, `csc.rsp`, `decompile.ps1`, `fix-artefacts.py`, `block-ns.py`, `urp-assets.py`, `MapKitSetup.cs`, the kit copy, the `MapKitLoader` build, the first compile. | modder |
| `setup/mapkit-common.ps1` | What the setup scripts share: the versions the kit is built for (`$MapKitUnityVersion` 7000.0.0b2, `$MapKitUcuRelease` 3.1.12-2B, `$MapKitIlspyVersion`, the pip pins), the doctor's checks, the `MapKitLoader` build and `ProjectSettings/MapKitGameCode.json`. Change a version here, not in the scripts that dot-source it. ASCII only: Windows PowerShell 5.1 reads a `.ps1` without a BOM as ANSI. | setup scripts |
| `setup/doctor.ps1` | Read-only check of a machine (and, with `-Project`, of a set-up project) against the README's Prerequisites: one line per check with its fix. Exit 1: setup cannot run; exit 2: another group failed. Runs its programs from `%SystemRoot%`, never from the temp or project folder (a stray `inspect.py` in `%TEMP%` broke Python's `importlib.metadata`, and Unity 7 writes a `global.json` into a project that pins a .NET SDK). | modder |
| `setup/new-project.ps1` | The doctor's required checks, `Unity.exe -batchmode -quit -createProject`, a wait for `Packages\manifest.json`, then `setup-project.ps1`. | modder |
| `setup/update-project.ps1`, `setup/refresh_game_code.py` | Moves a set-up project to the kit folder the script is run from (setup steps 1, 2, 3, 5 and 7 again, then a batch compile); with `-Ucu`, also the game code (decompiled into the work folder, then copied in keeping each script's `.meta`, so scene references to game components survive) and `MapKitLoader`. Never step 6, which would reset the project's name. | modder |
| `setup/ucu-releases.tsv` | Each UCU release's `Managed/Assembly-CSharp.dll` SHA-512, from its public `ucu-manifest-u7.tsv`; names an install's release for the doctor and `MapKitGameCode.json`. Add a row for each UCU release the kit should name. | kit developer |
| `setup/fix-artefacts.py` | Repairs decompiler artefacts in the decompiled game code, one numbered rule per artefact with its `file:line` and reason (rule 7: puts back the `(int)` cast that the Unity 7 player assembly loses in an interpolated string, so the MetadataDatabase tag-set query names a number, not `Mood`). Idempotent. | setup |
| `setup/urp-assets.py` | Copies the synced URP assets (`setup/URP~/*.asset` + `.meta`: `UCU_URP_Asset`, the Deferred+ and portrait renderers, the default volume profile and URP's global settings) into the project's `Assets/URP`, then writes each decompiled `UCU.URP.*` script's `.meta` GUID from `setup/urp-script-guids.tsv`, so the renderer asset's feature list resolves. The data is synced from UCU's Unity 7 game project; the kit needs it synced. Stops when either file is missing. | setup |
| `setup/MapKitSetup.cs` | Project settings, D3D12 first; the project's name and company (`-Name`, `-Company`; `ProjectSettings/ProjectName.txt` is the title Unity Hub shows). Wrapped in `#if MAPKIT_SETUP` so it never compiles inside the package; setup stages a copy with the define. | setup |
| `setup/ProjectSettings~/TagManager.asset` | A copy of UCU's `Project/ProjectSettings/TagManager.asset`, kept current by the UCU sync (below). The `~` keeps Unity from importing it inside the package. | setup |
| `setup/URP~/`, `setup/urp-script-guids.tsv` | UCU's URP pipeline asset, both renderers, `DefaultVolumeProfile` and the URP global settings, with their `.meta`; and the namespace, class and GUID of each UCU URP runtime script. Synced from UCU (below). | setup |
| `setup/*.py`, `setup/*.ps1` called by `Editor~/RetailExtraction.cs` | The extraction chain (stage, export, embed, cut, import, delete). | Extract Retail Maps |
| `setup/to_webm.py`, `setup/repair_videoclips.py` | Old-project repairs a modder runs by hand with the Editor closed: `.m4v` billboard clips to VP8 `.webm` keeping each GUID; and clips extracted before the media-staging fix (KFIX5), whose media is put back under the clip's GUID, the urban scenes repointed, then converted. Both are idempotent. | modder |
| `setup/shader-set.tsv` | The kit's HBS shader set (75 rows: path, size, sha256, GUID, shader name, reason). The set is the kit's; sizes, hashes and names are rewritten by the UCU sync. | kit developer |
| `Shaders/Resources/hbs-shaders/`, `Shaders/Resources/urp-shaders/`, `Shaders/URP/` | UCU's recovered HBS shaders (URP versions), the URP feature shaders and bundle shims, the `BTUrp*.hlsl` includes and the feature computes. Synced from UCU (below), includes pointing at `Packages/com.ucu.mapkit/Shaders/URP/`. | Unity |
| `UCU-SYNC.tsv` | The UCU commit the synced files came from, and each synced file's size and sha256. | UCU sync |
| `Loader~/` | `MapKitLoader` source, built for `net10.0` with the .NET SDK's own reference pack (no Developer Pack). It references the Unity 7 UCU install's `Managed\Assembly-CSharp.dll`, `UnityEngine.CoreModule`, `UnityEngine.AssetBundleModule` and `Newtonsoft.Json` (`Managed` sits beside `BattleTech.exe`), and ModTek's `Mods/ModTek/lib/coreclr10/0Harmony.dll`. It skips a map whose `mod.json` lacks `"MapKitUnity": 7`. Setup step 8 builds it with `dotnet` into `<project>/MapKitOutput/_loader/MapKitLoader`; Test Map in UCU builds it the same way when the install has none. No built copy is shipped (P1c: the .NET SDK is already required for `ilspycmd`, so a build step adds no prerequisite and the source stays the only copy). | setup, Test map |
| `assetripper-patches/` | Mapkit Asset Manager: AssetRipper 1.3.14 plus the kit's patches (stable GUIDs). Built by the user; the kit makes no network call. | user, once |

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

## Shader coverage (from the SHD0 census)

`BattleTech Mech Standard` (dropships; 58 of the game's 94 scenes reach it) and `BattleTech/VFX/Additive` (4
map scenes) ship as UCU's URP bundle shims in `Shaders/Resources/urp-shaders/BundleShims/` (the Unity 6 kit carried its own
build-only copies). `BattleTech/VFX/VFX-Deferred` (14
materials in 7 Flashpoint maps; `vfx/bt-vfx-deferred.shader`) and `HBS/Horizon Displacement` (Power Structure;
`hbs_horizon_displacement.shader`) ship in `Shaders/Resources/hbs-shaders/` and `setup/shader-set.tsv` (added in a3e544be0).
The other 33 shaders the kit does not carry belong to the SimGame, space, starmap and portrait scenes. `setup/import_closure.py` points each extracted material at the kit's shaders
through `setup/shader-map.tsv`.
