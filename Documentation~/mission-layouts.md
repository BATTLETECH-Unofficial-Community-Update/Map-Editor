# Mission layouts, foliage, and building cover

These tools let one map support multiple missions: **Mission Layouts** define spawns, patrols, and trigger zones; **Map Features** inform UCP-CombatAI about hazards and tactical points; **Foliage** scatters ground plants; and **Map Check** verifies that buildings block sight and fire.

## Mission layouts

A mission layout is a preset for one map defining lance spawner positions, patrol routes, and trigger zones. One map can have several layouts, and editing a layout does not require rebuilding the map bundle.

Contracts reference a layout by ID and attach scenario modules that use it. UCU's version of [MissionControl](https://github.com/CWolfs/MissionControl) runs them in game. Without MissionControl, the map still loads normally and ignores the layouts.

1. Open your map scene, choose **UCU Map Kit → Mission Layouts…**, and click **New**.
2. Enter an **Id** (filename and contract reference).
3. Add what the mission needs (each item has a Scene-view handle that snaps to hexes):
   - **Lance spawn:** repositions an existing lance spawner and its facing. Use spawners from one encounter layer per layout.
   - **Patrol:** route of two or more points (`Circuit`, `PingPong`, or `OneWay`).
   - **Zone:** trigger area for modules (tick **Visible** to display it in game).
4. Add **Scenario modules** if every mission using this layout needs them. **Add module** pulls the module list from the UCU install set in the **Build** tab and shows typed fields with tooltips (`*` = required). Spawn, patrol, and zone parameters offer dropdowns of this layout's items; defaults are omitted on save. Click **Edit as JSON** to view or edit raw MissionControl JSON.
5. Click **Save** to write `missionLayouts/<id>.json` beside your scene. To create a variant, change the ID and save again.

Every save that modifies a layout backs up the previous file to `missionLayouts/backups~/<id>.<timestamp>.json` (keeping the last ten). To restore one, copy it over `missionLayouts/<id>.json`, then press **New** and reselect the layout.

Map Check validates spawner references, single-layer rules, duplicate IDs, and (when MissionControl modules are found in your UCU install) unknown modules or missing required parameters. Click **Reload modules** after adding or editing scenario modules in your install.

To test layout edits without rebuilding the map, save the layout, click **Send to game**, and restart UCU. That copies the JSON directly into the installed map (or map package) under `<UCU>\Mods`.

For module specifications and schema details, read `scenarioModules/README.md` in your MissionControl mod folder. An AI assistant using the [MCP server](mcp.md) can also list, validate, save, and send layouts while Unity is closed.

### Creating a contract for a layout

Choose **UCU Map Kit → New Contract…** to build a `ContractOverride` with a `MissionControl` block:

1. Click **New**, enter an **Id**, and pick the target **Encounter layer**.
2. Pick a retail contract under **Start from** (*Best fitting* chooses the retail contract whose objectives and lances best match your layer).
3. Enter a **Name** and descriptions (leave blank to inherit the base contract's text).
4. Pick a **Mission layout** and add any contract-specific **Scenario modules**.
5. Click **Preview** to inspect the output without writing, or **Save** to write `contracts/<id>.json` beside the scene.

Build Mod packs each saved contract as `<map id>_<id>.json` and binds it to your map tag. A layer with a custom contract does not receive an auto-generated default contract.

### Walked paths

Patrol lines connect waypoints straight across the map, but 'Mechs route around cliffs, buildings, and deep water. Toggle **Walked paths** in the Mission Layouts toolbar to preview the actual path a 'Mech lance walks using the game's own grid, slope limits, and terrain costs (no export needed). Unreachable legs draw in dotted red. Turn **Walked paths** off and back on after changing terrain, buildings, or spawns. Vehicles may not climb every slope a 'Mech can.

### Markers inside objects

Map Check warns when a lance spawn, unit spawn point, patrol point, or zone/region centre sits inside a rendered prop or building (even without a collider). It ignores objects shorter than 2 m, objects starting 15 m or higher off the ground, bridges (`isBridge`), water, urban ground plates and GI proxies, objects longer than 300 m, encounter-layer objects, and elevated mounts like turrets. A zone centred on a base building is often intentional — leave that warning alone.

## Map features for the AI

Map features tell **UCP-CombatAI** about tactical objects and areas (fuel tanks, hazards, bridges, consoles, firing positions). Build Mod writes them to `combatAiFeatures/<map id>.json`; players without UCP-CombatAI play the map normally.

Markers only inform the AI — they do not create fire, damage, or explosions by themselves. An explosive prop still needs **Explode** enabled on its `ObstructionGameLogic`.

1. Select a building or encounter-layer object and choose **UCU Map Kit → Add Map Feature** (or select nothing to place a marker on open ground).
2. Pick the **Type** and set **Radius** (drawn as a circle in the Scene view).
3. Fill in the values (tooltips explain each field; leave **Id** blank to use the object's name).
4. Run **Map Check**, save, and run **Build Mod**.

| Type | AI behaviour | Attach to |
|---|---|---|
| **Explosive prop** | Keeps own units clear and shoots it when enemies are nearby | Building |
| **Hazard or buff area** | Avoids or seeks the area based on **Damage Saved**, **Importance**, and **Heat** | Anything |
| **Barrier or bridge** | Shoots it down under enemies (never under allies) | Building |
| **Console** | Moves a unit to use it (requires a mod handling its **Id**; **Use Cost = Nothing** + **Damage Saved > 0** tells the AI it is a repair bay) | Anything |
| **Hint point** | Prefers standing here for the listed **Roles** | Anything |

Notes:
- Buildings with **Explode** enabled are already known to the AI; only add an **Explosive prop** marker to override **Avoid**, **Importance**, or **Hidden Until Detected**.
- **Avoid** strongly discourages ending a move inside the radius but allows passing through.
- Markers on a building stop applying when the building is destroyed; markers on an encounter-layer object apply only to that layer's contracts.

## Foliage

Choose **UCU Map Kit → Foliage…** to scatter grass and shrubs across the play area and merge them into combined meshes.

1. Add plant prefabs from extracted biomes to the **Plants** list and set **Weight** and height range (metres).
2. Click **Rebuild** to generate. Each rebuild replaces the last and cannot be undone with Ctrl+Z, though the same seed and settings reproduce the exact scatter.
3. Save the scene right away (`Rebuild` and `Remove` update the mesh file immediately).

Plants stay clear of spawns, regions, dropships, buildings, water, roads, impassable cells, and slopes steeper than **maxSlope**. Foliage is visual only — paint **Forest** with **Paint Terrain Type** where woods should grant cover.

If you track your map in git, ignore `<map id>_foliage.asset` and commit `<map id>_foliage.json`; press **Rebuild** before **Build Mod** to regenerate the mesh file.

## Buildings that give cover

A building blocks line of sight and weapon fire only if Export can measure its height from colliders:

- Add an `ObstructionGameLogic` with a building def on the building's root object (placed retail buildings already have one).
- Put colliders on solid parts, on any layer except *Ignore Raycast*.
- Include a renderer on or under the object.
- Leave colliders off parts units should shoot through (fences, open gates).

Map Check flags objects at least 8 m tall and 4 m wide with two warnings:

| Warning | Meaning |
|---|---|
| *is … m tall but gives no cover* | Has `ObstructionGameLogic`, but no collider fills half of a 4 m export square. |
| *has … tall part(s) that are not a building to the game* | Rendered geometry with no `ObstructionGameLogic` (includes walls up to 300 m long). |

Scenery containers (`GAME/Parent_*` other than `Parent_Structures`) and urban districts/plots are skipped automatically.
