# Mission layouts, foliage and building cover

These tools help one map serve many missions: layouts say where things happen, map features tell the AI about the map, foliage dresses the ground, and the cover check makes sure buildings count on every contract.

## Mission layouts

A mission layout is a preset for one map. It says where lance spawners stand, which routes patrols walk and where trigger zones are. A map can have several, for example a short and a long route, and changing one needs no new bundle.

A contract picks a layout by its id and adds scenario modules that use it. [MissionControl](https://github.com/CWolfs/MissionControl) runs them in the game, in UCU's version of it. Without MissionControl the map still loads, and its layouts do nothing.

1. Open your map scene and choose **UCU Map Kit → Mission Layouts…**, then **New**.
2. Set the **Id**. It is the file name, and what contracts refer to.
3. **Add** what the mission needs. Each item gets a handle in the Scene view; points snap to hexes.
   - A **lance spawn** moves one of the map's lance spawners to a new place and facing. Use spawners of one encounter layer in a layout, because a contract only has its own.
   - A **patrol** is a route of at least two points: round and round (*Circuit*), back and forth (*PingPong*) or once (*OneWay*).
   - A **zone** is an area modules can watch, such as a gate or a pickup point. Tick **Visible** to show it to the player.
4. Add **Scenario modules** if every mission with this layout should have them. **Add module** lists the modules of the UCU install set in the Map Kit window's *Build* tab. Each module shows its parameters as fields, with the module's own notes as tips. A parameter marked `*` is required. A parameter that names a spawn, patrol or zone has a list of this layout's items, and a text box beside it for anything else, such as a lance spawner's GUID. A field left at the module's default is not written. **Edit as JSON** shows the same list as text, in MissionControl's format.
5. **Save**. The file goes to `missionLayouts/<id>.json` beside the scene. To make another preset from this one, change the id and save again.

Each save that changes a file first copies the old one to `missionLayouts/backups~/<id>.<date and time>.json`, and the last ten of each layout are kept. To go back to one, copy it over `missionLayouts/<id>.json`, then press **New** in the window and pick the layout again. Unity, Map Check and Build Mod ignore that folder.

Map Check lists a layout's mistakes: a spawner the map no longer has, spawners from two encounter layers, a reference to a missing item, two items with one id. When the install's MissionControl has modules, it also names a module that is not installed, a parameter the module does not have, a required parameter with no value, and two modules with one id. The game refuses all of these. With no install set, or a MissionControl without modules, it cannot check modules, so read the game's MissionControl log the first time you use one. Build Mod copies the layouts to `mcData/missionLayouts` in the mod folder.

The module list comes from the folders MissionControl reads: `scenarioModules` in its own mod folder, and `mcData/scenarioModules` in each mod folder. If its `settings.json` sets `CustomData.SearchType` to *Deep*, the list also takes `mcData` folders deeper in `Mods`. The list is read once. Press **Reload modules** after you add or change one.

To try a change without building the map again, save the layout, press **Send to game** and restart the game. It copies the layout into the map's mod in the UCU install set in the Map Kit window's *Build* tab. The map must already be installed there, for example by **Test Map in UCU** or in a [map package](../README.md#map-package).

The modules and the file format are described in `scenarioModules/README.md` in the MissionControl mod folder.

An AI assistant connected through the kit's [MCP server](mcp.md) can list, check, save and send layouts too, with Unity closed.

### A contract that uses a layout

**UCU Map Kit → New Contract…** makes a contract for one of your map's encounter layers. It names a layout and adds modules, which is MissionControl's `MissionControl` block in the contract file. In the window:

1. Press **New**, set the **Id**, and pick the **Encounter layer** the contract plays.
2. **Start from** is the retail contract whose objectives, lances and text it begins with. *Best fitting* takes the one of the layer's type that names the fewest objects your layer lacks. The kit's other contracts start from the same one. The list comes from your retail install, and without one the contract starts from the layer's own objectives.
3. Give it a **Name** and descriptions. Left empty, they are the base contract's.
4. Pick a **Mission layout** of this map, and add **Scenario modules** as in a layout. Their pickers offer that layout's spawns, patrols and zones.
5. **Save** writes `contracts/<id>.json` beside the scene. **Preview** lists what the contract will hold and writes nothing.

Export and Build Mod write each one as `<map id>_<id>.json`. Build Mod lists it in `mod.json` like the kit's other contracts, and binds it to your map in the same way. A layer with a contract of its own gets no other contract from the kit. Map Check gives an error for a contract whose layer, layout or modules are wrong, and Build Mod stops on it.

### Walked paths

A patrol's yellow lines join its points directly, but a lance goes around cliffs, buildings and deep water. Turn on **Walked paths** in the window's toolbar to see the way a 'Mech lance would walk instead. A leg it cannot walk is a dotted red line, and the window names its two points. The walk stays inside the play area of the layout's encounter layer, and a leg ends where the lance counts as arrived, 40 m from the point.

It uses the game's own grid, slope limit and ground costs, read from the open scene, so you don't need to export first. It's still an estimate: it doesn't know about other units, and vehicles can't climb everything a 'Mech can. Turn it off and on again after you change the ground, the buildings or a spawn's lance.

### Markers inside objects

Map Check also warns when a lance spawn, a unit spawn point, a patrol point or the centre of a zone or region *is inside* a prop or building, in the scene or in a saved layout. It looks at what is drawn, so a prop without a collider counts. For a layout it works out where each unit of a moved lance will stand.

Not reported: objects less than 2 m above the ground, objects that start 15 m or more above it, bridges (`isBridge`), water (the Water layer), a retail city's ground plates and light bake boxes (`GroundPlateSlotParent`, `GIProxies`), objects longer than 300 m, objects inside an encounter layer, and a scene marker raised to the top of what it stands on, such as a turret on its mount. Only the marker's own point is tested, so a unit can still overlap a wall beside it.

A zone's centre is often inside a building on purpose, for example when the zone surrounds a base. Leave such a warning.

## Map features for the AI

A map feature marks something that the AI should know about: a fuel tank, a pool of slag, a bridge, a console or a good firing position. Build Mod writes the markers to `combatAiFeatures/<map id>.json` in the mod folder, and the UCP-CombatAI mod reads that file. Players without that mod can play the map as usual.

A marker only informs the AI. It hurts nobody and repairs nothing by itself: a burning field also needs its fire, and a tank that should explode needs **Explode** ticked in the *Explode Building Settings* of its `ObstructionGameLogic`.

1. Select the building, or the region or other object of an encounter layer, and choose **UCU Map Kit → Add Map Feature**. For a spot on open ground, select nothing: a new marker appears in the middle of the Scene view, and you move it where you want it. On any object, **Add Component → UCU Map Kit → Map Feature** does the same.
2. Pick the **Type**. The fields below it change to match.
3. Set the **Radius**. The circle in the Scene view shows it.
4. Fill in the values. Each field's tooltip says what it means. The **Id** can stay empty; the marker then uses the object's name.
5. Run **Map Check**, save the scene and run **Build Mod**.

| Type | What the AI does with it | Goes on |
|---|---|---|
| **Explosive prop** | Keeps its own units away from it, and shoots it when enemies stand close | The building |
| **Hazard or buff area** | Avoids the area, or prefers it when **Damage Saved**, **Importance** or a negative **Heat** makes it worth standing in | Anything |
| **Barrier or bridge** | Shoots it down under enemies, or when its **Importance** says so, but not with its own units on it | The building |
| **Console** | Moves a unit to it and uses it | Anything |
| **Hint point** | Prefers to stand there, with the **Roles** you list | Anything |

- An explosive prop whose building explodes takes its radius and values from the building. The AI knows such a building without a marker too, so add one only to set **Avoid**, **Importance** or **Hidden Until Detected**.
- With **Avoid** the AI rarely ends a move inside the radius. It is no ban: a unit stops there now and then, and it may walk through.
- A console does nothing in the game unless a mod handles its **Id**. With **Use Cost** at *Nothing* and **Damage Saved** above 0 the AI takes it for a repair bay: badly damaged units go there and wait. The repair itself also needs a mod.
- A marker on a building stops counting when the building is destroyed. A marker on an object of an encounter layer, such as a region, counts only in that layer's contracts. Any other marker counts in every contract on the map.

Map Check names each marker that is wrong and says how to fix it: an explosive prop or barrier that is not on a building the game can destroy, a marker whose values are all 0, two markers with one Id, or a building copied with its GUID. Build Mod stops on these errors.

## Foliage

**UCU Map Kit → Foliage…** scatters grass and shrubs over the play area and merges them into a few meshes.

1. Open the **Plants** list and add plant prefabs from your project. Extracting a retail map brings that biome's plants. **Weight** sets how often a plant comes up, and the heights are in metres.
2. Press **Rebuild**, look at the result, adjust and rebuild. Each rebuild replaces the last one. It can't be undone with Ctrl+Z, but the same seed and settings give the same plants again.
3. Save the scene straight away. Rebuild and Remove change the mesh file at once, so a scene closed without saving has no foliage until the next Rebuild.

Plants keep **clearance** metres away from lance spawns, regions, dropships and buildings. They stay off water, roads, impassable ground and slopes over **maxSlope**.

Plants are scenery. Where woods should give cover, paint **Forest** with **Paint Terrain Type**.

If you keep your map in git, leave `<map id>_foliage.asset` out: it can be large, and **Rebuild** makes it again from `<map id>_foliage.json` in a project that has the same plants. Rebuild before you build the mod.

## Buildings that give cover

A building blocks sight and fire only if the game knows its height, and Export works that out from the building's colliders. Baked into the map like this, the cover works in every contract that uses the map, with no code.

A building needs:

- an `ObstructionGameLogic` with a building def, on the building's top object. Placed retail buildings have one;
- a collider on each solid part, on any layer except *Ignore Raycast*;
- a renderer at or under the same object, because Export only looks where the building is drawn.

Leave colliders off parts units should shoot through, such as a fence or an open gate.

Map Check warns about two mistakes on anything at least 8 m tall and 4 m wide:

| Warning | What is wrong |
|---|---|
| *is … m tall but gives no cover* | It has an `ObstructionGameLogic`, but nowhere do its colliders fill half of a 4 m export square. A building thinner than 4 m isn't checked. |
| *has … tall part(s) that are not a building to the game* | It is drawn, but has no `ObstructionGameLogic`. A long thin wall counts too, up to 300 m. |

The check skips the kit's and the game's scenery containers (`GAME/Parent_*` other than `Parent_Structures`), and the districts and plots of urban maps.
