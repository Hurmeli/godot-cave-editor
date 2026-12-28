# Cave editor for Godot

A plugin for Godot 4.7 and 4.8 to draw caves in the 3D view as rooms and passages, and bake them to rock one can walk in: with collision, a navmesh, water, rivers and lava. Caves can be natural (rough rock) or built (straight walls, sharp corners, bricks), or both in one.

![A cave being drawn in Godot's 3D view](pictures/editor.png)

![A built hall with a canal of lava, baked](pictures/built.png)

## Try it

1. Download this repository (Code, Download ZIP) or clone it, and open the folder in Godot 4.7 or 4.8.
2. Open `addons/cave_editor/examples/example_natural.tscn` or `example_built.tscn`.
3. Click the top node of the scene and press **Bake** at the top of the inspector. The editor stands still for up to a minute.
4. Save (Ctrl+S) and press **F6**. W A S D walks, Shift runs, Space jumps, L is the lamp, F flies, Esc frees the mouse.

## Use it in your own project

Copy the folder `addons/cave_editor` into your project's `addons` folder, and tick **Cave editor** in Project, Project Settings, Plugins. The project has to use the Forward+ renderer.

How to draw caves and what else there is: **[the plugin's README](addons/cave_editor/README.md)**.

## Licence

MIT (`LICENSE`). The sounds have credits of their own: [CREDITS.md](addons/cave_editor/sounds/CREDITS.md).
