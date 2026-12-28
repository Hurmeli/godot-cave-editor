# Cave editor for Godot 4.7 and 4.8

Draw a cave in the 3D view as rooms and passages, press Bake, and walk in it. The bake makes the rock, its collision, a navmesh, and pours water and lava. It is made for natural caves; rooms can be built ones too (straight walls, sharp corners, bricks), but see "Built rooms" below.

It needs Godot 4.7 or 4.8 and the Forward+ renderer. A cave saved in 4.8 opens in 4.7 as well. MIT licence (`LICENSE`); the sounds have credits of their own (`sounds/CREDITS.md`).

## Put it in a project

1. Copy the folder `cave_editor` into your project's `addons` folder.
2. Project, Project Settings, Plugins: tick **Cave editor**.

## Try an example

1. Open `addons/cave_editor/examples/example_natural.tscn`. `example_cavern.tscn` is one large room with more in it, `example_built.tscn` a built place.
2. Click the top node of the scene, and press **Bake** at the top of the inspector. The editor stands still meanwhile, for a minute or two.
3. Save (Ctrl+S) and press **F6**. You are at the way in.

W A S D walks, Shift runs, Space jumps, L is the lamp, F flies through everything, R starts again, Esc frees the mouse. F8 stops.

## Make a cave of your own

1. **New scene.** Scene, New Scene, Other Node, `CaveRock`. Save it in `world/caves/` under a name no other cave has. Height 0 is the ground; the cave is what you carve under it.
2. **A room.** Right-click the top node, Add Child Node, `CaveRoom`. Move it down with the move tool, to 10 m or so under the ground. Look from above (7 on the number pad), and with Godot's **Add Point** tool in the 3D view's toolbar click round its outline. Four or five points are enough.
3. **A passage.** Add a `CavePassage` in the same way. Its points are the line along its floor: put the first one a metre over the ground (the way in) and the last one a metre or two inside the room. A slope of up to 1 in 3 is good to walk.
4. **Bake**, save, F6.

A click on a room or a passage in the 3D view selects it. Then:

| What | How |
| --- | --- |
| Size | Pull the dots: a room's sides, height and wall height; a passage's width and height at each point |
| One point of it | Click the point; its own values are under **Point** in the inspector |
| Natural or built | **Form** in the inspector |
| What it is made of | **Materials** in the inspector: any StandardMaterial3D. There are bricks, blocks and flagstones in `materials/masonry/`. Bake to see them. The materials of the whole cave are on its top node and are seen at once |
| Doorways, and pillars along a passage | **Frames** in a passage's inspector: a doorway in the wall of each room it goes into, pillars every so many metres, flat or arched, of a material of their own. For one at a point, click the point and tick **Frame** under Point |
| Water or lava in a room | The button **Water**: press on the room's floor, pull up, let go. The 3D view shows at once how far it reaches; press on it again to pull it higher or lower. Tick **Lava** in its inspector for lava |
| A river | The button **River** with a passage selected: it runs down the passage from its higher end, and stays in it when you change the passage. If a room at its end has water, the two become one |
| Pillars, a stream's bed, a shaft up from the roof | The buttons **Pillars**, **Channel** and **Shaft** at the top of a room's inspector, then click on the room's floor. In a built room the pillars are built ones: **Section** makes them square, eight-sided or round, **Plinth** is their foot and head |
| A tunnel that crosses a room as a bridge | **Bridge** in a passage's inspector |

Two switches in the 3D view's toolbar make things meet neatly:

- **Fit ends** (on at first): a passage's end that you drag into a room goes to its wall, with the floors level; between two built ones squarely too. For what is drawn already there is a button at the top of a passage's inspector.
- **Grid**: what you draw, move or pull goes by steps of so many metres.

A room that is moved takes the passages that end in it along. Shapes are applied from the top of the scene tree down: what is lower in the tree cuts through, or fills up, what is higher.

**The layout check** in the 3D view's toolbar looks at the cave while you draw, and says where it is too steep, too narrow or not connected, or a wall too thin. Click it to have it all in the Output panel.

**After a bake** the finished rock is shown over the drawing, and the ground with it. To see the drawing and the water from above again, click the top node and turn off **Show Bake**.

## Built rooms

**Form** Built gives a room or a passage straight walls and sharp corners, and its pillars and doorways can be of brick or blocks. This side is newer, a bit of an afterthought for now, and tested far less than the natural caves. It works, but a built place needs more work by hand to look really good, and not all of that can be done here yet: a pillar is of one material from its foot to its head, and textures cannot be lined up by hand (only their size changes, by **UV1 Scale** of the material).

## Other things to put in

All of these go under the top node:

- `CaveWater`: what the **Water** button makes. Its height is the water's, and the bake pours it until rock stops it. A red line round it in the 3D view: it runs out. With **Lava** on it is lava; **Shore Material** is what the rock round it is of (a metal edge for a canal, say), and without **Changes Shore** it stays as it is.
- `CaveRiver`: what the **River** button makes. **Depth** is how deep it runs, and the steeper its passage, the faster it runs. To say yourself how much water comes down it, set **Carries**: it then runs fast where it is narrow or shallow, whatever the slope. To set its height at each of the passage's points yourself, press **Write its levels out** and change **Levels**.
- `CaveCrystal`: glowing crystals. They grow on the first rock below the node; turn the node to have them on a wall or a roof.
- `CavePaint`: caves painted in blocks, with **Paint** in the 3D view's toolbar. `cave_editor.gd` lists its keys.
- A `Marker3D` named `Start`: where one begins in a cave with no way in from the ground.

## Use a cave in your game

Put the cave's scene into your level: it shows its rock at the ground's height, with flat ground round it. Bakes are saved in `world/generated/caves/`. They need not be kept in version control, as they can be baked again, but the game needs them when it runs.

- **Players** have to be in the group `players`. Water, lava and steam look for them there, and so do large caves baked in cells.
- **Lava** calls `burn(seconds)` on whoever is in it, if they have it; water boiling beside lava calls `scald(health)` on players in the same way.
- **Large caves:** turn on **Cells** on the top node. The rock is then baked in cubes of 32 m, which are loaded round the players, and only what has changed is baked again.

Project, Project Settings, **Cave Editor** sets the folders, who the navmesh is for (how wide and tall), the level F6 opens a cave in, and shaders of your own for the rock. `play/play_level.tscn` is the one used at first; `play/walker.gd` shows how little a player needs.

From a command line (all of them say at their top how to use them):

```
godot --headless --path . -s res://addons/cave_editor/caves/bake_caves.gd -- my_cave
godot --headless --path . -s res://addons/cave_editor/caves/check_caves.gd -- my_cave
```

## Good to know

- Walls want to be 2 m thick or more. The bake lists thinner places: light leaks through them.
- Light from the sky fades in a cave by how far in one is. It works with SDFGI on in your environment, as in `play/play_level.tscn`.
- The plugin adds settings under Shader Globals. Leave them there while the project has any baked cave in it.
