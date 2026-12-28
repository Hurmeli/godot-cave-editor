# Cave editor for Godot

A plugin for Godot 4.7 and 4.8 to draw natural caves in the 3D view as rooms and passages, and bake them to rock one can walk in: with collision, a navmesh, water, rivers and lava.

![A large cave room with pillars, a lake and a stream, being drawn in Godot's 3D view](pictures/editor.png)

![The same room baked, seen from where one comes in](pictures/cavern.png)

![By its lake, where the sun comes in through a hole in the roof](pictures/lake.png)

The pictures are of `example_cavern`, one of the examples, in the plugin's own plain rock. Materials of your own can be put on it.

## Try it

1. Download this repository (Code, Download ZIP) or clone it, and open the folder in Godot 4.7 or 4.8.
2. Open `addons/cave_editor/examples/example_cavern.tscn`, or the smaller `example_natural.tscn`.
3. Click the top node of the scene and press **Bake** at the top of the inspector. The editor stands still meanwhile, for a minute or two.
4. Save (Ctrl+S) and press **F6**. W A S D walks, Shift runs, Space jumps, L is the lamp, F flies, Esc frees the mouse.

## Use it in your own project

Copy the folder `addons/cave_editor` into your project's `addons` folder, and tick **Cave editor** in Project, Project Settings, Plugins. The project has to use the Forward+ renderer.

How to draw caves and what else there is: **[the plugin's README](addons/cave_editor/README.md)**.

## Built rooms

Rooms and passages can also be built ones: straight walls, sharp corners, bricks, doorways, square or round pillars. That side came later, is a bit of an afterthought for now, and has been tested far less than the natural caves. It works, but a built place needs more work by hand to look really good, and the editor does not let you do all of it yet: a pillar, for one, is of a single material from its foot to its head, and textures cannot be lined up by hand. `example_built.tscn` shows how far it gets.

## Licence

MIT (`LICENSE`). The sounds have credits of their own: [CREDITS.md](addons/cave_editor/sounds/CREDITS.md).
