# Changelog

## Unreleased: the `unity7` branch (Unity 7)

The kit moves to Unity 7 and URP, for UCU 3.x. This branch replaces the Unity 6 kit on `main` for new work, and will be
merged into `main` once it is stable.

### Changed

- **Unity 7000.0.0a23 with URP 17.7**, the engine and render pipeline of UCU's Unity 7 line, instead of Unity 6.
  Setup adds the URP package and copies UCU's pipeline assets (`UCU_URP_Asset`, the Deferred+ renderer) into the project,
  and the project starts on Direct3D 12.
- **Needs UCU 3.0.0-3A or later.** Maps built with this branch load only in the Unity 7 line of UCU. For UCU 2.x, use
  the Unity 6 kit on `main`.
- **The kit's Editor code is copied into `Assets/MapKit/Editor`** by setup (`setup/install_editor_code.py`), because
  Unity 7 compiles no package script without an assembly definition. After updating the kit folder in a project, run
  that script once with Unity closed ([Updating the kit in a project](README.md#updating-the-kit-in-a-project)).
- **`MapKitLoader` 0.3.0** is built for UCU's Unity 7 player (.NET 10, CoreCLR), from your UCU install's `Managed`
  folder.
- **No lighting bake.** UCU's Unity 7 line lights every map at runtime from its mood, and the kit does the same: a new
  map needs no bake, and a retail map keeps its own lighting data.
- **Shaders come from UCU.** The kit's shaders are UCU's URP versions, copied from a UCU release (currently 3.0.0-3A)
  instead of kept as the kit's own copies.

### Added

- **Built-in shaders replaced.** Retail materials on Unity's built-in Standard, Legacy Particles Additive and Additive
  (Soft), VertexLit and two unlit shaders now draw with UCU's URP replacements instead of Unity's pink error shader.
  `import_closure.py bind shaders` updates a project extracted before them.
- **Build Mod compiles only the effect-shader variants a map uses.** It reads which effect keywords the map's own
  materials enable and leaves the rest out of the bundle, which keeps a first build from running past an hour.

### Fixed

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
Mod and Test Map in UCU. This version stays on `main`.
