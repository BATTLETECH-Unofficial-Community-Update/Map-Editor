# Changelog

## Unreleased: the Unity 7 kit

The kit moves to Unity 7 and URP, for UCU 3.x. It replaces the Unity 6 kit, which is no longer
developed.

### Changed

- **Unity 7000.0.0b2 (the second Unity 7 beta) with URP 17.7**, the engine and render pipeline of UCU 3.1, instead of Unity 6.
  A project made with 7000.0.0b1 is not accepted: make a new project with 7000.0.0b2 and run setup on it.
  Setup adds the URP package and copies UCU's pipeline assets (`UCU_URP_Asset`, the Deferred+ renderer) into the project,
  and the project starts on Direct3D 12.
- **Needs UCU 3.1.12-2B or later.** Maps built with this kit load only in UCU 3.x. UCU 2.x is not supported.
- **Uses the ModTek 5 that UCU 3.x installs.** Setup and **Test Map in UCU** look for Harmony in
  `Mods/ModTek/lib/coreclr10`, where ModTek 5 keeps it, and no longer ask for ModTek 4, which does not run on UCU 3.x.
- **The kit's Editor code is copied into `Assets/MapKit/Editor`** by setup (`setup/install_editor_code.py`), because
  Unity 7 compiles no package script without an assembly definition. After updating the kit folder in a project, run
  that script once with Unity closed ([Updating the kit in a project](README.md#updating-the-kit-in-a-project)).
- **`MapKitLoader` 0.3.0** is built for UCU's Unity 7 player (.NET 10, CoreCLR), from your UCU install's `Managed`
  folder.
- **No lighting bake.** UCU's Unity 7 line lights every map at runtime from its mood, and the kit does the same: a new
  map needs no bake, and a retail map keeps its own lighting data.
- **Shaders come from UCU.** The kit's shaders are UCU's URP versions, copied from a UCU release (currently 3.1.12-2B)
  instead of kept as the kit's own copies.

### Added

- **The renderer's effect shaders.** The kit now carries the shaders that UCU's renderer names for ambient occlusion,
  deferred and screen-space reflections, the urban irradiance volume and ray tracing. The first three were named but
  missing before, so those effects could not run in the Game-View Preview.
- **The Game-View Preview lights a map by its mood again.** On UCU 3.x the game sets the sun's brightness, the cloud shadows
  and the ambient scale in a part of its code the preview did not run, so night came out brighter than day and some shadows
  were black. The preview now runs it, and undoes it on Close.
- **Save PNG and map pictures keep bright detail.** They were rendered to an 8-bit image before the mood's exposure was
  applied, which turned sunlit snow flat.
- **Mission Layouts…**: presets of lance spawns, patrol routes and trigger zones for one map, edited in the Scene view and
  stored as files beside the scene. Contracts pick one by id, and MissionControl runs it. Map Check validates them and
  Build Mod packs them.
- **Walked paths** in Mission Layouts: the way a 'Mech lance would walk each patrol, with the legs it cannot walk in red.
- **Send to game** in Mission Layouts: copies the saved layout into the installed map's mod, with no new build.
- **Turret rings** in Encounter mode: how far each turret sees and how far its sensors reach.
- **Layout backups**: saving a mission layout keeps its last ten earlier versions in `missionLayouts/backups~`.
- **Map package**: bundles several built maps into one mod, from the Map Kit window's *Build* tab. It needs `MapKitLoader` 0.4.0, which
  finds maps in a package's `maps/` folder; mods with one map work as before.
- **Add-ons**: another mod's Editor scripts can add checks to Map Check and files to Build Mod. See `DEVELOPING.md`.
- **Foliage…**: a seeded plant scatter merged into a few meshes, which a map's repository can leave out and rebuild.
- **Map Check finds buildings that give no cover**: tall objects with no `ObstructionGameLogic`, and buildings Export finds
  no collider on.
- **Map Check finds markers inside objects**: a lance spawn, unit spawn point, patrol point or zone centre that stands in a
  prop or building, in the scene or in a mission layout.
- **Built-in shaders replaced.** Retail materials on Unity's built-in Standard, Legacy Particles Additive and Additive
  (Soft), VertexLit and two unlit shaders now draw with UCU's URP replacements instead of Unity's pink error shader.
  `import_closure.py bind shaders` updates a project extracted before them.
- **An MCP server for AI assistants** (`Mcp~/`, [Documentation~/mcp.md](Documentation~/mcp.md)): Claude Desktop, Claude
  Code or another MCP client can check the machine and project, list maps, built mods and installed mods, read, check,
  save and send mission layouts (with the kit's backups and Map Check's own messages), list the scenario modules
  MissionControl would load, check facility maps and contract overrides, start UCU on a map, and read `MapKitLoader.log`
  and MissionControl's log for one map. It needs the .NET 10 SDK the kit already asks for, and Unity can be closed.
  Typed tools only: none runs code or a shell command.
- **AI Assistant Bridge** (**UCU Map Kit → AI Assistant Bridge → Turn On**): lets the MCP server describe the open map,
  run Map Check and its fixes, move lances, resize the play area, place objects, and run Build Mod and Test Map in UCU,
  each change one Undo step. It is off until you turn it on, listens on `127.0.0.1` only and needs a token that each Unity
  session makes anew. This is the kit's first listener and the one exception to its no-network rule (approved by Sam,
  2026-12-23): the kit still makes no outgoing network call and sends nothing anywhere.
- **Build Mod compiles only the effect-shader variants a map uses.** It reads which effect keywords the map's own
  materials enable and leaves the rest out of the bundle, which keeps a first build from running past an hour.

### Fixed

- **Setup compiles UCU 3.1's game code.** The decompiler prints an object initializer on a type with init-only
  properties as separate assignments, which do not compile (`CS8852`, seven errors in `AIAttackEvaluator.cs` on UCU
  3.1.12-2B). Setup now puts the initializer back (`setup/fix-artefacts.py`).
- A Build Mod stopped partway (Unity closed or killed during the bundle step) no longer leaves the map scene without
  its terrain-type masks: the next time the project opens, the kit puts back the scene it saved before the build, and a
  later Build Mod never takes the stripped scene as its backup.
- After a script reload, the Game-View Preview reopens its map. A reopen that comes due during Play mode now waits for
  Play to end instead of throwing an error.
- **File → Save Project** after painting terrain types now imports the changed masks, as saving the scene does.
- These Editor callbacks now also run when the Editor is in the background or minimized.
- **No more "Mesh object at version 9" warnings.** Retail extraction re-saves the project's meshes in Unity's current
  format, which ends those warnings at load and in Search (thousands per session before). The skinned dropship meshes
  keep their true bone-name hashes, which the old format had silently truncated. A project extracted earlier is
  upgraded at its next extraction.
- **Extract Retail Maps…** no longer stops at its tools check on a machine whose .NET SDK differs from the one Unity 7
  pins in the project's `global.json`.

## 0.1.0 (2026-11-25): the Unity 6 kit

First release, on Unity 6 for UCU 2.x: new maps from a template, retail map extraction and cloning, terrain-type
painting, the Objects palette, encounter editing, Add Contract Layer, Add Ambush, Add Dialogue, roads, new moods, Build
Mod and Test Map in UCU. This version is no longer developed.
