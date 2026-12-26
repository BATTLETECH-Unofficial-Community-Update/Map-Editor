# AssetRipper patches (Mapkit Asset Manager)

The Map Kit uses a patched build of AssetRipper 1.3.14 (`189ccb660ddaf6e1abdd1422113ea60fde8470b4`) to extract retail maps with deterministic GUIDs so multiple maps can be imported into the same Unity project without breaking shared asset references.

## Build once

Requires `git`, the .NET 10 SDK, and internet access for the initial source fetch and NuGet restore:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "<kit folder>\assetripper-patches\build.ps1" -Src "<work folder>" -Out "<tool folder>"
```

Point **Extract Retail Maps…** at `<tool folder>\AssetRipper.CLI.dll`.

## Included patches

1. `0001-cli-front-end.patch`: adds the `AssetRipper.CLI <input> <output>` command-line entry point.
2. `0002-class-name-script-lookup.patch`: falls back to class-name lookup when a MonoScript ID does not resolve.
3. `0003-script-content-level1.patch`: defaults `ScriptContentLevel` to `Level1` (stubbed methods) to avoid a decompiler stack overflow on BattleTech's `Assembly-CSharp`.
4. `0004-shader-export-yaml.patch`: exports shaders as YAML `ShaderAsset`s.
5. `0005-deterministic-guids.patch`: assigns deterministic MD5 GUIDs from file/path IDs and writes `AuxiliaryFiles/guid_map.tsv`.

AssetRipper is licensed under **GPL-3.0**. The kit runs it as a separate external executable and never links against it; these patches are offered under GPL-3.0.
